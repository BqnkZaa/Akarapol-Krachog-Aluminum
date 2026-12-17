import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'test_auth_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.33 Cross-Brand Auto Pricing, Dealer Discounts & Profile CAD Images', () {
    test('1. MARKET auto-door containing ALUMET ICONIQ + Smart X profiles auto-prices 100% with ALUMET dealer discount', () async {
      await SeedRepository.instance.ensureLoaded();
      final catalog = SeedRepository.instance.allCatalogPrices;

      // Exact customer video scenario (17 Dec 2026 11:04):
      // Pattern is MARKET ('ชุดตลาด | ประตูออโต้ 4 ช่อง') with ALUMET ICONIQ + Smart X cuts
      // whose brandOverride was null -> BinPacker groups them under brand: 'MARKET'.
      const codes = <({String code, String name, double cutMm, int qty})>[
        (code: 'IS-0101', name: 'เฟรมบน-ล่างบานเลื่อน ไอคอนิค', cutMm: 4950, qty: 2),
        (code: 'IS-0102', name: 'เฟรมข้างบานเลื่อน ไอคอนิค', cutMm: 2800, qty: 2),
        (code: 'IS-0103', name: 'ยูเสริมปีกเฟรมข้างบานเลื่อน ไอคอนิค', cutMm: 2705, qty: 2),
        (code: 'IS-0104', name: 'ตบรางล้อบานเลื่อน ไอคอนิค', cutMm: 4950, qty: 3),
        (code: 'SS-X206', name: 'ฝาปิดเสริมมุ้งนิรภัยบานเลื่อน สมาร์ท เอ็กซ์', cutMm: 4950, qty: 3),
        (code: 'IS-0106', name: 'กันน้ำหัวบาน ไอคอนิค', cutMm: 4950, qty: 1),
        (code: 'IS-0105', name: 'ฝาปิดระบายน้ำหน้าเฟรม ไอคอนิค', cutMm: 4950, qty: 1),
        (code: 'IS-0107', name: 'ฝาปิดขอบปูน ไอคอนิค', cutMm: 4950, qty: 1),
        (code: 'IS-0201', name: 'กรอบบานเลื่อน 2.0 เปิดคิ้ว ไอคอนิค', cutMm: 2664, qty: 12),
        (code: 'IS-0202', name: 'คิ้วกระจกบานเลื่อน ไอคอนิค', cutMm: 2500, qty: 12),
      ];

      final sets = [
        EvaluatedSetResult(
          setIndex: 1,
          sizeRow: const SizeRowInput(widthMm: 5000, heightMm: 2800, qty: 1),
          cuts: [
            for (final c in codes)
              EvaluatedCutItem(
                section: 'วงกบและกรอบบาน',
                code: c.code,
                name: c.name,
                stockMm: 6400,
                isSiteMeasured: false,
                lengthMm: c.cutMm,
                qtyPerSet: c.qty,
                totalQty: c.qty,
                angle: '90° / 90°',
                // Deliberately null brandOverride to test existing saved formulas!
              ),
          ],
          glasses: const [],
        ),
      ];

      final barGroups = BinPacker.packSingleCalculation(
        brandKey: 'MARKET',
        sets: sets,
      );
      expect(barGroups.length, codes.length);
      expect(barGroups.every((g) => g.brand == 'MARKET'), isTrue);

      // 1A. Availability resolves ALUMET official colors & thicknesses (no longer stuck on fallback defaults)
      final avail = PricingEngine.computeAvailability(
        barGroups: barGroups,
        ormCatalog: catalog,
        customOverrides: const {},
      );
      expect(avail.isComplete, isTrue);
      expect(avail.availableColors, contains('อบดำ (8816)'));
      expect(avail.availableColors, contains('อบขาว (8911)'));

      // 1B. Evaluate with 25% ALUMET dealer discount & 0% MARKET discount
      final summary = PricingEngine.evaluate(
        barGroups: barGroups,
        mode: PricingMode.fullBars,
        wastePercent: 0,
        selectedThickness: '1.5 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: catalog,
        customOverrides: const {},
        brandProfileDiscounts: const {'ALUMET': 25.0, 'MARKET': 0.0},
      );

      expect(summary.matchedCount, codes.length);
      expect(summary.totalCount, codes.length);
      expect(summary.aluminumCost, greaterThan(0));
      for (final ln in summary.lines) {
        expect(ln.isMatched, isTrue, reason: '${ln.group.code} must match');
        expect(ln.matchedSku!.brand, 'ALUMET');
        expect(ln.appliedDiscountPercent, 25.0);
        expect(
          ln.unitPricePerBar,
          PricingEngine.round2(ln.matchedSku!.factoryPrice * 0.75),
        );
        expect(ln.matchNote, startsWith('ALUMET · '));
        expect(ln.matchNote, contains('ลด 25%'));
      }

      // 1C. Explicit same-brand custom price override MUST still take precedence over cross-brand fallback
      const explicitOverride = CustomPriceOverride(
        skuKey: 'MARKET|IS-0101|1.5 มม.|อบดำ (8816)',
        brand: 'MARKET',
        code: 'IS-0101',
        name: 'เฟรมบน-ล่างบานเลื่อน ไอคอนิค',
        thickness: '1.5 มม.',
        color: 'อบดำ (8816)',
        stockM: 6.4,
        pricePerBar: 999.0,
      );
      final withCustom = PricingEngine.evaluate(
        barGroups: [barGroups.first],
        mode: PricingMode.fullBars,
        wastePercent: 0,
        selectedThickness: '1.5 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: catalog,
        customOverrides: {explicitOverride.skuKey: explicitOverride},
        brandProfileDiscounts: const {'ALUMET': 25.0},
      );
      expect(withCustom.lines.first.unitPricePerBar, 999.0);
      expect(withCustom.lines.first.matchedSku!.brand, 'MARKET');
      expect(withCustom.lines.first.isCustomPrice, isTrue);
    });

    test('2. VVP custom system containing ALUMET Smart X / NEX codes (SC-X101, 010009, 010010, 3097) auto-matches ALUMET', () async {
      await SeedRepository.instance.ensureLoaded();
      final catalog = SeedRepository.instance.allCatalogPrices;

      for (final code in const ['SC-X101', 'SC-X102', '010009', '010010', '3097']) {
        final sku = PricingEngine.matchSku(
          brand: 'VVP',
          code: code,
          selectedThickness: '1.5 มม.',
          selectedColor: 'อบดำ (8816)',
          catalog: catalog,
          overrides: const {},
        );
        expect(sku, isNotNull, reason: 'VVP + $code should match ALUMET');
        expect(sku!.brand, 'ALUMET');
        expect(sku.factoryPrice, greaterThan(0));
      }
    });

    test('3. AluproImageRegistry resolves verified profile CAD images cross-brand while rejecting unknown codes', () async {
      await SeedRepository.instance.ensureLoaded();
      final reg = AluproImageRegistry.instance;

      expect(
        reg.resolveProfileAsset(code: 'IS-0101', brandKey: 'MARKET'),
        isNotNull,
      );
      expect(
        reg.resolveProfileAsset(code: 'SS-X206', brandKey: 'MARKET'),
        'assets/profiles/nex_ss_x206.png',
      );
      expect(
        reg.resolveProfileAsset(code: 'SC-X101', brandKey: 'VVP'),
        isNotNull,
      );
      expect(
        reg.resolveProfileAsset(code: '010009', brandKey: 'VVP'),
        'assets/profiles/nex_010009.png',
      );
      expect(
        reg.resolveProfileAsset(code: 'UNKNOWN-XYZ-999', brandKey: 'MARKET'),
        isNull,
      );
    });

    testWidgets(
      '4. PricingWorkspaceWidget renders cross-brand ALUMET prices, ALUMET dealer discount pill, CAD thumbnails, and ALUMET dialog title',
      (tester) async {
        late Database db;
        final prevDiscounts = Map<String, double>.from(
          PricingEngine.activeBrandProfileDiscounts,
        );
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          await AppDatabase.instance.initForTesting(db);
          await SeedRepository.instance.ensureLoaded();
          await signInTestOwner();
          await AppDatabase.instance.saveShopSelectionDefaults(
            const ShopSelectionDefaults(
              brandProfileDiscounts: {'ALUMET': 20.0},
            ),
          );
          PricingEngine.activeBrandProfileDiscounts = const {'ALUMET': 20.0};
        });
        addTearDown(() async {
          PricingEngine.activeBrandProfileDiscounts = prevDiscounts;
          await tester.runAsync(() async {
            await db.close();
          });
        });

        final sets = [
          const EvaluatedSetResult(
            setIndex: 1,
            sizeRow: SizeRowInput(widthMm: 4000, heightMm: 2600, qty: 1),
            cuts: [
              EvaluatedCutItem(
                section: 'วงกบ',
                code: 'IS-0101',
                name: 'เฟรมบน-ล่างบานเลื่อน ไอคอนิค',
                stockMm: 6400,
                isSiteMeasured: false,
                lengthMm: 3950,
                qtyPerSet: 2,
                totalQty: 2,
                angle: '90° / 90°',
              ),
              EvaluatedCutItem(
                section: 'วงกบ',
                code: 'SS-X206',
                name: 'ฝาปิดเสริมมุ้งนิรภัยบานเลื่อน สมาร์ท เอ็กซ์',
                stockMm: 6400,
                isSiteMeasured: false,
                lengthMm: 3950,
                qtyPerSet: 2,
                totalQty: 2,
                angle: '90° / 90°',
              ),
            ],
            glasses: [],
          ),
        ];
        final barGroups = BinPacker.packSingleCalculation(
          brandKey: 'MARKET',
          sets: sets,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PricingWorkspaceWidget(
                barGroups: barGroups,
                glasses: const [],
                hardware: const [],
                openingAreaSqM: 10.4,
              ),
            ),
          ),
        );
        for (int i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        // 100% matched, zero 'แตะตั้งราคา' missing-price rows
        expect(find.text('จับคู่ราคาเส้นได้ 2/2 รายการ'), findsOneWidget);
        expect(find.text('แตะตั้งราคา'), findsNothing);

        // Dealer discount pill displays ALUMET -20% even though parent brand is MARKET
        expect(find.byKey(const ValueKey('pricing_dealer_discount_chip')), findsOneWidget);
        expect(find.textContaining('ALUMET -20%'), findsOneWidget);

        // Scroll to Section 1 profile breakdown and verify thumbnails + ALUMET inline dialog title
        await tester.scrollUntilVisible(
          find.textContaining('IS-0101'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byType(AluproThumbnail), findsAtLeastNWidgets(2));
        expect(find.textContaining('ALUMET · '), findsAtLeastNWidgets(2));

        await tester.tap(find.textContaining('IS-0101').first);
        await tester.pumpAndSettle();
        expect(find.text('ALUMET · IS-0101'), findsOneWidget);
      },
    );

    test('5. resolveCatalogBrandForCode and BinPacker.packProjectItems normalize cross-brand profiles cleanly', () async {
      await SeedRepository.instance.ensureLoaded();
      final catalog = SeedRepository.instance.allCatalogPrices;

      expect(
        PricingEngine.resolveCatalogBrandForCode(
          code: 'IS-0101',
          preferredBrand: 'MARKET',
          catalog: catalog,
        ),
        'ALUMET',
      );
      expect(
        PricingEngine.resolveCatalogBrandForCode(
          code: 'SS-X206',
          preferredBrand: 'MARKET',
          catalog: catalog,
        ),
        'ALUMET',
      );
      expect(
        PricingEngine.resolveCatalogBrandForCode(
          code: 'SC-X101',
          preferredBrand: 'VVP',
          catalog: catalog,
        ),
        'ALUMET',
      );
      expect(
        PricingEngine.resolveCatalogBrandForCode(
          code: 'NON-EXISTENT-999',
          preferredBrand: 'MARKET',
          catalog: catalog,
        ),
        isNull,
      );

      // Two items in a project using a single-thickness ALUMET profile (SB-0105)
      // even when one item sits under MARKET with a different default thickness -> packs cleanly.
      final projItems = [
        SavedProjectItem(
          id: 1,
          projectId: 1,
          sortIndex: 0,
          brandTitle: 'ชุดตลาด',
          priceBrandKey: 'MARKET',
          systemTitle: 'ประตูออโต้',
          patternId: 'c1_mkt_auto_04',
          patternTitle: 'ประตูออโต้ 4 ช่อง',
          sizeRows: const [SizeRowInput(widthMm: 3000, heightMm: 2200, qty: 1)],
          evaluatedSets: const [
            EvaluatedSetResult(
              setIndex: 1,
              sizeRow: SizeRowInput(widthMm: 3000, heightMm: 2200, qty: 1),
              cuts: [
                EvaluatedCutItem(
                  section: 'เฟรม',
                  code: 'is-0101',
                  name: 'เฟรมบน-ล่าง',
                  stockMm: 6400,
                  isSiteMeasured: false,
                  lengthMm: 2950,
                  qtyPerSet: 2,
                  totalQty: 2,
                  angle: '90°',
                ),
              ],
              glasses: [],
            ),
          ],
          hardware: const [],
          selectedOptions: const {'pricing_alu_thick': '1.2 มม.', 'pricing_alu_color': 'อบดำ (8816)'},
        ),
      ];
      final packed = BinPacker.packProjectItems(projItems, catalog: catalog);
      expect(packed.length, 1);
      final projSummary = PricingEngine.evaluateProject(
        items: projItems,
        mode: PricingMode.fullBars,
        wastePercent: 0,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        ormCatalog: catalog,
        customOverrides: const {},
        includeGlass: false,
        fallbackGlassKey: '',
        fallbackGlassRatePerSqM: 0,
        includeHardware: false,
        brandProfileDiscounts: const {'ALUMET': 15.0},
      );
      expect(projSummary.matchedCount, 1);
      expect(projSummary.aluminumCost, greaterThan(0));
      expect(projSummary.lines.first.matchedSku!.brand, 'ALUMET');
      expect(projSummary.lines.first.appliedDiscountPercent, 15.0);
    });
  });
}
