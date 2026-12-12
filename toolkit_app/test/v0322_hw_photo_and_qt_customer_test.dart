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
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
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
    AluproImageRegistry.instance.syncHardwareCatalogImages(
      SeedRepository.instance.hardwareRates,
    );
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

  Future<void> flushRealAsync(WidgetTester tester, {int rounds = 10}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
    }
    await tester.pumpAndSettle();
  }

  Uint8List buildSamplePngBytes() {
    final canvas = img.Image(width: 48, height: 48);
    img.fill(canvas, color: img.ColorRgb8(20, 90, 210));
    return Uint8List.fromList(img.encodePng(canvas));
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
      sizeRows: const [SizeRowInput(widthMm: 1600, heightMm: 2000, qty: 1)],
    );
  }

  group('v0.3.22 — Hardware Photo Replacement, Persistent Customer Info & Mode Switch', () {
    test(
      '1. Auto-door & Silicone hardware codes resolve to dedicated studio photos and support 2-way custom photo override + PDF rendering',
      () async {
        final db = await freshOwnerDb();
        addTearDown(() async => db.close());

        final reg = AluproImageRegistry.instance;
        expect(
          reg.resolveHardwareAsset(
            code: 'AUTO-OP-2',
            name: 'ชุดรางและมอเตอร์ประตูออโต้ (บานคู่)',
          ),
          'assets/hardware/auto_op.jpg',
        );
        expect(
          reg.resolveHardwareAsset(
            code: 'AUTO-SNS',
            name: 'เซนเซอร์เปิดประตูอัตโนมัติ (หน้า-หลัง)',
          ),
          'assets/hardware/auto_sns.jpg',
        );
        expect(
          reg.resolveHardwareAsset(
            code: 'AUTO-CLMP',
            name: 'ชุดตัวหนีบแขวนกระจกบานเปลือยออโต้',
          ),
          'assets/hardware/auto_clmp.jpg',
        );
        expect(
          reg.resolveHardwareAsset(
            code: 'AUTO-GUIDE',
            name: 'ตัวประคองพื้นบานเลื่อนออโต้',
          ),
          'assets/hardware/mkt_hg_gid.jpg',
        );
        expect(
          reg.resolveHardwareAsset(
            code: 'GEN-SIL-01',
            name: 'ซิลิโคนใสงานกระจกเทมเปอร์',
          ),
          'assets/hardware/gen_sil_01.jpg',
        );

        for (final rel in [
          'assets/hardware/auto_op.jpg',
          'assets/hardware/auto_sns.jpg',
          'assets/hardware/auto_clmp.jpg',
          'assets/hardware/mkt_hg_gid.jpg',
          'assets/hardware/gen_sil_01.jpg',
        ]) {
          expect(File(rel).existsSync(), isTrue, reason: 'Missing APK asset $rel');
          expect(
            File('../public/$rel').existsSync(),
            isTrue,
            reason: 'Missing Web public asset ../public/$rel',
          );
        }

        // Seed inventory & test custom photo override on both inventory SKU and formula SKU
        await AppDatabase.instance.ensureHardwareInventorySeeded(
          SeedRepository.instance.visibleHardwareRates,
        );
        final dataUri = encodeHardwarePhotoBytesToDataUri(buildSamplePngBytes());
        expect(dataUri.startsWith('data:image/jpeg;base64,'), isTrue);

        await AppDatabase.instance.saveCustomHardwarePhoto(
          code: 'AKL-SMBF001',
          name: 'บานพับล้อบนบานเฟี้ยม',
          imageDataUri: dataUri,
        );
        await AppDatabase.instance.saveCustomHardwarePhoto(
          code: 'AUTO-SNS',
          name: 'เซนเซอร์เปิดประตูอัตโนมัติ (หน้า-หลัง)',
          imageDataUri: dataUri,
        );

        expect(reg.resolveHardwareAsset(code: 'AKL-SMBF001'), dataUri);
        expect(reg.resolveHardwareAsset(code: 'AUTO-SNS'), dataUri);

        // Verify inventory item row updated & pending sync + priceOverrides sync payload includes HW_PHOTO
        final invItem =
            await AppDatabase.instance.getErpInventoryItem('hw_akl_smbf001');
        expect(invItem, isNotNull);
        expect(invItem!.imageUrl, dataUri);
        expect(invItem.syncStatus, 'pending');

        final syncPayload =
            await AppDatabase.instance.listPriceOverridesForSync(sinceIso: '2026-01-01T00:00:00Z');
        expect(
          syncPayload.any(
            (m) => m['key'] == 'HW_PHOTO::CODE::AUTO-SNS' && m['kind'] == 'HW_PHOTO',
          ),
          isTrue,
        );

        // Verify A4 Stock Sheet PDF renders data:image/jpeg;base64,... without throwing
        final pdfBytes = await buildInventoryStockSheetPdf(
          items: [invItem],
          shop: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
          canSeeCost: true,
          testFontsDir: 'assets/fonts',
        );
        expect(pdfBytes.length, greaterThan(1000));

        // Reset back to default photo
        await AppDatabase.instance.saveCustomHardwarePhoto(
          code: 'AUTO-SNS',
          name: 'เซนเซอร์เปิดประตูอัตโนมัติ (หน้า-หลัง)',
          imageDataUri: null,
        );
        expect(
          reg.resolveHardwareAsset(code: 'AUTO-SNS'),
          'assets/hardware/auto_sns.jpg',
        );
      },
    );

    testWidgets(
      '2. Tapping a hardware item in 3. ต้นทุนอุปกรณ์ประกอบ lets OWNER replace photo via gallery without changing price',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshOwnerDb();
        });
        await tester.binding.setSurfaceSize(const Size(900, 1400));
        final fakeUri = encodeHardwarePhotoBytesToDataUri(buildSamplePngBytes());
        debugHardwarePhotoPickerOverride = (_) async => fakeUri;
        addTearDown(() async {
          debugHardwarePhotoPickerOverride = null;
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        final out = buildSampleMarketSlidingOutput();
        expect(out.hardware, isNotEmpty);
        final firstHw = out.hardware.first;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: ResultScreen(
              output: out,
              sizeRows: const [SizeRowInput(widthMm: 1600, heightMm: 2000, qty: 1)],
            ),
          ),
        );
        await flushRealAsync(tester);

        await tester.tap(find.text('ทำราคา'));
        await flushRealAsync(tester);

        final verticalScrollable = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        await tester.scrollUntilVisible(
          find.text(firstHw.name),
          250,
          scrollable: verticalScrollable,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(firstHw.name).first);
        await flushRealAsync(tester);

        expect(find.byKey(const ValueKey('hw_photo_gallery_btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('hw_photo_gallery_btn')));
        await flushRealAsync(tester);

        expect(find.text('รูปที่เปลี่ยนเอง'), findsOneWidget);
        await tester.tap(find.text('บันทึก'));
        await flushRealAsync(tester);

        expect(
          AluproImageRegistry.instance.resolveHardwareAsset(
            code: firstHw.code,
            name: firstHw.name,
          ),
          fakeUri,
        );
      },
    );

    testWidgets(
      '3. QuotationBuilderScreen persists customer info across navigation/edits and supports 1-tap customer history picker',
      (tester) async {
        late Database db;
        late SavedProject proj1;
        late SavedProject proj2;
        final out = buildSampleMarketSlidingOutput();

        await tester.runAsync(() async {
          db = await freshOwnerDb();
          final p1Id = await AppDatabase.instance.createProject(
            name: 'บานเลื่อนแบ่ง 4 เปิดกลาง (1 ชุด)',
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: p1Id,
              sortIndex: 0,
              brandTitle: out.brandTitle,
              priceBrandKey: out.priceBrandKey,
              systemTitle: out.systemTitle,
              patternId: out.patternId,
              patternTitle: out.patternTitle,
              selectedOptions: out.selectedOptions,
              sizeRows: const [SizeRowInput(widthMm: 1600, heightMm: 2000, qty: 1)],
              evaluatedSets: out.sets,
              hardware: out.hardware,
            ),
          );
          proj1 = (await AppDatabase.instance.getProject(p1Id))!;

          final p2Id = await AppDatabase.instance.createProject(
            name: 'บานสวิงคู่ (1 ชุด)',
          );
          proj2 = (await AppDatabase.instance.getProject(p2Id))!;
        });

        await tester.binding.setSurfaceSize(const Size(900, 1400));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        const shop = ShopInfo(
          shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
          defaultDocTitle: 'ใบเสนอราคา3',
        );

        // First visit to QuotationBuilderScreen: enter customer details
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: QuotationBuilderScreen(
              project: proj1,
              shopInfo: shop,
              estimatedAluminumCost: 8500,
            ),
          ),
        );
        await flushRealAsync(tester);

        Future<void> enterIntoLabeledField(String label, String value) async {
          final field = find.widgetWithText(TextField, label);
          await tester.ensureVisible(field);
          await tester.enterText(field, value);
          await tester.pump();
        }

        await enterIntoLabeledField('ชื่อลูกค้า / ผู้ว่าจ้าง', 'คุณสมชาย ใจดี');
        await enterIntoLabeledField('ที่อยู่ลูกค้า', '99/8 ถนนสุขุมวิท กรุงเทพฯ');
        await enterIntoLabeledField('เบอร์โทรศัพท์ / ติดต่อลูกค้า', '081-234-5678');
        await enterIntoLabeledField('สถานที่ติดตั้ง', 'หมู่บ้านแกรนด์วิลล์');

        // Allow 250ms debounce to persist to SQLite
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 350)),
        );
        await flushRealAsync(tester);

        // Simulate user going back to edit window dimensions / pricing and opening QuotationBuilderScreen again (editingQuotation == null!)
        late SavedProject reloadedProj1;
        await tester.runAsync(() async {
          reloadedProj1 = (await AppDatabase.instance.getProject(proj1.id!))!;
        });

        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: QuotationBuilderScreen(
              project: reloadedProj1,
              shopInfo: shop,
              estimatedAluminumCost: 9200,
            ),
          ),
        );
        await flushRealAsync(tester);

        TextField fieldWidget(String label) =>
            tester.widget<TextField>(find.widgetWithText(TextField, label));

        expect(fieldWidget('ชื่อลูกค้า / ผู้ว่าจ้าง').controller!.text, 'คุณสมชาย ใจดี');
        expect(fieldWidget('ที่อยู่ลูกค้า').controller!.text, '99/8 ถนนสุขุมวิท กรุงเทพฯ');
        expect(fieldWidget('เบอร์โทรศัพท์ / ติดต่อลูกค้า').controller!.text, '081-234-5678');
        expect(fieldWidget('สถานที่ติดตั้ง').controller!.text, 'หมู่บ้านแกรนด์วิลล์');

        // Now open brand-new Project #2 and use 1-tap customer history picker
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: QuotationBuilderScreen(
              project: proj2,
              shopInfo: shop,
              estimatedAluminumCost: 6000,
            ),
          ),
        );
        await flushRealAsync(tester);

        final histBtn = find.byKey(const ValueKey('qt_pick_customer_history_btn'));
        await tester.ensureVisible(histBtn);
        await tester.tap(histBtn);
        await flushRealAsync(tester);

        expect(find.text('คุณสมชาย ใจดี'), findsOneWidget);
        await tester.tap(find.text('คุณสมชาย ใจดี'));
        await flushRealAsync(tester);

        expect(fieldWidget('ชื่อลูกค้า / ผู้ว่าจ้าง').controller!.text, 'คุณสมชาย ใจดี');
        expect(fieldWidget('ที่อยู่ลูกค้า').controller!.text, '99/8 ถนนสุขุมวิท กรุงเทพฯ');
        expect(fieldWidget('เบอร์โทรศัพท์ / ติดต่อลูกค้า').controller!.text, '081-234-5678');
        expect(fieldWidget('สถานที่ติดตั้ง').controller!.text, 'หมู่บ้านแกรนด์วิลล์');
      },
    );

    testWidgets(
      '4. HomeScreen mode badge renders cleanly at 360x740 @ 1.15x and switches OWNER to Technician Mode in 1 tap',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await freshOwnerDb();
        });
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Sarabun'),
              home: const HomeScreen(),
            ),
          ),
        );
        await flushRealAsync(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('เจ้าของ/ออฟฟิศ'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('home_mode_switch_chip')));
        await flushRealAsync(tester);

        expect(find.byKey(const ValueKey('mode_dialog_switch_tech_btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('mode_dialog_switch_tech_btn')));
        await flushRealAsync(tester);

        expect(CloudSyncService.instance.state.value.isRestrictedStaff, isTrue);
        expect(find.text('โหมดช่าง'), findsOneWidget);
        expect(find.text('ตั้งค่าระบบทำราคาและใบเสนอราคา (VIP)'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
