import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/engine/erp_calc.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _OfflineMockTransport implements CloudHttpTransport {
  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    throw const SocketException('Simulated offline mode');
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
  });

  group('v0.2.6 — FlowAccount Totals Math', () {
    test('Test 1: Exact customer math from FlowAccount screenshot (91,000 -> VAT 6,370 -> 97,370 -> WHT 3% 2,730 -> 94,640)', () {
      final res = ErpCalc.calculateDocumentTotals(
        items: const [(quantity: 1, unitPrice: 91000.0, discount: 0)],
        vatMode: 'EXCLUDE_VAT',
        vatRate: 7.0,
        discountType: 'PERCENT',
        discountValue: 0.0,
        whtEnabled: true,
        whtRate: 3.0,
      );

      expect(res.subtotal, 91000.0);
      expect(res.discountAmount, 0.0);
      expect(res.afterDiscount, 91000.0);
      expect(res.priceBeforeVat, 91000.0);
      expect(res.vatAmount, 6370.0);
      expect(res.grandTotal, 97370.0);
      expect(res.whtAmount, 2730.0);
      expect(res.netPayable, 94640.0);
    });

    test('Test 2: Discount % & amount, VAT toggle OFF (NO_VAT), and WHT 1% / 1.5% / 2% / 3% / 5%', () {
      // 10% discount of 100,000 -> afterDiscount = 90,000
      final pctNoVat = ErpCalc.calculateDocumentTotals(
        items: const [(quantity: 1, unitPrice: 100000.0, discount: 0)],
        vatMode: 'NO_VAT',
        vatRate: 7.0,
        discountType: 'PERCENT',
        discountValue: 10.0,
        whtEnabled: false,
      );
      expect(pctNoVat.subtotal, 100000.0);
      expect(pctNoVat.discountAmount, 10000.0);
      expect(pctNoVat.afterDiscount, 90000.0);
      expect(pctNoVat.vatAmount, 0.0);
      expect(pctNoVat.grandTotal, 90000.0);
      expect(pctNoVat.whtAmount, 0.0);
      expect(pctNoVat.netPayable, 90000.0);

      // Fixed amount discount of 2,500 on 100,000
      final amtNoVat = ErpCalc.calculateDocumentTotals(
        items: const [(quantity: 1, unitPrice: 100000.0, discount: 0)],
        vatMode: 'NO_VAT',
        vatRate: 7.0,
        discountType: 'AMOUNT',
        discountValue: 2500.0,
        whtEnabled: false,
      );
      expect(amtNoVat.discountAmount, 2500.0);
      expect(amtNoVat.afterDiscount, 97500.0);
      expect(amtNoVat.vatAmount, 0.0);
      expect(amtNoVat.grandTotal, 97500.0);

      // All standard FlowAccount WHT rates on 90,000 (after 10% discount) + EXCLUDE_VAT 7% (VAT = 6,300, grandTotal = 96,300)
      final expectedWht = <double, ({double wht, double net})>{
        1.0: (wht: 900.0, net: 95400.0),
        1.5: (wht: 1350.0, net: 94950.0),
        2.0: (wht: 1800.0, net: 94500.0),
        3.0: (wht: 2700.0, net: 93600.0),
        5.0: (wht: 4500.0, net: 91800.0),
      };

      for (final entry in expectedWht.entries) {
        final r = ErpCalc.calculateDocumentTotals(
          items: const [(quantity: 1, unitPrice: 100000.0, discount: 0)],
          vatMode: 'EXCLUDE_VAT',
          vatRate: 7.0,
          discountType: 'PERCENT',
          discountValue: 10.0,
          whtEnabled: true,
          whtRate: entry.key,
        );
        expect(r.afterDiscount, 90000.0);
        expect(r.vatAmount, 6300.0);
        expect(r.grandTotal, 96300.0);
        expect(r.whtAmount, entry.value.wht, reason: 'WHT ${entry.key}%');
        expect(r.netPayable, entry.value.net, reason: 'Net payable at WHT ${entry.key}%');
      }
    });
  });

  group('v0.2.6 — showStamp Roundtrip & ERP PDF Generation', () {
    test('Test 3: ErpDocumentModel.showStamp roundtrip (true/false/legacy) & ErpDocumentPdfGenerator.build with both modes', () async {
      final baseDoc = ErpDocumentModel(
        id: 'doc_v026_stamp_on',
        docType: 'QT',
        docNumber: 'QT2026120026',
        issueDate: '2026-12-07',
        customerName: 'บจก. ลูกค้าทดสอบ FlowAccount',
        vatMode: 'EXCLUDE_VAT',
        vatRate: 7.0,
        discountType: 'PERCENT',
        discountValue: 0.0,
        discountAmount: 0.0,
        subtotal: 91000.0,
        priceBeforeVat: 91000.0,
        vatAmount: 6370.0,
        grandTotal: 97370.0,
        whtEnabled: true,
        whtRate: 3.0,
        whtAmount: 2730.0,
        netPayable: 94640.0,
        showStamp: true,
        items: const [
          ErpDocLineModel(
            itemCode: '01',
            description: 'งานติดตั้งกระจกอลูมิเนียม',
            quantity: 1,
            unit: 'ชุด',
            unitPrice: 91000.0,
            lineTotal: 91000.0,
          ),
        ],
        updatedAt: '2026-12-07T12:00:00.000Z',
      );

      final docStampOff = ErpDocumentModel.fromCloudJson({
        ...baseDoc.toCloudJson(),
        'id': 'doc_v026_stamp_off',
        'showStamp': false,
      });

      // Cloud JSON roundtrip
      expect(baseDoc.toCloudJson()['showStamp'], isTrue);
      expect(ErpDocumentModel.fromCloudJson(baseDoc.toCloudJson()).showStamp, isTrue);

      expect(docStampOff.toCloudJson()['showStamp'], isFalse);
      expect(ErpDocumentModel.fromCloudJson(docStampOff.toCloudJson()).showStamp, isFalse);

      // SQLite payload_json map roundtrip
      expect(ErpDocumentModel.fromDbMap(baseDoc.toDbMap()).showStamp, isTrue);
      expect(ErpDocumentModel.fromDbMap(docStampOff.toDbMap()).showStamp, isFalse);

      // Legacy JSON without showStamp defaults to true
      final legacyJson = Map<String, dynamic>.from(baseDoc.toCloudJson())..remove('showStamp');
      expect(ErpDocumentModel.fromCloudJson(legacyJson).showStamp, isTrue);

      // PDF generation cleanly succeeds with both showStamp: true and showStamp: false
      const shop = ShopInfo(
        shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
        phone: '081-234-5678',
        taxId: '0135565024403',
      );

      final pdfStampOn = await ErpDocumentPdfGenerator.build(
        doc: baseDoc,
        shop: shop,
        copyMode: 'ORIGINAL',
        testFontsDir: 'assets/fonts',
      );
      final pdfStampOff = await ErpDocumentPdfGenerator.build(
        doc: docStampOff,
        shop: shop,
        copyMode: 'ORIGINAL',
        testFontsDir: 'assets/fonts',
      );

      expect(pdfStampOn, isNotEmpty);
      expect(pdfStampOff, isNotEmpty);
      expect(utf8.decode(pdfStampOn.sublist(0, 5)), '%PDF-');
      expect(utf8.decode(pdfStampOff.sublist(0, 5)), '%PDF-');
      // Electronic company stamp content increases PDF payload when enabled
      expect(pdfStampOn.length, greaterThan(pdfStampOff.length));
    });
  });

  group('v0.2.6 — FlowAccount Totals Card Widget Tests (360dp @ 1.15x)', () {
    Future<void> flushRealAsync(WidgetTester tester, {int rounds = 3}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      }
      await tester.pumpAndSettle();
    }

    void expectNoException(WidgetTester tester) {
      final err = tester.takeException();
      if (err != null) {
        final details = err is FlutterError ? err.toStringDeep() : err.toString();
        fail('Unexpected Flutter exception:\n$details');
      }
    }

    Widget wrapApp(Widget home, {double textScale = 1.15}) {
      return MaterialApp(
        theme: ThemeData(fontFamily: 'Sarabun'),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      );
    }

    testWidgets(
      'Test 4: Editor renders FlowAccount totals card, toggles VAT/WHT/Stamp, calculates 91,000 -> 94,640, preserves showStamp & custom WHT rate with 0 overflows at 360dp @ 1.15x',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          CloudSyncService.instance.transport = _OfflineMockTransport();
          await signInTestOwner();

          // Seed a synced doc with custom WHT rate 10% and showStamp: false
          await AppDatabase.instance.upsertErpDocument(
            ErpDocumentModel(
              id: 'doc_custom_wht10',
              docType: 'QT',
              docNumber: 'QT2026120099',
              issueDate: '2026-12-07',
              customerName: 'ลูกค้าอัตรา WHT 10%',
              vatMode: 'EXCLUDE_VAT',
              vatRate: 7.0,
              discountType: 'AMOUNT',
              discountValue: 500.0,
              discountAmount: 500.0,
              subtotal: 10500.0,
              priceBeforeVat: 10000.0,
              vatAmount: 700.0,
              grandTotal: 10700.0,
              whtEnabled: true,
              whtRate: 10.0,
              whtAmount: 1000.0,
              netPayable: 9700.0,
              showStamp: false,
              items: const [
                ErpDocLineModel(
                  itemCode: '01',
                  description: 'งานพิเศษ',
                  quantity: 1,
                  unit: 'ชุด',
                  unitPrice: 10500.0,
                  lineTotal: 10500.0,
                ),
              ],
              updatedAt: '2026-12-07T12:00:00.000Z',
              syncStatus: 'synced',
            ),
          );
        });

        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(wrapApp(const ErpSalesDocsScreen(poOnly: false), textScale: 1.15));
        await flushRealAsync(tester);
        expectNoException(tester);

        // 1. Open existing doc with custom 10% WHT & showStamp=false -> zero DropdownButton assertion error & zero overflow
        await tester.tap(find.text('แก้ไข').first);
        await flushRealAsync(tester);
        expectNoException(tester);
        expect(find.text('ภาษีหัก ณ ที่จ่าย 10%'), findsOneWidget);
        expect(find.text('ยอดชำระ'), findsOneWidget);

        final existingStampSwitch = tester.widget<Switch>(
          find.byKey(const ValueKey('flow_show_stamp_switch')),
        );
        expect(existingStampSwitch.value, isFalse);

        // Close edit sheet cleanly -> verify _discountCtrl & other controllers dispose without error
        Navigator.of(tester.element(find.text('แก้ไขเอกสาร QT2026120099'))).pop(false);
        await tester.pumpAndSettle();
        expectNoException(tester);

        // 2. Open new doc editor -> enter FlowAccount customer math (91,000 + VAT 7% + WHT 3%)
        await tester.tap(find.text('สร้างเอกสาร'));
        await flushRealAsync(tester);
        expectNoException(tester);

        // Verify FlowAccount rows & toggles exist
        expect(find.text('รวมเป็นเงิน'), findsOneWidget);
        expect(find.text('ส่วนลด'), findsOneWidget);
        expect(find.text('จำนวนเงินหลังหักส่วนลด'), findsOneWidget);
        expect(find.text('ภาษีมูลค่าเพิ่ม 7%'), findsOneWidget);
        expect(find.text('รวมทั้งสิ้น'), findsOneWidget);
        expect(find.text('หัก ณ ที่จ่าย'), findsOneWidget);
        expect(find.text('ลายเซ็นอิเล็กทรอนิกส์และตรายาง'), findsOneWidget);

        // Fill customer, line description, and unit price = 91000
        await tester.enterText(
          find.widgetWithText(TextField, 'ชื่อลูกค้า / บริษัท *'),
          'คุณลูกค้า FlowAccount',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'รายการที่ 1 *'),
          'ชุดบานเลื่อนอลูมิเนียม',
        );
        final priceField = find.widgetWithText(TextField, 'ราคา/หน่วย (฿)');
        await tester.ensureVisible(priceField);
        await tester.enterText(priceField, '91000');
        await tester.pumpAndSettle();

        // Check pre-WHT figures (91,000 -> VAT 6,370 -> Grand Total 97,370)
        expect(find.text('฿91,000.00'), findsWidgets);
        expect(find.text('฿6,370.00'), findsOneWidget);
        expect(find.text('฿97,370.00'), findsOneWidget);
        expect(find.text('ยอดชำระ'), findsNothing);

        // Toggle WHT ON -> verify ภาษีหัก ณ ที่จ่าย 3% (฿2,730.00) & ยอดชำระ (฿94,640.00)
        final whtSwitch = find.byKey(const ValueKey('flow_wht_switch'));
        await tester.ensureVisible(whtSwitch);
        await tester.tap(whtSwitch);
        await tester.pumpAndSettle();
        expectNoException(tester);

        expect(find.text('ภาษีหัก ณ ที่จ่าย 3%'), findsOneWidget);
        expect(find.text('฿2,730.00'), findsOneWidget);
        expect(find.text('ยอดชำระ'), findsOneWidget);
        expect(find.text('฿94,640.00'), findsOneWidget);

        // Switch WHT rate via dropdown 3% -> 5% (4,550.00 -> net 92,820.00) -> back to 3%
        final whtDrop = find.byKey(const ValueKey('flow_wht_rate_dropdown'));
        await tester.ensureVisible(whtDrop);
        await tester.tap(whtDrop);
        await tester.pumpAndSettle();
        await tester.tap(find.text('5%').last);
        await tester.pumpAndSettle();
        expectNoException(tester);
        expect(find.text('ภาษีหัก ณ ที่จ่าย 5%'), findsOneWidget);
        expect(find.text('฿4,550.00'), findsOneWidget);
        expect(find.text('฿92,820.00'), findsOneWidget);

        await tester.tap(whtDrop);
        await tester.pumpAndSettle();
        await tester.tap(find.text('3%').last);
        await tester.pumpAndSettle();
        expect(find.text('฿2,730.00'), findsOneWidget);
        expect(find.text('฿94,640.00'), findsOneWidget);

        // Exercise discount field + % / ฿ chip toggle + VAT switch OFF/ON cleanly
        final discField = find.byKey(const ValueKey('flow_discount_field'));
        await tester.ensureVisible(discField);
        await tester.enterText(discField, '10');
        await tester.pumpAndSettle();
        expect(find.text('฿9,100.00'), findsOneWidget);
        expect(find.text('฿81,900.00'), findsOneWidget);

        // Toggle % -> ฿ and clear discount back to 0 for exact 91,000 save
        await tester.tap(find.byKey(const ValueKey('flow_discount_type_chip')));
        await tester.pumpAndSettle();
        expect(find.text('฿10.00'), findsOneWidget);
        await tester.enterText(discField, '');
        await tester.pumpAndSettle();

        // Toggle VAT OFF -> 0.00, then back ON -> 6,370.00
        final vatSwitch = find.byKey(const ValueKey('flow_vat_switch'));
        await tester.ensureVisible(vatSwitch);
        await tester.tap(vatSwitch);
        await tester.pumpAndSettle();
        expect(find.text('฿6,370.00'), findsNothing);
        await tester.tap(vatSwitch);
        await tester.pumpAndSettle();
        expect(find.text('฿6,370.00'), findsOneWidget);

        // Toggle ลายเซ็นอิเล็กทรอนิกส์และตรายาง OFF and save
        final stampSwitch = find.byKey(const ValueKey('flow_show_stamp_switch'));
        await tester.ensureVisible(stampSwitch);
        await tester.tap(stampSwitch);
        await tester.pumpAndSettle();

        final saveBtn = find.text('บันทึกเอกสาร (ออฟไลน์ + ซิงค์คลาวด์)');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await flushRealAsync(tester);
        expectNoException(tester);

        // Verify persisted document in SQLite has exact FlowAccount totals & showStamp == false
        late ErpDocumentModel saved;
        await tester.runAsync(() async {
          final all = await AppDatabase.instance.listErpDocuments();
          saved = all.firstWhere((d) => d.customerName == 'คุณลูกค้า FlowAccount');
        });
        expect(saved.subtotal, 91000.0);
        expect(saved.vatMode, 'EXCLUDE_VAT');
        expect(saved.vatAmount, 6370.0);
        expect(saved.grandTotal, 97370.0);
        expect(saved.whtEnabled, isTrue);
        expect(saved.whtRate, 3.0);
        expect(saved.whtAmount, 2730.0);
        expect(saved.netPayable, 94640.0);
        expect(saved.showStamp, isFalse);

        // Verify Convert QT -> BL on the newly saved FlowAccount QT preserves showStamp == false & netPayable == 94,640
        await tester.scrollUntilVisible(
          find.text('คุณลูกค้า FlowAccount'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        final newCard = find.ancestor(
          of: find.text('คุณลูกค้า FlowAccount'),
          matching: find.byType(Container),
        ).first;
        final convertBlBtn = find.descendant(
          of: newCard,
          matching: find.text('→ BL'),
        );
        await tester.ensureVisible(convertBlBtn);
        await tester.tap(convertBlBtn);
        await flushRealAsync(tester);
        expectNoException(tester);

        late ErpDocumentModel convertedBl;
        await tester.runAsync(() async {
          final all = await AppDatabase.instance.listErpDocuments();
          convertedBl = all.firstWhere(
            (d) => d.docType == 'BL' && d.customerName == 'คุณลูกค้า FlowAccount',
          );
        });
        expect(convertedBl.showStamp, isFalse);
        expect(convertedBl.netPayable, 94640.0);

        await flushRealAsync(tester);
        await tester.runAsync(() => db.close());
      },
    );
  });
}
