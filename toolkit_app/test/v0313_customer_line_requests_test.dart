import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/bin_packer.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/alupro_thumbnail_widgets.dart';
import 'package:toolkit_app/screens/catalog_and_input_screens.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'test_auth_helper.dart';

PatternCardDef _findPattern(String id) {
  for (final cat in CatalogDefinitions.categories) {
    final allSystems = [
      ...cat.directSystems,
      ...cat.brands.expand((b) => b.systems),
    ];
    for (final s in allSystems) {
      for (final p in [...s.patterns, ...s.subTabs.expand((t) => t.patterns)]) {
        if (p.id == id) return p;
      }
    }
  }
  throw StateError('Pattern not found: $id');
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
    AluproImageRegistry.instance.syncHardwareCatalogImages(
      SeedRepository.instance.visibleHardwareRates,
    );
  });

  Future<Database> freshDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.setCloudSessionExpired(false);
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  group('v0.3.13 Customer LINE Requests — Frameless 0-Aluminum Lights, Studio Hardware Photos & Multi-Select Pickers', () {
    test(
      'Request #3 (07:00 Video): VVP Shower 2-bay (c5_vvp_shw_03) + Left Supplemental Light produces 0 aluminum bars by default',
      () {
        final vvpShower2 = _findPattern('c5_vvp_shw_03');
        const row = SizeRowInput(
          widthMm: 1200,
          heightMm: 2000,
          qty: 1,
          leftSideWidthMm: 400,
          leftSideCols: 1,
        );

        final out = ParametricSystemResolver.calculate(
          brandTitle: 'VVP',
          priceBrandKey: 'VVP',
          systemTitle: 'ชุดชาวเวอร์ (ฉากกั้นอาบน้ำ · 4 แบบ)',
          pattern: vvpShower2,
          selectedOptions: const {'u_channel': 'clamps'},
          sizeRows: const [row],
        );

        final set1 = out.sets.first;
        expect(
          set1.cuts,
          isEmpty,
          reason: 'Frameless VVP shower + supplemental light must have 0 aluminum cuts by default',
        );

        final barGroups = BinPacker.packSingleCalculation(
          brandKey: 'VVP',
          sets: out.sets,
        );
        expect(barGroups, isEmpty);

        // Door glass + Fixed glass + Left supplemental frameless glass = 3 items
        expect(set1.glasses.length, 3);
        final suppGlass = set1.glasses.last;
        expect(suppGlass.name, contains('กระจกช่องแสงซ้าย'));
        expect(suppGlass.name, contains('บานเปลือย'));
        expect(suppGlass.widthMm, closeTo(396.0, 0.1));
        expect(suppGlass.heightMm, closeTo(1996.0, 0.1));
        expect(suppGlass.totalPanels, 1);

        // Explicit framed choice ('MARKET') still works when chosen by user
        final framedOut = ParametricSystemResolver.calculate(
          brandTitle: 'VVP',
          priceBrandKey: 'VVP',
          systemTitle: 'ชุดชาวเวอร์ (ฉากกั้นอาบน้ำ · 4 แบบ)',
          pattern: vvpShower2,
          selectedOptions: const {
            'u_channel': 'clamps',
            'supp_light_brand': 'MARKET',
          },
          sizeRows: const [row],
        );
        expect(framedOut.sets.first.cuts, isNotEmpty);
        expect(
          framedOut.sets.first.cuts.every((c) => c.brandOverride == 'MARKET'),
          isTrue,
        );
      },
    );

    test(
      'Request #3b: Multi-bay frameless supplemental lights (left 2 cols + top transom) divide glass cleanly with 0 aluminum',
      () {
        final rpDoor = _findPattern('c5_rp_fl_02');
        const row = SizeRowInput(
          widthMm: 1600,
          heightMm: 2100,
          qty: 2,
          leftSideWidthMm: 800,
          leftSideCols: 2,
          topTransomHeightMm: 500,
          topTransomCols: 1,
          topTransomFullWidth: false,
        );

        final out = ParametricSystemResolver.calculate(
          brandTitle: 'RP Steel Glass',
          priceBrandKey: 'RP',
          systemTitle: 'ชุดบานเปลือย',
          pattern: rpDoor,
          selectedOptions: const {},
          sizeRows: const [row],
        );

        expect(out.sets.first.cuts, isEmpty);
        final leftGlass = out.sets.first.glasses.firstWhere(
          (g) => g.name.contains('ช่องแสงซ้าย'),
        );
        expect(leftGlass.widthMm, closeTo(396.0, 0.1)); // (800 / 2) - 4
        expect(leftGlass.totalPanels, 4); // 2 cols * qty 2
      },
    );

    testWidgets(
      'Request #3 UI: SizeAndSpecInputScreen defaults VVP shower supplemental lights to FRAMELESS (0 aluminum) with zero overflow on 360dp',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final vvpShower2 = _findPattern('c5_vvp_shw_03');
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: SizeAndSpecInputScreen(
              brandTitle: 'VVP',
              priceBrandKey: 'VVP',
              systemTitle: 'ชุดชาวเวอร์ (ฉากกั้นอาบน้ำ · 4 แบบ)',
              pattern: vvpShower2,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        final toggle = find.byKey(const ValueKey('switch_supplemental_lights'));
        await tester.scrollUntilVisible(
          toggle,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        // Scroll slightly further so the SwitchListTile sits above the sticky bottom action bar
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 250));

        final framelessChipFinder =
            find.byKey(const ValueKey('supp_brand_FRAMELESS'));
        expect(framelessChipFinder, findsOneWidget);
        final framelessChip = tester.widget<ChoiceChip>(framelessChipFinder);
        expect(framelessChip.selected, isTrue);

        expect(find.byKey(const ValueKey('supp_brand_MARKET')), findsOneWidget);
        expect(find.byKey(const ValueKey('supp_brand_ALUMET')), findsOneWidget);
        expect(find.byKey(const ValueKey('supp_brand_ALUFRAME')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'Request #1 Model: CutPieceSpec & HardwareItemSpec round-trip optional custom imageUrl cleanly',
      () {
        const hwPlain = HardwareItemSpec(
          code: 'ACF-EUCA056',
          name: 'แขนค้ำบานกระทุ้ง 12"',
          qtyText: '1 คู่',
        );
        expect(hwPlain.toJson().containsKey('imageUrl'), isFalse);

        const customDataUrl =
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
        const hwWithImg = HardwareItemSpec(
          code: 'CUST-HW-01',
          name: 'มือจับสั่งพิเศษ',
          qtyText: '2 ชิ้น',
          imageUrl: customDataUrl,
        );
        final parsedHw = HardwareItemSpec.fromJson(hwWithImg.toJson());
        expect(parsedHw.imageUrl, customDataUrl);

        const cutWithImg = CutPieceSpec(
          section: 'กรอบบาน',
          code: 'CUST-101',
          name: 'เสาตั้งพิเศษ',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '90° / 90°',
          formula: 'H - 50',
          imageUrl: '/assets/profiles/ss_x219.png',
        );
        final parsedCut = CutPieceSpec.fromJson(cutWithImg.toJson());
        expect(parsedCut.imageUrl, '/assets/profiles/ss_x219.png');
      },
    );

    testWidgets(
      'Requests #1 & #2 UI (APK Studio): FormulaOverrideEditorScreen & CustomSystemEditorScreen display hardware thumbnails and batch-add multiple items via multi-select catalog picker',
      (tester) async {
        final db = await tester.runAsync(() async {
          final d = await freshDb();
          await signInTestOwner();
          return d;
        });

        await tester.binding.setSurfaceSize(const Size(900, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final afCase = _findPattern('c3_af_w1_card');
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: FormulaOverrideEditorScreen(
              brandTitle: 'ALUFRAME',
              priceBrandKey: 'ALUFRAME',
              systemTitle: 'ชุดยูโร ไพร์ม',
              pattern: afCase,
              selectedOptions: const {},
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        // 1. Open Multi-Select Profile Catalog Picker ("เลือกจากคลัง" on Section 1 at top)
        final pickProfileBtn =
            find.byKey(const ValueKey('btn_override_pick_profile'));
        await tester.ensureVisible(pickProfileBtn);
        await tester.pumpAndSettle();
        await tester.tap(pickProfileBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('เลือกหน้าตัดอลูมิเนียม (ติ๊กได้หลายรายการ)'),
          findsOneWidget,
        );
        await tester.tap(
          find.byIcon(Icons.check_box_outline_blank_rounded).at(0),
        );
        await tester.pump();
        await tester.tap(
          find.byIcon(Icons.check_box_outline_blank_rounded).at(0),
        );
        await tester.pump();
        expect(find.text('เลือกไว้ 2 รหัสเส้น'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('btn_confirm_multi_profiles')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('เพิ่มรหัสเส้นที่เลือก 2 รายการ'),
          findsOneWidget,
        );

        // 2. Scroll down and verify hardware thumbnail widget renders on existing hardware rows
        final hwThumb0 = find.byKey(const ValueKey('override_hw_thumb_0'));
        await tester.scrollUntilVisible(
          hwThumb0,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        expect(hwThumb0, findsOneWidget);
        expect(tester.widget<AluproThumbnail>(hwThumb0).assetPath, isNotEmpty);

        // Now verify Multi-Select Hardware Catalog Picker in CustomSystemEditorScreen too
        await tester.pumpWidget(
          const MaterialApp(
            home: CustomSystemEditorScreen(defaultCategoryId: 'cat2_pattana'),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        final multiHwBtn =
            find.byKey(const ValueKey('btn_custom_pick_multi_hw'));
        await tester.scrollUntilVisible(
          multiHwBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
        await tester.pumpAndSettle();
        await tester.tap(multiHwBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('เลือกอุปกรณ์จากคลัง (ติ๊กได้หลายรายการ)'),
          findsOneWidget,
        );

        // Tick 2 hardware items in one go without closing after the first tap!
        await tester.tap(
          find.byIcon(Icons.check_box_outline_blank_rounded).at(0),
        );
        await tester.pump();
        await tester.tap(
          find.byIcon(Icons.check_box_outline_blank_rounded).at(0),
        );
        await tester.pump();

        expect(find.text('เลือกไว้ 2 รายการอุปกรณ์'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('btn_confirm_multi_hw')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('เพิ่มอุปกรณ์ที่เลือก 2 รายการ'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.runAsync(() async {
          await db?.close();
        });
      },
    );
  });
}
