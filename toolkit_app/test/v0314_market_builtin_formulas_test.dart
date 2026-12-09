import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';

void main() {
  setUpAll(() async {
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
  });

  List<(SubSystemDef, PatternCardDef)> collectAllMarketPatterns() {
    final cat1 = CatalogDefinitions.categories
        .firstWhere((c) => c.id == 'cat1_market');
    final out = <(SubSystemDef, PatternCardDef)>[];
    void walk(SubSystemDef sys) {
      for (final p in sys.patterns) {
        if (p.enabled) out.add((sys, p));
      }
      for (final sub in sys.subTabs) {
        walk(sub);
      }
    }

    for (final sys in cat1.directSystems) {
      walk(sys);
    }
    return out;
  }

  group('v0.3.14 Built-in Market (ชุดตลาด 59 แบบ) Formula Precision Suite', () {
    test('All 59 built-in cat1_market patterns evaluate positive cuts, valid glass, and 100% MARKET SKU pricing across all frame/usage modes', () {
      final allMarket = collectAllMarketPatterns();
      expect(allMarket.length, 59);

      final catalogPrices = SeedRepository.instance.allCatalogPrices;

      for (final (sys, pat) in allMarket) {
        final hasSlidingOpts =
            pat.optionGroups.any((g) => g.id == 'frame_mode');
        final optionVariants = <Map<String, String>>[];
        if (hasSlidingOpts) {
          for (final fm in const ['plain', 'box_frame', 'smooth_box']) {
            for (final ut in const ['window', 'door', 'ext_door']) {
              optionVariants.add({
                for (final g in pat.optionGroups) g.id: g.defaultValue,
                'frame_mode': fm,
                'usage_type': ut,
              });
            }
          }
        } else {
          optionVariants.add({
            for (final g in pat.optionGroups) g.id: g.defaultValue,
          });
        }

        for (final opts in optionVariants) {
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: sys.title,
            pattern: pat,
            selectedOptions: opts,
            sizeRows: const [
              SizeRowInput(widthMm: 3600, heightMm: 2400, auxMm: 1900, qty: 1),
            ],
            repo: SeedRepository.instance,
          );

          expect(
            out.sets.first.cuts,
            isNotEmpty,
            reason: '${pat.id} ($opts) emitted 0 cuts',
          );
          for (final c in out.sets.first.cuts) {
            if (!c.isSiteMeasured) {
              expect(
                c.lengthMm ?? 0,
                greaterThan(50.0),
                reason:
                    '${pat.id} ($opts) cut ${c.code} (${c.name}) invalid length: ${c.lengthMm}',
              );
            }
          }

          if (pat.id == 'c1_mkt_swg_16') {
            expect(out.sets.first.glasses, isEmpty);
          } else {
            expect(
              out.sets.first.glasses,
              isNotEmpty,
              reason: '${pat.id} ($opts) emitted 0 glass panels',
            );
            for (final g in out.sets.first.glasses) {
              expect(g.siteCut, isFalse, reason: '${pat.id} glass siteCut');
              expect(
                g.widthMm ?? 0,
                greaterThan(100.0),
                reason: '${pat.id} ($opts) bad glass W on ${g.name}: ${g.widthMm}',
              );
              expect(
                g.heightMm ?? 0,
                greaterThan(100.0),
                reason: '${pat.id} ($opts) bad glass H on ${g.name}: ${g.heightMm}',
              );
            }
          }

          expect(
            out.hardware,
            isNotEmpty,
            reason: '${pat.id} ($opts) emitted 0 hardware',
          );

          final avail = PricingEngine.computeAvailability(
            barGroups: out.barGroups,
            ormCatalog: catalogPrices,
            customOverrides: const {},
          );
          final pricing = PricingEngine.evaluate(
            barGroups: out.barGroups,
            mode: PricingMode.actualLength,
            wastePercent: 20.0,
            selectedThickness: avail.availableThicknesses.first,
            selectedColor: avail.availableColors.first,
            ormCatalog: catalogPrices,
            customOverrides: const {},
          );
          expect(
            pricing.matchedCount,
            pricing.totalCount,
            reason: '${pat.id} ($opts) has unpriced MARKET profile SKU',
          );
          expect(pricing.aluminumCost, greaterThan(0));
        }
      }
    });

    test('All 20 Market Sliding patterns enforce glassW == sashRailW + 15 mm across plain/box_frame/smooth_box and exact 3-panel stile counts', () {
      final allMarket = collectAllMarketPatterns();
      final sliding =
          allMarket.where((e) => e.$1.id == 'c1_sys_sliding').toList();
      expect(sliding.length, 20);

      for (final (sys, pat) in sliding) {
        for (final fm in const ['plain', 'box_frame', 'smooth_box']) {
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: sys.title,
            pattern: pat,
            selectedOptions: {
              'frame_mode': fm,
              'usage_type': 'window',
              'bumper_rubber': 'round',
            },
            sizeRows: const [
              SizeRowInput(widthMm: 3000, heightMm: 2300, auxMm: 1850, qty: 1),
            ],
            repo: SeedRepository.instance,
          );

          final cuts = out.sets.first.cuts;
          final rail = cuts.firstWhere((c) => c.code == 'กรอบบานขวางบน');
          final stile = cuts.firstWhere((c) => c.code == 'เสากุญแจ');
          final slideGlass = out.sets.first.glasses.firstWhere(
            (g) => g.name.contains('กระจกบานเลื่อน'),
          );

          // Glass must enter left + right stile pockets (+7.5 mm each = +15 mm)
          expect(
            slideGlass.widthMm!,
            closeTo(rail.lengthMm! + 15.0, 0.25),
            reason: '${pat.id} ($fm) glassW=${slideGlass.widthMm} vs rail=${rail.lengthMm}',
          );
          expect(
            slideGlass.heightMm!,
            lessThan(stile.lengthMm! - 70.0),
            reason: '${pat.id} ($fm) glassH=${slideGlass.heightMm} vs stile=${stile.lengthMm}',
          );
        }
      }

      // c1_mkt_s2_top plain uses (W - 153) / 2, while c1_mkt_1s1f_top plain uses (W - 133) / 2
      final s2Top = CatalogDefinitions.findPatternById('c1_mkt_s2_top')!.pattern;
      final s1fTop =
          CatalogDefinitions.findPatternById('c1_mkt_1s1f_top')!.pattern;
      final outS2Top = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s2Top,
        selectedOptions: const {'frame_mode': 'plain', 'usage_type': 'window'},
        sizeRows: const [
          SizeRowInput(widthMm: 2000, heightMm: 2500, auxMm: 2000, qty: 1),
        ],
      );
      final out1s1fTop = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s1fTop,
        selectedOptions: const {'frame_mode': 'plain', 'usage_type': 'window'},
        sizeRows: const [
          SizeRowInput(widthMm: 2000, heightMm: 2500, auxMm: 2000, qty: 1),
        ],
      );
      expect(
        outS2Top.sets.first.cuts
            .firstWhere((c) => c.code == 'กรอบบานขวางบน')
            .lengthMm,
        closeTo((2000 - 153) / 2, 0.01),
      );
      expect(
        out1s1fTop.sets.first.cuts
            .firstWhere((c) => c.code == 'กรอบบานขวางบน')
            .lengthMm,
        closeTo((2000 - 133) / 2, 0.01),
      );

      // Exact stile counts on 3-panel moving vs 1-fixed-2-sliding
      final s3Top3 =
          CatalogDefinitions.findPatternById('c1_mkt_s3_top3')!.pattern;
      final outS3 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s3Top3,
        selectedOptions: const {'frame_mode': 'plain'},
        sizeRows: const [
          SizeRowInput(widthMm: 2400, heightMm: 2400, auxMm: 1900, qty: 1),
        ],
      );
      expect(
        outS3.sets.first.cuts.firstWhere((c) => c.code == 'เสากุญแจ').qtyPerSet,
        2,
      );
      expect(
        outS3.sets.first.cuts.firstWhere((c) => c.code == 'เสาเกี่ยว').qtyPerSet,
        4,
      );

      final s31f2s =
          CatalogDefinitions.findPatternById('c1_mkt_s3_1f2s')!.pattern;
      final out1f2s = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s31f2s,
        selectedOptions: const {'frame_mode': 'plain'},
        sizeRows: const [SizeRowInput(widthMm: 2400, heightMm: 2000, qty: 1)],
      );
      expect(
        out1f2s.sets.first.cuts.firstWhere((c) => c.code == 'เสากุญแจ').qtyPerSet,
        1,
      );
      expect(
        out1f2s.sets.first.cuts.firstWhere((c) => c.code == 'เสาเกี่ยว').qtyPerSet,
        4,
      );
      expect(
        out1f2s.sets.first.cuts.firstWhere((c) => c.code == 'เสาตาย').qtyPerSet,
        1,
      );
    });

    test('Swing double doors, multi-bay storefront swing sum==W, half-louver parentheses, Union glass, and MARKET supplemental lights are exact', () {
      // 0. Single swing door c1_pat_swing1 = W - 205 rail, W - 220 x H - 200 glass
      final sw1Pat = CatalogDefinitions.findPatternById('c1_pat_swing1')!.pattern;
      final outSw1 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: sw1Pat,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 900, heightMm: 2000, qty: 1)],
      );
      expect(
        outSw1.sets.first.cuts
            .firstWhere((c) => c.code == 'ขวางบนบานสวิง')
            .lengthMm,
        closeTo(695.0, 0.01),
      );
      expect(outSw1.sets.first.glasses.single.name, contains('สวิงเดี่ยว'));
      expect(outSw1.sets.first.glasses.single.widthMm, closeTo(680.0, 0.01));
      expect(outSw1.sets.first.glasses.single.heightMm, closeTo(1800.0, 0.01));

      // 1. Double swing door rail = (1800 - 314) / 2 = 743 mm, glass = 730 mm
      for (final pid in const [
        'c1_pat_swing2',
        'c1_mkt_swg_06',
        'c1_mkt_swg_08',
        'c1_mkt_swg_14',
        'c1_mkt_swg_22',
      ]) {
        final pat = CatalogDefinitions.findPatternById(pid)!.pattern;
        final out = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูบานสวิง',
          pattern: pat,
          selectedOptions: const {},
          sizeRows: const [
            SizeRowInput(widthMm: 1800, heightMm: 2400, auxMm: 2050, qty: 1),
          ],
        );
        final topRail = out.sets.first.cuts
            .firstWhere((c) => c.code == 'ขวางบนบานสวิง');
        expect(topRail.qtyPerSet, 2, reason: pid);
        expect(topRail.lengthMm, closeTo(743.0, 0.01), reason: pid);
        final doorGlass = out.sets.first.glasses
            .firstWhere((g) => g.name.contains('สวิง'));
        expect(doorGlass.widthMm, closeTo(730.0, 0.01), reason: pid);
      }

      // 2. Multi-bay swing storefront width conservation: posts + doorClearW + fixedBays * fixedClearW == W
      for (final pid in const [
        'c1_mkt_swg_01',
        'c1_mkt_swg_02',
        'c1_mkt_swg_04',
        'c1_mkt_swg_05',
        'c1_mkt_swg_07',
        'c1_mkt_swg_09',
        'c1_mkt_swg_12',
        'c1_mkt_swg_19',
        'c1_mkt_swg_20',
      ]) {
        final pat = CatalogDefinitions.findPatternById(pid)!.pattern;
        const totalW = 4200.0;
        final out = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูบานสวิง',
          pattern: pat,
          selectedOptions: const {},
          sizeRows: const [
            SizeRowInput(widthMm: totalW, heightMm: 2500, auxMm: 2050, qty: 1),
          ],
        );
        final cuts = out.sets.first.cuts;
        final outerJambs = cuts
            .firstWhere((c) => c.code == 'เสาวงกบ (กล่องเรียบ)')
            .qtyPerSet;
        final innerPosts = cuts
            .firstWhere((c) => c.code == 'กล่องเรียบแนวตั้ง')
            .qtyPerSet;
        final doorHeaderCover = cuts
            .firstWhere((c) => c.name == 'ฝาตบแบ็คสั้นวงกบบน')
            .lengthMm!;
        final isDoubleDoor =
            pid == 'c1_mkt_swg_07' || pid == 'c1_mkt_swg_09' || pid == 'c1_mkt_swg_19';
        if (isDoubleDoor) {
          expect(
            cuts.any((c) => c.code == 'ธรณีสวิง (วงกบล่าง)'),
            isFalse,
            reason: '$pid double swing entrance omits floor threshold',
          );
        } else {
          expect(
            cuts.firstWhere((c) => c.code == 'ธรณีสวิง (วงกบล่าง)').lengthMm,
            closeTo(doorHeaderCover, 0.01),
            reason: '$pid single swing threshold matches doorClearW',
          );
        }
        final fixedSill = cuts
            .firstWhere((c) => c.code == 'กล่องเรียบแนวขวางล่าง');
        final reconstructedW = (outerJambs + innerPosts) * 45.0 +
            doorHeaderCover +
            fixedSill.qtyPerSet * fixedSill.lengthMm!;
        expect(
          reconstructedW,
          closeTo(totalW, 0.01),
          reason: '$pid width sum mismatch: $reconstructedW vs $totalW',
        );
      }

      // 3. Half-louver glass height parentheses on swing & framed auto-door
      final swg13 = CatalogDefinitions.findPatternById('c1_mkt_swg_13')!.pattern;
      final outSwg13 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: swg13,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 900, heightMm: 2000, qty: 1)],
      );
      // ((2000 - 64) * 0.55) - 70 = 994.8 mm (must be ~1m half-door, NOT ~1.9m!)
      expect(outSwg13.sets.first.glasses.first.heightMm, closeTo(994.8, 0.1));

      final auto01 =
          CatalogDefinitions.findPatternById('c1_mkt_auto_01')!.pattern;
      final outAuto01 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูออโต้แบบมีเฟรม',
        pattern: auto01,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2200, qty: 1)],
      );
      // Rail = (2000 - 120) / 2 = 940 mm; half-glass H = ((2200 - 65) * 0.62) - 70 = 1253.7 mm
      expect(
        outAuto01.sets.first.cuts
            .firstWhere((c) => c.code == 'ขวางบน / ขวางล่าง')
            .lengthMm,
        closeTo(940.0, 0.01),
      );
      expect(outAuto01.sets.first.glasses.first.heightMm, closeTo(1253.7, 0.1));

      // 4. Union glass auto-calculates W - 181 x H - 181
      final unionCase =
          CatalogDefinitions.findPatternById('c1_pat_union_case1')!.pattern;
      final outUnion = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเปิด / บานกระทุ้ง ยูเนี่ยน',
        pattern: unionCase,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 600, heightMm: 1100, qty: 1)],
      );
      expect(outUnion.sets.first.glasses.first.widthMm, closeTo(419.0, 0.01));
      expect(outUnion.sets.first.glasses.first.heightMm, closeTo(919.0, 0.01));

      // 5. MARKET supplemental lights match c1_mkt_fix2 90-deg butt box deductions
      final swg1 = CatalogDefinitions.findPatternById('c1_pat_swing1')!.pattern;
      final outSupp = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: swg1,
        selectedOptions: const {},
        sizeRows: const [
          SizeRowInput(
            widthMm: 900,
            heightMm: 2000,
            qty: 1,
            leftSideWidthMm: 1000,
            leftSideCols: 2,
          ),
        ],
      );
      final suppHoriz = outSupp.sets.first.cuts.firstWhere(
        (c) => c.section.contains('ช่องแสงซ้าย') && c.code == 'กล่องเรียบแนวขวางบน',
      );
      final suppGlass = outSupp.sets.first.glasses.firstWhere(
        (g) => g.name.contains('ช่องแสงซ้าย'),
      );
      expect(suppHoriz.lengthMm, closeTo(910.0, 0.01)); // 1000 - 90
      expect(suppGlass.widthMm, closeTo((1000 - 90 - 45) / 2 - 6, 0.01));
      expect(suppGlass.heightMm, closeTo(2000 - 90 - 6, 0.01));
    });

    test('Web public/data/formula-studio-builtins.json matches ParametricSystemResolver 100% across all 59 Market patterns', () {
      final webFile = File('../public/data/formula-studio-builtins.json');
      expect(webFile.existsSync(), isTrue);
      final webJson =
          jsonDecode(webFile.readAsStringSync()) as Map<String, dynamic>;
      final patterns = (webJson['patterns'] as List).cast<Map<String, dynamic>>();
      final tables = (webJson['tables'] as Map<String, dynamic>);

      final allMarket = collectAllMarketPatterns();
      for (final (_, pat) in allMarket) {
        final webPat = patterns.firstWhere((p) => p['id'] == pat.id);
        final webTbl = tables[webPat['tableRef']] as Map<String, dynamic>;
        final resolved = ParametricSystemResolver.resolveFormulaTable(
          pattern: pat,
          selectedOptions: {
            for (final g in pat.optionGroups) g.id: g.defaultValue,
          },
          seed: SeedRepository.instance,
        );
        final webCuts = (webTbl['cuts'] as List).cast<Map<String, dynamic>>();
        final webGlasses =
            (webTbl['glasses'] as List).cast<Map<String, dynamic>>();
        expect(webCuts.length, resolved.cuts.length, reason: pat.id);
        for (int i = 0; i < resolved.cuts.length; i++) {
          expect(webCuts[i]['code'], resolved.cuts[i].code, reason: pat.id);
          expect(webCuts[i]['formula'], resolved.cuts[i].formula, reason: pat.id);
          expect(webCuts[i]['qty'], resolved.cuts[i].qty, reason: pat.id);
        }
        expect(webGlasses.length, resolved.glasses.length, reason: pat.id);
        for (int i = 0; i < resolved.glasses.length; i++) {
          expect(
            webGlasses[i]['wFormula'],
            resolved.glasses[i].wFormula,
            reason: pat.id,
          );
          expect(
            webGlasses[i]['hFormula'],
            resolved.glasses[i].hFormula,
            reason: pat.id,
          );
        }
      }
    });
  });
}
