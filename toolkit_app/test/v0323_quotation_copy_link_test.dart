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
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _RecordingShareTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})>
      calls = [];

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body, headers: headers));
    if (uri.path == '/api/erp/share-link') {
      final kind = body['kind'] as String? ?? 'saved_quotation';
      final docId = kind == 'erp_doc'
          ? (body['docId'] as String? ?? 'doc_test')
          : (body['shareDocId'] as String? ?? 'qts_test');
      final docNum = kind == 'erp_doc'
          ? ((body['doc'] as Map<String, dynamic>?)?['docNumber'] as String? ??
              'QT-ERP-01')
          : (body['qtNumber'] as String? ?? 'QT-CALC-01');
      final cust = kind == 'erp_doc'
          ? ((body['doc'] as Map<String, dynamic>?)?['customerName']
                  as String? ??
              'ลูกค้า')
          : (body['customerName'] as String? ?? 'ลูกค้า');
      final shareUrl = 'https://akarapol.test/share/doc/$docId?t=tok_$docId';
      final shareText =
          'ใบเสนอราคา $docNum — $cust\nยอดรวมสุทธิ: ฿25,000.00\nเปิดดูเอกสาร A4 / ดาวน์โหลด PDF: $shareUrl';
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'kind': 'doc',
          'docId': docId,
          'docNumber': docNum,
          'token': 'tok_$docId',
          'shareUrl': shareUrl,
          'shareText': shareText,
        }),
      );
    }
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

void main() {
  String lastClipboardText = '';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('net.nfet.printing'),
      (call) async {
        if (call.method == 'printingInfo') {
          return <String, dynamic>{
            'directPrint': false,
            'dynamicLayout': false,
            'canPrint': false,
            'canConvertHtml': false,
            'canShare': false,
            'canRaster': false,
          };
        }
        return null;
      },
    );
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

  setUp(() {
    lastClipboardText = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        lastClipboardText = (args?['text'] as String?) ?? '';
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': lastClipboardText};
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<({Database db, _RecordingShareTransport transport})>
      freshOwnerEnv() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.markPricingNoticeSeen();
    await AppDatabase.instance.setCloudSessionExpired(false);
    final transport = _RecordingShareTransport();
    CloudSyncService.instance.transport = transport;
    await AppDatabase.instance.saveCloudSession(
      const CloudSession(
        serverUrl: 'https://akarapol.test',
        token: 'owner-tok-v0323',
        userId: 'u_owner',
        email: 'admin@akkaraphon.local',
        displayName: 'เจ้าของร้าน',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2099-12-31T00:00:00Z',
      ),
    );
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return (db: db, transport: transport);
  }

  Future<void> flushAsync(WidgetTester tester, {int rounds = 20}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (int i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      if (finder.evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 450));
        return;
      }
    }
  }

  testWidgets(
      'QuotationPreviewScreen: 1-tap save & copy link for LINE / LINE@ copies URL to clipboard and reuses persistent shareDocId',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    final env = await tester.runAsync(freshOwnerEnv);
    addTearDown(() async {
      await tester.runAsync(() => env!.db.close());
    });

    final projectId = await tester.runAsync(
      () => AppDatabase.instance.createProject(
        name: 'บ้านคุณสมชาย ลาดพร้าว',
        note: 'ทดสอบแชร์ลิงก์ LINE@',
      ),
    );

    final unsavedQt = SavedQuotation(
      projectId: projectId!,
      qtNumber: 'QT-20261212-001',
      docTitle: 'ใบเสนอราคา (Quotation)',
      mode: 'ITEMIZED',
      issueDate: '12/12/2026',
      validUntil: '11/01/2027',
      customerName: 'คุณสมชาย ใจดี',
      customerAddress: '99 ถ.ลาดพร้าว กรุงเทพฯ',
      customerContact: '081-234-5678',
      projectName: 'บ้านคุณสมชาย ลาดพร้าว',
      projectLocation: 'ลาดพร้าว 71',
      lines: const [
        QuotationLineEntry(
          label: 'บานเลื่อนสลับ 2 บาน ชุดท้องตลาด',
          subtitle: 'อลูมิเนียม 1.2 มม. สีดำ · กระจกเขียวใส 6 มม.',
          sizeText: '2000×2050 มม.',
          qty: 2,
          unitPrice: 12500,
          confirmed: true,
          patternId: 'c1_pat_s2_alt',
        ),
      ],
      lumpSumPrice: 25000,
      discount: 0,
      vatEnabled: false,
      subtotal: 25000,
      vatAmount: 0,
      netTotal: 25000,
      paymentTerms: 'มัดจำ 50% วันสั่งผลิต',
      leadTime: '15 วันทำการ',
      warranty: 'รับประกันงานติดตั้ง 1 ปี',
      remarks: 'รวมค่าติดตั้งหน้างาน',
      revisionTag: 'PREVIEW',
      createdAt: DateTime(2026, 12, 12),
    );

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.15),
          ),
          child: child!,
        ),
        home: QuotationPreviewScreen(
          quotation: unsavedQt,
          shopInfo: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
          isAlreadySaved: false,
        ),
      ),
    );
    await flushAsync(tester, rounds: 8);
    expect(tester.takeException(), isNull);

    final saveAndCopyBtn = find.byKey(
      const ValueKey('qt_preview_save_and_copy_link_btn'),
    );
    expect(saveAndCopyBtn, findsOneWidget);

    await tester.tap(saveAndCopyBtn);
    await pumpUntilFound(tester, find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'));
    expect(tester.takeException(), isNull);

    // 1. Saved locally + POST /api/erp/share-link called once
    final shareCalls = env!.transport.calls
        .where((c) => c.uri.path == '/api/erp/share-link')
        .toList();
    expect(shareCalls, hasLength(1));
    final firstShareId = shareCalls.first.body['shareDocId'] as String;
    expect(firstShareId, startsWith('qts_'));
    expect(shareCalls.first.body['qtNumber'], 'QT-20261212-001');
    expect(shareCalls.first.body['customerName'], 'คุณสมชาย ใจดี');

    // 2. Clipboard immediately holds the direct shareUrl for pasting into LINE@
    expect(
      lastClipboardText,
      'https://akarapol.test/share/doc/$firstShareId?t=tok_$firstShareId',
    );

    // 3. Confirmation sheet is visible and lets user copy summary + link
    expect(find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'), findsOneWidget);
    expect(find.byKey(const ValueKey('share_sheet_url_text')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('share_sheet_copy_summary_btn')));
    await flushAsync(tester, rounds: 4);
    expect(lastClipboardText, contains('ใบเสนอราคา QT-20261212-001'));
    expect(
      lastClipboardText,
      contains('https://akarapol.test/share/doc/$firstShareId?t=tok_$firstShareId'),
    );

    // 4. Saved bottom bar now shows prominent LINE / LINE@ copy button and reuses exact same shareDocId
    final bottomCopyBtn = find.byKey(const ValueKey('qt_preview_copy_link_btn'));
    expect(bottomCopyBtn, findsOneWidget);
    await tester.tap(bottomCopyBtn);
    await pumpUntilFound(tester, find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'));
    expect(tester.takeException(), isNull);

    final allShareCalls = env.transport.calls
        .where((c) => c.uri.path == '/api/erp/share-link')
        .toList();
    expect(allShareCalls, hasLength(2));
    expect(allShareCalls[1].body['shareDocId'], firstShareId);
  });

  testWidgets(
      'QuotationHistoryScreen & ErpSalesDocsScreen: 1-tap copy link buttons work cleanly at 360x740 @ 1.15x',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    final env = await tester.runAsync(freshOwnerEnv);
    addTearDown(() async {
      await tester.runAsync(() => env!.db.close());
    });

    final projectId = await tester.runAsync(
      () => AppDatabase.instance.createProject(
        name: 'โครงการทดสอบประวัติใบเสนอราคา',
      ),
    );
    final savedQtId = await tester.runAsync(
      () => AppDatabase.instance.saveQuotation(
        SavedQuotation(
          projectId: projectId!,
          qtNumber: 'QT-HIST-2026-09',
          docTitle: 'ใบเสนอราคา',
          mode: 'LUMP_SUM',
          issueDate: '12/12/2026',
          validUntil: '11/01/2027',
          customerName: 'บจก. สยามบิลดิ้ง',
          projectName: 'อาคารสำนักงาน 3 ชั้น',
          lines: const [],
          lumpSumPrice: 180000,
          subtotal: 180000,
          vatAmount: 0,
          netTotal: 180000,
          revisionTag: 'R1',
          createdAt: DateTime(2026, 12, 12),
        ),
      ),
    );
    expect(savedQtId, isPositive);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.15),
          ),
          child: child!,
        ),
        home: QuotationHistoryScreen(projectId: projectId!),
      ),
    );
    await flushAsync(tester, rounds: 6);
    expect(tester.takeException(), isNull);

    final histCopyBtn = find.byKey(const ValueKey('qt_hist_copy_link_0'));
    expect(histCopyBtn, findsOneWidget);
    await tester.tap(histCopyBtn);
    await pumpUntilFound(tester, find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'));
    expect(tester.takeException(), isNull);
    expect(lastClipboardText, contains('/share/doc/qts_'));
    await tester.tap(find.byKey(const ValueKey('share_sheet_close_btn')));
    await flushAsync(tester, rounds: 8);

    // Now test ErpSalesDocsScreen with a local ERP quotation
    const erpDocId = 'doc_erp_qt_0323';
    await tester.runAsync(
      () => AppDatabase.instance.upsertErpDocument(
        ErpDocumentModel(
          id: erpDocId,
          docType: 'QT',
          docNumber: 'QT202612-0088',
          status: 'PENDING',
          issueDate: '2026-12-12',
          customerName: 'คุณวิภาวี สุขสวัสดิ์',
          projectName: 'กั้นห้องกระจกออฟฟิศ',
          vatMode: 'EXCLUDE_VAT',
          vatRate: 7,
          subtotal: 30000,
          priceBeforeVat: 30000,
          vatAmount: 2100,
          grandTotal: 32100,
          netPayable: 32100,
          bahtText: 'สามหมื่นสองพันหนึ่งร้อยบาทถ้วน',
          items: const [
            ErpDocLineModel(
              itemCode: 'W01',
              description: 'ชุดบานสวิงคู่หน้าสำนักงาน',
              quantity: 1,
              unit: 'ชุด',
              unitPrice: 30000,
              lineTotal: 30000,
            ),
          ],
          updatedAt: '2026-12-12T11:00:00.000Z',
          syncStatus: 'pending',
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.15),
          ),
          child: child!,
        ),
        home: const ErpSalesDocsScreen(),
      ),
    );
    await flushAsync(tester, rounds: 8);
    expect(tester.takeException(), isNull);

    final erpCopyBtn = find.byKey(const ValueKey('erp_doc_copy_link_$erpDocId'));
    expect(erpCopyBtn, findsOneWidget);
    await tester.tap(erpCopyBtn);
    await pumpUntilFound(tester, find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'));
    expect(tester.takeException(), isNull);

    expect(
      lastClipboardText,
      'https://akarapol.test/share/doc/$erpDocId?t=tok_$erpDocId',
    );
    expect(find.text('คัดลอกลิงก์เรียบร้อยแล้ว!'), findsOneWidget);
  });
}
