import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/erp_tools_screen.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'package:toolkit_app/widgets/signature_pad_widget.dart';
import 'test_auth_helper.dart';

const String _kSampleToolPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

class _RecordingTransport implements CloudHttpTransport {
  final Future<CloudHttpResponse> Function(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String>? headers,
  ) handler;

  _RecordingTransport(this.handler);

  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) =>
      handler(uri, body, headers);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('v0.3.32 Customer Fixes (Pricing Bounce, Sync Timeout, Photo Zoom, Signature Lock)', () {
    testWidgets(
      '1. ProjectPricingScreen keeps PricingWorkspaceWidget mounted & focused when keyboard opens (no white-flash bounce)',
      (tester) async {
        late Database db;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          await AppDatabase.instance.initForTesting(db);
          await SeedRepository.instance.ensureLoaded();
          await signInTestOwner();
        });
        addTearDown(() async {
          await tester.runAsync(() async {
            await db.close();
          });
        });

        final proj = SavedProject(
          id: 77,
          name: 'บ้านตัวอย่าง ทดสอบค่าแรง',
          note: '',
          createdAt: DateTime(2026, 12, 16),
          updatedAt: DateTime(2026, 12, 16),
          items: [
            SavedProjectItem(
              id: 1,
              projectId: 77,
              sortIndex: 0,
              brandTitle: 'ALUMET',
              priceBrandKey: 'ALUMET',
              systemTitle: 'บานเลื่อน',
              patternId: 'c2_alu_s2_card',
              patternTitle: 'บานเลื่อน 2 บาน',
              sizeRows: const [SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 2)],
              evaluatedSets: const [
                EvaluatedSetResult(
                  setIndex: 1,
                  sizeRow: SizeRowInput(widthMm: 2000, heightMm: 2000, qty: 2),
                  cuts: [
                    EvaluatedCutItem(
                      section: 'เฟรม',
                      code: 'AP-01',
                      name: 'เฟรมบน',
                      stockMm: 6400,
                      isSiteMeasured: false,
                      lengthMm: 2000,
                      qtyPerSet: 1,
                      totalQty: 2,
                      angle: '90°',
                    ),
                  ],
                  glasses: [],
                ),
              ],
              hardware: const [],
              selectedOptions: const {},
            ),
          ],
        );

        final insetNotifier = ValueNotifier<double>(0.0);
        addTearDown(insetNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<double>(
              valueListenable: insetNotifier,
              builder: (context, bottomInset, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  viewInsets: EdgeInsets.only(bottom: bottomInset),
                ),
                child: child!,
              ),
              child: ProjectPricingScreen(project: proj),
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pumpAndSettle();

        // Capture exact State instance of PricingWorkspaceWidget BEFORE keyboard opens
        final wsFinder = find.byType(PricingWorkspaceWidget);
        expect(wsFinder, findsOneWidget);
        final stateBefore = tester.state(wsFinder);

        // Scroll labor rate field into view inside the pricing ListView and tap it
        final laborField = find.byKey(const ValueKey('pricing_labor_rate_field'));
        await tester.dragUntilVisible(
          laborField,
          find.byType(ListView).first,
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        await tester.tap(laborField);
        await tester.pump();

        // Simulate Android raising the soft keyboard (viewInsets.bottom: 0 -> 300)
        insetNotifier.value = 300.0;
        await tester.pump();

        // PricingWorkspaceWidget MUST NOT be destroyed/remounted (no white loading flash!)
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(identical(tester.state(wsFinder), stateBefore), isTrue);

        // Typing custom labor rate must stick without bouncing back
        await tester.enterText(laborField, '750');
        await tester.pump();
        expect(find.text('750'), findsOneWidget);

        // Simulate dismissing keyboard (viewInsets.bottom: 300 -> 0)
        insetNotifier.value = 0.0;
        await tester.pumpAndSettle();
        expect(identical(tester.state(wsFinder), stateBefore), isTrue);
        expect(find.text('750'), findsOneWidget);
      },
    );

    test(
      '2. forceFullPull NEVER re-pushes already-synced cached price/formula overrides and splits 20 pending tools into <= 8-item chunks',
      () async {
        final db = await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        final prevTransport = CloudSyncService.instance.transport;
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await db.close();
        });
        await AppDatabase.instance.initForTesting(db);
        await signInTestOwner();

        // Seed 50 synced (non-dirty) cached price overrides as if pulled from cloud earlier
        for (int i = 0; i < 50; i++) {
          await AppDatabase.instance.upsertCustomPrice(
            CustomPriceOverride(
              skuKey: 'ORM|P-$i|1.2 มม.|อบดำ (8816)',
              brand: 'ORM',
              code: 'P-$i',
              name: 'เส้นทดสอบ $i',
              thickness: '1.2 มม.',
              color: 'อบดำ (8816)',
              stockM: 6.4,
              pricePerBar: 450 + i.toDouble(),
            ),
            markDirty: false,
          );
        }
        await AppDatabase.instance.clearDirtyPriceKeys();

        // Seed 20 pending local tools (simulating customer's tablet with 20+ tools)
        final createdIds = <String>[];
        for (int i = 1; i <= 20; i++) {
          final t = await AppDatabase.instance.saveLocalToolItem(
            toolCode: 'TOOL-${i.toString().padLeft(3, '0')}',
            name: 'เครื่องมือทดสอบ $i',
            imageUrl: _kSampleToolPng,
          );
          createdIds.add(t.id);
        }

        final pushToolChunkSizes = <int>[];
        int pushedPriceCount = 0;
        int pushedFormulaCount = 0;
        String? pullSinceReceived = 'NOT_CALLED';

        CloudSyncService.instance.transport = _RecordingTransport((uri, body, _) async {
          final isPushOnly = body['pushOnly'] == true;
          final muts = (body['mutations'] as Map?) ?? const {};
          final prices = (muts['priceOverrides'] as List?) ?? const [];
          final formulas = (muts['formulaOverrides'] as List?) ?? const [];
          final tools = (muts['toolItems'] as List?) ?? const [];
          pushedPriceCount += prices.length;
          pushedFormulaCount += formulas.length;
          final toolIds = tools
              .whereType<Map>()
              .map((m) => (m['id'] ?? '').toString())
              .where((s) => s.isNotEmpty)
              .toList();
          if (toolIds.isNotEmpty) {
            pushToolChunkSizes.add(toolIds.length);
          }
          if (!isPushOnly) {
            pullSinceReceived = body['since'] as String?;
          }
          return CloudHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'ok': true,
              'pushOnly': isPushOnly,
              'serverTime': DateTime.now().toUtc().toIso8601String(),
              'snapshotAt': DateTime.now().toUtc().toIso8601String(),
              'hasMore': false,
              'nextCursor': null,
              'nextToolCursor': null,
              'appliedToolItemIds': toolIds,
              if (!isPushOnly)
                'delta': {
                  'projects': [],
                  'toolItems': [],
                  'toolCheckouts': [],
                },
            }),
          );
        });

        final res = await CloudSyncService.instance.syncNow(forceFullPull: true);
        expect(res.ok, isTrue);

        // ZERO unmodified cached prices/formulas should be re-uploaded!
        expect(pushedPriceCount, 0);
        expect(pushedFormulaCount, 0);

        // 20 tools MUST be chunked into 8 + 8 + 4 (each <= 8 tools!)
        expect(pushToolChunkSizes, [8, 8, 4]);

        // Pull request MUST still ask server with since: null (full pull!)
        expect(pullSinceReceived, isNull);

        // All 20 local tools are now marked synced
        expect(await AppDatabase.instance.countPendingToolSyncItems(), 0);
        expect(createdIds.length, 20);
      },
    );

    testWidgets(
      '3. Tapping tool photo zooms in both Tool List and Multi-Checkout modal without toggling selection',
      (tester) async {
        late Database db;
        final prevTransport = CloudSyncService.instance.transport;
        late String toolId;
        await tester.runAsync(() async {
          db = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          await AppDatabase.instance.initForTesting(db);
          // Sign in as OWNER with no-op transport so Multi-Checkout modal is
          // accessible (Technician Mode is read-only for tool checkouts since v0.3.35).
          CloudSyncService.instance.transport = _RecordingTransport(
            (_, _, _) async => const CloudHttpResponse(
              statusCode: 200,
              body: '{"ok":true,"serverTime":"2026-12-18T00:00:00Z","delta":{}}',
            ),
          );
          await signInTestOwner();
          final t1 = await AppDatabase.instance.saveLocalToolItem(
            toolCode: 'TOOL-006',
            name: 'ปืนยิงกาว',
            category: 'อื่นๆ',
            totalQty: 2,
            imageUrl: _kSampleToolPng,
          );
          toolId = t1.id;
        });
        addTearDown(() async {
          CloudSyncService.instance.transport = prevTransport;
          await tester.runAsync(() async {
            await db.close();
          });
        });

        await tester.pumpWidget(const MaterialApp(home: ErpToolsScreen()));
        for (int i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 200));

        // 1) Tap thumbnail on main tool card -> opens zoom dialog
        final listThumb = find.byKey(ValueKey('tool_list_thumb_zoom_$toolId'));
        expect(listThumb, findsOneWidget);
        await tester.tap(listThumb);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('alupro_image_zoom_dialog')), findsOneWidget);
        expect(find.text('TOOL-006 · ปืนยิงกาว'), findsOneWidget);

        // Close zoom dialog
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('alupro_image_zoom_dialog')), findsNothing);

        // 2) Open Multi-Item Checkout sheet
        await tester.tap(find.byTooltip('ออกใบเบิกหลายรายการ'));
        await tester.pumpAndSettle();
        expect(find.textContaining('เลือก 0 รายการ'), findsOneWidget);

        // Tap thumbnail inside multi-checkout -> opens zoom dialog & does NOT check the box!
        final pickThumb = find.byKey(ValueKey('tool_pick_thumb_zoom_$toolId'));
        expect(pickThumb, findsOneWidget);
        await tester.tap(pickThumb);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('alupro_image_zoom_dialog')), findsOneWidget);

        // Close zoom dialog -> still 0 selected
        await tester.tap(find.byKey(const ValueKey('zoom_dialog_btn_close')));
        await tester.pumpAndSettle();
        expect(find.textContaining('เลือก 0 รายการ'), findsOneWidget);

        // Tap row label -> selects tool cleanly (1 selected)
        await tester.tap(find.byKey(ValueKey('tool_pick_$toolId')));
        await tester.pumpAndSettle();
        expect(find.textContaining('เลือก 1 รายการ'), findsOneWidget);
      },
    );

    testWidgets(
      '4. SignaturePadWidget locks parent scroll during vertical stylus & finger strokes and supports expanded full-screen signing',
      (tester) async {
        final scrollCtrl = ScrollController();
        final sigCtrl = SignaturePadController();
        addTearDown(() {
          scrollCtrl.dispose();
          sigCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollCtrl,
                child: Column(
                  children: [
                    const SizedBox(height: 160),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: SignaturePadWidget(
                        key: const ValueKey('test_sig_pad'),
                        label: 'ลายเซ็นผู้คืนของ',
                        controller: sigCtrl,
                        height: 140,
                      ),
                    ),
                    const SizedBox(height: 1200),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final padCenter = tester.getCenter(find.byKey(const ValueKey('test_sig_pad')));

        // 1) Simulate vertical S-Pen (stylus) stroke inside signature pad
        final stylus = await tester.startGesture(
          padCenter + const Offset(-20, 30),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveBy(const Offset(10, -70));
        await stylus.moveBy(const Offset(25, 65));
        await stylus.up();
        await tester.pump();

        expect(scrollCtrl.offset, 0.0);
        expect(sigCtrl.hasDrawing, isTrue);

        // 2) Simulate vertical finger (touch) stroke inside signature pad
        final finger = await tester.startGesture(
          padCenter + const Offset(20, 30),
          kind: PointerDeviceKind.touch,
        );
        await finger.moveBy(const Offset(0, -80));
        await finger.up();
        await tester.pump();

        expect(scrollCtrl.offset, 0.0);

        // 3) Open expanded full-screen signing dialog, draw, and save back
        await tester.tap(find.text('ขยายเซ็น'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('signature_expanded_dialog')), findsOneWidget);

        final expPadCenter =
            tester.getCenter(find.byKey(const ValueKey('signature_expanded_pad')));
        final expGesture = await tester.startGesture(
          expPadCenter + const Offset(-30, 10),
          kind: PointerDeviceKind.stylus,
        );
        await expGesture.moveBy(const Offset(60, -25));
        await expGesture.up();
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('signature_expanded_btn_done')));
        await tester.pumpAndSettle();

        expect(sigCtrl.hasAnySignature, isTrue);
        final exported = await tester.runAsync(() => sigCtrl.exportDataUrl());
        expect(exported, startsWith('data:image/png;base64,'));
      },
    );
  });
}
