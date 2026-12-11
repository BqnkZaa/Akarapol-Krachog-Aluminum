import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/formula_evaluator.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final memDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(memDb);
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
    AluproImageRegistry.instance
        .syncHardwareCatalogImages(SeedRepository.instance.hardwareRates);
  });

  group('v0.3.15 Deep Adversarial Re-Audit Fixes for All 59 Market Built-ins', () {
    test('1. Framed Auto-Doors (c1_mkt_auto_01..07) & c1_pat_hang2 cut glass +15 mm wider than rail (never narrower!)', () {
      for (final pid in const [
        'c1_mkt_auto_01',
        'c1_mkt_auto_02',
        'c1_mkt_auto_03',
        'c1_mkt_auto_04',
        'c1_mkt_auto_05',
        'c1_mkt_auto_06',
        'c1_mkt_auto_07',
        'c1_pat_hang2',
      ]) {
        final pat = CatalogDefinitions.findPatternById(pid)!.pattern;
        final out = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'บานเลื่อนรางแขวน / ออโต้',
          pattern: pat,
          selectedOptions: const {},
          sizeRows: const [
            SizeRowInput(widthMm: 3600, heightMm: 2500, auxMm: 2100, qty: 1),
          ],
        );
        final rail = out.sets.first.cuts
            .firstWhere((c) => c.code == 'ขวางบน / ขวางล่าง')
            .lengthMm!;
        final doorGlass = out.sets.first.glasses.first.widthMm!;
        expect(
          doorGlass,
          closeTo(rail + 15.0, 0.01),
          reason: '$pid door glass ($doorGlass) must be rail ($rail) + 15 mm',
        );
        // Surface-mounted auto-door tracks split into 2 x W pieces so W=3600 never exceeds 6400 mm bar
        if (pid.startsWith('c1_mkt_auto_')) {
          final track = out.sets.first.cuts
              .firstWhere((c) => c.code == 'รางแขวนบน (รางแขวนใหญ่)');
          expect(track.lengthMm!, lessThanOrEqualTo(6360.0));
          expect(
            out.hardware.any((h) => h.code == 'GEN-SIL-01'),
            isTrue,
            reason: '$pid includes silicone sealant',
          );
        }
      }
    });

    test('2. c1_pat_s2_alt smooth_box emits complete sliding hardware & mosquito never wipes out swing/hang base hardware', () {
      final s2 = CatalogDefinitions.findPatternById('c1_pat_s2_alt')!.pattern;
      final outSmoothExt = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s2,
        selectedOptions: const {
          'frame_mode': 'smooth_box',
          'usage_type': 'ext_door',
          'bumper_rubber': 'square',
          'mosquito': 'fiber',
        },
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2100, qty: 1)],
      );
      expect(
        outSmoothExt.hardware.any((h) => h.code == 'MKT-SL-RLR' && h.numericQty == 4),
        isTrue,
      );
      expect(
        outSmoothExt.hardware.any((h) => h.code == 'MKT-SL-KEY' && h.numericQty == 1),
        isTrue,
      );
      expect(
        outSmoothExt.hardware.any((h) => h.code == 'MKT-SL-LCK' && h.numericQty == 1),
        isTrue,
      );
      expect(
        outSmoothExt.hardware
            .any((h) => h.code == 'MKT-SL-BMP-SQ' && h.numericQty == 4),
        isTrue,
      );
      expect(
        outSmoothExt.hardware.any((h) => h.code == 'MS-MESH-FIBER'),
        isTrue,
      );
      // Floor-standing smooth_box door omits bottom กล่องเรียบแนวขวางล่าง tripping hazard
      expect(
        outSmoothExt.sets.first.cuts.any((c) => c.code == 'กล่องเรียบแนวขวางล่าง'),
        isFalse,
      );

      for (final pid in const [
        'c1_pat_swing1',
        'c1_pat_swing2',
        'c1_pat_hang1',
        'c1_pat_hang2',
      ]) {
        final pat = CatalogDefinitions.findPatternById(pid)!.pattern;
        for (final mosq in const ['fiber', 'pleated', 'security', 'pleated_security']) {
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: 'ประตู',
            pattern: pat,
            selectedOptions: {'mosquito': mosq},
            sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 1)],
          );
          if (pid.contains('swing')) {
            expect(
              out.hardware.any((h) => h.code == 'MKT-SW-CLS'),
              isTrue,
              reason: '$pid with mosquito=$mosq must retain floor spring closer',
            );
            expect(
              out.hardware.any((h) => h.code == 'MKT-SW-LCK'),
              isTrue,
              reason: '$pid with mosquito=$mosq must retain swing lock',
            );
          } else {
            expect(
              out.hardware.any((h) => h.code == 'MKT-HG-RLR'),
              isTrue,
              reason: '$pid with mosquito=$mosq must retain hanging rollers',
            );
            expect(
              out.hardware.any((h) => h.code == 'MKT-HG-LCK'),
              isTrue,
              reason: '$pid with mosquito=$mosq must retain hanging lock',
            );
          }
        }
      }
    });

    test('3. Hardware accuracy: Union hinge 1 คู่ (no 2x overcharge), 4-panel dummy lock, 1f2s 1 lock, exact bumper counts', () {
      final unionPat =
          CatalogDefinitions.findPatternById('c1_pat_union_case1')!.pattern;
      final outUnion = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเปิดยูเนี่ยน',
        pattern: unionPat,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 600, heightMm: 1100, qty: 1)],
      );
      final unionPrice = PricingEngine.evaluate(
        barGroups: outUnion.barGroups,
        mode: PricingMode.actualLength,
        wastePercent: 10.0,
        selectedThickness: '1.2 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glasses: outUnion.sets.expand((s) => s.glasses).toList(),
        includeGlass: true,
        glassRatePerSqM: 550.0,
        hardware: outUnion.hardware,
        includeHardware: true,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: const {},
      );
      final hngLine = unionPrice.hardwareLines
          .firstWhere((l) => l.item.code == 'MKT-UN-HNG');
      expect(hngLine.item.numericQty, 1);
      expect(hngLine.lineCost, 145.0); // 1 pair = 145 Baht (NOT 290 Baht!)

      // 4-panel center-opening has 1 active lock + 1 dummy lock + 2 round bumpers (4 square)
      final s4Top = CatalogDefinitions.findPatternById('c1_mkt_s4_top')!.pattern;
      final outS4 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s4Top,
        selectedOptions: const {'bumper_rubber': 'round'},
        sizeRows: const [
          SizeRowInput(widthMm: 3200, heightMm: 2400, auxMm: 2000, qty: 1),
        ],
      );
      expect(
        outS4.hardware.firstWhere((h) => h.code == 'MKT-SL-LCK').numericQty,
        1,
      );
      expect(
        outS4.hardware.firstWhere((h) => h.code == 'MKT-SL-DMY').numericQty,
        1,
      );
      expect(
        outS4.hardware.firstWhere((h) => h.code == 'MKT-SL-BMP').numericQty,
        2,
      );

      // 1f2s has only 1 lock stile => 1 lock handle
      final s31f2s =
          CatalogDefinitions.findPatternById('c1_mkt_s3_1f2s')!.pattern;
      final out1f2s = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s31f2s,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 2400, heightMm: 1500, qty: 1)],
      );
      expect(
        out1f2s.hardware.firstWhere((h) => h.code == 'MKT-SL-LCK').numericQty,
        1,
      );
    });

    test('4. Swing & Combo carpentry fixes: swg_08 2-pane split glass, swg_17 half-height beads, swg_07 aligned top bays, s4_2a_tb 16 beads', () {
      // swg_08: 2 doors x 2 panes = 4 glass sheets + 8 vertical + 8 horizontal swing beads
      final swg08 = CatalogDefinitions.findPatternById('c1_mkt_swg_08')!.pattern;
      final out08 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: swg08,
        selectedOptions: const {},
        sizeRows: const [
          SizeRowInput(widthMm: 1800, heightMm: 2500, auxMm: 2050, qty: 1),
        ],
      );
      final doorGlass08 = out08.sets.first.glasses
          .firstWhere((g) => g.name.contains('ประตูสวิง'));
      expect(doorGlass08.totalPanels, 4);
      // 3031 ขวางบนประตูสวิง (อกไก่กลาง) is 51.0 mm + 5.0 mm rubber clearance = 56.0 mm
      expect(doorGlass08.heightMm, closeTo((1850.0 - 56.0) / 2.0, 0.01));

      // c1_mkt_s4_top & c1_mkt_s4_bot match mkt_sld_4_top4.jpg / mkt_sld_4_bot4.jpg (4 transom bays + 3 mullions)
      for (final pid in const ['c1_mkt_s4_top', 'c1_mkt_s4_bot']) {
        final s4Pat = CatalogDefinitions.findPatternById(pid)!.pattern;
        final outS4T = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'บานเลื่อน',
          pattern: s4Pat,
          selectedOptions: const {'frame_mode': 'plain'},
          sizeRows: const [
            SizeRowInput(widthMm: 3200, heightMm: 2400, auxMm: 1900, qty: 1),
          ],
        );
        final mullions = outS4T.sets.first.cuts
            .firstWhere((c) => c.code == 'กล่อง 1.6 นิ้ว ตั้ง / เสาข้างวงกบ');
        expect(mullions.qtyPerSet, 3, reason: '$pid has 3 transom mullions');
        expect(mullions.lengthMm, closeTo(410.0, 0.01));
        final transGlass = outS4T.sets.first.glasses
            .firstWhere((g) => g.name.contains('4 ช่อง'));
        expect(transGlass.totalPanels, 4, reason: '$pid emits 4 transom glass panes');
        expect(transGlass.widthMm, closeTo((3200.0 - 249.0) / 4.0, 0.01));
        expect(transGlass.heightMm, closeTo(404.0, 0.01));
      }

      // Authentic ALUMET Mini Catalogue Ver.2020 CAD asset mappings (3013, 3067, 3060, iO-0208)
      expect(
        AluproImageRegistry.instance.resolveProfileAsset(
          code: 'กล่องเรียบแนวตั้ง',
          brandKey: 'MARKET',
        ),
        'assets/profiles/alu_mkt_3013.png',
      );
      expect(
        AluproImageRegistry.instance.resolveProfileAsset(
          code: 'ธรณีสวิง (วงกบล่าง)',
          brandKey: 'MARKET',
        ),
        'assets/profiles/alu_mkt_3067.png',
      );
      expect(
        AluproImageRegistry.instance.resolveProfileAsset(
          code: 'รางแขวนบน (กล่องรางแขวน)',
          brandKey: 'MARKET',
        ),
        'assets/profiles/alu_mkt_3060.png',
      );
      expect(
        AluproImageRegistry.instance.resolveHardwareAsset(
          code: 'MKT-LOUV-SET',
          name: 'ชุดใบเกล็ด / แผ่นลูกฟักอลูมิเนียมชุดตลาด',
        ),
        'assets/profiles/alu_io_0208.png',
      );

      // swg_17: side fixed vertical bead matches upper glass + 6 mm
      final swg17 = CatalogDefinitions.findPatternById('c1_mkt_swg_17')!.pattern;
      final out17 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: swg17,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 2700, heightMm: 2000, qty: 1)],
      );
      final sideVertBead = out17.sets.first.cuts
          .firstWhere((c) => c.name.contains('คิ้วกระจกช่องแสงข้าง (แนวตั้ง)'));
      final sideGlass17 = out17.sets.first.glasses
          .firstWhere((g) => g.name.contains('ช่องแสงข้าง'));
      expect(sideVertBead.lengthMm, closeTo(sideGlass17.heightMm! + 6.0, 0.01));

      // swg_07: outer 2 top transom bays align 1:1 with side fixed bays
      final swg07 = CatalogDefinitions.findPatternById('c1_mkt_swg_07')!.pattern;
      final out07 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'ประตูบานสวิง',
        pattern: swg07,
        selectedOptions: const {},
        sizeRows: const [
          SizeRowInput(widthMm: 3600, heightMm: 2500, auxMm: 2050, qty: 1),
        ],
      );
      final sideGlass07 = out07.sets.first.glasses
          .firstWhere((g) => g.name.contains('ช่องแสงข้าง'));
      final outerTopGlass07 = out07.sets.first.glasses
          .firstWhere((g) => g.name.contains('ริมซ้าย-ขวา'));
      expect(outerTopGlass07.widthMm, closeTo(sideGlass07.widthMm!, 0.01));

      // s4_2a_tb: emits 16 pieces (8 vert + 8 horiz) of ฝาแบ็คสั้น for the 4 side top/bottom lights
      final s42a =
          CatalogDefinitions.findPatternById('c1_mkt_s4_2a_tb')!.pattern;
      final outS42a = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s42a,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 4200, heightMm: 1800, qty: 1)],
      );
      final sideBeadCount = outS42a.sets.first.cuts
          .where((c) => c.section == 'คิ้วกระจกช่องแสงฝั่งบานกระทุ้ง')
          .fold<int>(0, (s, c) => s + c.totalQty);
      expect(sideBeadCount, 16);
    });

    test('5. Mosquito clear-opening & 4-panel /4 math, H1 safety clamp, BinPacker กล่องเรียบ bar sharing, and 100% asset resolution', () {
      // 4-panel center-opening mosquito panel width is ~W/4, NOT ~W/2!
      final s4 = CatalogDefinitions.findPatternById('c1_pat_s4_ctr')!.pattern;
      final outS4Mosq = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s4,
        selectedOptions: const {
          'frame_mode': 'smooth_box',
          'mosquito': 'fiber',
        },
        sizeRows: const [SizeRowInput(widthMm: 3200, heightMm: 1500, qty: 1)],
      );
      final mosqHoriz = outS4Mosq.sets.first.cuts
          .firstWhere((c) => c.code == 'MS-FIBER-F' && c.name.contains('แนวนอน'));
      final mosqVert = outS4Mosq.sets.first.cuts
          .firstWhere((c) => c.code == 'MS-FIBER-F' && c.name.contains('แนวตั้ง'));
      expect(mosqHoriz.lengthMm!, lessThan(800.0)); // (3200 - 185) / 4 = 753.75 mm
      expect(mosqVert.lengthMm!, lessThan(1409.0)); // fits inside 1500 - 91 = 1409 mm opening!

      // H1 safety clamp prevents negative cuts/glass when user enters H1 >= H - 50
      final s2Top = CatalogDefinitions.findPatternById('c1_mkt_s2_top')!.pattern;
      final outClamped = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานเลื่อน',
        pattern: s2Top,
        selectedOptions: const {},
        sizeRows: const [
          SizeRowInput(widthMm: 1800, heightMm: 2100, auxMm: 2060, qty: 1),
        ],
      );
      for (final c in outClamped.sets.first.cuts) {
        if (!c.isSiteMeasured) {
          expect(c.lengthMm!, greaterThan(0.0));
        }
      }
      for (final g in outClamped.sets.first.glasses) {
        expect(g.heightMm!, greaterThan(0.0));
      }

      // BinPacker shares 6.40 m bar across กล่องเรียบแนวตั้ง + ขวางบน + ขวางล่าง on c1_mkt_fix1 (1000x1000 => 1 bar, NOT 3 bars!)
      final fix1 =
          CatalogDefinitions.findPatternById('c1_mkt_fix1')!.pattern;
      final outFix1 = ParametricSystemResolver.calculate(
        brandTitle: 'ชุดตลาด',
        priceBrandKey: 'MARKET',
        systemTitle: 'บานติดตาย',
        pattern: fix1,
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1)],
      );
      final boxGroups =
          outFix1.barGroups.where((g) => g.code == 'กล่องเรียบ').toList();
      expect(boxGroups, hasLength(1));
      expect(boxGroups.first.totalBars, 1);

      // FormulaEvaluator accepts "หน้างาน" keyword identically to Web Studio
      final siteRes =
          FormulaEvaluator.evaluate('ตัดหน้างาน', const {'W': 1200, 'H': 1200});
      expect(siteRes.isSiteMeasured, isTrue);

      // Every MKT-*, AUTO-*, and MS-* profile/hardware code resolves a real on-disk image asset!
      for (final hwCode in const [
        'MKT-SL-RLR',
        'MKT-SL-LCK',
        'MKT-SL-KEY',
        'MKT-SL-DMY',
        'MKT-SL-BMP',
        'MKT-UN-HNG',
        'MKT-UN-HDL',
        'MKT-SW-CLS',
        'MKT-SW-LCK',
        'MKT-SW-HDL',
        'MKT-HG-RLR',
        'MKT-HG-GID',
        'MKT-HG-LCK',
        'MKT-LOUV-SET',
        'AUTO-OP-1',
        'AUTO-OP-2',
        'AUTO-SNS',
        'AUTO-GUIDE',
      ]) {
        final asset =
            AluproImageRegistry.instance.resolveHardwareAsset(code: hwCode);
        expect(asset, isNotNull, reason: 'Missing image for $hwCode');
        expect(File(asset!).existsSync(), isTrue, reason: 'Missing file $asset');
      }
      for (final profCode in const [
        'กล่องเรียบ',
        'ธรณีสวิง (วงกบล่าง)',
        'รางแขวนบน (กล่องรางแขวน)',
        'คิ้วสวิง',
        'คิ้วยูเนี่ยน',
        'MS-FIBER-F',
        'MS-FIBER-B',
        'MS-SEC-F',
        'MS-SEC-C',
      ]) {
        final asset = AluproImageRegistry.instance
            .resolveProfileAsset(code: profCode, brandKey: 'MARKET');
        expect(asset, isNotNull, reason: 'Missing profile CAD for $profCode');
        expect(File(asset!).existsSync(), isTrue, reason: 'Missing file $asset');
      }
    });
  });
}
