import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/formula_evaluator.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_wht_50tawi_pdf.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _Round3MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})>
      calls = [];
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
    calls.add((uri: uri, body: body, headers: headers));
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

  group('v0.3.5 Round 3 Audit Regressions — Auth/RBAC & CloudSync', () {
    test('Test 1: HTTP 401 session expiry fails CLOSED (never escalates STAFF to Offline VIP)', () async {
      final db = await freshDb();
      final mock = _Round3MockTransport()
        ..handler = (uri, body, headers) async =>
            const CloudHttpResponse(statusCode: 401, body: '{"error":"Unauthorized"}');
      CloudSyncService.instance.transport = mock;

      await AppDatabase.instance.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://example.test',
          token: 'staff-token',
          userId: 'u_staff',
          email: 'staff@test.local',
          displayName: 'ช่างหนึ่ง',
          role: 'STAFF',
          canViewPayroll: false,
          expiresAt: '2026-12-31T00:00:00Z',
        ),
      );
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      expect(CloudSyncService.instance.state.value.isRestrictedStaff, isTrue);

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isFalse);

      final st = CloudSyncService.instance.state.value;
      expect(st.loggedIn, isFalse);
      expect(st.sessionExpired, isTrue);
      expect(st.isRestrictedStaff, isTrue);
      expect(st.canAccessOffice, isFalse);
      expect(st.canAccessPayroll, isFalse);
      expect(await AppDatabase.instance.isCloudSessionExpired(), isTrue);

      final access = await AppDatabase.instance.getCloudAccessState();
      expect(access.session, isNull);
      expect(access.expired, isTrue);

      // Re-refreshing from local keeps fail-closed expired state & error notice
      await CloudSyncService.instance.refreshStateFromLocal();
      expect(CloudSyncService.instance.state.value.sessionExpired, isTrue);
      expect(CloudSyncService.instance.state.value.canAccessOffice, isFalse);
      expect(CloudSyncService.instance.state.value.lastError, isNotNull);

      await db.close();
    });

    test('Test 2: Corrupted cloud_session_v1 throws FormatException and fails CLOSED', () async {
      final db = await freshDb();
      await db.insert(
        'app_flags',
        {'flag_key': 'cloud_session_v1', 'flag_value': '{not-valid-json'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await expectLater(
        AppDatabase.instance.getCloudSession(),
        throwsA(isA<FormatException>()),
      );

      await CloudSyncService.instance.refreshStateFromLocal();
      final st = CloudSyncService.instance.state.value;
      expect(st.sessionError, isTrue);
      expect(st.isRestrictedStaff, isTrue);
      expect(st.canAccessOffice, isFalse);
      expect(st.canAccessPayroll, isFalse);

      await db.close();
    });

    test('Test 3: STAFF rejectedProjectIds rollback overwrites local pending & clears deleted_at', () async {
      final db = await freshDb();
      await AppDatabase.instance.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://example.test',
          token: 'staff-token',
          userId: 'u_staff',
          email: 'staff@test.local',
          displayName: 'ช่างหนึ่ง',
          role: 'STAFF',
          canViewPayroll: false,
          expiresAt: '2026-12-31T00:00:00Z',
        ),
      );
      await AppDatabase.instance.saveLastSyncedAt('2026-12-08T09:00:00.000Z');

      // Seed a synced QUOTED project locally
      await AppDatabase.instance.applyCloudProjectDelta({
        'id': 'proj_quoted_1',
        'name': 'งานเดิมจากออฟฟิศ',
        'status': 'QUOTED',
        'updatedAt': '2026-12-08T08:00:00.000Z',
        'itemsJson': [],
      });
      final projectsBefore = await AppDatabase.instance.listProjects();
      expect(projectsBefore.length, 1);
      final localId = projectsBefore.first.id!;

      // STAFF attempts to soft-delete the QUOTED project offline (newer timestamp!)
      await AppDatabase.instance.deleteProject(localId);
      expect((await AppDatabase.instance.listProjects()).length, 0);

      final mock = _Round3MockTransport()
        ..handler = (uri, body, headers) async => CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-08T10:00:00.000Z',
                'appliedProjectIds': [],
                'rejectedProjectIds': ['proj_quoted_1'],
                'appliedStockTxnIds': [],
                'delta': {
                  'projects': [
                    {
                      'id': 'proj_quoted_1',
                      'name': 'งานเดิมจากออฟฟิศ',
                      'status': 'QUOTED',
                      'updatedAt': '2026-12-08T08:00:00.000Z',
                      'deletedAt': null,
                      'itemsJson': [],
                    },
                  ],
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
      CloudSyncService.instance.transport = mock;

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isTrue);

      // Project MUST be restored, deleted_at cleared, and pending count == 0!
      final projectsAfter = await AppDatabase.instance.listProjects();
      expect(projectsAfter.length, 1);
      expect(projectsAfter.first.name, 'งานเดิมจากออฟฟิศ');
      final pendingCount = await AppDatabase.instance.countPendingSyncItems();
      expect(pendingCount, 0);

      await db.close();
    });

    test('Test 4: Mid-sync role downgrade resets lastSyncedAt immediately and restarts Phase 2 full pull', () async {
      final db = await freshDb();
      await AppDatabase.instance.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://example.test',
          token: 'office-token',
          userId: 'u_office',
          email: 'office@test.local',
          displayName: 'ฝ่ายบัญชี',
          role: 'OFFICE',
          canViewPayroll: true,
          expiresAt: '2026-12-31T00:00:00Z',
        ),
      );
      await AppDatabase.instance.saveLastSyncedAt('2026-12-08T09:00:00.000Z');
      await AppDatabase.instance.upsertErpContact(
        const ErpContactModel(
          id: 'cnt_existing',
          contactType: 'CUSTOMER',
          name: 'ลูกค้าเดิม',
          updatedAt: '2026-12-08T08:00:00.000Z',
          syncStatus: 'synced',
        ),
      );

      int callIdx = 0;
      final mock = _Round3MockTransport()
        ..handler = (uri, body, headers) async {
          callIdx++;
          if (callIdx == 1) {
            // First request with old `since`: server returns downgraded user (canViewPayroll=false)
            expect(body['since'], '2026-12-08T09:00:00.000Z');
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-08T10:00:00.000Z',
                'user': {
                  'id': 'u_office',
                  'email': 'office@test.local',
                  'displayName': 'ฝ่ายบัญชี',
                  'role': 'OFFICE',
                  'canViewPayroll': false,
                },
                'appliedProjectIds': [],
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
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
          }
          // Second request MUST automatically restart with since == null and repopulate contacts!
          expect(body['since'], isNull);
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': '2026-12-08T10:00:05.000Z',
              'user': {
                'id': 'u_office',
                'email': 'office@test.local',
                'displayName': 'ฝ่ายบัญชี',
                'role': 'OFFICE',
                'canViewPayroll': false,
              },
              'appliedProjectIds': [],
              'rejectedProjectIds': [],
              'appliedStockTxnIds': [],
              'delta': {
                'projects': [],
                'formulaOverrides': [],
                'customSystems': [],
                'priceOverrides': [],
                'contacts': [
                  {
                    'id': 'cnt_existing',
                    'contactType': 'CUSTOMER',
                    'name': 'ลูกค้าเดิม (กู้คืนครบ)',
                    'updatedAt': '2026-12-08T08:00:00.000Z',
                  },
                ],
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
      expect(callIdx, 2);
      final contacts = await AppDatabase.instance.listErpContacts();
      expect(contacts.length, 1);
      expect(contacts.first.name, 'ลูกค้าเดิม (กู้คืนครบ)');
      expect(CloudSyncService.instance.state.value.canViewPayroll, isFalse);
      expect(CloudSyncService.instance.state.value.canAccessPayroll, isFalse);

      await db.close();
    });
  });

  group('v0.3.5 Round 3 Audit Regressions — Engine, Catalog & PDF', () {
    test('Test 5: PricingEngine finite/waste guards, stockM override, case-insensitive profile & 2-pipe Web HW alias', () {
      expect(PricingEngine.round2(double.nan), 0.0);
      expect(PricingEngine.round2(double.infinity), 0.0);
      expect(PricingEngine.round2(-0.0), 0.0);
      expect(FormulaEvaluator.formatMm(double.nan), '0');
      expect(FormulaEvaluator.formatMm(double.infinity), '0');
      expect(QuotationPdfGenerator.formatMoney(double.infinity), '0.00');

      final bd = PricingEngine.computeSellingBreakdown(
        materialCost: double.nan,
        openingAreaSqM: double.infinity,
        laborRate: double.nan,
        profitPercent: double.infinity,
      );
      expect(bd.suggestedSellingPrice, 0.0);

      // Profile stockM override + case-insensitive brand/code
      const seedSku = OrmPriceSku(
        brand: 'ALUMET',
        code: 'SS-X109',
        name: 'กรอบเฟรม',
        thickness: '1.2 มม.',
        color: 'อบดำ (8816)',
        stockM: 6.4,
        factoryPrice: 500.0,
      );
      final mergedProf = PricingEngine.mergeProfileCatalog(
        const [seedSku],
        {
          'alumet|ss-x109|1.2 มม.|อบดำ (8816)': const CustomPriceOverride(
            skuKey: 'alumet|ss-x109|1.2 มม.|อบดำ (8816)',
            brand: 'alumet',
            code: 'ss-x109',
            name: 'กรอบเฟรม',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.0,
            pricePerBar: 600.0,
          ),
        },
      );
      expect(mergedProf.length, 1);
      expect(mergedProf.values.first.effectivePrice, 600.0);
      expect(mergedProf.values.first.stockM, 6.0);

      // Web 2-pipe hardware override (`HW|HD-641|บานพับกลาง`) updates seed rows instead of being shadowed
      final mergedHw = PricingEngine.mergeMaterialRates(
        SeedRepository.instance.hardwareRates,
        {
          'HW|HD-641|บานพับกลาง': const CustomMaterialRateOverride(
            rateKey: 'HW|HD-641|บานพับกลาง',
            category: 'HARDWARE',
            code: 'HD-641',
            name: 'บานพับกลาง',
            unit: 'ชิ้น',
            price: 250.0,
          ),
        },
        category: 'HARDWARE',
      );
      final hd641Rows = mergedHw.where((r) => r.code.toUpperCase() == 'HD-641').toList();
      expect(hd641Rows, isNotEmpty);
      expect(hd641Rows.every((r) => r.effectivePrice == 250.0), isTrue);

      // CatalogDefinitions normalizes 'custom' categoryId to 'cat2_pattana'
      expect(CatalogDefinitions.normalizeCategoryId('custom'), 'cat2_pattana');
      expect(CatalogDefinitions.normalizeCategoryId(''), 'cat2_pattana');
      expect(CatalogDefinitions.normalizeCategoryId('cat3_euro'), 'cat3_euro');
    });

    test('Test 6: ErpWht50TawiPdfGenerator handles 60-line addresses + emoji non-ISO date + Infinity cleanly', () async {
      final longAddr = List.generate(60, (i) => 'บรรทัดที่อยู่ยาวมาก $i ต.บึงกาสาม อ.หนองเสือ').join('\n');
      final cert = ErpWhtCertModel(
        id: 'wht_stress',
        certNumber: 'WT2026120001',
        formType: 'PND3',
        payeeName: 'นายทดสอบ 🚀 ยาวมาก',
        payeeTaxId: '1234567890123',
        payeeAddress: longAddr,
        paymentDate: '8 ธ.ค. 🚀 2569',
        incomeTypeCode: '40_8_SERVICE',
        incomeDescription: 'ค่าติดตั้งบานเลื่อน',
        amountPaid: 10000,
        whtRate: 3,
        whtAmount: 300,
        payerCondition: 'WITHHOLD',
        bahtText: 'สามร้อยบาทถ้วน',
        updatedAt: '2026-12-08T00:00:00Z',
      );
      final shop = ShopInfo(
        shopName: 'ร้านทดสอบ',
        address: longAddr,
      );
      final bytes = await ErpWht50TawiPdfGenerator.build(
        cert: cert,
        shop: shop,
        testFontsDir: 'assets/fonts',
      );
      expect(bytes.length, greaterThan(1000));
    });
  });

  group('v0.3.5 Round 3 Audit Regressions — UI Reactivity & 360x640 Keyboard Overflow', () {
    Future<void> flushRealAsync(WidgetTester tester, {int rounds = 8}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pumpAndSettle();
    }

    testWidgets('Test 7: Background role downgrade immediately updates ErpHubScreen & HardwareCatalogScreen', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshDb();
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_1',
            email: 'owner@test.local',
            displayName: 'เจ้าของร้าน',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      addTearDown(() async => tester.runAsync(() => db.close()));

      await tester.pumpWidget(const MaterialApp(home: ErpHubScreen()));
      await flushRealAsync(tester);
      expect(find.text('ใบสั่งซื้อ (PO)'), findsOneWidget);

      // Simulate background sync role downgrade OWNER -> STAFF
      await tester.runAsync(() async {
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_1',
            email: 'owner@test.local',
            displayName: 'เจ้าของร้าน',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      await flushRealAsync(tester);

      expect(find.text('ใบสั่งซื้อ (PO)'), findsNothing);
      expect(find.text('บัญชีสิทธิ์ช่างหน้างาน (STAFF)'), findsOneWidget);

      // Also verify HardwareCatalogScreen drops prices immediately on downgrade
      await tester.runAsync(() async {
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_1',
            email: 'owner@test.local',
            displayName: 'เจ้าของร้าน',
            role: 'OWNER',
            canViewPayroll: true,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      await tester.pumpWidget(const MaterialApp(home: HardwareCatalogScreen()));
      await flushRealAsync(tester);
      expect(find.textContaining('฿'), findsWidgets);

      await tester.runAsync(() async {
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'owner-token',
            userId: 'u_1',
            email: 'owner@test.local',
            displayName: 'เจ้าของร้าน',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2026-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });
      await flushRealAsync(tester);
      expect(find.textContaining('฿'), findsNothing);
    });

    testWidgets('Test 8: ErpInventoryScreen, ProjectStockIssueSheet & PoStockReceiveSheet have ZERO overflow at 360x640 @ 1.15x with keyboard kb=300', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshDb();
        await AppDatabase.instance.ensureHardwareInventorySeeded(
          SeedRepository.instance.visibleHardwareRates,
        );
      });
      addTearDown(() async => tester.runAsync(() => db.close()));

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });

      final overflowErrors = <String>[];
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed')) {
          overflowErrors.add(msg);
        } else {
          origOnError?.call(details);
        }
      };
      addTearDown(() => FlutterError.onError = origOnError);

      // 1. ErpInventoryScreen Tab 1 & Tab 3 with kb=300 @ 1.15x
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(360, 640),
              viewInsets: EdgeInsets.only(bottom: 300),
              textScaler: TextScaler.linear(1.15),
            ),
            child: ErpInventoryScreen(),
          ),
        ),
      );
      await flushRealAsync(tester);
      await tester.tap(find.text('Stock Card'));
      await tester.pumpAndSettle();
      expect(overflowErrors, isEmpty, reason: 'ErpInventoryScreen overflowed: $overflowErrors');

      // 2. ProjectStockIssueSheet & PoStockReceiveSheet with kb=300 @ 1.15x + error banner
      final proj = SavedProject(
        id: 1,
        name: 'โปรเจกต์ทดสอบจอเล็กมาก',
        createdAt: DateTime(2026, 12, 8),
        updatedAt: DateTime(2026, 12, 8),
        items: const [],
      );
      final po = ErpDocumentModel(
        id: 'po_test_1',
        docType: 'PO',
        docNumber: 'PO2026120001',
        status: 'PENDING',
        issueDate: '2026-12-08',
        customerName: 'ร้านอุปกรณ์ทดสอบ',
        grandTotal: 1500,
        items: const [
          ErpDocLineModel(
            itemCode: 'AKL-SMBF001',
            description: 'ลูกล้อบานเลื่อน',
            quantity: 5,
            unit: 'ชุด',
            unitPrice: 300,
            lineTotal: 1500,
          ),
        ],
        updatedAt: '2026-12-08T00:00:00Z',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              viewInsets: EdgeInsets.only(bottom: 300),
              textScaler: TextScaler.linear(1.15),
            ),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => openProjectStockIssueSheet(ctx, proj),
                      child: const Text('OPEN_PROJ'),
                    ),
                    ElevatedButton(
                      onPressed: () => openPoStockReceiveSheet(ctx, po),
                      child: const Text('OPEN_PO'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await flushRealAsync(tester);

      await tester.tap(find.text('OPEN_PROJ'));
      await flushRealAsync(tester);
      // Submit empty to trigger _errorText banner while keyboard is open!
      await tester.ensureVisible(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
      await tester.tap(find.text('ยืนยันเบิกตัดสต็อกอุปกรณ์'));
      await flushRealAsync(tester);
      expect(overflowErrors, isEmpty, reason: 'ProjectStockIssueSheet overflowed: $overflowErrors');
      await tester.ensureVisible(find.byIcon(Icons.close_rounded));
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN_PO'));
      await flushRealAsync(tester);
      expect(overflowErrors, isEmpty, reason: 'PoStockReceiveSheet overflowed: $overflowErrors');
    });

    testWidgets('Test 9: QuotationBuilderScreen qty=9999 stepper has ZERO overflow at 360dp @ 1.15x', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await freshDb();
      });
      addTearDown(() async => tester.runAsync(() => db.close()));

      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final overflowErrors = <String>[];
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed')) {
          overflowErrors.add(msg);
        } else {
          origOnError?.call(details);
        }
      };
      addTearDown(() => FlutterError.onError = origOnError);

      final proj = SavedProject(
        id: 1,
        name: 'บ้านทดสอบ',
        createdAt: DateTime(2026, 12, 8),
        updatedAt: DateTime(2026, 12, 8),
        items: const [],
      );
      final savedQt = SavedQuotation(
        id: 1,
        projectId: 1,
        qtNumber: 'QT-TEST-9999',
        docTitle: 'ใบเสนอราคา',
        issueDate: '08/12/2026',
        validUntil: '07/01/2027',
        customerName: 'ลูกค้าทดสอบ',
        projectName: 'บ้านทดสอบ',
        mode: 'ITEMIZED',
        lumpSumPrice: 9999000,
        subtotal: 9999000,
        vatAmount: 0,
        netTotal: 9999000,
        revisionTag: 'Rev.1',
        createdAt: DateTime(2026, 12, 8),
        lines: const [
          QuotationLineEntry(
            patternId: 'iconiq_sliding_2panel',
            imageAssetPath: 'assets/images/patterns/iconiq_sliding_2panel.png',
            label: 'ชุดบานเลื่อน 2 บาน',
            subtitle: 'อลูมิเนียม 1.2 มม. อบดำ',
            sizeText: '2000 × 2000 มม.',
            qty: 9999,
            unitPrice: 1000,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: QuotationBuilderScreen(
              project: proj,
              shopInfo: const ShopInfo(shopName: 'ร้านทดสอบ'),
              estimatedAluminumCost: 10000,
              editingQuotation: savedQt,
            ),
          ),
        ),
      );
      await flushRealAsync(tester);
      expect(overflowErrors, isEmpty, reason: 'QuotationBuilderScreen overflowed: $overflowErrors');
    });
  });
}
