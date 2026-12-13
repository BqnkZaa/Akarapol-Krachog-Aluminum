import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolkit_app/data/alupro_image_registry.dart';
import 'package:toolkit_app/data/app_database.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/models/app_models.dart';
import 'package:toolkit_app/models/erp_models.dart';
import 'package:toolkit_app/pdf/erp_document_pdf.dart';
import 'package:toolkit_app/pdf/quotation_pdf.dart';
import 'package:toolkit_app/screens/projects_and_quotation_screens.dart';
import 'package:toolkit_app/services/cloud_sync_service.dart';
import 'package:toolkit_app/services/thai_tax_lookup_service.dart';

class _NoopTransport implements CloudHttpTransport {
  @override
  Future<CloudHttpResponse> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    return const CloudHttpResponse(statusCode: 200, body: '{"ok":true}');
  }
}

const Map<String, Map<String, dynamic>> _sampleDbdPayloads = {
  '0135565024403': {
    'status': {'code': '1000', 'description': 'Success'},
    'data': [
      {
        'cd:OrganizationJuristicPerson': {
          'cd:OrganizationJuristicID': '0135565024403',
          'cd:OrganizationJuristicNameTH':
              'บริษัท อัครพลกระจกอลูมิเนียม จำกัด',
          'cd:OrganizationJuristicNameEN':
              'AKARAPOL KRACHOG ALUMINUM CO., LTD.',
          'cd:OrganizationJuristicType': 'บริษัทจำกัด',
          'cd:OrganizationJuristicStatus': 'ยังดำเนินกิจการอยู่',
          'cd:OrganizationJuristicBranchName': 'สำนักงานใหญ่',
          'cd:OrganizationJuristicAddress': {
            'cr:AddressType': {
              'cd:Address': '43/19  หมู่ที่ 3',
              'cd:AddressNo': '43/19',
              'cd:Moo': '3',
              'cd:CitySubDivision': {
                'cr:CitySubDivisionCode': '13040300',
                'cr:CitySubDivisionTextTH': 'บึงกาสาม',
              },
              'cd:City': {
                'cr:CityCode': '1304',
                'cr:CityTextTH': 'หนองเสือ',
              },
              'cd:CountrySubDivision': {
                'cr:CountrySubDivisionCode': 'TH-13',
                'cr:CountrySubDivisionTextTH': 'ปทุมธานี',
              },
            },
          },
        },
      },
    ],
  },
  '0105567250958': {
    'status': {'code': '1000', 'description': 'Success'},
    'data': [
      {
        'cd:OrganizationJuristicPerson': {
          'cd:OrganizationJuristicID': '0105567250958',
          'cd:OrganizationJuristicNameTH': 'บริษัท โดรา มีเดีย จำกัด',
          'cd:OrganizationJuristicNameEN': 'DORA MEDIA CO., LTD.',
          'cd:OrganizationJuristicType': 'บริษัทจำกัด',
          'cd:OrganizationJuristicStatus': 'ยังดำเนินกิจการอยู่',
          'cd:OrganizationJuristicBranchName': 'สำนักงานใหญ่',
          'cd:OrganizationJuristicAddress': {
            'cr:AddressType': {
              'cd:Address': '48/26  ซอย รุ่งเรือง ถนนรัชดาภิเษก',
              'cd:AddressNo': '48/26',
              'cd:Soi': 'รุ่งเรือง',
              'cd:Road': 'รัชดาภิเษก',
              'cd:CitySubDivision': {
                'cr:CitySubDivisionCode': '10170400',
                'cr:CitySubDivisionTextTH': 'สามเสนนอก',
              },
              'cd:City': {
                'cr:CityCode': '1017',
                'cr:CityTextTH': 'เขตห้วยขวาง',
              },
              'cd:CountrySubDivision': {
                'cr:CountrySubDivisionCode': 'TH-10',
                'cr:CountrySubDivisionTextTH': 'กรุงเทพมหานคร',
              },
            },
          },
        },
      },
    ],
  },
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
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');
    final imgMapJson = jsonDecode(
      File('assets/data/alupro_image_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    AluproImageRegistry.instance.loadFromJson(imgMapJson);
    AluproImageRegistry.instance.syncHardwareCatalogImages(
      SeedRepository.instance.hardwareRates,
    );
  });

  tearDown(() {
    ThaiTaxLookupService.instance.httpGetOverride = null;
  });

  Future<Database> freshOwnerDb() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await AppDatabase.instance.initForTesting(db);
    await AppDatabase.instance.markPricingNoticeSeen();
    await AppDatabase.instance.setCloudSessionExpired(false);
    CloudSyncService.instance.transport = _NoopTransport();
    await AppDatabase.instance.saveCloudSession(
      const CloudSession(
        serverUrl: 'https://akarapol.test',
        token: 'owner-tok-v0324',
        userId: 'u_owner',
        email: 'admin@akkaraphon.local',
        displayName: 'เจ้าของร้าน',
        role: 'OWNER',
        canViewPayroll: true,
        expiresAt: '2099-12-31T00:00:00Z',
      ),
    );
    await CloudSyncService.instance.refreshStateFromLocal(clearError: true);
    return db;
  }

  test(
      'ThaiTaxLookupService & ThaiCustomerHeaderFormatter resolve 13-digit DBD payloads, exact 5-digit postal codes, and FlowAccount-proportioned customer headers',
      () async {
    final db = await freshOwnerDb();
    addTearDown(() => db.close());

    ThaiTaxLookupService.instance.httpGetOverride =
        (uri, {headers}) async {
      final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
      final payload = _sampleDbdPayloads[seg];
      if (payload != null) {
        return (statusCode: 200, body: jsonEncode(payload));
      }
      return (statusCode: 404, body: '{"status":{"code":"2000"}}');
    };

    // 1. Upcountry company: 0135565024403 -> Pathum Thani 12170
    final akRes =
        await ThaiTaxLookupService.instance.lookupByTaxId('01355-65024-403');
    expect(akRes.ok, isTrue);
    expect(akRes.profile!.companyName, 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด');
    expect(
      akRes.profile!.streetAddress,
      '43/19 หมู่ที่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี',
    );
    expect(akRes.profile!.postalCode, '12170');
    expect(akRes.profile!.branchName, 'สำนักงานใหญ่');

    // 2. Bangkok company: 0105567250958 -> Huai Khwang 10310 (no double "เขตเขต")
    final doraRes =
        await ThaiTaxLookupService.instance.lookupByTaxId('0105567250958');
    expect(doraRes.ok, isTrue);
    expect(doraRes.profile!.companyName, 'บริษัท โดรา มีเดีย จำกัด');
    expect(
      doraRes.profile!.streetAddress,
      '48/26 ซอยรุ่งเรือง ถนนรัชดาภิเษก แขวงสามเสนนอก เขตห้วยขวาง กรุงเทพมหานคร',
    );
    expect(doraRes.profile!.postalCode, '10310');

    // 3. Legacy inline tax ID extraction & FlowAccount header proportions
    final legacyFmt = ThaiCustomerHeaderFormatter.format(
      customerName: 'บริษัท แอลเคเอ็นเรสซิเดนซ์ จำกัด',
      customerBranch: 'สำนักงานใหญ่',
      customerAddress:
          '295 ซอยพญานาค แขวงถนนเพชรบุรี เขตราชเทวีกรุงเทพมหานคร 10400 เลขผู้เสียภาษี 0105558122845',
    );
    expect(
      legacyFmt.displayNameWithBranch,
      'บริษัท แอลเคเอ็นเรสซิเดนซ์ จำกัด (สำนักงานใหญ่)',
    );
    expect(
      legacyFmt.cleanAddress,
      '295 ซอยพญานาค แขวงถนนเพชรบุรี เขตราชเทวีกรุงเทพมหานคร 10400',
    );
    expect(legacyFmt.cleanTaxId, '0105558122845');
    expect(legacyFmt.cleanContactLine, isEmpty);

    // 4. Individual person never gets "(สำนักงานใหญ่)" appended
    final indivFmt = ThaiCustomerHeaderFormatter.format(
      customerName: 'คุณสมชาย ใจดี',
      customerEntityType: 'INDIVIDUAL',
      customerBranch: 'สำนักงานใหญ่',
      customerAddress: '99/8 ถนนสุขุมวิท กรุงเทพฯ',
    );
    expect(indivFmt.displayNameWithBranch, 'คุณสมชาย ใจดี');

    // 5. Both PDF generators produce valid A4 PDFs with structured customer header
    final qtPdf = await QuotationPdfGenerator.generate(
      quotation: SavedQuotation(
        projectId: 1,
        qtNumber: 'QT-20261213-001',
        docTitle: 'ใบเสนอราคา',
        mode: 'ITEMIZED',
        issueDate: '13/12/2026',
        validUntil: '12/01/2027',
        customerName: doraRes.profile!.companyName,
        customerEntityType: 'CORPORATE',
        customerTaxId: doraRes.profile!.taxId,
        customerBranch: doraRes.profile!.branchName,
        customerAddress: doraRes.profile!.streetAddress,
        customerPostalCode: doraRes.profile!.postalCode,
        projectName: 'งานติดตั้งกระจกสำนักงาน',
        lines: const [
          QuotationLineEntry(
            label: 'ฉากกั้นอาบน้ำบานติดตายเดี่ยว',
            subtitle: 'กระจกเทมเปอร์ใส 10 มม.',
            sizeText: '900×2000 มม.',
            qty: 1,
            unitPrice: 15000,
            confirmed: true,
          ),
        ],
        lumpSumPrice: 15000,
        subtotal: 15000,
        vatAmount: 0,
        netTotal: 15000,
        revisionTag: 'R1',
        createdAt: DateTime(2026, 12, 13),
      ),
      shopInfo: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
      testFontsDir: 'assets/fonts',
    );
    expect(qtPdf.length, greaterThan(1500));

    final erpPdf = await ErpDocumentPdfGenerator.build(
      doc: ErpDocumentModel(
        id: 'doc_0324',
        docType: 'QT',
        docNumber: 'QT202612-0099',
        status: 'PENDING',
        issueDate: '2026-12-13',
        customerName: doraRes.profile!.companyName,
        customerTaxId: doraRes.profile!.taxId,
        customerBranch: doraRes.profile!.branchName,
        customerAddress: doraRes.profile!.fullAddress,
        subtotal: 15000,
        priceBeforeVat: 15000,
        vatAmount: 1050,
        grandTotal: 16050,
        netPayable: 16050,
        items: const [
          ErpDocLineModel(
            itemCode: '01',
            description: 'ฉากกั้นอาบน้ำ',
            quantity: 1,
            unit: 'ชุด',
            unitPrice: 15000,
            lineTotal: 15000,
          ),
        ],
        updatedAt: '2026-12-13T04:00:00Z',
      ),
      shop: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
      copyMode: 'ORIGINAL',
      testFontsDir: 'assets/fonts',
    );
    expect(erpPdf.length, greaterThan(1500));
  });

  testWidgets(
      'QuotationBuilderScreen: entering ONLY 13-digit Tax ID auto-fills company name, street address, postal code, and branch & persists across visits at 360x740 @ 1.15x',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    final db = await tester.runAsync(freshOwnerDb);
    addTearDown(() async {
      await tester.runAsync(() => db!.close());
    });

    ThaiTaxLookupService.instance.httpGetOverride =
        (uri, {headers}) async {
      final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
      final payload = _sampleDbdPayloads[seg];
      if (payload != null) {
        return (statusCode: 200, body: jsonEncode(payload));
      }
      return (statusCode: 404, body: '{}');
    };

    final pid = await tester.runAsync(
      () => AppDatabase.instance.createProject(name: 'บานเลื่อนแบ่ง 4 (2 ชุด)'),
    );
    final proj = await tester.runAsync(
      () => AppDatabase.instance.getProject(pid!),
    );

    Future<void> flush(int rounds) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Sarabun'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.15),
          ),
          child: child!,
        ),
        home: QuotationBuilderScreen(
          project: proj!,
          shopInfo: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
          estimatedAluminumCost: 12000,
        ),
      ),
    );
    await flush(8);
    expect(tester.takeException(), isNull);

    // Enter ONLY 13-digit Tax ID and tap ค้นหาบริษัท
    final taxField = find.byKey(const ValueKey('qt_tax_id_field'));
    await tester.ensureVisible(taxField);
    await tester.pumpAndSettle();
    await tester.enterText(taxField, '0105567250958');
    await tester.pump();

    final lookupBtn = find.byKey(const ValueKey('qt_tax_lookup_btn'));
    await tester.ensureVisible(lookupBtn);
    await tester.pumpAndSettle();
    await tester.tap(lookupBtn);
    await flush(12);
    expect(tester.takeException(), isNull);

    // Verify all structured corporate fields auto-filled accurately
    final nameField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'ชื่อลูกค้า / ผู้ว่าจ้าง'),
    );
    final addrField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'ที่อยู่ลูกค้า'),
    );
    final postalField = tester.widget<TextField>(
      find.byKey(const ValueKey('qt_postal_code_field')),
    );
    final branchField = tester.widget<TextField>(
      find.byKey(const ValueKey('qt_branch_field')),
    );

    expect(nameField.controller!.text, 'บริษัท โดรา มีเดีย จำกัด');
    expect(
      addrField.controller!.text,
      '48/26 ซอยรุ่งเรือง ถนนรัชดาภิเษก แขวงสามเสนนอก เขตห้วยขวาง กรุงเทพมหานคร',
    );
    expect(postalField.controller!.text, '10310');
    expect(branchField.controller!.text, 'สำนักงานใหญ่');

    // Re-open QuotationBuilderScreen (simulating returning from project pattern edit) -> all corporate fields remain intact!
    final freshProj = await tester.runAsync(
      () => AppDatabase.instance.getProject(pid!),
    );
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: ThemeData(fontFamily: 'Sarabun'),
        home: QuotationBuilderScreen(
          project: freshProj!,
          shopInfo: const ShopInfo(shopName: 'บริษัท อัครพลกระจกอลูมิเนียม จำกัด'),
          estimatedAluminumCost: 12000,
        ),
      ),
    );
    await flush(10);
    expect(tester.takeException(), isNull);

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('qt_tax_id_field')))
          .controller!
          .text,
      '0105567250958',
    );
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'ชื่อลูกค้า / ผู้ว่าจ้าง'),
          )
          .controller!
          .text,
      'บริษัท โดรา มีเดีย จำกัด',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('qt_postal_code_field')))
          .controller!
          .text,
      '10310',
    );
  });
}
