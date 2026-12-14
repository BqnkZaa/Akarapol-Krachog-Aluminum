import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _V0326SyncMockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body})> calls = [];
  List<Map<String, dynamic>> deltaToolItems = const [];
  List<Map<String, dynamic>> deltaToolCheckouts = const [];
  List<String> appliedToolCheckoutIds = const [];

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body));
    final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
    final pushedChks = (muts['toolCheckouts'] as List<dynamic>?) ?? const [];
    final autoApplied = appliedToolCheckoutIds.isNotEmpty
        ? appliedToolCheckoutIds
        : pushedChks
            .map((e) => ((e as Map)['id'] ?? '').toString())
            .where((s) => s.isNotEmpty)
            .toList();
    return CloudHttpResponse(
      statusCode: 200,
      body: jsonEncode({
        'ok': true,
        'serverTime': '2026-12-14T13:00:00.000Z',
        'appliedToolCheckoutIds': autoApplied,
        'rejectedToolCheckoutIds': const <String>[],
        'delta': {
          'projects': const [],
          'formulaOverrides': const [],
          'customSystems': const [],
          'priceOverrides': const [],
          'contacts': const [],
          'documents': const [],
          'employees': const [],
          'payrollRuns': const [],
          'expenses': const [],
          'whtCerts': const [],
          'inventoryItems': const [],
          'stockTransactions': const [],
          'toolItems': deltaToolItems,
          'toolCheckouts': deltaToolCheckouts,
        },
      }),
    );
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
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
    AluproImageRegistry.instance
        .syncHardwareCatalogImages(SeedRepository.instance.hardwareRates);
  });

  group('v0.3.26 — Per-Color Hardware Stock Split, Shop Tool Stock & Fast APK', () {
    test(
      '1. Multi-color hardware items split into 434 per-color SKUs (AHD-ICSL050 ขาว & AHD-ICSL050-BLK ดำ) & upgrade preserves stock',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        addTearDown(() async => db.close());
        await AppDatabase.instance.initForTesting(db);

        // Simulate legacy unsplit row with combined colorNote "ขาว, ดำ" and existing stock = 18
        await AppDatabase.instance.upsertErpInventoryItem(
          const ErpInventoryItemModel(
            id: 'hw_ahd_icsl050',
            skuCode: 'AHD-ICSL050',
            rateKey: 'HW|AHD-ICSL050|รับล็อกบานเลื่อน (HD-1127)',
            name: 'รับล็อกบานเลื่อน (HD-1127)',
            brand: 'ALUMET',
            subCategory: 'บานเลื่อน',
            colorNote: 'ขาว, ดำ',
            unit: 'ชิ้น',
            unitCost: 35.0,
            qtyOnHand: 18.0,
            minStock: 5.0,
            imageUrl: '/assets/hardware/alu_ahd_icsl050.jpg',
            isCustom: false,
            updatedAt: '2026-12-13T10:00:00.000Z',
            syncStatus: 'synced',
          ),
        );

        final inserted = await AppDatabase.instance.ensureHardwareInventorySeeded(
          SeedRepository.instance.visibleHardwareRates,
        );
        expect(inserted, 433);

        final all = await AppDatabase.instance.listErpInventoryItems();
        expect(all.length, 434);

        final whiteItem =
            await AppDatabase.instance.getErpInventoryItem('hw_ahd_icsl050');
        final blackItem =
            await AppDatabase.instance.getErpInventoryItem('hw_ahd_icsl050__blk');
        expect(whiteItem, isNotNull);
        expect(blackItem, isNotNull);

        // Legacy row migrated cleanly to 'ขาว' while preserving qtyOnHand = 18!
        expect(whiteItem!.skuCode, 'AHD-ICSL050');
        expect(whiteItem.colorNote, 'ขาว');
        expect(whiteItem.qtyOnHand, 18.0);
        expect(whiteItem.minStock, 5.0);

        // New black sibling SKU can be counted independently!
        expect(blackItem!.skuCode, 'AHD-ICSL050-BLK');
        expect(blackItem.colorNote, 'ดำ');
        expect(blackItem.qtyOnHand, 0.0);

        await AppDatabase.instance.recordLocalStockMovement(
          itemId: 'hw_ahd_icsl050__blk',
          txnType: 'IN',
          qtyDelta: 12,
        );
        final blackAfter =
            await AppDatabase.instance.getErpInventoryItem('hw_ahd_icsl050__blk');
        final whiteAfter =
            await AppDatabase.instance.getErpInventoryItem('hw_ahd_icsl050');
        expect(blackAfter!.qtyOnHand, 12.0);
        expect(whiteAfter!.qtyOnHand, 18.0);

        // AluproImageRegistry resolves real hardware photo for color-suffixed SKU
        final resolvedImg = AluproImageRegistry.instance.resolveHardwareAsset(
          code: 'AHD-ICSL050-BLK',
          name: 'รับล็อกบานเลื่อน (HD-1127)',
        );
        expect(resolvedImg, isNotNull);
        expect(File(resolvedImg!).existsSync(), isTrue);

        // Color-aware matchHardwareToInventory picks BLK for black openings and base for white openings
        final mBlack = matchHardwareToInventory(
          code: 'AHD-ICSL050',
          name: 'รับล็อกบานเลื่อน (HD-1127)',
          colorHint: 'ดำด้าน',
          inventory: all,
        );
        expect(mBlack.item?.skuCode, 'AHD-ICSL050-BLK');

        final mWhite = matchHardwareToInventory(
          code: 'AHD-ICSL050',
          name: 'รับล็อกบานเลื่อน (HD-1127)',
          colorHint: 'อบขาว',
          inventory: all,
        );
        expect(mWhite.item?.skuCode, 'AHD-ICSL050');
      },
    );

    test(
      '2. Tool Stock & Tool Checkout/Return lifecycle: empty start, add tool, checkout, partial/damaged return, repair, CSV & PDF',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        addTearDown(() async => db.close());
        await AppDatabase.instance.initForTesting(db);

        // Starts empty so shop owner fills in their own tool details
        expect(await AppDatabase.instance.listErpToolItems(), isEmpty);

        final drill = await AppDatabase.instance.saveLocalToolItem(
          name: 'สว่านโรตารี่ไร้สาย Makita',
          category: 'เครื่องมือไร้สาย/แบตเตอรี่',
          brandModel: 'Makita DHR242',
          unit: 'เครื่อง',
          totalQty: 3,
          location: 'ตู้เครื่องมือ A',
          note: 'พร้อมแบต 2 ก้อน',
        );
        expect(drill.toolCode, 'TOOL-001');
        expect(drill.totalQty, 3.0);
        expect(drill.availableQty, 3.0);

        // Checkout 2 drills to ช่างเอก for บ้านคุณสมชาย
        final chkRes = await AppDatabase.instance.recordLocalToolCheckout(
          toolId: drill.id,
          qtyOut: 2,
          borrowerName: 'ช่างเอก',
          projectName: 'บ้านคุณสมชาย',
          checkoutDate: '2026-12-14',
        );
        expect(chkRes.checkout.checkoutNo, 'TL2026120001');
        expect(chkRes.checkout.status, 'OPEN');
        expect(chkRes.tool.checkedOutQty, 2.0);
        expect(chkRes.tool.availableQty, 1.0);

        // Over-checkout beyond availableQty (1 remaining) throws StateError
        expect(
          () => AppDatabase.instance.recordLocalToolCheckout(
            toolId: drill.id,
            qtyOut: 2,
            borrowerName: 'ช่างบอย',
          ),
          throwsStateError,
        );

        // Partial GOOD return of 1 drill -> 1 still checked out, available becomes 2
        final ret1 = await AppDatabase.instance.recordLocalToolReturn(
          checkoutId: chkRes.checkout.id,
          returnQty: 1,
          returnCondition: 'GOOD',
        );
        expect(ret1.checkout.status, 'OPEN');
        expect(ret1.checkout.openRemainingQty, 1.0);
        expect(ret1.tool.checkedOutQty, 1.0);
        expect(ret1.tool.availableQty, 2.0);

        // Final DAMAGED return of remaining 1 drill -> status RETURNED, maintenanceQty = 1, available = 2
        final ret2 = await AppDatabase.instance.recordLocalToolReturn(
          checkoutId: chkRes.checkout.id,
          returnQty: 1,
          returnCondition: 'DAMAGED',
          returnNote: 'หัวจับดอกสว่านหลวม',
        );
        expect(ret2.checkout.status, 'RETURNED');
        expect(ret2.tool.checkedOutQty, 0.0);
        expect(ret2.tool.maintenanceQty, 1.0);
        expect(ret2.tool.availableQty, 2.0);

        // Repair complete -> maintenanceQty back to 0, available back to 3!
        final repaired =
            await AppDatabase.instance.markLocalToolRepaired(toolId: drill.id);
        expect(repaired.maintenanceQty, 0.0);
        expect(repaired.availableQty, 3.0);

        // Export CSV & A4 PDF report cleanly
        final tools = await AppDatabase.instance.listErpToolItems();
        final chks = await AppDatabase.instance.listErpToolCheckouts();
        final csv1 = buildToolStockCsv(tools);
        final csv2 = buildToolCheckoutsCsv(chks, {drill.id: repaired});
        expect(csv1, contains('สว่านโรตารี่ไร้สาย Makita'));
        expect(csv2, contains('ช่างเอก'));

        final pdf = await buildToolStockReportPdf(
          items: tools,
          activeCheckouts: const [],
          toolById: {drill.id: repaired},
          shop: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
        );
        expect(pdf.length, greaterThan(1500));
      },
    );

    test(
      '3. 2-Way CloudSyncService pushes toolItems (OWNER/OFFICE) & toolCheckouts (all roles including STAFF)',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        addTearDown(() async => db.close());
        await AppDatabase.instance.initForTesting(db);

        final mock = _V0326SyncMockTransport();
        CloudSyncService.instance.transport = mock;
        await signInTestOwner();

        final grinder = await AppDatabase.instance.saveLocalToolItem(
          name: 'หินเจียร 4 นิ้ว Bosch',
          totalQty: 2,
        );
        final chk = await AppDatabase.instance.recordLocalToolCheckout(
          toolId: grinder.id,
          qtyOut: 1,
          borrowerName: 'ช่างต้น',
          projectName: 'หน้างานคลอง 4',
        );

        final resOwner = await CloudSyncService.instance.syncNow();
        expect(resOwner.ok, isTrue);
        final ownerMuts =
            mock.calls.last.body['mutations'] as Map<String, dynamic>;
        expect((ownerMuts['toolItems'] as List).length, 1);
        expect((ownerMuts['toolCheckouts'] as List).length, 1);
        expect(await AppDatabase.instance.countPendingSyncItems(), 0);

        // Switch to STAFF -> STAFF can push return of toolCheckouts, but toolItems master edit is not pushed
        await AppDatabase.instance.saveCloudSession(const CloudSession(
          serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
          token: 'tok_staff_tool',
          userId: 'u_staff_tool',
          email: 'staff@akkaraphon.local',
          displayName: 'ช่างต้น',
          role: 'STAFF',
          canViewPayroll: false,
          expiresAt: '2027-01-01T00:00:00.000Z',
        ));
        await AppDatabase.instance.recordLocalToolReturn(
          checkoutId: chk.checkout.id,
          returnQty: 1,
        );
        mock.calls.clear();
        final resStaff = await CloudSyncService.instance.syncNow();
        expect(resStaff.ok, isTrue);
        final staffMuts =
            mock.calls.last.body['mutations'] as Map<String, dynamic>;
        expect((staffMuts['toolItems'] as List), isEmpty);
        expect((staffMuts['toolCheckouts'] as List).length, 1);
      },
    );

    testWidgets(
      '4. ErpToolsScreen & ErpInventoryScreen color badges render cleanly at 360x740 @ 1.15x with interactive add/checkout/return',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _V0326SyncMockTransport();
          await signInTestOwner();
          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        Widget wrap(Widget home) => MaterialApp(
              theme: ThemeData(fontFamily: 'Sarabun'),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: const TextScaler.linear(1.15)),
                child: child!,
              ),
              home: home,
            );

        Future<void> flush() async {
          for (int i = 0; i < 8; i++) {
            await tester.pump();
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
          }
          await tester.pumpAndSettle();
        }

        // 1. ErpHubScreen shows Tool Stock tile
        await tester.pumpWidget(wrap(const ErpHubScreen()));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('erp_hub_tools_tile')), findsOneWidget);

        // 2. ErpInventoryScreen searches AHD-ICSL050 and shows BOTH สีขาว and สีดำ badges
        await tester.pumpWidget(wrap(const ErpInventoryScreen()));
        await flush();
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('inv_search_field')),
          'ICSL050',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('AHD-ICSL050'), findsOneWidget);
        expect(find.text('AHD-ICSL050-BLK'), findsOneWidget);
        expect(find.text('สีขาว'), findsWidgets);
        expect(find.text('สีดำ'), findsWidgets);

        // 3. ErpToolsScreen interactive create -> checkout -> return at 360x740 @ 1.15x
        await tester.pumpWidget(wrap(const ErpToolsScreen()));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ยังไม่มีรายการเครื่องมือในคลัง'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('tools_btn_add_tool')));
        await flush();
        await tester.enterText(
          find.byKey(const ValueKey('tool_form_name')),
          'ระดับน้ำเลเซอร์เขียว',
        );
        await tester.enterText(
          find.byKey(const ValueKey('tool_form_total_qty')),
          '2',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('tool_form_btn_save')),
        );
        await tester.tap(find.byKey(const ValueKey('tool_form_btn_save')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ระดับน้ำเลเซอร์เขียว'), findsOneWidget);

        // Tap เบิกเครื่องมือใช้
        await tester.tap(find.text('เบิกเครื่องมือใช้'));
        await flush();
        await tester.enterText(
          find.byKey(const ValueKey('tool_chk_borrower')),
          'ช่างนัท',
        );
        await tester.enterText(
          find.byKey(const ValueKey('tool_chk_project')),
          'บ้านคุณกิตติ',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('tool_chk_btn_confirm')),
        );
        await tester.tap(find.byKey(const ValueKey('tool_chk_btn_confirm')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('ช่างนัท'), findsOneWidget);

        // Tap inline รับคืน
        await tester.tap(find.text('รับคืน'));
        await flush();
        await tester.ensureVisible(
          find.byKey(const ValueKey('tool_ret_btn_confirm')),
        );
        await tester.tap(find.byKey(const ValueKey('tool_ret_btn_confirm')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('2 / 2'), findsOneWidget);
      },
    );
  });
}
