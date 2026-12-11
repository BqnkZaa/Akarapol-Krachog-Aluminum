import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'package:toolkit_app/screens/material_editor_sheets.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

import 'test_auth_helper.dart';

class _OfflineNoopTransport implements CloudHttpTransport {
  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    throw const SocketException('Offline test transport');
  }
}

Future<void> _flushRealAsync(WidgetTester tester, {int rounds = 10}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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

  group('v0.3.18 Market Hardware Catalog & Inventory (26 Customer Photos & Gaskets)', () {
    const expectedMarketCodes = <String>[
      'MKT-SL-RLR',
      'MKT-SL-LCK',
      'MKT-SL-KEY',
      'MKT-SL-KEY2',
      'MKT-SL-DMY',
      'MKT-SL-DMY0',
      'MKT-SL-BMP',
      'MKT-SL-BMP-SQ',
      'MKT-SL-ILK',
      'MKT-SW-CLS',
      'MKT-SW-HDL',
      'MKT-SW-BLT',
      'MKT-SW-LCK',
      'MKT-HG-RLR',
      'MKT-HG-GID',
      'MKT-HG-LCK',
      'MKT-UN-HNG',
      'MKT-UN-HDL',
      'MKT-UN-HDL-R',
      'MKT-RUB-01',
      'MKT-RUB-02',
      'MKT-RUB-04',
      'MKT-RUB-05',
      'MKT-RUB-06',
      'MKT-RUB-07',
      'MKT-RUB-10',
    ];

    test('1. 100% 1:1 parity between APK visibleHardwareRates (284) and Web hardware-catalog-seed.json (284) + image files on disk', () {
      final visible = SeedRepository.instance.visibleHardwareRates;
      expect(visible.length, 284);

      final mkt = visible.where((r) => r.brand == 'MARKET').toList();
      expect(mkt.length, 26);
      expect(mkt.map((r) => r.code).toList(), equals(expectedMarketCodes));

      final webSeedFile = File('../src/data/hardware-catalog-seed.json');
      expect(webSeedFile.existsSync(), isTrue);
      final webList = (jsonDecode(webSeedFile.readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      expect(webList.length, 284);

      final webById = {for (final e in webList) e['id'] as String: e};
      expect(webById.length, 284);

      for (final item in mkt) {
        final detId = buildHardwareCatalogItemId(item.code);
        expect(detId, startsWith('hw_mkt_'));
        final webEntry = webById[detId];
        expect(webEntry, isNotNull, reason: 'Missing $detId in Web seed');
        expect(webEntry!['skuCode'], item.code);
        expect(webEntry['rateKey'], item.rateKey);
        expect(webEntry['name'], item.name);
        expect(webEntry['brand'], 'MARKET');
        expect(webEntry['subCategory'], item.subCategory);
        expect(webEntry['unit'], item.unit);
        expect((webEntry['unitCost'] as num).toDouble(), item.factoryPrice);

        // Verify both APK and Web .jpg image files exist and are non-empty
        final apkPath = item.imageAssetPath!;
        expect(apkPath, startsWith('assets/hardware/mkt_'));
        expect(File(apkPath).existsSync(), isTrue, reason: 'Missing APK $apkPath');
        expect(File(apkPath).lengthSync(), greaterThan(1000));

        final webImgUrl = webEntry['imageUrl'] as String;
        expect(webImgUrl, '/$apkPath');
        final webImgFile = File('../public$webImgUrl');
        expect(webImgFile.existsSync(), isTrue, reason: 'Missing Web $webImgUrl');
        expect(webImgFile.lengthSync(), greaterThan(1000));

        // Verify AluproImageRegistry resolves exact mkt_*.jpg photo
        expect(
          AluproImageRegistry.instance
              .resolveHardwareAsset(code: item.code, name: item.name),
          apkPath,
        );
      }
    });

    test('2. Non-destructive upgrade seeding: existing 258-item DB with non-zero stock adds 26 MARKET SKUs cleanly', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(() async => db.close());
      await AppDatabase.instance.initForTesting(db);

      final preUpgradeRates = SeedRepository.instance.visibleHardwareRates
          .where((r) => r.brand != 'MARKET')
          .toList();
      expect(preUpgradeRates.length, 258);

      final firstInsert = await AppDatabase.instance
          .ensureHardwareInventorySeeded(preUpgradeRates);
      expect(firstInsert, 258);

      // Simulate existing stock on an ALUMET item before upgrading to v0.3.18
      await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_akl_smbf001',
        txnType: 'IN',
        qtyDelta: 15,
        note: 'ยอดยกมาก่อนอัปเกรด',
      );

      final upgradeInsert = await AppDatabase.instance
          .ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
      expect(upgradeInsert, 26);

      final allAfter = await AppDatabase.instance.listErpInventoryItems();
      expect(allAfter.length, 284);
      final preservedAkl =
          await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001');
      expect(preservedAkl!.qtyOnHand, 15.0);

      final rub01 =
          await AppDatabase.instance.getErpInventoryItem('hw_mkt_rub_01');
      expect(rub01, isNotNull);
      expect(rub01!.skuCode, 'MKT-RUB-01');
      expect(rub01.brand, 'MARKET');
      expect(rub01.unit, 'ม้วน');
      expect(rub01.syncStatus, 'synced');
    });

    test('3. Built-in Market formulas emit exact new SKUs (MKT-SL-KEY2, MKT-SL-BMP-SQ, MKT-UN-HDL-R, MKT-SW-BLT) & match inventory 1:1', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(() async => db.close());
      await AppDatabase.instance.initForTesting(db);
      await AppDatabase.instance.ensureHardwareInventorySeeded(
        SeedRepository.instance.visibleHardwareRates,
      );
      final invItems = await AppDatabase.instance.listErpInventoryItems();

      // A. 4-panel center-opening exterior sliding door with square bumpers
      final s4 = CatalogDefinitions.findPatternById('c1_mkt_s4_top')!.pattern;
      final outS4Ext = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s4,
        selectedOptions: const {
          'usage_type': 'ext_door',
          'bumper_rubber': 'square',
        },
        sizeRows: const [
          SizeRowInput(widthMm: 3200, heightMm: 2400, auxMm: 2000, qty: 1),
        ],
      );
      expect(
        outS4Ext.hardware.any((h) => h.code == 'MKT-SL-KEY2' && h.numericQty == 1),
        isTrue,
      );
      expect(
        outS4Ext.hardware
            .any((h) => h.code == 'MKT-SL-BMP-SQ' && h.numericQty == 4),
        isTrue,
      );

      // B. Right-hand vs Left-hand Union awning handle
      final unionAwn =
          CatalogDefinitions.findPatternById('c1_pat_union_awn1')!.pattern;
      final outRight = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานกระทุ้งยูเนี่ยน',
        pattern: unionAwn,
        selectedOptions: const {'handle_side': 'ขวา'},
        sizeRows: const [SizeRowInput(widthMm: 600, heightMm: 1100, qty: 1)],
      );
      expect(
        outRight.hardware.any((h) => h.code == 'MKT-UN-HDL-R'),
        isTrue,
      );
      expect(
        AluproImageRegistry.instance
            .resolveHardwareAsset(code: 'MKT-UN-HDL-R', name: 'มือจับกระทุ้งขวา'),
        'assets/hardware/mkt_un_hdl_r.jpg',
      );

      // C. Double swing door emits MKT-SW-BLT (2 ชุด), single swing omits MKT-SW-BLT
      final sw2 = CatalogDefinitions.findPatternById('c1_pat_swing2')!.pattern;
      final outSw2 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: sw2,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 1)],
      );
      expect(
        outSw2.hardware.any((h) => h.code == 'MKT-SW-BLT' && h.numericQty == 2),
        isTrue,
      );

      final sw1 = CatalogDefinitions.findPatternById('c1_pat_swing1')!.pattern;
      final outSw1 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: sw1,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 900, heightMm: 2100, qty: 1)],
      );
      expect(outSw1.hardware.any((h) => h.code == 'MKT-SW-BLT'), isFalse);

      // Every emitted Market hardware SKU (except generic silicone) matches inventory by exact SKU
      for (final hw in [...outS4Ext.hardware, ...outRight.hardware, ...outSw2.hardware]) {
        if (hw.code == 'GEN-SIL-01') continue;
        final match = matchHardwareToInventory(
          code: hw.code,
          name: hw.name,
          inventory: invItems,
        );
        expect(match.item, isNotNull, reason: 'Unmatched inventory for ${hw.code}');
        expect(match.matchType, 'CODE');

        final priced = PricingEngine.matchHardwareRate(
          hw: hw,
          mergedHwRates: SeedRepository.instance.hardwareRates,
        );
        expect(priced, isNotNull, reason: 'Unmatched rate for ${hw.code}');
      }

      // Fuzzy search in Studio/Editor ranks MARKET first and matches Thai alias 'ชุดท้องตลาด'
      final hits = searchCatalogHardware(
        items: SeedRepository.instance.visibleHardwareRates,
        query: 'ชุดท้องตลาด ยาง #01',
        preferredBrand: 'MARKET',
      );
      expect(hits, isNotEmpty);
      expect(hits.first.code, 'MKT-RUB-01');
    });

    testWidgets('4. HardwareCatalogScreen & ErpInventoryScreen show ชุดท้องตลาด (26) while hiding 100% of ฿ prices in Default Technician Mode', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        await AppDatabase.instance.initForTesting(db);
        CloudSyncService.instance.transport = _OfflineNoopTransport();
        await AppDatabase.instance.saveCloudSession(null);
        await AppDatabase.instance.setCloudSessionExpired(false);
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      await tester.binding.setSurfaceSize(const Size(430, 920));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await tester.runAsync(() => db.close());
      });

      // A. HardwareCatalogScreen opened on MARKET tab in Default Technician Mode
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: const HardwareCatalogScreen(initialBrand: 'MARKET'),
        ),
      );
      await _flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      expect(find.text('ชุดท้องตลาด (26)'), findsOneWidget);
      expect(find.text('26 รายการ'), findsOneWidget);
      expect(find.text('ประตูบานสวิง'), findsWidgets);
      // Zero Baht signs leaked in Default Technician Mode!
      expect(find.textContaining('฿'), findsNothing);

      // Search for rubber gasket #01 in HardwareCatalogScreen
      await tester.enterText(
        find.byKey(const ValueKey('hw_catalog_search')),
        '#01',
      );
      await _flushRealAsync(tester, rounds: 4);
      expect(find.text('MKT-RUB-01'), findsOneWidget);
      expect(find.text('ยางอัดกระจก / ยางขอบบาน'), findsWidgets);
      expect(find.textContaining('฿'), findsNothing);

      // B. ErpInventoryScreen filters by ชุดท้องตลาด and hides costs in Technician Mode
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: const ErpInventoryScreen(),
        ),
      );
      await _flushRealAsync(tester, rounds: 14);
      expect(tester.takeException(), isNull);

      expect(find.widgetWithText(ChoiceChip, 'ชุดท้องตลาด'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'ชุดท้องตลาด'));
      await _flushRealAsync(tester, rounds: 6);
      expect(tester.takeException(), isNull);

      expect(find.text('MKT-HG-GID'), findsOneWidget);
      expect(find.textContaining('฿'), findsNothing);

      // Search for MKT-SL-RLR in ErpInventoryScreen while still in Technician Mode
      await tester.enterText(
        find.byKey(const ValueKey('inv_search_field')),
        'MKT-SL-RLR',
      );
      await _flushRealAsync(tester, rounds: 4);
      expect(find.text('ล้อบานเลื่อนชุดตลาด (ล้อเดี่ยว)'), findsOneWidget);
      expect(find.textContaining('฿'), findsNothing);

      // Verify OWNER login reveals unit costs on the same ชุดท้องตลาด items
      await tester.runAsync(() async {
        await signInTestOwner();
      });
      await _flushRealAsync(tester, rounds: 6);
      expect(find.textContaining('฿'), findsWidgets);
    });
  });
}
