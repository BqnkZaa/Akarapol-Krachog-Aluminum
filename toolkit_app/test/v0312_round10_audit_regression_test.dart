import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/erp_payroll_and_wht_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

PatternCardDef? _findPattern(String id) {
  for (final cat in CatalogDefinitions.categories) {
    final allSystems = [
      ...cat.directSystems,
      ...cat.brands.expand((b) => b.systems),
    ];
    for (final s in allSystems) {
      for (final p in [...s.patterns, ...s.subTabs.expand((t) => t.patterns)]) {
        if (p.id == id) return p;
      }
    }
  }
  return null;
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
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
  });

  Future<Database> freshDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.setCloudSessionExpired(false);
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  group('v0.3.12 Round 10 Final Audit Regressions — Formulas, Dual-Width Area, Color Norm & Landscape Layouts', () {
    test(
      'Test 1: ALUFRAME multi-bay (2/3/5 cols) casement/awning glazing beads & glass deduct outer frame once',
      () {
        const af2 = PatternCardDef(
          id: 'af_ext_test_2',
          title: 'Test 2-bay',
          baseFormulaKey: 'af_euro_ext:case:2:none',
        );
        final out2 = ParametricSystemResolver.calculate(
          brandTitle: 'ALUFRAME',
          priceBrandKey: 'ALUFRAME',
          systemTitle: 'Euro Prime',
          pattern: af2,
          sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1)],
          selectedOptions: const {},
        );
        final glass2 = out2.sets.first.glasses.first;
        // (1200 - (56 + 280 + 44)) / 2 = 820 / 2 = 410 (was 382)
        expect(glass2.widthMm, closeTo(410.0, 0.5));

        const af5 = PatternCardDef(
          id: 'af_ext_test_5',
          title: 'Test 5-bay',
          baseFormulaKey: 'af_mp_ext:awn:5:none',
        );
        final out5 = ParametricSystemResolver.calculate(
          brandTitle: 'ALUFRAME',
          priceBrandKey: 'ALUFRAME',
          systemTitle: 'Modern Prime',
          pattern: af5,
          sizeRows: const [SizeRowInput(widthMm: 1100, heightMm: 1000, qty: 1)],
          selectedOptions: const {},
        );
        final glass5 = out5.sets.first.glasses.first;
        // (1100 - (56 + 700 + 176)) / 5 = 168 / 5 = 33.6 > 0 (was negative -11.2!)
        expect(glass5.widthMm, closeTo(33.6, 0.5));
      },
    );

    test(
      'Test 2: Dual-width patterns (Schimmer corner 200-011, 260-CM, 250-004) include W1+W2 in area & quotation size',
      () {
        for (final pid in [
          'c2_sch_200_011_card',
          'c2_sch_260_cm_card',
          'c2_sch_250_004_card',
          'c2_alu_corner22_card',
        ]) {
          expect(SizeRowInput.isAdditiveDualWidthPattern(pid), isTrue);
          final item = SavedProjectItem(
            projectId: 1,
            sortIndex: 0,
            brandTitle: 'SCHIMMER',
            priceBrandKey: 'SCHIMMER',
            systemTitle: '200',
            patternId: pid,
            patternTitle: 'Dual Width Test',
            selectedOptions: const {},
            sizeRows: const [
              SizeRowInput(widthMm: 2000, heightMm: 2200, auxMm: 1500, qty: 1),
            ],
            evaluatedSets: const [],
            hardware: const [],
          );
          // Effective width = 2000 + 1500 = 3500mm -> area = 3.5 * 2.2 = 7.7 sq.m (was 4.4)
          expect(item.totalOpeningAreaSqM, closeTo(7.7, 0.01));
          expect(
            QuotationSpecFormatter.formatQuotationSize(item),
            contains('2000+1500'),
          );
        }
        // Iconiq door W_f is a sub-width inside W, must NOT be additive!
        expect(SizeRowInput.isAdditiveDualWidthPattern('c3_alu_iq_d2_side_card'), isFalse);
      },
    );

    test(
      'Test 3: Smart Plus Euro double-leaf beads (15115/15145), vertical fillers (H - 86), and c2_sp_s2_sec note-row strip',
      () {
        final spWin2 = _findPattern('c3_sp_win2_card')!;
        final win2Out = ParametricSystemResolver.calculate(
          brandTitle: 'SMART PLUS',
          priceBrandKey: 'SMART_PLUS',
          systemTitle: 'Euro',
          pattern: spWin2,
          sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1)],
          selectedOptions: const {},
        );
        final bead15115 = win2Out.sets.first.cuts.firstWhere(
          (c) => c.code == '15115' && c.name.contains('แนวนอน'),
        );
        // (1200 - 355) / 2 = 422.5 (was 1040!)
        expect(bead15115.lengthMm, closeTo(422.5, 0.5));

        final spS4 = _findPattern('c3_sp_s4_4t_card')!;
        final s4Out = ParametricSystemResolver.calculate(
          brandTitle: 'SMART PLUS',
          priceBrandKey: 'SMART_PLUS',
          systemTitle: 'Euro',
          pattern: spS4,
          sizeRows: const [SizeRowInput(widthMm: 4000, heightMm: 2200, qty: 1)],
          selectedOptions: const {},
        );
        final jamb15150 = s4Out.sets.first.cuts.firstWhere(
          (c) => c.code == '15150' && c.name.contains('ตบข้าง'),
        );
        // H - 86 = 2114 (was W - 86 = 3914!)
        expect(jamb15150.lengthMm, closeTo(2114.0, 0.5));

        final spSec = _findPattern('c2_sp_s2_sec_card')!;
        final secOut = ParametricSystemResolver.calculate(
          brandTitle: 'SMART PLUS',
          priceBrandKey: 'SMART_PLUS',
          systemTitle: 'Semi Euro',
          pattern: spSec,
          sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)],
          selectedOptions: const {},
        );
        expect(
          secOut.sets.first.cuts.any((c) => c.code.contains('ต่อมุ้ง')),
          isFalse,
        );
      },
    );

    test(
      'Test 4: ALUMET Smart X extended 1.2/45/small_mkt, Market Sliding box_frame/smooth_box, and Fuji F7982 3t/4-panel',
      () {
        // 4a. ALUMET Smart X extended 1.2mm default -> SS-X110; 45° -> SS-X219 + SS-X216
        final sxExt = _findPattern('c2_alu_s3_1f2s_card')!;
        final sx12 = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET',
          priceBrandKey: 'ALUMET',
          systemTitle: 'Smart X',
          pattern: sxExt,
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2200, qty: 1)],
          selectedOptions: const {'thickness': '1.2', 'sash_angle': '90', 'mosquito': 'small_mkt'},
        );
        expect(sx12.sets.first.cuts.any((c) => c.code == 'SS-X110'), isTrue);
        expect(sx12.sets.first.cuts.any((c) => c.code == 'SS-X101'), isFalse);
        final sxMosqW = sx12.sets.first.cuts.firstWhere(
          (c) => c.code == 'กรอบมุ้งตลาดเล็ก' && c.name.contains('แนวนอน'),
        );
        // 3-panel -> (3000 - 40) / 3 = 986.7
        expect(sxMosqW.lengthMm, closeTo(986.7, 0.5));

        final sx45 = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET',
          priceBrandKey: 'ALUMET',
          systemTitle: 'Smart X',
          pattern: sxExt,
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2200, qty: 1)],
          selectedOptions: const {'thickness': '1.5', 'sash_angle': '45'},
        );
        expect(sx45.sets.first.cuts.any((c) => c.code == 'SS-X219'), isTrue);
        expect(sx45.sets.first.cuts.any((c) => c.code == 'SS-X209'), isFalse);

        // 4b. Market Sliding Extended box_frame door omits raised sill & adds ฉากข้อต่อ; smooth_box transom emits 1 divider W-90
        final mktTop = _findPattern('c1_mkt_s4_top2')!;
        final mktBoxDoor = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'บานเลื่อน',
          pattern: mktTop,
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2400, auxMm: 2000, qty: 1)],
          selectedOptions: const {'frame_mode': 'box_frame', 'usage_type': 'door'},
        );
        expect(mktBoxDoor.sets.first.cuts.any((c) => c.code == 'เฟรมล่างไม่ติดกล่อง'), isTrue);
        expect(mktBoxDoor.sets.first.cuts.any((c) => c.code == 'ฉากข้อต่อ'), isTrue);
        final topFrameBox = mktBoxDoor.sets.first.cuts.firstWhere((c) => c.code == 'เฟรมบนติดกล่อง');
        expect(topFrameBox.lengthMm, closeTo(2923.0, 0.5)); // W - 77 matching c1_s2_boxframe

        final mktSmooth = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'บานเลื่อน',
          pattern: mktTop,
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2400, auxMm: 2000, qty: 1)],
          selectedOptions: const {'frame_mode': 'smooth_box'},
        );
        final topDivider = mktSmooth.sets.first.cuts.firstWhere(
          (c) => c.section == 'ช่องแสงบน' && c.code == 'กล่องเรียบแนวขวางบน',
        );
        expect(topDivider.totalQty, 1);
        expect(topDivider.lengthMm, closeTo(2910.0, 0.5));

        // 4c. Fuji 3-track 4-panel mosquito emits F7982 with qty 4 and resolves catalog price
        final fujiS4 = _findPattern('c3_fuji_s4_ctr_card')!;
        final fujiOut = ParametricSystemResolver.calculate(
          brandTitle: 'FUJI',
          priceBrandKey: 'FUJI',
          systemTitle: 'บานเลื่อน',
          pattern: fujiS4,
          sizeRows: const [SizeRowInput(widthMm: 4000, heightMm: 2200, qty: 1)],
          selectedOptions: const {'track_mode': '3t', 'mosquito': 'true'},
        );
        final f7982Vert = fujiOut.sets.first.cuts.firstWhere(
          (c) => c.code == 'F7982' && c.name.contains('แนวตั้ง'),
        );
        expect(f7982Vert.totalQty, 4);
        final fujiPricing = PricingEngine.evaluate(
          barGroups: fujiOut.barGroups,
          mode: PricingMode.actualLength,
          wastePercent: 10,
          selectedThickness: '1.8 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glasses: const [],
          openingAreaSqM: 8.8,
          hardware: const [],
          includeGlass: false,
          selectedGlassKey: '',
          glassRatePerSqM: 0,
          includeHardware: false,
          hardwareCatalog: const [],
          materialOverrides: const {},
        );
        final f7982Line = fujiPricing.lines.firstWhere((l) => l.group.code == 'F7982');
        expect(f7982Line.unitPricePerBar ?? 0, greaterThan(0));
      },
    );

    test(
      'Test 5: Non-ALUMET color normalization maps catalog colors into valid brand dropdown choices',
      () {
        final mktChoices = QuotationSpecFormatter.aluminumColorChoicesForBrand('MARKET');
        for (final raw in [
          'อบขาว (8911)',
          'อบดำ (8816)',
          'เทาซาฮาร่า (8820)',
          'ลายไม้ (15656 / 15659)',
          'ตัวดิบ MILL',
          'พ่นขาว คอตตอน ไวท์',
          'พ่นดำ ซุปเปอร์แบล็ค',
        ]) {
          final norm = QuotationSpecFormatter.normalizePricingColorForQuotation(
            raw,
            brandKey: 'MARKET',
          );
          expect(mktChoices.contains(norm), isTrue, reason: '$raw -> $norm must be in MARKET choices');
        }
        // ALUMET codes remain verbatim when brandKey == 'ALUMET'
        expect(
          QuotationSpecFormatter.normalizePricingColorForQuotation('อบขาว (8911)', brandKey: 'ALUMET'),
          'อบขาว (8911)',
        );
      },
    );

    testWidgets(
      'Test 6: ErpPayrollRunEditorScreen & showAluproImageZoomDialog render with ZERO overflow in landscape + keyboard',
      (tester) async {
        final db = await tester.runAsync(() => freshDb());

        tester.view.physicalSize = const Size(800, 390);
        tester.view.devicePixelRatio = 1.0;
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        final run = ErpPayrollRunModel(
          id: 'pr_r10_landscape',
          runCode: 'PR202612-01',
          title: 'งวดทดสอบรอบ 10 แนวนอน',
          periodStart: '2026-12-01',
          periodEnd: '2026-12-15',
          payDate: '2026-12-15',
          status: 'DRAFT',
          totalGross: 6000,
          totalSso: 0,
          totalNetPay: 6000,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
          syncStatus: 'pending',
          items: const [
            ErpPayrollItemModel(
              id: 'pri_r10_1',
              employeeId: 'emp_r10_1',
              empCode: 'EMP01',
              employeeName: 'ช่างสมชาย',
              nickname: 'ชาย',
              wageType: 'DAILY',
              wageRate: 500,
              workDays: 12,
              basePay: 6000,
              netPay: 6000,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(home: ErpPayrollRunEditorScreen(run: run)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Also test showAluproImageZoomDialog in 800x360 landscape
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.view.physicalSize = const Size(800, 360);
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showAluproImageZoomDialog(
                      ctx,
                      assetPath: 'assets/images/nonexistent_test.png',
                      title: 'ภาพทดสอบหน้าตัดอลูมิเนียมแนวนอน',
                      subtitle: 'คำอธิบายย่อยสำหรับทดสอบหน้าจอกว้างเตี้ย',
                    ),
                    child: const Text('OPEN_ZOOM'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_ZOOM'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.runAsync(() => db!.close());
      },
    );
  });
}
