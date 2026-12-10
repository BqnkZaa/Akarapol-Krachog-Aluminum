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
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'test_auth_helper.dart';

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
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
  });

  group('v0.1.18 Official 10/11/2569 ALUMET Prices & Quotations 26110651 / 26110240', () {
    test('Smart X, ICONIQ & SS-X220..SS-X223 match exact official 10/11/2569 & 28/11/2026 prices', () {
      double priceOf(String code, String color) {
        final hit = SeedRepository.instance.allCatalogPrices.firstWhere(
          (p) =>
              p.brand.toUpperCase() == 'ALUMET' &&
              p.code.toUpperCase() == code.toUpperCase() &&
              p.color == color,
        );
        return hit.factoryPrice;
      }

      // Official 10/11/2569 Smart X & ICONIQ
      expect(priceOf('SS-X109', 'อบขาว (8911)'), 2850);
      expect(priceOf('SS-X109', 'เทาซาฮาร่า (8820)'), 2930);
      expect(priceOf('SS-X109', 'ทรายซาฮาร่า (8515)'), 3085);
      expect(priceOf('SS-X109', 'ลายไม้สักน้ำตาล (15656)'), 3835);
      expect(priceOf('SS-X110', 'อบขาว (8911)'), 2280);
      expect(priceOf('SS-X219', 'อบขาว (8911)'), 1865);
      expect(priceOf('iS-0101', 'อบขาว (8911)'), 3965);
      expect(priceOf('iS-0201', 'อบขาว (8911)'), 2700);

      // Official Quotations 26110651 (28/11/2026) & 26110240 (12/11/2026)
      expect(priceOf('SS-X220', 'อบขาว (8911)'), 1720);
      expect(priceOf('SS-X220', 'อบดำ (8816)'), 1720);
      expect(priceOf('SS-X220', 'เทาซาฮาร่า (8820)'), 1770);
      expect(priceOf('SS-X220', 'ทรายซาฮาร่า (8515)'), 1865);
      expect(priceOf('SS-X220', 'ลายไม้สักน้ำตาล (15656)'), 2430);

      expect(priceOf('SS-X221', 'อบขาว (8911)'), 260);
      expect(priceOf('SS-X221', 'เทาซาฮาร่า (8820)'), 270);
      expect(priceOf('SS-X221', 'ทรายซาฮาร่า (8515)'), 285);
      expect(priceOf('SS-X221', 'ลายไม้สักน้ำตาล (15656)'), 355);

      expect(priceOf('SS-X222', 'อบขาว (8911)'), 215);
      expect(priceOf('SS-X222', 'เทาซาฮาร่า (8820)'), 220);
      expect(priceOf('SS-X222', 'ทรายซาฮาร่า (8515)'), 230);

      expect(priceOf('SS-X223', 'อบขาว (8911)'), 275);
      expect(priceOf('SS-X223', 'เทาซาฮาร่า (8820)'), 280);
      expect(priceOf('SS-X223', 'ทรายซาฮาร่า (8515)'), 295);
    });
  });

  group('v0.1.18 Official ALUMET Part Name Alignment Across All 225 ALUMET Patterns', () {
    test('Every ALUMET pattern cut row uses the exact official ALUMET catalog name for its code', () {
      final officialByCode = <String, String>{};
      for (final p in SeedRepository.instance.allCatalogPrices) {
        if (p.brand.toUpperCase() == 'ALUMET') {
          officialByCode.putIfAbsent(p.code.trim().toUpperCase(), () => p.name.trim());
        }
      }

      int checkedPatterns = 0;
      int checkedCuts = 0;

      void check(String bk, String bt, PatternCardDef p) {
        if (!p.enabled) return;
        if (bk.toUpperCase() != 'ALUMET' && !bt.toUpperCase().contains('ALUMET')) {
          return;
        }
        checkedPatterns++;
        final opts = {for (final g in p.optionGroups) g.id: g.defaultValue};
        final tbl = ParametricSystemResolver.resolveFormulaTable(
          pattern: p,
          selectedOptions: opts,
          seed: SeedRepository.instance,
        );
        for (final c in tbl.cuts) {
          final cu = c.code.trim().toUpperCase();
          final expected = officialByCode[cu];
          if (expected != null) {
            checkedCuts++;
            final matchesOfficial =
                c.name == expected || c.name.startsWith('$expected (');
            expect(
              matchesOfficial,
              isTrue,
              reason:
                  '${p.id} cut ${c.code} name "${c.name}" must match ALUMET catalog "$expected"',
            );
          }
        }
      }

      for (final cat in CatalogDefinitions.categories) {
        if (!cat.enabled) continue;
        for (final b in cat.brands) {
          if (!b.enabled) continue;
          for (final p in b.directPatterns) {
            check(b.priceBrandKey, b.title, p);
          }
          for (final sys in b.systems) {
            if (!sys.enabled) continue;
            for (final p in sys.patterns) {
              check(b.priceBrandKey, b.title, p);
            }
            for (final st in sys.subTabs) {
              for (final p in st.patterns) {
                check(b.priceBrandKey, b.title, p);
              }
            }
          }
        }
      }

      expect(checkedPatterns, greaterThanOrEqualTo(220));
      expect(checkedCuts, greaterThan(1500));

      // Verify exact Smart X 4-panel (shown in customer video) SS-X217 / SS-0138 / SS-0139
      final s4 = CatalogDefinitions.findPatternById('c2_alu_s4_card')!.pattern;
      final tblS4 = ParametricSystemResolver.resolveFormulaTable(
        pattern: s4,
        selectedOptions: {for (final g in s4.optionGroups) g.id: g.defaultValue},
        seed: SeedRepository.instance,
      );
      final x217 = tblS4.cuts.firstWhere((c) => c.code == 'SS-X217');
      expect(x217.name, contains('ขวางบน-ล่าง'));
      expect(x217.name, isNot('กรอบบานแนวขวางบน'));
    });
  });

  group('v0.1.18 BOM PDFs with Real-Time System Prices', () {
    test('SingleCutPdfGenerator and ProjectPdfGenerator embed system pricing tables cleanly', () async {
      final s2 = CatalogDefinitions.findPatternById('c2_alu_s2_card')!.pattern;
      final out = ParametricSystemResolver.calculate(
        brandTitle: 'ALUMET (Smart X)',
        priceBrandKey: 'ALUMET',
        systemTitle: 'บานเลื่อน Smart X',
        pattern: s2,
        selectedOptions: {for (final g in s2.optionGroups) g.id: g.defaultValue},
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2100, qty: 1)],
      );

      final summary = PricingEngine.evaluate(
        barGroups: out.barGroups,
        mode: PricingMode.fullBars,
        wastePercent: 0.0,
        selectedThickness: '1.2 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glasses: out.sets.expand((s) => s.glasses).toList(),
        hardware: out.hardware,
        includeGlass: true,
        selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
        glassRatePerSqM: 650,
        includeHardware: true,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
      );
      expect(summary.totalCost, greaterThan(5000));

      final pdfNoPrice = await SingleCutPdfGenerator.generate(
        out,
        testFontsDir: 'assets/fonts',
      );
      final pdfWithPrice = await SingleCutPdfGenerator.generate(
        out,
        pricingSummary: summary,
        testFontsDir: 'assets/fonts',
      );
      expect(pdfWithPrice.length, greaterThan(pdfNoPrice.length));
      expect(String.fromCharCodes(pdfWithPrice.take(5)), '%PDF-');

      // Project PDF with prices
      final proj = SavedProject(
        id: 1,
        name: 'ทดสอบใบถอดของพร้อมราคา v0.1.18',
        note: '',
        createdAt: DateTime(2026, 11, 29),
        updatedAt: DateTime(2026, 11, 29),
        items: [
          SavedProjectItem(
            projectId: 1,
            sortIndex: 0,
            brandTitle: out.brandTitle,
            priceBrandKey: out.priceBrandKey,
            systemTitle: out.systemTitle,
            patternId: out.patternId,
            patternTitle: out.patternTitle,
            selectedOptions: out.selectedOptions,
            sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2100, qty: 1)],
            evaluatedSets: out.sets,
            hardware: out.hardware,
          ),
        ],
      );
      final projGroups = BinPacker.packProjectItems(proj.items);
      final projSummary = PricingEngine.evaluate(
        barGroups: projGroups,
        mode: PricingMode.fullBars,
        wastePercent: 0.0,
        selectedThickness: '1.2 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glasses: proj.items.expand((i) => i.evaluatedSets.expand((s) => s.glasses)).toList(),
        hardware: out.hardware,
        includeGlass: true,
        selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
        glassRatePerSqM: 650,
        includeHardware: true,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
      );
      final projPdfPriced = await ProjectPdfGenerator.generate(
        proj,
        const ProjectPdfOptions(includePrices: true),
        pricingSummary: projSummary,
        testFontsDir: 'assets/fonts',
      );
      expect(projPdfPriced.length, greaterThan(8000));
      expect(String.fromCharCodes(projPdfPriced.take(5)), '%PDF-');
    });
  });

  group('v0.1.18 1-Tap Bulk Copy Hardware & Cuts in CustomSystemEditorScreen', () {
    testWidgets('Copies entire ALUMET hardware set in 1 tap from another pattern into new custom system', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: const CustomSystemEditorScreen(defaultCategoryId: 'cat2_pattana'),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();

      final listScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;

      final copyHwBtn = find.byKey(const ValueKey('btn_custom_copy_hw_from_pattern'));
      await tester.scrollUntilVisible(copyHwBtn, 300, scrollable: listScroll);
      await tester.pumpAndSettle();
      await tester.tap(copyHwBtn);
      await tester.pumpAndSettle();

      // Search for ALUMET ICONIQ 2-panel sliding (supports Thai 'ไอคอนิค' alias) and tap it
      final searchBox = find.byKey(const ValueKey('bulk_copy_pattern_search'));
      await tester.enterText(searchBox, 'ไอคอนิค บานเลื่อน 2');
      await tester.pumpAndSettle();

      final pickRows = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('bulk_copy_pick_'),
      );
      expect(pickRows, findsWidgets);
      await tester.tap(pickRows.first);
      await tester.pumpAndSettle();

      // Confirm dialog closed, snackbar shown, and hardware count jumped beyond default 2 items
      expect(find.byKey(const ValueKey('bulk_copy_pattern_search')), findsNothing);
      expect(find.textContaining('คัดลอกอุปกรณ์'), findsWidgets);
      expect(find.textContaining('4. รายการอุปกรณ์ประกอบ (2 รายการ)'), findsNothing);

      // Save the copied custom system and confirm ZERO duplicate hardware overrides polluted SQLite
      final matOverridesBefore = await tester.runAsync(
        () => AppDatabase.instance.getAllCustomMaterialRates(),
      );
      final saveBtn = find.text('บันทึก').first;
      await tester.tap(saveBtn);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pumpAndSettle();
      final matOverridesAfter = await tester.runAsync(
        () => AppDatabase.instance.getAllCustomMaterialRates(),
      );
      expect(
        matOverridesAfter!.values.where((r) => r.category == 'HARDWARE').length,
        matOverridesBefore!.values.where((r) => r.category == 'HARDWARE').length,
        reason: 'Copied unchanged catalog hardware must not create duplicate overrides',
      );
    });
  });

  group('v0.1.19 Audit Regression: Multi-Color Project PDF, Per-Item Glass, actualLength & SS-X107 Name', () {
    test('Multi-color ALUMET project keeps distinct bar prices & per-item glass rates in ProjectPdfGenerator', () async {
      final s2Entry = CatalogDefinitions.findPatternById('c2_alu_s2_card')!;
      final optsBlack = <String, String>{
        for (final g in s2Entry.pattern.optionGroups) g.id: g.defaultValue,
        'pricing_alu_color': 'อบดำ (8816)',
        'pricing_alu_thick': '1.2 มม.',
        'pricing_glass_key': 'GLASS|กระจกใส 6 มม.',
      };
      final optsWood = <String, String>{
        for (final g in s2Entry.pattern.optionGroups) g.id: g.defaultValue,
        'pricing_alu_color': 'ลายไม้สักน้ำตาล (15656)',
        'pricing_alu_thick': '1.2 มม.',
        'pricing_glass_key': 'GLASS|กระจกเทมเปอร์ 10 มม.',
      };

      final outBlack = ParametricSystemResolver.calculate(
        brandTitle: 'ALUMET (Smart X)',
        priceBrandKey: 'ALUMET',
        systemTitle: 'Smart X',
        pattern: s2Entry.pattern,
        selectedOptions: optsBlack,
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 1)],
      );
      final outWood = ParametricSystemResolver.calculate(
        brandTitle: 'ALUMET (Smart X)',
        priceBrandKey: 'ALUMET',
        systemTitle: 'Smart X',
        pattern: s2Entry.pattern,
        selectedOptions: optsWood,
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 1)],
      );

      // Verify SS-X107 / SS-0120 official Smart X name
      final x107 = outBlack.sets.first.cuts
          .firstWhere((c) => c.code == 'SS-X107 / SS-0120');
      expect(x107.name, contains('เสริมปีกเฟรมข้างกล่องเรียบ'));

      final proj = SavedProject(
        id: 202,
        name: 'บ้านทดสอบหลายสี v0.1.19',
        note: '',
        createdAt: DateTime(2026, 11, 29),
        updatedAt: DateTime(2026, 11, 29),
        items: [
          SavedProjectItem(
            id: 1,
            projectId: 202,
            sortIndex: 0,
            refCode: 'D1',
            installLocation: 'หน้าบ้าน (อบดำ)',
            brandTitle: outBlack.brandTitle,
            priceBrandKey: outBlack.priceBrandKey,
            systemTitle: outBlack.systemTitle,
            patternId: outBlack.patternId,
            patternTitle: outBlack.patternTitle,
            selectedOptions: optsBlack,
            sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 1)],
            evaluatedSets: outBlack.sets,
            hardware: outBlack.hardware,
          ),
          SavedProjectItem(
            id: 2,
            projectId: 202,
            sortIndex: 1,
            refCode: 'D2',
            installLocation: 'ห้องรับแขก (ลายไม้)',
            brandTitle: outWood.brandTitle,
            priceBrandKey: outWood.priceBrandKey,
            systemTitle: outWood.systemTitle,
            patternId: outWood.patternId,
            patternTitle: outWood.patternTitle,
            selectedOptions: optsWood,
            sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 1)],
            evaluatedSets: outWood.sets,
            hardware: outWood.hardware,
          ),
        ],
      );

      final projSummary = PricingEngine.evaluateProject(
        items: proj.items,
        mode: PricingMode.fullBars,
        wastePercent: 0.0,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        includeGlass: true,
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        fallbackGlassRatePerSqM: 205.0,
        includeHardware: true,
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        useItemOwnMaterialSpecs: true,
        brandProfileDiscounts: const {},
      );

      // SS-X109 must have TWO distinct price lines: 2850 (อบดำ) and 3835 (ลายไม้)!
      final x109Lines = projSummary.lines
          .where((l) => l.group.code == 'SS-X109')
          .toList();
      expect(x109Lines.length, 2);
      final x109Prices = x109Lines.map((l) => l.unitPricePerBar).toSet();
      expect(x109Prices, containsAll([2850.0, 3835.0]));

      // Both fullBars & actualLength priced PDFs must generate cleanly
      final projPdf = await ProjectPdfGenerator.generate(
        proj,
        const ProjectPdfOptions(includePrices: true),
        pricingSummary: projSummary,
        testFontsDir: 'assets/fonts',
      );
      expect(projPdf.length, greaterThan(10000));
      expect(String.fromCharCodes(projPdf.take(5)), '%PDF-');

      final actualSummary = PricingEngine.evaluate(
        barGroups: outBlack.barGroups,
        mode: PricingMode.actualLength,
        wastePercent: 20.0,
        selectedThickness: '1.2 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glasses: outBlack.sets.expand((s) => s.glasses).toList(),
        fallbackOpeningAreaSqM: ((2000 * 2050) / 1000000.0) * 0.88,
        openingAreaSqM: (2000 * 2050) / 1000000.0,
        includeGlass: true,
        selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
        glassRatePerSqM: 205.0,
        hardware: outBlack.hardware,
        includeHardware: true,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
      );
      final actualPdf = await SingleCutPdfGenerator.generate(
        outBlack,
        pricingSummary: actualSummary,
        testFontsDir: 'assets/fonts',
      );
      expect(actualPdf.length, greaterThan(8000));
      expect(String.fromCharCodes(actualPdf.take(5)), '%PDF-');
    });
  });

  group('v0.1.20 Official ALUMET Hardware Names Across ALL 225 Patterns (513 Variations) & NEX 21/11/2569', () {
    test('Every ALUMET hardware row across all 225 patterns & option variations matches official ALUMET HW Catalog name', () {
      final officialHwNames = <String, String>{};
      for (final h in SeedRepository.instance.hardwareRates) {
        if (h.brand.toUpperCase() == 'ALUMET') {
          officialHwNames.putIfAbsent(h.code.trim().toUpperCase(), () => h.name.trim());
        }
      }
      expect(officialHwNames.length, 133);

      int totalVariations = 0;
      int totalHwChecked = 0;
      final unmatchedNonMosq = <String>{};

      void verifyPattern(String brandKey, String brandTitle, PatternCardDef p) {
        if (!p.enabled) return;
        if (brandKey.toUpperCase() != 'ALUMET' &&
            !brandTitle.toUpperCase().contains('ALUMET')) {
          return;
        }
        final defaultOpts = <String, String>{
          for (final g in p.optionGroups) g.id: g.defaultValue,
        };
        final optionSets = <Map<String, String>>[defaultOpts];
        for (final g in p.optionGroups) {
          for (final ch in g.choices) {
            if (ch.id != g.defaultValue) {
              optionSets.add({...defaultOpts, g.id: ch.id});
            }
          }
        }
        for (final opts in optionSets) {
          totalVariations++;
          final tbl = ParametricSystemResolver.resolveFormulaTable(
            pattern: p,
            selectedOptions: opts,
            seed: SeedRepository.instance,
          );
          for (final h in tbl.hardware) {
            final cu = h.code.trim().toUpperCase();
            if (cu.isEmpty) continue;
            final exp = officialHwNames[cu];
            if (exp != null) {
              totalHwChecked++;
              expect(
                h.name,
                exp,
                reason: '${p.id} ($opts) HW ${h.code} name "${h.name}" must match official "$exp"',
              );
            } else if (!cu.startsWith('MS-') &&
                cu != 'GEN-SIL-01' &&
                !cu.contains('/')) {
              unmatchedNonMosq.add('${p.id}:${h.code}:${h.name}');
            }
          }
        }
      }

      for (final cat in CatalogDefinitions.categories) {
        if (!cat.enabled) continue;
        for (final b in cat.brands) {
          if (!b.enabled) continue;
          for (final p in b.directPatterns) {
            verifyPattern(b.priceBrandKey, b.title, p);
          }
          for (final sys in b.systems) {
            if (!sys.enabled) continue;
            for (final p in sys.patterns) {
              verifyPattern(b.priceBrandKey, b.title, p);
            }
            for (final st in sys.subTabs) {
              for (final p in st.patterns) {
                verifyPattern(b.priceBrandKey, b.title, p);
              }
            }
          }
        }
      }

      expect(totalVariations, greaterThanOrEqualTo(500));
      expect(totalHwChecked, greaterThan(2000));
      expect(
        unmatchedNonMosq,
        isEmpty,
        reason: 'Unexpected non-catalog ALUMET HW codes: $unmatchedNonMosq',
      );

      // Spot-check Smart X 2-panel & 4-panel hardware names specifically
      final s2 = CatalogDefinitions.findPatternById('c2_alu_s2_card')!.pattern;
      final tblS2 = ParametricSystemResolver.resolveFormulaTable(
        pattern: s2,
        selectedOptions: {for (final g in s2.optionGroups) g.id: g.defaultValue},
        seed: SeedRepository.instance,
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'AKL-MTSL030').name,
        'ล้อ 1624 (80 กก./คู่)',
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'AKL-MTSL026').name,
        'มือจับฝังล็อก+ดัมมี่',
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'ACF-MTSL041').name,
        'ตัว T มัลติพ้อยท์ล็อก (ยาว 23 มม.) สีดำ',
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'AAL-MTSL024').name,
        'ตะขอล็อก',
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'AHD-ICSL050').name,
        'รับล็อกบานเลื่อน (HD-1127)',
      );
      expect(
        tblS2.hardware.firstWhere((h) => h.code == 'AAL-MTSL002').name,
        'ยางกันชน',
      );
    });
  });
}
