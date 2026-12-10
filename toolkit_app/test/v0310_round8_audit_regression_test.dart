import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/material_mutation_helper.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/single_cut_pdf.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'package:toolkit_app/screens/material_editor_sheets.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _Round8MockTransport implements CloudHttpTransport {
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

  group('v0.3.10 Round 8 Audit Regressions — Sync, Formulas, Hardware, PDF & Layout', () {
    test(
      'Test 1: reloadFormulaOverrides preserves dirty flag on imported/dirty override while keeping clean pulled override clean',
      () async {
        final db = await freshDb();

        final dirtyOv = PatternFormulaOverride(
          patternId: 'pat_r8_dirty_import',
          updatedAt: DateTime.utc(2026, 12, 9, 10, 0, 0),
          formulaTable: const VerifiedFormulaTable(
            key: 'pat_r8_dirty_import',
            header: 'Imported Override',
            cuts: [],
            glasses: [],
            hardware: [
              HardwareItemSpec(
                code: 'MS-CORNER-F',
                name: 'ฉากเข้ามุมมุ้งลวด',
                qtyText: '4 ชิ้น',
              ),
            ],
          ),
        );
        final cleanOv = PatternFormulaOverride(
          patternId: 'pat_r8_clean_pull',
          updatedAt: DateTime.utc(2026, 12, 9, 10, 0, 0),
          formulaTable: const VerifiedFormulaTable(
            key: 'pat_r8_clean_pull',
            header: 'Pulled Override',
            cuts: [],
            glasses: [],
            hardware: [
              HardwareItemSpec(
                code: 'MS-CORNER-F',
                name: 'ฉากเข้ามุมมุ้งลวด',
                qtyText: '4 ชิ้น',
              ),
            ],
          ),
        );

        await AppDatabase.instance.saveFormulaOverride(dirtyOv, markDirty: true);
        await AppDatabase.instance.saveFormulaOverride(cleanOv, markDirty: false);

        await SeedRepository.instance.reloadFormulaOverrides();

        expect(
          await AppDatabase.instance.isFormulaOverrideDirty('pat_r8_dirty_import'),
          isTrue,
          reason: 'Locally dirty/imported override must stay dirty after mosquito cleanup',
        );
        expect(
          await AppDatabase.instance.isFormulaOverrideDirty('pat_r8_clean_pull'),
          isFalse,
          reason: 'Clean pulled override must stay clean after mosquito cleanup',
        );

        final cleanedDirty =
            await AppDatabase.instance.getFormulaOverride('pat_r8_dirty_import');
        expect(cleanedDirty?.formulaTable.hardware, isEmpty);

        await db.close();
      },
    );

    test(
      'Test 2: Smart Plus Euro 45° 3-track sliding cards (c3_sp_s2_3t_45_card & c3_sp_s4_3t_45_card) cut full H-68/H-90 without -450mm truncation',
      () {
        PatternCardDef? findCard(String id) {
          for (final cat in CatalogDefinitions.categories) {
            for (final b in cat.brands) {
              for (final s in b.systems) {
                for (final p in [
                  ...s.patterns,
                  ...s.subTabs.expand((t) => t.patterns),
                ]) {
                  if (p.id == id) return p;
                }
              }
            }
          }
          return null;
        }

        for (final cardId in ['c3_sp_s2_3t_45_card', 'c3_sp_s4_3t_45_card']) {
          final card = findCard(cardId);
          expect(card, isNotNull, reason: 'Missing card $cardId');
          final out = ParametricSystemResolver.calculate(
            brandTitle: 'SMART PLUS EURO PROFILE',
            priceBrandKey: 'SMART_PLUS',
            systemTitle: 'เฟรมประกอบ 45°',
            pattern: card!,
            sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)],
            selectedOptions: const {},
          );
          final cuts = out.sets.first.cuts;
          final sashVert = cuts.firstWhere((c) => c.code == '15146');
          expect(
            sashVert.lengthMm,
            closeTo(1932.0, 0.5),
            reason: '$cardId vertical sash 15146 must be H - 68 = 1932mm (not 1482mm)',
          );
          final lockKeeper = cuts.firstWhere((c) => c.code == '15112');
          expect(
            lockKeeper.lengthMm,
            closeTo(1910.0, 0.5),
            reason: '$cardId lock keeper 15112 must be H - 90 = 1910mm (not 1460mm)',
          );
        }
      },
    );

    test(
      'Test 3: Stale-STAFF device pushes project with fieldOnly:true and omits fabricated pricing/status/VAT fields',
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
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        await AppDatabase.instance.createProject(
          name: 'Field Survey Job',
          note: 'Measure note',
        );

        Map<String, dynamic>? pushedProj;
        final mock = _Round8MockTransport()
          ..handler = (uri, body, headers) async {
            final muts = body['mutations'] as Map<String, dynamic>?;
            final projs = muts?['projects'] as List<dynamic>?;
            if (projs != null && projs.isNotEmpty) {
              pushedProj = Map<String, dynamic>.from(projs.first as Map);
            }
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-09T11:00:00.000Z',
                'hasMore': false,
                'appliedProjectIds': pushedProj != null ? [pushedProj!['id']] : [],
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
        expect(pushedProj, isNotNull);
        expect(pushedProj!['fieldOnly'], isTrue);
        expect(pushedProj!.containsKey('pricingConfigJson'), isFalse);
        expect(pushedProj!.containsKey('materialCost'), isFalse);
        expect(pushedProj!.containsKey('grandTotal'), isFalse);
        expect(pushedProj!.containsKey('status'), isFalse);
        expect(pushedProj!.containsKey('vatEnabled'), isFalse);

        await db.close();
      },
    );

    test(
      'Test 4: Phase 1 chunked push mid-sync role change clears appliedProjectIds so Phase 2 full re-pull does NOT exclude chunk-1 projects',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'office-token',
            userId: 'u_off',
            email: 'office@test.local',
            displayName: 'Office',
            role: 'OFFICE',
            canViewPayroll: false,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await AppDatabase.instance.saveLastSyncedAt('2026-12-09T09:00:00.000Z');
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        // Create 4 projects (> maxProjectsPerChunk = 3) so CloudSyncService splits into 2 chunks and enters Phase 1 chunked push
        await AppDatabase.instance.createProject(name: 'Phase1 Role Change Job 1');
        await AppDatabase.instance.createProject(name: 'Phase1 Role Change Job 2');
        await AppDatabase.instance.createProject(name: 'Phase1 Role Change Job 3');
        await AppDatabase.instance.createProject(name: 'Phase1 Role Change Job 4');
        await AppDatabase.instance.upsertErpContact(
          const ErpContactModel(
            id: 'cnt_r8_p1',
            contactType: 'CUSTOMER',
            name: 'Chunk2 Contact',
            updatedAt: '2026-12-09T10:00:00.000Z',
            syncStatus: 'pending',
          ),
        );

        final capturedPayloads = <Map<String, dynamic>>[];
        int callNo = 0;
        final mock = _Round8MockTransport()
          ..handler = (uri, body, headers) async {
            callNo++;
            capturedPayloads.add(Map<String, dynamic>.from(body));
            final muts = body['mutations'] as Map<String, dynamic>? ?? {};
            final projs = (muts['projects'] as List<dynamic>? ?? []);
            final appliedP = projs
                .map((e) => (e as Map)['id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList();
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-09T11:05:00.000Z',
                'hasMore': false,
                'user': {
                  'id': 'u_off',
                  'email': 'office@test.local',
                  'displayName': 'Office',
                  'role': 'STAFF',
                  'canViewPayroll': false,
                },
                'appliedProjectIds': appliedP,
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
        expect(callNo, greaterThanOrEqualTo(2));

        // Final Phase 2 pull call (pushOnly != true) must have since == null AND NO excludeProjectIds
        final pullCall = capturedPayloads.firstWhere(
          (p) => p['pushOnly'] != true,
        );
        expect(pullCall['since'], isNull);
        expect(pullCall.containsKey('excludeProjectIds'), isFalse);

        await db.close();
      },
    );

    test(
      'Test 5: MaterialMutationHelper.updateProjectItemQuantities scales non-area decimal hardware by unit ratio and mosquito mesh by area ratio',
      () {
        const item = SavedProjectItem(
          projectId: 1,
          sortIndex: 0,
          brandTitle: 'TEST',
          priceBrandKey: 'TEST',
          systemTitle: 'SYS',
          patternId: 'pat_r8_hw',
          patternTitle: 'Pattern',
          sizeRows: [
            SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1), // 1.0 m^2
            SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1), // 4.0 m^2
          ],
          selectedOptions: {},
          evaluatedSets: [
            EvaluatedSetResult(
              setIndex: 1,
              sizeRow: SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1),
              cuts: [],
              glasses: [],
            ),
            EvaluatedSetResult(
              setIndex: 2,
              sizeRow: SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1),
              cuts: [],
              glasses: [],
            ),
          ],
          hardware: [
            AggregatedHardwareItem(
              code: 'SIL-01',
              name: 'ซิลิโคนใส',
              decimalQty: 0.50,
              unitOrNote: 'หลอด',
            ),
            AggregatedHardwareItem(
              code: 'MS-MESH-FIBER',
              name: 'ผ้ามุ้งไฟเบอร์',
              decimalQty: 5.00,
              unitOrNote: 'ตร.ม.',
            ),
          ],
        );

        // Old: 2 units, 5.0 m^2. New: 4 units (2.0x), 7.0 m^2 (1.4x)
        final updated =
            MaterialMutationHelper.updateProjectItemQuantities(item, [3, 1]);
        final silicone =
            updated.hardware.firstWhere((h) => h.code == 'SIL-01');
        final mesh =
            updated.hardware.firstWhere((h) => h.code == 'MS-MESH-FIBER');

        expect(silicone.decimalQty, closeTo(1.00, 0.001));
        expect(mesh.decimalQty, closeTo(7.00, 0.001));
      },
    );

    test(
      'Test 6: SingleCutPdfGenerator with spec_glass_type=ไม่รวมกระจก and pricingSummary.includeGlass=true renders glass table cleanly',
      () async {
        const out = CalculationOutput(
          brandTitle: 'ORM',
          priceBrandKey: 'ORM',
          systemTitle: 'บานเลื่อน',
          patternId: 'pat_r8_pdf',
          patternTitle: 'บานเลื่อนสลับ',
          selectedOptions: {'spec_glass_type': 'ไม่รวมกระจก'},
          sets: [
            EvaluatedSetResult(
              setIndex: 1,
              sizeRow: SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1),
              cuts: [],
              glasses: [
                EvaluatedGlassItem(
                  name: 'กระจกบานเลื่อน',
                  siteCut: false,
                  widthMm: 550,
                  heightMm: 1100,
                  totalPanels: 2,
                  setIndex: 1,
                ),
              ],
            ),
          ],
          barGroups: [],
          hardware: [],
        );

        final pricing = PricingEngine.evaluate(
          barGroups: const [],
          mode: PricingMode.actualLength,
          wastePercent: 10,
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: const {},
          glasses: out.sets.first.glasses,
          openingAreaSqM: 1.44,
          hardware: const [],
          includeGlass: true,
          selectedGlassKey: 'GLASS|กระจกใส 6 มม.',
          glassRatePerSqM: 450,
          includeHardware: false,
          hardwareCatalog: const [],
          materialOverrides: const {},
        );
        expect(pricing.includeGlass, isTrue);
        expect(pricing.glassCost, greaterThan(0));

        final pdfBytes = await SingleCutPdfGenerator.generate(
          out,
          pricingSummary: pricing,
        );
        expect(pdfBytes.length, greaterThan(1000));
      },
    );

    testWidgets(
      'Test 7: CustomSystemEditorScreen preserves AuxDimensionType.sideFixWf & fractional hardware price 12.50 without corrupting global rates',
      (tester) async {
        final db = await tester.runAsync(() async {
          final d = await freshDb();
          await signInTestOwner();
          await AppDatabase.instance.upsertCustomMaterialRate(
            const CustomMaterialRateOverride(
              rateKey: 'HW|R8-SCREW|สกรูทดสอบ',
              category: 'HARDWARE',
              code: 'R8-SCREW',
              name: 'สกรูทดสอบ',
              unit: 'ตัว',
              price: 12.50,
            ),
          );
          return d;
        });

        final initialSys = CustomProfileSystem(
          id: 'cust_r8_wf_test',
          categoryId: 'cat2_pattana',
          brandId: 'cust_brand_test',
          brandTitle: 'TEST',
          priceBrandKey: 'TEST',
          systemTitle: 'ประตู+ช่องแสง',
          patternTitle: 'ประตู+ช่องแสงข้าง W_f',
          tableMode: InputTableMode.standardMultiRow,
          auxType: AuxDimensionType.sideFixWf,
          auxLabel: 'กว้างบานประตู W_f (มม.)',
          formulaTable: const VerifiedFormulaTable(
            key: 'cust_r8_wf_test',
            header: 'ประตู+ช่องแสงข้าง W_f',
            cuts: [
              CutPieceSpec(
                section: 'เฟรม',
                code: 'F-01',
                name: 'เฟรมข้าง',
                formula: 'W_f - 36',
                qty: 2,
                qtyText: '2 เส้น',
                angle: '90°',
                stockMm: 6400,
              ),
            ],
            glasses: [],
            hardware: [
              HardwareItemSpec(
                code: 'R8-SCREW',
                name: 'สกรูทดสอบ',
                qtyText: '1.5 ตัว',
              ),
            ],
          ),
          createdAt: DateTime.utc(2026, 12, 9),
          updatedAt: DateTime.utc(2026, 12, 9),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: CustomSystemEditorScreen(initialSystem: initialSys),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();

        final saveBtn = find.text('บันทึก');
        expect(saveBtn, findsOneWidget);
        await tester.tap(saveBtn);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pumpAndSettle();

        final saved = await tester.runAsync(() async {
          final systems = await AppDatabase.instance.listCustomProfileSystems();
          final rates = await AppDatabase.instance.getAllCustomMaterialRates();
          return (systems: systems, rates: rates);
        });

        final savedSys = saved!.systems.firstWhere((s) => s.id == 'cust_r8_wf_test');
        expect(savedSys.auxType, AuxDimensionType.sideFixWf);
        expect(savedSys.auxLabel, 'กว้างบานประตู W_f (มม.)');
        expect(saved.rates['HW|R8-SCREW|สกรูทดสอบ']?.price, closeTo(12.50, 0.001));

        await tester.runAsync(() => db!.close());
      },
    );

    testWidgets(
      'Test 8: Landscape + 220px soft keyboard produces ZERO RenderFlex overflow on CustomPriceScreen, HardwareCatalogScreen, and MaterialEditorSheets',
      (tester) async {
        final db = await tester.runAsync(() async {
          final d = await freshDb();
          await signInTestOwner();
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

        // 1. CustomPriceScreen (Tab 1 & Tab 2)
        await tester.pumpWidget(const MaterialApp(home: CustomPriceScreen()));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('กระจก & อุปกรณ์'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2. HardwareCatalogScreen
        await tester.pumpWidget(const MaterialApp(home: HardwareCatalogScreen()));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 3. showHardwareCatalogPicker & showAluminumCutEditorSheet
        late BuildContext capturedCtx;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) {
                capturedCtx = ctx;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        showHardwareCatalogPicker(context: capturedCtx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.pop(capturedCtx);
        await tester.pumpAndSettle();

        showAluminumCutEditorSheet(
          context: capturedCtx,
          defaultBrandKey: 'ORM',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.pop(capturedCtx);
        await tester.pumpAndSettle();

        await tester.runAsync(() => db!.close());
      },
    );
  });
}
