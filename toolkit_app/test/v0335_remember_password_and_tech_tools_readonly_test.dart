import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/cloud_auth_and_sync_screen.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';

const String _kTinyPngDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

class _V0335MockTransport implements CloudHttpTransport {
  final List<({Uri uri, Map<String, dynamic> body})> calls = [];
  bool rejectLogin = false;

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    calls.add((uri: uri, body: body));

    if (uri.path == '/api/auth/login') {
      if (rejectLogin) {
        return const CloudHttpResponse(
          statusCode: 401,
          body: '{"ok":false,"error":"รหัสผ่านไม่ถูกต้อง"}',
        );
      }
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'token': 'tok_owner_v0335',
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
          'serverTime': '2026-12-18T16:30:00.000Z',
          'delta': {
            'toolItems': _sampleToolsPayload(),
            'toolCheckouts': _sampleCheckoutsPayload(),
          },
        }),
      );
    }

    if (uri.path == '/api/public/tools-status') {
      return CloudHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'ok': true,
          'serverTime': '2026-12-18T16:30:00.000Z',
          'tools': _sampleToolsPayload(),
          'checkouts': _sampleCheckoutsPayload(),
        }),
      );
    }

    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }

  List<Map<String, dynamic>> _sampleToolsPayload() => [
        {
          'id': 't1',
          'toolCode': 'TOOL-002',
          'name': 'บล็อกพื้น',
          'category': 'เครื่องมือไฟฟ้า',
          'brandModel': 'Makita',
          'unit': 'เครื่อง',
          'totalQty': 2,
          'checkedOutQty': 1,
          'maintenanceQty': 0,
          'location': 'ชั้น A',
          'imageUrl': _kTinyPngDataUrl,
          'note': '',
          'isActive': true,
          'updatedAt': '2026-12-18T15:00:00.000Z',
        },
        {
          'id': 't2',
          'toolCode': 'TOOL-003',
          'name': 'สว่านไร้สาย',
          'category': 'เครื่องมือไฟฟ้า',
          'brandModel': 'Bosch',
          'unit': 'เครื่อง',
          'totalQty': 3,
          'checkedOutQty': 0,
          'maintenanceQty': 0,
          'location': 'ชั้น B',
          'imageUrl': _kTinyPngDataUrl,
          'note': '',
          'isActive': true,
          'updatedAt': '2026-12-18T15:00:00.000Z',
        },
      ];

  List<Map<String, dynamic>> _sampleCheckoutsPayload() => [
        {
          'id': 'c1',
          'checkoutNo': 'TL2026120009-01',
          'slipNo': 'TL2026120009',
          'toolId': 't1',
          'status': 'OPEN',
          'qtyOut': 1,
          'qtyReturned': 0,
          'damagedQty': 0,
          'borrowerName': 'ช่าง สงกรานต์ และสมเกียรติ',
          'returnerName': '',
          'projectName': 'หน้างานบ้านคุณอัครพล',
          'checkoutDate': '2026-12-18',
          'dueDate': '2026-12-20',
          'returnedDate': '',
          'returnCondition': 'GOOD',
          'checkedOutBy': 'ผู้ดูแลระบบ (เจ้าของกิจการ)',
          'returnedBy': '',
          'receiverSignature': _kTinyPngDataUrl,
          'issuerSignature': _kTinyPngDataUrl,
          'returnerSignature': '',
          'returnReceiverSignature': '',
          'note': '',
          'returnNote': '',
          'updatedAt': '2026-12-18T15:05:00.000Z',
        },
        {
          'id': 'c2',
          'checkoutNo': 'TL2026120005-01',
          'slipNo': 'TL2026120005',
          'toolId': 't2',
          'status': 'RETURNED',
          'qtyOut': 1,
          'qtyReturned': 1,
          'damagedQty': 0,
          'borrowerName': 'ช่างต้น',
          'returnerName': 'ช่างต้น',
          'projectName': 'หน้างานคลองหลวง',
          'checkoutDate': '2026-12-15',
          'dueDate': '2026-12-16',
          'returnedDate': '2026-12-16',
          'returnCondition': 'GOOD',
          'checkedOutBy': 'ผู้ดูแลระบบ (เจ้าของกิจการ)',
          'returnedBy': 'ผู้ดูแลระบบ (เจ้าของกิจการ)',
          'receiverSignature': _kTinyPngDataUrl,
          'issuerSignature': _kTinyPngDataUrl,
          'returnerSignature': _kTinyPngDataUrl,
          'returnReceiverSignature': _kTinyPngDataUrl,
          'note': '',
          'returnNote': 'คืนครบสภาพดี',
          'updatedAt': '2026-12-16T12:00:00.000Z',
        },
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.35 Remember Password Mode Switch & Technician Read-Only Tools', () {
    Future<({Database db, _V0335MockTransport transport})> openFreshEnv() async {
      final transport = _V0335MockTransport();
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
      '1. Remember Password persists across Owner -> Tech -> 1-Tap Owner switch while preserving tools & purging financial ERP cache',
      () async {
        final prevTransport = CloudSyncService.instance.transport;
        final env = await openFreshEnv();
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await env.db.close();
        });

        // 1) Owner logs in with rememberPassword: true
        final loginRes = await CloudSyncService.instance.login(
          serverUrl: 'https://akarapol.test',
          email: 'admin@akkaraphon.local',
          password: 'secret-owner-password',
          rememberPassword: true,
        );
        expect(loginRes.ok, isTrue);
        expect(
          CloudSyncService.instance.state.value.loggedIn,
          isTrue,
          reason:
              'state=${CloudSyncService.instance.state.value.syncing}/${CloudSyncService.instance.state.value.lastError}/${CloudSyncService.instance.state.value.userRole}',
        );

        // Insert a financial synced contact to prove financial data IS purged on logout
        await AppDatabase.instance.upsertErpContact(
          const ErpContactModel(
            id: 'ct_fin_1',
            contactType: 'CUSTOMER',
            name: 'ลูกค้าความลับ',
            syncStatus: 'synced',
            updatedAt: '2026-12-18T10:00:00.000Z',
          ),
        );
        expect((await AppDatabase.instance.listErpToolItems()).length, 2);
        expect((await AppDatabase.instance.listErpToolCheckouts()).length, 2);

        // 2) Switch to Technician Mode (keep remembered password)
        await CloudSyncService.instance.logout(forgetRememberedPassword: false);
        expect(CloudSyncService.instance.state.value.loggedIn, isFalse);

        // Financial contact MUST be wiped, while operational tools & checkouts stay visible!
        expect((await AppDatabase.instance.listErpContacts()).isEmpty, isTrue);
        expect((await AppDatabase.instance.listErpToolItems()).length, 2);
        expect((await AppDatabase.instance.listErpToolCheckouts()).length, 2);

        // Remembered credentials remain available for 1-tap switch back
        final saved =
            await AppDatabase.instance.getRememberedCloudCredentials();
        expect(saved, isNotNull);
        expect(saved!.email, 'admin@akkaraphon.local');
        expect(saved.password, 'secret-owner-password');

        // 3) 1-tap quick relogin without typing password
        final reloginRes =
            await CloudSyncService.instance.quickReloginRemembered();
        expect(reloginRes.ok, isTrue);
        expect(
          CloudSyncService.instance.state.value.loggedIn,
          isTrue,
          reason:
              'state=${CloudSyncService.instance.state.value.syncing}/${CloudSyncService.instance.state.value.lastError}/${CloudSyncService.instance.state.value.userRole}',
        );
        expect(CloudSyncService.instance.state.value.userRole, 'OWNER');

        // 4) Logout WITH forgetRememberedPassword: true wipes remembered credentials
        await CloudSyncService.instance.logout(forgetRememberedPassword: true);
        expect(
          await AppDatabase.instance.getRememberedCloudCredentials(),
          isNull,
        );
      },
    );

    testWidgets(
      '2. CloudAuthAndSyncScreen pre-fills remembered credentials and supports 1-tap switch back to Owner mode',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        late Database db;
        await tester.runAsync(() async {
          final env = await openFreshEnv();
          db = env.db;
          await AppDatabase.instance.saveRememberedCloudCredentials(
            serverUrl: 'https://akarapol.test',
            email: 'admin@akkaraphon.local',
            password: 'my-saved-password',
            displayName: 'เจ้าของร้าน อัครพล',
            role: 'OWNER',
          );
        });
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() async {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await tester.runAsync(() async {
            await CloudSyncService.instance.logout(
              forgetRememberedPassword: true,
            );
            await db.close();
          });
          CloudSyncService.instance.transport = prevTransport;
        });

        await tester.pumpWidget(
          const MaterialApp(home: CloudAuthAndSyncScreen()),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byKey(const ValueKey('cloud_quick_relogin_btn')).evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 100));

        // Shows quick relogin card, forget button, and Remember Password checkbox checked
        expect(
          find.byKey(const ValueKey('cloud_quick_relogin_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('cloud_forget_saved_creds_btn')),
          findsOneWidget,
        );
        final cb = tester.widget<CheckboxListTile>(
          find.byKey(const ValueKey('cloud_remember_password_checkbox')),
        );
        expect(cb.value, isTrue);

        // Tap 1-tap quick relogin -> logs straight into OWNER mode without typing!
        await tester.tap(find.byKey(const ValueKey('cloud_quick_relogin_btn')));
        for (int i = 0; i < 160; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (CloudSyncService.instance.state.value.loggedIn &&
              !CloudSyncService.instance.state.value.syncing &&
              find
                  .byKey(const ValueKey('cloud_switch_tech_keep_pw_btn'))
                  .evaluate()
                  .isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          CloudSyncService.instance.state.value.loggedIn,
          isTrue,
          reason:
              'state=${CloudSyncService.instance.state.value.syncing}/${CloudSyncService.instance.state.value.lastError}/${CloudSyncService.instance.state.value.userRole}',
        );
        expect(
          find.byKey(const ValueKey('cloud_switch_tech_keep_pw_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('cloud_logout_forget_pw_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. ErpToolsScreen in Technician Mode (no login) auto-pulls live tools, active slips, history & signatures while blocking signing/checkout/return',
      (tester) async {
        final prevTransport = CloudSyncService.instance.transport;
        late Database db;
        late _V0335MockTransport transport;
        await tester.runAsync(() async {
          final env = await openFreshEnv();
          db = env.db;
          transport = env.transport;
        });
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() async {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await tester.runAsync(() async {
            await CloudSyncService.instance.logout(
              forgetRememberedPassword: true,
            );
            await db.close();
          });
          CloudSyncService.instance.transport = prevTransport;
        });

        await tester.pumpWidget(
          const MaterialApp(home: ErpToolsScreen()),
        );
        for (int i = 0; i < 24; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.text('เครื่องมือ (2)').evaluate().isNotEmpty) break;
        }
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        // Auto-pulled from /api/public/tools-status without login
        expect(
          transport.calls.any((c) => c.uri.path == '/api/public/tools-status'),
          isTrue,
        );

        // Read-only technician banner + tab counts visible!
        expect(
          find.byKey(const ValueKey('tools_tech_readonly_banner')),
          findsOneWidget,
          reason:
              'syncState: loggedIn=${CloudSyncService.instance.state.value.loggedIn}, syncing=${CloudSyncService.instance.state.value.syncing}, err=${CloudSyncService.instance.state.value.lastError}',
        );
        expect(find.text('เครื่องมือ (2)'), findsOneWidget);
        expect(find.text('ใบเบิกค้าง (1)'), findsOneWidget);
        expect(find.text('ประวัติ (2)'), findsOneWidget);

        // Tool list displays borrower name & site, but NO add/checkout/return buttons!
        expect(find.text('บล็อกพื้น'), findsOneWidget);
        expect(find.textContaining('ช่าง สงกรานต์'), findsOneWidget);
        expect(find.byKey(const ValueKey('tools_btn_add_tool')), findsNothing);
        expect(
          find.byKey(const ValueKey('tools_btn_multi_checkout')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('tool_btn_checkout_t1')), findsNothing);
        expect(find.byKey(const ValueKey('tool_inline_return_c1')), findsNothing);

        // Switch to Tab 2 (ใบเบิกค้าง) -> shows slip, borrower, inline signatures & read-only viewer (NO sign/return buttons!)
        await tester.tap(find.text('ใบเบิกค้าง (1)'));
        await tester.pumpAndSettle();
        expect(find.text('TL2026120009'), findsOneWidget);
        expect(find.textContaining('ช่าง สงกรานต์'), findsWidgets);
        expect(find.textContaining('หน้างานบ้านคุณอัครพล'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('tool_slip_sig_panel_TL2026120009')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('tool_slip_view_sigs_TL2026120009')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('tool_slip_sign_TL2026120009')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('tool_slip_return_all_TL2026120009')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('tool_active_return_c1')), findsNothing);

        // Tap read-only signature viewer -> opens sheet with lock notice & all 4 signature slots
        await tester.ensureVisible(
          find.byKey(const ValueKey('tool_slip_view_sigs_TL2026120009')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('tool_slip_view_sigs_TL2026120009')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('หลักฐานใบเบิก & ลายเซ็น TL2026120009'),
          findsOneWidget,
        );
        expect(
          find.textContaining('หน้าจอแสดงหลักฐานแบบอ่านอย่างเดียว'),
          findsOneWidget,
        );
        expect(find.text('1. ลายเซ็นผู้เบิก / ผู้รับของ'), findsOneWidget);
        expect(find.text('4. ลายเซ็นผู้รับคืน / ผู้ตรวจรับ'), findsOneWidget);

        // Close sheet & verify Tab 3 (ประวัติ) shows BOTH active & returned history
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        await tester.tap(find.text('ประวัติ (2)'));
        await tester.pumpAndSettle();
        expect(find.text('TL2026120009'), findsOneWidget);
        expect(find.text('TL2026120005'), findsOneWidget);
        expect(find.textContaining('ช่างต้น'), findsWidgets);
      },
    );
  });
}
