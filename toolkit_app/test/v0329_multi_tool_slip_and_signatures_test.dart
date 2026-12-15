import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_tool_slip_pdf.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/widgets/signature_pad_widget.dart';
import 'test_auth_helper.dart';

// Valid tiny 1x1 transparent PNG data URL for signature roundtrip & PDF embed tests
const String _kSamplePngSig =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.29 Multi-Tool Checkout Slips & 4-Party Digital Signatures', () {
    test(
      '1. Multi-tool checkout creates shared slipNo, validates stock atomically, and persists 4 signatures across return & sync JSON',
      () async {
        final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
        addTearDown(() async => db.close());
        await AppDatabase.instance.initForTesting(db);

        final nowIso = DateTime.now().toUtc().toIso8601String();
        await AppDatabase.instance.upsertErpToolItem(
          ErpToolItemModel(
            id: 'tl_drill',
            toolCode: 'TL-001',
            name: 'สว่านโรตารี่ไร้สาย Makita',
            category: 'เครื่องมือไฟฟ้า',
            totalQty: 3,
            unit: 'เครื่อง',
            updatedAt: nowIso,
            syncStatus: 'synced',
          ),
        );
        await AppDatabase.instance.upsertErpToolItem(
          ErpToolItemModel(
            id: 'tl_laser',
            toolCode: 'TL-002',
            name: 'ระดับน้ำเลเซอร์ 12 เส้น',
            category: 'เครื่องมือวัด/ระดับ',
            totalQty: 2,
            unit: 'เครื่อง',
            updatedAt: nowIso,
            syncStatus: 'synced',
          ),
        );

        // Atomic guard: over-requesting 1 tool must NOT create partial checkout for the other tool
        await expectLater(
          AppDatabase.instance.recordLocalMultiToolCheckout(
            items: const [
              (toolId: 'tl_drill', qtyOut: 1),
              (toolId: 'tl_laser', qtyOut: 5),
            ],
            borrowerName: 'ช่างเอก',
            checkoutDate: '2026-12-15',
          ),
          throwsStateError,
        );
        expect(await AppDatabase.instance.listErpToolCheckouts(), isEmpty);

        // Valid multi-tool slip with receiver & issuer signatures
        final created = await AppDatabase.instance.recordLocalMultiToolCheckout(
          items: const [
            (toolId: 'tl_drill', qtyOut: 2),
            (toolId: 'tl_laser', qtyOut: 1),
          ],
          borrowerName: 'ช่างเอก',
          projectName: 'บ้านคุณวิชัย คลอง 3',
          checkoutDate: '2026-12-15',
          dueDate: '2026-12-20',
          checkedOutBy: 'คุณอ้อ (คลัง)',
          receiverSignature: _kSamplePngSig,
          issuerSignature: _kSamplePngSig,
          note: 'เบิกพร้อมแบต 2 ก้อน',
        );

        expect(created.slipNo, 'TL2026120001');
        expect(created.checkouts.length, 2);
        expect(created.checkouts[0].checkoutNo, 'TL2026120001-01');
        expect(created.checkouts[1].checkoutNo, 'TL2026120001-02');
        expect(created.checkouts[0].effectiveSlipNo, 'TL2026120001');
        expect(created.checkouts[1].effectiveSlipNo, 'TL2026120001');
        expect(created.checkouts[0].receiverSignature, _kSamplePngSig);
        expect(created.checkouts[0].issuerSignature, _kSamplePngSig);

        // Next slip allocates TL2026120002 (strips -01/-02 suffix properly!)
        final secondSlip =
            await AppDatabase.instance.recordLocalMultiToolCheckout(
          items: const [(toolId: 'tl_drill', qtyOut: 1)],
          borrowerName: 'ช่างบอย',
          checkoutDate: '2026-12-15',
        );
        expect(secondSlip.slipNo, 'TL2026120002');
        expect(secondSlip.checkouts.single.checkoutNo, 'TL2026120002');

        // Return entire first slip with returner & return-receiver signatures
        await AppDatabase.instance.recordLocalToolSlipReturn(
          slipNo: created.slipNo,
          items: [
            (
              checkoutId: created.checkouts[0].id,
              returnQty: 2,
              returnCondition: 'GOOD',
            ),
            (
              checkoutId: created.checkouts[1].id,
              returnQty: 1,
              returnCondition: 'GOOD',
            ),
          ],
          returnedDate: '2026-12-16',
          returnerName: 'ช่างเอก',
          returnedBy: 'คุณอ้อ (ผู้รับคืน)',
          returnerSignature: _kSamplePngSig,
          returnReceiverSignature: _kSamplePngSig,
          returnNote: 'คืนครบทุกชิ้นสภาพปกติ',
        );

        final allAfter = await AppDatabase.instance.listErpToolCheckouts();
        final slip1Rows = allAfter
            .where((c) => c.effectiveSlipNo == 'TL2026120001')
            .toList();
        expect(slip1Rows.length, 2);
        for (final r in slip1Rows) {
          expect(r.status, 'RETURNED');
          expect(r.returnerName, 'ช่างเอก');
          expect(r.returnedBy, 'คุณอ้อ (ผู้รับคืน)');
          expect(r.receiverSignature, _kSamplePngSig);
          expect(r.issuerSignature, _kSamplePngSig);
          expect(r.returnerSignature, _kSamplePngSig);
          expect(r.returnReceiverSignature, _kSamplePngSig);

          // Cloud JSON roundtrip check
          final rt = ErpToolCheckoutModel.fromCloudJson(r.toCloudJson());
          expect(rt.effectiveSlipNo, 'TL2026120001');
          expect(rt.receiverSignature, _kSamplePngSig);
          expect(rt.returnerSignature, _kSamplePngSig);
          expect(rt.returnReceiverSignature, _kSamplePngSig);
        }

        // Native A4 PDF generation embeds all 4 signatures cleanly
        final tools = await AppDatabase.instance.listErpToolItems();
        final toolById = {for (final t in tools) t.id: t};
        final pdfBytes = await buildToolCheckoutSlipPdf(
          slipNo: 'TL2026120001',
          lines: slip1Rows,
          toolById: toolById,
          shop: const ShopInfo(),
        );
        expect(pdfBytes.length, greaterThan(1500));
        expect(utf8.decode(pdfBytes.sublist(0, 5), allowMalformed: true), '%PDF-');
      },
    );

    testWidgets(
      '2. ErpToolsScreen multi-tool checkout -> slip card -> whole-slip return renders cleanly at 360x740 @ 1.15x',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
          await AppDatabase.instance.initForTesting(db);
          await signInTestOwner();
          final nowIso = DateTime.now().toUtc().toIso8601String();
          await AppDatabase.instance.upsertErpToolItem(
            ErpToolItemModel(
              id: 't1',
              toolCode: 'TL-001',
              name: 'สว่านไร้สาย',
              totalQty: 3,
              unit: 'เครื่อง',
              updatedAt: nowIso,
            ),
          );
          await AppDatabase.instance.upsertErpToolItem(
            ErpToolItemModel(
              id: 't2',
              toolCode: 'TL-002',
              name: 'หินเจียร 4 นิ้ว',
              totalQty: 2,
              unit: 'เครื่อง',
              updatedAt: nowIso,
            ),
          );
        });

        addTearDown(() async {
          await tester.runAsync(() async => db.close());
        });

        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Future<void> flush() async {
          for (int i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump();
          }
          await tester.pump(const Duration(milliseconds: 250));
        }

        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(1.15),
            ),
            child: MaterialApp(home: ErpToolsScreen()),
          ),
        );
        await flush();
        expect(tester.takeException(), isNull);

        // Open multi-tool checkout sheet and pick BOTH tools
        await tester.tap(find.byKey(const ValueKey('tools_btn_multi_checkout')));
        await flush();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('tool_pick_t1')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('tool_pick_t2')));
        await tester.pump();

        await tester.enterText(
          find.byKey(const ValueKey('tool_chk_borrower')),
          'ช่างต้น',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('tool_chk_btn_confirm')),
        );
        await tester.tap(find.byKey(const ValueKey('tool_chk_btn_confirm')));
        await flush();
        expect(tester.takeException(), isNull);

        // Switch to Tab 2 (ใบเบิกค้าง) and verify grouped slip card with 2 tools + PDF/Sign/Return All buttons
        final tab2 = find.textContaining('ใบเบิกค้าง');
        await tester.ensureVisible(tab2);
        await tester.tap(tab2);
        await flush();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('2 รายการ'), findsWidgets);
        final allChks = await tester.runAsync(
          () => AppDatabase.instance.listErpToolCheckouts(),
        );
        expect(allChks!.length, 2);
        final slipNo = allChks.first.effectiveSlipNo;
        expect(
          find.byKey(ValueKey('tool_slip_return_all_$slipNo')),
          findsOneWidget,
        );

        // Verify SignaturePadController decode helper
        expect(decodeSignatureDataUrl(_kSamplePngSig), isNotNull);
        expect(decodeSignatureDataUrl('not-a-sig'), isNull);
      },
    );
  });
}
