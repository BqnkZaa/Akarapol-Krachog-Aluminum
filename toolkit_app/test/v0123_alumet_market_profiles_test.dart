import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/pricing_engine.dart';
import 'package:toolkit_app/screens/result_and_pricing_screens.dart';
import 'test_auth_helper.dart';

const _expected109NewCodes = <String>[
  // Sliding (35)
  '259', '4001', '4002', '4003', '4010', '4394', '4484', '4800', '4799',
  '4112', '4869', '4870', '4871', '4872', '4004', '4005', '4006', '020070',
  '020071', '020072', '14008', '14009', '14010', '020043', '020052', '13001',
  '4013', '4014', '4015', '4018', '020234', '14003', '14004', '14005', '14007',
  // Casement & Awning (14)
  '2001', '5080', '5076', '5005', 'AL261', '5025', 'AL262', '030131',
  '030064', '5008', '5009', '5499', '9296', '9295',
  // Shop Front & Fixed Glazing (46)
  '3012', '3013', '3014', '3015', '3016', '3017', '3018', '3019', '3058',
  '3063', '3064', '3116', '3001', '3002', '3003', '3004', '3005', '3006',
  '3067', '3026', '3027', '3020', '3030', '3031', '3032', '020292', '020291',
  '3325', '3047', '3062', 'A10260', 'A10259', 'A10258', 'A10262', '010040',
  '010041', '010042', '010043', '010127', '010126', '010125', '010128',
  '3344', '3060', '3061', '4024',
  // Open Door (14)
  '2003', '3097', '3174', '010076', '3185', '3092', '3094', '3096', '3093',
  '010013', '020143', '3095', '3545', '3546',
];

const _excludedBigFrameCodes = <String>[
  '14091', '4051', '4052', '4053', '4054', '4055', '4056', '4057', '4058',
  '4059', '4060', '020099', '020132', '020133', '020134', '020135',
  '020562', '020563', '020564',
];

const _existing12MarketCodes = <String>[
  '2005', '2006', '2044', '4011', '4012', '4016', '4017',
  '030065', '010009', '010010', '010129', 'A10261',
];

const _requested4Colors = <String>{
  'อบขาว (8911)',
  'อบดำ (8816)',
  'เทาซาฮาร่า (8820)',
  'ลายไม้สักน้ำตาล (15656)',
};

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

  group('v0.1.23 ALUMET Standard Market 109 Profiles (4 Colors + CAD Thumbnails)', () {
    test('All 109 new ALUMET market codes exist across exact 4 colors with CAD PNGs; 12 existing preserved; 0 Big Frame codes', () {
      expect(_expected109NewCodes.length, 109);
      final alu = SeedRepository.instance.allCatalogPrices
          .where((p) => p.brand == 'ALUMET')
          .toList();

      // Verify 27 ALUMET colors preserved strictly
      final aluColors = alu.map((p) => p.color).toSet();
      expect(aluColors.length, 27);

      // Verify Big Frame excluded per customer ("บิ๊กเฟรมไม่ต้องครับ")
      final allAluCodes = alu.map((p) => p.code).toSet();
      for (final bf in _excludedBigFrameCodes) {
        expect(allAluCodes.contains(bf), isFalse,
            reason: 'Big Frame $bf should NOT be imported');
      }

      // Verify 12 existing ALUMET market codes untouched (all 27 colors intact)
      for (final ex in _existing12MarketCodes) {
        final rows = alu.where((p) => p.code == ex).toList();
        expect(rows.length, 27,
            reason: 'Existing ALUMET code $ex must remain untouched (27 colors)');
      }

      // Verify all 109 new codes
      int totalNewSkus = 0;
      for (final code in _expected109NewCodes) {
        final rows = alu.where((p) => p.code == code).toList();
        expect(rows, isNotEmpty, reason: 'Missing new ALUMET market code $code');
        final colors = rows.map((r) => r.color).toSet();
        expect(colors, equals(_requested4Colors),
            reason: '$code must have ONLY the 4 requested colors');
        final thicks = rows.map((r) => r.thickness).toSet();
        expect(rows.length, thicks.length * 4,
            reason: '$code must have 4 color rows per thickness');
        for (final r in rows) {
          expect(r.factoryPrice, greaterThan(0));
          expect(r.isEstimated, isTrue);
          expect(r.stockM, anyOf(6.0, 6.1, 6.4));
        }
        totalNewSkus += rows.length;

        // Verify real CAD thumbnail exists on disk via AluproImageRegistry
        final assetPath = AluproImageRegistry.instance.resolveProfileAsset(
          code: code,
          brandKey: 'ALUMET',
        );
        expect(assetPath, isNotNull,
            reason: 'CAD thumbnail missing from registry for ALUMET $code');
        expect(File(assetPath!).existsSync(), isTrue,
            reason: 'CAD thumbnail file missing on disk: $assetPath');
      }
      expect(totalNewSkus, 724);
      expect(allAluCodes.length, 312); // 203 previous + 109 new
    });

    test('PricingEngine.matchSku resolves multi-thickness & wood-family fallback cleanly on new ALUMET market codes', () {
      final catalog = SeedRepository.instance.allCatalogPrices;

      // Exact thickness match (4001: 1.0 vs 1.5 mm)
      final s4001_10 = PricingEngine.matchSku(
        brand: 'ALUMET',
        code: '4001',
        selectedThickness: '1.0 มม.',
        selectedColor: 'อบขาว (8911)',
        catalog: catalog,
        overrides: const {},
      );
      final s4001_15 = PricingEngine.matchSku(
        brand: 'ALUMET',
        code: '4001',
        selectedThickness: '1.5 มม.',
        selectedColor: 'อบดำ (8816)',
        catalog: catalog,
        overrides: const {},
      );
      expect(s4001_10?.factoryPrice, 1275);
      expect(s4001_15?.factoryPrice, 1680);

      // Wood family fallback: choosing ลายไม้วอลนัท (15659) or ลายไม้มูจิ (15622) matches ลายไม้สักน้ำตาล (15656)
      final s3012WoodWalnut = PricingEngine.matchSku(
        brand: 'ALUMET',
        code: '3012',
        selectedThickness: '1.2 มม.',
        selectedColor: 'ลายไม้วอลนัท (15659)',
        catalog: catalog,
        overrides: const {},
      );
      expect(s3012WoodWalnut, isNotNull);
      expect(s3012WoodWalnut!.color, 'ลายไม้สักน้ำตาล (15656)');
      expect(s3012WoodWalnut.factoryPrice, 2633); // 6.60kg * 300 = 1980 -> * 1.33 = 2633

      // Sahara grey match on Open Door 3092 (1.4 mm)
      final s3092Sahara = PricingEngine.matchSku(
        brand: 'ALUMET',
        code: '3092',
        selectedThickness: '1.4 มม.',
        selectedColor: 'เทาซาฮาร่า (8820)',
        catalog: catalog,
        overrides: const {},
      );
      expect(s3092Sahara, isNotNull);
      expect(s3092Sahara!.factoryPrice, 1860);
    });

    testWidgets('CustomPriceScreen finds new ALUMET market profiles (4001 & 3012) across exact 4 colors', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Sarabun'),
          home: const CustomPriceScreen(initialTabIndex: 0),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      // Select ALUMET in brand filter dropdown, then search for 4001
      await tester.tap(find.text('ผู้ผลิต: ทั้งหมด'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ผู้ผลิต: ALUMET').last);
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, '4001');
      await tester.pumpAndSettle();

      expect(find.text('ALUMET · 4001'), findsWidgets);
      expect(find.textContaining('เฟรมบน บานเลื่อน'), findsWidgets);
      expect(find.textContaining('อบขาว (8911)'), findsWidgets);
      expect(find.textContaining('อบดำ (8816)'), findsWidgets);
      expect(find.textContaining('เทาซาฮาร่า (8820)'), findsWidgets);
      expect(find.textContaining('ลายไม้สักน้ำตาล (15656)'), findsWidgets);
    });
  });
}
