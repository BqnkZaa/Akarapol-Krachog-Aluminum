import '../models/app_models.dart';

class AluproKeywordRule {
  final String keywordLower;
  final String file;

  const AluproKeywordRule({required this.keywordLower, required this.file});
}

class AluproImageRegistry {
  AluproImageRegistry._();
  static final AluproImageRegistry instance = AluproImageRegistry._();

  static const String _assetPrefix = 'assets/alupro/';

  String? _glassFile;
  final Map<String, String> _categories = {};
  final Map<String, String> _brands = {};
  final Map<String, String> _patterns = {};
  final Map<String, String> _profiles = {};
  final Map<String, String> _hardwareCodes = {};
  final List<AluproKeywordRule> _hardwareKeywords = [];

  // User-created custom profile system images (stored in app documents directory)
  final Map<String, String> _userBrandImages = {};
  final Map<String, String> _userPatternImages = {};
  final Map<String, String> _userProfileImages = {}; // 'BRAND|CODE' -> path
  // User-replaced / added pattern photos ('<patternId>' -> path / data:image/...;base64,...)
  final Map<String, String> _userPatternPhotoOverrides = {};
  // User-replaced hardware item photos ('CODE::<UPPER>' or 'NAME::<norm>' -> path / data:image/...;base64,...)
  final Map<String, String> _userHardwareImages = {};
  // Official v0.1.14 extracted hardware catalog photos (ALUMET, VVP, RP Steel Glass)
  final Map<String, String> _catalogHardwareImages = {};

  bool get isLoaded => _patterns.isNotEmpty || _profiles.isNotEmpty;

  static String normalizeHardwareNameKey(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String buildHardwarePhotoKey({required String code, String name = ''}) {
    final cleanCode = code.trim();
    if (cleanCode.isNotEmpty) {
      return 'CODE::${cleanCode.toUpperCase()}';
    }
    final cleanName = normalizeHardwareNameKey(name);
    return cleanName.isNotEmpty ? 'NAME::$cleanName' : '';
  }

  void syncUserHardwareImages(Map<String, String> overrides) {
    _userHardwareImages.clear();
    for (final e in overrides.entries) {
      final k = e.key.trim();
      final v = e.value.trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        _userHardwareImages[k] = v;
      }
    }
  }

  void setUserHardwareImage({
    required String code,
    String name = '',
    required String? imagePath,
  }) {
    final key = buildHardwarePhotoKey(code: code, name: name);
    if (key.isEmpty) return;
    final cleanImg = imagePath?.trim() ?? '';
    if (cleanImg.isEmpty) {
      _userHardwareImages.remove(key);
    } else {
      _userHardwareImages[key] = cleanImg;
    }
  }

  String? resolveUserHardwareOverride({
    required String code,
    String name = '',
  }) {
    final cleanCode = code.trim();
    if (cleanCode.isNotEmpty) {
      final byCode = _userHardwareImages['CODE::${cleanCode.toUpperCase()}'];
      if (byCode != null && byCode.isNotEmpty) {
        return _toAsset(byCode);
      }
    }
    final cleanName = normalizeHardwareNameKey(name);
    if (cleanName.isNotEmpty) {
      final byName = _userHardwareImages['NAME::$cleanName'];
      if (byName != null && byName.isNotEmpty) {
        return _toAsset(byName);
      }
    }
    return null;
  }

  void syncUserPatternOverrides(Map<String, String> overrides) {
    _userPatternPhotoOverrides.clear();
    for (final e in overrides.entries) {
      final k = e.key.trim();
      final v = e.value.trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        _userPatternPhotoOverrides[k] = v;
      }
    }
  }

  void setUserPatternOverride({
    required String patternId,
    required String? imagePath,
  }) {
    final cleanId = patternId.trim();
    if (cleanId.isEmpty) return;
    final cleanImg = imagePath?.trim() ?? '';
    if (cleanImg.isEmpty) {
      _userPatternPhotoOverrides.remove(cleanId);
    } else {
      _userPatternPhotoOverrides[cleanId] = cleanImg;
    }
  }

  String? resolveUserPatternOverride(String patternId) {
    final cleanId = patternId.trim();
    if (cleanId.isEmpty) return null;
    final raw = _userPatternPhotoOverrides[cleanId];
    if (raw != null && raw.isNotEmpty) {
      return _toAsset(raw);
    }
    return null;
  }

  void syncHardwareCatalogImages(List<MaterialRateItem> rates) {
    _catalogHardwareImages.clear();
    for (final r in rates) {
      final path = r.imageAssetPath?.trim() ?? '';
      final code = r.code.trim();
      if (path.isNotEmpty && code.isNotEmpty) {
        _catalogHardwareImages[code] = path;
        _catalogHardwareImages[code.toUpperCase()] = path;
      }
    }
  }

  void loadFromJson(Map<String, dynamic> json) {
    _glassFile = json['glass'] as String?;

    void fillMap(Map<String, String> target, Object? raw) {
      target.clear();
      if (raw is Map) {
        for (final e in raw.entries) {
          final k = e.key.toString();
          final v = e.value?.toString() ?? '';
          if (k.isNotEmpty && v.isNotEmpty) {
            target[k] = v;
          }
        }
      }
    }

    fillMap(_categories, json['categories']);
    fillMap(_brands, json['brands']);
    fillMap(_patterns, json['patterns']);
    fillMap(_profiles, json['profiles']);
    for (final e in _profiles.entries.toList()) {
      _profiles.putIfAbsent(e.key.toUpperCase(), () => e.value);
    }
    fillMap(_hardwareCodes, json['hardwareCodes']);

    _hardwareKeywords.clear();
    final rawHwKeywords = json['hardwareKeywords'];
    if (rawHwKeywords is List) {
      for (final item in rawHwKeywords) {
        if (item is Map) {
          final kw = item['kw']?.toString().toLowerCase() ?? '';
          final file = item['file']?.toString() ?? '';
          if (kw.isNotEmpty && file.isNotEmpty) {
            _hardwareKeywords.add(
              AluproKeywordRule(keywordLower: kw, file: file),
            );
          }
        }
      }
    }
  }

  void syncCustomSystems(List<CustomProfileSystem> systems) {
    _userBrandImages.clear();
    _userPatternImages.clear();
    _userProfileImages.clear();

    for (final s in systems) {
      if (s.brandLogoPath != null && s.brandLogoPath!.trim().isNotEmpty) {
        _userBrandImages[s.brandId] = s.brandLogoPath!.trim();
      }
      if (s.patternImagePath != null && s.patternImagePath!.trim().isNotEmpty) {
        _userPatternImages[s.id] = s.patternImagePath!.trim();
      }
      final bUpper = s.priceBrandKey.trim().toUpperCase();
      for (final e in s.profileImagePaths.entries) {
        final cClean = e.key.trim();
        final imgPath = e.value.trim();
        if (cClean.isNotEmpty && imgPath.isNotEmpty) {
          _userProfileImages['$bUpper|$cClean'] = imgPath;
          _userProfileImages['$bUpper|${cClean.toUpperCase()}'] = imgPath;
        }
      }
    }
  }

  static const Map<String, String> _defaultCategoryLogos = {
    'cat1_market': 'assets/brands/cat1_market.png',
    'cat2_pattana': 'assets/brands/cat2_pattana.png',
    'cat3_euro': 'assets/brands/cat3_euro.png',
    'cat4_folding': 'assets/brands/cat4_folding.png',
    'cat5_shower': 'assets/brands/cat5_shower.png',
  };

  static const Map<String, String> _defaultBrandLogos = {
    'c2_orm': 'assets/brands/brand_orm.png',
    'c2_schimmer': 'assets/brands/brand_schimmer.png',
    'c2_alumet': 'assets/brands/brand_alumet.png',
    'c2_alumet_nex': 'assets/brands/brand_alumet_nex.png',
    'c2_smartplus': 'assets/brands/brand_smartplus.png',
    'c2_uai': 'assets/brands/brand_uai.png',
    'c2_aluframe_dis': 'assets/brands/brand_aluframe.png',
    'c2_aluframe_mp': 'assets/brands/brand_aluframe.png',
    'c3_orm_pano': 'assets/brands/brand_orm.png',
    'c3_fuji': 'assets/brands/brand_fuji.png',
    'c3_alumet_iconiq': 'assets/brands/brand_alumet.png',
    'c3_smartplus_euro': 'assets/brands/brand_smartplus.png',
    'c3_uai_euro_dis': 'assets/brands/brand_uai.png',
    'c3_aluframe_euro': 'assets/brands/brand_aluframe.png',
    'c4_orm_fold': 'assets/brands/brand_orm.png',
    'c4_fuji_fold': 'assets/brands/brand_fuji.png',
    'c4_schimmer_fold': 'assets/brands/brand_schimmer.png',
    'c4_smartplus_fold': 'assets/brands/brand_smartplus.png',
    'c4_alumet_fold': 'assets/brands/brand_alumet.png',
    'c4_aluframe_fold': 'assets/brands/brand_aluframe.png',
    'c4_uai_fold_dis': 'assets/brands/brand_uai.png',
    'c5_vvp': 'assets/brands/brand_vvp.png',
    'c5_rp': 'assets/brands/brand_rp_steelglass.png',
    'c5_pbm_dis': 'assets/brands/brand_pbm.png',
    'c5_hyda_dis': 'assets/brands/brand_hyda.png',
    'c5_rp_dis': 'assets/brands/brand_rp_steelglass.png',
  };

  static const Map<String, String> _customPatternOverrides = {
    'c2_nex_s2_card': 'assets/profiles/nex_pat_s2.png',
    'c2_nex_s2_top_card': 'assets/profiles/nex_pat_s2_top.png',
    'c2_nex_s3_card': 'assets/profiles/nex_pat_s3.png',
    'c2_nex_s4_card': 'assets/profiles/nex_pat_s4.png',
    'c2_nex_win1_card': 'assets/profiles/nex_pat_win1.png',
    'c2_nex_win1_bot_card': 'assets/profiles/nex_pat_win1_bot.png',
    'c2_nex_win1_top_card': 'assets/profiles/nex_pat_win1_top.png',
    'c2_nex_win2_card': 'assets/profiles/nex_pat_win2.png',
    'c2_nex_fix1_card': 'assets/profiles/nex_pat_fix1.png',
    'c2_nex_fix2_card': 'assets/profiles/nex_pat_fix2.png',
    'c2_nex_fix3_card': 'assets/profiles/nex_pat_fix3.png',
    'c2_nex_fix4_card': 'assets/profiles/nex_pat_fix4.png',
    'c2_alu_hang1_card': 'assets/profiles/alumet_pat_hang1.png',
    'c2_alu_hang2_card': 'assets/profiles/alumet_pat_hang2.png',
    // Unlocked Market Sliding & Fixed patterns (dedicated MARKET assets — updated patterns use official LINE album assets in alupro_image_map.json)
    'c1_mkt_s2_top': 'assets/profiles/mkt_pat_s2_top.png',
    'c1_mkt_s2_bot': 'assets/profiles/mkt_pat_s2_bot.png',
    'c1_mkt_1s1f_top': 'assets/profiles/mkt_pat_1s1f_top.png',
    'c1_mkt_1s1f_bot': 'assets/profiles/mkt_pat_1s1f_bot.png',
    'c1_mkt_fix1': 'assets/profiles/mkt_pat_fix1.png',
    'c1_mkt_fix2': 'assets/profiles/mkt_pat_fix2.png',
    'c1_mkt_fix3': 'assets/profiles/mkt_pat_fix3.png',
    'c1_mkt_fix4': 'assets/profiles/mkt_pat_fix4.png',
    // ALUFRAME Modern Prime & SEN/Hung/Wood patterns (core sliding/casement/awning/fixed/folding use official LINE album assets in alupro_image_map.json)
    'c2_af_mp_1s1f': 'assets/profiles/af_pat_1s1f.png',
    'c2_af_mp_ds2': 'assets/profiles/af_pat_ds2.png',
    'c2_af_mp_ds4': 'assets/profiles/af_pat_ds4.png',
    'c2_af_sen_1t': 'assets/profiles/af_pat_sen_1t.png',
    'c2_af_sen_2t': 'assets/profiles/af_pat_sen_2t.png',
    'c2_af_sen_4p': 'assets/profiles/af_pat_sen_4p.png',
    'c2_af_hung': 'assets/profiles/af_pat_hung.png',
    'c2_af_wood_d1': 'assets/profiles/af_pat_wood_d1.png',
    'c2_af_wood_d2': 'assets/profiles/af_pat_wood_d2.png',
    'c4_af_fold_4_3_1': 'assets/profiles/af_pat_fold_4_3_1.png',
    'c4_af_fold_5_5_0': 'assets/profiles/af_pat_fold_5_5_0.png',
  };

  static const Map<String, String> _customProfileOverrides = {
    'SS-X219': 'assets/profiles/ss_x219.png',
    'SS-X206': 'assets/profiles/nex_ss_x206.png',
    'PS-0106': 'assets/profiles/nex_ps_0106.png',
    'PS-0107': 'assets/profiles/nex_ps_0107.png',
    'PS-0108': 'assets/profiles/nex_ps_0108.png',
    'PS-0109': 'assets/profiles/nex_ps_0109.png',
    'PS-0110': 'assets/profiles/nex_ps_0110.png',
    'PS-0111': 'assets/profiles/nex_ps_0111.png',
    'PS-0112': 'assets/profiles/nex_ps_0112.png',
    'PS-0113': 'assets/profiles/nex_ps_0113.png',
    'PS-0114': 'assets/profiles/nex_ps_0114.png',
    'PS-0206': 'assets/profiles/nex_ps_0206.png',
    'PS-0207': 'assets/profiles/nex_ps_0207.png',
    'PS-0208': 'assets/profiles/nex_ps_0208.png',
    'PS-0209': 'assets/profiles/nex_ps_0209.png',
    'PS-0210': 'assets/profiles/nex_ps_0210.png',
    'PC-0104': 'assets/profiles/nex_pc_0104.png',
    'PC-0105': 'assets/profiles/nex_pc_0105.png',
    'PC-0106': 'assets/profiles/nex_pc_0106.png',
    'PC-0107': 'assets/profiles/nex_pc_0107.png',
    'PC-0203': 'assets/profiles/nex_pc_0203.png',
    'PC-0204': 'assets/profiles/nex_pc_0204.png',
    'PC-0205': 'assets/profiles/nex_pc_0205.png',
    'PF-0101': 'assets/profiles/nex_pf_0101.png',
    'PF-0102': 'assets/profiles/nex_pf_0102.png',
    'PF-0103': 'assets/profiles/nex_pf_0103.png',
    'A30274': 'assets/profiles/nex_a30274.png',
    'A10261': 'assets/profiles/nex_a10261.png',
    '4011': 'assets/profiles/nex_4011.png',
    '4012': 'assets/profiles/nex_4012.png',
    '4016': 'assets/profiles/nex_4016.png',
    '2006': 'assets/profiles/nex_2006.png',
    '4017': 'assets/profiles/nex_4017.png',
    '2005': 'assets/profiles/nex_2005.png',
    '030065': 'assets/profiles/nex_030065.png',
    '010129': 'assets/profiles/nex_010129.png',
    '010009': 'assets/profiles/nex_010009.png',
    '010010': 'assets/profiles/nex_010010.png',
    'MS-FIBER-F': 'assets/profiles/nex_2006.png',
    'MS-FIBER-B': 'assets/profiles/nex_2005.png',
    'MS-SEC-F': 'assets/profiles/nex_4011.png',
    'MS-SEC-C': 'assets/profiles/nex_4012.png',
    'กล่องเรียบ': 'assets/profiles/alu_mkt_3013.png',
    'กล่องเรียบแนวตั้ง': 'assets/profiles/alu_mkt_3013.png',
    'กล่องเรียบแนวขวางบน': 'assets/profiles/alu_mkt_3013.png',
    'กล่องเรียบแนวขวางล่าง': 'assets/profiles/alu_mkt_3013.png',
    'เสาวงกบ (กล่องเรียบ)': 'assets/profiles/alu_mkt_3013.png',
    'เสาวงกบ (กล่องกุญแจ/กล่องเรียบ)': 'assets/profiles/alu_mkt_3013.png',
    'ขวางวงกบบน': 'assets/profiles/alu_mkt_3013.png',
    'ธรณีสวิง (วงกบล่าง)': 'assets/profiles/alu_mkt_3067.png',
    'รางแขวนบน (กล่องรางแขวน)': 'assets/profiles/alu_mkt_3060.png',
  };

  static const Map<String, String> _marketHardwareOverrides = {
    'MKT-SL-RLR': 'assets/hardware/mkt_sl_rlr.jpg',
    'MKT-SL-LCK': 'assets/hardware/mkt_sl_lck.jpg',
    'MKT-SL-KEY': 'assets/hardware/mkt_sl_key.jpg',
    'MKT-SL-KEY2': 'assets/hardware/mkt_sl_key2.jpg',
    'MKT-SL-DMY': 'assets/hardware/mkt_sl_dmy.jpg',
    'MKT-SL-DMY0': 'assets/hardware/mkt_sl_dmy0.jpg',
    'MKT-SL-BMP': 'assets/hardware/mkt_sl_bmp.jpg',
    'MKT-SL-BMP-SQ': 'assets/hardware/mkt_sl_bmp_sq.jpg',
    'MKT-SL-ILK': 'assets/hardware/mkt_sl_ilk.jpg',
    'MKT-UN-HNG': 'assets/hardware/mkt_un_hng.jpg',
    'MKT-UN-HDL': 'assets/hardware/mkt_un_hdl_l.jpg',
    'MKT-UN-HDL-R': 'assets/hardware/mkt_un_hdl_r.jpg',
    'MKT-SW-CLS': 'assets/hardware/mkt_sw_cls.jpg',
    'MKT-SW-BLT': 'assets/hardware/mkt_sw_blt.jpg',
    'MKT-SW-LCK': 'assets/hardware/mkt_hg_lck.jpg',
    'MKT-SW-HDL': 'assets/hardware/mkt_sw_hdl.jpg',
    'MKT-HG-RLR': 'assets/hardware/mkt_hg_rlr.jpg',
    'MKT-HG-GID': 'assets/hardware/mkt_hg_gid.jpg',
    'MKT-HG-LCK': 'assets/hardware/mkt_hg_lck.jpg',
    'MKT-RUB-01': 'assets/hardware/mkt_rub_01.jpg',
    'MKT-RUB-02': 'assets/hardware/mkt_rub_02.jpg',
    'MKT-RUB-04': 'assets/hardware/mkt_rub_04.jpg',
    'MKT-RUB-05': 'assets/hardware/mkt_rub_05.jpg',
    'MKT-RUB-06': 'assets/hardware/mkt_rub_06.jpg',
    'MKT-RUB-07': 'assets/hardware/mkt_rub_07.jpg',
    'MKT-RUB-10': 'assets/hardware/mkt_rub_10.jpg',
    'MKT-LOUV-SET': 'assets/profiles/alu_io_0208.png',
    'AUTO-OP-1': 'assets/hardware/auto_op.jpg',
    'AUTO-OP-2': 'assets/hardware/auto_op.jpg',
    'AUTO-SNS': 'assets/hardware/auto_sns.jpg',
    'AUTO-CLMP': 'assets/hardware/auto_clmp.jpg',
    'AUTO-GUIDE': 'assets/hardware/mkt_hg_gid.jpg',
    'GEN-SIL-01': 'assets/hardware/gen_sil_01.jpg',
  };

  static final RegExp _thaiCharRegex = RegExp(r'[ก-๙]');

  static const Set<String> _alumetNexSharedCodes = {
    '030038',
    '4011',
    '4012',
    '4016',
    '2006',
    '4017',
    '2005',
    '030065',
    '010129',
    'A30274',
    'A10261',
    '010009',
    '010010',
    '2044',
    '310004',
    'AG659',
    '434',
  };

  static const Set<String> _alumetMarketCatalogCodes = {
    // Sliding System (35 new codes)
    '259', '4001', '4002', '4003', '4010', '4394', '4484', '4800', '4799',
    '4112', '4869', '4870', '4871', '4872', '4004', '4005', '4006', '020070',
    '020071', '020072', '14008', '14009', '14010', '020043', '020052', '13001',
    '4013', '4014', '4015', '4018', '020234', '14003', '14004', '14005',
    '14007',
    // Casement & Awning System (14 new codes)
    '2001', '5080', '5076', '5005', 'AL261', '5025', 'AL262', '030131',
    '030064', '5008', '5009', '5499', '9296', '9295',
    // Shop Front & Fixed Glazing (46 new codes)
    '3012', '3013', '3014', '3015', '3016', '3017', '3018', '3019', '3058',
    '3063', '3064', '3116', '3001', '3002', '3003', '3004', '3005', '3006',
    '3067', '3026', '3027', '3020', '3030', '3031', '3032', '020292', '020291',
    '3325', '3047', '3062', 'A10260', 'A10259', 'A10258', 'A10262', '010040',
    '010041', '010042', '010043', '010127', '010126', '010125', '010128',
    '3344', '3060', '3061', '4024',
    // Open Door System (14 new codes)
    '2003', '3097', '3174', '010076', '3185', '3092', '3094', '3096', '3093',
    '010013', '020143', '3095', '3545', '3546',
  };

  static const List<String> _knownProfileBrands = [
    'ALUMET',
    'MARKET',
    'ORM',
    'SCHIMMER',
    'SMART_PLUS',
    'UAI',
    'FUJI',
    'ALUFRAME',
  ];

  /// Infers the owning official brand for a distinct catalog profile [code]
  /// (e.g. `IS-0101` / `SS-X206` / `SC-X101` / `010009` -> `'ALUMET'`,
  /// `804-01` -> `'ORM'`, `F7982` -> `'FUJI'`), or `null` when unknown.
  String? inferBrandForProfileCode(String code) {
    final clean = code.trim();
    if (clean.isEmpty) return null;
    for (final b in _knownProfileBrands) {
      if (_codeMatchesBrand(clean, b)) return b;
    }
    return null;
  }

  bool _codeMatchesBrand(String cleanCode, String? brandKey) {
    final upper = cleanCode.toUpperCase();
    if (upper.startsWith('MS-')) return true;
    if (brandKey == null || brandKey.isEmpty) return true;
    switch (brandKey) {
      case 'MARKET':
        return _thaiCharRegex.hasMatch(cleanCode);
      case 'ORM':
        return cleanCode.startsWith('8');
      case 'SCHIMMER':
        return upper.startsWith('B');
      case 'ALUMET':
        return upper.startsWith('SS-') ||
            upper.startsWith('SC-') ||
            upper.startsWith('SF-') ||
            upper.startsWith('SB-') ||
            upper.startsWith('SO-') ||
            upper.startsWith('IS-') ||
            upper.startsWith('IO-') ||
            upper.startsWith('IC-') ||
            upper.startsWith('IF-') ||
            upper.startsWith('PS-') ||
            upper.startsWith('PC-') ||
            upper.startsWith('PF-') ||
            _alumetNexSharedCodes.contains(upper) ||
            _alumetMarketCatalogCodes.contains(upper);
      case 'SMART_PLUS':
        return cleanCode.startsWith('151') || cleanCode.startsWith('152');
      case 'UAI':
        return upper.startsWith('SLI-') || cleanCode == '27490';
      case 'FUJI':
        return upper.startsWith('F7');
      case 'ALUFRAME':
        return cleanCode.startsWith('156') ||
            cleanCode.startsWith('158') ||
            cleanCode.startsWith('159') ||
            cleanCode.startsWith('160') ||
            cleanCode.startsWith('164') ||
            cleanCode == '42029' ||
            upper.startsWith('A1-') ||
            upper.startsWith('A2-') ||
            upper.startsWith('A3-') ||
            upper.startsWith('A4-') ||
            upper.startsWith('A5-') ||
            upper.startsWith('A6-') ||
            upper.startsWith('S1-');
      default:
        return false;
    }
  }

  String? _toAsset(String? file) {
    if (file == null || file.isEmpty) return null;
    if (file.startsWith('data:image/')) return file;
    if (file.startsWith('/assets/')) return file.substring(1);
    if (file.startsWith('assets/')) return file;
    if (file.contains('/') || file.contains('\\')) return file;
    return '$_assetPrefix$file';
  }

  String? get glassAsset => _toAsset(_glassFile);

  String? resolveCategoryAsset(String categoryId) =>
      _toAsset(_categories[categoryId] ?? _defaultCategoryLogos[categoryId]);

  String? resolveBrandAsset(String brandId) => _toAsset(
      _userBrandImages[brandId] ?? _brands[brandId] ?? _defaultBrandLogos[brandId]);

  static final RegExp _alumetMatrixPatternRe = RegExp(
    r'^(?:c2_alu|c2_nex_win|c2_nex|c3_alu)_(case|awn|fix)_([1-5])_(plain|top|bot|tb)_card$',
  );

  /// Maps all ALUMET 6-album extended pattern IDs (Smart X, NEX, Iconiq, Folding)
  /// cleanly to the optimized official elevation PNGs in `assets/profiles/`.
  static String? _resolveAlumetPatternAsset(String patternId) {
    final m = _alumetMatrixPatternRe.firstMatch(patternId);
    if (m != null) {
      final fam = m.group(1)!;
      final n = m.group(2)!;
      final mode = m.group(3)!;
      final suffix = mode == 'plain' ? '' : '_$mode';
      return 'assets/profiles/alumet_pat_${fam}_$n$suffix.png';
    }

    // Folding Album #6 upgrades (including newly added 5-5-0 and 8-4-4)
    const foldingMap = {
      'fold_alu_3_3_0': 'assets/profiles/alumet_pat_fold_3_3_0.png',
      'fold_alu_3_2_1': 'assets/profiles/alumet_pat_fold_3_2_1.png',
      'fold_alu_4_2_2': 'assets/profiles/alumet_pat_fold_4_2_2.png',
      'fold_alu_4_3_1': 'assets/profiles/alumet_pat_fold_4_3_1.png',
      'fold_alu_5_5_0': 'assets/profiles/alumet_pat_fold_5_5_0.png',
      'fold_alu_6_5_1': 'assets/profiles/alumet_pat_fold_6_5_1.png',
      'fold_alu_6_3_3': 'assets/profiles/alumet_pat_fold_6_3_3.png',
      'fold_alu_8_4_4': 'assets/profiles/alumet_pat_fold_8_4_4.png',
    };
    if (foldingMap.containsKey(patternId)) return foldingMap[patternId];

    // ICONIQ-only Swing Door Album #5 (all 11 diagrams)
    const iconiqDoorMap = {
      'c3_alu_d1_card': 'assets/profiles/alumet_pat_door_1_glass.png',
      'c3_alu_d1_louver_card': 'assets/profiles/alumet_pat_door_1_louver.png',
      'c3_alu_d1_louver_frame_card':
          'assets/profiles/alumet_pat_door_1_louver_frame.png',
      'c3_alu_d1_side1_card': 'assets/profiles/alumet_pat_door_1_side1.png',
      'c3_alu_d2_card': 'assets/profiles/alumet_pat_door_2_glass.png',
      'c3_alu_d2_louver_card': 'assets/profiles/alumet_pat_door_2_louver.png',
      'c3_alu_d2_louver_frame_card':
          'assets/profiles/alumet_pat_door_2_louver_frame.png',
      'c3_alu_d2_top_card': 'assets/profiles/alumet_pat_door_2_top.png',
      'c3_alu_d2_arch_card': 'assets/profiles/alumet_pat_door_2_arch.png',
      'c3_alu_d2_louver_side2_glass_card':
          'assets/profiles/alumet_pat_door_2_louver_side2_glass.png',
      'c3_alu_d2_louver_side2_louver_card':
          'assets/profiles/alumet_pat_door_2_louver_side2_louver.png',
    };
    if (iconiqDoorMap.containsKey(patternId)) return iconiqDoorMap[patternId];

    // Existing Smart X & Iconiq window cards upgraded with clean ALUMET elevations
    const existingWindowMap = {
      'c2_alu_win1_card': 'assets/profiles/alumet_pat_case_1.png',
      'c2_alu_win3_card': 'assets/profiles/alumet_pat_case_2_top.png',
      'c2_alu_win4_card': 'assets/profiles/alumet_pat_awn_1.png',
      'c2_alu_win5_card': 'assets/profiles/alumet_pat_awn_1_top.png',
      'c2_alu_win6_card': 'assets/profiles/alumet_pat_awn_2.png',
      'c2_alu_win7_card': 'assets/profiles/alumet_pat_awn_2_top.png',
      'c3_alu_case1_card': 'assets/profiles/alumet_pat_case_1.png',
      'c3_alu_case2_card': 'assets/profiles/alumet_pat_case_2.png',
      'c3_alu_awn1_card': 'assets/profiles/alumet_pat_awn_1.png',
      'c3_alu_awn1_bot_card': 'assets/profiles/alumet_pat_awn_1_bot.png',
    };
    if (existingWindowMap.containsKey(patternId)) {
      return existingWindowMap[patternId];
    }

    // Sliding & Combo Album #1 across Smart X, NEX, and Iconiq
    if (patternId.startsWith('c2_alu_') ||
        patternId.startsWith('c2_nex_') ||
        patternId.startsWith('c3_alu_')) {
      if (patternId.endsWith('_s3_1f2s_card')) {
        return 'assets/profiles/alumet_pat_s3_1f2s.png';
      }
      if (patternId.endsWith('_s2_top2_card')) {
        return 'assets/profiles/alumet_pat_s2_top2.png';
      }
      if (patternId.endsWith('_s3_top_card')) {
        return 'assets/profiles/alumet_pat_s4_top4.png';
      }
      if (patternId.endsWith('_s4_top_card') ||
          patternId.endsWith('_s4_top4_card') ||
          patternId.endsWith('_s4_ctr_top_card')) {
        return 'assets/profiles/alumet_pat_s4_top4.png';
      }
      if (patternId.endsWith('_s4_arch_card')) {
        return 'assets/profiles/alumet_pat_s4_arch.png';
      }
      if (patternId.endsWith('_s3_1f2s_tb_asym_card')) {
        return 'assets/profiles/alumet_pat_s3_1f2s_tb_asym.png';
      }
      if (patternId.endsWith('_s3_1f2s_tb_card')) {
        return 'assets/profiles/alumet_pat_s3_1f2s_tb.png';
      }
      if (patternId.endsWith('_combo_c2_f3_card')) {
        return 'assets/profiles/alumet_pat_combo_c2_f3.png';
      }
      if (patternId.endsWith('_combo_c2_f3_bot_card')) {
        return 'assets/profiles/alumet_pat_combo_c2_f3_bot.png';
      }
      if (patternId == 'c2_alu_s2_card' || patternId == 'c3_alu_s2_card') {
        return 'assets/profiles/alumet_pat_s2.png';
      }
      if (patternId == 'c2_alu_s2_top_card' ||
          patternId == 'c3_alu_s2_top_card') {
        return 'assets/profiles/alumet_pat_s2_top1.png';
      }
      if (patternId == 'c2_alu_s3_card' || patternId == 'c3_alu_s3_card') {
        return 'assets/profiles/alumet_pat_s3_all.png';
      }
      if (patternId == 'c2_alu_s4_card' ||
          patternId == 'c3_alu_s4_ctr_card') {
        return 'assets/profiles/alumet_pat_s4.png';
      }
    }

    return null;
  }

  static final RegExp _cat5ShowerRe = RegExp(r'^c5_(?:vvp|rp)_shw_(\d{2})$');
  static final RegExp _cat5FramelessRe = RegExp(r'^c5_(?:vvp|rp)_fl_(\d{2})$');

  static String? _resolveCat5PatternAsset(String patternId) {
    final mShw = _cat5ShowerRe.firstMatch(patternId);
    if (mShw != null) {
      return 'assets/profiles/shower_${mShw.group(1)!}.png';
    }
    final mFl = _cat5FramelessRe.firstMatch(patternId);
    if (mFl != null) {
      return 'assets/profiles/frameless_${mFl.group(1)!}.png';
    }
    return null;
  }

  /// Resolves the official photographed color swatch thumbnail for any of the
  /// 27 ALUMET 2026 color codes (strictly ALUMET only — returns null for
  /// generic/other-brand colors).
  static String? resolveAlumetColorSwatch(String colorName) {
    final c = colorName.trim();
    if (c.isEmpty) return null;
    final lower = c.toLowerCase();
    if (lower.contains('mill') || lower.contains('ตัวดิบ')) {
      return 'assets/colors/alumet_mill.png';
    }
    if (lower.contains('e&a') || lower == 'ชุบขาว (e&a)') {
      return 'assets/colors/alumet_ea.png';
    }
    const codeSlugs = <String, String>{
      '502': '502',
      '504': '504',
      '510': '510',
      '512': '512',
      '514': '514',
      '518': '518',
      '8515': '8515',
      '8802': '8802',
      '8815': '8815',
      '8816': '8816',
      '8819': '8819',
      '8820': '8820',
      '8823': '8823',
      '8825': '8825',
      '8849': '8849',
      '8859': '8859',
      '8911': '8911',
      '8919': '8919',
      '15622': '15622',
      '15656': '15656',
      '15659': '15659',
      '23005': '23005',
      '23007': '23007',
      '59010': '59010',
      '59011': '59011',
    };
    final m = RegExp(r'\((\d{3,5})\)').firstMatch(c);
    if (m != null) {
      final slug = codeSlugs[m.group(1)!];
      if (slug != null) return 'assets/colors/alumet_$slug.png';
    }
    return null;
  }

  static final RegExp _aluFoldingRe = RegExp(r'^fold_alu_(\d+)_(\d+)_(\d+)$');
  static final RegExp _fujiFoldingRe =
      RegExp(r'^fold_fuji_(?:std|u)_(\d+)_(\d+)_(\d+)$');
  static final RegExp _ormFoldingRe =
      RegExp(r'^fold_(?:orm90|orm101)_(\d+)-(\d+)-(\d+)$');
  static final RegExp _spFoldingRe = RegExp(r'^fold_sp_(\d+)-(\d+)-(\d+)$');

  static String? _resolveExtendedBuiltInPatternFallback(String patternId) {
    const directFallbacks = <String, String>{
      'c2_orm_case1_top_card': 'assets/profiles/orm_pat_case_1_top.png',
      'c2_sp_case1_top_card': 'assets/profiles/sp_pat_case_1_top.png',
      'c3_sp_win1_top_card': 'assets/profiles/sp_pat_case_1_top.png',
      'c3_sp_win2_top_card': 'assets/profiles/sp_pat_case_2_top.png',
      'c2_sp_awn1_top_card': 'assets/profiles/sp_pat_awn_1_top.png',
      'c2_uai_s6_card': 'assets/profiles/uai_pat_s6.png',
      'c3_fuji_s2_1s1f_card': 'assets/profiles/fuji_pat_s2_1s1f.png',
      'c3_sp_90_s2_top_card': 'assets/profiles/sp_pat_s2_top.png',
      'c3_sp_90_s3_top_card': 'assets/profiles/sp_pat_s3_top.png',
      'c3_sp_90_s4_top_card': 'assets/profiles/sp_pat_s4_top.png',
      'c3_alu_s4_1w_card': 'assets/profiles/alumet_pat_s4_1w.png',
      'c3_alu_s4_1w_top_card': 'assets/profiles/alumet_pat_s4_1w_top.png',
      'c2_alu_corner22_card': 'assets/profiles/alumet_pat_corner_22.png',
      'c2_alu_corner23_card': 'assets/profiles/alumet_pat_corner_23.png',
      'c2_alu_corner32_card': 'assets/profiles/alumet_pat_corner_32.png',
      'c2_alu_corner33_card': 'assets/profiles/alumet_pat_corner_33.png',
      'fold_sp_corner_1': 'assets/profiles/sp_pat_corner_22.png',
      'fold_sp_corner_2': 'assets/profiles/sp_pat_corner_33.png',
      'c4_sch_3_1l2r_card': 'assets/profiles/sch_pat_fold_3_1_2.png',
    };
    if (directFallbacks.containsKey(patternId)) {
      return directFallbacks[patternId];
    }

    final ma = _aluFoldingRe.firstMatch(patternId);
    if (ma != null) {
      return 'assets/profiles/alumet_pat_fold_${ma.group(1)!}_${ma.group(2)!}_${ma.group(3)!}.png';
    }
    final mf = _fujiFoldingRe.firstMatch(patternId);
    if (mf != null) {
      return 'assets/profiles/fuji_pat_fold_${mf.group(1)!}_${mf.group(2)!}_${mf.group(3)!}.png';
    }
    final mo = _ormFoldingRe.firstMatch(patternId);
    if (mo != null) {
      return 'assets/profiles/orm_pat_fold_${mo.group(1)!}_${mo.group(2)!}_${mo.group(3)!}.png';
    }
    final ms = _spFoldingRe.firstMatch(patternId);
    if (ms != null) {
      return 'assets/profiles/sp_pat_fold_${ms.group(1)!}_${ms.group(2)!}_${ms.group(3)!}.png';
    }
    return null;
  }

  String? resolveDefaultPatternAsset(String patternId) => _toAsset(
      _userPatternImages[patternId] ??
          _customPatternOverrides[patternId] ??
          _resolveCat5PatternAsset(patternId) ??
          _resolveAlumetPatternAsset(patternId) ??
          _patterns[patternId] ??
          _resolveExtendedBuiltInPatternFallback(patternId));

  String? resolvePatternAsset(String patternId) {
    final userOv = resolveUserPatternOverride(patternId);
    if (userOv != null && userOv.isNotEmpty) return userOv;
    return resolveDefaultPatternAsset(patternId);
  }

  /// Resolves verified 1:1 profile CAD cross-sections for [code] + [brandKey],
  /// with automatic cross-brand fallback when a distinct catalog profile code
  /// (e.g. ALUMET `IS-0101` / `SS-X206` / `SC-X101` / `010009`) is used inside
  /// another brand's formula (e.g. `MARKET` or `VVP`), plus any user-uploaded
  /// custom profile cross-section for that brand+code.
  String? resolveProfileAsset({
    required String code,
    String name = '',
    String? brandKey,
  }) {
    final cleanRaw = code.trim();
    if (cleanRaw.isEmpty) return null;

    final candidates = cleanRaw.contains('/')
        ? <String>[
            cleanRaw,
            ...cleanRaw
                .split('/')
                .map((p) => p.trim())
                .where((p) => p.isNotEmpty),
          ]
        : <String>[cleanRaw];

    for (final clean in candidates) {
      final upper = clean.toUpperCase();

      if (brandKey != null && brandKey.isNotEmpty) {
        final bUpper = brandKey.trim().toUpperCase();
        final userImg = _userProfileImages['$bUpper|$clean'] ??
            _userProfileImages['$bUpper|$upper'];
        if (userImg != null) return _toAsset(userImg);
      }

      final inferredBrand = inferBrandForProfileCode(clean);
      if (inferredBrand != null) {
        final userImg = _userProfileImages['$inferredBrand|$clean'] ??
            _userProfileImages['$inferredBrand|$upper'];
        if (userImg != null) return _toAsset(userImg);
      }

      final matchesRequested = _codeMatchesBrand(clean, brandKey);
      if (!matchesRequested && inferredBrand == null) continue;

      final custom =
          _customProfileOverrides[clean] ?? _customProfileOverrides[upper];
      if (custom != null) return _toAsset(custom);

      final direct = _profiles[clean] ?? _profiles[upper];
      if (direct != null) return _toAsset(direct);
    }

    return null;
  }

  String? resolveHardwareAsset({required String code, String name = ''}) {
    final userOv = resolveUserHardwareOverride(code: code, name: name);
    if (userOv != null && userOv.isNotEmpty) return userOv;
    return resolveDefaultHardwareAsset(code: code, name: name);
  }

  String? resolveDefaultHardwareAsset({
    required String code,
    String name = '',
  }) {
    final rawClean = code.trim();
    final strippedClean = rawClean.replaceFirst(
      RegExp(r'-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$', caseSensitive: false),
      '',
    );
    for (final clean in <String>[
      rawClean,
      if (strippedClean != rawClean) strippedClean,
    ]) {
      if (clean.isEmpty) continue;
      final upper = clean.toUpperCase();
      if (upper == 'MKT-SL-BMP' && name.contains('เหลี่ยม')) {
        return 'assets/hardware/mkt_sl_bmp_sq.jpg';
      }
      if (upper == 'MKT-UN-HDL' && name.contains('ขวา')) {
        return 'assets/hardware/mkt_un_hdl_r.jpg';
      }
      final mktOv = _marketHardwareOverrides[upper];
      if (mktOv != null) return _toAsset(mktOv);
      final catImg = _catalogHardwareImages[clean] ??
          _catalogHardwareImages[upper];
      if (catImg != null) return _toAsset(catImg);
      final direct = _hardwareCodes[clean] ?? _hardwareCodes[upper];
      if (direct != null) return _toAsset(direct);
    }
    final clean = strippedClean;

    final hay = '$clean $name'.toLowerCase();
    if (hay.contains('มือจับฝังล็อก+กุญแจ') ||
        hay.contains('มือจับฝังบานแขวน')) {
      return 'assets/hardware/alu_akl_mtsl025.jpg';
    }
    if (hay.contains('มือจับฝังล็อก') || hay.contains('มือจับฝังดัมมี่')) {
      return 'assets/hardware/alu_akl_mtsl028.jpg';
    }
    if (hay.contains('มือจับบานสวิง')) {
      return 'assets/hardware/vvp_vvp_h600.jpg';
    }
    if (hay.contains('โช้คบานสวิง') || hay.contains('โช๊คบานสวิง')) {
      return 'assets/alupro/ffc37936.jpg';
    }
    if (hay.contains('ชุดกุญแจบานสวิง')) {
      return 'assets/alupro/acfb50ec.jpg';
    }
    if (hay.contains('ตัวหนีบแขวนกระจก')) {
      return 'assets/hardware/auto_clmp.jpg';
    }
    if (hay.contains('ไกด์ประคองล่าง') || hay.contains('ตัวประคองพื้น')) {
      return 'assets/hardware/mkt_hg_gid.jpg';
    }
    if (hay.contains('ใบเกล็ด') || hay.contains('ลูกฟักอลูมิเนียม')) {
      return 'assets/profiles/alu_io_0208.png';
    }
    if (hay.contains('มอเตอร์ประตูออโต้')) {
      return 'assets/hardware/auto_op.jpg';
    }
    if (hay.contains('เซนเซอร์เปิดประตู')) {
      return 'assets/hardware/auto_sns.jpg';
    }
    if (hay.contains('ซิลิโคน')) {
      return 'assets/hardware/gen_sil_01.jpg';
    }
    for (final rule in _hardwareKeywords) {
      if (hay.contains(rule.keywordLower)) {
        return _toAsset(rule.file);
      }
    }
    return null;
  }
}
