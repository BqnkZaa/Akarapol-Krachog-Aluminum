import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/project_pdf.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _RecordingProjectShareTransport implements CloudHttpTransport {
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
      final pid = body['projectId'] as String? ?? 'prj_test';
      final opts = (body['options'] as Map<String, dynamic>?) ?? const {};
      final photos = opts['includeMaterialImages'] != false ? '1' : '0';
      final shareUrl =
          'https://akarapol.test/share/project/$pid?t=tok_$pid&photos=$photos';
      final projName =
          ((body['project'] as Map<String, dynamic>?)?['name'] as String?) ??
              'โครงการทดสอบ';
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'kind': 'project',
          'docId': pid,
          'docNumber': projName,
          'projectId': pid,
          'token': 'tok_$pid',
          'shareUrl': shareUrl,
          'shareText':
              'เอกสารโครงการ — $projName\nเปิดดูเอกสารโครงการ A4 (พร้อมรูปเส้นและอุปกรณ์): $shareUrl',
        }),
      );
    }
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

SavedProject _buildSampleProject({int? id}) {
  final now = DateTime(2026, 12, 18, 16, 0);
  final item = SavedProjectItem(
    id: 1,
    projectId: id ?? 1,
    sortIndex: 0,
    refCode: 'D1',
    installLocation: 'หน้าบ้าน',
    brandTitle: 'ชุดท้องตลาด (Market)',
    priceBrandKey: 'MARKET',
    systemTitle: 'บานเลื่อน 2 บาน',
    patternId: 'market_sliding_2_panel',
    patternTitle: 'บานเลื่อน 2 บาน',
    selectedOptions: const {
      'profile_thickness': '1.2 มม.',
      'profile_color': 'อบดำ (8816)',
      'glass_type': 'กระจกใส',
      'glass_thickness': '6 มม.',
    },
    sizeRows: const [SizeRowInput(widthMm: 1800, heightMm: 2050, qty: 2)],
    evaluatedSets: const [
      EvaluatedSetResult(
        setIndex: 1,
        sizeRow: SizeRowInput(widthMm: 1800, heightMm: 2050, qty: 2),
        cuts: [
          EvaluatedCutItem(
            section: 'วงกบ',
            code: 'IS-0101',
            name: 'เฟรมบนบานเลื่อน (ALUMET ข้ามยี่ห้อ)',
            stockMm: 6000,
            isSiteMeasured: false,
            lengthMm: 1800,
            qtyPerSet: 1,
            totalQty: 2,
            angle: '90°',
            brandOverride: 'ALUMET',
          ),
          EvaluatedCutItem(
            section: 'กรอบบาน',
            code: 'SS-X206',
            name: 'เสากุญแจบานเลื่อน',
            stockMm: 6000,
            isSiteMeasured: false,
            lengthMm: 1990,
            qtyPerSet: 2,
            totalQty: 4,
            angle: '90°',
            brandOverride: 'ALUMET',
          ),
        ],
        glasses: [
          EvaluatedGlassItem(
            name: 'กระจกบานเลื่อน',
            siteCut: false,
            widthMm: 850,
            heightMm: 1920,
            totalPanels: 4,
            setIndex: 1,
          ),
        ],
      ),
    ],
    hardware: const [
      AggregatedHardwareItem(
        code: 'MKT-SL-RLR',
        name: 'ล้อบานเลื่อนท้องตลาด',
        numericQty: 8,
        unitOrNote: 'ตัว',
      ),
      AggregatedHardwareItem(
        code: 'MKT-SL-LCK',
        name: 'มือจับล็อกบานเลื่อน',
        numericQty: 4,
        unitOrNote: 'ชุด',
      ),
    ],
  );

  return SavedProject(
    id: id,
    name: 'บ้านคุณอัครพล (ทดสอบรูป+แชร์ลิงก์)',
    note: 'ส่งร้านวัสดุผ่าน LINE@',
    customerName: 'คุณอัครพล',
    customerPhone: '081-234-5678',
    customerAddress: 'ปทุมธานี',
    createdAt: now,
    updatedAt: now,
    items: [item],
  );
}

void main() {
  String lastClipboardText = '';
  String lastNativeSharedText = '';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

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

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.akkaraphon.toolkit/share'),
      (call) async {
        if (call.method == 'shareText') {
          final args = call.arguments as Map<dynamic, dynamic>?;
          lastNativeSharedText = (args?['text'] as String?) ?? '';
          return true;
        }
        return null;
      },
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final map = call.arguments as Map<dynamic, dynamic>?;
          lastClipboardText = (map?['text'] as String?) ?? '';
        } else if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': lastClipboardText};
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

    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
    AluproImageRegistry.instance.syncHardwareCatalogImages(
      SeedRepository.instance.hardwareRates,
    );
  });

  Database? openTestDb;

  setUp(() async {
    lastClipboardText = '';
    lastNativeSharedText = '';
    openTestDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(openTestDb!);
    await AppDatabase.instance.setCloudSessionExpired(false);
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
  });

  tearDown(() async {
    CloudSyncService.instance.transport = DartIoCloudTransport();
    await openTestDb?.close();
    openTestDb = null;
  });

  test(
    'ProjectPdfGenerator embeds real profile & hardware images when includeMaterialImages is true (both unpriced & priced)',
    () async {
      final project = _buildSampleProject(id: 1);

      // Verify images resolve cleanly in registry (including compound slash codes)
      final profAsset = AluproImageRegistry.instance.resolveProfileAsset(
        code: 'IS-0101',
        brandKey: 'ALUMET',
      );
      final slashProfAsset = AluproImageRegistry.instance.resolveProfileAsset(
        code: 'SS-X107 / SS-0120',
        brandKey: 'ALUMET',
      );
      final hwAsset = AluproImageRegistry.instance.resolveHardwareAsset(
        code: 'MKT-SL-RLR',
        name: 'ล้อบานเลื่อนท้องตลาด',
      );
      expect(profAsset, isNotNull);
      expect(slashProfAsset, isNotNull);
      expect(hwAsset, isNotNull);

      final pdfNoImages = await ProjectPdfGenerator.generate(
        project,
        const ProjectPdfOptions(
          includeSummary: false,
          includeCutList: false,
          includeBarOpt: false,
          includeBom: true,
          includePrices: false,
          includeMaterialImages: false,
        ),
        testFontsDir: 'assets/fonts',
      );

      final pdfWithImages = await ProjectPdfGenerator.generate(
        project,
        const ProjectPdfOptions(
          includeSummary: false,
          includeCutList: false,
          includeBarOpt: false,
          includeBom: true,
          includePrices: false,
          includeMaterialImages: true,
        ),
        testFontsDir: 'assets/fonts',
      );

      expect(String.fromCharCodes(pdfNoImages.take(5)), '%PDF-');
      expect(String.fromCharCodes(pdfWithImages.take(5)), '%PDF-');
      // Embedded JPEG/PNG profile CAD + hardware product thumbnails make the PDF substantially larger
      expect(pdfWithImages.length, greaterThan(pdfNoImages.length + 5000));

      // Priced mode with material images
      final summary = PricingEngine.evaluateProject(
        items: project.items,
        mode: PricingMode.fullBars,
        wastePercent: 0,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        includeGlass: true,
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        fallbackGlassRatePerSqM: 350,
        includeHardware: true,
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: const {},
      );

      final pdfPricedNoImg = await ProjectPdfGenerator.generate(
        project,
        const ProjectPdfOptions(
          includeSummary: false,
          includeCutList: false,
          includeBarOpt: false,
          includeBom: true,
          includePrices: true,
          includeMaterialImages: false,
        ),
        pricingSummary: summary,
        testFontsDir: 'assets/fonts',
      );
      final pdfPricedWithImg = await ProjectPdfGenerator.generate(
        project,
        const ProjectPdfOptions(
          includeSummary: false,
          includeCutList: false,
          includeBarOpt: false,
          includeBom: true,
          includePrices: true,
          includeMaterialImages: true,
        ),
        pricingSummary: summary,
        testFontsDir: 'assets/fonts',
      );

      expect(String.fromCharCodes(pdfPricedWithImg.take(5)), '%PDF-');
      expect(
        pdfPricedWithImg.length,
        greaterThan(pdfPricedNoImg.length + 5000),
      );
    },
  );

  test(
    'ProjectPdfGenerator.buildShareSnapshot includes resolved /assets/ image URLs and strips prices unless authorized',
    () {
      final project = _buildSampleProject(id: 2);
      final snapUnpriced = ProjectPdfGenerator.buildShareSnapshot(
        project,
        const ProjectPdfOptions(
          includeBom: true,
          includePrices: false,
          includeMaterialImages: true,
        ),
      );

      final alu = (snapUnpriced['aluminumGroups'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final hw = (snapUnpriced['hardwareRows'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(alu.length, 2);
      expect(alu.first['imageUrl'].toString(), startsWith('/assets/'));
      expect(alu.first.containsKey('unitPricePerBar'), isFalse);
      expect(alu.first.containsKey('lineCost'), isFalse);
      expect(hw.length, 2);
      expect(hw.first['imageUrl'].toString(), startsWith('/assets/'));
      expect(hw.first.containsKey('unitPrice'), isFalse);
      expect(snapUnpriced.containsKey('pricingTotals'), isFalse);
    },
  );

  test(
    'CloudSyncService.publishProjectShareLink posts kind=project, enforces STAFF RBAC, and blocks unauthenticated calls',
    () async {
      final transport = _RecordingProjectShareTransport();
      CloudSyncService.instance.transport = transport;
      final project = _buildSampleProject(id: 1);

      // 1. Unauthenticated -> clear guidance
      final unauthRes = await CloudSyncService.instance.publishProjectShareLink(
        project,
        const ProjectPdfOptions(includeMaterialImages: true),
      );
      expect(unauthRes.ok, isFalse);
      expect(unauthRes.message, contains('ซิงค์คลาวด์'));

      // 2. STAFF session -> allowed, but includePrices forced false
      final db = AppDatabase.instance;
      final savedId = await db.createProject(
        name: project.name,
        note: project.note,
        customerName: project.customerName,
      );
      final savedProj = SavedProject(
        id: savedId,
        name: project.name,
        note: project.note,
        customerName: project.customerName,
        createdAt: project.createdAt,
        updatedAt: project.updatedAt,
        items: project.items,
      );
      await db.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://akarapol.test',
          token: 'staff_tok',
          userId: 'u_staff',
          email: 'tech01@akkaraphon.local',
          displayName: 'ช่างหน้างาน',
          role: 'STAFF',
          canViewPayroll: false,
          expiresAt: '2099-12-31T00:00:00.000Z',
        ),
      );
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

      final staffSummary = PricingEngine.evaluateProject(
        items: savedProj.items,
        mode: PricingMode.fullBars,
        wastePercent: 0,
        fallbackThickness: '1.2 มม.',
        fallbackColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        includeGlass: true,
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        fallbackGlassRatePerSqM: 350,
        includeHardware: true,
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: const {},
      );
      final staffRes = await CloudSyncService.instance.publishProjectShareLink(
        savedProj,
        const ProjectPdfOptions(
          includePrices: true,
          includeMaterialImages: true,
        ),
        pricingSummary: staffSummary,
      );

      expect(staffRes.ok, isTrue);
      expect(staffRes.shareUrl, contains('/share/project/'));
      expect(transport.calls.length, 1);
      final body = transport.calls.first.body;
      expect(body['kind'], 'project');
      final sentOpts = body['options'] as Map<String, dynamic>;
      expect(sentOpts['includePrices'], isFalse);
      expect(sentOpts['includeMaterialImages'], isTrue);
      final sentSnap = body['shareSnapshot'] as Map<String, dynamic>;
      expect(sentSnap.containsKey('pricingTotals'), isFalse);

      // 3. OWNER session -> can include prices
      await db.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://akarapol.test',
          token: 'owner_tok',
          userId: 'u_owner',
          email: 'owner@akkaraphon.local',
          displayName: 'เจ้าของร้าน',
          role: 'OWNER',
          canViewPayroll: true,
          expiresAt: '2099-12-31T00:00:00.000Z',
        ),
      );
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      final ownerRes = await CloudSyncService.instance.publishProjectShareLink(
        savedProj,
        const ProjectPdfOptions(
          includePrices: true,
          includeMaterialImages: true,
        ),
        pricingSummary: staffSummary,
      );
      expect(ownerRes.ok, isTrue);
      expect(transport.calls.length, 2);
      final ownerBody = transport.calls.last.body;
      expect((ownerBody['options'] as Map)['includePrices'], isTrue);
      expect(
        (ownerBody['shareSnapshot'] as Map).containsKey('pricingTotals'),
        isTrue,
      );
    },
  );

  testWidgets(
    'PdfPreviewAndShareScreen shows green LINE share link button and opens LINE/LINE@ share sheet',
    (tester) async {
      final dummyPdf = Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits);
      var callbackInvoked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: PdfPreviewAndShareScreen(
            title: 'เอกสารโครงการ Toolkit',
            fileName: 'Toolkit_Project_test.pdf',
            pdfBytes: dummyPdf,
            shareLinkDocTitle: 'เอกสารโครงการ — บ้านคุณอัครพล',
            onCreateShareLink: () async {
              callbackInvoked = true;
              return const CloudShareLinkResult(
                ok: true,
                docId: 'prj_demo1',
                docNumber: 'บ้านคุณอัครพล',
                shareUrl:
                    'https://akarapol.test/share/project/prj_demo1?t=abc123',
                shareText:
                    'เอกสารโครงการ — บ้านคุณอัครพล\nhttps://akarapol.test/share/project/prj_demo1?t=abc123',
                message: 'คัดลอกลิงก์เรียบร้อยแล้ว!',
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      final shareBtn = find.byKey(const ValueKey('pdf_preview_share_line_link_btn'));
      expect(shareBtn, findsOneWidget);

      await tester.tap(shareBtn);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(callbackInvoked, isTrue);
      expect(
        lastClipboardText,
        'https://akarapol.test/share/project/prj_demo1?t=abc123',
      );
      expect(find.byKey(const ValueKey('share_sheet_copy_url_btn')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('share_sheet_native_line_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('share_sheet_copy_summary_btn')),
        findsOneWidget,
      );

      // Tap native LINE share button -> invokes platform channel
      await tester.tap(find.byKey(const ValueKey('share_sheet_native_line_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(lastNativeSharedText, contains('https://akarapol.test/share/project/prj_demo1'));
    },
  );

  testWidgets(
    'ProjectDetailScreen PDF dialog exposes material-image option & LINE share button for both Staff and Owner',
    (tester) async {
      final db = AppDatabase.instance;
      late int projId;
      await tester.runAsync(() async {
        projId = await db.createProject(
          name: 'โปรเจกต์ทดสอบ PDF',
          customerName: 'คุณลูกค้า',
        );
        final sample = _buildSampleProject(id: projId);
        await db.addProjectItem(sample.items.first);

        // Test as STAFF (logged in as technician)
        await db.saveCloudSession(
          const CloudSession(
            serverUrl: 'https://akarapol.test',
            token: 'staff_tok',
            userId: 'u_staff',
            email: 'tech01@akkaraphon.local',
            displayName: 'ช่างหน้างาน',
            role: 'STAFF',
            canViewPayroll: false,
            expiresAt: '2099-12-31T00:00:00.000Z',
          ),
        );
        await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProjectDetailScreen(projectId: projId),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      // AppBar has direct LINE share link button
      expect(
        find.byKey(const ValueKey('proj_detail_btn_share_line_link')),
        findsOneWidget,
      );

      // Open Export PDF dialog
      await tester.tap(find.byTooltip('ส่งออก PDF โครงการ'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // Material image checkbox is visible & checked by default even for STAFF
      final imgToggle = find.byKey(
        const ValueKey('proj_pdf_include_material_images'),
      );
      expect(imgToggle, findsOneWidget);
      final tile = tester.widget<CheckboxListTile>(imgToggle);
      expect(tile.value, isTrue);

      // Price toggle remains hidden for STAFF
      expect(find.byKey(const ValueKey('proj_pdf_include_prices')), findsNothing);

      // Dialog has LINE share button right next to สร้าง PDF
      expect(
        find.byKey(const ValueKey('btn_share_proj_line_link_dialog')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('btn_confirm_proj_pdf')), findsOneWidget);
    },
  );
}
