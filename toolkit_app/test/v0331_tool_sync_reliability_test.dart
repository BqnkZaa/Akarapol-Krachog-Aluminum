import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

const String _kSampleToolPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

class _ScriptedTransport implements CloudHttpTransport {
  final Future<CloudHttpResponse> Function(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String>? headers,
  ) handler;

  _ScriptedTransport(this.handler);

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) =>
      handler(uri, body, headers);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.31 Cross-Device Tool Sync Reliability & Pagination', () {
    test(
      '1. Rapid back-to-back syncNow() queues follow-up pass so tools saved mid-sync are never dropped',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        final prevTransport = CloudSyncService.instance.transport;
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await db.close();
        });
        await AppDatabase.instance.initForTesting(db);
        await signInTestOwner();

        final t1 = await AppDatabase.instance.saveLocalToolItem(
          toolCode: 'TOOL-001',
          name: 'บันได 5 ขั้น',
          imageUrl: _kSampleToolPng,
        );

        final firstReqStarted = Completer<void>();
        final releaseFirstReq = Completer<void>();
        final pushedIds = <String>[];
        int reqCount = 0;

        CloudSyncService.instance.transport = _ScriptedTransport((uri, body, _) async {
          reqCount++;
          final muts = (body['mutations'] as Map?) ?? const {};
          final tools = (muts['toolItems'] as List?) ?? const [];
          final ids = tools
              .whereType<Map>()
              .map((m) => (m['id'] ?? '').toString())
              .where((s) => s.isNotEmpty)
              .toList();
          pushedIds.addAll(ids);
          if (reqCount == 1) {
            firstReqStarted.complete();
            await releaseFirstReq.future;
          }
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': DateTime.now().toUtc().toIso8601String(),
              'snapshotAt': DateTime.now().toUtc().toIso8601String(),
              'hasMore': false,
              'nextCursor': null,
              'nextToolCursor': null,
              'appliedToolItemIds': ids,
              'delta': {
                'projects': [],
                'toolItems': [],
                'toolCheckouts': [],
              },
            }),
          );
        });

        // Start sync #1 for Tool #1
        final syncFuture = CloudSyncService.instance.syncNow();
        await firstReqStarted.future;

        // While sync #1 is in flight, save Tool #2 and trigger syncNow() again
        final t2 = await AppDatabase.instance.saveLocalToolItem(
          toolCode: 'TOOL-002',
          name: 'ยางดูดกระจก',
          imageUrl: _kSampleToolPng,
        );
        CloudSyncService.instance.syncNow();

        releaseFirstReq.complete();
        final res = await syncFuture;
        expect(res.ok, isTrue);
        expect(reqCount, 2);
        expect(pushedIds, containsAll([t1.id, t2.id]));

        final pending = await AppDatabase.instance.countPendingToolSyncItems();
        expect(pending, 0);
      },
    );

    test(
      '2. Server omitting ID from appliedToolItemIds keeps tool pending, and paginated tool pull loads all 30 tools across pages',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        final prevTransport = CloudSyncService.instance.transport;
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await db.close();
        });
        await AppDatabase.instance.initForTesting(db);
        await signInTestOwner();

        final localOnly = await AppDatabase.instance.saveLocalToolItem(
          toolCode: 'TOOL-099',
          name: 'สว่านมากีต้า',
          imageUrl: _kSampleToolPng,
        );

        final nowIso = DateTime.now().toUtc().toIso8601String();
        final all30ServerTools = List.generate(
          30,
          (i) => {
            'id': 'tl_srv_${(i + 1).toString().padLeft(3, '0')}',
            'toolCode': 'TOOL-${(i + 1).toString().padLeft(3, '0')}',
            'name': 'เครื่องมือร้าน #${i + 1}',
            'category': 'เครื่องมือไฟฟ้า',
            'brandModel': 'Makita',
            'unit': 'เครื่อง',
            'totalQty': 1,
            'checkedOutQty': 0,
            'maintenanceQty': 0,
            'location': 'ตู้ A',
            'imageUrl': _kSampleToolPng,
            'isActive': true,
            'note': '',
            'updatedAt': nowIso,
            'deletedAt': null,
          },
        );

        final seenCursors = <String?>[];
        CloudSyncService.instance.transport = _ScriptedTransport((uri, body, _) async {
          expect(body['supportsToolPagination'], isTrue);
          final cursor = body['toolPullCursor'] as String?;
          seenCursors.add(cursor);

          List<Map<String, dynamic>> pageSlice;
          String? nextToolCursor;
          if (cursor == null) {
            pageSlice = all30ServerTools.sublist(0, 12);
            nextToolCursor = pageSlice.last['id'] as String;
          } else if (cursor == 'tl_srv_012') {
            pageSlice = all30ServerTools.sublist(12, 24);
            nextToolCursor = pageSlice.last['id'] as String;
          } else {
            pageSlice = all30ServerTools.sublist(24, 30);
            nextToolCursor = null;
          }

          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': nowIso,
              'snapshotAt': nowIso,
              'hasMore': nextToolCursor != null,
              'nextCursor': null,
              'hasMoreTools': nextToolCursor != null,
              'nextToolCursor': nextToolCursor,
              // Intentionally omit localOnly.id from appliedToolItemIds
              'appliedToolItemIds': const <String>[],
              'delta': {
                'projects': const [],
                'toolItems': pageSlice,
                'toolCheckouts': const [],
              },
            }),
          );
        });

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);
        expect(seenCursors, [null, 'tl_srv_012', 'tl_srv_024']);

        // Unconfirmed local tool stays pending so it is NEVER silently stranded!
        final savedLocal = await AppDatabase.instance.getErpToolItem(localOnly.id);
        expect(savedLocal?.syncStatus, 'pending');

        // All 30 server tools were pulled cleanly across 3 pages!
        final allTools = await AppDatabase.instance.listErpToolItems();
        final serverPulled =
            allTools.where((t) => t.id.startsWith('tl_srv_')).toList();
        expect(serverPulled.length, 30);

        // Recovery helper marks all active tools pending again (ignoring deleted ones)
        await AppDatabase.instance.deleteLocalToolItem('tl_srv_030');
        final marked = await AppDatabase.instance
            .markAllActiveLocalToolsPendingForReupload();
        expect(marked, 30); // 29 active server tools + 1 localOnly
      },
    );

    testWidgets(
      '3. ErpToolsScreen shows pending upload banner and sync menu cleanly at 360x740 @ 1.15x',
      (tester) async {
        late Database db;
        final prevTransport = CloudSyncService.instance.transport;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();
          CloudSyncService.instance.transport = _ScriptedTransport((uri, body, _) async {
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': DateTime.now().toUtc().toIso8601String(),
                'snapshotAt': DateTime.now().toUtc().toIso8601String(),
                'hasMore': false,
                'appliedToolItemIds': const <String>[],
                'delta': {'projects': [], 'toolItems': [], 'toolCheckouts': []},
              }),
            );
          });
          await AppDatabase.instance.saveLocalToolItem(
            toolCode: 'TOOL-001',
            name: 'บันได 5 ขั้น',
            imageUrl: _kSampleToolPng,
          );
        });
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.runAsync(() async => db.close());
        });

        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: MaterialApp(home: ErpToolsScreen()),
          ),
        );
        for (int i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const ValueKey('tools_pending_sync_banner')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('tools_sync_menu')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
