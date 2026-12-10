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
import 'package:toolkit_app/engine/material_mutation_helper.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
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
    await AppDatabase.instance.markPricingNoticeSeen();
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
  });

  group('v0.1.22 มุ้งจีบนิรภัย (฿3,000 / ตร.ม.) ทุกรูปแบบทุกโปรไฟล์', () {
    test('Every operable pattern across ALL categories & brands offers pleated_security (มุ้งจีบนิรภัย) and visible hardware catalog stays strictly 258', () {
      expect(SeedRepository.instance.visibleHardwareRates.length, 258);

      final rate = SeedRepository.instance.hardwareRates.firstWhere(
        (r) => r.code == 'MS-PLEATED-SEC',
      );
      expect(rate.name, 'ชุดมุ้งจีบนิรภัยสำเร็จรูป (รวมรางและมุ้ง)');
      expect(rate.unit, 'ตร.ม.');
      expect(rate.factoryPrice, 3000.0);
      expect(rate.isEstimated, isFalse);
      expect(rate.visibleInCatalog, isFalse);

      int operableCount = 0;
      int fixedCount = 0;

      void inspectPatterns(
        List<PatternCardDef> patterns, {
        required String catId,
        required String sysId,
      }) {
        for (final p in patterns) {
          if (!p.enabled) continue;
          final isFixed = CatalogDefinitions.isFixedOnlyPattern(
            p,
            categoryId: catId,
            systemId: sysId,
          );
          final groups = CatalogDefinitions.effectiveOptionGroupsFor(
            p,
            categoryId: catId,
            systemId: sysId,
          );
          final mosqGroups = groups.where((g) => g.id == 'mosquito').toList();

          if (isFixed) {
            fixedCount++;
            expect(mosqGroups, isEmpty,
                reason: 'Fixed/shower ${p.id} must NOT show mosquito');
          } else {
            operableCount++;
            expect(mosqGroups, hasLength(1),
                reason: 'Operable ${p.id} must have mosquito option group');
            final choiceMap = {
              for (final c in mosqGroups.first.choices)
                if (c.enabled) c.id: c.label,
            };
            expect(
              choiceMap['pleated_security'],
              'มุ้งจีบนิรภัย',
              reason: '${p.id} (${p.title}) missing pleated_security choice',
            );
            expect(
              choiceMap.containsKey('pleated'),
              isTrue,
              reason: '${p.id} missing pleated choice',
            );
            expect(
              choiceMap.containsKey('security'),
              isTrue,
              reason: '${p.id} missing security choice',
            );
          }
        }
      }

      for (final cat in CatalogDefinitions.mergedCategories()) {
        for (final sys in cat.directSystems) {
          inspectPatterns(sys.patterns, catId: cat.id, sysId: sys.id);
          for (final tab in sys.subTabs) {
            inspectPatterns(tab.patterns, catId: cat.id, sysId: sys.id);
          }
        }
        for (final brand in cat.brands) {
          if (!brand.enabled) continue;
          inspectPatterns(brand.directPatterns, catId: cat.id, sysId: brand.id);
          for (final sys in brand.systems) {
            inspectPatterns(sys.patterns, catId: cat.id, sysId: sys.id);
            for (final tab in sys.subTabs) {
              inspectPatterns(tab.patterns, catId: cat.id, sysId: sys.id);
            }
          }
        }
      }

      // Also verify a user-created Custom Profile Studio operable pattern
      final customPattern = PatternCardDef(
        id: 'cust_sys_v0122_demo',
        title: 'บานเลื่อน 2 บาน Custom v0.1.22',
        baseFormulaKey: 'cust_sys_v0122_demo',
      );
      final customGroups = CatalogDefinitions.effectiveOptionGroupsFor(
        customPattern,
        categoryId: 'cat2_euro',
        systemId: 'sys_custom',
      );
      expect(
        customGroups
            .firstWhere((g) => g.id == 'mosquito')
            .choices
            .any((c) => c.id == 'pleated_security' && c.label == 'มุ้งจีบนิรภัย'),
        isTrue,
      );

      expect(operableCount, greaterThan(400));
      expect(fixedCount, greaterThan(30));
    });

    test('E2E calculation, ฿3,000/sq.m. pricing, qty rescaling, formula override, Quotation PDF & Priced Cut PDF across multiple brands', () async {
      final testPatternIds = [
        'c2_alu_s2_card', // ALUMET Smart X sliding
        'c2_alu_win1_card', // ALUMET Smart X casement
        'c2_nex_s2_card', // ALUMET NEX sliding
        'c3_alu_s2_card', // ALUMET ICONIQ sliding
        'c3_fuji_s2_card', // FUJI sliding
        'fold_alu_4_2_2', // ALUMET Folding Cat 4
      ];

      for (final pid in testPatternIds) {
        final found = CatalogDefinitions.findPatternById(pid);
        expect(found, isNotNull, reason: 'Pattern $pid not found');
        final effGroups = CatalogDefinitions.effectiveOptionGroupsFor(
          found!.pattern,
          categoryId: found.category.id,
          systemId: found.system?.id,
        );
        final opts = <String, String>{
          for (final g in effGroups) g.id: g.defaultValue,
          'mosquito': 'pleated_security',
          'spec_alu_thick': '1.2 มม.',
          'spec_alu_color': 'อบดำ (8816)',
          'spec_glass_type': 'กระจกใส',
          'spec_glass_thick': '6 มม.',
        };
        final rows = const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)];
        final out = ParametricSystemResolver.calculate(
          brandTitle: found.brand?.title ?? 'ALUMET',
          priceBrandKey: found.brand?.priceBrandKey ?? 'ALUMET',
          systemTitle: found.system?.title ?? '',
          pattern: found.pattern,
          selectedOptions: opts,
          sizeRows: rows,
        );

        final secPleatedHw =
            out.hardware.where((h) => h.code == 'MS-PLEATED-SEC').toList();
        expect(secPleatedHw, hasLength(1), reason: '$pid should emit 1 MS-PLEATED-SEC');
        expect(secPleatedHw.first.name, 'ชุดมุ้งจีบนิรภัยสำเร็จรูป (รวมรางและมุ้ง)');
        expect(secPleatedHw.first.decimalQty, 4.0);
        expect(secPleatedHw.first.unitOrNote, 'ตร.ม.');

        final pricing = PricingEngine.evaluate(
          barGroups: out.barGroups,
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glasses: out.sets.expand((s) => s.glasses).toList(),
          includeGlass: true,
          glassRatePerSqM: 205.0,
          hardware: out.hardware,
          includeHardware: true,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: const {},
        );
        final hwLine = pricing.hardwareLines.firstWhere(
          (l) => l.item.code == 'MS-PLEATED-SEC',
        );
        expect(hwLine.unitPrice, 3000.0);
        expect(hwLine.lineCost, 12000.0); // 4.0 sq.m. * 3,000 Baht

        // Inline qty rescaling (1 -> 3 sets => 12.0 sq.m.)
        final item = SavedProjectItem(
          id: 1,
          projectId: 1,
          sortIndex: 0,
          refCode: '01',
          brandTitle: out.brandTitle,
          priceBrandKey: out.priceBrandKey,
          systemTitle: out.systemTitle,
          patternId: out.patternId,
          patternTitle: out.patternTitle,
          selectedOptions: opts,
          sizeRows: rows,
          evaluatedSets: out.sets,
          hardware: out.hardware,
        );
        final scaled =
            MaterialMutationHelper.updateProjectItemQuantities(item, [3]);
        final scaledHw =
            scaled.hardware.firstWhere((h) => h.code == 'MS-PLEATED-SEC');
        expect(scaledHw.decimalQty, closeTo(12.0, 0.01));

        // Quotation spec subtitle
        expect(
          QuotationSpecFormatter.detectMosquitoNote(item),
          'เสริมมุ้งจีบนิรภัย',
        );
        final subtitle = QuotationSpecFormatter.buildItemSpecSubtitle(
          item: item,
          globalAluThickness: 'ตามรายการ',
          globalAluColor: 'ตามรายการ',
          globalGlassType: 'ตามรายการ',
          globalGlassThickness: 'ตามรายการ',
        );
        expect(subtitle, contains('เสริมมุ้งจีบนิรภัย'));

        // Verify Single Cut Priced PDF & Quotation PDF on first pattern
        if (pid == 'c2_alu_s2_card') {
          final cutPdf = await SingleCutPdfGenerator.generate(
            out,
            pricingSummary: pricing,
            testFontsDir: 'assets/fonts',
          );
          expect(cutPdf.length, greaterThan(8000));
          expect(String.fromCharCodes(cutPdf.take(5)), '%PDF-');

          const shop = ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            proposerName: 'อัครพล',
            phone: '098-995-9178',
          );
          final qt = SavedQuotation(
            projectId: 1,
            qtNumber: 'QT-V0122-001',
            docTitle: 'ใบเสนอราคา',
            mode: 'ITEMIZED',
            issueDate: '30/11/2026',
            validUntil: '30/12/2026',
            customerName: 'คุณลูกค้า',
            projectName: 'ทดสอบมุ้งจีบนิรภัย',
            lines: [
              QuotationLineEntry(
                label: '01 · ${item.patternTitle}',
                subtitle: subtitle,
                sizeText: '2000 × 2000 มม.',
                qty: 1,
                unitPrice: 22000,
                confirmed: true,
                patternId: item.patternId,
                imageAssetPath: AluproImageRegistry.instance
                    .resolvePatternAsset(item.patternId),
              ),
            ],
            lumpSumPrice: 22000,
            subtotal: 22000,
            vatAmount: 0,
            netTotal: 22000,
            revisionTag: 'Rev 1',
            createdAt: DateTime(2026, 11, 30),
          );
          final qtPdf = await QuotationPdfGenerator.generate(
            quotation: qt,
            shopInfo: shop,
            testFontsDir: 'assets/fonts',
          );
          expect(qtPdf.length, greaterThan(8000));
          expect(String.fromCharCodes(qtPdf.take(5)), '%PDF-');
        }
      }

      // Formula override still supports pleated_security cleanly!
      final winEntry = CatalogDefinitions.findPatternById('c2_alu_win1_card')!;
      final baseTable = ParametricSystemResolver.resolveFormulaTable(
        pattern: winEntry.pattern,
        selectedOptions: const {'mosquito': 'none'},
        seed: SeedRepository.instance,
      );
      await AppDatabase.instance.saveFormulaOverride(
        PatternFormulaOverride(
          patternId: winEntry.pattern.id,
          formulaTable: baseTable,
          updatedAt: DateTime(2026, 11, 30),
        ),
      );
      await SeedRepository.instance.reloadFormulaOverrides();
      try {
        final ovOut = ParametricSystemResolver.calculate(
          brandTitle: winEntry.brand!.title,
          priceBrandKey: 'ALUMET',
          systemTitle: winEntry.system!.title,
          pattern: winEntry.pattern,
          selectedOptions: const {'mosquito': 'pleated_security'},
          sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 1500, qty: 2)],
        );
        final ovHw = ovOut.hardware.where((h) => h.code == 'MS-PLEATED-SEC');
        expect(ovHw, hasLength(1));
        expect(ovHw.first.decimalQty, 3.0); // 1.0 * 1.5 * 2 = 3.0 sq.m.
      } finally {
        await AppDatabase.instance.deleteFormulaOverride(winEntry.pattern.id);
        await SeedRepository.instance.reloadFormulaOverrides();
      }
    });

    testWidgets('SizeAndSpecInputScreen displays มุ้งจีบนิรภัย chip and calculates ฿3,000/sq.m. in Tab 4', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final entry = CatalogDefinitions.findPatternById('c2_alu_win1_card')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: SizeAndSpecInputScreen(
            brandTitle: entry.brand!.title,
            priceBrandKey: 'ALUMET',
            systemTitle: entry.system!.title,
            pattern: entry.pattern,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify 4-type header and มุ้งจีบนิรภัย chip exist
      expect(find.text('ประเภทมุ้งลวด (เลือกเสริมได้ 4 แบบ)'), findsOneWidget);
      final chip = find.text('มุ้งจีบนิรภัย');
      expect(chip, findsOneWidget);

      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();

      // Enter size 1000 x 1500 mm (1.50 sq.m. -> ฿4,500.00 for มุ้งจีบนิรภัย)
      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), '1000');
      await tester.enterText(textFields.at(1), '1500');
      await tester.pumpAndSettle();

      // Calculate -> navigate to ResultScreen
      final calcBtn = find.text('คำนวณระยะตัดและถอดของ');
      await tester.ensureVisible(calcBtn);
      await tester.tap(calcBtn);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();

      // Switch to Tab 4 (ทำราคา)
      await tester.tap(find.text('ทำราคา'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();

      final tab4Scroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      final secPleatedText = find.textContaining('ชุดมุ้งจีบนิรภัยสำเร็จรูป');
      await tester.scrollUntilVisible(secPleatedText, 250, scrollable: tab4Scroll);
      await tester.pumpAndSettle();

      expect(find.text('MS-PLEATED-SEC'), findsWidgets);
      expect(secPleatedText, findsWidgets);
      expect(find.textContaining('3000.00/ตร.ม.'), findsWidgets);
      expect(find.textContaining('4,500.00'), findsWidgets);
    });
  });
}
