import 'dart:convert';
import 'dart:math' as math;

class CloudSession {
  final String serverUrl;
  final String token;
  final String userId;
  final String email;
  final String displayName;
  final String role; // OWNER | OFFICE | STAFF
  final bool canViewPayroll;
  final String expiresAt;

  const CloudSession({
    required this.serverUrl,
    required this.token,
    required this.userId,
    required this.email,
    required this.displayName,
    required this.role,
    required this.canViewPayroll,
    required this.expiresAt,
  });

  bool get canAccessOffice => role == 'OWNER' || role == 'OFFICE';
  bool get canAccessPayroll => role == 'OWNER' || (role == 'OFFICE' && canViewPayroll);

  Map<String, dynamic> toJson() => {
        'serverUrl': serverUrl,
        'token': token,
        'userId': userId,
        'email': email,
        'displayName': displayName,
        'role': role,
        'canViewPayroll': canViewPayroll,
        'expiresAt': expiresAt,
      };

  factory CloudSession.fromJson(Map<String, dynamic> j) => CloudSession(
        serverUrl: j['serverUrl'] as String? ?? 'https://akarapol-krachog-aluminum.vercel.app',
        token: j['token'] as String? ?? '',
        userId: j['userId'] as String? ?? '',
        email: j['email'] as String? ?? '',
        displayName: j['displayName'] as String? ?? '',
        role: j['role'] as String? ?? 'STAFF',
        canViewPayroll: j['canViewPayroll'] as bool? ?? false,
        expiresAt: j['expiresAt'] as String? ?? '',
      );
}

class ErpContactModel {
  final String id;
  final String contactType; // CUSTOMER | VENDOR | BOTH
  final String code;
  final String name;
  final String branchName;
  final String taxId;
  final String address;
  final String contactName;
  final String phone;
  final String email;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus; // synced | pending

  const ErpContactModel({
    required this.id,
    this.contactType = 'CUSTOMER',
    this.code = '',
    required this.name,
    this.branchName = 'สำนักงานใหญ่',
    this.taxId = '',
    this.address = '',
    this.contactName = '',
    this.phone = '',
    this.email = '',
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'contact_type': contactType,
        'code': code,
        'name': name,
        'branch_name': branchName,
        'tax_id': taxId,
        'address': address,
        'contact_name': contactName,
        'phone': phone,
        'email': email,
        'note': note,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpContactModel.fromMap(Map<String, dynamic> m) => ErpContactModel(
        id: m['id'] as String,
        contactType: m['contact_type'] as String? ?? 'CUSTOMER',
        code: m['code'] as String? ?? '',
        name: m['name'] as String? ?? '',
        branchName: m['branch_name'] as String? ?? 'สำนักงานใหญ่',
        taxId: m['tax_id'] as String? ?? '',
        address: m['address'] as String? ?? '',
        contactName: m['contact_name'] as String? ?? '',
        phone: m['phone'] as String? ?? '',
        email: m['email'] as String? ?? '',
        note: m['note'] as String? ?? '',
        updatedAt: m['updated_at'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: m['deleted_at'] as String?,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'contactType': contactType,
        'code': code,
        'name': name,
        'branchName': branchName,
        'taxId': taxId,
        'address': address,
        'contactName': contactName,
        'phone': phone,
        'email': email,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  factory ErpContactModel.fromCloudJson(Map<String, dynamic> j) => ErpContactModel(
        id: j['id'] as String,
        contactType: j['contactType'] as String? ?? 'CUSTOMER',
        code: j['code'] as String? ?? '',
        name: j['name'] as String? ?? '',
        branchName: j['branchName'] as String? ?? 'สำนักงานใหญ่',
        taxId: j['taxId'] as String? ?? '',
        address: j['address'] as String? ?? '',
        contactName: j['contactName'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        email: j['email'] as String? ?? '',
        note: j['note'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: 'synced',
      );
}

class ErpDocLineModel {
  final String itemCode;
  final String description;
  final String subText;
  final String imageUrl;
  final double quantity;
  final String unit;
  final double unitPrice;
  final double discount;
  final double lineTotal;

  const ErpDocLineModel({
    this.itemCode = '',
    required this.description,
    this.subText = '',
    this.imageUrl = '',
    this.quantity = 1,
    this.unit = 'ชุด',
    this.unitPrice = 0,
    this.discount = 0,
    this.lineTotal = 0,
  });

  Map<String, dynamic> toJson() => {
        'itemCode': itemCode,
        'description': description,
        'subText': subText,
        'imageUrl': imageUrl,
        'quantity': quantity,
        'unit': unit,
        'unitPrice': unitPrice,
        'discount': discount,
        'lineTotal': lineTotal,
      };

  factory ErpDocLineModel.fromJson(Map<String, dynamic> j) => ErpDocLineModel(
        itemCode: j['itemCode'] as String? ?? '',
        description: j['description'] as String? ?? '',
        subText: j['subText'] as String? ?? '',
        imageUrl: j['imageUrl'] as String? ?? '',
        quantity: (j['quantity'] as num?)?.toDouble() ?? 1,
        unit: j['unit'] as String? ?? 'ชุด',
        unitPrice: (j['unitPrice'] as num?)?.toDouble() ?? 0,
        discount: (j['discount'] as num?)?.toDouble() ?? 0,
        lineTotal: (j['lineTotal'] as num?)?.toDouble() ?? 0,
      );
}

bool isNonFinancialErpDocType(String docType) {
  final c = docType.trim().toUpperCase();
  return c == 'HO' || c == 'WR';
}

const String kDefaultHoLabel = 'ส่งมอบงานครบถ้วนสมบูรณ์ (ผ่านการตรวจรับ)';
const String kDefaultHoTerms =
    'ผู้ว่าจ้างได้ตรวจสอบงานผลิตและติดตั้งกระจกอลูมิเนียมตามรายการข้างต้นเรียบร้อยแล้ว อยู่ในสภาพสมบูรณ์ ใช้งานได้ปกติทุกจุด (การเปิด-ปิด ล็อก ระบบกันน้ำซิลิโคน และความเรียบร้อยของงาน) และตกลงรับมอบงานไว้เรียบร้อยแล้ว';
const String kDefaultHoNotes =
    'กรุณาตรวจสอบความเรียบร้อยของกระจก อลูมิเนียม และอุปกรณ์ล็อกทุกบานก่อนลงนามรับมอบงาน';

const int kDefaultWrYears = 5;
const String kDefaultWrLabel = 'รับประกันผลงาน 5 ปี';
const String kDefaultWrTerms =
    '1. รับประกันงานติดตั้ง โครงสร้างอลูมิเนียม และอุปกรณ์ฮาร์ดแวร์มาตรฐาน ตามระยะเวลาที่ระบุในเอกสารฉบับนี้\n'
    '2. รับประกันการรั่วซึมของรอยต่อซิลิโคนและขอบวงกบจากการติดตั้งปกติ\n'
    '3. การรับประกันไม่ครอบคลุมความเสียหายจากอุบัติเหตุ การใช้งานผิดวิธี ภัยธรรมชาติ การดัดแปลงแก้ไขโดยบุคคลภายนอก หรือกระจกแตกหลังการส่งมอบงาน\n'
    '4. หากพบปัญหาจากการใช้งานปกติ บริษัทฯ ยินดีเข้าตรวจสอบและแก้ไขให้โดยไม่คิดค่าใช้จ่ายตามเงื่อนไขการรับประกัน';
const String kDefaultWrNotes =
    'กรณีต้องการแจ้งเคลมหรือสอบถามบริการหลังการขาย กรุณาแสดงใบรับประกันฉบับนี้หรือแจ้งเลขที่เอกสารพร้อมชื่อโครงการต่อทางบริษัทฯ';

String addYearsToIsoDate(String isoDate, int years) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(isoDate.trim());
  if (m == null) return '';
  final y = int.parse(m.group(1)!) + years;
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  final maxDay = DateTime.utc(y, month + 1, 0).day;
  final clampedDay = day > maxDay ? maxDay : day;
  return '${y.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${clampedDay.toString().padLeft(2, '0')}';
}

class ErpDocumentModel {
  final String id;
  final String docType; // QT | BL | TIV | RC | CN | DN | PO | HO | WR
  final String docNumber;
  final String status;
  final String issueDate;
  final String dueDate;
  final String referenceNo;
  final String? parentDocId;
  final String? rootQtId;
  final String? projectId;
  final String? contactId;
  final String customerName;
  final String customerTaxId;
  final String customerBranch;
  final String customerAddress;
  final String customerPhone;
  final String projectName;
  final int? installmentNo;
  final int? installmentTotal;
  final String installmentLabel;
  final double? installmentPercent;
  final String vatMode;
  final double vatRate;
  final String discountType;
  final double discountValue;
  final double discountAmount;
  final double subtotal;
  final double priceBeforeVat;
  final double vatAmount;
  final double grandTotal;
  final bool whtEnabled;
  final double whtRate;
  final double whtAmount;
  final double netPayable;
  final double paidAmount;
  final String bahtText;
  final String notes;
  final String paymentTerms;
  final String internalRemark;
  final bool showStamp;
  final String customerSignature;
  final String customerSignedName;
  final String customerSignedAt;
  final String delivererSignature;
  final String delivererSignedName;
  final String delivererSignedAt;
  final List<ErpDocLineModel> items;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus;

  const ErpDocumentModel({
    required this.id,
    required this.docType,
    required this.docNumber,
    this.status = 'PENDING',
    required this.issueDate,
    this.dueDate = '',
    this.referenceNo = '',
    this.parentDocId,
    this.rootQtId,
    this.projectId,
    this.contactId,
    required this.customerName,
    this.customerTaxId = '',
    this.customerBranch = 'สำนักงานใหญ่',
    this.customerAddress = '',
    this.customerPhone = '',
    this.projectName = '',
    this.installmentNo,
    this.installmentTotal,
    this.installmentLabel = '',
    this.installmentPercent,
    this.vatMode = 'EXCLUDE_VAT',
    this.vatRate = 7.0,
    this.discountType = 'AMOUNT',
    this.discountValue = 0,
    this.discountAmount = 0,
    this.subtotal = 0,
    this.priceBeforeVat = 0,
    this.vatAmount = 0,
    this.grandTotal = 0,
    this.whtEnabled = false,
    this.whtRate = 3.0,
    this.whtAmount = 0,
    this.netPayable = 0,
    this.paidAmount = 0,
    this.bahtText = '',
    this.notes = '',
    this.paymentTerms = '',
    this.internalRemark = '',
    this.showStamp = true,
    this.customerSignature = '',
    this.customerSignedName = '',
    this.customerSignedAt = '',
    this.delivererSignature = '',
    this.delivererSignedName = '',
    this.delivererSignedAt = '',
    this.items = const [],
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  bool get hasCustomerSignature => customerSignature.trim().isNotEmpty;
  bool get hasDelivererSignature => delivererSignature.trim().isNotEmpty;
  bool get hasAnyHandoverSignature =>
      hasCustomerSignature || hasDelivererSignature;
  bool get isFullySignedHandover =>
      hasCustomerSignature && hasDelivererSignature;

  ErpDocumentModel copyWithHandoverSignatures({
    String? customerSignature,
    String? customerSignedName,
    String? customerSignedAt,
    String? delivererSignature,
    String? delivererSignedName,
    String? delivererSignedAt,
    String? status,
    String? dueDate,
    String? updatedAt,
    String? syncStatus,
  }) =>
      ErpDocumentModel(
        id: id,
        docType: docType,
        docNumber: docNumber,
        status: status ?? this.status,
        issueDate: issueDate,
        dueDate: dueDate ?? this.dueDate,
        referenceNo: referenceNo,
        parentDocId: parentDocId,
        rootQtId: rootQtId,
        projectId: projectId,
        contactId: contactId,
        customerName: customerName,
        customerTaxId: customerTaxId,
        customerBranch: customerBranch,
        customerAddress: customerAddress,
        customerPhone: customerPhone,
        projectName: projectName,
        installmentNo: installmentNo,
        installmentTotal: installmentTotal,
        installmentLabel: installmentLabel,
        installmentPercent: installmentPercent,
        vatMode: vatMode,
        vatRate: vatRate,
        discountType: discountType,
        discountValue: discountValue,
        discountAmount: discountAmount,
        subtotal: subtotal,
        priceBeforeVat: priceBeforeVat,
        vatAmount: vatAmount,
        grandTotal: grandTotal,
        whtEnabled: whtEnabled,
        whtRate: whtRate,
        whtAmount: whtAmount,
        netPayable: netPayable,
        paidAmount: paidAmount,
        bahtText: bahtText,
        notes: notes,
        paymentTerms: paymentTerms,
        internalRemark: internalRemark,
        showStamp: showStamp,
        customerSignature: customerSignature ?? this.customerSignature,
        customerSignedName: customerSignedName ?? this.customerSignedName,
        customerSignedAt: customerSignedAt ?? this.customerSignedAt,
        delivererSignature: delivererSignature ?? this.delivererSignature,
        delivererSignedName: delivererSignedName ?? this.delivererSignedName,
        delivererSignedAt: delivererSignedAt ?? this.delivererSignedAt,
        items: items,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );

  /// Strips all financial figures, tax ID, and internal remarks so cached
  /// Handover (`HO`) documents in Technician Mode never retain office-only data.
  ErpDocumentModel sanitizedForTechnicianMode() => ErpDocumentModel(
        id: id,
        docType: docType,
        docNumber: docNumber,
        status: status,
        issueDate: issueDate,
        dueDate: dueDate,
        referenceNo: referenceNo,
        customerName: customerName,
        customerTaxId: '',
        customerBranch: customerBranch,
        customerAddress: customerAddress,
        customerPhone: customerPhone,
        projectName: projectName,
        installmentLabel: installmentLabel,
        vatMode: 'NO_VAT',
        vatRate: 0,
        discountType: 'AMOUNT',
        discountValue: 0,
        discountAmount: 0,
        subtotal: 0,
        priceBeforeVat: 0,
        vatAmount: 0,
        grandTotal: 0,
        whtEnabled: false,
        whtRate: 0,
        whtAmount: 0,
        netPayable: 0,
        paidAmount: 0,
        bahtText: '',
        notes: notes,
        paymentTerms: paymentTerms,
        internalRemark: '',
        showStamp: showStamp,
        customerSignature: customerSignature,
        customerSignedName: customerSignedName,
        customerSignedAt: customerSignedAt,
        delivererSignature: delivererSignature,
        delivererSignedName: delivererSignedName,
        delivererSignedAt: delivererSignedAt,
        items: items
            .map(
              (it) => ErpDocLineModel(
                itemCode: it.itemCode,
                description: it.description,
                subText: it.subText,
                imageUrl: it.imageUrl,
                quantity: it.quantity,
                unit: it.unit,
                unitPrice: 0,
                discount: 0,
                lineTotal: 0,
              ),
            )
            .toList(),
        updatedAt: updatedAt,
        deletedAt: deletedAt,
        syncStatus: syncStatus,
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'docType': docType,
        'docNumber': docNumber,
        'status': status,
        'issueDate': issueDate,
        'dueDate': dueDate,
        'referenceNo': referenceNo,
        'parentDocId': parentDocId,
        'rootQtId': rootQtId,
        'projectId': projectId,
        'contactId': contactId,
        'customerName': customerName,
        'customerTaxId': customerTaxId,
        'customerBranch': customerBranch,
        'customerAddress': customerAddress,
        'customerPhone': customerPhone,
        'projectName': projectName,
        'installmentNo': installmentNo,
        'installmentTotal': installmentTotal,
        'installmentLabel': installmentLabel,
        'installmentPercent': installmentPercent,
        'vatMode': vatMode,
        'vatRate': vatRate,
        'discountType': discountType,
        'discountValue': discountValue,
        'discountAmount': discountAmount,
        'subtotal': subtotal,
        'priceBeforeVat': priceBeforeVat,
        'vatAmount': vatAmount,
        'grandTotal': grandTotal,
        'whtEnabled': whtEnabled,
        'whtRate': whtRate,
        'whtAmount': whtAmount,
        'netPayable': netPayable,
        'paidAmount': paidAmount,
        'bahtText': bahtText,
        'notes': notes,
        'paymentTerms': paymentTerms,
        'internalRemark': internalRemark,
        'showStamp': showStamp,
        'customerSignature': customerSignature,
        'customerSignedName': customerSignedName,
        'customerSignedAt': customerSignedAt,
        'delivererSignature': delivererSignature,
        'delivererSignedName': delivererSignedName,
        'delivererSignedAt': delivererSignedAt,
        'items': items.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'doc_type': docType,
        'doc_number': docNumber,
        'status': status,
        'issue_date': issueDate,
        'customer_name': customerName,
        'grand_total': grandTotal,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpDocumentModel.fromCloudJson(Map<String, dynamic> j, {String syncStatus = 'synced'}) {
    final rawItems = j['items'] as List<dynamic>? ?? const [];
    return ErpDocumentModel(
      id: j['id'] as String,
      docType: j['docType'] as String? ?? 'QT',
      docNumber: j['docNumber'] as String? ?? '',
      status: j['status'] as String? ?? 'PENDING',
      issueDate: j['issueDate'] as String? ?? '',
      dueDate: j['dueDate'] as String? ?? '',
      referenceNo: j['referenceNo'] as String? ?? '',
      parentDocId: j['parentDocId'] as String?,
      rootQtId: j['rootQtId'] as String?,
      projectId: j['projectId'] as String?,
      contactId: j['contactId'] as String?,
      customerName: j['customerName'] as String? ?? '',
      customerTaxId: j['customerTaxId'] as String? ?? '',
      customerBranch: j['customerBranch'] as String? ?? 'สำนักงานใหญ่',
      customerAddress: j['customerAddress'] as String? ?? '',
      customerPhone: j['customerPhone'] as String? ?? '',
      projectName: j['projectName'] as String? ?? '',
      installmentNo: (j['installmentNo'] as num?)?.toInt(),
      installmentTotal: (j['installmentTotal'] as num?)?.toInt(),
      installmentLabel: j['installmentLabel'] as String? ?? '',
      installmentPercent: (j['installmentPercent'] as num?)?.toDouble(),
      vatMode: j['vatMode'] as String? ?? 'EXCLUDE_VAT',
      vatRate: (j['vatRate'] as num?)?.toDouble() ?? 7.0,
      discountType: j['discountType'] as String? ?? 'AMOUNT',
      discountValue: (j['discountValue'] as num?)?.toDouble() ?? 0,
      discountAmount: (j['discountAmount'] as num?)?.toDouble() ?? 0,
      subtotal: (j['subtotal'] as num?)?.toDouble() ?? 0,
      priceBeforeVat: (j['priceBeforeVat'] as num?)?.toDouble() ?? 0,
      vatAmount: (j['vatAmount'] as num?)?.toDouble() ?? 0,
      grandTotal: (j['grandTotal'] as num?)?.toDouble() ?? 0,
      whtEnabled: j['whtEnabled'] as bool? ?? false,
      whtRate: (j['whtRate'] as num?)?.toDouble() ?? 3.0,
      whtAmount: (j['whtAmount'] as num?)?.toDouble() ?? 0,
      netPayable: (j['netPayable'] as num?)?.toDouble() ?? 0,
      paidAmount: (j['paidAmount'] as num?)?.toDouble() ?? 0,
      bahtText: j['bahtText'] as String? ?? '',
      notes: j['notes'] as String? ?? '',
      paymentTerms: j['paymentTerms'] as String? ?? '',
      internalRemark: j['internalRemark'] as String? ?? '',
      showStamp: j['showStamp'] != false,
      customerSignature: j['customerSignature'] as String? ?? '',
      customerSignedName: j['customerSignedName'] as String? ?? '',
      customerSignedAt: j['customerSignedAt'] as String? ?? '',
      delivererSignature: j['delivererSignature'] as String? ?? '',
      delivererSignedName: j['delivererSignedName'] as String? ?? '',
      delivererSignedAt: j['delivererSignedAt'] as String? ?? '',
      items: rawItems
          .map((e) => ErpDocLineModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      deletedAt: j['deletedAt'] as String?,
      syncStatus: syncStatus,
    );
  }

  factory ErpDocumentModel.fromDbMap(Map<String, dynamic> m) {
    final decoded = jsonDecode(m['payload_json'] as String) as Map<String, dynamic>;
    return ErpDocumentModel.fromCloudJson(
      decoded,
      syncStatus: m['sync_status'] as String? ?? 'synced',
    );
  }
}

class ErpEmployeeModel {
  final String id;
  final String empCode;
  final String fullName;
  final String nickname;
  final String idCardNo;
  final String department;
  final String position;
  final String phone;
  final String wageType; // DAILY | MONTHLY
  final double baseWageRate;
  final String paymentMethod; // TRANSFER | CASH
  final String bankName;
  final String bankAccountNo;
  final bool ssoEnabled;
  final bool isActive;
  final String startDate;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus;

  const ErpEmployeeModel({
    required this.id,
    required this.empCode,
    required this.fullName,
    this.nickname = '',
    this.idCardNo = '',
    this.department = 'ประกอบติดตั้ง',
    this.position = 'ช่างอลูมิเนียม',
    this.phone = '',
    this.wageType = 'DAILY',
    this.baseWageRate = 500,
    this.paymentMethod = 'TRANSFER',
    this.bankName = '',
    this.bankAccountNo = '',
    this.ssoEnabled = true,
    this.isActive = true,
    this.startDate = '',
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'empCode': empCode,
        'fullName': fullName,
        'nickname': nickname,
        'idCardNo': idCardNo,
        'department': department,
        'position': position,
        'phone': phone,
        'wageType': wageType,
        'baseWageRate': baseWageRate,
        'paymentMethod': paymentMethod,
        'bankName': bankName,
        'bankAccountNo': bankAccountNo,
        'ssoEnabled': ssoEnabled,
        'isActive': isActive,
        'startDate': startDate,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'emp_code': empCode,
        'full_name': fullName,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpEmployeeModel.fromCloudJson(Map<String, dynamic> j, {String syncStatus = 'synced'}) =>
      ErpEmployeeModel(
        id: j['id'] as String,
        empCode: j['empCode'] as String? ?? '',
        fullName: j['fullName'] as String? ?? '',
        nickname: j['nickname'] as String? ?? '',
        idCardNo: j['idCardNo'] as String? ?? '',
        department: j['department'] as String? ?? 'ประกอบติดตั้ง',
        position: j['position'] as String? ?? 'ช่างอลูมิเนียม',
        phone: j['phone'] as String? ?? '',
        wageType: j['wageType'] as String? ?? 'DAILY',
        baseWageRate: (j['baseWageRate'] as num?)?.toDouble() ?? 500,
        paymentMethod: j['paymentMethod'] as String? ?? 'TRANSFER',
        bankName: j['bankName'] as String? ?? '',
        bankAccountNo: j['bankAccountNo'] as String? ?? '',
        ssoEnabled: j['ssoEnabled'] as bool? ?? true,
        isActive: j['isActive'] as bool? ?? true,
        startDate: j['startDate'] as String? ?? '',
        note: j['note'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: syncStatus,
      );

  factory ErpEmployeeModel.fromDbMap(Map<String, dynamic> m) =>
      ErpEmployeeModel.fromCloudJson(
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );
}

class ErpPayrollItemModel {
  final String id;
  final String employeeId;
  final String empCode;
  final String employeeName;
  final String nickname;
  final String department;
  final String wageType;
  final String paymentMethod;
  final String bankName;
  final String bankAccountNo;
  final double workDays;
  final double wageRate;
  final double basePay;
  final double otAmount;
  final double allowanceAmount;
  final double otherAddAmount;
  final double advanceDeduct;
  final double absenceDeduct;
  final double otherDeduct;
  final bool ssoEnabled;
  final bool ssoManualOverride;
  final double ssoEmployee;
  final double ssoEmployer;
  final double grossPay;
  final double netPay;
  final String note;

  const ErpPayrollItemModel({
    required this.id,
    required this.employeeId,
    required this.empCode,
    required this.employeeName,
    this.nickname = '',
    this.department = '',
    this.wageType = 'DAILY',
    this.paymentMethod = 'TRANSFER',
    this.bankName = '',
    this.bankAccountNo = '',
    this.workDays = 0,
    this.wageRate = 0,
    this.basePay = 0,
    this.otAmount = 0,
    this.allowanceAmount = 0,
    this.otherAddAmount = 0,
    this.advanceDeduct = 0,
    this.absenceDeduct = 0,
    this.otherDeduct = 0,
    this.ssoEnabled = true,
    this.ssoManualOverride = false,
    this.ssoEmployee = 0,
    this.ssoEmployer = 0,
    this.grossPay = 0,
    this.netPay = 0,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'employeeId': employeeId,
        'empCode': empCode,
        'employeeName': employeeName,
        'nickname': nickname,
        'department': department,
        'wageType': wageType,
        'paymentMethod': paymentMethod,
        'bankName': bankName,
        'bankAccountNo': bankAccountNo,
        'workDays': workDays,
        'wageRate': wageRate,
        'basePay': basePay,
        'otAmount': otAmount,
        'allowanceAmount': allowanceAmount,
        'otherAddAmount': otherAddAmount,
        'advanceDeduct': advanceDeduct,
        'absenceDeduct': absenceDeduct,
        'otherDeduct': otherDeduct,
        'ssoEnabled': ssoEnabled,
        'ssoManualOverride': ssoManualOverride,
        'ssoEmployee': ssoEmployee,
        'ssoEmployer': ssoEmployer,
        'grossPay': grossPay,
        'netPay': netPay,
        'note': note,
      };

  factory ErpPayrollItemModel.fromJson(Map<String, dynamic> j) => ErpPayrollItemModel(
        id: j['id'] as String? ?? '',
        employeeId: j['employeeId'] as String? ?? '',
        empCode: j['empCode'] as String? ?? '',
        employeeName: j['employeeName'] as String? ?? '',
        nickname: j['nickname'] as String? ?? '',
        department: j['department'] as String? ?? '',
        wageType: j['wageType'] as String? ?? 'DAILY',
        paymentMethod: j['paymentMethod'] as String? ?? 'TRANSFER',
        bankName: j['bankName'] as String? ?? '',
        bankAccountNo: j['bankAccountNo'] as String? ?? '',
        workDays: (j['workDays'] as num?)?.toDouble() ?? 0,
        wageRate: (j['wageRate'] as num?)?.toDouble() ?? 0,
        basePay: (j['basePay'] as num?)?.toDouble() ?? 0,
        otAmount: (j['otAmount'] as num?)?.toDouble() ?? 0,
        allowanceAmount: (j['allowanceAmount'] as num?)?.toDouble() ?? 0,
        otherAddAmount: (j['otherAddAmount'] as num?)?.toDouble() ?? 0,
        advanceDeduct: (j['advanceDeduct'] as num?)?.toDouble() ?? 0,
        absenceDeduct: (j['absenceDeduct'] as num?)?.toDouble() ?? 0,
        otherDeduct: (j['otherDeduct'] as num?)?.toDouble() ?? 0,
        ssoEnabled: j['ssoEnabled'] as bool? ?? true,
        ssoManualOverride: j['ssoManualOverride'] as bool? ?? false,
        ssoEmployee: (j['ssoEmployee'] as num?)?.toDouble() ?? 0,
        ssoEmployer: (j['ssoEmployer'] as num?)?.toDouble() ?? (j['ssoEmployee'] as num?)?.toDouble() ?? 0,
        grossPay: (j['grossPay'] as num?)?.toDouble() ?? 0,
        netPay: (j['netPay'] as num?)?.toDouble() ?? 0,
        note: j['note'] as String? ?? '',
      );
}

class ErpPayrollRunModel {
  final String id;
  final String runCode;
  final String title;
  final String cycleType;
  final String periodStart;
  final String periodEnd;
  final String payDate;
  final String paymentChannel;
  final String status;
  final double totalGross;
  final double totalSso;
  final double totalNetPay;
  final String note;
  final List<ErpPayrollItemModel> items;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus;

  const ErpPayrollRunModel({
    required this.id,
    required this.runCode,
    required this.title,
    this.cycleType = 'SECOND_HALF',
    required this.periodStart,
    required this.periodEnd,
    required this.payDate,
    this.paymentChannel = 'ALL',
    this.status = 'DRAFT',
    this.totalGross = 0,
    this.totalSso = 0,
    this.totalNetPay = 0,
    this.note = '',
    this.items = const [],
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'synced',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'runCode': runCode,
        'title': title,
        'cycleType': cycleType,
        'periodStart': periodStart,
        'periodEnd': periodEnd,
        'payDate': payDate,
        'paymentChannel': paymentChannel,
        'status': status,
        'totalGross': totalGross,
        'totalSso': totalSso,
        'totalNetPay': totalNetPay,
        'note': note,
        'items': items.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'run_code': runCode,
        'title': title,
        'period_start': periodStart,
        'payload_json': jsonEncode(toJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpPayrollRunModel.fromCloudJson(Map<String, dynamic> j, {String syncStatus = 'synced'}) {
    final rawItems = j['items'] as List<dynamic>? ?? const [];
    return ErpPayrollRunModel(
      id: j['id'] as String,
      runCode: j['runCode'] as String? ?? '',
      title: j['title'] as String? ?? '',
      cycleType: j['cycleType'] as String? ?? 'SECOND_HALF',
      periodStart: j['periodStart'] as String? ?? '',
      periodEnd: j['periodEnd'] as String? ?? '',
      payDate: j['payDate'] as String? ?? '',
      paymentChannel: j['paymentChannel'] as String? ?? 'ALL',
      status: j['status'] as String? ?? 'DRAFT',
      totalGross: (j['totalGross'] as num?)?.toDouble() ?? 0,
      totalSso: (j['totalSso'] as num?)?.toDouble() ?? 0,
      totalNetPay: (j['totalNetPay'] as num?)?.toDouble() ?? 0,
      note: j['note'] as String? ?? '',
      items: rawItems
          .map((e) => ErpPayrollItemModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      deletedAt: j['deletedAt'] as String?,
      syncStatus: syncStatus,
    );
  }

  factory ErpPayrollRunModel.fromDbMap(Map<String, dynamic> m) =>
      ErpPayrollRunModel.fromCloudJson(
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );
}

class ErpExpenseModel {
  final String id;
  final String expNumber;
  final String expenseDate;
  final String? vendorContactId;
  final String vendorName;
  final String vendorTaxId;
  final String vendorAddress;
  final String category;
  final String description;
  final String referenceNo;
  final String vatMode;
  final double vatRate;
  final double amountBeforeVat;
  final double vatAmount;
  final double totalAmount;
  final double whtRate;
  final double whtAmount;
  final double netPaid;
  final String paymentMethod;
  final String status;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus;

  const ErpExpenseModel({
    required this.id,
    required this.expNumber,
    required this.expenseDate,
    this.vendorContactId,
    required this.vendorName,
    this.vendorTaxId = '',
    this.vendorAddress = '',
    this.category = 'ค่าวัสดุอุปกรณ์ (อลูมิเนียม/กระจก/ฮาร์ดแวร์)',
    required this.description,
    this.referenceNo = '',
    this.vatMode = 'NO_VAT',
    this.vatRate = 7.0,
    this.amountBeforeVat = 0,
    this.vatAmount = 0,
    this.totalAmount = 0,
    this.whtRate = 0,
    this.whtAmount = 0,
    this.netPaid = 0,
    this.paymentMethod = 'TRANSFER',
    this.status = 'PAID',
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'expNumber': expNumber,
        'expenseDate': expenseDate,
        'vendorContactId': vendorContactId,
        'vendorName': vendorName,
        'vendorTaxId': vendorTaxId,
        'vendorAddress': vendorAddress,
        'category': category,
        'description': description,
        'referenceNo': referenceNo,
        'vatMode': vatMode,
        'vatRate': vatRate,
        'amountBeforeVat': amountBeforeVat,
        'vatAmount': vatAmount,
        'totalAmount': totalAmount,
        'whtRate': whtRate,
        'whtAmount': whtAmount,
        'netPaid': netPaid,
        'paymentMethod': paymentMethod,
        'status': status,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'exp_number': expNumber,
        'expense_date': expenseDate,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpExpenseModel.fromCloudJson(Map<String, dynamic> j, {String syncStatus = 'synced'}) =>
      ErpExpenseModel(
        id: j['id'] as String,
        expNumber: j['expNumber'] as String? ?? '',
        expenseDate: j['expenseDate'] as String? ?? '',
        vendorContactId: j['vendorContactId'] as String?,
        vendorName: j['vendorName'] as String? ?? '',
        vendorTaxId: j['vendorTaxId'] as String? ?? '',
        vendorAddress: j['vendorAddress'] as String? ?? '',
        category: j['category'] as String? ?? '',
        description: j['description'] as String? ?? '',
        referenceNo: j['referenceNo'] as String? ?? '',
        vatMode: j['vatMode'] as String? ?? 'NO_VAT',
        vatRate: (j['vatRate'] as num?)?.toDouble() ?? 7.0,
        amountBeforeVat: (j['amountBeforeVat'] as num?)?.toDouble() ?? 0,
        vatAmount: (j['vatAmount'] as num?)?.toDouble() ?? 0,
        totalAmount: (j['totalAmount'] as num?)?.toDouble() ?? 0,
        whtRate: (j['whtRate'] as num?)?.toDouble() ?? 0,
        whtAmount: (j['whtAmount'] as num?)?.toDouble() ?? 0,
        netPaid: (j['netPaid'] as num?)?.toDouble() ?? 0,
        paymentMethod: j['paymentMethod'] as String? ?? 'TRANSFER',
        status: j['status'] as String? ?? 'PAID',
        note: j['note'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: syncStatus,
      );

  factory ErpExpenseModel.fromDbMap(Map<String, dynamic> m) =>
      ErpExpenseModel.fromCloudJson(
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );
}

class ErpWhtCertModel {
  final String id;
  final String certNumber;
  final String bookNo;
  final String seqNo;
  final String formType; // PND3 | PND53 | PND1A
  final String? payeeContactId;
  final String payeeName;
  final String payeeTaxId;
  final String payeeAddress;
  final String paymentDate;
  final String incomeTypeCode;
  final String incomeDescription;
  final double amountPaid;
  final double whtRate;
  final double whtAmount;
  final String bahtText;
  final String payerCondition;
  final String? linkedExpenseId;
  final String status;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus;

  const ErpWhtCertModel({
    required this.id,
    required this.certNumber,
    this.bookNo = '',
    this.seqNo = '',
    this.formType = 'PND3',
    this.payeeContactId,
    required this.payeeName,
    this.payeeTaxId = '',
    this.payeeAddress = '',
    required this.paymentDate,
    this.incomeTypeCode = '40_8_SERVICE',
    this.incomeDescription = 'ค่าจ้างทำของ / ค่าบริการติดตั้ง',
    this.amountPaid = 0,
    this.whtRate = 3.0,
    this.whtAmount = 0,
    this.bahtText = '',
    this.payerCondition = 'WITHHOLD',
    this.linkedExpenseId,
    this.status = 'ISSUED',
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'certNumber': certNumber,
        'bookNo': bookNo,
        'seqNo': seqNo,
        'formType': formType,
        'payeeContactId': payeeContactId,
        'payeeName': payeeName,
        'payeeTaxId': payeeTaxId,
        'payeeAddress': payeeAddress,
        'paymentDate': paymentDate,
        'incomeTypeCode': incomeTypeCode,
        'incomeDescription': incomeDescription,
        'amountPaid': amountPaid,
        'whtRate': whtRate,
        'whtAmount': whtAmount,
        'bahtText': bahtText,
        'payerCondition': payerCondition,
        'linkedExpenseId': linkedExpenseId,
        'status': status,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'cert_number': certNumber,
        'payment_date': paymentDate,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpWhtCertModel.fromCloudJson(Map<String, dynamic> j, {String syncStatus = 'synced'}) =>
      ErpWhtCertModel(
        id: j['id'] as String,
        certNumber: j['certNumber'] as String? ?? '',
        bookNo: j['bookNo'] as String? ?? '',
        seqNo: j['seqNo'] as String? ?? '',
        formType: j['formType'] as String? ?? 'PND3',
        payeeContactId: j['payeeContactId'] as String?,
        payeeName: j['payeeName'] as String? ?? '',
        payeeTaxId: j['payeeTaxId'] as String? ?? '',
        payeeAddress: j['payeeAddress'] as String? ?? '',
        paymentDate: j['paymentDate'] as String? ?? '',
        incomeTypeCode: j['incomeTypeCode'] as String? ?? '40_8_SERVICE',
        incomeDescription: j['incomeDescription'] as String? ?? 'ค่าจ้างทำของ / ค่าบริการติดตั้ง',
        amountPaid: (j['amountPaid'] as num?)?.toDouble() ?? 0,
        whtRate: (j['whtRate'] as num?)?.toDouble() ?? 3.0,
        whtAmount: (j['whtAmount'] as num?)?.toDouble() ?? 0,
        bahtText: j['bahtText'] as String? ?? '',
        payerCondition: j['payerCondition'] as String? ?? 'WITHHOLD',
        linkedExpenseId: j['linkedExpenseId'] as String?,
        status: j['status'] as String? ?? 'ISSUED',
        note: j['note'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: syncStatus,
      );

  factory ErpWhtCertModel.fromDbMap(Map<String, dynamic> m) =>
      ErpWhtCertModel.fromCloudJson(
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );
}

// =============================================================================
// PHASE 3 (v0.3.0) — HARDWARE INVENTORY & STOCK CONTROL MODELS
// =============================================================================

/// Deterministic catalog ID — 100% parity with Web `buildHardwareCatalogItemId`
/// in `src/lib/erp-inventory.ts` (e.g. `'AKL-SMBF001'` -> `'hw_akl_smbf001'`).
String buildHardwareCatalogItemId(String skuCode) {
  final slug = skuCode
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return 'hw_${slug.isEmpty ? 'item' : slug}';
}

String normalizeInventorySkuKey(String raw) => raw.trim().toUpperCase();

const Set<String> _nonMultiColorHardwareNotes = <String>{
  'GET ON PAT. 300D',
  'Mill',
  'ดำ',
  'พร้อมแขนและจุดหมุนบน-ล่าง',
  'พร้อมไส้กุญแจ',
  'ยางดำ',
  'ล้อไนล่อนคู่ 8 ล้อ',
  'สีดำ (ม้วนมาตรฐาน)',
  'สเตนเลส 304',
  'สแตนเลส PBM',
  'สแตนเลส ซ้าย-ขวา',
  'ไม่มีสี',
};

/// Splits a combined multi-color `colorNote` (e.g. `'ขาว, ดำ'`, `'ขาว / ดำ / ชา / บรอนซ์'`,
/// `'สเตนเลสเงา (PS) / ด้าน (SS)'`) into distinct single-color labels.
/// Must remain 100% 1:1 with `splitHardwareCatalogColors` in `src/lib/erp-inventory.ts`.
List<String> splitHardwareCatalogColors(String rawColorNote) {
  var c = rawColorNote.trim();
  if (c.isEmpty) return const [''];
  if (_nonMultiColorHardwareNotes.contains(c)) return [c];
  if (c == 'สเตนเลสเงา (PS) / ด้าน (SS)') {
    return const ['สเตนเลสเงา (PS)', 'สเตนเลสด้าน (SS)'];
  }

  var suffixMod = '';
  final lrMatch = RegExp(r'^(.+?)\s*(\((?:ซ้าย|ขวา)[^)]*\))$').firstMatch(c);
  if (lrMatch != null) {
    final head = lrMatch.group(1)!.trim();
    if (head.contains('/') || head.contains(',')) {
      c = head;
      suffixMod = ' ${lrMatch.group(2)!.trim()}';
    }
  }

  if (!c.contains(',') && !c.contains('/')) {
    return ['$c$suffixMod'];
  }

  final parts = c
      .split(RegExp(r'[,/]'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length <= 1) {
    return ['$c$suffixMod'];
  }

  return parts.map((p) {
    var clean = p;
    if (clean.startsWith('สี') && clean != 'สีดำ (ม้วนมาตรฐาน)') {
      final stripped = clean.substring(2).trim();
      if (stripped.isNotEmpty) clean = stripped;
    }
    return '$clean$suffixMod';
  }).toList();
}

/// Deterministic uppercase SKU suffix for a color label (1:1 with Web `hardwareColorVariantSuffix`).
String hardwareColorVariantSuffix(String colorLabel) {
  final s = colorLabel.trim();
  if (s.contains('สเตนเลสด้าน') || s.contains('(SS)')) return 'SS';
  if (s.contains('สเตนเลสเงา') || s.contains('(PS)')) return 'PS';
  if (s.startsWith('ขาว')) return 'WHT';
  if (s.startsWith('ดำ')) return 'BLK';
  if (s.startsWith('เงิน')) return 'SLV';
  if (s.startsWith('ชา')) return 'BRN';
  if (s.startsWith('บรอนซ์')) return 'BRZ';
  if (s.startsWith('เทา')) return 'GRY';
  if (s.startsWith('ไม่มีสี')) return 'RAW';
  final slug = s.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '').toUpperCase();
  return slug.isEmpty ? 'VAR' : slug;
}

/// Strips a trailing `-WHT`/`-BLK`/`-SLV`/`-BRN`/`-BRZ`/`-GRY`/`-RAW`/`-SS`/`-PS` color suffix
/// so image registry and sibling-variant helpers find the base catalog SKU cleanly.
String stripInventoryColorSuffix(String skuCode) {
  return skuCode
      .trim()
      .replaceFirst(
        RegExp(r'-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$', caseSensitive: false),
        '',
      );
}

/// Maps a profile/project color name (e.g. `'ดำด้าน'`, `'อบขาว'`, `'ชา'`, `'เทาซาฮาร่า'`, `'อโนไดซ์'`)
/// to the canonical hardware color suffix (`'BLK'`, `'WHT'`, `'BRN'`, `'GRY'`, `'SLV'`, `'BRZ'`).
String inferInventoryColorSuffix(String rawColorHint) {
  final s = rawColorHint.trim().toLowerCase();
  if (s.isEmpty) return '';
  if (s.contains('สเตนเลสด้าน') || s.contains('(ss)')) return 'SS';
  if (s.contains('สเตนเลสเงา') || s.contains('(ps)')) return 'PS';
  if (s.contains('ดำ') || s.contains('black')) return 'BLK';
  if (s.contains('ขาว') || s.contains('white')) return 'WHT';
  if (s.contains('เทา') || s.contains('ซาฮาร่า') || s.contains('grey') || s.contains('gray')) {
    return 'GRY';
  }
  if (s.contains('ชา')) return 'BRN';
  if (s.contains('บรอนซ์') || s.contains('bronze')) return 'BRZ';
  if (s.contains('เงิน') || s.contains('อโนไดซ์') || s.contains('ธรรมชาติ') || s.contains('silver')) {
    return 'SLV';
  }
  return '';
}

/// Human-friendly badge label for single-color `colorNote` values (e.g. `'ขาว'` -> `'สีขาว'`).
String formatHardwareColorBadgeLabel(String colorNote) {
  final c = colorNote.trim();
  if (c.isEmpty) return '';
  if (const {'ขาว', 'ดำ', 'เงิน', 'ชา', 'บรอนซ์', 'เทา'}.contains(c)) {
    return 'สี$c';
  }
  if (c.startsWith('ขาว (') ||
      c.startsWith('ดำ (') ||
      c.startsWith('บรอนซ์ (') ||
      c.startsWith('ชา (') ||
      c.startsWith('เทา (') ||
      c.startsWith('เงิน (')) {
    return 'สี$c';
  }
  return c;
}

String normalizeInventoryHardwareName(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'[()[\]{}.,/\\\-–—]'), '')
      .replaceAll(RegExp(r'\s+'), '');
}

/// Smart SKU / Name / Color matcher for Project BOM & PO receiving (100% parity with Web).
({ErpInventoryItemModel? item, String matchType}) matchHardwareToInventory({
  String code = '',
  String name = '',
  String colorHint = '',
  required List<ErpInventoryItemModel> inventory,
}) {
  final cleanCode = normalizeInventorySkuKey(code);
  final cleanName = name.trim().toLowerCase();
  final normName = normalizeInventoryHardwareName(name);
  final wantedSuffix = inferInventoryColorSuffix(colorHint);

  if (cleanCode.isNotEmpty) {
    if (wantedSuffix.isNotEmpty) {
      final baseCode = stripInventoryColorSuffix(cleanCode);
      // 1. Exact suffixed SKU match (e.g. AHD-ICSL050-BLK)
      final suffixedCode = '$baseCode-$wantedSuffix';
      for (final it in inventory) {
        if (normalizeInventorySkuKey(it.skuCode) == suffixedCode) {
          return (item: it, matchType: 'CODE');
        }
      }
      // 2. Base SKU whose colorNote matches wantedSuffix (e.g. AHD-ICSL050 whose colorNote is 'ขาว' for WHT)
      for (final it in inventory) {
        final itSku = normalizeInventorySkuKey(it.skuCode);
        if (itSku == baseCode &&
            inferInventoryColorSuffix(it.colorNote) == wantedSuffix) {
          return (item: it, matchType: 'CODE');
        }
      }
    }
    for (final it in inventory) {
      if (normalizeInventorySkuKey(it.skuCode) == cleanCode) {
        return (item: it, matchType: 'CODE');
      }
    }
  }

  if (cleanName.isNotEmpty) {
    for (final it in inventory) {
      if (it.name.trim().toLowerCase() == cleanName) {
        return (item: it, matchType: 'NAME');
      }
    }
  }

  if (normName.length >= 3) {
    for (final it in inventory) {
      if (normalizeInventoryHardwareName(it.name) == normName) {
        return (item: it, matchType: 'NAME');
      }
    }
    if (cleanCode.isEmpty) {
      final upperName = name.toUpperCase();
      for (final it in inventory) {
        final sc = normalizeInventorySkuKey(it.skuCode);
        if (sc.length >= 4 && upperName.contains(sc)) {
          return (item: it, matchType: 'CODE');
        }
      }
    }
  }

  return (item: null, matchType: 'NONE');
}

class ErpInventoryItemModel {
  final String id;
  final String skuCode;
  final String rateKey;
  final String name;
  final String brand;
  final String subCategory;
  final String colorNote;
  final String unit;
  final double unitCost;
  final double qtyOnHand;
  final double minStock;
  final String location;
  final String imageUrl;
  final bool isCustom;
  final bool isActive;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus; // synced | pending

  const ErpInventoryItemModel({
    required this.id,
    required this.skuCode,
    this.rateKey = '',
    required this.name,
    this.brand = 'OTHER',
    this.subCategory = 'ทั่วไป',
    this.colorNote = '',
    this.unit = 'ชิ้น',
    this.unitCost = 0.0,
    this.qtyOnHand = 0.0,
    this.minStock = 0.0,
    this.location = '',
    this.imageUrl = '',
    this.isCustom = false,
    this.isActive = true,
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  bool get isLowStock => qtyOnHand < 0 || (minStock > 0 && qtyOnHand <= minStock);

  double get suggestedReorderQty {
    if (minStock > 0) {
      final target = math.max(minStock * 2.0, minStock + 1.0);
      return math.max(1.0, (target - qtyOnHand).ceilToDouble());
    }
    if (qtyOnHand < 0) {
      return math.max(1.0, qtyOnHand.abs().ceilToDouble());
    }
    return 10.0;
  }

  double get stockValue {
    if (!qtyOnHand.isFinite || !unitCost.isFinite) return 0.0;
    if (qtyOnHand <= 0 || unitCost <= 0) return 0.0;
    final raw = qtyOnHand * unitCost;
    if (!raw.isFinite || raw.abs() > 9e13) return 0.0;
    return (raw * 100.0).round() / 100.0;
  }

  /// Normalizes both `/assets/hardware/foo.jpg` (Web) and `assets/hardware/foo.jpg`
  /// (Flutter asset) cleanly to Flutter asset path `assets/hardware/foo.jpg`.
  String get localAssetImagePath {
    final raw = imageUrl.trim();
    if (raw.isEmpty) return '';
    if (raw.startsWith('/assets/')) return raw.substring(1);
    if (raw.startsWith('assets/')) return raw;
    return raw;
  }

  ErpInventoryItemModel copyWith({
    String? id,
    String? skuCode,
    String? rateKey,
    String? name,
    String? brand,
    String? subCategory,
    String? colorNote,
    String? unit,
    double? unitCost,
    double? qtyOnHand,
    double? minStock,
    String? location,
    String? imageUrl,
    bool? isCustom,
    bool? isActive,
    String? note,
    String? updatedAt,
    String? deletedAt,
    bool clearDeletedAt = false,
    String? syncStatus,
  }) =>
      ErpInventoryItemModel(
        id: id ?? this.id,
        skuCode: skuCode ?? this.skuCode,
        rateKey: rateKey ?? this.rateKey,
        name: name ?? this.name,
        brand: brand ?? this.brand,
        subCategory: subCategory ?? this.subCategory,
        colorNote: colorNote ?? this.colorNote,
        unit: unit ?? this.unit,
        unitCost: unitCost ?? this.unitCost,
        qtyOnHand: qtyOnHand ?? this.qtyOnHand,
        minStock: minStock ?? this.minStock,
        location: location ?? this.location,
        imageUrl: imageUrl ?? this.imageUrl,
        isCustom: isCustom ?? this.isCustom,
        isActive: isActive ?? this.isActive,
        note: note ?? this.note,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
        syncStatus: syncStatus ?? this.syncStatus,
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'skuCode': skuCode,
        'rateKey': rateKey,
        'name': name,
        'brand': brand,
        'subCategory': subCategory,
        'colorNote': colorNote,
        'unit': unit,
        'unitCost': unitCost,
        'qtyOnHand': qtyOnHand,
        'minStock': minStock,
        'location': location,
        'imageUrl': imageUrl,
        'isCustom': isCustom,
        'isActive': isActive,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  factory ErpInventoryItemModel.fromCloudJson(
    Map<String, dynamic> j, {
    String syncStatus = 'synced',
  }) =>
      ErpInventoryItemModel(
        id: j['id'] as String,
        skuCode: j['skuCode'] as String? ?? '',
        rateKey: j['rateKey'] as String? ?? '',
        name: j['name'] as String? ?? '',
        brand: (j['brand'] as String?)?.trim().isNotEmpty == true
            ? (j['brand'] as String).trim()
            : 'OTHER',
        subCategory: (j['subCategory'] as String?)?.trim().isNotEmpty == true
            ? (j['subCategory'] as String).trim()
            : 'ทั่วไป',
        colorNote: j['colorNote'] as String? ?? '',
        unit: (j['unit'] as String?)?.trim().isNotEmpty == true
            ? (j['unit'] as String).trim()
            : 'ชิ้น',
        unitCost: (j['unitCost'] as num?)?.toDouble() ?? 0.0,
        qtyOnHand: (j['qtyOnHand'] as num?)?.toDouble() ?? 0.0,
        minStock: (j['minStock'] as num?)?.toDouble() ?? 0.0,
        location: j['location'] as String? ?? '',
        imageUrl: j['imageUrl'] as String? ?? '',
        isCustom: j['isCustom'] as bool? ?? false,
        isActive: j['isActive'] != false,
        note: j['note'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: syncStatus,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'sku_code': skuCode,
        'name': name,
        'brand': brand,
        'qty_on_hand': qtyOnHand,
        'min_stock': minStock,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpInventoryItemModel.fromDbMap(Map<String, dynamic> m) {
    final decoded = jsonDecode(m['payload_json'] as String) as Map<String, dynamic>;
    final base = ErpInventoryItemModel.fromCloudJson(
      decoded,
      syncStatus: m['sync_status'] as String? ?? 'synced',
    );
    final colQty = (m['qty_on_hand'] as num?)?.toDouble();
    final colMin = (m['min_stock'] as num?)?.toDouble();
    return base.copyWith(
      qtyOnHand: colQty ?? base.qtyOnHand,
      minStock: colMin ?? base.minStock,
      deletedAt: m['deleted_at'] as String?,
      clearDeletedAt: m['deleted_at'] == null,
    );
  }
}

class ErpStockTxnModel {
  final String id;
  final String txnNumber;
  final String itemId;
  final String txnType; // IN | OUT | ADJUST | RETURN
  final double qtyDelta;
  final double qtyBefore;
  final double qtyAfter;
  final double unitCost;
  final String refType; // MANUAL | PO | PROJECT | COUNT
  final String? refId;
  final String refNumber;
  final String note;
  final String actorName;
  final String transactedAt; // YYYY-MM-DD
  final String createdAt;
  final String syncStatus; // synced | pending

  const ErpStockTxnModel({
    required this.id,
    required this.txnNumber,
    required this.itemId,
    required this.txnType,
    required this.qtyDelta,
    this.qtyBefore = 0.0,
    this.qtyAfter = 0.0,
    this.unitCost = 0.0,
    this.refType = 'MANUAL',
    this.refId,
    this.refNumber = '',
    this.note = '',
    this.actorName = '',
    required this.transactedAt,
    required this.createdAt,
    this.syncStatus = 'pending',
  });

  ErpStockTxnModel copyWith({
    String? id,
    String? txnNumber,
    String? itemId,
    String? txnType,
    double? qtyDelta,
    double? qtyBefore,
    double? qtyAfter,
    double? unitCost,
    String? refType,
    String? refId,
    String? refNumber,
    String? note,
    String? actorName,
    String? transactedAt,
    String? createdAt,
    String? syncStatus,
  }) =>
      ErpStockTxnModel(
        id: id ?? this.id,
        txnNumber: txnNumber ?? this.txnNumber,
        itemId: itemId ?? this.itemId,
        txnType: txnType ?? this.txnType,
        qtyDelta: qtyDelta ?? this.qtyDelta,
        qtyBefore: qtyBefore ?? this.qtyBefore,
        qtyAfter: qtyAfter ?? this.qtyAfter,
        unitCost: unitCost ?? this.unitCost,
        refType: refType ?? this.refType,
        refId: refId ?? this.refId,
        refNumber: refNumber ?? this.refNumber,
        note: note ?? this.note,
        actorName: actorName ?? this.actorName,
        transactedAt: transactedAt ?? this.transactedAt,
        createdAt: createdAt ?? this.createdAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'txnNumber': txnNumber,
        'itemId': itemId,
        'txnType': txnType,
        'qtyDelta': qtyDelta,
        'qtyBefore': qtyBefore,
        'qtyAfter': qtyAfter,
        'unitCost': unitCost,
        'refType': refType,
        'refId': refId,
        'refNumber': refNumber,
        'note': note,
        'actorName': actorName,
        'transactedAt': transactedAt,
        'createdAt': createdAt,
      };

  factory ErpStockTxnModel.fromCloudJson(
    Map<String, dynamic> j, {
    String syncStatus = 'synced',
  }) =>
      ErpStockTxnModel(
        id: j['id'] as String,
        txnNumber: j['txnNumber'] as String? ?? '',
        itemId: j['itemId'] as String? ?? '',
        txnType: (j['txnType'] as String? ?? 'IN').trim().toUpperCase(),
        qtyDelta: (j['qtyDelta'] as num?)?.toDouble() ?? 0.0,
        qtyBefore: (j['qtyBefore'] as num?)?.toDouble() ?? 0.0,
        qtyAfter: (j['qtyAfter'] as num?)?.toDouble() ?? 0.0,
        unitCost: (j['unitCost'] as num?)?.toDouble() ?? 0.0,
        refType: (j['refType'] as String? ?? 'MANUAL').trim().toUpperCase(),
        refId: j['refId'] as String?,
        refNumber: j['refNumber'] as String? ?? '',
        note: j['note'] as String? ?? '',
        actorName: j['actorName'] as String? ?? '',
        transactedAt: j['transactedAt'] as String? ?? '',
        createdAt: j['createdAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        syncStatus: syncStatus,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'txn_number': txnNumber,
        'item_id': itemId,
        'txn_type': txnType,
        'ref_type': refType,
        'ref_id': refId,
        'transacted_at': transactedAt,
        'payload_json': jsonEncode(toCloudJson()),
        'created_at': createdAt,
        'sync_status': syncStatus,
      };

  factory ErpStockTxnModel.fromDbMap(Map<String, dynamic> m) =>
      ErpStockTxnModel.fromCloudJson(
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>,
        syncStatus: m['sync_status'] as String? ?? 'synced',
      );
}

// =============================================================================
// PHASE 4 (v0.3.26) — SHOP TOOL STOCK & CHECKOUT / RETURN MANAGEMENT MODELS
// =============================================================================

const List<String> kDefaultToolCategories = <String>[
  'เครื่องมือไฟฟ้า',
  'เครื่องมือไร้สาย/แบตเตอรี่',
  'เครื่องมือตัด/เจาะ',
  'เครื่องมือวัด/ระดับ',
  'เครื่องมือมือ (Hand Tools)',
  'บันได/นั่งร้าน/เซฟตี้',
  'อื่นๆ',
];

class ErpToolItemModel {
  final String id;
  final String toolCode;
  final String name;
  final String category;
  final String brandModel;
  final String unit;
  final double totalQty;
  final double checkedOutQty;
  final double maintenanceQty;
  final String location;
  final String imageUrl;
  final bool isActive;
  final String note;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus; // synced | pending

  const ErpToolItemModel({
    required this.id,
    required this.toolCode,
    required this.name,
    this.category = 'เครื่องมือไฟฟ้า',
    this.brandModel = '',
    this.unit = 'เครื่อง',
    this.totalQty = 1.0,
    this.checkedOutQty = 0.0,
    this.maintenanceQty = 0.0,
    this.location = '',
    this.imageUrl = '',
    this.isActive = true,
    this.note = '',
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  double get availableQty {
    final rem = totalQty - checkedOutQty - maintenanceQty;
    if (!rem.isFinite || rem <= 0) return 0.0;
    return (rem * 100.0).round() / 100.0;
  }

  String get localAssetImagePath {
    final raw = imageUrl.trim();
    if (raw.isEmpty) return '';
    if (raw.startsWith('/assets/')) return raw.substring(1);
    return raw;
  }

  ErpToolItemModel copyWith({
    String? id,
    String? toolCode,
    String? name,
    String? category,
    String? brandModel,
    String? unit,
    double? totalQty,
    double? checkedOutQty,
    double? maintenanceQty,
    String? location,
    String? imageUrl,
    bool? isActive,
    String? note,
    String? updatedAt,
    String? deletedAt,
    bool clearDeletedAt = false,
    String? syncStatus,
  }) =>
      ErpToolItemModel(
        id: id ?? this.id,
        toolCode: toolCode ?? this.toolCode,
        name: name ?? this.name,
        category: category ?? this.category,
        brandModel: brandModel ?? this.brandModel,
        unit: unit ?? this.unit,
        totalQty: totalQty ?? this.totalQty,
        checkedOutQty: checkedOutQty ?? this.checkedOutQty,
        maintenanceQty: maintenanceQty ?? this.maintenanceQty,
        location: location ?? this.location,
        imageUrl: imageUrl ?? this.imageUrl,
        isActive: isActive ?? this.isActive,
        note: note ?? this.note,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
        syncStatus: syncStatus ?? this.syncStatus,
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'toolCode': toolCode,
        'name': name,
        'category': category,
        'brandModel': brandModel,
        'unit': unit,
        'totalQty': totalQty,
        'checkedOutQty': checkedOutQty,
        'maintenanceQty': maintenanceQty,
        'location': location,
        'imageUrl': imageUrl,
        'isActive': isActive,
        'note': note,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  factory ErpToolItemModel.fromCloudJson(
    Map<String, dynamic> j, {
    String syncStatus = 'synced',
  }) =>
      ErpToolItemModel(
        id: j['id'] as String,
        toolCode: j['toolCode'] as String? ?? '',
        name: j['name'] as String? ?? '',
        category: (j['category'] as String?)?.trim().isNotEmpty == true
            ? (j['category'] as String).trim()
            : 'เครื่องมือไฟฟ้า',
        brandModel: j['brandModel'] as String? ?? '',
        unit: (j['unit'] as String?)?.trim().isNotEmpty == true
            ? (j['unit'] as String).trim()
            : 'เครื่อง',
        totalQty: (j['totalQty'] as num?)?.toDouble() ?? 1.0,
        checkedOutQty: (j['checkedOutQty'] as num?)?.toDouble() ?? 0.0,
        maintenanceQty: (j['maintenanceQty'] as num?)?.toDouble() ?? 0.0,
        location: j['location'] as String? ?? '',
        imageUrl: j['imageUrl'] as String? ?? '',
        isActive: j['isActive'] != false,
        note: j['note'] as String? ?? '',
        updatedAt:
            j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
        deletedAt: j['deletedAt'] as String?,
        syncStatus: syncStatus,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'tool_code': toolCode,
        'name': name,
        'category': category,
        'total_qty': totalQty,
        'checked_out_qty': checkedOutQty,
        'maintenance_qty': maintenanceQty,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpToolItemModel.fromDbMap(Map<String, dynamic> m) {
    final decoded =
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>;
    final base = ErpToolItemModel.fromCloudJson(
      decoded,
      syncStatus: m['sync_status'] as String? ?? 'synced',
    );
    return base.copyWith(
      totalQty: (m['total_qty'] as num?)?.toDouble() ?? base.totalQty,
      checkedOutQty:
          (m['checked_out_qty'] as num?)?.toDouble() ?? base.checkedOutQty,
      maintenanceQty:
          (m['maintenance_qty'] as num?)?.toDouble() ?? base.maintenanceQty,
      deletedAt: m['deleted_at'] as String?,
      clearDeletedAt: m['deleted_at'] == null,
    );
  }
}

class ErpToolCheckoutModel {
  final String id;
  final String checkoutNo;
  final String slipNo;
  final String toolId;
  final String status; // OPEN | RETURNED
  final double qtyOut;
  final double qtyReturned;
  final double damagedQty;
  final String? borrowerId;
  final String borrowerName;
  final String returnerName;
  final String? projectId;
  final String projectName;
  final String checkoutDate; // YYYY-MM-DD
  final String dueDate;
  final String returnedDate;
  final String returnCondition; // GOOD | DAMAGED | LOST
  final String checkedOutBy;
  final String returnedBy;
  final String receiverSignature;
  final String issuerSignature;
  final String returnerSignature;
  final String returnReceiverSignature;
  final String note;
  final String returnNote;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;
  final String syncStatus; // synced | pending

  const ErpToolCheckoutModel({
    required this.id,
    required this.checkoutNo,
    this.slipNo = '',
    required this.toolId,
    this.status = 'OPEN',
    this.qtyOut = 1.0,
    this.qtyReturned = 0.0,
    this.damagedQty = 0.0,
    this.borrowerId,
    required this.borrowerName,
    this.returnerName = '',
    this.projectId,
    this.projectName = '',
    required this.checkoutDate,
    this.dueDate = '',
    this.returnedDate = '',
    this.returnCondition = 'GOOD',
    this.checkedOutBy = '',
    this.returnedBy = '',
    this.receiverSignature = '',
    this.issuerSignature = '',
    this.returnerSignature = '',
    this.returnReceiverSignature = '',
    this.note = '',
    this.returnNote = '',
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  String get effectiveSlipNo =>
      slipNo.trim().isNotEmpty ? slipNo.trim() : checkoutNo;

  double get openRemainingQty {
    if (status.toUpperCase() == 'RETURNED') return 0.0;
    final rem = qtyOut - qtyReturned;
    if (!rem.isFinite || rem <= 0) return 0.0;
    return (rem * 100.0).round() / 100.0;
  }

  ErpToolCheckoutModel copyWith({
    String? id,
    String? checkoutNo,
    String? slipNo,
    String? toolId,
    String? status,
    double? qtyOut,
    double? qtyReturned,
    double? damagedQty,
    String? borrowerId,
    String? borrowerName,
    String? returnerName,
    String? projectId,
    String? projectName,
    String? checkoutDate,
    String? dueDate,
    String? returnedDate,
    String? returnCondition,
    String? checkedOutBy,
    String? returnedBy,
    String? receiverSignature,
    String? issuerSignature,
    String? returnerSignature,
    String? returnReceiverSignature,
    String? note,
    String? returnNote,
    String? createdAt,
    String? updatedAt,
    String? deletedAt,
    bool clearDeletedAt = false,
    String? syncStatus,
  }) =>
      ErpToolCheckoutModel(
        id: id ?? this.id,
        checkoutNo: checkoutNo ?? this.checkoutNo,
        slipNo: slipNo ?? this.slipNo,
        toolId: toolId ?? this.toolId,
        status: status ?? this.status,
        qtyOut: qtyOut ?? this.qtyOut,
        qtyReturned: qtyReturned ?? this.qtyReturned,
        damagedQty: damagedQty ?? this.damagedQty,
        borrowerId: borrowerId ?? this.borrowerId,
        borrowerName: borrowerName ?? this.borrowerName,
        returnerName: returnerName ?? this.returnerName,
        projectId: projectId ?? this.projectId,
        projectName: projectName ?? this.projectName,
        checkoutDate: checkoutDate ?? this.checkoutDate,
        dueDate: dueDate ?? this.dueDate,
        returnedDate: returnedDate ?? this.returnedDate,
        returnCondition: returnCondition ?? this.returnCondition,
        checkedOutBy: checkedOutBy ?? this.checkedOutBy,
        returnedBy: returnedBy ?? this.returnedBy,
        receiverSignature: receiverSignature ?? this.receiverSignature,
        issuerSignature: issuerSignature ?? this.issuerSignature,
        returnerSignature: returnerSignature ?? this.returnerSignature,
        returnReceiverSignature:
            returnReceiverSignature ?? this.returnReceiverSignature,
        note: note ?? this.note,
        returnNote: returnNote ?? this.returnNote,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
        syncStatus: syncStatus ?? this.syncStatus,
      );

  Map<String, dynamic> toCloudJson() => {
        'id': id,
        'checkoutNo': checkoutNo,
        'slipNo': effectiveSlipNo,
        'toolId': toolId,
        'status': status,
        'qtyOut': qtyOut,
        'qtyReturned': qtyReturned,
        'damagedQty': damagedQty,
        'borrowerId': borrowerId,
        'borrowerName': borrowerName,
        'returnerName': returnerName,
        'projectId': projectId,
        'projectName': projectName,
        'checkoutDate': checkoutDate,
        'dueDate': dueDate,
        'returnedDate': returnedDate,
        'returnCondition': returnCondition,
        'checkedOutBy': checkedOutBy,
        'returnedBy': returnedBy,
        'receiverSignature': receiverSignature,
        'issuerSignature': issuerSignature,
        'returnerSignature': returnerSignature,
        'returnReceiverSignature': returnReceiverSignature,
        'note': note,
        'returnNote': returnNote,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  factory ErpToolCheckoutModel.fromCloudJson(
    Map<String, dynamic> j, {
    String syncStatus = 'synced',
  }) {
    final checkoutNo = j['checkoutNo'] as String? ?? '';
    final rawSlip = (j['slipNo'] as String? ?? '').trim();
    return ErpToolCheckoutModel(
      id: j['id'] as String,
      checkoutNo: checkoutNo,
      slipNo: rawSlip.isNotEmpty ? rawSlip : checkoutNo,
      toolId: j['toolId'] as String? ?? '',
      status: (j['status'] as String? ?? 'OPEN').trim().toUpperCase(),
      qtyOut: (j['qtyOut'] as num?)?.toDouble() ?? 1.0,
      qtyReturned: (j['qtyReturned'] as num?)?.toDouble() ?? 0.0,
      damagedQty: (j['damagedQty'] as num?)?.toDouble() ?? 0.0,
      borrowerId: j['borrowerId'] as String?,
      borrowerName: j['borrowerName'] as String? ?? '',
      returnerName: j['returnerName'] as String? ?? '',
      projectId: j['projectId'] as String?,
      projectName: j['projectName'] as String? ?? '',
      checkoutDate: j['checkoutDate'] as String? ?? '',
      dueDate: j['dueDate'] as String? ?? '',
      returnedDate: j['returnedDate'] as String? ?? '',
      returnCondition:
          (j['returnCondition'] as String? ?? 'GOOD').trim().toUpperCase(),
      checkedOutBy: j['checkedOutBy'] as String? ?? '',
      returnedBy: j['returnedBy'] as String? ?? '',
      receiverSignature: j['receiverSignature'] as String? ?? '',
      issuerSignature: j['issuerSignature'] as String? ?? '',
      returnerSignature: j['returnerSignature'] as String? ?? '',
      returnReceiverSignature: j['returnReceiverSignature'] as String? ?? '',
      note: j['note'] as String? ?? '',
      returnNote: j['returnNote'] as String? ?? '',
      createdAt:
          j['createdAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      updatedAt:
          j['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      deletedAt: j['deletedAt'] as String?,
      syncStatus: syncStatus,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'checkout_no': checkoutNo,
        'tool_id': toolId,
        'status': status,
        'borrower_name': borrowerName,
        'checkout_date': checkoutDate,
        'payload_json': jsonEncode(toCloudJson()),
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_status': syncStatus,
      };

  factory ErpToolCheckoutModel.fromDbMap(Map<String, dynamic> m) {
    final decoded =
        jsonDecode(m['payload_json'] as String) as Map<String, dynamic>;
    final base = ErpToolCheckoutModel.fromCloudJson(
      decoded,
      syncStatus: m['sync_status'] as String? ?? 'synced',
    );
    return base.copyWith(
      status: (m['status'] as String?) ?? base.status,
      deletedAt: m['deleted_at'] as String?,
      clearDeletedAt: m['deleted_at'] == null,
    );
  }
}
