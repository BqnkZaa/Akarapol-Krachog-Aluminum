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
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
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

  group('v0.1.21 Expanded Glass Catalog & Laminated Thickness Matching', () {
    test('All 8 glass types x standard & laminated thicknesses resolve exact price SKUs (no 6+6 fallback)', () {
      final rates = SeedRepository.instance.glassRates;
      expect(rates.length, greaterThanOrEqualTo(39));

      // Verify all 7 non-laminated glass types across 5, 6, 8, 10, 12 mm
      const standardTypes = [
        'กระจกใส',
        'กระจกเขียวตัดแสง',
        'กระจกชาดำ',
        'กระจกฝ้า',
        'กระจกเงา',
        'กระจกเทมเปอร์ใส',
        'กระจกเทมเปอร์เขียวตัดแสง',
      ];
      const standardThicks = ['5 มม.', '6 มม.', '8 มม.', '10 มม.', '12 มม.'];
      for (final gType in standardTypes) {
        for (final gThick in standardThicks) {
          final hit = PricingEngine.matchGlassRateFromSpec(
            glassType: gType,
            glassThick: gThick,
            mergedGlassRates: rates,
          );
          expect(hit, isNotNull, reason: 'Missing glass SKU for $gType $gThick');
          expect(hit!.rateKey, 'GLASS|$gType $gThick');
          expect(hit.effectivePrice, greaterThan(0));
        }
      }

      // Verify laminated glass exact & alias pairs
      final lamExpectations = <String, (String, double)>{
        '6 มม.': ('GLASS|กระจกลามิเนต 6 มม.', 750.0),
        '3+3 มม.': ('GLASS|กระจกลามิเนต 6 มม.', 750.0),
        '8 มม.': ('GLASS|กระจกลามิเนต 8 มม.', 890.0),
        '4+4 มม.': ('GLASS|กระจกลามิเนต 8 มม.', 890.0),
        '10 มม.': ('GLASS|กระจกลามิเนต 10 มม.', 1020.0),
        '5+5 มม.': ('GLASS|กระจกลามิเนต 10 มม.', 1020.0),
        '12 มม.': ('GLASS|กระจกลามิเนต 6+6 มม.', 1150.0),
        '6+6 มม.': ('GLASS|กระจกลามิเนต 6+6 มม.', 1150.0),
      };
      for (final entry in lamExpectations.entries) {
        final hit = PricingEngine.matchGlassRateFromSpec(
          glassType: 'กระจกลามิเนต',
          glassThick: entry.key,
          mergedGlassRates: rates,
        );
        expect(hit, isNotNull, reason: 'Missing laminated glass for ${entry.key}');
        expect(hit!.rateKey, entry.value.$1, reason: 'Laminated ${entry.key} key mismatch');
        expect(hit.effectivePrice, entry.value.$2, reason: 'Laminated ${entry.key} price mismatch');
      }
    });

    test('Customer video E2E: Smart X casement window with กระจกลามิเนต 8 มม. stays 8 มม. in Project Pricing, Quotation & PDF', () async {
      final entry = CatalogDefinitions.findPatternById('c2_alu_win1_card')!;
      final opts = <String, String>{
        for (final g in entry.pattern.optionGroups) g.id: g.defaultValue,
        'spec_alu_thick': '1.2 มม.',
        'spec_alu_color': 'ลายไม้วอลนัท (15659)',
        'spec_glass_type': 'กระจกลามิเนต',
        'spec_glass_thick': '8 มม.',
      };
      final out = ParametricSystemResolver.calculate(
        brandTitle: entry.brand?.title ?? 'ALUMET (Smart X)',
        priceBrandKey: 'ALUMET',
        systemTitle: entry.system?.title ?? 'หน้าต่างบานเปิด Smart X',
        pattern: entry.pattern,
        selectedOptions: opts,
        sizeRows: const [SizeRowInput(widthMm: 500, heightMm: 1500, qty: 2)],
      );

      final item = SavedProjectItem(
        id: 1,
        projectId: 101,
        sortIndex: 0,
        refCode: '01',
        installLocation: 'ชั้น 1',
        brandTitle: out.brandTitle,
        priceBrandKey: out.priceBrandKey,
        systemTitle: out.systemTitle,
        patternId: out.patternId,
        patternTitle: out.patternTitle,
        selectedOptions: opts,
        sizeRows: const [SizeRowInput(widthMm: 500, heightMm: 1500, qty: 2)],
        evaluatedSets: out.sets,
        hardware: out.hardware,
      );

      // 1. Project Pricing spec resolution
      final resolved = PricingEngine.resolveItemMaterialSpec(
        item: item,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        fallbackIncludeGlass: true,
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        fallbackGlassRatePerSqM: 205.0,
        fallbackIncludeHardware: true,
        mergedGlassRates: SeedRepository.instance.glassRates,
      );
      expect(resolved.glassKey, 'GLASS|กระจกลามิเนต 8 มม.');
      expect(resolved.glassRatePerSqM, 890.0);
      expect(resolved.glassLabel, 'กระจกลามิเนต 8 มม.');
      expect(resolved.glassLabel, isNot(contains('6+6')));

      // 2. Quotation subtitle & PDF
      final detected = QuotationSpecFormatter.detectItemGlassSpec(item);
      expect(detected.glassType, 'กระจกลามิเนต');
      expect(detected.glassThickness, '8 มม.');

      final subtitle = QuotationSpecFormatter.buildItemSpecSubtitle(
        item: item,
        globalAluThickness: 'ตามรายการ',
        globalAluColor: 'ตามรายการ',
        globalGlassType: 'ตามรายการ',
        globalGlassThickness: 'ตามรายการ',
      );
      expect(subtitle, contains('ลายไม้วอลนัท (15659)'));
      expect(subtitle, contains('กระจกลามิเนต หนา 8 มม.'));
      expect(subtitle, isNot(contains('6+6')));

      const shop = ShopInfo(
        shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
        proposerName: 'อัครพล',
        phone: '098-995-9178',
      );
      final qt = SavedQuotation(
        projectId: 101,
        qtNumber: 'QT-TEST-0121',
        docTitle: 'ใบเสนอราคา',
        mode: 'ITEMIZED',
        issueDate: '30/11/2026',
        validUntil: '30/12/2026',
        customerName: 'คุณลูกค้า',
        projectName: 'บ้านพักอาศัย',
        lines: [
          QuotationLineEntry(
            label: '01 · หน้าต่างบานเปิดเดี่ยว',
            subtitle: subtitle,
            sizeText: '500 × 1500 มม.',
            qty: 2,
            unitPrice: 8000,
            confirmed: true,
            patternId: item.patternId,
            imageAssetPath: AluproImageRegistry.instance
                .resolvePatternAsset(item.patternId),
          ),
        ],
        lumpSumPrice: 16000,
        subtotal: 16000,
        vatAmount: 0,
        netTotal: 16000,
        revisionTag: 'Rev 1',
        createdAt: DateTime(2026, 11, 30),
      );
      final pdfBytes = await QuotationPdfGenerator.generate(
        quotation: qt,
        shopInfo: shop,
        testFontsDir: 'assets/fonts',
      );
      expect(pdfBytes.length, greaterThan(8000));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    testWidgets('ResultScreen Tab 4 save preserves user spec_glass_thick (8 มม. & 4+4 มม.) without fallback overwrite', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final entry = CatalogDefinitions.findPatternById('c2_alu_win1_card')!;
      final initOpts = <String, String>{
        for (final g in entry.pattern.optionGroups) g.id: g.defaultValue,
        'spec_alu_thick': '1.2 มม.',
        'spec_alu_color': 'ลายไม้วอลนัท (15659)',
        'spec_glass_type': 'กระจกลามิเนต',
        'spec_glass_thick': '4+4 มม.',
      };
      final out = ParametricSystemResolver.calculate(
        brandTitle: entry.brand?.title ?? 'ALUMET (Smart X)',
        priceBrandKey: 'ALUMET',
        systemTitle: entry.system?.title ?? 'หน้าต่างบานเปิด Smart X',
        pattern: entry.pattern,
        selectedOptions: initOpts,
        sizeRows: const [SizeRowInput(widthMm: 500, heightMm: 1500, qty: 2)],
      );

      final pid = await tester.runAsync(
        () => AppDatabase.instance.createProject(name: 'ทดสอบกระจกลามิเนต v0.1.21'),
      );
      final itemId = await tester.runAsync(
        () => AppDatabase.instance.addProjectItem(
          SavedProjectItem(
            projectId: pid!,
            sortIndex: 0,
            refCode: '01',
            brandTitle: out.brandTitle,
            priceBrandKey: out.priceBrandKey,
            systemTitle: out.systemTitle,
            patternId: out.patternId,
            patternTitle: out.patternTitle,
            selectedOptions: initOpts,
            sizeRows: const [SizeRowInput(widthMm: 500, heightMm: 1500, qty: 2)],
            evaluatedSets: out.sets,
            hardware: out.hardware,
          ),
        ),
      );
      final projBefore = await tester.runAsync(
        () => AppDatabase.instance.getProject(pid!),
      );
      final editingItem = projBefore!.items.firstWhere((it) => it.id == itemId);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: ResultScreen(
            output: out,
            sizeRows: const [SizeRowInput(widthMm: 500, heightMm: 1500, qty: 2)],
            editingProjectItem: editingItem,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();

      // Switch to Tab 4 (ทำราคา) — must show กระจกลามิเนต 8 มม. (4+4) · ฿890/ตร.ม., NOT 6+6!
      await tester.runAsync(() => AppDatabase.instance.markPricingNoticeSeen());
      await tester.tap(find.text('ทำราคา'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      final ackBtn = find.text('รับทราบ');
      if (ackBtn.evaluate().isNotEmpty) {
        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
      }
      final tab4Scroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      final lam8Finder = find.textContaining('กระจกลามิเนต 8 มม. (4+4)');
      await tester.scrollUntilVisible(lam8Finder, 250, scrollable: tab4Scroll);
      await tester.pumpAndSettle();
      expect(lam8Finder, findsWidgets);
      expect(find.textContaining('6+6'), findsNothing);

      // Tap บันทึกการแก้ไข without changing Tab 4 glass dropdown -> 4+4 มม. must stay preserved!
      await tester.tap(find.byKey(const ValueKey('btn_save_result_middle')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pumpAndSettle();

      final projAfter = await tester.runAsync(
        () => AppDatabase.instance.getProject(pid!),
      );
      final savedItem = projAfter!.items.firstWhere((it) => it.id == itemId);
      expect(savedItem.selectedOptions['spec_glass_type'], 'กระจกลามิเนต');
      expect(savedItem.selectedOptions['spec_glass_thick'], '4+4 มม.');
      expect(savedItem.selectedOptions['pricing_glass_key'], 'GLASS|กระจกลามิเนต 8 มม.');

      final specAfter = QuotationSpecFormatter.detectItemGlassSpec(savedItem);
      expect(specAfter.glassType, 'กระจกลามิเนต');
      expect(specAfter.glassThickness, '4+4 มม.');
    });
  });
}
