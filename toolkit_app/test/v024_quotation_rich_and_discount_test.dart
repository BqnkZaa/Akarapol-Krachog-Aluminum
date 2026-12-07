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
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _V024MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})>
      calls = [];
  Object? serverProfileDiscountsJson = '{"ALUMET":25,"ORM":10}';

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body, headers: headers));

    if (uri.path.endsWith('/api/sync/bundle')) {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-07T08:00:00.000Z',
          'company': {
            'nameTh': 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            'taxId': '0135565024403',
            'addressTh': '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี 12170',
            'phone': '081-234-5678',
            'email': 'info@akkaraphon.local',
            'endTrimMm': 40,
            if (serverProfileDiscountsJson != null)
              'profileDiscountsJson': serverProfileDiscountsJson,
          },
          'delta': {
            'projects': [],
            'formulaOverrides': [],
            'customSystems': [],
            'priceOverrides': [],
            'contacts': [],
            'documents': [],
            'employees': [],
            'payrollRuns': [],
            'expenses': [],
            'whtCerts': [],
          },
        }),
      );
    }

    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

void main() {
  late Database memDb;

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

  setUp(() async {
    memDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(memDb);
    PricingEngine.activeBrandProfileDiscounts =
        ShopSelectionDefaults.defaultBrandProfileDiscounts;
  });

  tearDown(() async {
    PricingEngine.activeBrandProfileDiscounts =
        ShopSelectionDefaults.defaultBrandProfileDiscounts;
    await memDb.close();
  });

  group('v0.2.4 — Dealer Profile Discounts Engine & Persistence', () {
    test(
      'ALUMET 28% dealer discount reduces factory list price (2850 -> 2052), preserves glass/hardware, and NEVER double-discounts customPrice overrides',
      () {
        const alumetSku = OrmPriceSku(
          brand: 'ALUMET',
          code: 'PS-0108',
          name: 'เฟรมล่าง',
          thickness: '1.2 มม.',
          color: 'อบดำ (8816)',
          stockM: 6.4,
          factoryPrice: 2850.0,
        );
        const ormSku = OrmPriceSku(
          brand: 'ORM',
          code: '801-01',
          name: 'เฟรมบน',
          thickness: '1.2 มม.',
          color: 'อบดำ (8816)',
          stockM: 6.4,
          factoryPrice: 1200.0,
        );

        // Default active discount has ALUMET: 28.0
        expect(PricingEngine.discountPercentForBrand('ALUMET'), 28.0);
        expect(PricingEngine.discountPercentForBrand('alumet'), 28.0);
        expect(PricingEngine.discountPercentForBrand('ORM'), 0.0);
        expect(PricingEngine.applyProfileDiscount(alumetSku), 2052.0);
        expect(PricingEngine.applyProfileDiscount(ormSku), 1200.0);

        // Clamp upper bound (90%) and lower bound (0%)
        expect(
          PricingEngine.discountPercentForBrand(
            'ALUMET',
            discounts: const {'ALUMET': 120.0},
          ),
          90.0,
        );
        expect(
          PricingEngine.discountPercentForBrand(
            'ALUMET',
            discounts: const {'ALUMET': -15.0},
          ),
          0.0,
        );

        final barGroups = [
          const ProfileBarGroup(
            brand: 'ALUMET',
            code: 'PS-0108',
            combinedNames: 'เฟรมล่าง',
            stockLengthMm: 6400,
            confirmedBars: [
              BarAssignment(
                barIndex: 1,
                stockLengthMm: 6400,
                cuts: [PlacedCut(lengthMm: 2000, partName: 'เฟรมล่าง')],
              ),
            ],
            exactCutSumMm: 2000,
          ),
        ];

        final glasses = [
          const EvaluatedGlassItem(
            name: 'กระจกบานเลื่อน',
            siteCut: false,
            widthMm: 1000,
            heightMm: 1000,
            totalPanels: 1,
            setIndex: 1,
          ),
        ];

        final hardware = [
          const AggregatedHardwareItem(
            code: 'AKL-01',
            name: 'มือจับล็อก',
            numericQty: 2,
            unitOrNote: 'ชุด',
          ),
        ];
        final hwCatalog = [
          const MaterialRateItem(
            rateKey: 'HW|AKL-01|มือจับล็อก',
            category: 'HARDWARE',
            code: 'AKL-01',
            name: 'มือจับล็อก',
            unit: 'ชุด',
            factoryPrice: 150.0,
            brand: 'ALUMET',
          ),
        ];

        // 1. Factory list SKU -> gets 28% dealer discount; glass & hardware untouched
        final summaryFactory = PricingEngine.evaluate(
          barGroups: barGroups,
          mode: PricingMode.fullBars,
          wastePercent: 0.0,
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: const [alumetSku, ormSku],
          customOverrides: const {},
          glasses: glasses,
          includeGlass: true,
          selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
          glassRatePerSqM: 300.0,
          hardware: hardware,
          includeHardware: true,
          hardwareCatalog: hwCatalog,
        );

        expect(summaryFactory.aluminumCost, 2052.0);
        expect(summaryFactory.lines.single.unitPricePerBar, 2052.0);
        expect(summaryFactory.lines.single.appliedDiscountPercent, 28.0);
        expect(
          summaryFactory.lines.single.matchNote,
          contains('ลด 28% จาก ฿2,850'),
        );
        expect(summaryFactory.glassCost, 300.0);
        expect(summaryFactory.hardwareCost, 300.0);
        expect(summaryFactory.totalCost, 2652.0);

        // 2. Manual customPrice override -> NEVER double-discounted!
        final customOv = {
          alumetSku.skuKey: CustomPriceOverride(
            skuKey: alumetSku.skuKey,
            brand: alumetSku.brand,
            code: alumetSku.code,
            name: alumetSku.name,
            thickness: alumetSku.thickness,
            color: alumetSku.color,
            stockM: alumetSku.stockM,
            pricePerBar: 1990.0,
          ),
        };
        final summaryOverride = PricingEngine.evaluate(
          barGroups: barGroups,
          mode: PricingMode.fullBars,
          wastePercent: 0.0,
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: const [alumetSku, ormSku],
          customOverrides: customOv,
          glasses: glasses,
          includeGlass: true,
          selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
          glassRatePerSqM: 300.0,
          hardware: hardware,
          includeHardware: true,
          hardwareCatalog: hwCatalog,
        );

        expect(summaryOverride.aluminumCost, 1990.0);
        expect(summaryOverride.lines.single.unitPricePerBar, 1990.0);
        expect(summaryOverride.lines.single.appliedDiscountPercent, 0.0);
        expect(summaryOverride.lines.single.matchNote, contains('ราคาแก้เอง'));
        expect(summaryOverride.lines.single.matchNote, isNot(contains('ลด 28%')));
        expect(summaryOverride.glassCost, 300.0);
        expect(summaryOverride.hardwareCost, 300.0);
        expect(summaryOverride.totalCost, 2590.0);
      },
    );

    test(
      'ShopSelectionDefaults preserves legacy endTrimAllowanceMm, defaults ALUMET 28%, normalizes keys/clamps values, and persists explicit 0%',
      () async {
        // Legacy v0.2.3 payload (no brandProfileDiscounts key)
        final legacy = ShopSelectionDefaults.fromJson(const {
          'endTrimAllowanceMm': 60,
        });
        expect(legacy.endTrimAllowanceMm, 60);
        expect(legacy.brandProfileDiscounts, {'ALUMET': 28.0});

        // Normalization & clamping
        final custom = const ShopSelectionDefaults().copyWith(
          endTrimAllowanceMm: 40,
          brandProfileDiscounts: const {
            'alumet': 95.0,
            ' orm ': -5.0,
            'market': 12.5,
          },
        );
        expect(custom.brandProfileDiscounts['ALUMET'], 90.0);
        expect(custom.brandProfileDiscounts['ORM'], 0.0);
        expect(custom.brandProfileDiscounts['MARKET'], 12.5);

        // Explicit 0% survives SQLite persistence without reverting to 28%
        await AppDatabase.instance.saveShopSelectionDefaults(
          const ShopSelectionDefaults(
            endTrimAllowanceMm: 50,
            brandProfileDiscounts: {'ALUMET': 0.0},
          ),
        );
        AppDatabase.instance.clearMemoryCachesForTesting();
        final reloaded = await AppDatabase.instance.getShopSelectionDefaults();
        expect(reloaded.endTrimAllowanceMm, 50);
        expect(reloaded.brandProfileDiscounts['ALUMET'], 0.0);
        expect(PricingEngine.discountPercentForBrand('ALUMET'), 0.0);
      },
    );
  });

  group('v0.2.4 — CloudSyncService Rich Project Payload & 2-Way Discounts', () {
    test(
      'Sync attaches specTitle, specSubtitle, sizeSummary, imageUrl, non-50/50 per-item prices, profitBaseMode, and syncs profileDiscountsJson 2-way',
      () async {
        final db = AppDatabase.instance;
        await db.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
            token: 'tok_v024_test',
            userId: 'usr_owner',
            email: 'owner@akkaraphon.local',
            displayName: 'เจ้าของร้าน',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2027-01-01T00:00:00.000Z',
          ),
        );

        // Configure custom dealer discount & mark dirty for 2-way push
        await db.saveShopSelectionDefaults(
          const ShopSelectionDefaults(
            endTrimAllowanceMm: 40,
            brandProfileDiscounts: {'ALUMET': 30.0, 'ORM': 15.0},
          ),
        );
        await db.markCompanyDiscountsDirty(true);
        expect(await db.isCompanyDiscountsDirty(), isTrue);

        // Build 2-item ALUMET NEX project with vastly different sizes
        final nexBrand = CatalogDefinitions.categories[1].brands
            .firstWhere((b) => b.id == 'c2_alumet_nex');
        final slidingSys = nexBrand.systems[0];
        final winSys = nexBrand.systems[1];
        final patS4 = [
          ...slidingSys.patterns,
          for (final t in slidingSys.subTabs) ...t.patterns,
        ].firstWhere((p) => p.id == 'c2_nex_s4_card');
        final patWin1 = [
          ...winSys.patterns,
          for (final t in winSys.subTabs) ...t.patterns,
        ].firstWhere((p) => p.id == 'c2_nex_win1_card');

        final outLargeDoor = ParametricSystemResolver.calculate(
          brandTitle: nexBrand.title,
          priceBrandKey: nexBrand.priceBrandKey,
          systemTitle: slidingSys.title,
          pattern: patS4,
          selectedOptions: const {
            'nex_series': 'nex200',
            'usage_type': 'door',
            'roller_type': 'cartridge',
            'mosquito': 'fiber',
            'spec_alu_thick': '1.2 มม.',
            'spec_alu_color': 'อบดำ (8816)',
            'spec_glass_type': 'กระจกเขียวตัดแสง',
            'spec_glass_thick': '6 มม.',
          },
          sizeRows: const [SizeRowInput(widthMm: 3200, heightMm: 2100, qty: 1)],
        );

        final outSmallWin = ParametricSystemResolver.calculate(
          brandTitle: nexBrand.title,
          priceBrandKey: nexBrand.priceBrandKey,
          systemTitle: winSys.title,
          pattern: patWin1,
          selectedOptions: const {
            'lock_system': 'nex200',
            'open_mode': 'casement',
            'spec_alu_thick': '1.0 มม.',
            'spec_alu_color': 'อบขาว (8911)',
            'spec_glass_type': 'กระจกฝ้า',
            'spec_glass_thick': '5 มม.',
          },
          sizeRows: const [SizeRowInput(widthMm: 600, heightMm: 900, qty: 1)],
        );

        final pid = await db.createProject(name: 'บ้านคุณทดสอบ v0.2.4');
        await db.addProjectItem(
          SavedProjectItem(
            projectId: pid,
            sortIndex: 0,
            refCode: 'D1',
            installLocation: 'ห้องรับแขก',
            brandTitle: outLargeDoor.brandTitle,
            priceBrandKey: outLargeDoor.priceBrandKey,
            systemTitle: outLargeDoor.systemTitle,
            patternId: outLargeDoor.patternId,
            patternTitle: outLargeDoor.patternTitle,
            selectedOptions: outLargeDoor.selectedOptions,
            sizeRows: outLargeDoor.sets.map((s) => s.sizeRow).toList(),
            evaluatedSets: outLargeDoor.sets,
            hardware: outLargeDoor.hardware,
          ),
        );
        await db.addProjectItem(
          SavedProjectItem(
            projectId: pid,
            sortIndex: 1,
            refCode: 'W1',
            installLocation: 'ห้องน้ำ',
            brandTitle: outSmallWin.brandTitle,
            priceBrandKey: outSmallWin.priceBrandKey,
            systemTitle: outSmallWin.systemTitle,
            patternId: outSmallWin.patternId,
            patternTitle: outSmallWin.patternTitle,
            selectedOptions: outSmallWin.selectedOptions,
            sizeRows: outSmallWin.sets.map((s) => s.sizeRow).toList(),
            evaluatedSets: outSmallWin.sets,
            hardware: outSmallWin.hardware,
          ),
        );
        await db.saveProjectPricingConfig(
          pid,
          const ProjectPricingConfig(
            modeName: 'actualLength',
            wastePercent: 20.0,
            useItemOwnMaterialSpecs: true,
            selectedThickness: '1.2 มม.',
            selectedColor: 'อบดำ (8816)',
            includeGlass: true,
            selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
            includeHardware: true,
            profitPercent: 25.0,
            profitBaseMode: ProfitBaseMode.materialAndLabor,
            laborMode: LaborCostMode.perSqM,
            laborRate: 400.0,
          ),
        );

        final mock = _V024MockTransport();
        CloudSyncService.instance.transport = mock;

        final syncRes = await CloudSyncService.instance.syncNow();
        expect(syncRes.ok, isTrue);

        // Verify outgoing bundle payload
        final bundleCall = mock.calls
            .firstWhere((c) => c.uri.path.endsWith('/api/sync/bundle'));
        final mutations = bundleCall.body['mutations'] as Map<String, dynamic>;

        // 2-way Push check: companyProfileDiscounts pushed cleanly
        expect(
          mutations['companyProfileDiscounts'],
          {'ALUMET': 30.0, 'ORM': 15.0},
        );

        final projMuts = mutations['projects'] as List<dynamic>;
        expect(projMuts, hasLength(1));
        final pMut = projMuts.first as Map<String, dynamic>;

        // pricingConfigJson includes profitBaseMode (Web wire format) + brandProfileDiscounts
        final cfgDecoded =
            jsonDecode(pMut['pricingConfigJson'] as String) as Map<String, dynamic>;
        expect(cfgDecoded['profitBaseMode'], 'materialPlusLabor');
        expect(
          ProjectPricingConfig.fromJson(cfgDecoded).profitBaseMode,
          ProfitBaseMode.materialAndLabor,
        );
        expect(
          ProjectPricingConfig.fromJson(
            const {'profitBaseMode': 'materialAndLabor'},
          ).profitBaseMode,
          ProfitBaseMode.materialAndLabor,
        );
        expect(cfgDecoded['brandProfileDiscounts'], {'ALUMET': 30.0, 'ORM': 15.0});

        // itemsJson has rich spec, imageUrl & real per-item cost-allocated selling prices
        final itemsJson = pMut['itemsJson'] as List<dynamic>;
        expect(itemsJson, hasLength(2));

        final doorItem = itemsJson[0] as Map<String, dynamic>;
        final winItem = itemsJson[1] as Map<String, dynamic>;

        expect(doorItem['specTitle'], contains('D1'));
        expect(doorItem['specSubtitle'], contains('ALUMET'));
        expect(doorItem['specSubtitle'], contains('ห้องรับแขก'));
        expect(doorItem['specSubtitle'], contains('อบดำ (8816)'));
        expect(doorItem['specSubtitle'], contains('กระจกเขียวตัดแสง'));
        expect(doorItem['sizeSummary'], contains('3200 × 2100'));
        expect(doorItem['imageUrl'], '/assets/profiles/nex_pat_s4.png');
        expect(doorItem['totalUnits'], 1);
        expect((doorItem['openingAreaSqM'] as num).toDouble(), closeTo(6.72, 0.05));
        expect((doorItem['allocatedMaterialCost'] as num).toDouble(), greaterThan(0));
        expect((doorItem['laborCost'] as num).toDouble(), greaterThan(0));

        expect(winItem['specTitle'], contains('W1'));
        expect(winItem['specSubtitle'], contains('ห้องน้ำ'));
        expect(winItem['sizeSummary'], contains('600 × 900'));
        expect(winItem['imageUrl'], '/assets/profiles/nex_pat_win1.png');
        expect(winItem['totalUnits'], 1);
        expect((winItem['openingAreaSqM'] as num).toDouble(), closeTo(0.54, 0.05));

        final doorPrice = (doorItem['unitSellingPrice'] as num).toDouble();
        final winPrice = (winItem['unitSellingPrice'] as num).toDouble();
        expect(doorPrice, greaterThan(0));
        expect(winPrice, greaterThan(0));
        // Real per-item allocation: huge 3.2m x 2.1m 4-panel sliding door MUST be > 2x small 0.6m x 0.9m window!
        expect(doorPrice, greaterThan(winPrice * 2.0));
        expect(
          PricingEngine.round2(
            (doorItem['sellingPrice'] as num).toDouble() +
                (winItem['sellingPrice'] as num).toDouble(),
          ),
          closeTo((pMut['sellingSubtotal'] as num).toDouble(), 0.05),
        );

        // 2-way Pull check: dirty flag cleared + server company.profileDiscountsJson applied locally!
        expect(await db.isCompanyDiscountsDirty(), isFalse);
        final afterDefs = await db.getShopSelectionDefaults();
        expect(afterDefs.brandProfileDiscounts, {'ALUMET': 25.0, 'ORM': 10.0});
        expect(PricingEngine.activeBrandProfileDiscounts, {'ALUMET': 25.0, 'ORM': 10.0});
      },
    );
  });

  group('v0.2.4 — ErpDocumentPdfGenerator with Pattern Image Column', () {
    test(
      'ErpDocLineModel preserves imageUrl and ErpDocumentPdfGenerator builds valid PDF with embedded pattern diagrams',
      () async {
        // Backward compatibility when imageUrl omitted
        final legacyLine = ErpDocLineModel.fromJson(const {
          'itemCode': '01',
          'description': 'รายการเดิม',
          'quantity': 1,
          'unit': 'ชุด',
          'unitPrice': 5000,
          'lineTotal': 5000,
        });
        expect(legacyLine.imageUrl, '');

        // Roundtrip with imageUrl
        final richLine = const ErpDocLineModel(
          itemCode: 'D1',
          description: 'D1 · ประตูบานเลื่อนแบ่ง 4 เปิดกลาง',
          subText:
              'โปรไฟล์ ALUMET รุ่น NEX 200 · ความหนา 1.2 มม. · อบดำ (8816)\nกระจกเขียวตัดแสง หนา 6 มม. · เสริมมุ้งไฟเบอร์\nขนาด: 3200 × 2100 มม.',
          imageUrl: '/assets/profiles/nex_pat_s4.png',
          quantity: 1,
          unit: 'ชุด',
          unitPrice: 28500.0,
          lineTotal: 28500.0,
        );
        final rehydrated = ErpDocLineModel.fromJson(richLine.toJson());
        expect(rehydrated.imageUrl, '/assets/profiles/nex_pat_s4.png');

        final docWithImages = ErpDocumentModel(
          id: 'doc_v024_img',
          docType: 'QT',
          docNumber: 'QT2026120001',
          issueDate: '2026-12-07',
          customerName: 'คุณลูกค้าทดสอบ รูปผังบาน',
          projectName: 'บ้านพักอาศัย 2 ชั้น',
          subtotal: 34500.0,
          priceBeforeVat: 34500.0,
          vatAmount: 2415.0,
          grandTotal: 36915.0,
          netPayable: 36915.0,
          items: [
            richLine,
            const ErpDocLineModel(
              itemCode: 'W1',
              description: 'W1 · หน้าต่างบานเปิดเดี่ยว',
              subText:
                  'โปรไฟล์ ALUMET รุ่น NEX 200 · อบขาว (8911)\nกระจกฝ้า หนา 5 มม.\nขนาด: 600 × 900 มม.',
              imageUrl: 'assets/profiles/nex_pat_win1.png',
              quantity: 1,
              unit: 'ชุด',
              unitPrice: 6000.0,
              lineTotal: 6000.0,
            ),
          ],
          updatedAt: '2026-12-07T08:00:00.000Z',
        );

        final docNoImages = ErpDocumentModel(
          id: 'doc_v024_noimg',
          docType: 'QT',
          docNumber: 'QT2026120002',
          issueDate: '2026-12-07',
          customerName: 'คุณลูกค้าทดสอบ ไม่มีรูป',
          subtotal: 34500.0,
          priceBeforeVat: 34500.0,
          vatAmount: 2415.0,
          grandTotal: 36915.0,
          netPayable: 36915.0,
          items: [
            const ErpDocLineModel(
              itemCode: 'D1',
              description: 'D1 · ประตูบานเลื่อนแบ่ง 4 เปิดกลาง',
              quantity: 1,
              unit: 'ชุด',
              unitPrice: 28500.0,
              lineTotal: 28500.0,
            ),
          ],
          updatedAt: '2026-12-07T08:00:00.000Z',
        );

        const shop = ShopInfo(
          shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
          phone: '081-234-5678',
          taxId: '0135565024403',
        );

        final pdfWithImgBytes = await ErpDocumentPdfGenerator.build(
          doc: docWithImages,
          shop: shop,
          copyMode: 'BOTH',
          testFontsDir: 'assets/fonts',
        );
        final pdfNoImgBytes = await ErpDocumentPdfGenerator.build(
          doc: docNoImages,
          shop: shop,
          copyMode: 'BOTH',
          testFontsDir: 'assets/fonts',
        );

        expect(pdfWithImgBytes, isNotEmpty);
        expect(utf8.decode(pdfWithImgBytes.sublist(0, 5)), '%PDF-');
        // Embedded PNG pattern diagrams make the PDF noticeably larger than text-only
        expect(pdfWithImgBytes.length, greaterThan(pdfNoImgBytes.length));
      },
    );
  });

  group('v0.2.4 — Dealer Discount UI Dialog & ShopInfoScreen', () {
    testWidgets(
      'ShopInfoScreen opens DealerProfileDiscountsDialog, updates ALUMET discount to 30%, persists and marks dirty',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: ShopInfoScreen()),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        final btn = find.byKey(const ValueKey('shop_info_dealer_discounts_btn'));
        await tester.ensureVisible(btn);
        await tester.pumpAndSettle();
        await tester.tap(btn);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        // Tap 30% quick preset for ALUMET
        final preset30 = find.byKey(const ValueKey('dealer_alumet_preset_30'));
        await tester.ensureVisible(preset30);
        await tester.tap(preset30);
        await tester.pumpAndSettle();

        // Save dialog
        await tester.tap(find.byKey(const ValueKey('dealer_discount_save_btn')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        final defs = await tester.runAsync(
          () => AppDatabase.instance.getShopSelectionDefaults(),
        );
        final dirty = await tester.runAsync(
          () => AppDatabase.instance.isCompanyDiscountsDirty(),
        );
        expect(defs?.brandProfileDiscounts['ALUMET'], 30.0);
        expect(PricingEngine.activeBrandProfileDiscounts['ALUMET'], 30.0);
        expect(dirty, isTrue);
      },
    );
  });
}
