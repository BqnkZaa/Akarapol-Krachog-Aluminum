import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';

class CloudHttpResponse {
  final int statusCode;
  final String body;
  const CloudHttpResponse({required this.statusCode, required this.body});
}

abstract class CloudHttpTransport {
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  });
}

class DartIoCloudTransport implements CloudHttpTransport {
  final Duration timeout;
  DartIoCloudTransport({this.timeout = const Duration(seconds: 20)});

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      headers?.forEach((k, v) => req.headers.set(k, v));
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(timeout);
      final respBody = await res.transform(utf8.decoder).join().timeout(timeout);
      return CloudHttpResponse(statusCode: res.statusCode, body: respBody);
    } finally {
      client.close(force: true);
    }
  }
}

class CloudSyncState {
  final bool loggedIn;
  final bool syncing;
  final String? userDisplayName;
  final String? userRole;
  final String? lastSyncedAt;
  final int pendingCount;
  final String? lastError;

  const CloudSyncState({
    this.loggedIn = false,
    this.syncing = false,
    this.userDisplayName,
    this.userRole,
    this.lastSyncedAt,
    this.pendingCount = 0,
    this.lastError,
  });
}

class CloudSyncResult {
  final bool ok;
  final String message;
  final int pushedCount;
  final int pulledCount;

  const CloudSyncResult({
    required this.ok,
    required this.message,
    this.pushedCount = 0,
    this.pulledCount = 0,
  });
}

class CloudSyncService {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  CloudHttpTransport transport = DartIoCloudTransport();
  final ValueNotifier<CloudSyncState> state = ValueNotifier(const CloudSyncState());
  Future<CloudSyncResult>? _inFlightSync;

  Future<void> refreshStateFromLocal() async {
    final session = await AppDatabase.instance.getCloudSession();
    final lastSynced = await AppDatabase.instance.getLastSyncedAt();
    final pending = await AppDatabase.instance.countPendingSyncItems();
    state.value = CloudSyncState(
      loggedIn: session != null && session.token.isNotEmpty,
      syncing: false,
      userDisplayName: session?.displayName,
      userRole: session?.role,
      lastSyncedAt: lastSynced,
      pendingCount: pending,
    );
  }

  Future<CloudSyncResult> login({
    required String serverUrl,
    required String email,
    required String password,
    String deviceName = 'Android Toolkit APK',
  }) async {
    final cleanedUrl = serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
    await AppDatabase.instance.saveCloudServerUrl(cleanedUrl);
    try {
      final uri = Uri.parse('$cleanedUrl/api/auth/login');
      final resp = await transport.postJson(uri, {
        'email': email.trim().toLowerCase(),
        'password': password,
        'channel': 'APK',
        'deviceName': deviceName,
      });
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode != 200 || decoded['ok'] != true) {
        return CloudSyncResult(
          ok: false,
          message: decoded['error'] as String? ?? 'เข้าสู่ระบบไม่สำเร็จ (${resp.statusCode})',
        );
      }

      final u = decoded['user'] as Map<String, dynamic>;
      final session = CloudSession(
        serverUrl: cleanedUrl,
        token: decoded['token'] as String? ?? '',
        userId: u['id'] as String? ?? '',
        email: u['email'] as String? ?? email,
        displayName: u['displayName'] as String? ?? email,
        role: u['role'] as String? ?? 'STAFF',
        canViewPayroll: u['canViewPayroll'] as bool? ?? false,
        expiresAt: decoded['expiresAt'] as String? ?? '',
      );
      final prevSession = await AppDatabase.instance.getCloudSession();
      if (prevSession == null ||
          prevSession.userId != session.userId ||
          prevSession.role != session.role ||
          prevSession.canViewPayroll != session.canViewPayroll) {
        await AppDatabase.instance.purgeSyncedErpCache();
      }
      await AppDatabase.instance.saveCloudSession(session);
      await AppDatabase.instance.saveLastSyncedAt(null); // Force full initial pull
      await refreshStateFromLocal();
      return syncNow();
    } catch (e) {
      return CloudSyncResult(
        ok: false,
        message: 'ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ (ยังใช้งานออฟไลน์ได้ปกติ): $e',
      );
    }
  }

  Future<void> logout() async {
    final session = await AppDatabase.instance.getCloudSession();
    if (session != null && session.token.isNotEmpty) {
      try {
        await transport.postJson(
          Uri.parse('${session.serverUrl}/api/auth/logout'),
          {},
          headers: {'Authorization': 'Bearer ${session.token}'},
        );
      } catch (_) {}
    }
    await AppDatabase.instance.saveCloudSession(null);
    await AppDatabase.instance.saveLastSyncedAt(null);
    await AppDatabase.instance.purgeSyncedErpCache();
    await refreshStateFromLocal();
  }

  Future<CloudSyncResult> syncNow() {
    final active = _inFlightSync;
    if (active != null) return active;
    final future = _runSyncWithCleanup();
    _inFlightSync = future;
    return future;
  }

  Future<CloudSyncResult> _runSyncWithCleanup() async {
    try {
      return await _performSyncNow();
    } finally {
      _inFlightSync = null;
    }
  }

  Future<CloudSyncResult> _performSyncNow() async {
    final session = await AppDatabase.instance.getCloudSession();
    if (session == null || session.token.isEmpty) {
      await refreshStateFromLocal();
      return const CloudSyncResult(
        ok: false,
        message: 'ยังไม่ได้เข้าสู่ระบบคลาวด์ (ทำงานโหมดออฟไลน์)',
      );
    }

    final prev = state.value;
    state.value = CloudSyncState(
      loggedIn: true,
      syncing: true,
      userDisplayName: session.displayName,
      userRole: session.role,
      lastSyncedAt: prev.lastSyncedAt,
      pendingCount: prev.pendingCount,
    );

    try {
      final db = AppDatabase.instance;
      final since = await db.getLastSyncedAt();
      final pendingProjects = await db.listPendingProjectRawRows();
      final pendingContacts = session.canAccessOffice
          ? (await db.listErpContacts(includeDeleted: true))
              .where((c) => c.syncStatus != 'synced')
              .toList()
          : <ErpContactModel>[];
      final pendingDocs = session.canAccessOffice
          ? (await db.listErpDocuments(includeDeleted: true))
              .where((d) => d.syncStatus != 'synced')
              .toList()
          : <ErpDocumentModel>[];
      final pendingEmps = session.canAccessPayroll
          ? (await db.listErpEmployees(includeDeleted: true))
              .where((e) => e.syncStatus != 'synced')
              .toList()
          : <ErpEmployeeModel>[];
      final pendingPayrollRuns = session.canAccessPayroll
          ? (await db.listErpPayrollRuns(includeDeleted: true))
              .where((r) => r.syncStatus != 'synced')
              .toList()
          : <ErpPayrollRunModel>[];
      final pendingExps = session.canAccessOffice
          ? (await db.listErpExpenses(includeDeleted: true))
              .where((e) => e.syncStatus != 'synced')
              .toList()
          : <ErpExpenseModel>[];
      final pendingWhts = session.canAccessOffice
          ? (await db.listErpWhtCerts(includeDeleted: true))
              .where((w) => w.syncStatus != 'synced')
              .toList()
          : <ErpWhtCertModel>[];

      // Build project payloads with exact cost calculation so PC Web sees costs immediately
      final customPriceOv = await db.getAllCustomPrices();
      final matRateOv = await db.getAllCustomMaterialRates();
      final projMutations = <Map<String, dynamic>>[];
      for (final p in pendingProjects) {
        final items = p['items'] as List<SavedProjectItem>;
        final localId = p['localId'] as int;
        final savedCfg = await db.getProjectPricingConfig(localId);
        final markupDefaults = await db.getPricingMarkupDefaults();
        final profitPct = savedCfg?.profitPercent ?? markupDefaults.profitPercent;
        final laborMode = savedCfg?.laborMode ?? markupDefaults.laborMode;
        final laborRate = savedCfg?.laborRate ?? markupDefaults.laborRate;
        final profitBaseMode = savedCfg?.profitBaseMode ?? markupDefaults.profitBaseMode;

        double matCost = 0;
        double glassCost = 0;
        double hwCost = 0;
        double laborCost = laborMode == LaborCostMode.flatBaht ? laborRate : 0;
        double sellingSub = 0;
        try {
          if (items.isNotEmpty && SeedRepository.instance.allCatalogPrices.isNotEmpty) {
            final fallbackGlassKey = savedCfg?.selectedGlassKey ?? 'GLASS|กระจกใส 6 มม.';
            final fallbackGlassRate = PricingEngine.resolveFallbackGlassRate(
              fallbackGlassKey: fallbackGlassKey,
              glassCatalog: SeedRepository.instance.glassRates,
              materialOverrides: matRateOv,
            );
            final summary = PricingEngine.evaluateProject(
              items: items,
              mode: savedCfg?.modeName == 'fullBars'
                  ? PricingMode.fullBars
                  : PricingMode.actualLength,
              wastePercent: savedCfg?.wastePercent ?? 20.0,
              fallbackThickness: (savedCfg?.selectedThickness ?? '').isNotEmpty
                  ? savedCfg!.selectedThickness
                  : '1.2 มม.',
              fallbackColor: (savedCfg?.selectedColor ?? '').isNotEmpty
                  ? savedCfg!.selectedColor
                  : 'อบดำ (8816)',
              ormCatalog: SeedRepository.instance.allCatalogPrices,
              customOverrides: customPriceOv,
              includeGlass: savedCfg?.includeGlass ?? true,
              fallbackGlassKey: fallbackGlassKey,
              fallbackGlassRatePerSqM: fallbackGlassRate,
              includeHardware: savedCfg?.includeHardware ?? true,
              glassCatalog: SeedRepository.instance.glassRates,
              hardwareCatalog: SeedRepository.instance.hardwareRates,
              materialOverrides: matRateOv,
              useItemOwnMaterialSpecs: savedCfg?.useItemOwnMaterialSpecs ?? true,
              laborMode: laborMode,
              laborRate: laborRate,
              profitPercent: profitPct,
              profitBaseMode: profitBaseMode,
            );
            matCost = summary.aluminumCost;
            glassCost = summary.glassCost;
            hwCost = summary.hardwareCost;
            laborCost = summary.laborCost;
            sellingSub = summary.suggestedSellingPrice;
          }
        } catch (_) {}

        final grandTotal = sellingSub * 1.07;

        projMutations.add({
          'id': p['cloudId'],
          'name': p['name'],
          'note': p['note'],
          'itemsJson': jsonEncode(items.map((it) => {
                'refCode': it.refCode,
                'installLocation': it.installLocation,
                'brandTitle': it.brandTitle,
                'priceBrandKey': it.priceBrandKey,
                'systemTitle': it.systemTitle,
                'patternId': it.patternId,
                'patternTitle': it.patternTitle,
                'sizeRows': it.sizeRows.map((s) => s.toJson()).toList(),
                'fullItem': it.toMap(),
              }).toList()),
          'pricingConfigJson': savedCfg != null ? jsonEncode(savedCfg.toJson()) : '{}',
          'materialCost': matCost,
          'glassCost': glassCost,
          'hardwareCost': hwCost,
          'laborCost': laborCost,
          'profitPercent': profitPct,
          'sellingSubtotal': sellingSub,
          'vatEnabled': true,
          'grandTotal': grandTotal,
          'updatedAt': p['updatedAt'],
          'deletedAt': p['deletedAt'],
        });
      }

      // Include local formula overrides, custom systems & price overrides on push if office/owner
      final formulaOverridesMap = session.canAccessOffice
          ? await db.getAllFormulaOverrides()
          : <String, PatternFormulaOverride>{};
      final customSystems = session.canAccessOffice
          ? await db.listCustomProfileSystems()
          : <CustomProfileSystem>[];
      final priceOverridesPush = session.canAccessOffice
          ? await db.listPriceOverridesForSync(sinceIso: since)
          : <Map<String, dynamic>>[];

      final payload = {
        'since': since,
        'mutations': {
          'projects': projMutations,
          'formulaOverrides': formulaOverridesMap.values
              .map((ov) => {
                    'patternId': ov.patternId,
                    'formulaJson': jsonEncode(ov.toJson()),
                    'updatedAt': ov.updatedAt.toUtc().toIso8601String(),
                  })
              .toList(),
          'customSystems': customSystems
              .map((s) => {
                    'id': s.id,
                    'categoryId': s.categoryId,
                    'brandId': s.brandId,
                    'brandTitle': s.brandTitle,
                    'priceBrandKey': s.priceBrandKey,
                    'systemTitle': s.systemTitle,
                    'patternTitle': s.patternTitle,
                    'patternSubtitle': s.patternSubtitle,
                    'tableMode': s.tableMode.name,
                    'auxType': s.auxType.name,
                    'auxLabel': s.auxLabel,
                    'formulaJson': jsonEncode(s.formulaTable.toJson()),
                    'enabled': s.enabled,
                    'updatedAt': s.updatedAt.toUtc().toIso8601String(),
                  })
              .toList(),
          'priceOverrides': priceOverridesPush,
          'contacts': pendingContacts.map((c) => c.toCloudJson()).toList(),
          'documents': pendingDocs.map((d) => d.toCloudJson()).toList(),
          'employees': pendingEmps.map((e) => e.toCloudJson()).toList(),
          'payrollRuns': pendingPayrollRuns.map((r) => r.toJson()).toList(),
          'expenses': pendingExps.map((e) => e.toCloudJson()).toList(),
          'whtCerts': pendingWhts.map((w) => w.toCloudJson()).toList(),
        },
      };

      final resp = await transport.postJson(
        Uri.parse('${session.serverUrl}/api/sync/bundle'),
        payload,
        headers: {'Authorization': 'Bearer ${session.token}'},
      );

      if (resp.statusCode == 401) {
        await db.saveCloudSession(null);
        await db.saveLastSyncedAt(null);
        await db.purgeSyncedErpCache();
        await refreshStateFromLocal();
        return const CloudSyncResult(
          ok: false,
          message: 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบใหม่อีกครั้ง',
        );
      }

      if (resp.statusCode != 200) {
        await refreshStateFromLocal();
        return CloudSyncResult(
          ok: false,
          message: 'เซิร์ฟเวอร์ตอบกลับผิดพลาด (HTTP ${resp.statusCode})',
        );
      }

      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final serverTime = decoded['serverTime'] as String? ?? DateTime.now().toUtc().toIso8601String();
      final delta = decoded['delta'] as Map<String, dynamic>? ?? {};
      final rekeyedNumbers = (decoded['rekeyedNumbers'] as Map<String, dynamic>?) ?? const {};

      // Mark pushed records as synced (strictly gated by RBAC so skipped items stay pending!)
      for (final p in pendingProjects) {
        await db.markProjectSynced(p['localId'] as int, p['cloudId'] as String);
      }
      await db.purgeSyncedDeletedProjects();
      if (session.canAccessOffice && priceOverridesPush.isNotEmpty) {
        await db.clearDirtyPriceKeys();
      }
      if (session.canAccessOffice) {
        for (final c in pendingContacts) {
          await db.upsertErpContact(ErpContactModel.fromCloudJson(c.toCloudJson()));
        }
        for (final d in pendingDocs) {
          await db.upsertErpDocument(ErpDocumentModel.fromCloudJson(d.toCloudJson()));
        }
        for (final e in pendingExps) {
          await db.upsertErpExpense(ErpExpenseModel.fromCloudJson(e.toCloudJson()));
        }
        for (final w in pendingWhts) {
          await db.upsertErpWhtCert(ErpWhtCertModel.fromCloudJson(w.toCloudJson()));
        }
      }
      if (session.canAccessPayroll) {
        for (final e in pendingEmps) {
          await db.upsertErpEmployee(ErpEmployeeModel.fromCloudJson(e.toCloudJson()));
        }
        for (final r in pendingPayrollRuns) {
          await db.upsertErpPayrollRun(ErpPayrollRunModel.fromCloudJson(r.toJson()));
        }
      }

      // Apply Company Profile -> ShopInfo + BinPacker endTrimMm (persisted to ShopSelectionDefaults)
      final company = decoded['company'] as Map<String, dynamic>?;
      if (company != null) {
        final curShop = await db.getShopInfo();
        await db.saveShopInfo(ShopInfo(
          shopName: (company['nameTh'] as String?)?.isNotEmpty == true
              ? company['nameTh'] as String
              : curShop.shopName,
          defaultDocTitle: curShop.defaultDocTitle,
          proposerName: curShop.proposerName,
          address: (company['addressTh'] as String?) ?? curShop.address,
          phone: (company['phone'] as String?) ?? curShop.phone,
          email: (company['email'] as String?) ?? curShop.email,
          taxId: (company['taxId'] as String?) ?? curShop.taxId,
          logoPath: curShop.logoPath,
        ));
        final endTrim = (company['endTrimMm'] as num?)?.toInt();
        if (endTrim != null && endTrim >= 0 && endTrim <= 150) {
          final curDefs = await db.getShopSelectionDefaults();
          if (curDefs.endTrimAllowanceMm != endTrim) {
            await db.saveShopSelectionDefaults(
              curDefs.copyWith(endTrimAllowanceMm: endTrim),
            );
          }
          BinPacker.activeEndTrimAllowanceMm = endTrim;
        }
      }

      int pulled = 0;

      // Apply Cloud Projects
      for (final raw in (delta['projects'] as List<dynamic>? ?? const [])) {
        await db.applyCloudProjectDelta(raw as Map<String, dynamic>);
        pulled++;
      }

      // Apply Cloud Formula Overrides (from PC Formula Studio!)
      for (final raw in (delta['formulaOverrides'] as List<dynamic>? ?? const [])) {
        final m = raw as Map<String, dynamic>;
        final patternId = m['patternId'] as String? ?? '';
        if (patternId.isEmpty) continue;
        if (m['deletedAt'] != null) {
          await db.deleteFormulaOverride(patternId);
        } else {
          try {
            final parsed = jsonDecode(m['formulaJson'] as String) as Map<String, dynamic>;
            final ov = PatternFormulaOverride.fromJson(
              parsed.containsKey('formulaTable')
                  ? parsed
                  : {
                      'patternId': patternId,
                      'formulaTable': parsed,
                      'updatedAt': m['updatedAt'] ?? serverTime,
                    },
            );
            await db.saveFormulaOverride(ov);
            pulled++;
          } catch (_) {}
        }
      }

      // Apply Cloud Custom Systems (from PC Formula Studio!)
      for (final raw in (delta['customSystems'] as List<dynamic>? ?? const [])) {
        final m = raw as Map<String, dynamic>;
        final sysId = m['id'] as String? ?? '';
        if (sysId.isEmpty) continue;
        if (m['deletedAt'] != null) {
          await db.deleteCustomProfileSystem(sysId);
        } else {
          try {
            final ftMap = jsonDecode(m['formulaJson'] as String) as Map<String, dynamic>;
            final sys = CustomProfileSystem.fromJson({
              'id': sysId,
              'categoryId': m['categoryId'] ?? 'custom',
              'brandId': m['brandId'] ?? 'custom',
              'brandTitle': m['brandTitle'] ?? 'Custom',
              'priceBrandKey': m['priceBrandKey'] ?? 'CUSTOM',
              'systemTitle': m['systemTitle'] ?? 'ระบบกำหนดเอง',
              'patternTitle': m['patternTitle'] ?? 'รูปแบบกำหนดเอง',
              'patternSubtitle': m['patternSubtitle'] ?? '',
              'tableMode': m['tableMode'] ?? 'standardMultiRow',
              'auxType': m['auxType'] ?? 'none',
              'auxLabel': m['auxLabel'],
              'formulaTable': ftMap.containsKey('formulaTable') ? ftMap['formulaTable'] : ftMap,
              'enabled': m['enabled'] ?? true,
              'createdAt': m['createdAt'] ?? serverTime,
              'updatedAt': m['updatedAt'] ?? serverTime,
            });
            await db.upsertCustomProfileSystem(sys);
            pulled++;
          } catch (_) {}
        }
      }

      // Refresh in-memory SeedRepository caches so formula overrides & custom systems apply immediately
      await SeedRepository.instance.reloadFormulaOverrides();
      await SeedRepository.instance.reloadCustomSystems();

      // Apply Cloud Price Overrides (from PC Web /erp/prices or other devices!)
      for (final raw in (delta['priceOverrides'] as List<dynamic>? ?? const [])) {
        final m = raw as Map<String, dynamic>;
        final key = m['key'] as String? ?? '';
        final kind = (m['kind'] as String? ?? 'PROFILE').toUpperCase();
        final rowUpd = m['updatedAt'] as String? ?? serverTime;
        if (key.isEmpty) continue;
        try {
          if (m['deletedAt'] != null) {
            final idx = key.indexOf('::');
            final innerKey = idx >= 0 ? key.substring(idx + 2) : key;
            if (kind == 'PROFILE') {
              await db.deleteCustomPrice(innerKey, markDirty: false);
            } else {
              await db.deleteCustomMaterialRate(innerKey, markDirty: false);
            }
            pulled++;
          } else {
            final payloadObj = jsonDecode(m['payloadJson'] as String) as Map<String, dynamic>;
            if (kind == 'PROFILE') {
              await db.upsertCustomPrice(
                CustomPriceOverride.fromJson(payloadObj),
                updatedAt: rowUpd,
                markDirty: false,
              );
            } else {
              await db.upsertCustomMaterialRate(
                CustomMaterialRateOverride.fromJson(payloadObj),
                updatedAt: rowUpd,
                markDirty: false,
              );
            }
            pulled++;
          }
        } catch (_) {}
      }

      // Apply ERP Entities
      for (final raw in (delta['contacts'] as List<dynamic>? ?? const [])) {
        await db.upsertErpContact(ErpContactModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }
      for (final raw in (delta['documents'] as List<dynamic>? ?? const [])) {
        await db.upsertErpDocument(ErpDocumentModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }
      for (final raw in (delta['employees'] as List<dynamic>? ?? const [])) {
        await db.upsertErpEmployee(ErpEmployeeModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }
      for (final raw in (delta['payrollRuns'] as List<dynamic>? ?? const [])) {
        await db.upsertErpPayrollRun(ErpPayrollRunModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }
      for (final raw in (delta['expenses'] as List<dynamic>? ?? const [])) {
        await db.upsertErpExpense(ErpExpenseModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }
      for (final raw in (delta['whtCerts'] as List<dynamic>? ?? const [])) {
        await db.upsertErpWhtCert(ErpWhtCertModel.fromCloudJson(raw as Map<String, dynamic>));
        pulled++;
      }

      await db.saveLastSyncedAt(serverTime);
      await refreshStateFromLocal();

      final pushedTotal = projMutations.length +
          priceOverridesPush.length +
          pendingContacts.length +
          pendingDocs.length +
          pendingEmps.length +
          pendingPayrollRuns.length +
          pendingExps.length +
          pendingWhts.length;

      final rekeyNote = rekeyedNumbers.isNotEmpty
          ? ' • จัดเลขที่ใหม่อัตโนมัติ ${rekeyedNumbers.length} รายการ'
          : '';

      return CloudSyncResult(
        ok: true,
        message: 'ซิงค์สำเร็จ (ส่งขึ้น $pushedTotal · รับเข้า $pulled รายการ$rekeyNote)',
        pushedCount: pushedTotal,
        pulledCount: pulled,
      );
    } catch (e) {
      final pending = await AppDatabase.instance.countPendingSyncItems();
      state.value = CloudSyncState(
        loggedIn: true,
        syncing: false,
        userDisplayName: session.displayName,
        userRole: session.role,
        lastSyncedAt: prev.lastSyncedAt,
        pendingCount: pending,
        lastError: 'ออฟไลน์ ($e)',
      );
      return const CloudSyncResult(
        ok: false,
        message: 'ไม่มีสัญญาณอินเทอร์เน็ต — ข้อมูลเก็บในเครื่องเรียบร้อย จะซิงค์เมื่อออนไลน์',
      );
    }
  }
}
