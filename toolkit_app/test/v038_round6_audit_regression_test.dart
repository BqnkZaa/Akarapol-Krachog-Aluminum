import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _Round6MockTransport implements CloudHttpTransport {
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

  group('v0.3.8 Round 6 Audit Regressions — Cache, Sync, Pricing, CSV & UI', () {
    test(
      'Test 1: saveProjectPricingConfig on cold cache never hides other projects saved pricing configs',
      () async {
        final db = await freshDb();
        final p1 = await AppDatabase.instance.createProject(name: 'Project 1');
        final p2 = await AppDatabase.instance.createProject(name: 'Project 2');

        const cfg1 = ProjectPricingConfig(
          profitPercent: 35.0,
          laborMode: LaborCostMode.flatBaht,
          laborRate: 5000.0,
        );
        const cfg2 = ProjectPricingConfig(
          profitPercent: 25.0,
          laborMode: LaborCostMode.perSqM,
          laborRate: 450.0,
        );

        await AppDatabase.instance.saveProjectPricingConfig(p1, cfg1);
        await AppDatabase.instance.saveProjectPricingConfig(p2, cfg2);

        // Simulate cold cache (e.g. cold app start or preserveUnsyncedLocalPricing purge -> _cachedProjectPricingConfigs = null)
        await AppDatabase.instance.purgeSyncedErpCache(
          preserveUnsyncedLocalPricing: true,
        );

        // Saving Project 2 on cold cache MUST NOT poison cache for Project 1
        await AppDatabase.instance.saveProjectPricingConfig(
          p2,
          const ProjectPricingConfig(profitPercent: 28.0),
          markProjectPending: false,
        );

        final loaded1 = await AppDatabase.instance.getProjectPricingConfig(p1);
        final loaded2 = await AppDatabase.instance.getProjectPricingConfig(p2);
        expect(loaded1, isNotNull);
        expect(loaded1!.profitPercent, 35.0);
        expect(loaded1.laborRate, 5000.0);
        expect(loaded2, isNotNull);
        expect(loaded2!.profitPercent, 28.0);

        await db.close();
      },
    );

    test(
      'Test 2: forceDeltaIds authoritative rollback succeeds for local-time CustomProfileSystem via UTC timestamp normalization',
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
        await AppDatabase.instance.saveLastSyncedAt('2026-12-08T09:00:00.000Z');
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

        // Save custom system with LOCAL DateTime (no 'Z', simulating CustomSystemEditorScreen)
        final localNow = DateTime(2026, 12, 8, 15, 30, 0);
        const emptyTable = VerifiedFormulaTable(
          key: 'r6_sys_1',
          header: 'Local Stale Formula',
          cuts: [],
          glasses: [],
          hardware: [],
        );
        await AppDatabase.instance.upsertCustomProfileSystem(
          CustomProfileSystem(
            id: 'r6_sys_1',
            categoryId: 'cat2_pattana',
            brandId: 'orm',
            brandTitle: 'ORM',
            priceBrandKey: 'ORM',
            systemTitle: 'บานเลื่อน',
            patternTitle: 'Local Stale Name',
            formulaTable: emptyTable,
            createdAt: localNow,
            updatedAt: localNow,
          ),
          markDirty: true,
        );

        // Single-roundtrip sync returns forceDeltaIds.customSystems=['r6_sys_1'] + authoritative server row
        final mock = _Round6MockTransport()
          ..handler = (uri, body, headers) async => CloudHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'serverTime': '2026-12-08T12:00:00.000Z',
                  'hasMore': false,
                  'appliedProjectIds': [],
                  'rejectedProjectIds': [],
                  'appliedStockTxnIds': [],
                  'rejectedStockTxnIds': [],
                  'forceDeltaIds': {
                    'customSystems': ['r6_sys_1'],
                  },
                  'delta': {
                    'projects': [],
                    'formulaOverrides': [],
                    'customSystems': [
                      {
                        'id': 'r6_sys_1',
                        'categoryId': 'cat2_pattana',
                        'brandId': 'orm',
                        'brandTitle': 'ORM',
                        'priceBrandKey': 'ORM',
                        'systemTitle': 'บานเลื่อน',
                        'patternTitle': 'Authoritative Server Pattern',
                        'formulaJson': jsonEncode(emptyTable.toJson()),
                        'enabled': true,
                        'createdAt': '2026-12-08T08:00:00.000Z',
                        'updatedAt': '2026-12-08T08:30:00.000Z',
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
        CloudSyncService.instance.transport = mock;

        final res = await CloudSyncService.instance.syncNow();
        expect(res.ok, isTrue);

        final systems = await AppDatabase.instance.listCustomProfileSystems();
        final sys = systems.firstWhere((s) => s.id == 'r6_sys_1');
        expect(sys.patternTitle, 'Authoritative Server Pattern');
        expect(await AppDatabase.instance.isCustomSystemDirty('r6_sys_1'), isFalse);

        await db.close();
      },
    );

    test(
      'Test 3: PricingEngine.evaluate bills BOTH exactCutSumMm and estimatedBars in actualLength mode',
      () {
        const mixedGroup = ProfileBarGroup(
          brand: 'ALUMET',
          code: 'R6-MIX',
          combinedNames: 'เฟรมทดสอบผสม',
          stockLengthMm: 6400,
          confirmedBars: [
            BarAssignment(
              barIndex: 1,
              stockLengthMm: 6400,
              cuts: [],
            ),
          ],
          estimatedBars: 2,
          exactCutSumMm: 3200,
        );
        const sku = OrmPriceSku(
          brand: 'ALUMET',
          code: 'R6-MIX',
          name: 'เฟรมทดสอบผสม',
          thickness: '1.2 มม.',
          color: 'อบดำ (8816)',
          stockM: 6.4,
          factoryPrice: 1000.0,
          inStock: true,
        );

        final summary = PricingEngine.evaluate(
          barGroups: const [mixedGroup],
          glasses: const [],
          hardware: const [],
          ormCatalog: const [sku],
          customOverrides: const {},
          selectedThickness: '1.2 มม.',
          selectedColor: 'อบดำ (8816)',
          mode: PricingMode.actualLength,
          wastePercent: 0.0,
          profitPercent: 0.0,
          includeGlass: false,
          includeHardware: false,
        );

        // Exact cut: 3.2m / 6.4m * 1000 = 500.00; Estimated bars: 2 * 1000 = 2000.00 -> Total = 2500.00!
        expect(summary.aluminumCost, 2500.0);
        expect(summary.lines.first.lineCost, 2500.0);
      },
    );

    test(
      'Test 4: applyBulkPriceAdjustment skips results > 1e12 instead of wedging dirty sync queue',
      () async {
        final db = await freshDb();
        const skuKey = 'ALUMET|R6-CAP|1.2 มม.|อบดำ (8816)';
        await AppDatabase.instance.upsertCustomPrice(
          const CustomPriceOverride(
            skuKey: skuKey,
            brand: 'ALUMET',
            code: 'R6-CAP',
            name: 'เฟรมทดสอบเพดาน',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            pricePerBar: 8e11,
          ),
          markDirty: false,
        );
        await AppDatabase.instance.clearDirtyPriceKeys();

        final catalog = [
          const OrmPriceSku(
            brand: 'ALUMET',
            code: 'R6-CAP',
            name: 'เฟรมทดสอบเพดาน',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            factoryPrice: 8e11,
            customPrice: 8e11,
            inStock: true,
          ),
        ];

        // +100% would produce 1.6e12 (> 1e12 ceiling) -> MUST skip & NOT queue dirty key!
        final count = await AppDatabase.instance.applyBulkPriceAdjustment(
          currentMergedSkus: catalog,
          percentDelta: 100.0,
        );
        expect(count, 0);
        expect(await AppDatabase.instance.isPriceOverrideDirty('PROFILE::$skuKey'), isFalse);

        final stored = await AppDatabase.instance.getAllCustomPrices();
        expect(stored[skuKey]?.pricePerBar, 8e11);

        await db.close();
      },
    );

    test(
      'Test 5: catalogSubSystemTitlesFor filters reserved sentinel __CUSTOM__ and ทั้งหมด',
      () async {
        final db = await freshDb();
        final now = DateTime.now().toUtc();
        const emptyTable = VerifiedFormulaTable(
          key: 'r6_sent',
          header: 'Sentinel Test',
          cuts: [],
          glasses: [],
          hardware: [],
        );
        await AppDatabase.instance.upsertCustomProfileSystem(
          CustomProfileSystem(
            id: 'r6_sent_1',
            categoryId: 'cat2_pattana',
            brandId: 'c2_orm',
            brandTitle: 'ORM',
            priceBrandKey: 'ORM',
            systemTitle: '__CUSTOM__',
            patternTitle: 'Bad Sentinel Pattern',
            formulaTable: emptyTable,
            createdAt: now,
            updatedAt: now,
          ),
          markDirty: false,
        );
        await SeedRepository.instance.reloadCustomSystems();
        final subs = catalogSubSystemTitlesFor('cat2_pattana', brandId: 'c2_orm');
        expect(subs.contains('__CUSTOM__'), isFalse);
        expect(subs.contains('ทั้งหมด'), isFalse);

        await AppDatabase.instance.deleteCustomProfileSystem('r6_sent_1', markDirty: false);
        await SeedRepository.instance.reloadCustomSystems();
        await db.close();
      },
    );

    test(
      'Test 6: Inventory CSV exports neutralize spreadsheet formula injection while keeping negative numbers numeric',
      () {
        const item = ErpInventoryItemModel(
          id: 'inv_csv_1',
          skuCode: '=CMD|calc',
          name: ' +HYPERLINK("https://evil.test")',
          brand: 'ORM',
          unit: 'ชิ้น',
          unitCost: 100.0,
          qtyOnHand: -3.5,
          location: '@SUM(A1:A5)',
          updatedAt: '2026-12-08T00:00:00.000Z',
        );
        final stockCsv = buildInventoryStockCsv([item], canSeeCost: true);
        expect(stockCsv, contains("'=CMD|calc"));
        expect(stockCsv, contains("' +HYPERLINK"));
        expect(stockCsv, contains("'@SUM(A1:A5)"));
        expect(stockCsv, contains(',-3.5,'));

        const txn = ErpStockTxnModel(
          id: 'stk_csv_1',
          txnNumber: 'STK2026120001',
          itemId: 'inv_csv_1',
          txnType: 'OUT',
          qtyDelta: -5.0,
          qtyBefore: 1.5,
          qtyAfter: -3.5,
          unitCost: 100.0,
          refType: 'MANUAL',
          refNumber: '=1+1',
          note: '-cmd|/c calc',
          actorName: 'Staff',
          transactedAt: '2026-12-08',
          createdAt: '2026-12-08T00:00:00.000Z',
        );
        final ledgerCsv = buildStockLedgerCsv(
          [txn],
          {'inv_csv_1': item},
          canSeeCost: true,
        );
        expect(ledgerCsv, contains(',-5.00,'));
        expect(ledgerCsv, contains("'=1+1"));
        expect(ledgerCsv, contains("'-cmd|/c calc"));
      },
    );

    testWidgets(
      'Test 7: DealerProfileDiscountsDialog locks out live when CloudSyncService state downgrades to STAFF',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshDb();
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
        });
        addTearDown(() async {
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: DealerProfileDiscountsDialog(
                initialDiscounts: {'ALUMET': 28.0},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('จำกัดสิทธิ์การใช้งาน'), findsNothing);

        // Live downgrade to STAFF while dialog is still mounted
        await tester.runAsync(() async {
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
        });
        await tester.pump();

        expect(find.text('จำกัดสิทธิ์การใช้งาน'), findsOneWidget);
        expect(find.text('เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น'), findsOneWidget);
      },
    );
  });
}
