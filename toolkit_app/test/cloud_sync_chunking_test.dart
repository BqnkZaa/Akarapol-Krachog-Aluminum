import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/cloud_auth_and_sync_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

typedef _BundleHandler = Future<CloudHttpResponse> Function(
  Uri uri,
  Map<String, dynamic> body,
  Map<String, String>? headers,
  int callIndex,
);

class _RecordingTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers, int rawUtf8Bytes})>
      calls = [];
  final _BundleHandler handler;

  _RecordingTransport(this.handler);

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    final idx = calls.length;
    final encodedBytes = utf8.encode(jsonEncode(body)).length;
    calls.add((uri: uri, body: body, headers: headers, rawUtf8Bytes: encodedBytes));
    return handler(uri, body, headers, idx);
  }
}

SavedProjectItem _makeLargeProjectItem(int projectId, int itemIndex, {int detailRepeats = 80}) {
  // Build realistic cut/hardware payload so 20 projects easily exceed 4.5 MB uncompressed total.
  final cuts = List.generate(
    detailRepeats,
    (k) => EvaluatedCutItem(
      section: 'วงกบและกรอบบาน',
      code: 'AF-${(k % 12) + 1}',
      name: 'เฟรมอลูมิเนียมเส้นตัดรายการที่ $k สำหรับช่องเปิด W${itemIndex + 1}',
      stockMm: 6400,
      isSiteMeasured: false,
      lengthMm: 1480.5 + (k % 10),
      estimatedTotalMm: 5922.0,
      qtyPerSet: 2,
      totalQty: 4,
      angle: '45° / 45°',
    ),
  );
  final glasses = List.generate(
    4,
    (g) => EvaluatedGlassItem(
      name: 'กระจกเขียวตัดแสง 6 มม. แผ่นที่ ${g + 1}',
      siteCut: false,
      widthMm: 958.0,
      heightMm: 1885.0,
      totalPanels: 2,
      setIndex: 1,
    ),
  );
  final hardware = List.generate(
    8,
    (h) => AggregatedHardwareItem(
      code: 'HW-${h + 1}',
      name: 'อุปกรณ์มือจับและล้อรางเลื่อนชุดที่ ${h + 1}',
      numericQty: 4,
      unitOrNote: 'ชุด',
    ),
  );

  return SavedProjectItem(
    projectId: projectId,
    sortIndex: itemIndex,
    refCode: 'W${itemIndex + 1}',
    installLocation: 'ชั้น ${(itemIndex % 2) + 1} ห้องนอน ${itemIndex + 1}',
    brandTitle: 'ICONIQ',
    priceBrandKey: 'ICONIQ',
    systemTitle: 'บานเลื่อนสลับ 2 บาน',
    patternId: 'iq_slide_2',
    patternTitle: 'บานเลื่อน 2 บาน รางล่างเรียบ',
    selectedOptions: const {'color': 'อบดำ (8816)', 'thickness': '1.2 มม.'},
    sizeRows: const [
      SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 2),
      SizeRowInput(widthMm: 1800, heightMm: 1600, qty: 1),
    ],
    evaluatedSets: [
      EvaluatedSetResult(
        setIndex: 1,
        sizeRow: const SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 2),
        cuts: cuts,
        glasses: glasses,
      ),
    ],
    hardware: hardware,
  );
}

Future<Database> _openLoggedInTestDb({String? lastSyncedAt}) async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await AppDatabase.instance.initForTesting(db);
  await AppDatabase.instance.saveCloudSession(const CloudSession(
    serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
    token: 'test_token_v023',
    userId: 'u_owner_1',
    email: 'admin@akkaraphon.local',
    displayName: 'เจ้าของกิจการ',
    role: 'OWNER',
    canViewPayroll: true,
    expiresAt: '2027-01-01T00:00:00.000Z',
  ));
  await AppDatabase.instance.saveLastSyncedAt(lastSyncedAt);
  await CloudSyncService.instance.refreshStateFromLocal();
  return db;
}

Map<String, dynamic> _emptyDelta() => {
      'projects': <Map<String, dynamic>>[],
      'formulaOverrides': <Map<String, dynamic>>[],
      'customSystems': <Map<String, dynamic>>[],
      'priceOverrides': <Map<String, dynamic>>[],
      'contacts': <Map<String, dynamic>>[],
      'documents': <Map<String, dynamic>>[],
      'employees': <Map<String, dynamic>>[],
      'payrollRuns': <Map<String, dynamic>>[],
      'expenses': <Map<String, dynamic>>[],
      'whtCerts': <Map<String, dynamic>>[],
    };

class _PassthroughHttpOverrides extends HttpOverrides {}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('v0.2.3 — Chunked Push, Per-Batch Checkpoints, Paginated Pull & GZIP', () {
    test('1. 20 large projects push splits into <=700KB pushOnly batches, checkpoints per batch, excludes on pull', () async {
      final db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-06T00:00:00.000Z');

      // Seed 20 large projects (~240 KB each -> ~4.8 MB uncompressed total)
      for (int i = 0; i < 20; i++) {
        final pid = await AppDatabase.instance.createProject(
          name: 'โปรเจกต์บ้านลูกค้า #${i + 1}',
          note: 'งานวัดหน้างานจริง ชุดที่ ${i + 1}',
        );
        for (int k = 0; k < 5; k++) {
          await AppDatabase.instance.addProjectItem(
            _makeLargeProjectItem(pid, k, detailRepeats: 60),
          );
        }
      }
      expect(await AppDatabase.instance.countPendingSyncItems(), 20);

      final observedProgress = <String>[];
      final pendingSnapshotsAfterPush = <int>[];
      void listener() {
        final msg = CloudSyncService.instance.state.value.progressMessage;
        if (msg != null && (observedProgress.isEmpty || observedProgress.last != msg)) {
          observedProgress.add(msg);
        }
      }

      CloudSyncService.instance.state.addListener(listener);
      addTearDown(() => CloudSyncService.instance.state.removeListener(listener));

      final pushedProjectIdsInOrder = <String>[];

      final transport = _RecordingTransport((uri, body, headers, idx) async {
        expect(uri.path, '/api/sync/bundle');
        final isPushOnly = body['pushOnly'] == true;
        final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
        final projs = (muts['projects'] as List<dynamic>?) ?? const [];

        if (isPushOnly) {
          // Verify each push chunk stays well below 700 KB and <= 3 projects
          final bodyBytes = utf8.encode(jsonEncode(body)).length;
          expect(bodyBytes, lessThan(700000));
          expect(projs.length, inInclusiveRange(1, 3));

          final chunkIds = <String>[];
          for (final p in projs) {
            final pm = p as Map<String, dynamic>;
            expect(pm['itemsJson'], isA<List<dynamic>>());
            chunkIds.add(pm['id'] as String);
            pushedProjectIdsInOrder.add(pm['id'] as String);
          }

          // Record local pending count BEFORE this batch returns so we can verify monotonic checkpoints
          pendingSnapshotsAfterPush.add(await AppDatabase.instance.countPendingSyncItems());

          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'pushOnly': true,
              'serverTime': '2026-12-07T08:00:00.000Z',
              'appliedCounts': {'projects': chunkIds.length},
              'appliedProjectIds': chunkIds,
              'rekeyedNumbers': <String, String>{},
            }),
          );
        } else {
          // Final pull call: all 20 projects should already be marked synced in SQLite!
          expect(await AppDatabase.instance.countPendingSyncItems(), 0);
          expect(projs, isEmpty);
          final excludeIds = (body['excludeProjectIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toSet();
          expect(excludeIds.length, 20);
          expect(excludeIds, equals(pushedProjectIdsInOrder.toSet()));

          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': '2026-12-07T08:01:00.000Z',
              'snapshotAt': '2026-12-07T08:01:00.000Z',
              'hasMore': false,
              'nextCursor': null,
              'company': null,
              'delta': _emptyDelta(),
            }),
          );
        }
      });

      CloudSyncService.instance.transport = transport;
      final res = await CloudSyncService.instance.syncNow();

      expect(res.ok, isTrue);
      expect(res.pushedCount, 20);
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);
      expect(CloudSyncService.instance.state.value.pendingCount, 0);
      expect(CloudSyncService.instance.state.value.syncing, isFalse);
      expect(CloudSyncService.instance.state.value.progressMessage, isNull);
      expect(CloudSyncService.instance.state.value.lastError, isNull);

      // Should have multiple pushOnly batches + 1 final pull call
      final pushCalls = transport.calls.where((c) => c.body['pushOnly'] == true).toList();
      final pullCalls = transport.calls.where((c) => c.body['pushOnly'] != true).toList();
      expect(pushCalls.length, greaterThanOrEqualTo(7));
      expect(pullCalls.length, 1);
      expect(pushedProjectIdsInOrder.toSet().length, 20);

      // Verify per-batch checkpoint decreased pending count strictly after each push chunk!
      expect(pendingSnapshotsAfterPush.first, 20);
      for (int i = 1; i < pendingSnapshotsAfterPush.length; i++) {
        expect(pendingSnapshotsAfterPush[i], lessThan(pendingSnapshotsAfterPush[i - 1]));
      }

      // Verify live Thai batch progress messages were emitted
      expect(observedProgress.any((m) => m.contains('กำลังส่งข้อมูลชุดที่ 1 /')), isTrue);
      expect(
        observedProgress.any((m) => m.contains('กำลังส่งข้อมูลชุดที่ ${pushCalls.length} / ${pushCalls.length}')),
        isTrue,
      );

      await db.close();
    });

    test('2. Mid-sync failure checkpoint preserves chunk 1 synced and retries only remaining projects', () async {
      final db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-06T00:00:00.000Z');

      // Seed 9 projects -> 3 chunks of 3 projects each
      for (int i = 0; i < 9; i++) {
        final pid = await AppDatabase.instance.createProject(
          name: 'โปรเจกต์ทดสอบ Checkpoint #${i + 1}',
          note: 'ชุด $i',
        );
        await AppDatabase.instance.addProjectItem(_makeLargeProjectItem(pid, 0, detailRepeats: 5));
      }
      expect(await AppDatabase.instance.countPendingSyncItems(), 9);

      final chunk1Ids = <String>[];
      bool failSecondCall = true;
      final retryPushedIds = <String>[];

      final transport = _RecordingTransport((uri, body, headers, idx) async {
        final isPushOnly = body['pushOnly'] == true;
        final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
        final projs = (muts['projects'] as List<dynamic>?) ?? const [];

        if (failSecondCall && idx == 1) {
          return const CloudHttpResponse(statusCode: 500, body: '{"error":"db busy"}');
        }

        if (isPushOnly) {
          final ids = projs.map((p) => (p as Map<String, dynamic>)['id'] as String).toList();
          if (failSecondCall && idx == 0) {
            chunk1Ids.addAll(ids);
          } else {
            retryPushedIds.addAll(ids);
          }
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'pushOnly': true,
              'serverTime': '2026-12-07T08:10:00.000Z',
              'appliedCounts': {'projects': ids.length},
              'appliedProjectIds': ids,
              'rekeyedNumbers': <String, String>{},
            }),
          );
        }

        return CloudHttpResponse(
          statusCode: 200,
          body: jsonEncode({
            'ok': true,
            'serverTime': '2026-12-07T08:11:00.000Z',
            'snapshotAt': '2026-12-07T08:11:00.000Z',
            'hasMore': false,
            'nextCursor': null,
            'delta': _emptyDelta(),
          }),
        );
      });

      CloudSyncService.instance.transport = transport;

      // Attempt 1: Chunk 1 succeeds (3 projects), Chunk 2 fails with HTTP 500
      final attempt1 = await CloudSyncService.instance.syncNow();
      expect(attempt1.ok, isFalse);
      expect(attempt1.message, contains('500'));
      expect(CloudSyncService.instance.state.value.lastError, contains('500'));
      expect(chunk1Ids.length, 3);

      // Pending count MUST have decreased from 9 -> 6 immediately!
      expect(await AppDatabase.instance.countPendingSyncItems(), 6);
      expect(CloudSyncService.instance.state.value.pendingCount, 6);
      // lastSyncedAt MUST remain unchanged on failure
      expect(await AppDatabase.instance.getLastSyncedAt(), '2026-12-06T00:00:00.000Z');

      // Attempt 2: Server recovers -> MUST only push the remaining 6 projects (NOT chunk 1!)
      failSecondCall = false;
      final callsBeforeRetry = transport.calls.length;
      final attempt2 = await CloudSyncService.instance.syncNow();
      expect(attempt2.ok, isTrue);
      expect(attempt2.pushedCount, 6);
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);
      expect(retryPushedIds.length, 6);
      expect(retryPushedIds.toSet().intersection(chunk1Ids.toSet()), isEmpty);

      // Retry should have executed 2 pushOnly chunks + 1 pull = 3 HTTP calls
      final retryCalls = transport.calls.sublist(callsBeforeRetry);
      expect(retryCalls.where((c) => c.body['pushOnly'] == true).length, 2);
      expect(retryCalls.where((c) => c.body['pushOnly'] != true).length, 1);

      await db.close();
    });

    test('3. Paginated pull (hasMore: true -> false) applies all pages and saves Page 1 snapshotAt at end', () async {
      final db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-01T00:00:00.000Z');

      const page1SnapshotAt = '2026-12-07T09:00:00.000Z';
      final observedProgress = <String>[];
      void listener() {
        final msg = CloudSyncService.instance.state.value.progressMessage;
        if (msg != null && (observedProgress.isEmpty || observedProgress.last != msg)) {
          observedProgress.add(msg);
        }
      }

      CloudSyncService.instance.state.addListener(listener);
      addTearDown(() => CloudSyncService.instance.state.removeListener(listener));

      Map<String, dynamic> cloudProj(String id, String name) => {
            'id': id,
            'name': name,
            'note': 'ดึงจากคลาวด์',
            'itemsJson': '[]',
            'pricingConfigJson': '{}',
            'updatedAt': '2026-12-07T08:50:00.000Z',
          };

      final transport = _RecordingTransport((uri, body, headers, idx) async {
        if (idx == 0) {
          // Page 1: no pullCursor yet
          expect(body.containsKey('pullCursor'), isFalse);
          expect(body['since'], '2026-12-01T00:00:00.000Z');
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': page1SnapshotAt,
              'snapshotAt': page1SnapshotAt,
              'hasMore': true,
              'nextCursor': 'prj_p02',
              'company': {
                'nameTh': 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
                'endTrimMm': 48,
              },
              'delta': {
                ..._emptyDelta(),
                'projects': [
                  cloudProj('prj_p01', 'หน้า 1 - โปรเจกต์ 1'),
                  cloudProj('prj_p02', 'หน้า 1 - โปรเจกต์ 2'),
                ],
              },
            }),
          );
        } else if (idx == 1) {
          // Page 2: must forward pullCursor + snapshotAt, and lastSyncedAt must NOT be saved yet!
          expect(body['pullCursor'], 'prj_p02');
          expect(body['snapshotAt'], page1SnapshotAt);
          expect(await AppDatabase.instance.getLastSyncedAt(), '2026-12-01T00:00:00.000Z');
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': '2026-12-07T09:00:04.000Z',
              'snapshotAt': page1SnapshotAt,
              'hasMore': true,
              'nextCursor': 'prj_p04',
              'company': null,
              'delta': {
                ..._emptyDelta(),
                'projects': [
                  cloudProj('prj_p03', 'หน้า 2 - โปรเจกต์ 3'),
                  cloudProj('prj_p04', 'หน้า 2 - โปรเจกต์ 4'),
                ],
              },
            }),
          );
        } else {
          // Page 3 (final): hasMore: false
          expect(body['pullCursor'], 'prj_p04');
          expect(body['snapshotAt'], page1SnapshotAt);
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': '2026-12-07T09:00:09.000Z',
              'snapshotAt': page1SnapshotAt,
              'hasMore': false,
              'nextCursor': null,
              'company': null,
              'delta': {
                ..._emptyDelta(),
                'projects': [
                  cloudProj('prj_p05', 'หน้า 3 - โปรเจกต์ 5'),
                  cloudProj('prj_p06', 'หน้า 3 - โปรเจกต์ 6'),
                ],
              },
            }),
          );
        }
      });

      CloudSyncService.instance.transport = transport;
      final res = await CloudSyncService.instance.syncNow();

      expect(res.ok, isTrue);
      expect(res.pulledCount, 6);
      expect(transport.calls.length, 3);

      // All 6 projects across all 3 pages applied into local SQLite
      final localProjects = await AppDatabase.instance.listProjects();
      expect(localProjects.length, 6);
      expect(
        localProjects.map((p) => p.name).toSet(),
        containsAll([
          'หน้า 1 - โปรเจกต์ 1',
          'หน้า 2 - โปรเจกต์ 4',
          'หน้า 3 - โปรเจกต์ 6',
        ]),
      );

      // lastSyncedAt MUST equal Page 1's snapshotAt (not Page 3's serverTime!)
      expect(await AppDatabase.instance.getLastSyncedAt(), page1SnapshotAt);

      // Page 1 company settings survived Page 2/3 company: null
      final defs = await AppDatabase.instance.getShopSelectionDefaults();
      expect(defs.endTrimAllowanceMm, 48);

      // Progress messages shown for pages 2 and 3
      expect(observedProgress, contains('กำลังดึงข้อมูลโปรเจกต์หน้า 2...'));
      expect(observedProgress, contains('กำลังดึงข้อมูลโปรเจกต์หน้า 3...'));

      await db.close();
    });

    test('4. Small 1-project sync fast path uses single HTTP roundtrip (no pushOnly) & structured itemsJson List', () async {
      final db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-06T00:00:00.000Z');

      final pid = await AppDatabase.instance.createProject(
        name: 'บ้านเดี่ยว 1 โปรเจกต์',
        note: 'ทดสอบ Fast Path',
      );
      await AppDatabase.instance.addProjectItem(_makeLargeProjectItem(pid, 0, detailRepeats: 3));

      final transport = _RecordingTransport((uri, body, headers, idx) async {
        expect(body.containsKey('pushOnly'), isFalse);
        final muts = body['mutations'] as Map<String, dynamic>;
        final projs = muts['projects'] as List<dynamic>;
        expect(projs.length, 1);
        final proj = projs.first as Map<String, dynamic>;
        // itemsJson MUST be a structured JSON List, NOT a double-escaped String
        expect(proj['itemsJson'], isA<List<dynamic>>());
        final itemsList = proj['itemsJson'] as List<dynamic>;
        expect(itemsList.length, 1);
        expect((itemsList.first as Map<String, dynamic>)['refCode'], 'W1');
        expect((itemsList.first as Map<String, dynamic>)['fullItem'], isA<Map<String, dynamic>>());

        return CloudHttpResponse(
          statusCode: 200,
          body: jsonEncode({
            'ok': true,
            'serverTime': '2026-12-07T09:30:00.000Z',
            'snapshotAt': '2026-12-07T09:30:00.000Z',
            'hasMore': false,
            'nextCursor': null,
            'delta': _emptyDelta(),
          }),
        );
      });

      CloudSyncService.instance.transport = transport;
      final res = await CloudSyncService.instance.syncNow();

      expect(res.ok, isTrue);
      expect(res.pushedCount, 1);
      expect(transport.calls.length, 1);
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);

      await db.close();
    });

    test('5. HTTP 413 returns friendly Thai error message and sets CloudSyncState.lastError', () async {
      final db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-06T00:00:00.000Z');
      await AppDatabase.instance.createProject(name: 'โปรเจกต์ทดสอบ 413');

      final transport = _RecordingTransport(
        (uri, body, headers, idx) async =>
            const CloudHttpResponse(statusCode: 413, body: 'FUNCTION_PAYLOAD_TOO_LARGE'),
      );
      CloudSyncService.instance.transport = transport;

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isFalse);
      expect(
        res.message,
        'ข้อมูลมีขนาดใหญ่เกินขีดจำกัดเซิร์ฟเวอร์ (HTTP 413) กรุณาอัปเดตแอปเวอร์ชันล่าสุดแล้วลองซิงค์ใหม่',
      );
      expect(CloudSyncService.instance.state.value.lastError, res.message);
      expect(CloudSyncService.instance.state.value.syncing, isFalse);
      expect(await AppDatabase.instance.countPendingSyncItems(), 1);

      await db.close();
    });

    test('6. DartIoCloudTransport defaults to 45s timeout, auto-gzips >16KB /api/sync/bundle, strips internal header & decodes gzip response', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final transport = DartIoCloudTransport();
        expect(transport.timeout, const Duration(seconds: 45));

        String? receivedContentEncoding;
        String? receivedInternalHeader;
        String? receivedAcceptEncoding;
        int wireRequestBytes = 0;
        Map<String, dynamic>? decodedServerPayload;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((HttpRequest req) async {
          receivedContentEncoding = req.headers.value(HttpHeaders.contentEncodingHeader);
          receivedInternalHeader = req.headers.value('x-compress-request');
          receivedAcceptEncoding = req.headers.value(HttpHeaders.acceptEncodingHeader);
          final chunks = <int>[];
          await for (final c in req) {
            chunks.addAll(c);
          }
          wireRequestBytes = chunks.length;
          final plainBytes = receivedContentEncoding == 'gzip' ? gzip.decode(chunks) : chunks;
          decodedServerPayload = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;

          // Reply with gzipped JSON to verify client auto-decompression
          final respBytes = gzip.encode(utf8.encode(jsonEncode({'ok': true, 'echo': 'compressed-ok'})));
          req.response.statusCode = 200;
          req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
          req.response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
          req.response.add(respBytes);
          await req.response.close();
        });

        final bigPayload = {
          'since': null,
          'mutations': {
            'projects': List.generate(
              30,
              (i) => {
                'id': 'prj_gz_$i',
                'name': 'โปรเจกต์ทดสอบบีบอัด GZIP หมายเลข $i',
                'itemsJson': List.generate(
                  10,
                  (j) => {'refCode': 'W$j', 'formula': 'W - 42', 'note': 'ซ้ำๆ เพื่อให้บีบอัดได้ดีมาก'},
                ),
              },
            ),
          },
        };
        final rawBytes = utf8.encode(jsonEncode(bigPayload)).length;
        expect(rawBytes, greaterThan(16384));

        final resp = await transport.postJson(
          Uri.parse('http://${server.address.host}:${server.port}/api/sync/bundle'),
          bigPayload,
          headers: {
            'Authorization': 'Bearer tok_gz',
            'X-Compress-Request': 'gzip',
          },
        );

        expect(resp.statusCode, 200);
        expect(jsonDecode(resp.body)['echo'], 'compressed-ok');
        expect(receivedContentEncoding, 'gzip');
        expect(receivedInternalHeader, isNull);
        expect(receivedAcceptEncoding, contains('gzip'));
        expect(wireRequestBytes, lessThan(rawBytes ~/ 3)); // GZIP cuts repetitive JSON >70%
        expect((decodedServerPayload?['mutations']?['projects'] as List).length, 30);
      }, _PassthroughHttpOverrides());
    });

    testWidgets('7. CloudAuthAndSyncScreen shows live progressMessage on the blue sync button while syncing', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await _openLoggedInTestDb(lastSyncedAt: '2026-12-06T00:00:00.000Z');
      });
      // Reset notifier before mounting so we can deterministically await _init() completion
      CloudSyncService.instance.state.value = const CloudSyncState();

      await tester.pumpWidget(
        const MaterialApp(home: CloudAuthAndSyncScreen()),
      );
      for (int i = 0; i < 40 && !CloudSyncService.instance.state.value.loggedIn; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(CloudSyncService.instance.state.value.loggedIn, isTrue);

      CloudSyncService.instance.state.value = const CloudSyncState(
        loggedIn: true,
        syncing: true,
        userDisplayName: 'เจ้าของกิจการ',
        userRole: 'OWNER',
        pendingCount: 14,
        progressMessage: 'กำลังส่งข้อมูลชุดที่ 3 / 7...',
      );
      await tester.pump();

      expect(find.text('กำลังส่งข้อมูลชุดที่ 3 / 7...'), findsOneWidget);
      expect(find.textContaining('รอซิงค์ 14 รายการ'), findsOneWidget);

      await tester.runAsync(() => db.close());
    });
  });
}
