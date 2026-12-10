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
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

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
  });

  Future<Database> freshDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.setCloudSessionExpired(false);
    CloudSyncService.instance.transport = _NoopTransport();
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  Future<void> flushRealAsync(WidgetTester tester, {int rounds = 8}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    await tester.pumpAndSettle();
  }

  CalculationOutput buildSampleMarketSlidingOutput() {
    final cat1 = CatalogDefinitions.categories.first;
    final sys = cat1.directSystems.first;
    final pat = sys.patterns.first;
    final opts = <String, String>{
      for (final g in pat.optionGroups) g.id: g.defaultValue,
    };
    return ParametricSystemResolver.calculate(
      brandTitle: cat1.title,
      priceBrandKey: 'MARKET',
      systemTitle: sys.title,
      pattern: pat,
      selectedOptions: opts,
      sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 2000, qty: 1)],
    );
  }

  group('v0.3.17 — Default Technician Mode (No Login Required, Prices Hidden 100%)', () {
    testWidgets(
      '1. Fresh install / unauthenticated (!loggedIn) hides all prices & ERP while keeping 3-tab calculator working 100%',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshDb();
        });
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        final st = CloudSyncService.instance.state.value;
        expect(st.loggedIn, isFalse);
        expect(st.isRestrictedStaff, isTrue);
        expect(st.canAccessOffice, isFalse);
        expect(st.canAccessPayroll, isFalse);

        // A) HomeScreen shows Technician Mode badge & hides VIP pricing shortcuts
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const HomeScreen(),
          ),
        );
        await flushRealAsync(tester);

        expect(find.text('โหมดช่าง'), findsOneWidget);
        expect(find.text('ซิงค์งานโปรเจกต์ & คลังสต็อกอุปกรณ์'), findsOneWidget);
        expect(find.text('ตั้งค่าระบบทำราคาและใบเสนอราคา (VIP)'), findsNothing);
        expect(find.text('เติมเงิน / ต่ออายุ VIP'), findsNothing);

        // B) ResultScreen shows ONLY 3 tabs (ระยะตัด, ถอดรายการ, จัดเส้น) — NO ทำราคา!
        final out = buildSampleMarketSlidingOutput();
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ResultScreen(
              output: out,
              sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 2000, qty: 1)],
            ),
          ),
        );
        await flushRealAsync(tester);

        expect(find.text('ระยะตัด'), findsOneWidget);
        expect(find.text('ถอดรายการ'), findsOneWidget);
        expect(find.text('จัดเส้น'), findsOneWidget);
        expect(find.text('ทำราคา'), findsNothing);
        expect(find.byKey(const ValueKey('btn_result_edit_formula')), findsNothing);

        // Switch through Takeoff & Bar Packing tabs to prove full calculation works without login
        await tester.tap(find.text('ถอดรายการ'));
        await tester.pumpAndSettle();
        expect(find.text('อลูมิเนียมที่ต้องสั่งซื้อ'), findsOneWidget);

        await tester.tap(find.text('จัดเส้น'));
        await tester.pumpAndSettle();
        expect(find.text('สรุปการจัดเส้นสั่งซื้อ'), findsOneWidget);

        // C) HardwareCatalogScreen hides all baht prices when unauthenticated
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const HardwareCatalogScreen(),
          ),
        );
        await flushRealAsync(tester);
        expect(find.textContaining('฿'), findsNothing);

        // D) ErpHubScreen & ErpInventoryScreen mask all financial menus & unit costs when session == null
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const ErpHubScreen(),
          ),
        );
        await flushRealAsync(tester);
        expect(
          find.text('โหมดช่างหน้างาน (ใช้งานได้ทันทีโดยไม่ต้อง Login)'),
          findsOneWidget,
        );
        expect(find.textContaining('เอกสารขาย'), findsNothing);
        expect(find.byKey(const ValueKey('erp_hub_inventory_tile')), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: const ErpInventoryScreen(),
          ),
        );
        await flushRealAsync(tester);
        expect(find.text('มูลค่าสต็อก'), findsNothing);
        expect(find.byKey(const ValueKey('inv_btn_receive_po')), findsNothing);
        expect(find.textContaining('฿'), findsNothing);
      },
    );

    test(
      '2. STAFF login -> Logout NEVER escalates privileges (stays isRestrictedStaff == true)',
      () async {
        final db = await freshDb();
        addTearDown(() async => db.close());
        await AppDatabase.instance.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://example.test',
            token: 'staff-tok',
            userId: 'u_staff',
            email: 'staff@akkaraphon.local',
            displayName: 'ช่างเอก',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2099-12-31T00:00:00Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
        expect(CloudSyncService.instance.state.value.loggedIn, isTrue);
        expect(CloudSyncService.instance.state.value.isRestrictedStaff, isTrue);

        await CloudSyncService.instance.logout();

        final after = CloudSyncService.instance.state.value;
        expect(after.loggedIn, isFalse);
        expect(after.isRestrictedStaff, isTrue);
        expect(after.canAccessOffice, isFalse);
        expect(after.canAccessPayroll, isFalse);
      },
    );

    testWidgets(
      '3. OWNER / OFFICE login unlocks Tab 4 ทำราคา & ERP, and Logout immediately re-locks & purges custom prices',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshDb();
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
          await AppDatabase.instance.upsertCustomMaterialRate(
            const CustomMaterialRateOverride(
              rateKey: 'GLASS|กระจกใส 6 มม.',
              category: 'GLASS',
              code: 'GL-06',
              name: 'กระจกใส 6 มม.',
              unit: 'ตร.ม.',
              price: 550.0,
            ),
          );
          await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
        });
        await tester.binding.setSurfaceSize(const Size(900, 1200));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        final ownerSt = CloudSyncService.instance.state.value;
        expect(ownerSt.loggedIn, isTrue);
        expect(ownerSt.isRestrictedStaff, isFalse);
        expect(ownerSt.canAccessOffice, isTrue);
        expect(ownerSt.canAccessPayroll, isTrue);

        final out = buildSampleMarketSlidingOutput();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ResultScreen(
              output: out,
              sizeRows: const [SizeRowInput(widthMm: 1200, heightMm: 2000, qty: 1)],
            ),
          ),
        );
        await flushRealAsync(tester);

        // Tab 4 ทำราคา and แก้ไขสูตร are unlocked for OWNER!
        expect(find.text('ทำราคา'), findsOneWidget);
        expect(find.byKey(const ValueKey('btn_result_edit_formula')), findsOneWidget);

        // Now OWNER logs out -> ResultScreen live-switches back to 3 tabs (Technician Mode) & custom prices are wiped!
        await tester.runAsync(() async {
          await CloudSyncService.instance.logout();
        });
        await flushRealAsync(tester);

        expect(CloudSyncService.instance.state.value.isRestrictedStaff, isTrue);
        expect(find.text('ทำราคา'), findsNothing);
        expect(find.byKey(const ValueKey('btn_result_edit_formula')), findsNothing);
        late Map<String, CustomMaterialRateOverride> ratesAfter;
        await tester.runAsync(() async {
          ratesAfter = await AppDatabase.instance.getAllCustomMaterialRates();
        });
        expect(ratesAfter, isEmpty);
      },
    );
  });
}
