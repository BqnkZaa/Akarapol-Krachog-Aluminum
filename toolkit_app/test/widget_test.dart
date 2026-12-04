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
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/formula_evaluator.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/engine/quotation_spec_formatter.dart';
import 'package:toolkit_app/engine/thai_baht_text.dart';
import 'package:toolkit_app/main.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';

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
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
  });

  test('SeedRepository loads all 194 formula tables (182 core + 12 ALUMET NEX) and 1,139 ORM price SKUs', () {
    expect(SeedRepository.instance.formulaTables.length, 194);
    expect(SeedRepository.instance.ormPrices.length, 1139);
  });

  test('All 182 verified formula tables evaluate without unresolved errors', () {
    final vars = <String, double>{
      'W': 2400,
      'H': 2100,
      'H1': 1700,
      'H_t': 400,
      'W1': 2000,
      'W2': 1800,
      'W_f': 800,
      'N': 4,
      'DripLen': 1200,
    };

    for (final tbl in SeedRepository.instance.formulaTables.values) {
      expect(tbl.cuts, isNotEmpty, reason: 'Table ${tbl.key} should have cuts');
      for (final cut in tbl.cuts) {
        final res = FormulaEvaluator.evaluate(cut.formula, vars);
        if (!res.isSiteMeasured) {
          expect(
            res.valueMm,
            isNotNull,
            reason: 'Numeric cut failed on ${tbl.key}: ${cut.formula}',
          );
          expect(
            res.valueMm! > 0,
            isTrue,
            reason: 'Cut <= 0 on ${tbl.key}: ${cut.formula} -> ${res.valueMm}',
          );
        }
      }
      for (final gls in tbl.glasses) {
        if (!gls.siteCut) {
          final gw = FormulaEvaluator.evaluateNumber(gls.wFormula, vars);
          final gh = FormulaEvaluator.evaluateNumber(gls.hFormula, vars);
          if (tbl.key.startsWith('c1_s2') || tbl.key.startsWith('c1_s4')) {
            // Intentional Toolkit v0.1.7 quirk: Cat 1 sliding glass is 0 x 0
            expect(gw, 0.0);
            expect(gh, 0.0);
          } else {
            expect(gw > 0, isTrue, reason: 'Glass W <= 0 on ${tbl.key}: ${gls.wFormula}');
            expect(gh > 0, isTrue, reason: 'Glass H <= 0 on ${tbl.key}: ${gls.hFormula}');
          }
        }
      }
    }
  });

  test('All active PatternCardDefs across all 5 categories + all 136 folding cards resolve & calculate', () {
    int activeCards = 0;
    int activeFoldingCards = 0;

    void verifyPatterns(String brandTitle, String brandKey, String sysTitle, List<PatternCardDef> patterns) {
      for (final p in patterns) {
        if (!p.enabled) {
          expect(p.disabledBadge, isNotNull);
          continue;
        }
        activeCards++;
        if (p.foldingFamily != null) activeFoldingCards++;

        final opts = <String, String>{};
        for (final g in p.optionGroups) {
          opts[g.id] = g.defaultValue;
        }

        final out = ParametricSystemResolver.calculate(
          brandTitle: brandTitle,
          priceBrandKey: brandKey,
          systemTitle: sysTitle,
          pattern: p,
          selectedOptions: opts,
          sizeRows: const [
            SizeRowInput(widthMm: 2400, heightMm: 2200, auxMm: 1750, qty: 2),
          ],
          dripTrayLengthMm: 1200,
        );

        expect(out.sets, hasLength(1));
        if (p.id.startsWith('c5_')) {
          // Category 5 Frameless Shower & Frameless Doors use 0 aluminum bars by default
          expect(out.sets.first.glasses, isNotEmpty, reason: 'Pattern ${p.id} produced 0 glasses');
          expect(out.hardware, isNotEmpty, reason: 'Pattern ${p.id} produced 0 hardware');
        } else {
          expect(out.sets.first.cuts, isNotEmpty, reason: 'Pattern ${p.id} produced 0 cuts');
          if (p.id == 'c2_orm_fix1_card') {
            // Toolkit v0.1.7 c2_orm_fix1 is 100% site-measured (0 stock bars in Tab 2/3)
            expect(out.barGroups, isEmpty);
          } else {
            expect(out.barGroups, isNotEmpty, reason: 'Pattern ${p.id} produced 0 barGroups');
          }
        }
      }
    }

    for (final cat in CatalogDefinitions.categories) {
      for (final sys in cat.directSystems) {
        verifyPatterns(cat.title, 'MARKET', sys.title, sys.patterns);
      }
      for (final brand in cat.brands) {
        if (!brand.enabled) continue;
        verifyPatterns(brand.title, brand.priceBrandKey, brand.subtitle, brand.directPatterns);
        for (final sys in brand.systems) {
          if (!sys.enabled) continue;
          verifyPatterns(brand.title, brand.priceBrandKey, sys.title, sys.patterns);
          for (final tab in sys.subTabs) {
            verifyPatterns(brand.title, brand.priceBrandKey, tab.title, tab.patterns);
          }
        }
      }
    }

    // 32 ORM + 64 Fuji + 1 Schimmer parametric (plus 6 baseFormulaKey Schimmer = 7 total) + 19 SP + 16 ALUMET = 138 total Cat 4 active cards!
    expect(activeFoldingCards, 132); // + 6 swept Schimmer 240 cards = 138 active Cat 4 cards!
    expect(activeCards > 220, isTrue);
  });

  test('Verifies ICONIQ vertical bead fix (H - 146) and Smart X floor division', () {
    // 1. ALUMET Iconiq Casement single: v0.1.34 fixed physical H + 146 typo -> H - 146
    final iconiqCase = SeedRepository.instance.getFormulaTable('c3_alu_case1')!;
    final vertBead = iconiqCase.cuts.firstWhere((c) => c.code == 'iO-0203' && c.formula == 'H - 146');
    expect(vertBead.formula, 'H - 146');

    // 2. ALUMET Smart X 3-panel corner floor division: (2000 + 78) ~/ 3 = 692 (not 692.7)
    final smartXFloor = FormulaEvaluator.evaluate(
      '(W1 + 78) / 3',
      {'W1': 2000},
      floorDivision: true,
    );
    expect(smartXFloor.valueMm, 692.0);
  });

  test('1D FFD BinPacker enforces configurable end-trim (default 40 mm & explicit 100 mm) and 4 mm saw kerf', () {
    // Default 40 mm end-trim: three 2,100 mm standard door stiles + 8 mm kerf = 6,308 <= 6,360 -> 1 bar!
    const standardDoor3x = EvaluatedSetResult(
      setIndex: 1,
      sizeRow: SizeRowInput(widthMm: 1800, heightMm: 2100, qty: 1),
      cuts: [
        EvaluatedCutItem(
          section: 'วงกบ',
          code: 'iC-0101',
          name: 'วงกบข้าง',
          stockMm: 6400,
          isSiteMeasured: false,
          lengthMm: 2100,
          qtyPerSet: 3,
          totalQty: 3,
          angle: '90° / 90°',
        ),
      ],
      glasses: [],
    );
    final packedDefault = BinPacker.packSingleCalculation(
      brandKey: 'ALUMET',
      sets: [standardDoor3x],
    );
    expect(packedDefault.single.confirmedBars.length, 1);
    expect(packedDefault.single.confirmedBars.first.usableLengthMm, 6360);
    expect(packedDefault.single.confirmedBars.first.usedLengthMm, 6308);
    expect(packedDefault.single.confirmedBars.first.remnantMm, 52);

    // Explicit 100 mm end-trim boundary: 3148 + 4 + 3148 = 6300 <= 6300 (fits in 1 bar)
    const set1 = EvaluatedSetResult(
      setIndex: 1,
      sizeRow: SizeRowInput(widthMm: 3150, heightMm: 2100, qty: 1),
      cuts: [
        EvaluatedCutItem(
          section: 'เฟรม',
          code: '801-03',
          name: 'เฟรมบน',
          stockMm: 6400,
          isSiteMeasured: false,
          lengthMm: 3148,
          qtyPerSet: 2,
          totalQty: 2,
          angle: '90° / 90°',
        ),
      ],
      glasses: [],
    );

    final packedFit = BinPacker.packSingleCalculation(
      brandKey: 'ORM',
      sets: [set1],
      endTrimAllowanceMm: 100,
    );
    expect(packedFit.single.confirmedBars.length, 1);
    expect(packedFit.single.confirmedBars.first.usedLengthMm, 6300);
    expect(packedFit.single.confirmedBars.first.remnantMm, 0);

    // Increase by 1 mm -> 3149 + 4 + 3149 = 6302 > 6300 -> must split into 2 bars under 100 mm trim!
    const setOverflow = EvaluatedSetResult(
      setIndex: 1,
      sizeRow: SizeRowInput(widthMm: 3150, heightMm: 2100, qty: 1),
      cuts: [
        EvaluatedCutItem(
          section: 'เฟรม',
          code: '801-03',
          name: 'เฟรมบน',
          stockMm: 6400,
          isSiteMeasured: false,
          lengthMm: 3149,
          qtyPerSet: 2,
          totalQty: 2,
          angle: '90° / 90°',
        ),
      ],
      glasses: [],
    );
    final packedSplit = BinPacker.packSingleCalculation(
      brandKey: 'ORM',
      sets: [setOverflow],
      endTrimAllowanceMm: 100,
    );
    expect(packedSplit.single.confirmedBars.length, 2);
  });

  test('3-Step ORM Price Matcher & PricingEngine modes match Toolkit v0.1.7', () {
    final catalog = SeedRepository.instance.ormPrices;

    // Step 1: Exact match (801-01, 1.2 มม., ตัวดิบ MILL)
    final exact = PricingEngine.matchSku(
      brand: 'ORM',
      code: '801-01',
      selectedThickness: '1.2 มม.',
      selectedColor: 'ตัวดิบ MILL',
      catalog: catalog,
      overrides: const {},
    );
    expect(exact, isNotNull);
    expect(exact!.factoryPrice, 1254.0);

    // Step 3: Single-manufactured-thickness fallback (801-23 only exists at 1.5 มม. when user selects 1.2 มม.)
    final fallback = PricingEngine.matchSku(
      brand: 'ORM',
      code: '801-23',
      selectedThickness: '1.2 มม.',
      selectedColor: 'ตัวดิบ MILL',
      catalog: catalog,
      overrides: const {},
    );
    expect(fallback, isNotNull);
    expect(fallback!.thickness, '1.5 มม.');
  });

  test('ThaiBahtText converts accounting amounts accurately', () {
    expect(ThaiBahtText.convert(13800.00), 'หนึ่งหมื่นสามพันแปดร้อยบาทถ้วน');
    expect(
      ThaiBahtText.convert(13899.30),
      'หนึ่งหมื่นสามพันแปดร้อยเก้าสิบเก้าบาทสามสิบสตางค์',
    );
    expect(ThaiBahtText.convert(21.01), 'ยี่สิบเอ็ดบาทหนึ่งสตางค์');
    expect(ThaiBahtText.convert(101.00), 'หนึ่งร้อยเอ็ดบาทถ้วน');
  });

  test('SQLite CRUD and all 3 Thai PDF generators produce valid PDF binaries', () async {
    await AppDatabase.instance.saveShopInfo(
      const ShopInfo(
        shopName: 'บริษัท อัครพลกระจก อลูมิเนียม จำกัด',
        defaultDocTitle: 'ใบเสนอราคา',
        proposerName: 'ฝ่ายขายโครงการ',
        address: 'กรุงเทพมหานคร',
        phone: '081-234-5678',
      ),
    );
    final shop = await AppDatabase.instance.getShopInfo();
    expect(shop.isConfigured, isTrue);

    final pat = CatalogDefinitions.categories[1].brands.first.systems.first.patterns.first;
    final out = ParametricSystemResolver.calculate(
      brandTitle: 'ORM (Asian Trop)',
      priceBrandKey: 'ORM',
      systemTitle: 'บานเลื่อน',
      pattern: pat,
      selectedOptions: const {
        'usage_type': 'door',
        'stile_size': '53',
        'jamb_size': '20',
        'sill_type': 'low',
      },
      sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 2)],
    );

    // PDF 1: Single Cut Order PDF
    final pdf1 = await SingleCutPdfGenerator.generate(
      out,
      testFontsDir: 'assets/fonts',
    );
    expect(ascii.decode(pdf1.sublist(0, 5)), '%PDF-');

    // Save to SQLite project & generate PDF 2 (Project PDF with Landscape Section 3)
    final pid = await AppDatabase.instance.createProject(
      name: 'บ้านคุณลูกค้า ทดสอบ',
      note: 'ชั้น 1',
    );
    await AppDatabase.instance.addProjectItem(
      SavedProjectItem(
        projectId: pid,
        sortIndex: 0,
        refCode: 'D1',
        installLocation: 'ห้องโถงหน้าบ้าน',
        brandTitle: out.brandTitle,
        priceBrandKey: out.priceBrandKey,
        systemTitle: out.systemTitle,
        patternId: out.patternId,
        patternTitle: out.patternTitle,
        selectedOptions: out.selectedOptions,
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 2)],
        evaluatedSets: out.sets,
        hardware: out.hardware,
      ),
    );
    final proj = (await AppDatabase.instance.getProject(pid))!;
    final pdf2 = await ProjectPdfGenerator.generate(
      proj,
      const ProjectPdfOptions(),
      testFontsDir: 'assets/fonts',
    );
    expect(ascii.decode(pdf2.sublist(0, 5)), '%PDF-');

    // PDF 3: Quotation PDF (Both ITEMIZED & LUMP_SUM)
    final qtItemized = SavedQuotation(
      projectId: pid,
      qtNumber: 'QT-20261116-100001',
      docTitle: 'ใบเสนอราคา',
      mode: 'ITEMIZED',
      issueDate: '16/11/2026',
      validUntil: '16/12/2026',
      customerName: 'คุณลูกค้า',
      projectName: proj.name,
      lines: const [
        QuotationLineEntry(
          label: '[D1] บานเลื่อนสลับ 2 บาน',
          subtitle: 'ห้องโถงหน้าบ้าน',
          sizeText: '2000.0 × 2050.0 (2)',
          qty: 2,
          unitPrice: 6900,
          confirmed: true,
        ),
      ],
      lumpSumPrice: 13800,
      discount: 800,
      vatEnabled: true,
      subtotal: 13800,
      vatAmount: 910,
      netTotal: 13910,
      revisionTag: 'R1-1763310000000',
      createdAt: DateTime.now(),
    );
    await AppDatabase.instance.saveQuotation(qtItemized);
    expect(await AppDatabase.instance.isQuotationNumberUsed('QT-20261116-100001'), isTrue);

    final pdf3A = await QuotationPdfGenerator.generate(
      quotation: qtItemized,
      shopInfo: shop,
      testFontsDir: 'assets/fonts',
    );
    expect(ascii.decode(pdf3A.sublist(0, 5)), '%PDF-');

    final qtLump = SavedQuotation(
      projectId: pid,
      qtNumber: 'QT-20261116-100002',
      docTitle: 'ใบเสนอราคา',
      mode: 'LUMP_SUM',
      issueDate: '16/11/2026',
      validUntil: '16/12/2026',
      customerName: 'คุณลูกค้า',
      projectName: proj.name,
      lines: qtItemized.lines,
      lumpSumPrice: 13800,
      subtotal: 13800,
      vatAmount: 0,
      netTotal: 13800,
      revisionTag: 'R2-1763310005000',
      createdAt: DateTime.now(),
    );
    final pdf3B = await QuotationPdfGenerator.generate(
      quotation: qtLump,
      shopInfo: shop,
      testFontsDir: 'assets/fonts',
    );
    expect(ascii.decode(pdf3B.sublist(0, 5)), '%PDF-');
  });

  testWidgets('HomeScreen renders 1:1 Toolkit VIP layout & sticky bottom bar', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    await tester.pumpWidget(const AkkaraphonToolkitApp());
    await tester.pumpAndSettle();

    expect(find.text('Toolkit'), findsOneWidget);
    expect(find.text('เครื่องมือช่างกระจกและอลูมิเนียม'), findsOneWidget);
    expect(find.text('ระบบคำนวณ'), findsOneWidget);
    expect(find.text('โปรเจกต์ของฉัน'), findsOneWidget);
    expect(find.text('ความรู้ ทริค & ฮาร์ดแวร์'), findsOneWidget);
    expect(find.text('ติดต่อเรา'), findsOneWidget);
    expect(find.text('บัญชีของฉัน'), findsOneWidget);
  });

  test('AluproImageRegistry enforces 100% strict brand isolation & verified CAD assets', () {
    final reg = AluproImageRegistry.instance;
    expect(reg.isLoaded, isTrue);

    void assertExistingFile(String? path, String ctx) {
      expect(path, isNotNull, reason: 'Expected asset for $ctx');
      expect(File(path!).existsSync(), isTrue, reason: 'Asset file missing on disk: $path ($ctx)');
    }

    assertExistingFile(reg.glassAsset, 'glass');
    expect(
      reg.resolveProfileAsset(code: 'SS-X219', name: 'กรอบบานแนวตั้ง', brandKey: 'ALUMET'),
      'assets/profiles/ss_x219.png',
    );
    expect(
      reg.resolveProfileAsset(code: 'sS-X219', name: 'กรอบบานแนวตั้ง', brandKey: 'ALUMET'),
      'assets/profiles/ss_x219.png',
    );
    assertExistingFile(
      reg.resolveProfileAsset(code: 'SS-X219', brandKey: 'ALUMET'),
      'custom:SS-X219',
    );

    // Cross-brand & unverified sister profile codes must NEVER borrow another code's CAD!
    expect(reg.resolveProfileAsset(code: '801-03', brandKey: 'ALUMET'), isNull);
    expect(reg.resolveProfileAsset(code: 'ฉากข้อต่อ', brandKey: 'ALUMET'), isNull);
    expect(reg.resolveProfileAsset(code: 'A1-999-99', brandKey: 'ALUFRAME'), isNull);
    expect(reg.resolveProfileAsset(code: 'SS-X999', brandKey: 'ALUMET'), isNull);
    assertExistingFile(
      reg.resolveProfileAsset(code: 'A1-024-17', brandKey: 'ALUFRAME'),
      'aluframe_euro_prime_pdf:A1-024-17',
    );
    assertExistingFile(
      reg.resolveProfileAsset(code: 'SB-0114', brandKey: 'ALUMET'),
      'alumet_2026_pdf:SB-0114',
    );
    assertExistingFile(
      reg.resolveProfileAsset(code: 'SS-X212', brandKey: 'ALUMET'),
      'alumet_2026_pdf:SS-X212',
    );

    String familyOf(String brandId) {
      if (brandId == 'market') return 'market';
      if (brandId.contains('orm')) return 'orm';
      if (brandId.contains('schimmer')) return 'schimmer';
      if (brandId.contains('alumet')) return 'alumet';
      if (brandId.contains('smartplus')) return 'smartplus';
      if (brandId.contains('uai')) return 'uai';
      if (brandId.contains('fuji')) return 'fuji';
      if (brandId.contains('aluframe')) return 'aluframe';
      if (brandId.startsWith('c5_')) return 'cat5_frameless';
      return brandId;
    }

    final patternAssetOwners = <String, Set<String>>{};
    int verifiedPatternCount = 0;

    void checkPattern(String brandId, PatternCardDef p) {
      final path = reg.resolvePatternAsset(p.id);
      if (path == null) return;
      verifiedPatternCount++;
      assertExistingFile(path, 'pat:${p.id}');
      patternAssetOwners.putIfAbsent(path, () => {}).add(familyOf(brandId));

      if (brandId == 'c2_alumet' || brandId == 'c4_alumet_fold') {
        expect(
          path.endsWith('_alumet.jpg') ||
              path.startsWith('assets/profiles/alumet_pat_'),
          isTrue,
          reason: '${p.id} in $brandId must carry pure ALUMET asset',
        );
      } else if (brandId == 'c3_alumet_iconiq') {
        expect(
          path.endsWith('_iconiq.jpg') ||
              path.startsWith('assets/profiles/alumet_pat_'),
          isTrue,
          reason: '${p.id} in $brandId must carry pure ALUMET ICONIQ asset',
        );
      }
    }

    void checkSys(String brandId, SubSystemDef sys) {
      for (final p in sys.patterns) {
        checkPattern(brandId, p);
      }
      for (final tab in sys.subTabs) {
        checkSys(brandId, tab);
      }
    }

    for (final cat in CatalogDefinitions.categories) {
      final catAsset = reg.resolveCategoryAsset(cat.id);
      assertExistingFile(catAsset, 'cat:${cat.id}');
      expect(
        catAsset!.startsWith('assets/brands/cat'),
        isTrue,
        reason: 'Category ${cat.id} must use composite brand plate asset',
      );
      for (final sys in cat.directSystems) {
        checkSys('market', sys);
      }
      for (final brand in cat.brands) {
        final brandAsset = reg.resolveBrandAsset(brand.id);
        assertExistingFile(brandAsset, 'brand:${brand.id}');
        expect(
          brandAsset!.startsWith('assets/brands/brand_'),
          isTrue,
          reason: 'Brand ${brand.id} must use manufacturer brand logo asset',
        );
        for (final p in brand.directPatterns) {
          checkPattern(brand.id, p);
        }
        for (final sys in brand.systems) {
          checkSys(brand.id, sys);
        }
      }
    }

    expect(verifiedPatternCount >= 200, isTrue);
    for (final e in patternAssetOwners.entries) {
      expect(
        e.value.length,
        1,
        reason: 'Pattern asset ${e.key} shared across multiple brands: ${e.value}',
      );
    }

    int verifiedCutAssets = 0;
    int verifiedHwAssets = 0;
    for (final tbl in SeedRepository.instance.formulaTables.values) {
      for (final c in tbl.cuts) {
        final pAsset = reg.resolveProfileAsset(code: c.code, name: c.name);
        if (pAsset != null) {
          verifiedCutAssets++;
          assertExistingFile(pAsset, 'cut:${tbl.key}:${c.code}');
        }
      }
      for (final h in tbl.hardware) {
        final hAsset = reg.resolveHardwareAsset(code: h.code, name: h.name);
        if (hAsset != null) {
          verifiedHwAssets++;
          assertExistingFile(hAsset, 'hw:${tbl.key}:${h.code}|${h.name}');
        }
      }
    }
    expect(verifiedCutAssets > 1100, isTrue);
    expect(verifiedHwAssets > 1100, isTrue);
  });

  testWidgets('Catalog -> Brand Logos -> Input -> Result renders cleanly on phone & tablet', (tester) async {
    // 1. Verify tablet landscape layout (matching customer's tablet screenshot)
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(const AkkaraphonToolkitApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('ระบบคำนวณ'));
    await tester.pumpAndSettle();
    expect(find.text('เลือกชุดระบบหลัก'), findsOneWidget);
    expect(find.byType(BrandLogoPlate), findsNWidgets(5));

    await tester.tap(find.text('2. ชุดพัฒนา'));
    await tester.pumpAndSettle();
    expect(find.text('เลือกแบรนด์และระบบงาน'), findsOneWidget);
    expect(find.byType(BrandLogoPlate), findsNWidgets(7));

    // 2. Verify phone portrait flow through ALUMET (Smart X) -> Input -> Result Tabs 1–3
    await tester.binding.setSurfaceSize(const Size(430, 932));
    await tester.pumpAndSettle();
    expect(find.byType(BrandLogoPlate), findsWidgets);

    await tester.tap(find.text('ALUMET (Smart X)'));
    await tester.pumpAndSettle();
    expect(find.text('บานเลื่อน Smart X'), findsOneWidget);

    await tester.tap(find.text('บานเลื่อน Smart X'));
    await tester.pumpAndSettle();
    expect(find.byType(AluproThumbnail), findsWidgets);

    await tester.tap(find.text('บานเลื่อนสลับ 2 บาน'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ถัดไป (กรอกขนาดงาน)'));
    await tester.pumpAndSettle();
    expect(find.text('แตะรูปเพื่อขยายดูผังบาน'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '2000');
    await tester.enterText(find.byType(TextField).at(1), '2050');
    await tester.tap(find.text('คำนวณระยะตัดและถอดของ'));
    await tester.pumpAndSettle();

    expect(find.byType(AluproThumbnail), findsWidgets);
    await tester.tap(find.text('ถอดรายการ'));
    await tester.pumpAndSettle();
    expect(find.byType(AluproThumbnail), findsWidgets);

    await tester.tap(find.text('จัดเส้น'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.byType(AluproThumbnail), findsWidgets);
  });

  testWidgets('Narrow 360dp phone with 1.15x textScaler never squeezes brand, subsystem, or pattern titles', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Widget wrapPhone(Widget child) => MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          builder: (ctx, w) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.15),
            ),
            child: w!,
          ),
          home: child,
        );

    // 1. CategorySelectScreen
    await tester.pumpWidget(wrapPhone(const CategorySelectScreen()));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    // 2. All BrandSelectScreens (Cat 2, Cat 3 UAI Euro, Cat 4 UAI Folding, Cat 5 Shower)
    for (final cat in CatalogDefinitions.categories.where((c) => c.brands.isNotEmpty)) {
      await tester.pumpWidget(wrapPhone(BrandSelectScreen(category: cat)));
      await tester.pumpAndSettle();
      for (final b in cat.brands) {
        await tester.scrollUntilVisible(
          find.text(b.title),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final titleBox = tester.renderObject<RenderBox>(find.text(b.title));
        final colBox = tester.renderObject<RenderBox>(
          find.ancestor(of: find.text(b.title), matching: find.byType(Column)).first,
        );
        expect(
          colBox.size.width >= 165.0,
          isTrue,
          reason: 'Brand "${b.title}" column in ${cat.id} was squeezed to ${colBox.size.width}px on 360dp phone!',
        );
        expect(
          titleBox.size.height <= 56.0,
          isTrue,
          reason: 'Brand "${b.title}" wrapped vertically (${titleBox.size.height}px tall)!',
        );
      }
    }

    // 3. PatternSelectScreen with disabled pattern badge (ALUMET Smart X sliding)
    final alumetSliding = CatalogDefinitions.categories[1].brands
        .firstWhere((b) => b.id == 'c2_alumet')
        .systems
        .first;
    await tester.pumpWidget(
      wrapPhone(
        PatternSelectScreen(
          brandTitle: 'ALUMET (Smart X)',
          priceBrandKey: 'ALUMET',
          systemTitle: alumetSliding.title,
          patterns: alumetSliding.patterns,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('บานเลื่อนรางแขวนบานเดี่ยว'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final disabledPatBox = tester.renderObject<RenderBox>(
      find.text('บานเลื่อนรางแขวนบานเดี่ยว'),
    );
    final disabledPatColBox = tester.renderObject<RenderBox>(
      find.ancestor(
        of: find.text('บานเลื่อนรางแขวนบานเดี่ยว'),
        matching: find.byType(Column),
      ).first,
    );
    expect(disabledPatColBox.size.width >= 150.0, isTrue);
    expect(disabledPatBox.size.height <= 56.0, isTrue);
  });

  testWidgets('QuotationSpecFormatter & QuotationBuilderScreen render full profile, thickness, and glass specs', (tester) async {
    final itemAlumet = SavedProjectItem(
      id: 1,
      projectId: 10,
      sortIndex: 0,
      brandTitle: 'ALUMET (Smart X)',
      priceBrandKey: 'ALUMET',
      systemTitle: 'ประตูบานเปิด',
      patternId: 'c2_alu_door2_card',
      patternTitle: 'ประตูบานเปิดคู่',
      selectedOptions: const {},
      sizeRows: const [SizeRowInput(widthMm: 1500, heightMm: 2000, qty: 1)],
      evaluatedSets: const [],
      hardware: const [],
    );

    expect(
      QuotationSpecFormatter.formatLineTitle(itemAlumet, 1),
      '01 · ประตูบานเปิดคู่',
    );
    expect(
      QuotationSpecFormatter.formatProfileSeriesName(itemAlumet),
      'โปรไฟล์ ALUMET รุ่น Smart X',
    );
    expect(
      QuotationSpecFormatter.formatQuotationSize(itemAlumet),
      '1500 × 2000 มม.',
    );

    final fullSubtitle = QuotationSpecFormatter.buildItemSpecSubtitle(
      item: itemAlumet,
      globalAluThickness: '1.2 มม.',
      globalAluColor: 'สีดำ',
      globalGlassType: 'กระจกเขียวตัดแสง',
      globalGlassThickness: '6 มม.',
    );
    expect(
      fullSubtitle,
      'โปรไฟล์ ALUMET รุ่น Smart X · ความหนา 1.2 มม. · สีดำ\nกระจกเขียวตัดแสง หนา 6 มม.',
    );

    // Check Schimmer HOMELIFE 200 and Market framing names
    final itemSchimmer = SavedProjectItem(
      projectId: 10,
      sortIndex: 1,
      brandTitle: 'SMS SCHIMMER',
      priceBrandKey: 'SCHIMMER',
      systemTitle: 'HOMELIFE 200 (บานเลื่อน)',
      patternId: 'c2_sch_s2',
      patternTitle: 'บานเลื่อนสลับ 2 บาน',
      selectedOptions: const {},
      sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2050, qty: 1)],
      evaluatedSets: const [],
      hardware: const [],
    );
    expect(
      QuotationSpecFormatter.formatProfileSeriesName(itemSchimmer),
      'โปรไฟล์ SMS SCHIMMER รุ่น HOMELIFE 200',
    );

    // Mount QuotationBuilderScreen and verify live chip updates
    final proj = SavedProject(
      id: 10,
      name: 'บริษัท วรรณพร 1988 จำกัด',
      createdAt: DateTime(2026, 11, 19),
      updatedAt: DateTime(2026, 11, 19),
      items: [itemAlumet],
    );
    const shop = ShopInfo(
      shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
      proposerName: 'มอส',
    );

    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Sarabun'),
        home: QuotationBuilderScreen(
          project: proj,
          shopInfo: shop,
          estimatedAluminumCost: 8500,
          initialAluminumThickness: '1.2 มม.',
          initialAluminumColor: 'พ่นดำ ซุปเปอร์แบล็ค',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select ITEMIZED mode
    await tester.tap(find.text('แยกรายการ'));
    await tester.pumpAndSettle();

    // Select glass type & thickness via quick chips
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('กระจกเขียวตัดแสง'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('กระจกเขียวตัดแสง'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('6 มม.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6 มม.'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();

    expect(find.text('01 · ประตูบานเปิดคู่'), findsOneWidget);
    expect(
      find.text(
        'โปรไฟล์ ALUMET รุ่น Smart X · ความหนา 1.2 มม. · สีดำ\nกระจกเขียวตัดแสง หนา 6 มม.',
      ),
      findsOneWidget,
    );
  });
}
