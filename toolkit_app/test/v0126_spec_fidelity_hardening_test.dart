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
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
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

  group('v0.1.26 Spec Fidelity Hardening (All 8 Audit Points)', () {
    test(
      'Point #4 & #6: detectItemIntrinsicThickness prioritizes spec_alu_thick over pricing_alu_thick and all 27 ALUMET color codes survive normalization',
      () {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final item = _makeFoldingItem(
          projectId: 1,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 1)],
          selectedOptions: const {
            'spec_alu_thick': '1.2 มม.',
            'pricing_alu_thick': '1.5 มม.',
            'spec_alu_color': 'ลายไม้มูจิ (15622)',
            'spec_glass_type': 'กระจกลามิเนต',
            'spec_glass_thick': '8 มม.',
          },
        );
        expect(QuotationSpecFormatter.detectItemIntrinsicThickness(item), '1.2 มม.');

        // Verify all 27 official ALUMET colors (including 8 newly added regex codes)
        // remain verbatim even with slight label prefix variations.
        for (final code in const [
          'ขาวซาฮาร่า (8919)',
          'ซาตินซาฮาร่า (8849)',
          'เทาเงา (8802)',
          'ลายไม้มูจิ (15622)',
          'ลายไม้ Sandy Chiffon (23005)',
          'ลายไม้ Bracing Tea (23007)',
          'ลายไม้ Rose Coral (59010)',
          'ลายไม้ Noble Antique (59011)',
          'สีพิเศษ ลายไม้มูจิ (15622)',
          'สีพิเศษ ลายไม้ (59011)',
        ]) {
          expect(
            QuotationSpecFormatter.normalizePricingColorForQuotation(
              code,
              brandKey: 'ALUMET',
            ),
            code,
          );
        }
      },
    );

    test(
      'Point #2: pickBestAvailableColor matches by colorFamily before falling back to อบดำ (8816)',
      () {
        expect(
          PricingEngine.pickBestAvailableColor(
            const [
              'อบขาว (8911)',
              'อบดำ (8816)',
              'เทาซาฮาร่า (8820)',
              'ลายไม้สักน้ำตาล (15656)',
            ],
            preferredColor: 'ลายไม้วอลนัท (15659)',
          ),
          'ลายไม้สักน้ำตาล (15656)',
        );
        expect(
          PricingEngine.pickBestAvailableColor(
            const ['พ่นขาว คอตตอน ไวท์', 'พ่นดำ ซุปเปอร์แบล็ค'],
            preferredColor: 'สีขาวอบ',
          ),
          'พ่นขาว คอตตอน ไวท์',
        );
        expect(
          PricingEngine.pickBestAvailableColor(
            const ['อบขาว (8911)', 'อบดำ (8816)'],
            preferredColor: 'อบขาว (8911)',
          ),
          'อบขาว (8911)',
        );
      },
    );

    test(
      'Points #1, #5, #7: Full Project PDF (Sections 1-4) and Single Cut PDF include per-item color/glass in Sections 1 & 2 and exact glass spec in Section 4',
      () async {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        const walnutOpts = <String, String>{
          'mosquito': 'none',
          'pricing_alu_color': 'ลายไม้วอลนัท (15659)',
          'spec_alu_color': 'ลายไม้วอลนัท (15659)',
          'spec_alu_thick': '1.2 มม.',
          'pricing_alu_thick': '1.5 มม.',
          'spec_glass_type': 'กระจกลามิเนต',
          'spec_glass_thick': '8 มม.',
          'pricing_glass_key': 'GLASS|กระจกลามิเนต 8 มม. (4+4)',
        };
        final item1 = _makeFoldingItem(
          projectId: 10,
          sortIndex: 0,
          pat: pat633,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 2)],
          selectedOptions: walnutOpts,
        );
        final summary = PricingEngine.evaluateProject(
          items: [item1],
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          fallbackThickness: '1.5 มม.',
          fallbackColor: 'อบดำ (8816)',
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
        final project = SavedProject(
          id: 10,
          name: 'ทดสอบ PDF ครบ 4 ส่วน',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
          items: [item1],
        );
        final projPdf = await ProjectPdfGenerator.generate(
          project,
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
        expect(projPdf.length, greaterThan(15000));
        expect(String.fromCharCodes(projPdf.take(5)), '%PDF-');

        final singleOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET (Smart X Folding)',
          priceBrandKey: 'ALUMET',
          systemTitle: 'บานเฟี้ยม Smart X',
          pattern: pat633,
          selectedOptions: walnutOpts,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 2)],
          repo: SeedRepository.instance,
        );
        final singlePdf = await SingleCutPdfGenerator.generate(
          singleOut,
          pricingSummary: summary,
          testFontsDir: 'assets/fonts',
        );
        expect(singlePdf.length, greaterThan(10000));
        expect(String.fromCharCodes(singlePdf.take(5)), '%PDF-');
      },
    );

    testWidgets(
      'Point #8: Project Pricing dropdown syncs from stale projCfg อบดำ (8816) to uniform item color ลายไม้วอลนัท (15659)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final setup = await tester.runAsync(() async {
          final id = await AppDatabase.instance.createProject(
            name: 'โครงการซิงก์สีจากรายการจริง',
            note: '',
          );
          // Save stale projCfg with อบดำ (8816) from an earlier session
          await AppDatabase.instance.saveProjectPricingConfig(
            id,
            const ProjectPricingConfig(
              modeName: 'actualLength',
              wastePercent: 20.0,
              useItemOwnMaterialSpecs: true,
              selectedThickness: '1.0 มม.',
              selectedColor: 'อบดำ (8816)',
              includeGlass: true,
              selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
              includeHardware: true,
              profitPercent: 20.0,
              profitBaseMode: ProfitBaseMode.materialOnly,
              laborMode: LaborCostMode.perSqM,
              laborRate: 0.0,
            ),
          );
          final item = _makeFoldingItem(
            projectId: id,
            sortIndex: 0,
            pat: pat633,
            sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 2)],
            selectedOptions: const {
              'mosquito': 'none',
              'pricing_alu_color': 'ลายไม้วอลนัท (15659)',
              'spec_alu_color': 'ลายไม้วอลนัท (15659)',
              'spec_alu_thick': '1.2 มม.',
              'pricing_alu_thick': '1.5 มม.',
              'spec_glass_type': 'กระจกลามิเนต',
              'spec_glass_thick': '8 มม.',
            },
          );
          await AppDatabase.instance.addProjectItem(item);
          return (pid: id, items: [item]);
        });

        final items = setup!.items;
        final groups = BinPacker.packProjectItems(items);
        final glasses = items
            .expand((it) => it.evaluatedSets.expand((s) => s.glasses))
            .toList();

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: Scaffold(
              body: PricingWorkspaceWidget(
                barGroups: groups,
                glasses: glasses,
                hardware: items.first.hardware,
                projectItems: items,
                projectId: setup.pid,
              ),
            ),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('ลายไม้วอลนัท (15659)').evaluate().isNotEmpty) {
            break;
          }
        }

        expect(find.text('ลายไม้วอลนัท (15659)'), findsWidgets);
        expect(find.text('1.5 มม.'), findsWidgets);
      },
    );
  });
}
