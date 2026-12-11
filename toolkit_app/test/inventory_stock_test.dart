import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _InventorySyncMockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})>
      calls = [];
  bool offline = false;
  List<Map<String, dynamic>> deltaInventoryItems = const [];
  List<Map<String, dynamic>> deltaStockTxns = const [];
  Map<String, dynamic> rekeyedNumbers = const {};

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body, headers: headers));
    if (offline) {
      throw const SocketException('Simulated offline mode');
    }

    if (uri.path.endsWith('/api/sync/bundle')) {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-08T12:00:00.000Z',
          'rekeyedNumbers': rekeyedNumbers,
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
            'inventoryItems': deltaInventoryItems,
            'stockTransactions': deltaStockTxns,
          },
        }),
      );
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

  group('v0.3.0 — Deterministic Seeding, Stock Logic & Ledger', () {
    test('Test 1: 284-item deterministic seeding & idempotency (hw_akl_smbf001 + hw_mkt_sl_rlr exact parity)', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);

      expect(buildHardwareCatalogItemId('AKL-SMBF001'), 'hw_akl_smbf001');
      expect(buildHardwareCatalogItemId('  AKL-SMBF001  '), 'hw_akl_smbf001');
      expect(buildHardwareCatalogItemId('VVP/HD-414.C2'), 'hw_vvp_hd_414_c2');
      expect(buildHardwareCatalogItemId('MKT-SL-RLR'), 'hw_mkt_sl_rlr');
      expect(buildHardwareCatalogItemId(''), 'hw_item');

      final visible = SeedRepository.instance.visibleHardwareRates;
      expect(visible.length, 284);

      final insertedFirst =
          await AppDatabase.instance.ensureHardwareInventorySeeded(visible);
      expect(insertedFirst, 284);

      final allItems = await AppDatabase.instance.listErpInventoryItems();
      expect(allItems.length, 284);
      // Seeded rows MUST start synced so they don't flood sync push!
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);

      final akl001 = await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001');
      expect(akl001, isNotNull);
      expect(akl001!.skuCode, 'AKL-SMBF001');
      expect(akl001.brand, 'ALUMET');
      expect(akl001.qtyOnHand, 0.0);
      expect(akl001.minStock, 0.0);
      expect(akl001.syncStatus, 'synced');
      expect(akl001.imageUrl, '/assets/hardware/alu_akl_smbf001.jpg');
      expect(akl001.localAssetImagePath, 'assets/hardware/alu_akl_smbf001.jpg');

      // Mutate stock balance then re-run seeder -> MUST be idempotent and preserve qtyOnHand
      await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 25,
      );
      final insertedSecond =
          await AppDatabase.instance.ensureHardwareInventorySeeded(visible);
      expect(insertedSecond, 0);

      final afterReseed =
          await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001');
      expect(afterReseed!.qtyOnHand, 25.0);

      await db.close();
    });

    test('Test 2: recordLocalStockMovement for IN, OUT, ADJUST, RETURN + exact qtyBefore/qtyAfter', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(() async => db.close());
      await AppDatabase.instance.initForTesting(db);
      await signInTestOwner();
      await AppDatabase.instance.ensureHardwareInventorySeeded(
        SeedRepository.instance.visibleHardwareRates,
      );

      // 1. IN +20 (no unitCost metadata update -> item remains 'synced', txn is 'pending')
      final r1 = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 20,
        refType: 'PO',
        refId: 'po_1',
        refNumber: 'PO2026120001',
        note: 'รับล็อตแรก',
        actorName: 'เจ้าของกิจการ',
        transactedAt: '2026-12-08',
      );
      expect(r1.transaction.txnType, 'IN');
      expect(r1.transaction.txnNumber, 'STK2026120001');
      expect(r1.transaction.qtyBefore, 0.0);
      expect(r1.transaction.qtyDelta, 20.0);
      expect(r1.transaction.qtyAfter, 20.0);
      expect(r1.transaction.syncStatus, 'pending');
      expect(r1.item.qtyOnHand, 20.0);
      expect(r1.item.syncStatus, 'synced');
      expect(await AppDatabase.instance.countPendingSyncItems(), 1);

      // 2. OUT 7 (works whether caller passes positive or negative magnitude)
      final r2 = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'OUT',
        qtyDelta: 7,
        refType: 'PROJECT',
        refId: 'prj_abc',
        refNumber: 'บ้านคุณสมชาย',
        transactedAt: '2026-12-08',
      );
      expect(r2.transaction.txnNumber, 'STK2026120002');
      expect(r2.transaction.qtyBefore, 20.0);
      expect(r2.transaction.qtyDelta, -7.0);
      expect(r2.transaction.qtyAfter, 13.0);
      expect(r2.item.qtyOnHand, 13.0);

      // 3. ADJUST -3
      final r3 = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'ADJUST',
        qtyDelta: -3,
        refType: 'COUNT',
        note: 'นับสต็อกประจำเดือน',
        transactedAt: '2026-12-08',
      );
      expect(r3.transaction.txnNumber, 'STK2026120003');
      expect(r3.transaction.qtyBefore, 13.0);
      expect(r3.transaction.qtyDelta, -3.0);
      expect(r3.transaction.qtyAfter, 10.0);

      // 4. RETURN +2
      final r4 = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'RETURN',
        qtyDelta: 2,
        refType: 'PROJECT',
        refId: 'prj_abc',
        refNumber: 'บ้านคุณสมชาย',
        transactedAt: '2026-12-08',
      );
      expect(r4.transaction.txnNumber, 'STK2026120004');
      expect(r4.transaction.qtyBefore, 10.0);
      expect(r4.transaction.qtyDelta, 2.0);
      expect(r4.transaction.qtyAfter, 12.0);

      // 5. IN +5 with updateUnitCost = true -> flips item syncStatus to 'pending'
      final r5 = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 5,
        unitCost: 515.5,
        updateUnitCost: true,
        transactedAt: '2026-12-08',
      );
      expect(r5.transaction.txnNumber, 'STK2026120005');
      expect(r5.item.qtyOnHand, 17.0);
      expect(r5.item.unitCost, 515.5);
      expect(r5.item.syncStatus, 'pending');
      // 5 pending txns + 1 pending item metadata = 6
      expect(await AppDatabase.instance.countPendingSyncItems(), 6);

      final ledger = await AppDatabase.instance.listErpStockTransactions(
        itemId: 'hw_akl_smbf001',
      );
      expect(ledger.length, 5);

      final projTxns = await AppDatabase.instance.listErpStockTransactions(
        refType: 'PROJECT',
        refId: 'prj_abc',
      );
      expect(projTxns.length, 2);
    });

    test('Test 3: isLowStock, suggestedReorderQty edge cases & localAssetImagePath normalization', () {
      ErpInventoryItemModel mk({
        required double qty,
        required double min,
        String imageUrl = '',
      }) =>
          ErpInventoryItemModel(
            id: 'hw_test',
            skuCode: 'TEST-01',
            name: 'อุปกรณ์ทดสอบ',
            qtyOnHand: qty,
            minStock: min,
            imageUrl: imageUrl,
            updatedAt: '2026-12-08T00:00:00.000Z',
          );

      // minStock == 0
      expect(mk(qty: 0, min: 0).isLowStock, isFalse);
      expect(mk(qty: 0, min: 0).suggestedReorderQty, 10.0);
      expect(mk(qty: 5, min: 0).isLowStock, isFalse);
      expect(mk(qty: -3, min: 0).isLowStock, isTrue);
      expect(mk(qty: -3, min: 0).suggestedReorderQty, 3.0);
      expect(mk(qty: -0.2, min: 0).isLowStock, isTrue);
      expect(mk(qty: -0.2, min: 0).suggestedReorderQty, 1.0);

      // minStock > 0
      expect(mk(qty: 6, min: 5).isLowStock, isFalse);
      expect(mk(qty: 5, min: 5).isLowStock, isTrue); // qty == minStock
      expect(mk(qty: 5, min: 5).suggestedReorderQty, 5.0); // max(10, 6) - 5 = 5
      expect(mk(qty: -2, min: 5).isLowStock, isTrue);
      expect(mk(qty: -2, min: 5).suggestedReorderQty, 12.0); // 10 - (-2) = 12
      expect(mk(qty: 0.5, min: 0.5).isLowStock, isTrue);
      expect(mk(qty: 0.5, min: 0.5).suggestedReorderQty, 1.0); // max(1, 1.5) - 0.5 = 1

      // imageUrl normalization (Web '/assets/...' & Flutter 'assets/...')
      expect(
        mk(qty: 1, min: 0, imageUrl: '/assets/hardware/foo.jpg').localAssetImagePath,
        'assets/hardware/foo.jpg',
      );
      expect(
        mk(qty: 1, min: 0, imageUrl: 'assets/hardware/foo.jpg').localAssetImagePath,
        'assets/hardware/foo.jpg',
      );
      expect(mk(qty: 1, min: 0, imageUrl: '').localAssetImagePath, '');

      // CSV export masks cost for STAFF
      final csvOffice = buildInventoryStockCsv(
        [mk(qty: 10, min: 5).copyWith(unitCost: 250)],
        canSeeCost: true,
      );
      expect(csvOffice, contains('250.00'));
      expect(csvOffice, contains('2500.00'));

      final csvStaff = buildInventoryStockCsv(
        [mk(qty: 10, min: 5).copyWith(unitCost: 250)],
        canSeeCost: false,
      );
      expect(csvStaff, isNot(contains('250.00')));
    });
  });

  group('v0.3.0 — 2-Way CloudSyncService Push, Pull & RBAC', () {
    test('Test 4: 2-way sync pushes inventoryItems & stockTransactions, applies server authoritative balance, resets pendingCount, and enforces STAFF RBAC', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);

      final mockTransport = _InventorySyncMockTransport();
      CloudSyncService.instance.transport = mockTransport;

      // 1. OWNER session
      await AppDatabase.instance.saveCloudSession(const CloudSession(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        token: 'tok_owner_v030',
        userId: 'u_owner_1',
        email: 'owner@akkaraphon.local',
        displayName: 'เจ้าของกิจการ',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2027-01-01T00:00:00.000Z',
      ));

      await AppDatabase.instance.ensureHardwareInventorySeeded(
        SeedRepository.instance.visibleHardwareRates,
      );

      // Edit metadata of a catalog item + record local stock movement
      final item0 = (await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001'))!;
      await AppDatabase.instance.upsertErpInventoryItem(
        item0.copyWith(
          minStock: 10,
          location: 'ชั้น A1',
          syncStatus: 'pending',
        ),
      );
      final moveRes = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 15,
        note: 'รับของออฟไลน์',
        transactedAt: '2026-12-08',
      );
      expect(await AppDatabase.instance.countPendingSyncItems(), 2);

      // Server reconciles qtyOnHand = 99 (e.g. PC Web already had 84 + APK's +15 = 99)
      // and rekeys offline STK number to STK2026120055
      mockTransport.rekeyedNumbers = {moveRes.transaction.txnNumber: 'STK2026120055'};
      mockTransport.deltaInventoryItems = [
        {
          ...moveRes.item.toCloudJson(),
          'qtyOnHand': 99.0,
          'minStock': 10.0,
          'location': 'ชั้น A1',
          'updatedAt': '2026-12-08T12:00:00.000Z',
        },
      ];
      mockTransport.deltaStockTxns = [
        {
          ...moveRes.transaction.toCloudJson(),
          'txnNumber': 'STK2026120055',
          'qtyBefore': 84.0,
          'qtyAfter': 99.0,
        },
      ];

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isTrue);
      expect(res.pushedCount, 2);
      expect(res.pulledCount, 2);

      // Verify push payload included inventoryItems & stockTransactions
      final pushedMuts =
          mockTransport.calls.last.body['mutations'] as Map<String, dynamic>;
      expect((pushedMuts['inventoryItems'] as List).length, 1);
      expect((pushedMuts['stockTransactions'] as List).length, 1);

      // Verify server authoritative balance overwrote local optimistic qtyOnHand (15 -> 99)
      final reconciled =
          await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001');
      expect(reconciled!.qtyOnHand, 99.0);
      expect(reconciled.syncStatus, 'synced');

      // Verify rekeyed txnNumber & pendingCount reset to 0
      final txns = await AppDatabase.instance
          .listErpStockTransactions(itemId: 'hw_akl_smbf001');
      expect(txns.first.txnNumber, 'STK2026120055');
      expect(txns.first.qtyAfter, 99.0);
      expect(txns.first.syncStatus, 'synced');
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);

      // 2. Verify STAFF RBAC on push: only OUT/RETURN txns pushed, zero inventoryItems pushed
      await AppDatabase.instance.saveCloudSession(const CloudSession(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        token: 'tok_staff_v030',
        userId: 'u_staff_1',
        email: 'staff@akkaraphon.local',
        displayName: 'ช่างหน้างาน',
        role: 'STAFF',
        canViewPayroll: false,
        expiresAt: '2027-01-01T00:00:00.000Z',
      ));

      await AppDatabase.instance.upsertErpInventoryItem(
        reconciled.copyWith(note: 'local edit', syncStatus: 'pending'),
      );
      await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'OUT',
        qtyDelta: 4,
        refType: 'PROJECT',
        refNumber: 'งานหน้างาน',
      );
      await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 10,
      );

      mockTransport.deltaInventoryItems = const [];
      mockTransport.deltaStockTxns = const [];
      mockTransport.rekeyedNumbers = const {};
      mockTransport.calls.clear();

      final staffRes = await CloudSyncService.instance.syncNow();
      expect(staffRes.ok, isTrue);
      final staffMuts =
          mockTransport.calls.last.body['mutations'] as Map<String, dynamic>;
      expect((staffMuts['inventoryItems'] as List), isEmpty);
      final pushedStaffTxns = staffMuts['stockTransactions'] as List;
      expect(pushedStaffTxns.length, 1);
      expect((pushedStaffTxns.first as Map)['txnType'], 'OUT');

      // Verify purgeSyncedErpCache clears synced inventory/txns but keeps pending ones
      await AppDatabase.instance.purgeSyncedErpCache();
      final remainingItems = await AppDatabase.instance.listErpInventoryItems();
      expect(remainingItems.every((i) => i.syncStatus != 'synced'), isTrue);

      await db.close();
    });
  });

  group('v0.3.0 — Widget Render at 360dp @ 1.15x Text Scale (Zero Overflow)', () {
    Future<void> flushRealAsync(WidgetTester tester, {int rounds = 8}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pumpAndSettle();
    }

    void expectNoException(WidgetTester tester) {
      final err = tester.takeException();
      if (err != null) {
        final details =
            err is FlutterError ? err.toStringDeep() : err.toString();
        fail('Unexpected Flutter exception:\n$details');
      }
    }

    Widget wrapApp(Widget home, {double textScale = 1.15}) {
      return MaterialApp(
        theme: ThemeData(fontFamily: 'Sarabun'),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      );
    }

    testWidgets(
      'Test 5: ErpInventoryScreen & ErpHubScreen render cleanly at 360dp @ 1.15x for OWNER & STAFF with zero overflow',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport =
              _InventorySyncMockTransport()..offline = true;

          await AppDatabase.instance.saveCloudSession(const CloudSession(
            serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
            token: 'tok_owner_ui',
            userId: 'u_owner_ui',
            email: 'owner@akkaraphon.local',
            displayName: 'เจ้าของกิจการ',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2027-01-01T00:00:00.000Z',
          ));

          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
          final first = (await AppDatabase.instance
              .getErpInventoryItem('hw_akl_smbf001'))!;
          await AppDatabase.instance.upsertErpInventoryItem(
            first.copyWith(minStock: 10, location: 'ชั้น A2', syncStatus: 'synced'),
          );
          await AppDatabase.instance.recordLocalStockMovement(
            itemId: 'hw_akl_smbf001',
            txnType: 'IN',
            qtyDelta: 4,
            note: 'ทดสอบสต็อกใกล้หมด',
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        // 1. OWNER ErpHubScreen shows Inventory tile with low-stock badge
        await tester.pumpWidget(wrapApp(const ErpHubScreen(), textScale: 1.15));
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.byKey(const ValueKey('erp_hub_inventory_tile')), findsOneWidget);
        expect(find.text('ใกล้หมด 1'), findsOneWidget);

        // 2. OWNER ErpInventoryScreen across all 3 tabs + search + detail sheet
        await tester
            .pumpWidget(wrapApp(const ErpInventoryScreen(), textScale: 1.15));
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('คลังสต็อกอุปกรณ์'), findsOneWidget);
        expect(find.text('มูลค่าสต็อก'), findsOneWidget);

        // Search for AKL-SMBF001 and verify card + detail sheet render with zero overflow
        await tester.enterText(
          find.byKey(const ValueKey('inv_search_field')),
          'AKL-SMBF001',
        );
        await tester.pumpAndSettle();
        expectNoException(tester);
        expect(find.text('AKL-SMBF001'), findsWidgets);

        // Tap card to open Item Stock Card & Edit Detail Sheet
        await tester.tap(find.text('AKL-SMBF001').last);
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('บันทึกการแก้ไข'), findsOneWidget);
        Navigator.of(tester.element(find.text('บันทึกการแก้ไข'))).pop(false);
        await tester.pumpAndSettle();
        expectNoException(tester);

        // Switch to ใกล้หมด (1) tab -> verify 1-click PO CTA renders without overflow
        await tester.tap(find.text('ใกล้หมด (1)'));
        await tester.pumpAndSettle();
        expectNoException(tester);
        expect(find.byKey(const ValueKey('inv_btn_low_stock_po')), findsOneWidget);

        // Switch to Stock Card tab -> verify transaction renders without overflow
        await tester.tap(find.text('Stock Card'));
        await tester.pumpAndSettle();
        expectNoException(tester);
        expect(find.textContaining('ทดสอบสต็อกใกล้หมด'), findsOneWidget);

        // 3. STAFF ErpInventoryScreen hides cost/valuation & add-SKU button
        await tester.runAsync(() async {
          await AppDatabase.instance.saveCloudSession(const CloudSession(
            serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
            token: 'tok_staff_ui',
            userId: 'u_staff_ui',
            email: 'staff@akkaraphon.local',
            displayName: 'ช่างหน้างาน',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2027-01-01T00:00:00.000Z',
          ));
        });

        await tester.pumpWidget(
          wrapApp(
            const ErpInventoryScreen(key: ValueKey('staff_inv_screen')),
            textScale: 1.15,
          ),
        );
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('มูลค่าสต็อก'), findsNothing);
        expect(find.text('มีของในคลัง'), findsOneWidget);
        expect(find.byKey(const ValueKey('inv_btn_add_sku')), findsNothing);
      },
    );

    testWidgets(
      'Test 6: ProjectDetailScreen stock issue sheet & PO screen receive stock sheet work end-to-end at 360dp @ 1.15x',
      (tester) async {
        late Database db;
        late int projectId;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport =
              _InventorySyncMockTransport()..offline = true;
          await signInTestOwner();

          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
          // Seed initial stock = 20 on hw_akl_smbf001
          await AppDatabase.instance.recordLocalStockMovement(
            itemId: 'hw_akl_smbf001',
            txnType: 'IN',
            qtyDelta: 20,
          );

          // Create a project with BOM hardware matching AKL-SMBF001
          projectId = await AppDatabase.instance.createProject(
            name: 'บ้านคุณวิชัย (ทดสอบเบิกสต็อก)',
            note: 'ชั้น 1',
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: projectId,
              sortIndex: 0,
              refCode: 'D1',
              brandTitle: 'ALUMET',
              priceBrandKey: 'ALUMET',
              systemTitle: 'บานเฟี้ยม',
              patternId: 'al_fold_3',
              patternTitle: 'บานเฟี้ยม 3 บาน',
              selectedOptions: const {},
              sizeRows: const [SizeRowInput(widthMm: 2400, heightMm: 2200, qty: 1)],
              evaluatedSets: const [],
              hardware: const [
                AggregatedHardwareItem(
                  code: 'AKL-SMBF001',
                  name: 'บานพับล้อบนบานเฟี้ยม',
                  numericQty: 4,
                  unitOrNote: 'ชิ้น',
                ),
              ],
            ),
          );

          // Create a PO containing AKL-SMBF001 (qty 10)
          await AppDatabase.instance.upsertErpDocument(
            ErpDocumentModel(
              id: 'po_test_recv_1',
              docType: 'PO',
              docNumber: 'PO2026120001',
              issueDate: '2026-12-08',
              customerName: 'บจก. อลูเม็ท ซัพพลาย',
              grandTotal: 4850,
              items: const [
                ErpDocLineModel(
                  itemCode: 'AKL-SMBF001',
                  description: 'บานพับล้อบนบานเฟี้ยม',
                  quantity: 10,
                  unit: 'ชิ้น',
                  unitPrice: 485,
                  lineTotal: 4850,
                ),
              ],
              updatedAt: '2026-12-08T10:00:00.000Z',
            ),
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        // 1. ProjectDetailScreen -> open เบิก/ตัดสต็อกอุปกรณ์ -> deduct 4 pcs (20 -> 16)
        await tester.pumpWidget(
          wrapApp(ProjectDetailScreen(projectId: projectId), textScale: 1.15),
        );
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.byKey(const ValueKey('proj_btn_issue_stock')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('proj_btn_issue_stock')));
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('เบิก / คืนอุปกรณ์ตามโปรเจกต์'), findsOneWidget);

        await tester.ensureVisible(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
        await tester.tap(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
        await flushRealAsync(tester, rounds: 14);
        expectNoException(tester);

        late ErpInventoryItemModel afterIssue;
        await tester.runAsync(() async {
          afterIssue =
              (await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001'))!;
        });
        expect(afterIssue.qtyOnHand, 16.0);

        // 2. ErpSalesDocsScreen(poOnly: true) -> รับเข้าสต็อก -> receive 10 pcs (16 -> 26)
        await tester.pumpWidget(
          wrapApp(const ErpSalesDocsScreen(poOnly: true), textScale: 1.15),
        );
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.byKey(const ValueKey('po_receive_stock_po_test_recv_1')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('po_receive_stock_po_test_recv_1')));
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('รับเข้าสต็อกจาก PO2026120001'), findsOneWidget);

        await tester.ensureVisible(find.text('ยืนยันรับสินค้าเข้าคลัง'));
        await tester.tap(find.text('ยืนยันรับสินค้าเข้าคลัง'));
        await flushRealAsync(tester, rounds: 14);
        expectNoException(tester);

        late ErpInventoryItemModel afterRecv;
        await tester.runAsync(() async {
          afterRecv =
              (await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001'))!;
        });
        expect(afterRecv.qtyOnHand, 26.0);
      },
    );

    testWidgets(
      'Test 7: STAFF project issue never auto-creates unmatched SKU & CANCELLED PO hides receive CTA',
      (tester) async {
        late Database db;
        late int projectId;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport =
              _InventorySyncMockTransport()..offline = true;

          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
          await AppDatabase.instance.recordLocalStockMovement(
            itemId: 'hw_akl_smbf001',
            txnType: 'IN',
            qtyDelta: 10,
          );
          // Mark existing seeded txn as synced so we can measure pending cleanly
          await db.rawUpdate(
            "UPDATE erp_stock_transactions SET sync_status = 'synced'",
          );

          await AppDatabase.instance.saveCloudSession(const CloudSession(
            serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
            token: 'tok_staff_guard',
            userId: 'u_staff_guard',
            email: 'staff@akkaraphon.local',
            displayName: 'ช่างหน้างาน',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2027-01-01T00:00:00.000Z',
          ));

          projectId = await AppDatabase.instance.createProject(
            name: 'โปรเจกต์ทดสอบสิทธิ์ช่าง',
            note: '',
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: projectId,
              sortIndex: 0,
              refCode: 'W1',
              brandTitle: 'ALUMET',
              priceBrandKey: 'ALUMET',
              systemTitle: 'บานเลื่อน',
              patternId: 'al_slide_2',
              patternTitle: 'บานเลื่อน 2 บาน',
              selectedOptions: const {},
              sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 1200, qty: 1)],
              evaluatedSets: const [],
              hardware: const [
                AggregatedHardwareItem(
                  code: 'AKL-SMBF001',
                  name: 'บานพับล้อบนบานเฟี้ยม',
                  numericQty: 3,
                  unitOrNote: 'ชิ้น',
                ),
                AggregatedHardwareItem(
                  code: '',
                  name: 'ซิลิโคนยาแนวพิเศษ (ไม่อยู่ในคลัง)',
                  numericQty: 2,
                  unitOrNote: 'หลอด',
                ),
              ],
            ),
          );

          await AppDatabase.instance.upsertErpDocument(
            ErpDocumentModel(
              id: 'po_cancelled_1',
              docType: 'PO',
              docNumber: 'PO2026120099',
              issueDate: '2026-12-08',
              customerName: 'ร้านค้าทดสอบ',
              status: 'CANCELLED',
              grandTotal: 1000,
              items: const [],
              updatedAt: '2026-12-08T10:00:00.000Z',
            ),
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          wrapApp(ProjectDetailScreen(projectId: projectId), textScale: 1.15),
        );
        await flushRealAsync(tester);
        expectNoException(tester);

        await tester.tap(find.byKey(const ValueKey('proj_btn_issue_stock')));
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('ยังไม่พบในคลัง — กดเลือกจากคลังก่อนเบิก'), findsOneWidget);

        await tester.ensureVisible(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
        await tester.tap(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
        await flushRealAsync(tester, rounds: 14);
        expectNoException(tester);

        late ErpInventoryItemModel matchedAfter;
        late int pendingInvItems;
        late int totalItems;
        await tester.runAsync(() async {
          matchedAfter =
              (await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001'))!;
          final allAfter = await AppDatabase.instance.listErpInventoryItems();
          pendingInvItems = allAfter.where((e) => e.syncStatus == 'pending').length;
          totalItems = allAfter.length;
        });
        expect(matchedAfter.qtyOnHand, 7.0);
        expect(pendingInvItems, 0);
        expect(totalItems, 284);

        // CANCELLED PO hides receive stock CTA
        await tester.pumpWidget(
          wrapApp(const ErpSalesDocsScreen(poOnly: true), textScale: 1.15),
        );
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.byKey(const ValueKey('po_receive_stock_po_cancelled_1')), findsNothing);
      },
    );

    testWidgets(
      'Test 8: Full 258-row Stock Sheet PDF succeeds without TooManyPagesException & PO receive leaves unmatched non-hardware unchecked with prior-receipt warning',
      (tester) async {
        late Database db;
        late List<ErpInventoryItemModel> allItems;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport =
              _InventorySyncMockTransport()..offline = true;
          await signInTestOwner();

          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
          allItems = await AppDatabase.instance.listErpInventoryItems();
          expect(allItems.length, 284);

          // 1. Generate 258+ row PDF for both OWNER (with cost) & STAFF (without cost)
          final ownerPdf = await buildInventoryStockSheetPdf(
            items: allItems,
            shop: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
            canSeeCost: true,
          );
          expect(ownerPdf.length, greaterThan(5000));

          final staffPdf = await buildInventoryStockSheetPdf(
            items: allItems,
            shop: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
            canSeeCost: false,
          );
          expect(staffPdf.length, greaterThan(5000));

          // 2. Seed a PO with 1 matched hardware line + 1 unmatched aluminum bar line + 1 prior partial receive (4 of 10)
          await AppDatabase.instance.upsertErpDocument(
            ErpDocumentModel(
              id: 'po_mixed_1',
              docType: 'PO',
              docNumber: 'PO2026120088',
              issueDate: '2026-12-08',
              customerName: 'ร้านค้าผสม',
              grandTotal: 15000,
              items: const [
                ErpDocLineModel(
                  itemCode: 'AKL-SMBF001',
                  description: 'บานพับล้อบนบานเฟี้ยม',
                  quantity: 10,
                  unit: 'ชิ้น',
                  unitPrice: 485,
                  lineTotal: 4850,
                ),
                ErpDocLineModel(
                  itemCode: 'ALU',
                  description: 'เส้นอลูมิเนียมกล่อง 2x4 (ไม่ใช่ฮาร์ดแวร์)',
                  quantity: 20,
                  unit: 'เส้น',
                  unitPrice: 500,
                  lineTotal: 10000,
                ),
              ],
              updatedAt: '2026-12-08T10:00:00.000Z',
            ),
          );
          await AppDatabase.instance.recordLocalStockMovement(
            itemId: 'hw_akl_smbf001',
            txnType: 'IN',
            qtyDelta: 4,
            refType: 'PO',
            refId: 'po_mixed_1',
            refNumber: 'PO2026120088',
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          wrapApp(const ErpSalesDocsScreen(poOnly: true), textScale: 1.15),
        );
        await flushRealAsync(tester);
        expectNoException(tester);

        await tester.tap(find.byKey(const ValueKey('po_receive_stock_po_mixed_1')));
        await flushRealAsync(tester);
        expectNoException(tester);
        // Prior receipt warning banner MUST be visible
        expect(find.textContaining('ใบ PO นี้เคยรับของเข้าสต็อกแล้ว 1 รายการ'), findsOneWidget);

        // Confirm receive -> should receive remaining 6 pcs of AKL-SMBF001 (4 -> 10) and NOT auto-create ALU custom SKU!
        await tester.ensureVisible(find.text('ยืนยันรับสินค้าเข้าคลัง'));
        await tester.tap(find.text('ยืนยันรับสินค้าเข้าคลัง'));
        await flushRealAsync(tester, rounds: 14);
        expectNoException(tester);

        late ErpInventoryItemModel aklAfter;
        late int totalAfter;
        await tester.runAsync(() async {
          aklAfter = (await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001'))!;
          totalAfter = (await AppDatabase.instance.listErpInventoryItems()).length;
        });
        expect(aklAfter.qtyOnHand, 10.0);
        expect(totalAfter, 284);
      },
    );
  });
}
