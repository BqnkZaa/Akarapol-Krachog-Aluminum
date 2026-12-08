import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _Round7MockTransport implements CloudHttpTransport {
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

  group('v0.3.9 Round 7 Audit Regressions — Sync, Defaults, Hardware Qty, CSV & Tombstones', () {
    test(
      'Test 1: Pulled formula override with dynamic mosquito code preserves server updatedAt and never marks dirty on reloadFormulaOverrides',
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

        final mock = _Round7MockTransport()
          ..handler = (uri, body, headers) async => CloudHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'serverTime': '2026-12-09T10:00:10.000Z',
                  'hasMore': false,
                  'appliedProjectIds': [],
                  'rejectedProjectIds': [],
                  'appliedStockTxnIds': [],
                  'rejectedStockTxnIds': [],
                  'delta': {
                    'projects': [],
                    'formulaOverrides': [
                      {
                        'patternId': 'pat_r7_mosquito',
                        'updatedAt': '2026-12-09T10:00:05.000Z',
                        'formulaJson': jsonEncode({
                          'patternId': 'pat_r7_mosquito',
                          'updatedAt': '2026-12-09T10:00:00.000Z',
                          'formulaTable': {
                            'key': 'pat_r7_mosquito',
                            'header': 'Mosquito Strip Test',
                            'cuts': [],
                            'glasses': [],
                            'hardware': [
                              {
                                'code': 'MS-CORNER-F',
                                'name': 'ฉากเข้ามุมมุ้งลวด',
                                'qtyText': '4 ชิ้น',
                              },
                            ],
                          },
                        }),
                      },
                    ],
                    'customSystems': [],
                    'priceOverrides': [],
                    'contacts': [],
                    'documents': [],
                    'employees': [],
                    'payrollRuns': [],
                    'expenses': [],
                    'whtCerts': [],
                    'inventoryItems': [],
                    'stockTransactions': [],
                  },
                }),
              );
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);

        // Must NOT be marked dirty (zero infinite loop & zero STAFF dirty write!)
        expect(await AppDatabase.instance.isFormulaOverrideDirty('pat_r7_mosquito'), isFalse);
        expect(await AppDatabase.instance.countPendingSyncItems(), 0);

        // Stored updatedAt must match authoritative server m['updatedAt'], NOT embedded older JSON timestamp
        final ov = await AppDatabase.instance.getFormulaOverride('pat_r7_mosquito');
        expect(ov, isNotNull);
        expect(ov!.updatedAt.toUtc().toIso8601String(), '2026-12-09T10:00:05.000Z');
        expect(ov.formulaTable.hardware, isEmpty);

        await db.close();
      },
    );

    test(
      'Test 2: Concurrent local deletion of dirty CustomProfileSystem is preserved when server returns forceDeltaIds',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_owner',
            email: 'owner@test.local',
            displayName: 'Owner',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await AppDatabase.instance.saveLastSyncedAt('2026-12-09T09:00:00.000Z');
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        const emptyTable = VerifiedFormulaTable(
          key: 'r7_del_race',
          header: 'Race Delete Test',
          cuts: [],
          glasses: [],
          hardware: [],
        );
        final now = DateTime.now().toUtc();
        await AppDatabase.instance.upsertCustomProfileSystem(
          CustomProfileSystem(
            id: 'r7_del_race',
            categoryId: 'cat2_pattana',
            brandId: 'orm',
            brandTitle: 'ORM',
            priceBrandKey: 'ORM',
            systemTitle: 'บานเลื่อน',
            patternTitle: 'Will Be Deleted Mid-Sync',
            formulaTable: emptyTable,
            createdAt: now,
            updatedAt: now,
          ),
          markDirty: true,
        );

        final mock = _Round7MockTransport()
          ..handler = (uri, body, headers) async {
            // Simulate user deleting the custom system locally while push HTTP request is in-flight!
            await AppDatabase.instance.deleteCustomProfileSystem('r7_del_race', markDirty: true);
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-09T10:05:00.000Z',
                'hasMore': false,
                'appliedProjectIds': [],
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': [],
                'forceDeltaIds': {
                  'customSystems': ['r7_del_race'],
                },
                'delta': {
                  'projects': [],
                  'formulaOverrides': [],
                  'customSystems': [
                    {
                      'id': 'r7_del_race',
                      'categoryId': 'cat2_pattana',
                      'brandId': 'orm',
                      'brandTitle': 'ORM',
                      'priceBrandKey': 'ORM',
                      'systemTitle': 'บานเลื่อน',
                      'patternTitle': 'Server Active Copy',
                      'formulaJson': jsonEncode(emptyTable.toJson()),
                      'enabled': true,
                      'createdAt': '2026-12-09T08:00:00.000Z',
                      'updatedAt': '2026-12-09T09:50:00.000Z',
                    },
                  ],
                  'priceOverrides': [],
                  'contacts': [],
                  'documents': [],
                  'employees': [],
                  'payrollRuns': [],
                  'expenses': [],
                  'whtCerts': [],
                  'inventoryItems': [],
                  'stockTransactions': [],
                },
              }),
            );
          };
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);

        // Local concurrent deletion MUST be preserved (NOT resurrected!) and remain dirty for next sync
        final remaining = await AppDatabase.instance.listCustomProfileSystems();
        expect(remaining.where((s) => s.id == 'r7_del_race'), isEmpty);
        expect(await AppDatabase.instance.isCustomSystemDirty('r7_del_race'), isTrue);

        await db.close();
      },
    );

    test(
      'Test 3: CloudSyncService project push honors ShopSelectionDefaults when ProjectPricingConfig is not yet saved',
      () async {
        final db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_owner',
            email: 'owner@test.local',
            displayName: 'Owner',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        await AppDatabase.instance.saveShopSelectionDefaults(
          const ShopSelectionDefaults(
            pricingMode: 'fullBars',
            pricingWastePct: 0.0,
            pricingIncludeGlass: false,
            pricingIncludeHw: false,
            pricingUseItemOwnSpecs: false,
          ),
        );

        final pid = await AppDatabase.instance.createProject(name: 'Shop Default Pricing Proj');
        final brand = CatalogDefinitions.categories[1].brands.first;
        final pattern = brand.systems.first.patterns.first;
        final selOpts = {
          for (final g in pattern.optionGroups) g.id: g.defaultValue,
        };
        const rows = [SizeRowInput(widthMm: 1200, heightMm: 1200, qty: 1)];
        final calcOut = ParametricSystemResolver.calculate(
          brandTitle: brand.title,
          priceBrandKey: brand.priceBrandKey,
          systemTitle: brand.systems.first.title,
          pattern: pattern,
          selectedOptions: selOpts,
          sizeRows: rows,
        );
        await AppDatabase.instance.addProjectItem(
          SavedProjectItem(
            projectId: pid,
            sortIndex: 0,
            brandTitle: calcOut.brandTitle,
            priceBrandKey: calcOut.priceBrandKey,
            systemTitle: calcOut.systemTitle,
            patternId: calcOut.patternId,
            patternTitle: calcOut.patternTitle,
            selectedOptions: selOpts,
            sizeRows: rows,
            evaluatedSets: calcOut.sets,
            hardware: calcOut.hardware,
          ),
        );

        Map<String, dynamic>? pushedProj;
        final mock = _Round7MockTransport()
          ..handler = (uri, body, headers) async {
            final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
            final projs = (muts['projects'] as List<dynamic>?) ?? const [];
            if (projs.isNotEmpty) {
              pushedProj = Map<String, dynamic>.from(projs.first as Map);
            }
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-09T10:10:00.000Z',
                'hasMore': false,
                'appliedProjectIds': projs.map((p) => (p as Map)['id']).toList(),
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': [],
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
                  'inventoryItems': [],
                  'stockTransactions': [],
                },
              }),
            );
          };
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);
        expect(pushedProj, isNotNull);

        // Because shop defaults disabled glass & hardware, both must be 0.0!
        expect(pushedProj!['glassCost'], 0.0);
        expect(pushedProj!['hardwareCost'], 0.0);
        final rawPricingCfg = pushedProj!['pricingConfigJson'];
        final pricingCfg = rawPricingCfg is String
            ? jsonDecode(rawPricingCfg) as Map<String, dynamic>
            : Map<String, dynamic>.from(rawPricingCfg as Map);
        expect(pricingCfg['modeName'], 'fullBars');
        expect(pricingCfg['wastePercent'], 0.0);
        expect(pricingCfg['includeGlass'], isFalse);
        expect(pricingCfg['includeHardware'], isFalse);

        await db.close();
      },
    );

    test(
      'Test 4: Decimal hardware quantities in qtyText aggregate accurately without corrupting unit or zeroing',
      () async {
        final db = await freshDb();
        const table = VerifiedFormulaTable(
          key: 'r7_dec_hw',
          header: 'Decimal Hardware Test',
          cuts: [],
          glasses: [],
          hardware: [
            HardwareItemSpec(code: 'SIL-01', name: 'ซิลิโคนใส', qtyText: '1.5 หลอด'),
            HardwareItemSpec(code: 'RUB-01', name: 'ยางอัดกระจก', qtyText: '0.5 ม้วน'),
          ],
        );
        final customSys = CustomProfileSystem(
          id: 'r7_dec_sys',
          categoryId: 'cat2_pattana',
          brandId: 'orm',
          brandTitle: 'ORM',
          priceBrandKey: 'ORM',
          systemTitle: 'บานเลื่อน',
          patternTitle: 'Decimal HW Pattern',
          formulaTable: table,
          createdAt: DateTime.utc(2026, 12, 9),
          updatedAt: DateTime.utc(2026, 12, 9),
        );
        await AppDatabase.instance.upsertCustomProfileSystem(customSys, markDirty: false);
        await SeedRepository.instance.reloadCustomSystems();

        // 1 set -> 1.5 หลอด & 0.5 ม้วน
        final out1 = ParametricSystemResolver.calculate(
          brandTitle: customSys.brandTitle,
          priceBrandKey: customSys.priceBrandKey,
          systemTitle: customSys.systemTitle,
          pattern: customSys.toPatternCardDef(),
          selectedOptions: const {},
          sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1)],
        );
        final sil1 = out1.hardware.firstWhere((h) => h.code == 'SIL-01');
        final rub1 = out1.hardware.firstWhere((h) => h.code == 'RUB-01');
        expect(sil1.effectiveQty, 1.5);
        expect(sil1.unitOrNote, 'หลอด');
        expect(rub1.effectiveQty, 0.5);
        expect(rub1.unitOrNote, 'ม้วน');

        // 2 sets -> 3 หลอด & 1 ม้วน
        final out2 = ParametricSystemResolver.calculate(
          brandTitle: customSys.brandTitle,
          priceBrandKey: customSys.priceBrandKey,
          systemTitle: customSys.systemTitle,
          pattern: customSys.toPatternCardDef(),
          selectedOptions: const {},
          sizeRows: const [SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 2)],
        );
        final sil2 = out2.hardware.firstWhere((h) => h.code == 'SIL-01');
        final rub2 = out2.hardware.firstWhere((h) => h.code == 'RUB-01');
        expect(sil2.effectiveQty, 3.0);
        expect(sil2.unitOrNote, 'หลอด');
        expect(rub2.effectiveQty, 1.0);
        expect(rub2.unitOrNote, 'ม้วน');

        await AppDatabase.instance.deleteCustomProfileSystem('r7_dec_sys', markDirty: false);
        await SeedRepository.instance.reloadCustomSystems();
        await db.close();
      },
    );

    test(
      'Test 5: buildInventoryStockCsv emits plain numeric -1000 and 1000 without comma-apostrophe mangling',
      () {
        const item = ErpInventoryItemModel(
          id: 'inv_neg1k',
          skuCode: '=EVIL()',
          name: 'สกรูทดสอบ',
          brand: 'ORM',
          unit: 'ตัว',
          unitCost: 2.5,
          qtyOnHand: -1000.0,
          minStock: 1000.0,
          updatedAt: '2026-12-09T00:00:00.000Z',
        );
        final csv = buildInventoryStockCsv([item], canSeeCost: true);
        expect(csv, contains("'=EVIL()"));
        expect(csv, contains(',-1000,1000,'));
        expect(csv, isNot(contains("'-1,000")));
      },
    );

    test(
      'Test 6: Active ERP record getters return null for soft-deleted rows (preventing resurrection)',
      () async {
        final db = await freshDb();
        const now = '2026-12-09T08:00:00.000Z';

        await AppDatabase.instance.upsertErpEmployee(
          const ErpEmployeeModel(
            id: 'emp_del_1',
            empCode: '099',
            fullName: 'Deleted Emp',
            wageType: 'DAILY',
            baseWageRate: 500,
            updatedAt: now,
            deletedAt: now,
            syncStatus: 'synced',
          ),
        );
        await AppDatabase.instance.upsertErpPayrollRun(
          const ErpPayrollRunModel(
            id: 'run_del_1',
            runCode: 'PR2026120099',
            title: 'Deleted Run',
            cycleType: 'BIWEEKLY',
            periodStart: '2026-12-01',
            periodEnd: '2026-12-15',
            payDate: '2026-12-16',
            updatedAt: now,
            deletedAt: now,
            syncStatus: 'synced',
          ),
        );
        await AppDatabase.instance.upsertErpExpense(
          const ErpExpenseModel(
            id: 'exp_del_1',
            expNumber: 'EXP2026120099',
            expenseDate: '2026-12-09',
            vendorName: 'Deleted Vendor',
            description: 'Deleted Expense',
            totalAmount: 1000,
            updatedAt: now,
            deletedAt: now,
            syncStatus: 'synced',
          ),
        );
        await AppDatabase.instance.upsertErpWhtCert(
          const ErpWhtCertModel(
            id: 'wht_del_1',
            certNumber: 'WT2026120099',
            payeeName: 'Deleted Payee',
            paymentDate: '2026-12-09',
            amountPaid: 1000,
            whtRate: 3,
            whtAmount: 30,
            updatedAt: now,
            deletedAt: now,
            syncStatus: 'synced',
          ),
        );

        expect(await AppDatabase.instance.getErpEmployee('emp_del_1'), isNull);
        expect(await AppDatabase.instance.getErpPayrollRun('run_del_1'), isNull);
        expect(await AppDatabase.instance.getErpExpense('exp_del_1'), isNull);
        expect(await AppDatabase.instance.getErpWhtCert('wht_del_1'), isNull);

        await db.close();
      },
    );
  });
}
