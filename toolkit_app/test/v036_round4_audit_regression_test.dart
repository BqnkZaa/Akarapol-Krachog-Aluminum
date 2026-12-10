import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/pdf/erp_wht_50tawi_pdf.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/screens/erp_inventory_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _Round4MockTransport implements CloudHttpTransport {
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

  group('v0.3.6 Round 4 Audit Regressions — Auth, Sync & DB Hardening', () {
    test('Test 1: Empty token & non-string session field fail CLOSED with FormatException', () async {
      final db = await freshDb();

      // Case A: whitespace-only token
      await db.insert(
        'app_flags',
        {
          'flag_key': 'cloud_session_v1',
          'flag_value': jsonEncode({
            'serverUrl': 'https://example.test',
            'token': '   ',
            'userId': 'u_1',
            'email': 'owner@test.local',
            'displayName': 'Owner',
            'role': 'OWNER',
          }),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await expectLater(
        AppDatabase.instance.getCloudSession(),
        throwsA(isA<FormatException>()),
      );
      await CloudSyncService.instance.refreshStateFromLocal();
      expect(CloudSyncService.instance.state.value.sessionError, isTrue);
      expect(CloudSyncService.instance.state.value.canAccessOffice, isFalse);
      expect(CloudSyncService.instance.state.value.isRestrictedStaff, isTrue);

      // Case B: non-string field (email is int -> must wrap TypeError as FormatException)
      await db.insert(
        'app_flags',
        {
          'flag_key': 'cloud_session_v1',
          'flag_value': jsonEncode({
            'serverUrl': 'https://example.test',
            'token': 'valid-token',
            'userId': 'u_1',
            'email': 12345,
            'displayName': 'Owner',
            'role': 'OWNER',
          }),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await expectLater(
        AppDatabase.instance.getCloudSession(),
        throwsA(isA<FormatException>()),
      );
      await CloudSyncService.instance.refreshStateFromLocal();
      expect(CloudSyncService.instance.state.value.sessionError, isTrue);
      expect(CloudSyncService.instance.state.value.canAccessOffice, isFalse);

      await db.close();
    });

    test('Test 2: CloudSyncService.login rejects blank token from server', () async {
      final db = await freshDb();
      final mock = _Round4MockTransport()
        ..handler = (uri, body, headers) async => CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'token': '   ',
                'user': {
                  'id': 'u_1',
                  'email': 'owner@test.local',
                  'displayName': 'Owner',
                  'role': 'OWNER',
                },
              }),
            );
      CloudSyncService.instance.transport = mock;

      final res = await CloudSyncService.instance.login(
        serverUrl: 'https://example.test',
        email: 'owner@test.local',
        password: 'secret',
      );
      expect(res.ok, isFalse);
      expect(await AppDatabase.instance.getCloudSession(), isNull);

      await db.close();
    });

    test('Test 3: purgeSyncedErpCache clears dirty formula overrides and custom systems', () async {
      final db = await freshDb();
      await signInTestOwner();
      final now = DateTime.now().toUtc();
      const emptyFormula = VerifiedFormulaTable(
        key: 'test_r4_formula',
        header: 'Test Formula R4',
        cuts: [],
        glasses: [],
        hardware: [],
      );
      await AppDatabase.instance.saveFormulaOverride(
        PatternFormulaOverride(
          patternId: 'test_pat_r4',
          formulaTable: emptyFormula,
          updatedAt: now,
        ),
        markDirty: true,
      );
      await AppDatabase.instance.upsertCustomProfileSystem(
        CustomProfileSystem(
          id: 'csys_r4_1',
          categoryId: 'cat2_pattana',
          brandId: 'orm',
          brandTitle: 'ORM',
          priceBrandKey: 'ORM',
          systemTitle: 'R4 Test System',
          patternTitle: 'R4 Test Pattern',
          formulaTable: emptyFormula,
          createdAt: now,
          updatedAt: now,
        ),
        markDirty: true,
      );
      expect(await AppDatabase.instance.countPendingSyncItems(), greaterThanOrEqualTo(2));

      await AppDatabase.instance.purgeSyncedErpCache();

      expect(await AppDatabase.instance.countPendingSyncItems(), 0);
      expect(await AppDatabase.instance.isFormulaOverrideDirty('test_pat_r4'), isFalse);
      expect(await AppDatabase.instance.isCustomSystemDirty('csys_r4_1'), isFalse);

      await db.close();
    });

    test('Test 4: rejectedStockTxnIds deletes terminal local txn & forwards forceDeltaIds to Phase 2 pull', () async {
      final db = await freshDb();
      await AppDatabase.instance.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://example.test',
          token: 'owner-token',
          userId: 'u_1',
          email: 'owner@test.local',
          displayName: 'Owner',
          role: 'OWNER',
          canViewPayroll: true,
          expiresAt: '2026-12-31T00:00:00Z',
        ),
      );
      await AppDatabase.instance.saveLastSyncedAt('2026-12-08T09:00:00.000Z');
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

      // Create > maxProjectsPerChunk (6) projects so CloudSyncService uses Phase 1 pushOnly + Phase 2 pull
      for (int i = 0; i < 7; i++) {
        await AppDatabase.instance.createProject(
          name: 'โปรเจกต์บังคับ chunk $i',
          note: 'trigger Phase 1 pushOnly + Phase 2 forceDeltaIds',
        );
      }
      await AppDatabase.instance.upsertErpInventoryItem(
        const ErpInventoryItemModel(
          id: 'hw_r4_1',
          skuCode: 'R4-SKU-01',
          name: 'มือจับทดสอบ R4',
          brand: 'ALUMET',
          unit: 'ชิ้น',
          unitCost: 120.0,
          qtyOnHand: 10.0,
          updatedAt: '2026-12-08T08:00:00.000Z',
          syncStatus: 'synced',
        ),
      );
      final moved = await AppDatabase.instance.recordLocalStockMovement(
        itemId: 'hw_r4_1',
        txnType: 'OUT',
        qtyDelta: -2.0,
        note: 'เบิกทดสอบ',
        actorName: 'Owner',
        transactedAt: '2026-12-08',
      );
      final txnId = moved.transaction.id;
      expect(await AppDatabase.instance.countPendingSyncItems(), greaterThan(0));

      Map<String, dynamic>? pullRequestBody;
      final mock = _Round4MockTransport()
        ..handler = (uri, body, headers) async {
          if (body['pushOnly'] == true) {
            final muts = (body['mutations'] as Map<String, dynamic>?) ?? const {};
            final pushedProjs = (muts['projects'] as List<dynamic>?) ?? const [];
            final pushedTxns = (muts['stockTransactions'] as List<dynamic>?) ?? const [];
            return CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-08T10:00:00.000Z',
                'appliedProjectIds': pushedProjs
                    .map((p) => (p as Map<String, dynamic>)['id'])
                    .whereType<String>()
                    .toList(),
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': pushedTxns.isNotEmpty ? [txnId] : [],
                'forceDeltaIds': pushedTxns.isNotEmpty
                    ? {
                        'inventoryItems': ['hw_r4_1'],
                      }
                    : {},
              }),
            );
          }
          pullRequestBody = Map<String, dynamic>.from(body);
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'serverTime': '2026-12-08T10:00:01.000Z',
              'hasMore': false,
              'appliedProjectIds': [],
              'rejectedProjectIds': [],
              'appliedStockTxnIds': [],
              'rejectedStockTxnIds': [],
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
                'inventoryItems': [
                  {
                    'id': 'hw_r4_1',
                    'skuCode': 'R4-SKU-01',
                    'name': 'มือจับทดสอบ R4',
                    'brand': 'ALUMET',
                    'unit': 'ชิ้น',
                    'unitCost': 120.0,
                    'qtyOnHand': 10.0,
                    'updatedAt': '2026-12-08T10:00:00.000Z',
                  },
                ],
                'stockTransactions': [],
              },
            }),
          );
        };
      CloudSyncService.instance.transport = mock;

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isTrue);
      expect(pullRequestBody, isNotNull);
      final forwarded = pullRequestBody!['forceDeltaIds'] as Map<String, dynamic>?;
      expect(forwarded?['inventoryItems'], contains('hw_r4_1'));
      // Terminal rejected stock txn must be deleted locally & server inventory restored
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);
      final itemAfter = await AppDatabase.instance.getErpInventoryItem('hw_r4_1');
      expect(itemAfter?.qtyOnHand, 10.0);

      await db.close();
    });

    test('Test 5: pullTruncated refuses to advance lastSyncedAt watermark and returns ok=false', () async {
      final db = await freshDb();
      await AppDatabase.instance.saveCloudSession(
        const CloudSession(
          serverUrl: 'https://example.test',
          token: 'owner-token',
          userId: 'u_1',
          email: 'owner@test.local',
          displayName: 'Owner',
          role: 'OWNER',
          canViewPayroll: true,
          expiresAt: '2026-12-31T00:00:00Z',
        ),
      );
      const initialWatermark = '2026-12-08T09:00:00.000Z';
      await AppDatabase.instance.saveLastSyncedAt(initialWatermark);
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);

      final mock = _Round4MockTransport()
        ..handler = (uri, body, headers) async => CloudHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'serverTime': '2026-12-08T10:30:00.000Z',
                'hasMore': true,
                'nextCursor': 'cursor_forever',
                'appliedProjectIds': [],
                'rejectedProjectIds': [],
                'appliedStockTxnIds': [],
                'rejectedStockTxnIds': [],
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
      CloudSyncService.instance.transport = mock;

      final res = await CloudSyncService.instance.syncNow();
      expect(res.ok, isFalse);
      expect(await AppDatabase.instance.getLastSyncedAt(), initialWatermark);

      await db.close();
    });

    test('Test 6: Monotonic project updated_at, recordLocalStockMovement validation, and atomic doc+contact upsert', () async {
      final db = await freshDb();

      // Monotonic project updated_at on rapid writes
      final projId = await AppDatabase.instance.createProject(
        name: 'โปรเจกต์ R4',
        note: 'ลูกค้าทดสอบ',
      );
      final p1 = await AppDatabase.instance.getProject(projId);
      await AppDatabase.instance.updateProjectMeta(
        projId,
        name: 'โปรเจกต์ R4 แก้ไขทันที',
        note: 'ลูกค้าทดสอบ',
      );
      final p2 = await AppDatabase.instance.getProject(projId);
      expect(p1, isNotNull);
      expect(p2, isNotNull);
      expect(p2!.updatedAt.isAfter(p1!.updatedAt), isTrue);

      // recordLocalStockMovement validation
      await AppDatabase.instance.upsertErpInventoryItem(
        const ErpInventoryItemModel(
          id: 'hw_val_1',
          skuCode: 'VAL-01',
          name: 'ตัวล็อคทดสอบ',
          brand: 'ALUMET',
          unit: 'ชิ้น',
          unitCost: 50.0,
          qtyOnHand: 5.0,
          updatedAt: '2026-12-08T08:00:00.000Z',
        ),
      );
      await expectLater(
        AppDatabase.instance.recordLocalStockMovement(
          itemId: 'hw_val_1',
          txnType: 'IN',
          qtyDelta: double.nan,
        ),
        throwsArgumentError,
      );
      await expectLater(
        AppDatabase.instance.recordLocalStockMovement(
          itemId: 'hw_val_1',
          txnType: 'IN',
          qtyDelta: 0.0,
        ),
        throwsArgumentError,
      );
      await expectLater(
        AppDatabase.instance.recordLocalStockMovement(
          itemId: 'hw_val_1',
          txnType: 'IN',
          qtyDelta: 2.0,
          unitCost: -10.0,
        ),
        throwsArgumentError,
      );

      // Atomic upsertErpDocumentWithOptionalContact + getErpDocument
      const doc = ErpDocumentModel(
        id: 'doc_r4_atomic',
        docType: 'QT',
        docNumber: 'QT2026120099',
        status: 'PENDING',
        issueDate: '2026-12-08',
        customerName: 'บจก. อะตอมมิก',
        grandTotal: 10700.0,
        updatedAt: '2026-12-08T10:00:00.000Z',
      );
      const contact = ErpContactModel(
        id: 'cnt_r4_atomic',
        contactType: 'CUSTOMER',
        name: 'บจก. อะตอมมิก',
        updatedAt: '2026-12-08T10:00:00.000Z',
      );
      await AppDatabase.instance.upsertErpDocumentWithOptionalContact(doc, contact);
      final fetchedDoc = await AppDatabase.instance.getErpDocument('doc_r4_atomic');
      expect(fetchedDoc, isNotNull);
      expect(fetchedDoc!.docNumber, 'QT2026120099');
      final contacts = await AppDatabase.instance.listErpContacts();
      expect(contacts.any((c) => c.id == 'cnt_r4_atomic'), isTrue);

      await db.close();
    });
  });

  group('v0.3.6 Round 4 Audit Regressions — Math, 2-Pass Availability & PDF Resilience', () {
    test('Test 7: ErpInventoryItemModel.stockValue overflow & PricingEngine NaN resilience + 2-pass ORM thickness', () {
      const overflowItem = ErpInventoryItemModel(
        id: 'hw_ovf',
        skuCode: 'OVF-1',
        name: 'Overflow Test',
        qtyOnHand: 1e200,
        unitCost: 1e200,
        updatedAt: '2026-12-08T00:00:00Z',
      );
      expect(overflowItem.stockValue.isFinite, isTrue);
      expect(overflowItem.stockValue, 0.0);

      // PricingEngine NaN wastePercent & NaN glass dimensions must stay finite (no .round() throw)
      final summary = PricingEngine.evaluate(
        barGroups: const [],
        mode: PricingMode.actualLength,
        wastePercent: double.nan,
        selectedThickness: '1.2 มม.',
        selectedColor: 'อบดำ (8816)',
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        glasses: const [
          EvaluatedGlassItem(
            name: 'กระจกใส 6 มม.',
            siteCut: false,
            widthMm: double.nan,
            heightMm: double.infinity,
            totalPanels: 2,
            setIndex: 0,
          ),
        ],
        fallbackOpeningAreaSqM: 2.0,
        includeGlass: true,
        glassRatePerSqM: 350.0,
      );
      expect(summary.wastePercent, 0.0);
      expect(summary.totalCost.isFinite, isTrue);

      // 2-pass computeAvailability on ORM|801-02 resolves 'สีดำ' -> 'อบดำ (8816)' -> '1.5 มม.'
      const ormGroup = ProfileBarGroup(
        brand: 'ORM',
        code: '801-02',
        combinedNames: 'เฟรมบน',
        stockLengthMm: 6400,
        confirmedBars: [],
        exactCutSumMm: 2000,
      );
      final pass1 = PricingEngine.computeAvailability(
        barGroups: const [ormGroup],
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        preferredColor: 'สีดำ',
      );
      final resolvedColor = PricingEngine.pickBestAvailableColor(
        pass1.availableColors,
        preferredColor: 'สีดำ',
      );
      final pass2 = PricingEngine.computeAvailability(
        barGroups: const [ormGroup],
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: const {},
        preferredColor: resolvedColor,
      );
      final resolvedThick = PricingEngine.pickBestAvailableThickness(
        pass2.availableThicknesses,
        preferredThickness: '1.5 มม.',
      );
      expect(resolvedColor, contains('ดำ'));
      expect(pass2.availableThicknesses, contains('1.5 มม.'));
      expect(resolvedThick, '1.5 มม.');
    });

    test('Test 8: Giant line items never throw TooManyPagesException in Document, Quotation, WHT, and Stock PDFs', () async {
      final giantThai = List.generate(
        220,
        (i) => 'รายการที่ $i กระจกนิรภัยลามิเนตเทมเปอร์สีเขียวตัดแสงพร้อมติดตั้งหน้างานจริง',
      ).join(' ');
      final shop = ShopInfo(
        shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด ' * 6,
        address: '123/45 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี\u0000\r\n',
        phone: '081-234-5678',
      );

      // 1) ERP Document PDF (giant description + giant subText)
      final erpDoc = ErpDocumentModel(
        id: 'doc_pdf_stress',
        docType: 'QT',
        docNumber: 'QT2026120888',
        status: 'PENDING',
        issueDate: '2026-12-08',
        customerName: 'ลูกค้าทดสอบเอกสารยาวมาก',
        subtotal: 50000,
        priceBeforeVat: 50000,
        vatAmount: 3500,
        grandTotal: 53500,
        netPayable: 53500,
        bahtText: 'ห้าหมื่นสามพันห้าร้อยบาทถ้วน',
        items: [
          ErpDocLineModel(
            itemCode: '01',
            description: giantThai,
            subText: giantThai,
            quantity: 2,
            unit: 'ชุด',
            unitPrice: 25000,
            lineTotal: 50000,
          ),
        ],
        updatedAt: '2026-12-08T00:00:00Z',
      );
      final docBytes = await ErpDocumentPdfGenerator.build(
        doc: erpDoc,
        shop: shop,
        copyMode: 'ORIGINAL',
        testFontsDir: 'assets/fonts',
      );
      expect(docBytes.length, greaterThan(2000));
      expect(utf8.decode(docBytes.sublist(0, 4)), '%PDF');

      // 2) Quotation PDF (giant label/subtitle/sizeText)
      final qt = SavedQuotation(
        projectId: 1,
        qtNumber: 'QT-R4-999',
        docTitle: 'ใบเสนอราคา',
        mode: 'ITEMIZED',
        issueDate: '2026-12-08',
        validUntil: '2027-01-07',
        customerName: 'ลูกค้าทดสอบใบเสนอราคา',
        projectName: 'โครงการทดสอบหน้าตัดยาวมาก',
        lines: [
          QuotationLineEntry(
            label: giantThai,
            subtitle: giantThai,
            sizeText: List.generate(80, (i) => '2000x2100 มม.').join(' / '),
            qty: 1,
            unitPrice: 45000,
            confirmed: true,
          ),
        ],
        lumpSumPrice: 0,
        subtotal: 45000,
        vatAmount: 0,
        netTotal: 45000,
        revisionTag: 'Rev.1',
        createdAt: DateTime.utc(2026, 12, 8),
      );
      final qtBytes = await QuotationPdfGenerator.generate(
        quotation: qt,
        shopInfo: shop,
        testFontsDir: 'assets/fonts',
      );
      expect(qtBytes.length, greaterThan(2000));
      expect(utf8.decode(qtBytes.sublist(0, 4)), '%PDF');

      // 3) WHT 50 Tawi PDF (giant income description)
      final cert = ErpWhtCertModel(
        id: 'wht_r4_giant',
        certNumber: 'WT2026120999',
        formType: 'PND53',
        payeeName: 'หจก. ช่างติดตั้งทดสอบ',
        payeeTaxId: '0123456789012',
        payeeAddress: '99/1 ถ.รังสิต-นครนายก',
        paymentDate: '2026-12-08',
        incomeTypeCode: '40_8_SERVICE',
        incomeDescription: giantThai,
        amountPaid: 30000,
        whtRate: 3,
        whtAmount: 900,
        payerCondition: 'WITHHOLD',
        bahtText: 'เก้าร้อยบาทถ้วน',
        updatedAt: '2026-12-08T00:00:00Z',
      );
      final whtBytes = await ErpWht50TawiPdfGenerator.build(
        cert: cert,
        shop: shop,
        testFontsDir: 'assets/fonts',
      );
      expect(whtBytes.length, greaterThan(2000));

      // 4) Inventory Stock Sheet PDF (control chars + Infinity + long shop name)
      final stockBytes = await buildInventoryStockSheetPdf(
        items: const [
          ErpInventoryItemModel(
            id: 'hw_pdf_1',
            skuCode: 'SKU-\u0000-01',
            name: 'มือจับบานเลื่อน\r\nรุ่นพิเศษ',
            brand: 'ALUMET',
            subCategory: 'บานเลื่อน',
            colorNote: 'อบดำ',
            unit: 'ชิ้น',
            unitCost: double.infinity,
            qtyOnHand: double.nan,
            minStock: 5,
            location: 'A1',
            updatedAt: '2026-12-08T00:00:00Z',
          ),
        ],
        shop: shop,
        canSeeCost: true,
        testFontsDir: 'assets/fonts',
      );
      expect(stockBytes.length, greaterThan(1500));
      expect(utf8.decode(stockBytes.sublist(0, 4)), '%PDF');
    });
  });
}
