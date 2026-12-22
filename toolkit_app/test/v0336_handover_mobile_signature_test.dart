import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/screens/erp_handover_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

const String _kTinyPngDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

class _V0336HandoverMockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body})> calls = [];
  bool offline = false;
  bool forceAlreadySignedConflict = false;

  late Map<String, Map<String, dynamic>> serverHandovers;

  _V0336HandoverMockTransport() {
    resetServerHandovers();
  }

  void resetServerHandovers() {
    serverHandovers = {
      'ho_1': {
        'id': 'ho_1',
        'docType': 'HO',
        'docNumber': 'HO2026120001',
        'status': 'PENDING',
        'issueDate': '2026-12-22',
        'dueDate': '',
        'referenceNo': 'QT2026120015',
        'customerName': 'คุณสมชาย ใจดี',
        'customerBranch': 'สำนักงานใหญ่',
        'customerAddress': '99/1 ปทุมธานี',
        'customerPhone': '081-234-5678',
        'projectName': 'บ้านคุณสมชาย — ประตูบานเลื่อน Euro',
        'installmentLabel': kDefaultHoLabel,
        'showStamp': true,
        'notes': kDefaultHoNotes,
        'paymentTerms': kDefaultHoTerms,
        'customerSignature': '',
        'customerSignedName': '',
        'customerSignedAt': '',
        'delivererSignature': '',
        'delivererSignedName': '',
        'delivererSignedAt': '',
        'updatedAt': '2026-12-22T06:00:00.000Z',
        'deletedAt': null,
        'items': [
          {
            'id': 'item_1',
            'sortOrder': 0,
            'itemCode': '01',
            'description': 'ประตูบานเลื่อน 2 บาน ALUFRAME Euro สีดำด้าน',
            'subText': 'ขนาด 2400 x 2100 มม. กระจกใสเขียว 6 มม.',
            'imageUrl': '',
            'quantity': 2,
            'unit': 'ชุด',
          },
        ],
      },
      'ho_2': {
        'id': 'ho_2',
        'docType': 'HO',
        'docNumber': 'HO2026120002',
        'status': 'COMPLETED',
        'issueDate': '2026-12-20',
        'dueDate': '2026-12-20',
        'referenceNo': 'QT2026120010',
        'customerName': 'บจก. แสงทอง คอนสตรัคชั่น',
        'customerBranch': 'สำนักงานใหญ่',
        'customerAddress': 'คลองหลวง ปทุมธานี',
        'customerPhone': '02-555-9999',
        'projectName': 'ออฟฟิศแสงทอง',
        'installmentLabel': kDefaultHoLabel,
        'showStamp': true,
        'notes': kDefaultHoNotes,
        'paymentTerms': kDefaultHoTerms,
        'customerSignature': _kTinyPngDataUrl,
        'customerSignedName': 'คุณวิชัย (ผู้จัดการ)',
        'customerSignedAt': '2026-12-20',
        'delivererSignature': _kTinyPngDataUrl,
        'delivererSignedName': 'ช่างต้น',
        'delivererSignedAt': '2026-12-20',
        'updatedAt': '2026-12-20T09:00:00.000Z',
        'deletedAt': null,
        'items': [
          {
            'id': 'item_2',
            'sortOrder': 0,
            'itemCode': '01',
            'description': 'หน้าต่างบานกระทุ้ง 10 บาน',
            'subText': '',
            'imageUrl': '',
            'quantity': 10,
            'unit': 'ชุด',
          },
        ],
      },
    };
  }

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body));
    if (offline) {
      throw Exception('Simulated offline network');
    }

    if (uri.path == '/api/auth/login') {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'token': 'tok_owner_v0336',
          'expiresAt': '2099-12-31T00:00:00.000Z',
          'user': {
            'id': 'u_owner_1',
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
          'serverTime': '2026-12-22T07:00:00.000Z',
          'delta': {
            'documents': [
              {
                'id': 'qt_secret_1',
                'docType': 'QT',
                'docNumber': 'QT2026120015',
                'status': 'APPROVED',
                'issueDate': '2026-12-15',
                'customerName': 'คุณสมชาย ใจดี',
                'customerTaxId': '1100800123456',
                'grandTotal': 185000.0,
                'subtotal': 172897.20,
                'vatAmount': 12102.80,
                'internalRemark': 'ต้นทุนลับ 95,000 บาท',
                'items': [
                  {
                    'itemCode': '01',
                    'description': 'ประตูบานเลื่อน',
                    'quantity': 2,
                    'unit': 'ชุด',
                    'unitPrice': 86448.60,
                    'lineTotal': 172897.20,
                  }
                ],
                'updatedAt': '2026-12-15T06:00:00.000Z',
              },
              {
                ...serverHandovers['ho_1']!,
                'customerTaxId': '1100800123456',
                'internalRemark': 'ห้ามช่างเห็นหมายเหตุนี้',
                'grandTotal': 99999.0,
              },
            ],
          },
        }),
      );
    }

    if (uri.path == '/api/public/handovers') {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-22T07:05:00.000Z',
          'handovers': serverHandovers.values.toList(),
        }),
      );
    }

    if (uri.path == '/api/public/handovers/sign') {
      final id = (body['id'] as String?) ?? '';
      final existing = serverHandovers[id];
      if (existing == null) {
        return const CloudHttpResponse(
          statusCode: 404,
          body: '{"ok":false,"error":"ไม่พบใบส่งมอบงาน"}',
        );
      }

      if (forceAlreadySignedConflict) {
        return CloudHttpResponse(
          statusCode: 409,
          body: jsonEncode({
            'ok': false,
            'alreadySigned': true,
            'error': 'ลายเซ็นในช่องนี้ถูกบันทึกและล็อกไว้แล้ว',
            'handover': {
              ...existing,
              'customerSignature': _kTinyPngDataUrl,
              'customerSignedName': 'ลูกค้า (จากเซิร์ฟเวอร์)',
              'customerSignedAt': '2026-12-22',
              'status': 'COMPLETED',
            },
          }),
        );
      }

      final hasCust =
          ((existing['customerSignature'] as String?) ?? '').trim().isNotEmpty;
      final hasDeliv =
          ((existing['delivererSignature'] as String?) ?? '').trim().isNotEmpty;
      final inCust = ((body['customerSignature'] as String?) ?? '').trim();
      final inDeliv = ((body['delivererSignature'] as String?) ?? '').trim();

      final willCust = !hasCust && inCust.isNotEmpty;
      final willDeliv = !hasDeliv && inDeliv.isNotEmpty;

      if (!willCust && !willDeliv) {
        return CloudHttpResponse(
          statusCode: 409,
          body: jsonEncode({
            'ok': false,
            'alreadySigned': true,
            'error': 'ช่องลายเซ็นนี้ถูกเซ็นและล็อกไว้แล้ว',
            'handover': existing,
          }),
        );
      }

      final updated = Map<String, dynamic>.from(existing);
      if (willCust) {
        updated['customerSignature'] = inCust;
        updated['customerSignedName'] =
            ((body['customerSignedName'] as String?) ?? '').trim().isNotEmpty
                ? (body['customerSignedName'] as String).trim()
                : existing['customerName'];
        updated['customerSignedAt'] =
            ((body['customerSignedAt'] as String?) ?? '').trim().isNotEmpty
                ? (body['customerSignedAt'] as String).trim()
                : '2026-12-22';
        updated['status'] = 'COMPLETED';
        if (((updated['dueDate'] as String?) ?? '').isEmpty) {
          updated['dueDate'] = updated['customerSignedAt'];
        }
      }
      if (willDeliv) {
        updated['delivererSignature'] = inDeliv;
        updated['delivererSignedName'] =
            ((body['delivererSignedName'] as String?) ?? '').trim();
        updated['delivererSignedAt'] =
            ((body['delivererSignedAt'] as String?) ?? '').trim().isNotEmpty
                ? (body['delivererSignedAt'] as String).trim()
                : '2026-12-22';
      }
      updated['updatedAt'] = '2026-12-22T07:10:00.000Z';
      serverHandovers[id] = updated;

      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-22T07:10:00.000Z',
          'handover': updated,
        }),
      );
    }

    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.36 Handover (HO) Mobile Signature & Technician Mode', () {
    Future<({Database db, _V0336HandoverMockTransport transport})>
        openFreshEnv() async {
      final transport = _V0336HandoverMockTransport();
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
      '1. Owner -> Technician switch purges financial QT docs while keeping sanitized HO handovers',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        final loginRes = await CloudSyncService.instance.login(
          serverUrl: 'https://akarapol.test',
          email: 'admin@akkaraphon.local',
          password: 'owner-password',
          rememberPassword: true,
        );
        expect(loginRes.ok, isTrue);

        final allOwnerDocs = await AppDatabase.instance.listErpDocuments();
        expect(allOwnerDocs.any((d) => d.docType == 'QT'), isTrue);
        expect(allOwnerDocs.any((d) => d.docType == 'HO'), isTrue);

        // Switch to Technician Mode
        await CloudSyncService.instance.logout(forgetRememberedPassword: false);

        final remainingDocs = await AppDatabase.instance.listErpDocuments();
        // QT MUST be purged!
        expect(remainingDocs.any((d) => d.docType == 'QT'), isFalse);
        // HO MUST remain cached, AND strictly sanitized of taxId/internalRemark/grandTotal!
        expect(remainingDocs.length, 1);
        final ho = remainingDocs.single;
        expect(ho.docType, 'HO');
        expect(ho.customerTaxId, isEmpty);
        expect(ho.internalRemark, isEmpty);
        expect(ho.grandTotal, 0.0);
        expect(ho.items.first.unitPrice, 0.0);
      },
    );

    test(
      '2. Offline Technician signature queues locally, increments pending count, and auto-pushes when back online',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        // Initial online pull in Technician Mode (unauthenticated)
        final pull1 = await CloudSyncService.instance.syncPublicHandovers();
        expect(pull1.ok, isTrue);
        expect((await AppDatabase.instance.listHandoverDocuments()).length, 2);

        // Go OFFLINE and sign customer slot on ho_1
        env.transport.offline = true;
        final signedLocal =
            await AppDatabase.instance.updateLocalHandoverSignatures(
          docId: 'ho_1',
          customerSignature: _kTinyPngDataUrl,
          customerSignedName: 'คุณสมชาย ใจดี',
          customerSignedAt: '2026-12-22',
          markPending: true,
        );
        expect(signedLocal.status, 'COMPLETED');
        expect(signedLocal.dueDate, '2026-12-22');
        expect(signedLocal.syncStatus, 'pending');
        expect(await AppDatabase.instance.countPendingSyncItems(), 1);

        // Attempt push while offline -> stays pending without crashing
        final offlinePush =
            await CloudSyncService.instance.pushPendingHandoverSignatures();
        expect(offlinePush.ok, isFalse);
        expect(
          (await AppDatabase.instance.getErpDocument('ho_1'))!.syncStatus,
          'pending',
        );

        // Back ONLINE -> syncPublicHandovers pushes pending signature BEFORE pulling!
        env.transport.offline = false;
        final onlineSync =
            await CloudSyncService.instance.syncPublicHandovers();
        expect(onlineSync.ok, isTrue);
        expect(onlineSync.pushedCount, 1);
        expect(await AppDatabase.instance.countPendingSyncItems(), 0);

        final syncedDoc = await AppDatabase.instance.getErpDocument('ho_1');
        expect(syncedDoc!.syncStatus, 'synced');
        expect(syncedDoc.hasCustomerSignature, isTrue);
        expect(syncedDoc.customerSignedName, 'คุณสมชาย ใจดี');
        expect(syncedDoc.hasDelivererSignature, isFalse);

        // Second slot (Deliverer/Technician) can still be signed afterwards!
        await AppDatabase.instance.updateLocalHandoverSignatures(
          docId: 'ho_1',
          delivererSignature: _kTinyPngDataUrl,
          delivererSignedName: 'ช่างสมศักดิ์',
          delivererSignedAt: '2026-12-22',
          markPending: true,
        );
        final push2 =
            await CloudSyncService.instance.pushPendingHandoverSignatures();
        expect(push2.ok, isTrue);
        expect(push2.pushedCount, 1);

        final fullySigned = await AppDatabase.instance.getErpDocument('ho_1');
        expect(fullySigned!.isFullySignedHandover, isTrue);
        expect(fullySigned.delivererSignedName, 'ช่างสมศักดิ์');
      },
    );

    test(
      '3. Tamper-proof 409 alreadySigned conflict reconciles cleanly without looping',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        await CloudSyncService.instance.syncPublicHandovers();
        await AppDatabase.instance.updateLocalHandoverSignatures(
          docId: 'ho_1',
          customerSignature: _kTinyPngDataUrl,
          customerSignedName: 'ผู้แอบแก้ไข',
          markPending: true,
        );

        env.transport.forceAlreadySignedConflict = true;
        final res =
            await CloudSyncService.instance.pushPendingHandoverSignatures();
        expect(res.ok, isFalse);

        // Local row MUST reconcile to server's authoritative locked signature & clear pending status
        final reconciled = await AppDatabase.instance.getErpDocument('ho_1');
        expect(reconciled!.syncStatus, 'synced');
        expect(reconciled.customerSignedName, 'ลูกค้า (จากเซิร์ฟเวอร์)');
        expect(await AppDatabase.instance.countPendingSyncItems(), 0);
      },
    );

    testWidgets(
      '4. ErpHandoverScreen renders cleanly at 360dp for Technician Mode, shows sign CTA for unsigned HO and locks fully signed HO',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        late Database db;
        await tester.runAsync(() async {
          final env = await openFreshEnv();
          db = env.db;
        });
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() async {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await tester.runAsync(() async {
            await db.close();
          });
          CloudSyncService.instance.transport = prevTransport;
        });

        await tester.pumpWidget(
          const MaterialApp(home: ErpHandoverScreen()),
        );
        for (int i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find
              .byKey(const ValueKey('handover_sign_btn_ho_1'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        // Technician mode banner visible & zero financial currency symbols
        expect(
          find.byKey(const ValueKey('handover_mode_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('ไม่แสดงราคา'), findsWidgets);
        expect(find.textContaining('฿'), findsNothing);

        // Unsigned ho_1 shows active Sign button
        expect(
          find.byKey(const ValueKey('handover_sign_btn_ho_1')),
          findsOneWidget,
        );

        // Open HandoverSignSheet for ho_1
        await tester.ensureVisible(
          find.byKey(const ValueKey('handover_sign_btn_ho_1')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('handover_sign_btn_ho_1')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(find.byKey(const ValueKey('ho_sig_pad_customer')), findsOneWidget);
        expect(find.byKey(const ValueKey('ho_sig_pad_deliverer')), findsOneWidget);
        expect(find.byKey(const ValueKey('ho_sign_btn_save')), findsOneWidget);

        // Close signing sheet, then scroll down to ho_2 and verify it is LOCKED in Technician Mode
        await tester.tap(find.byIcon(Icons.close_rounded).last);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('handover_view_locked_btn_ho_2')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('handover_sign_btn_ho_2')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('handover_view_locked_btn_ho_2')),
          findsOneWidget,
        );

        // Tap locked view CTA -> opens read-only detail sheet with lock notice
        await tester.tap(
          find.byKey(const ValueKey('handover_view_locked_btn_ho_2')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('ล็อกป้องกันแก้ไขแล้ว'),
          findsOneWidget,
        );
      },
    );

    test(
      '5. ErpDocumentPdfGenerator embeds customer & deliverer signatures into HO PDF cleanly',
      () async {
        final signedHo = ErpDocumentModel(
          id: 'ho_pdf_1',
          docType: 'HO',
          docNumber: 'HO2026120099',
          status: 'COMPLETED',
          issueDate: '2026-12-22',
          dueDate: '2026-12-22',
          customerName: 'คุณสมชาย ใจดี',
          projectName: 'บ้านคุณสมชาย',
          installmentLabel: kDefaultHoLabel,
          notes: kDefaultHoNotes,
          paymentTerms: kDefaultHoTerms,
          customerSignature: _kTinyPngDataUrl,
          customerSignedName: 'คุณสมชาย ใจดี',
          customerSignedAt: '2026-12-22',
          delivererSignature: _kTinyPngDataUrl,
          delivererSignedName: 'ช่างสมศักดิ์',
          delivererSignedAt: '2026-12-22',
          items: const [
            ErpDocLineModel(
              itemCode: '01',
              description: 'ประตูบานเลื่อน 2 บาน ALUFRAME Euro',
              quantity: 2,
              unit: 'ชุด',
            ),
          ],
          updatedAt: '2026-12-22T07:10:00.000Z',
          syncStatus: 'synced',
        );

        final pdfBytes = await ErpDocumentPdfGenerator.build(
          doc: signedHo,
          shop: const ShopInfo(
            shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
            address: '43/19 หมู่ 3 ต.บึงกาสาม อ.หนองเสือ จ.ปทุมธานี',
            phone: '080-000-0000',
          ),
          copyMode: 'ORIGINAL',
          testFontsDir: 'assets/fonts',
        );

        expect(pdfBytes.length, greaterThan(2000));
        expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');
      },
    );
  });
}
