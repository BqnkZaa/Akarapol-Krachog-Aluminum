import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/screens/material_editor_sheets.dart';
import 'test_auth_helper.dart';

PatternCardDef _findPatternById(String id) {
  for (final cat in CatalogDefinitions.categories) {
    for (final s in cat.directSystems) {
      for (final p in s.patterns) {
        if (p.id == id) return p;
      }
      for (final t in s.subTabs) {
        for (final p in t.patterns) {
          if (p.id == id) return p;
        }
      }
    }
    for (final b in cat.brands) {
      for (final p in b.directPatterns) {
        if (p.id == id) return p;
      }
      for (final s in b.systems) {
        for (final p in s.patterns) {
          if (p.id == id) return p;
        }
        for (final t in s.subTabs) {
          for (final p in t.patterns) {
            if (p.id == id) return p;
          }
        }
      }
    }
  }
  throw StateError('Pattern $id not found');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await SeedRepository.instance.ensureLoaded();
    final memDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(memDb);
    await signInTestOwner();
  });

  group('v0.1.30 ALUFRAME Official Names (Catalog + Formula Tables)', () {
    test('Catalog & Euro Prime formula tables carry verbatim official A3 Thai names', () {
      const expectedOfficial = <String, String>{
        'A1-001-15': 'เฟรมล่าง 3 ราง ยูโร ไพร์ม',
        'A1-002-15': 'เฟรมบน 3 ราง ยูโร ไพร์ม',
        'A1-003-15R': 'เฟรมล่างฝังพื้น ยูโร ไพร์ม',
        'A1-004-15': 'เฟรมบนติดกันสาด ยูโร ไพร์ม',
        'A1-005-15': 'เฟรม 2 ราง ยูโร ไพร์ม',
        'A1-006-15': 'เฟรมล่างภายใน ยูโร ไพร์ม',
        'A1-007-15': 'เฟรมข้าง 3 ราง ยูโร ไพร์ม',
        'A1-008-15': 'เฟรมข้าง 2 ราง ยูโร ไพร์ม',
        'A1-009-15': 'เสากุญแจ 77 ยูโร ไพร์ม',
        'A1-011-14R': 'ตบเกี่ยวทางเดียว 77 ยูโร ไพร์ม',
        'A1-014-14': 'ตบเกี่ยวสองทาง 87 ยูโร ไพร์ม',
        'A1-024-17': 'ตบรางล้อ ยูโร ไพร์ม',
        'A1-026-15': 'ตบปิดราง ยูโร ไพร์ม',
        'A1-027-15': 'คิ้วบังฝน ยูโร ไพร์ม',
        'A1-028-15': 'ยูรับล็อคเฟรมข้าง ยูโร ไพร์ม',
        'A2-001-15': 'เฟรมบานเปิดฝังพื้น ยูโร ไพร์ม',
        'A2-002-15': 'กล่องก้าน Hollo ยูโร ไพร์ม',
        'A2-010-15': 'กรอบบานเปิด 78 mm. ยูโร ไพร์ม',
        'A2-012-12': 'คิ้วโมเดิร์นร่อง 13 mm. ยูโร ไพร์ม',
      };

      final afCatalog = SeedRepository.instance.allCatalogPrices
          .where((s) => s.brand.toUpperCase() == 'ALUFRAME')
          .toList();
      expect(afCatalog.isNotEmpty, isTrue);

      for (final entry in expectedOfficial.entries) {
        final skus = afCatalog.where((s) => s.code == entry.key).toList();
        expect(skus.isNotEmpty, isTrue, reason: 'Missing SKU ${entry.key}');
        for (final sku in skus) {
          expect(
            sku.name,
            equals(entry.value),
            reason: 'Wrong catalog name for ${entry.key}: ${sku.name}',
          );
        }
      }

      // Verify formula table c3_af_s2 (the exact Euro sliding formula customer audited)
      final euroS2 = SeedRepository.instance.getFormulaTable('c3_af_s2');
      expect(euroS2, isNotNull);
      for (final cut in euroS2!.cuts) {
        final official = expectedOfficial[cut.code];
        if (official != null) {
          final coreName = official.replaceAll(' ยูโร ไพร์ม', '').trim();
          expect(
            cut.name,
            contains(coreName),
            reason: 'Formula c3_af_s2 cut ${cut.code} name mismatch: ${cut.name}',
          );
          expect(cut.name.contains('87 มม.'), isFalse);
        }
      }

      // Visible hardware count contract remains strictly 284 (MARKET 26 / ALUMET 133 / VVP 46 / RP 79)
      expect(SeedRepository.instance.visibleHardwareRates.length, 284);
    });
  });

  group('v0.1.30 Unlimited Multi-Bay (1-99) + qtyFormula + Frameless VVP/RP Lights', () {
    test('Supports 15 left bays + 20 right bays + 14 top bays without 12-bay cap', () {
      const row = SizeRowInput(
        widthMm: 1800,
        heightMm: 2400,
        qty: 1,
        leftSideWidthMm: 7500,
        leftSideCols: 15,
        rightSideWidthMm: 10000,
        rightSideCols: 20,
        topTransomHeightMm: 600,
        topTransomCols: 14,
        topTransomFullWidth: false,
      );
      final roundTrip = SizeRowInput.fromJson(row.toJson());
      expect(roundTrip.leftSideCols, 15);
      expect(roundTrip.rightSideCols, 20);
      expect(roundTrip.topTransomCols, 14);

      final afDoor = _findPatternById('c2_af_mp_case2');
      final out = ParametricSystemResolver.calculate(
        brandTitle: 'ALUFRAME',
        priceBrandKey: 'ALUFRAME',
        systemTitle: 'Modern Prime',
        pattern: afDoor,
        selectedOptions: const {},
        sizeRows: const [row],
      );
      final set1 = out.sets.first;

      // 15 left bays -> 14 internal mullions; 20 right bays -> 19 internal mullions
      final leftMullion = set1.cuts
          .where((c) => c.section.contains('ซ้าย') && c.name.contains('เสาแบ่งช่อง'))
          .first;
      expect(leftMullion.qtyPerSet, 14);
      final rightMullion = set1.cuts
          .where((c) => c.section.contains('ขวา') && c.name.contains('เสาแบ่งช่อง'))
          .first;
      expect(rightMullion.qtyPerSet, 19);
      final topMullion = set1.cuts
          .where((c) => c.section.contains('บน') && c.name.contains('เสาแบ่งช่อง'))
          .first;
      expect(topMullion.qtyPerSet, 13);

      // Glasses match exact bay counts (15 left, 20 right, 14 top)
      final leftGlass = set1.glasses.where((g) => g.name.contains('ช่องแสงซ้าย')).first;
      expect(leftGlass.totalPanels, 15);
      final rightGlass = set1.glasses.where((g) => g.name.contains('ช่องแสงขวา')).first;
      expect(rightGlass.totalPanels, 20);
      final topGlass = set1.glasses.where((g) => g.name.contains('ช่องแสงบน')).first;
      expect(topGlass.totalPanels, 14);
    });

    test('Custom formula qtyFormula evaluates dynamically (NL, NL-1, NR-1) & skips <= 0', () async {
      final sysId = 'cust_v0130_qty_formula_test';
      final customSys = CustomProfileSystem(
        id: sysId,
        categoryId: 'cat2_pattana',
        brandId: 'c2_aluframe_mp',
        brandTitle: 'ALUFRAME',
        priceBrandKey: 'ALUFRAME',
        systemTitle: 'บานเปิด + ช่องแสง',
        patternTitle: 'ทดสอบสูตรจำนวนชิ้นตามช่อง',
        patternSubtitle: 'v0.1.30 test',
        tableMode: InputTableMode.standardMultiRow,
        auxType: AuxDimensionType.none,
        formulaTable: const VerifiedFormulaTable(
          key: 'cust_v0130_qty_formula_test',
          header: 'ทดสอบสูตรจำนวนชิ้นตามช่อง',
          cuts: [
            CutPieceSpec(
              section: 'ช่องแสงซ้าย',
              code: 'A2-001-15',
              name: 'เสาแบ่งช่องแสงซ้าย',
              stockMm: 6400,
              qty: 1,
              qtyText: 'NL - 1 ชิ้น',
              angle: '90° / 90°',
              formula: 'H_ALL - 40',
              qtyFormula: 'NL - 1',
            ),
            CutPieceSpec(
              section: 'ช่องแสงขวา',
              code: 'A2-001-15',
              name: 'เสาแบ่งช่องแสงขวา',
              stockMm: 6400,
              qty: 1,
              qtyText: 'NR - 1 ชิ้น',
              angle: '90° / 90°',
              formula: 'H_ALL - 40',
              qtyFormula: 'NR - 1',
            ),
          ],
          glasses: [
            GlassPieceSpec(
              name: 'กระจกช่องแสงซ้าย',
              qty: 1,
              qtyText: 'NL แผ่น',
              siteCut: false,
              wFormula: '(SL / NL) - 65',
              hFormula: 'H_ALL - 80',
              qtyFormula: 'NL',
            ),
          ],
          hardware: [],
        ),
        createdAt: DateTime(2026, 12, 2),
        updatedAt: DateTime(2026, 12, 2),
      );

      // JSON round-trip preserves qtyFormula cleanly
      final rt = CustomProfileSystem.fromJson(customSys.toJson());
      expect(rt.formulaTable.cuts.first.qtyFormula, 'NL - 1');
      expect(rt.formulaTable.glasses.first.qtyFormula, 'NL');

      await AppDatabase.instance.upsertCustomProfileSystem(customSys);
      await SeedRepository.instance.reloadCustomSystems();
      addTearDown(() async {
        await AppDatabase.instance.deleteCustomProfileSystem(sysId);
        await SeedRepository.instance.reloadCustomSystems();
      });

      // Left = 3 bays (SL=3000 -> NL-1 = 2 mullions, 3 glasses), Right = 1 bay (SR=1000 -> NR-1 = 0 -> skipped!)
      final out = ParametricSystemResolver.calculate(
        brandTitle: customSys.brandTitle,
        priceBrandKey: customSys.priceBrandKey,
        systemTitle: customSys.systemTitle,
        pattern: customSys.toPatternCardDef(),
        selectedOptions: const {},
        sizeRows: const [
          SizeRowInput(
            widthMm: 1800,
            heightMm: 2200,
            qty: 1,
            leftSideWidthMm: 3000,
            leftSideCols: 3,
            rightSideWidthMm: 1000,
            rightSideCols: 1,
            topTransomHeightMm: 600,
            topTransomCols: 1,
          ),
        ],
      );
      final set1 = out.sets.first;
      expect(set1.cuts.length, 1);
      expect(set1.cuts.first.name, 'เสาแบ่งช่องแสงซ้าย');
      expect(set1.cuts.first.qtyPerSet, 2);
      expect(set1.glasses.length, 1);
      expect(set1.glasses.first.totalPanels, 3);
      expect(set1.glasses.first.widthMm, closeTo(935.0, 0.1));
    });

    test('Frameless VVP double door + 4 left + 4 right + 1 top transom (7259.jpg) prices 100% of aluminum profiles', () {
      final vvpDouble = _findPatternById('c5_vvp_fl_02');
      const row7259 = SizeRowInput(
        widthMm: 1800,
        heightMm: 2100,
        qty: 1,
        leftSideWidthMm: 3200,
        leftSideCols: 4,
        rightSideWidthMm: 3200,
        rightSideCols: 4,
        topTransomHeightMm: 600,
        topTransomCols: 1,
        topTransomFullWidth: false,
      );

      for (final suppBrand in const ['MARKET', 'ALUMET', 'ALUFRAME']) {
        final out = ParametricSystemResolver.calculate(
          brandTitle: 'VVP',
          priceBrandKey: 'VVP',
          systemTitle: 'ประตูบานเปลือย VVP',
          pattern: vvpDouble,
          selectedOptions: {'supp_light_brand': suppBrand},
          sizeRows: const [row7259],
        );

        final set1 = out.sets.first;
        // All supplemental aluminum cuts must carry brandOverride == suppBrand
        expect(set1.cuts.isNotEmpty, isTrue);
        for (final cut in set1.cuts) {
          expect(cut.brandOverride, suppBrand);
        }

        final barGroups = BinPacker.packSingleCalculation(
          brandKey: 'VVP',
          sets: out.sets,
        );
        expect(barGroups.isNotEmpty, isTrue);

        final pricing = PricingEngine.evaluate(
          barGroups: barGroups,
          mode: PricingMode.actualLength,
          wastePercent: 20,
          selectedThickness: '1.2 มม.',
          selectedColor: 'สีดำ',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glasses: set1.glasses,
          includeGlass: true,
          selectedGlassKey: 'GLASS|กระจกเทมเปอร์ใส 10 มม.',
          glassRatePerSqM: 950,
          hardware: out.hardware,
          includeHardware: true,
          hardwareCatalog: SeedRepository.instance.visibleHardwareRates,
        );

        expect(
          pricing.matchedCount,
          equals(pricing.totalCount),
          reason: 'Unmatched profile for VVP + $suppBrand supplemental lights',
        );
        expect(pricing.aluminumCost, greaterThan(0));
        expect(pricing.glassCost, greaterThan(0));
      }
    });
  });

  group('v0.1.30 UI & Tablet UX Widget Tests', () {
    testWidgets('SizeAndSpecInputScreen renders live elevation diagram, unlimited bay typing & VVP frame brand chips with zero overflow on 360dp phone', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final vvpDouble = _findPatternById('c5_vvp_fl_02');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: SizeAndSpecInputScreen(
            brandTitle: 'VVP',
            priceBrandKey: 'VVP',
            systemTitle: 'ประตูบานเปลือย VVP',
            pattern: vvpDouble,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      final toggle = find.byKey(const ValueKey('switch_supplemental_lights'));
      await tester.scrollUntilVisible(
        toggle,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 250));

      // VVP frameless sidelight frame chips appear
      expect(find.byKey(const ValueKey('supp_brand_MARKET')), findsOneWidget);
      expect(find.byKey(const ValueKey('supp_brand_ALUMET')), findsOneWidget);
      expect(find.byKey(const ValueKey('supp_brand_ALUFRAME')), findsOneWidget);

      // Unlimited bays input (> 12) + live elevation preview
      final leftW = find.byKey(const ValueKey('supp_left_w_0'));
      final leftCols = find.byKey(const ValueKey('supp_left_cols_0'));
      final rightW = find.byKey(const ValueKey('supp_right_w_0'));
      final rightCols = find.byKey(const ValueKey('supp_right_cols_0'));
      await tester.scrollUntilVisible(
        leftW,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(leftW, '4500');
      await tester.enterText(leftCols, '15');
      await tester.scrollUntilVisible(
        rightW,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(rightW, '6000');
      await tester.enterText(rightCols, '20');
      await tester.pump(const Duration(milliseconds: 250));

      final previewFinder = find.byKey(const ValueKey('supp_elevation_preview_0'));
      await tester.scrollUntilVisible(
        previewFinder,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(previewFinder, findsOneWidget);
      expect(find.textContaining('ซ้าย 15 ช่อง'), findsOneWidget);
      expect(find.textContaining('ขวา 20 ช่อง'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CustomSystemEditorScreen WH_LIGHTS shows NL/NR/NT inputs & qtyFormula field', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: CustomSystemEditorScreen(defaultCategoryId: 'cat2_pattana'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Switch dimMode dropdown to WH_LIGHTS
      final modeDropdown = find.text('กว้าง W × สูง H (มาตรฐาน)');
      await tester.scrollUntilVisible(
        modeDropdown,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(modeDropdown);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('กว้างหลัก W × สูงหลัก H + ช่องแสงซ้าย/ขวา/บน (SL/SR/TH)').last,
      );
      await tester.pumpAndSettle();

      final nlField = find.byKey(const ValueKey('editor_test_nl'));
      await tester.scrollUntilVisible(
        nlField,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(nlField, findsOneWidget);
      expect(find.byKey(const ValueKey('editor_test_nr')), findsOneWidget);
      expect(find.byKey(const ValueKey('editor_test_nt')), findsOneWidget);

      await tester.enterText(nlField, '3');
      await tester.enterText(find.byKey(const ValueKey('editor_test_nr')), '4');
      await tester.pump();

      final cutQtyFormula = find.byKey(const ValueKey('custom_cut_qty_formula_0'));
      await tester.scrollUntilVisible(
        cutQtyFormula,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(cutQtyFormula, 'NL - 1');
      await tester.pump();

      expect(find.textContaining('× 2 ชิ้น'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProfileCatalogPicker defaults to current brand ALUFRAME, sorts codes naturally, and stays visible above tablet keyboard', (tester) async {
      expect(compareCatalogCodesNaturally('A1-001-15', 'A1-002-15'), lessThan(0));
      expect(compareCatalogCodesNaturally('A1-002-15', 'A1-014-14'), lessThan(0));
      expect(compareCatalogCodesNaturally('A1-014-14', 'A2-001-15'), lessThan(0));

      await tester.binding.setSurfaceSize(const Size(1024, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(1024, 720),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showProfileCatalogPicker(
                      context: ctx,
                      currentBrandKey: 'ALUFRAME',
                    ),
                    child: const Text('Open Picker'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      // Defaulted to ALUFRAME (not ทั้งหมด)
      final afChip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('profile_brand_chip_ALUFRAME')),
      );
      expect(afChip.selected, isTrue);

      // First visible ALUFRAME code starts with 15888 (clean natural order!)
      expect(
        find.byKey(const ValueKey('pick_profile_ALUFRAME_15888')),
        findsOneWidget,
      );

      // Searching A1- puts A1-001-15 (เฟรมล่าง 3 ราง ยูโร ไพร์ม) right at top before A1-014-14!
      await tester.enterText(
        find.byKey(const ValueKey('catalog_profile_search')),
        'A1-',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pick_profile_ALUFRAME_A1-001-15')),
        findsOneWidget,
      );
      expect(find.text('เฟรมล่าง 3 ราง ยูโร ไพร์ม'), findsOneWidget);

      // Typing cross-brand code SS-X110 auto-expands across all brands seamlessly
      await tester.enterText(
        find.byKey(const ValueKey('catalog_profile_search')),
        'SS-X110',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pick_profile_ALUMET_SS-X110')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
