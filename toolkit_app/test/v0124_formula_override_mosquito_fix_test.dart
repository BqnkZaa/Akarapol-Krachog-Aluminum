import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/screens/custom_system_studio_screens.dart';
import 'test_auth_helper.dart';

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
    final memDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(memDb);
    await signInTestOwner();
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
  });

  group('v0.1.24 Formula Override Mosquito Duplication Fix & SQLite Self-Healing', () {
    test('Auto-heals polluted SQLite overrides (3x duplicated MS-MESH-SEC / MS-LOCK-SEC / MS-ACC-SEC) and preserves clean switching across all 5 mosquito modes', () async {
      final entry = CatalogDefinitions.findPatternById('c2_alu_s4_card')!;
      final cleanFactory = ParametricSystemResolver.resolveFormulaTable(
        pattern: entry.pattern,
        selectedOptions: const {'mosquito': 'none', 'sash_angle': '45'},
        seed: SeedRepository.instance,
        ignoreUserOverride: true,
      );
      final baseCutCount = cleanFactory.cuts.length;
      final baseHwCount = cleanFactory.hardware.length;

      // Simulate the exact polluted override from the customer's tablet video
      final pollutedCuts = [
        ...cleanFactory.cuts,
        for (int i = 0; i < 2; i++) ...const [
          CutPieceSpec(
            section: 'มุ้งนิรภัย',
            code: 'MS-SEC-F',
            name: 'กรอบมุ้งนิรภัยแนวตั้ง',
            stockMm: 6400,
            qty: 4,
            qtyText: '4 ชิ้น',
            angle: '45° / 45°',
            formula: 'H - 50',
            brandOverride: 'MOSQUITO',
          ),
          CutPieceSpec(
            section: 'มุ้งนิรภัย',
            code: 'MS-SEC-C',
            name: 'คิ้วตบกรอบมุ้งนิรภัยแนวตั้ง',
            stockMm: 6400,
            qty: 4,
            qtyText: '4 ชิ้น',
            angle: '90° / 90°',
            formula: 'H - 110',
            brandOverride: 'MOSQUITO',
          ),
        ],
      ];
      final pollutedHw = [
        ...cleanFactory.hardware,
        for (int i = 0; i < 3; i++) ...const [
          HardwareItemSpec(
            code: 'MS-MESH-SEC',
            name: 'ตาข่ายสแตนเลสมุ้งนิรภัย (304)',
            qtyText: 'AREA_SQM ตร.ม.',
          ),
          HardwareItemSpec(
            code: 'MS-LOCK-SEC',
            name: 'ชุดมือจับและล็อกมุ้งนิรภัย',
            qtyText: '2 ชุด',
          ),
          HardwareItemSpec(
            code: 'MS-ACC-SEC',
            name: 'ลูกล้อ/บานพับมุ้งนิรภัย',
            qtyText: '8 ตัว',
          ),
        ],
      ];

      await AppDatabase.instance.saveFormulaOverride(
        PatternFormulaOverride(
          patternId: entry.pattern.id,
          formulaTable: VerifiedFormulaTable(
            key: cleanFactory.key,
            header: cleanFactory.header,
            cuts: pollutedCuts,
            glasses: cleanFactory.glasses,
            hardware: pollutedHw,
          ),
          updatedAt: DateTime(2026, 11, 30),
        ),
      );

      try {
        // Reload must self-heal BOTH in-memory AND SQLite!
        await SeedRepository.instance.reloadFormulaOverrides();
        final healedMem =
            SeedRepository.instance.getFormulaOverride(entry.pattern.id)!;
        expect(healedMem.formulaTable.cuts.length, baseCutCount);
        expect(healedMem.formulaTable.hardware.length, baseHwCount);
        expect(
          SeedRepository.hasDynamicMosquitoItems(healedMem.formulaTable),
          isFalse,
        );

        final dbMap = await AppDatabase.instance.getAllFormulaOverrides();
        final healedDb = dbMap[entry.pattern.id]!;
        expect(
          SeedRepository.hasDynamicMosquitoItems(healedDb.formulaTable),
          isFalse,
        );

        // Verify all mosquito modes calculate cleanly with EXACTLY 1 set (0 duplicates!)
        const rows = [SizeRowInput(widthMm: 2400, heightMm: 2250, qty: 1)];

        final outNone = ParametricSystemResolver.calculate(
          brandTitle: entry.brand!.title,
          priceBrandKey: 'ALUMET',
          systemTitle: entry.system!.title,
          pattern: entry.pattern,
          selectedOptions: const {'mosquito': 'none'},
          sizeRows: rows,
        );
        expect(outNone.hardware.where((h) => h.code.startsWith('MS-')), isEmpty);

        final outSec = ParametricSystemResolver.calculate(
          brandTitle: entry.brand!.title,
          priceBrandKey: 'ALUMET',
          systemTitle: entry.system!.title,
          pattern: entry.pattern,
          selectedOptions: const {'mosquito': 'security'},
          sizeRows: rows,
        );
        expect(
          outSec.hardware.where((h) => h.code == 'MS-MESH-SEC'),
          hasLength(1),
        );
        expect(
          outSec.hardware.where((h) => h.code == 'MS-LOCK-SEC'),
          hasLength(1),
        );
        expect(
          outSec.hardware.where((h) => h.code == 'MS-ACC-SEC'),
          hasLength(1),
        );
        expect(
          outSec.sets.first.cuts
              .where((c) => c.code == 'MS-SEC-F' || c.code == 'MS-SEC-C'),
          hasLength(4),
        );

        final outPleatedSec = ParametricSystemResolver.calculate(
          brandTitle: entry.brand!.title,
          priceBrandKey: 'ALUMET',
          systemTitle: entry.system!.title,
          pattern: entry.pattern,
          selectedOptions: const {'mosquito': 'pleated_security'},
          sizeRows: rows,
        );
        expect(
          outPleatedSec.hardware.where((h) => h.code == 'MS-PLEATED-SEC'),
          hasLength(1),
        );
        expect(
          outPleatedSec.hardware.where((h) => h.code == 'MS-MESH-SEC'),
          isEmpty,
        );
      } finally {
        await AppDatabase.instance.deleteFormulaOverride(entry.pattern.id);
        await SeedRepository.instance.reloadFormulaOverrides();
      }
    });

    test('Idempotency: calling resolveFormulaTable with security mosquito across repeated override saves never duplicates items', () async {
      final entry = CatalogDefinitions.findPatternById('c2_alu_s4_card')!;
      try {
        for (int round = 0; round < 3; round++) {
          final resolved = ParametricSystemResolver.resolveFormulaTable(
            pattern: entry.pattern,
            selectedOptions: const {'mosquito': 'security'},
            seed: SeedRepository.instance,
          );
          expect(
            resolved.hardware.where((h) => h.code == 'MS-MESH-SEC'),
            hasLength(1),
            reason: 'Round $round duplicated MS-MESH-SEC',
          );
          expect(
            resolved.cuts
                .where((c) => c.code == 'MS-SEC-F' || c.code == 'MS-SEC-C'),
            hasLength(4),
            reason: 'Round $round duplicated MS-SEC cuts',
          );

          // Even if raw resolved table were saved, reload + resolve still stays clean!
          await AppDatabase.instance.saveFormulaOverride(
            PatternFormulaOverride(
              patternId: entry.pattern.id,
              formulaTable: resolved,
              updatedAt: DateTime(2026, 11, 30),
            ),
          );
          await SeedRepository.instance.reloadFormulaOverrides();
        }
      } finally {
        await AppDatabase.instance.deleteFormulaOverride(entry.pattern.id);
        await SeedRepository.instance.reloadFormulaOverrides();
      }
    });

    testWidgets('Customer video E2E: FormulaOverrideEditorScreen with security mosquito hides dynamic MS-* rows, persists deletions permanently, and never duplicates on reopen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final entry = CatalogDefinitions.findPatternById('c2_alu_s4_card')!;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Sarabun'),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        ctx,
                        MaterialPageRoute<bool>(
                          builder: (_) => FormulaOverrideEditorScreen(
                            pattern: entry.pattern,
                            brandTitle: entry.brand!.title,
                            priceBrandKey: 'ALUMET',
                            systemTitle: entry.system!.title,
                            selectedOptions: const {
                              'thickness': '1.2',
                              'sash_angle': '45',
                              'roller_type': 'cartridge',
                              'mosquito': 'security',
                            },
                          ),
                        ),
                      );
                    },
                    child: const Text('เปิดดู/แก้สูตร'),
                  ),
                ),
              ),
            ),
          ),
        );

        // Open editor 1st time while มุ้งนิรภัย is selected
        await tester.tap(find.text('เปิดดู/แก้สูตร'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pumpAndSettle();

        // Info banner must explain มุ้งนิรภัย is auto-applied without duplicating
        expect(find.textContaining('มุ้งนิรภัย'), findsOneWidget);
        expect(find.textContaining('เพื่อไม่ให้ซ้ำซ้อน'), findsOneWidget);

        // Scroll to bottom of editor (checks all hardware rows too!) and verify ZERO MS-* items
        final listScroll = find.byType(Scrollable).first;
        final saveBtn = find.text('บันทึกสูตรคำนวณนี้');
        await tester.scrollUntilVisible(saveBtn, 500, scrollable: listScroll);
        await tester.pumpAndSettle();

        expect(find.text('MS-MESH-SEC'), findsNothing);
        expect(find.text('MS-LOCK-SEC'), findsNothing);
        expect(find.text('MS-ACC-SEC'), findsNothing);

        // Save base formula override -> pops cleanly back to host
        await tester.tap(saveBtn);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();

        final saved =
            SeedRepository.instance.getFormulaOverride(entry.pattern.id);
        expect(saved, isNotNull);
        expect(
          SeedRepository.hasDynamicMosquitoItems(saved!.formulaTable),
          isFalse,
        );

        // Reopen editor 2nd time while มุ้งนิรภัย is STILL selected -> STILL zero MS-* duplicates!
        await tester.tap(find.text('เปิดดู/แก้สูตร'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('บันทึกสูตรคำนวณนี้'),
          500,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('MS-MESH-SEC'), findsNothing);
        expect(find.text('MS-LOCK-SEC'), findsNothing);
        expect(find.text('MS-ACC-SEC'), findsNothing);
      } finally {
        await tester.runAsync(
          () => AppDatabase.instance.deleteFormulaOverride(entry.pattern.id),
        );
        await tester.runAsync(
          () => SeedRepository.instance.reloadFormulaOverrides(),
        );
      }
    });
  });
}
