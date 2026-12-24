import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_handover_screen.dart';
import 'package:toolkit_app/screens/erp_hub_and_sales_screens.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

class _V0337MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body})> postCalls = [];

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    postCalls.add((uri: uri, body: body));
    if (uri.path == '/api/auth/login') {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'token': 'tok_owner_v0337',
          'expiresAt': '2099-12-31T00:00:00.000Z',
          'user': {
            'id': 'u_owner_v0337',
            'email': body['email'] ?? 'admin@akkaraphon.local',
            'displayName': 'เจ้าของร้าน อัครพล',
            'role': 'OWNER',
            'canViewPayroll': true,
          },
        }),
      );
    }
    if (uri.path == '/api/auth/logout') {
      return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
    }
    if (uri.path == '/api/sync/bundle') {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-25T01:00:00.000Z',
          'delta': {
            'projects': [],
            'contacts': [],
            'documents': [],
          },
        }),
      );
    }
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

Future<void> _pumpAsyncUi(WidgetTester tester, {int rounds = 8}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 45)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

SavedProjectItem _sampleOpening(int projectId, {String ref = 'D1'}) {
  return SavedProjectItem(
    projectId: projectId,
    sortIndex: 0,
    refCode: ref,
    installLocation: 'ห้องรับแขกชั้น 1',
    brandTitle: 'ALUFRAME Euro',
    priceBrandKey: 'ALUFRAME',
    systemTitle: 'บานเลื่อน Euro',
    patternId: 'c3_af_sl2_card',
    patternTitle: 'ประตูบานเลื่อน 2 บาน',
    selectedOptions: const {
      'thickness': '1.5 มม.',
      'color': 'สีดำด้าน',
      'glass': 'กระจกใสเขียว 6 มม.',
    },
    sizeRows: const [
      SizeRowInput(
        widthMm: 2400,
        heightMm: 2100,
        qty: 2,
        topTransomHeightMm: 450,
        topTransomCols: 2,
      ),
      SizeRowInput(widthMm: 1800, heightMm: 1200, qty: 3),
    ],
    evaluatedSets: const [],
    hardware: const [],
  );
}

SavedQuotation _sampleQuotation(int projectId, {required String qtNumber}) {
  return SavedQuotation(
    projectId: projectId,
    qtNumber: qtNumber,
    docTitle: 'ใบเสนอราคา (Quotation)',
    mode: 'ITEMIZED',
    issueDate: '25/12/2569',
    validUntil: '24/01/2570',
    customerName: 'คุณสมชาย ใจดี',
    customerEntityType: 'INDIVIDUAL',
    customerContact: '081-234-5678',
    customerAddress: '99/1 ปทุมธานี',
    projectName: 'บ้านคุณสมชาย — เทียบแบรนด์',
    lines: const [
      QuotationLineEntry(
        label: 'ประตูบานเลื่อน 2 บาน ALUFRAME Euro',
        subtitle: 'สีดำด้าน · กระจกใสเขียว 6 มม.',
        sizeText: '2400 × 2100 มม.',
        qty: 2,
        unitPrice: 28500,
        confirmed: true,
      ),
    ],
    lumpSumPrice: 57000,
    discount: 2000,
    vatEnabled: true,
    subtotal: 55000,
    vatAmount: 3850,
    netTotal: 58850,
    paymentTerms: ShopSelectionDefaults.defaultQuotationPaymentTerms,
    leadTime: ShopSelectionDefaults.defaultQuotationLeadTime,
    warranty: ShopSelectionDefaults.defaultQuotationWarranty,
    remarks: ShopSelectionDefaults.defaultQuotationRemarks,
    revisionTag: 'Rev.1',
    createdAt: DateTime(2026, 12, 25, 10, 0),
  );
}

ErpDocumentModel _sampleErpDoc({
  required String id,
  required String docType,
  required String docNumber,
}) {
  final nonFin = isNonFinancialErpDocType(docType);
  return ErpDocumentModel(
    id: id,
    docType: docType,
    docNumber: docNumber,
    status: 'PENDING',
    issueDate: '2026-12-25',
    customerName: 'บจก. อัครพล ลูกค้าทดสอบ',
    customerBranch: 'สำนักงานใหญ่',
    customerPhone: '089-999-8888',
    projectName: 'โครงการทดสอบ v0.3.37',
    vatMode: nonFin ? 'NO_VAT' : 'EXCLUDE_VAT',
    vatRate: nonFin ? 0 : 7,
    subtotal: nonFin ? 0 : 100000,
    priceBeforeVat: nonFin ? 0 : 100000,
    vatAmount: nonFin ? 0 : 7000,
    grandTotal: nonFin ? 0 : 107000,
    netPayable: nonFin ? 0 : 107000,
    items: [
      ErpDocLineModel(
        itemCode: '01',
        description: 'ประตูบานเลื่อน Euro 2400x2100 มม.',
        quantity: 2,
        unit: 'ชุด',
        unitPrice: nonFin ? 0 : 50000,
        lineTotal: nonFin ? 0 : 100000,
      ),
    ],
    updatedAt: '2026-12-25T00:00:00.000Z',
    syncStatus: 'synced',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.37 Duplicate Projects/Docs & Delete Quotations/Documents', () {
    Future<({Database db, _V0337MockTransport transport})> openFreshEnv() async {
      final transport = _V0337MockTransport();
      CloudSyncService.instance.transport = transport;
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await AppDatabase.instance.initForTesting(db);
      await AppDatabase.instance.setCloudSessionExpired(false);
      await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
      return (db: db, transport: transport);
    }

    test(
      '1. duplicateProject clones all openings/sizeRows, customer info, pricing config & quotation draft without mutating source',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        final srcId = await AppDatabase.instance.createProject(
          name: 'บ้านคุณสมชาย (ALUFRAME)',
          note: 'หน้างานคลองหลวง',
          customerName: 'คุณสมชาย ใจดี',
          customerPhone: '081-234-5678',
          customerAddress: '99/1 ปทุมธานี',
        );
        await AppDatabase.instance.addProjectItem(_sampleOpening(srcId, ref: 'D1'));
        await AppDatabase.instance.addProjectItem(_sampleOpening(srcId, ref: 'W1'));
        await AppDatabase.instance.saveProjectPricingConfig(
          srcId,
          const ProjectPricingConfig(
            wastePercent: 18.0,
            profitPercent: 32.0,
            laborRate: 950.0,
          ),
        );
        await AppDatabase.instance.saveProjectQuotationCustomerDraft(
          srcId,
          const ProjectQuotationCustomerDraft(
            customerEntityType: 'CORPORATE',
            customerName: 'บจก. สมชาย กรุ๊ป',
            customerTaxId: '0105566123456',
            customerBranch: 'สำนักงานใหญ่',
            customerAddress: '99/1 ปทุมธานี',
            customerContact: '081-234-5678',
            projectName: 'บ้านคุณสมชาย (ALUFRAME)',
            projectLocation: 'คลองหลวง',
          ),
          syncProjectCustomerColumns: false,
          recordGlobalHistory: false,
        );

        final srcCloudId = await AppDatabase.instance.getProjectCloudId(srcId);
        final clonedId = await AppDatabase.instance.duplicateProject(
          srcId,
          newName: 'บ้านคุณสมชาย (เทียบแบรนด์ TOSTEM)',
        );

        expect(clonedId, isNot(equals(srcId)));
        final clonedCloudId = await AppDatabase.instance.getProjectCloudId(clonedId);
        expect(clonedCloudId, isNotNull);
        expect(clonedCloudId, isNot(equals(srcCloudId)));

        final srcProj = await AppDatabase.instance.getProject(srcId);
        final clonedProj = await AppDatabase.instance.getProject(clonedId);
        expect(srcProj, isNotNull);
        expect(clonedProj, isNotNull);

        expect(srcProj!.name, 'บ้านคุณสมชาย (ALUFRAME)');
        expect(clonedProj!.name, 'บ้านคุณสมชาย (เทียบแบรนด์ TOSTEM)');
        expect(clonedProj.customerName, 'คุณสมชาย ใจดี');
        expect(clonedProj.customerPhone, '081-234-5678');
        expect(clonedProj.customerAddress, '99/1 ปทุมธานี');
        expect(clonedProj.items.length, 2);
        expect(clonedProj.items[0].id, isNot(equals(srcProj.items[0].id)));
        expect(clonedProj.items[0].sizeRows.length, 2);
        expect(clonedProj.items[0].sizeRows[0].widthMm, 2400);
        expect(clonedProj.items[0].sizeRows[0].heightMm, 2100);
        expect(clonedProj.items[0].sizeRows[0].topTransomHeightMm, 450);
        expect(clonedProj.items[0].sizeRows[0].qty, 2);
        expect(clonedProj.items[0].selectedOptions['color'], 'สีดำด้าน');

        final clonedPricing =
            await AppDatabase.instance.getProjectPricingConfig(clonedId);
        expect(clonedPricing, isNotNull);
        expect(clonedPricing!.profitPercent, 32.0);
        expect(clonedPricing.laborRate, 950.0);

        final clonedDraft =
            await AppDatabase.instance.getProjectQuotationCustomerDraft(clonedId);
        expect(clonedDraft, isNotNull);
        expect(clonedDraft!.customerTaxId, '0105566123456');
        expect(clonedDraft.projectName, 'บ้านคุณสมชาย (เทียบแบรนด์ TOSTEM)');
      },
    );

    test(
      '2. duplicateProjectItem clones a single opening keeping exact dimensions',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        final pid = await AppDatabase.instance.createProject(name: 'โปรเจกต์ทดสอบ');
        final itemId = await AppDatabase.instance.addProjectItem(
          _sampleOpening(pid, ref: 'D1'),
        );
        final clonedItemId = await AppDatabase.instance.duplicateProjectItem(itemId);
        expect(clonedItemId, isNot(equals(itemId)));

        final proj = await AppDatabase.instance.getProject(pid);
        expect(proj!.items.length, 2);
        expect(proj.items[0].refCode, 'D1');
        expect(proj.items[1].refCode, 'D1-สำเนา');
        expect(proj.items[1].sizeRows.first.widthMm, 2400);
        expect(proj.items[1].sizeRows.first.heightMm, 2100);
        expect(proj.items[1].sizeRows.first.topTransomHeightMm, 450);
      },
    );

    test(
      '3. deleteQuotation removes saved quotation cleanly without touching others',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        final pid = await AppDatabase.instance.createProject(name: 'โปรเจกต์ QT');
        final q1 = await AppDatabase.instance.saveQuotation(
          _sampleQuotation(pid, qtNumber: 'QT-20261225-001'),
        );
        final q2 = await AppDatabase.instance.saveQuotation(
          _sampleQuotation(pid, qtNumber: 'QT-20261225-002'),
        );
        expect((await AppDatabase.instance.listQuotationsForProject(pid)).length, 2);

        await AppDatabase.instance.deleteQuotation(q1);
        final remaining = await AppDatabase.instance.listQuotationsForProject(pid);
        expect(remaining.length, 1);
        expect(remaining.single.id, q2);
        expect(remaining.single.qtNumber, 'QT-20261225-002');
      },
    );

    test(
      '4. deleteLocalErpDocument writes soft-delete tombstone and syncNow pushes deletedAt to cloud',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        final login = await CloudSyncService.instance.login(
          serverUrl: 'https://akarapol.test',
          email: 'admin@akkaraphon.local',
          password: 'owner-password',
        );
        expect(login.ok, isTrue);

        await AppDatabase.instance.upsertErpDocument(
          _sampleErpDoc(id: 'doc_qt_1', docType: 'QT', docNumber: 'QT2026120001'),
        );
        await AppDatabase.instance.upsertErpDocument(
          _sampleErpDoc(id: 'doc_ho_1', docType: 'HO', docNumber: 'HO2026120001'),
        );
        expect((await AppDatabase.instance.listErpDocuments()).length, 2);

        await AppDatabase.instance.deleteLocalErpDocument('doc_qt_1');

        final activeDocs = await AppDatabase.instance.listErpDocuments();
        expect(activeDocs.length, 1);
        expect(activeDocs.single.id, 'doc_ho_1');

        final allWithDeleted =
            await AppDatabase.instance.listErpDocuments(includeDeleted: true);
        final tomb = allWithDeleted.firstWhere((d) => d.id == 'doc_qt_1');
        expect(tomb.deletedAt, isNotNull);
        expect(tomb.status, 'CANCELLED');
        expect(tomb.syncStatus, 'pending');

        env.transport.postCalls.clear();
        final syncRes = await CloudSyncService.instance.syncNow();
        expect(syncRes.ok, isTrue);
        final bundleCall = env.transport.postCalls
            .where((c) => c.uri.path == '/api/sync/bundle')
            .last;
        final mutations =
            (bundleCall.body['mutations'] as Map<String, dynamic>? ?? const {});
        final pushedDocs =
            (mutations['documents'] as List<dynamic>? ?? const []);
        expect(
          pushedDocs.any(
            (m) =>
                m is Map &&
                m['id'] == 'doc_qt_1' &&
                m['deletedAt'] != null &&
                m['status'] == 'CANCELLED',
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      '5. MyProjectsScreen (360dp): duplicate & delete project buttons work with zero overflow',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await tester.runAsync(() => openFreshEnv());
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.runAsync(() => env!.db.close());
        });

        final srcId = await tester.runAsync(() async {
          final id = await AppDatabase.instance.createProject(
            name: 'บ้านคุณวิชัย',
            customerName: 'คุณวิชัย',
          );
          await AppDatabase.instance.addProjectItem(_sampleOpening(id));
          return id;
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: MyProjectsScreen()));
        await _pumpAsyncUi(tester);

        expect(tester.takeException(), isNull);
        expect(find.byKey(ValueKey('my_proj_duplicate_$srcId')), findsOneWidget);
        expect(find.byKey(ValueKey('my_proj_delete_$srcId')), findsOneWidget);

        // Tap duplicate -> fill name -> tap copy only
        await tester.tap(find.byKey(ValueKey('my_proj_duplicate_$srcId')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('dup_proj_name_field')),
          'บ้านคุณวิชัย (อีกแบรนด์)',
        );
        await tester.tap(find.byKey(const ValueKey('dup_proj_btn_copy_only')));
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.text('บ้านคุณวิชัย (อีกแบรนด์)'), findsOneWidget);
        final listAfterDup =
            await tester.runAsync(() => AppDatabase.instance.listProjects());
        expect(listAfterDup!.length, 2);

        // Delete original with confirmation dialog
        await tester.tap(find.byKey(ValueKey('my_proj_delete_$srcId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ยืนยันลบ'));
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        final listAfterDel =
            await tester.runAsync(() => AppDatabase.instance.listProjects());
        expect(listAfterDel!.length, 1);
      },
    );

    testWidgets(
      '6. QuotationHistoryScreen (360dp): duplicate & delete buttons render cleanly and delete shows empty state',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await tester.runAsync(() => openFreshEnv());
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.runAsync(() => env!.db.close());
        });

        final pid = await tester.runAsync(() async {
          await CloudSyncService.instance.login(
            serverUrl: 'https://akarapol.test',
            email: 'admin@akkaraphon.local',
            password: 'owner-password',
          );
          final id = await AppDatabase.instance.createProject(name: 'โปรเจกต์ใบเสนอราคา');
          await AppDatabase.instance.saveQuotation(
            _sampleQuotation(id, qtNumber: 'QT-20261225-099'),
          );
          return id;
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(home: QuotationHistoryScreen(projectId: pid!)),
        );
        await _pumpAsyncUi(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('QT-20261225-099'), findsOneWidget);
        expect(find.byKey(const ValueKey('qt_hist_dup_0')), findsOneWidget);
        expect(find.byKey(const ValueKey('qt_hist_del_0')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('qt_hist_del_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ยืนยันลบ'));
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.text('ยังไม่มีประวัติใบเสนอราคา'), findsOneWidget);
      },
    );

    testWidgets(
      '7. ErpSalesDocsScreen duplicate/delete + ErpHandoverScreen strict RBAC (Technician cannot delete, Owner can)',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await tester.runAsync(() => openFreshEnv());
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.runAsync(() => env!.db.close());
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Seed 1 HO while logged out (Technician Mode) -> delete button MUST NOT appear
        await tester.runAsync(() async {
          await AppDatabase.instance.upsertErpDocument(
            _sampleErpDoc(id: 'ho_rbac_1', docType: 'HO', docNumber: 'HO2026120077'),
          );
        });

        await tester.pumpWidget(
          const MaterialApp(
            key: ValueKey('app_ho_tech'),
            home: ErpHandoverScreen(),
          ),
        );
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.text('HO2026120077'), findsOneWidget);
        expect(find.byKey(const ValueKey('handover_del_btn_ho_rbac_1')), findsNothing);

        // Now log in as OWNER and seed a QT + HO (login purges pre-login cache)
        await tester.runAsync(() async {
          await CloudSyncService.instance.login(
            serverUrl: 'https://akarapol.test',
            email: 'admin@akkaraphon.local',
            password: 'owner-password',
          );
          await AppDatabase.instance.upsertErpDocument(
            _sampleErpDoc(id: 'qt_ui_1', docType: 'QT', docNumber: 'QT2026120088'),
          );
          await AppDatabase.instance.upsertErpDocument(
            _sampleErpDoc(id: 'ho_rbac_1', docType: 'HO', docNumber: 'HO2026120077'),
          );
        });

        // Owner on ErpSalesDocsScreen: sees dup & del buttons, deletes QT cleanly
        await tester.pumpWidget(
          const MaterialApp(
            key: ValueKey('app_sales_owner'),
            home: ErpSalesDocsScreen(poOnly: false),
          ),
        );
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('erp_doc_dup_qt_ui_1')), findsOneWidget);
        expect(find.byKey(const ValueKey('erp_doc_del_qt_ui_1')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('erp_doc_del_qt_ui_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('erp_doc_confirm_del_qt_ui_1')));
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.text('QT2026120088'), findsNothing);

        // Owner on ErpHandoverScreen: sees delete button and deletes HO cleanly
        await tester.pumpWidget(
          const MaterialApp(
            key: ValueKey('app_ho_owner'),
            home: ErpHandoverScreen(),
          ),
        );
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        final hoDelBtn = find.byKey(const ValueKey('handover_del_btn_ho_rbac_1'));
        expect(hoDelBtn, findsOneWidget);

        await tester.ensureVisible(hoDelBtn);
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(hoDelBtn);
        await _pumpAsyncUi(tester, rounds: 4);
        await tester.tap(
          find.byKey(const ValueKey('handover_confirm_del_ho_rbac_1')),
        );
        await _pumpAsyncUi(tester, rounds: 10);

        expect(tester.takeException(), isNull);
        expect(find.text('HO2026120077'), findsNothing);
      },
    );
  });
}
