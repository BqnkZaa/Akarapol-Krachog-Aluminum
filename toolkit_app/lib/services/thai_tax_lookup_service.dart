import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import '../data/app_database.dart';

class ThaiTaxCompanyProfile {
  final String taxId;
  final String entityType; // 'CORPORATE' | 'INDIVIDUAL'
  final String companyName;
  final String companyNameEn;
  final String juristicType;
  final String status;
  final String branchName;
  final String streetAddress;
  final String postalCode;
  final String fullAddress;
  final String contactPerson;
  final String phone;
  final String email;
  final String source; // 'DBD' | 'LOCAL'

  const ThaiTaxCompanyProfile({
    required this.taxId,
    this.entityType = 'CORPORATE',
    required this.companyName,
    this.companyNameEn = '',
    this.juristicType = '',
    this.status = '',
    this.branchName = 'สำนักงานใหญ่',
    this.streetAddress = '',
    this.postalCode = '',
    this.fullAddress = '',
    this.contactPerson = '',
    this.phone = '',
    this.email = '',
    this.source = 'DBD',
  });
}

class ThaiTaxLookupResult {
  final bool ok;
  final ThaiTaxCompanyProfile? profile;
  final String message;

  const ThaiTaxLookupResult({
    required this.ok,
    this.profile,
    required this.message,
  });
}

typedef TaxHttpGetFetcher = Future<({int statusCode, String body})> Function(
  Uri uri, {
  Map<String, String>? headers,
});

class ThaiTaxLookupService {
  ThaiTaxLookupService._();
  static final ThaiTaxLookupService instance = ThaiTaxLookupService._();

  /// Optional test hook so widget & unit tests can verify 13-digit Tax ID auto-fill
  /// deterministically without opening real network sockets.
  TaxHttpGetFetcher? httpGetOverride;

  Map<String, String>? _subPostalMap;
  Map<String, String>? _distPostalMap;

  static String sanitizeTaxId(String? raw) =>
      (raw ?? '').replaceAll(RegExp(r'\D+'), '');

  static bool isValid13DigitTaxId(String? raw) =>
      RegExp(r'^\d{13}$').hasMatch(sanitizeTaxId(raw));

  static String _cleanSpaces(Object? v) {
    if (v is! String) return '';
    return v.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> _ensurePostalCodesLoaded() async {
    if (_subPostalMap != null && _distPostalMap != null) return;
    String rawJson = '';
    try {
      rawJson = await rootBundle.loadString(
        'assets/data/thai_postal_codes.json',
      );
    } catch (_) {
      final f = File('assets/data/thai_postal_codes.json');
      if (f.existsSync()) {
        rawJson = f.readAsStringSync();
      }
    }
    final sub = <String, String>{};
    final dist = <String, String>{};
    if (rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) {
          final rawSub = decoded['sub'];
          if (rawSub is Map) {
            rawSub.forEach((k, v) {
              sub[k.toString()] = v.toString();
            });
          }
          final rawDist = decoded['dist'];
          if (rawDist is Map) {
            rawDist.forEach((k, v) {
              dist[k.toString()] = v.toString();
            });
          }
        }
      } catch (_) {}
    }
    _subPostalMap = sub;
    _distPostalMap = dist;
  }

  String resolvePostalCode(String? subCodeRaw, String? distCodeRaw) {
    final subDigits = (subCodeRaw ?? '').replaceAll(RegExp(r'\D+'), '');
    if (subDigits.length >= 6) {
      final sub6 = subDigits.substring(0, 6);
      final hit = _subPostalMap?[sub6];
      if (hit != null && hit.isNotEmpty) return hit;
    }
    final distDigits = (distCodeRaw ?? '').replaceAll(RegExp(r'\D+'), '');
    if (distDigits.length >= 4) {
      final dist4 = distDigits.substring(0, 4);
      final hit = _distPostalMap?[dist4];
      if (hit != null && hit.isNotEmpty) return hit;
    }
    return '';
  }

  Future<({int statusCode, String body})> _defaultHttpGet(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..autoUncompress = true;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 7));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      headers?.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(const Duration(seconds: 7));
      final body =
          await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 7));
      return (statusCode: res.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  ThaiTaxCompanyProfile? parseDbdJuristicPayload(
    String cleanTaxId,
    Object? decoded,
  ) {
    if (decoded is! Map) return null;
    final dataList = decoded['data'];
    if (dataList is! List || dataList.isEmpty) return null;
    final first = dataList.first;
    if (first is! Map) return null;
    final org = first['cd:OrganizationJuristicPerson'];
    if (org is! Map) return null;

    final companyName = _cleanSpaces(org['cd:OrganizationJuristicNameTH']);
    if (companyName.isEmpty) return null;

    final companyNameEn = _cleanSpaces(org['cd:OrganizationJuristicNameEN']);
    final juristicType = _cleanSpaces(org['cd:OrganizationJuristicType']);
    final status = _cleanSpaces(org['cd:OrganizationJuristicStatus']);
    final rawBranch = _cleanSpaces(org['cd:OrganizationJuristicBranchName']);
    final branchName = rawBranch.isNotEmpty ? rawBranch : 'สำนักงานใหญ่';

    final addrWrap = org['cd:OrganizationJuristicAddress'];
    final addrObj =
        (addrWrap is Map && addrWrap['cr:AddressType'] is Map)
            ? addrWrap['cr:AddressType'] as Map
            : const <String, dynamic>{};

    String baseAddr = _cleanSpaces(addrObj['cd:Address']);
    final addressNo = _cleanSpaces(addrObj['cd:AddressNo']);
    final building = _cleanSpaces(addrObj['cd:Building']);
    final roomNo = _cleanSpaces(addrObj['cd:RoomNo']);
    final floor = _cleanSpaces(addrObj['cd:Floor']);
    final village = _cleanSpaces(addrObj['cd:Village']);
    final moo = _cleanSpaces(addrObj['cd:Moo']);
    final trok = _cleanSpaces(addrObj['cd:Trok']);
    final soi = _cleanSpaces(addrObj['cd:Soi']);
    final yaek = _cleanSpaces(addrObj['cd:Yaek']);
    final road = _cleanSpaces(addrObj['cd:Road']);

    if (baseAddr.isEmpty) {
      final parts = <String>[];
      if (addressNo.isNotEmpty) parts.add(addressNo);
      if (building.isNotEmpty) {
        parts.add(building.startsWith('อาคาร') ? building : 'อาคาร$building');
      }
      if (roomNo.isNotEmpty) {
        parts.add(roomNo.startsWith('ห้อง') ? roomNo : 'ห้อง $roomNo');
      }
      if (floor.isNotEmpty) {
        parts.add(floor.startsWith('ชั้น') ? floor : 'ชั้น $floor');
      }
      if (village.isNotEmpty) {
        parts.add(
          village.startsWith('หมู่บ้าน') ? village : 'หมู่บ้าน$village',
        );
      }
      if (moo.isNotEmpty) {
        parts.add(moo.startsWith('หมู่') ? moo : 'หมู่ที่ $moo');
      }
      if (trok.isNotEmpty) {
        parts.add(trok.startsWith('ตรอก') ? trok : 'ตรอก$trok');
      }
      if (soi.isNotEmpty) {
        parts.add(soi.startsWith('ซอย') ? soi : 'ซอย$soi');
      }
      if (yaek.isNotEmpty) {
        parts.add(yaek.startsWith('แยก') ? yaek : 'แยก $yaek');
      }
      if (road.isNotEmpty) {
        parts.add(road.startsWith('ถนน') ? road : 'ถนน$road');
      }
      baseAddr = parts.join(' ');
    } else {
      baseAddr = baseAddr
          .replaceAll(RegExp(r'ซอย\s+'), 'ซอย')
          .replaceAll(RegExp(r'ถนน\s+'), 'ถนน');
    }

    final subObj = addrObj['cd:CitySubDivision'] is Map
        ? addrObj['cd:CitySubDivision'] as Map
        : const <String, dynamic>{};
    final cityObj = addrObj['cd:City'] is Map
        ? addrObj['cd:City'] as Map
        : const <String, dynamic>{};
    final provObj = addrObj['cd:CountrySubDivision'] is Map
        ? addrObj['cd:CountrySubDivision'] as Map
        : const <String, dynamic>{};

    final subCode = _cleanSpaces(subObj['cr:CitySubDivisionCode']);
    final subText = _cleanSpaces(subObj['cr:CitySubDivisionTextTH']);
    final cityCode = _cleanSpaces(cityObj['cr:CityCode']);
    final cityText = _cleanSpaces(cityObj['cr:CityTextTH']);
    final provCode = _cleanSpaces(provObj['cr:CountrySubDivisionCode']);
    final provText = _cleanSpaces(provObj['cr:CountrySubDivisionTextTH']);

    final isBangkok = provCode == 'TH-10' || provText.contains('กรุงเทพ');
    final adminParts = <String>[];

    if (subText.isNotEmpty) {
      if (isBangkok) {
        adminParts.add(
          subText.startsWith('แขวง') ? subText : 'แขวง$subText',
        );
      } else {
        adminParts.add(
          (subText.startsWith('ตำบล') || subText.startsWith('ต.'))
              ? subText
              : 'ตำบล$subText',
        );
      }
    }
    if (cityText.isNotEmpty) {
      if (isBangkok) {
        adminParts.add(
          cityText.startsWith('เขต') ? cityText : 'เขต$cityText',
        );
      } else {
        adminParts.add(
          (cityText.startsWith('อำเภอ') || cityText.startsWith('อ.'))
              ? cityText
              : 'อำเภอ$cityText',
        );
      }
    }
    if (provText.isNotEmpty) {
      if (isBangkok) {
        adminParts.add('กรุงเทพมหานคร');
      } else {
        adminParts.add(
          (provText.startsWith('จังหวัด') || provText.startsWith('จ.'))
              ? provText
              : 'จังหวัด$provText',
        );
      }
    }

    final streetAddress = [
      if (baseAddr.isNotEmpty) baseAddr,
      ...adminParts,
    ].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

    final postalCode = resolvePostalCode(subCode, cityCode);
    final fullAddress = [
      if (streetAddress.isNotEmpty) streetAddress,
      if (postalCode.isNotEmpty) postalCode,
    ].join(' ').trim();

    final resolvedTaxId = _cleanSpaces(org['cd:OrganizationJuristicID']);
    return ThaiTaxCompanyProfile(
      taxId: resolvedTaxId.isNotEmpty ? resolvedTaxId : cleanTaxId,
      entityType: 'CORPORATE',
      companyName: companyName,
      companyNameEn: companyNameEn,
      juristicType: juristicType,
      status: status,
      branchName: branchName,
      streetAddress: streetAddress,
      postalCode: postalCode,
      fullAddress: fullAddress,
      source: 'DBD',
    );
  }

  /// Looks up a Thai company by its 13-digit Tax ID:
  /// 1. Checks local SQLite `erp_contacts` & recent quotation customers for saved contact/phone/email enrichment + offline fallback.
  /// 2. Queries official DBD Open API (`https://openapi.dbd.go.th/api/v1/juristic_person/{taxId}`) directly from the device.
  /// 3. Falls back to `${session.serverUrl}/api/erp/tax-lookup?taxId={taxId}` if direct DBD call fails while signed in.
  Future<ThaiTaxLookupResult> lookupByTaxId(String rawTaxId) async {
    final clean = sanitizeTaxId(rawTaxId);
    if (!isValid13DigitTaxId(clean)) {
      return const ThaiTaxLookupResult(
        ok: false,
        message: 'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลัก',
      );
    }

    await _ensurePostalCodesLoaded();
    final getter = httpGetOverride ?? _defaultHttpGet;

    // 1. Check local SQLite contacts for enrichment / offline fallback
    String savedPerson = '';
    String savedPhone = '';
    String savedEmail = '';
    ThaiTaxCompanyProfile? localFallback;

    try {
      final db = AppDatabase.instance;
      final contacts = await db.listErpContacts();
      final exact = contacts
          .where((c) => sanitizeTaxId(c.taxId) == clean)
          .firstOrNull;
      if (exact != null) {
        savedPerson = exact.contactName.trim();
        savedPhone = exact.phone.trim();
        savedEmail = exact.email.trim();
        final addrTrim = exact.address.trim();
        final zipMatch = RegExp(r'(\d{5})\s*$').firstMatch(addrTrim);
        final zip = zipMatch?.group(1) ?? '';
        final street = zipMatch != null
            ? addrTrim.substring(0, zipMatch.start).trim()
            : addrTrim;
        localFallback = ThaiTaxCompanyProfile(
          taxId: clean,
          entityType: 'CORPORATE',
          companyName: exact.name.trim(),
          branchName: exact.branchName.trim().isNotEmpty
              ? exact.branchName.trim()
              : 'สำนักงานใหญ่',
          streetAddress: street,
          postalCode: zip,
          fullAddress: addrTrim,
          contactPerson: savedPerson,
          phone: savedPhone,
          email: savedEmail,
          source: 'LOCAL',
        );
      }
    } catch (_) {}

    // 2. Direct official DBD Open API lookup
    ThaiTaxCompanyProfile? dbdProfile;
    bool networkError = false;
    try {
      final resp = await getter(
        Uri.parse('https://openapi.dbd.go.th/api/v1/juristic_person/$clean'),
      );
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        dbdProfile = parseDbdJuristicPayload(clean, jsonDecode(resp.body));
      }
    } catch (_) {
      networkError = true;
    }

    // 3. Optional fallback to Cloud ERP `/api/erp/tax-lookup`
    if (dbdProfile == null) {
      try {
        final access = await AppDatabase.instance.getCloudAccessState();
        final session = access.session;
        if (!access.expired && session != null && session.canAccessOffice) {
          final base = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
          final resp = await getter(
            Uri.parse('$base/api/erp/tax-lookup?taxId=$clean'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          );
          if (resp.statusCode == 200 && resp.body.isNotEmpty) {
            final decoded = jsonDecode(resp.body);
            if (decoded is Map && decoded['profile'] is Map) {
              final p = decoded['profile'] as Map;
              final name = _cleanSpaces(p['companyName']);
              if (name.isNotEmpty) {
                dbdProfile = ThaiTaxCompanyProfile(
                  taxId: clean,
                  entityType: 'CORPORATE',
                  companyName: name,
                  companyNameEn: _cleanSpaces(p['companyNameEn']),
                  juristicType: _cleanSpaces(p['juristicType']),
                  status: _cleanSpaces(p['status']),
                  branchName: _cleanSpaces(p['branchName']).isNotEmpty
                      ? _cleanSpaces(p['branchName'])
                      : 'สำนักงานใหญ่',
                  streetAddress: _cleanSpaces(p['streetAddress']),
                  postalCode: _cleanSpaces(p['postalCode']),
                  fullAddress: _cleanSpaces(p['fullAddress']),
                  contactPerson: _cleanSpaces(p['contactName']),
                  phone: _cleanSpaces(p['phone']),
                  email: _cleanSpaces(p['email']),
                  source: 'DBD',
                );
                networkError = false;
              }
            }
          }
        }
      } catch (_) {}
    }

    final resolved = dbdProfile ?? localFallback;
    if (resolved != null) {
      final enriched = ThaiTaxCompanyProfile(
        taxId: resolved.taxId,
        entityType: resolved.entityType,
        companyName: resolved.companyName,
        companyNameEn: resolved.companyNameEn,
        juristicType: resolved.juristicType,
        status: resolved.status,
        branchName: resolved.branchName,
        streetAddress: resolved.streetAddress,
        postalCode: resolved.postalCode,
        fullAddress: resolved.fullAddress,
        contactPerson: resolved.contactPerson.isNotEmpty
            ? resolved.contactPerson
            : savedPerson,
        phone: resolved.phone.isNotEmpty ? resolved.phone : savedPhone,
        email: resolved.email.isNotEmpty ? resolved.email : savedEmail,
        source: resolved.source,
      );
      return ThaiTaxLookupResult(
        ok: true,
        profile: enriched,
        message: 'ดึงข้อมูล "${enriched.companyName}" เรียบร้อยแล้ว',
      );
    }

    if (networkError) {
      return const ThaiTaxLookupResult(
        ok: false,
        message:
            'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตเพื่อค้นหาเลขผู้เสียภาษีได้ กรุณาตรวจสอบสัญญาณเน็ต',
      );
    }

    return const ThaiTaxLookupResult(
      ok: false,
      message:
          'ไม่พบข้อมูลนิติบุคคลจากเลขผู้เสียภาษี 13 หลักนี้ กรุณาตรวจสอบตัวเลขอีกครั้ง',
    );
  }
}

class FormattedCustomerHeader {
  final String displayNameWithBranch;
  final String cleanAddress;
  final String cleanTaxId;
  final String cleanContactLine;

  const FormattedCustomerHeader({
    required this.displayNameWithBranch,
    required this.cleanAddress,
    required this.cleanTaxId,
    required this.cleanContactLine,
  });
}

class ThaiCustomerHeaderFormatter {
  ThaiCustomerHeaderFormatter._();

  static final RegExp _corporateNameRe = RegExp(
    r'(?:บริษัท|บจก\.?|บมจ\.?|ห้างหุ้นส่วน|หจก\.?|หสม\.?|จำกัด|นิติบุคคล|มูลนิธิ|สมาคม|สหกรณ์|co\.,?\s*ltd|company\s+limited|limited\s+partnership)',
    caseSensitive: false,
  );

  static final RegExp _inlineTaxInAddrRe = RegExp(
    r'[\s,·•-]*(?:เลขประจำตัวผู้เสียภาษี(?:อากร)?|เลขผู้เสียภาษี|เลขภาษี|Tax\s*ID)\s*[:.]?\s*(\d[\d\s-]{11,16}\d)\s*$',
    caseSensitive: false,
  );

  static bool isLikelyCorporateName(String name) =>
      _corporateNameRe.hasMatch(name.trim());

  /// Formats customer header block in clean FlowAccount proportions:
  /// - Line 1: `บริษัท โครา มีเดีย จำกัด (สำนักงานใหญ่)` (only appends branch for juristic/explicit branch, never duplicates)
  /// - Line 2: Clean street address + postal code (without `ที่อยู่:` prefix, auto-extracts legacy inline tax ID)
  /// - Line 3: `เลขประจำตัวผู้เสียภาษี 0105567250958` (omitted when blank)
  /// - Line 4: Optional contact/phone/email line (omitted when blank — never prints `ข้อมูลติดต่อ: -`)
  static FormattedCustomerHeader format({
    required String customerName,
    String customerEntityType = '',
    String customerBranch = '',
    String customerTaxId = '',
    String customerAddress = '',
    String customerPostalCode = '',
    String customerContactPerson = '',
    String customerPhoneOrContact = '',
    String customerEmail = '',
  }) {
    final rawName = customerName.trim().isEmpty ? '-' : customerName.trim();
    String addr = customerAddress.trim();
    if (addr == '-') addr = '';
    String tax = customerTaxId.trim();
    if (tax == '-') tax = '';

    // Auto-extract legacy inline "เลขผู้เสียภาษี 0105558122845" typed at the end of address
    if (tax.isEmpty && addr.isNotEmpty) {
      final m = _inlineTaxInAddrRe.firstMatch(addr);
      if (m != null) {
        final digits = ThaiTaxLookupService.sanitizeTaxId(m.group(1));
        if (digits.length == 13) {
          tax = digits;
          addr = addr.substring(0, m.start).trim();
        }
      }
    }

    final zip = customerPostalCode.trim();
    if (zip.isNotEmpty && addr.isNotEmpty && !addr.endsWith(zip)) {
      addr = '$addr $zip';
    } else if (zip.isNotEmpty && addr.isEmpty) {
      addr = zip;
    }

    final branch = customerBranch.trim();
    final entityUpper = customerEntityType.trim().toUpperCase();
    final isExplicitIndividual = entityUpper == 'INDIVIDUAL';
    final isExplicitCorporate = entityUpper == 'CORPORATE';

    final shouldAppendBranch = !isExplicitIndividual &&
        branch.isNotEmpty &&
        !rawName.contains('($branch)') &&
        (tax.isNotEmpty ||
            branch != 'สำนักงานใหญ่' ||
            isLikelyCorporateName(rawName) ||
            (isExplicitCorporate && isLikelyCorporateName(rawName)));

    final displayNameWithBranch =
        shouldAppendBranch ? '$rawName ($branch)' : rawName;

    final person = customerContactPerson.trim() == '-'
        ? ''
        : customerContactPerson.trim();
    final phone = customerPhoneOrContact.trim() == '-'
        ? ''
        : customerPhoneOrContact.trim();
    final email =
        customerEmail.trim() == '-' ? '' : customerEmail.trim();

    final contactParts = <String>[];
    if (person.isNotEmpty) contactParts.add('ผู้ติดต่อ: $person');
    if (phone.isNotEmpty) {
      contactParts.add(
        (phone.startsWith('โทร') || phone.contains('ผู้ติดต่อ'))
            ? phone
            : 'โทร. $phone',
      );
    }
    if (email.isNotEmpty) contactParts.add('อีเมล: $email');

    return FormattedCustomerHeader(
      displayNameWithBranch: displayNameWithBranch,
      cleanAddress: addr,
      cleanTaxId: tax,
      cleanContactLine: contactParts.join(' · '),
    );
  }
}
