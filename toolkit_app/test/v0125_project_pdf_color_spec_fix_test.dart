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
      for (final sys in brand.systems) {
        for (final pat in sys.patterns) {
          if (pat.foldingFamily == 'alu_fold' &&
              pat.title.contains(titleContains)) {
            return pat;
          }
        }
      }
    }
  }
  throw StateError('Smart X Folding pattern not found: $titleContains');
}

SavedProjectItem _makeFoldingItem({
  required PatternCardDef pat,
  required List<SizeRowInput> sizeRows,
  required Map<String, String> selectedOptions,
  int projectId = 1,
  int sortIndex = 0,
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

  group('v0.1.25 Project PDF Color & Thickness Spec Fidelity Fix', () {
    test(
      'Uniform ลายไม้วอลนัท (15659) Smart X Folding project never falls back to อบดำ (8816) or 1.0 มม. in PricingSummary / ProjectPdfGenerator',
      () async {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final pat550 = _findSmartXFoldingPattern('5-5-0');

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
          pat: pat633,
          sizeRows: const [
            SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3),
            SizeRowInput(widthMm: 3210, heightMm: 2400, qty: 2),
            SizeRowInput(widthMm: 3210, heightMm: 1740, qty: 1),
          ],
          selectedOptions: walnutOpts,
        );
        final item2 = _makeFoldingItem(
          pat: pat550,
          sizeRows: const [
            SizeRowInput(widthMm: 1870, heightMm: 1410, qty: 1),
          ],
          selectedOptions: walnutOpts,
        );

        // Even if a stale fallbackColor = 'อบดำ (8816)' / '1.0 มม.' is passed,
        // evaluateProject must report the true evaluated color 'ลายไม้วอลนัท (15659)'.
        final summary = PricingEngine.evaluateProject(
          items: [item1, item2],
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          fallbackThickness: '1.0 มม.',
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

        expect(summary.selectedColor, 'ลายไม้วอลนัท (15659)');
        expect(summary.lines.length, 8); // Merged cleanly because same color/thick!

        final banner = PricingEngine.summarizeSpecBanner(summary);
        expect(banner.hasMultipleColors, isFalse);
        expect(banner.colorLabel, 'ลายไม้วอลนัท (15659)');
        expect(banner.thicknessLabel, 'ตามหน้าตัดจริง (1.0–3.0 มม.)');

        final project = SavedProject(
          id: 1,
          name: '6-3-3 (Interior – No Floor Groove) (6 ชุด)',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
          items: [item1, item2],
        );
        final pdfBytes = await ProjectPdfGenerator.generate(
          project,
          const ProjectPdfOptions(
            includeSummary: false,
            includeCutList: false,
            includeBarOpt: false,
            includeBom: true,
            includePrices: true,
          ),
          pricingSummary: summary,
          testFontsDir: 'assets/fonts',
        );
        expect(pdfBytes.length, greaterThan(10000));
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

        // Also check SingleCutPdfGenerator works cleanly with summarizeSpecBanner
        final singleOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET (Smart X Folding)',
          priceBrandKey: 'ALUMET',
          systemTitle: 'บานเฟี้ยม Smart X',
          pattern: pat633,
          selectedOptions: walnutOpts,
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3)],
          repo: SeedRepository.instance,
        );
        final singleSummary = PricingEngine.evaluate(
          barGroups: singleOut.barGroups,
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          selectedThickness: '1.5 มม.',
          selectedColor: 'ลายไม้วอลนัท (15659)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
        );
        final singleBanner = PricingEngine.summarizeSpecBanner(singleSummary);
        expect(singleBanner.colorLabel, 'ลายไม้วอลนัท (15659)');
        expect(singleBanner.thicknessLabel, 'ตามหน้าตัดจริง (1.0–3.0 มม.)');
        final singlePdf = await SingleCutPdfGenerator.generate(
          singleOut,
          pricingSummary: singleSummary,
          testFontsDir: 'assets/fonts',
        );
        expect(singlePdf.length, greaterThan(10000));
      },
    );

    test(
      'Mixed-color project ([01] ลายไม้วอลนัท + [02] fallback อบดำ) detects 2 colors honestly instead of hiding behind สี อบดำ (8816)',
      () async {
        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final pat550 = _findSmartXFoldingPattern('5-5-0');

        final item1 = _makeFoldingItem(
          pat: pat633,
          sizeRows: const [
            SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3),
            SizeRowInput(widthMm: 3210, heightMm: 2400, qty: 2),
            SizeRowInput(widthMm: 3210, heightMm: 1740, qty: 1),
          ],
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
        // Item [02] has NO saved color (legacy / fallback to อบดำ (8816))
        final item2 = _makeFoldingItem(
          pat: pat550,
          sizeRows: const [
            SizeRowInput(widthMm: 1870, heightMm: 1410, qty: 1),
          ],
          selectedOptions: const {'mosquito': 'none'},
        );

        final summary = PricingEngine.evaluateProject(
          items: [item1, item2],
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

        final banner = PricingEngine.summarizeSpecBanner(summary);
        expect(banner.hasMultipleColors, isTrue);
        expect(
          banner.distinctColors,
          containsAll(['ลายไม้วอลนัท (15659)', 'อบดำ (8816)']),
        );
        expect(
          banner.colorLabel,
          'แยกตามรายการ (ลายไม้วอลนัท (15659), อบดำ (8816))',
        );

        final project = SavedProject(
          id: 2,
          name: 'Mixed Color Folding Project',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
          items: [item1, item2],
        );
        final pdfBytes = await ProjectPdfGenerator.generate(
          project,
          const ProjectPdfOptions(
            includeSummary: true,
            includeCutList: false,
            includeBarOpt: true,
            includeBom: true,
            includePrices: true,
          ),
          pricingSummary: summary,
          testFontsDir: 'assets/fonts',
        );
        expect(pdfBytes.length, greaterThan(15000));
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
      },
    );

    test(
      'pickBestAvailableThickness prefers 1.5 มม. instead of downgrading to 1.0 มม. when 1.2 มม. is unavailable',
      () {
        expect(
          PricingEngine.pickBestAvailableThickness(
            const ['1.0 มม.', '1.5 มม.', '2.0 มม.', '3.0 มม.'],
            preferredThickness: '1.2 มม.',
          ),
          '1.5 มม.',
        );
        expect(
          PricingEngine.pickBestAvailableThickness(
            const ['1.0 มม.', '1.2 มม.', '1.5 มม.'],
            preferredThickness: '1.2 มม.',
          ),
          '1.2 มม.',
        );
        expect(
          PricingEngine.pickBestAvailableThickness(
            const ['1.0 มม.', '1.2 มม.'],
            preferredThickness: '1.5 มม.',
          ),
          '1.2 มม.',
        );
      },
    );

    testWidgets(
      'ProjectDetailScreen shows per-item spec badges and Tab 4 preserves 1.5 มม. + ลายไม้วอลนัท (15659) without dropping to 1.0 มม.',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final pat633 = _findSmartXFoldingPattern('6-3-3');
        final pat550 = _findSmartXFoldingPattern('5-5-0');
        final pid = await tester.runAsync(() async {
          final id = await AppDatabase.instance.createProject(
            name: 'ทดสอบแสดงสเปกสีโครงการ',
            note: '',
          );
          final item1 = _makeFoldingItem(
            projectId: id,
            sortIndex: 0,
            pat: pat633,
            sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3)],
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
          final item2 = _makeFoldingItem(
            projectId: id,
            sortIndex: 1,
            pat: pat550,
            sizeRows: const [SizeRowInput(widthMm: 1870, heightMm: 1410, qty: 1)],
            selectedOptions: const {'mosquito': 'none'},
          );
          await AppDatabase.instance.addProjectItem(item1);
          await AppDatabase.instance.addProjectItem(item2);
          return id;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ProjectDetailScreen(projectId: pid!),
          ),
        );
        for (int i = 0; i < 15; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
          if (find.textContaining('รายการบานในโครงการ').evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.textContaining(
            'สเปก: ลายไม้วอลนัท (15659) · 1.2 มม. · กระจกลามิเนต 8 มม.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('สเปก: ใช้สี/กระจกตั้งต้นของโครงการ'),
          findsOneWidget,
        );

        // Verify Tab 4 on Smart X Folding with spec_alu_thick='1.2 มม.' picks 1.5 มม. (NOT 1.0 มม.)
        final calcOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET (Smart X Folding)',
          priceBrandKey: 'ALUMET',
          systemTitle: 'บานเฟี้ยม Smart X',
          pattern: pat633,
          selectedOptions: const {
            'mosquito': 'none',
            'spec_alu_thick': '1.2 มม.',
            'spec_alu_color': 'ลายไม้วอลนัท (15659)',
            'spec_glass_type': 'กระจกลามิเนต',
            'spec_glass_thick': '8 มม.',
          },
          sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3)],
          repo: SeedRepository.instance,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ResultScreen(
              output: calcOut,
              sizeRows: const [SizeRowInput(widthMm: 2257, heightMm: 1410, qty: 3)],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('ทำราคา'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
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
