import 'dart:convert';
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
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _Round9MockTransport implements CloudHttpTransport {
  Future<CloudHttpResponse> Function(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String>? headers,
  )? handler;

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    if (handler != null) {
      return handler!(uri, body, headers);
    }
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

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

  group('v0.3.11 Round 9 Audit Regressions — Sync, Formulas, PDF, CustomSystem & Inventory', () {
    test(
      'Test 1: Phase 2 single-roundtrip mid-sync promotion with since==null & hasMore==true clears appliedProjectIds before Page 2',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'staff-token',
            userId: 'u_staff',
            email: 'staff@test.local',
            displayName: 'Staff',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        // Leave lastSyncedAt null so effectiveSince == null
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
        await AppDatabase.instance.createProject(name: 'Promoted Job Page2');

        final capturedPayloads = <Map<String, dynamic>>[];
        int pageCall = 0;
        final mock = _Round9MockTransport()
          ..handler = (uri, body, headers) async {
            pageCall++;
            capturedPayloads.add(Map<String, dynamic>.from(body));
            final muts = body['mutations'] as Map<String, dynamic>? ?? {};
            final projs = muts['projects'] as List<dynamic>? ?? [];
            final applied = projs
                .map((e) => (e as Map)['id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList();
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-09T12:00:00.000Z',
                'hasMore': pageCall == 1,
                'nextCursor': pageCall == 1 ? 'cur_p2' : null,
                'user': {
                  'id': 'u_staff',
                  'email': 'staff@test.local',
                  'displayName': 'Staff',
                  'role': 'OFFICE',
                  'canViewPayroll': false,
                },
                'appliedProjectIds': applied,
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': [],
                'delta': {'projects': []},
              }),
            );
          };

        CloudSyncService.instance.transport = mock;
        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);
        expect(capturedPayloads.length, 2);
        // Page 2 MUST NOT send excludeProjectIds!
        expect(capturedPayloads[1].containsKey('excludeProjectIds'), isFalse);

        await db.close();
      },
    );

    test(
      'Test 2: Smart Plus Semi Euro transom (15116/15115), Aluframe 4-panel beads (A1-021-12), Fuji fixbot H1 & F7919 dedup',
      () {
        // 2a. Smart Plus Semi Euro top transom
        for (final id in ['c2_sp_case1_top_card', 'c2_sp_awn1_top_card']) {
          final card = _findPattern(id)!;
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'SMART PLUS',
            priceBrandKey: 'SMART_PLUS',
            systemTitle: 'Semi Euro',
            pattern: card,
            sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 2000, auxMm: 1500, qty: 1)],
            selectedOptions: const {},
          );
          final c15116 = out.sets.first.cuts.firstWhere((c) => c.code == '15116' && c.name.contains('แนวตั้ง'));
          final c15115 = out.sets.first.cuts.firstWhere((c) => c.code == '15115' && c.name.contains('แนวตั้ง'));
          expect(c15116.lengthMm, closeTo(1465.0, 0.5));
          expect(c15115.lengthMm, closeTo(1379.0, 0.5));
        }

        // 2b. Aluframe 4-panel vertical glazing beads scale to 8 pcs
        final af4 = _findPattern('c3_af_s4_ctr_card')!;
        final afOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUFRAME',
          priceBrandKey: 'ALUFRAME',
          systemTitle: 'บานเลื่อน',
          pattern: af4,
          sizeRows: const [SizeRowInput(widthMm: 4000, heightMm: 2200, qty: 1)],
          selectedOptions: const {},
        );
        final vertBead = afOut.sets.first.cuts.firstWhere(
          (c) => c.code == 'A1-021-12' && c.name.contains('แนวตั้ง'),
        );
        expect(vertBead.totalQty, 8);

        // 2c. Fuji fixbot uses H1 and adds bottom fixed glass
        final fjBot = _findPattern('c3_fuji_w1_bot_card')!;
        final fjOut = ParametricSystemResolver.calculate(
          brandTitle: 'FUJI',
          priceBrandKey: 'FUJI',
          systemTitle: 'บานเปิด',
          pattern: fjBot,
          sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 2000, auxMm: 1200, qty: 1)],
          selectedOptions: const {},
        );
        final sashVert = fjOut.sets.first.cuts.firstWhere((c) => c.code == 'F7943' && c.name.contains('แนวตั้ง'));
        final botBead = fjOut.sets.first.cuts.firstWhere((c) => c.code == 'F7860' && c.name.contains('แนวตั้ง'));
        expect(sashVert.lengthMm, closeTo(1175.5, 0.5));
        expect(botBead.lengthMm, closeTo(762.5, 0.5));
        expect(fjOut.sets.first.glasses.any((g) => g.name.contains('ช่องแสงล่าง')), isTrue);

        // 2d. Fuji F7981 2t has no duplicate 45° F7919 cut
        final fjS2 = _findPattern('c3_fuji_s2_card')!;
        final fjS2Out = ParametricSystemResolver.calculate(
          brandTitle: 'FUJI',
          priceBrandKey: 'FUJI',
          systemTitle: 'บานเลื่อน',
          pattern: fjS2,
          sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)],
          selectedOptions: const {'sash_code': 'F7981', 'track_mode': '2t'},
        );
        final f7919Rows = fjS2Out.sets.first.cuts.where((c) => c.code == 'F7919').toList();
        expect(f7919Rows.length, 2, reason: 'Only 1 vertical + 1 horizontal F7919 bead row allowed');
      },
    );

    test(
      'Test 3: ALUMET Smart X small_mkt H1, NEX combo casement options, and Market Sliding Extended smooth_box/ext_door/square bumper',
      () {
        // 3a. Smart X small_mkt transom uses H1 - 62
        final aluTop = _findPattern('c2_alu_s2_top_card')!;
        final aluOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET',
          priceBrandKey: 'ALUMET',
          systemTitle: 'Smart X',
          pattern: aluTop,
          sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2600, auxMm: 2000, qty: 1)],
          selectedOptions: const {'mosquito': 'small_mkt'},
        );
        final mosqVert = aluOut.sets.first.cuts.firstWhere(
          (c) => c.code == 'กรอบมุ้งตลาดเล็ก' && c.name.contains('แนวตั้ง'),
        );
        expect(mosqVert.lengthMm, closeTo(1938.0, 0.5));

        // 3b. NEX combo applies nex100 + casement options
        final nexCombo = _findPattern('c2_nex_combo_c2_f3_card')!;
        final nexOut = ParametricSystemResolver.calculate(
          brandTitle: 'ALUMET',
          priceBrandKey: 'ALUMET',
          systemTitle: 'NEX',
          pattern: nexCombo,
          sizeRows: const [SizeRowInput(widthMm: 2400, heightMm: 1400, qty: 1)],
          selectedOptions: const {'lock_system': 'nex100', 'open_mode': 'casement'},
        );
        expect(nexOut.sets.first.cuts.any((c) => c.code == 'PC-0104'), isFalse);
        expect(nexOut.sets.first.cuts.any((c) => c.code == '030065'), isTrue);
        // Casement hinge swaps บานพับกระทุ้ง (AKL-EUCA023) -> บานพับบานเปิด (AKL-EUCA002)
        expect(nexOut.hardware.any((h) => h.code == 'AKL-EUCA002'), isTrue);
        expect(nexOut.hardware.any((h) => h.code == 'AKL-EUCA023'), isFalse);

        // 3c. Market Sliding Extended smooth_box + ext_door + square bumper
        final mktExt = _findPattern('c1_mkt_s4_top2')!;
        final mktOut = ParametricSystemResolver.calculate(
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'บานเลื่อน',
          pattern: mktExt,
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2400, auxMm: 2000, qty: 1)],
          selectedOptions: const {
            'frame_mode': 'smooth_box',
            'usage_type': 'ext_door',
            'bumper_rubber': 'square',
          },
        );
        expect(mktOut.sets.first.cuts.any((c) => c.code == 'กล่องเรียบแนวตั้ง'), isTrue);
        expect(mktOut.sets.first.cuts.any((c) => c.code == 'ฉากข้อต่อ'), isTrue);
        expect(mktOut.hardware.any((h) => h.name.contains('มือจับฝังล็อก+กุญแจ')), isTrue);
        expect(mktOut.hardware.any((h) => h.name.contains('ยางกันกระแทกแบบสี่เหลี่ยม')), isTrue);
      },
    );

    test(
      'Test 4: SingleCutPdfGenerator with pricing_include_hw=false and pricingSummary.includeHardware=true renders hardware table cleanly',
      () async {
        const out = CalculationOutput(
          brandTitle: 'ORM',
          priceBrandKey: 'ORM',
          systemTitle: 'บานเลื่อน',
          patternId: 'pat_r9_pdf_hw',
          patternTitle: 'บานเลื่อนสลับ',
          selectedOptions: {'pricing_include_hw': 'false'},
          sets: [
            EvaluatedSetResult(
              setIndex: 1,
              sizeRow: SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1),
              cuts: [],
              glasses: [],
            ),
          ],
          barGroups: [],
          hardware: [
            AggregatedHardwareItem(
              code: 'HW-R9-LOCK',
              name: 'มือจับล็อกทดสอบ',
              numericQty: 2,
              unitOrNote: 'ชุด',
            ),
          ],
        );

        final pricing = PricingEngine.evaluate(
          barGroups: const [],
          mode: PricingMode.actualLength,
          wastePercent: 10,
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glasses: const [],
          openingAreaSqM: 1.44,
          hardware: out.hardware,
          includeGlass: false,
          selectedGlassKey: '',
          glassRatePerSqM: 0,
          includeHardware: true,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: const {
            'HW|HW-R9-LOCK|มือจับล็อกทดสอบ': CustomMaterialRateOverride(
              rateKey: 'HW|HW-R9-LOCK|มือจับล็อกทดสอบ',
              category: 'HARDWARE',
              code: 'HW-R9-LOCK',
              name: 'มือจับล็อกทดสอบ',
              unit: 'ชุด',
              price: 250,
            ),
          },
        );
        expect(pricing.includeHardware, isTrue);
        expect(pricing.hardwareCost, greaterThan(0));

        final pdfBytes = await SingleCutPdfGenerator.generate(
          out,
          pricingSummary: pricing,
        );
        expect(pdfBytes.length, greaterThan(1000));
      },
    );

    testWidgets(
      'Test 5: CustomSystemEditorScreen save clears stale PatternFormulaOverride so edits take effect immediately',
      (tester) async {
        final db = await tester.runAsync(() async {
          final d = await freshDb();
          await signInTestOwner();
          await AppDatabase.instance.saveFormulaOverride(
            PatternFormulaOverride(
              patternId: 'cust_r9_shadow',
              updatedAt: DateTime.utc(2026, 12, 9),
              formulaTable: const VerifiedFormulaTable(
                key: 'cust_r9_shadow',
                header: 'Old Override',
                cuts: [
                  CutPieceSpec(
                    section: 'เฟรม',
                    code: 'F-OLD',
                    name: 'เฟรมเก่า',
                    formula: 'W - 60',
                    qty: 2,
                    qtyText: '2 ชิ้น',
                    angle: '90°',
                    stockMm: 6400,
                  ),
                ],
                glasses: [],
                hardware: [],
              ),
            ),
          );
          await SeedRepository.instance.reloadFormulaOverrides();
          return d;
        });

        expect(SeedRepository.instance.getFormulaOverride('cust_r9_shadow'), isNotNull);

        final sys = CustomProfileSystem(
          id: 'cust_r9_shadow',
          categoryId: 'cat2_pattana',
          brandId: 'cust_brand_test',
          brandTitle: 'TEST',
          priceBrandKey: 'TEST',
          systemTitle: 'บานเลื่อน',
          patternTitle: 'บานเลื่อนอัปเดตใหม่',
          formulaTable: const VerifiedFormulaTable(
            key: 'cust_r9_shadow',
            header: 'Updated System',
            cuts: [
              CutPieceSpec(
                section: 'เฟรม',
                code: 'F-NEW',
                name: 'เฟรมใหม่',
                formula: 'W - 100',
                qty: 2,
                qtyText: '2 ชิ้น',
                angle: '90°',
                stockMm: 6400,
              ),
            ],
            glasses: [],
            hardware: [],
          ),
          createdAt: DateTime.utc(2026, 12, 9),
          updatedAt: DateTime.utc(2026, 12, 9),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        ctx,
                        MaterialPageRoute<void>(
                          builder: (_) => CustomSystemEditorScreen(initialSystem: sys),
                        ),
                      );
                    },
                    child: const Text('OPEN_EDITOR'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_EDITOR'));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();

        await tester.tap(find.text('บันทึก'));
        await tester.pump();
        for (int i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(SeedRepository.instance.getFormulaOverride('cust_r9_shadow'), isNull);
        final ovInDb = await tester.runAsync(
          () => AppDatabase.instance.getFormulaOverride('cust_r9_shadow'),
        );
        expect(ovInDb, isNull);

        await tester.runAsync(() => db!.close());
      },
    );

    testWidgets(
      'Test 6: ErpInventoryScreen (all 3 tabs) renders with ZERO RenderFlex overflow in landscape + 220px keyboard & Stock Card retains deleted custom SKU details',
      (tester) async {
        final db = await tester.runAsync(() async {
          final d = await freshDb();
          await AppDatabase.instance.ensureHardwareInventorySeeded(
            SeedRepository.instance.visibleHardwareRates,
          );
          final nowIso = DateTime.now().toUtc().toIso8601String();
          final customItem = ErpInventoryItemModel(
            id: 'hwc_r9_del_test',
            skuCode: 'HW-R9-DEL',
            name: 'กลอนพิเศษรอบ9',
            brand: 'กำหนดเอง',
            unit: 'ชิ้น',
            unitCost: 120,
            qtyOnHand: 0,
            isCustom: true,
            updatedAt: nowIso,
            syncStatus: 'pending',
          );
          await AppDatabase.instance.upsertErpInventoryItem(customItem);
          await AppDatabase.instance.recordLocalStockMovement(
            itemId: customItem.id,
            txnType: 'IN',
            qtyDelta: 5,
            unitCost: 120,
            refType: 'MANUAL',
            note: 'รับเข้าตั้งต้น',
            actorName: 'Owner',
            transactedAt: '2026-12-09',
          );
          await AppDatabase.instance.upsertErpInventoryItem(
            customItem.copyWith(
              qtyOnHand: 5,
              deletedAt: nowIso,
              updatedAt: nowIso,
            ),
          );
          return d;
        });

        tester.view.physicalSize = const Size(800, 390);
        tester.view.devicePixelRatio = 1.0;
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        await tester.pumpWidget(const MaterialApp(home: ErpInventoryScreen()));
        await tester.pump();
        for (int i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Switch to Tab 2 (ใกล้หมด)
        await tester.tap(
          find.descendant(
            of: find.byType(TabBar),
            matching: find.textContaining('ใกล้หมด'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Switch to Tab 3 (Stock Card) — verify zero overflow in landscape + keyboard
        await tester.tap(
          find.descendant(
            of: find.byType(TabBar),
            matching: find.textContaining('Stock Card'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Dismiss keyboard and expand viewport to verify soft-deleted SKU details render on Stock Card
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.view.physicalSize = const Size(800, 900);
        await tester.pumpAndSettle();
        expect(find.textContaining('กลอนพิเศษรอบ9'), findsOneWidget);

        await tester.runAsync(() => db!.close());
      },
    );
  });
}
