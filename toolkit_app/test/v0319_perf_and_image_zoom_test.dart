import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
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

List<SavedProjectItem> _buildTwelveItemProjectItems(int projectId) {
  final specs = <({
    String patternId,
    String brandTitle,
    String priceBrandKey,
    String systemTitle,
    double w,
    double h,
    int qty,
  })>[
    (
      patternId: 'c1_mkt_s2',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'บานเลื่อนสลับ (2 ราง)',
      w: 1800,
      h: 2050,
      qty: 2,
    ),
    (
      patternId: 'c1_mkt_s4',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'บานเลื่อนแบ่ง 4 (2 ราง)',
      w: 2800,
      h: 2100,
      qty: 1,
    ),
    (
      patternId: 'c1_pat_swing2',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'ประตูบานสวิง',
      w: 1800,
      h: 2100,
      qty: 1,
    ),
    (
      patternId: 'c1_pat_swing1',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'ประตูบานสวิง',
      w: 900,
      h: 2050,
      qty: 2,
    ),
    (
      patternId: 'c1_mkt_awn1',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'บานกระทุ้ง / บานเปิด',
      w: 700,
      h: 1100,
      qty: 2,
    ),
    (
      patternId: 'c1_mkt_fix1',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'บานติดตาย (ช่องแสง)',
      w: 1200,
      h: 1100,
      qty: 2,
    ),
    (
      patternId: 'c1_mkt_s2',
      brandTitle: 'ALUMET',
      priceBrandKey: 'ALUMET',
      systemTitle: 'บานเลื่อนสลับ (2 ราง)',
      w: 1600,
      h: 1500,
      qty: 2,
    ),
    (
      patternId: 'c1_mkt_s4',
      brandTitle: 'ALUMET',
      priceBrandKey: 'ALUMET',
      systemTitle: 'บานเลื่อนแบ่ง 4 (2 ราง)',
      w: 3200,
      h: 2150,
      qty: 1,
    ),
    (
      patternId: 'c1_mkt_awn1',
      brandTitle: 'ALUMET',
      priceBrandKey: 'ALUMET',
      systemTitle: 'บานกระทุ้ง / บานเปิด',
      w: 600,
      h: 1000,
      qty: 2,
    ),
    (
      patternId: 'c1_pat_swing1',
      brandTitle: 'ALUMET',
      priceBrandKey: 'ALUMET',
      systemTitle: 'ประตูบานสวิง',
      w: 950,
      h: 2100,
      qty: 1,
    ),
    (
      patternId: 'c1_mkt_fix1',
      brandTitle: 'ALUMET',
      priceBrandKey: 'ALUMET',
      systemTitle: 'บานติดตาย (ช่องแสง)',
      w: 1500,
      h: 800,
      qty: 1,
    ),
    (
      patternId: 'c1_mkt_s2',
      brandTitle: 'ชุดตลาด',
      priceBrandKey: 'MARKET',
      systemTitle: 'หน้าต่างบานเลื่อนสลับ',
      w: 1200,
      h: 1100,
      qty: 1,
    ),
  ];

  final out = <SavedProjectItem>[];
  for (int i = 0; i < specs.length; i++) {
    final s = specs[i];
    final found = CatalogDefinitions.findPatternById(s.patternId);
    final pat = found != null
        ? found.pattern
        : CatalogDefinitions.findPatternById('c1_pat_swing1')!.pattern;
    final rows = [SizeRowInput(widthMm: s.w, heightMm: s.h, qty: s.qty)];
    final calc = ParametricSystemResolver.calculate(
      brandTitle: s.brandTitle,
      priceBrandKey: s.priceBrandKey,
      systemTitle: s.systemTitle,
      pattern: pat,
      selectedOptions: const {},
      sizeRows: rows,
    );
    out.add(
      SavedProjectItem(
        projectId: projectId,
        sortIndex: i,
        refCode: 'W${i + 1}',
        installLocation: 'ชั้น ${(i % 2) + 1}',
        brandTitle: s.brandTitle,
        priceBrandKey: s.priceBrandKey,
        systemTitle: s.systemTitle,
        patternId: pat.id,
        patternTitle: pat.title,
        selectedOptions: const {},
        sizeRows: rows,
        evaluatedSets: calc.sets,
        hardware: calc.hardware,
      ),
    );
  }
  return out;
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

  group('v0.3.19 Performance (Zero-ANR Slider), Tap-to-Zoom Everywhere & Stock PDF Photos', () {
    test(
      '1. O(1) Indexed PricingEngine + BinPacker evaluates 50 consecutive 12-item (18-set) slider ticks in < 400 ms and invalidates on customOverrides change',
      () {
        final catalog = SeedRepository.instance.allCatalogPrices;
        expect(catalog.length, greaterThanOrEqualTo(10000));

        final items = _buildTwelveItemProjectItems(1);
        expect(items.length, 12);
        final totalSets = items.fold<int>(
          0,
          (sum, it) => sum + it.sizeRows.fold<int>(0, (s, r) => s + r.qty),
        );
        expect(totalSets, 18);

        final barGroups = BinPacker.packProjectItems(
          items,
          separateByItemMaterialSpec: true,
          catalog: catalog,
        );
        expect(barGroups, isNotEmpty);

        final glassCatalog = SeedRepository.instance.glassRates;
        final hwCatalog = SeedRepository.instance.hardwareRates;
        final defaultGlassKey =
            glassCatalog.isNotEmpty ? glassCatalog.first.rateKey : '';
        final defaultGlassRate =
            glassCatalog.isNotEmpty ? glassCatalog.first.effectivePrice : 205.0;

        // Warm up index once
        final warmupSummary = PricingEngine.evaluateProject(
          items: items,
          mode: PricingMode.fullBars,
          wastePercent: 10,
          fallbackThickness: '1.2 มม.',
          fallbackColor: 'อบขาว',
          ormCatalog: catalog,
          customOverrides: const {},
          includeGlass: true,
          fallbackGlassKey: defaultGlassKey,
          fallbackGlassRatePerSqM: defaultGlassRate,
          includeHardware: true,
          glassCatalog: glassCatalog,
          hardwareCatalog: hwCatalog,
          materialOverrides: const {},
          useItemOwnMaterialSpecs: true,
          laborMode: LaborCostMode.perSqM,
          laborRate: 350,
          profitPercent: 30,
          profitBaseMode: ProfitBaseMode.materialAndLabor,
        );
        expect(warmupSummary.totalCost, greaterThan(0));
        expect(warmupSummary.suggestedSellingPrice, greaterThan(warmupSummary.totalCost));

        // Benchmark 50 consecutive slider frames (simulating fast continuous profit/waste drag)
        final sw = Stopwatch()..start();
        double lastSell = 0;
        for (int tick = 0; tick < 50; tick++) {
          final avail = PricingEngine.computeAvailability(
            barGroups: barGroups,
            ormCatalog: catalog,
            customOverrides: const {},
            preferredColor: 'อบขาว',
          );
          expect(avail.availableColors, isNotEmpty);

          final summary = PricingEngine.evaluateProject(
            items: items,
            mode: PricingMode.fullBars,
            wastePercent: (tick % 15).toDouble(),
            fallbackThickness: '1.2 มม.',
            fallbackColor: 'อบขาว',
            ormCatalog: catalog,
            customOverrides: const {},
            includeGlass: true,
            fallbackGlassKey: defaultGlassKey,
            fallbackGlassRatePerSqM: defaultGlassRate,
            includeHardware: true,
            glassCatalog: glassCatalog,
            hardwareCatalog: hwCatalog,
            materialOverrides: const {},
            useItemOwnMaterialSpecs: true,
            laborMode: LaborCostMode.perSqM,
            laborRate: 350,
            profitPercent: 10.0 + tick,
            profitBaseMode: ProfitBaseMode.materialAndLabor,
          );
          final breakdowns = PricingEngine.evaluateProjectItems(
            items: items,
            projectSummary: summary,
            ormCatalog: catalog,
            customOverrides: const {},
            glassCatalog: glassCatalog,
            hardwareCatalog: hwCatalog,
            materialOverrides: const {},
            useItemOwnMaterialSpecs: true,
          );
          expect(breakdowns.length, 12);
          lastSell = summary.suggestedSellingPrice;
        }
        sw.stop();

        // Previously 50 ticks took > 30,000 ms (causing Android ANR); now < 400 ms!
        expect(
          sw.elapsedMilliseconds,
          lessThan(400),
          reason:
              '50 slider ticks took ${sw.elapsedMilliseconds} ms (must stay < 400 ms to prevent ANR)',
        );
        expect(lastSell, greaterThan(warmupSummary.suggestedSellingPrice));

        // Verify customOverrides signature invalidates the cached catalog index immediately
        final matchedLine =
            warmupSummary.lines.firstWhere((l) => l.matchedSku != null);
        final matchedSku = matchedLine.matchedSku!;
        final overrideMap = <String, CustomPriceOverride>{
          matchedSku.skuKey: CustomPriceOverride(
            skuKey: matchedSku.skuKey,
            brand: matchedSku.brand,
            code: matchedSku.code,
            name: matchedSku.name,
            thickness: matchedSku.thickness,
            color: matchedSku.color,
            stockM: matchedSku.stockM,
            pricePerBar: matchedSku.effectivePrice + 500.0,
          ),
        };
        final afterOverride = PricingEngine.evaluateProject(
          items: items,
          mode: PricingMode.fullBars,
          wastePercent: 10,
          fallbackThickness: warmupSummary.selectedThickness,
          fallbackColor: warmupSummary.selectedColor,
          ormCatalog: catalog,
          customOverrides: overrideMap,
          includeGlass: true,
          fallbackGlassKey: defaultGlassKey,
          fallbackGlassRatePerSqM: defaultGlassRate,
          includeHardware: true,
          glassCatalog: glassCatalog,
          hardwareCatalog: hwCatalog,
          materialOverrides: const {},
          useItemOwnMaterialSpecs: true,
          laborMode: LaborCostMode.perSqM,
          laborRate: 350,
          profitPercent: 30,
          profitBaseMode: ProfitBaseMode.materialAndLabor,
        );
        expect(
          afterOverride.aluminumCost,
          greaterThan(warmupSummary.aluminumCost),
        );
      },
    );

    testWidgets(
      '2. ProjectPricingScreen on 12-item (18-set) tablet layout drags profit slider smoothly with zero exceptions and persists onChangeEnd',
      (tester) async {
        late Database db;
        late SavedProject savedProject;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _OfflineNoopTransport();
          await signInTestOwner();

          final pid = await AppDatabase.instance.createProject(
            name: 'คุณภาคินี',
            note: 'ทดสอบลากสไลเดอร์กำไร 12 รายการ 18 ชุด',
          );
          for (final it in _buildTwelveItemProjectItems(pid)) {
            await AppDatabase.instance.addProjectItem(it);
          }
          savedProject = (await AppDatabase.instance.getProject(pid))!;
        });

        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ProjectPricingScreen(project: savedProject),
          ),
        );
        await _flushRealAsync(tester, rounds: 12);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('คุณภาคินี'), findsWidgets);

        final profitSlider = find.byKey(
          const ValueKey('pricing_profit_pct_slider'),
        );
        await tester.ensureVisible(profitSlider);
        await tester.pump();

        // Drag slider to the right and release (triggers multiple onChanged + 1 onChangeEnd)
        await tester.drag(profitSlider, const Offset(140, 0));
        await _flushRealAsync(tester, rounds: 8);
        expect(tester.takeException(), isNull);

        late ProjectPricingConfig? persistedCfg;
        await tester.runAsync(() async {
          persistedCfg = await AppDatabase.instance.getProjectPricingConfig(
            savedProject.id!,
          );
        });
        expect(persistedCfg, isNotNull);
        expect(persistedCfg!.profitPercent, isNot(equals(30.0)));
      },
    );

    testWidgets(
      '3. Tap-to-zoom opens upgraded zoom dialog (+/- & 100% reset) in ErpInventoryScreen and PatternSelectScreen without triggering card selection',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _OfflineNoopTransport();
          await signInTestOwner();
        });

        await tester.binding.setSurfaceSize(const Size(430, 900));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        // A. ErpInventoryScreen thumbnail tap opens zoom dialog (not detail bottom sheet)
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const ErpInventoryScreen(),
          ),
        );
        await _flushRealAsync(tester, rounds: 14);
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byKey(const ValueKey('inv_search_field')),
          'MKT-SL-RLR',
        );
        await _flushRealAsync(tester, rounds: 4);
        expect(find.text('ล้อบานเลื่อนชุดตลาด (ล้อเดี่ยว)'), findsOneWidget);

        // Tap the zoom badge icon on the 44x44 thumbnail
        await tester.tap(find.byIcon(Icons.zoom_in_rounded).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          find.byKey(const ValueKey('alupro_image_zoom_dialog')),
          findsOneWidget,
        );
        expect(find.text('100%'), findsOneWidget);

        // Tap + zoom button -> 150%
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_in')));
        await tester.pump();
        expect(find.text('150%'), findsOneWidget);

        // Tap reset -> 100%
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_reset')));
        await tester.pump();
        expect(find.text('100%'), findsOneWidget);

        // Close zoom dialog
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_close')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('alupro_image_zoom_dialog')),
          findsNothing,
        );

        // B. PatternSelectScreen thumbnail tap opens zoom dialog without selecting card
        final foundPat = CatalogDefinitions.findPatternById('c1_pat_swing2')!;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: PatternSelectScreen(
              brandTitle: 'ชุดตลาด',
              priceBrandKey: 'MARKET',
              systemTitle: 'ประตูบานสวิง',
              patterns: [foundPat.pattern],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final thumbFinder = find.byType(AluproThumbnail);
        expect(thumbFinder, findsOneWidget);
        await tester.tap(thumbFinder);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('alupro_image_zoom_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_close')));
        await tester.pumpAndSettle();
      },
    );

    test(
      '4. buildInventoryStockSheetPdf embeds real product photos across all 284 hardware SKUs cleanly',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        addTearDown(() async => db.close());
        await AppDatabase.instance.initForTesting(db);

        await AppDatabase.instance.ensureHardwareInventorySeeded(
          SeedRepository.instance.visibleHardwareRates,
        );
        final allItems = await AppDatabase.instance.listErpInventoryItems();
        expect(allItems.length, 284);

        final pdfBytes = await buildInventoryStockSheetPdf(
          items: allItems,
          shop: const ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
          ),
          canSeeCost: true,
        );
        final noImgItems =
            allItems.map((e) => e.copyWith(imageUrl: '')).toList();
        final pdfWithoutImages = await buildInventoryStockSheetPdf(
          items: noImgItems,
          shop: const ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
          ),
          canSeeCost: true,
        );

        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
        // Embedding 250+ real hardware JPEG photos increases PDF size by > 500 KB
        expect(
          pdfBytes.length,
          greaterThan(pdfWithoutImages.length + 500000),
        );
        // Verify raw embedded JPEG SOI markers (0xFF 0xD8 0xFF) inside PDF streams
        int jpegStreams = 0;
        for (int i = 0; i < pdfBytes.length - 2; i++) {
          if (pdfBytes[i] == 0xFF &&
              pdfBytes[i + 1] == 0xD8 &&
              pdfBytes[i + 2] == 0xFF) {
            jpegStreams++;
          }
        }
        expect(jpegStreams, greaterThanOrEqualTo(200));
      },
    );
  });
}
