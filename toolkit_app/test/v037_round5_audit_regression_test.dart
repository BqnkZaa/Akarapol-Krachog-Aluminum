import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_payroll_and_wht_screens.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _Round5MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})>
      calls = [];
  Future<CloudHttpResponse> Function(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String>? headers,
  )? handler;

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body, headers: headers));
    if (handler != null) {
      return handler!(uri, body, headers);
    }
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final fontLoader = FontLoader('Sarabun')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Sarabun-Regular.ttf').readAsBytesSync(),
          ),
        ),
      )
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Sarabun-Bold.ttf').readAsBytesSync(),
          ),
        ),
      );
    await fontLoader.load();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
  });

  Future<Database> freshDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.setCloudSessionExpired(false);
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  group('v0.3.7 Round 5 Audit Regressions — Sync, DB & UI Hardening', () {
    test(
      'Test 1: Project forceOverwrite rolls back clock-skewed local edit using pushedUpdatedAt, yet preserves genuine post-push edits',
      () async {
        final db = await freshDb();
        final pid = await AppDatabase.instance.createProject(
          name: 'Skewed Project Local',
          note: 'local-before-push',
        );
        final rows = await db.query('projects', where: 'id = ?', whereArgs: [pid]);
        final cloudId = rows.first['cloud_id'] as String;

        // Simulate device clock 1 year ahead of server
        const futureLocalIso = '2028-06-01T12:00:00.000Z';
        await db.update(
          'projects',
          {'updated_at': futureLocalIso, 'sync_status': 'pending'},
          where: 'id = ?',
          whereArgs: [pid],
        );

        // Case A: Server returns older timestamp (2026-12-08) in authoritative rollback,
        // while pushedUpdatedAt matches local updated_at -> MUST overwrite!
        await AppDatabase.instance.applyCloudProjectDelta(
          {
            'id': cloudId,
            'name': 'Authoritative Server Name',
            'note': 'server-rollback',
            'status': 'PRICED',
            'updatedAt': '2026-12-08T10:00:00.000Z',
            'items': const [],
          },
          forceOverwrite: true,
          pushedUpdatedAt: futureLocalIso,
        );
        final afterRollback =
            await db.query('projects', where: 'id = ?', whereArgs: [pid]);
        expect(afterRollback.first['name'], 'Authoritative Server Name');
        expect(afterRollback.first['sync_status'], 'synced');

        // Case B: User edits locally AFTER push started (updated_at > pushedUpdatedAt) -> MUST preserve local edit!
        const pushedIso = '2028-06-01T12:00:00.000Z';
        const postPushIso = '2028-06-01T12:00:05.000Z';
        await db.update(
          'projects',
          {
            'name': 'Genuine Post-Push Edit',
            'updated_at': postPushIso,
            'sync_status': 'pending',
          },
          where: 'id = ?',
          whereArgs: [pid],
        );
        await AppDatabase.instance.applyCloudProjectDelta(
          {
            'id': cloudId,
            'name': 'Stale Server Snapshot',
            'note': 'should-not-overwrite',
            'status': 'PRICED',
            'updatedAt': '2026-12-08T10:00:00.000Z',
            'items': const [],
          },
          forceOverwrite: true,
          pushedUpdatedAt: pushedIso,
        );
        final afterPostPush =
            await db.query('projects', where: 'id = ?', whereArgs: [pid]);
        expect(afterPostPush.first['name'], 'Genuine Post-Push Edit');
        expect(afterPostPush.first['sync_status'], 'pending');

        await db.close();
      },
    );

    test(
      'Test 2: STAFF sync overwrites stale local pending inventory row with authoritative server qty and redacted unitCost=0',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'staff-token',
            userId: 'u_staff',
            email: 'staff@test.local',
            displayName: 'Staff',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        // Pre-seed a stale local pending inventory row with future timestamp and leaked unitCost
        await AppDatabase.instance.upsertErpInventoryItem(
          const ErpInventoryItemModel(
            id: 'inv_staff_1',
            skuCode: 'STF-01',
            name: 'ล้อบานเลื่อน',
            brand: 'ALUMET',
            unit: 'ตัว',
            unitCost: 250.0,
            qtyOnHand: 99.0,
            updatedAt: '2028-01-01T00:00:00.000Z',
            syncStatus: 'pending',
          ),
        );

        final mock = _Round5MockTransport()
          ..handler = (uri, body, headers) async => CloudHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'serverTime': '2026-12-08T11:00:00.000Z',
                  'hasMore': false,
                  'appliedProjectIds': [],
                  'rejectedProjectIds': [],
                  'appliedStockTxnIds': [],
                  'rejectedStockTxnIds': [],
                  'delta': {
                    'projects': [],
                    'formulaOverrides': [],
                    'customSystems': [],
                    'priceOverrides': [],
                    'contacts': [],
                    'documents': [],
                    'employees': [],
                    'payrollRuns': [],
                    'expenses': [],
                    'whtCerts': [],
                    'inventoryItems': [
                      {
                        'id': 'inv_staff_1',
                        'skuCode': 'STF-01',
                        'name': 'ล้อบานเลื่อน',
                        'brand': 'ALUMET',
                        'unit': 'ตัว',
                        'unitCost': 0,
                        'qtyOnHand': 12.0,
                        'updatedAt': '2026-12-08T10:50:00.000Z',
                      },
                    ],
                    'stockTransactions': [],
                  },
                }),
              );
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);

        final items = await AppDatabase.instance.listErpInventoryItems();
        final item = items.firstWhere((e) => e.id == 'inv_staff_1');
        expect(item.qtyOnHand, 12.0);
        expect(item.unitCost, 0.0);
        expect(item.syncStatus, 'synced');

        await db.close();
      },
    );

    test(
      'Test 3: rollbackRejectedStockTransaction atomically deletes pending txn and reverses qty_on_hand even without server inventory delta',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_owner',
            email: 'owner@test.local',
            displayName: 'Owner',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        await AppDatabase.instance.upsertErpInventoryItem(
          const ErpInventoryItemModel(
            id: 'inv_rb_1',
            skuCode: 'RB-01',
            name: 'มือจับล็อค',
            brand: 'ORM',
            unit: 'ชุด',
            unitCost: 85.0,
            qtyOnHand: 20.0,
            updatedAt: '2026-12-08T08:00:00.000Z',
            syncStatus: 'synced',
          ),
        );

        // Local OUT -5 drops local qty_on_hand from 20 -> 15
        final moved = await AppDatabase.instance.recordLocalStockMovement(
          itemId: 'inv_rb_1',
          txnType: 'OUT',
          qtyDelta: -5.0,
          note: 'จะถูกปฏิเสธจากเซิร์ฟเวอร์',
          actorName: 'Owner',
          transactedAt: '2026-12-08',
        );
        final afterMove = (await AppDatabase.instance.listErpInventoryItems())
            .firstWhere((e) => e.id == 'inv_rb_1');
        expect(afterMove.qtyOnHand, 15.0);

        // Server rejects txn WITHOUT returning inventoryItems delta -> local rollback MUST restore qty to 20.0!
        final mock = _Round5MockTransport()
          ..handler = (uri, body, headers) async => CloudHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'serverTime': '2026-12-08T11:05:00.000Z',
                  'hasMore': false,
                  'appliedProjectIds': [],
                  'rejectedProjectIds': [],
                  'appliedStockTxnIds': [],
                  'rejectedStockTxnIds': [moved.transaction.id],
                  'delta': {
                    'projects': [],
                    'formulaOverrides': [],
                    'customSystems': [],
                    'priceOverrides': [],
                    'contacts': [],
                    'documents': [],
                    'employees': [],
                    'payrollRuns': [],
                    'expenses': [],
                    'whtCerts': [],
                    'inventoryItems': [],
                    'stockTransactions': [],
                  },
                }),
              );
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);

        final txns = await AppDatabase.instance.listErpStockTransactions();
        expect(txns.where((t) => t.id == moved.transaction.id), isEmpty);
        final afterRollback = (await AppDatabase.instance.listErpInventoryItems())
            .firstWhere((e) => e.id == 'inv_rb_1');
        expect(afterRollback.qtyOnHand, 20.0);

        await db.close();
      },
    );

    test(
      'Test 4: Multi-chunk Phase 1 keeps forceDeltaIds ERP row pending when Phase 2 fails, then overwrites when Phase 2 succeeds',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_owner',
            email: 'owner@test.local',
            displayName: 'Owner',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await AppDatabase.instance.saveLastSyncedAt('2026-12-08T09:00:00.000Z');
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        // Trigger multi-chunk path (> maxProjectsPerChunk = 6)
        for (int i = 0; i < 7; i++) {
          await AppDatabase.instance.createProject(name: 'Chunk Proj $i');
        }
        await AppDatabase.instance.upsertErpContact(
          const ErpContactModel(
            id: 'cnt_lww_1',
            contactType: 'CUSTOMER',
            name: 'Stale Local Contact',
            phone: '0811111111',
            updatedAt: '2028-05-01T00:00:00.000Z',
            syncStatus: 'pending',
          ),
        );

        // First sync: Phase 1 returns forceDeltaIds.contacts=['cnt_lww_1'], Phase 2 fails 500
        bool failPhase2 = true;
        final mock = _Round5MockTransport()
          ..handler = (uri, body, headers) async {
            if (body['pushOnly'] == true) {
              final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
              final pushedProjs = (muts['projects'] as List<dynamic>?) ?? const [];
              final pushedContacts = (muts['contacts'] as List<dynamic>?) ?? const [];
              return CloudHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'serverTime': '2026-12-08T11:10:00.000Z',
                  'appliedProjectIds': pushedProjs
                      .map((p) => (p as Map<String, dynamic>)['id'])
                      .whereType<String>()
                      .toList(),
                  'rejectedProjectIds': [],
                  'appliedStockTxnIds': [],
                  'rejectedStockTxnIds': [],
                  'forceDeltaIds': pushedContacts.isNotEmpty
                      ? {
                          'contacts': ['cnt_lww_1'],
                        }
                      : {},
                }),
              );
            }
            if (failPhase2) {
              return const CloudHttpResponse(statusCode: 500, body: '{"error":"transient"}');
            }
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-08T11:10:05.000Z',
                'hasMore': false,
                'appliedProjectIds': [],
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': [],
                'forceDeltaIds': {
                  'contacts': ['cnt_lww_1'],
                },
                'delta': {
                  'projects': [],
                  'formulaOverrides': [],
                  'customSystems': [],
                  'priceOverrides': [],
                  'contacts': [
                    {
                      'id': 'cnt_lww_1',
                      'contactType': 'CUSTOMER',
                      'name': 'Authoritative Server Contact',
                      'phone': '0899999999',
                      'updatedAt': '2026-12-08T11:09:00.000Z',
                    },
                  ],
                  'documents': [],
                  'employees': [],
                  'payrollRuns': [],
                  'expenses': [],
                  'whtCerts': [],
                  'inventoryItems': [],
                  'stockTransactions': [],
                },
              }),
            );
          };
        CloudSyncService.instance.transport = mock;

        final firstRes = await CloudSyncService.instance.syncNow();
        expect(firstRes.ok, isFalse);

        // Because Phase 2 failed, cnt_lww_1 MUST still be pending (NOT falsely marked synced!)
        final afterFirst = (await AppDatabase.instance.listErpContacts())
            .firstWhere((c) => c.id == 'cnt_lww_1');
        expect(afterFirst.syncStatus, 'pending');
        expect(afterFirst.name, 'Stale Local Contact');

        // Second sync succeeds -> Phase 2 overwrites even though local clock was ahead
        failPhase2 = false;
        final secondRes = await CloudSyncService.instance.syncNow();
        expect(secondRes.ok, isTrue);

        final afterSecond = (await AppDatabase.instance.listErpContacts())
            .firstWhere((c) => c.id == 'cnt_lww_1');
        expect(afterSecond.syncStatus, 'synced');
        expect(afterSecond.name, 'Authoritative Server Contact');

        await db.close();
      },
    );

    test(
      'Test 5: Override price ceiling (<= 1e12) rejects astronomical values on save and read',
      () async {
        final db = await freshDb();

        // Direct upsert with > 1e12 must be rejected/ignored (not persisted)
        await AppDatabase.instance.upsertCustomPrice(
          const CustomPriceOverride(
            skuKey: 'ALUMET|TEST1|1.2|สีขาว',
            brand: 'ALUMET',
            code: 'TEST1',
            name: 'เฟรมทดสอบ',
            thickness: '1.2',
            color: 'สีขาว',
            stockM: 6.4,
            pricePerBar: 1e308,
          ),
        );
        final afterRejected = await AppDatabase.instance.getAllCustomPrices();
        expect(afterRejected.containsKey('ALUMET|TEST1|1.2|สีขาว'), isFalse);

        // Corrupt SQLite row with > 1e12 must be ignored when reading getAllCustomPrices()
        await db.insert(
          'custom_prices',
          {
            'sku_key': 'ALUMET|CORRUPT|1.2|สีขาว',
            'brand': 'ALUMET',
            'code': 'CORRUPT',
            'name': 'ราคาเพี้ยน',
            'thickness': '1.2',
            'color': 'สีขาว',
            'stock_m': 6.4,
            'price_per_bar': 1e15,
            'in_stock': 1,
            'updated_at': '2026-12-08T00:00:00.000Z',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await AppDatabase.instance.initForTesting(db);
        final prices = await AppDatabase.instance.getAllCustomPrices();
        expect(prices.containsKey('ALUMET|CORRUPT|1.2|สีขาว'), isFalse);

        // Valid value <= 1e12 succeeds
        await AppDatabase.instance.upsertCustomPrice(
          const CustomPriceOverride(
            skuKey: 'ALUMET|VALID1|1.2|สีขาว',
            brand: 'ALUMET',
            code: 'VALID1',
            name: 'เฟรมปกติ',
            thickness: '1.2',
            color: 'สีขาว',
            stockM: 6.4,
            pricePerBar: 1250.5,
          ),
        );
        final validPrices = await AppDatabase.instance.getAllCustomPrices();
        expect(validPrices['ALUMET|VALID1|1.2|สีขาว']?.pricePerBar, 1250.5);

        await db.close();
      },
    );

    testWidgets(
      'Test 6: PdfPreviewAndShareScreen(containsPricing: true) revokes access live on STAFF downgrade',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshDb();
          await AppDatabase.instance.saveCloudSession(
            const CloudSession(
              serverUrl: 'https://example.test',
              token: 'owner-token',
              userId: 'u_owner',
              email: 'owner@test.local',
              displayName: 'Owner',
              role: 'OWNER',
              canViewPayroll: true,
              expiresAt: '2026-12-31T00:00:00Z',
            ),
          );
          await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
        });
        addTearDown(() async {
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          MaterialApp(
            home: PdfPreviewAndShareScreen(
              title: 'ใบเสนอราคาทดสอบ',
              fileName: 'quote_test.pdf',
              pdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
              containsPricing: true,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('ใบเสนอราคาทดสอบ'), findsOneWidget);
        expect(find.text('เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น'), findsNothing);

        // Live downgrade to STAFF (simulating session switch or cloud refresh)
        await tester.runAsync(() async {
          await AppDatabase.instance.saveCloudSession(
            const CloudSession(
              serverUrl: 'https://example.test',
              token: 'staff-token',
              userId: 'u_staff',
              email: 'staff@test.local',
              displayName: 'Staff',
              role: 'STAFF',
              canViewPayroll: false,
              expiresAt: '2026-12-31T00:00:00Z',
            ),
          );
          await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
        });
        await tester.pump();

        expect(find.text('เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น'), findsOneWidget);
      },
    );

    testWidgets(
      'Test 7: ErpPayrollRunEditorScreen restores payroll lines after session expiry recovery instead of saving empty list',
      (tester) async {
        late Database db;
        const initialItem = ErpPayrollItemModel(
          id: 'pri_r5_1',
          employeeId: 'emp_r5_1',
          empCode: 'EMP-01',
          employeeName: 'ช่างสมชาย ทดสอบ',
          nickname: 'ชาย',
          department: 'ติดตั้ง',
          wageType: 'DAILY',
          paymentMethod: 'TRANSFER',
          workDays: 13.0,
          wageRate: 600.0,
          basePay: 7800.0,
          grossPay: 7800.0,
          netPay: 7800.0,
        );
        const run = ErpPayrollRunModel(
          id: 'prun_r5_1',
          runCode: 'PAY-202612-01',
          title: 'งวดทดสอบ R5',
          cycleType: 'BIWEEKLY',
          periodStart: '2026-12-01',
          periodEnd: '2026-12-15',
          payDate: '2026-12-16',
          paymentChannel: 'ALL',
          status: 'DRAFT',
          totalGross: 7800.0,
          totalSso: 0.0,
          totalNetPay: 7800.0,
          items: [initialItem],
          updatedAt: '2026-12-08T08:00:00.000Z',
          syncStatus: 'synced',
        );

        await tester.runAsync(() async {
          db = await freshDb();
          await AppDatabase.instance.saveCloudSession(
            const CloudSession(
              serverUrl: 'https://example.test',
              token: 'owner-token',
              userId: 'u_owner',
              email: 'owner@test.local',
              displayName: 'Owner',
              role: 'OWNER',
              canViewPayroll: true,
              expiresAt: '2026-12-31T00:00:00Z',
            ),
          );
          await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
          await AppDatabase.instance.upsertErpPayrollRun(run);
        });
        addTearDown(() async {
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          const MaterialApp(home: ErpPayrollRunEditorScreen(run: run)),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
        expect(find.textContaining('ช่างสมชาย ทดสอบ'), findsOneWidget);

        // Trigger session expiry (401 clears session + sets expired flag) -> editor MUST clear lines and show restricted view
        await tester.runAsync(() async {
          await AppDatabase.instance.saveCloudSession(null);
          await AppDatabase.instance.setCloudSessionExpired(true);
          await CloudSyncService.instance.refreshStateFromLocal();
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pump();
        expect(find.text('จำกัดสิทธิ์การเข้าถึงข้อมูลค่าแรง'), findsOneWidget);
        expect(find.textContaining('ช่างสมชาย ทดสอบ'), findsNothing);

        // Recover valid OWNER session -> editor MUST restore payroll lines from SQLite (NOT empty!)
        await tester.runAsync(() async {
          await AppDatabase.instance.saveCloudSession(
            const CloudSession(
              serverUrl: 'https://example.test',
              token: 'owner-token-2',
              userId: 'u_owner',
              email: 'owner@test.local',
              displayName: 'Owner',
              role: 'OWNER',
              canViewPayroll: true,
              expiresAt: '2026-12-31T00:00:00Z',
            ),
          );
          await AppDatabase.instance.setCloudSessionExpired(false);
          await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pump();
        expect(find.textContaining('ช่างสมชาย ทดสอบ'), findsOneWidget);
      },
    );
  });
}
