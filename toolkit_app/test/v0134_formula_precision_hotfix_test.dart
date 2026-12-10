import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/material_mutation_helper.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'test_auth_helper.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await signInTestOwner();
  });

  tearDown(() async {
    BinPacker.activeEndTrimAllowanceMm = BinPacker.defaultEndTrimAllowanceMm;
    await AppDatabase.instance
        .saveShopSelectionDefaults(const ShopSelectionDefaults());
  });

  group('v0.1.34 Formula & Bar-Packing Precision Hotfix', () {
    test('Fix #1: ICONIQ casement/awning vertical iO-0203 beads use H - 146 / H1 - 146 (never + 146)', () {
      for (final entry in const [
        ('c3_alu_case1', 'H - 146'),
        ('c3_alu_case2', 'H - 146'),
        ('c3_alu_awn1', 'H - 146'),
        ('c3_alu_awn1_bot', 'H1 - 146'),
      ]) {
        final tbl = SeedRepository.instance.getFormulaTable(entry.$1)!;
        final vert = tbl.cuts.firstWhere(
          (c) => c.code == 'iO-0203' && c.name.contains('แนวตั้ง'),
        );
        expect(vert.formula, entry.$2, reason: 'Table ${entry.$1}');
      }
    });

    test('Fix #2: All 8 previously empty glass patterns now calculate valid positive glass panels', () {
      for (final pid in const [
        'c3_alu_d1_card',
        'c3_alu_d2_card',
        'c3_alu_case1_card',
        'c3_alu_case2_card',
        'c3_alu_awn1_card',
        'c3_alu_awn1_bot_card',
        'c3_orm_case1_card',
        'c3_orm_awn1_card',
      ]) {
        final loc = CatalogDefinitions.findPatternById(pid)!;
        final pat = loc.pattern;
        final out = ParametricSystemResolver.calculate(
          brandTitle: loc.brand?.title ?? loc.category.title,
          priceBrandKey: loc.brand?.priceBrandKey ?? 'MARKET',
          systemTitle: loc.system?.title ?? '',
          pattern: pat,
          selectedOptions: {
            for (final g in pat.optionGroups) g.id: g.defaultValue,
          },
          sizeRows: const [
            SizeRowInput(widthMm: 1800, heightMm: 2100, auxMm: 1600, qty: 1),
          ],
        );
        expect(out.sets.first.glasses, isNotEmpty, reason: 'No glass on $pid');
        for (final g in out.sets.first.glasses) {
          expect(g.widthMm ?? 0, greaterThan(100), reason: 'Bad glass W on $pid');
          expect(g.heightMm ?? 0, greaterThan(100), reason: 'Bad glass H on $pid');
        }
      }
    });

    test('Fix #3: No duplicate AAL-EUCA034 pack rows and smart bulk pack/box/roll scaling for multi-set qty', () {
      // 3a. No duplicate AAL-EUCA034 on ALUMET casement/awning patterns
      for (final pid in const [
        'c2_alu_win1_card',
        'c2_alu_win3_card',
        'c2_alu_win4_card',
        'c2_alu_win5_card',
        'c2_alu_win6_card',
        'c2_alu_win7_card',
        'c3_alu_awn1_card',
        'c3_alu_awn1_bot_card',
      ]) {
        final loc = CatalogDefinitions.findPatternById(pid)!;
        final pat = loc.pattern;
        final out = ParametricSystemResolver.calculate(
          brandTitle: loc.brand?.title ?? loc.category.title,
          priceBrandKey: loc.brand?.priceBrandKey ?? 'MARKET',
          systemTitle: loc.system?.title ?? '',
          pattern: pat,
          selectedOptions: {
            for (final g in pat.optionGroups) g.id: g.defaultValue,
          },
          sizeRows: const [
            SizeRowInput(widthMm: 1200, heightMm: 1500, auxMm: 1000, qty: 1),
          ],
        );
        final cleatRows =
            out.hardware.where((h) => h.code == 'AAL-EUCA034').toList();
        expect(cleatRows, hasLength(1), reason: 'Duplicate AAL-EUCA034 on $pid');
        expect(cleatRows.first.numericQty, 1);
      }

      // 3b. Bulk pack/box/roll scaling: 4 doors of ICONIQ louver uses 1 pack (not 4 packs = 400 pcs!)
      final locDoor = CatalogDefinitions.findPatternById('c3_alu_d2_louver_card')!;
      final out4 = ParametricSystemResolver.calculate(
        brandTitle: locDoor.brand?.title ?? locDoor.category.title,
        priceBrandKey: locDoor.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: locDoor.system?.title ?? '',
        pattern: locDoor.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 4)],
      );
      final cleats4 = out4.hardware.firstWhere((h) => h.code == 'AAL-EUCA034');
      expect(cleats4.numericQty, 2); // 32 pcs/set × 4 = 128 pcs -> ceil(128/100) = 2 packs (not 4!)

      // 3c. Fixed window with 4 sets: screw box (500/box) & gasket roll (50m/roll) stay at 1 each!
      final locFix = CatalogDefinitions.findPatternById('c3_alu_fix_1_plain_card')!;
      final outFix4 = ParametricSystemResolver.calculate(
        brandTitle: locFix.brand?.title ?? locFix.category.title,
        priceBrandKey: locFix.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: locFix.system?.title ?? '',
        pattern: locFix.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1500, heightMm: 2000, qty: 4)],
      );
      final screws4 = outFix4.hardware.firstWhere((h) => h.code == 'AKL-MTAL003X');
      final gasket4 = outFix4.hardware.firstWhere((h) => h.code == 'AKL-EUCA059');
      expect(screws4.numericQty, 1); // 24×4=96 <= 500
      expect(gasket4.numericQty, 1); // 2*(1.5+2.0)*4=28m <= 50m
    });

    test('Fix #4: ICONIQ louver doors compute slat count dynamically from door height H', () {
      final loc = CatalogDefinitions.findPatternById('c3_alu_d2_louver_card')!;
      final outShort = ParametricSystemResolver.calculate(
        brandTitle: loc.brand?.title ?? loc.category.title,
        priceBrandKey: loc.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: loc.system?.title ?? '',
        pattern: loc.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 1400, qty: 1)],
      );
      final outTall = ParametricSystemResolver.calculate(
        brandTitle: loc.brand?.title ?? loc.category.title,
        priceBrandKey: loc.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: loc.system?.title ?? '',
        pattern: loc.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2400, qty: 1)],
      );
      final slatsShort = outShort.sets.first.cuts
          .firstWhere((c) => c.code == 'iO-0205')
          .totalQty;
      final slatsTall = outTall.sets.first.cuts
          .firstWhere((c) => c.code == 'iO-0205')
          .totalQty;
      expect(slatsShort, lessThan(30)); // (1400-167)/100*2 ≈ 25
      expect(slatsTall, greaterThan(40)); // (2400-167)/100*2 ≈ 45
    });

    test('Fix #5: Adding manual cuts on multi-set items never double-multiplies when adjusting qty', () {
      final loc = CatalogDefinitions.findPatternById('c3_alu_d2_card')!;
      final baseOut = ParametricSystemResolver.calculate(
        brandTitle: loc.brand?.title ?? loc.category.title,
        priceBrandKey: loc.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: loc.system?.title ?? '',
        pattern: loc.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 4)],
      );

      // User adds 6 direct bars of 310004 to a 4-set item
      final withDirect = MaterialMutationHelper.addCutItem(
        baseOut,
        cut: MaterialMutationHelper.buildDirectBarCut(
          section: 'เพิ่มเติม',
          code: '310004',
          name: 'ลูกฟักเรียบ 2 หน้า',
          stockMm: 6000,
          barCount: 6,
        ),
      );
      // Also test adding 8 cut-length pieces to a 4-set item (2 per set)
      final withBoth = MaterialMutationHelper.addCutItem(
        withDirect,
        cut: MaterialMutationHelper.buildCutLengthItem(
          section: 'เพิ่มเติม',
          code: 'CUSTOM-01',
          name: 'คิ้วเสริม',
          stockMm: 6400,
          lengthMm: 1200,
          totalQty: 8,
        ),
      );

      final savedItem = SavedProjectItem(
        projectId: 1,
        sortIndex: 0,
        brandTitle: withBoth.brandTitle,
        priceBrandKey: withBoth.priceBrandKey,
        systemTitle: withBoth.systemTitle,
        patternId: withBoth.patternId,
        patternTitle: withBoth.patternTitle,
        selectedOptions: withBoth.selectedOptions,
        sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 4)],
        evaluatedSets: withBoth.sets,
        hardware: withBoth.hardware,
      );

      // Adjusting qty 4 -> 4 must NOT multiply 6 -> 24 or 8 -> 32!
      final sameQty =
          MaterialMutationHelper.updateProjectItemQuantities(savedItem, [4]);
      final directSame =
          sameQty.evaluatedSets.first.cuts.firstWhere((c) => c.code == '310004');
      final customSame = sameQty.evaluatedSets.first.cuts
          .firstWhere((c) => c.code == 'CUSTOM-01');
      expect(directSame.totalQty, 6);
      expect(customSame.totalQty, 8);

      // Adjusting qty 4 -> 8 doubles cleanly: 6 -> 12 bars, 8 -> 16 pcs
      final doubleQty =
          MaterialMutationHelper.updateProjectItemQuantities(savedItem, [8]);
      final directDouble = doubleQty.evaluatedSets.first.cuts
          .firstWhere((c) => c.code == '310004');
      final customDouble = doubleQty.evaluatedSets.first.cuts
          .firstWhere((c) => c.code == 'CUSTOM-01');
      expect(directDouble.totalQty, 12);
      expect(customDouble.totalQty, 16);

      // Legacy saved item guard: even if an older DB stored qtyPerSet == totalQty on qty=4
      final legacySet = savedItem.evaluatedSets.first.copyWith(
        cuts: [
          const EvaluatedCutItem(
            section: 'เพิ่มเติม',
            code: '310004',
            name: 'ลูกฟักเรียบ 2 หน้า',
            stockMm: 6000,
            isSiteMeasured: true,
            estimatedTotalMm: 35760, // 6 bars * 5960
            qtyPerSet: 6,
            totalQty: 6,
            angle: 'สั่งเต็มเส้น',
          ),
        ],
      );
      final legacyItem = savedItem.copyWith(evaluatedSets: [legacySet]);
      final legacyScaled =
          MaterialMutationHelper.updateProjectItemQuantities(legacyItem, [4]);
      expect(legacyScaled.evaluatedSets.first.cuts.first.totalQty, 6);
    });

    test('Fix #6: Default 40 mm bar end-trim cuts standard 2,100 mm doors cleanly without +50% bar inflation', () {
      final loc = CatalogDefinitions.findPatternById('c3_alu_d2_card')!;
      // 4 double doors at 2150 x 2100 mm:
      // iC-0101 pieces = 8 × 2100 + 4 × 2100 = 12 × 2100 mm!
      // With 40mm trim (6360mm usable): 3 × 2100 + 8 = 6308 <= 6360 -> 4 bars!
      // With 100mm trim (6300mm usable): 3 × 2100 + 8 = 6308 > 6300 -> 2 pcs/bar -> 6 bars (+50% inflation!)
      final out40 = ParametricSystemResolver.calculate(
        brandTitle: loc.brand?.title ?? loc.category.title,
        priceBrandKey: loc.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: loc.system?.title ?? '',
        pattern: loc.pattern,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 2150, heightMm: 2100, qty: 4)],
      );
      final ic0101_40 =
          out40.barGroups.firstWhere((g) => g.code == 'iC-0101').totalBars;

      final bars100 = BinPacker.packSingleCalculation(
        brandKey: 'ALUMET',
        sets: out40.sets,
        endTrimAllowanceMm: 100,
      );
      final ic0101_100 =
          bars100.firstWhere((g) => g.code == 'iC-0101').totalBars;
      expect(ic0101_40, 4);
      expect(ic0101_100, 6);
      expect(ic0101_40, lessThan(ic0101_100));
    });

    testWidgets('Fix #6 UI: ShopInfoScreen saves configurable endTrimAllowanceMm (0 / 40 / 100 mm)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.runAsync(
        () => AppDatabase.instance.saveShopInfo(
          const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
        ),
      );

      await tester.pumpWidget(const MaterialApp(home: ShopInfoScreen()));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();

      final chip0 = find.byKey(const ValueKey('trim_allowance_0'));
      final chip40 = find.byKey(const ValueKey('trim_allowance_40'));
      final chip100 = find.byKey(const ValueKey('trim_allowance_100'));
      expect(chip0, findsOneWidget);
      expect(chip40, findsOneWidget);
      expect(chip100, findsOneWidget);

      await tester.ensureVisible(chip100);
      await tester.tap(chip100);
      await tester.pumpAndSettle();

      final saveBtn = find.text('บันทึกข้อมูลร้าน');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();

      final defs = await tester.runAsync(
        () => AppDatabase.instance.getShopSelectionDefaults(),
      );
      expect(defs?.endTrimAllowanceMm, 100);
      expect(BinPacker.endTrimAllowanceMm, 100);
    });
  });
}
