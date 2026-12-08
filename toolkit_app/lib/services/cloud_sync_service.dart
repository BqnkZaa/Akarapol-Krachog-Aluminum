import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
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
  DartIoCloudTransport({this.timeout = const Duration(seconds: 45)});

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..autoUncompress = true;
    try {
      final rawBytes = utf8.encode(jsonEncode(body));
      final explicitGzip = headers?.entries.any(
            (e) =>
                e.key.toLowerCase() == 'x-compress-request' &&
                e.value.toLowerCase() == 'gzip',
          ) ??
          false;
      final shouldGzip = explicitGzip ||
          (uri.path.endsWith('/api/sync/bundle') && rawBytes.length > 16384);
      final wireBytes = shouldGzip ? gzip.encode(rawBytes) : rawBytes;

      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
      headers?.forEach((k, v) {
        if (k.toLowerCase() == 'x-compress-request') return;
        req.headers.set(k, v);
      });
      if (shouldGzip) {
        req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      }
      req.contentLength = wireBytes.length;
      req.add(wireBytes);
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
  final String? progressMessage;

  const CloudSyncState({
    this.loggedIn = false,
    this.syncing = false,
    this.userDisplayName,
    this.userRole,
    this.lastSyncedAt,
    this.pendingCount = 0,
    this.lastError,
    this.progressMessage,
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

class _PushChunk {
  final List<Map<String, dynamic>> pendingProjects;
  final List<Map<String, dynamic>> projMutations;
  final List<Map<String, dynamic>> formulaOverrides;
  final List<Map<String, dynamic>> customSystems;
  final List<Map<String, dynamic>> priceOverrides;
  final Map<String, double>? companyProfileDiscounts;
  final List<ErpContactModel> contacts;
  final List<ErpDocumentModel> documents;
  final List<ErpEmployeeModel> employees;
  final List<ErpPayrollRunModel> payrollRuns;
  final List<ErpExpenseModel> expenses;
  final List<ErpWhtCertModel> whtCerts;
  final List<ErpInventoryItemModel> inventoryItems;
  final List<ErpStockTxnModel> stockTransactions;
  final int estimatedBytes;

  const _PushChunk({
    this.pendingProjects = const [],
    this.projMutations = const [],
    this.formulaOverrides = const [],
    this.customSystems = const [],
    this.priceOverrides = const [],
    this.companyProfileDiscounts,
    this.contacts = const [],
    this.documents = const [],
    this.employees = const [],
    this.payrollRuns = const [],
    this.expenses = const [],
    this.whtCerts = const [],
    this.inventoryItems = const [],
    this.stockTransactions = const [],
    this.estimatedBytes = 0,
  });

  bool get isEmpty =>
      projMutations.isEmpty &&
      formulaOverrides.isEmpty &&
      customSystems.isEmpty &&
      priceOverrides.isEmpty &&
      companyProfileDiscounts == null &&
      contacts.isEmpty &&
      documents.isEmpty &&
      employees.isEmpty &&
      payrollRuns.isEmpty &&
      expenses.isEmpty &&
      whtCerts.isEmpty &&
      inventoryItems.isEmpty &&
      stockTransactions.isEmpty;

  Map<String, dynamic> toMutationsMap() => {
        'projects': projMutations,
        'formulaOverrides': formulaOverrides,
        'customSystems': customSystems,
        'priceOverrides': priceOverrides,
        if (companyProfileDiscounts != null)
          'companyProfileDiscounts': companyProfileDiscounts,
        'contacts': contacts.map((c) => c.toCloudJson()).toList(),
        'documents': documents.map((d) => d.toCloudJson()).toList(),
        'employees': employees.map((e) => e.toCloudJson()).toList(),
        'payrollRuns': payrollRuns.map((r) => r.toJson()).toList(),
        'expenses': expenses.map((e) => e.toCloudJson()).toList(),
        'whtCerts': whtCerts.map((w) => w.toCloudJson()).toList(),
        'inventoryItems': inventoryItems.map((i) => i.toCloudJson()).toList(),
        'stockTransactions': stockTransactions.map((t) => t.toCloudJson()).toList(),
      };
}

class CloudSyncService {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  static const int maxPushChunkBytes = 600000;
  static const int maxProjectsPerChunk = 3;
  static const int maxPullPages = 100;
  static const int _chunkEnvelopeOverheadBytes = 512;

  CloudHttpTransport transport = DartIoCloudTransport();
  final ValueNotifier<CloudSyncState> state = ValueNotifier(const CloudSyncState());
  Future<CloudSyncResult>? _inFlightSync;

  static Map<String, dynamic> _emptyMutationsMap() => {
        'projects': const <Map<String, dynamic>>[],
        'formulaOverrides': const <Map<String, dynamic>>[],
        'customSystems': const <Map<String, dynamic>>[],
        'priceOverrides': const <Map<String, dynamic>>[],
        'contacts': const <Map<String, dynamic>>[],
        'documents': const <Map<String, dynamic>>[],
        'employees': const <Map<String, dynamic>>[],
        'payrollRuns': const <Map<String, dynamic>>[],
        'expenses': const <Map<String, dynamic>>[],
        'whtCerts': const <Map<String, dynamic>>[],
        'inventoryItems': const <Map<String, dynamic>>[],
        'stockTransactions': const <Map<String, dynamic>>[],
      };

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

  List<_PushChunk> _buildPushChunks({
    required String? since,
    required List<Map<String, dynamic>> pendingProjects,
    required List<Map<String, dynamic>> projMutations,
    required List<Map<String, dynamic>> formulaOverrides,
    required List<Map<String, dynamic>> customSystems,
    required List<Map<String, dynamic>> priceOverrides,
    Map<String, double>? companyProfileDiscounts,
    required List<ErpContactModel> pendingContacts,
    required List<ErpDocumentModel> pendingDocs,
    required List<ErpEmployeeModel> pendingEmps,
    required List<ErpPayrollRunModel> pendingPayrollRuns,
    required List<ErpExpenseModel> pendingExps,
    required List<ErpWhtCertModel> pendingWhts,
    required List<ErpInventoryItemModel> pendingInventoryItems,
    required List<ErpStockTxnModel> pendingStockTxns,
  }) {
    final hasAny = projMutations.isNotEmpty ||
        formulaOverrides.isNotEmpty ||
        customSystems.isNotEmpty ||
        priceOverrides.isNotEmpty ||
        companyProfileDiscounts != null ||
        pendingContacts.isNotEmpty ||
        pendingDocs.isNotEmpty ||
        pendingEmps.isNotEmpty ||
        pendingPayrollRuns.isNotEmpty ||
        pendingExps.isNotEmpty ||
        pendingWhts.isNotEmpty ||
        pendingInventoryItems.isNotEmpty ||
        pendingStockTxns.isNotEmpty;
    if (!hasAny) return const [];

    // Fast path check: if projects <= maxProjectsPerChunk and full payload <= maxPushChunkBytes,
    // keep everything in 1 single combined chunk for a single-roundtrip push+pull.
    if (projMutations.length <= maxProjectsPerChunk) {
      final combined = _PushChunk(
        pendingProjects: pendingProjects,
        projMutations: projMutations,
        formulaOverrides: formulaOverrides,
        customSystems: customSystems,
        priceOverrides: priceOverrides,
        companyProfileDiscounts: companyProfileDiscounts,
        contacts: pendingContacts,
        documents: pendingDocs,
        employees: pendingEmps,
        payrollRuns: pendingPayrollRuns,
        expenses: pendingExps,
        whtCerts: pendingWhts,
        inventoryItems: pendingInventoryItems,
        stockTransactions: pendingStockTxns,
      );
      final combinedBytes = utf8.encode(jsonEncode({
        'since': since,
        'mutations': combined.toMutationsMap(),
      })).length;
      if (combinedBytes <= maxPushChunkBytes) {
        return [
          _PushChunk(
            pendingProjects: pendingProjects,
            projMutations: projMutations,
            formulaOverrides: formulaOverrides,
            customSystems: customSystems,
            priceOverrides: priceOverrides,
            companyProfileDiscounts: companyProfileDiscounts,
            contacts: pendingContacts,
            documents: pendingDocs,
            employees: pendingEmps,
            payrollRuns: pendingPayrollRuns,
            expenses: pendingExps,
            whtCerts: pendingWhts,
            inventoryItems: pendingInventoryItems,
            stockTransactions: pendingStockTxns,
            estimatedBytes: combinedBytes,
          ),
        ];
      }
    }

    final chunks = <_PushChunk>[];

    // 1. Partition projects into safe chunks (<= maxProjectsPerChunk AND <= maxPushChunkBytes)
    if (projMutations.isNotEmpty) {
      var curRaw = <Map<String, dynamic>>[];
      var curMuts = <Map<String, dynamic>>[];
      var curBytes = _chunkEnvelopeOverheadBytes;

      for (int i = 0; i < projMutations.length; i++) {
        final mut = projMutations[i];
        final raw = pendingProjects[i];
        final itemBytes = utf8.encode(jsonEncode(mut)).length + 2;

        if (curMuts.isNotEmpty &&
            (curMuts.length >= maxProjectsPerChunk ||
                curBytes + itemBytes > maxPushChunkBytes)) {
          chunks.add(_PushChunk(
            pendingProjects: curRaw,
            projMutations: curMuts,
            estimatedBytes: curBytes,
          ));
          curRaw = <Map<String, dynamic>>[];
          curMuts = <Map<String, dynamic>>[];
          curBytes = _chunkEnvelopeOverheadBytes;
        }
        curRaw.add(raw);
        curMuts.add(mut);
        curBytes += itemBytes;
      }
      if (curMuts.isNotEmpty) {
        chunks.add(_PushChunk(
          pendingProjects: curRaw,
          projMutations: curMuts,
          estimatedBytes: curBytes,
        ));
      }
    }

    // 2. Partition all non-project mutations into byte-budgeted chunks (dependency-safe order)
    var curFormulas = <Map<String, dynamic>>[];
    var curCustomSys = <Map<String, dynamic>>[];
    var curPrices = <Map<String, dynamic>>[];
    Map<String, double>? curDiscounts = companyProfileDiscounts;
    var curContacts = <ErpContactModel>[];
    var curDocs = <ErpDocumentModel>[];
    var curEmps = <ErpEmployeeModel>[];
    var curRuns = <ErpPayrollRunModel>[];
    var curExps = <ErpExpenseModel>[];
    var curWhts = <ErpWhtCertModel>[];
    var curInvItems = <ErpInventoryItemModel>[];
    var curStockTxns = <ErpStockTxnModel>[];
    var otherBytes = _chunkEnvelopeOverheadBytes +
        (curDiscounts != null
            ? utf8.encode(jsonEncode(curDiscounts)).length + 32
            : 0);

    bool otherHasData() =>
        curFormulas.isNotEmpty ||
        curCustomSys.isNotEmpty ||
        curPrices.isNotEmpty ||
        curDiscounts != null ||
        curContacts.isNotEmpty ||
        curDocs.isNotEmpty ||
        curEmps.isNotEmpty ||
        curRuns.isNotEmpty ||
        curExps.isNotEmpty ||
        curWhts.isNotEmpty ||
        curInvItems.isNotEmpty ||
        curStockTxns.isNotEmpty;

    void flushOtherChunk() {
      if (!otherHasData()) return;
      chunks.add(_PushChunk(
        formulaOverrides: curFormulas,
        customSystems: curCustomSys,
        priceOverrides: curPrices,
        companyProfileDiscounts: curDiscounts,
        contacts: curContacts,
        documents: curDocs,
        employees: curEmps,
        payrollRuns: curRuns,
        expenses: curExps,
        whtCerts: curWhts,
        inventoryItems: curInvItems,
        stockTransactions: curStockTxns,
        estimatedBytes: otherBytes,
      ));
      curFormulas = <Map<String, dynamic>>[];
      curCustomSys = <Map<String, dynamic>>[];
      curPrices = <Map<String, dynamic>>[];
      curDiscounts = null;
      curContacts = <ErpContactModel>[];
      curDocs = <ErpDocumentModel>[];
      curEmps = <ErpEmployeeModel>[];
      curRuns = <ErpPayrollRunModel>[];
      curExps = <ErpExpenseModel>[];
      curWhts = <ErpWhtCertModel>[];
      curInvItems = <ErpInventoryItemModel>[];
      curStockTxns = <ErpStockTxnModel>[];
      otherBytes = _chunkEnvelopeOverheadBytes;
    }

    void addWithBudget<T>(
      List<T> source,
      Object? Function(T item) toJsonObj,
      void Function(T item) appendToCurrent,
    ) {
      for (final item in source) {
        final itemBytes = utf8.encode(jsonEncode(toJsonObj(item))).length + 2;
        if (otherHasData() && otherBytes + itemBytes > maxPushChunkBytes) {
          flushOtherChunk();
        }
        appendToCurrent(item);
        otherBytes += itemBytes;
      }
    }

    addWithBudget(formulaOverrides, (e) => e, (e) => curFormulas.add(e));
    addWithBudget(customSystems, (e) => e, (e) => curCustomSys.add(e));
    addWithBudget(priceOverrides, (e) => e, (e) => curPrices.add(e));
    addWithBudget(pendingContacts, (e) => e.toCloudJson(), (e) => curContacts.add(e));
    addWithBudget(pendingEmps, (e) => e.toCloudJson(), (e) => curEmps.add(e));
    addWithBudget(pendingDocs, (e) => e.toCloudJson(), (e) => curDocs.add(e));
    addWithBudget(pendingPayrollRuns, (e) => e.toJson(), (e) => curRuns.add(e));
    addWithBudget(pendingExps, (e) => e.toCloudJson(), (e) => curExps.add(e));
    addWithBudget(pendingWhts, (e) => e.toCloudJson(), (e) => curWhts.add(e));
    addWithBudget(pendingInventoryItems, (e) => e.toCloudJson(), (e) => curInvItems.add(e));
    addWithBudget(pendingStockTxns, (e) => e.toCloudJson(), (e) => curStockTxns.add(e));
    flushOtherChunk();

    return chunks;
  }

  Future<void> _markChunkSynced(
    AppDatabase db,
    CloudSession session,
    _PushChunk chunk,
  ) async {
    if (chunk.pendingProjects.isNotEmpty) {
      for (final p in chunk.pendingProjects) {
        await db.markProjectSynced(p['localId'] as int, p['cloudId'] as String);
      }
      await db.purgeSyncedDeletedProjects();
    }
    if (session.canAccessOffice && chunk.priceOverrides.isNotEmpty) {
      final pushedKeys = chunk.priceOverrides
          .map((e) => e['key'] as String? ?? '')
          .where((k) => k.isNotEmpty)
          .toList();
      if (pushedKeys.isNotEmpty) {
        await db.removeDirtyPriceKeys(pushedKeys);
      }
    }
    if (session.canAccessOffice && chunk.companyProfileDiscounts != null) {
      await db.markCompanyDiscountsDirty(false);
    }
    if (session.canAccessOffice) {
      for (final c in chunk.contacts) {
        await db.upsertErpContact(ErpContactModel.fromCloudJson(c.toCloudJson()));
      }
      for (final d in chunk.documents) {
        await db.upsertErpDocument(ErpDocumentModel.fromCloudJson(d.toCloudJson()));
      }
      for (final e in chunk.expenses) {
        await db.upsertErpExpense(ErpExpenseModel.fromCloudJson(e.toCloudJson()));
      }
      for (final w in chunk.whtCerts) {
        await db.upsertErpWhtCert(ErpWhtCertModel.fromCloudJson(w.toCloudJson()));
      }
      for (final inv in chunk.inventoryItems) {
        await db.upsertErpInventoryItem(
          ErpInventoryItemModel.fromCloudJson(inv.toCloudJson(), syncStatus: 'synced'),
        );
      }
    }
    for (final stk in chunk.stockTransactions) {
      await db.upsertErpStockTransaction(
        ErpStockTxnModel.fromCloudJson(stk.toCloudJson(), syncStatus: 'synced'),
      );
    }
    if (session.canAccessPayroll) {
      for (final e in chunk.employees) {
        await db.upsertErpEmployee(ErpEmployeeModel.fromCloudJson(e.toCloudJson()));
      }
      for (final r in chunk.payrollRuns) {
        await db.upsertErpPayrollRun(ErpPayrollRunModel.fromCloudJson(r.toJson()));
      }
    }
  }

  Future<CloudSyncResult> _handleUnauthorized(AppDatabase db) async {
    await db.saveCloudSession(null);
    await db.saveLastSyncedAt(null);
    await db.purgeSyncedErpCache();
    final pending = await db.countPendingSyncItems();
    const msg = 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบใหม่อีกครั้ง';
    state.value = CloudSyncState(
      loggedIn: false,
      syncing: false,
      pendingCount: pending,
      lastError: msg,
    );
    return const CloudSyncResult(ok: false, message: msg);
  }

  Future<CloudSyncResult> _handleHttpError(
    AppDatabase db,
    CloudSession session,
    int statusCode,
  ) async {
    final msg = statusCode == 413
        ? 'ข้อมูลมีขนาดใหญ่เกินขีดจำกัดเซิร์ฟเวอร์ (HTTP 413) กรุณาอัปเดตแอปเวอร์ชันล่าสุดแล้วลองซิงค์ใหม่'
        : 'เซิร์ฟเวอร์ตอบกลับผิดพลาด (HTTP $statusCode)';
    final lastSynced = await db.getLastSyncedAt();
    final pending = await db.countPendingSyncItems();
    state.value = CloudSyncState(
      loggedIn: true,
      syncing: false,
      userDisplayName: session.displayName,
      userRole: session.role,
      lastSyncedAt: lastSynced,
      pendingCount: pending,
      lastError: msg,
    );
    return CloudSyncResult(ok: false, message: msg);
  }

  Future<void> _applyCompanyProfile(
    AppDatabase db,
    Map<String, dynamic> company,
  ) async {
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
    final hasValidTrim = endTrim != null && endTrim >= 0 && endTrim <= 150;
    final rawDiscounts = company['profileDiscountsJson'];
    final hasValidDiscounts = rawDiscounts is Map ||
        (rawDiscounts is String && rawDiscounts.trim().startsWith('{'));
    final parsedDiscounts = hasValidDiscounts
        ? ShopSelectionDefaults.normalizeBrandProfileDiscounts(rawDiscounts)
        : null;

    if (hasValidTrim || parsedDiscounts != null) {
      final curDefs = await db.getShopSelectionDefaults();
      final nextDefs = curDefs.copyWith(
        endTrimAllowanceMm: hasValidTrim ? endTrim : null,
        brandProfileDiscounts: parsedDiscounts,
      );
      await db.saveShopSelectionDefaults(nextDefs);
      if (hasValidTrim) {
        BinPacker.activeEndTrimAllowanceMm = endTrim;
      }
      if (parsedDiscounts != null) {
        PricingEngine.activeBrandProfileDiscounts = parsedDiscounts;
      }
    }
  }

  Future<int> _applyDelta(
    AppDatabase db,
    Map<String, dynamic> delta,
    String serverTime,
  ) async {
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
          final rawFormula = m['formulaJson'];
          final parsed = rawFormula is Map
              ? Map<String, dynamic>.from(rawFormula)
              : jsonDecode(rawFormula as String) as Map<String, dynamic>;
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
          final rawFt = m['formulaJson'];
          final ftMap = rawFt is Map
              ? Map<String, dynamic>.from(rawFt)
              : jsonDecode(rawFt as String) as Map<String, dynamic>;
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
          final rawPayload = m['payloadJson'];
          final payloadObj = rawPayload is Map
              ? Map<String, dynamic>.from(rawPayload)
              : jsonDecode(rawPayload as String) as Map<String, dynamic>;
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
    // Phase 3 v0.3.0 Hardware Inventory & Stock Ledger (authoritative server balances)
    for (final raw in (delta['inventoryItems'] as List<dynamic>? ?? const [])) {
      await db.upsertErpInventoryItem(
        ErpInventoryItemModel.fromCloudJson(
          raw as Map<String, dynamic>,
          syncStatus: 'synced',
        ),
      );
      pulled++;
    }
    for (final raw in (delta['stockTransactions'] as List<dynamic>? ?? const [])) {
      await db.upsertErpStockTransaction(
        ErpStockTxnModel.fromCloudJson(
          raw as Map<String, dynamic>,
          syncStatus: 'synced',
        ),
      );
      pulled++;
    }

    return pulled;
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
      final pendingInventoryItems = session.canAccessOffice
          ? (await db.listErpInventoryItems(includeDeleted: true))
              .where((i) => i.syncStatus != 'synced')
              .toList()
          : <ErpInventoryItemModel>[];
      final allPendingStockTxns = await db.listPendingStockTransactions();
      final pendingStockTxns = session.canAccessOffice
          ? allPendingStockTxns
          : allPendingStockTxns
              .where((t) => t.txnType == 'OUT' || t.txnType == 'RETURN')
              .toList();

      // Build project payloads with exact cost calculation so PC Web sees costs immediately
      final shopDefs = await db.getShopSelectionDefaults();
      final activeDiscounts = PricingEngine.activeBrandProfileDiscounts;
      final customPriceOv = await db.getAllCustomPrices();
      final matRateOv = await db.getAllCustomMaterialRates();
      final markupDefaults = await db.getPricingMarkupDefaults();
      final projMutations = <Map<String, dynamic>>[];
      for (final p in pendingProjects) {
        final items = p['items'] as List<SavedProjectItem>;
        final localId = p['localId'] as int;
        final savedCfg = await db.getProjectPricingConfig(localId);
        final profitPct = savedCfg?.profitPercent ?? markupDefaults.profitPercent;
        final laborMode = savedCfg?.laborMode ?? markupDefaults.laborMode;
        final laborRate = savedCfg?.laborRate ?? markupDefaults.laborRate;
        final profitBaseMode = savedCfg?.profitBaseMode ?? markupDefaults.profitBaseMode;
        final useItemOwnSpecs = savedCfg?.useItemOwnMaterialSpecs ?? true;

        double matCost = 0;
        double glassCost = 0;
        double hwCost = 0;
        double laborCost = laborMode == LaborCostMode.flatBaht ? laborRate : 0;
        double sellingSub = 0;
        List<ProjectItemPricingBreakdown> breakdowns = const [];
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
              useItemOwnMaterialSpecs: useItemOwnSpecs,
              laborMode: laborMode,
              laborRate: laborRate,
              profitPercent: profitPct,
              profitBaseMode: profitBaseMode,
              brandProfileDiscounts: activeDiscounts,
            );
            breakdowns = PricingEngine.evaluateProjectBreakdown(
              items: items,
              projectSummary: summary,
              ormCatalog: SeedRepository.instance.allCatalogPrices,
              customOverrides: customPriceOv,
              glassCatalog: SeedRepository.instance.glassRates,
              hardwareCatalog: SeedRepository.instance.hardwareRates,
              materialOverrides: matRateOv,
              useItemOwnMaterialSpecs: useItemOwnSpecs,
              brandProfileDiscounts: activeDiscounts,
            );
            matCost = summary.aluminumCost;
            glassCost = summary.glassCost;
            hwCost = summary.hardwareCost;
            laborCost = summary.laborCost;
            sellingSub = summary.suggestedSellingPrice;
          }
        } catch (_) {}

        final grandTotal = sellingSub * 1.07;

        // Send itemsJson as a structured JSON List with full specs, pattern imageUrl & per-item breakdown
        final structuredItems = List.generate(items.length, (i) {
          final it = items[i];
          final b = i < breakdowns.length ? breakdowns[i] : null;
          final rawAsset = AluproImageRegistry.instance
                  .resolvePatternAsset(it.patternId)
                  ?.trim() ??
              '';
          final imageUrl = rawAsset.startsWith('/assets/')
              ? rawAsset
              : (rawAsset.startsWith('assets/') ? '/$rawAsset' : '');

          return {
            'refCode': it.refCode,
            'installLocation': it.installLocation,
            'brandTitle': it.brandTitle,
            'priceBrandKey': it.priceBrandKey,
            'systemTitle': it.systemTitle,
            'patternId': it.patternId,
            'patternTitle': it.patternTitle,
            'specTitle': QuotationSpecFormatter.formatLineTitle(it, i + 1),
            'specSubtitle':
                QuotationSpecFormatter.buildItemSpecSubtitleForProject(
              item: it,
              pricingConfig: savedCfg,
            ),
            'sizeSummary': QuotationSpecFormatter.formatQuotationSize(it),
            'imageUrl': imageUrl,
            'totalUnits': b?.totalUnits ?? (it.totalUnits > 0 ? it.totalUnits : 1),
            'openingAreaSqM':
                b?.openingAreaSqM ?? PricingEngine.round2(it.totalOpeningAreaSqM),
            'allocatedMaterialCost': b?.allocatedMaterialCost ?? 0.0,
            'laborCost': b?.laborCost ?? 0.0,
            'unitSellingPrice': b?.unitSellingPrice ?? 0.0,
            'sellingPrice': b?.suggestedTotalPrice ?? 0.0,
            'sizeRows': it.sizeRows.map((s) => s.toJson()).toList(),
            'fullItem': it.toMap(),
          };
        });

        final pricingCfgMap = <String, dynamic>{
          if (savedCfg != null) ...savedCfg.toJson(),
          'profitBaseMode': profitBaseMode == ProfitBaseMode.materialAndLabor
              ? 'materialPlusLabor'
              : 'materialOnly',
          'brandProfileDiscounts': activeDiscounts,
        };

        projMutations.add({
          'id': p['cloudId'],
          'name': p['name'],
          'note': p['note'],
          'itemsJson': structuredItems,
          'pricingConfigJson': jsonEncode(pricingCfgMap),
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

      // Include local formula overrides, custom systems, price overrides & dealer discounts on push if office/owner
      final formulaOverridesMap = session.canAccessOffice
          ? await db.getAllFormulaOverrides()
          : <String, PatternFormulaOverride>{};
      final customSystems = session.canAccessOffice
          ? await db.listCustomProfileSystems()
          : <CustomProfileSystem>[];
      final priceOverridesPush = session.canAccessOffice
          ? await db.listPriceOverridesForSync(sinceIso: since)
          : <Map<String, dynamic>>[];
      final companyDiscountsPush =
          (session.canAccessOffice && await db.isCompanyDiscountsDirty())
              ? shopDefs.brandProfileDiscounts
              : null;

      final formulaMutations = formulaOverridesMap.values
          .map((ov) => {
                'patternId': ov.patternId,
                'formulaJson': jsonEncode(ov.toJson()),
                'updatedAt': ov.updatedAt.toUtc().toIso8601String(),
              })
          .toList();
      final customSystemMutations = customSystems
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
          .toList();

      final pushChunks = _buildPushChunks(
        since: since,
        pendingProjects: pendingProjects,
        projMutations: projMutations,
        formulaOverrides: formulaMutations,
        customSystems: customSystemMutations,
        priceOverrides: priceOverridesPush,
        companyProfileDiscounts: companyDiscountsPush,
        pendingContacts: pendingContacts,
        pendingDocs: pendingDocs,
        pendingEmps: pendingEmps,
        pendingPayrollRuns: pendingPayrollRuns,
        pendingExps: pendingExps,
        pendingWhts: pendingWhts,
        pendingInventoryItems: pendingInventoryItems,
        pendingStockTxns: pendingStockTxns,
      );

      final bundleUri = Uri.parse('${session.serverUrl}/api/sync/bundle');
      final authHeaders = {'Authorization': 'Bearer ${session.token}'};
      final appliedProjectIds = <String>{};
      final rekeyedNumbers = <String, dynamic>{};

      // Fast single-roundtrip path when <= 1 small chunk (keeps 1 HTTP call for everyday syncs)
      final useFastSingleRoundtrip = pushChunks.length == 1 &&
          pushChunks.first.estimatedBytes <= maxPushChunkBytes;

      // ─── PHASE 1: CHUNKED PUSH (`pushOnly: true` + immediate SQLite checkpoint) ───
      if (!useFastSingleRoundtrip && pushChunks.isNotEmpty) {
        final totalBatches = pushChunks.length;
        for (int i = 0; i < totalBatches; i++) {
          final chunk = pushChunks[i];
          final curPending = await db.countPendingSyncItems();
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: session.displayName,
            userRole: session.role,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: 'กำลังส่งข้อมูลชุดที่ ${i + 1} / $totalBatches...',
          );

          final chunkPayload = <String, dynamic>{
            'since': since,
            'pushOnly': true,
            'mutations': chunk.toMutationsMap(),
          };

          final resp = await transport.postJson(
            bundleUri,
            chunkPayload,
            headers: authHeaders,
          );

          if (resp.statusCode == 401) {
            return _handleUnauthorized(db);
          }
          if (resp.statusCode != 200) {
            return _handleHttpError(db, session, resp.statusCode);
          }

          final chunkDecoded = jsonDecode(resp.body) as Map<String, dynamic>;
          final respApplied = chunkDecoded['appliedProjectIds'] as List<dynamic>?;
          if (respApplied != null) {
            for (final id in respApplied) {
              final s = id.toString().trim();
              if (s.isNotEmpty) appliedProjectIds.add(s);
            }
          }
          final chunkRekeyed = chunkDecoded['rekeyedNumbers'] as Map<String, dynamic>?;
          if (chunkRekeyed != null && chunkRekeyed.isNotEmpty) {
            rekeyedNumbers.addAll(chunkRekeyed);
          }

          // Checkpoint THIS chunk immediately in SQLite so retries skip already-uploaded data
          await _markChunkSynced(db, session, chunk);

          final remainingPending = await db.countPendingSyncItems();
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: session.displayName,
            userRole: session.role,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: remainingPending,
            progressMessage: i + 1 < totalBatches
                ? 'กำลังส่งข้อมูลชุดที่ ${i + 2} / $totalBatches...'
                : 'กำลังดึงข้อมูลอัปเดตจากคลาวด์...',
          );
        }
      }

      // ─── PHASE 2: PAGINATED DELTA PULL (hasMore / pullCursor / snapshotAt) ───
      String? pullCursor;
      String? snapshotAt;
      String? firstServerTime;
      int pulled = 0;
      int page = 0;
      bool hasMore = true;

      while (hasMore && page < maxPullPages) {
        page++;
        if (page > 1) {
          final curPending = await db.countPendingSyncItems();
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: session.displayName,
            userRole: session.role,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: 'กำลังดึงข้อมูลโปรเจกต์หน้า $page...',
          );
        } else if (!useFastSingleRoundtrip && pushChunks.isNotEmpty) {
          final curPending = await db.countPendingSyncItems();
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: session.displayName,
            userRole: session.role,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: 'กำลังดึงข้อมูลอัปเดตจากคลาวด์...',
          );
        }

        final pullPayload = <String, dynamic>{
          'since': since,
          if (pullCursor != null && pullCursor.isNotEmpty) 'pullCursor': pullCursor,
          if (snapshotAt != null && snapshotAt.isNotEmpty) 'snapshotAt': snapshotAt,
          if (appliedProjectIds.isNotEmpty)
            'excludeProjectIds': appliedProjectIds.toList(),
          'mutations': page == 1
              ? (useFastSingleRoundtrip
                  ? pushChunks.first.toMutationsMap()
                  : _emptyMutationsMap())
              : <String, dynamic>{},
        };

        final resp = await transport.postJson(
          bundleUri,
          pullPayload,
          headers: authHeaders,
        );

        if (resp.statusCode == 401) {
          return _handleUnauthorized(db);
        }
        if (resp.statusCode != 200) {
          return _handleHttpError(db, session, resp.statusCode);
        }

        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final respServerTime =
            decoded['serverTime'] as String? ?? DateTime.now().toUtc().toIso8601String();

        if (page == 1) {
          final snap = decoded['snapshotAt'] as String?;
          firstServerTime = (snap != null && snap.isNotEmpty) ? snap : respServerTime;
          snapshotAt = firstServerTime;

          // Fast path: mark the single combined chunk as synced now that HTTP 200 returned
          if (useFastSingleRoundtrip) {
            await _markChunkSynced(db, session, pushChunks.first);
          }
        }

        final pageRekeyed = decoded['rekeyedNumbers'] as Map<String, dynamic>?;
        if (pageRekeyed != null && pageRekeyed.isNotEmpty) {
          rekeyedNumbers.addAll(pageRekeyed);
        }

        // Apply Company Profile only when non-null (Page 2+ omits company)
        final company = decoded['company'] as Map<String, dynamic>?;
        if (company != null) {
          await _applyCompanyProfile(db, company);
        }

        final delta = decoded['delta'] as Map<String, dynamic>? ?? const {};
        pulled += await _applyDelta(db, delta, respServerTime);

        final nextCursor = decoded['nextCursor'] as String?;
        final more = decoded['hasMore'] == true &&
            nextCursor != null &&
            nextCursor.isNotEmpty &&
            nextCursor != pullCursor;
        hasMore = more;
        pullCursor = nextCursor;
      }

      // Refresh in-memory SeedRepository caches ONCE after all pull pages finish
      await SeedRepository.instance.reloadFormulaOverrides();
      await SeedRepository.instance.reloadCustomSystems();

      if (firstServerTime != null) {
        await db.saveLastSyncedAt(firstServerTime);
      }
      await refreshStateFromLocal();

      final pushedTotal = projMutations.length +
          priceOverridesPush.length +
          (companyDiscountsPush != null ? 1 : 0) +
          pendingContacts.length +
          pendingDocs.length +
          pendingEmps.length +
          pendingPayrollRuns.length +
          pendingExps.length +
          pendingWhts.length +
          pendingInventoryItems.length +
          pendingStockTxns.length;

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
      final db = AppDatabase.instance;
      final pending = await db.countPendingSyncItems();
      final lastSynced = await db.getLastSyncedAt();
      state.value = CloudSyncState(
        loggedIn: true,
        syncing: false,
        userDisplayName: session.displayName,
        userRole: session.role,
        lastSyncedAt: lastSynced,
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
