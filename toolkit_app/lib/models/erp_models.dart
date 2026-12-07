import 'dart:convert';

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

class ErpDocumentModel {
  final String id;
  final String docType; // QT | BL | TIV | RC | CN | DN | PO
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
    this.items = const [],
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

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
