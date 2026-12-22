import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/erp_calc.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import '../pdf/project_pdf.dart';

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
  DartIoCloudTransport({this.timeout = const Duration(seconds: 60)});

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
  final bool canViewPayroll;
  final bool sessionExpired;
  final bool sessionError;
  final String? lastSyncedAt;
  final int pendingCount;
  final String? lastError;
  final String? progressMessage;
  final int syncRevision;

  const CloudSyncState({
    this.loggedIn = false,
    this.syncing = false,
    this.userDisplayName,
    this.userRole,
    this.canViewPayroll = false,
    this.sessionExpired = false,
    this.sessionError = false,
    this.lastSyncedAt,
    this.pendingCount = 0,
    this.lastError,
    this.progressMessage,
    this.syncRevision = 0,
  });

  /// True when the device must behave as restricted STAFF / Technician Mode
  /// (fail-CLOSED on unauthenticated `!loggedIn`, expired, or corrupted sessions).
  /// Only authenticated `OWNER` or `OFFICE` sessions return `false`.
  bool get isRestrictedStaff {
    if (sessionExpired || sessionError || !loggedIn) return true;
    final r = (userRole ?? '').trim().toUpperCase();
    return r != 'OWNER' && r != 'OFFICE';
  }

  bool get canAccessOffice {
    if (sessionExpired || sessionError || !loggedIn) return false;
    final r = (userRole ?? '').trim().toUpperCase();
    return r == 'OWNER' || r == 'OFFICE';
  }

  bool get canAccessPayroll {
    if (sessionExpired || sessionError || !loggedIn) return false;
    final r = (userRole ?? '').trim().toUpperCase();
    if (r == 'OWNER') return true;
    if (r == 'OFFICE') return canViewPayroll;
    return false;
  }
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

class CloudShareLinkResult {
  final bool ok;
  final String docId;
  final String docNumber;
  final String shareUrl;
  final String shareText;
  final String message;

  const CloudShareLinkResult({
    required this.ok,
    this.docId = '',
    this.docNumber = '',
    this.shareUrl = '',
    this.shareText = '',
    required this.message,
  });
}

class _PushChunk {
  final List<Map<String, dynamic>> pendingProjects;
  final List<Map<String, dynamic>> projMutations;
  final List<Map<String, dynamic>> formulaOverrides;
  final List<Map<String, dynamic>> customSystems;
  final List<Map<String, dynamic>> priceOverrides;
  final Map<String, double>? companyProfileDiscounts;
  final String? companyProfileDiscountsUpdatedAt;
  final List<ErpContactModel> contacts;
  final List<ErpDocumentModel> documents;
  final List<ErpEmployeeModel> employees;
  final List<ErpPayrollRunModel> payrollRuns;
  final List<ErpExpenseModel> expenses;
  final List<ErpWhtCertModel> whtCerts;
  final List<ErpInventoryItemModel> inventoryItems;
  final List<ErpStockTxnModel> stockTransactions;
  final List<ErpToolItemModel> toolItems;
  final List<ErpToolCheckoutModel> toolCheckouts;
  final int estimatedBytes;

  const _PushChunk({
    this.pendingProjects = const [],
    this.projMutations = const [],
    this.formulaOverrides = const [],
    this.customSystems = const [],
    this.priceOverrides = const [],
    this.companyProfileDiscounts,
    this.companyProfileDiscountsUpdatedAt,
    this.contacts = const [],
    this.documents = const [],
    this.employees = const [],
    this.payrollRuns = const [],
    this.expenses = const [],
    this.whtCerts = const [],
    this.inventoryItems = const [],
    this.stockTransactions = const [],
    this.toolItems = const [],
    this.toolCheckouts = const [],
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
      stockTransactions.isEmpty &&
      toolItems.isEmpty &&
      toolCheckouts.isEmpty;

  int get totalMutationCount =>
      projMutations.length +
      formulaOverrides.length +
      customSystems.length +
      priceOverrides.length +
      (companyProfileDiscounts != null ? 1 : 0) +
      contacts.length +
      documents.length +
      employees.length +
      payrollRuns.length +
      expenses.length +
      whtCerts.length +
      inventoryItems.length +
      stockTransactions.length +
      toolItems.length +
      toolCheckouts.length;

  Map<String, dynamic> toMutationsMap() => {
        'projects': projMutations,
        'formulaOverrides': formulaOverrides,
        'customSystems': customSystems,
        'priceOverrides': priceOverrides,
        if (companyProfileDiscounts != null)
          'companyProfileDiscounts': companyProfileDiscounts,
        if (companyProfileDiscounts != null &&
            companyProfileDiscountsUpdatedAt != null &&
            companyProfileDiscountsUpdatedAt!.isNotEmpty)
          'companyProfileDiscountsUpdatedAt': companyProfileDiscountsUpdatedAt,
        'contacts': contacts.map((c) => c.toCloudJson()).toList(),
        'documents': documents.map((d) => d.toCloudJson()).toList(),
        'employees': employees.map((e) => e.toCloudJson()).toList(),
        'payrollRuns': payrollRuns.map((r) => r.toJson()).toList(),
        'expenses': expenses.map((e) => e.toCloudJson()).toList(),
        'whtCerts': whtCerts.map((w) => w.toCloudJson()).toList(),
        'inventoryItems': inventoryItems.map((i) => i.toCloudJson()).toList(),
        'stockTransactions': stockTransactions.map((t) => t.toCloudJson()).toList(),
        'toolItems': toolItems.map((t) => t.toCloudJson()).toList(),
        'toolCheckouts': toolCheckouts.map((c) => c.toCloudJson()).toList(),
      };
}

class CloudSyncService {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  static const int maxPushChunkBytes = 600000;
  static const int maxProjectsPerChunk = 3;
  static const int maxToolItemsPerChunk = 8;
  static const int maxToolCheckoutsPerChunk = 20;
  static const int maxFormulaOverridesPerChunk = 20;
  static const int maxCustomSystemsPerChunk = 15;
  static const int maxPriceOverridesPerChunk = 50;
  static const int maxOtherItemsPerChunk = 40;
  static const int maxPullPages = 100;
  static const int _chunkEnvelopeOverheadBytes = 512;
  static const Duration logoutRemoteTimeout = Duration(seconds: 3);

  CloudHttpTransport transport = DartIoCloudTransport();
  final ValueNotifier<CloudSyncState> state = ValueNotifier(const CloudSyncState());
  Future<CloudSyncResult>? _inFlightSync;
  bool _syncInFlight = false;
  bool _syncAgainRequested = false;
  bool _syncAgainForceFullPull = false;
  DateTime? _lastAutoSyncAt;
  int _authTransitionDepth = 0;
  bool get _authTransitioning => _authTransitionDepth > 0;
  int _sessionGeneration = 0;
  int _syncRevision = 0;

  static const CloudSyncResult _abortedSyncResult = CloudSyncResult(
    ok: false,
    message: 'ยกเลิกการซิงค์เนื่องจากมีการออกจากระบบหรือเปลี่ยนบัญชี',
  );

  static bool didAuthOrSyncChange(CloudSyncState prev, CloudSyncState next) {
    return prev.loggedIn != next.loggedIn ||
        prev.userRole != next.userRole ||
        prev.canViewPayroll != next.canViewPayroll ||
        prev.sessionExpired != next.sessionExpired ||
        prev.sessionError != next.sessionError ||
        (prev.syncing && !next.syncing);
  }

  static Set<String>? _parseConfirmedIdSet(
    Map<String, dynamic> decoded,
    String key,
  ) {
    if (!decoded.containsKey(key)) return null;
    final raw = decoded[key];
    if (raw is! List) return null;
    return raw
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toSet();
  }

  static Set<String>? _parseConfirmedProjectIds(Map<String, dynamic> decoded) =>
      _parseConfirmedIdSet(decoded, 'appliedProjectIds');

  static Set<String>? _parseConfirmedStockTxnIds(Map<String, dynamic> decoded) =>
      _parseConfirmedIdSet(decoded, 'appliedStockTxnIds');

  static Set<String>? _parseConfirmedToolItemIds(Map<String, dynamic> decoded) =>
      _parseConfirmedIdSet(decoded, 'appliedToolItemIds');

  static Set<String>? _parseConfirmedToolCheckoutIds(Map<String, dynamic> decoded) =>
      _parseConfirmedIdSet(decoded, 'appliedToolCheckoutIds');

  static int _roleRank(String role) {
    switch (role.trim().toUpperCase()) {
      case 'OWNER':
        return 3;
      case 'OFFICE':
        return 2;
      case 'STAFF':
        return 1;
      default:
        return 0;
    }
  }

  Future<({CloudSession session, bool permissionsChanged, bool downgraded})>
      _applyServerUserIfPresent(
    AppDatabase db,
    CloudSession currentSession,
    Map<String, dynamic> decoded,
    int syncGen,
  ) async {
    final raw = decoded['user'];
    if (raw is! Map) {
      return (
        session: currentSession,
        permissionsChanged: false,
        downgraded: false,
      );
    }
    final u = Map<String, dynamic>.from(raw);
    final rawRole = (u['role'] as String?)?.trim().toUpperCase();
    final nextRole = (rawRole != null && rawRole.isNotEmpty)
        ? rawRole
        : currentSession.role;
    final rawDisplay = (u['displayName'] as String?)?.trim();
    final nextDisplayName = (rawDisplay != null && rawDisplay.isNotEmpty)
        ? rawDisplay
        : currentSession.displayName;
    final rawEmail = (u['email'] as String?)?.trim();
    final nextEmail = (rawEmail != null && rawEmail.isNotEmpty)
        ? rawEmail
        : currentSession.email;
    final rawUserId = (u['id'] as String?)?.trim();
    final nextUserId = (rawUserId != null && rawUserId.isNotEmpty)
        ? rawUserId
        : currentSession.userId;

    final bool nextCanViewPayroll;
    if (u['canViewPayroll'] is bool) {
      nextCanViewPayroll = u['canViewPayroll'] as bool;
    } else if (nextRole != currentSession.role) {
      nextCanViewPayroll = nextRole == 'OWNER';
    } else {
      nextCanViewPayroll = currentSession.canViewPayroll;
    }

    final costsRevoked = currentSession.canAccessOffice &&
        u['canViewCosts'] is bool &&
        (u['canViewCosts'] as bool) == false;

    final updatedSession = CloudSession(
      serverUrl: currentSession.serverUrl,
      token: currentSession.token,
      userId: nextUserId,
      email: nextEmail,
      displayName: nextDisplayName,
      role: nextRole,
      canViewPayroll: nextCanViewPayroll,
      expiresAt: currentSession.expiresAt,
    );

    final roleDowngraded =
        _roleRank(updatedSession.role) < _roleRank(currentSession.role);
    final officeRevoked =
        currentSession.canAccessOffice && !updatedSession.canAccessOffice;
    final payrollRevoked =
        (currentSession.canViewPayroll && !updatedSession.canViewPayroll) ||
            (currentSession.canAccessPayroll && !updatedSession.canAccessPayroll);
    final downgraded =
        roleDowngraded || officeRevoked || payrollRevoked || costsRevoked;

    final sessionChanged = updatedSession.role != currentSession.role ||
        updatedSession.canViewPayroll != currentSession.canViewPayroll ||
        updatedSession.displayName != currentSession.displayName ||
        updatedSession.email != currentSession.email ||
        updatedSession.userId != currentSession.userId;

    final permissionsChanged = updatedSession.role != currentSession.role ||
        updatedSession.canViewPayroll != currentSession.canViewPayroll ||
        costsRevoked;

    if (_sessionGeneration != syncGen) {
      return (
        session: currentSession,
        permissionsChanged: false,
        downgraded: false,
      );
    }

    if (sessionChanged) {
      await db.saveCloudSession(updatedSession);
    }
    if (permissionsChanged || downgraded) {
      await db.saveLastSyncedAt(null);
    }
    if (downgraded) {
      await db.purgeSyncedErpCache(
        preserveUnsyncedLocalPricing:
            updatedSession.canAccessOffice && !costsRevoked,
      );
    }

    return (
      session: sessionChanged ? updatedSession : currentSession,
      permissionsChanged: permissionsChanged,
      downgraded: downgraded,
    );
  }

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
        'toolItems': const <Map<String, dynamic>>[],
        'toolCheckouts': const <Map<String, dynamic>>[],
      };

  Future<void> refreshStateFromLocal({bool clearError = false}) async {
    final prev = state.value;
    final isSyncing = _syncInFlight;
    CloudSession? session;
    try {
      session = await AppDatabase.instance.getCloudSession();
    } on FormatException {
      int pending = 0;
      try {
        pending = await AppDatabase.instance.countPendingSyncItems();
      } catch (_) {}
      state.value = CloudSyncState(
        loggedIn: false,
        syncing: false,
        userRole: 'STAFF',
        canViewPayroll: false,
        sessionExpired: false,
        sessionError: true,
        pendingCount: pending,
        lastError: 'ข้อมูลเซสชันเสียหาย กรุณาเข้าสู่ระบบใหม่อีกครั้ง',
        syncRevision: ++_syncRevision,
      );
      return;
    } catch (_) {
      // Database may be closed during teardown/shutdown; fail safe without
      // throwing an uncaught async exception.
      return;
    }

    bool expired;
    String? lastSynced;
    int pending;
    try {
      expired =
          session == null && await AppDatabase.instance.isCloudSessionExpired();
      lastSynced = await AppDatabase.instance.getLastSyncedAt();
      pending =
          await AppDatabase.instance.countPendingSyncItems(session: session);
    } catch (_) {
      return;
    }
    if (session != null && session.token.trim().isEmpty) {
      state.value = CloudSyncState(
        loggedIn: false,
        syncing: false,
        userRole: 'STAFF',
        canViewPayroll: false,
        sessionExpired: false,
        sessionError: true,
        pendingCount: pending,
        lastError: 'ข้อมูลเซสชันเสียหาย กรุณาเข้าสู่ระบบใหม่อีกครั้ง',
        syncRevision: ++_syncRevision,
      );
      return;
    }
    final bool isLoggedIn = session != null && session.token.trim().isNotEmpty;
    state.value = CloudSyncState(
      loggedIn: isLoggedIn,
      syncing: isSyncing,
      userDisplayName: session?.displayName,
      userRole: expired ? 'STAFF' : session?.role,
      canViewPayroll: isLoggedIn ? session.canViewPayroll : false,
      sessionExpired: expired,
      sessionError: false,
      lastSyncedAt: lastSynced,
      pendingCount: pending,
      lastError: clearError
          ? null
          : (expired
              ? (prev.lastError ??
                  'เซสชันหมดอายุหรือถูกยกเลิกสิทธิ์ กรุณาเข้าสู่ระบบใหม่อีกครั้ง')
              : prev.lastError),
      progressMessage: isSyncing ? prev.progressMessage : null,
      syncRevision: ++_syncRevision,
    );
  }

  Future<CloudSyncResult> login({
    required String serverUrl,
    required String email,
    required String password,
    String deviceName = 'Android Toolkit APK',
    bool? rememberPassword,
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
      final token = (decoded['token'] as String? ?? '').trim();
      if (token.isEmpty) {
        return const CloudSyncResult(
          ok: false,
          message: 'เซิร์ฟเวอร์ไม่ส่งโทเค็นเข้าสู่ระบบ กรุณาลองใหม่อีกครั้ง',
        );
      }
      final session = CloudSession(
        serverUrl: cleanedUrl,
        token: token,
        userId: u['id'] as String? ?? '',
        email: u['email'] as String? ?? email,
        displayName: u['displayName'] as String? ?? email,
        role: u['role'] as String? ?? 'STAFF',
        canViewPayroll: u['canViewPayroll'] as bool? ?? false,
        expiresAt: decoded['expiresAt'] as String? ?? '',
      );

      _authTransitionDepth++;
      final loginGen = ++_sessionGeneration;
      _inFlightSync = null;
      _syncInFlight = false;
      _syncAgainRequested = false;
      _lastAutoSyncAt = null;
      try {
        CloudSession? prevSession;
        bool prevCorrupted = false;
        try {
          prevSession = await AppDatabase.instance.getCloudSession();
        } catch (_) {
          prevCorrupted = true;
        }
        if (_sessionGeneration != loginGen) return _abortedSyncResult;
        final prevExpired = await AppDatabase.instance.isCloudSessionExpired();
        if (_sessionGeneration != loginGen) return _abortedSyncResult;
        final accountChanged = prevCorrupted ||
            prevExpired ||
            prevSession == null ||
            prevSession.serverUrl != session.serverUrl ||
            prevSession.userId != session.userId ||
            prevSession.role != session.role ||
            prevSession.canViewPayroll != session.canViewPayroll;
        if (accountChanged) {
          await AppDatabase.instance.purgeSyncedErpCache(
            preserveUnsyncedLocalPricing: !prevCorrupted &&
                !prevExpired &&
                prevSession == null &&
                session.canAccessOffice,
          );
          if (_sessionGeneration != loginGen) return _abortedSyncResult;
        }
        await AppDatabase.instance.saveCloudSession(session);
        if (_sessionGeneration != loginGen) return _abortedSyncResult;
        if (rememberPassword == true) {
          await AppDatabase.instance.saveRememberedCloudCredentials(
            serverUrl: cleanedUrl,
            email: session.email,
            password: password,
            displayName: session.displayName,
            role: session.role,
          );
        } else if (rememberPassword == false) {
          await AppDatabase.instance.clearRememberedCloudCredentials();
        }
        await AppDatabase.instance.setCloudSessionExpired(false);
        await AppDatabase.instance.saveLastSyncedAt(null); // Force full initial pull
        if (_sessionGeneration != loginGen) return _abortedSyncResult;
        _sessionGeneration++;
      } finally {
        _authTransitionDepth--;
      }
      _lastAutoSyncAt = DateTime.now();
      await refreshStateFromLocal(clearError: true);
      return syncNow();
    } catch (e) {
      return CloudSyncResult(
        ok: false,
        message: 'ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ (ยังใช้งานออฟไลน์ได้ปกติ): $e',
      );
    }
  }

  /// Logs back in using locally remembered credentials (1-tap Owner/Office
  /// switch-back from Technician Mode without re-typing password).
  Future<CloudSyncResult> quickReloginRemembered() async {
    final creds = await AppDatabase.instance.getRememberedCloudCredentials();
    if (creds == null) {
      return const CloudSyncResult(
        ok: false,
        message: 'ยังไม่มีบัญชีที่จดจำไว้ในเครื่องนี้ กรุณากรอกอีเมลและรหัสผ่าน',
      );
    }
    return login(
      serverUrl: creds.serverUrl,
      email: creds.email,
      password: creds.password,
      rememberPassword: true,
    );
  }

  Future<void> logout({
    Duration remoteTimeout = logoutRemoteTimeout,
    bool forgetRememberedPassword = false,
  }) async {
    _authTransitionDepth++;
    _sessionGeneration++;
    _inFlightSync = null;
    _syncInFlight = false;
    _syncAgainRequested = false;
    _lastAutoSyncAt = null;
    CloudSession? session;
    try {
      try {
        session = await AppDatabase.instance.getCloudSession();
      } catch (_) {
        session = null;
      }
      // Clear local session & sensitive financial ERP cache IMMEDIATELY while
      // keeping operational shop tool items & checkout history visible for
      // read-only Technician Mode (v0.3.35).
      await AppDatabase.instance.saveCloudSession(null);
      if (forgetRememberedPassword) {
        await AppDatabase.instance.clearRememberedCloudCredentials();
      }
      await AppDatabase.instance.setCloudSessionExpired(false);
      await AppDatabase.instance.saveLastSyncedAt(null);
      await AppDatabase.instance.purgeSyncedErpCache(
        preserveTools: true,
        preserveHandovers: true,
      );
      _sessionGeneration++;
    } finally {
      _authTransitionDepth--;
    }
    await refreshStateFromLocal(clearError: true);
    // Best-effort remote token revocation with bounded short timeout.
    if (session != null && session.token.isNotEmpty) {
      try {
        final logoutTransport = transport.runtimeType == DartIoCloudTransport
            ? DartIoCloudTransport(timeout: remoteTimeout)
            : transport;
        await logoutTransport
            .postJson(
              Uri.parse('${session.serverUrl}/api/auth/logout'),
              {},
              headers: {'Authorization': 'Bearer ${session.token}'},
            )
            .timeout(remoteTimeout);
      } catch (_) {}
    }
  }

  Future<CloudSyncResult> syncNow({bool forceFullPull = false}) {
    if (_authTransitioning) {
      return Future.value(_abortedSyncResult);
    }
    final active = _inFlightSync;
    if (active != null) {
      _syncAgainRequested = true;
      if (forceFullPull) _syncAgainForceFullPull = true;
      return active;
    }
    late final Future<CloudSyncResult> future;
    _syncInFlight = true;
    _syncAgainRequested = false;
    _syncAgainForceFullPull = false;
    future = _runSyncWithCleanup(
      () => future,
      forceFullPull: forceFullPull,
    );
    _inFlightSync = future;
    return future;
  }

  /// Triggers a non-blocking background sync when logged in and the last
  /// automatic sync is older than [minInterval] (used on app resume and when
  /// opening cross-device screens like Tool Stock).
  Future<CloudSyncResult?> syncIfStale({
    Duration minInterval = const Duration(seconds: 15),
    bool forceFullPull = false,
  }) async {
    if (_authTransitioning || _syncInFlight) return null;
    if (!state.value.loggedIn) return null;
    final last = _lastAutoSyncAt;
    if (!forceFullPull &&
        last != null &&
        DateTime.now().difference(last) < minInterval) {
      return null;
    }
    _lastAutoSyncAt = DateTime.now();
    return syncNow(forceFullPull: forceFullPull);
  }

  Future<CloudSyncResult> _runSyncWithCleanup(
    Future<CloudSyncResult> Function() selfRef, {
    bool forceFullPull = false,
  }) async {
    try {
      var lastResult = await _performSyncNow(forceFullPull: forceFullPull);
      int followUpPass = 0;
      while (_syncAgainRequested &&
          !_authTransitioning &&
          lastResult.ok &&
          followUpPass < 3) {
        final nextFullPull = _syncAgainForceFullPull;
        _syncAgainRequested = false;
        _syncAgainForceFullPull = false;
        followUpPass++;
        lastResult = await _performSyncNow(forceFullPull: nextFullPull);
      }
      return lastResult;
    } finally {
      _syncAgainRequested = false;
      _syncAgainForceFullPull = false;
      if (identical(_inFlightSync, selfRef())) {
        _inFlightSync = null;
        _syncInFlight = false;
      }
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
    String? companyProfileDiscountsUpdatedAt,
    required List<ErpContactModel> pendingContacts,
    required List<ErpDocumentModel> pendingDocs,
    required List<ErpEmployeeModel> pendingEmps,
    required List<ErpPayrollRunModel> pendingPayrollRuns,
    required List<ErpExpenseModel> pendingExps,
    required List<ErpWhtCertModel> pendingWhts,
    required List<ErpInventoryItemModel> pendingInventoryItems,
    required List<ErpStockTxnModel> pendingStockTxns,
    required List<ErpToolItemModel> pendingToolItems,
    required List<ErpToolCheckoutModel> pendingToolCheckouts,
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
        pendingStockTxns.isNotEmpty ||
        pendingToolItems.isNotEmpty ||
        pendingToolCheckouts.isNotEmpty;
    if (!hasAny) return const [];

    // Fast path check: only keep everything in 1 single combined chunk when BOTH
    // byte size AND mutation count are small (prevents 100+ small rows or 20+ tools
    // from stalling a single HTTP roundtrip).
    final totalOtherCount = formulaOverrides.length +
        customSystems.length +
        priceOverrides.length +
        (companyProfileDiscounts != null ? 1 : 0) +
        pendingContacts.length +
        pendingDocs.length +
        pendingEmps.length +
        pendingPayrollRuns.length +
        pendingExps.length +
        pendingWhts.length +
        pendingInventoryItems.length +
        pendingStockTxns.length +
        pendingToolItems.length +
        pendingToolCheckouts.length;
    if (projMutations.length <= maxProjectsPerChunk &&
        pendingToolItems.length <= maxToolItemsPerChunk &&
        pendingToolCheckouts.length <= maxToolCheckoutsPerChunk &&
        totalOtherCount <= 12) {
      final combined = _PushChunk(
        pendingProjects: pendingProjects,
        projMutations: projMutations,
        formulaOverrides: formulaOverrides,
        customSystems: customSystems,
        priceOverrides: priceOverrides,
        companyProfileDiscounts: companyProfileDiscounts,
        companyProfileDiscountsUpdatedAt: companyProfileDiscountsUpdatedAt,
        contacts: pendingContacts,
        documents: pendingDocs,
        employees: pendingEmps,
        payrollRuns: pendingPayrollRuns,
        expenses: pendingExps,
        whtCerts: pendingWhts,
        inventoryItems: pendingInventoryItems,
        stockTransactions: pendingStockTxns,
        toolItems: pendingToolItems,
        toolCheckouts: pendingToolCheckouts,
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
            companyProfileDiscountsUpdatedAt: companyProfileDiscountsUpdatedAt,
            contacts: pendingContacts,
            documents: pendingDocs,
            employees: pendingEmps,
            payrollRuns: pendingPayrollRuns,
            expenses: pendingExps,
            whtCerts: pendingWhts,
            inventoryItems: pendingInventoryItems,
            stockTransactions: pendingStockTxns,
            toolItems: pendingToolItems,
            toolCheckouts: pendingToolCheckouts,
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
    String? curDiscountsUpdatedAt = companyProfileDiscountsUpdatedAt;
    var curContacts = <ErpContactModel>[];
    var curDocs = <ErpDocumentModel>[];
    var curEmps = <ErpEmployeeModel>[];
    var curRuns = <ErpPayrollRunModel>[];
    var curExps = <ErpExpenseModel>[];
    var curWhts = <ErpWhtCertModel>[];
    var curInvItems = <ErpInventoryItemModel>[];
    var curStockTxns = <ErpStockTxnModel>[];
    var curToolItems = <ErpToolItemModel>[];
    var curToolCheckouts = <ErpToolCheckoutModel>[];
    var otherBytes = _chunkEnvelopeOverheadBytes +
        (curDiscounts != null
            ? utf8.encode(jsonEncode(curDiscounts)).length + 32
            : 0);
    var otherItemCount = curDiscounts != null ? 1 : 0;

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
        curStockTxns.isNotEmpty ||
        curToolItems.isNotEmpty ||
        curToolCheckouts.isNotEmpty;

    void flushOtherChunk() {
      if (!otherHasData()) return;
      chunks.add(_PushChunk(
        formulaOverrides: curFormulas,
        customSystems: curCustomSys,
        priceOverrides: curPrices,
        companyProfileDiscounts: curDiscounts,
        companyProfileDiscountsUpdatedAt: curDiscountsUpdatedAt,
        contacts: curContacts,
        documents: curDocs,
        employees: curEmps,
        payrollRuns: curRuns,
        expenses: curExps,
        whtCerts: curWhts,
        inventoryItems: curInvItems,
        stockTransactions: curStockTxns,
        toolItems: curToolItems,
        toolCheckouts: curToolCheckouts,
        estimatedBytes: otherBytes,
      ));
      curFormulas = <Map<String, dynamic>>[];
      curCustomSys = <Map<String, dynamic>>[];
      curPrices = <Map<String, dynamic>>[];
      curDiscounts = null;
      curDiscountsUpdatedAt = null;
      curContacts = <ErpContactModel>[];
      curDocs = <ErpDocumentModel>[];
      curEmps = <ErpEmployeeModel>[];
      curRuns = <ErpPayrollRunModel>[];
      curExps = <ErpExpenseModel>[];
      curWhts = <ErpWhtCertModel>[];
      curInvItems = <ErpInventoryItemModel>[];
      curStockTxns = <ErpStockTxnModel>[];
      curToolItems = <ErpToolItemModel>[];
      curToolCheckouts = <ErpToolCheckoutModel>[];
      otherBytes = _chunkEnvelopeOverheadBytes;
      otherItemCount = 0;
    }

    void addWithBudget<T>(
      List<T> source,
      Object? Function(T item) toJsonObj,
      void Function(T item) appendToCurrent, {
      int maxBucketPerChunk = maxOtherItemsPerChunk,
      int Function()? currentBucketCount,
      bool isolateChunk = false,
    }) {
      if (source.isEmpty) return;
      if (isolateChunk && otherHasData()) {
        flushOtherChunk();
      }
      for (final item in source) {
        final itemBytes = utf8.encode(jsonEncode(toJsonObj(item))).length + 2;
        final bucketLen = currentBucketCount != null ? currentBucketCount() : 0;
        if (otherHasData() &&
            (otherBytes + itemBytes > maxPushChunkBytes ||
                otherItemCount >= maxOtherItemsPerChunk ||
                bucketLen >= maxBucketPerChunk)) {
          flushOtherChunk();
        }
        appendToCurrent(item);
        otherBytes += itemBytes;
        otherItemCount++;
      }
      if (isolateChunk && otherHasData()) {
        flushOtherChunk();
      }
    }

    // Prioritize Shop Tool Items & Checkouts in dedicated small chunks right after
    // projects so cross-device tool sync is fast and never blocked by bulk price/formula lists.
    addWithBudget(
      pendingToolItems,
      (e) => e.toCloudJson(),
      (e) => curToolItems.add(e),
      maxBucketPerChunk: maxToolItemsPerChunk,
      currentBucketCount: () => curToolItems.length,
      isolateChunk: true,
    );
    addWithBudget(
      pendingToolCheckouts,
      (e) => e.toCloudJson(),
      (e) => curToolCheckouts.add(e),
      maxBucketPerChunk: maxToolCheckoutsPerChunk,
      currentBucketCount: () => curToolCheckouts.length,
      isolateChunk: true,
    );
    addWithBudget(
      formulaOverrides,
      (e) => e,
      (e) => curFormulas.add(e),
      maxBucketPerChunk: maxFormulaOverridesPerChunk,
      currentBucketCount: () => curFormulas.length,
    );
    addWithBudget(
      customSystems,
      (e) => e,
      (e) => curCustomSys.add(e),
      maxBucketPerChunk: maxCustomSystemsPerChunk,
      currentBucketCount: () => curCustomSys.length,
    );
    addWithBudget(
      priceOverrides,
      (e) => e,
      (e) => curPrices.add(e),
      maxBucketPerChunk: maxPriceOverridesPerChunk,
      currentBucketCount: () => curPrices.length,
    );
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
    _PushChunk chunk, {
    Set<String>? confirmedProjectIds,
    Set<String>? confirmedStockTxnIds,
    Set<String>? rejectedStockTxnIds,
    Set<String>? confirmedToolItemIds,
    Set<String>? confirmedToolCheckoutIds,
    Set<String>? rejectedToolCheckoutIds,
    Map<String, Set<String>>? skipForceDeltaIds,
  }) async {
    Set<String> skipBucket(String key) => skipForceDeltaIds?[key] ?? const <String>{};

    if (chunk.pendingProjects.isNotEmpty) {
      bool anyProjectMarked = false;
      for (final p in chunk.pendingProjects) {
        final cloudId = (p['cloudId'] as String? ?? '').trim();
        if (confirmedProjectIds != null &&
            !confirmedProjectIds.contains(cloudId)) {
          continue;
        }
        await db.markProjectSynced(
          p['localId'] as int,
          cloudId,
          expectedUpdatedAt: p['updatedAt'] as String?,
        );
        anyProjectMarked = true;
      }
      if (anyProjectMarked) {
        await db.purgeSyncedDeletedProjects();
      }
    }
    if (session.canAccessOffice && chunk.formulaOverrides.isNotEmpty) {
      final skipFormulas = skipBucket('formulaOverrides');
      final toClear = skipFormulas.isEmpty
          ? chunk.formulaOverrides
          : chunk.formulaOverrides
              .where((m) => !skipFormulas.contains((m['patternId'] as String? ?? '').trim()))
              .toList();
      if (toClear.isNotEmpty) {
        await db.removeDirtyFormulaIdsIfUnchanged(toClear);
      }
    }
    if (session.canAccessOffice && chunk.customSystems.isNotEmpty) {
      final skipSystems = skipBucket('customSystems');
      final toClear = skipSystems.isEmpty
          ? chunk.customSystems
          : chunk.customSystems
              .where((m) => !skipSystems.contains((m['id'] as String? ?? '').trim()))
              .toList();
      if (toClear.isNotEmpty) {
        await db.removeDirtyCustomSystemIdsIfUnchanged(toClear);
      }
    }
    if (session.canAccessOffice && chunk.priceOverrides.isNotEmpty) {
      final skipPrices = skipBucket('priceOverrides');
      final toClear = skipPrices.isEmpty
          ? chunk.priceOverrides
          : chunk.priceOverrides
              .where((m) => !skipPrices.contains((m['key'] as String? ?? '').trim()))
              .toList();
      if (toClear.isNotEmpty) {
        await db.removeDirtyPriceKeysIfUnchanged(toClear);
      }
    }
    if (session.canAccessOffice && chunk.companyProfileDiscounts != null) {
      final curDefs = await db.getShopSelectionDefaults();
      if (mapEquals(curDefs.brandProfileDiscounts, chunk.companyProfileDiscounts)) {
        await db.markCompanyDiscountsDirty(false);
      }
    }
    if (session.canAccessOffice) {
      final skipContacts = skipBucket('contacts');
      for (final c in chunk.contacts) {
        if (skipContacts.contains(c.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_contacts', c.id, c.updatedAt);
      }
      final skipDocs = skipBucket('documents');
      for (final d in chunk.documents) {
        if (skipDocs.contains(d.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_documents', d.id, d.updatedAt);
      }
      final skipExps = skipBucket('expenses');
      for (final e in chunk.expenses) {
        if (skipExps.contains(e.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_expenses', e.id, e.updatedAt);
      }
      final skipWhts = skipBucket('whtCerts');
      for (final w in chunk.whtCerts) {
        if (skipWhts.contains(w.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_wht_certs', w.id, w.updatedAt);
      }
      final skipInv = skipBucket('inventoryItems');
      for (final inv in chunk.inventoryItems) {
        if (skipInv.contains(inv.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_inventory_items', inv.id, inv.updatedAt);
      }
      final skipTools = skipBucket('toolItems');
      for (final tl in chunk.toolItems) {
        if (confirmedToolItemIds != null &&
            !confirmedToolItemIds.contains(tl.id)) {
          continue;
        }
        if (skipTools.contains(tl.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_tool_items', tl.id, tl.updatedAt);
      }
    }
    for (final stk in chunk.stockTransactions) {
      if (rejectedStockTxnIds != null && rejectedStockTxnIds.contains(stk.id)) {
        await db.rollbackRejectedStockTransaction(stk.id);
        continue;
      }
      if (confirmedStockTxnIds != null && !confirmedStockTxnIds.contains(stk.id)) {
        continue;
      }
      await db.markStockTransactionSynced(stk.id);
    }
    final skipToolChks = skipBucket('toolCheckouts');
    for (final chk in chunk.toolCheckouts) {
      if (rejectedToolCheckoutIds != null && rejectedToolCheckoutIds.contains(chk.id)) {
        await db.rollbackRejectedToolCheckout(chk.id);
        continue;
      }
      if (confirmedToolCheckoutIds != null && !confirmedToolCheckoutIds.contains(chk.id)) {
        continue;
      }
      if (skipToolChks.contains(chk.id)) continue;
      await db.markErpRowSyncedIfUnchanged('erp_tool_checkouts', chk.id, chk.updatedAt);
    }
    if (session.canAccessPayroll) {
      final skipEmps = skipBucket('employees');
      for (final e in chunk.employees) {
        if (skipEmps.contains(e.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_employees', e.id, e.updatedAt);
      }
      final skipRuns = skipBucket('payrollRuns');
      for (final r in chunk.payrollRuns) {
        if (skipRuns.contains(r.id)) continue;
        await db.markErpRowSyncedIfUnchanged('erp_payroll_runs', r.id, r.updatedAt);
      }
    }
  }

  Future<CloudSyncResult> _handleUnauthorized(AppDatabase db, int syncGen) async {
    if (_sessionGeneration != syncGen || _authTransitioning) {
      return _abortedSyncResult;
    }
    _authTransitionDepth++;
    final nextGen = ++_sessionGeneration;
    _inFlightSync = null;
    _syncInFlight = false;
    try {
      // Mark session expired BEFORE clearing token so even a crash mid-cleanup fails CLOSED
      await db.setCloudSessionExpired(true);
      if (_sessionGeneration != nextGen) return _abortedSyncResult;
      await db.saveCloudSession(null);
      if (_sessionGeneration != nextGen) return _abortedSyncResult;
      await db.saveLastSyncedAt(null);
      if (_sessionGeneration != nextGen) return _abortedSyncResult;
      await db.purgeSyncedErpCache();
      if (_sessionGeneration != nextGen) return _abortedSyncResult;
      final pending = await db.countPendingSyncItems();
      if (_sessionGeneration != nextGen) return _abortedSyncResult;
      // Trailing generation bump ensures no overlapping sync can share nextGen
      _sessionGeneration++;
      const msg = 'เซสชันหมดอายุหรือถูกยกเลิกสิทธิ์ กรุณาเข้าสู่ระบบใหม่อีกครั้ง';
      state.value = CloudSyncState(
        loggedIn: false,
        syncing: false,
        userRole: 'STAFF',
        canViewPayroll: false,
        sessionExpired: true,
        sessionError: false,
        pendingCount: pending,
        lastError: msg,
        syncRevision: ++_syncRevision,
      );
      return const CloudSyncResult(ok: false, message: msg);
    } finally {
      _authTransitionDepth--;
    }
  }

  Future<CloudSyncResult> _handleHttpError(
    AppDatabase db,
    CloudSession session,
    int statusCode,
    int syncGen,
  ) async {
    if (_sessionGeneration != syncGen) return _abortedSyncResult;
    _syncInFlight = false;
    final msg = statusCode == 413
        ? 'ข้อมูลมีขนาดใหญ่เกินขีดจำกัดเซิร์ฟเวอร์ (HTTP 413) กรุณาอัปเดตแอปเวอร์ชันล่าสุดแล้วลองซิงค์ใหม่'
        : 'เซิร์ฟเวอร์ตอบกลับผิดพลาด (HTTP $statusCode)';
    final lastSynced = await db.getLastSyncedAt();
    final pending = await db.countPendingSyncItems(session: session);
    if (_sessionGeneration != syncGen) return _abortedSyncResult;
    state.value = CloudSyncState(
      loggedIn: true,
      syncing: false,
      userDisplayName: session.displayName,
      userRole: session.role,
      canViewPayroll: session.canViewPayroll,
      lastSyncedAt: lastSynced,
      pendingCount: pending,
      lastError: msg,
      syncRevision: ++_syncRevision,
    );
    return CloudSyncResult(ok: false, message: msg);
  }

  Future<void> _applyCompanyProfile(
    AppDatabase db,
    Map<String, dynamic> company, {
    bool canAccessOffice = true,
  }) async {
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
    final hasValidDiscounts = canAccessOffice &&
        (rawDiscounts is Map ||
            (rawDiscounts is String && rawDiscounts.trim().startsWith('{')));
    final discountsDirty = hasValidDiscounts ? await db.isCompanyDiscountsDirty() : false;
    final parsedDiscounts = (hasValidDiscounts && !discountsDirty)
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
    String serverTime, {
    required bool canAccessOffice,
    DateTime? syncStartedAt,
    Set<String> forceOverwriteProjectIds = const {},
    Map<String, String> pushedProjectUpdatedAt = const {},
    Map<String, Set<String>> forceDeltaIds = const {},
    Map<String, Map<String, String>> pushedEntityUpdatedAt = const {},
    required int syncGen,
  }) async {
    int pulled = 0;

    bool shouldForceEntity(String bucket, String id) =>
        forceDeltaIds[bucket]?.contains(id) == true;
    String? pushedEntityUpd(String bucket, String id) =>
        pushedEntityUpdatedAt[bucket]?[id];

    // Apply Cloud Projects
    for (final raw in (delta['projects'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final projMap = raw as Map<String, dynamic>;
      final cloudId = (projMap['id'] as String? ?? '').trim();
      await db.applyCloudProjectDelta(
        projMap,
        canAccessOffice: canAccessOffice,
        syncStartedAt: syncStartedAt,
        forceOverwrite:
            cloudId.isNotEmpty && forceOverwriteProjectIds.contains(cloudId),
        pushedUpdatedAt: cloudId.isNotEmpty ? pushedProjectUpdatedAt[cloudId] : null,
      );
      pulled++;
    }

    // Apply Cloud Formula Overrides & Pattern Photo Overrides ('__pat_img__:<id>')
    for (final raw in (delta['formulaOverrides'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final m = raw as Map<String, dynamic>;
      final patternId = m['patternId'] as String? ?? '';
      if (patternId.isEmpty) continue;
      final isPatternPhoto =
          patternId.startsWith(AppDatabase.patternPhotoSyncPrefix);
      if (canAccessOffice && await db.isFormulaOverrideDirty(patternId)) {
        final localUpdIso = await db.getFormulaSyncUpdatedAt(patternId);
        if (shouldForceEntity('formulaOverrides', patternId)) {
          final pushedUpd = pushedEntityUpd('formulaOverrides', patternId);
          if (pushedUpd == '__DELETED__') {
            if (localUpdIso != null) continue;
          } else if (pushedUpd != null) {
            if (localUpdIso == null ||
                !AppDatabase.isSameUtcTimestamp(localUpdIso, pushedUpd)) {
              continue;
            }
          }
        } else if (localUpdIso == null ||
            AppDatabase.shouldPreserveLocalPendingRow(
              localSyncStatus: 'pending',
              localUpdatedAt: localUpdIso,
              incomingUpdatedAt: (m['deletedAt'] ?? m['updatedAt'] ?? serverTime).toString(),
              syncStartedAt: syncStartedAt,
            )) {
          continue;
        }
      }
      if (isPatternPhoto) {
        final innerPid =
            patternId.substring(AppDatabase.patternPhotoSyncPrefix.length).trim();
        if (innerPid.isEmpty) continue;
        final rowUpd = (m['updatedAt'] ?? serverTime).toString();
        if (m['deletedAt'] != null) {
          await db.applyCloudPatternPhotoOverride(
            patternId: innerPid,
            imageUrl: null,
            updatedAt: rowUpd,
          );
          pulled++;
        } else {
          try {
            final rawFormula = m['formulaJson'];
            final parsed = rawFormula is Map
                ? Map<String, dynamic>.from(rawFormula)
                : jsonDecode(rawFormula as String) as Map<String, dynamic>;
            final imgUrl = (parsed['imageUrl'] as String?)?.trim();
            await db.applyCloudPatternPhotoOverride(
              patternId: innerPid,
              imageUrl: imgUrl,
              updatedAt: rowUpd,
            );
            pulled++;
          } catch (_) {}
        }
        continue;
      }
      if (m['deletedAt'] != null) {
        await db.deleteFormulaOverride(patternId, markDirty: false);
      } else {
        try {
          final rawFormula = m['formulaJson'];
          final parsed = rawFormula is Map
              ? Map<String, dynamic>.from(rawFormula)
              : jsonDecode(rawFormula as String) as Map<String, dynamic>;
          final serverUpdatedAt = m['updatedAt'] ?? serverTime;
          final ov = PatternFormulaOverride.fromJson(
            parsed.containsKey('formulaTable')
                ? {
                    ...parsed,
                    'patternId': patternId,
                    'updatedAt': serverUpdatedAt,
                  }
                : {
                    'patternId': patternId,
                    'formulaTable': parsed,
                    'updatedAt': serverUpdatedAt,
                  },
          );
          await db.saveFormulaOverride(ov, markDirty: false);
          pulled++;
        } catch (_) {}
      }
    }

    // Apply Cloud Custom Systems (from PC Formula Studio!)
    for (final raw in (delta['customSystems'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final m = raw as Map<String, dynamic>;
      final sysId = m['id'] as String? ?? '';
      if (sysId.isEmpty) continue;
      if (canAccessOffice && await db.isCustomSystemDirty(sysId)) {
        final localUpd = await db.getCustomSystemUpdatedAt(sysId);
        if (shouldForceEntity('customSystems', sysId)) {
          final pushedUpd = pushedEntityUpd('customSystems', sysId);
          if (pushedUpd == '__DELETED__') {
            if (localUpd != null) continue;
          } else if (pushedUpd != null) {
            if (localUpd == null ||
                !AppDatabase.isSameUtcTimestamp(localUpd, pushedUpd)) {
              continue;
            }
          }
        } else if (localUpd == null ||
            AppDatabase.shouldPreserveLocalPendingRow(
              localSyncStatus: 'pending',
              localUpdatedAt: localUpd,
              incomingUpdatedAt: (m['deletedAt'] ?? m['updatedAt'] ?? serverTime).toString(),
              syncStartedAt: syncStartedAt,
            )) {
          continue;
        }
      }
      if (m['deletedAt'] != null) {
        await db.deleteCustomProfileSystem(sysId, markDirty: false);
      } else {
        try {
          final rawFt = m['formulaJson'];
          final ftMap = rawFt is Map
              ? Map<String, dynamic>.from(rawFt)
              : jsonDecode(rawFt as String) as Map<String, dynamic>;
          Map<String, String> parsedProfileImages = const {};
          final rawProfImgs = m['profileImagesJson'] ?? m['profileImagePaths'];
          if (rawProfImgs is Map) {
            parsedProfileImages =
                rawProfImgs.map((k, v) => MapEntry(k.toString(), v.toString()));
          } else if (rawProfImgs is String && rawProfImgs.trim().startsWith('{')) {
            try {
              final dec = jsonDecode(rawProfImgs);
              if (dec is Map) {
                parsedProfileImages =
                    dec.map((k, v) => MapEntry(k.toString(), v.toString()));
              }
            } catch (_) {}
          }
          final rawCatId = (m['categoryId'] as String?)?.trim() ?? '';
          final sys = CustomProfileSystem.fromJson({
            'id': sysId,
            'categoryId':
                rawCatId.isNotEmpty && rawCatId != 'custom' ? rawCatId : 'cat2_pattana',
            'brandId': m['brandId'] ?? 'custom',
            'brandTitle': m['brandTitle'] ?? 'Custom',
            'priceBrandKey': m['priceBrandKey'] ?? 'CUSTOM',
            'brandLogoPath': m['brandLogoPath'],
            'systemTitle': m['systemTitle'] ?? 'ระบบกำหนดเอง',
            'patternTitle': m['patternTitle'] ?? 'รูปแบบกำหนดเอง',
            'patternSubtitle': m['patternSubtitle'] ?? '',
            'patternImagePath': m['patternImagePath'],
            'tableMode': m['tableMode'] ?? 'standardMultiRow',
            'auxType': m['auxType'] ?? 'none',
            'auxLabel': m['auxLabel'],
            'formulaTable': ftMap.containsKey('formulaTable') ? ftMap['formulaTable'] : ftMap,
            'profileImagePaths': parsedProfileImages,
            'enabled': m['enabled'] ?? true,
            'createdAt': m['createdAt'] ?? serverTime,
            'updatedAt': m['updatedAt'] ?? serverTime,
          });
          await db.upsertCustomProfileSystem(sys, markDirty: false);
          pulled++;
        } catch (_) {}
      }
    }

    // Apply Cloud Price Overrides (from PC Web /erp/prices or other devices!)
    for (final raw in (delta['priceOverrides'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final m = raw as Map<String, dynamic>;
      final key = m['key'] as String? ?? '';
      final kind = (m['kind'] as String? ?? 'PROFILE').toUpperCase();
      final rowUpd = m['updatedAt'] as String? ?? serverTime;
      if (key.isEmpty) continue;
      if (canAccessOffice && await db.isPriceOverrideDirty(key)) {
        final localUpd = await db.getPriceOverrideUpdatedAt(key);
        if (shouldForceEntity('priceOverrides', key)) {
          final pushedUpd = pushedEntityUpd('priceOverrides', key);
          if (pushedUpd == '__DELETED__') {
            if (localUpd != null) continue;
          } else if (pushedUpd != null) {
            if (localUpd == null ||
                !AppDatabase.isSameUtcTimestamp(localUpd, pushedUpd)) {
              continue;
            }
          }
        } else if (localUpd == null ||
            AppDatabase.shouldPreserveLocalPendingRow(
              localSyncStatus: 'pending',
              localUpdatedAt: localUpd,
              incomingUpdatedAt: (m['deletedAt'] ?? rowUpd).toString(),
              syncStartedAt: syncStartedAt,
            )) {
          continue;
        }
      }
      try {
        if (m['deletedAt'] != null) {
          final idx = key.indexOf('::');
          final innerKey = idx >= 0 ? key.substring(idx + 2) : key;
          if (kind == 'PROFILE') {
            await db.deleteCustomPrice(innerKey, markDirty: false);
          } else if (kind == 'HW_PHOTO') {
            await db.applyCloudHardwarePhotoOverride(
              photoKey: innerKey,
              imageUrl: null,
              updatedAt: rowUpd,
            );
          } else {
            await db.deleteCustomMaterialRate(innerKey, markDirty: false);
          }
          await db.removeDirtyPriceKeys([key]);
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
          } else if (kind == 'HW_PHOTO') {
            final idx = key.indexOf('::');
            final innerKey = idx >= 0 ? key.substring(idx + 2) : key;
            final pKey = (payloadObj['photoKey'] as String?)?.trim();
            await db.applyCloudHardwarePhotoOverride(
              photoKey: (pKey != null && pKey.isNotEmpty) ? pKey : innerKey,
              imageUrl: payloadObj['imageUrl'] as String?,
              updatedAt: rowUpd,
            );
          } else {
            await db.upsertCustomMaterialRate(
              CustomMaterialRateOverride.fromJson(payloadObj),
              updatedAt: rowUpd,
              markDirty: false,
            );
          }
          await db.removeDirtyPriceKeys([key]);
          pulled++;
        }
      } catch (_) {}
    }

    // Apply ERP Entities (guarded against overwriting newer local pending edits)
    for (final raw in (delta['contacts'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpContactModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_contacts',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('contacts', model.id),
        pushedUpdatedAt: pushedEntityUpd('contacts', model.id),
      );
      pulled++;
    }
    for (final raw in (delta['documents'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpDocumentModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_documents',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('documents', model.id),
        pushedUpdatedAt: pushedEntityUpd('documents', model.id),
      );
      pulled++;
    }
    for (final raw in (delta['employees'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpEmployeeModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_employees',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('employees', model.id),
        pushedUpdatedAt: pushedEntityUpd('employees', model.id),
      );
      pulled++;
    }
    for (final raw in (delta['payrollRuns'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpPayrollRunModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_payroll_runs',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('payrollRuns', model.id),
        pushedUpdatedAt: pushedEntityUpd('payrollRuns', model.id),
      );
      pulled++;
    }
    for (final raw in (delta['expenses'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpExpenseModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_expenses',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('expenses', model.id),
        pushedUpdatedAt: pushedEntityUpd('expenses', model.id),
      );
      pulled++;
    }
    for (final raw in (delta['whtCerts'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpWhtCertModel.fromCloudJson(raw as Map<String, dynamic>);
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_wht_certs',
        id: model.id,
        incomingUpdatedAt: model.updatedAt,
        dbMap: model.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('whtCerts', model.id),
        pushedUpdatedAt: pushedEntityUpd('whtCerts', model.id),
      );
      pulled++;
    }
    // Phase 3 v0.3.0 Hardware Inventory & Stock Ledger (authoritative server balances)
    for (final raw in (delta['inventoryItems'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpInventoryItemModel.fromCloudJson(
        raw as Map<String, dynamic>,
        syncStatus: 'synced',
      );
      if (!canAccessOffice) {
        // STAFF cannot push inventory metadata/cost; always apply authoritative redacted server row
        await db.upsertErpInventoryItem(model);
      } else {
        await db.applyCloudErpRowIfNotNewerPending(
          table: 'erp_inventory_items',
          id: model.id,
          incomingUpdatedAt: model.updatedAt,
          dbMap: model.toDbMap(),
          syncStartedAt: syncStartedAt,
          forceOverwrite: shouldForceEntity('inventoryItems', model.id),
          pushedUpdatedAt: pushedEntityUpd('inventoryItems', model.id),
        );
      }
      final upperSku = model.skuCode.trim().toUpperCase();
      if (upperSku.isNotEmpty && model.deletedAt == null) {
        final photoKey = 'CODE::$upperSku';
        final syncKey = 'HW_PHOTO::$photoKey';
        final isLocalPhotoDirty =
            canAccessOffice && await db.isPriceOverrideDirty(syncKey);
        if (!isLocalPhotoDirty) {
          final cleanInvImg = model.imageUrl.trim();
          if (cleanInvImg.startsWith('data:image/')) {
            await db.applyCloudHardwarePhotoOverride(
              photoKey: photoKey,
              imageUrl: cleanInvImg,
              updatedAt: model.updatedAt,
            );
          } else if (await db.hasUserHardwarePhotoKey(photoKey)) {
            await db.applyCloudHardwarePhotoOverride(
              photoKey: photoKey,
              imageUrl: null,
              updatedAt: model.updatedAt,
            );
          }
        }
      }
      pulled++;
    }
    await db.hydrateUserHardwareImages();
    for (final raw in (delta['stockTransactions'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      await db.upsertErpStockTransaction(
        ErpStockTxnModel.fromCloudJson(
          raw as Map<String, dynamic>,
          syncStatus: 'synced',
        ),
      );
      pulled++;
    }

    // Phase 4 v0.3.26 Shop Tool Stock & Tool Checkouts
    final touchedToolsOnPull = <String>{};
    for (final raw in (delta['toolItems'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final model = ErpToolItemModel.fromCloudJson(
        raw as Map<String, dynamic>,
        syncStatus: 'synced',
      );
      if (!canAccessOffice) {
        await db.upsertErpToolItem(model);
      } else {
        await db.applyCloudErpRowIfNotNewerPending(
          table: 'erp_tool_items',
          id: model.id,
          incomingUpdatedAt: model.updatedAt,
          dbMap: model.toDbMap(),
          syncStartedAt: syncStartedAt,
          forceOverwrite: shouldForceEntity('toolItems', model.id),
          pushedUpdatedAt: pushedEntityUpd('toolItems', model.id),
        );
      }
      touchedToolsOnPull.add(model.id);
      pulled++;
    }
    for (final raw in (delta['toolCheckouts'] as List<dynamic>? ?? const [])) {
      if (_sessionGeneration != syncGen) return pulled;
      final chk = ErpToolCheckoutModel.fromCloudJson(
        raw as Map<String, dynamic>,
        syncStatus: 'synced',
      );
      await db.applyCloudErpRowIfNotNewerPending(
        table: 'erp_tool_checkouts',
        id: chk.id,
        incomingUpdatedAt: chk.updatedAt,
        dbMap: chk.toDbMap(),
        syncStartedAt: syncStartedAt,
        forceOverwrite: shouldForceEntity('toolCheckouts', chk.id),
        pushedUpdatedAt: pushedEntityUpd('toolCheckouts', chk.id),
      );
      if (chk.toolId.isNotEmpty) touchedToolsOnPull.add(chk.toolId);
      pulled++;
    }
    for (final tid in touchedToolsOnPull) {
      if (await db.getErpToolItem(tid) != null) {
        await db.recomputeLocalToolCheckedOutQty(tid);
      }
    }

    return pulled;
  }

  Future<CloudSyncResult> _performSyncNow({bool forceFullPull = false}) async {
    final int syncGen = _sessionGeneration;
    final DateTime syncStartedAt = DateTime.now().toUtc();
    CloudSession? session;
    try {
      session = await AppDatabase.instance.getCloudSession();
    } on FormatException {
      _syncInFlight = false;
      await refreshStateFromLocal();
      return const CloudSyncResult(
        ok: false,
        message: 'ข้อมูลเซสชันเสียหาย กรุณาเข้าสู่ระบบใหม่อีกครั้ง',
      );
    } catch (_) {
      _syncInFlight = false;
      return const CloudSyncResult(
        ok: false,
        message: 'ไม่สามารถอ่านข้อมูลเซสชันจากฐานข้อมูลได้',
      );
    }
    if (_sessionGeneration != syncGen) return _abortedSyncResult;
    if (session == null || session.token.isEmpty) {
      _syncInFlight = false;
      bool expired = false;
      try {
        await refreshStateFromLocal();
        expired = await AppDatabase.instance.isCloudSessionExpired();
      } catch (_) {}
      return CloudSyncResult(
        ok: false,
        message: expired
            ? 'เซสชันหมดอายุหรือถูกยกเลิกสิทธิ์ กรุณาเข้าสู่ระบบใหม่อีกครั้ง'
            : 'ยังไม่ได้เข้าสู่ระบบคลาวด์ (ทำงานโหมดออฟไลน์)',
      );
    }

    CloudSession activeSession = session;
    bool resetLastSyncedAt = false;
    _syncInFlight = true;
    final prev = state.value;
    state.value = CloudSyncState(
      loggedIn: true,
      syncing: true,
      userDisplayName: activeSession.displayName,
      userRole: activeSession.role,
      canViewPayroll: activeSession.canViewPayroll,
      lastSyncedAt: prev.lastSyncedAt,
      pendingCount: prev.pendingCount,
      syncRevision: ++_syncRevision,
    );

    try {
      final db = AppDatabase.instance;
      final since = forceFullPull ? null : await db.getLastSyncedAt();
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
      final pendingToolItems = session.canAccessOffice
          ? (await db.listErpToolItems(includeDeleted: true))
              .where((t) => t.syncStatus != 'synced')
              .toList()
          : <ErpToolItemModel>[];
      final pendingToolCheckouts = await db.listPendingToolCheckouts();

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

        if (!session.canAccessOffice) {
          final staffStructuredItems = List.generate(items.length, (i) {
            final it = items[i];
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
                pricingConfig: null,
              ),
              'sizeSummary': QuotationSpecFormatter.formatQuotationSize(it),
              'imageUrl': imageUrl,
              'totalUnits': it.totalUnits > 0 ? it.totalUnits : 1,
              'openingAreaSqM': PricingEngine.round2(it.totalOpeningAreaSqM),
              'sizeRows': it.sizeRows.map((s) => s.toJson()).toList(),
              'fullItem': it.toMap(),
            };
          });
          projMutations.add({
            'id': p['cloudId'],
            'fieldOnly': true,
            'name': p['name'],
            'note': p['note'],
            'customerName': p['customerName'] ?? '',
            'customerPhone': p['customerPhone'] ?? '',
            'customerAddress': p['customerAddress'] ?? '',
            'customerContactId': p['customerContactId'],
            'itemsJson': staffStructuredItems,
            'updatedAt': p['updatedAt'],
            'deletedAt': p['deletedAt'],
          });
          continue;
        }

        final savedCfg = await db.getProjectPricingConfig(localId);
        final profitPct = savedCfg?.profitPercent ?? markupDefaults.profitPercent;
        final laborMode = savedCfg?.laborMode ?? markupDefaults.laborMode;
        final laborRate = savedCfg?.laborRate ?? markupDefaults.laborRate;
        final profitBaseMode = savedCfg?.profitBaseMode ?? markupDefaults.profitBaseMode;
        final effModeName = savedCfg?.modeName ?? shopDefs.pricingMode ?? 'actualLength';
        final effMode = effModeName == 'fullBars'
            ? PricingMode.fullBars
            : PricingMode.actualLength;
        final effWastePct = savedCfg?.wastePercent ??
            shopDefs.pricingWastePct ??
            (effMode == PricingMode.fullBars ? 0.0 : 20.0);
        final useItemOwnSpecs =
            savedCfg?.useItemOwnMaterialSpecs ?? shopDefs.pricingUseItemOwnSpecs ?? true;
        final effIncludeGlass =
            savedCfg?.includeGlass ?? shopDefs.pricingIncludeGlass ?? true;
        final effIncludeHw =
            savedCfg?.includeHardware ?? shopDefs.pricingIncludeHw ?? true;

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
              mode: effMode,
              wastePercent: effWastePct,
              fallbackThickness: (savedCfg?.selectedThickness ?? '').isNotEmpty
                  ? savedCfg!.selectedThickness
                  : '1.2 มม.',
              fallbackColor: (savedCfg?.selectedColor ?? '').isNotEmpty
                  ? savedCfg!.selectedColor
                  : 'อบดำ (8816)',
              ormCatalog: SeedRepository.instance.allCatalogPrices,
              customOverrides: customPriceOv,
              includeGlass: effIncludeGlass,
              fallbackGlassKey: fallbackGlassKey,
              fallbackGlassRatePerSqM: fallbackGlassRate,
              includeHardware: effIncludeHw,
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

        final vatEnabled = p['vatEnabled'] as bool? ?? true;
        final roundedMatCost = ErpCalc.round2(matCost);
        final roundedGlassCost = ErpCalc.round2(glassCost);
        final roundedHwCost = ErpCalc.round2(hwCost);
        final roundedLaborCost = ErpCalc.round2(laborCost);
        final roundedSellingSub = ErpCalc.round2(sellingSub);
        final grandTotal = vatEnabled
            ? ErpCalc.round2(roundedSellingSub * 1.07)
            : roundedSellingSub;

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
          if (savedCfg != null)
            ...savedCfg.toJson()
          else ...{
            'modeName': effModeName,
            'wastePercent': effWastePct,
            'useItemOwnMaterialSpecs': useItemOwnSpecs,
            'includeGlass': effIncludeGlass,
            'includeHardware': effIncludeHw,
          },
          'profitPercent': profitPct,
          'laborMode': laborMode.name,
          'laborRate': laborRate,
          'computedLaborCost': roundedLaborCost,
          'profitBaseMode': profitBaseMode == ProfitBaseMode.materialAndLabor
              ? 'materialPlusLabor'
              : 'materialOnly',
          'brandProfileDiscounts': activeDiscounts,
        };

        projMutations.add({
          'id': p['cloudId'],
          'name': p['name'],
          'note': p['note'],
          'customerName': p['customerName'] ?? '',
          'customerPhone': p['customerPhone'] ?? '',
          'customerAddress': p['customerAddress'] ?? '',
          'customerContactId': p['customerContactId'],
          'status': p['status'] ?? 'DRAFT',
          'itemsJson': structuredItems,
          'pricingConfigJson': jsonEncode(pricingCfgMap),
          'costSummaryJson': p['costSummaryJson'] ?? '{}',
          'materialCost': roundedMatCost,
          'glassCost': roundedGlassCost,
          'hardwareCost': roundedHwCost,
          'laborCost': roundedLaborCost,
          'profitPercent': profitPct,
          'sellingSubtotal': roundedSellingSub,
          'vatEnabled': vatEnabled,
          'grandTotal': grandTotal,
          'updatedAt': p['updatedAt'],
          'deletedAt': p['deletedAt'],
        });
      }

      // Include ONLY genuinely dirty/tombstoned formula overrides, custom systems,
      // and price overrides so resetting `since` / `forceFullPull` NEVER re-uploads
      // hundreds of already-synced cached catalog rows (v0.3.32 timeout fix).
      final formulaMutations = session.canAccessOffice
          ? await db.listFormulaOverridesForSync(sinceIso: since, dirtyOnly: true)
          : <Map<String, dynamic>>[];
      final customSystemMutations = session.canAccessOffice
          ? await db.listCustomSystemsForSync(sinceIso: since, dirtyOnly: true)
          : <Map<String, dynamic>>[];
      final priceOverridesPush = session.canAccessOffice
          ? await db.listPriceOverridesForSync(sinceIso: since, dirtyOnly: true)
          : <Map<String, dynamic>>[];
      final companyDiscountsPush =
          (session.canAccessOffice && await db.isCompanyDiscountsDirty())
              ? Map<String, double>.from(shopDefs.brandProfileDiscounts)
              : null;
      final companyDiscountsUpdatedAt = companyDiscountsPush != null
          ? await db.getCompanyDiscountsUpdatedAt()
          : null;

      if (_sessionGeneration != syncGen) return _abortedSyncResult;

      final pushChunks = _buildPushChunks(
        since: since,
        pendingProjects: pendingProjects,
        projMutations: projMutations,
        formulaOverrides: formulaMutations,
        customSystems: customSystemMutations,
        priceOverrides: priceOverridesPush,
        companyProfileDiscounts: companyDiscountsPush,
        companyProfileDiscountsUpdatedAt: companyDiscountsUpdatedAt,
        pendingContacts: pendingContacts,
        pendingDocs: pendingDocs,
        pendingEmps: pendingEmps,
        pendingPayrollRuns: pendingPayrollRuns,
        pendingExps: pendingExps,
        pendingWhts: pendingWhts,
        pendingInventoryItems: pendingInventoryItems,
        pendingStockTxns: pendingStockTxns,
        pendingToolItems: pendingToolItems,
        pendingToolCheckouts: pendingToolCheckouts,
      );

      final bundleUri = Uri.parse('${session.serverUrl}/api/sync/bundle');
      final authHeaders = {'Authorization': 'Bearer ${session.token}'};
      final appliedProjectIds = <String>{};
      final rejectedProjectIds = <String>{};
      final forceDeltaIds = <String, Set<String>>{};
      final rekeyedNumbers = <String, dynamic>{};
      String? effectiveSince = since;

      // Snapshot exact pushed updatedAt timestamps so authoritative rollbacks
      // never fail under device clock skew or monotonic project timestamps.
      final pushedProjectUpdatedAt = <String, String>{};
      final pushedEntityUpdatedAt = <String, Map<String, String>>{
        'formulaOverrides': <String, String>{},
        'customSystems': <String, String>{},
        'priceOverrides': <String, String>{},
        'contacts': <String, String>{},
        'documents': <String, String>{},
        'employees': <String, String>{},
        'payrollRuns': <String, String>{},
        'expenses': <String, String>{},
        'whtCerts': <String, String>{},
        'inventoryItems': <String, String>{},
        'toolItems': <String, String>{},
        'toolCheckouts': <String, String>{},
      };
      for (final ch in pushChunks) {
        for (final p in ch.pendingProjects) {
          final cid = (p['cloudId'] as String? ?? '').trim();
          final upd = (p['updatedAt'] as String? ?? '').trim();
          if (cid.isNotEmpty && upd.isNotEmpty) {
            pushedProjectUpdatedAt[cid] = upd;
          }
        }
        for (final f in ch.formulaOverrides) {
          final pid = (f['patternId'] as String? ?? '').trim();
          final isDel = f['deletedAt'] != null;
          final upd = (f['updatedAt'] as String? ?? '').trim();
          if (pid.isNotEmpty && (isDel || upd.isNotEmpty)) {
            pushedEntityUpdatedAt['formulaOverrides']![pid] =
                isDel ? '__DELETED__' : upd;
          }
        }
        for (final s in ch.customSystems) {
          final sid = (s['id'] as String? ?? '').trim();
          final isDel = s['deletedAt'] != null;
          final upd = (s['updatedAt'] as String? ?? '').trim();
          if (sid.isNotEmpty && (isDel || upd.isNotEmpty)) {
            pushedEntityUpdatedAt['customSystems']![sid] =
                isDel ? '__DELETED__' : upd;
          }
        }
        for (final po in ch.priceOverrides) {
          final pk = (po['key'] as String? ?? '').trim();
          final isDel = po['deletedAt'] != null;
          final upd = (po['updatedAt'] as String? ?? '').trim();
          if (pk.isNotEmpty && (isDel || upd.isNotEmpty)) {
            pushedEntityUpdatedAt['priceOverrides']![pk] =
                isDel ? '__DELETED__' : upd;
          }
        }
        for (final c in ch.contacts) {
          pushedEntityUpdatedAt['contacts']![c.id] = c.updatedAt;
        }
        for (final d in ch.documents) {
          pushedEntityUpdatedAt['documents']![d.id] = d.updatedAt;
        }
        for (final e in ch.employees) {
          pushedEntityUpdatedAt['employees']![e.id] = e.updatedAt;
        }
        for (final r in ch.payrollRuns) {
          pushedEntityUpdatedAt['payrollRuns']![r.id] = r.updatedAt;
        }
        for (final e in ch.expenses) {
          pushedEntityUpdatedAt['expenses']![e.id] = e.updatedAt;
        }
        for (final w in ch.whtCerts) {
          pushedEntityUpdatedAt['whtCerts']![w.id] = w.updatedAt;
        }
        for (final inv in ch.inventoryItems) {
          pushedEntityUpdatedAt['inventoryItems']![inv.id] = inv.updatedAt;
        }
        for (final tl in ch.toolItems) {
          pushedEntityUpdatedAt['toolItems']![tl.id] = tl.updatedAt;
        }
        for (final chk in ch.toolCheckouts) {
          pushedEntityUpdatedAt['toolCheckouts']![chk.id] = chk.updatedAt;
        }
      }

      Map<String, Set<String>> parseChunkForceDelta(Map<String, dynamic> decodedChunk) {
        final out = <String, Set<String>>{};
        final raw = decodedChunk['forceDeltaIds'];
        if (raw is! Map) return out;
        for (final entry in raw.entries) {
          final k = entry.key.toString();
          final v = entry.value;
          if (v is List && v.isNotEmpty) {
            final target = out.putIfAbsent(k, () => <String>{});
            final mergedTarget = forceDeltaIds.putIfAbsent(k, () => <String>{});
            for (final item in v) {
              final s = item.toString().trim();
              if (s.isNotEmpty) {
                target.add(s);
                mergedTarget.add(s);
              }
            }
          }
        }
        return out;
      }

      // Fast single-roundtrip path when <= 1 small chunk (keeps 1 HTTP call for everyday syncs)
      bool useFastSingleRoundtrip = pushChunks.length == 1 &&
          pushChunks.first.estimatedBytes <= maxPushChunkBytes &&
          pushChunks.first.totalMutationCount <= 12;

      // ─── PHASE 1: CHUNKED PUSH (`pushOnly: true` + immediate SQLite checkpoint) ───
      bool phase1PermChanged = false;
      if (!useFastSingleRoundtrip && pushChunks.isNotEmpty) {
        final totalBatches = pushChunks.length;
        for (int i = 0; i < totalBatches; i++) {
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          final chunk = pushChunks[i];
          final curPending = await db.countPendingSyncItems(session: activeSession);
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: activeSession.displayName,
            userRole: activeSession.role,
            canViewPayroll: activeSession.canViewPayroll,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: 'กำลังส่งข้อมูลชุดที่ ${i + 1} / $totalBatches...',
            syncRevision: ++_syncRevision,
          );

          final chunkPayload = <String, dynamic>{
            'since': effectiveSince,
            'pushOnly': true,
            'mutations': chunk.toMutationsMap(),
          };

          final resp = await transport.postJson(
            bundleUri,
            chunkPayload,
            headers: authHeaders,
          );
          if (_sessionGeneration != syncGen) return _abortedSyncResult;

          if (resp.statusCode == 401) {
            return _handleUnauthorized(db, syncGen);
          }
          if (resp.statusCode != 200) {
            return _handleHttpError(db, activeSession, resp.statusCode, syncGen);
          }

          final chunkDecoded = jsonDecode(resp.body) as Map<String, dynamic>;
          final chunkUserUpdate = await _applyServerUserIfPresent(
            db,
            activeSession,
            chunkDecoded,
            syncGen,
          );
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          activeSession = chunkUserUpdate.session;
          if (chunkUserUpdate.permissionsChanged || chunkUserUpdate.downgraded) {
            phase1PermChanged = true;
            effectiveSince = null;
            appliedProjectIds.clear();
          }

          final confirmedProjectIds = _parseConfirmedProjectIds(chunkDecoded);
          if (confirmedProjectIds != null && !phase1PermChanged) {
            appliedProjectIds.addAll(confirmedProjectIds);
          }
          final chunkRejected = _parseConfirmedIdSet(chunkDecoded, 'rejectedProjectIds');
          if (chunkRejected != null) {
            rejectedProjectIds.addAll(chunkRejected);
          }
          final chunkForceDelta = parseChunkForceDelta(chunkDecoded);
          final chunkRekeyed = chunkDecoded['rekeyedNumbers'] as Map<String, dynamic>?;
          if (chunkRekeyed != null && chunkRekeyed.isNotEmpty) {
            rekeyedNumbers.addAll(chunkRekeyed);
          }

          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          // Checkpoint THIS chunk immediately in SQLite so retries skip already-uploaded data
          // (keeping forceDeltaIds rows pending until Phase 2 pulls the authoritative server copy)
          await _markChunkSynced(
            db,
            activeSession,
            chunk,
            confirmedProjectIds: confirmedProjectIds,
            confirmedStockTxnIds: _parseConfirmedStockTxnIds(chunkDecoded),
            rejectedStockTxnIds:
                _parseConfirmedIdSet(chunkDecoded, 'rejectedStockTxnIds'),
            confirmedToolItemIds: _parseConfirmedToolItemIds(chunkDecoded),
            confirmedToolCheckoutIds: _parseConfirmedToolCheckoutIds(chunkDecoded),
            rejectedToolCheckoutIds:
                _parseConfirmedIdSet(chunkDecoded, 'rejectedToolCheckoutIds'),
            skipForceDeltaIds: chunkForceDelta,
          );
          if (_sessionGeneration != syncGen) return _abortedSyncResult;

          final remainingPending =
              await db.countPendingSyncItems(session: activeSession);
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: activeSession.displayName,
            userRole: activeSession.role,
            canViewPayroll: activeSession.canViewPayroll,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: remainingPending,
            progressMessage: i + 1 < totalBatches
                ? 'กำลังส่งข้อมูลชุดที่ ${i + 2} / $totalBatches...'
                : 'กำลังดึงข้อมูลอัปเดตจากคลาวด์...',
            syncRevision: ++_syncRevision,
          );
        }
      }

      // ─── PHASE 2: PAGINATED DELTA PULL (hasMore / pullCursor / toolPullCursor / snapshotAt) ───
      String? pullCursor;
      String? toolPullCursor;
      String? snapshotAt;
      String? firstServerTime;
      int pulled = 0;
      int page = 0;
      bool hasMore = true;
      bool pullTruncated = false;
      bool restartedPullAfterPermChange = false;

      while (hasMore && page < maxPullPages) {
        if (_sessionGeneration != syncGen) return _abortedSyncResult;
        page++;
        if (page > 1) {
          final curPending =
              await db.countPendingSyncItems(session: activeSession);
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: activeSession.displayName,
            userRole: activeSession.role,
            canViewPayroll: activeSession.canViewPayroll,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: (toolPullCursor != null && pullCursor == null)
                ? 'กำลังดึงข้อมูลเครื่องมือหน้า $page...'
                : 'กำลังดึงข้อมูลโปรเจกต์หน้า $page...',
            syncRevision: ++_syncRevision,
          );
        } else if (!useFastSingleRoundtrip && pushChunks.isNotEmpty) {
          final curPending =
              await db.countPendingSyncItems(session: activeSession);
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          state.value = CloudSyncState(
            loggedIn: true,
            syncing: true,
            userDisplayName: activeSession.displayName,
            userRole: activeSession.role,
            canViewPayroll: activeSession.canViewPayroll,
            lastSyncedAt: prev.lastSyncedAt,
            pendingCount: curPending,
            progressMessage: 'กำลังดึงข้อมูลอัปเดตจากคลาวด์...',
            syncRevision: ++_syncRevision,
          );
        }

        final pullPayload = <String, dynamic>{
          'since': effectiveSince,
          'supportsToolPagination': true,
          if (pullCursor != null && pullCursor.isNotEmpty) 'pullCursor': pullCursor,
          if (toolPullCursor != null && toolPullCursor.isNotEmpty)
            'toolPullCursor': toolPullCursor,
          if (snapshotAt != null && snapshotAt.isNotEmpty) 'snapshotAt': snapshotAt,
          if (appliedProjectIds.isNotEmpty)
            'excludeProjectIds': appliedProjectIds.toList(),
          if (page == 1 && rejectedProjectIds.isNotEmpty)
            'rejectedProjectIds': rejectedProjectIds.toList(),
          if ((page == 1 || toolPullCursor != null) && forceDeltaIds.isNotEmpty)
            'forceDeltaIds': forceDeltaIds.map((k, v) => MapEntry(k, v.toList())),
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
        if (_sessionGeneration != syncGen) return _abortedSyncResult;

        if (resp.statusCode == 401) {
          return _handleUnauthorized(db, syncGen);
        }
        if (resp.statusCode != 200) {
          return _handleHttpError(db, activeSession, resp.statusCode, syncGen);
        }

        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final respServerTime =
            decoded['serverTime'] as String? ?? DateTime.now().toUtc().toIso8601String();

        // Sync role/permission updates immediately BEFORE marking mutations or applying delta
        final userUpdate = await _applyServerUserIfPresent(
          db,
          activeSession,
          decoded,
          syncGen,
        );
        if (_sessionGeneration != syncGen) return _abortedSyncResult;
        activeSession = userUpdate.session;

        final pageConfirmedProjIds = _parseConfirmedProjectIds(decoded);
        if (pageConfirmedProjIds != null &&
            !userUpdate.permissionsChanged &&
            !userUpdate.downgraded) {
          appliedProjectIds.addAll(pageConfirmedProjIds);
        }
        final pageRejectedProjIds =
            _parseConfirmedIdSet(decoded, 'rejectedProjectIds');
        if (pageRejectedProjIds != null) {
          rejectedProjectIds.addAll(pageRejectedProjIds);
        }

        if (page == 1) {
          final snap = decoded['snapshotAt'] as String?;
          firstServerTime = (snap != null && snap.isNotEmpty) ? snap : respServerTime;
          snapshotAt = firstServerTime;
          final pageForceDelta = parseChunkForceDelta(decoded);

          // Fast path: mark the single combined chunk as synced now that HTTP 200 returned
          if (useFastSingleRoundtrip) {
            if (_sessionGeneration != syncGen) return _abortedSyncResult;
            await _markChunkSynced(
              db,
              activeSession,
              pushChunks.first,
              confirmedProjectIds: pageConfirmedProjIds,
              confirmedStockTxnIds: _parseConfirmedStockTxnIds(decoded),
              rejectedStockTxnIds:
                  _parseConfirmedIdSet(decoded, 'rejectedStockTxnIds'),
              confirmedToolItemIds: _parseConfirmedToolItemIds(decoded),
              confirmedToolCheckoutIds: _parseConfirmedToolCheckoutIds(decoded),
              rejectedToolCheckoutIds:
                  _parseConfirmedIdSet(decoded, 'rejectedToolCheckoutIds'),
              skipForceDeltaIds: pageForceDelta,
            );
          }
        }

        final pageRekeyed = decoded['rekeyedNumbers'] as Map<String, dynamic>?;
        if (pageRekeyed != null && pageRekeyed.isNotEmpty) {
          rekeyedNumbers.addAll(pageRekeyed);
        }

        // If permissions changed mid-pull while using a delta `since` or on Page 2+
        // (where Page 1's non-project ERP/inventory cache was just purged), restart
        // Phase 2 once from since=null so permitted tables repopulate cleanly right now.
        if (userUpdate.permissionsChanged || userUpdate.downgraded) {
          appliedProjectIds.clear();
          final needsFullPullRestart =
              (effectiveSince != null && effectiveSince.isNotEmpty) || page > 1;
          if (needsFullPullRestart && !restartedPullAfterPermChange) {
            restartedPullAfterPermChange = true;
            effectiveSince = null;
            pullCursor = null;
            toolPullCursor = null;
            snapshotAt = null;
            firstServerTime = null;
            page = 0;
            hasMore = true;
            useFastSingleRoundtrip = false;
            continue;
          } else if (needsFullPullRestart) {
            resetLastSyncedAt = true;
          }
        }

        // Apply Company Profile only when non-null (Page 2+ omits company)
        final company = decoded['company'] as Map<String, dynamic>?;
        if (company != null) {
          if (_sessionGeneration != syncGen) return _abortedSyncResult;
          await _applyCompanyProfile(
            db,
            company,
            canAccessOffice: activeSession.canAccessOffice,
          );
        }

        if (_sessionGeneration != syncGen) return _abortedSyncResult;
        final delta = decoded['delta'] as Map<String, dynamic>? ?? const {};
        pulled += await _applyDelta(
          db,
          delta,
          respServerTime,
          canAccessOffice: activeSession.canAccessOffice,
          syncStartedAt: syncStartedAt,
          forceOverwriteProjectIds: rejectedProjectIds,
          pushedProjectUpdatedAt: pushedProjectUpdatedAt,
          forceDeltaIds: forceDeltaIds,
          pushedEntityUpdatedAt: pushedEntityUpdatedAt,
          syncGen: syncGen,
        );
        if (_sessionGeneration != syncGen) return _abortedSyncResult;

        final nextCursor = decoded['nextCursor'] as String?;
        final nextToolCursor = decoded['nextToolCursor'] as String?;
        final serverHasMore = decoded['hasMore'] == true;
        final hasProjectNext = nextCursor != null &&
            nextCursor.isNotEmpty &&
            nextCursor != pullCursor;
        final hasToolNext = nextToolCursor != null &&
            nextToolCursor.isNotEmpty &&
            nextToolCursor != toolPullCursor;
        final more = serverHasMore && (hasProjectNext || hasToolNext);
        if (serverHasMore && !more) {
          pullTruncated = true;
        }
        hasMore = more;
        pullCursor = hasProjectNext ? nextCursor : null;
        toolPullCursor = hasToolNext ? nextToolCursor : null;
      }

      if (hasMore) {
        pullTruncated = true;
      }

      if (_sessionGeneration != syncGen) return _abortedSyncResult;

      // Refresh in-memory SeedRepository caches ONCE after all pull pages finish
      await SeedRepository.instance.reloadFormulaOverrides();
      await SeedRepository.instance.reloadCustomSystems();

      if (_sessionGeneration != syncGen) return _abortedSyncResult;
      if (resetLastSyncedAt) {
        await db.saveLastSyncedAt(null);
      } else if (!pullTruncated && firstServerTime != null) {
        await db.saveLastSyncedAt(firstServerTime);
      }
      if (_sessionGeneration != syncGen) return _abortedSyncResult;
      _syncInFlight = false;
      if (pullTruncated) {
        const msg = 'ดึงข้อมูลจากคลาวด์ยังไม่ครบทุกหน้า กรุณากดซิงค์อีกครั้ง';
        final pending = await db.countPendingSyncItems(session: activeSession);
        final lastSynced = await db.getLastSyncedAt();
        if (_sessionGeneration != syncGen) return _abortedSyncResult;
        state.value = CloudSyncState(
          loggedIn: true,
          syncing: false,
          userDisplayName: activeSession.displayName,
          userRole: activeSession.role,
          canViewPayroll: activeSession.canViewPayroll,
          lastSyncedAt: lastSynced,
          pendingCount: pending,
          lastError: msg,
          syncRevision: ++_syncRevision,
        );
        return CloudSyncResult(
          ok: false,
          message: msg,
          pulledCount: pulled,
        );
      }
      _lastAutoSyncAt = DateTime.now();
      await refreshStateFromLocal(clearError: true);

      final pushedTotal = projMutations.length +
          formulaMutations.length +
          customSystemMutations.length +
          priceOverridesPush.length +
          (companyDiscountsPush != null ? 1 : 0) +
          pendingContacts.length +
          pendingDocs.length +
          pendingEmps.length +
          pendingPayrollRuns.length +
          pendingExps.length +
          pendingWhts.length +
          pendingInventoryItems.length +
          pendingStockTxns.length +
          pendingToolItems.length +
          pendingToolCheckouts.length;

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
      if (_sessionGeneration != syncGen) return _abortedSyncResult;
      _syncInFlight = false;
      final db = AppDatabase.instance;
      int pending = 0;
      String? lastSynced;
      try {
        pending = await db.countPendingSyncItems(session: activeSession);
        lastSynced = await db.getLastSyncedAt();
      } catch (_) {
        return _abortedSyncResult;
      }
      if (_sessionGeneration != syncGen) return _abortedSyncResult;
      final errStr = e.toString();
      final isTimeoutErr = errStr.contains('TimeoutException');
      final isNetworkErr = e is SocketException ||
          e is HttpException ||
          isTimeoutErr ||
          errStr.contains('Failed host lookup') ||
          errStr.contains('Connection');
      final friendlyMsg = isTimeoutErr
          ? 'เชื่อมต่อคลาวด์ช้าเกินกำหนด (หมดเวลารอ) — ข้อมูลเก็บในเครื่องแล้ว กรุณากดซิงค์ใหม่อีกครั้ง'
          : (isNetworkErr
              ? 'เชื่อมต่อคลาวด์ไม่สำเร็จ (เน็ตช้าหรือออฟไลน์) — ข้อมูลเก็บในเครื่องแล้ว กรุณากดซิงค์ใหม่เมื่อออนไลน์'
              : 'ซิงค์คลาวด์ไม่สำเร็จ: $errStr');
      state.value = CloudSyncState(
        loggedIn: true,
        syncing: false,
        userDisplayName: activeSession.displayName,
        userRole: activeSession.role,
        canViewPayroll: activeSession.canViewPayroll,
        lastSyncedAt: lastSynced,
        pendingCount: pending,
        lastError: friendlyMsg,
        syncRevision: ++_syncRevision,
      );
      return CloudSyncResult(
        ok: false,
        message: friendlyMsg,
      );
    }
  }

  /// Publishes (or updates) an APK calculator/project `SavedQuotation` to Cloud ERP
  /// (`POST /api/erp/share-link`) and returns an instant public A4 share URL (`/share/doc/[id]?t=...`)
  /// ready to copy & paste into LINE or LINE@ (LINE Official Account).
  Future<CloudShareLinkResult> publishSavedQuotationShareLink(
    SavedQuotation qt,
  ) async {
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final session = access.session;
      if (access.expired || session == null || !session.canAccessOffice) {
        return const CloudShareLinkResult(
          ok: false,
          message:
              'กรุณาเข้าสู่ระบบบัญชีเจ้าของร้านหรือออฟฟิศที่เมนู "ซิงค์คลาวด์" ก่อนสร้างลิงก์แชร์',
        );
      }

      final shareDocId = qt.id != null
          ? await db.getOrCreateQuotationCloudShareId(qt.id!)
          : db.generateLocalId('qts');
      final projectCloudId = await db.getProjectCloudId(qt.projectId);
      final baseUrl = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/api/erp/share-link');

      final resp = await transport.postJson(
        uri,
        <String, dynamic>{
          'kind': 'saved_quotation',
          'shareDocId': shareDocId,
          if (projectCloudId != null && projectCloudId.isNotEmpty)
            'projectCloudId': projectCloudId,
          'qtNumber': qt.qtNumber,
          'docTitle': qt.docTitle,
          'mode': qt.mode,
          'issueDate': qt.issueDate,
          'validUntil': qt.validUntil,
          'customerName': qt.customerName,
          'customerEntityType': qt.customerEntityType,
          'customerTaxId': qt.customerTaxId,
          'customerBranch': qt.customerBranch,
          'customerAddress': qt.customerAddress,
          'customerPostalCode': qt.customerPostalCode,
          'customerContactPerson': qt.customerContactPerson,
          'customerContact': qt.customerContact,
          'customerEmail': qt.customerEmail,
          'projectName': qt.projectName,
          'projectLocation': qt.projectLocation,
          'lines': qt.lines.map((e) => e.toJson()).toList(),
          'lumpSumPrice': qt.lumpSumPrice,
          'discount': qt.discount,
          'vatEnabled': qt.vatEnabled,
          'subtotal': qt.subtotal,
          'vatAmount': qt.vatAmount,
          'netTotal': qt.netTotal,
          'paymentTerms': qt.paymentTerms,
          'leadTime': qt.leadTime,
          'warranty': qt.warranty,
          'remarks': qt.remarks,
          'revisionTag': qt.revisionTag,
        },
        headers: <String, String>{
          'Authorization': 'Bearer ${session.token}',
        },
      );

      return _parseShareLinkHttpResponse(resp);
    } catch (e) {
      return const CloudShareLinkResult(
        ok: false,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตเพื่อสร้างลิงก์แชร์ได้ กรุณาตรวจสอบสัญญาณเน็ตแล้วลองใหม่',
      );
    }
  }

  /// Publishes (if still pending local sync) and returns the public A4 share URL
  /// for an `ErpDocumentModel` (`QT`, `BL`, `TIV`, `RC`, `CN`, `DN`, `PO`).
  Future<CloudShareLinkResult> publishErpDocShareLink(
    ErpDocumentModel doc,
  ) async {
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final session = access.session;
      if (access.expired || session == null || !session.canAccessOffice) {
        return const CloudShareLinkResult(
          ok: false,
          message:
              'กรุณาเข้าสู่ระบบบัญชีเจ้าของร้านหรือออฟฟิศที่เมนู "ซิงค์คลาวด์" ก่อนสร้างลิงก์แชร์',
        );
      }

      final latest = await db.getErpDocument(doc.id) ?? doc;
      final baseUrl = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/api/erp/share-link');

      final resp = await transport.postJson(
        uri,
        <String, dynamic>{
          'kind': 'erp_doc',
          'docId': latest.id,
          'doc': latest.toCloudJson(),
        },
        headers: <String, String>{
          'Authorization': 'Bearer ${session.token}',
        },
      );

      final parsed = _parseShareLinkHttpResponse(resp);
      if (parsed.ok && latest.syncStatus == 'pending') {
        syncNow();
      }
      return parsed;
    } catch (e) {
      return const CloudShareLinkResult(
        ok: false,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตเพื่อสร้างลิงก์แชร์ได้ กรุณาตรวจสอบสัญญาณเน็ตแล้วลองใหม่',
      );
    }
  }

  /// Syncs pending tool checkouts if needed and returns the public signed A4
  /// share URL for a multi-tool checkout/return slip (`/share/tool-slip/[slipNo]?t=...`).
  Future<CloudShareLinkResult> publishToolSlipShareLink(String slipNo) async {
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final session = access.session;
      if (access.expired || session == null) {
        return const CloudShareLinkResult(
          ok: false,
          message:
              'กรุณาเข้าสู่ระบบที่เมนู "ซิงค์คลาวด์" ก่อนสร้างลิงก์แชร์ใบเบิกเครื่องมือ',
        );
      }

      // Ensure pending local checkouts/signatures are uploaded first so the public page shows them
      final pending = await db.listPendingToolCheckouts();
      if (pending.any((c) => c.effectiveSlipNo == slipNo)) {
        await syncNow();
      }

      final baseUrl = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/api/erp/share-link');
      final resp = await transport.postJson(
        uri,
        <String, dynamic>{
          'kind': 'tool_slip',
          'slipNo': slipNo,
        },
        headers: <String, String>{
          'Authorization': 'Bearer ${session.token}',
        },
      );
      return _parseShareLinkHttpResponse(resp);
    } catch (e) {
      return const CloudShareLinkResult(
        ok: false,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตเพื่อสร้างลิงก์แชร์ใบเบิกได้ กรุณาตรวจสอบสัญญาณเน็ตแล้วลองใหม่',
      );
    }
  }

  /// Publishes (or updates) a `SavedProject` document snapshot (`kind: "project"`)
  /// to Cloud ERP (`POST /api/erp/share-link`) and returns a signed public A4
  /// share URL (`/share/project/[id]?t=...`) ready for LINE & LINE@ (LINE OA).
  Future<CloudShareLinkResult> publishProjectShareLink(
    SavedProject project,
    ProjectPdfOptions options, {
    PricingSummary? pricingSummary,
    bool? useItemOwnMaterialSpecs,
  }) async {
    try {
      final db = AppDatabase.instance;
      final access = await db.getCloudAccessState();
      final session = access.session;
      if (access.expired || session == null) {
        return const CloudShareLinkResult(
          ok: false,
          message:
              'กรุณาเข้าสู่ระบบที่เมนู "ซิงค์คลาวด์" ก่อนสร้างลิงก์แชร์เอกสารโครงการเข้า LINE / LINE@',
        );
      }

      final allowPrices = session.canAccessOffice &&
          options.includePrices &&
          pricingSummary != null;
      final safeOptions = ProjectPdfOptions(
        includeSummary: options.includeSummary,
        includeCutList: options.includeCutList,
        includeBarOpt: options.includeBarOpt,
        includeBom: options.includeBom,
        includePrices: allowPrices,
        includeMaterialImages: options.includeMaterialImages,
      );

      final cloudId = project.id != null
          ? (await db.getProjectCloudId(project.id!)) ??
              db.generateLocalId('prj')
          : db.generateLocalId('prj');

      final structuredItems = List.generate(project.items.length, (i) {
        final it = project.items[i];
        final rawAsset = AluproImageRegistry.instance
                .resolvePatternAsset(it.patternId)
                ?.trim() ??
            '';
        final imageUrl = rawAsset.startsWith('/assets/')
            ? rawAsset
            : (rawAsset.startsWith('assets/') ? '/$rawAsset' : '');
        return <String, dynamic>{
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
            pricingConfig: null,
          ),
          'sizeSummary': QuotationSpecFormatter.formatQuotationSize(it),
          'imageUrl': imageUrl,
          'totalUnits': it.totalUnits > 0 ? it.totalUnits : 1,
          'openingAreaSqM': PricingEngine.round2(it.totalOpeningAreaSqM),
          'sizeRows': it.sizeRows.map((s) => s.toJson()).toList(),
          'fullItem': it.toMap(),
        };
      });

      final shareSnapshot = ProjectPdfGenerator.buildShareSnapshot(
        project,
        safeOptions,
        pricingSummary: allowPrices ? pricingSummary : null,
        useItemOwnMaterialSpecs: useItemOwnMaterialSpecs,
      );

      final baseUrl = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/api/erp/share-link');
      final totalUnits = project.items.fold(0, (s, i) => s + i.totalUnits);

      final resp = await transport.postJson(
        uri,
        <String, dynamic>{
          'kind': 'project',
          'projectId': cloudId,
          'totalUnits': totalUnits,
          'options': <String, dynamic>{
            'includeSummary': safeOptions.includeSummary,
            'includeCutList': safeOptions.includeCutList,
            'includeBarOpt': safeOptions.includeBarOpt,
            'includeBom': safeOptions.includeBom,
            'includePrices': safeOptions.includePrices,
            'includeMaterialImages': safeOptions.includeMaterialImages,
          },
          'project': <String, dynamic>{
            'id': cloudId,
            'name': project.name,
            'note': project.note,
            'customerName': project.customerName,
            'customerPhone': project.customerPhone,
            'customerAddress': project.customerAddress,
            'itemsJson': structuredItems,
          },
          'shareSnapshot': shareSnapshot,
        },
        headers: <String, String>{
          'Authorization': 'Bearer ${session.token}',
        },
      );

      return _parseShareLinkHttpResponse(resp);
    } catch (e) {
      return const CloudShareLinkResult(
        ok: false,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตเพื่อสร้างลิงก์แชร์เอกสารโครงการได้ กรุณาตรวจสอบสัญญาณเน็ตแล้วลองใหม่',
      );
    }
  }

  /// Pulls strictly read-only, non-financial shop tool stock, active checkout
  /// slips, return history, and signatures from `/api/public/tools-status` so
  /// unauthenticated Technician Mode devices always see live tool status.
  Future<CloudSyncResult> pullPublicToolsStatus() async {
    final db = AppDatabase.instance;
    try {
      final serverUrl = (await db.getCloudServerUrl())
          .trim()
          .replaceAll(RegExp(r'/+$'), '');
      if (serverUrl.isEmpty) {
        return const CloudSyncResult(
          ok: false,
          message: 'ไม่พบที่อยู่เซิร์ฟเวอร์คลาวด์',
        );
      }
      final uri = Uri.parse('$serverUrl/api/public/tools-status');
      final resp = await transport.postJson(uri, const <String, dynamic>{});
      if (resp.statusCode != 200) {
        return CloudSyncResult(
          ok: false,
          message: 'ดึงข้อมูลเครื่องมือจากคลาวด์ไม่สำเร็จ (${resp.statusCode})',
        );
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
        return const CloudSyncResult(
          ok: false,
          message: 'รูปแบบข้อมูลเครื่องมือจากเซิร์ฟเวอร์ไม่ถูกต้อง',
        );
      }

      final rawTools = decoded['tools'] as List<dynamic>? ?? const [];
      final rawCheckouts = decoded['checkouts'] as List<dynamic>? ?? const [];
      final toolModels = <ErpToolItemModel>[];
      final chkModels = <ErpToolCheckoutModel>[];
      final touchedTools = <String>{};
      final activeServerToolIds = <String>{};
      final activeServerCheckoutIds = <String>{};

      for (final raw in rawTools) {
        if (raw is! Map<String, dynamic>) continue;
        final model = ErpToolItemModel.fromCloudJson(
          raw,
          syncStatus: 'synced',
        );
        toolModels.add(model);
        touchedTools.add(model.id);
        activeServerToolIds.add(model.id);
      }
      for (final raw in rawCheckouts) {
        if (raw is! Map<String, dynamic>) continue;
        final chk = ErpToolCheckoutModel.fromCloudJson(
          raw,
          syncStatus: 'synced',
        );
        chkModels.add(chk);
        if (chk.toolId.isNotEmpty) touchedTools.add(chk.toolId);
        activeServerCheckoutIds.add(chk.id);
      }

      final sqlDb = await db.database;
      await sqlDb.transaction((txn) async {
        for (final model in toolModels) {
          await txn.insert(
            'erp_tool_items',
            model.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final chk in chkModels) {
          await txn.insert(
            'erp_tool_checkouts',
            chk.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        // Prune locally cached synced rows that were deleted on the server
        final existingChks = await txn.query(
          'erp_tool_checkouts',
          columns: ['id', 'tool_id'],
          where: "sync_status = 'synced'",
        );
        for (final r in existingChks) {
          final cid = r['id'] as String? ?? '';
          if (cid.isNotEmpty && !activeServerCheckoutIds.contains(cid)) {
            await txn.delete(
              'erp_tool_checkouts',
              where: 'id = ?',
              whereArgs: [cid],
            );
            final tid = r['tool_id'] as String? ?? '';
            if (tid.isNotEmpty) touchedTools.add(tid);
          }
        }
        final existingTools = await txn.query(
          'erp_tool_items',
          columns: ['id'],
          where: "sync_status = 'synced' AND deleted_at IS NULL",
        );
        for (final r in existingTools) {
          final tid = r['id'] as String? ?? '';
          if (tid.isNotEmpty && !activeServerToolIds.contains(tid)) {
            await txn.delete(
              'erp_tool_items',
              where: 'id = ?',
              whereArgs: [tid],
            );
          }
        }
      });

      for (final tid in touchedTools) {
        if (await db.getErpToolItem(tid) != null) {
          await db.recomputeLocalToolCheckedOutQty(tid);
        }
      }

      final cur = state.value;
      state.value = CloudSyncState(
        loggedIn: cur.loggedIn,
        syncing: cur.syncing,
        userDisplayName: cur.userDisplayName,
        userRole: cur.userRole,
        canViewPayroll: cur.canViewPayroll,
        sessionExpired: cur.sessionExpired,
        sessionError: cur.sessionError,
        lastSyncedAt: cur.lastSyncedAt,
        pendingCount: cur.pendingCount,
        lastError: cur.lastError,
        progressMessage: cur.progressMessage,
        syncRevision: cur.syncRevision + 1,
      );
      return CloudSyncResult(
        ok: true,
        pulledCount: rawTools.length + rawCheckouts.length,
        message:
            'อัปเดตข้อมูลเครื่องมือแล้ว (${rawTools.length} รายการ · ใบเบิก ${rawCheckouts.length} รายการ)',
      );
    } catch (_) {
      return const CloudSyncResult(
        ok: false,
        message: 'ไม่สามารถเชื่อมต่ออินเทอร์เน็ต (แสดงข้อมูลเครื่องมือล่าสุดในเครื่อง)',
      );
    }
  }

  /// Pushes unsynced local Work Handover (`HO`) digital signatures captured in
  /// Technician Mode (online or offline) to `/api/public/handovers/sign`.
  Future<CloudSyncResult> pushPendingHandoverSignatures() async {
    final db = AppDatabase.instance;
    final pendingDocs = await db.listPendingHandoverDocuments();
    final signable = pendingDocs.where((d) => d.hasAnyHandoverSignature).toList();
    if (signable.isEmpty) {
      return const CloudSyncResult(
        ok: true,
        pushedCount: 0,
        message: 'ไม่มีลายเซ็นใบส่งมอบงานค้างซิงค์',
      );
    }

    final serverUrl = (await db.getCloudServerUrl())
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (serverUrl.isEmpty) {
      return const CloudSyncResult(
        ok: false,
        message: 'ไม่พบที่อยู่เซิร์ฟเวอร์คลาวด์',
      );
    }

    int pushed = 0;
    int reconciledLocked = 0;
    int failed = 0;
    String? lastErrorMessage;

    final uri = Uri.parse('$serverUrl/api/public/handovers/sign');
    for (final doc in signable) {
      try {
        final resp = await transport.postJson(
          uri,
          <String, dynamic>{
            'id': doc.id,
            'customerSignature': doc.customerSignature,
            'customerSignedName': doc.customerSignedName,
            'customerSignedAt': doc.customerSignedAt,
            'delivererSignature': doc.delivererSignature,
            'delivererSignedName': doc.delivererSignedName,
            'delivererSignedAt': doc.delivererSignedAt,
          },
        );
        Map<String, dynamic> decoded = const <String, dynamic>{};
        try {
          final parsed = jsonDecode(resp.body);
          if (parsed is Map<String, dynamic>) decoded = parsed;
        } catch (_) {}

        if (resp.statusCode == 200 && decoded['ok'] == true) {
          final rawHo = decoded['handover'];
          if (rawHo is Map<String, dynamic>) {
            final syncedModel = ErpDocumentModel.fromCloudJson(
              rawHo,
              syncStatus: 'synced',
            ).sanitizedForTechnicianMode();
            await db.upsertErpDocument(syncedModel);
          } else {
            await db.upsertErpDocument(
              doc.copyWithHandoverSignatures(syncStatus: 'synced'),
            );
          }
          pushed++;
        } else if (resp.statusCode == 409 && decoded['alreadySigned'] == true) {
          final rawHo = decoded['handover'];
          if (rawHo is Map<String, dynamic>) {
            final serverModel = ErpDocumentModel.fromCloudJson(
              rawHo,
              syncStatus: 'synced',
            ).sanitizedForTechnicianMode();
            await db.upsertErpDocument(serverModel);
          }
          reconciledLocked++;
          lastErrorMessage = decoded['error'] as String?;
        } else {
          failed++;
          lastErrorMessage =
              (decoded['error'] as String?)?.trim().isNotEmpty == true
                  ? decoded['error'] as String
                  : 'ซิงค์ลายเซ็นไม่สำเร็จ (${resp.statusCode})';
        }
      } catch (_) {
        failed++;
        lastErrorMessage = 'ไม่สามารถเชื่อมต่ออินเทอร์เน็ต (เก็บลายเซ็นไว้ในเครื่องแล้ว)';
      }
    }

    await refreshStateFromLocal();
    final cur = state.value;
    state.value = CloudSyncState(
      loggedIn: cur.loggedIn,
      syncing: cur.syncing,
      userDisplayName: cur.userDisplayName,
      userRole: cur.userRole,
      canViewPayroll: cur.canViewPayroll,
      sessionExpired: cur.sessionExpired,
      sessionError: cur.sessionError,
      lastSyncedAt: cur.lastSyncedAt,
      pendingCount: cur.pendingCount,
      lastError: cur.lastError,
      progressMessage: cur.progressMessage,
      syncRevision: cur.syncRevision + 1,
    );

    if (failed == 0 && reconciledLocked == 0) {
      return CloudSyncResult(
        ok: true,
        pushedCount: pushed,
        message: 'ซิงค์ลายเซ็นใบส่งมอบงานขึ้นคลาวด์แล้ว ($pushed ฉบับ)',
      );
    }
    if (failed == 0 && reconciledLocked > 0) {
      return CloudSyncResult(
        ok: pushed > 0,
        pushedCount: pushed,
        message: lastErrorMessage ??
            'ใบส่งมอบบางฉบับมีลายเซ็นล็อกไว้บนระบบแล้ว (อัปเดตข้อมูลล่าสุดจากคลาวด์แล้ว)',
      );
    }
    return CloudSyncResult(
      ok: false,
      pushedCount: pushed,
      message: lastErrorMessage ??
          'บันทึกลายเซ็นในเครื่องแล้ว (รอซิงค์เมื่อมีอินเทอร์เน็ต)',
    );
  }

  /// Synchronizes non-financial Work Handover (`HO`) certificates for Technician Mode:
  /// 1) Pushes any pending local offline signatures first via `/api/public/handovers/sign`.
  /// 2) Pulls active sanitized `HO` list from `/api/public/handovers` without overwriting
  ///    any local unsynced `'pending'` rows.
  Future<CloudSyncResult> syncPublicHandovers() async {
    final db = AppDatabase.instance;
    final pushRes = await pushPendingHandoverSignatures();
    try {
      final serverUrl = (await db.getCloudServerUrl())
          .trim()
          .replaceAll(RegExp(r'/+$'), '');
      if (serverUrl.isEmpty) {
        return const CloudSyncResult(
          ok: false,
          message: 'ไม่พบที่อยู่เซิร์ฟเวอร์คลาวด์',
        );
      }
      final uri = Uri.parse('$serverUrl/api/public/handovers');
      final resp = await transport.postJson(uri, const <String, dynamic>{});
      if (resp.statusCode != 200) {
        return CloudSyncResult(
          ok: false,
          pushedCount: pushRes.pushedCount,
          message: 'ดึงใบส่งมอบงานจากคลาวด์ไม่สำเร็จ (${resp.statusCode})',
        );
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
        return CloudSyncResult(
          ok: false,
          pushedCount: pushRes.pushedCount,
          message: 'รูปแบบข้อมูลใบส่งมอบงานจากเซิร์ฟเวอร์ไม่ถูกต้อง',
        );
      }

      final rawHandovers = decoded['handovers'] as List<dynamic>? ?? const [];
      final hoModels = <ErpDocumentModel>[];
      final activeServerHoIds = <String>{};

      for (final raw in rawHandovers) {
        if (raw is! Map<String, dynamic>) continue;
        final model = ErpDocumentModel.fromCloudJson(
          raw,
          syncStatus: 'synced',
        ).sanitizedForTechnicianMode();
        if (model.docType != 'HO') continue;
        hoModels.add(model);
        activeServerHoIds.add(model.id);
      }

      final sqlDb = await db.database;
      await sqlDb.transaction((txn) async {
        final pendingRows = await txn.query(
          'erp_documents',
          columns: ['id'],
          where: "doc_type = 'HO' AND sync_status != 'synced'",
        );
        final pendingIds = pendingRows
            .map((r) => (r['id'] as String?) ?? '')
            .where((id) => id.isNotEmpty)
            .toSet();

        for (final model in hoModels) {
          if (pendingIds.contains(model.id)) continue;
          await txn.insert(
            'erp_documents',
            model.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        // Prune locally cached synced HO docs that were deleted/cancelled on server
        final existingSynced = await txn.query(
          'erp_documents',
          columns: ['id'],
          where: "doc_type = 'HO' AND sync_status = 'synced'",
        );
        for (final r in existingSynced) {
          final hid = (r['id'] as String?) ?? '';
          if (hid.isNotEmpty && !activeServerHoIds.contains(hid)) {
            await txn.delete(
              'erp_documents',
              where: 'id = ?',
              whereArgs: [hid],
            );
          }
        }
      });

      await refreshStateFromLocal();
      final cur = state.value;
      state.value = CloudSyncState(
        loggedIn: cur.loggedIn,
        syncing: cur.syncing,
        userDisplayName: cur.userDisplayName,
        userRole: cur.userRole,
        canViewPayroll: cur.canViewPayroll,
        sessionExpired: cur.sessionExpired,
        sessionError: cur.sessionError,
        lastSyncedAt: cur.lastSyncedAt,
        pendingCount: cur.pendingCount,
        lastError: cur.lastError,
        progressMessage: cur.progressMessage,
        syncRevision: cur.syncRevision + 1,
      );

      final pushNote =
          pushRes.pushedCount > 0 ? ' · ส่งลายเซ็นแล้ว ${pushRes.pushedCount} ฉบับ' : '';
      return CloudSyncResult(
        ok: true,
        pushedCount: pushRes.pushedCount,
        pulledCount: hoModels.length,
        message: 'อัปเดตใบส่งมอบงานแล้ว (${hoModels.length} ฉบับ$pushNote)',
      );
    } catch (_) {
      return CloudSyncResult(
        ok: false,
        pushedCount: pushRes.pushedCount,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ต (แสดงใบส่งมอบงานล่าสุดในเครื่อง)',
      );
    }
  }

  CloudShareLinkResult _parseShareLinkHttpResponse(CloudHttpResponse resp) {
    Map<String, dynamic> decoded = const <String, dynamic>{};
    try {
      final raw = jsonDecode(resp.body);
      if (raw is Map<String, dynamic>) decoded = raw;
    } catch (_) {}

    if (resp.statusCode == 200) {
      final shareUrl = (decoded['shareUrl'] as String?)?.trim() ?? '';
      final shareText = (decoded['shareText'] as String?)?.trim() ?? shareUrl;
      final docId = (decoded['docId'] as String?)?.trim() ?? '';
      final docNumber = (decoded['docNumber'] as String?)?.trim() ?? '';
      if (shareUrl.isNotEmpty) {
        return CloudShareLinkResult(
          ok: true,
          docId: docId,
          docNumber: docNumber,
          shareUrl: shareUrl,
          shareText: shareText.isNotEmpty ? shareText : shareUrl,
          message: 'คัดลอกลิงก์เรียบร้อยแล้ว! นำไปวางใน LINE หรือ LINE@ ได้เลย',
        );
      }
    }

    if (resp.statusCode == 401) {
      return const CloudShareLinkResult(
        ok: false,
        message:
            'เซสชันหมดอายุ กรุณาเข้าสู่ระบบใหม่ที่เมนู "ซิงค์คลาวด์" ก่อนสร้างลิงก์แชร์',
      );
    }

    final serverErr = (decoded['error'] as String?)?.trim() ?? '';
    return CloudShareLinkResult(
      ok: false,
      message: serverErr.isNotEmpty
          ? serverErr
          : 'สร้างลิงก์แชร์ไม่สำเร็จ (รหัส ${resp.statusCode})',
    );
  }
}
