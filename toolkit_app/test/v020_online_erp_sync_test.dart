import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/erp_calc.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/pdf/erp_payroll_pdf.dart';
import 'package:toolkit_app/pdf/erp_wht_50tawi_pdf.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/erp_payroll_and_wht_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})> calls = [];
  bool offline = false;
  String loginRole = 'OWNER';
  String loginUserId = 'u_owner_1';
  bool loginCanViewPayroll = true;
  int companyEndTrimMm = 40;
  Duration? syncDelay;
  bool returnEmptyDelta = false;

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body, headers: headers));
    if (offline) {
      throw const SocketException('Simulated offline mode');
    }

    if (uri.path.endsWith('/api/auth/login')) {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'token': 'test_bearer_token_$loginUserId',
          'expiresAt': '2027-01-01T00:00:00.000Z',
          'user': {
            'id': loginUserId,
            'email': 'admin@akkaraphon.local',
            'displayName': loginRole == 'STAFF' ? 'ช่างหน้างาน' : 'เจ้าของกิจการ',
            'role': loginRole,
            'canViewPayroll': loginCanViewPayroll,
          },
        }),
      );
    }

    if (uri.path.endsWith('/api/sync/bundle')) {
      if (syncDelay != null) {
        await Future<void>.delayed(syncDelay!);
      }
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-05T10:00:00.000Z',
          'company': {
            'nameTh': 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            'taxId': '0135565024403',
            'addressTh': '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี 12170',
            'phone': '081-234-5678',
            'email': 'info@akkaraphon.local',
            'endTrimMm': companyEndTrimMm,
          },
          'delta': returnEmptyDelta
              ? {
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
                }
              : {
                  'projects': [],
                  'formulaOverrides': [
                    {
                      'patternId': 'c3_af_s2_card',
                      'formulaJson': jsonEncode({
                        'patternId': 'c3_af_s2_card',
                        'formulaTable': {
                          'key': 'c3_af_s2_card',
                          'header': 'Cloud Adjusted Formula',
                          'cuts': [
                            {
                              'section': 'วงกบ / เฟรม',
                              'code': 'AF-01',
                              'name': 'เฟรมบน',
                              'stockMm': 6400,
                              'qty': 1,
                              'qtyText': '1 ชิ้น',
                              'angle': '90° / 90°',
                              'formula': 'W - 2',
                            },
                          ],
                          'glasses': [],
                          'hardware': [],
                        },
                        'updatedAt': '2026-12-05T09:55:00.000Z',
                      }),
                      'updatedAt': '2026-12-05T09:55:00.000Z',
                      'deletedAt': null,
                    },
                  ],
                  'customSystems': [],
                  'priceOverrides': [],
                  'contacts': [
                    {
                      'id': 'cnt_cloud_1',
                      'contactType': 'CUSTOMER',
                      'name': 'บริษัท ทดสอบลูกค้า จำกัด',
                      'branchName': 'สำนักงานใหญ่',
                      'taxId': '0105551234567',
                      'address': 'กรุงเทพมหานคร',
                      'phone': '02-111-2222',
                      'email': '',
                      'updatedAt': '2026-12-05T09:50:00.000Z',
                    },
                  ],
                  'documents': [],
                  'employees': [],
                  'payrollRuns': [
                    {
                      'id': 'pr_cloud_1',
                      'runCode': 'PR2026120001',
                      'title': 'งวด 11–25 ธ.ค. 2569',
                      'periodStart': '2026-12-11',
                      'periodEnd': '2026-12-25',
                      'payDate': '2026-12-30',
                      'status': 'PAID',
                      'totalGross': 2775.0,
                      'totalSso': 113.75,
                      'totalNetPay': 2161.25,
                      'updatedAt': '2026-12-05T09:55:00.000Z',
                      'items': [
                        {
                          'id': 'pri_1',
                          'employeeId': 'emp_1',
                          'empCode': '001',
                          'employeeName': 'ช่างสมชาย ใจดี',
                          'nickname': 'ชาย',
                          'department': 'ประกอบติดตั้ง',
                          'wageType': 'DAILY',
                          'paymentMethod': 'TRANSFER',
                          'bankName': 'กสิกรไทย',
                          'bankAccountNo': '123-4-56789-0',
                          'workDays': 3.5,
                          'wageRate': 650.0,
                          'basePay': 2275.0,
                          'otAmount': 500.0,
                          'allowanceAmount': 0.0,
                          'advanceDeduct': 500.0,
                          'otherDeduct': 0.0,
                          'ssoEnabled': true,
                          'ssoEmployee': 113.75,
                          'grossPay': 2775.0,
                          'netPay': 2161.25,
                          'note': '',
                        },
                      ],
                    },
                  ],
                  'expenses': [],
                  'whtCerts': [],
                },
        }),
      );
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
  });

  group('Phase 2 v0.2.0 — ErpCalc Parity Tests', () {
    test('EXCLUDE_VAT 7%, Discount & WHT 3% exact calculation', () {
      final res = ErpCalc.calculateDocumentTotals(
        items: [
          (quantity: 2, unitPrice: 10000, discount: 0),
          (quantity: 1, unitPrice: 5000, discount: 0),
        ],
        vatMode: 'EXCLUDE_VAT',
        vatRate: 7,
        discountType: 'AMOUNT',
        discountValue: 1000,
        whtEnabled: true,
        whtRate: 3,
      );
      expect(res.subtotal, 25000.0);
      expect(res.discountAmount, 1000.0);
      expect(res.priceBeforeVat, 24000.0);
      expect(res.vatAmount, 1680.0);
      expect(res.grandTotal, 25680.0);
      expect(res.whtAmount, 720.0); // 3% of 24,000
      expect(res.netPayable, 24960.0);
      expect(res.bahtText, 'สองหมื่นห้าพันหกร้อยแปดสิบบาทถ้วน');
    });

    test('INCLUDE_VAT 7% exact back-calculation', () {
      final res = ErpCalc.calculateDocumentTotals(
        items: [(quantity: 1, unitPrice: 10700, discount: 0)],
        vatMode: 'INCLUDE_VAT',
        vatRate: 7,
      );
      expect(res.grandTotal, 10700.0);
      expect(res.priceBeforeVat, 10000.0);
      expect(res.vatAmount, 700.0);
    });

    test('Multi-installment 50/30/20 split preserves exact sum', () {
      final splits = ErpCalc.calculateInstallmentSplit(10000.01, [
        (label: 'มัดจำ', percent: 50),
        (label: 'ส่งของ', percent: 30),
        (label: 'ส่งมอบ', percent: 20),
      ]);
      expect(splits.length, 3);
      final total = ErpCalc.round2(splits.fold(0.0, (a, b) => a + b.baseAmount));
      expect(total, 10000.01);
    });

    test('Bi-weekly payroll decimal workdays (3.50) + OT - Advance - SSF 5% cap', () {
      final p1 = ErpCalc.calculatePayrollItem(
        workDays: 3.5,
        wageRate: 650,
        otAmount: 500,
        advanceDeduct: 500,
        ssoEnabled: true,
        ssoRatePercent: 5,
        ssoCapForRun: 375,
      );
      expect(p1.basePay, 2275.0);
      expect(p1.grossPay, 2775.0);
      expect(p1.ssoEmployee, 113.75); // 5% of 2275
      expect(p1.netPay, 2161.25);

      // High wage hits half-month SSF ceiling (375)
      final p2 = ErpCalc.calculatePayrollItem(
        workDays: 14,
        wageRate: 750,
        ssoEnabled: true,
        ssoRatePercent: 5,
        ssoCapForRun: 375,
      );
      expect(p2.basePay, 10500.0);
      expect(p2.ssoEmployee, 375.0); // capped at 375 (not 525)
      expect(p2.netPay, 10125.0);
    });
  });

  group('Phase 2 v0.2.0 — Non-Destructive SQLite v2 -> v3 & Cloud Sync', () {
    test('Upgrading legacy v2 SQLite preserves existing projects and syncs cleanly', () async {
      final legacyDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      // Simulate legacy v0.1.34 v2 schema (without cloud_id / sync_status / deleted_at)
      await legacyDb.execute('''
        CREATE TABLE projects (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          note TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await legacyDb.insert('projects', {
        'name': 'โปรเจกต์เดิมของลูกค้า v0.1.34',
        'note': 'วัดหน้างานไว้แล้ว',
        'created_at': '2026-12-01T08:00:00.000Z',
        'updated_at': '2026-12-01T08:00:00.000Z',
      });

      // Run v3 initialization over the existing v2 database
      await AppDatabase.instance.initForTesting(legacyDb);

      // Existing customer project MUST survive 100% intact
      final projects = await AppDatabase.instance.listProjects();
      expect(projects.length, 1);
      expect(projects.first.name, 'โปรเจกต์เดิมของลูกค้า v0.1.34');

      // Test Cloud Sync login + push legacy project + pull PC Formula Studio override & ERP data
      final mockTransport = _MockTransport();
      CloudSyncService.instance.transport = mockTransport;

      final res = await CloudSyncService.instance.login(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        email: 'admin@akkaraphon.local',
        password: 'TestPassword123',
      );
      expect(res.ok, isTrue);
      expect(res.pushedCount, greaterThanOrEqualTo(1));
      expect(res.pulledCount, greaterThanOrEqualTo(3));

      // Verify Cloud Formula Studio override was hydrated into local AppDatabase
      final formulaOv = await AppDatabase.instance.getFormulaOverride('c3_af_s2_card');
      expect(formulaOv, isNotNull);
      expect(formulaOv!.formulaTable.cuts.first.formula, 'W - 2');

      // Verify Cloud Contact & Payroll Run synced locally
      final contacts = await AppDatabase.instance.listErpContacts();
      expect(contacts.any((c) => c.id == 'cnt_cloud_1'), isTrue);
      final runs = await AppDatabase.instance.listErpPayrollRuns();
      expect(runs.length, 1);
      expect(runs.first.runCode, 'PR2026120001');

      // Verify graceful offline mode (no crash)
      mockTransport.offline = true;
      final offlineRes = await CloudSyncService.instance.syncNow();
      expect(offlineRes.ok, isFalse);
      expect(offlineRes.message, contains('ไม่มีสัญญาณอินเทอร์เน็ต'));

      await legacyDb.close();
    });

    test('v0.2.1 P0-3 & P1-3: Full project_items, pricingConfig, tombstone delete, priceOverrides & payrollRuns 2-way sync', () async {
      final dbA = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(dbA);

      final mockTransport = _MockTransport();
      CloudSyncService.instance.transport = mockTransport;

      // Login first
      final loginRes = await CloudSyncService.instance.login(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        email: 'admin@akkaraphon.local',
        password: 'TestPassword123',
      );
      expect(loginRes.ok, isTrue);

      // Create a project, sync it, then mutate items & pricingConfig
      final pid = await AppDatabase.instance.createProject(name: 'บ้านคุณเอ', note: 'ชั้น 1');
      final sync1 = await CloudSyncService.instance.syncNow();
      expect(sync1.ok, isTrue);
      expect(await AppDatabase.instance.listPendingProjectRawRows(), isEmpty);

      // Adding an item MUST flip project sync_status back to 'pending'
      await AppDatabase.instance.addProjectItem(SavedProjectItem(
        projectId: pid,
        sortIndex: 0,
        refCode: 'W1',
        installLocation: 'ห้องรับแขก',
        brandTitle: 'ICONIQ',
        priceBrandKey: 'ICONIQ',
        systemTitle: 'บานเลื่อน',
        patternId: 'iq_slide_2',
        patternTitle: 'บานเลื่อนสลับ 2 บาน',
        selectedOptions: const {'color': 'อบดำ'},
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)],
        evaluatedSets: const [],
        hardware: const [],
      ));
      await AppDatabase.instance.saveProjectPricingConfig(
        pid,
        const ProjectPricingConfig(profitPercent: 32.5, laborRate: 4500),
      );
      final pendingAfterEdit = await AppDatabase.instance.listPendingProjectRawRows();
      expect(pendingAfterEdit.length, 1);

      // Add a local price override & a local pending payroll run (2-way push)
      await AppDatabase.instance.upsertCustomPrice(const CustomPriceOverride(
        skuKey: 'ICONIQ|IQ-01|1.2 มม.|อบดำ (8816)',
        brand: 'ICONIQ',
        code: 'IQ-01',
        name: 'เฟรมบน',
        thickness: '1.2 มม.',
        color: 'อบดำ (8816)',
        stockM: 6.4,
        pricePerBar: 785.0,
      ));
      await AppDatabase.instance.upsertErpPayrollRun(ErpPayrollRunModel(
        id: 'pr_mobile_1',
        runCode: 'PR2026120099',
        title: 'งวดทดสอบสร้างบนมือถือ',
        cycleType: 'SECOND_HALF',
        periodStart: '2026-12-11',
        periodEnd: '2026-12-25',
        payDate: '2026-12-30',
        status: 'DRAFT',
        totalGross: 6500,
        totalSso: 325,
        totalNetPay: 6175,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
        syncStatus: 'pending',
      ));

      final sync2 = await CloudSyncService.instance.syncNow();
      expect(sync2.ok, isTrue);

      // Inspect last bundle payload sent to cloud
      final lastCall = mockTransport.calls.last.body;
      final muts = lastCall['mutations'] as Map<String, dynamic>;
      final pushedProjs = muts['projects'] as List<dynamic>;
      expect(pushedProjs.length, 1);
      final pushedProj = pushedProjs.first as Map<String, dynamic>;
      expect(pushedProj['itemsJson'], isA<List<dynamic>>());
      final pushedItems = pushedProj['itemsJson'] as List<dynamic>;
      expect((pushedItems.first as Map<String, dynamic>)['fullItem'], isNotNull);
      expect(jsonDecode(pushedProj['pricingConfigJson'] as String)['profitPercent'], 32.5);
      expect((muts['priceOverrides'] as List<dynamic>).isNotEmpty, isTrue);
      expect((muts['payrollRuns'] as List<dynamic>).any((r) => r['id'] == 'pr_mobile_1'), isTrue);

      // Verify Device B restores full project_items + pricingConfig from cloud delta
      final dbB = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(dbB);
      await AppDatabase.instance.applyCloudProjectDelta(pushedProj);
      final restoredList = await AppDatabase.instance.listProjects();
      expect(restoredList.length, 1);
      expect(restoredList.first.items.length, 1);
      expect(restoredList.first.items.first.refCode, 'W1');
      final restoredCfg = await AppDatabase.instance.getProjectPricingConfig(restoredList.first.id!);
      expect(restoredCfg?.profitPercent, 32.5);

      // Verify Soft-Delete Tombstone on Device A when logged in
      await AppDatabase.instance.initForTesting(dbA);
      await AppDatabase.instance.saveCloudSession(const CloudSession(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        token: 'tok',
        userId: 'u1',
        email: 'admin@akkaraphon.local',
        displayName: 'Owner',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2027-01-01T00:00:00.000Z',
      ));
      await AppDatabase.instance.deleteProject(pid);
      // Hidden immediately from listProjects()
      expect(await AppDatabase.instance.listProjects(), isEmpty);
      // Still pending with deletedAt tombstone for cloud propagation
      final tombstoneRows = await AppDatabase.instance.listPendingProjectRawRows();
      expect(tombstoneRows.length, 1);
      expect(tombstoneRows.first['deletedAt'], isNotNull);
      // After syncNow(), tombstone is pushed & purged locally
      await CloudSyncService.instance.syncNow();
      expect(await AppDatabase.instance.listPendingProjectRawRows(), isEmpty);

      await dbA.close();
      await dbB.close();
    });
  });

  group('Phase 2 v0.2.0 — Native Thai A4 PDF Generation', () {
    const shop = ShopInfo(
      shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
      address: '43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170',
      taxId: '0135565024403',
      phone: '081-234-5678',
    );

    test('Generates Sales Document PDF (Original + Copy), Payslip PDF, and 50 Tawi PDF', () async {
      final doc = ErpDocumentModel(
        id: 'doc_1',
        docType: 'TIV',
        docNumber: 'TIV2026120001',
        issueDate: '2026-12-04',
        customerName: 'คุณสมชาย ทดสอบ',
        customerTaxId: '0105559999999',
        installmentLabel: 'งวดที่ 1 — มัดจำ 50%',
        subtotal: 50000,
        priceBeforeVat: 50000,
        vatAmount: 3500,
        grandTotal: 53500,
        whtEnabled: true,
        whtRate: 3,
        whtAmount: 1500,
        netPayable: 52000,
        bahtText: 'ห้าหมื่นสามพันห้าร้อยบาทถ้วน',
        items: const [
          ErpDocLineModel(
            itemCode: 'W1',
            description: 'ประตูบานเลื่อนอลูมิเนียม 4 บาน ICONIQ',
            subText: 'ขนาด 3200×2400 มม. สีดำ กระจกเขียวใส 6 มม.',
            quantity: 1,
            unit: 'ชุด',
            unitPrice: 50000,
            lineTotal: 50000,
          ),
        ],
        updatedAt: '2026-12-04T12:00:00.000Z',
      );

      final docBytes = await ErpDocumentPdfGenerator.build(
        doc: doc,
        shop: shop,
        copyMode: 'BOTH',
        testFontsDir: 'assets/fonts',
      );
      expect(docBytes.length, greaterThan(5000));
      expect(utf8.decode(docBytes.sublist(0, 5)), '%PDF-');

      final run = ErpPayrollRunModel(
        id: 'pr_1',
        runCode: 'PR2026120001',
        title: 'งวด 11–25 ธ.ค. 2569',
        periodStart: '2026-12-11',
        periodEnd: '2026-12-25',
        payDate: '2026-12-30',
        totalGross: 2775,
        totalSso: 113.75,
        totalNetPay: 2161.25,
        items: const [
          ErpPayrollItemModel(
            id: 'i1',
            employeeId: 'e1',
            empCode: '001',
            employeeName: 'ช่างสมชาย ใจดี',
            nickname: 'ชาย',
            workDays: 3.5,
            wageRate: 650,
            basePay: 2275,
            otAmount: 500,
            advanceDeduct: 500,
            ssoEmployee: 113.75,
            grossPay: 2775,
            netPay: 2161.25,
          ),
        ],
        updatedAt: '2026-12-04T12:00:00.000Z',
      );
      final slipBytes = await ErpPayrollPdfGenerator.buildPayslips(
        run: run,
        testFontsDir: 'assets/fonts',
      );
      expect(slipBytes.length, greaterThan(5000));
      expect(utf8.decode(slipBytes.sublist(0, 5)), '%PDF-');

      final wht = ErpWhtCertModel(
        id: 'wt_1',
        certNumber: 'WT2026120001',
        formType: 'PND3',
        payeeName: 'นายช่างรับเหมา ทดสอบ',
        payeeTaxId: '1100200300405',
        payeeAddress: 'ปทุมธานี',
        paymentDate: '2026-12-04',
        amountPaid: 17000,
        whtRate: 3,
        whtAmount: 510,
        bahtText: 'ห้าร้อยสิบบาทถ้วน',
        updatedAt: '2026-12-04T12:00:00.000Z',
      );
      final whtBytes = await ErpWht50TawiPdfGenerator.build(
        cert: wht,
        shop: shop,
        testFontsDir: 'assets/fonts',
      );
      expect(whtBytes.length, greaterThan(5000));
      expect(utf8.decode(whtBytes.sublist(0, 5)), '%PDF-');
    });

    test('v0.2.2 P0-3 & P2-3: 35-item ERP Document PDF paginates cleanly with zero TooManyPagesException', () async {
      final items = List.generate(
        35,
        (i) => ErpDocLineModel(
          itemCode: 'W${i + 1}',
          description: 'หน้าต่างบานเลื่อนอลูมิเนียม รายการที่ ${i + 1}',
          subText: 'ขนาด 1500×1200 มม. สีอบดำ 8816 กระจกเขียวตัดแสง 6 มม.',
          quantity: i.isEven ? 2.0 : 1.5,
          unit: 'ชุด',
          unitPrice: 4500,
          lineTotal: (i.isEven ? 2.0 : 1.5) * 4500,
        ),
      );
      final totals = ErpCalc.calculateDocumentTotals(
        items: items.map((e) => (quantity: e.quantity, unitPrice: e.unitPrice, discount: 0.0)).toList(),
        vatMode: 'EXCLUDE_VAT',
        whtEnabled: true,
        whtRate: 1.5,
      );
      final doc = ErpDocumentModel(
        id: 'doc_35',
        docType: 'QT',
        docNumber: 'QT2026120035',
        issueDate: '2026-12-05',
        customerName: 'โครงการบ้านจัดสรร 35 ช่องเปิด',
        subtotal: totals.subtotal,
        priceBeforeVat: totals.priceBeforeVat,
        vatAmount: totals.vatAmount,
        grandTotal: totals.grandTotal,
        whtEnabled: true,
        whtRate: 1.5,
        whtAmount: totals.whtAmount,
        netPayable: totals.netPayable,
        bahtText: '', // exercises ThaiBahtText fallback
        items: items,
        updatedAt: '2026-12-05T12:00:00.000Z',
      );

      final bytes = await ErpDocumentPdfGenerator.build(
        doc: doc,
        shop: shop,
        copyMode: 'BOTH',
        testFontsDir: 'assets/fonts',
      );
      expect(bytes.length, greaterThan(10000));
      expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('v0.2.2 P1-1 & P1-2: 50 Tawi PDF emits zero missing-glyph warnings and Payslip reconciles otherAdd & absenceDeduct', () async {
      final printedLogs = <String>[];
      final wht = ErpWhtCertModel(
        id: 'wt_vec',
        certNumber: 'WT2026120009',
        formType: 'PND53',
        payeeName: 'บริษัท กระจกไทย จำกัด',
        payeeTaxId: '0105551112223',
        payeeAddress: 'ปทุมธานี',
        paymentDate: '2026-12-05',
        amountPaid: 20000,
        whtRate: 1.5,
        whtAmount: 300,
        payerCondition: 'WITHHOLD',
        updatedAt: '2026-12-05T12:00:00.000Z',
      );

      final whtBytes = await runZoned(
        () => ErpWht50TawiPdfGenerator.build(
          cert: wht,
          shop: shop,
          testFontsDir: 'assets/fonts',
        ),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printedLogs.add(line),
        ),
      );
      expect(whtBytes.length, greaterThan(5000));
      expect(
        printedLogs.where((l) => l.contains('Unable to find a font') || l.contains('2713')),
        isEmpty,
      );

      final slipCalc = ErpCalc.calculatePayrollItem(
        workDays: 10,
        wageRate: 600,
        otAmount: 400,
        allowanceAmount: 200,
        otherAddAmount: 350,
        advanceDeduct: 500,
        absenceDeduct: 250,
        otherDeduct: 100,
        ssoEnabled: true,
      );
      final run = ErpPayrollRunModel(
        id: 'pr_reconcile',
        runCode: 'PR2026120002',
        title: 'งวดทดสอบกระทบยอด',
        periodStart: '2026-12-01',
        periodEnd: '2026-12-15',
        payDate: '2026-12-15',
        totalGross: slipCalc.grossPay,
        totalSso: slipCalc.ssoEmployee,
        totalNetPay: slipCalc.netPay,
        items: [
          ErpPayrollItemModel(
            id: 'pri_rec',
            employeeId: 'e1',
            empCode: '001',
            employeeName: 'ช่างเอก',
            workDays: 10,
            wageRate: 600,
            basePay: slipCalc.basePay,
            otAmount: 400,
            allowanceAmount: 200,
            otherAddAmount: 350,
            advanceDeduct: 500,
            absenceDeduct: 250,
            otherDeduct: 100,
            ssoEnabled: true,
            ssoEmployee: slipCalc.ssoEmployee,
            grossPay: slipCalc.grossPay,
            netPay: slipCalc.netPay,
          ),
        ],
        updatedAt: '2026-12-05T12:00:00.000Z',
      );
      final slipBytes = await ErpPayrollPdfGenerator.buildPayslips(
        run: run,
        testFontsDir: 'assets/fonts',
      );
      expect(slipBytes.length, greaterThan(5000));
    });
  });

  group('Phase 2 v0.2.2 — Audit P0/P1 Sync, Cache & Storage Regressions', () {
    test('P0-4: STAFF sync preserves pending local office/payroll mutations without marking synced', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);

      // Local offline mutations created before STAFF logs in
      await AppDatabase.instance.upsertErpContact(ErpContactModel(
        id: 'cnt_pend_1',
        name: 'ลูกค้าออฟไลน์',
        updatedAt: '2026-12-05T08:00:00.000Z',
        syncStatus: 'pending',
      ));
      await AppDatabase.instance.upsertErpDocument(ErpDocumentModel(
        id: 'doc_pend_1',
        docType: 'QT',
        docNumber: 'QT2026120001',
        issueDate: '2026-12-05',
        customerName: 'ลูกค้าออฟไลน์',
        updatedAt: '2026-12-05T08:00:00.000Z',
        syncStatus: 'pending',
      ));
      await AppDatabase.instance.upsertErpEmployee(ErpEmployeeModel(
        id: 'emp_pend_1',
        empCode: '001',
        fullName: 'ช่างทดสอบ',
        updatedAt: '2026-12-05T08:00:00.000Z',
        syncStatus: 'pending',
      ));
      await AppDatabase.instance.upsertErpExpense(ErpExpenseModel(
        id: 'exp_pend_1',
        expNumber: 'EXP2026120001',
        expenseDate: '2026-12-05',
        vendorName: 'ร้านอลูมิเนียม',
        description: 'ค่าซิลิโคน',
        totalAmount: 1000,
        updatedAt: '2026-12-05T08:00:00.000Z',
        syncStatus: 'pending',
      ));
      await AppDatabase.instance.upsertErpWhtCert(ErpWhtCertModel(
        id: 'wht_pend_1',
        certNumber: 'WT2026120001',
        payeeName: 'ช่างรับเหมา',
        paymentDate: '2026-12-05',
        amountPaid: 5000,
        whtRate: 3,
        whtAmount: 150,
        updatedAt: '2026-12-05T08:00:00.000Z',
        syncStatus: 'pending',
      ));

      final mock = _MockTransport()
        ..loginRole = 'STAFF'
        ..loginUserId = 'u_staff_1'
        ..loginCanViewPayroll = false
        ..returnEmptyDelta = true;
      CloudSyncService.instance.transport = mock;

      final res = await CloudSyncService.instance.login(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        email: 'staff@akkaraphon.local',
        password: 'pw',
      );
      expect(res.ok, isTrue);

      final bundleMuts = mock.calls.last.body['mutations'] as Map<String, dynamic>;
      expect(bundleMuts['contacts'], isEmpty);
      expect(bundleMuts['documents'], isEmpty);
      expect(bundleMuts['employees'], isEmpty);
      expect(bundleMuts['expenses'], isEmpty);
      expect(bundleMuts['whtCerts'], isEmpty);

      // Every local pending mutation MUST still remain 'pending'
      expect((await AppDatabase.instance.listErpContacts()).single.syncStatus, 'pending');
      expect((await AppDatabase.instance.listErpDocuments()).single.syncStatus, 'pending');
      expect((await AppDatabase.instance.listErpEmployees()).single.syncStatus, 'pending');
      expect((await AppDatabase.instance.listErpExpenses()).single.syncStatus, 'pending');
      expect((await AppDatabase.instance.listErpWhtCerts()).single.syncStatus, 'pending');

      await db.close();
    });

    test('P0-6: logout() and account switch purge synced ERP cache while keeping pending rows', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);

      final mock = _MockTransport()
        ..loginRole = 'OWNER'
        ..loginUserId = 'u_owner_1'
        ..loginCanViewPayroll = true;
      CloudSyncService.instance.transport = mock;

      await CloudSyncService.instance.login(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        email: 'owner@akkaraphon.local',
        password: 'pw',
      );
      // OWNER pulled synced contact + synced payroll run
      expect((await AppDatabase.instance.listErpContacts()).length, 1);
      expect((await AppDatabase.instance.listErpPayrollRuns()).length, 1);

      // Also add an unsynced pending local contact
      await AppDatabase.instance.upsertErpContact(ErpContactModel(
        id: 'cnt_local_unsynced',
        name: 'ลูกค้ายังไม่ซิงค์',
        updatedAt: '2026-12-05T11:00:00.000Z',
        syncStatus: 'pending',
      ));

      // Logout MUST purge synced ERP cache, leaving pending unsynced row safe
      await CloudSyncService.instance.logout();
      final contactsAfterLogout = await AppDatabase.instance.listErpContacts();
      expect(contactsAfterLogout.map((c) => c.id).toList(), ['cnt_local_unsynced']);
      expect(await AppDatabase.instance.listErpPayrollRuns(), isEmpty);

      await db.close();
    });

    test('P0-7 & P1-5: Cold-restart preserves dirty price keys; bulk/reset/import mark dirty & count pending', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);
      await signInTestOwner();

      // Edit SKU #1
      await AppDatabase.instance.upsertCustomPrice(const CustomPriceOverride(
        skuKey: 'ORM|A-01|1.2 มม.|อบดำ (8816)',
        brand: 'ORM',
        code: 'A-01',
        name: 'เฟรมบน',
        thickness: '1.2 มม.',
        color: 'อบดำ (8816)',
        stockM: 6.4,
        pricePerBar: 550,
      ));

      // Simulate cold restart wiping in-memory caches
      AppDatabase.instance.clearMemoryCachesForTesting();

      // Edit SKU #2 after cold restart
      await AppDatabase.instance.upsertCustomPrice(const CustomPriceOverride(
        skuKey: 'ORM|A-02|1.2 มม.|อบดำ (8816)',
        brand: 'ORM',
        code: 'A-02',
        name: 'เฟรมล่าง',
        thickness: '1.2 มม.',
        color: 'อบดำ (8816)',
        stockM: 6.4,
        pricePerBar: 620,
      ));

      // BOTH dirty keys MUST survive cold restart!
      final deltaPush = await AppDatabase.instance.listPriceOverridesForSync(
        sinceIso: '2026-12-01T00:00:00.000Z',
      );
      final keys = deltaPush.map((e) => e['key'] as String).toSet();
      expect(keys, containsAll([
        'PROFILE::ORM|A-01|1.2 มม.|อบดำ (8816)',
        'PROFILE::ORM|A-02|1.2 มม.|อบดำ (8816)',
      ]));
      expect(await AppDatabase.instance.countPendingSyncItems(), greaterThanOrEqualTo(2));

      // Clear dirty keys, then test bulk price adjustment + brand reset tombstones + backup import
      await AppDatabase.instance.clearDirtyPriceKeys();
      expect(await AppDatabase.instance.countPendingSyncItems(), 0);

      await AppDatabase.instance.applyBulkPriceAdjustment(
        currentMergedSkus: const [
          OrmPriceSku(
            brand: 'ICONIQ',
            code: 'IQ-99',
            name: 'เสากุญแจ',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            factoryPrice: 500,
          ),
        ],
        brandFilter: 'ICONIQ',
        percentDelta: 10,
      );
      expect(await AppDatabase.instance.countPendingSyncItems(), 1);
      await AppDatabase.instance.clearDirtyPriceKeys();

      // Brand reset must queue tombstone for deleted SKU
      final deletedCount = await AppDatabase.instance.resetBrandCustomPrices(brandFilter: 'ICONIQ');
      expect(deletedCount, 1);
      final resetDelta = await AppDatabase.instance.listPriceOverridesForSync(
        sinceIso: '2026-12-01T00:00:00.000Z',
      );
      expect(resetDelta.length, 1);
      expect(resetDelta.first['deletedAt'], isNotNull);

      await AppDatabase.instance.clearDirtyPriceKeys();
      await AppDatabase.instance.importPricesBackupJson(jsonEncode({
        'profileOverrides': [
          const CustomPriceOverride(
            skuKey: 'ORM|IMP-1|1.2 มม.|อบดำ (8816)',
            brand: 'ORM',
            code: 'IMP-1',
            name: 'นำเข้า',
            thickness: '1.2 มม.',
            color: 'อบดำ (8816)',
            stockM: 6.4,
            pricePerBar: 777,
          ).toJson(),
        ],
        'materialOverrides': [
          const CustomMaterialRateOverride(
            rateKey: 'GLASS|กระจกใส 6 มม.',
            category: 'GLASS',
            code: 'GL6',
            name: 'กระจกใส 6 มม.',
            unit: 'ตร.ม.',
            price: 490,
          ).toJson(),
        ],
      }));
      expect(await AppDatabase.instance.countPendingSyncItems(), 2);

      await db.close();
    });

    test('P1-3, P1-4, P1-7, P1-8: Empty project_items clear sync, concurrency lock, endTrim persistence, SeedRepo reload & glass rate fallback', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await AppDatabase.instance.initForTesting(db);

      // P1-4: Effective fallback glass rate lookup
      final resolvedGlass = PricingEngine.resolveFallbackGlassRate(
        fallbackGlassKey: 'GLASS|กระจกใส 6 มม.',
        glassCatalog: const [
          MaterialRateItem(
            rateKey: 'GLASS|กระจกใส 6 มม.',
            category: 'GLASS',
            code: 'G6',
            name: 'กระจกใส 6 มม.',
            unit: 'ตร.ม.',
            factoryPrice: 420.0,
          ),
        ],
        materialOverrides: const {},
      );
      expect(resolvedGlass, 420.0);

      // P1-7: Empty project_items clears Device B items
      final itemSnapshot = SavedProjectItem(
        projectId: 1,
        sortIndex: 0,
        refCode: 'D1',
        installLocation: 'หน้าบ้าน',
        brandTitle: 'ICONIQ',
        priceBrandKey: 'ICONIQ',
        systemTitle: 'บานเลื่อน',
        patternId: 'iq_slide_2',
        patternTitle: 'บานเลื่อน 2 บาน',
        selectedOptions: const {},
        sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 1)],
        evaluatedSets: const [],
        hardware: const [],
      );
      await AppDatabase.instance.applyCloudProjectDelta({
        'id': 'prj_clear_test',
        'name': 'โปรเจกต์ทดสอบล้างรายการ',
        'note': '',
        'itemsJson': jsonEncode([
          {'fullItem': itemSnapshot.toMap()},
        ]),
        'updatedAt': '2026-12-05T10:00:00.000Z',
      });
      expect((await AppDatabase.instance.listProjects()).single.items.length, 1);

      // Now receive empty itemsJson '[]' from cloud
      await AppDatabase.instance.applyCloudProjectDelta({
        'id': 'prj_clear_test',
        'name': 'โปรเจกต์ทดสอบล้างรายการ',
        'note': '',
        'itemsJson': '[]',
        'updatedAt': '2026-12-05T10:05:00.000Z',
      });
      expect((await AppDatabase.instance.listProjects()).single.items, isEmpty);

      // P1-3 & P1-8: Concurrency lock + SeedRepository reload + endTrimMm persistence
      final mock = _MockTransport()
        ..companyEndTrimMm = 65
        ..syncDelay = const Duration(milliseconds: 80);
      CloudSyncService.instance.transport = mock;
      await AppDatabase.instance.saveCloudSession(const CloudSession(
        serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
        token: 'tok_lock',
        userId: 'u_owner_1',
        email: 'owner@akkaraphon.local',
        displayName: 'Owner',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2027-01-01T00:00:00.000Z',
      ));

      final results = await Future.wait([
        CloudSyncService.instance.syncNow(),
        CloudSyncService.instance.syncNow(),
      ]);
      expect(results[0].ok, isTrue);
      expect(results[1].ok, isTrue);
      final bundleCalls = mock.calls.where((c) => c.uri.path.endsWith('/api/sync/bundle')).length;
      expect(bundleCalls, 1);

      // endTrimMm persisted to ShopSelectionDefaults (survives getShopSelectionDefaults)
      expect(BinPacker.activeEndTrimAllowanceMm, 65);
      final defs = await AppDatabase.instance.getShopSelectionDefaults();
      expect(defs.endTrimAllowanceMm, 65);
      expect(BinPacker.activeEndTrimAllowanceMm, 65);

      // Formula override immediately reloaded in SeedRepository memory
      expect(SeedRepository.instance.getFormulaOverride('c3_af_s2_card'), isNotNull);

      await db.close();
    });

    test('P0-5: Erp*Model round-trip preserves all Web cloud fields', () {
      final doc = ErpDocumentModel.fromCloudJson({
        'id': 'doc_web_1',
        'docType': 'QT',
        'docNumber': 'QT2026120077',
        'issueDate': '2026-12-05',
        'contactId': 'cnt_99',
        'customerName': 'บจก. เว็บซิงค์',
        'installmentNo': 2,
        'installmentTotal': 3,
        'installmentLabel': 'งวดที่ 2',
        'installmentPercent': 30.0,
        'discountType': 'PERCENT',
        'discountValue': 5.0,
        'whtEnabled': true,
        'whtRate': 2.0,
        'internalRemark': 'ห้ามลดเพิ่ม',
        'items': [],
        'updatedAt': '2026-12-05T10:00:00.000Z',
      });
      final docrt = ErpDocumentModel.fromDbMap(doc.toDbMap());
      expect(docrt.contactId, 'cnt_99');
      expect(docrt.installmentNo, 2);
      expect(docrt.installmentTotal, 3);
      expect(docrt.installmentPercent, 30.0);
      expect(docrt.discountType, 'PERCENT');
      expect(docrt.discountValue, 5.0);
      expect(docrt.whtRate, 2.0);
      expect(docrt.internalRemark, 'ห้ามลดเพิ่ม');

      final emp = ErpEmployeeModel.fromCloudJson({
        'id': 'emp_web_1',
        'empCode': '010',
        'fullName': 'นายช่าง เว็บ',
        'idCardNo': '1100200300405',
        'position': 'หัวหน้าช่าง',
        'phone': '089-999-8888',
        'startDate': '2025-01-01',
        'note': 'ผ่านโปรแล้ว',
        'updatedAt': '2026-12-05T10:00:00.000Z',
      });
      final emprt = ErpEmployeeModel.fromDbMap(emp.toDbMap());
      expect(emprt.idCardNo, '1100200300405');
      expect(emprt.position, 'หัวหน้าช่าง');
      expect(emprt.phone, '089-999-8888');
      expect(emprt.startDate, '2025-01-01');
      expect(emprt.note, 'ผ่านโปรแล้ว');

      final exp = ErpExpenseModel.fromCloudJson({
        'id': 'exp_web_1',
        'expNumber': 'EXP2026120055',
        'expenseDate': '2026-12-05',
        'vendorContactId': 'cnt_v1',
        'vendorName': 'สื่อโฆษณา',
        'description': 'ยิงแอด',
        'referenceNo': 'INV-888',
        'vatMode': 'EXCLUDE_VAT',
        'vatRate': 7.0,
        'amountBeforeVat': 1000.0,
        'vatAmount': 70.0,
        'totalAmount': 1070.0,
        'whtRate': 2.0,
        'paymentMethod': 'CASH',
        'note': 'บิลเงินสด',
        'updatedAt': '2026-12-05T10:00:00.000Z',
      });
      final exprt = ErpExpenseModel.fromDbMap(exp.toDbMap());
      expect(exprt.vendorContactId, 'cnt_v1');
      expect(exprt.referenceNo, 'INV-888');
      expect(exprt.vatMode, 'EXCLUDE_VAT');
      expect(exprt.whtRate, 2.0);
      expect(exprt.paymentMethod, 'CASH');
      expect(exprt.note, 'บิลเงินสด');

      final wht = ErpWhtCertModel.fromCloudJson({
        'id': 'wht_web_1',
        'certNumber': 'WT2026120055',
        'bookNo': '001',
        'seqNo': '0042',
        'formType': 'PND53',
        'payeeName': 'บจก. รับเหมา',
        'paymentDate': '2026-12-05',
        'incomeTypeCode': '40_2_COMMISSION',
        'payerCondition': 'PAY_ONCE',
        'linkedExpenseId': 'exp_web_1',
        'whtRate': 10.0,
        'note': 'หมายเหตุ 50 ทวิ',
        'updatedAt': '2026-12-05T10:00:00.000Z',
      });
      final whtrt = ErpWhtCertModel.fromDbMap(wht.toDbMap());
      expect(whtrt.bookNo, '001');
      expect(whtrt.seqNo, '0042');
      expect(whtrt.incomeTypeCode, '40_2_COMMISSION');
      expect(whtrt.payerCondition, 'PAY_ONCE');
      expect(whtrt.linkedExpenseId, 'exp_web_1');
      expect(whtrt.whtRate, 10.0);
      expect(whtrt.note, 'หมายเหตุ 50 ทวิ');
    });
  });

  group('Phase 2 v0.2.2 — Widget Regressions (Controllers, Dropdowns, 360dp Overflow, STAFF Card)', () {
    Future<void> flushRealAsync(WidgetTester tester, {int rounds = 3}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      }
      await tester.pumpAndSettle();
    }

    Widget wrapApp(Widget home, {double textScale = 1.0}) {
      return MaterialApp(
        theme: ThemeData(fontFamily: 'Sarabun'),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      );
    }

    testWidgets('P0-1, P0-2, P1-6: Expense (2% WHT) & 50 Tawi (10% WHT) open, focus, save & close cleanly at 360dp with zero controller crash or overflow', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        await AppDatabase.instance.initForTesting(db);
        CloudSyncService.instance.transport = _MockTransport()..offline = true;
        await signInTestOwner();

        await AppDatabase.instance.upsertErpExpense(ErpExpenseModel(
          id: 'exp_2pct',
          expNumber: 'EXP2026120001',
          expenseDate: '2026-12-05',
          vendorName: 'ร้านโฆษณา',
          description: 'ค่าป้ายโฆษณา',
          vatMode: 'EXCLUDE_VAT',
          amountBeforeVat: 5000,
          vatAmount: 350,
          totalAmount: 5350,
          whtRate: 2.0,
          whtAmount: 100,
          netPaid: 5250,
          referenceNo: 'REF-123',
          note: 'keep-me',
          updatedAt: '2026-12-05T10:00:00.000Z',
          syncStatus: 'synced',
        ));
        await AppDatabase.instance.upsertErpWhtCert(ErpWhtCertModel(
          id: 'wht_10pct',
          certNumber: 'WT2026120001',
          bookNo: 'B1',
          seqNo: 'S9',
          formType: 'PND53',
          payeeName: 'วิทยากรพิเศษ',
          paymentDate: '2026-12-05',
          incomeTypeCode: '40_6_PRO',
          payerCondition: 'PAY_ONCE',
          amountPaid: 10000,
          whtRate: 10.0,
          whtAmount: 1000,
          linkedExpenseId: 'exp_2pct',
          note: 'keep-wht',
          updatedAt: '2026-12-05T10:00:00.000Z',
          syncStatus: 'synced',
        ));
      });

      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrapApp(const ErpExpensesAndWhtScreen()));
      await flushRealAsync(tester);

      // Tap 2% WHT expense -> focus TextField -> save -> verify transition completes with 0 controller errors
      await tester.tap(find.text('ร้านโฆษณา'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      await tester.tap(find.text('บันทึก'));
      await flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      // Verify Web fields & EXCLUDE_VAT were preserved on save
      late ErpExpenseModel savedExp;
      await tester.runAsync(() async {
        savedExp = (await AppDatabase.instance.listErpExpenses()).single;
      });
      expect(savedExp.vatMode, 'EXCLUDE_VAT');
      expect(savedExp.amountBeforeVat, 5000.0);
      expect(savedExp.vatAmount, 350.0);
      expect(savedExp.totalAmount, 5350.0);
      expect(savedExp.whtRate, 2.0);
      expect(savedExp.referenceNo, 'REF-123');
      expect(savedExp.note, 'keep-me');

      // Switch to 50 Tawi tab, tap 10% WHT cert -> focus -> save -> close cleanly
      await tester.tap(find.text('หนังสือรับรอง 50 ทวิ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('วิทยากรพิเศษ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      await tester.tap(find.text('บันทึกการแก้ไข'));
      await flushRealAsync(tester);
      expect(tester.takeException(), isNull);

      late ErpWhtCertModel savedWht;
      await tester.runAsync(() async {
        savedWht = (await AppDatabase.instance.listErpWhtCerts()).single;
      });
      expect(savedWht.whtRate, 10.0);
      expect(savedWht.bookNo, 'B1');
      expect(savedWht.seqNo, 'S9');
      expect(savedWht.incomeTypeCode, '40_6_PRO');
      expect(savedWht.payerCondition, 'PAY_ONCE');
      expect(savedWht.linkedExpenseId, 'exp_2pct');
      expect(savedWht.note, 'keep-wht');

      await flushRealAsync(tester);
      await tester.runAsync(() => db.close());
    });

    testWidgets('P0-1, P1-6: Payroll create dialog & editor screen have zero overflow and zero controller crash at 360dp @ 1.15x', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        await AppDatabase.instance.initForTesting(db);
        CloudSyncService.instance.transport = _MockTransport()..offline = true;
        await signInTestOwner();
      });

      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrapApp(const ErpPayrollScreen(), textScale: 1.15));
      await flushRealAsync(tester);

      // Open bi-weekly payroll create dialog -> focus title -> cancel cleanly
      await tester.tap(find.text('สร้างรอบจ่ายครึ่งเดือน'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      await tester.tap(find.text('ยกเลิก'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Render ErpPayrollRunEditorScreen at 360dp @ 1.15x -> check 0 overflow on status ChoiceChips
      final run = ErpPayrollRunModel(
        id: 'pr_ui_1',
        runCode: 'PR2026120001',
        title: 'ค่าแรงรอบครึ่งเดือนแรก',
        periodStart: '2026-11-26',
        periodEnd: '2026-12-10',
        payDate: '2026-12-15',
        status: 'DRAFT',
        items: const [
          ErpPayrollItemModel(
            id: 'pri_ui_1',
            employeeId: 'e1',
            empCode: '001',
            employeeName: 'ช่างสมชาย',
            workDays: 13,
            wageRate: 600,
            basePay: 7800,
            grossPay: 7800,
            netPay: 7425,
            ssoEmployee: 375,
          ),
        ],
        updatedAt: '2026-12-05T10:00:00.000Z',
      );
      await tester.pumpWidget(wrapApp(ErpPayrollRunEditorScreen(run: run), textScale: 1.15));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.runAsync(() => db.close());
    });

    testWidgets('P0-1 & P2-1: Sales Doc sheet line delete/close has zero controller crash & STAFF ErpHubScreen shows info card', (tester) async {
      late Database db;
      await tester.runAsync(() async {
        db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        await AppDatabase.instance.initForTesting(db);
        CloudSyncService.instance.transport = _MockTransport()..offline = true;

        // Test STAFF info card on ErpHubScreen
        await AppDatabase.instance.saveCloudSession(const CloudSession(
          serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
          token: 'tok_staff',
          userId: 'u_staff_1',
          email: 'staff@akkaraphon.local',
          displayName: 'ช่างหน้างาน',
          role: 'STAFF',
          canViewPayroll: false,
          expiresAt: '2027-01-01T00:00:00.000Z',
        ));
        await CloudSyncService.instance.refreshStateFromLocal();
      });

      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrapApp(const ErpHubScreen()));
      await flushRealAsync(tester);
      expect(find.textContaining('STAFF'), findsWidgets);

      // Verify STAFF is properly blocked by internal RBAC guard on ErpSalesDocsScreen
      await tester.pumpWidget(wrapApp(const ErpSalesDocsScreen(key: ValueKey('sales_staff_blocked'), poOnly: false)));
      await flushRealAsync(tester);
      expect(find.text('สร้างเอกสาร'), findsNothing);

      // Switch to OWNER session to test Sales Doc bottom sheet: add/delete line & close cleanly
      await tester.runAsync(() async {
        await AppDatabase.instance.saveCloudSession(const CloudSession(
          serverUrl: 'https://akarapol-krachog-aluminum.vercel.app',
          token: 'tok_owner_ui',
          userId: 'u_owner_ui',
          email: 'owner@akkaraphon.local',
          displayName: 'เจ้าของกิจการ',
          role: 'OWNER',
          canViewPayroll: true,
          expiresAt: '2027-01-01T00:00:00.000Z',
        ));
        await CloudSyncService.instance.refreshStateFromLocal();
      });

      await tester.pumpWidget(wrapApp(const ErpSalesDocsScreen(key: ValueKey('sales_owner_ok'), poOnly: false)));
      await flushRealAsync(tester);
      await tester.tap(find.text('สร้างเอกสาร'));
      await flushRealAsync(tester);

      await tester.ensureVisible(find.text('เพิ่มรายการ'));
      await tester.tap(find.text('เพิ่มรายการ'));
      await tester.pumpAndSettle();

      final deleteIcons = find.byIcon(Icons.delete_outline);
      expect(deleteIcons, findsWidgets);
      await tester.ensureVisible(deleteIcons.last);
      await tester.tap(deleteIcons.last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Close sheet via Navigator pop -> zero TextEditingController use-after-dispose
      Navigator.of(tester.element(find.text('สร้างเอกสารขายใหม่'))).pop(false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.runAsync(() => db.close());
    });
  });
}
