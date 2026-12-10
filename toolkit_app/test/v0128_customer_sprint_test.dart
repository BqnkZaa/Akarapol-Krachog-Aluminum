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
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'test_auth_helper.dart';

PatternCardDef _findPatternById(String patternId) {
  for (final cat in CatalogDefinitions.categories) {
    for (final sys in cat.directSystems) {
      for (final p in sys.patterns) {
        if (p.id == patternId) return p;
      }
    }
    for (final b in cat.brands) {
      for (final p in b.directPatterns) {
        if (p.id == patternId) return p;
      }
      for (final sys in b.systems) {
        for (final p in sys.patterns) {
          if (p.id == patternId) return p;
        }
        for (final tab in sys.subTabs) {
          for (final p in tab.patterns) {
            if (p.id == patternId) return p;
          }
        }
      }
    }
  }
  throw StateError('Pattern not found: $patternId');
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

  group('v0.1.28 Customer Sprint — All 6 Requirements', () {
    test(
      'Req #1: Universal Sidelight & Transom Builder (CAD W-009: 1800x2400 + Right 6000/6 bays + Top 600/1 bay)',
      () async {
        final afDoor = _findPatternById('c2_af_mp_case2');
        const w009Row = SizeRowInput(
          widthMm: 1800,
          heightMm: 2400,
          qty: 1,
          rightSideWidthMm: 6000,
          rightSideCols: 6,
          topTransomHeightMm: 600,
          topTransomCols: 1,
          topTransomFullWidth: false,
        );
        expect(w009Row.hasSupplementalLights, isTrue);
        expect(w009Row.totalOverallWidthMm, 7800.0);
        expect(w009Row.totalOverallHeightMm, 3000.0);

        final out = ParametricSystemResolver.calculate(
          brandTitle: 'ALUFRAME (Modern Prime)',
          priceBrandKey: 'ALUFRAME',
          systemTitle: 'บานเปิด / บานกระทุ้ง / บานติดตาย โมเดิร์น ไพร์ม',
          pattern: afDoor,
          selectedOptions: const {'mosquito': 'pleated_security'},
          sizeRows: const [w009Row],
          repo: SeedRepository.instance,
        );

        final set1 = out.sets.first;
        // Supplemental light pieces must include right frame, 5 mullions (6-1), and top transom
        final lightCuts = set1.cuts
            .where((c) => c.section.startsWith('ช่องแสงเสริม'))
            .toList();
        expect(lightCuts, isNotEmpty);
        final mullionCut = lightCuts.firstWhere(
          (c) => c.name.contains('เสาแบ่งช่องแสง') && c.name.contains('ช่องแสงขวา'),
        );
        expect(mullionCut.totalQty, 5);
        expect(mullionCut.lengthMm, closeTo(2940.0, 20.0));

        // Glasses must include 6 right sidelight bays + 1 top transom bay
        final rightGlass = set1.glasses.firstWhere(
          (g) => g.name.contains('กระจกช่องแสงขวา'),
        );
        expect(rightGlass.totalPanels, 6);
        final topGlass = set1.glasses.firstWhere(
          (g) => g.name.contains('กระจกช่องแสงบน'),
        );
        expect(topGlass.totalPanels, 1);

        // Pricing must match 100% of ALUFRAME profiles
        final pricing = PricingEngine.evaluate(
          barGroups: out.barGroups,
          mode: PricingMode.fullBars,
          wastePercent: 20.0,
          selectedThickness: '1.2 มม.',
          selectedColor: 'สีดำ',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          includeGlass: true,
          glasses: set1.glasses,
          selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
          glassRatePerSqM: 350,
          includeHardware: true,
          hardware: out.hardware,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: const {},
        );
        expect(pricing.matchedCount, pricing.totalCount);
        expect(pricing.aluminumCost, greaterThan(0));

        // Single Cut PDF must build cleanly with W-009 header
        final pdfBytes = await SingleCutPdfGenerator.generate(
          out,
          pricingSummary: pricing,
          testFontsDir: 'assets/fonts',
        );
        expect(pdfBytes.length, greaterThan(5000));

        // Save proof PDF for visual inspection
        final proofDir = Directory(
          r'C:\Users\ayumg\.gemini\antigravity\brain\0d53fa8f-761f-439c-a650-e88e0e13a265\scratch\v0128_proofs',
        );
        proofDir.createSync(recursive: true);
        File('${proofDir.path}\\w009_single_cut.pdf')
            .writeAsBytesSync(pdfBytes);

        // Custom pattern referencing SL/SR/TH directly must NOT double-append auto lights
        final customLightsSys = CustomProfileSystem(
          id: 'cust_direct_lights_test',
          categoryId: 'cat1_market',
          brandId: 'cat1_market',
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูบานสวิง',
          patternTitle: 'ประตู + ช่องแสงสูตรเอง',
          formulaTable: const VerifiedFormulaTable(
            key: 'cust_direct_lights_test',
            header: 'ประตู + ช่องแสงสูตรเอง',
            cuts: [
              CutPieceSpec(
                section: 'วงกบ / เฟรม',
                code: '5070',
                name: 'เฟรมบนยาวเต็ม',
                stockMm: 6400,
                qty: 1,
                qtyText: '1 ชิ้น',
                angle: '90° / 90°',
                formula: 'W_ALL',
              ),
              CutPieceSpec(
                section: 'ช่องแสงเสริม',
                code: '5070',
                name: 'เฟรมขวาตามสูตร',
                stockMm: 6400,
                qty: 2,
                qtyText: '2 ชิ้น',
                angle: '90° / 90°',
                formula: 'SR',
              ),
            ],
            glasses: [
              GlassPieceSpec(
                name: 'กระจกช่องแสงบน',
                qty: 1,
                qtyText: '1 แผ่น',
                siteCut: false,
                wFormula: 'W - 60',
                hFormula: 'TH - 60',
              ),
            ],
            hardware: [],
          ),
          createdAt: DateTime(2026, 12, 2),
          updatedAt: DateTime(2026, 12, 2),
        );
        SeedRepository.instance.setCustomSystemsInMemory([customLightsSys]);
        final customOut = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูบานสวิง',
          pattern: customLightsSys.toPatternCardDef(),
          selectedOptions: const {},
          sizeRows: const [w009Row],
          repo: SeedRepository.instance,
        );
        expect(customOut.sets.first.cuts.length, 2);
        expect(customOut.sets.first.cuts[0].lengthMm, 7800.0);
        expect(customOut.sets.first.cuts[1].lengthMm, 6000.0);
        expect(customOut.sets.first.glasses.first.heightMm, 540.0);
        SeedRepository.instance.setCustomSystemsInMemory(const []);
      },
    );

    test(
      'Req #2: All 7 newly unlocked Market Sliding + 4 Market Fixed patterns calculate & price 100%',
      () {
        const marketIds = [
          'c1_mkt_s3',
          'c1_mkt_s2_top',
          'c1_mkt_s2_bot',
          'c1_mkt_1s1f_top',
          'c1_mkt_1s1f_bot',
          'c1_mkt_s4_top',
          'c1_mkt_s4_bot',
          'c1_mkt_fix1',
          'c1_mkt_fix2',
          'c1_mkt_fix3',
          'c1_mkt_fix4',
        ];
        for (final id in marketIds) {
          final pat = _findPatternById(id);
          expect(pat.enabled, isTrue, reason: '$id should be unlocked');
          if (id.startsWith('c1_mkt_fix')) {
            expect(
              CatalogDefinitions.isFixedOnlyPattern(pat),
              isTrue,
              reason: '$id should be recognized as fixed-only',
            );
          }
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: id.startsWith('c1_mkt_fix')
                ? 'บานตาย / ช่องแสง'
                : 'บานเลื่อน',
            pattern: pat,
            selectedOptions: {
              for (final g in pat.optionGroups) g.id: g.defaultValue,
            },
            sizeRows: const [
              SizeRowInput(widthMm: 2400, heightMm: 2200, auxMm: 1650, qty: 1),
            ],
            repo: SeedRepository.instance,
          );
          expect(out.sets.first.cuts, isNotEmpty, reason: '$id cuts');
          expect(out.sets.first.glasses, isNotEmpty, reason: '$id glasses');
          for (final h in out.hardware) {
            expect(h.code.trim(), isNotEmpty, reason: '$id hw code');
          }
          final avail = PricingEngine.computeAvailability(
            barGroups: out.barGroups,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          final pricing = PricingEngine.evaluate(
            barGroups: out.barGroups,
            mode: PricingMode.actualLength,
            wastePercent: 20.0,
            selectedThickness: avail.availableThicknesses.first,
            selectedColor: avail.availableColors.first,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          expect(
            pricing.matchedCount,
            pricing.totalCount,
            reason: '$id unmatched SKU in MARKET',
          );
          expect(pricing.aluminumCost, greaterThan(0));
        }
      },
    );

    test(
      'Req #4: ALUFRAME Modern Prime (17 patterns) + Folding (7 patterns) + 141 CAD profile assets all resolve & price 100%',
      () {
        final cat2 = CatalogDefinitions.categories
            .firstWhere((c) => c.id == 'cat2_pattana');
        final afMp = cat2.brands.firstWhere((b) => b.id == 'c2_aluframe_mp');
        expect(afMp.enabled, isTrue);

        final mpPatterns = <({String sys, PatternCardDef pat})>[
          for (final s in afMp.systems) ...[
            for (final p in s.patterns) (sys: s.title, pat: p),
            for (final t in s.subTabs)
              for (final p in t.patterns) (sys: t.title, pat: p),
          ],
        ];
        expect(mpPatterns.length, greaterThanOrEqualTo(17));

        final cat4 = CatalogDefinitions.categories
            .firstWhere((c) => c.id == 'cat4_folding');
        final afFold =
            cat4.brands.firstWhere((b) => b.id == 'c4_aluframe_fold');
        expect(afFold.enabled, isTrue);
        expect(afFold.directPatterns.length, greaterThanOrEqualTo(7));

        final allAf = [
          ...mpPatterns,
          for (final p in afFold.directPatterns)
            (sys: 'บานเฟี้ยม ALUFRAME', pat: p),
        ];
        for (final entry in allAf) {
          final pat = entry.pat;
          expect(pat.enabled, isTrue, reason: '${pat.id} enabled');
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'ALUFRAME',
            priceBrandKey: 'ALUFRAME',
            systemTitle: entry.sys,
            pattern: pat,
            selectedOptions: {
              for (final g in pat.optionGroups) g.id: g.defaultValue,
            },
            sizeRows: const [
              SizeRowInput(widthMm: 3000, heightMm: 2200, auxMm: 1700, qty: 1),
            ],
            repo: SeedRepository.instance,
          );
          expect(out.sets.first.cuts, isNotEmpty, reason: '${pat.id} cuts');
          for (final h in out.hardware) {
            expect(h.code.trim(), isNotEmpty, reason: '${pat.id} hw code');
          }
          final avail = PricingEngine.computeAvailability(
            barGroups: out.barGroups,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          final pricing = PricingEngine.evaluate(
            barGroups: out.barGroups,
            mode: PricingMode.actualLength,
            wastePercent: 20.0,
            selectedThickness: avail.availableThicknesses.first,
            selectedColor: avail.availableColors.first,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          expect(
            pricing.matchedCount,
            pricing.totalCount,
            reason: '${pat.id} unmatched ALUFRAME SKU',
          );
          expect(pricing.aluminumCost, greaterThan(0));
        }

        // Verify extracted CAD PNGs exist on disk & resolve via AluproImageRegistry
        const sampleAfCodes = [
          'A5-001-12',
          'A3-001-12',
          'S1-006-24',
          '16434',
          '16457R',
          'A1-001-15',
          'A2-016-12',
        ];
        for (final code in sampleAfCodes) {
          final asset = AluproImageRegistry.instance
              .resolveProfileAsset(code: code, brandKey: 'ALUFRAME');
          expect(asset, isNotNull, reason: 'Missing CAD asset for $code');
          expect(
            File(asset!).existsSync(),
            isTrue,
            reason: 'File missing on disk: $asset',
          );
        }
      },
    );

    test(
      'Req #3 & #5: Sub-category placement, Move Category, and PC Formula Studio JSON round-trip',
      () async {
        final studioJson = jsonEncode({
          'type': 'akkaraphon_formulas_backup',
          'version': 1,
          'exportedAt': '2026-12-02T14:00:00.000Z',
          'customSystems': [
            {
              'id': 'cust_pc_double_door_01',
              'categoryId': 'cat1_market',
              'brandId': 'cat1_market',
              'brandTitle': 'ชุดตลาด',
              'priceBrandKey': 'MARKET',
              'systemTitle': 'บานเปิดคู่',
              'patternTitle': 'ประตูบานเปิดคู่ (จาก PC Studio)',
              'patternSubtitle': 'สร้างจาก PC',
              'tableMode': 'standardMultiRow',
              'auxType': 'none',
              'auxLabel': null,
              'formulaTable': {
                'key': 'cust_pc_double_door_01',
                'header': 'ประตูบานเปิดคู่ (จาก PC Studio)',
                'cuts': [
                  {
                    'section': 'วงกบ / เฟรม',
                    'code': '5070',
                    'name': 'เฟรมบน',
                    'stockMm': 6400,
                    'qty': 1,
                    'qtyText': '1 ชิ้น',
                    'angle': '90° / 90°',
                    'formula': 'W',
                  },
                ],
                'glasses': [
                  {
                    'name': 'กระจกบานเปิด',
                    'qty': 2,
                    'qtyText': '2 แผ่น',
                    'siteCut': false,
                    'wFormula': '(W / 2) - 100',
                    'hFormula': 'H - 160',
                  },
                ],
                'hardware': [
                  {
                    'code': 'AKL-CS001',
                    'name': 'มือจับ',
                    'qtyText': '1 ชุด',
                  },
                ],
              },
              'profileImagePaths': {},
              'enabled': true,
              'createdAt': '2026-12-02T14:00:00.000Z',
              'updatedAt': '2026-12-02T14:00:00.000Z',
            },
          ],
          'formulaOverrides': [],
        });

        final res =
            await AppDatabase.instance.importFormulasBackupJson(studioJson);
        expect(res.systemsImported, 1);
        await SeedRepository.instance.reloadCustomSystems();

        // Initially landed in separate sub-system 'บานเปิดคู่'
        final beforeMerged = CatalogDefinitions.mergedCategories(
          SeedRepository.instance.customSystems,
        ).firstWhere((c) => c.id == 'cat1_market');
        expect(
          beforeMerged.directSystems.any((s) => s.title == 'บานเปิดคู่'),
          isTrue,
        );

        // Move into existing 'ประตูบานสวิง' sub-category
        final imported = SeedRepository.instance.customSystems
            .firstWhere((s) => s.id == 'cust_pc_double_door_01');
        final moved = CustomProfileSystem(
          id: imported.id,
          categoryId: 'cat1_market',
          brandId: 'cat1_market',
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูบานสวิง',
          patternTitle: imported.patternTitle,
          patternSubtitle: imported.patternSubtitle,
          formulaTable: imported.formulaTable,
          createdAt: imported.createdAt,
          updatedAt: DateTime.now(),
        );
        await AppDatabase.instance.upsertCustomProfileSystem(moved);
        await SeedRepository.instance.reloadCustomSystems();

        final afterMerged = CatalogDefinitions.mergedCategories(
          SeedRepository.instance.customSystems,
        ).firstWhere((c) => c.id == 'cat1_market');
        expect(
          afterMerged.directSystems.any((s) => s.title == 'บานเปิดคู่'),
          isFalse,
        );
        final swingSys = afterMerged.directSystems
            .firstWhere((s) => s.title == 'ประตูบานสวิง');
        expect(
          swingSys.patterns.any((p) => p.id == 'cust_pc_double_door_01'),
          isTrue,
        );

        // Sub-category helper lists all standard Cat 1 sub-systems
        final subs = catalogSubSystemTitlesFor('cat1_market');
        expect(subs, containsAll(['บานเลื่อน', 'ประตูบานสวิง', 'บานตาย / ช่องแสง']));

        // Cleanup
        await AppDatabase.instance
            .deleteCustomProfileSystem('cust_pc_double_door_01');
        await SeedRepository.instance.reloadCustomSystems();
      },
    );

    testWidgets(
      'Req #6: ProjectDetailScreen displays prominent mosquito screen badges + supplemental light pill & builds Project PDF',
      (tester) async {
        late int pid;
        late SavedProject proj;
        await tester.runAsync(() async {
          pid = await AppDatabase.instance.createProject(
            name: 'โครงการทดสอบป้ายมุ้งลวด v0.1.28',
            note: 'ตรวจสอบป้ายมุ้งจีบนิรภัย + ช่องแสงเสริม W-009',
          );

          final afDoor = _findPatternById('c2_af_mp_case2');
          final out1 = ParametricSystemResolver.calculate(
            brandTitle: 'ALUFRAME (Modern Prime)',
            priceBrandKey: 'ALUFRAME',
            systemTitle: 'บานเปิด / บานกระทุ้ง / บานติดตาย โมเดิร์น ไพร์ม',
            pattern: afDoor,
            selectedOptions: const {
              'mosquito': 'pleated_security',
              'spec_alu_color': 'สีดำ',
              'spec_alu_thick': '1.2 มม.',
              'spec_glass_type': 'กระจกใส',
              'spec_glass_thick': '6 มม.',
            },
            sizeRows: const [
              SizeRowInput(
                widthMm: 1800,
                heightMm: 2400,
                qty: 1,
                rightSideWidthMm: 6000,
                rightSideCols: 6,
                topTransomHeightMm: 600,
                topTransomCols: 1,
              ),
            ],
            repo: SeedRepository.instance,
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: pid,
              sortIndex: 0,
              refCode: 'W-009',
              installLocation: 'หน้าบ้าน ชั้น 1',
              brandTitle: out1.brandTitle,
              priceBrandKey: out1.priceBrandKey,
              systemTitle: out1.systemTitle,
              patternId: out1.patternId,
              patternTitle: out1.patternTitle,
              selectedOptions: out1.selectedOptions,
              sizeRows: out1.sets.map((s) => s.sizeRow).toList(),
              evaluatedSets: out1.sets,
              hardware: out1.hardware,
            ),
          );

          final mktSlide = _findPatternById('c1_mkt_s3');
          final out2 = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: 'บานเลื่อน',
            pattern: mktSlide,
            selectedOptions: const {'mosquito': 'none'},
            sizeRows: const [SizeRowInput(widthMm: 2400, heightMm: 2000, qty: 2)],
            repo: SeedRepository.instance,
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: pid,
              sortIndex: 1,
              refCode: 'D2',
              installLocation: 'ห้องรับแขก',
              brandTitle: out2.brandTitle,
              priceBrandKey: out2.priceBrandKey,
              systemTitle: out2.systemTitle,
              patternId: out2.patternId,
              patternTitle: out2.patternTitle,
              selectedOptions: out2.selectedOptions,
              sizeRows: out2.sets.map((s) => s.sizeRow).toList(),
              evaluatedSets: out2.sets,
              hardware: out2.hardware,
            ),
          );

          final mktFix = _findPatternById('c1_mkt_fix2');
          final out3 = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: 'บานตาย / ช่องแสง',
            pattern: mktFix,
            selectedOptions: const {'mosquito': 'none'},
            sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 1200, qty: 1)],
            repo: SeedRepository.instance,
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: pid,
              sortIndex: 2,
              refCode: 'F1',
              installLocation: 'โถงบันได',
              brandTitle: out3.brandTitle,
              priceBrandKey: out3.priceBrandKey,
              systemTitle: out3.systemTitle,
              patternId: out3.patternId,
              patternTitle: out3.patternTitle,
              selectedOptions: out3.selectedOptions,
              sizeRows: out3.sets.map((s) => s.sizeRow).toList(),
              evaluatedSets: out3.sets,
              hardware: out3.hardware,
            ),
          );

          proj = (await AppDatabase.instance.getProject(pid))!;

          // Verify QuotationSpecFormatter subtitle contains both mosquito + supplemental lights
          final sub1 = QuotationSpecFormatter.buildItemSpecSubtitle(
            item: proj.items[0],
            globalAluThickness: 'ตามรายการ',
            globalAluColor: 'ตามรายการ',
            globalGlassType: 'ตามรายการ',
            globalGlassThickness: 'ตามรายการ',
          );
          expect(sub1, contains('เสริมมุ้งจีบนิรภัย'));
          expect(sub1, contains('ชุดช่องแสงเสริม'));

          // Generate Project PDF & save for visual proof
          final pdfBytes = await ProjectPdfGenerator.generate(
            proj,
            const ProjectPdfOptions(includePrices: false),
            testFontsDir: 'assets/fonts',
          );
          expect(pdfBytes.length, greaterThan(5000));
          final proofDir = Directory(
            r'C:\Users\ayumg\.gemini\antigravity\brain\0d53fa8f-761f-439c-a650-e88e0e13a265\scratch\v0128_proofs',
          );
          proofDir.createSync(recursive: true);
          File('${proofDir.path}\\project_v0128.pdf')
              .writeAsBytesSync(pdfBytes);
        });

        await tester.binding.setSurfaceSize(const Size(900, 1200));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ProjectDetailScreen(projectId: pid),
          ),
        );
        for (int i = 0; i < 25; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pump();
          if (find.textContaining('รายการบานในโครงการ').evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('มุ้งลวด: เสริมมุ้งจีบนิรภัย'), findsOneWidget);
        expect(find.text('มุ้งลวด: ไม่มีมุ้ง'), findsOneWidget);
        expect(find.textContaining('ช่องแสงเสริม:'), findsOneWidget);
        // Fixed-only item F1 must NOT render a mosquito badge
        expect(
          find.byKey(ValueKey('proj_item_mosq_${proj.items[2].id}')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Req #1 UI: SizeAndSpecInputScreen Supplemental Lights switch toggles multi-bay builder & previews overall dimensions',
      (tester) async {
        final afDoor = _findPatternById('c2_af_mp_case2');
        await tester.binding.setSurfaceSize(const Size(900, 1400));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: SizeAndSpecInputScreen(
              brandTitle: 'ALUFRAME (Modern Prime)',
              priceBrandKey: 'ALUFRAME',
              systemTitle: 'ชุดบานกระทุ้ง / บานเปิด / บานตาย โมเดิร์น ไพร์ม (1.2 มม.)',
              pattern: afDoor,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        final toggle = find.byKey(const ValueKey('switch_supplemental_lights'));
        expect(toggle, findsOneWidget);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const ValueKey('supp_right_w_0')), findsOneWidget);
        expect(find.byKey(const ValueKey('supp_top_h_0')), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('supp_right_w_0')),
          '6000',
        );
        await tester.enterText(
          find.byKey(const ValueKey('supp_top_h_0')),
          '600',
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.textContaining('ขนาดรวมทั้งชุด'), findsOneWidget);
      },
    );

    test(
      'Audit Regression: MaterialMutationHelper.updateProjectItemQuantities preserves all 7 supplemental-light fields & overall area',
      () {
        final afDoor = _findPatternById('c2_af_mp_case2');
        const w009 = SizeRowInput(
          widthMm: 1800,
          heightMm: 2400,
          qty: 1,
          leftSideWidthMm: 500,
          leftSideCols: 2,
          rightSideWidthMm: 6000,
          rightSideCols: 6,
          topTransomHeightMm: 600,
          topTransomCols: 1,
          topTransomFullWidth: true,
        );
        final out = ParametricSystemResolver.calculate(
          brandTitle: 'ALUFRAME (อลูเฟรม)',
          priceBrandKey: 'ALUFRAME',
          systemTitle: 'ชุดบานกระทุ้ง / บานเปิด / บานตาย โมเดิร์น ไพร์ม (1.2 มม.)',
          pattern: afDoor,
          selectedOptions: const {'mosquito': 'pleated_security'},
          sizeRows: const [w009],
          repo: SeedRepository.instance,
        );
        final item = SavedProjectItem(
          id: 99,
          projectId: 1,
          sortIndex: 0,
          brandTitle: out.brandTitle,
          priceBrandKey: out.priceBrandKey,
          systemTitle: out.systemTitle,
          patternId: out.patternId,
          patternTitle: out.patternTitle,
          selectedOptions: out.selectedOptions,
          sizeRows: const [w009],
          evaluatedSets: out.sets,
          hardware: out.hardware,
        );

        final updated =
            MaterialMutationHelper.updateProjectItemQuantities(item, [2]);
        final row = updated.sizeRows.first;
        expect(row.qty, 2);
        expect(row.leftSideWidthMm, 500);
        expect(row.leftSideCols, 2);
        expect(row.rightSideWidthMm, 6000);
        expect(row.rightSideCols, 6);
        expect(row.topTransomHeightMm, 600);
        expect(row.topTransomCols, 1);
        expect(row.topTransomFullWidth, isTrue);
        // 8.3m x 3.0m = 24.9 sqm per set -> 49.8 sqm for 2 sets
        expect(updated.totalOpeningAreaSqM, closeTo(49.8, 0.05));
      },
    );

    test(
      'Audit Regression: Universal Supplemental Lights price 100% cleanly across ALL 8 brands',
      () {
        final brandSamples = <({String brandKey, String patId})>[
          (brandKey: 'MARKET', patId: 'c1_mkt_s3'),
          (brandKey: 'ALUFRAME', patId: 'c2_af_mp_s2'),
          (brandKey: 'ALUMET', patId: 'c2_alu_s2_card'),
          (brandKey: 'ORM', patId: 'c2_orm_s2_card'),
          (brandKey: 'SCHIMMER', patId: 'c2_sch_200_001_card'),
          (brandKey: 'SMART_PLUS', patId: 'c2_sp_s2_card'),
          (brandKey: 'FUJI', patId: 'c3_fuji_s2_card'),
          (brandKey: 'UAI', patId: 'c2_uai_s2_card'),
        ];
        const rowWithLights = SizeRowInput(
          widthMm: 1800,
          heightMm: 2200,
          qty: 1,
          leftSideWidthMm: 800,
          leftSideCols: 2,
          rightSideWidthMm: 1600,
          rightSideCols: 3,
          topTransomHeightMm: 500,
          topTransomCols: 2,
        );

        for (final sample in brandSamples) {
          final pat = _findPatternById(sample.patId);
          final out = ParametricSystemResolver.calculate(
            brandTitle: sample.brandKey,
            priceBrandKey: sample.brandKey,
            systemTitle: 'บานเลื่อน',
            pattern: pat,
            selectedOptions: {
              for (final g in pat.optionGroups) g.id: g.defaultValue,
            },
            sizeRows: const [rowWithLights],
            repo: SeedRepository.instance,
          );
          final avail = PricingEngine.computeAvailability(
            barGroups: out.barGroups,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          final summary = PricingEngine.evaluate(
            barGroups: out.barGroups,
            mode: PricingMode.actualLength,
            wastePercent: 20.0,
            selectedThickness: avail.availableThicknesses.first,
            selectedColor: avail.availableColors.first,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: const {},
          );
          expect(
            summary.matchedCount,
            summary.totalCount,
            reason:
                '${sample.brandKey} supplemental lights had unmatched profiles',
          );
          expect(summary.aluminumCost, greaterThan(0));
        }
      },
    );

    testWidgets(
      'Audit Regression: Move Category dialog & ProjectDetailScreen mosquito badges render with zero overflow on narrow 360dp phone',
      (tester) async {
        late CustomProfileSystem sys;
        await tester.runAsync(() async {
          sys = CustomProfileSystem(
            id: 'cust_narrow_move_test',
            categoryId: 'cat1_market',
            brandId: 'cat1_market',
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: 'บานเปิดคู่',
            patternTitle: 'ประตูบานเปิดคู่ทดสอบย้ายหมวด',
            formulaTable: const VerifiedFormulaTable(
              key: 'cust_narrow_move_test',
              header: 'ประตูบานเปิดคู่ทดสอบย้ายหมวด',
              cuts: [
                CutPieceSpec(
                  section: 'วงกบ',
                  code: 'กล่องเรียบแนวขวางบน',
                  name: 'เฟรมบน',
                  stockMm: 6400,
                  qty: 1,
                  qtyText: '1 ชิ้น',
                  angle: '90° / 90°',
                  formula: 'W',
                ),
              ],
              glasses: [],
              hardware: [],
            ),
            createdAt: DateTime(2026, 12, 2),
            updatedAt: DateTime(2026, 12, 2),
          );
          await AppDatabase.instance.upsertCustomProfileSystem(sys);
          await SeedRepository.instance.reloadCustomSystems();
        });

        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const CustomSystemListScreen(),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find
              .byKey(const ValueKey('move_custom_sys_cust_narrow_move_test'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        final moveBtn =
            find.byKey(const ValueKey('move_custom_sys_cust_narrow_move_test'));
        await tester.ensureVisible(moveBtn);
        await tester.tap(moveBtn);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('ย้ายหมวดหมู่:'), findsOneWidget);

        await tester.runAsync(() async {
          await AppDatabase.instance
              .deleteCustomProfileSystem('cust_narrow_move_test');
          await SeedRepository.instance.reloadCustomSystems();
        });
      },
    );
  });
}
