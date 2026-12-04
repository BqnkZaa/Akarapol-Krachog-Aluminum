import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/engine/erp_calc.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/pdf/erp_payroll_pdf.dart';
import 'package:toolkit_app/pdf/erp_wht_50tawi_pdf.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body, Map<String, String>? headers})> calls = [];
  bool offline = false;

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
          'token': 'test_bearer_token_abc123',
          'expiresAt': '2027-01-01T00:00:00.000Z',
          'user': {
            'id': 'u_owner_1',
            'email': 'admin@akkaraphon.local',
            'displayName': 'เจ้าของกิจการ',
            'role': 'OWNER',
            'canViewPayroll': true,
          },
        }),
      );
    }

    if (uri.path.endsWith('/api/sync/bundle')) {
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
            'endTrimMm': 40,
          },
          'delta': {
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
  sqfliteFfiInit();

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
      final pushedItems = jsonDecode(pushedProj['itemsJson'] as String) as List<dynamic>;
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
  });
}
