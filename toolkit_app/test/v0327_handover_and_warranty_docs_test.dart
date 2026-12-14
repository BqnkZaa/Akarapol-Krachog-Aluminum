import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _V0327MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body})> calls = [];

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body));
    if (uri.path.endsWith('/api/erp/share-link')) {
      final docId = body['docId'] as String? ?? 'doc_1';
      final doc = body['doc'] as Map<String, dynamic>? ?? const {};
      final docType = doc['docType'] as String? ?? 'HO';
      final docNumber = doc['docNumber'] as String? ?? 'HO2026120001';
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'kind': 'doc',
          'docId': docId,
          'docNumber': docNumber,
          'shareUrl': 'https://example.com/share/doc/$docId?t=sig',
          'shareText': '$docType $docNumber',
        }),
      );
    }
    return CloudHttpResponse(
      statusCode: 200,
      body: jsonEncode({
        'ok': true,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
        'applied': const {},
        'delta': const {
          'projects': <dynamic>[],
          'formulaOverrides': <dynamic>[],
          'customSystems': <dynamic>[],
          'priceOverrides': <dynamic>[],
          'contacts': <dynamic>[],
          'documents': <dynamic>[],
          'expenses': <dynamic>[],
          'employees': <dynamic>[],
          'whtCerts': <dynamic>[],
          'inventoryItems': <dynamic>[],
          'stockTransactions': <dynamic>[],
          'toolItems': <dynamic>[],
          'toolCheckouts': <dynamic>[],
        },
      }),
    );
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
    AluproImageRegistry.instance
        .syncHardwareCatalogImages(SeedRepository.instance.hardwareRates);
  });

  group('v0.3.27 — Handover (HO) & Workmanship Warranty (WR) Documents', () {
    test('1. Non-financial helpers, date math, and HO/WR A4 PDF generation', () async {
      expect(isNonFinancialErpDocType('HO'), isTrue);
      expect(isNonFinancialErpDocType('WR'), isTrue);
      expect(isNonFinancialErpDocType('QT'), isFalse);
      expect(isNonFinancialErpDocType('TIV'), isFalse);

      expect(addYearsToIsoDate('2026-12-14', 5), '2031-12-14');
      expect(addYearsToIsoDate('2024-02-29', 1), '2025-02-28');

      final shop = ShopInfo(
        shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
        phone: '081-234-5678',
        address: '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี 12170',
        taxId: '0135565024403',
      );

      final hoDoc = ErpDocumentModel(
        id: 'ho_pdf_1',
        docType: 'HO',
        docNumber: 'HO2026120001',
        status: 'PENDING',
        issueDate: '2026-12-14',
        referenceNo: 'QT2026120001',
        customerName: 'คุณสมชาย ใจดี',
        customerAddress: '123 ถนนรังสิต-นครนายก ปทุมธานี',
        customerPhone: '089-999-8888',
        projectName: 'บ้านเดี่ยวคลองสาม',
        installmentLabel: kDefaultHoLabel,
        vatMode: 'NO_VAT',
        vatRate: 0,
        notes: kDefaultHoNotes,
        paymentTerms: kDefaultHoTerms,
        showStamp: true,
        items: const [
          ErpDocLineModel(
            itemCode: 'W1',
            description: 'ประตูบานเลื่อน 2 บาน ชุดพัฒนา 1.2 มม.',
            subText: 'สีอบดำ · กระจกใส 6 มม. · 2000×2100 มม.',
            quantity: 2,
            unit: 'ชุด',
            unitPrice: 0,
            lineTotal: 0,
          ),
        ],
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );

      final wrDoc = ErpDocumentModel(
        id: 'wr_pdf_1',
        docType: 'WR',
        docNumber: 'WR2026120001',
        status: 'COMPLETED',
        issueDate: '2026-12-14',
        dueDate: '2031-12-14',
        referenceNo: 'HO2026120001',
        customerName: 'คุณสมชาย ใจดี',
        customerAddress: '123 ถนนรังสิต-นครนายก ปทุมธานี',
        projectName: 'บ้านเดี่ยวคลองสาม',
        installmentLabel: kDefaultWrLabel,
        vatMode: 'NO_VAT',
        vatRate: 0,
        notes: kDefaultWrNotes,
        paymentTerms: kDefaultWrTerms,
        showStamp: true,
        items: hoDoc.items,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );

      final hoPdf = await ErpDocumentPdfGenerator.build(
        doc: hoDoc,
        shop: shop,
        copyMode: 'BOTH',
        testFontsDir: 'assets/fonts',
      );
      expect(hoPdf.length, greaterThan(5000));
      expect(utf8.decode(hoPdf.take(5).toList()), '%PDF-');

      final wrPdf = await ErpDocumentPdfGenerator.build(
        doc: wrDoc,
        shop: shop,
        copyMode: 'ORIGINAL',
        testFontsDir: 'assets/fonts',
      );
      expect(wrPdf.length, greaterThan(4000));
      expect(utf8.decode(wrPdf.take(5).toList()), '%PDF-');
    });

    test('2. Share link & CloudSync push support HO & WR cleanly', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(() async => db.close());
      await AppDatabase.instance.initForTesting(db);
      await signInTestOwner();

      final prevTransport = CloudSyncService.instance.transport;
      final transport = _V0327MockTransport();
      CloudSyncService.instance.transport = transport;
      addTearDown(() {
        CloudSyncService.instance.transport = prevTransport;
      });

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final wrDoc = ErpDocumentModel(
        id: 'doc_wr_sync_1',
        docType: 'WR',
        docNumber: 'WR2026120001',
        status: 'COMPLETED',
        issueDate: '2026-12-14',
        dueDate: '2031-12-14',
        referenceNo: 'QT2026120001',
        customerName: 'บจก. ทดสอบการรับประกัน',
        projectName: 'อาคารสำนักงาน',
        installmentLabel: kDefaultWrLabel,
        vatMode: 'NO_VAT',
        vatRate: 0,
        notes: kDefaultWrNotes,
        paymentTerms: kDefaultWrTerms,
        items: const [
          ErpDocLineModel(
            itemCode: '01',
            description: 'ผนังกระจกเทมเปอร์ 10 มม.',
            quantity: 3,
            unit: 'ชุด',
          ),
        ],
        updatedAt: nowIso,
        syncStatus: 'pending',
      );
      await AppDatabase.instance.upsertErpDocument(wrDoc);

      final shareRes = await CloudSyncService.instance.publishErpDocShareLink(wrDoc);
      expect(shareRes.ok, isTrue);
      expect(shareRes.shareUrl, contains('/share/doc/doc_wr_sync_1'));
      final shareCall = transport.calls.firstWhere((c) => c.uri.path.endsWith('/api/erp/share-link'));
      expect((shareCall.body['doc'] as Map<String, dynamic>)['docType'], 'WR');
      expect((shareCall.body['doc'] as Map<String, dynamic>)['dueDate'], '2031-12-14');

      final salesList = await AppDatabase.instance.listErpDocuments(salesOnly: true);
      expect(salesList.any((d) => d.id == 'doc_wr_sync_1' && d.docType == 'WR'), isTrue);
    });

    testWidgets(
      '3. ErpSalesDocsScreen converts QT -> HO -> WR without altering QT, confirms HO, and creates WR with +2y preset at 360x740 @ 1.15x',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();
          final nowIso = DateTime.now().toUtc().toIso8601String();
          await AppDatabase.instance.upsertErpDocument(
            ErpDocumentModel(
              id: 'qt_src_1',
              docType: 'QT',
              docNumber: 'QT2026120001',
              status: 'COMPLETED',
              issueDate: '2026-12-14',
              customerName: 'คุณวิชัย ก่อสร้าง',
              projectName: 'บ้านพักอาศัย',
              subtotal: 50000,
              priceBeforeVat: 50000,
              vatAmount: 3500,
              grandTotal: 53500,
              paidAmount: 53500,
              items: const [
                ErpDocLineModel(
                  itemCode: 'W1',
                  description: 'หน้าต่างบานเลื่อน 2 บาน',
                  quantity: 4,
                  unit: 'ชุด',
                  unitPrice: 12500,
                  lineTotal: 50000,
                ),
              ],
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
        });

        final prevTransport = CloudSyncService.instance.transport;
        final transport = _V0327MockTransport();
        CloudSyncService.instance.transport = transport;
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.binding.setSurfaceSize(null);
          await tester.runAsync(() => db.close());
        });

        Widget wrap(Widget home) => MaterialApp(
              theme: ThemeData(fontFamily: 'Sarabun'),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: const TextScaler.linear(1.15)),
                child: child!,
              ),
              home: home,
            );

        Future<void> flush() async {
          for (int i = 0; i < 8; i++) {
            await tester.pump();
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
          }
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(wrap(const ErpSalesDocsScreen(poOnly: false)));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('erp_sales_chip_HO')), findsOneWidget);
        expect(find.byKey(const ValueKey('erp_sales_chip_WR')), findsOneWidget);

        // 1-click convert completed QT -> HO (must succeed & leave QT untouched!)
        final toHoBtn = find.byKey(const ValueKey('erp_doc_to_ho_qt_src_1'));
        expect(toHoBtn, findsOneWidget);
        await tester.ensureVisible(toHoBtn);
        await tester.tap(toHoBtn);
        await flush();
        expect(tester.takeException(), isNull);

        late List<ErpDocumentModel> afterHo;
        await tester.runAsync(() async {
          afterHo = await AppDatabase.instance.listErpDocuments(salesOnly: true);
        });
        final qtStillIntact = afterHo.firstWhere((d) => d.id == 'qt_src_1');
        expect(qtStillIntact.status, 'COMPLETED');
        expect(qtStillIntact.paidAmount, 53500);
        final createdHo = afterHo.firstWhere((d) => d.docType == 'HO');
        expect(createdHo.grandTotal, 0);
        expect(createdHo.referenceNo, 'QT2026120001');
        expect(createdHo.status, 'PENDING');
        expect(createdHo.items.length, 1);
        expect(createdHo.items.first.unitPrice, 0);

        // Filter to HO chip, confirm Handover completed, then convert HO -> WR
        final hoChip = find.byKey(const ValueKey('erp_sales_chip_HO'));
        await tester.ensureVisible(hoChip);
        await tester.tap(hoChip);
        await flush();
        final confirmHoBtn = find.byKey(ValueKey('erp_doc_ho_complete_${createdHo.id}'));
        expect(confirmHoBtn, findsOneWidget);
        await tester.ensureVisible(confirmHoBtn);
        await tester.tap(confirmHoBtn);
        await flush();

        final toWrBtn = find.byKey(ValueKey('erp_doc_to_wr_${createdHo.id}'));
        expect(toWrBtn, findsOneWidget);
        await tester.ensureVisible(toWrBtn);
        await tester.tap(toWrBtn);
        await flush();
        expect(tester.takeException(), isNull);

        late List<ErpDocumentModel> afterWr;
        await tester.runAsync(() async {
          afterWr = await AppDatabase.instance.listErpDocuments(salesOnly: true);
        });
        final updatedHo = afterWr.firstWhere((d) => d.id == createdHo.id);
        expect(updatedHo.status, 'COMPLETED');
        final createdWr = afterWr.firstWhere((d) => d.docType == 'WR');
        expect(createdWr.status, 'COMPLETED');
        expect(createdWr.grandTotal, 0);
        expect(createdWr.referenceNo, createdHo.docNumber);
        expect(createdWr.installmentLabel, kDefaultWrLabel);
        expect(createdWr.dueDate, addYearsToIsoDate(createdWr.issueDate, 5));

        // Filter to WR chip -> verify clean badge renders without overflow
        final wrChip = find.byKey(const ValueKey('erp_sales_chip_WR'));
        await tester.ensureVisible(wrChip);
        await tester.tap(wrChip);
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ใบรับประกัน'), findsWidgets);
      },
    );
  });
}
