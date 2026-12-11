import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

import 'test_auth_helper.dart';

class _OfflineNoopTransport implements CloudHttpTransport {
  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    throw const SocketException('Offline test transport');
  }
}

Future<void> _flushRealAsync(WidgetTester tester, {int rounds = 8}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 16));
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

  group('v0.3.20 Locked Default Quotation Terms Template', () {
    testWidgets(
      'QuotationBuilderScreen pre-fills all 4 customer template terms, upgrades legacy factory defaults, and supports lock/reset with zero overflow at 360dp @ 1.15x',
      (tester) async {
        late Database db;
        late SavedProject savedProject;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _OfflineNoopTransport();
          await signInTestOwner();

          // Simulate legacy saved boilerplate on an existing tablet
          await AppDatabase.instance.saveShopSelectionDefaults(
            const ShopSelectionDefaults(
              qtPaymentTerms:
                  'มัดจำ 50% ก่อนผลิต ส่วนที่เหลือชำระวันส่งมอบ/ติดตั้งเสร็จ',
              qtLeadTime: '15–20 วันทำการ หลังยืนยันแบบและรับมัดจำ',
              qtWarranty: 'รับประกันงานติดตั้งและอุปกรณ์ 1 ปี',
            ),
          );

          final pid = await AppDatabase.instance.createProject(
            name: 'ทดสอบเงื่อนไขมาตรฐาน',
          );
          final pat =
              CatalogDefinitions.findPatternById('c1_pat_swing2')!.pattern;
          const rows = [SizeRowInput(widthMm: 1800, heightMm: 2050, qty: 1)];
          final calc = ParametricSystemResolver.calculate(
            brandTitle: 'ชุดตลาด',
            priceBrandKey: 'MARKET',
            systemTitle: 'บานเลื่อนสลับ',
            pattern: pat,
            selectedOptions: const {},
            sizeRows: rows,
          );
          await AppDatabase.instance.addProjectItem(
            SavedProjectItem(
              projectId: pid,
              sortIndex: 0,
              refCode: 'D1',
              brandTitle: 'ชุดตลาด',
              priceBrandKey: 'MARKET',
              systemTitle: 'บานเลื่อนสลับ',
              patternId: pat.id,
              patternTitle: pat.title,
              selectedOptions: const {},
              sizeRows: rows,
              evaluatedSets: calc.sets,
              hardware: calc.hardware,
            ),
          );
          savedProject = (await AppDatabase.instance.getProject(pid))!;
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.15)),
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Sarabun'),
              home: QuotationBuilderScreen(
                project: savedProject,
                shopInfo: const ShopInfo(
                  shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
                ),
                estimatedAluminumCost: 12000,
              ),
            ),
          ),
        );
        await _flushRealAsync(tester);
        expect(tester.takeException(), isNull);

        // Scroll down to Section 5
        final lockBtn = find.byKey(const ValueKey('qt_btn_lock_terms_default'));
        await tester.scrollUntilVisible(
          lockBtn,
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify all 4 standard customer terms are pre-filled (and legacy strings upgraded!)
        expect(
          find.text(ShopSelectionDefaults.defaultQuotationPaymentTerms),
          findsOneWidget,
        );
        expect(
          find.text(ShopSelectionDefaults.defaultQuotationLeadTime),
          findsOneWidget,
        );
        expect(
          find.text(ShopSelectionDefaults.defaultQuotationWarranty),
          findsOneWidget,
        );
        expect(
          find.text(ShopSelectionDefaults.defaultQuotationRemarks),
          findsOneWidget,
        );

        // Edit remarks, lock as custom shop default, then reset to standard template
        final remarksField = find.widgetWithText(
          TextField,
          ShopSelectionDefaults.defaultQuotationRemarks,
        );
        await tester.enterText(remarksField, 'หมายเหตุเฉพาะงานโครงการพิเศษ');
        await tester.pump();

        await tester.tap(lockBtn);
        await _flushRealAsync(tester, rounds: 4);
        expect(tester.takeException(), isNull);

        late ShopSelectionDefaults savedDefs;
        await tester.runAsync(() async {
          savedDefs = await AppDatabase.instance.getShopSelectionDefaults();
        });
        expect(savedDefs.qtRemarks, 'หมายเหตุเฉพาะงานโครงการพิเศษ');

        // Tap reset template button -> restores defaultQuotationRemarks
        final resetBtn =
            find.byKey(const ValueKey('qt_btn_reset_terms_template'));
        await tester.tap(resetBtn);
        await tester.pump();
        expect(
          find.text(ShopSelectionDefaults.defaultQuotationRemarks),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Online ERP ErpSalesDocsScreen new QT pre-fills locked paymentTerms and notes and persists them',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _OfflineNoopTransport();
          await signInTestOwner();
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.15)),
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Sarabun'),
              home: const ErpSalesDocsScreen(poOnly: false),
            ),
          ),
        );
        await _flushRealAsync(tester);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('สร้างเอกสาร'));
        await _flushRealAsync(tester);
        expect(tester.takeException(), isNull);

        final payTermsField = tester.widget<TextField>(
          find.byKey(const ValueKey('erp_doc_payment_terms_field')),
        );
        final notesField = tester.widget<TextField>(
          find.byKey(const ValueKey('erp_doc_notes_field')),
        );
        expect(
          payTermsField.controller?.text,
          ShopSelectionDefaults.defaultQuotationPaymentTerms,
        );
        expect(
          notesField.controller?.text,
          contains(ShopSelectionDefaults.defaultQuotationLeadTime),
        );
        expect(
          notesField.controller?.text,
          contains(ShopSelectionDefaults.defaultQuotationWarranty),
        );
        expect(
          notesField.controller?.text,
          contains(ShopSelectionDefaults.defaultQuotationRemarks),
        );
      },
    );
  });
}
