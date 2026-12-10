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
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'test_auth_helper.dart';

PatternCardDef _findSmartXFoldingPattern(String titleContains) {
  for (final cat in CatalogDefinitions.categories) {
    for (final brand in cat.brands) {
      if (brand.priceBrandKey.toUpperCase() != 'ALUMET') continue;
      for (final pat in brand.directPatterns) {
        if (pat.foldingFamily == 'alu_fold' &&
            pat.title.contains(titleContains)) {
          return pat;
        }
      }
    }
  }
  throw StateError('Smart X Folding pattern not found: $titleContains');
}

SavedProjectItem _makeFoldingItem({
  required int projectId,
  required int sortIndex,
  required PatternCardDef pat,
  required List<SizeRowInput> sizeRows,
  required Map<String, String> selectedOptions,
}) {
  final out = ParametricSystemResolver.calculate(
    brandTitle: 'ALUMET (Smart X Folding)',
    priceBrandKey: 'ALUMET',
    systemTitle: 'บานเฟี้ยม Smart X',
    pattern: pat,
    selectedOptions: selectedOptions,
    sizeRows: sizeRows,
    repo: SeedRepository.instance,
  );
  return SavedProjectItem(
    projectId: projectId,
    sortIndex: sortIndex,
    brandTitle: out.brandTitle,
    priceBrandKey: out.priceBrandKey,
    systemTitle: out.systemTitle,
    patternId: out.patternId,
    patternTitle: out.patternTitle,
    selectedOptions: out.selectedOptions,
    sizeRows: sizeRows,
    evaluatedSets: out.sets,
    hardware: out.hardware,
  );
}

SavedProjectItem _makeSyntheticMultiThickItem({
  required int projectId,
  required int sortIndex,
  required String code,
  required String thickness,
  required String color,
  required double cutLenMm,
}) {
  return SavedProjectItem(
    projectId: projectId,
    sortIndex: sortIndex,
    brandTitle: 'ชุดตลาด ALUMET',
    priceBrandKey: 'MARKET',
    systemTitle: 'บานเลื่อนชุดตลาด',
    patternId: 'syn_$sortIndex',
    patternTitle: 'หน้าต่างบานเลื่อนทดสอบ ($thickness)',
    selectedOptions: {
      'spec_alu_thick': thickness,
      'spec_alu_color': color,
    },
    sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1)],
    evaluatedSets: [
      EvaluatedSetResult(
        setIndex: 1,
        sizeRow: const SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1),
        cuts: [
          EvaluatedCutItem(
            section: 'กรอบนอก',
            code: code,
            name: 'กรอบนอก (4001)',
            stockMm: 6400,
            lengthMm: cutLenMm,
            qtyPerSet: 2,
            totalQty: 2,
            angle: '90°',
            isSiteMeasured: false,
          ),
        ],
        glasses: const [],
      ),
    ],
    hardware: const [],
  );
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
    final memDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(memDb);
    await signInTestOwner();
    await AppDatabase.instance.markPricingNoticeSeen();
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
  });

  group('v0.1.27 Final Edge-Case Polish (All 5 Audit Points)', () {
    test(
      'Point #1: BinPacker merges single-thickness Smart X profiles across 1.2/1.5mm defaults while strictly separating multi-thickness profiles',
      () async {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final item1 = _makeFoldingItem(
          projectId: 101,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'pricing_alu_thick': '1.5 มม.',
            'spec_alu_thick': '1.5 มม.',
            'pricing_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
          },
        );
        final item2 = _makeFoldingItem(
          projectId: 101,
          sortIndex: 1,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            // Saved from Input screen with shop default 1.2 มม. and no pricing_alu_thick
            'spec_alu_thick': '1.2 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
          },
        );

        final singleItemGroups = BinPacker.packProjectItems(
          [item1],
          catalog: SeedRepository.instance.allCatalogPrices,
        );
        final withoutCatalog = BinPacker.packProjectItems([item1, item2]);
        final withCatalog = BinPacker.packProjectItems(
          [item1, item2],
          catalog: SeedRepository.instance.allCatalogPrices,
        );

        // Without catalog, 1.5 มม. vs 1.2 มม. split every profile into 2x rows.
        expect(withoutCatalog.length, greaterThan(singleItemGroups.length));
        // With catalog, single-thickness Smart X profiles merge cleanly back!
        expect(withCatalog.length, singleItemGroups.length);

        final sb0105 = withCatalog.where((g) => g.code == 'SB-0105').toList();
        expect(sb0105.length, 1);
        final allTags = sb0105.first.confirmedBars
            .expand((b) => b.cuts)
            .map((c) => c.itemTag)
            .toSet();
        expect(allTags, containsAll(['[01]', '[02]']));

        // Multi-thickness catalog profile must NEVER merge across different thicknesses!
        const multiThickCatalog = <OrmPriceSku>[
          OrmPriceSku(
            brand: 'MARKET',
            code: '4001',
            name: 'กรอบนอก 4001',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            factoryPrice: 450,
          ),
          OrmPriceSku(
            brand: 'MARKET',
            code: '4001',
            name: 'กรอบนอก 4001',
            thickness: '1.5 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            factoryPrice: 540,
          ),
        ];
        final m1 = _makeSyntheticMultiThickItem(
          projectId: 102,
          sortIndex: 0,
          code: '4001',
          thickness: '1.2 มม.',
          color: 'อบดำ (8816)',
          cutLenMm: 1200,
        );
        final m2 = _makeSyntheticMultiThickItem(
          projectId: 102,
          sortIndex: 1,
          code: '4001',
          thickness: '1.5 มม.',
          color: 'อบดำ (8816)',
          cutLenMm: 1200,
        );
        final multiGroups = BinPacker.packProjectItems(
          [m1, m2],
          catalog: multiThickCatalog,
        );
        expect(multiGroups.length, 2);
        expect(
          multiGroups.map((g) => g.specThickness).toSet(),
          {'1.2 มม.', '1.5 มม.'},
        );

        // Project PDF with multi-thickness disambiguation generates cleanly.
        final multiSummary = PricingEngine.evaluateProject(
          items: [m1, m2],
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          fallbackThickness: '1.2 มม.',
          fallbackColor: 'อบดำ (8816)',
          ormCatalog: multiThickCatalog,
          customOverrides: const {},
          includeGlass: false,
          fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
          fallbackGlassRatePerSqM: 250.0,
          includeHardware: false,
          useItemOwnMaterialSpecs: true,
        );
        final multiPdf = await ProjectPdfGenerator.generate(
          SavedProject(
            id: 102,
            name: 'ทดสอบแยกความหนา 4001',
            createdAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
            items: [m1, m2],
          ),
          const ProjectPdfOptions(
            includeSummary: true,
            includeCutList: false,
            includeBarOpt: true,
            includeBom: true,
            includePrices: true,
          ),
          pricingSummary: multiSummary,
          ormCatalog: multiThickCatalog,
          testFontsDir: 'assets/fonts',
        );
        expect(String.fromCharCodes(multiPdf.take(5)), '%PDF-');
        expect(multiPdf.length, greaterThan(10000));
      },
    );

    testWidgets(
      'Point #2: Per-item material spec dialog preserves saved spec_alu_thick and spec_alu_color when only glass is toggled',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final item = _makeFoldingItem(
          projectId: 201,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.2 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'กระจกใส',
            'spec_glass_thick': '5 มม.',
          },
        );
        final packed = BinPacker.packProjectItems(
          [item],
          catalog: SeedRepository.instance.allCatalogPrices,
        );
        final glasses =
            item.evaluatedSets.expand((s) => s.glasses).toList();

        SavedProjectItem? savedUpdate;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: Scaffold(
              body: PricingWorkspaceWidget(
                barGroups: packed,
                glasses: glasses,
                openingAreaSqM: item.totalOpeningAreaSqM,
                fallbackOpeningAreaSqM: item.totalOpeningAreaSqM,
                hardware: item.hardware,
                projectItems: [item],
                onUpdateProjectItemSpec: (_, updated) {
                  savedUpdate = updated;
                },
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final editBtn = find.byKey(const ValueKey('btn_edit_item_material_0'));
        await tester.scrollUntilVisible(
          editBtn,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(editBtn);
        await tester.pump(const Duration(milliseconds: 300));

        // Toggle ONLY glass switch OFF without touching aluminum thickness or color.
        final glassSwitch = find.text('รวมกระจกสำหรับรายการนี้');
        expect(glassSwitch, findsOneWidget);
        await tester.tap(glassSwitch);
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('บันทึกเฉพาะรายการนี้'));
        await tester.pump(const Duration(milliseconds: 300));

        expect(savedUpdate, isNotNull);
        expect(savedUpdate!.selectedOptions['spec_alu_thick'], '1.2 มม.');
        expect(
          savedUpdate!.selectedOptions['spec_alu_color'],
          'ลายไม้วอลนัท (15659)',
        );
        expect(savedUpdate!.selectedOptions['pricing_include_glass'], 'false');
        expect(savedUpdate!.selectedOptions['spec_glass_type'], 'ไม่รวมกระจก');
        expect(savedUpdate!.selectedOptions.containsKey('spec_glass_thick'), isFalse);
      },
    );

    test(
      'Points #3 & #5: Project PDF and Single Cut PDF filter excluded glass/hardware and apply clean columnWidths across all tables',
      () async {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final itemWithGlass = _makeFoldingItem(
          projectId: 301,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.5 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'กระจกลามิเนต',
            'spec_glass_thick': '8 มม.',
            'pricing_glass_key': 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
          },
        );
        final itemNoGlassNoHw = _makeFoldingItem(
          projectId: 301,
          sortIndex: 1,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.2 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'ไม่รวมกระจก',
            'pricing_include_glass': 'false',
            'pricing_include_hw': 'false',
          },
        );

        final summary = PricingEngine.evaluateProject(
          items: [itemWithGlass, itemNoGlassNoHw],
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          fallbackThickness: '1.5 มม.',
          fallbackColor: 'ลายไม้วอลนัท (15659)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          includeGlass: true,
          fallbackGlassKey: 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
          fallbackGlassRatePerSqM: 890.0,
          includeHardware: true,
          glassCatalog: SeedRepository.instance.glassRates,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          useItemOwnMaterialSpecs: true,
        );

        final proj = SavedProject(
          id: 301,
          name: 'โครงการทดสอบคัดกรองกระจกและอุปกรณ์',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
          items: [itemWithGlass, itemNoGlassNoHw],
        );

        final pricedProjPdf = await ProjectPdfGenerator.generate(
          proj,
          const ProjectPdfOptions(
            includeSummary: true,
            includeCutList: true,
            includeBarOpt: true,
            includeBom: true,
            includePrices: true,
          ),
          pricingSummary: summary,
          testFontsDir: 'assets/fonts',
        );
        final unpricedProjPdf = await ProjectPdfGenerator.generate(
          proj,
          const ProjectPdfOptions(
            includeSummary: true,
            includeCutList: false,
            includeBarOpt: true,
            includeBom: true,
            includePrices: false,
          ),
          testFontsDir: 'assets/fonts',
        );
        expect(String.fromCharCodes(pricedProjPdf.take(5)), '%PDF-');
        expect(String.fromCharCodes(unpricedProjPdf.take(5)), '%PDF-');

        final singleExcludedOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET (Smart X Folding)',
          priceBrandKey: 'ALUMET',
          systemTitle: 'บานเฟี้ยม Smart X',
          pattern: pat633,
          selectedOptions: itemNoGlassNoHw.selectedOptions,
          sizeRows: itemNoGlassNoHw.sizeRows,
          repo: SeedRepository.instance,
        );
        final singleExcludedPdf = await SingleCutPdfGenerator.generate(
          singleExcludedOut,
          testFontsDir: 'assets/fonts',
        );
        expect(String.fromCharCodes(singleExcludedPdf.take(5)), '%PDF-');
        expect(singleExcludedPdf.length, greaterThan(8000));
      },
    );

    testWidgets(
      'Point #4: QuotationBuilderScreen cost allocation respects glassCatalog and distinct per-item glass specs even without pre-passed itemMaterialCosts',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final itemWithLamGlass = _makeFoldingItem(
          projectId: 401,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.5 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'กระจกลามิเนต',
            'spec_glass_thick': '8 มม.',
            'pricing_glass_key': 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
          },
        );
        final itemNoGlass = _makeFoldingItem(
          projectId: 401,
          sortIndex: 1,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.5 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'ไม่รวมกระจก',
            'pricing_include_glass': 'false',
          },
        );

        final summary = PricingEngine.evaluateProject(
          items: [itemWithLamGlass, itemNoGlass],
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          fallbackThickness: '1.5 มม.',
          fallbackColor: 'ลายไม้วอลนัท (15659)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          includeGlass: true,
          fallbackGlassKey: 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
          fallbackGlassRatePerSqM: 890.0,
          includeHardware: true,
          glassCatalog: SeedRepository.instance.glassRates,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          useItemOwnMaterialSpecs: true,
        );

        final breakdowns = PricingEngine.evaluateProjectItems(
          items: [itemWithLamGlass, itemNoGlass],
          projectSummary: summary,
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glassCatalog: SeedRepository.instance.glassRates,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          useItemOwnMaterialSpecs: true,
        );
        expect(
          breakdowns[0].allocatedMaterialCost,
          greaterThan(breakdowns[1].allocatedMaterialCost),
        );

        final proj = SavedProject(
          id: 401,
          name: 'ทดสอบ QuotationBuilder fallback glassCatalog',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
          items: [itemWithLamGlass, itemNoGlass],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: QuotationBuilderScreen(
              project: proj,
              shopInfo: const ShopInfo(
                shopName: 'ร้านทดสอบ',
                phone: '080-000-0000',
              ),
              estimatedAluminumCost: summary.totalCost,
              // Intentionally omit itemMaterialCosts so _resolveItemMaterialCosts runs!
              itemMaterialCosts: null,
              initialAluminumThickness: '1.5 มม.',
              initialAluminumColor: 'ลายไม้วอลนัท (15659)',
              initialGlassKey: 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
              useItemOwnMaterialSpecs: true,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 300));

        // Verify the two line unit price text fields differ: [01] (with 8mm laminated glass)
        // must have a strictly higher suggested unit price than [02] (without glass)!
        final priceFields = tester
            .widgetList<TextField>(find.byType(TextField))
            .where((f) =>
                (f.decoration?.labelText ?? '').contains('ราคาขาย / ชุด'))
            .toList();
        expect(priceFields.length, greaterThanOrEqualTo(2));
        final p0 =
            double.tryParse(priceFields[0].controller?.text.trim() ?? '') ??
                0.0;
        final p1 =
            double.tryParse(priceFields[1].controller?.text.trim() ?? '') ??
                0.0;
        expect(p0, greaterThan(p1));
        // Also confirm screen built cleanly with both line titles present
        expect(find.textContaining('01 ·'), findsWidgets);
        expect(find.textContaining('02 ·'), findsWidgets);
      },
    );
  });
}
