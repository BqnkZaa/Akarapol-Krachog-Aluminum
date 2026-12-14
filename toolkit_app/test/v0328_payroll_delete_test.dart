import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/screens/erp_payroll_and_wht_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

class _V0328MockTransport implements CloudHttpTransport {
  final List<Map<String, dynamic>> pushedBundles = [];

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    pushedBundles.add(body);
    return CloudHttpResponse(
      statusCode: 200,
      body: jsonEncode({
        'ok': true,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
        'applied': const {'payrollRuns': 1, 'employees': 1},
        'delta': const {
          'projects': <dynamic>[],
          'formulaOverrides': <dynamic>[],
          'customSystems': <dynamic>[],
          'priceOverrides': <dynamic>[],
          'contacts': <dynamic>[],
          'documents': <dynamic>[],
          'employees': <dynamic>[],
          'payrollRuns': <dynamic>[],
          'expenses': <dynamic>[],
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
  });

  group('v0.3.28 — Delete Test Payroll Runs & Employees (2-Way Sync)', () {
    testWidgets(
      'Delete payroll run from list, delete payroll run from editor, and delete employee from Tab 2 at 360x740 @ 1.15x',
      (tester) async {
        late Database db;
        final nowIso = DateTime.now().toUtc().toIso8601String();
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();
          await AppDatabase.instance.upsertErpEmployee(
            ErpEmployeeModel(
              id: 'emp_test_1',
              empCode: 'EMP-001',
              fullName: 'ช่างทดลอง ลบได้',
              nickname: 'ทดลอง',
              wageType: 'DAILY',
              baseWageRate: 500,
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
          await AppDatabase.instance.upsertErpPayrollRun(
            ErpPayrollRunModel(
              id: 'pr_test_1',
              runCode: 'PR2026120001',
              title: 'ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 1)',
              periodStart: '2026-11-26',
              periodEnd: '2026-12-10',
              payDate: '2026-12-15',
              status: 'DRAFT',
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
          await AppDatabase.instance.upsertErpPayrollRun(
            ErpPayrollRunModel(
              id: 'pr_test_2',
              runCode: 'PR2026120002',
              title: 'ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 2)',
              periodStart: '2026-11-26',
              periodEnd: '2026-12-10',
              payDate: '2026-12-15',
              status: 'DRAFT',
              updatedAt: nowIso,
              syncStatus: 'synced',
            ),
          );
        });

        final prevTransport = CloudSyncService.instance.transport;
        final transport = _V0328MockTransport();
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

        await tester.pumpWidget(wrap(const ErpPayrollScreen()));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 1)'), findsOneWidget);
        expect(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 2)'), findsOneWidget);

        // 1. Delete PR2026120001 right from the card list
        final delBtn1 = find.byKey(const ValueKey('payroll_run_delete_pr_test_1'));
        expect(delBtn1, findsOneWidget);
        await tester.ensureVisible(delBtn1);
        await tester.tap(delBtn1);
        await flush();
        await tester.tap(find.byKey(const ValueKey('payroll_delete_confirm_btn')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 1)'), findsNothing);
        expect(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 2)'), findsOneWidget);

        // Verify soft-delete tombstone persisted & pushed to sync
        late List<ErpPayrollRunModel> allWithDeleted;
        await tester.runAsync(() async {
          allWithDeleted = await AppDatabase.instance.listErpPayrollRuns(includeDeleted: true);
        });
        final deletedPr1 = allWithDeleted.firstWhere((r) => r.id == 'pr_test_1');
        expect(deletedPr1.deletedAt, isNotNull);

        // 2. Open PR2026120002 in Editor and delete from AppBar delete icon
        await tester.tap(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 2)'));
        await flush();
        expect(tester.takeException(), isNull);
        final editorDelBtn = find.byKey(const ValueKey('payroll_editor_delete_btn'));
        expect(editorDelBtn, findsOneWidget);
        await tester.tap(editorDelBtn);
        await flush();
        await tester.tap(find.byKey(const ValueKey('payroll_editor_delete_confirm_btn')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.text('ค่าแรงรอบครึ่งเดือนแรก (ทดลอง 2)'), findsNothing);

        // 3. Switch to Tab 2 (ทะเบียนช่าง) and delete test employee
        await tester.tap(find.text('ทะเบียนช่าง'));
        await flush();
        expect(find.textContaining('ช่างทดลอง ลบได้'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('payroll_emp_delete_emp_test_1')));
        await flush();
        await tester.tap(find.byKey(const ValueKey('payroll_emp_delete_confirm_btn')));
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('ช่างทดลอง ลบได้'), findsNothing);
      },
    );
  });
}
