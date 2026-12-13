import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/pdf_fonts.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'package:toolkit_app/services/thai_tax_lookup_service.dart';

class _NoopTransport implements CloudHttpTransport {
  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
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
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
    AluproImageRegistry.instance.syncHardwareCatalogImages(
      SeedRepository.instance.hardwareRates,
    );
  });

  tearDown(() {
    debugPatternPhotoPickerOverride = null;
    ThaiTaxLookupService.instance.httpGetOverride = null;
  });

  Future<Database> freshOwnerDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.markPricingNoticeSeen();
    await AppDatabase.instance.setCloudSessionExpired(false);
    CloudSyncService.instance.transport = _NoopTransport();
    await AppDatabase.instance.saveCloudSession(
      const CloudSession(
        serverUrl: 'https://example.test',
        token: 'owner-tok',
        userId: 'u_owner',
        email: 'admin@akkaraphon.local',
        displayName: 'เจ้าของร้าน',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2099-12-31T00:00:00Z',
      ),
    );
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  Future<void> flushRealAsync(WidgetTester tester, {int rounds = 12}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 35)),
      );
    }
    await tester.pumpAndSettle();
  }

  Uint8List buildSamplePngBytes() {
    final canvas = img.Image(width: 96, height: 72);
    img.fill(canvas, color: img.ColorRgb8(24, 96, 212));
    return Uint8List.fromList(img.encodePng(canvas));
  }

  List<PatternCardDef> collectAllBuiltInPatterns() {
    final all = <PatternCardDef>[];
    void collectSys(SubSystemDef sys) {
      all.addAll(sys.patterns);
      for (final tab in sys.subTabs) {
        collectSys(tab);
      }
    }

    for (final cat in CatalogDefinitions.categories) {
      for (final sys in cat.directSystems) {
        collectSys(sys);
      }
      for (final b in cat.brands) {
        all.addAll(b.directPatterns);
        for (final sys in b.systems) {
          collectSys(sys);
        }
      }
    }
    return all;
  }

  group('v0.3.25 — Project Customer on Save, Per-Size Item Split & Pattern Photos', () {
    test('1. All 700 enabled built-in patterns (including all 16 Smart X Folding patterns) resolve existing diagram assets on disk', () {
      final patterns =
          collectAllBuiltInPatterns().where((p) => p.enabled).toList();
      expect(patterns.length, greaterThanOrEqualTo(700));

      final missingIds = <String>[];
      final missingFiles = <String>[];

      for (final p in patterns) {
        final resolved = AluproImageRegistry.instance.resolvePatternAsset(p.id);
        if (resolved == null || resolved.isEmpty) {
          missingIds.add(p.id);
          continue;
        }
        if (!File(resolved).existsSync()) {
          missingFiles.add('${p.id} -> $resolved');
        }
      }

      expect(missingIds, isEmpty, reason: 'Patterns missing image mapping: $missingIds');
      expect(missingFiles, isEmpty, reason: 'Patterns pointing to missing asset files: $missingFiles');

      // Specifically check the Smart X Folding patterns shown in customer screenshot
      for (final fid in [
        'fold_alu_2_2_0',
        'fold_alu_4_4_0',
        'fold_alu_5_3_2',
        'fold_alu_6_4_2',
        'fold_alu_7_5_2',
      ]) {
        final path = AluproImageRegistry.instance.resolvePatternAsset(fid);
        expect(path, isNotNull);
        expect(File(path!).existsSync(), isTrue);
      }
    });

    test('2. Custom pattern photo override persists, syncs via __pat_img__:<id>, and renders in A4 Quotation PDF', () async {
      final db = await freshOwnerDb();
      try {
        const pid = 'fold_alu_4_4_0';
        final defaultAsset =
            AluproImageRegistry.instance.resolveDefaultPatternAsset(pid);
        expect(defaultAsset, isNotNull);

        final customUri = encodePatternPhotoBytesToDataUri(buildSamplePngBytes());
        expect(customUri.startsWith('data:image/jpeg;base64,'), isTrue);

        await AppDatabase.instance.saveCustomPatternPhoto(
          patternId: pid,
          imageDataUri: customUri,
          markDirty: true,
        );

        expect(await AppDatabase.instance.hasUserPatternPhoto(pid), isTrue);
        expect(AluproImageRegistry.instance.resolvePatternAsset(pid), customUri);
        expect(
          AluproImageRegistry.instance.resolveDefaultPatternAsset(pid),
          defaultAsset,
        );

        // Verify sync payload emits '__pat_img__:fold_alu_4_4_0'
        final syncPayload =
            await AppDatabase.instance.listFormulaOverridesForSync(
          sinceIso: '2026-01-01T00:00:00Z',
        );
        final match = syncPayload
            .where((m) => m['patternId'] == '__pat_img__:$pid')
            .toList();
        expect(match.length, 1);
        expect(match.first['deletedAt'], isNull);
        final decodedJson =
            jsonDecode(match.first['formulaJson'] as String) as Map<String, dynamic>;
        expect(decodedJson['imageUrl'], customUri);

        // Verify PdfFonts.loadSafeImage & QuotationPdfGenerator decode base64 pattern photo
        final memImg = await PdfFonts.loadSafeImage(customUri);
        expect(memImg, isNotNull);

        final qt = SavedQuotation(
          projectId: 1,
          qtNumber: 'QT-202612-099',
          docTitle: 'ใบเสนอราคา',
          mode: 'ITEMIZED',
          issueDate: '13/12/2026',
          validUntil: '12/01/2027',
          customerName: 'บริษัท ทดสอบบานเฟี้ยม จำกัด',
          customerEntityType: 'CORPORATE',
          customerTaxId: '0135565024403',
          customerBranch: 'สำนักงานใหญ่',
          customerAddress: '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี',
          customerPostalCode: '12170',
          projectName: 'โครงการทดสอบรูปบานเฟี้ยม',
          vatEnabled: true,
          lines: const [
            QuotationLineEntry(
              label: 'ALUMET · 4-4-0 (Interior – No Threshold)',
              subtitle: 'สเปกมาตรฐาน Smart X Folding',
              sizeText: '3200 × 2400 มม.',
              patternId: pid,
              qty: 1,
              unitPrice: 28500,
              confirmed: true,
            ),
          ],
          lumpSumPrice: 28500,
          subtotal: 28500,
          vatAmount: 1995,
          netTotal: 30495,
          revisionTag: 'R1',
          createdAt: DateTime(2026, 12, 13),
        );
        final pdfBytes = await QuotationPdfGenerator.generate(
          shopInfo: const ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            taxId: '0135565024403',
            address: '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี 12170',
          ),
          quotation: qt,
          testFontsDir: 'assets/fonts',
        );
        expect(pdfBytes.length, greaterThan(5000));

        // Reset back to default and verify tombstone
        await AppDatabase.instance.saveCustomPatternPhoto(
          patternId: pid,
          imageDataUri: null,
          markDirty: true,
        );
        expect(
          AluproImageRegistry.instance.resolvePatternAsset(pid),
          defaultAsset,
        );
        final resetSync =
            await AppDatabase.instance.listFormulaOverridesForSync(
          sinceIso: '2026-01-01T00:00:00Z',
        );
        final tomb = resetSync
            .where((m) => m['patternId'] == '__pat_img__:$pid')
            .toList();
        expect(tomb.length, 1);
        expect(tomb.first['deletedAt'], isNotNull);
      } finally {
        await db.close();
      }
    });

    testWidgets('3. PatternSelectScreen lets OWNER/OFFICE change pattern photo at 360x740 @ 1.15x and hides photo edit in Technician Mode', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshOwnerDb();
      });
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await tester.runAsync(() => db.close());
      });

      await tester.binding.setSurfaceSize(const Size(360, 740));
      final cat4 = CatalogDefinitions.categories
          .firstWhere((c) => c.id == 'cat4_folding');
      final alumetFold =
          cat4.brands.firstWhere((b) => b.id == 'c4_alumet_fold');

      final sampleUri = encodePatternPhotoBytesToDataUri(buildSamplePngBytes());
      debugPatternPhotoPickerOverride = (_) async => sampleUri;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 740),
            textScaler: TextScaler.linear(1.15),
          ),
          child: MaterialApp(
            home: PatternSelectScreen(
              brandTitle: alumetFold.title,
              priceBrandKey: alumetFold.priceBrandKey,
              systemTitle: alumetFold.subtitle,
              patterns: alumetFold.directPatterns,
            ),
          ),
        ),
      );
      await flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      final photoBtn = find.byKey(const ValueKey('pat_photo_btn_fold_alu_2_2_0'));
      expect(photoBtn, findsOneWidget);
      await tester.tap(photoBtn);
      await flushRealAsync(tester);

      final galleryBtn = find.byKey(const ValueKey('pat_photo_gallery_btn'));
      expect(galleryBtn, findsOneWidget);
      await tester.tap(galleryBtn);
      await flushRealAsync(tester);

      expect(
        AluproImageRegistry.instance.resolvePatternAsset('fold_alu_2_2_0'),
        sampleUri,
      );

      final doneBtn = find.byKey(const ValueKey('pat_photo_done_btn'));
      await tester.tap(doneBtn);
      await flushRealAsync(tester);

      // Switch to unauthenticated Technician Mode -> photo edit button hidden, custom image remains visible
      await tester.runAsync(() async {
        await AppDatabase.instance.saveCloudSession(null);
        await AppDatabase.instance.setCloudSessionExpired(false);
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pat_photo_btn_fold_alu_2_2_0')),
        findsNothing,
      );
      expect(
        AluproImageRegistry.instance.resolvePatternAsset('fold_alu_2_2_0'),
        sampleUri,
      );
    });

    testWidgets('4. SaveToProjectDialog saves customer info + 13-digit Tax ID lookup AND auto-splits 3 sizes into 3 separate priced items', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshOwnerDb();
        await AppDatabase.instance.saveShopInfo(
          const ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            taxId: '0135565024403',
            address: '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี 12170',
          ),
        );
      });
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await tester.runAsync(() => db.close());
      });

      ThaiTaxLookupService.instance.httpGetOverride = (uri, {headers}) async {
        return (
          statusCode: 200,
          body: jsonEncode({
            'status': {'code': '1000', 'description': 'Success'},
            'data': [
              {
                'cd:OrganizationJuristicPerson': {
                  'cd:OrganizationJuristicID': '0105567250958',
                  'cd:OrganizationJuristicNameTH': 'บริษัท โดรา มีเดีย จำกัด',
                  'cd:OrganizationJuristicBranchName': 'สำนักงานใหญ่',
                  'cd:OrganizationJuristicAddress': {
                    'cr:AddressType': {
                      'cd:AddressNo': '48/26',
                      'cd:Soi': 'รุ่งเรือง',
                      'cd:Road': 'รัชดาภิเษก',
                      'cd:CitySubDivision': {
                        'cr:CitySubDivisionCode': '10170400',
                        'cr:CitySubDivisionTextTH': 'สามเสนนอก',
                      },
                      'cd:City': {
                        'cr:CityCode': '1017',
                        'cr:CityTextTH': 'เขตห้วยขวาง',
                      },
                      'cd:CountrySubDivision': {
                        'cr:CountrySubDivisionTextTH': 'กรุงเทพมหานคร',
                      },
                    },
                  },
                },
              },
            ],
          }),
        );
      };

      final foundNexS4 = CatalogDefinitions.findPatternById('c2_nex_s4_card')!;
      const rows = [
        SizeRowInput(widthMm: 2400, heightMm: 1600, qty: 1),
        SizeRowInput(widthMm: 4500, heightMm: 1600, qty: 1),
        SizeRowInput(widthMm: 3500, heightMm: 1600, qty: 1),
      ];
      final opts = <String, String>{
        for (final g in CatalogDefinitions.effectiveOptionGroupsFor(
            foundNexS4.pattern))
          g.id: g.defaultValue,
        'spec_alu_color': 'อบดำ (8816)',
        'spec_alu_thick': '1.2 มม.',
        'spec_glass_type': 'กระจกใส',
        'spec_glass_thick': '6 มม.',
      };
      final out = ParametricSystemResolver.calculate(
        brandTitle: foundNexS4.brand?.title ?? foundNexS4.category.title,
        priceBrandKey: foundNexS4.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: foundNexS4.system?.title ?? '',
        pattern: foundNexS4.pattern,
        selectedOptions: opts,
        sizeRows: rows,
      );

      await tester.binding.setSurfaceSize(const Size(390, 840));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  key: const ValueKey('open_save_dialog'),
                  onPressed: () {
                    showDialog<void>(
                      context: ctx,
                      builder: (_) => SaveToProjectDialog(
                        output: out,
                        sizeRows: rows,
                      ),
                    );
                  },
                  child: const Text('เปิดบันทึก'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_save_dialog')));
      await flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      // Verify split-by-size checkbox is checked by default for 3 sizes
      final splitCheckbox = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('save_proj_split_sizes_checkbox')),
      );
      expect(splitCheckbox.value, isTrue);

      // Lookup company by 13-digit Tax ID directly inside SaveToProjectDialog
      final taxField = find.byKey(const ValueKey('save_proj_cust_tax_id'));
      await tester.ensureVisible(taxField);
      await tester.pumpAndSettle();
      await tester.enterText(taxField, '0105567250958');
      await tester.pump();

      final lookupBtn = find.byKey(const ValueKey('save_proj_btn_tax_lookup'));
      await tester.ensureVisible(lookupBtn);
      await tester.pumpAndSettle();
      await tester.tap(lookupBtn);
      await flushRealAsync(tester);

      final phoneField = find.byKey(const ValueKey('save_proj_cust_phone'));
      await tester.ensureVisible(phoneField);
      await tester.pumpAndSettle();
      await tester.enterText(phoneField, '081-234-5678');

      await tester.tap(find.byKey(const ValueKey('save_proj_btn_submit')));
      await flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      // Verify saved project in SQLite has customer fields AND 3 split items!
      final projects = await tester.runAsync(
        () => AppDatabase.instance.listProjects(),
      );
      expect(projects, isNotNull);
      expect(projects!.length, 1);
      final savedProj = projects.first;
      expect(savedProj.customerName, 'บริษัท โดรา มีเดีย จำกัด');
      expect(savedProj.customerPhone, '081-234-5678');
      expect(savedProj.customerAddress, contains('10310'));
      expect(savedProj.items.length, 3);
      expect(savedProj.items[0].sizeRows.single.widthMm, 2400);
      expect(savedProj.items[1].sizeRows.single.widthMm, 4500);
      expect(savedProj.items[2].sizeRows.single.widthMm, 3500);

      // Verify draft pre-fills QuotationBuilderScreen AND prices each size separately (2400 < 3500 < 4500)
      final draft = await tester.runAsync(
        () => AppDatabase.instance
            .getProjectQuotationCustomerDraft(savedProj.id!),
      );
      expect(draft, isNotNull);
      expect(draft!.customerName, 'บริษัท โดรา มีเดีย จำกัด');
      expect(draft.customerTaxId, '0105567250958');
      expect(draft.customerPostalCode, '10310');

      final summary = PricingEngine.evaluateProject(
        items: savedProj.items,
        mode: PricingMode.actualLength,
        wastePercent: 20,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        includeGlass: true,
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        fallbackGlassRatePerSqM: 450,
        includeHardware: true,
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: const {},
        useItemOwnMaterialSpecs: true,
      );
      final breakdowns = PricingEngine.evaluateProjectItems(
        items: savedProj.items,
        projectSummary: summary,
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: const {},
        useItemOwnMaterialSpecs: true,
      );
      expect(breakdowns.length, 3);
      expect(
        breakdowns[0].allocatedMaterialCost,
        lessThan(breakdowns[2].allocatedMaterialCost),
      );
      expect(
        breakdowns[2].allocatedMaterialCost,
        lessThan(breakdowns[1].allocatedMaterialCost),
      );

      // Project-wide bar packing still combines cuts across all 3 items
      final packed = BinPacker.packProjectItems(
        savedProj.items,
        separateByItemMaterialSpec: true,
        catalog: SeedRepository.instance.allCatalogPrices,
      );
      expect(packed, isNotEmpty);
    });

    testWidgets('5. Existing combined multi-size item can be split into separate per-size items in 1 tap on ProjectDetailScreen', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshOwnerDb();
      });
      addTearDown(() async {
        await tester.runAsync(() => db.close());
      });

      final foundNexS4 = CatalogDefinitions.findPatternById('c2_nex_s4_card')!;
      const rows = [
        SizeRowInput(widthMm: 2400, heightMm: 1600, qty: 1),
        SizeRowInput(widthMm: 4500, heightMm: 1600, qty: 1),
        SizeRowInput(widthMm: 3500, heightMm: 1600, qty: 1),
      ];
      final out = ParametricSystemResolver.calculate(
        brandTitle: foundNexS4.brand?.title ?? foundNexS4.category.title,
        priceBrandKey: foundNexS4.brand?.priceBrandKey ?? 'ALUMET',
        systemTitle: foundNexS4.system?.title ?? '',
        pattern: foundNexS4.pattern,
        selectedOptions: const {'spec_alu_color': 'อบดำ (8816)'},
        sizeRows: rows,
      );

      late int projId;
      late int combinedItemId;
      await tester.runAsync(() async {
        projId = await AppDatabase.instance.createProject(
          name: 'โปรเจกต์เดิมรวม 3 ขนาด',
          customerName: 'คุณสมชาย ใจดี',
        );
        combinedItemId = await AppDatabase.instance.addProjectItem(
          SavedProjectItem(
            projectId: projId,
            sortIndex: 0,
            refCode: 'W1',
            installLocation: 'ชั้น 1',
            brandTitle: out.brandTitle,
            priceBrandKey: out.priceBrandKey,
            systemTitle: out.systemTitle,
            patternId: out.patternId,
            patternTitle: out.patternTitle,
            selectedOptions: out.selectedOptions,
            sizeRows: rows,
            evaluatedSets: out.sets,
            hardware: out.hardware,
          ),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProjectDetailScreen(projectId: projId),
        ),
      );
      await flushRealAsync(tester);

      expect(find.text('คุณสมชาย ใจดี'), findsOneWidget);
      final splitBtn =
          find.byKey(ValueKey('proj_split_sizes_$combinedItemId'));
      expect(splitBtn, findsOneWidget);

      await tester.ensureVisible(splitBtn);
      await tester.pumpAndSettle();
      await tester.tap(splitBtn);
      await flushRealAsync(tester);

      final updatedProj = await tester.runAsync(
        () => AppDatabase.instance.getProject(projId),
      );
      expect(updatedProj, isNotNull);
      expect(updatedProj!.items.length, 3);
      expect(updatedProj.items[0].refCode, 'W1-1');
      expect(updatedProj.items[1].refCode, 'W1-2');
      expect(updatedProj.items[2].refCode, 'W1-3');
      expect(updatedProj.items[0].installLocation, 'ชั้น 1');
      expect(updatedProj.items[0].sizeRows.single.widthMm, 2400);
      expect(updatedProj.items[1].sizeRows.single.widthMm, 4500);
      expect(updatedProj.items[2].sizeRows.single.widthMm, 3500);
    });
  });
}
