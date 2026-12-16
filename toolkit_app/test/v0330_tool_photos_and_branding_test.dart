import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_tool_slip_pdf.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/screens/home_and_aux_screens.dart';
import 'test_auth_helper.dart';

// Valid tiny 1x1 PNG data URL for tool photo thumbnails & PDF embedding
const String _kSampleToolPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  Future<void> flush(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 250));
  }

  group('v0.3.30 Tool Checkout Photos & AP app aluminum profile Branding', () {
    testWidgets(
      '1. HomeScreen displays "AP app aluminum profile" without overflow on 360px phone @ 1.15x and 1024px tablet',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();
        });
        addTearDown(() async {
          await tester.runAsync(() async => db.close());
        });

        // Phone viewport (360x740 @ 1.15x text scale)
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: MaterialApp(home: HomeScreen()),
          ),
        );
        await flush(tester);

        expect(find.text('AP app aluminum profile'), findsOneWidget);
        expect(find.text('Toolkit'), findsNothing);
        expect(tester.takeException(), isNull);

        // Tablet viewport (1024x768 @ 1.0x)
        tester.view.physicalSize = const Size(1024, 768);
        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(size: Size(1024, 768)),
            child: MaterialApp(home: HomeScreen()),
          ),
        );
        await flush(tester);

        expect(find.text('AP app aluminum profile'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Multi-tool checkout picker, slip cards, and whole-slip return sheet render tool photos cleanly at 360x740 @ 1.15x',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();

          final nowIso = DateTime.now().toUtc().toIso8601String();
          await AppDatabase.instance.upsertErpToolItem(
            ErpToolItemModel(
              id: 't_makita_002',
              toolCode: '002',
              name: 'สว่านมากีต้า',
              category: 'เครื่องมือไฟฟ้า',
              brandModel: 'Makita 18V',
              totalQty: 2,
              unit: 'เครื่อง',
              imageUrl: _kSampleToolPng,
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
          await AppDatabase.instance.upsertErpToolItem(
            ErpToolItemModel(
              id: 't_makita_003',
              toolCode: '003',
              name: 'สว่านมากีต้า',
              category: 'เครื่องมือไฟฟ้า',
              totalQty: 1,
              unit: 'เครื่อง',
              imageUrl: '',
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
        });
        addTearDown(() async {
          await tester.runAsync(() async => db.close());
        });

        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: MaterialApp(home: ErpToolsScreen()),
          ),
        );
        await flush(tester);
        expect(tester.takeException(), isNull);

        // Open multi-tool checkout sheet
        await tester.tap(find.byKey(const ValueKey('tools_btn_multi_checkout')));
        await flush(tester);

        // Both rows show their thumbnail container, and t_makita_002 renders an Image widget
        final thumb002 = find.byKey(const ValueKey('tool_pick_thumb_t_makita_002'));
        final thumb003 = find.byKey(const ValueKey('tool_pick_thumb_t_makita_003'));
        expect(thumb002, findsOneWidget);
        expect(thumb003, findsOneWidget);
        expect(
          find.descendant(of: thumb002, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Pick both tools and create a multi-item slip
        await tester.tap(find.byKey(const ValueKey('tool_pick_t_makita_002')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('tool_pick_t_makita_003')));
        await tester.pump();

        final borrowerField = find.byKey(const ValueKey('tool_chk_borrower'));
        await tester.ensureVisible(borrowerField);
        await tester.enterText(borrowerField, 'ช่างต้น');
        await tester.pump();

        final confirmBtn = find.byKey(const ValueKey('tool_chk_btn_confirm'));
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await flush(tester);
        expect(tester.takeException(), isNull);

        // Switch to Tab 2 (ใบเบิกค้าง) and verify slip line thumbnails
        final tab2 = find.textContaining('ใบเบิกค้าง');
        await tester.ensureVisible(tab2);
        await tester.tap(tab2);
        await flush(tester);

        final checkouts = await tester.runAsync(
          () => AppDatabase.instance.listErpToolCheckouts(),
        );
        expect(checkouts!.length, 2);
        final slipNo = checkouts.first.effectiveSlipNo;

        final lineFor002 = checkouts.firstWhere((c) => c.toolId == 't_makita_002');
        final slipThumb002 =
            find.byKey(ValueKey('tool_slip_line_thumb_${lineFor002.id}'));
        expect(slipThumb002, findsOneWidget);
        expect(
          find.descendant(of: slipThumb002, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Dismiss checkout confirmation SnackBar so bottom slip actions are unobstructed
        ScaffoldMessenger.of(
          tester.element(find.byType(ErpToolsScreen)),
        ).clearSnackBars();
        await tester.pump(const Duration(milliseconds: 200));

        // Open whole-slip return sheet and verify return thumbnails
        final retAllBtn = find.byKey(ValueKey('tool_slip_return_all_$slipNo'));
        await tester.ensureVisible(retAllBtn);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(retAllBtn);
        await flush(tester);

        final retThumb002 =
            find.byKey(ValueKey('tool_slip_ret_thumb_${lineFor002.id}'));
        expect(retThumb002, findsOneWidget);
        expect(
          find.descendant(of: retThumb002, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    test(
      '3. Native A4 slip PDF embeds tool photos (and survives missing/corrupt imageUrl)',
      () async {
        final nowIso = DateTime.now().toUtc().toIso8601String();
        final tools = {
          't_ok': ErpToolItemModel(
            id: 't_ok',
            toolCode: '002',
            name: 'สว่านมากีต้า',
            category: 'เครื่องมือไฟฟ้า',
            totalQty: 1,
            imageUrl: _kSampleToolPng,
            updatedAt: nowIso,
          ),
          't_bad': ErpToolItemModel(
            id: 't_bad',
            toolCode: '003',
            name: 'สว่านมากีต้า (รูปเสีย)',
            category: 'เครื่องมือไฟฟ้า',
            totalQty: 1,
            imageUrl: 'data:image/png;base64,NOT_VALID_BASE64!!!',
            updatedAt: nowIso,
          ),
        };
        final lines = [
          ErpToolCheckoutModel(
            id: 'c1',
            checkoutNo: 'TL2026120001-01',
            slipNo: 'TL2026120001',
            toolId: 't_ok',
            borrowerName: 'ช่างต้น',
            checkoutDate: '2026-12-16',
            createdAt: nowIso,
            updatedAt: nowIso,
          ),
          ErpToolCheckoutModel(
            id: 'c2',
            checkoutNo: 'TL2026120001-02',
            slipNo: 'TL2026120001',
            toolId: 't_bad',
            borrowerName: 'ช่างต้น',
            checkoutDate: '2026-12-16',
            createdAt: nowIso,
            updatedAt: nowIso,
          ),
        ];

        final bytes = await buildToolCheckoutSlipPdf(
          slipNo: 'TL2026120001',
          lines: lines,
          toolById: tools,
          shop: const ShopInfo(),
        );
        expect(bytes.length, greaterThan(1500));
        expect(utf8.decode(bytes.sublist(0, 5), allowMalformed: true), '%PDF-');
      },
    );
  });
}
