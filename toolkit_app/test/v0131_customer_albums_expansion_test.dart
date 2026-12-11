import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    AluproImageRegistry.instance.loadFromJson(
      jsonDecode(File('assets/data/alupro_image_map.json').readAsStringSync())
          as Map<String, dynamic>,
    );
  });

  test('All 9 customer LINE album families resolve non-empty cuts/glasses/hardware, official JPG assets, and 100% pricing match', () {
    final allCatalog = SeedRepository.instance.allCatalogPrices;
    final mapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final mappedPatterns = (mapJson['patterns'] as Map<String, dynamic>);

    // Representative IDs spanning every one of the 9 customer LINE albums
    const requiredIds = <String>[
      // Album 1: ALUFRAME Awning (Euro + Modern Prime, 1..5 panels x none/top/bot/tb)
      'c3_af_awn1_card',
      'c3_af_awn1_tb_card',
      'c3_af_awn2_bot_card',
      'c3_af_awn3_tb_card',
      'c3_af_awn4_top_card',
      'c3_af_awn5_tb_card',
      'c2_af_mp_awn1_tb',
      'c2_af_mp_awn5_tb',
      // Album 2: ALUFRAME Casement (Euro + Modern Prime, 1..5 panels x none/top/bot/tb)
      'c3_af_w1_card',
      'c3_af_case1_tb_card',
      'c3_af_case2_tb_card',
      'c3_af_case3_tb_card',
      'c3_af_case4_bot_card',
      'c3_af_case5_tb_card',
      'c2_af_mp_case1_tb',
      'c2_af_mp_case5_tb',
      // Album 3: ALUFRAME Sliding (Euro + Modern Prime, 2/3/4/6 + top/bot/tb + louver)
      'c3_af_s2_top_card',
      'c3_af_s2_bot_card',
      'c3_af_s2_tb_card',
      'c3_af_s4_top_card',
      'c3_af_s4_bot_card',
      'c3_af_s4_tb_card',
      'c3_af_s6_louver_card',
      'c2_af_mp_s2_tb',
      'c2_af_mp_s4_tb',
      'c2_af_mp_s6',
      'c2_af_mp_s6_louver',
      // Album 4: MARKET Sliding combos (10 new)
      'c1_mkt_s2_awn1',
      'c1_mkt_s4_top2',
      'c1_mkt_s4_louv_top3',
      'c1_mkt_s4_louv',
      'c1_mkt_s3_grid',
      'c1_mkt_s3_top3',
      'c1_mkt_s3_1f2s',
      'c1_mkt_1c_1f_2s',
      'c1_mkt_1c_2s_1f_top4',
      'c1_mkt_s4_2a_tb',
      // Album 5: MARKET Swing Doors (22 official layouts)
      'c1_mkt_swg_01',
      'c1_mkt_swg_05',
      'c1_mkt_swg_08',
      'c1_mkt_swg_13',
      'c1_mkt_swg_15',
      'c1_mkt_swg_19',
      'c1_mkt_swg_21',
      'c1_mkt_swg_22',
      // Album 6: MARKET Framed Auto Door (7 layouts)
      'c1_mkt_auto_01',
      'c1_mkt_auto_02',
      'c1_mkt_auto_03',
      'c1_mkt_auto_04',
      'c1_mkt_auto_05',
      'c1_mkt_auto_06',
      'c1_mkt_auto_07',
      // Album 7: Frameless Auto Door VVP & RP (5 each = 10)
      'c5_vvp_auto_01',
      'c5_vvp_auto_02',
      'c5_vvp_auto_03',
      'c5_vvp_auto_04',
      'c5_vvp_auto_05',
      'c5_rp_auto_01',
      'c5_rp_auto_02',
      'c5_rp_auto_03',
      'c5_rp_auto_04',
      'c5_rp_auto_05',
      // Album 8: ALUFRAME Folding (2..8 panels including new 2-2-0)
      'c4_af_fold_2_2_0',
      'c4_af_fold_3_3_0',
      'c4_af_fold_4_2_2',
      'c4_af_fold_5_5_0',
      'c4_af_fold_6_5_1',
      'c4_af_fold_6_3_3',
      'c4_af_fold_8_4_4',
      // Album 9: ALUFRAME Fixed / Partition (14 each in Euro & Modern Prime)
      'c3_af_fix1_card',
      'c3_af_fix5_card',
      'c3_af_fix5_top_card',
      'c3_af_fix_1x3_card',
      'c3_af_fix_4x3_card',
      'c2_af_mp_fix3',
      'c2_af_mp_fix5_top',
      'c2_af_mp_fix_4x3',
    ];

    for (final id in requiredIds) {
      final located = CatalogDefinitions.findPatternById(id);
      expect(located, isNotNull, reason: 'Missing pattern in catalog: $id');

      // Asset check: mapped or custom override, and exists on disk
      final assetPath = AluproImageRegistry.instance.resolvePatternAsset(id);
      expect(assetPath, isNotNull, reason: 'Missing image asset for $id');
      expect(
        File(assetPath!).existsSync(),
        isTrue,
        reason: 'Asset file missing on disk for $id: $assetPath',
      );
      if (id != 'c4_af_fold_5_5_0' && id != 'c4_af_fold_4_3_1') {
        expect(mappedPatterns.containsKey(id), isTrue, reason: 'Not in alupro_image_map.json: $id');
      }

      final p = located!.pattern;
      final opts = <String, String>{
        for (final g in p.optionGroups) g.id: g.defaultValue,
      };
      final out = ParametricSystemResolver.calculate(
        brandTitle: located.brand?.title ?? located.category.title,
        priceBrandKey: located.brand?.priceBrandKey ?? 'MARKET',
        systemTitle: located.system?.title ?? located.category.title,
        pattern: p,
        selectedOptions: opts,
        sizeRows: const [
          SizeRowInput(widthMm: 2400, heightMm: 2200, auxMm: 1750, qty: 1),
        ],
        dripTrayLengthMm: 1200,
      );

      expect(out.sets, hasLength(1));
      expect(out.hardware, isNotEmpty, reason: 'No hardware emitted for $id');
      final isFullSolidSlat =
          id.contains('s6_louver') || id == 'c1_mkt_swg_16';
      if (isFullSolidSlat) {
        expect(
          out.hardware.any((h) => h.code == 'MKT-LOUV-SET'),
          isTrue,
          reason: 'Full-louver/slat pattern $id should include MKT-LOUV-SET',
        );
      } else {
        expect(
          out.sets.first.glasses,
          isNotEmpty,
          reason: 'No glass emitted for $id',
        );
      }

      for (final g in out.sets.first.glasses) {
        if (!g.siteCut) {
          expect((g.widthMm ?? 0) > 0, isTrue, reason: 'Glass width <= 0 on $id (${g.name})');
          expect((g.heightMm ?? 0) > 0, isTrue, reason: 'Glass height <= 0 on $id (${g.name})');
        }
      }

      if (!id.startsWith('c5_')) {
        expect(out.sets.first.cuts, isNotEmpty, reason: 'No cuts emitted for $id');
        for (final c in out.sets.first.cuts) {
          if (!c.isSiteMeasured) {
            expect(
              (c.lengthMm ?? 0) > 0,
              isTrue,
              reason: 'Cut length <= 0 on $id (${c.code} ${c.name})',
            );
          }
        }
        final avail = PricingEngine.computeAvailability(
          barGroups: out.barGroups,
          ormCatalog: allCatalog,
          customOverrides: const {},
        );
        expect(avail.availableColors, isNotEmpty, reason: 'No colors for $id');
        expect(avail.availableThicknesses, isNotEmpty, reason: 'No thickness for $id');

        final summary = PricingEngine.evaluate(
          barGroups: out.barGroups,
          mode: PricingMode.actualLength,
          wastePercent: 20.0,
          selectedThickness: avail.availableThicknesses.first,
          selectedColor: avail.availableColors.first,
          ormCatalog: allCatalog,
          customOverrides: const {},
        );
        expect(
          summary.matchedCount,
          summary.totalCount,
          reason: 'Unmatched SKUs on $id',
        );
        expect(summary.aluminumCost, greaterThan(0), reason: 'Zero cost on $id');
      }
    }
  });

  test('Visible hardware catalog count stays at exactly 284 (Auto Door rates hidden)', () {
    expect(SeedRepository.instance.visibleHardwareRates.length, 284);
    final autoOp1 = SeedRepository.instance.hardwareRates
        .where((h) => h.code == 'AUTO-OP-1')
        .toList();
    expect(autoOp1, hasLength(1));
    expect(autoOp1.first.visibleInCatalog, isFalse);
  });

  test('PC Formula Studio builtins JSON is synced with all 700 active built-in patterns', () {
    final file = File('../public/data/formula-studio-builtins.json');
    expect(file.existsSync(), isTrue);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final count = json['patternCount'] as int;
    final patterns = (json['patterns'] as List).cast<Map<String, dynamic>>();
    expect(count, 700);
    expect(patterns.length, 700);
    final ids = patterns.map((p) => p['id'] as String).toSet();
    expect(ids.contains('c3_af_awn5_tb_card'), isTrue);
    expect(ids.contains('c2_af_mp_case5_tb'), isTrue);
    expect(ids.contains('c3_af_s6_louver_card'), isTrue);
    expect(ids.contains('c1_mkt_s4_2a_tb'), isTrue);
    expect(ids.contains('c1_mkt_swg_22'), isTrue);
    expect(ids.contains('c1_mkt_auto_03'), isTrue);
    expect(ids.contains('c5_vvp_auto_01'), isTrue);
    expect(ids.contains('c5_rp_auto_05'), isTrue);
    expect(ids.contains('c4_af_fold_2_2_0'), isTrue);
    expect(ids.contains('c3_af_fix_4x3_card'), isTrue);
  });

  test('Forensic audit invariants: no mosquito on Auto Doors/Fixed, swg_19 has 6 fixed bays, fold 5-5-0 uses true 5-panel asset', () {
    // 1. Auto Doors (framed & frameless) and ALUFRAME Fixed windows must NEVER offer mosquito screens
    for (final id in [
      'c1_mkt_auto_01',
      'c1_mkt_auto_03',
      'c1_mkt_auto_07',
      'c5_vvp_auto_01',
      'c5_rp_auto_05',
      'c3_af_fix1_card',
      'c3_af_fix_4x3_card',
      'c2_af_mp_fix5_top',
    ]) {
      final loc = CatalogDefinitions.findPatternById(id)!;
      final opts = CatalogDefinitions.effectiveOptionGroupsFor(
        loc.pattern,
        categoryId: loc.category.id,
        systemId: loc.system?.id,
      );
      expect(
        opts.any((g) => g.id == 'mosquito'),
        isFalse,
        reason: '$id must NOT include mosquito screen selector',
      );
    }

    // 2. c1_mkt_swg_19 matches album #19 (3 fixed left + 2 swing doors w/ transom + 3 fixed right = 6 fixed bays)
    final swg19 = CatalogDefinitions.findPatternById('c1_mkt_swg_19')!;
    final swg19Tbl = ParametricSystemResolver.resolveFormulaTable(
      pattern: swg19.pattern,
      selectedOptions: const {},
      seed: SeedRepository.instance,
    );
    final fixedGlass = swg19Tbl.glasses.firstWhere((g) => g.name.contains('ช่องแสงข้าง'));
    expect(fixedGlass.qty, 6);

    // 3. Folding 5-5-0 uses genuine 5-panel diagram (not 4-panel), 4-2-2 uses official CAD 4-panel JPG
    expect(
      AluproImageRegistry.instance.resolvePatternAsset('c4_af_fold_5_5_0'),
      'assets/profiles/af_pat_fold_5_5_0.png',
    );
    expect(
      AluproImageRegistry.instance.resolvePatternAsset('c4_af_fold_4_2_2'),
      'assets/alupro/af_fold_4_2_2.jpg',
    );
  });

  testWidgets('New v0.1.31/v0.1.32 sub-tabs & Auto Door screens render with zero overflow on 360dp phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cat2 = CatalogDefinitions.categories.firstWhere((c) => c.id == 'cat2_pattana');
    final afMp = cat2.brands.firstWhere((b) => b.id == 'c2_aluframe_mp');
    final afMpCase = afMp.systems.firstWhere((s) => s.id == 'c2_af_mp_case');

    await tester.pumpWidget(
      MaterialApp(
        home: SubTabbedPatternSelectScreen(
          brandTitle: afMp.title,
          priceBrandKey: afMp.priceBrandKey,
          systemTitle: afMpCase.title,
          subTabs: afMpCase.subTabs,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('บานกระทุ้ง (19 แบบ)'), findsOneWidget);
    expect(find.text('บานเปิด (20 แบบ)'), findsOneWidget);
    expect(find.text('บานตาย / ช่องแสง (14 แบบ)'), findsOneWidget);

    await tester.ensureVisible(find.text('บานตาย / ช่องแสง (14 แบบ)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('บานตาย / ช่องแสง (14 แบบ)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('บานติดตาย'), findsWidgets);

    // Market Framed Auto Door screen
    final cat1 = CatalogDefinitions.categories.firstWhere((c) => c.id == 'cat1_market');
    final autoSys = cat1.directSystems.firstWhere((s) => s.id == 'c1_sys_mkt_autodoor');
    await tester.pumpWidget(
      MaterialApp(
        home: PatternSelectScreen(
          brandTitle: cat1.title,
          priceBrandKey: 'MARKET',
          systemTitle: autoSys.title,
          patterns: autoSys.patterns,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ประตูออโต้'), findsWidgets);
  });

  test('E2E PDF (SingleCut + Project), Hardware SKU Pricing, QuotationSpecFormatter & PC Override Round-Trip', () async {
    final allHwRates = SeedRepository.instance.hardwareRates;
    const sampleIds = [
      'c1_mkt_auto_03',
      'c5_vvp_auto_01',
      'c5_rp_auto_05',
      'c3_af_s6_louver_card',
      'c1_mkt_swg_19',
      'c4_af_fold_2_2_0',
    ];
    final projectItems = <SavedProjectItem>[];

    for (var i = 0; i < sampleIds.length; i++) {
      final id = sampleIds[i];
      final loc = CatalogDefinitions.findPatternById(id)!;
      final out = ParametricSystemResolver.calculate(
        brandTitle: loc.brand?.title ?? loc.category.title,
        priceBrandKey: loc.brand?.priceBrandKey ?? 'MARKET',
        systemTitle: loc.system?.title ?? loc.category.title,
        pattern: loc.pattern,
        selectedOptions: {
          for (final g in loc.pattern.optionGroups) g.id: g.defaultValue,
        },
        sizeRows: const [
          SizeRowInput(widthMm: 3000, heightMm: 2200, auxMm: 1800, qty: 1),
        ],
      );

      // 1. Every hardware item matches a real non-zero hardware rate (including hidden Auto Door rates)
      for (final hw in out.hardware) {
        expect(hw.code, isNot('GEN-ACC-01'), reason: 'Generic GEN-ACC-01 leaked on $id');
        final matched = PricingEngine.matchHardwareRate(
          hw: hw,
          mergedHwRates: allHwRates,
        );
        expect(matched, isNotNull, reason: 'Unmatched hardware rate ${hw.code} on $id');
        expect(matched!.factoryPrice, greaterThan(0), reason: 'Zero hardware price ${hw.code} on $id');
      }

      // 2. SingleCutPdfGenerator generates clean non-empty PDF bytes even on 0-aluminum or 0-glass patterns
      final cutPdfBytes = await SingleCutPdfGenerator.generate(
        out,
        testFontsDir: 'assets/fonts',
      );
      expect(cutPdfBytes.length, greaterThan(2000), reason: 'Empty SingleCutPdf on $id');

      projectItems.add(
        SavedProjectItem(
          id: i + 1,
          projectId: 99,
          sortIndex: i,
          brandTitle: out.brandTitle,
          priceBrandKey: out.priceBrandKey,
          systemTitle: out.systemTitle,
          patternId: out.patternId,
          patternTitle: out.patternTitle,
          selectedOptions: out.selectedOptions,
          sizeRows: out.sets.map((s) => s.sizeRow).toList(),
          evaluatedSets: out.sets,
          hardware: out.hardware,
        ),
      );
    }

    // 3. QuotationSpecFormatter renders exact Auto Door series names
    expect(
      QuotationSpecFormatter.formatProfileSeriesName(projectItems[0]),
      'โปรไฟล์ชุดตลาด ประตูออโต้มีเฟรม (ALUMET)',
    );
    expect(
      QuotationSpecFormatter.formatProfileSeriesName(projectItems[1]),
      'ชุดประตูออโต้บานเปลือยกระจกเทมเปอร์ VVP',
    );
    expect(
      QuotationSpecFormatter.formatProfileSeriesName(projectItems[2]),
      'ชุดประตูออโต้บานเปลือยกระจกเทมเปอร์ RP Steel Glass',
    );

    // 4. ProjectPdfGenerator builds cleanly with all mixed edge-case patterns
    final proj = SavedProject(
      id: 99,
      name: 'ทดสอบอัลบั้มทั้ง 9 ชุด v0.1.33',
      createdAt: DateTime(2026, 12, 3),
      updatedAt: DateTime(2026, 12, 3),
      items: projectItems,
    );
    final projPdfBytes = await ProjectPdfGenerator.generate(
      proj,
      const ProjectPdfOptions(),
      testFontsDir: 'assets/fonts',
    );
    expect(projPdfBytes.length, greaterThan(5000));

    // 5. PC Formula Studio 2-way override round-trip on BOTH Cat 5 Auto Door & Framed Auto Door
    final vvpAuto = CatalogDefinitions.findPatternById('c5_vvp_auto_01')!;
    final baseVvp = ParametricSystemResolver.resolveFormulaTable(
      pattern: vvpAuto.pattern,
      selectedOptions: const {},
      seed: SeedRepository.instance,
    );
    final editedVvp = VerifiedFormulaTable(
      key: baseVvp.key,
      header: '${baseVvp.header} (Edited)',
      cuts: baseVvp.cuts,
      glasses: [
        const GlassPieceSpec(
          name: 'กระจกเทมเปอร์ออโต้ (ปรับสูตรจาก PC)',
          qty: 2,
          qtyText: '2 แผ่น',
          siteCut: false,
          wFormula: '(W / 7) + 40',
          hFormula: 'H - 30',
        ),
      ],
      hardware: baseVvp.hardware,
    );
    try {
      SeedRepository.instance.setFormulaOverridesInMemory({
        'c5_vvp_auto_01': PatternFormulaOverride(
          patternId: 'c5_vvp_auto_01',
          formulaTable: editedVvp,
          updatedAt: DateTime(2026, 12, 3),
        ),
      });
      final calcOv = ParametricSystemResolver.calculate(
        brandTitle: 'VVP',
        priceBrandKey: 'VVP',
        systemTitle: 'ชุดประตูออโต้บานเปลือย',
        pattern: vvpAuto.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 3500, heightMm: 2200, qty: 1)],
      );
      expect(calcOv.sets.first.glasses, hasLength(1));
      expect(calcOv.sets.first.glasses.first.widthMm, closeTo(540.0, 0.1));
      expect(calcOv.sets.first.glasses.first.heightMm, closeTo(2170.0, 0.1));
    } finally {
      SeedRepository.instance.setFormulaOverridesInMemory(const {});
    }
  });
}
