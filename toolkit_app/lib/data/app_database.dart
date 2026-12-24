import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../engine/bin_packer.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
import '../models/erp_models.dart';
import 'alupro_image_registry.dart';

class CustomPriceOverride {
  final String skuKey;
  final String brand;
  final String code;
  final String name;
  final String thickness;
  final String color;
  final double stockM;
  final double pricePerBar;
  final bool inStock;

  const CustomPriceOverride({
    required this.skuKey,
    required this.brand,
    required this.code,
    required this.name,
    required this.thickness,
    required this.color,
    required this.stockM,
    required this.pricePerBar,
    this.inStock = true,
  });

  Map<String, dynamic> toMap({String? updatedAt}) => {
        'sku_key': skuKey,
        'brand': brand,
        'code': code,
        'name': name,
        'thickness': thickness,
        'color': color,
        'stock_m': stockM,
        'price_per_bar': pricePerBar,
        'in_stock': inStock ? 1 : 0,
        'updated_at': updatedAt ?? DateTime.now().toUtc().toIso8601String(),
      };

  static double _safeStockM(num? raw) {
    final v = raw?.toDouble() ?? 6.4;
    return (v.isFinite && v > 0.0) ? v : 6.4;
  }

  static double _safeNonNegPrice(num? raw) {
    final v = raw?.toDouble() ?? 0.0;
    return (v.isFinite && v >= 0.0) ? v : 0.0;
  }

  factory CustomPriceOverride.fromMap(Map<String, dynamic> m) =>
      CustomPriceOverride(
        skuKey: m['sku_key'] as String,
        brand: m['brand'] as String,
        code: m['code'] as String,
        name: m['name'] as String? ?? '',
        thickness: m['thickness'] as String,
        color: m['color'] as String,
        stockM: _safeStockM(m['stock_m'] as num?),
        pricePerBar: _safeNonNegPrice(m['price_per_bar'] as num?),
        inStock: (m['in_stock'] as int? ?? 1) == 1,
      );

  Map<String, dynamic> toJson() => {
        'skuKey': skuKey,
        'brand': brand,
        'code': code,
        'name': name,
        'thickness': thickness,
        'color': color,
        'stockM': _safeStockM(stockM),
        'pricePerBar': _safeNonNegPrice(pricePerBar),
        'inStock': inStock,
      };

  factory CustomPriceOverride.fromJson(Map<String, dynamic> j) =>
      CustomPriceOverride(
        skuKey: j['skuKey'] as String,
        brand: j['brand'] as String,
        code: j['code'] as String,
        name: j['name'] as String? ?? '',
        thickness: j['thickness'] as String,
        color: j['color'] as String,
        stockM: _safeStockM(j['stockM'] as num?),
        pricePerBar: _safeNonNegPrice(j['pricePerBar'] as num?),
        inStock: j['inStock'] as bool? ?? true,
      );
}

class CustomMaterialRateOverride {
  final String rateKey;
  final String category; // 'GLASS' | 'HARDWARE'
  final String code;
  final String name;
  final String unit;
  final double price;

  const CustomMaterialRateOverride({
    required this.rateKey,
    required this.category,
    required this.code,
    required this.name,
    required this.unit,
    required this.price,
  });

  static double _safeNonNegPrice(num? raw) {
    final v = raw?.toDouble() ?? 0.0;
    return (v.isFinite && v >= 0.0) ? v : 0.0;
  }

  Map<String, dynamic> toMap({String? updatedAt}) => {
        'rate_key': rateKey,
        'category': category,
        'code': code,
        'name': name,
        'unit': unit,
        'price': price,
        'updated_at': updatedAt ?? DateTime.now().toUtc().toIso8601String(),
      };

  factory CustomMaterialRateOverride.fromMap(Map<String, dynamic> m) =>
      CustomMaterialRateOverride(
        rateKey: m['rate_key'] as String,
        category: m['category'] as String,
        code: m['code'] as String? ?? '',
        name: m['name'] as String? ?? '',
        unit: m['unit'] as String? ?? 'ชิ้น',
        price: _safeNonNegPrice(m['price'] as num?),
      );

  Map<String, dynamic> toJson() => {
        'rateKey': rateKey,
        'category': category,
        'code': code,
        'name': name,
        'unit': unit,
        'price': _safeNonNegPrice(price),
      };

  factory CustomMaterialRateOverride.fromJson(Map<String, dynamic> j) =>
      CustomMaterialRateOverride(
        rateKey: j['rateKey'] as String,
        category: j['category'] as String,
        code: j['code'] as String? ?? '',
        name: j['name'] as String? ?? '',
        unit: j['unit'] as String? ?? 'ชิ้น',
        price: _safeNonNegPrice(j['price'] as num?),
      );
}

class ProjectQuotationCustomerDraft {
  final String docTitle;
  final String customerName;
  final String customerEntityType; // 'CORPORATE' | 'INDIVIDUAL' | ''
  final String customerTaxId;
  final String customerBranch;
  final String customerAddress;
  final String customerPostalCode;
  final String customerContactPerson;
  final String customerContact;
  final String customerEmail;
  final String projectName;
  final String projectLocation;
  final String updatedAt;

  const ProjectQuotationCustomerDraft({
    this.docTitle = '',
    this.customerName = '',
    this.customerEntityType = '',
    this.customerTaxId = '',
    this.customerBranch = '',
    this.customerAddress = '',
    this.customerPostalCode = '',
    this.customerContactPerson = '',
    this.customerContact = '',
    this.customerEmail = '',
    this.projectName = '',
    this.projectLocation = '',
    this.updatedAt = '',
  });

  bool get hasAnyCustomerDetail =>
      customerName.trim().isNotEmpty ||
      customerTaxId.trim().isNotEmpty ||
      customerAddress.trim().isNotEmpty ||
      customerPostalCode.trim().isNotEmpty ||
      customerContactPerson.trim().isNotEmpty ||
      customerContact.trim().isNotEmpty ||
      customerEmail.trim().isNotEmpty ||
      projectLocation.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'docTitle': docTitle,
        'customerName': customerName,
        'customerEntityType': customerEntityType,
        'customerTaxId': customerTaxId,
        'customerBranch': customerBranch,
        'customerAddress': customerAddress,
        'customerPostalCode': customerPostalCode,
        'customerContactPerson': customerContactPerson,
        'customerContact': customerContact,
        'customerEmail': customerEmail,
        'projectName': projectName,
        'projectLocation': projectLocation,
        'updatedAt': updatedAt.isNotEmpty
            ? updatedAt
            : DateTime.now().toUtc().toIso8601String(),
      };

  factory ProjectQuotationCustomerDraft.fromJson(Map<String, dynamic> j) =>
      ProjectQuotationCustomerDraft(
        docTitle: j['docTitle'] as String? ?? '',
        customerName: j['customerName'] as String? ?? '',
        customerEntityType: j['customerEntityType'] as String? ?? '',
        customerTaxId: j['customerTaxId'] as String? ?? '',
        customerBranch: j['customerBranch'] as String? ?? '',
        customerAddress: j['customerAddress'] as String? ?? '',
        customerPostalCode: j['customerPostalCode'] as String? ?? '',
        customerContactPerson: j['customerContactPerson'] as String? ?? '',
        customerContact: j['customerContact'] as String? ?? '',
        customerEmail: j['customerEmail'] as String? ?? '',
        projectName: j['projectName'] as String? ?? '',
        projectLocation: j['projectLocation'] as String? ?? '',
        updatedAt: j['updatedAt'] as String? ?? '',
      );
}

class SavedCustomerHistoryEntry {
  final String customerName;
  final String customerEntityType;
  final String customerTaxId;
  final String customerBranch;
  final String customerAddress;
  final String customerPostalCode;
  final String customerContactPerson;
  final String customerContact;
  final String customerEmail;
  final String projectLocation;
  final String sourceLabel;

  const SavedCustomerHistoryEntry({
    required this.customerName,
    this.customerEntityType = '',
    this.customerTaxId = '',
    this.customerBranch = '',
    this.customerAddress = '',
    this.customerPostalCode = '',
    this.customerContactPerson = '',
    this.customerContact = '',
    this.customerEmail = '',
    this.projectLocation = '',
    this.sourceLabel = '',
  });

  Map<String, dynamic> toJson() => {
        'customerName': customerName,
        'customerEntityType': customerEntityType,
        'customerTaxId': customerTaxId,
        'customerBranch': customerBranch,
        'customerAddress': customerAddress,
        'customerPostalCode': customerPostalCode,
        'customerContactPerson': customerContactPerson,
        'customerContact': customerContact,
        'customerEmail': customerEmail,
        'projectLocation': projectLocation,
        'sourceLabel': sourceLabel,
      };

  factory SavedCustomerHistoryEntry.fromJson(Map<String, dynamic> j) =>
      SavedCustomerHistoryEntry(
        customerName: j['customerName'] as String? ?? '',
        customerEntityType: j['customerEntityType'] as String? ?? '',
        customerTaxId: j['customerTaxId'] as String? ?? '',
        customerBranch: j['customerBranch'] as String? ?? '',
        customerAddress: j['customerAddress'] as String? ?? '',
        customerPostalCode: j['customerPostalCode'] as String? ?? '',
        customerContactPerson: j['customerContactPerson'] as String? ?? '',
        customerContact: j['customerContact'] as String? ?? '',
        customerEmail: j['customerEmail'] as String? ?? '',
        projectLocation: j['projectLocation'] as String? ?? '',
        sourceLabel: j['sourceLabel'] as String? ?? '',
      );
}

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;
  Map<String, CustomPriceOverride>? _cachedCustomPrices;
  Map<String, CustomMaterialRateOverride>? _cachedMaterialRates;
  bool? _cachedPricingNoticeSeen;
  PricingMarkupDefaults? _cachedMarkupDefaults;
  Map<int, ProjectPricingConfig>? _cachedProjectPricingConfigs;
  ShopSelectionDefaults? _cachedShopSelectionDefaults;
  Map<String, PatternFormulaOverride>? _cachedFormulaOverrides;
  Set<String>? _cachedDirtyPriceKeys;
  Set<String>? _cachedDirtyFormulaIds;
  Set<String>? _cachedDirtyCustomSystemIds;
  bool? _cachedCompanyDiscountsDirty;
  Map<String, String>? _cachedUserHardwareImages;
  Map<String, String>? _cachedUserHardwareImageMeta;
  Map<String, String>? _cachedUserPatternImages;
  Map<String, String>? _cachedUserPatternImageMeta;

  static const String patternPhotoSyncPrefix = '__pat_img__:';

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final path = p.join(dbDir, 'akkaraphon_toolkit_v1.db');
    _db = await openDatabase(
      path,
      version: 9,
      onCreate: (db, _) => _ensureAllTables(db),
      onUpgrade: (db, _, _) => _ensureAllTables(db),
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
    return _db!;
  }

  @visibleForTesting
  void clearMemoryCachesForTesting() {
    _cachedCustomPrices = null;
    _cachedMaterialRates = null;
    _cachedPricingNoticeSeen = null;
    _cachedMarkupDefaults = null;
    _cachedProjectPricingConfigs = null;
    _cachedShopSelectionDefaults = null;
    _cachedFormulaOverrides = null;
    _cachedDirtyPriceKeys = null;
    _cachedDirtyFormulaIds = null;
    _cachedDirtyCustomSystemIds = null;
    _cachedCompanyDiscountsDirty = null;
    _cachedUserHardwareImages = null;
    _cachedUserHardwareImageMeta = null;
    _cachedUserPatternImages = null;
    _cachedUserPatternImageMeta = null;
  }

  Future<void> initForTesting(Database testDb) async {
    _db = testDb;
    _cachedCustomPrices = {};
    _cachedMaterialRates = {};
    _cachedPricingNoticeSeen = false;
    _cachedMarkupDefaults = const PricingMarkupDefaults();
    _cachedProjectPricingConfigs = {};
    _cachedShopSelectionDefaults = const ShopSelectionDefaults();
    BinPacker.activeEndTrimAllowanceMm = BinPacker.defaultEndTrimAllowanceMm;
    PricingEngine.activeBrandProfileDiscounts =
        ShopSelectionDefaults.defaultBrandProfileDiscounts;
    _cachedFormulaOverrides = {};
    _cachedDirtyPriceKeys = {};
    _cachedDirtyFormulaIds = {};
    _cachedDirtyCustomSystemIds = {};
    _cachedCompanyDiscountsDirty = false;
    _cachedUserHardwareImages = {};
    _cachedUserHardwareImageMeta = {};
    _cachedUserPatternImages = {};
    _cachedUserPatternImageMeta = {};
    AluproImageRegistry.instance.syncUserHardwareImages(const {});
    AluproImageRegistry.instance.syncUserPatternOverrides(const {});
    await _ensureAllTables(testDb);
  }

  Future<void> _ensureAllTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_flags (
        flag_key TEXT PRIMARY KEY,
        flag_value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS shop_info (
        id INTEGER PRIMARY KEY,
        shop_name TEXT NOT NULL DEFAULT '',
        default_doc_title TEXT NOT NULL DEFAULT 'ใบเสนอราคา',
        proposer_name TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL DEFAULT '',
        tax_id TEXT NOT NULL DEFAULT '',
        logo_path TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS custom_prices (
        sku_key TEXT PRIMARY KEY,
        brand TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        thickness TEXT NOT NULL,
        color TEXT NOT NULL,
        stock_m REAL NOT NULL DEFAULT 6.4,
        price_per_bar REAL NOT NULL,
        in_stock INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS custom_material_rates (
        rate_key TEXT PRIMARY KEY,
        category TEXT NOT NULL,
        code TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL,
        unit TEXT NOT NULL DEFAULT 'ชิ้น',
        price REAL NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS custom_profile_systems (
        id TEXT PRIMARY KEY,
        category_id TEXT NOT NULL,
        brand_id TEXT NOT NULL,
        brand_title TEXT NOT NULL,
        price_brand_key TEXT NOT NULL,
        brand_logo_path TEXT,
        system_title TEXT NOT NULL,
        pattern_title TEXT NOT NULL,
        pattern_subtitle TEXT NOT NULL DEFAULT '',
        pattern_image_path TEXT,
        table_mode TEXT NOT NULL DEFAULT 'standardMultiRow',
        aux_type TEXT NOT NULL DEFAULT 'none',
        aux_label TEXT,
        formula_json TEXT NOT NULL,
        profile_images_json TEXT NOT NULL DEFAULT '{}',
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS projects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS project_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_id INTEGER NOT NULL,
        sort_index INTEGER NOT NULL DEFAULT 0,
        ref_code TEXT NOT NULL DEFAULT '',
        install_location TEXT NOT NULL DEFAULT '',
        brand_title TEXT NOT NULL,
        price_brand_key TEXT NOT NULL,
        system_title TEXT NOT NULL,
        pattern_id TEXT NOT NULL,
        pattern_title TEXT NOT NULL,
        selected_options_json TEXT NOT NULL,
        size_rows_json TEXT NOT NULL,
        evaluated_sets_json TEXT NOT NULL,
        hardware_json TEXT NOT NULL,
        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS quotations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_id INTEGER NOT NULL,
        qt_number TEXT NOT NULL UNIQUE,
        doc_title TEXT NOT NULL,
        mode TEXT NOT NULL,
        issue_date TEXT NOT NULL,
        valid_until TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        customer_entity_type TEXT NOT NULL DEFAULT '',
        customer_tax_id TEXT NOT NULL DEFAULT '',
        customer_branch TEXT NOT NULL DEFAULT '',
        customer_address TEXT NOT NULL DEFAULT '',
        customer_postal_code TEXT NOT NULL DEFAULT '',
        customer_contact_person TEXT NOT NULL DEFAULT '',
        customer_contact TEXT NOT NULL DEFAULT '',
        customer_email TEXT NOT NULL DEFAULT '',
        project_name TEXT NOT NULL,
        project_location TEXT NOT NULL DEFAULT '',
        lines_json TEXT NOT NULL,
        lump_sum_price REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        vat_enabled INTEGER NOT NULL DEFAULT 0,
        subtotal REAL NOT NULL DEFAULT 0,
        vat_amount REAL NOT NULL DEFAULT 0,
        net_total REAL NOT NULL DEFAULT 0,
        payment_terms TEXT NOT NULL DEFAULT '',
        lead_time TEXT NOT NULL DEFAULT '',
        warranty TEXT NOT NULL DEFAULT '',
        remarks TEXT NOT NULL DEFAULT '',
        revision_tag TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
      )
    ''');

    // Non-destructive v2 -> v3 -> v8 column additions on `projects` & `quotations`
    final qtCols = await db.rawQuery("PRAGMA table_info('quotations')");
    final qtColNames = qtCols.map((r) => r['name'] as String).toSet();
    for (final col in const [
      'customer_entity_type',
      'customer_tax_id',
      'customer_branch',
      'customer_postal_code',
      'customer_contact_person',
      'customer_email',
    ]) {
      if (!qtColNames.contains(col)) {
        await db.execute(
          "ALTER TABLE quotations ADD COLUMN $col TEXT NOT NULL DEFAULT ''",
        );
      }
    }

    final projCols = await db.rawQuery("PRAGMA table_info('projects')");
    final projColNames = projCols.map((r) => r['name'] as String).toSet();
    if (!projColNames.contains('cloud_id')) {
      await db.execute('ALTER TABLE projects ADD COLUMN cloud_id TEXT');
    }
    if (!projColNames.contains('sync_status')) {
      await db.execute("ALTER TABLE projects ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'");
    }
    if (!projColNames.contains('deleted_at')) {
      await db.execute('ALTER TABLE projects ADD COLUMN deleted_at TEXT');
    }
    if (!projColNames.contains('customer_name')) {
      await db.execute("ALTER TABLE projects ADD COLUMN customer_name TEXT NOT NULL DEFAULT ''");
    }
    if (!projColNames.contains('customer_phone')) {
      await db.execute("ALTER TABLE projects ADD COLUMN customer_phone TEXT NOT NULL DEFAULT ''");
    }
    if (!projColNames.contains('customer_address')) {
      await db.execute("ALTER TABLE projects ADD COLUMN customer_address TEXT NOT NULL DEFAULT ''");
    }
    if (!projColNames.contains('customer_contact_id')) {
      await db.execute('ALTER TABLE projects ADD COLUMN customer_contact_id TEXT');
    }
    if (!projColNames.contains('status')) {
      await db.execute("ALTER TABLE projects ADD COLUMN status TEXT NOT NULL DEFAULT 'DRAFT'");
    }
    if (!projColNames.contains('vat_enabled')) {
      await db.execute('ALTER TABLE projects ADD COLUMN vat_enabled INTEGER NOT NULL DEFAULT 1');
    }
    if (!projColNames.contains('cost_summary_json')) {
      await db.execute("ALTER TABLE projects ADD COLUMN cost_summary_json TEXT NOT NULL DEFAULT '{}'");
    }

    // Phase 2 v0.2.0 Offline-First ERP Local Cache Tables
    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_contacts (
        id TEXT PRIMARY KEY,
        contact_type TEXT NOT NULL DEFAULT 'CUSTOMER',
        code TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL,
        branch_name TEXT NOT NULL DEFAULT 'สำนักงานใหญ่',
        tax_id TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        contact_name TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    final contactCols = await db.rawQuery("PRAGMA table_info('erp_contacts')");
    final contactColNames = contactCols.map((r) => r['name'] as String).toSet();
    if (!contactColNames.contains('code')) {
      await db.execute("ALTER TABLE erp_contacts ADD COLUMN code TEXT NOT NULL DEFAULT ''");
    }
    if (!contactColNames.contains('contact_name')) {
      await db.execute("ALTER TABLE erp_contacts ADD COLUMN contact_name TEXT NOT NULL DEFAULT ''");
    }
    if (!contactColNames.contains('note')) {
      await db.execute("ALTER TABLE erp_contacts ADD COLUMN note TEXT NOT NULL DEFAULT ''");
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_documents (
        id TEXT PRIMARY KEY,
        doc_type TEXT NOT NULL,
        doc_number TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        issue_date TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        grand_total REAL NOT NULL DEFAULT 0,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_employees (
        id TEXT PRIMARY KEY,
        emp_code TEXT NOT NULL,
        full_name TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_payroll_runs (
        id TEXT PRIMARY KEY,
        run_code TEXT NOT NULL,
        title TEXT NOT NULL,
        period_start TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    final runCols = await db.rawQuery("PRAGMA table_info('erp_payroll_runs')");
    final runColNames = runCols.map((r) => r['name'] as String).toSet();
    if (!runColNames.contains('sync_status')) {
      await db.execute("ALTER TABLE erp_payroll_runs ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'synced'");
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_expenses (
        id TEXT PRIMARY KEY,
        exp_number TEXT NOT NULL,
        expense_date TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_wht_certs (
        id TEXT PRIMARY KEY,
        cert_number TEXT NOT NULL,
        payment_date TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    // Phase 3 v0.3.0 Hardware Inventory & Stock Control Tables (additive only)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_inventory_items (
        id TEXT PRIMARY KEY,
        sku_code TEXT NOT NULL,
        name TEXT NOT NULL,
        brand TEXT NOT NULL DEFAULT 'OTHER',
        qty_on_hand REAL NOT NULL DEFAULT 0,
        min_stock REAL NOT NULL DEFAULT 0,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_stock_transactions (
        id TEXT PRIMARY KEY,
        txn_number TEXT NOT NULL,
        item_id TEXT NOT NULL,
        txn_type TEXT NOT NULL,
        ref_type TEXT NOT NULL DEFAULT 'MANUAL',
        ref_id TEXT,
        transacted_at TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_inv_brand ON erp_inventory_items(brand)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_inv_sku ON erp_inventory_items(sku_code)',
    );

    // Phase 4 v0.3.26 Shop Tool Stock & Tool Checkout / Return Tables (additive only)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_tool_items (
        id TEXT PRIMARY KEY,
        tool_code TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'เครื่องมือไฟฟ้า',
        total_qty REAL NOT NULL DEFAULT 1,
        checked_out_qty REAL NOT NULL DEFAULT 0,
        maintenance_qty REAL NOT NULL DEFAULT 0,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS erp_tool_checkouts (
        id TEXT PRIMARY KEY,
        checkout_no TEXT NOT NULL,
        tool_id TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'OPEN',
        borrower_name TEXT NOT NULL DEFAULT '',
        checkout_date TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_tool_cat ON erp_tool_items(category)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_tool_code ON erp_tool_items(tool_code)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_tool_chk_tool ON erp_tool_checkouts(tool_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_tool_chk_status ON erp_tool_checkouts(status)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_stk_item ON erp_stock_transactions(item_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_stk_ref ON erp_stock_transactions(ref_type, ref_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_erp_stk_date ON erp_stock_transactions(transacted_at)',
    );
  }

  // --- Pricing Beta Notice Flag ---
  Future<bool> hasSeenPricingNotice() async {
    if (_cachedPricingNoticeSeen != null) return _cachedPricingNoticeSeen!;
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: 'flag_key = ?',
      whereArgs: ['pricing_beta_ack'],
    );
    _cachedPricingNoticeSeen = rows.isNotEmpty;
    return _cachedPricingNoticeSeen!;
  }

  Future<void> markPricingNoticeSeen() async {
    _cachedPricingNoticeSeen = true;
    final db = await database;
    await db.insert(
      'app_flags',
      {'flag_key': 'pricing_beta_ack', 'flag_value': '1'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- Default Shop Profit % & Labor Cost (stored in app_flags, zero schema migration) ---
  Future<PricingMarkupDefaults> getPricingMarkupDefaults() async {
    if (_cachedMarkupDefaults != null) return _cachedMarkupDefaults!;
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: 'flag_key = ?',
      whereArgs: ['default_pricing_markup'],
    );
    if (rows.isEmpty) {
      _cachedMarkupDefaults = const PricingMarkupDefaults();
      return _cachedMarkupDefaults!;
    }
    try {
      final raw = rows.first['flag_value'] as String;
      _cachedMarkupDefaults = PricingMarkupDefaults.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      _cachedMarkupDefaults = const PricingMarkupDefaults();
    }
    return _cachedMarkupDefaults!;
  }

  Future<void> savePricingMarkupDefaults(PricingMarkupDefaults defaults) async {
    _cachedMarkupDefaults = defaults;
    final db = await database;
    await db.insert(
      'app_flags',
      {
        'flag_key': 'default_pricing_markup',
        'flag_value': jsonEncode(defaults.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- Per-Project Pricing Config (isolated per projectId in app_flags, zero schema migration) ---
  Future<ProjectPricingConfig?> getProjectPricingConfig(int projectId) async {
    if (_cachedProjectPricingConfigs != null) {
      return _cachedProjectPricingConfigs![projectId];
    }
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: 'flag_key LIKE ?',
      whereArgs: ['project_pricing_%'],
    );
    final loaded = <int, ProjectPricingConfig>{};
    for (final row in rows) {
      final k = row['flag_key'] as String? ?? '';
      final idPart = k.replaceFirst('project_pricing_', '');
      final pid = int.tryParse(idPart);
      if (pid == null) continue;
      try {
        loaded[pid] = ProjectPricingConfig.fromJson(
          jsonDecode(row['flag_value'] as String) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    _cachedProjectPricingConfigs = loaded;
    return loaded[projectId];
  }

  Future<void> saveProjectPricingConfig(
    int projectId,
    ProjectPricingConfig config, {
    bool markProjectPending = true,
  }) async {
    // Only update cache if already hydrated; initializing an empty map on cold cache
    // would hide every other project's saved pricing config from getProjectPricingConfig().
    if (_cachedProjectPricingConfigs != null) {
      _cachedProjectPricingConfigs![projectId] = config;
    }
    final db = await database;
    await db.insert(
      'app_flags',
      {
        'flag_key': 'project_pricing_$projectId',
        'flag_value': jsonEncode(config.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markProjectPending) {
      final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, projectId);
      await db.update(
        'projects',
        {
          'sync_status': 'pending',
          'updated_at': nextUpdatedAt,
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
    }
  }

  // --- Shop-Wide Remembered Selection Defaults (stored in app_flags) ---
  void _syncBinPackerTrim(ShopSelectionDefaults defs) {
    BinPacker.activeEndTrimAllowanceMm =
        (defs.endTrimAllowanceMm ?? BinPacker.defaultEndTrimAllowanceMm)
            .clamp(0, 200);
    PricingEngine.activeBrandProfileDiscounts =
        ShopSelectionDefaults.normalizeBrandProfileDiscounts(
      defs.brandProfileDiscounts,
    );
  }

  Future<bool> isCompanyDiscountsDirty() async {
    if (_cachedCompanyDiscountsDirty != null) {
      return _cachedCompanyDiscountsDirty!;
    }
    final raw = await _getFlag('dirty_company_profile_discounts_v1');
    _cachedCompanyDiscountsDirty = raw == '1';
    return _cachedCompanyDiscountsDirty!;
  }

  Future<void> markCompanyDiscountsDirty(bool dirty) async {
    _cachedCompanyDiscountsDirty = dirty;
    await _setFlag('dirty_company_profile_discounts_v1', dirty ? '1' : null);
    await _setFlag(
      'company_profile_discounts_updated_at_v1',
      dirty ? DateTime.now().toUtc().toIso8601String() : null,
    );
  }

  Future<String?> getCompanyDiscountsUpdatedAt() async =>
      _getFlag('company_profile_discounts_updated_at_v1');

  Future<ShopSelectionDefaults> getShopSelectionDefaults() async {
    if (_cachedShopSelectionDefaults != null) {
      _syncBinPackerTrim(_cachedShopSelectionDefaults!);
      return _cachedShopSelectionDefaults!;
    }
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: 'flag_key = ?',
      whereArgs: ['shop_selection_defaults'],
    );
    if (rows.isEmpty) {
      _cachedShopSelectionDefaults = const ShopSelectionDefaults();
      _syncBinPackerTrim(_cachedShopSelectionDefaults!);
      return _cachedShopSelectionDefaults!;
    }
    try {
      _cachedShopSelectionDefaults = ShopSelectionDefaults.fromJson(
        jsonDecode(rows.first['flag_value'] as String) as Map<String, dynamic>,
      );
    } catch (_) {
      _cachedShopSelectionDefaults = const ShopSelectionDefaults();
    }
    _syncBinPackerTrim(_cachedShopSelectionDefaults!);
    return _cachedShopSelectionDefaults!;
  }

  Future<void> saveShopSelectionDefaults(ShopSelectionDefaults defaults) async {
    _cachedShopSelectionDefaults = defaults;
    _syncBinPackerTrim(defaults);
    final db = await database;
    await db.insert(
      'app_flags',
      {
        'flag_key': 'shop_selection_defaults',
        'flag_value': jsonEncode(defaults.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- Built-in Pattern Formula Overrides (stored in app_flags) ---
  Future<Set<String>> _getDirtyFormulaIds() async {
    if (_cachedDirtyFormulaIds != null) {
      return Set<String>.from(_cachedDirtyFormulaIds!);
    }
    final raw = await _getFlag('dirty_formula_override_ids_v1');
    if (raw == null || raw.isEmpty) {
      _cachedDirtyFormulaIds = {};
      return {};
    }
    try {
      _cachedDirtyFormulaIds = Set<String>.from(
        (jsonDecode(raw) as List<dynamic>).map((e) => e.toString()),
      );
      return Set<String>.from(_cachedDirtyFormulaIds!);
    } catch (_) {
      _cachedDirtyFormulaIds = {};
      return {};
    }
  }

  Future<bool> isFormulaOverrideDirty(String patternId) async {
    final ids = await _getDirtyFormulaIds();
    return ids.contains(patternId);
  }

  Future<void> _addDirtyFormulaId(String patternId) async {
    final current = await _getDirtyFormulaIds();
    if (current.add(patternId)) {
      _cachedDirtyFormulaIds = Set<String>.from(current);
      await _setFlag('dirty_formula_override_ids_v1', jsonEncode(current.toList()));
    }
  }

  Future<void> removeDirtyFormulaIds(Iterable<String> patternIds) async {
    final toRemove = patternIds.toSet();
    if (toRemove.isEmpty) return;
    final current = await _getDirtyFormulaIds();
    current.removeAll(toRemove);
    _cachedDirtyFormulaIds = Set<String>.from(current);
    await _setFlag(
      'dirty_formula_override_ids_v1',
      current.isEmpty ? null : jsonEncode(current.toList()),
    );
  }

  Future<void> clearDirtyFormulaIds() async {
    _cachedDirtyFormulaIds = {};
    await _setFlag('dirty_formula_override_ids_v1', null);
  }

  Future<String?> getFormulaSyncUpdatedAt(String syncPatternId) async {
    if (syncPatternId.startsWith(patternPhotoSyncPrefix)) {
      final innerPid =
          syncPatternId.substring(patternPhotoSyncPrefix.length).trim();
      final meta = await _getUserPatternImageMetaMap();
      return meta[innerPid];
    }
    final ov = await getFormulaOverride(syncPatternId);
    return ov?.updatedAt.toUtc().toIso8601String();
  }

  Future<void> removeDirtyFormulaIdsIfUnchanged(
    List<Map<String, dynamic>> pushedFormulas,
  ) async {
    if (pushedFormulas.isEmpty) return;
    final all = await getAllFormulaOverrides();
    final patPhotoMap = await _getUserPatternImagesMap();
    final patPhotoMeta = await _getUserPatternImageMetaMap();
    final safeToClear = <String>[];
    for (final m in pushedFormulas) {
      final pid = m['patternId'] as String? ?? '';
      if (pid.isEmpty) continue;
      final isDelete = m['deletedAt'] != null && m['deletedAt'].toString().isNotEmpty;
      if (pid.startsWith(patternPhotoSyncPrefix)) {
        final innerPid = pid.substring(patternPhotoSyncPrefix.length).trim();
        final hasPhoto = patPhotoMap.containsKey(innerPid);
        if (isDelete) {
          if (!hasPhoto) safeToClear.add(pid);
        } else if (hasPhoto) {
          final pushedDt = DateTime.tryParse(m['updatedAt']?.toString() ?? '')?.toUtc();
          final curDt = DateTime.tryParse(patPhotoMeta[innerPid] ?? '')?.toUtc();
          if (pushedDt == null || curDt == null || !curDt.isAfter(pushedDt)) {
            safeToClear.add(pid);
          }
        }
        continue;
      }
      final cur = all[pid];
      if (isDelete) {
        if (cur == null) safeToClear.add(pid);
      } else if (cur != null) {
        final pushedDt = DateTime.tryParse(m['updatedAt']?.toString() ?? '')?.toUtc();
        final curDt = cur.updatedAt.toUtc();
        if (pushedDt == null || !curDt.isAfter(pushedDt)) {
          safeToClear.add(pid);
        }
      }
    }
    if (safeToClear.isNotEmpty) {
      await removeDirtyFormulaIds(safeToClear);
    }
  }

  Future<List<Map<String, dynamic>>> listFormulaOverridesForSync({
    String? sinceIso,
    bool dirtyOnly = false,
  }) async {
    final dirtyIds = await _getDirtyFormulaIds();
    final fullPush = !dirtyOnly && (sinceIso == null || sinceIso.isEmpty);
    final all = await getAllFormulaOverrides();
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (final ov in all.values) {
      if (!fullPush && !dirtyIds.contains(ov.patternId)) continue;
      seen.add(ov.patternId);
      out.add({
        'patternId': ov.patternId,
        'formulaJson': jsonEncode(ov.toJson()),
        'updatedAt': ov.updatedAt.toUtc().toIso8601String(),
      });
    }

    final patPhotoMap = await _getUserPatternImagesMap();
    final patPhotoMeta = await _getUserPatternImageMetaMap();
    for (final e in patPhotoMap.entries) {
      final innerPid = e.key.trim();
      final imgVal = e.value.trim();
      if (innerPid.isEmpty || imgVal.isEmpty) continue;
      final syncId = '$patternPhotoSyncPrefix$innerPid';
      if (!fullPush && !dirtyIds.contains(syncId)) continue;
      seen.add(syncId);
      final rawUpd = patPhotoMeta[innerPid];
      final iso =
          (DateTime.tryParse(rawUpd ?? '')?.toUtc() ?? DateTime.now().toUtc())
              .toIso8601String();
      out.add({
        'patternId': syncId,
        'formulaJson': jsonEncode({
          'patternId': innerPid,
          'imageUrl': imgVal,
        }),
        'updatedAt': iso,
      });
    }

    final nowIso = DateTime.now().toUtc().toIso8601String();
    for (final dk in dirtyIds) {
      if (seen.contains(dk)) continue;
      out.add({
        'patternId': dk,
        'formulaJson': '{}',
        'updatedAt': nowIso,
        'deletedAt': nowIso,
      });
    }
    return out;
  }

  Future<Map<String, PatternFormulaOverride>> getAllFormulaOverrides() async {
    if (_cachedFormulaOverrides != null) {
      return Map<String, PatternFormulaOverride>.from(_cachedFormulaOverrides!);
    }
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: 'flag_key = ?',
      whereArgs: ['formula_overrides_v1'],
    );
    final loaded = <String, PatternFormulaOverride>{};
    if (rows.isNotEmpty) {
      try {
        final raw = jsonDecode(rows.first['flag_value'] as String);
        if (raw is Map<String, dynamic>) {
          for (final entry in raw.entries) {
            if (entry.value is Map<String, dynamic>) {
              final ov = PatternFormulaOverride.fromJson(
                entry.value as Map<String, dynamic>,
              );
              loaded[ov.patternId] = ov;
            }
          }
        }
      } catch (_) {}
    }
    _cachedFormulaOverrides = loaded;
    return Map<String, PatternFormulaOverride>.from(loaded);
  }

  Future<PatternFormulaOverride?> getFormulaOverride(String patternId) async {
    final all = await getAllFormulaOverrides();
    return all[patternId];
  }

  Future<void> saveFormulaOverride(
    PatternFormulaOverride ov, {
    bool markDirty = true,
  }) async {
    final current = await getAllFormulaOverrides();
    current[ov.patternId] = ov;
    _cachedFormulaOverrides = current;
    final db = await database;
    final encoded = jsonEncode(
      current.map((k, v) => MapEntry(k, v.toJson())),
    );
    await db.insert(
      'app_flags',
      {
        'flag_key': 'formula_overrides_v1',
        'flag_value': encoded,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markDirty) {
      await _addDirtyFormulaId(ov.patternId);
    } else {
      await removeDirtyFormulaIds([ov.patternId]);
    }
  }

  Future<void> deleteFormulaOverride(
    String patternId, {
    bool markDirty = true,
  }) async {
    final current = await getAllFormulaOverrides();
    current.remove(patternId);
    _cachedFormulaOverrides = current;
    final db = await database;
    final encoded = jsonEncode(
      current.map((k, v) => MapEntry(k, v.toJson())),
    );
    await db.insert(
      'app_flags',
      {
        'flag_key': 'formula_overrides_v1',
        'flag_value': encoded,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markDirty) {
      await _addDirtyFormulaId(patternId);
    } else {
      await removeDirtyFormulaIds([patternId]);
    }
  }

  // --- Export / Import Custom Profile Systems & Formula Overrides JSON ---
  Future<String> exportFormulasBackupJson() async {
    final systems = await listCustomProfileSystems();
    final overrides = await getAllFormulaOverrides();
    final payload = {
      'type': 'akkaraphon_formulas_backup',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'customSystems': systems.map((e) => e.toJson()).toList(),
      'formulaOverrides': overrides.values.map((e) => e.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<({int systemsImported, int overridesImported})>
      importFormulasBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final sysList = (decoded['customSystems'] as List<dynamic>? ?? [])
        .map((e) => CustomProfileSystem.fromJson(e as Map<String, dynamic>))
        .toList();
    final ovList = (decoded['formulaOverrides'] as List<dynamic>? ?? [])
        .map((e) => PatternFormulaOverride.fromJson(e as Map<String, dynamic>))
        .toList();

    for (final s in sysList) {
      await upsertCustomProfileSystem(s);
    }
    for (final o in ovList) {
      await saveFormulaOverride(o);
    }
    return (
      systemsImported: sysList.length,
      overridesImported: ovList.length,
    );
  }

  // --- Shop Info ---
  Future<ShopInfo> getShopInfo() async {
    final db = await database;
    final rows = await db.query('shop_info', where: 'id = 1');
    if (rows.isEmpty) return const ShopInfo();
    return ShopInfo.fromMap(rows.first);
  }

  Future<void> saveShopInfo(ShopInfo info) async {
    final db = await database;
    await db.insert(
      'shop_info',
      info.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static bool _isValidOverridePrice(double price) =>
      price.isFinite && price >= 0.0 && price <= 1e12;

  static CustomPriceOverride _sanitizeProfileOverride(CustomPriceOverride ov) =>
      CustomPriceOverride(
        skuKey: ov.skuKey,
        brand: ov.brand,
        code: ov.code,
        name: ov.name,
        thickness: ov.thickness,
        color: ov.color,
        stockM: (ov.stockM.isFinite && ov.stockM > 0.0) ? ov.stockM : 6.4,
        pricePerBar: ov.pricePerBar,
        inStock: ov.inStock,
      );

  // --- Custom Aluminum Profile Prices ---
  Future<Map<String, CustomPriceOverride>> getAllCustomPrices() async {
    if (_cachedCustomPrices != null) {
      return Map<String, CustomPriceOverride>.from(_cachedCustomPrices!);
    }
    final db = await database;
    final rows = await db.query('custom_prices');
    final map = <String, CustomPriceOverride>{};
    for (final r in rows) {
      final rawPrice = (r['price_per_bar'] as num?)?.toDouble();
      if (rawPrice == null || !_isValidOverridePrice(rawPrice)) continue;
      final item = CustomPriceOverride.fromMap(r);
      map[item.skuKey] = item;
    }
    _cachedCustomPrices = map;
    return Map<String, CustomPriceOverride>.from(map);
  }

  Future<Set<String>> _getDirtyPriceKeys() async {
    if (_cachedDirtyPriceKeys != null) {
      return Set<String>.from(_cachedDirtyPriceKeys!);
    }
    final raw = await _getFlag('dirty_price_override_keys_v1');
    if (raw == null || raw.isEmpty) {
      _cachedDirtyPriceKeys = {};
      return {};
    }
    try {
      _cachedDirtyPriceKeys =
          Set<String>.from((jsonDecode(raw) as List<dynamic>).map((e) => e.toString()));
      return Set<String>.from(_cachedDirtyPriceKeys!);
    } catch (_) {
      _cachedDirtyPriceKeys = {};
      return {};
    }
  }

  void _queueDirtyPriceKeyInBatch(Batch batch, Iterable<String> keys) {
    _cachedDirtyPriceKeys ??= {};
    _cachedDirtyPriceKeys!.addAll(keys);
    batch.insert(
      'app_flags',
      {
        'flag_key': 'dirty_price_override_keys_v1',
        'flag_value': jsonEncode(_cachedDirtyPriceKeys!.toList()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearDirtyPriceKeys() async {
    _cachedDirtyPriceKeys = {};
    await _setFlag('dirty_price_override_keys_v1', null);
  }

  Future<bool> isPriceOverrideDirty(String syncKey) async {
    final keys = await _getDirtyPriceKeys();
    return keys.contains(syncKey);
  }

  Future<String?> getPriceOverrideUpdatedAt(String syncKey) async {
    final db = await database;
    final sep = syncKey.indexOf('::');
    final kind = sep > 0 ? syncKey.substring(0, sep).toUpperCase() : 'PROFILE';
    final inner = sep > 0 ? syncKey.substring(sep + 2) : syncKey;
    if (kind == 'PROFILE') {
      final rows = await db.query(
        'custom_prices',
        columns: ['updated_at'],
        where: 'sku_key = ?',
        whereArgs: [inner],
        limit: 1,
      );
      return rows.isEmpty ? null : rows.first['updated_at'] as String?;
    } else if (kind == 'HW_PHOTO') {
      final meta = await _getUserHardwareImageMetaMap();
      return meta[inner];
    } else {
      final rows = await db.query(
        'custom_material_rates',
        columns: ['updated_at'],
        where: 'rate_key = ?',
        whereArgs: [inner],
        limit: 1,
      );
      return rows.isEmpty ? null : rows.first['updated_at'] as String?;
    }
  }

  Future<void> removeDirtyPriceKeysIfUnchanged(
    List<Map<String, dynamic>> pushedOverrides,
  ) async {
    if (pushedOverrides.isEmpty) return;
    final safeToClear = <String>[];
    for (final m in pushedOverrides) {
      final syncKey = m['key'] as String? ?? '';
      if (syncKey.isEmpty) continue;
      final isDelete = m['deletedAt'] != null && m['deletedAt'].toString().isNotEmpty;
      final curUpd = await getPriceOverrideUpdatedAt(syncKey);
      if (isDelete) {
        if (curUpd == null) safeToClear.add(syncKey);
      } else if (curUpd != null) {
        final pushedDt = DateTime.tryParse(m['updatedAt']?.toString() ?? '')?.toUtc();
        final curDt = DateTime.tryParse(curUpd)?.toUtc();
        if (pushedDt == null || curDt == null || !curDt.isAfter(pushedDt)) {
          safeToClear.add(syncKey);
        }
      }
    }
    if (safeToClear.isNotEmpty) {
      await removeDirtyPriceKeys(safeToClear);
    }
  }

  Future<void> removeDirtyPriceKeys(Iterable<String> keys) async {
    final toRemove = keys.toSet();
    if (toRemove.isEmpty) return;
    final current = await _getDirtyPriceKeys();
    current.removeAll(toRemove);
    _cachedDirtyPriceKeys = Set<String>.from(current);
    if (current.isEmpty) {
      await _setFlag('dirty_price_override_keys_v1', null);
    } else {
      await _setFlag('dirty_price_override_keys_v1', jsonEncode(current.toList()));
    }
  }

  Future<void> upsertCustomPrice(
    CustomPriceOverride override, {
    String? updatedAt,
    bool markDirty = true,
  }) async {
    if (!_isValidOverridePrice(override.pricePerBar)) return;
    final clean = _sanitizeProfileOverride(override);
    final db = await database;
    if (markDirty) {
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    batch.insert(
      'custom_prices',
      clean.toMap(updatedAt: updatedAt),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markDirty) {
      _queueDirtyPriceKeyInBatch(batch, ['PROFILE::${clean.skuKey}']);
    }
    await batch.commit(noResult: true);
    _cachedCustomPrices?[clean.skuKey] = clean;
  }

  Future<void> upsertCustomPricesBatch(
    List<CustomPriceOverride> items, {
    bool markDirty = true,
  }) async {
    final validItems = items
        .where((item) => _isValidOverridePrice(item.pricePerBar))
        .map(_sanitizeProfileOverride)
        .toList();
    if (validItems.isEmpty) return;
    final db = await database;
    if (markDirty) {
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    for (final item in validItems) {
      batch.insert(
        'custom_prices',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      _cachedCustomPrices?[item.skuKey] = item;
    }
    if (markDirty) {
      _queueDirtyPriceKeyInBatch(
        batch,
        validItems.map((e) => 'PROFILE::${e.skuKey}'),
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteCustomPrice(String skuKey, {bool markDirty = true}) async {
    final db = await database;
    if (markDirty) {
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    batch.delete('custom_prices', where: 'sku_key = ?', whereArgs: [skuKey]);
    if (markDirty) {
      _queueDirtyPriceKeyInBatch(batch, ['PROFILE::$skuKey']);
    }
    await batch.commit(noResult: true);
    _cachedCustomPrices?.remove(skuKey);
  }

  Future<int> resetBrandCustomPrices({String? brandFilter}) async {
    final db = await database;
    final resetAll = brandFilter == null || brandFilter == 'ทั้งหมด';
    final existingRows = resetAll
        ? await db.query('custom_prices', columns: ['sku_key'])
        : await db.query(
            'custom_prices',
            columns: ['sku_key'],
            where: 'brand = ?',
            whereArgs: [brandFilter],
          );
    if (existingRows.isEmpty) return 0;

    final dirtyKeys = existingRows
        .map((r) => 'PROFILE::${r['sku_key'] as String}')
        .toList();
    await _getDirtyPriceKeys();
    final batch = db.batch();
    if (resetAll) {
      batch.delete('custom_prices');
      _cachedCustomPrices?.clear();
    } else {
      batch.delete(
        'custom_prices',
        where: 'brand = ?',
        whereArgs: [brandFilter],
      );
      _cachedCustomPrices?.removeWhere((_, v) => v.brand == brandFilter);
    }
    _queueDirtyPriceKeyInBatch(batch, dirtyKeys);
    await batch.commit(noResult: true);
    return existingRows.length;
  }

  Future<int> applyBulkPriceAdjustment({
    required List<OrmPriceSku> currentMergedSkus,
    String? brandFilter,
    String? colorFilter,
    required double percentDelta,
    double flatBahtDelta = 0.0,
  }) async {
    final targets = currentMergedSkus.where((s) {
      if (brandFilter != null &&
          brandFilter.isNotEmpty &&
          brandFilter != 'ทั้งหมด' &&
          s.brand != brandFilter) {
        return false;
      }
      if (colorFilter != null &&
          colorFilter.isNotEmpty &&
          colorFilter != 'ทั้งหมด' &&
          s.color != colorFilter) {
        return false;
      }
      return true;
    }).toList();

    if (!percentDelta.isFinite || !flatBahtDelta.isFinite) return 0;
    if (targets.isEmpty) return 0;

    final db = await database;
    await _getDirtyPriceKeys();
    final batch = db.batch();
    final dirtyKeys = <String>[];
    for (final s in targets) {
      if (!s.effectivePrice.isFinite) continue;
      final rawNext =
          s.effectivePrice * (1.0 + percentDelta / 100.0) + flatBahtDelta;
      if (!rawNext.isFinite || rawNext.abs() > 9e13) continue;
      final clamped = rawNext < 0 ? 0.0 : rawNext;
      final scaled = clamped * 100.0;
      if (!scaled.isFinite) continue;
      final nextPrice = scaled.round() / 100.0;
      if (!_isValidOverridePrice(nextPrice)) continue;
      final ov = _sanitizeProfileOverride(
        CustomPriceOverride(
          skuKey: s.skuKey,
          brand: s.brand,
          code: s.code,
          name: s.name,
          thickness: s.thickness,
          color: s.color,
          stockM: s.stockM,
          pricePerBar: nextPrice,
          inStock: s.inStock,
        ),
      );
      batch.insert(
        'custom_prices',
        ov.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      _cachedCustomPrices?[ov.skuKey] = ov;
      dirtyKeys.add('PROFILE::${ov.skuKey}');
    }
    if (dirtyKeys.isEmpty) return 0;
    _queueDirtyPriceKeyInBatch(batch, dirtyKeys);
    await batch.commit(noResult: true);
    return dirtyKeys.length;
  }

  // --- Custom Material Rates (Glass & Hardware) ---
  Future<Map<String, CustomMaterialRateOverride>>
      getAllCustomMaterialRates() async {
    if (_cachedMaterialRates != null) {
      return Map<String, CustomMaterialRateOverride>.from(
          _cachedMaterialRates!);
    }
    final db = await database;
    final rows = await db.query('custom_material_rates');
    final map = <String, CustomMaterialRateOverride>{};
    for (final r in rows) {
      final rawPrice = (r['price'] as num?)?.toDouble();
      if (rawPrice == null || !_isValidOverridePrice(rawPrice)) continue;
      final item = CustomMaterialRateOverride.fromMap(r);
      map[item.rateKey] = item;
    }
    _cachedMaterialRates = map;
    return Map<String, CustomMaterialRateOverride>.from(map);
  }

  Future<void> upsertCustomMaterialRate(
    CustomMaterialRateOverride override, {
    String? updatedAt,
    bool markDirty = true,
  }) async {
    if (!_isValidOverridePrice(override.price)) return;
    final db = await database;
    if (markDirty) {
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    batch.insert(
      'custom_material_rates',
      override.toMap(updatedAt: updatedAt),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markDirty) {
      _queueDirtyPriceKeyInBatch(batch, ['${override.category}::${override.rateKey}']);
    }
    await batch.commit(noResult: true);
    _cachedMaterialRates?[override.rateKey] = override;
  }

  Future<List<Map<String, dynamic>>> listPriceOverridesForSync({
    String? sinceIso,
    bool dirtyOnly = false,
  }) async {
    final db = await database;
    final out = <Map<String, dynamic>>[];
    final dirtyKeys = await _getDirtyPriceKeys();
    final fullPush = !dirtyOnly && (sinceIso == null || sinceIso.isEmpty);
    final seenDirty = <String>{};

    final profRows = await db.query('custom_prices');
    for (final r in profRows) {
      final rawSkuKey = r['sku_key'] as String? ?? '';
      final syncKey = 'PROFILE::$rawSkuKey';
      final rawPrice = (r['price_per_bar'] as num?)?.toDouble();
      if (rawSkuKey.isEmpty ||
          rawPrice == null ||
          !_isValidOverridePrice(rawPrice)) {
        if (rawSkuKey.isNotEmpty) seenDirty.add(syncKey);
        continue;
      }
      final ov = CustomPriceOverride.fromMap(r);
      if (!fullPush && !dirtyKeys.contains(syncKey)) continue;
      seenDirty.add(syncKey);
      final rawUpd = r['updated_at'] as String?;
      final iso = (DateTime.tryParse(rawUpd ?? '')?.toUtc() ?? DateTime.now().toUtc())
          .toIso8601String();
      out.add({
        'key': syncKey,
        'kind': 'PROFILE',
        'payloadJson': jsonEncode(ov.toJson()),
        'updatedAt': iso,
      });
    }

    final matRows = await db.query('custom_material_rates');
    for (final r in matRows) {
      final rawRateKey = r['rate_key'] as String? ?? '';
      final rawCat = r['category'] as String? ?? 'HARDWARE';
      final syncKey = '$rawCat::$rawRateKey';
      final rawPrice = (r['price'] as num?)?.toDouble();
      if (rawRateKey.isEmpty ||
          rawPrice == null ||
          !_isValidOverridePrice(rawPrice)) {
        if (rawRateKey.isNotEmpty) seenDirty.add(syncKey);
        continue;
      }
      final ov = CustomMaterialRateOverride.fromMap(r);
      if (!fullPush && !dirtyKeys.contains(syncKey)) continue;
      seenDirty.add(syncKey);
      final rawUpd = r['updated_at'] as String?;
      final iso = (DateTime.tryParse(rawUpd ?? '')?.toUtc() ?? DateTime.now().toUtc())
          .toIso8601String();
      out.add({
        'key': syncKey,
        'kind': ov.category,
        'payloadJson': jsonEncode(ov.toJson()),
        'updatedAt': iso,
      });
    }

    final hwPhotoMap = await _getUserHardwareImagesMap();
    final hwPhotoMeta = await _getUserHardwareImageMetaMap();
    for (final e in hwPhotoMap.entries) {
      final photoKey = e.key.trim();
      final imgVal = e.value.trim();
      if (photoKey.isEmpty || imgVal.isEmpty) continue;
      final syncKey = 'HW_PHOTO::$photoKey';
      if (!fullPush && !dirtyKeys.contains(syncKey)) continue;
      seenDirty.add(syncKey);
      final rawUpd = hwPhotoMeta[photoKey];
      final iso =
          (DateTime.tryParse(rawUpd ?? '')?.toUtc() ?? DateTime.now().toUtc())
              .toIso8601String();
      out.add({
        'key': syncKey,
        'kind': 'HW_PHOTO',
        'payloadJson': jsonEncode({
          'photoKey': photoKey,
          'imageUrl': imgVal,
        }),
        'updatedAt': iso,
      });
    }

    // Propagate locally deleted overrides as soft-delete tombstones
    final nowIso = DateTime.now().toUtc().toIso8601String();
    for (final dk in dirtyKeys) {
      if (seenDirty.contains(dk)) continue;
      final sep = dk.indexOf('::');
      final kind = sep > 0 ? dk.substring(0, sep) : 'PROFILE';
      out.add({
        'key': dk,
        'kind': kind,
        'payloadJson': '{}',
        'updatedAt': nowIso,
        'deletedAt': nowIso,
      });
    }
    return out;
  }

  Future<void> deleteCustomMaterialRate(String rateKey, {bool markDirty = true}) async {
    final db = await database;
    String? cat = _cachedMaterialRates?[rateKey]?.category;
    if (markDirty) {
      if (cat == null) {
        final rows = await db.query(
          'custom_material_rates',
          columns: ['category'],
          where: 'rate_key = ?',
          whereArgs: [rateKey],
        );
        if (rows.isNotEmpty) {
          cat = rows.first['category'] as String?;
        }
      }
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    batch.delete(
      'custom_material_rates',
      where: 'rate_key = ?',
      whereArgs: [rateKey],
    );
    if (markDirty) {
      final resolvedCat = cat ?? (rateKey.startsWith('GLASS|') ? 'GLASS' : 'HARDWARE');
      _queueDirtyPriceKeyInBatch(batch, ['$resolvedCat::$rateKey']);
    }
    await batch.commit(noResult: true);
    _cachedMaterialRates?.remove(rateKey);
  }

  // --- User-Replaced Hardware Photos (stored in app_flags + synced via erp_inventory_items & erp_price_overrides) ---
  Future<Map<String, String>> _getUserHardwareImagesMap() async {
    if (_cachedUserHardwareImages != null) {
      return Map<String, String>.from(_cachedUserHardwareImages!);
    }
    final raw = await _getFlag('user_hardware_images_v1');
    final map = <String, String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = e.key.toString().trim();
            final v = e.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              map[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    _cachedUserHardwareImages = map;
    return Map<String, String>.from(map);
  }

  Future<Map<String, String>> _getUserHardwareImageMetaMap() async {
    if (_cachedUserHardwareImageMeta != null) {
      return Map<String, String>.from(_cachedUserHardwareImageMeta!);
    }
    final raw = await _getFlag('user_hardware_images_meta_v1');
    final map = <String, String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = e.key.toString().trim();
            final v = e.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              map[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    _cachedUserHardwareImageMeta = map;
    return Map<String, String>.from(map);
  }

  Future<bool> hasUserHardwarePhotoKey(String photoKey) async {
    final map = await _getUserHardwareImagesMap();
    return map.containsKey(photoKey.trim());
  }

  Future<void> hydrateUserHardwareImages() async {
    final merged = await _getUserHardwareImagesMap();
    try {
      final db = await database;
      final invRows = await db.query(
        'erp_inventory_items',
        where: 'deleted_at IS NULL',
      );
      for (final r in invRows) {
        final item = ErpInventoryItemModel.fromDbMap(r);
        final sku = item.skuCode.trim();
        final img = item.imageUrl.trim();
        if (sku.isEmpty || img.isEmpty) continue;
        final key = 'CODE::${sku.toUpperCase()}';
        if (img.startsWith('data:image/') && !merged.containsKey(key)) {
          merged[key] = img;
        }
      }
    } catch (_) {}
    AluproImageRegistry.instance.syncUserHardwareImages(merged);
  }

  Future<void> saveCustomHardwarePhoto({
    required String code,
    String name = '',
    required String? imageDataUri,
    String? updatedAt,
    bool markDirty = true,
    bool updateInventoryRow = true,
  }) async {
    final photoKey =
        AluproImageRegistry.buildHardwarePhotoKey(code: code, name: name);
    if (photoKey.isEmpty) return;

    final cleanUri = imageDataUri?.trim() ?? '';
    final nowIso = updatedAt ?? DateTime.now().toUtc().toIso8601String();
    final map = await _getUserHardwareImagesMap();
    final meta = await _getUserHardwareImageMetaMap();

    if (cleanUri.isEmpty) {
      map.remove(photoKey);
      meta.remove(photoKey);
    } else {
      map[photoKey] = cleanUri;
      meta[photoKey] = nowIso;
    }

    _cachedUserHardwareImages = Map<String, String>.from(map);
    _cachedUserHardwareImageMeta = Map<String, String>.from(meta);

    await _setFlag(
      'user_hardware_images_v1',
      map.isEmpty ? null : jsonEncode(map),
    );
    await _setFlag(
      'user_hardware_images_meta_v1',
      meta.isEmpty ? null : jsonEncode(meta),
    );

    if (markDirty) {
      final dirty = await _getDirtyPriceKeys();
      dirty.add('HW_PHOTO::$photoKey');
      _cachedDirtyPriceKeys = Set<String>.from(dirty);
      await _setFlag('dirty_price_override_keys_v1', jsonEncode(dirty.toList()));
    }

    if (updateInventoryRow && code.trim().isNotEmpty) {
      final db = await database;
      final upperSku = code.trim().toUpperCase();
      final invRows = await db.query(
        'erp_inventory_items',
        where: 'UPPER(sku_code) = ? AND deleted_at IS NULL',
        whereArgs: [upperSku],
      );
      if (invRows.isNotEmpty) {
        final existing = ErpInventoryItemModel.fromDbMap(invRows.first);
        String nextInvImg = cleanUri;
        if (nextInvImg.isEmpty) {
          final defAsset = AluproImageRegistry.instance
                  .resolveDefaultHardwareAsset(code: code, name: name) ??
              '';
          nextInvImg = defAsset.startsWith('assets/') ? '/$defAsset' : defAsset;
        }
        await upsertErpInventoryItem(
          existing.copyWith(
            imageUrl: nextInvImg,
            updatedAt: nowIso,
            syncStatus: markDirty ? 'pending' : existing.syncStatus,
          ),
        );
      }
    }

    await hydrateUserHardwareImages();
  }

  Future<void> applyCloudHardwarePhotoOverride({
    required String photoKey,
    required String? imageUrl,
    required String updatedAt,
  }) async {
    final cleanKey = photoKey.trim();
    if (cleanKey.isEmpty) return;
    final cleanImg = imageUrl?.trim() ?? '';
    final map = await _getUserHardwareImagesMap();
    final meta = await _getUserHardwareImageMetaMap();
    if (cleanImg.isEmpty) {
      map.remove(cleanKey);
      meta.remove(cleanKey);
    } else {
      map[cleanKey] = cleanImg;
      meta[cleanKey] = updatedAt;
    }
    _cachedUserHardwareImages = Map<String, String>.from(map);
    _cachedUserHardwareImageMeta = Map<String, String>.from(meta);
    await _setFlag(
      'user_hardware_images_v1',
      map.isEmpty ? null : jsonEncode(map),
    );
    await _setFlag(
      'user_hardware_images_meta_v1',
      meta.isEmpty ? null : jsonEncode(meta),
    );
    if (cleanKey.startsWith('CODE::')) {
      final upperSku = cleanKey.substring(6).trim().toUpperCase();
      if (upperSku.isNotEmpty) {
        final db = await database;
        final invRows = await db.query(
          'erp_inventory_items',
          where: 'UPPER(sku_code) = ? AND deleted_at IS NULL',
          whereArgs: [upperSku],
        );
        if (invRows.isNotEmpty) {
          final existing = ErpInventoryItemModel.fromDbMap(invRows.first);
          if (existing.syncStatus != 'pending') {
            String nextInvImg = cleanImg;
            if (nextInvImg.isEmpty) {
              final defAsset = AluproImageRegistry.instance
                      .resolveDefaultHardwareAsset(
                        code: upperSku,
                        name: existing.name,
                      ) ??
                  '';
              nextInvImg =
                  defAsset.startsWith('assets/') ? '/$defAsset' : defAsset;
            }
            await upsertErpInventoryItem(
              existing.copyWith(imageUrl: nextInvImg),
            );
          }
        }
      }
    }
    await hydrateUserHardwareImages();
  }

  // --- User-Replaced Pattern Photos (stored in app_flags + synced via erp_formula_overrides '__pat_img__:<id>') ---
  Future<Map<String, String>> _getUserPatternImagesMap() async {
    if (_cachedUserPatternImages != null) {
      return Map<String, String>.from(_cachedUserPatternImages!);
    }
    final raw = await _getFlag('user_pattern_images_v1');
    final map = <String, String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = e.key.toString().trim();
            final v = e.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              map[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    _cachedUserPatternImages = map;
    return Map<String, String>.from(map);
  }

  Future<Map<String, String>> _getUserPatternImageMetaMap() async {
    if (_cachedUserPatternImageMeta != null) {
      return Map<String, String>.from(_cachedUserPatternImageMeta!);
    }
    final raw = await _getFlag('user_pattern_images_meta_v1');
    final map = <String, String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final k = e.key.toString().trim();
            final v = e.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              map[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    _cachedUserPatternImageMeta = map;
    return Map<String, String>.from(map);
  }

  Future<bool> hasUserPatternPhoto(String patternId) async {
    final map = await _getUserPatternImagesMap();
    return map.containsKey(patternId.trim());
  }

  Future<void> hydrateUserPatternImages() async {
    final merged = await _getUserPatternImagesMap();
    AluproImageRegistry.instance.syncUserPatternOverrides(merged);
  }

  Future<void> saveCustomPatternPhoto({
    required String patternId,
    required String? imageDataUri,
    String? updatedAt,
    bool markDirty = true,
  }) async {
    final cleanId = patternId.trim();
    if (cleanId.isEmpty) return;

    final cleanUri = imageDataUri?.trim() ?? '';
    final nowIso = updatedAt ?? DateTime.now().toUtc().toIso8601String();
    final map = await _getUserPatternImagesMap();
    final meta = await _getUserPatternImageMetaMap();

    if (cleanUri.isEmpty) {
      map.remove(cleanId);
      meta.remove(cleanId);
    } else {
      map[cleanId] = cleanUri;
      meta[cleanId] = nowIso;
    }

    _cachedUserPatternImages = Map<String, String>.from(map);
    _cachedUserPatternImageMeta = Map<String, String>.from(meta);

    await _setFlag(
      'user_pattern_images_v1',
      map.isEmpty ? null : jsonEncode(map),
    );
    await _setFlag(
      'user_pattern_images_meta_v1',
      meta.isEmpty ? null : jsonEncode(meta),
    );

    final syncId = '$patternPhotoSyncPrefix$cleanId';
    if (markDirty) {
      await _addDirtyFormulaId(syncId);
    } else {
      await removeDirtyFormulaIds([syncId]);
    }

    // Also keep CustomProfileSystem.patternImagePath aligned if this pattern is a user custom system
    try {
      final db = await database;
      final sysRows = await db.query(
        'custom_profile_systems',
        where: 'id = ?',
        whereArgs: [cleanId],
        limit: 1,
      );
      if (sysRows.isNotEmpty) {
        final sys = CustomProfileSystem.fromMap(sysRows.first);
        final updatedSys = CustomProfileSystem(
          id: sys.id,
          categoryId: sys.categoryId,
          brandId: sys.brandId,
          brandTitle: sys.brandTitle,
          priceBrandKey: sys.priceBrandKey,
          brandLogoPath: sys.brandLogoPath,
          systemTitle: sys.systemTitle,
          patternTitle: sys.patternTitle,
          patternSubtitle: sys.patternSubtitle,
          patternImagePath: cleanUri.isEmpty ? null : cleanUri,
          tableMode: sys.tableMode,
          auxType: sys.auxType,
          auxLabel: sys.auxLabel,
          formulaTable: sys.formulaTable,
          profileImagePaths: sys.profileImagePaths,
          enabled: sys.enabled,
          createdAt: sys.createdAt,
          updatedAt: DateTime.tryParse(nowIso)?.toUtc() ?? DateTime.now().toUtc(),
        );
        await upsertCustomProfileSystem(updatedSys, markDirty: markDirty);
        final allCustom = await listCustomProfileSystems();
        AluproImageRegistry.instance.syncCustomSystems(allCustom);
      }
    } catch (_) {}

    await hydrateUserPatternImages();
  }

  Future<void> applyCloudPatternPhotoOverride({
    required String patternId,
    required String? imageUrl,
    required String updatedAt,
  }) async {
    final cleanId = patternId.trim();
    if (cleanId.isEmpty) return;
    await saveCustomPatternPhoto(
      patternId: cleanId,
      imageDataUri: imageUrl,
      updatedAt: updatedAt,
      markDirty: false,
    );
  }

  // --- Pricing JSON Backup Export / Import ---
  Future<String> exportPricesBackupJson() async {
    final profs = await getAllCustomPrices();
    final mats = await getAllCustomMaterialRates();
    final markup = await getPricingMarkupDefaults();
    final payload = {
      'type': 'akkaraphon_price_backup',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'profileOverrides': profs.values.map((e) => e.toJson()).toList(),
      'materialOverrides': mats.values.map((e) => e.toJson()).toList(),
      'markupDefaults': markup.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<({int profilesImported, int materialsImported})>
      importPricesBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final profList = <CustomPriceOverride>[];
    for (final e in (decoded['profileOverrides'] as List<dynamic>? ?? [])) {
      if (e is! Map<String, dynamic>) continue;
      final rawPrice = (e['pricePerBar'] as num?)?.toDouble();
      if (rawPrice == null || !_isValidOverridePrice(rawPrice)) continue;
      profList.add(CustomPriceOverride.fromJson(e));
    }
    final matList = <CustomMaterialRateOverride>[];
    for (final e in (decoded['materialOverrides'] as List<dynamic>? ?? [])) {
      if (e is! Map<String, dynamic>) continue;
      final rawPrice = (e['price'] as num?)?.toDouble();
      if (rawPrice == null || !_isValidOverridePrice(rawPrice)) continue;
      matList.add(CustomMaterialRateOverride.fromJson(e));
    }

    final db = await database;
    final dirtyKeys = <String>[];
    if (profList.isNotEmpty || matList.isNotEmpty) {
      await _getDirtyPriceKeys();
    }
    final batch = db.batch();
    for (final pItem in profList) {
      batch.insert(
        'custom_prices',
        pItem.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      _cachedCustomPrices?[pItem.skuKey] = pItem;
      dirtyKeys.add('PROFILE::${pItem.skuKey}');
    }
    for (final mItem in matList) {
      batch.insert(
        'custom_material_rates',
        mItem.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      _cachedMaterialRates?[mItem.rateKey] = mItem;
      dirtyKeys.add('${mItem.category}::${mItem.rateKey}');
    }
    if (dirtyKeys.isNotEmpty) {
      _queueDirtyPriceKeyInBatch(batch, dirtyKeys);
    }
    await batch.commit(noResult: true);
    if (decoded['markupDefaults'] is Map<String, dynamic>) {
      await savePricingMarkupDefaults(
        PricingMarkupDefaults.fromJson(
          decoded['markupDefaults'] as Map<String, dynamic>,
        ),
      );
    }
    return (
      profilesImported: profList.length,
      materialsImported: matList.length,
    );
  }

  // --- Custom Profile Systems (Studio) ---
  Future<Set<String>> _getDirtyCustomSystemIds() async {
    if (_cachedDirtyCustomSystemIds != null) {
      return Set<String>.from(_cachedDirtyCustomSystemIds!);
    }
    final raw = await _getFlag('dirty_custom_system_ids_v1');
    if (raw == null || raw.isEmpty) {
      _cachedDirtyCustomSystemIds = {};
      return {};
    }
    try {
      _cachedDirtyCustomSystemIds = Set<String>.from(
        (jsonDecode(raw) as List<dynamic>).map((e) => e.toString()),
      );
      return Set<String>.from(_cachedDirtyCustomSystemIds!);
    } catch (_) {
      _cachedDirtyCustomSystemIds = {};
      return {};
    }
  }

  Future<bool> isCustomSystemDirty(String id) async {
    final ids = await _getDirtyCustomSystemIds();
    return ids.contains(id);
  }

  Future<void> _addDirtyCustomSystemId(String id) async {
    final current = await _getDirtyCustomSystemIds();
    if (current.add(id)) {
      _cachedDirtyCustomSystemIds = Set<String>.from(current);
      await _setFlag('dirty_custom_system_ids_v1', jsonEncode(current.toList()));
    }
  }

  Future<void> removeDirtyCustomSystemIds(Iterable<String> ids) async {
    final toRemove = ids.toSet();
    if (toRemove.isEmpty) return;
    final current = await _getDirtyCustomSystemIds();
    current.removeAll(toRemove);
    _cachedDirtyCustomSystemIds = Set<String>.from(current);
    await _setFlag(
      'dirty_custom_system_ids_v1',
      current.isEmpty ? null : jsonEncode(current.toList()),
    );
  }

  Future<void> clearDirtyCustomSystemIds() async {
    _cachedDirtyCustomSystemIds = {};
    await _setFlag('dirty_custom_system_ids_v1', null);
  }

  Future<void> removeDirtyCustomSystemIdsIfUnchanged(
    List<Map<String, dynamic>> pushedSystems,
  ) async {
    if (pushedSystems.isEmpty) return;
    final db = await database;
    final safeToClear = <String>[];
    for (final m in pushedSystems) {
      final sysId = m['id'] as String? ?? '';
      if (sysId.isEmpty) continue;
      final isDelete = m['deletedAt'] != null && m['deletedAt'].toString().isNotEmpty;
      final rows = await db.query(
        'custom_profile_systems',
        columns: ['updated_at'],
        where: 'id = ?',
        whereArgs: [sysId],
        limit: 1,
      );
      if (isDelete) {
        if (rows.isEmpty) safeToClear.add(sysId);
      } else if (rows.isNotEmpty) {
        final pushedDt = DateTime.tryParse(m['updatedAt']?.toString() ?? '')?.toUtc();
        final curDt = DateTime.tryParse(rows.first['updated_at'] as String? ?? '')?.toUtc();
        if (pushedDt == null || curDt == null || !curDt.isAfter(pushedDt)) {
          safeToClear.add(sysId);
        }
      }
    }
    if (safeToClear.isNotEmpty) {
      await removeDirtyCustomSystemIds(safeToClear);
    }
  }

  Future<String?> getCustomSystemUpdatedAt(String id) async {
    final db = await database;
    final rows = await db.query(
      'custom_profile_systems',
      columns: ['updated_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['updated_at'] as String?;
  }

  Future<List<Map<String, dynamic>>> listCustomSystemsForSync({
    String? sinceIso,
    bool dirtyOnly = false,
  }) async {
    final dirtyIds = await _getDirtyCustomSystemIds();
    final fullPush = !dirtyOnly && (sinceIso == null || sinceIso.isEmpty);
    final all = await listCustomProfileSystems();
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (final s in all) {
      if (!fullPush && !dirtyIds.contains(s.id)) continue;
      seen.add(s.id);
      out.add({
        'id': s.id,
        'categoryId': s.categoryId,
        'brandId': s.brandId,
        'brandTitle': s.brandTitle,
        'priceBrandKey': s.priceBrandKey,
        'brandLogoPath': s.brandLogoPath,
        'systemTitle': s.systemTitle,
        'patternTitle': s.patternTitle,
        'patternSubtitle': s.patternSubtitle,
        'patternImagePath': s.patternImagePath,
        'tableMode': s.tableMode.name,
        'auxType': s.auxType.name,
        'auxLabel': s.auxLabel,
        'formulaJson': jsonEncode(s.formulaTable.toJson()),
        'profileImagesJson': jsonEncode(s.profileImagePaths),
        'enabled': s.enabled,
        'updatedAt': s.updatedAt.toUtc().toIso8601String(),
      });
    }

    final nowIso = DateTime.now().toUtc().toIso8601String();
    for (final dk in dirtyIds) {
      if (seen.contains(dk)) continue;
      out.add({
        'id': dk,
        'formulaJson': '{}',
        'profileImagesJson': '{}',
        'enabled': false,
        'updatedAt': nowIso,
        'deletedAt': nowIso,
      });
    }
    return out;
  }

  Future<List<CustomProfileSystem>> listCustomProfileSystems() async {
    final db = await database;
    final rows = await db.query(
      'custom_profile_systems',
      orderBy: 'updated_at DESC',
    );
    return rows.map(CustomProfileSystem.fromMap).toList();
  }

  Future<void> upsertCustomProfileSystem(
    CustomProfileSystem system, {
    bool markDirty = true,
  }) async {
    final db = await database;
    await db.insert(
      'custom_profile_systems',
      system.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (markDirty) {
      await _addDirtyCustomSystemId(system.id);
    } else {
      await removeDirtyCustomSystemIds([system.id]);
    }
  }

  Future<void> deleteCustomProfileSystem(
    String id, {
    bool markDirty = true,
  }) async {
    final db = await database;
    await db.delete(
      'custom_profile_systems',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (markDirty) {
      await _addDirtyCustomSystemId(id);
    } else {
      await removeDirtyCustomSystemIds([id]);
    }
  }

  // --- Projects & Items ---
  Future<List<SavedProject>> listProjects() async {
    final db = await database;
    final pRows = await db.query(
      'projects',
      where: 'deleted_at IS NULL',
      orderBy: 'updated_at DESC',
    );
    final result = <SavedProject>[];
    for (final pr in pRows) {
      final pid = pr['id'] as int;
      final itemRows = await db.query(
        'project_items',
        where: 'project_id = ?',
        whereArgs: [pid],
        orderBy: 'sort_index ASC, id ASC',
      );
      result.add(
        SavedProject(
          id: pid,
          name: pr['name'] as String,
          note: pr['note'] as String? ?? '',
          customerName: pr['customer_name'] as String? ?? '',
          customerPhone: pr['customer_phone'] as String? ?? '',
          customerAddress: pr['customer_address'] as String? ?? '',
          customerContactId: pr['customer_contact_id'] as String?,
          status: (pr['status'] as String?)?.isNotEmpty == true
              ? pr['status'] as String
              : 'DRAFT',
          vatEnabled: (pr['vat_enabled'] as int? ?? 1) != 0,
          costSummaryJson: (pr['cost_summary_json'] as String?)?.isNotEmpty == true
              ? pr['cost_summary_json'] as String
              : '{}',
          createdAt: DateTime.parse(pr['created_at'] as String),
          updatedAt: DateTime.parse(pr['updated_at'] as String),
          items: itemRows.map(SavedProjectItem.fromMap).toList(),
        ),
      );
    }
    return result;
  }

  Future<SavedProject?> getProject(int projectId) async {
    final db = await database;
    final pRows = await db.query(
      'projects',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [projectId],
    );
    if (pRows.isEmpty) return null;
    final pr = pRows.first;
    final itemRows = await db.query(
      'project_items',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'sort_index ASC, id ASC',
    );
    return SavedProject(
      id: projectId,
      name: pr['name'] as String,
      note: pr['note'] as String? ?? '',
      customerName: pr['customer_name'] as String? ?? '',
      customerPhone: pr['customer_phone'] as String? ?? '',
      customerAddress: pr['customer_address'] as String? ?? '',
      customerContactId: pr['customer_contact_id'] as String?,
      status: (pr['status'] as String?)?.isNotEmpty == true
          ? pr['status'] as String
          : 'DRAFT',
      vatEnabled: (pr['vat_enabled'] as int? ?? 1) != 0,
      costSummaryJson: (pr['cost_summary_json'] as String?)?.isNotEmpty == true
          ? pr['cost_summary_json'] as String
          : '{}',
      createdAt: DateTime.parse(pr['created_at'] as String),
      updatedAt: DateTime.parse(pr['updated_at'] as String),
      items: itemRows.map(SavedProjectItem.fromMap).toList(),
    );
  }

  Future<int> createProject({
    required String name,
    String note = '',
    String customerName = '',
    String customerPhone = '',
    String customerAddress = '',
  }) async {
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    final cloudId = _generateCloudId('prj');
    return db.insert('projects', {
      'name': name,
      'note': note,
      'customer_name': customerName.trim(),
      'customer_phone': customerPhone.trim(),
      'customer_address': customerAddress.trim(),
      'cloud_id': cloudId,
      'sync_status': 'pending',
      'created_at': now,
      'updated_at': now,
    });
  }

  /// Returns a monotonic UTC ISO timestamp strictly greater than any existing
  /// `updated_at` on [projectId], preventing device clock skew from generating
  /// LWW-stale local edits that would bounce on sync.
  Future<String> _nextMonotonicProjectUpdatedAt(
    DatabaseExecutor db,
    int projectId,
  ) async {
    final nowUtc = DateTime.now().toUtc();
    final rows = await db.query(
      'projects',
      columns: ['updated_at'],
      where: 'id = ?',
      whereArgs: [projectId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final raw = rows.first['updated_at'] as String?;
      final parsed = raw != null ? DateTime.tryParse(raw)?.toUtc() : null;
      if (parsed != null && !nowUtc.isAfter(parsed)) {
        return parsed.add(const Duration(milliseconds: 1)).toIso8601String();
      }
    }
    return nowUtc.toIso8601String();
  }

  Future<void> updateProjectMeta(
    int projectId, {
    required String name,
    required String note,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
  }) async {
    final db = await database;
    final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, projectId);
    final payload = <String, Object?>{
      'name': name,
      'note': note,
      'sync_status': 'pending',
      'updated_at': nextUpdatedAt,
    };
    if (customerName != null) payload['customer_name'] = customerName.trim();
    if (customerPhone != null) payload['customer_phone'] = customerPhone.trim();
    if (customerAddress != null) {
      payload['customer_address'] = customerAddress.trim();
    }
    await db.update(
      'projects',
      payload,
      where: 'id = ?',
      whereArgs: [projectId],
    );
  }

  Future<void> deleteProject(int projectId) async {
    final db = await database;
    final rows = await db.query(
      'projects',
      columns: ['cloud_id', 'sync_status'],
      where: 'id = ?',
      whereArgs: [projectId],
    );
    if (rows.isEmpty) return;
    final cloudId = (rows.first['cloud_id'] as String?) ?? '';
    CloudSession? session;
    bool sessionCorruptOrExpired = false;
    try {
      session = await getCloudSession();
      if (session == null) {
        sessionCorruptOrExpired = await isCloudSessionExpired();
      }
    } catch (_) {
      sessionCorruptOrExpired = true;
    }
    // P0-3: Keep a soft-delete tombstone if synced/logged-in so cloud deletion propagates across devices
    if (cloudId.isNotEmpty && (session != null || sessionCorruptOrExpired)) {
      final now = await _nextMonotonicProjectUpdatedAt(db, projectId);
      await db.update(
        'projects',
        {'deleted_at': now, 'sync_status': 'pending', 'updated_at': now},
        where: 'id = ?',
        whereArgs: [projectId],
      );
    } else {
      await db.delete('projects', where: 'id = ?', whereArgs: [projectId]);
    }
  }

  /// Duplicates an existing [SavedProject] (including all openings/dimensions,
  /// specs, evaluated cut lists, hardware, optional customer info, pricing config,
  /// and customer quotation draft) into a brand-new local+cloud project.
  Future<int> duplicateProject(
    int sourceProjectId, {
    String? newName,
    bool copyCustomerInfo = true,
    bool copyPricingConfig = true,
  }) async {
    final source = await getProject(sourceProjectId);
    if (source == null) {
      throw StateError('ไม่พบโปรเจกต์ต้นฉบับสำหรับคัดลอก');
    }
    final cleanName = (newName ?? '').trim().isNotEmpty
        ? newName!.trim()
        : '${source.name} (สำเนา)';

    final sourcePricing = copyPricingConfig
        ? await getProjectPricingConfig(sourceProjectId)
        : null;
    final sourceDraft = copyCustomerInfo
        ? await getProjectQuotationCustomerDraft(sourceProjectId)
        : null;

    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    final newCloudId = _generateCloudId('prj');

    final newProjectId = await db.transaction<int>((txn) async {
      final pid = await txn.insert('projects', {
        'name': cleanName,
        'note': source.note,
        'customer_name': copyCustomerInfo ? source.customerName.trim() : '',
        'customer_phone': copyCustomerInfo ? source.customerPhone.trim() : '',
        'customer_address': copyCustomerInfo ? source.customerAddress.trim() : '',
        'cloud_id': newCloudId,
        'sync_status': 'pending',
        'created_at': now,
        'updated_at': now,
      });

      for (int i = 0; i < source.items.length; i++) {
        final it = source.items[i];
        final clonedItem = SavedProjectItem(
          projectId: pid,
          sortIndex: i,
          refCode: it.refCode,
          installLocation: it.installLocation,
          brandTitle: it.brandTitle,
          priceBrandKey: it.priceBrandKey,
          systemTitle: it.systemTitle,
          patternId: it.patternId,
          patternTitle: it.patternTitle,
          selectedOptions: Map<String, String>.from(it.selectedOptions),
          sizeRows: List<SizeRowInput>.from(it.sizeRows),
          evaluatedSets: List<EvaluatedSetResult>.from(it.evaluatedSets),
          hardware: List<AggregatedHardwareItem>.from(it.hardware),
        );
        await txn.insert('project_items', clonedItem.toMap());
      }
      return pid;
    });

    if (sourcePricing != null) {
      await saveProjectPricingConfig(newProjectId, sourcePricing);
    }
    if (sourceDraft != null) {
      await saveProjectQuotationCustomerDraft(
        newProjectId,
        ProjectQuotationCustomerDraft(
          docTitle: sourceDraft.docTitle,
          customerEntityType: sourceDraft.customerEntityType,
          customerName: sourceDraft.customerName,
          customerTaxId: sourceDraft.customerTaxId,
          customerBranch: sourceDraft.customerBranch,
          customerAddress: sourceDraft.customerAddress,
          customerPostalCode: sourceDraft.customerPostalCode,
          customerContactPerson: sourceDraft.customerContactPerson,
          customerContact: sourceDraft.customerContact,
          customerEmail: sourceDraft.customerEmail,
          projectName: cleanName,
          projectLocation: sourceDraft.projectLocation,
        ),
        syncProjectCustomerColumns: false,
        recordGlobalHistory: false,
      );
    }
    return newProjectId;
  }

  /// Duplicates a single [SavedProjectItem] into the same project (keeping all
  /// dimensions/sizeRows and specs intact) and marks the project pending sync.
  Future<int> duplicateProjectItem(
    int itemId, {
    String? overrideRefCode,
  }) async {
    final db = await database;
    final rows = await db.query(
      'project_items',
      where: 'id = ?',
      whereArgs: [itemId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('ไม่พบรายการที่ต้องการคัดลอก');
    }
    final source = SavedProjectItem.fromMap(rows.first);
    final nextRef = overrideRefCode != null
        ? overrideRefCode.trim()
        : (source.refCode.trim().isNotEmpty
            ? '${source.refCode.trim()}-สำเนา'
            : '');
    final cloned = SavedProjectItem(
      projectId: source.projectId,
      sortIndex: source.sortIndex + 1,
      refCode: nextRef,
      installLocation: source.installLocation,
      brandTitle: source.brandTitle,
      priceBrandKey: source.priceBrandKey,
      systemTitle: source.systemTitle,
      patternId: source.patternId,
      patternTitle: source.patternTitle,
      selectedOptions: Map<String, String>.from(source.selectedOptions),
      sizeRows: List<SizeRowInput>.from(source.sizeRows),
      evaluatedSets: List<EvaluatedSetResult>.from(source.evaluatedSets),
      hardware: List<AggregatedHardwareItem>.from(source.hardware),
    );
    return addProjectItem(cloned);
  }

  Future<int> addProjectItem(SavedProjectItem item) async {
    final db = await database;
    final existing = await db.query(
      'project_items',
      columns: ['id'],
      where: 'project_id = ?',
      whereArgs: [item.projectId],
    );
    final toInsert = SavedProjectItem(
      projectId: item.projectId,
      sortIndex: existing.length,
      refCode: item.refCode,
      installLocation: item.installLocation,
      brandTitle: item.brandTitle,
      priceBrandKey: item.priceBrandKey,
      systemTitle: item.systemTitle,
      patternId: item.patternId,
      patternTitle: item.patternTitle,
      selectedOptions: item.selectedOptions,
      sizeRows: item.sizeRows,
      evaluatedSets: item.evaluatedSets,
      hardware: item.hardware,
    );
    final id = await db.insert('project_items', toInsert.toMap());
    final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, item.projectId);
    await db.update(
      'projects',
      {
        'sync_status': 'pending',
        'updated_at': nextUpdatedAt,
      },
      where: 'id = ?',
      whereArgs: [item.projectId],
    );
    return id;
  }

  Future<void> updateProjectItemMeta(int itemId,
      {required String refCode, required String installLocation}) async {
    final db = await database;
    final rows = await db.query(
      'project_items',
      columns: ['project_id'],
      where: 'id = ?',
      whereArgs: [itemId],
    );
    await db.update(
      'project_items',
      {
        'ref_code': refCode,
        'install_location': installLocation,
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
    if (rows.isNotEmpty) {
      final pid = rows.first['project_id'] as int;
      final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, pid);
      await db.update(
        'projects',
        {
          'sync_status': 'pending',
          'updated_at': nextUpdatedAt,
        },
        where: 'id = ?',
        whereArgs: [pid],
      );
    }
  }

  Future<void> updateProjectItemMaterials({
    required int itemId,
    required int projectId,
    required List<EvaluatedSetResult> evaluatedSets,
    required List<AggregatedHardwareItem> hardware,
  }) async {
    final db = await database;
    await db.update(
      'project_items',
      {
        'evaluated_sets_json':
            jsonEncode(evaluatedSets.map((e) => e.toJson()).toList()),
        'hardware_json': jsonEncode(hardware.map((e) => e.toJson()).toList()),
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
    final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, projectId);
    await db.update(
      'projects',
      {
        'sync_status': 'pending',
        'updated_at': nextUpdatedAt,
      },
      where: 'id = ?',
      whereArgs: [projectId],
    );
  }

  /// Updates an existing project item in-place (brand/system/pattern/options/sizes/
  /// cuts/glasses/hardware) while preserving its row ID, sort order, refCode,
  /// and installLocation.
  Future<void> updateProjectItemFull(SavedProjectItem item) async {
    if (item.id == null) {
      throw ArgumentError('SavedProjectItem.id is required for in-place update');
    }
    final db = await database;
    await db.update(
      'project_items',
      {
        'ref_code': item.refCode,
        'install_location': item.installLocation,
        'brand_title': item.brandTitle,
        'price_brand_key': item.priceBrandKey,
        'system_title': item.systemTitle,
        'pattern_id': item.patternId,
        'pattern_title': item.patternTitle,
        'selected_options_json': jsonEncode(item.selectedOptions),
        'size_rows_json':
            jsonEncode(item.sizeRows.map((e) => e.toJson()).toList()),
        'evaluated_sets_json':
            jsonEncode(item.evaluatedSets.map((e) => e.toJson()).toList()),
        'hardware_json':
            jsonEncode(item.hardware.map((e) => e.toJson()).toList()),
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
    final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, item.projectId);
    await db.update(
      'projects',
      {
        'sync_status': 'pending',
        'updated_at': nextUpdatedAt,
      },
      where: 'id = ?',
      whereArgs: [item.projectId],
    );
  }

  Future<void> deleteProjectItem(int itemId, int projectId) async {
    final db = await database;
    await db.delete('project_items', where: 'id = ?', whereArgs: [itemId]);
    final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(db, projectId);
    await db.update(
      'projects',
      {
        'sync_status': 'pending',
        'updated_at': nextUpdatedAt,
      },
      where: 'id = ?',
      whereArgs: [projectId],
    );
  }

  /// Atomically replaces a single multi-size [existingItemId] in [projectId]
  /// with [splitItems] (one item per size row) at the exact same position in
  /// the project's item order, re-indexing `sort_index` sequentially.
  Future<void> replaceProjectItemWithSplitItems({
    required int projectId,
    required int existingItemId,
    required List<SavedProjectItem> splitItems,
  }) async {
    if (splitItems.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'project_items',
        where: 'project_id = ?',
        whereArgs: [projectId],
        orderBy: 'sort_index ASC, id ASC',
      );
      final current = rows.map(SavedProjectItem.fromMap).toList();
      final targetIdx = current.indexWhere((it) => it.id == existingItemId);
      if (targetIdx < 0) return;

      await txn.delete(
        'project_items',
        where: 'id = ?',
        whereArgs: [existingItemId],
      );

      final reordered = <SavedProjectItem>[
        ...current.sublist(0, targetIdx),
        ...splitItems,
        ...current.sublist(targetIdx + 1),
      ];

      for (int idx = 0; idx < reordered.length; idx++) {
        final it = reordered[idx];
        if (it.id != null && it.id != existingItemId) {
          await txn.update(
            'project_items',
            {'sort_index': idx},
            where: 'id = ?',
            whereArgs: [it.id],
          );
        } else {
          final toInsert = SavedProjectItem(
            projectId: projectId,
            sortIndex: idx,
            refCode: it.refCode,
            installLocation: it.installLocation,
            brandTitle: it.brandTitle,
            priceBrandKey: it.priceBrandKey,
            systemTitle: it.systemTitle,
            patternId: it.patternId,
            patternTitle: it.patternTitle,
            selectedOptions: it.selectedOptions,
            sizeRows: it.sizeRows,
            evaluatedSets: it.evaluatedSets,
            hardware: it.hardware,
          );
          await txn.insert('project_items', toInsert.toMap());
        }
      }

      final nextUpdatedAt = await _nextMonotonicProjectUpdatedAt(txn, projectId);
      await txn.update(
        'projects',
        {
          'sync_status': 'pending',
          'updated_at': nextUpdatedAt,
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
    });
  }

  // --- Quotations ---
  Future<bool> isQuotationNumberUsed(
    String qtNumber, {
    int? excludeQuotationId,
  }) async {
    final db = await database;
    final rows = excludeQuotationId != null
        ? await db.query(
            'quotations',
            columns: ['id'],
            where: 'qt_number = ? AND id != ?',
            whereArgs: [qtNumber.trim(), excludeQuotationId],
          )
        : await db.query(
            'quotations',
            columns: ['id'],
            where: 'qt_number = ?',
            whereArgs: [qtNumber.trim()],
          );
    return rows.isNotEmpty;
  }

  Future<int> saveQuotation(SavedQuotation qt) async {
    final db = await database;
    return db.insert('quotations', qt.toMap());
  }

  Future<void> updateQuotation(SavedQuotation qt) async {
    if (qt.id == null) {
      throw ArgumentError('SavedQuotation.id is required for update');
    }
    final db = await database;
    final map = qt.toMap()..remove('id');
    await db.update(
      'quotations',
      map,
      where: 'id = ?',
      whereArgs: [qt.id],
    );
  }

  /// Deletes a saved project quotation from the local `quotations` history table.
  Future<void> deleteQuotation(int quotationId) async {
    final db = await database;
    await db.delete(
      'quotations',
      where: 'id = ?',
      whereArgs: [quotationId],
    );
  }

  Future<List<SavedQuotation>> listQuotationsForProject(int projectId) async {
    final db = await database;
    final rows = await db.query(
      'quotations',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return rows.map(SavedQuotation.fromMap).toList();
  }

  // --- Persistent Quotation Customer Draft & Customer History ---
  Future<ProjectQuotationCustomerDraft?> getProjectQuotationCustomerDraft(
    int projectId,
  ) async {
    final raw = await _getFlag('project_qt_customer_draft_$projectId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ProjectQuotationCustomerDraft.fromJson(decoded);
      }
      if (decoded is Map) {
        return ProjectQuotationCustomerDraft.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveProjectQuotationCustomerDraft(
    int projectId,
    ProjectQuotationCustomerDraft draft, {
    bool syncProjectCustomerColumns = true,
    bool recordGlobalHistory = false,
  }) async {
    await _setFlag(
      'project_qt_customer_draft_$projectId',
      jsonEncode(draft.toJson()),
    );

    final db = await database;
    final cleanName = draft.customerName.trim();
    final cleanTax = draft.customerTaxId.trim();
    final cleanBranch = draft.customerBranch.trim();
    final cleanPostal = draft.customerPostalCode.trim();
    final cleanPerson = draft.customerContactPerson.trim();
    final cleanPhone = draft.customerContact.trim();
    final cleanEmail = draft.customerEmail.trim();
    final cleanAddr = draft.customerAddress.trim();
    final cleanFullAddr = (cleanPostal.isNotEmpty &&
            cleanAddr.isNotEmpty &&
            !cleanAddr.endsWith(cleanPostal))
        ? '$cleanAddr $cleanPostal'
        : (cleanAddr.isNotEmpty ? cleanAddr : cleanPostal);
    final cleanLoc = draft.projectLocation.trim();

    String existingProjTitle = '';
    if (syncProjectCustomerColumns) {
      final pRows = await db.query(
        'projects',
        columns: ['name', 'customer_name', 'customer_phone', 'customer_address'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [projectId],
        limit: 1,
      );
      if (pRows.isNotEmpty) {
        final row = pRows.first;
        existingProjTitle = (row['name'] as String? ?? '').trim();
        final prevName = (row['customer_name'] as String? ?? '').trim();
        final prevPhone = (row['customer_phone'] as String? ?? '').trim();
        final prevAddr = (row['customer_address'] as String? ?? '').trim();
            final isJustAutoProjectTitle = cleanName == existingProjTitle &&
                cleanPhone.isEmpty &&
                cleanTax.isEmpty &&
                cleanFullAddr.isEmpty;
            if (!isJustAutoProjectTitle) {
              final nextCustName =
                  cleanName != existingProjTitle ? cleanName : prevName;
              if (nextCustName != prevName ||
                  cleanPhone != prevPhone ||
                  cleanFullAddr != prevAddr) {
                final nextUpdatedAt =
                    await _nextMonotonicProjectUpdatedAt(db, projectId);
                await db.update(
                  'projects',
                  {
                    'customer_name': nextCustName,
                    'customer_phone': cleanPhone,
                    'customer_address': cleanFullAddr,
                    'sync_status': 'pending',
                    'updated_at': nextUpdatedAt,
                  },
                  where: 'id = ?',
                  whereArgs: [projectId],
                );
              }
            }
      }
    }

    final shouldRecordHistory = cleanName.isNotEmpty &&
        (recordGlobalHistory ||
            cleanTax.isNotEmpty ||
            cleanPhone.isNotEmpty ||
            cleanAddr.isNotEmpty ||
            cleanLoc.isNotEmpty ||
            (existingProjTitle.isNotEmpty && cleanName != existingProjTitle));
    if (shouldRecordHistory &&
        !(existingProjTitle.isNotEmpty &&
            cleanName == existingProjTitle &&
            cleanTax.isEmpty &&
            cleanPhone.isEmpty &&
            cleanAddr.isEmpty)) {
      await _upsertSavedCustomerHistoryEntry(
        SavedCustomerHistoryEntry(
          customerName: cleanName,
          customerEntityType: draft.customerEntityType.trim(),
          customerTaxId: cleanTax,
          customerBranch: cleanBranch,
          customerAddress: cleanAddr,
          customerPostalCode: cleanPostal,
          customerContactPerson: cleanPerson,
          customerContact: cleanPhone,
          customerEmail: cleanEmail,
          projectLocation: cleanLoc,
          sourceLabel: 'บันทึกล่าสุด',
        ),
      );
    }
  }

  Future<void> _upsertSavedCustomerHistoryEntry(
    SavedCustomerHistoryEntry entry,
  ) async {
    final cleanName = entry.customerName.trim();
    if (cleanName.isEmpty) return;
    final raw = await _getFlag('saved_qt_customer_history_v1');
    final list = <SavedCustomerHistoryEntry>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final parsed = SavedCustomerHistoryEntry.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (parsed.customerName.trim().isNotEmpty) {
                list.add(parsed);
              }
            }
          }
        }
      } catch (_) {}
    }

    final normTarget = cleanName.toLowerCase();
    SavedCustomerHistoryEntry? previous;
    list.removeWhere((e) {
      final same = e.customerName.trim().toLowerCase() == normTarget;
      if (same && previous == null) previous = e;
      return same;
    });

    final merged = SavedCustomerHistoryEntry(
      customerName: cleanName,
      customerEntityType: entry.customerEntityType.trim().isNotEmpty
          ? entry.customerEntityType.trim()
          : (previous?.customerEntityType ?? ''),
      customerTaxId: entry.customerTaxId.trim().isNotEmpty
          ? entry.customerTaxId.trim()
          : (previous?.customerTaxId ?? ''),
      customerBranch: entry.customerBranch.trim().isNotEmpty
          ? entry.customerBranch.trim()
          : (previous?.customerBranch ?? ''),
      customerAddress: entry.customerAddress.trim().isNotEmpty
          ? entry.customerAddress.trim()
          : (previous?.customerAddress ?? ''),
      customerPostalCode: entry.customerPostalCode.trim().isNotEmpty
          ? entry.customerPostalCode.trim()
          : (previous?.customerPostalCode ?? ''),
      customerContactPerson: entry.customerContactPerson.trim().isNotEmpty
          ? entry.customerContactPerson.trim()
          : (previous?.customerContactPerson ?? ''),
      customerContact: entry.customerContact.trim().isNotEmpty
          ? entry.customerContact.trim()
          : (previous?.customerContact ?? ''),
      customerEmail: entry.customerEmail.trim().isNotEmpty
          ? entry.customerEmail.trim()
          : (previous?.customerEmail ?? ''),
      projectLocation: entry.projectLocation.trim().isNotEmpty
          ? entry.projectLocation.trim()
          : (previous?.projectLocation ?? ''),
      sourceLabel: entry.sourceLabel.isNotEmpty
          ? entry.sourceLabel
          : (previous?.sourceLabel ?? 'ประวัติลูกค้า'),
    );
    list.insert(0, merged);
    if (list.length > 50) {
      list.removeRange(50, list.length);
    }
    await _setFlag(
      'saved_qt_customer_history_v1',
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<SavedCustomerHistoryEntry>> listSavedCustomerHistory() async {
    final db = await database;
    final byKey = <String, SavedCustomerHistoryEntry>{};

    void mergeCandidate(SavedCustomerHistoryEntry cand) {
      final name = cand.customerName.trim();
      if (name.isEmpty) return;
      final key = name.toLowerCase();
      final existing = byKey[key];
      if (existing == null) {
        byKey[key] = SavedCustomerHistoryEntry(
          customerName: name,
          customerEntityType: cand.customerEntityType.trim(),
          customerTaxId: cand.customerTaxId.trim(),
          customerBranch: cand.customerBranch.trim(),
          customerAddress: cand.customerAddress.trim(),
          customerPostalCode: cand.customerPostalCode.trim(),
          customerContactPerson: cand.customerContactPerson.trim(),
          customerContact: cand.customerContact.trim(),
          customerEmail: cand.customerEmail.trim(),
          projectLocation: cand.projectLocation.trim(),
          sourceLabel: cand.sourceLabel,
        );
      } else {
        byKey[key] = SavedCustomerHistoryEntry(
          customerName: existing.customerName,
          customerEntityType: existing.customerEntityType.isNotEmpty
              ? existing.customerEntityType
              : cand.customerEntityType.trim(),
          customerTaxId: existing.customerTaxId.isNotEmpty
              ? existing.customerTaxId
              : cand.customerTaxId.trim(),
          customerBranch: existing.customerBranch.isNotEmpty
              ? existing.customerBranch
              : cand.customerBranch.trim(),
          customerAddress: existing.customerAddress.isNotEmpty
              ? existing.customerAddress
              : cand.customerAddress.trim(),
          customerPostalCode: existing.customerPostalCode.isNotEmpty
              ? existing.customerPostalCode
              : cand.customerPostalCode.trim(),
          customerContactPerson: existing.customerContactPerson.isNotEmpty
              ? existing.customerContactPerson
              : cand.customerContactPerson.trim(),
          customerContact: existing.customerContact.isNotEmpty
              ? existing.customerContact
              : cand.customerContact.trim(),
          customerEmail: existing.customerEmail.isNotEmpty
              ? existing.customerEmail
              : cand.customerEmail.trim(),
          projectLocation: existing.projectLocation.isNotEmpty
              ? existing.projectLocation
              : cand.projectLocation.trim(),
          sourceLabel: existing.sourceLabel.isNotEmpty
              ? existing.sourceLabel
              : cand.sourceLabel,
        );
      }
    }

    // 1. Recent saved customer history flag
    final rawHist = await _getFlag('saved_qt_customer_history_v1');
    if (rawHist != null && rawHist.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHist);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              mergeCandidate(
                SavedCustomerHistoryEntry.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    // 2. Saved Quotations
    try {
      final qtRows = await db.query(
        'quotations',
        columns: [
          'qt_number',
          'customer_name',
          'customer_entity_type',
          'customer_tax_id',
          'customer_branch',
          'customer_address',
          'customer_postal_code',
          'customer_contact_person',
          'customer_contact',
          'customer_email',
          'project_name',
          'project_location',
        ],
        orderBy: 'created_at DESC',
        limit: 80,
      );
      for (final r in qtRows) {
        final cName = (r['customer_name'] as String? ?? '').trim();
        final cType = (r['customer_entity_type'] as String? ?? '').trim();
        final cTax = (r['customer_tax_id'] as String? ?? '').trim();
        final cBranch = (r['customer_branch'] as String? ?? '').trim();
        final cAddr = (r['customer_address'] as String? ?? '').trim();
        final cZip = (r['customer_postal_code'] as String? ?? '').trim();
        final cPerson = (r['customer_contact_person'] as String? ?? '').trim();
        final cPhone = (r['customer_contact'] as String? ?? '').trim();
        final cEmail = (r['customer_email'] as String? ?? '').trim();
        final pName = (r['project_name'] as String? ?? '').trim();
        final pLoc = (r['project_location'] as String? ?? '').trim();
        final qtNo = (r['qt_number'] as String? ?? '').trim();
        if (cName.isEmpty) continue;
        if (cName == pName && cAddr.isEmpty && cPhone.isEmpty && cTax.isEmpty) {
          continue;
        }
        mergeCandidate(
          SavedCustomerHistoryEntry(
            customerName: cName,
            customerEntityType: cType,
            customerTaxId: cTax,
            customerBranch: cBranch,
            customerAddress: cAddr,
            customerPostalCode: cZip,
            customerContactPerson: cPerson,
            customerContact: cPhone,
            customerEmail: cEmail,
            projectLocation: pLoc,
            sourceLabel: qtNo.isNotEmpty ? 'ใบเสนอราคา $qtNo' : 'ใบเสนอราคาเดิม',
          ),
        );
      }
    } catch (_) {}

    // 3. ERP Customer Contacts
    try {
      final cRows = await db.query(
        'erp_contacts',
        columns: [
          'name',
          'branch_name',
          'tax_id',
          'address',
          'phone',
          'contact_name',
          'email',
        ],
        where: "deleted_at IS NULL AND contact_type IN ('CUSTOMER', 'BOTH')",
        orderBy: 'updated_at DESC',
        limit: 80,
      );
      for (final r in cRows) {
        final cName = (r['name'] as String? ?? '').trim();
        final cBranch = (r['branch_name'] as String? ?? '').trim();
        final cTax = (r['tax_id'] as String? ?? '').trim();
        final cAddr = (r['address'] as String? ?? '').trim();
        final phone = (r['phone'] as String? ?? '').trim();
        final contactPerson = (r['contact_name'] as String? ?? '').trim();
        final email = (r['email'] as String? ?? '').trim();
        final zipMatch = RegExp(r'(\d{5})\s*$').firstMatch(cAddr);
        final cZip = zipMatch?.group(1) ?? '';
        final cStreet = zipMatch != null
            ? cAddr.substring(0, zipMatch.start).trim()
            : cAddr;
        mergeCandidate(
          SavedCustomerHistoryEntry(
            customerName: cName,
            customerEntityType: cTax.isNotEmpty ? 'CORPORATE' : '',
            customerTaxId: cTax,
            customerBranch: cBranch,
            customerAddress: cStreet,
            customerPostalCode: cZip,
            customerContactPerson:
                (contactPerson.isNotEmpty && contactPerson != cName)
                    ? contactPerson
                    : '',
            customerContact: phone,
            customerEmail: email,
            sourceLabel: 'ทะเบียนลูกค้า',
          ),
        );
      }
    } catch (_) {}

    // 4. Projects with explicit customer fields
    try {
      final pRows = await db.query(
        'projects',
        columns: ['name', 'customer_name', 'customer_phone', 'customer_address'],
        where: 'deleted_at IS NULL',
        orderBy: 'updated_at DESC',
        limit: 60,
      );
      for (final r in pRows) {
        final pTitle = (r['name'] as String? ?? '').trim();
        final cName = (r['customer_name'] as String? ?? '').trim();
        final cPhone = (r['customer_phone'] as String? ?? '').trim();
        final cAddr = (r['customer_address'] as String? ?? '').trim();
        if (cName.isEmpty) continue;
        if (cName == pTitle && cPhone.isEmpty && cAddr.isEmpty) continue;
        mergeCandidate(
          SavedCustomerHistoryEntry(
            customerName: cName,
            customerAddress: cAddr,
            customerContact: cPhone,
            sourceLabel: pTitle.isNotEmpty ? 'โปรเจกต์ $pTitle' : 'โปรเจกต์เดิม',
          ),
        );
      }
    } catch (_) {}

    return byKey.values.toList();
  }

  // =========================================================================
  // PHASE 2 (v0.2.0) — CLOUD AUTH, MULTI-DEVICE SYNC & OFFLINE-FIRST ERP CACHE
  // =========================================================================

  static final Random _idRng = Random();

  static String _generateCloudId(String prefix) {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _idRng.nextInt(1 << 20).toRadixString(36).padLeft(4, '0');
    return '${prefix}_${ts}_$rand';
  }

  String generateLocalId(String prefix) => _generateCloudId(prefix);

  Future<String?> _getFlag(String key) async {
    final db = await database;
    final rows = await db.query('app_flags', where: 'flag_key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['flag_value'] as String?;
  }

  Future<void> _setFlag(String key, String? value) async {
    final db = await database;
    if (value == null) {
      await db.delete('app_flags', where: 'flag_key = ?', whereArgs: [key]);
    } else {
      await db.insert(
        'app_flags',
        {'flag_key': key, 'flag_value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  CloudSession? _parseCloudSessionRaw(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (e) {
      throw FormatException('Corrupted cloud_session_v1 JSON: $e');
    }
    if (decoded is! Map) {
      throw const FormatException('Corrupted cloud_session_v1: expected JSON object');
    }
    final map = Map<String, dynamic>.from(decoded);
    if ((map['role'] != null && map['role'] is! String) ||
        (map['token'] != null && map['token'] is! String) ||
        (map['userId'] != null && map['userId'] is! String) ||
        (map['serverUrl'] != null && map['serverUrl'] is! String) ||
        (map['email'] != null && map['email'] is! String) ||
        (map['displayName'] != null && map['displayName'] is! String) ||
        (map['expiresAt'] != null && map['expiresAt'] is! String) ||
        (map['canViewPayroll'] != null && map['canViewPayroll'] is! bool)) {
      throw const FormatException('Corrupted cloud_session_v1: invalid field types');
    }
    final rawToken = (map['token'] as String?)?.trim() ?? '';
    if (rawToken.isEmpty) {
      throw const FormatException('Corrupted cloud_session_v1: missing or empty token');
    }
    try {
      return CloudSession.fromJson(map);
    } catch (e) {
      throw FormatException('Corrupted cloud_session_v1 payload: $e');
    }
  }

  Future<CloudSession?> getCloudSession() async {
    final raw = await _getFlag('cloud_session_v1');
    return _parseCloudSessionRaw(raw);
  }

  Future<void> saveCloudSession(CloudSession? session) async {
    await _setFlag(
      'cloud_session_v1',
      session == null ? null : jsonEncode(session.toJson()),
    );
  }

  Future<bool> isCloudSessionExpired() async {
    final raw = await _getFlag('cloud_session_expired_v1');
    return raw == '1' || raw == 'true';
  }

  Future<void> setCloudSessionExpired(bool expired) async {
    await _setFlag('cloud_session_expired_v1', expired ? '1' : null);
  }

  /// Loads current cloud session and whether a prior session was revoked/expired (HTTP 401)
  /// in a single atomic query.
  /// Throws FormatException if stored `cloud_session_v1` JSON is corrupted.
  Future<({CloudSession? session, bool expired})> getCloudAccessState() async {
    final db = await database;
    final rows = await db.query(
      'app_flags',
      where: "flag_key IN ('cloud_session_v1', 'cloud_session_expired_v1')",
    );
    String? sessionRaw;
    String? expiredRaw;
    for (final r in rows) {
      final key = r['flag_key'] as String?;
      final val = r['flag_value'] as String?;
      if (key == 'cloud_session_v1') {
        sessionRaw = val;
      } else if (key == 'cloud_session_expired_v1') {
        expiredRaw = val;
      }
    }
    final session = _parseCloudSessionRaw(sessionRaw);
    final expired =
        session == null && (expiredRaw == '1' || expiredRaw == 'true');
    return (session: session, expired: expired);
  }

  Future<String> getCloudServerUrl() async {
    final saved = await _getFlag('cloud_server_url_v1');
    if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    return 'https://akarapol-krachog-aluminum.vercel.app';
  }

  Future<void> saveCloudServerUrl(String url) async {
    final cleaned = url.trim().replaceAll(RegExp(r'/+$'), '');
    await _setFlag('cloud_server_url_v1', cleaned);
  }

  Future<String?> getLastSyncedAt() async => _getFlag('cloud_last_synced_at_v1');

  Future<void> saveLastSyncedAt(String? iso) async =>
      _setFlag('cloud_last_synced_at_v1', iso);

  static const String _rememberedCredsFlagKey = 'cloud_remembered_creds_v1';
  static const List<int> _rememberMask = <int>[
    0x5A, 0x31, 0x7E, 0x19, 0x6C, 0x42, 0x2F, 0x85,
  ];

  static String _encodeRememberedBlob(Map<String, dynamic> data) {
    final bytes = utf8.encode(jsonEncode(data));
    final masked = Uint8List(bytes.length);
    for (int i = 0; i < bytes.length; i++) {
      masked[i] = bytes[i] ^ _rememberMask[i % _rememberMask.length];
    }
    return base64Encode(masked);
  }

  static Map<String, dynamic>? _decodeRememberedBlob(String raw) {
    try {
      final masked = base64Decode(raw.trim());
      final out = Uint8List(masked.length);
      for (int i = 0; i < masked.length; i++) {
        out[i] = masked[i] ^ _rememberMask[i % _rememberMask.length];
      }
      final decoded = jsonDecode(utf8.decode(out));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRememberedCloudCredentials({
    required String serverUrl,
    required String email,
    required String password,
    String displayName = '',
    String role = '',
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || password.isEmpty) {
      await clearRememberedCloudCredentials();
      return;
    }
    final blob = _encodeRememberedBlob(<String, dynamic>{
      'serverUrl': serverUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      'email': cleanEmail,
      'password': password,
      'displayName': displayName.trim(),
      'role': role.trim(),
    });
    await _setFlag(_rememberedCredsFlagKey, blob);
  }

  Future<
      ({
        String serverUrl,
        String email,
        String password,
        String displayName,
        String role,
      })?> getRememberedCloudCredentials() async {
    final raw = await _getFlag(_rememberedCredsFlagKey);
    if (raw == null || raw.trim().isEmpty) return null;
    final map = _decodeRememberedBlob(raw);
    if (map == null) return null;
    final email = (map['email'] as String? ?? '').trim();
    final password = map['password'] as String? ?? '';
    if (email.isEmpty || password.isEmpty) return null;
    final url = (map['serverUrl'] as String? ?? '').trim();
    return (
      serverUrl:
          url.isNotEmpty ? url : 'https://akarapol-krachog-aluminum.vercel.app',
      email: email,
      password: password,
      displayName: (map['displayName'] as String? ?? '').trim(),
      role: (map['role'] as String? ?? '').trim(),
    );
  }

  Future<void> clearRememberedCloudCredentials() async {
    await _setFlag(_rememberedCredsFlagKey, null);
  }

  static bool shouldPreserveLocalPendingRow({
    required String? localSyncStatus,
    required String? localUpdatedAt,
    required String? incomingUpdatedAt,
    DateTime? syncStartedAt,
  }) {
    if (localSyncStatus == null || localSyncStatus == 'synced') {
      return false;
    }
    final localDt = DateTime.tryParse(localUpdatedAt ?? '')?.toUtc();
    if (localDt == null) return false;
    if (syncStartedAt != null && !localDt.isBefore(syncStartedAt.toUtc())) {
      return true;
    }
    final inDt = DateTime.tryParse(incomingUpdatedAt ?? '')?.toUtc();
    if (inDt != null && localDt.isAfter(inDt)) {
      return true;
    }
    return false;
  }

  Future<bool> markErpRowSyncedIfUnchanged(
    String table,
    String id,
    String expectedUpdatedAt,
  ) async {
    final db = await database;
    final updated = await db.update(
      table,
      {'sync_status': 'synced'},
      where: 'id = ? AND updated_at = ?',
      whereArgs: [id, expectedUpdatedAt],
    );
    return updated > 0;
  }

  Future<void> markStockTransactionSynced(String id) async {
    final db = await database;
    await db.update(
      'erp_stock_transactions',
      {'sync_status': 'synced'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<ErpToolCheckoutModel>> listPendingToolCheckouts() async {
    final db = await database;
    final rows = await db.query(
      'erp_tool_checkouts',
      where: "sync_status != 'synced'",
      orderBy: 'updated_at ASC',
    );
    return rows.map(ErpToolCheckoutModel.fromDbMap).toList();
  }

  Future<void> rollbackRejectedToolCheckout(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'erp_tool_checkouts',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final chk = ErpToolCheckoutModel.fromDbMap(rows.first);
      await txn.delete(
        'erp_tool_checkouts',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (chk.toolId.isNotEmpty) {
        final tRows = await txn.query(
          'erp_tool_items',
          where: 'id = ?',
          whereArgs: [chk.toolId],
          limit: 1,
        );
        if (tRows.isNotEmpty) {
          await _recomputeToolCheckedOutInExec(txn, chk.toolId);
        }
      }
    });
  }

  Future<void> deleteStockTransaction(String id) async {
    final db = await database;
    await db.delete(
      'erp_stock_transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Atomically deletes a rejected local pending stock transaction and reverses
  /// its eager `qty_on_hand` mutation on `erp_inventory_items` so stock balances
  /// never drift when a server rejects an offline stock movement.
  Future<void> rollbackRejectedStockTransaction(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'erp_stock_transactions',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final stockTxn = ErpStockTxnModel.fromDbMap(rows.first);
      await txn.delete(
        'erp_stock_transactions',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (stockTxn.syncStatus != 'synced' &&
          stockTxn.itemId.isNotEmpty &&
          stockTxn.qtyDelta.isFinite &&
          stockTxn.qtyDelta != 0.0) {
        final itemRows = await txn.query(
          'erp_inventory_items',
          where: 'id = ?',
          whereArgs: [stockTxn.itemId],
          limit: 1,
        );
        if (itemRows.isNotEmpty) {
          final existing = ErpInventoryItemModel.fromDbMap(itemRows.first);
          final rawNext = existing.qtyOnHand - stockTxn.qtyDelta;
          final revertedQty = rawNext.isFinite
              ? _roundStock2(rawNext)
              : existing.qtyOnHand;
          final reverted = existing.copyWith(
            qtyOnHand: revertedQty == 0.0 ? 0.0 : revertedQty,
          );
          await txn.insert(
            'erp_inventory_items',
            reverted.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }

  static bool isSameUtcTimestamp(String? a, String? b) {
    if (a == null || b == null) return a == b;
    final ta = a.trim();
    final tb = b.trim();
    if (ta == tb) return true;
    final da = DateTime.tryParse(ta)?.toUtc();
    final db = DateTime.tryParse(tb)?.toUtc();
    if (da != null && db != null) {
      return da.isAtSameMomentAs(db);
    }
    return false;
  }

  Future<bool> applyCloudErpRowIfNotNewerPending({
    required String table,
    required String id,
    required String incomingUpdatedAt,
    required Map<String, dynamic> dbMap,
    DateTime? syncStartedAt,
    bool forceOverwrite = false,
    String? pushedUpdatedAt,
  }) async {
    final db = await database;
    final existing = await db.query(
      table,
      columns: ['sync_status', 'updated_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      if (forceOverwrite) {
        final localSyncStatus = existing.first['sync_status'] as String?;
        final localUpdStr = existing.first['updated_at'] as String?;
        if (localSyncStatus != null && localSyncStatus != 'synced') {
          if (pushedUpdatedAt != null && pushedUpdatedAt.isNotEmpty) {
            if (!isSameUtcTimestamp(localUpdStr, pushedUpdatedAt)) {
              return false;
            }
          } else if (syncStartedAt != null) {
            final localDt = DateTime.tryParse(localUpdStr ?? '')?.toUtc();
            if (localDt != null && !localDt.isBefore(syncStartedAt.toUtc())) {
              return false;
            }
          }
        }
      } else if (shouldPreserveLocalPendingRow(
        localSyncStatus: existing.first['sync_status'] as String?,
        localUpdatedAt: existing.first['updated_at'] as String?,
        incomingUpdatedAt: incomingUpdatedAt,
        syncStartedAt: syncStartedAt,
      )) {
        return false;
      }
    }
    await db.insert(table, dbMap, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  }

  Future<List<Map<String, dynamic>>> listPendingProjectRawRows() async {
    final db = await database;
    final rows = await db.query(
      'projects',
      where: "sync_status != 'synced' OR cloud_id IS NULL",
    );
    final result = <Map<String, dynamic>>[];
    for (final r in rows) {
      final localId = r['id'] as int;
      String cloudId = (r['cloud_id'] as String?) ?? '';
      if (cloudId.isEmpty) {
        cloudId = _generateCloudId('prj');
        await db.update('projects', {'cloud_id': cloudId}, where: 'id = ?', whereArgs: [localId]);
      }
      final items = await db.query(
        'project_items',
        where: 'project_id = ?',
        whereArgs: [localId],
        orderBy: 'sort_index ASC, id ASC',
      );
      result.add({
        'localId': localId,
        'cloudId': cloudId,
        'name': r['name'] as String,
        'note': r['note'] as String? ?? '',
        'customerName': r['customer_name'] as String? ?? '',
        'customerPhone': r['customer_phone'] as String? ?? '',
        'customerAddress': r['customer_address'] as String? ?? '',
        'customerContactId': r['customer_contact_id'] as String?,
        'status': (r['status'] as String?)?.isNotEmpty == true
            ? r['status'] as String
            : 'DRAFT',
        'vatEnabled': (r['vat_enabled'] as int? ?? 1) != 0,
        'costSummaryJson': (r['cost_summary_json'] as String?)?.isNotEmpty == true
            ? r['cost_summary_json'] as String
            : '{}',
        'updatedAt': r['updated_at'] as String,
        'deletedAt': r['deleted_at'] as String?,
        'items': items.map(SavedProjectItem.fromMap).toList(),
      });
    }
    return result;
  }

  Future<void> markProjectSynced(
    int localId,
    String cloudId, {
    String? expectedUpdatedAt,
  }) async {
    final db = await database;
    if (expectedUpdatedAt != null && expectedUpdatedAt.isNotEmpty) {
      await db.update(
        'projects',
        {'cloud_id': cloudId, 'sync_status': 'synced'},
        where: 'id = ? AND updated_at = ?',
        whereArgs: [localId, expectedUpdatedAt],
      );
    } else {
      await db.update(
        'projects',
        {'cloud_id': cloudId, 'sync_status': 'synced'},
        where: 'id = ?',
        whereArgs: [localId],
      );
    }
  }

  Future<void> purgeSyncedDeletedProjects() async {
    final db = await database;
    await db.delete(
      'projects',
      where: "deleted_at IS NOT NULL AND sync_status = 'synced'",
    );
  }

  Future<void> applyCloudProjectDelta(
    Map<String, dynamic> proj, {
    bool canAccessOffice = true,
    DateTime? syncStartedAt,
    bool forceOverwrite = false,
    String? pushedUpdatedAt,
  }) async {
    final db = await database;
    final cloudId = proj['id'] as String? ?? '';
    if (cloudId.isEmpty) return;
    final existing = await db.query('projects', where: 'cloud_id = ?', whereArgs: [cloudId]);
    final updatedAt = proj['updatedAt'] as String? ?? DateTime.now().toUtc().toIso8601String();
    final deletedAt = proj['deletedAt'] as String?;

    if (existing.isNotEmpty) {
      if (forceOverwrite) {
        // Authoritative server rollback (e.g. rejected STAFF edit/delete or LWW-stale):
        // compare against exact pushedUpdatedAt when known so device clock skew or
        // monotonic timestamps never falsely abort rollback; preserve only real edits
        // made AFTER the pushed snapshot.
        final localSyncStatus = existing.first['sync_status'] as String?;
        final localUpdStr = existing.first['updated_at'] as String?;
        if (localSyncStatus != null && localSyncStatus != 'synced') {
          if (pushedUpdatedAt != null && pushedUpdatedAt.isNotEmpty) {
            if (!isSameUtcTimestamp(localUpdStr, pushedUpdatedAt)) {
              return;
            }
          } else if (syncStartedAt != null) {
            final localDt = DateTime.tryParse(localUpdStr ?? '')?.toUtc();
            if (localDt != null && !localDt.isBefore(syncStartedAt.toUtc())) {
              return;
            }
          }
        }
      } else if (shouldPreserveLocalPendingRow(
        localSyncStatus: existing.first['sync_status'] as String?,
        localUpdatedAt: existing.first['updated_at'] as String?,
        incomingUpdatedAt: deletedAt ?? updatedAt,
        syncStartedAt: syncStartedAt,
      )) {
        return;
      }
    }

    if (deletedAt != null && deletedAt.isNotEmpty) {
      if (existing.isNotEmpty) {
        await db.delete('projects', where: 'cloud_id = ?', whereArgs: [cloudId]);
      }
      return;
    }

    final exRow = existing.isNotEmpty ? existing.first : null;
    final name = proj['name'] as String? ?? 'โปรเจกต์';
    final note = proj['note'] as String? ?? '';
    final customerName = proj.containsKey('customerName')
        ? (proj['customerName'] as String? ?? '')
        : (exRow?['customer_name'] as String? ?? '');
    final customerPhone = proj.containsKey('customerPhone')
        ? (proj['customerPhone'] as String? ?? '')
        : (exRow?['customer_phone'] as String? ?? '');
    final customerAddress = proj.containsKey('customerAddress')
        ? (proj['customerAddress'] as String? ?? '')
        : (exRow?['customer_address'] as String? ?? '');
    final String? customerContactId;
    if (proj.containsKey('customerContactId')) {
      final rawCid = (proj['customerContactId'] as String?)?.trim();
      customerContactId = (rawCid != null && rawCid.isNotEmpty) ? rawCid : null;
    } else {
      customerContactId = exRow?['customer_contact_id'] as String?;
    }
    final status = proj.containsKey('status')
        ? ((proj['status'] as String?)?.trim().isNotEmpty == true
            ? (proj['status'] as String).trim()
            : 'DRAFT')
        : (exRow?['status'] as String? ?? 'DRAFT');
    final int vatEnabledInt = proj.containsKey('vatEnabled')
        ? (proj['vatEnabled'] != false ? 1 : 0)
        : (exRow?['vat_enabled'] as int? ?? 1);
    final String costSummaryJson;
    if (proj.containsKey('costSummaryJson')) {
      final rawSummary = proj['costSummaryJson'];
      if (rawSummary is String && rawSummary.trim().isNotEmpty) {
        costSummaryJson = rawSummary;
      } else if (rawSummary is Map) {
        costSummaryJson = jsonEncode(rawSummary);
      } else {
        costSummaryJson = '{}';
      }
    } else {
      costSummaryJson = exRow?['cost_summary_json'] as String? ?? '{}';
    }

    int localProjectId;
    if (existing.isEmpty) {
      localProjectId = await db.insert('projects', {
        'name': name,
        'note': note,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'customer_address': customerAddress,
        'customer_contact_id': customerContactId,
        'status': status,
        'vat_enabled': vatEnabledInt,
        'cost_summary_json': costSummaryJson,
        'cloud_id': cloudId,
        'sync_status': 'synced',
        'created_at': proj['createdAt'] as String? ?? updatedAt,
        'updated_at': updatedAt,
      });
    } else {
      localProjectId = existing.first['id'] as int;
      await db.update(
        'projects',
        {
          'name': name,
          'note': note,
          'customer_name': customerName,
          'customer_phone': customerPhone,
          'customer_address': customerAddress,
          'customer_contact_id': customerContactId,
          'status': status,
          'vat_enabled': vatEnabledInt,
          'cost_summary_json': costSummaryJson,
          'deleted_at': null,
          'sync_status': 'synced',
          'updated_at': updatedAt,
        },
        where: 'id = ?',
        whereArgs: [localProjectId],
      );
    }

    // P0-3: Restore full project_items onto other synced APK devices when fullItem snapshot is present
    final rawItems = proj['itemsJson'];
    List<dynamic>? decodedList;
    if (rawItems is List<dynamic>) {
      decodedList = rawItems;
    } else if (rawItems is String && rawItems.trim().startsWith('[')) {
      try {
        decodedList = jsonDecode(rawItems) as List<dynamic>;
      } catch (_) {}
    }
    if (decodedList != null) {
      try {
        final fullItems = <Map<String, dynamic>>[];
        for (int i = 0; i < decodedList.length; i++) {
          final entry = decodedList[i];
          if (entry is Map && entry['fullItem'] is Map) {
            fullItems.add(Map<String, dynamic>.from(entry['fullItem'] as Map));
          }
        }
        if (decodedList.isEmpty || fullItems.isNotEmpty) {
          await db.transaction((txn) async {
            await txn.delete('project_items', where: 'project_id = ?', whereArgs: [localProjectId]);
            for (int i = 0; i < fullItems.length; i++) {
              final m = fullItems[i];
              m.remove('id');
              m['project_id'] = localProjectId;
              m['sort_index'] = i;
              await txn.insert('project_items', m);
            }
          });
        }
      } catch (_) {}
    }

    // P0-3 + #1: Restore pricingConfig and merge top-level profitPercent / laborCost edited on PC Web
    if (canAccessOffice) {
      final rawPricing = proj['pricingConfigJson'];
      Map<String, dynamic>? cfgMap;
      if (rawPricing is Map) {
        cfgMap = Map<String, dynamic>.from(rawPricing);
      } else if (rawPricing is String && rawPricing.trim().startsWith('{')) {
        try {
          cfgMap = jsonDecode(rawPricing) as Map<String, dynamic>;
        } catch (_) {}
      }
      final hasCfgMap = cfgMap != null && cfgMap.isNotEmpty;
      final rawTopProfit = proj['profitPercent'];
      final double? topProfit = (rawTopProfit is num && rawTopProfit.toDouble().isFinite)
          ? rawTopProfit.toDouble().clamp(0.0, 200.0)
          : null;
      final rawTopLabor = proj['laborCost'];
      final double? topLabor = (rawTopLabor is num && rawTopLabor.toDouble().isFinite)
          ? rawTopLabor.toDouble().clamp(0.0, 10000000.0)
          : null;

      if (hasCfgMap || topProfit != null || topLabor != null) {
        try {
          var mergedCfg = hasCfgMap
              ? ProjectPricingConfig.fromJson(cfgMap)
              : ((await getProjectPricingConfig(localProjectId)) ??
                  const ProjectPricingConfig());

          if (topProfit != null) {
            mergedCfg = mergedCfg.copyWith(profitPercent: topProfit);
          }

          if (topLabor != null) {
            final hasExplicitLaborMode = hasCfgMap && cfgMap.containsKey('laborMode');
            final prevComputed = (cfgMap?['computedLaborCost'] as num?)?.toDouble();
            if (mergedCfg.laborMode == LaborCostMode.flatBaht) {
              mergedCfg = mergedCfg.copyWith(laborRate: topLabor);
            } else if (!hasExplicitLaborMode) {
              if (topLabor > 0) {
                mergedCfg = mergedCfg.copyWith(
                  laborMode: LaborCostMode.flatBaht,
                  laborRate: topLabor,
                );
              }
            } else if ((prevComputed != null && (topLabor - prevComputed).abs() > 0.01) ||
                (mergedCfg.laborRate == 0.0 && topLabor > 0)) {
              mergedCfg = mergedCfg.copyWith(
                laborMode: LaborCostMode.flatBaht,
                laborRate: topLabor,
              );
            }
          }

          await saveProjectPricingConfig(
            localProjectId,
            mergedCfg,
            markProjectPending: false,
          );
        } catch (_) {}
      }
    }
  }

  // --- ERP Contacts ---
  Future<List<ErpContactModel>> listErpContacts({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'erp_contacts',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'updated_at DESC',
    );
    return rows.map(ErpContactModel.fromMap).toList();
  }

  Future<void> upsertErpContact(ErpContactModel c) async {
    final db = await database;
    await db.insert('erp_contacts', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // --- ERP Documents (Sales & PO) ---
  Future<List<ErpDocumentModel>> listErpDocuments({
    String? docType,
    bool poOnly = false,
    bool salesOnly = false,
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (!includeDeleted) whereParts.add('deleted_at IS NULL');
    if (docType != null && docType != 'ALL') {
      whereParts.add('doc_type = ?');
      args.add(docType);
    } else if (poOnly) {
      whereParts.add("doc_type = 'PO'");
    } else if (salesOnly) {
      whereParts.add("doc_type != 'PO'");
    }
    final rows = await db.query(
      'erp_documents',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'issue_date DESC, updated_at DESC',
    );
    return rows.map(ErpDocumentModel.fromDbMap).toList();
  }

  Future<ErpDocumentModel?> getErpDocument(
    String id, {
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'erp_documents',
      where: includeDeleted ? 'id = ?' : 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpDocumentModel.fromDbMap(rows.first);
  }

  Future<void> upsertErpDocument(ErpDocumentModel doc) async {
    final db = await database;
    await db.insert('erp_documents', doc.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Soft-deletes a local ERP document (`QT`, `BL`, `TIV`, `RC`, `HO`, `WR`,
  /// `CN`, `DN`, `PO`) by writing a tombstone (`deleted_at != null`,
  /// `status = 'CANCELLED'`, `sync_status = 'pending'`) so the deletion hides
  /// immediately on this device AND propagates to Cloud/Web ERP on next sync.
  Future<bool> deleteLocalErpDocument(String docId) async {
    final existing = await getErpDocument(docId);
    if (existing == null) return false;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final jsonMap = existing.toCloudJson();
    jsonMap['status'] = 'CANCELLED';
    jsonMap['deletedAt'] = nowIso;
    jsonMap['updatedAt'] = nowIso;
    final deletedDoc = ErpDocumentModel.fromCloudJson(
      jsonMap,
      syncStatus: 'pending',
    );
    await upsertErpDocument(deletedDoc);
    return true;
  }

  Future<void> upsertErpDocumentWithOptionalContact(
    ErpDocumentModel doc,
    ErpContactModel? newContact,
  ) async {
    final db = await database;
    if (newContact == null) {
      await db.insert('erp_documents', doc.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    await db.transaction((txn) async {
      await txn.insert('erp_documents', doc.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert('erp_contacts', newContact.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  /// Lists active Work Handover (`HO`) documents cached locally.
  Future<List<ErpDocumentModel>> listHandoverDocuments({
    bool includeCancelled = false,
  }) async {
    final db = await database;
    final where = includeCancelled
        ? "doc_type = 'HO' AND deleted_at IS NULL"
        : "doc_type = 'HO' AND deleted_at IS NULL AND status != 'CANCELLED'";
    final rows = await db.query(
      'erp_documents',
      where: where,
      orderBy: 'issue_date DESC, updated_at DESC',
    );
    return rows.map(ErpDocumentModel.fromDbMap).toList();
  }

  /// Lists unsynced (`sync_status != 'synced'`) local Work Handover (`HO`) documents
  /// waiting to push digital signatures up to the cloud.
  Future<List<ErpDocumentModel>> listPendingHandoverDocuments() async {
    final db = await database;
    final rows = await db.query(
      'erp_documents',
      where: "doc_type = 'HO' AND deleted_at IS NULL AND sync_status != 'synced'",
      orderBy: 'updated_at ASC',
    );
    return rows.map(ErpDocumentModel.fromDbMap).toList();
  }

  /// Saves digital handover signatures (`customerSignature` and/or `delivererSignature`)
  /// onto a local `HO` document, marks it `'pending'` for cloud sync, and promotes
  /// `PENDING`/`DRAFT` status to `COMPLETED` once the customer signs.
  Future<ErpDocumentModel> updateLocalHandoverSignatures({
    required String docId,
    String? customerSignature,
    String? customerSignedName,
    String? customerSignedAt,
    String? delivererSignature,
    String? delivererSignedName,
    String? delivererSignedAt,
    bool markPending = true,
  }) async {
    final existing = await getErpDocument(docId);
    if (existing == null || existing.docType != 'HO') {
      throw StateError('ไม่พบใบส่งมอบงานในเครื่อง');
    }
    if (existing.status == 'CANCELLED') {
      throw StateError('ไม่สามารถเซ็นใบส่งมอบงานที่ถูกยกเลิกแล้วได้');
    }

    final now = DateTime.now();
    final todayIso =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final nextCustomerSig = (customerSignature ?? existing.customerSignature).trim();
    final nextCustomerName = nextCustomerSig.isNotEmpty
        ? ((customerSignedName ?? existing.customerSignedName).trim().isNotEmpty
            ? (customerSignedName ?? existing.customerSignedName).trim()
            : existing.customerName)
        : (customerSignature != null ? '' : existing.customerSignedName);
    final nextCustomerAt = nextCustomerSig.isNotEmpty
        ? ((customerSignedAt ?? existing.customerSignedAt).trim().isNotEmpty
            ? (customerSignedAt ?? existing.customerSignedAt).trim()
            : todayIso)
        : (customerSignature != null ? '' : existing.customerSignedAt);

    final nextDelivererSig =
        (delivererSignature ?? existing.delivererSignature).trim();
    final nextDelivererName = nextDelivererSig.isNotEmpty
        ? (delivererSignedName ?? existing.delivererSignedName).trim()
        : (delivererSignature != null ? '' : existing.delivererSignedName);
    final nextDelivererAt = nextDelivererSig.isNotEmpty
        ? ((delivererSignedAt ?? existing.delivererSignedAt).trim().isNotEmpty
            ? (delivererSignedAt ?? existing.delivererSignedAt).trim()
            : todayIso)
        : (delivererSignature != null ? '' : existing.delivererSignedAt);

    final nextStatus = (nextCustomerSig.isNotEmpty &&
            (existing.status == 'PENDING' || existing.status == 'DRAFT'))
        ? 'COMPLETED'
        : existing.status;
    final nextDueDate =
        (nextCustomerSig.isNotEmpty && existing.dueDate.trim().isEmpty)
            ? nextCustomerAt
            : existing.dueDate;

    final updated = existing.copyWithHandoverSignatures(
      customerSignature: nextCustomerSig,
      customerSignedName: nextCustomerName,
      customerSignedAt: nextCustomerAt,
      delivererSignature: nextDelivererSig,
      delivererSignedName: nextDelivererName,
      delivererSignedAt: nextDelivererAt,
      status: nextStatus,
      dueDate: nextDueDate,
      updatedAt: now.toUtc().toIso8601String(),
      syncStatus: markPending ? 'pending' : 'synced',
    );
    await upsertErpDocument(updated);
    return updated;
  }

  Future<String> getLastHandoverTechnicianName() async {
    return (await _getFlag('last_handover_tech_name_v1'))?.trim() ?? '';
  }

  Future<void> saveLastHandoverTechnicianName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _setFlag('last_handover_tech_name_v1', trimmed);
  }

  // --- ERP Employees ---
  Future<List<ErpEmployeeModel>> listErpEmployees({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'erp_employees',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'emp_code ASC',
    );
    return rows.map(ErpEmployeeModel.fromDbMap).toList();
  }

  Future<void> upsertErpEmployee(ErpEmployeeModel emp) async {
    final db = await database;
    await db.insert('erp_employees', emp.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // --- ERP Payroll Runs ---
  Future<List<ErpPayrollRunModel>> listErpPayrollRuns({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'erp_payroll_runs',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'period_start DESC',
    );
    return rows.map(ErpPayrollRunModel.fromDbMap).toList();
  }

  Future<void> upsertErpPayrollRun(ErpPayrollRunModel run) async {
    final db = await database;
    await db.insert('erp_payroll_runs', run.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // --- ERP Expenses ---
  Future<List<ErpExpenseModel>> listErpExpenses({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'erp_expenses',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'expense_date DESC, updated_at DESC',
    );
    return rows.map(ErpExpenseModel.fromDbMap).toList();
  }

  Future<void> upsertErpExpense(ErpExpenseModel exp) async {
    final db = await database;
    await db.insert('erp_expenses', exp.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // --- ERP WHT 50 Tawi ---
  Future<List<ErpWhtCertModel>> listErpWhtCerts({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'erp_wht_certs',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'payment_date DESC, updated_at DESC',
    );
    return rows.map(ErpWhtCertModel.fromDbMap).toList();
  }

  Future<void> upsertErpWhtCert(ErpWhtCertModel cert) async {
    final db = await database;
    await db.insert('erp_wht_certs', cert.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Resolves (or lazily generates & persists) the cross-device `cloud_id`
  /// for a local project so stock issue transactions link cleanly across APK & Web.
  Future<String?> getProjectCloudId(int localProjectId) async {
    final db = await database;
    final rows = await db.query(
      'projects',
      columns: ['cloud_id'],
      where: 'id = ?',
      whereArgs: [localProjectId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final existing = (rows.first['cloud_id'] as String?)?.trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final generated = _generateCloudId('prj');
    await db.update(
      'projects',
      {'cloud_id': generated},
      where: 'id = ?',
      whereArgs: [localProjectId],
    );
    return generated;
  }

  /// Resolves (or lazily generates & persists) a collision-free cloud document ID (`qts_...`)
  /// for a local `SavedQuotation` so re-sharing or updating the same quotation always updates
  /// the exact same public A4 share URL (`/share/doc/[id]?t=...`).
  Future<String> getOrCreateQuotationCloudShareId(int quotationId) async {
    final key = 'qt_share_doc_id_$quotationId';
    final existing = (await _getFlag(key))?.trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final generated = _generateCloudId('qts');
    await _setFlag(key, generated);
    return generated;
  }

  // =========================================================================
  // PHASE 3 (v0.3.0) — HARDWARE INVENTORY & STOCK CONTROL
  // =========================================================================

  static double _roundStock2(double v) {
    if (!v.isFinite || v.abs() > 9e13) return 0.0;
    final scaled = v * 100.0;
    if (!scaled.isFinite) return 0.0;
    final res = scaled.round() / 100.0;
    return res == 0.0 ? 0.0 : res;
  }

  static String _todayLocalIsoDate() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Idempotently seeds all official hardware catalog items (`visibleHardwareRates`)
  /// split into distinct per-color stock SKUs (`434` total across `284` base items),
  /// matching Web `EXPANDED_HARDWARE_INVENTORY_SEED` 1:1.
  /// Also non-destructively migrates any existing primary catalog row that still holds
  /// a legacy combined multi-color string (e.g. `'ขาว, ดำ'` -> `'ขาว'`) without
  /// modifying `qtyOnHand`, `minStock`, `location`, `unitCost`, or `sync_status`.
  Future<int> ensureHardwareInventorySeeded(
    List<MaterialRateItem> visibleHardwareRates,
  ) async {
    if (visibleHardwareRates.isEmpty) return 0;
    final db = await database;
    final existingRows = await db.query(
      'erp_inventory_items',
      columns: ['id', 'payload_json', 'qty_on_hand', 'min_stock', 'deleted_at', 'sync_status'],
    );
    final existingById = <String, Map<String, Object?>>{};
    for (final r in existingRows) {
      final id = (r['id'] as String?) ?? '';
      if (id.isNotEmpty) existingById[id] = r;
    }

    final seenInBatch = <String>{};
    final toInsert = <ErpInventoryItemModel>[];
    final toUpgradeColor = <ErpInventoryItemModel>[];
    final nowIso = DateTime.now().toUtc().toIso8601String();

    for (final r in visibleHardwareRates) {
      final rawCode = r.code.trim().isNotEmpty ? r.code.trim() : r.name.trim();
      final baseId = buildHardwareCatalogItemId(rawCode);
      final rawColorNote = (r.colorNote ?? '').trim();
      final colors = splitHardwareCatalogColors(rawColorNote);
      final rawImg = (r.imageAssetPath ?? '').trim();
      final normalizedImg = rawImg.startsWith('assets/') ? '/$rawImg' : rawImg;

      for (int i = 0; i < colors.length; i++) {
        final col = colors[i];
        final suf = hardwareColorVariantSuffix(col);
        final itemId = i == 0 ? baseId : '${baseId}__${suf.toLowerCase()}';
        final skuCode = i == 0 ? rawCode : '$rawCode-$suf';

        if (!seenInBatch.add(itemId)) continue;

        final existingMap = existingById[itemId];
        if (existingMap != null) {
          if (i == 0 && colors.length > 1) {
            try {
              final cur = ErpInventoryItemModel.fromDbMap(existingMap);
              if (!cur.isCustom &&
                  cur.colorNote.trim() == rawColorNote &&
                  cur.colorNote.trim() != col) {
                toUpgradeColor.add(cur.copyWith(colorNote: col));
              }
            } catch (_) {}
          }
          continue;
        }

        toInsert.add(
          ErpInventoryItemModel(
            id: itemId,
            skuCode: skuCode,
            rateKey: r.rateKey,
            name: r.name,
            brand: r.brand.trim().isNotEmpty ? r.brand.trim() : 'OTHER',
            subCategory:
                r.subCategory.trim().isNotEmpty ? r.subCategory.trim() : 'ทั่วไป',
            colorNote: col,
            unit: r.unit.trim().isNotEmpty ? r.unit.trim() : 'ชิ้น',
            unitCost: _roundStock2(r.effectivePrice),
            qtyOnHand: 0.0,
            minStock: 0.0,
            location: '',
            imageUrl: normalizedImg,
            isCustom: false,
            isActive: true,
            note: '',
            updatedAt: nowIso,
            syncStatus: 'synced',
          ),
        );
      }
    }

    if (toInsert.isEmpty && toUpgradeColor.isEmpty) return 0;

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final item in toInsert) {
        batch.insert(
          'erp_inventory_items',
          item.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final upgraded in toUpgradeColor) {
        batch.update(
          'erp_inventory_items',
          {'payload_json': jsonEncode(upgraded.toCloudJson())},
          where: 'id = ?',
          whereArgs: [upgraded.id],
        );
      }
      await batch.commit(noResult: true);
    });
    return toInsert.length;
  }

  Future<List<ErpInventoryItemModel>> listErpInventoryItems({
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'erp_inventory_items',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'brand ASC, sku_code ASC',
    );
    return rows.map(ErpInventoryItemModel.fromDbMap).toList();
  }

  Future<ErpInventoryItemModel?> getErpInventoryItem(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_inventory_items',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpInventoryItemModel.fromDbMap(rows.first);
  }

  Future<ErpEmployeeModel?> getErpEmployee(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_employees',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpEmployeeModel.fromDbMap(rows.first);
  }

  Future<ErpPayrollRunModel?> getErpPayrollRun(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_payroll_runs',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpPayrollRunModel.fromDbMap(rows.first);
  }

  Future<ErpExpenseModel?> getErpExpense(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_expenses',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpExpenseModel.fromDbMap(rows.first);
  }

  Future<ErpWhtCertModel?> getErpWhtCert(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_wht_certs',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpWhtCertModel.fromDbMap(rows.first);
  }

  Future<void> upsertErpInventoryItem(ErpInventoryItemModel item) async {
    final db = await database;
    await db.insert(
      'erp_inventory_items',
      item.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ErpStockTxnModel>> listErpStockTransactions({
    String? itemId,
    String? refType,
    String? refId,
    int limit = 300,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (itemId != null && itemId.trim().isNotEmpty) {
      whereParts.add('item_id = ?');
      args.add(itemId.trim());
    }
    if (refType != null && refType.trim().isNotEmpty) {
      whereParts.add('ref_type = ?');
      args.add(refType.trim().toUpperCase());
    }
    if (refId != null && refId.trim().isNotEmpty) {
      whereParts.add('ref_id = ?');
      args.add(refId.trim());
    }
    final rows = await db.query(
      'erp_stock_transactions',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'transacted_at DESC, created_at DESC',
      limit: limit > 0 ? limit : 300,
    );
    return rows.map(ErpStockTxnModel.fromDbMap).toList();
  }

  Future<List<ErpStockTxnModel>> listPendingStockTransactions() async {
    final db = await database;
    final rows = await db.query(
      'erp_stock_transactions',
      where: "sync_status != 'synced'",
      orderBy: 'created_at ASC',
    );
    return rows.map(ErpStockTxnModel.fromDbMap).toList();
  }

  Future<void> upsertErpStockTransaction(ErpStockTxnModel txn) async {
    final db = await database;
    await db.insert(
      'erp_stock_transactions',
      txn.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String> _nextLocalStockTxnNumberInExec(
    DatabaseExecutor exec,
    String isoDate,
  ) async {
    final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(isoDate.trim());
    final ym = m != null
        ? '${m.group(1)}${m.group(2)}'
        : _todayLocalIsoDate().replaceAll('-', '').substring(0, 6);
    final prefix = 'STK$ym';
    final rows = await exec.query(
      'erp_stock_transactions',
      columns: ['txn_number'],
      where: 'txn_number LIKE ?',
      whereArgs: ['$prefix%'],
    );
    int maxSeq = 0;
    final tailDigits = RegExp(r'(\d+)$');
    for (final r in rows) {
      final numStr = (r['txn_number'] as String?) ?? '';
      if (!numStr.startsWith(prefix)) continue;
      final tail = numStr.substring(prefix.length);
      final dm = tailDigits.firstMatch(tail);
      if (dm != null) {
        final parsed = int.tryParse(dm.group(1)!) ?? 0;
        if (parsed > maxSeq) maxSeq = parsed;
      }
    }
    return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
  }

  Future<String> nextLocalStockTxnNumber(String isoDate) async {
    final db = await database;
    return _nextLocalStockTxnNumberInExec(db, isoDate);
  }

  /// Atomically updates `erp_inventory_items.qty_on_hand` locally and records an
  /// immutable `erp_stock_transactions` row with `sync_status = 'pending'`.
  /// Keeps the inventory item's `sync_status` unchanged unless `updateUnitCost`
  /// modifies metadata, so the server applies the transaction delta idempotently.
  Future<({ErpInventoryItemModel item, ErpStockTxnModel transaction})>
      recordLocalStockMovement({
    required String itemId,
    required String txnType,
    required double qtyDelta,
    double? unitCost,
    bool updateUnitCost = false,
    String refType = 'MANUAL',
    String? refId,
    String refNumber = '',
    String note = '',
    String actorName = '',
    String? transactedAt,
  }) async {
    final db = await database;
    final rawType = txnType.trim().toUpperCase();
    final normType =
        (rawType == 'IN' || rawType == 'OUT' || rawType == 'ADJUST' || rawType == 'RETURN')
            ? rawType
            : 'IN';
    final rawRef = refType.trim().toUpperCase();
    final normRef =
        (rawRef == 'PO' || rawRef == 'PROJECT' || rawRef == 'COUNT')
            ? rawRef
            : 'MANUAL';

    if (!qtyDelta.isFinite) {
      throw ArgumentError('จำนวนสต็อกต้องเป็นตัวเลขที่ถูกต้อง');
    }
    if (unitCost != null && (!unitCost.isFinite || unitCost < 0)) {
      throw ArgumentError('ต้นทุนต่อหน่วยต้องเป็นตัวเลขที่ไม่ติดลบ');
    }

    final double signedDelta;
    if (normType == 'IN' || normType == 'RETURN') {
      signedDelta = _roundStock2(qtyDelta.abs());
    } else if (normType == 'OUT') {
      signedDelta = _roundStock2(-qtyDelta.abs());
    } else {
      signedDelta = _roundStock2(qtyDelta);
    }
    if (signedDelta == 0 && normType != 'ADJUST') {
      throw ArgumentError('จำนวนเคลื่อนไหวสต็อกต้องมากกว่า 0');
    }

    final dateStr = (transactedAt != null &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(transactedAt.trim()))
        ? transactedAt.trim()
        : _todayLocalIsoDate();

    return db.transaction((sqlTxn) async {
      final rows = await sqlTxn.query(
        'erp_inventory_items',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('ไม่พบรายการอุปกรณ์ในคลัง ($itemId)');
      }

      final existing = ErpInventoryItemModel.fromDbMap(rows.first);
      final qtyBefore = _roundStock2(existing.qtyOnHand);
      final qtyAfter = _roundStock2(qtyBefore + signedDelta);
      final effectiveUnitCost =
          (unitCost != null && unitCost.isFinite && unitCost >= 0)
              ? _roundStock2(unitCost)
              : existing.unitCost;
      final shouldUpdateCost =
          updateUnitCost && unitCost != null && unitCost.isFinite && unitCost > 0;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final txnNumber = await _nextLocalStockTxnNumberInExec(sqlTxn, dateStr);
      final txnId = _generateCloudId('stk');

      final stockTxn = ErpStockTxnModel(
        id: txnId,
        txnNumber: txnNumber,
        itemId: existing.id,
        txnType: normType,
        qtyDelta: signedDelta,
        qtyBefore: qtyBefore,
        qtyAfter: qtyAfter,
        unitCost: effectiveUnitCost,
        refType: normRef,
        refId: (refId != null && refId.trim().isNotEmpty) ? refId.trim() : null,
        refNumber: refNumber.trim(),
        note: note.trim(),
        actorName: actorName.trim(),
        transactedAt: dateStr,
        createdAt: nowIso,
        syncStatus: 'pending',
      );

      final updatedItem = existing.copyWith(
        qtyOnHand: qtyAfter,
        unitCost: shouldUpdateCost ? effectiveUnitCost : existing.unitCost,
        updatedAt: shouldUpdateCost ? nowIso : existing.updatedAt,
        syncStatus: shouldUpdateCost ? 'pending' : existing.syncStatus,
      );

      await sqlTxn.insert(
        'erp_stock_transactions',
        stockTxn.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await sqlTxn.insert(
        'erp_inventory_items',
        updatedItem.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      return (item: updatedItem, transaction: stockTxn);
    });
  }

  // =========================================================================
  // PHASE 4 (v0.3.26) — SHOP TOOL STOCK & CHECKOUT / RETURN MANAGEMENT
  // =========================================================================

  Future<List<ErpToolItemModel>> listErpToolItems({
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'erp_tool_items',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'category ASC, tool_code ASC',
    );
    return rows.map(ErpToolItemModel.fromDbMap).toList();
  }

  Future<ErpToolItemModel?> getErpToolItem(String id) async {
    final db = await database;
    final rows = await db.query(
      'erp_tool_items',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ErpToolItemModel.fromDbMap(rows.first);
  }

  Future<void> upsertErpToolItem(ErpToolItemModel item) async {
    final db = await database;
    await db.insert(
      'erp_tool_items',
      item.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String> generateNextLocalToolCode([String? preferredCode]) async {
    final existing = await listErpToolItems(includeDeleted: true);
    final used = existing
        .map((e) => e.toolCode.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    final cleaned = (preferredCode ?? '')
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9\-_]'), '');
    if (cleaned.isNotEmpty && !used.contains(cleaned)) return cleaned;
    final prefix = cleaned.isNotEmpty ? '$cleaned-' : 'TOOL-';
    for (int i = 1; i <= 9999; i++) {
      final cand = '$prefix${i.toString().padLeft(3, '0')}';
      if (!used.contains(cand)) return cand;
    }
    return 'TOOL-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
  }

  Future<ErpToolItemModel> saveLocalToolItem({
    String? id,
    String? toolCode,
    required String name,
    String category = 'เครื่องมือไฟฟ้า',
    String brandModel = '',
    String unit = 'เครื่อง',
    double totalQty = 1.0,
    double? maintenanceQty,
    String location = '',
    String imageUrl = '',
    String note = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('กรุณาระบุชื่อเครื่องมือ');
    }
    final safeTotal = _roundStock2(totalQty < 0 ? 0 : totalQty);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final existing = (id != null && id.trim().isNotEmpty)
        ? await getErpToolItem(id.trim())
        : null;

    final String resolvedCode;
    if (existing != null &&
        (toolCode == null ||
            toolCode.trim().toUpperCase() == existing.toolCode.toUpperCase())) {
      resolvedCode = existing.toolCode;
    } else {
      resolvedCode = await generateNextLocalToolCode(toolCode);
    }

    final safeMaint = maintenanceQty != null
        ? _roundStock2(maintenanceQty < 0 ? 0 : maintenanceQty)
        : (existing?.maintenanceQty ?? 0.0);

    final model = ErpToolItemModel(
      id: existing?.id ?? _generateCloudId('tl'),
      toolCode: resolvedCode,
      name: cleanName,
      category: category.trim().isNotEmpty ? category.trim() : 'เครื่องมือไฟฟ้า',
      brandModel: brandModel.trim(),
      unit: unit.trim().isNotEmpty ? unit.trim() : 'เครื่อง',
      totalQty: safeTotal,
      checkedOutQty: existing?.checkedOutQty ?? 0.0,
      maintenanceQty: safeMaint,
      location: location.trim(),
      imageUrl: imageUrl.trim(),
      isActive: true,
      note: note.trim(),
      updatedAt: nowIso,
      syncStatus: 'pending',
    );
    await upsertErpToolItem(model);
    return recomputeLocalToolCheckedOutQty(model.id);
  }

  Future<void> deleteLocalToolItem(String id) async {
    final existing = await getErpToolItem(id);
    if (existing == null) return;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await upsertErpToolItem(
      existing.copyWith(
        isActive: false,
        deletedAt: nowIso,
        updatedAt: nowIso,
        syncStatus: 'pending',
      ),
    );
  }

  Future<ErpToolItemModel> markLocalToolRepaired({
    required String toolId,
    double? repairedQty,
  }) async {
    final existing = await getErpToolItem(toolId);
    if (existing == null) {
      throw StateError('ไม่พบรายการเครื่องมือ ($toolId)');
    }
    final curMaint = existing.maintenanceQty;
    final delta = (repairedQty != null && repairedQty > 0)
        ? _roundStock2(min(curMaint, repairedQty))
        : curMaint;
    final nextMaint = _roundStock2(max(0.0, curMaint - delta));
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final updated = existing.copyWith(
      maintenanceQty: nextMaint,
      updatedAt: nowIso,
      syncStatus: 'pending',
    );
    await upsertErpToolItem(updated);
    return updated;
  }

  /// Counts pending local shop tool items + tool checkouts waiting to upload.
  Future<int> countPendingToolSyncItems({bool includeMaster = true}) async {
    final db = await database;
    int total = 0;
    if (includeMaster) {
      final tRes = await db.rawQuery(
        "SELECT COUNT(*) AS c FROM erp_tool_items WHERE sync_status != 'synced'",
      );
      total += (tRes.first['c'] as int?) ?? 0;
    }
    final cRes = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM erp_tool_checkouts WHERE sync_status != 'synced'",
    );
    total += (cRes.first['c'] as int?) ?? 0;
    return total;
  }

  /// Recovery helper (v0.3.31): marks all non-deleted local tool items (and
  /// checkouts) as `'pending'` with a fresh UTC `updatedAt` so any tools that
  /// stayed local-only on a device are guaranteed to upload on the next sync.
  Future<int> markAllActiveLocalToolsPendingForReupload() async {
    final db = await database;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    int marked = 0;
    await db.transaction((txn) async {
      final toolRows = await txn.query(
        'erp_tool_items',
        where: 'deleted_at IS NULL',
      );
      for (final row in toolRows) {
        final item = ErpToolItemModel.fromDbMap(row).copyWith(
          updatedAt: nowIso,
          syncStatus: 'pending',
        );
        await txn.insert(
          'erp_tool_items',
          item.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        marked++;
      }
      final chkRows = await txn.query(
        'erp_tool_checkouts',
        where: 'deleted_at IS NULL',
      );
      for (final row in chkRows) {
        final chk = ErpToolCheckoutModel.fromDbMap(row).copyWith(
          updatedAt: nowIso,
          syncStatus: 'pending',
        );
        await txn.insert(
          'erp_tool_checkouts',
          chk.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        marked++;
      }
    });
    return marked;
  }

  Future<List<ErpToolCheckoutModel>> listErpToolCheckouts({
    String? toolId,
    String? status,
    bool includeDeleted = false,
    int limit = 400,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (!includeDeleted) {
      whereParts.add('deleted_at IS NULL');
    }
    if (toolId != null && toolId.trim().isNotEmpty) {
      whereParts.add('tool_id = ?');
      args.add(toolId.trim());
    }
    if (status != null && status.trim().isNotEmpty) {
      whereParts.add('status = ?');
      args.add(status.trim().toUpperCase());
    }
    final rows = await db.query(
      'erp_tool_checkouts',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'checkout_date DESC, updated_at DESC',
      limit: limit > 0 ? limit : 400,
    );
    return rows.map(ErpToolCheckoutModel.fromDbMap).toList();
  }

  Future<void> upsertErpToolCheckout(ErpToolCheckoutModel chk) async {
    final db = await database;
    await db.insert(
      'erp_tool_checkouts',
      chk.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String> _nextLocalToolCheckoutNoInExec(
    DatabaseExecutor exec,
    String isoDate,
  ) async {
    final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(isoDate.trim());
    final ym = m != null
        ? '${m.group(1)}${m.group(2)}'
        : _todayLocalIsoDate().replaceAll('-', '').substring(0, 6);
    final prefix = 'TL$ym';
    final rows = await exec.query(
      'erp_tool_checkouts',
      columns: ['checkout_no'],
      where: 'checkout_no LIKE ?',
      whereArgs: ['$prefix%'],
    );
    int maxSeq = 0;
    final headDigits = RegExp(r'^(\d+)');
    for (final r in rows) {
      final numStr = (r['checkout_no'] as String?) ?? '';
      if (!numStr.startsWith(prefix)) continue;
      final base = numStr.replaceFirst(RegExp(r'-\d+$'), '');
      if (!base.startsWith(prefix)) continue;
      final tail = base.substring(prefix.length);
      final dm = headDigits.firstMatch(tail);
      if (dm != null) {
        final parsed = int.tryParse(dm.group(1)!) ?? 0;
        if (parsed > maxSeq) maxSeq = parsed;
      }
    }
    return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
  }

  Future<ErpToolItemModel> _recomputeToolCheckedOutInExec(
    DatabaseExecutor exec,
    String toolId,
  ) async {
    final toolRows = await exec.query(
      'erp_tool_items',
      where: 'id = ?',
      whereArgs: [toolId],
      limit: 1,
    );
    if (toolRows.isEmpty) {
      throw StateError('ไม่พบรายการเครื่องมือ ($toolId)');
    }
    final curTool = ErpToolItemModel.fromDbMap(toolRows.first);
    final openRows = await exec.query(
      'erp_tool_checkouts',
      where: "tool_id = ? AND status = 'OPEN' AND deleted_at IS NULL",
      whereArgs: [toolId],
    );
    double sumOut = 0.0;
    for (final r in openRows) {
      final chk = ErpToolCheckoutModel.fromDbMap(r);
      sumOut = _roundStock2(sumOut + chk.openRemainingQty);
    }
    final updatedTool = curTool.copyWith(checkedOutQty: sumOut);
    await exec.insert(
      'erp_tool_items',
      updatedTool.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return updatedTool;
  }

  Future<ErpToolItemModel> recomputeLocalToolCheckedOutQty(String toolId) async {
    final db = await database;
    return db.transaction((txn) => _recomputeToolCheckedOutInExec(txn, toolId));
  }

  Future<({ErpToolItemModel tool, ErpToolCheckoutModel checkout})>
      recordLocalToolCheckout({
    required String toolId,
    required double qtyOut,
    String? borrowerId,
    required String borrowerName,
    String? projectId,
    String projectName = '',
    String? checkoutDate,
    String dueDate = '',
    String checkedOutBy = '',
    String receiverSignature = '',
    String issuerSignature = '',
    String note = '',
  }) async {
    final res = await recordLocalMultiToolCheckout(
      items: [(toolId: toolId, qtyOut: qtyOut)],
      borrowerId: borrowerId,
      borrowerName: borrowerName,
      projectId: projectId,
      projectName: projectName,
      checkoutDate: checkoutDate,
      dueDate: dueDate,
      checkedOutBy: checkedOutBy,
      receiverSignature: receiverSignature,
      issuerSignature: issuerSignature,
      note: note,
    );
    return (tool: res.tools.first, checkout: res.checkouts.first);
  }

  Future<({String slipNo, List<ErpToolItemModel> tools, List<ErpToolCheckoutModel> checkouts})>
      recordLocalMultiToolCheckout({
    required List<({String toolId, double qtyOut})> items,
    String? borrowerId,
    required String borrowerName,
    String? projectId,
    String projectName = '',
    String? checkoutDate,
    String dueDate = '',
    String checkedOutBy = '',
    String receiverSignature = '',
    String issuerSignature = '',
    String note = '',
  }) async {
    final cleanBorrower = borrowerName.trim();
    if (cleanBorrower.isEmpty) {
      throw ArgumentError('กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ');
    }
    final mergedMap = <String, double>{};
    for (final it in items) {
      final tid = it.toolId.trim();
      final q = _roundStock2(it.qtyOut);
      if (tid.isEmpty || q <= 0) continue;
      mergedMap[tid] = _roundStock2((mergedMap[tid] ?? 0.0) + q);
    }
    if (mergedMap.isEmpty) {
      throw ArgumentError('กรุณาเลือกเครื่องมืออย่างน้อย 1 รายการ (จำนวนมากกว่า 0)');
    }
    final dateStr = (checkoutDate != null &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(checkoutDate.trim()))
        ? checkoutDate.trim()
        : _todayLocalIsoDate();

    final db = await database;
    return db.transaction((txn) async {
      final entries = mergedMap.entries.toList();
      final toolsById = <String, ErpToolItemModel>{};
      for (final e in entries) {
        final toolRows = await txn.query(
          'erp_tool_items',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [e.key],
          limit: 1,
        );
        if (toolRows.isEmpty) {
          throw StateError('ไม่พบรายการเครื่องมือในคลัง');
        }
        final tool = ErpToolItemModel.fromDbMap(toolRows.first);
        if (e.value > tool.availableQty + 1e-6) {
          throw StateError(
            'เครื่องมือ "${tool.name}" พร้อมเบิกเพียง ${tool.availableQty} ${tool.unit}',
          );
        }
        toolsById[e.key] = tool;
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final slipNo = await _nextLocalToolCheckoutNoInExec(txn, dateStr);
      final createdCheckouts = <ErpToolCheckoutModel>[];
      final updatedTools = <ErpToolItemModel>[];

      for (int i = 0; i < entries.length; i++) {
        final e = entries[i];
        final lineNo = entries.length == 1
            ? slipNo
            : '$slipNo-${(i + 1).toString().padLeft(2, '0')}';
        final chk = ErpToolCheckoutModel(
          id: _generateCloudId('tlc'),
          checkoutNo: lineNo,
          slipNo: slipNo,
          toolId: e.key,
          status: 'OPEN',
          qtyOut: e.value,
          qtyReturned: 0.0,
          damagedQty: 0.0,
          borrowerId:
              (borrowerId != null && borrowerId.trim().isNotEmpty) ? borrowerId.trim() : null,
          borrowerName: cleanBorrower,
          returnerName: '',
          projectId:
              (projectId != null && projectId.trim().isNotEmpty) ? projectId.trim() : null,
          projectName: projectName.trim(),
          checkoutDate: dateStr,
          dueDate: dueDate.trim(),
          returnedDate: '',
          returnCondition: 'GOOD',
          checkedOutBy: checkedOutBy.trim(),
          returnedBy: '',
          receiverSignature: receiverSignature.trim(),
          issuerSignature: issuerSignature.trim(),
          returnerSignature: '',
          returnReceiverSignature: '',
          note: note.trim(),
          returnNote: '',
          createdAt: nowIso,
          updatedAt: nowIso,
          syncStatus: 'pending',
        );
        await txn.insert(
          'erp_tool_checkouts',
          chk.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        createdCheckouts.add(chk);
        final updatedTool = await _recomputeToolCheckedOutInExec(txn, e.key);
        updatedTools.add(updatedTool);
      }

      return (slipNo: slipNo, tools: updatedTools, checkouts: createdCheckouts);
    });
  }

  Future<({ErpToolItemModel tool, ErpToolCheckoutModel checkout})>
      _recordLocalToolReturnInExec(
    DatabaseExecutor txn, {
    required String checkoutId,
    double? returnQty,
    String returnCondition = 'GOOD',
    required String dateStr,
    String returnerName = '',
    String returnedBy = '',
    String returnerSignature = '',
    String returnReceiverSignature = '',
    String returnNote = '',
  }) async {
    final cond = returnCondition.trim().toUpperCase();
    final safeCond = (cond == 'DAMAGED' || cond == 'LOST') ? cond : 'GOOD';
    final chkRows = await txn.query(
      'erp_tool_checkouts',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [checkoutId],
      limit: 1,
    );
    if (chkRows.isEmpty) {
      throw StateError('ไม่พบรายการเบิกเครื่องมือนี้');
    }
    final existing = ErpToolCheckoutModel.fromDbMap(chkRows.first);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final cleanReturner = returnerName.trim().isNotEmpty
        ? returnerName.trim()
        : (existing.returnerName.trim().isNotEmpty
            ? existing.returnerName
            : existing.borrowerName);
    final cleanReturnedBy = returnedBy.trim().isNotEmpty
        ? returnedBy.trim()
        : existing.returnedBy;
    final cleanRetSig = returnerSignature.trim().isNotEmpty
        ? returnerSignature.trim()
        : existing.returnerSignature;
    final cleanRecRetSig = returnReceiverSignature.trim().isNotEmpty
        ? returnReceiverSignature.trim()
        : existing.returnReceiverSignature;

    final remaining = existing.openRemainingQty;
    if (remaining <= 0) {
      final stamped = existing.copyWith(
        returnerName: cleanReturner,
        returnedBy: cleanReturnedBy,
        returnerSignature: cleanRetSig,
        returnReceiverSignature: cleanRecRetSig,
        updatedAt: nowIso,
        syncStatus: 'pending',
      );
      await txn.insert(
        'erp_tool_checkouts',
        stamped.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final tool = await _recomputeToolCheckedOutInExec(txn, existing.toolId);
      return (tool: tool, checkout: stamped);
    }
    final reqQty = (returnQty != null && returnQty.isFinite)
        ? _roundStock2(returnQty)
        : remaining;
    if (reqQty <= 0) {
      throw ArgumentError('กรุณาระบุจำนวนเครื่องมือที่คืนมากกว่า 0');
    }
    final actualReturn = _roundStock2(min(remaining, reqQty));
    final nextReturned = _roundStock2(existing.qtyReturned + actualReturn);
    final isFullyReturned = nextReturned >= existing.qtyOut - 1e-6;
    final addedDamaged =
        (safeCond == 'DAMAGED' || safeCond == 'LOST') ? actualReturn : 0.0;

    final updatedChk = existing.copyWith(
      qtyReturned: isFullyReturned ? existing.qtyOut : nextReturned,
      damagedQty: _roundStock2(existing.damagedQty + addedDamaged),
      status: isFullyReturned ? 'RETURNED' : 'OPEN',
      returnedDate: dateStr,
      returnCondition: safeCond,
      returnerName: cleanReturner,
      returnedBy: cleanReturnedBy,
      returnerSignature: cleanRetSig,
      returnReceiverSignature: cleanRecRetSig,
      returnNote: returnNote.trim().isNotEmpty
          ? returnNote.trim()
          : existing.returnNote,
      updatedAt: nowIso,
      syncStatus: 'pending',
    );
    await txn.insert(
      'erp_tool_checkouts',
      updatedChk.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (addedDamaged > 0) {
      final tRows = await txn.query(
        'erp_tool_items',
        where: 'id = ?',
        whereArgs: [existing.toolId],
        limit: 1,
      );
      if (tRows.isNotEmpty) {
        final curTool = ErpToolItemModel.fromDbMap(tRows.first);
        final mutatedTool = safeCond == 'LOST'
            ? curTool.copyWith(
                totalQty: _roundStock2(max(0.0, curTool.totalQty - addedDamaged)),
                updatedAt: nowIso,
                syncStatus: 'pending',
              )
            : curTool.copyWith(
                maintenanceQty:
                    _roundStock2(curTool.maintenanceQty + addedDamaged),
                updatedAt: nowIso,
                syncStatus: 'pending',
              );
        await txn.insert(
          'erp_tool_items',
          mutatedTool.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }

    final updatedTool =
        await _recomputeToolCheckedOutInExec(txn, existing.toolId);
    return (tool: updatedTool, checkout: updatedChk);
  }

  Future<({ErpToolItemModel tool, ErpToolCheckoutModel checkout})>
      recordLocalToolReturn({
    required String checkoutId,
    double? returnQty,
    String returnCondition = 'GOOD', // GOOD | DAMAGED | LOST
    String? returnedDate,
    String returnerName = '',
    String returnedBy = '',
    String returnerSignature = '',
    String returnReceiverSignature = '',
    String returnNote = '',
  }) async {
    final dateStr = (returnedDate != null &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(returnedDate.trim()))
        ? returnedDate.trim()
        : _todayLocalIsoDate();
    final db = await database;
    return db.transaction(
      (txn) => _recordLocalToolReturnInExec(
        txn,
        checkoutId: checkoutId,
        returnQty: returnQty,
        returnCondition: returnCondition,
        dateStr: dateStr,
        returnerName: returnerName,
        returnedBy: returnedBy,
        returnerSignature: returnerSignature,
        returnReceiverSignature: returnReceiverSignature,
        returnNote: returnNote,
      ),
    );
  }

  Future<List<ErpToolCheckoutModel>> recordLocalToolSlipReturn({
    required String slipNo,
    required List<({String checkoutId, double returnQty, String returnCondition})>
        items,
    String? returnedDate,
    String returnerName = '',
    String returnedBy = '',
    String returnerSignature = '',
    String returnReceiverSignature = '',
    String returnNote = '',
  }) async {
    final dateStr = (returnedDate != null &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(returnedDate.trim()))
        ? returnedDate.trim()
        : _todayLocalIsoDate();
    final db = await database;
    return db.transaction((txn) async {
      final results = <ErpToolCheckoutModel>[];
      for (final it in items) {
        if (it.returnQty <= 0) continue;
        final r = await _recordLocalToolReturnInExec(
          txn,
          checkoutId: it.checkoutId,
          returnQty: it.returnQty,
          returnCondition: it.returnCondition,
          dateStr: dateStr,
          returnerName: returnerName,
          returnedBy: returnedBy,
          returnerSignature: returnerSignature,
          returnReceiverSignature: returnReceiverSignature,
          returnNote: returnNote,
        );
        results.add(r.checkout);
      }
      // Stamp return signatures across any sibling rows of the same slip
      if (returnerSignature.trim().isNotEmpty ||
          returnReceiverSignature.trim().isNotEmpty) {
        final allRows = await txn.query(
          'erp_tool_checkouts',
          where: 'deleted_at IS NULL',
        );
        final nowIso = DateTime.now().toUtc().toIso8601String();
        for (final row in allRows) {
          final m = ErpToolCheckoutModel.fromDbMap(row);
          if (m.effectiveSlipNo != slipNo) continue;
          final updated = m.copyWith(
            returnerName: returnerName.trim().isNotEmpty
                ? returnerName.trim()
                : m.returnerName,
            returnedBy:
                returnedBy.trim().isNotEmpty ? returnedBy.trim() : m.returnedBy,
            returnerSignature: returnerSignature.trim().isNotEmpty
                ? returnerSignature.trim()
                : m.returnerSignature,
            returnReceiverSignature: returnReceiverSignature.trim().isNotEmpty
                ? returnReceiverSignature.trim()
                : m.returnReceiverSignature,
            updatedAt: nowIso,
            syncStatus: 'pending',
          );
          await txn.insert(
            'erp_tool_checkouts',
            updated.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      return results;
    });
  }

  Future<void> updateLocalToolSlipSignatures({
    required String slipNo,
    String? receiverSignature,
    String? issuerSignature,
    String? returnerSignature,
    String? returnReceiverSignature,
    String? returnerName,
    String? returnedBy,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final allRows = await txn.query(
        'erp_tool_checkouts',
        where: 'deleted_at IS NULL',
      );
      final nowIso = DateTime.now().toUtc().toIso8601String();
      for (final row in allRows) {
        final m = ErpToolCheckoutModel.fromDbMap(row);
        if (m.effectiveSlipNo != slipNo) continue;
        final updated = m.copyWith(
          receiverSignature: receiverSignature ?? m.receiverSignature,
          issuerSignature: issuerSignature ?? m.issuerSignature,
          returnerSignature: returnerSignature ?? m.returnerSignature,
          returnReceiverSignature:
              returnReceiverSignature ?? m.returnReceiverSignature,
          returnerName: (returnerName != null && returnerName.trim().isNotEmpty)
              ? returnerName.trim()
              : m.returnerName,
          returnedBy: (returnedBy != null && returnedBy.trim().isNotEmpty)
              ? returnedBy.trim()
              : m.returnedBy,
          updatedAt: nowIso,
          syncStatus: 'pending',
        );
        await txn.insert(
          'erp_tool_checkouts',
          updated.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  /// Purges cloud-synced (`sync_status = 'synced'`) ERP rows and cached
  /// pricing/discount data on logout or account switch so shared devices never
  /// leak OWNER/OFFICE financial, margin, or payroll data, while preserving
  /// unsynced local `'pending'` ERP mutations.
  Future<void> purgeSyncedErpCache({
    bool preserveUnsyncedLocalPricing = false,
    bool preserveTools = false,
    bool preserveHandovers = false,
  }) async {
    final db = await database;
    final dirtyPriceKeys =
        preserveUnsyncedLocalPricing ? await _getDirtyPriceKeys() : const <String>{};
    final discountsDirty =
        preserveUnsyncedLocalPricing ? await isCompanyDiscountsDirty() : false;

    await db.transaction((txn) async {
      for (final table in [
        'erp_contacts',
        if (!preserveHandovers) 'erp_documents',
        'erp_employees',
        'erp_payroll_runs',
        'erp_expenses',
        'erp_wht_certs',
        'erp_stock_transactions',
        if (!preserveTools) 'erp_tool_checkouts',
      ]) {
        await txn.delete(table, where: "sync_status = 'synced'");
      }
      if (preserveHandovers) {
        // Purge all financial/office documents while preserving ONLY non-financial HO handovers
        // sanitized of any tax ID / internal remark / financial fields for Technician Mode.
        await txn.delete(
          'erp_documents',
          where: "sync_status = 'synced' AND doc_type != 'HO'",
        );
        final keptHoRows = await txn.query(
          'erp_documents',
          where: "doc_type = 'HO' AND sync_status = 'synced'",
        );
        for (final r in keptHoRows) {
          try {
            final sanitized =
                ErpDocumentModel.fromDbMap(r).sanitizedForTechnicianMode();
            await txn.insert(
              'erp_documents',
              sanitized.toDbMap(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          } catch (_) {}
        }
      }
      // Preserve synced inventory items still referenced by unsynced local stock transactions
      await txn.delete(
        'erp_inventory_items',
        where:
            "sync_status = 'synced' AND id NOT IN (SELECT DISTINCT item_id FROM erp_stock_transactions WHERE sync_status != 'synced' AND item_id IS NOT NULL)",
      );
      // Preserve synced tool items still referenced by unsynced local tool checkouts
      // (or preserve all operational shop tools when switching into Technician read-only mode)
      if (!preserveTools) {
        await txn.delete(
          'erp_tool_items',
          where:
              "sync_status = 'synced' AND id NOT IN (SELECT DISTINCT tool_id FROM erp_tool_checkouts WHERE sync_status != 'synced' AND tool_id IS NOT NULL)",
        );
      }

      if (!preserveUnsyncedLocalPricing) {
        await txn.delete('custom_prices');
        await txn.delete('custom_material_rates');
        await txn.delete(
          'app_flags',
          where: 'flag_key LIKE ?',
          whereArgs: ['project_pricing_%'],
        );
        await txn.delete(
          'app_flags',
          where: 'flag_key IN (?, ?, ?, ?, ?)',
          whereArgs: [
            'dirty_price_override_keys_v1',
            'dirty_company_profile_discounts_v1',
            'company_profile_discounts_updated_at_v1',
            'dirty_formula_override_ids_v1',
            'dirty_custom_system_ids_v1',
          ],
        );
      } else {
        final profRows = await txn.query('custom_prices', columns: ['sku_key']);
        for (final r in profRows) {
          final skuKey = r['sku_key'] as String? ?? '';
          if (!dirtyPriceKeys.contains('PROFILE::$skuKey')) {
            await txn.delete(
              'custom_prices',
              where: 'sku_key = ?',
              whereArgs: [skuKey],
            );
          }
        }
        final matRows = await txn.query(
          'custom_material_rates',
          columns: ['rate_key', 'category'],
        );
        for (final r in matRows) {
          final rk = r['rate_key'] as String? ?? '';
          final cat = r['category'] as String? ?? 'HARDWARE';
          if (!dirtyPriceKeys.contains('$cat::$rk')) {
            await txn.delete(
              'custom_material_rates',
              where: 'rate_key = ?',
              whereArgs: [rk],
            );
          }
        }
        final syncedProjs = await txn.query(
          'projects',
          columns: ['id'],
          where: "sync_status = 'synced'",
        );
        for (final r in syncedProjs) {
          final pid = r['id'] as int?;
          if (pid != null) {
            await txn.delete(
              'app_flags',
              where: 'flag_key = ?',
              whereArgs: ['project_pricing_$pid'],
            );
          }
        }
      }
    });

    if (!preserveUnsyncedLocalPricing) {
      _cachedCustomPrices = {};
      _cachedMaterialRates = {};
      _cachedProjectPricingConfigs = {};
      _cachedDirtyPriceKeys = {};
      _cachedDirtyFormulaIds = {};
      _cachedDirtyCustomSystemIds = {};
      _cachedCompanyDiscountsDirty = false;
    } else {
      _cachedCustomPrices = null;
      _cachedMaterialRates = null;
      _cachedProjectPricingConfigs = null;
    }

    if (!discountsDirty) {
      final curDefs = await getShopSelectionDefaults();
      if (curDefs.brandProfileDiscounts.isNotEmpty) {
        final resetDefs = curDefs.copyWith(
          brandProfileDiscounts: ShopSelectionDefaults.defaultBrandProfileDiscounts,
        );
        await saveShopSelectionDefaults(resetDefs);
      } else {
        PricingEngine.activeBrandProfileDiscounts =
            ShopSelectionDefaults.defaultBrandProfileDiscounts;
      }
    }
  }

  Future<int> countPendingSyncItems({CloudSession? session}) async {
    final db = await database;
    CloudSession? effectiveSession = session;
    bool failClosed = false;
    if (effectiveSession == null) {
      try {
        effectiveSession = await getCloudSession();
        if (effectiveSession == null && await isCloudSessionExpired()) {
          failClosed = true;
        }
      } catch (_) {
        failClosed = true;
      }
    }
    final canOffice =
        !failClosed && effectiveSession != null && effectiveSession.canAccessOffice;
    final canPayroll =
        !failClosed && effectiveSession != null && effectiveSession.canAccessPayroll;

    int total = 0;

    final projRes = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM projects WHERE sync_status != 'synced' OR cloud_id IS NULL",
    );
    total += (projRes.first['c'] as int?) ?? 0;

    final stkRes = canOffice
        ? await db.rawQuery(
            "SELECT COUNT(*) AS c FROM erp_stock_transactions WHERE sync_status != 'synced'",
          )
        : await db.rawQuery(
            "SELECT COUNT(*) AS c FROM erp_stock_transactions WHERE sync_status != 'synced' AND txn_type IN ('OUT', 'RETURN')",
          );
    total += (stkRes.first['c'] as int?) ?? 0;

    final toolChkRes = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM erp_tool_checkouts WHERE sync_status != 'synced'",
    );
    total += (toolChkRes.first['c'] as int?) ?? 0;

    if (!canOffice) {
      final hoRes = await db.rawQuery(
        "SELECT COUNT(*) AS c FROM erp_documents WHERE doc_type = 'HO' AND sync_status != 'synced'",
      );
      total += (hoRes.first['c'] as int?) ?? 0;
    }

    if (canOffice) {
      for (final table in [
        'erp_contacts',
        'erp_documents',
        'erp_expenses',
        'erp_wht_certs',
        'erp_inventory_items',
        'erp_tool_items',
      ]) {
        final r = await db.rawQuery(
          "SELECT COUNT(*) AS c FROM $table WHERE sync_status != 'synced'",
        );
        total += (r.first['c'] as int?) ?? 0;
      }
      final dirtyPrices = await _getDirtyPriceKeys();
      total += dirtyPrices.length;
      final dirtyFormulas = await _getDirtyFormulaIds();
      total += dirtyFormulas.length;
      final dirtySystems = await _getDirtyCustomSystemIds();
      total += dirtySystems.length;
      if (await isCompanyDiscountsDirty()) {
        total += 1;
      }
    }

    if (canPayroll) {
      for (final table in [
        'erp_employees',
        'erp_payroll_runs',
      ]) {
        final r = await db.rawQuery(
          "SELECT COUNT(*) AS c FROM $table WHERE sync_status != 'synced'",
        );
        total += (r.first['c'] as int?) ?? 0;
      }
    }

    return total;
  }
}
