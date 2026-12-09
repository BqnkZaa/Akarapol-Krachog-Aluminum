import '../models/app_models.dart';
import 'seed_repository.dart';

class CatalogDefinitions {
  CatalogDefinitions._();

  /// Universal 4-type mosquito screen selector injected automatically on every
  /// operable door/window profile across all categories EXCEPT fixed windows
  /// (`บานติดตาย`) and frameless shower systems.
  static const OptionGroupDef universalMosquitoOptionGroup = OptionGroupDef(
    id: 'mosquito',
    title: 'ประเภทมุ้งลวด (เลือกเสริมได้ 4 แบบ)',
    choices: [
      OptionChoice(id: 'none', label: 'ไม่มีมุ้ง'),
      OptionChoice(id: 'fiber', label: 'มุ้งไฟเบอร์'),
      OptionChoice(id: 'pleated', label: 'มุ้งจีบ'),
      OptionChoice(id: 'security', label: 'มุ้งนิรภัย'),
      OptionChoice(id: 'pleated_security', label: 'มุ้งจีบนิรภัย'),
    ],
    defaultValue: 'none',
  );

  /// Returns `true` when [pattern] represents a pure fixed window / transom /
  /// frameless shower system that MUST NOT include mosquito screen options.
  static bool isFixedOnlyPattern(
    PatternCardDef pattern, {
    String? categoryId,
    String? systemId,
  }) {
    if (categoryId == 'cat5_shower') return true;
    final sys = (systemId ?? '').toLowerCase();
    if (sys.contains('fixed') ||
        sys.endsWith('_fix') ||
        sys.contains('_fix_') ||
        sys.contains('autodoor')) {
      return true;
    }
    final pid = pattern.id.toLowerCase();
    if (pid.startsWith('c5_') ||
        pid.contains('_fix') ||
        pid.contains('_auto_')) {
      return true;
    }
    final title = pattern.title.toLowerCase();
    final hasOperableWord = title.contains('เลื่อน') ||
        title.contains('เปิด') ||
        title.contains('กระทุ้ง') ||
        title.contains('เฟี้ยม') ||
        title.contains('สวิง') ||
        title.contains('รางแขวน') ||
        title.contains('ชุดผสม');
    if (!hasOperableWord &&
        (title.contains('ติดตาย') ||
            title.contains('ช่องแสงเดี่ยว') ||
            title.contains('ช่องแสงแบ่ง') ||
            title.contains('บานฟิก') ||
            title.contains('fixed'))) {
      return true;
    }
    return false;
  }

  /// Returns the effective list of [OptionGroupDef]s for [pattern],
  /// automatically appending [universalMosquitoOptionGroup] to every operable
  /// profile (except fixed windows & shower systems).
  static List<OptionGroupDef> effectiveOptionGroupsFor(
    PatternCardDef pattern, {
    String? categoryId,
    String? systemId,
  }) {
    if (isFixedOnlyPattern(
      pattern,
      categoryId: categoryId,
      systemId: systemId,
    )) {
      return pattern.optionGroups;
    }
    if (pattern.optionGroups.any((g) => g.id == 'mosquito')) {
      return pattern.optionGroups;
    }
    return [...pattern.optionGroups, universalMosquitoOptionGroup];
  }

  /// Looks up a [PatternCardDef] and its full catalog ancestry by [patternId],
  /// searching both built-in catalogs and user-defined Custom Studio systems.
  static ({
    CategoryDef category,
    BrandDef? brand,
    SubSystemDef? system,
    PatternCardDef pattern,
  })? findPatternById(
    String patternId, [
    List<CustomProfileSystem>? customOverride,
  ]) {
    final cats = mergedCategories(customOverride);
    for (final cat in cats) {
      for (final sys in cat.directSystems) {
        for (final pat in sys.patterns) {
          if (pat.id == patternId) {
            return (category: cat, brand: null, system: sys, pattern: pat);
          }
        }
        for (final tab in sys.subTabs) {
          for (final pat in tab.patterns) {
            if (pat.id == patternId) {
              return (category: cat, brand: null, system: tab, pattern: pat);
            }
          }
        }
      }
      for (final br in cat.brands) {
        for (final pat in br.directPatterns) {
          if (pat.id == patternId) {
            return (category: cat, brand: br, system: null, pattern: pat);
          }
        }
        for (final sys in br.systems) {
          for (final pat in sys.patterns) {
            if (pat.id == patternId) {
              return (category: cat, brand: br, system: sys, pattern: pat);
            }
          }
          for (final tab in sys.subTabs) {
            for (final pat in tab.patterns) {
              if (pat.id == patternId) {
                return (category: cat, brand: br, system: tab, pattern: pat);
              }
            }
          }
        }
      }
    }
    return null;
  }

  static int _matchSubSystemIndex(
    List<SubSystemDef> systems,
    String sysTitle,
  ) {
    final lowerTitle = sysTitle.trim().toLowerCase();
    final exactIdx = systems.indexWhere(
      (s) => s.title.trim().toLowerCase() == lowerTitle,
    );
    if (exactIdx >= 0) return exactIdx;
    return systems.indexWhere(
      (s) => s.subTabs.any(
        (t) =>
            t.title.trim().toLowerCase() == lowerTitle ||
            '${s.title.trim()} (${t.title.trim()})'.toLowerCase() == lowerTitle,
      ),
    );
  }

  static SubSystemDef _appendCustomPatternToSubSystem(
    SubSystemDef existing,
    PatternCardDef pat,
  ) {
    if (existing.subTabs.isEmpty) {
      return SubSystemDef(
        id: existing.id,
        title: existing.title,
        subtitle: existing.subtitle,
        enabled: true,
        patterns: [...existing.patterns, pat],
      );
    }
    final customTabId = '${existing.id}_custom';
    final nextSubTabs = List<SubSystemDef>.from(existing.subTabs);
    final customTabIdx = nextSubTabs.indexWhere((t) => t.id == customTabId);
    if (customTabIdx >= 0) {
      final cur = nextSubTabs[customTabIdx];
      final nextPatterns = [...cur.patterns, pat];
      nextSubTabs[customTabIdx] = SubSystemDef(
        id: cur.id,
        title: 'แบบกำหนดเอง (${nextPatterns.length})',
        subtitle: cur.subtitle,
        enabled: true,
        patterns: nextPatterns,
      );
    } else {
      nextSubTabs.add(
        SubSystemDef(
          id: customTabId,
          title: 'แบบกำหนดเอง (1)',
          subtitle: 'ชุดโปรไฟล์ที่เพิ่มเอง',
          enabled: true,
          patterns: [pat],
        ),
      );
    }
    return SubSystemDef(
      id: existing.id,
      title: existing.title,
      subtitle: existing.subtitle,
      enabled: true,
      patterns: existing.patterns,
      subTabs: nextSubTabs,
    );
  }

  /// Normalizes unknown/legacy `'custom'`/empty category IDs to `'cat2_pattana'`
  /// so synced custom profile systems always appear in the Calculator catalog.
  static String normalizeCategoryId(String? rawId) {
    final cleaned = (rawId ?? '').trim();
    if (cleaned.isNotEmpty && categories.any((c) => c.id == cleaned)) {
      return cleaned;
    }
    return 'cat2_pattana';
  }

  /// Merges built-in categories with any user-created [CustomProfileSystem]s.
  static List<CategoryDef> mergedCategories([
    List<CustomProfileSystem>? customOverride,
  ]) {
    final customs = customOverride ?? SeedRepository.instance.customSystems;
    if (customs.isEmpty) return categories;

    return categories.map((cat) {
      final forCat =
          customs.where((c) => normalizeCategoryId(c.categoryId) == cat.id).toList();
      if (forCat.isEmpty) return cat;

      // Category 1 uses directSystems (no brand layer)
      if (cat.directSystems.isNotEmpty && cat.brands.isEmpty) {
        final nextSystems = List<SubSystemDef>.from(cat.directSystems);
        for (final cs in forCat) {
          final pat = cs.toPatternCardDef();
          final sysTitle = cs.systemTitle.trim().isEmpty
              ? 'ชุดตลาดเพิ่มเติม'
              : cs.systemTitle.trim();
          final idx = _matchSubSystemIndex(nextSystems, sysTitle);
          if (idx >= 0) {
            nextSystems[idx] = _appendCustomPatternToSubSystem(
              nextSystems[idx],
              pat,
            );
          } else {
            nextSystems.add(
              SubSystemDef(
                id: 'cust_sys_${cs.id}',
                title: sysTitle,
                subtitle: cs.brandTitle.isNotEmpty
                    ? cs.brandTitle
                    : 'ชุดโปรไฟล์ที่เพิ่มเอง',
                patterns: [pat],
              ),
            );
          }
        }
        return CategoryDef(
          id: cat.id,
          title: cat.title,
          subtitle: cat.subtitle,
          enabled: true,
          directSystems: nextSystems,
        );
      }

      // Categories 2–5 use brands
      final nextBrands = List<BrandDef>.from(cat.brands);
      for (final cs in forCat) {
        final pat = cs.toPatternCardDef();
        final bIdx = nextBrands.indexWhere(
          (b) =>
              b.id == cs.brandId ||
              b.title.toLowerCase() == cs.brandTitle.trim().toLowerCase(),
        );
        final sysTitle = cs.systemTitle.trim().isEmpty
            ? 'ชุดระบบโปรไฟล์'
            : cs.systemTitle.trim();

        if (bIdx >= 0) {
          final existingB = nextBrands[bIdx];
          if (existingB.directPatterns.isNotEmpty && existingB.systems.isEmpty) {
            nextBrands[bIdx] = BrandDef(
              id: existingB.id,
              title: existingB.title,
              subtitle: existingB.subtitle,
              priceBrandKey: existingB.priceBrandKey,
              enabled: true,
              directPatterns: [...existingB.directPatterns, pat],
            );
          } else {
            final nextSys = List<SubSystemDef>.from(existingB.systems);
            final sIdx = _matchSubSystemIndex(nextSys, sysTitle);
            if (sIdx >= 0) {
              nextSys[sIdx] = _appendCustomPatternToSubSystem(
                nextSys[sIdx],
                pat,
              );
            } else {
              nextSys.add(
                SubSystemDef(
                  id: 'cust_sub_${cs.id}',
                  title: sysTitle,
                  subtitle: 'ชุดโปรไฟล์ที่เพิ่มเอง',
                  patterns: [pat],
                ),
              );
            }
            nextBrands[bIdx] = BrandDef(
              id: existingB.id,
              title: existingB.title,
              subtitle: existingB.subtitle,
              priceBrandKey: existingB.priceBrandKey,
              enabled: true,
              systems: nextSys,
            );
          }
        } else {
          nextBrands.add(
            BrandDef(
              id: cs.brandId,
              title: cs.brandTitle.trim(),
              subtitle: sysTitle,
              priceBrandKey: cs.priceBrandKey.trim().toUpperCase(),
              enabled: true,
              systems: [
                SubSystemDef(
                  id: 'cust_sub_${cs.id}',
                  title: sysTitle,
                  subtitle: 'ชุดโปรไฟล์ที่เพิ่มเอง',
                  patterns: [pat],
                ),
              ],
            ),
          );
        }
      }

      return CategoryDef(
        id: cat.id,
        title: cat.title,
        subtitle: cat.subtitle,
        enabled: true,
        brands: nextBrands,
      );
    }).toList();
  }

  // ===========================================================================
  // Reusable Option Groups (Verbatim Thai Labels from Toolkit v0.1.7)
  // ===========================================================================
  static const List<OptionGroupDef> marketSlidingOptions = [
    OptionGroupDef(
      id: 'usage_type',
      title: 'ประเภทงาน',
      choices: [
        OptionChoice(
            id: 'window',
            label: 'หน้าต่าง',
            subtitle: 'ใช้สูตรมาตรฐานตามประเภทงาน'),
        OptionChoice(
            id: 'door',
            label: 'ประตู',
            subtitle: 'ใช้สูตรมาตรฐานตามประเภทงาน'),
        OptionChoice(
            id: 'ext_door',
            label: 'ประตูภายนอก',
            subtitle: 'แทนมือจับล็อกธรรมดา 1 ชุดด้วยรุ่นมีกุญแจ'),
      ],
      defaultValue: 'window',
    ),
    OptionGroupDef(
      id: 'frame_mode',
      title: 'ระบบเฟรม',
      choices: [
        OptionChoice(
            id: 'plain',
            label: 'เฟรมไม่ติดกล่อง',
            subtitle: 'สูตรเจ้าของโครงการ (พร้อมใช้งาน)'),
        OptionChoice(
            id: 'smooth_box',
            label: 'เฟรมไม่ติดกล่อง + กล่องเรียบ',
            subtitle: 'สูตรเจ้าของโครงการ (พร้อมใช้งาน)'),
        OptionChoice(
            id: 'box_frame',
            label: 'เฟรมติดกล่อง',
            subtitle: 'สูตรเจ้าของโครงการ (พร้อมใช้งาน)'),
      ],
      defaultValue: 'plain',
    ),
    OptionGroupDef(
      id: 'bumper_rubber',
      title: 'ยางกันกระแทก',
      choices: [
        OptionChoice(id: 'round', label: 'ยางกันกระแทกแบบกลม'),
        OptionChoice(id: 'square', label: 'ยางกันกระแทกแบบสี่เหลี่ยม'),
      ],
      defaultValue: 'round',
    ),
  ];

  static const List<OptionGroupDef> alumetSmartXHangingOptions = [
    OptionGroupDef(
      id: 'track_type',
      title: 'ชนิดรางแขวนบน (Pro Smart X)',
      choices: [
        OptionChoice(
          id: 'SS-X116',
          label: 'รางแขวนยึดผนังด้านข้าง · SS-X116 (2.5 มม.)',
          subtitle: 'ติดตั้งหน้าผนังเหนือช่องเปิด + ฝาปิดสกรู iS-0209',
        ),
        OptionChoice(
          id: 'SS-X113',
          label: 'รางแขวนยึดผนังด้านบน/ฝ้า · SS-X113 (2.5 มม.)',
          subtitle: 'ติดตั้งใต้ท้องคาน/ในช่องเปิด',
        ),
      ],
      defaultValue: 'SS-X116',
    ),
    OptionGroupDef(
      id: 'sash_profile',
      title: 'รุ่นกรอบบานเลื่อน',
      choices: [
        OptionChoice(
          id: '45_12',
          label: 'ประกอบบาน 45° · หนา 1.2 มม. (SS-X212)',
        ),
        OptionChoice(
          id: '45_15',
          label: 'ประกอบบาน 45° · หนา 1.5 มม. (SS-X219)',
        ),
        OptionChoice(
          id: '90_12',
          label: 'ประกอบบาน 90° · หนา 1.2 มม. (SS-0138 / SS-X217)',
        ),
        OptionChoice(
          id: '90_15',
          label: 'ประกอบบาน 90° · หนา 1.5 มม. (SS-X209 / SS-X210)',
        ),
      ],
      defaultValue: '45_12',
    ),
    OptionGroupDef(
      id: 'hang_hw',
      title: 'ชุดอุปกรณ์ล้อรางแขวน',
      choices: [
        OptionChoice(
          id: 'soft_close',
          label: 'ชุดล้อรางแขวน + ซอฟท์โค้ท (Soft Close)',
          subtitle: 'เปิด-ปิดนุ่มนวล รับน้ำหนักสูงสุด 120 กก./บาน',
        ),
        OptionChoice(
          id: 'standard',
          label: 'ชุดล้อรางแขวนมาตรฐาน (ไม่มีซอฟท์โค้ท)',
          subtitle: 'รับน้ำหนักสูงสุด 120 กก./บาน',
        ),
      ],
      defaultValue: 'soft_close',
    ),
  ];

  static const List<OptionGroupDef> marketUnionOptions = [
    OptionGroupDef(
      id: 'hinge_size',
      title: 'ขนาดบานพับกระทุ้งยูเนี่ยน',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '4 นิ้ว', label: '4 นิ้ว'),
        OptionChoice(id: '6 นิ้ว', label: '6 นิ้ว'),
        OptionChoice(id: '8 นิ้ว', label: '8 นิ้ว'),
      ],
      defaultValue: '6 นิ้ว',
    ),
    OptionGroupDef(
      id: 'handle_side',
      title: 'ทิศทางมือจับ',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: 'ซ้าย', label: 'ซ้าย'),
        OptionChoice(id: 'ขวา', label: 'ขวา'),
      ],
      defaultValue: 'ซ้าย',
    ),
  ];

  static const List<OptionGroupDef> ormAsianSlidingOptions = [
    OptionGroupDef(
      id: 'usage_type',
      title: 'ประเภทงาน',
      choices: [
        OptionChoice(id: 'door', label: 'ประตู'),
        OptionChoice(id: 'window', label: 'หน้าต่าง'),
      ],
      defaultValue: 'door',
    ),
    OptionGroupDef(
      id: 'stile_size',
      title: 'ขนาดเสา',
      choices: [
        OptionChoice(id: '53', label: '53 มม.'),
        OptionChoice(id: '65', label: '65 มม.'),
        OptionChoice(id: '75', label: '75 มม.'),
      ],
      defaultValue: '53',
    ),
    OptionGroupDef(
      id: 'jamb_size',
      title: 'เฟรมข้าง',
      choices: [
        OptionChoice(id: '20', label: '20 มม.'),
        OptionChoice(id: '30', label: '30 มม.'),
      ],
      defaultValue: '20',
    ),
    OptionGroupDef(
      id: 'sill_type',
      title: 'ธรณีล่าง',
      choices: [
        OptionChoice(id: 'low', label: 'ธรณีต่ำ'),
        OptionChoice(id: 'high', label: 'ธรณีสูง'),
      ],
      defaultValue: 'low',
    ),
  ];

  static const List<OptionGroupDef> ormAsianCasementOptions = [
    OptionGroupDef(
      id: 'open_mode',
      title: 'ประเภทบาน',
      choices: [
        OptionChoice(id: 'awning', label: 'บานกระทุ้ง'),
        OptionChoice(id: 'casement', label: 'บานเปิด'),
      ],
      defaultValue: 'awning',
    ),
    OptionGroupDef(
      id: 'outer_frame',
      title: 'วงกบนอก',
      choices: [
        OptionChoice(id: '803-01', label: '803-01 · 9 ซม.'),
        OptionChoice(id: '802-06', label: '802-06 · 4 นิ้ว'),
      ],
      defaultValue: '803-01',
    ),
    OptionGroupDef(
      id: 'bead_code',
      title: 'ร่องกระจก / คิ้ว',
      choices: [
        OptionChoice(id: '803-04', label: '12.6 mm · 803-04'),
        OptionChoice(id: '803-05', label: '16.9 mm · 803-05'),
      ],
      defaultValue: '803-04',
    ),
    OptionGroupDef(
      id: 'striker_code',
      title: 'จุดรับล็อค',
      choices: [
        OptionChoice(id: 'HD-1100', label: 'HD-1100 · รุ่นเจาะ'),
        OptionChoice(id: 'HD-1101', label: 'HD-1101 · รุ่นสกรู'),
      ],
      defaultValue: 'HD-1100',
    ),
  ];

  static const List<OptionGroupDef> schimmer250Options = [
    OptionGroupDef(
      id: 'glass_thick',
      title: 'ความหนากระจก',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '5', label: 'กระจก 5 มม.'),
        OptionChoice(id: '6', label: 'กระจก 6 มม.'),
      ],
      defaultValue: '5',
    ),
    OptionGroupDef(
      id: 'handle_set',
      title: 'ชุดมือจับ',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(
            id: '00-024', label: '00-024 · มือจับมอร์ทิสล็อกสเตนเลสแบบโค้ง'),
      ],
      defaultValue: '00-024',
    ),
    OptionGroupDef(
      id: 'sash_seal',
      title: 'ซีลกรอบบาน',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '02-031', label: '02-031 · ซีลกรอบบานโฟม'),
      ],
      defaultValue: '02-031',
    ),
  ];

  static const List<OptionGroupDef> schimmer260Options = [
    OptionGroupDef(
      id: 'glass_thick',
      title: 'ความหนากระจก',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '5', label: 'กระจก 5 มม.'),
        OptionChoice(id: '6', label: 'กระจก 6 มม.'),
      ],
      defaultValue: '5',
    ),
    OptionGroupDef(
      id: 'hinge_family',
      title: 'ตระกูลบานพับแขนค้ำ',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '03-001', label: 'บานพับแขนค้ำ 03-001-XX'),
        OptionChoice(id: '03-006', label: 'บานพับแขนค้ำ 03-006-XX'),
      ],
      defaultValue: '03-001',
    ),
    OptionGroupDef(
      id: 'hinge_size',
      title: 'ขนาดบานพับแขนค้ำ',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '08', label: '8 นิ้ว'),
        OptionChoice(id: '10', label: '10 นิ้ว'),
        OptionChoice(id: '12', label: '12 นิ้ว'),
        OptionChoice(id: '14', label: '14 นิ้ว'),
        OptionChoice(id: '16', label: '16 นิ้ว'),
        OptionChoice(id: '18', label: '18 นิ้ว'),
      ],
      defaultValue: '08',
    ),
    OptionGroupDef(
      id: 'handle',
      title: 'มือจับ',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(
            id: '00-017-R · มือจับสี่เหลี่ยม · ขวา',
            label: '00-017-R · มือจับสี่เหลี่ยม · ขวา'),
        OptionChoice(
            id: '00-017-L · มือจับสี่เหลี่ยม · ซ้าย',
            label: '00-017-L · มือจับสี่เหลี่ยม · ซ้าย'),
        OptionChoice(
            id: '00-018-R · มือจับโค้ง · ขวา',
            label: '00-018-R · มือจับโค้ง · ขวา'),
        OptionChoice(
            id: '00-018-L · มือจับโค้ง · ซ้าย',
            label: '00-018-L · มือจับโค้ง · ซ้าย'),
      ],
      defaultValue: '00-017-L · มือจับสี่เหลี่ยม · ซ้าย',
    ),
    OptionGroupDef(
      id: 'drip_tray',
      title: 'ถาดรองน้ำ (ตัวเลือก)',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: 'none', label: 'ไม่ใช้ถาดรองน้ำ'),
        OptionChoice(id: 'B10016', label: 'B10016 · ถาดรองน้ำ 112 มม.'),
        OptionChoice(id: 'B10019', label: 'B10019 · ถาดรองน้ำ 105 มม.'),
        OptionChoice(id: 'B10023', label: 'B10023 · ถาดรองน้ำ 101.6 มม.'),
      ],
      defaultValue: 'none',
    ),
    OptionGroupDef(
      id: 'add_backing_plate',
      title: 'เพิ่มแผ่นรองบานพับแขนค้ำ 03-007-XX',
      controlType: OptionControlType.checkbox,
      choices: [
        OptionChoice(id: 'false', label: 'ไม่เพิ่ม'),
        OptionChoice(id: 'true', label: 'เพิ่มแผ่นรองบานพับแขนค้ำ 03-007-XX'),
      ],
      defaultValue: 'false',
    ),
    OptionGroupDef(
      id: 'add_rivet',
      title: 'เพิ่มรีเวท 4.8 มม. (ตัวเลือก)',
      controlType: OptionControlType.checkbox,
      choices: [
        OptionChoice(id: 'false', label: 'ไม่เพิ่ม'),
        OptionChoice(id: 'true', label: 'เพิ่มรีเวท 4.8 มม. (ตัวเลือก)'),
      ],
      defaultValue: 'false',
    ),
  ];

  static const List<OptionGroupDef> alumetSmartXSlidingOptions = [
    OptionGroupDef(
      id: 'thickness',
      title: 'ความหนาอะลูมิเนียม',
      choices: [
        OptionChoice(id: '1.2', label: '1.2 มม.'),
        OptionChoice(id: '1.5', label: '1.5 มม.'),
      ],
      defaultValue: '1.2',
    ),
    OptionGroupDef(
      id: 'sash_angle',
      title: 'ประเภทกรอบบาน',
      choices: [
        OptionChoice(id: '90', label: 'กรอบบาน 90°'),
        OptionChoice(id: '45', label: 'กรอบบาน 45°'),
      ],
      defaultValue: '90',
    ),
    OptionGroupDef(
      id: 'roller_type',
      title: 'ชนิดล้อกรอบบาน',
      choices: [
        OptionChoice(id: 'cartridge', label: 'ล้อตลับ'),
        OptionChoice(id: 'market', label: 'ล้อตลาด'),
      ],
      defaultValue: 'cartridge',
    ),
    OptionGroupDef(
      id: 'mosquito',
      title: 'ประเภทมุ้งลวด (เลือกเสริมได้ 4 แบบ)',
      choices: [
        OptionChoice(id: 'none', label: 'ไม่มีมุ้ง'),
        OptionChoice(id: 'small_mkt', label: 'มุ้งไฟเบอร์ (ตลาดเล็ก)'),
        OptionChoice(id: 'pleated', label: 'มุ้งจีบ'),
        OptionChoice(id: 'security', label: 'มุ้งนิรภัย'),
        OptionChoice(id: 'pleated_security', label: 'มุ้งจีบนิรภัย'),
      ],
      defaultValue: 'none',
    ),
  ];

  static const List<OptionGroupDef> alumetNexSlidingOptions = [
    OptionGroupDef(
      id: 'nex_series',
      title: 'รุ่นระบบ อลูเม็ท เน็กซ์',
      choices: [
        OptionChoice(
          id: 'nex200',
          label: 'เน็กซ์ 200 (ทั้งระบบ)',
          subtitle: 'เสากุญแจ PS-0206 / PS-0209 · เสาเกี่ยว PS-0208 · เสริมรับล็อก PS-0111',
        ),
        OptionChoice(
          id: 'nex100',
          label: 'เน็กซ์ 100 (วงกบเน็กซ์ + เสามาตรฐาน)',
          subtitle: 'ใช้เสากุญแจ 4011 · เสาเกี่ยว 4012 ร่วมกับวงกบเน็กซ์',
        ),
      ],
      defaultValue: 'nex200',
    ),
    OptionGroupDef(
      id: 'usage_type',
      title: 'ประเภทบาน (ขนาดเสากุญแจ)',
      choices: [
        OptionChoice(id: 'door', label: 'ประตู (เสา 55.5 มม.)'),
        OptionChoice(id: 'window', label: 'หน้าต่าง (เสา 40 มม.)'),
      ],
      defaultValue: 'door',
    ),
    OptionGroupDef(
      id: 'roller_type',
      title: 'ชนิดขวางบน-ล่างและล้อ',
      choices: [
        OptionChoice(id: 'cartridge', label: 'ล้อตลับ (PS-0207 · 51 มม.)'),
        OptionChoice(id: 'market', label: 'ล้อตลาด (PS-0210 · 59.4 มม.)'),
      ],
      defaultValue: 'cartridge',
    ),
    OptionGroupDef(
      id: 'mosquito',
      title: 'ประเภทมุ้งลวด (เลือกเสริมได้ 4 แบบ)',
      choices: [
        OptionChoice(id: 'none', label: 'ไม่มีมุ้ง'),
        OptionChoice(id: 'fiber', label: 'มุ้งไฟเบอร์ (กรอบ 2006 + 4017)'),
        OptionChoice(id: 'pleated', label: 'มุ้งจีบ'),
        OptionChoice(id: 'security', label: 'มุ้งนิรภัย'),
        OptionChoice(id: 'pleated_security', label: 'มุ้งจีบนิรภัย'),
      ],
      defaultValue: 'none',
    ),
  ];

  static const List<OptionGroupDef> alumetNexCasementOptions = [
    OptionGroupDef(
      id: 'lock_system',
      title: 'ระบบล็อก อลูเม็ท เน็กซ์',
      choices: [
        OptionChoice(
          id: 'nex200',
          label: 'เน็กซ์ 200 · มัลติพอยท์ล็อก',
          subtitle: 'เฟรม PC-0104 / PC-0105 · กรอบบาน PC-0204',
        ),
        OptionChoice(
          id: 'nex100',
          label: 'เน็กซ์ 100 · ซิงเกิลล็อก',
          subtitle: 'กล่องก้าน 030065 · กรอบบาน PC-0203',
        ),
      ],
      defaultValue: 'nex200',
    ),
    OptionGroupDef(
      id: 'open_mode',
      title: 'รูปแบบการเปิด',
      choices: [
        OptionChoice(id: 'awning', label: 'บานกระทุ้ง'),
        OptionChoice(id: 'casement', label: 'บานเปิด'),
      ],
      defaultValue: 'awning',
    ),
  ];

  static const List<OptionGroupDef> ormPanoSlidingOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'หน้าตัดกรอบบาน',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '804-20', label: '804-20'),
        OptionChoice(id: '804-15', label: '804-15'),
      ],
      defaultValue: '804-20',
    ),
  ];

  static const List<OptionGroupDef> fujiSlidingOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'กรอบบาน',
      choices: [
        OptionChoice(id: 'F7980', label: 'F7980 · ประตู'),
        OptionChoice(id: 'F7981', label: 'F7981 · หน้าต่าง'),
      ],
      defaultValue: 'F7980',
    ),
    OptionGroupDef(
      id: 'track_mode',
      title: 'ระบบราง',
      choices: [
        OptionChoice(id: '3t', label: 'ระบบ 3 ราง'),
        OptionChoice(id: '2t', label: 'ระบบ 2 ราง'),
      ],
      defaultValue: '3t',
    ),
    OptionGroupDef(
      id: 'mosquito',
      title: 'ประเภทมุ้งลวด (เลือกเสริมได้ 4 แบบ)',
      choices: [
        OptionChoice(id: 'none', label: 'ไม่มีมุ้ง'),
        OptionChoice(id: 'true', label: 'มุ้งไฟเบอร์ (กรอบ F7982)'),
        OptionChoice(id: 'pleated', label: 'มุ้งจีบ'),
        OptionChoice(id: 'security', label: 'มุ้งนิรภัย'),
        OptionChoice(id: 'pleated_security', label: 'มุ้งจีบนิรภัย'),
      ],
      defaultValue: 'none',
    ),
  ];

  static const List<OptionGroupDef> iconiqSlidingOptions = [
    OptionGroupDef(
      id: 'location_type',
      title: 'ตำแหน่งใช้งาน',
      choices: [
        OptionChoice(id: 'ext', label: 'ภายนอก'),
        OptionChoice(id: 'int', label: 'ภายใน'),
      ],
      defaultValue: 'ext',
    ),
    OptionGroupDef(
      id: 'bead_code',
      title: 'คิ้วกระจก',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: 'iS-0202', label: 'iS-0202 · มาตรฐาน'),
        OptionChoice(
            id: 'iS-0204', label: 'iS-0204 · กระจกทางเลือก (ระยะตัดรอยืนยัน)'),
      ],
      defaultValue: 'iS-0202',
    ),
  ];

  static const List<OptionGroupDef> smartPlusEuroSlidingOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'กรอบบานเลื่อน',
      controlType: OptionControlType.dropdown,
      choices: [
        OptionChoice(id: '15146', label: '15146 กรอบบานเลื่อน 70 มม.'),
        OptionChoice(
            id: '15147', label: '15147 กรอบบานเลื่อนเปิดคิ้ว 70 มม.'),
        OptionChoice(id: '15209', label: '15209 กรอบบานเลื่อน 95 มม.'),
      ],
      defaultValue: '15146',
    ),
  ];

  static const List<OptionGroupDef> smartPlusEuroWinOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'ความหนาและรหัสกรอบบาน',
      choices: [
        OptionChoice(id: '15117', label: '1.2 มม. — 15117'),
        OptionChoice(id: '15141', label: '1.5 มม. — 15141'),
      ],
      defaultValue: '15117',
    ),
  ];

  static const List<OptionGroupDef> smartPlusEuroWinTopOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'ความหนาและรหัสกรอบบาน',
      choices: [
        OptionChoice(id: '15117', label: '1.2 มม. — 15117'),
        OptionChoice(id: '15141', label: '1.5 มม. — 15141'),
      ],
      defaultValue: '15117',
    ),
    OptionGroupDef(
      id: 'transom_cols',
      title: 'แบ่งช่องแสงบน',
      choices: [
        OptionChoice(id: '1', label: '1 ช่อง'),
        OptionChoice(id: '2', label: '2 ช่อง'),
        OptionChoice(id: '3', label: '3 ช่อง'),
        OptionChoice(id: '4', label: '4 ช่อง'),
      ],
      defaultValue: '1',
    ),
  ];

  static const List<OptionGroupDef> smartPlusEuroDoorOptions = [
    OptionGroupDef(
      id: 'sash_code',
      title: 'กรอบบานประตู',
      choices: [
        OptionChoice(id: '15141', label: '15141 — กรอบบานกระทุ้ง 80 มิล'),
        OptionChoice(id: '15144', label: '15144 — กรอบบานกระทุ้ง 100 มิล'),
      ],
      defaultValue: '15141',
    ),
  ];

  static const List<OptionGroupDef> aluframeSlidingOptions = [
    OptionGroupDef(
      id: 'stile_width',
      title: 'ขนาดเสากุญแจ',
      choices: [
        OptionChoice(id: '77', label: '77 มม.'),
        OptionChoice(id: '87', label: '87 มม.'),
      ],
      defaultValue: '77',
    ),
  ];

  // ===========================================================================
  // Helper builders for Category 4 (All 136 Active Folding Cards!)
  // ===========================================================================
  static List<PatternCardDef> _buildOrmFoldingCards(
      {required bool is101Mm}) {
    const layouts = [
      [2, 2, 0],
      [3, 2, 1],
      [4, 3, 1],
      [4, 2, 2],
      [5, 4, 1],
      [5, 3, 2],
      [6, 5, 1],
      [6, 4, 2],
      [6, 3, 3],
      [7, 6, 1],
      [7, 5, 2],
      [7, 4, 3],
      [8, 7, 1],
      [8, 6, 2],
      [8, 5, 3],
      [8, 4, 4],
    ];
    final fam = is101Mm ? 'orm101' : 'orm90';
    final sizeLabel = is101Mm ? '101.6 mm' : '90 mm';
    return layouts.map((cfg) {
      final n = cfg[0], l = cfg[1], r = cfg[2];
      final code = '$n-$l-$r';
      return PatternCardDef(
        id: 'fold_${fam}_$code',
        title: 'บานเฟี้ยม $code',
        subtitle: 'เฟรม $sizeLabel · พับซ้าย $l ขวา $r',
        foldingFamily: fam,
        foldingTotalPanels: n,
        foldingLeftPanels: l,
        foldingRightPanels: r,
        optionGroups: const [
          OptionGroupDef(
            id: 'sill_mode',
            title: 'รูปแบบเฟรมล่าง',
            choices: [
              OptionChoice(id: 'std', label: 'เฟรมล่างมาตรฐาน'),
              OptionChoice(id: 'low', label: 'รางธรณีต่ำ'),
            ],
            defaultValue: 'std',
          ),
        ],
      );
    }).toList();
  }

  static List<PatternCardDef> _buildFujiFoldingCards({required bool isUTrack}) {
    const layouts = [
      [2, 2, 0],
      [3, 3, 0],
      [3, 2, 1],
      [4, 4, 0],
      [4, 3, 1],
      [4, 2, 2],
      [5, 5, 0],
      [5, 4, 1],
      [5, 3, 2],
      [6, 6, 0],
      [6, 5, 1],
      [6, 4, 2],
      [6, 3, 3],
      [7, 7, 0],
      [7, 6, 1],
      [7, 5, 2],
      [7, 4, 3],
      [8, 8, 0],
      [8, 7, 1],
      [8, 6, 2],
      [8, 5, 3],
      [8, 4, 4],
      [9, 8, 1],
      [9, 7, 2],
      [9, 6, 3],
      [9, 5, 4],
      [10, 9, 1],
      [10, 8, 2],
      [10, 7, 3],
      [10, 6, 4],
      [10, 5, 5],
      [10, 10, 0],
    ];
    final fam = isUTrack ? 'fuji_u' : 'fuji_std';
    final suffix = isUTrack ? '-u' : '';
    final trackDesc = isUTrack ? 'ราง U (F7932)' : 'รางมาตรฐาน (F7969)';
    return layouts.map((cfg) {
      final n = cfg[0], l = cfg[1], r = cfg[2];
      final code = '$n-$l-$r$suffix';
      return PatternCardDef(
        id: 'fold_${fam}_${n}_${l}_$r',
        title: 'บานเฟี้ยม $code',
        subtitle: '$trackDesc · $n บาน (ซ้าย $l / ขวา $r)',
        foldingFamily: fam,
        foldingTotalPanels: n,
        foldingLeftPanels: l,
        foldingRightPanels: r,
      );
    }).toList();
  }

  static List<PatternCardDef> _buildSmartPlusFoldingCards() {
    const layouts = [
      [2, 2, 0],
      [3, 2, 1],
      [3, 3, 0],
      [4, 3, 1],
      [4, 2, 2],
      [4, 4, 0],
      [5, 4, 1],
      [5, 3, 2],
      [5, 5, 0],
      [6, 5, 1],
      [6, 4, 2],
      [6, 3, 3],
      [7, 6, 1],
      [7, 5, 2],
      [7, 4, 3],
      [8, 7, 1],
      [8, 6, 2],
      [8, 5, 3],
      [8, 4, 4],
    ];
    final cards = layouts.map((cfg) {
      final n = cfg[0], l = cfg[1], r = cfg[2];
      final code = '$n-$l-$r';
      return PatternCardDef(
        id: 'fold_sp_$code',
        title: 'ชุดบานเฟี้ยม $code',
        subtitle: 'SMART PLUS EURO · พับซ้าย $l ขวา $r',
        foldingFamily: 'sp_fold',
        foldingTotalPanels: n,
        foldingLeftPanels: l,
        foldingRightPanels: r,
      );
    }).toList();

    // Exact 2 disabled corner cards at bottom of SMART PLUS Folding
    cards.addAll(const [
      PatternCardDef(
        id: 'fold_sp_corner_1',
        title: 'บานเฟี้ยมเข้ามุม 90° (แบบที่ 1)',
        enabled: false,
        disabledBadge: 'ข้อมูลสัดส่วนรออัปเดต',
      ),
      PatternCardDef(
        id: 'fold_sp_corner_2',
        title: 'บานเฟี้ยมเข้ามุม 90° (แบบที่ 2)',
        enabled: false,
        disabledBadge: 'ข้อมูลสัดส่วนรออัปเดต',
      ),
    ]);
    return cards;
  }

  static List<PatternCardDef> _buildAlumetFoldingCards() {
    const specs = [
      [2, 2, 0, '2 Left • 0 Right (2-2-0)'],
      [3, 2, 1, '2 Left • 1 Right (3-2-1)'],
      [3, 3, 0, '3 Left • 0 Right (3-3-0)'],
      [4, 2, 2, '2 Left • 2 Right (4-2-2)'],
      [4, 3, 1, '3 Left • 1 Right (4-3-1)'],
      [4, 4, 0, '4-4-0 (Interior – No Threshold)'],
      [5, 5, 0, '5 Left • 0 Right (5-5-0)'],
      [5, 4, 1, '4 Left • 1 Right (5-4-1)'],
      [5, 3, 2, '3 Left • 2 Right (5-3-2)'],
      [6, 5, 1, '5 Left • 1 Right (6-5-1)'],
      [6, 4, 2, '4 Left • 2 Right (6-4-2)'],
      [6, 3, 3, '6-3-3 (Interior – No Floor Groove)'],
      [7, 6, 1, '6 Left • 1 Right (7-6-1)'],
      [7, 5, 2, '5 Left • 2 Right (7-5-2)'],
      [7, 4, 3, '4 Left • 3 Right (7-4-3)'],
      [8, 4, 4, '4 Left • 4 Right (8-4-4)'],
    ];
    return specs.map((s) {
      final n = s[0] as int, l = s[1] as int, r = s[2] as int;
      final label = s[3] as String;
      return PatternCardDef(
        id: 'fold_alu_${n}_${l}_$r',
        title: label,
        subtitle: 'ALUMET Smart X Folding',
        foldingFamily: 'alu_fold',
        foldingTotalPanels: n,
        foldingLeftPanels: l,
        foldingRightPanels: r,
        optionGroups: const [
          OptionGroupDef(
            id: 'sill_code',
            title: 'ชนิดรางล่าง',
            choices: [
              OptionChoice(id: 'SB-0116', label: 'เฟรมล่างบานเฟี้ยมภายใน · SB-0116'),
              OptionChoice(id: 'SB-0103', label: 'เฟรมล่างบานเฟี้ยมภายนอก · SB-0103'),
              OptionChoice(id: 'SB-0115', label: 'เฟรมยูฝังพื้น · SB-0115'),
            ],
            defaultValue: 'SB-0116',
          ),
        ],
      );
    }).toList();
  }

  // ===========================================================================
  // Helper builders for ALUMET 6-Album Pattern Expansion (v0.1.12)
  // Applied across ALUMET Smart X (sx), ALUMET NEX (nex), ALUMET Iconiq (iq)
  // NOTE: Swing Door 11-pattern suite is strictly ICONIQ ONLY per customer req!
  // ===========================================================================
  static List<PatternCardDef> _buildAlumetExtendedSlidingCards({
    required String prefix,
    required String seriesKey,
    required List<OptionGroupDef> slidingOptions,
    List<OptionGroupDef> comboOptions = const [],
    bool includeS3Top = false,
    bool includeS4Top = false,
  }) {
    return [
      PatternCardDef(
        id: '${prefix}_s3_1f2s_card',
        title: 'บานเลื่อนแบ่ง 3 (ติดตาย 1 + เลื่อน 2)',
        subtitle: 'เลื่อน 2 บาน + บานติดตายข้าง 1 บาน',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s3_1f2s',
        optionGroups: slidingOptions,
      ),
      PatternCardDef(
        id: '${prefix}_s2_top2_card',
        title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบนแบ่ง 2 ช่อง',
        subtitle: 'บานเลื่อนสลับ 2 บาน พร้อมช่องแสงบนซอย 2 ช่อง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s2_top2',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
        optionGroups: slidingOptions,
      ),
      if (includeS3Top)
        PatternCardDef(
          id: '${prefix}_s3_top_card',
          title: 'บานเลื่อนแบ่ง 3 บาน + ช่องแสงบน',
          subtitle: 'บานเลื่อน 3 บาน พร้อมช่องแสงบนเต็มแนว',
          baseFormulaKey: 'alu_ext:$seriesKey:slide:s3_top',
          auxType: AuxDimensionType.refHeightH1,
          auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
          optionGroups: slidingOptions,
        ),
      if (includeS4Top)
        PatternCardDef(
          id: '${prefix}_s4_top_card',
          title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน',
          subtitle: 'บานเลื่อน 4 บานเปิดกลาง พร้อมช่องแสงบน',
          baseFormulaKey: 'alu_ext:$seriesKey:slide:s4_top',
          auxType: AuxDimensionType.refHeightH1,
          auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
          optionGroups: slidingOptions,
        ),
      PatternCardDef(
        id: '${prefix}_s4_top4_card',
        title: 'บานเลื่อนแบ่ง 4 + ช่องแสงบนแบ่ง 4 ช่อง',
        subtitle: 'บานเลื่อน 4 บานเปิดกลาง + ช่องแสงบนซอย 4 ช่อง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s4_top4',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
        optionGroups: slidingOptions,
      ),
      PatternCardDef(
        id: '${prefix}_s4_arch_card',
        title: 'บานเลื่อนแบ่ง 4 + ช่องแสงโค้งครึ่งวงกลม',
        subtitle: 'ช่องแสงบนดัดโค้ง 4 ช่อง (กระจกโค้งวัดตัดหน้างาน)',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s4_arch',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเลื่อนถึงฐานโค้ง (มม.)',
        optionGroups: slidingOptions,
      ),
      PatternCardDef(
        id: '${prefix}_s3_1f2s_tb_asym_card',
        title: 'บานเลื่อน 3 ช่อง (ติดตายซ้ายเต็ม + เลื่อน 2 ช่องแสงบน) + ช่องแสงล่าง',
        subtitle: 'บานติดตายซ้ายสูงเต็ม + บานเลื่อน 2 บานพร้อมช่องแสงบน-ล่าง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s3_1f2s_tb_asym',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
        optionGroups: slidingOptions,
      ),
      PatternCardDef(
        id: '${prefix}_s3_1f2s_tb_card',
        title: 'บานเลื่อน 3 ช่อง (ติดตาย 1 + เลื่อน 2) + ช่องแสงบน-ล่าง',
        subtitle: 'ช่องแสงบน 3 ช่อง + บานเลื่อน 3 ช่อง + ช่องแสงล่าง 3 ช่อง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:s3_1f2s_tb',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
        optionGroups: slidingOptions,
      ),
      PatternCardDef(
        id: '${prefix}_combo_c2_f3_card',
        title: 'ชุดผสม บานเปิดข้างซ้าย-ขวา + บานติดตายกลาง 3 ช่อง',
        subtitle: 'หน้าต่างบานเปิดข้าง 2 ข้าง + บานติดตายกลาง 3 ช่อง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:combo_c2_f3',
        optionGroups: comboOptions,
      ),
      PatternCardDef(
        id: '${prefix}_combo_c2_f3_bot_card',
        title: 'ชุดผสม บานเปิดข้างซ้าย-ขวา + ช่องแสงล่าง + บานติดตายกลาง 3 ช่อง',
        subtitle: 'บานเปิดข้างพร้อมช่องแสงล่าง + บานติดตายกลาง 3 ช่อง',
        baseFormulaKey: 'alu_ext:$seriesKey:slide:combo_c2_f3_bot',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานเปิด (มม.)',
        optionGroups: comboOptions,
      ),
    ];
  }

  static List<SubSystemDef> _buildAlumetCasementSubTabs({
    required String prefix,
    required String seriesKey,
    String tabPrefix = '',
    List<OptionGroupDef> options = const [],
    Map<String, PatternCardDef> existingBySlot = const {},
  }) {
    const groups = [
      ('plain', 'ไม่มีช่องแสง', '', AuxDimensionType.none),
      ('top', '+ ช่องแสงบน', ' + ช่องแสงบน', AuxDimensionType.refHeightH1),
      ('bot', '+ ช่องแสงล่าง', ' + ช่องแสงล่าง', AuxDimensionType.refHeightH1),
      ('tb', '+ ช่องแสงบน-ล่าง', ' + ช่องแสงบน-ล่าง', AuxDimensionType.refHeightH1),
    ];
    return groups.map((g) {
      final modeKey = g.$1;
      final tabTitle = '$tabPrefix${g.$2}';
      final titleSuffix = g.$3;
      final aux = g.$4;
      return SubSystemDef(
        id: '${prefix}_case_tab_$modeKey',
        title: tabTitle,
        patterns: [
          for (int n = 1; n <= 5; n++)
            existingBySlot['${n}_$modeKey'] ??
                PatternCardDef(
                  id: '${prefix}_case_${n}_${modeKey}_card',
                  title: n == 1
                      ? 'หน้าต่างบานเปิดเดี่ยว$titleSuffix'
                      : (n == 2
                          ? 'หน้าต่างบานเปิดคู่ (2 บาน)$titleSuffix'
                          : 'หน้าต่างบานเปิด $n บาน$titleSuffix'),
                  subtitle: modeKey == 'tb'
                      ? 'บานเปิด $n บาน พร้อมช่องแสงบน-ล่าง ($n ช่องบน / $n ช่องล่าง)'
                      : (modeKey == 'plain'
                          ? 'หน้าต่างบานเปิด $n บานเต็มความสูง'
                          : 'บานเปิด $n บาน พร้อม${g.$2} ($n ช่อง)'),
                  baseFormulaKey: 'alu_ext:$seriesKey:case:$n:$modeKey',
                  auxType: aux,
                  auxLabel: aux == AuxDimensionType.refHeightH1
                      ? 'H1 ความสูงส่วนบานเปิด (มม.)'
                      : null,
                  optionGroups: options,
                ),
        ],
      );
    }).toList();
  }

  static List<SubSystemDef> _buildAlumetAwningSubTabs({
    required String prefix,
    required String seriesKey,
    String tabPrefix = '',
    List<OptionGroupDef> options = const [],
    Map<String, PatternCardDef> existingBySlot = const {},
  }) {
    const groups = [
      ('plain', 'ไม่มีช่องแสง', '', AuxDimensionType.none, 5),
      ('top', '+ ช่องแสงบน', ' + ช่องแสงบน', AuxDimensionType.refHeightH1, 5),
      ('bot', '+ ช่องแสงล่าง', ' + ช่องแสงล่าง', AuxDimensionType.refHeightH1, 4),
    ];
    return groups.map((g) {
      final modeKey = g.$1;
      final tabTitle = '$tabPrefix${g.$2}';
      final titleSuffix = g.$3;
      final aux = g.$4;
      final maxN = g.$5;
      return SubSystemDef(
        id: '${prefix}_awn_tab_$modeKey',
        title: tabTitle,
        patterns: [
          for (int n = 1; n <= maxN; n++)
            existingBySlot['${n}_$modeKey'] ??
                PatternCardDef(
                  id: '${prefix}_awn_${n}_${modeKey}_card',
                  title: n == 1
                      ? 'หน้าต่างบานกระทุ้งเดี่ยว$titleSuffix'
                      : (n == 2
                          ? 'หน้าต่างบานกระทุ้งคู่ (2 บาน)$titleSuffix'
                          : 'หน้าต่างบานกระทุ้ง $n บาน$titleSuffix'),
                  subtitle: modeKey == 'plain'
                      ? 'หน้าต่างบานกระทุ้ง $n บานเต็มความสูง'
                      : 'บานกระทุ้ง $n บาน พร้อม${g.$2} ($n ช่อง)',
                  baseFormulaKey: 'alu_ext:$seriesKey:awn:$n:$modeKey',
                  auxType: aux,
                  auxLabel: aux == AuxDimensionType.refHeightH1
                      ? 'H1 ความสูงส่วนบานกระทุ้ง (มม.)'
                      : null,
                  optionGroups: options,
                ),
        ],
      );
    }).toList();
  }

  static List<SubSystemDef> _buildAlumetFixedSubTabs({
    required String prefix,
    required String seriesKey,
    Map<String, PatternCardDef> existingBySlot = const {},
    List<PatternCardDef> extraPlainCards = const [],
  }) {
    const groups = [
      ('plain', 'บานติดตายแถวเดียว', '', AuxDimensionType.none, 5),
      ('top', '+ ช่องแสงบน', ' + ช่องแสงบน', AuxDimensionType.refHeightH1, 5),
      ('tb', '+ ช่องแสงบน-ล่าง', ' + ช่องแสงบน-ล่าง', AuxDimensionType.refHeightH1, 4),
    ];
    return groups.map((g) {
      final modeKey = g.$1;
      final tabTitle = g.$2;
      final titleSuffix = g.$3;
      final aux = g.$4;
      final maxN = g.$5;
      return SubSystemDef(
        id: '${prefix}_fix_tab_$modeKey',
        title: tabTitle,
        patterns: [
          for (int n = 1; n <= maxN; n++)
            existingBySlot['${n}_$modeKey'] ??
                PatternCardDef(
                  id: '${prefix}_fix_${n}_${modeKey}_card',
                  title: n == 1
                      ? 'บานติดตาย 1 ช่อง$titleSuffix'
                      : 'บานติดตายแบ่ง $n ช่อง$titleSuffix',
                  subtitle: modeKey == 'tb'
                      ? 'บานติดตาย $n ช่อง พร้อมช่องแสงบน-ล่าง'
                      : (modeKey == 'top'
                          ? 'บานติดตาย $n ช่อง พร้อมช่องแสงบน $n ช่อง'
                          : 'บานติดตาย / ช่องแสงแบ่ง $n ช่อง'),
                  baseFormulaKey: 'alu_ext:$seriesKey:fix:$n:$modeKey',
                  auxType: aux,
                  auxLabel: aux == AuxDimensionType.refHeightH1
                      ? 'H1 ความสูงช่องบานติดตายหลัก (มม.)'
                      : null,
                ),
          if (modeKey == 'plain') ...extraPlainCards,
        ],
      );
    }).toList();
  }

  /// ICONIQ-ONLY 11 Swing Door Patterns (per customer instruction 16:18)
  static List<PatternCardDef> _buildIconiqSwingDoorCards() {
    return const [
      PatternCardDef(
        id: 'c3_alu_d1_card',
        title: 'ประตูบานเปิดเดี่ยว (กระจก)',
        subtitle: 'กรอบบานประตู iO-0201 · กระจกเต็มบาน',
        baseFormulaKey: 'c3_alu_d1',
      ),
      PatternCardDef(
        id: 'c3_alu_d1_louver_card',
        title: 'ประตูบานเปิดเดี่ยว (เกล็ด/ลูกฟักอลูมิเนียม ทึบ)',
        subtitle: 'กรอบบานประตู iO-0201 + ใบเกล็ดอลูมิเนียม iO-0205 เต็มบาน',
        baseFormulaKey: 'alu_ext:iq:door:1_louver',
      ),
      PatternCardDef(
        id: 'c3_alu_d1_louver_frame_card',
        title: 'ประตูบานเปิดเดี่ยว (เกล็ด/ลูกฟัก ขอบแบ่ง)',
        subtitle: 'กรอบบานประตู iO-0201 + คิ้วกรอบลูกฟัก + ใบเกล็ด iO-0205',
        baseFormulaKey: 'alu_ext:iq:door:1_louver_frame',
      ),
      PatternCardDef(
        id: 'c3_alu_d1_side1_card',
        title: 'ประตูบานเปิดเดี่ยว + ช่องแสงข้าง 1 ช่อง',
        subtitle: 'ประตูบานเปิดเดี่ยวพร้อมช่องแสงกระจกข้าง 1 ช่อง',
        baseFormulaKey: 'alu_ext:iq:door:1_side1',
        auxType: AuxDimensionType.sideFixWf,
        auxLabel: 'W_f ความกว้างส่วนบานประตู (มม.)',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_card',
        title: 'ประตูบานเปิดคู่ (กระจก)',
        subtitle: 'กรอบบานประตู iO-0201 เปิดคู่ · เสาเสริม SC-0212',
        baseFormulaKey: 'c3_alu_d2',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_louver_card',
        title: 'ประตูบานเปิดคู่ (เกล็ด/ลูกฟักอลูมิเนียม ทึบ)',
        subtitle: 'ประตูคู่ iO-0201 + ใบเกล็ดอลูมิเนียม iO-0205 เต็มบาน',
        baseFormulaKey: 'alu_ext:iq:door:2_louver',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_louver_frame_card',
        title: 'ประตูบานเปิดคู่ (เกล็ด/ลูกฟัก ขอบแบ่ง)',
        subtitle: 'ประตูคู่ iO-0201 + คิ้วกรอบลูกฟัก + ใบเกล็ด iO-0205',
        baseFormulaKey: 'alu_ext:iq:door:2_louver_frame',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_top_card',
        title: 'ประตูบานเปิดคู่ + ช่องแสงบน',
        subtitle: 'ประตูบานเปิดคู่กระจก พร้อมช่องแสงบนเต็มแนว',
        baseFormulaKey: 'alu_ext:iq:door:2_top',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานประตู (มม.)',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_arch_card',
        title: 'ประตูบานเปิดคู่ + ช่องแสงโค้งครึ่งวงกลม',
        subtitle: 'ประตูบานเปิดคู่ + เฟรมดัดโค้งครึ่งวงกลม (กระจกโค้งวัดตัดหน้างาน)',
        baseFormulaKey: 'alu_ext:iq:door:2_arch',
        auxType: AuxDimensionType.refHeightH1,
        auxLabel: 'H1 ความสูงส่วนบานประตูถึงฐานโค้ง (มม.)',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_louver_side2_glass_card',
        title: 'ประตูบานเปิดคู่ (เกล็ดอลูมิเนียม) + ช่องแสงกระจกซ้าย-ขวา',
        subtitle: 'ประตูคู่เกล็ดอลูมิเนียม + ช่องแสงกระจกขนาบซ้าย-ขวา',
        baseFormulaKey: 'alu_ext:iq:door:2_louver_side2_glass',
        auxType: AuxDimensionType.sideFixWf,
        auxLabel: 'W_f ความกว้างส่วนประตูคู่กลาง (มม.)',
      ),
      PatternCardDef(
        id: 'c3_alu_d2_louver_side2_louver_card',
        title: 'ประตูบานเปิดคู่ (เกล็ดอลูมิเนียม) + ช่องเกล็ดซ้าย-ขวา',
        subtitle: 'ประตูคู่เกล็ดอลูมิเนียม + ช่องเกล็ดอลูมิเนียมขนาบซ้าย-ขวา',
        baseFormulaKey: 'alu_ext:iq:door:2_louver_side2_louver',
        auxType: AuxDimensionType.sideFixWf,
        auxLabel: 'W_f ความกว้างส่วนประตูคู่กลาง (มม.)',
      ),
    ];
  }

  // ===========================================================================
  // Complete 5-Category Catalog Tree (1:1 with Toolkit v0.1.7 VIP)
  // ===========================================================================
  static final List<CategoryDef> categories = [
    // -------------------------------------------------------------------------
    // CATEGORY 1: ชุดตลาด
    // -------------------------------------------------------------------------
    const CategoryDef(
      id: 'cat1_market',
      title: 'ชุดตลาด',
      subtitle: 'อลูมิเนียมชุดมาตรฐานท้องตลาดทั่วไป',
      directSystems: [
        SubSystemDef(
          id: 'c1_sys_sliding',
          title: 'บานเลื่อน',
          subtitle: 'เลือกได้ทั้งเฟรมไม่ติดกล่อง กล่องเรียบ และเฟรมติดกล่อง',
          patterns: [
            PatternCardDef(
              id: 'c1_pat_s2_alt',
              title: 'บานเลื่อนแบ่ง 2 สลับ',
              subtitle: 'เลื่อนสลับ 2 บาน',
              baseFormulaKey: 'c1_s2_boxframe',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_pat_s2_1s1f',
              title: 'บานเลื่อนแบ่ง 2 เลื่อน 1 ตาย 1',
              subtitle: 'บานเลื่อน 1 บาน + บานตาย 1 บาน',
              baseFormulaKey: 'c1_s2_1s1f',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_pat_s4_ctr',
              title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
              subtitle: 'เลื่อนกลาง 2 บาน + บานตายซ้าย-ขวา',
              baseFormulaKey: 'c1_s4_center',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s3',
              title: 'บานเลื่อนแบ่ง 3',
              subtitle: 'เลื่อนสลับ 3 บาน ชุดตลาด',
              baseFormulaKey: 'mkt_ext:s3',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s2_top',
              title: 'บานเลื่อนแบ่ง 2 สลับ + ช่องแสงบน',
              subtitle: 'เลื่อนสลับ 2 บาน พร้อมช่องแสงบน',
              baseFormulaKey: 'mkt_ext:s2_alt_top',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s2_bot',
              title: 'บานเลื่อนแบ่ง 2 สลับ + ช่องแสงล่าง',
              subtitle: 'เลื่อนสลับ 2 บาน พร้อมช่องแสงล่าง',
              baseFormulaKey: 'mkt_ext:s2_alt_bot',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_1s1f_top',
              title: 'บานเลื่อน 1 ตาย 1 + ช่องแสงบน',
              subtitle: 'เลื่อน 1 ตาย 1 พร้อมช่องแสงบน',
              baseFormulaKey: 'mkt_ext:1s1f_top',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_1s1f_bot',
              title: 'บานเลื่อน 1 ตาย 1 + ช่องแสงล่าง',
              subtitle: 'เลื่อน 1 ตาย 1 พร้อมช่องแสงล่าง',
              baseFormulaKey: 'mkt_ext:1s1f_bot',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_top',
              title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน 4 ช่อง',
              subtitle: 'เลื่อน 4 เปิดกลาง พร้อมช่องแสงบนแบ่ง 4 ช่อง',
              baseFormulaKey: 'mkt_ext:s4_ctr_top',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_bot',
              title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงล่าง 4 ช่อง',
              subtitle: 'เลื่อน 4 เปิดกลาง พร้อมช่องแสงล่างแบ่ง 4 ช่อง',
              baseFormulaKey: 'mkt_ext:s4_ctr_bot',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s2_awn1',
              title: 'บานเลื่อน 2 บาน + บานกระทุ้ง 1 ข้าง',
              subtitle: 'เลื่อนสลับ 2 บาน + บานกระทุ้งยูเนี่ยน 1 ช่อง',
              baseFormulaKey: 'mkt_sld_ext:2s_1a',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_top2',
              title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน 2 ช่อง',
              subtitle: 'เลื่อน 4 เปิดกลาง พร้อมช่องแสงบนแบ่ง 2 ช่อง',
              baseFormulaKey: 'mkt_sld_ext:s4_top2',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_louv_top3',
              title: 'บานเลื่อน 4 บานลูกฟักล่าง + ช่องแสงบน 3 ช่อง',
              subtitle: 'เลื่อน 4 เปิดกลางลูกฟัก/เกล็ดล่าง + ช่องแสงบน 3 ช่อง',
              baseFormulaKey: 'mkt_sld_ext:s4_louv_top3',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_louv',
              title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ลูกฟักล่าง',
              subtitle: 'เลื่อน 4 เปิดกลาง พร้อมอกไก่แบ่งลูกฟัก/เกล็ดล่าง',
              baseFormulaKey: 'mkt_sld_ext:s4_louv',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s3_grid',
              title: 'บานเลื่อนแบ่ง 3 บาน ลูกฟักแบ่งช่อง (Grid)',
              subtitle: 'เลื่อน 3 บาน พร้อมซอยลูกฟักแบ่งกระจกหลายช่อง',
              baseFormulaKey: 'mkt_sld_ext:s3_grid',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s3_top3',
              title: 'บานเลื่อนแบ่ง 3 บาน + ช่องแสงบน 3 ช่อง',
              subtitle: 'เลื่อนสลับ 3 บาน พร้อมช่องแสงบน 3 ช่อง',
              baseFormulaKey: 'mkt_sld_ext:s3_top3',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s3_1f2s',
              title: 'บานเลื่อนแบ่ง 3 บาน (ตาย 1 + เลื่อน 2)',
              subtitle: 'บานตายข้าง 1 บาน + บานเลื่อน 2 บาน',
              baseFormulaKey: 'mkt_sld_ext:s3_1f2s',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_1c_1f_2s',
              title: 'บานเปิด 1 + บานตาย 1 + บานเลื่อน 2 บาน',
              subtitle: 'ชุดรวมบานเปิดยูเนี่ยน 1 + บานตาย 1 + บานเลื่อน 2',
              baseFormulaKey: 'mkt_sld_ext:1c_1f_2s',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_1c_2s_1f_top4',
              title: 'บานเปิด 1 + เลื่อน 2 + ตาย 1 + ช่องแสงบน 4 ช่อง',
              subtitle: 'ชุดรวม 4 ช่องเต็มหน้ากว้าง พร้อมช่องแสงบน 4 ช่อง',
              baseFormulaKey: 'mkt_sld_ext:1c_2s_1f_top4',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนชุดบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
              optionGroups: marketSlidingOptions,
            ),
            PatternCardDef(
              id: 'c1_mkt_s4_2a_tb',
              title: 'บานเลื่อน 4 บานกลาง + กระทุ้งซ้าย-ขวา (ช่องแสงบน-ล่าง)',
              subtitle: 'เลื่อน 4 เปิดกลาง + กระทุ้งข้างซ้าย-ขวาพร้อมช่องแสงบน-ล่าง',
              baseFormulaKey: 'mkt_sld_ext:s4_2a_tb',
              optionGroups: marketSlidingOptions,
            ),
          ],
        ),
        SubSystemDef(
          id: 'c1_sys_swing',
          title: 'ประตูบานสวิง',
          subtitle: 'บานสวิงเดี่ยว บานสวิงคู่ บานข้าง ช่องแสงบน ลูกฟัก และเกล็ด (24 แบบ)',
          patterns: [
            PatternCardDef(
              id: 'c1_pat_swing1',
              title: 'บานสวิงเดี่ยว (มาตรฐาน)',
              subtitle: 'ประตูสวิงเดี่ยว 1 บาน สูตรพื้นฐานชุดตลาด',
              baseFormulaKey: 'c1_swing_1_v2',
            ),
            PatternCardDef(
              id: 'c1_pat_swing2',
              title: 'บานสวิงคู่ (มาตรฐาน)',
              subtitle: 'ประตูสวิงคู่ 2 บาน สูตรพื้นฐานชุดตลาด',
              baseFormulaKey: 'c1_swing_2_v2',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_01',
              title: 'ประตูสวิงเดี่ยว + บานติดตาย 1 ข้าง',
              subtitle: 'สวิงเดี่ยว 1 บาน + ช่องแสงข้าง 1 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:01',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_02',
              title: 'ประตูสวิงเดี่ยวกลาง + บานติดตายซ้าย-ขวา',
              subtitle: 'สวิงเดี่ยว 1 บาน + ช่องแสงซ้าย-ขวา 2 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:02',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_03',
              title: 'ประตูสวิงเดี่ยว + ช่องแสงบน',
              subtitle: 'สวิงเดี่ยว 1 บาน + ช่องแสงบน 1 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:03',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_04',
              title: 'ประตูสวิงเดี่ยว + ติดตาย 1 ข้าง + ช่องแสงบน 2 ช่อง',
              subtitle: 'สวิงเดี่ยว + ติดตาย 1 ข้าง + ช่องแสงบน 2 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:04',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_05',
              title: 'ประตูสวิงเดี่ยว + ติดตายซ้าย-ขวา + ช่องแสงบน 3 ช่อง',
              subtitle: 'สวิงเดี่ยวกลาง + ติดตายซ้าย-ขวา + ช่องแสงบน 3 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:05',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_06',
              title: 'ประตูสวิงคู่ + ช่องแสงบน 2 ช่อง',
              subtitle: 'สวิงคู่ 2 บาน + ช่องแสงบนแบ่ง 2 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:06',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_07',
              title: 'ประตูสวิงคู่ + ติดตายซ้าย-ขวา + ช่องแสงบน 4 ช่อง',
              subtitle: 'สวิงคู่กลาง + ติดตายซ้าย-ขวา + ช่องแสงบน 4 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:07',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_08',
              title: 'ประตูสวิงคู่มีขวางกลาง + ช่องแสงบน',
              subtitle: 'สวิงคู่ 2 บาน เสริมอกไก่ขวางกลาง + ช่องแสงบน 1 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:08',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_09',
              title: 'ประตูสวิงคู่ + บานติดตาย 1 ข้าง',
              subtitle: 'สวิงคู่ 2 บาน + บานติดตายข้าง 1 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:09',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_10',
              title: 'ประตูสวิงเดี่ยว + ผนังติดตายข้าง 2 ช่อง',
              subtitle: 'สวิงเดี่ยว 1 บาน + ผนังติดตายต่อข้าง 2 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:10',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_11',
              title: 'ประตูสวิงเดี่ยว + ผนังติดตายข้าง 3 ช่อง',
              subtitle: 'สวิงเดี่ยว 1 บาน + ผนังติดตายต่อข้าง 3 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:11',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_12',
              title: 'ประตูสวิงเดี่ยว + ผนังติดตายข้าง 4 ช่อง',
              subtitle: 'สวิงเดี่ยว 1 บาน + ผนังติดตายต่อข้าง 4 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:12',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_13',
              title: 'ประตูสวิงเดี่ยว ครึ่งกระจก-ครึ่งลูกฟักล่าง',
              subtitle: 'สวิงเดี่ยว มีขวางกลาง + ลูกฟัก/เกล็ดครึ่งล่าง',
              baseFormulaKey: 'mkt_swg_ext:13',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_14',
              title: 'ประตูสวิงคู่ ครึ่งกระจก-ครึ่งลูกฟัก + ช่องแสงบน',
              subtitle: 'สวิงคู่ มีขวางกลาง + ลูกฟักล่าง + ช่องแสงบน',
              baseFormulaKey: 'mkt_swg_ext:14',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_15',
              title: 'ประตูสวิงเดี่ยว บานทึบลูกฟักเต็มบาน + ช่องแสงบน',
              subtitle: 'สวิงเดี่ยว ลูกฟักอลูมิเนียมเต็มบาน + ช่องแสงบน',
              baseFormulaKey: 'mkt_swg_ext:15',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_16',
              title: 'ประตูสวิงเดี่ยว บานทึบลูกฟักเต็มบาน',
              subtitle: 'สวิงเดี่ยว ลูกฟักอลูมิเนียมเต็มบาน ไม่มีช่องแสง',
              baseFormulaKey: 'mkt_swg_ext:16',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_17',
              title: 'ประตูสวิงเดี่ยว + บานติดตายข้าง 2 ช่อง (ลูกฟักล่าง)',
              subtitle: 'สวิงเดี่ยวซ้าย + บานติดตายขวา 2 ช่องเสริมลูกฟักล่าง',
              baseFormulaKey: 'mkt_swg_ext:17',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_18',
              title: 'ประตูสวิงเดี่ยว ครึ่งกระจก-ครึ่งเกล็ด + ช่องแสงบน',
              subtitle: 'สวิงเดี่ยว ขวางกลาง + เกล็ด/ลูกฟักล่าง + ช่องแสงบน',
              baseFormulaKey: 'mkt_swg_ext:18',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_19',
              title: 'ประตูสวิงคู่ + ช่องแสงบนเหนือประตู + ติดตายข้าง 6 ช่อง',
              subtitle: 'ผนังหน้าร้าน 8 ช่อง (ติดตายซ้าย 3 + สวิงคู่พร้อมช่องแสงบน + ติดตายขวา 3)',
              baseFormulaKey: 'mkt_swg_ext:19',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_20',
              title: 'ประตูสวิงเดี่ยว + ช่องแสงบนเหนือประตู + ติดตายข้าง 4 ช่อง',
              subtitle: 'ผนังหน้าร้าน 5 ช่อง (สวิงเดี่ยว + ช่องแสงบนประตู + ติดตาย 4)',
              baseFormulaKey: 'mkt_swg_ext:20',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_21',
              title: 'ประตูสวิงเดี่ยว แบ่งช่องตาราง (Grid) + ช่องแสงบน',
              subtitle: 'สวิงเดี่ยว ซอยลูกฟักตารางในบาน + ช่องแสงบน',
              baseFormulaKey: 'mkt_swg_ext:21',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_swg_22',
              title: 'ประตูสวิงคู่ + ช่องแสงบน 1 ช่องเต็ม',
              subtitle: 'สวิงคู่ 2 บาน + ช่องแสงบนเต็มความกว้าง 1 ช่อง',
              baseFormulaKey: 'mkt_swg_ext:22',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงประตูสวิง (มม.) · ช่องแสงบน = H − H1',
            ),
          ],
        ),
        SubSystemDef(
          id: 'c1_sys_mkt_autodoor',
          title: 'ประตูออโต้แบบมีเฟรม',
          subtitle: 'ประตูบานเลื่อนอัตโนมัติพร้อมเฟรมอลูมิเนียมชุดตลาด (7 แบบ)',
          patterns: [
            PatternCardDef(
              id: 'c1_mkt_auto_01',
              title: 'ประตูออโต้บานคู่มีเฟรม (ลูกฟัก/เกล็ดล่าง)',
              subtitle: 'เลื่อนอัตโนมัติ 2 บาน + อกไก่แบ่งลูกฟักล่าง',
              baseFormulaKey: 'mkt_auto:01',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_02',
              title: 'ประตูออโต้บานเดี่ยวมีเฟรม (ลูกฟัก/เกล็ดล่าง)',
              subtitle: 'เลื่อนอัตโนมัติ 1 บาน + อกไก่แบ่งลูกฟักล่าง',
              baseFormulaKey: 'mkt_auto:02',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_03',
              title: 'ประตูออโต้ 4 ช่อง (ตาย 1 + เลื่อนคู่ + ตาย 1) + ช่องแสงบน 3 ช่อง',
              subtitle: 'ประตูออโต้หน้าร้านมีเฟรม + บานข้าง + ช่องแสงบน 3 ช่อง',
              baseFormulaKey: 'mkt_auto:03',
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงชุดประตูออโต้ (มม.) · ช่องแสงบน = H − H1',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_04',
              title: 'ประตูออโต้ 4 ช่อง (ตาย 1 + เลื่อนคู่ + ตาย 1)',
              subtitle: 'ประตูออโต้หน้าร้านมีเฟรม เลื่อนกลาง 2 บาน + บานตายซ้าย-ขวา',
              baseFormulaKey: 'mkt_auto:04',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_05',
              title: 'ประตูออโต้บานคู่มีเฟรม (กระจกเต็มบาน)',
              subtitle: 'เลื่อนอัตโนมัติ 2 บาน กระจกเต็มบาน พร้อมมอเตอร์และเซนเซอร์',
              baseFormulaKey: 'mkt_auto:05',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_06',
              title: 'ประตูออโต้บานเดี่ยวมีเฟรม (กระจกเต็มบาน)',
              subtitle: 'เลื่อนอัตโนมัติ 1 บาน กระจกเต็มบาน พร้อมมอเตอร์และเซนเซอร์',
              baseFormulaKey: 'mkt_auto:06',
            ),
            PatternCardDef(
              id: 'c1_mkt_auto_07',
              title: 'ประตูออโต้ 2 ช่อง (เลื่อนเดี่ยว + บานตาย 1 ข้าง)',
              subtitle: 'เลื่อนอัตโนมัติ 1 บาน + บานติดตายข้างมีเฟรม 1 ช่อง',
              baseFormulaKey: 'mkt_auto:07',
            ),
          ],
        ),
        SubSystemDef(
          id: 'c1_sys_hang',
          title: 'บานเลื่อนรางแขวนบน',
          subtitle: 'ชุดรางแขวนบนเดี่ยวและคู่',
          patterns: [
            PatternCardDef(
              id: 'c1_pat_hang1',
              title: 'บานเลื่อนรางแขวนบนเดี่ยว',
              baseFormulaKey: 'c1_hang_1_v2',
            ),
            PatternCardDef(
              id: 'c1_pat_hang2',
              title: 'บานเลื่อนรางแขวนบนคู่',
              baseFormulaKey: 'c1_hang_2_v2',
            ),
          ],
        ),
        SubSystemDef(
          id: 'c1_sys_union',
          title: 'บานเปิด / บานกระทุ้ง ยูเนี่ยน',
          subtitle: 'ชุดกรอบนอก-กรอบในยูเนี่ยน',
          patterns: [
            PatternCardDef(
              id: 'c1_pat_union_case1',
              title: 'บานเปิดยูเนี่ยน 1 บาน',
              baseFormulaKey: 'c1_union_case1_v2',
              optionGroups: marketUnionOptions,
            ),
            PatternCardDef(
              id: 'c1_pat_union_awn1',
              title: 'บานกระทุ้งยูเนี่ยน 1 บาน',
              baseFormulaKey: 'c1_union_awn1_v2',
              optionGroups: marketUnionOptions,
            ),
          ],
        ),
        SubSystemDef(
          id: 'c1_sys_fixed',
          title: 'บานตาย / ช่องแสง',
          subtitle: 'บานติดตาย / ช่องแสงแบ่ง 1–4 ช่อง ชุดตลาด',
          patterns: [
            PatternCardDef(
              id: 'c1_mkt_fix1',
              title: 'บานติดตาย / ช่องแสงเดี่ยว (1 ช่อง)',
              subtitle: 'กรอบกล่องเรียบ + คิ้วกระจก 1 ช่อง',
              baseFormulaKey: 'mkt_ext:fix:1',
            ),
            PatternCardDef(
              id: 'c1_mkt_fix2',
              title: 'ช่องแสงแบ่ง 2 ช่อง',
              subtitle: 'กรอบกล่องเรียบ + เสาแบ่ง 1 ต้น',
              baseFormulaKey: 'mkt_ext:fix:2',
            ),
            PatternCardDef(
              id: 'c1_mkt_fix3',
              title: 'ช่องแสงแบ่ง 3 ช่อง',
              subtitle: 'กรอบกล่องเรียบ + เสาแบ่ง 2 ต้น',
              baseFormulaKey: 'mkt_ext:fix:3',
            ),
            PatternCardDef(
              id: 'c1_mkt_fix4',
              title: 'ช่องแสงแบ่ง 4 ช่อง',
              subtitle: 'กรอบกล่องเรียบ + เสาแบ่ง 3 ต้น',
              baseFormulaKey: 'mkt_ext:fix:4',
            ),
          ],
        ),
      ],
    ),

    // -------------------------------------------------------------------------
    // CATEGORY 2: ชุดพัฒนา
    // -------------------------------------------------------------------------
    CategoryDef(
      id: 'cat2_pattana',
      title: 'ชุดพัฒนา',
      subtitle: 'ระบบโปรไฟล์พัฒนาตามแบรนด์ผู้ผลิต',
      brands: [
        const BrandDef(
          id: 'c2_orm',
          title: 'ORM (Asian Trop)',
          subtitle: 'ชุดบานเลื่อน บานกระทุ้ง/เปิด และประตูวงกบไม้',
          priceBrandKey: 'ORM',
          systems: [
            SubSystemDef(
              id: 'c2_orm_sliding',
              title: 'บานเลื่อน',
              patterns: [
                PatternCardDef(
                  id: 'c2_orm_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c2_orm_s2_win75',
                  optionGroups: ormAsianSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_s2_top_card',
                  title: 'บานเลื่อน 2 บาน + ช่องแสงบน',
                  baseFormulaKey: 'c2_orm_s2_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: ormAsianSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_s2_bot_card',
                  title: 'บานเลื่อน 2 บาน + ช่องแสงล่าง',
                  baseFormulaKey: 'c2_orm_s2_bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: ormAsianSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_s4_card',
                  title: 'บานเลื่อน 4 บาน',
                  baseFormulaKey: 'c2_orm_s4',
                  optionGroups: ormAsianSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_s4_top_card',
                  title: 'บานเลื่อน 4 บาน + ช่องแสงบน',
                  baseFormulaKey: 'c2_orm_s4_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: ormAsianSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_s4_bot_card',
                  title: 'บานเลื่อน 4 บาน + ช่องแสงล่าง',
                  baseFormulaKey: 'c2_orm_s4_bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: ormAsianSlidingOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_orm_casement',
              title: 'บานกระทุ้ง / บานเปิด',
              patterns: [
                PatternCardDef(
                  id: 'c2_orm_case1_card',
                  title: 'บานเดี่ยว (ไม่มีช่องแสง)',
                  baseFormulaKey: 'c2_orm_case1',
                  optionGroups: ormAsianCasementOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_case1_top_card',
                  title: 'บานเดี่ยว + ช่องแสงบน',
                  baseFormulaKey: 'c2_orm_case1_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานหลัก (มม.)',
                  optionGroups: ormAsianCasementOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_case1_bot_card',
                  title: 'บานเดี่ยว + ช่องแสงล่าง',
                  baseFormulaKey: 'c2_orm_case1_bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานหลัก (มม.)',
                  optionGroups: ormAsianCasementOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_case_div2_card',
                  title: 'แบ่ง 2 บาน',
                  baseFormulaKey: 'c2_orm_case_div2',
                  optionGroups: ormAsianCasementOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_case_div3_card',
                  title: 'แบ่ง 3 บาน',
                  baseFormulaKey: 'c2_orm_case_div3',
                  optionGroups: ormAsianCasementOptions,
                ),
                PatternCardDef(
                  id: 'c2_orm_case_div4_card',
                  title: 'แบ่ง 4 บาน',
                  baseFormulaKey: 'c2_orm_case_div4',
                  optionGroups: ormAsianCasementOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_orm_fixed',
              title: 'บานติดตาย / Fixed',
              patterns: [
                PatternCardDef(
                  id: 'c2_orm_fix1_card',
                  title: 'บานติดตาย / Fixed',
                  subtitle: 'วัดตามจริง · รหัสหน้าตัดรอยืนยัน',
                  baseFormulaKey: 'c2_orm_fix1',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_orm_wood',
              title: 'ประตูบานเปิดวงกบไม้',
              patterns: [
                PatternCardDef(
                  id: 'c2_orm_wood1_card',
                  title: 'ประตูบานเปิดวงกบไม้ · บานเดี่ยว',
                  baseFormulaKey: 'c2_orm_wood_active',
                ),
                PatternCardDef(
                  id: 'c2_orm_wood2_dis',
                  title: 'ประตูบานเปิดวงกบไม้ · บานเปิดคู่',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
                PatternCardDef(
                  id: 'c2_orm_wood_top_dis',
                  title: 'ประตูบานเปิดวงกบไม้ + ช่องแสงบน',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
              ],
            ),
          ],
        ),
        const BrandDef(
          id: 'c2_schimmer',
          title: 'SMS SCHIMMER',
          subtitle: 'HOMELIFE 200 · HOMELIFE 250 · HOMELIFE 260',
          priceBrandKey: 'SCHIMMER',
          systems: [
            SubSystemDef(
              id: 'c2_sch_200',
              title: 'HOMELIFE 200 (บานเลื่อน)',
              patterns: [
                PatternCardDef(
                  id: 'c2_sch_200_001_card',
                  title: 'SD 200-001 · บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c2_sch_200_s2',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_002_card',
                  title: 'SD 200-002 · บานเลื่อน 1 + ฟิกซ์ 1 (เลื่อนนอก)',
                  baseFormulaKey: 'c2_sch_200_003',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_004_card',
                  title: 'SD 200-004 · ฟิกซ์-เลื่อน-ฟิกซ์ 3 ช่อง',
                  baseFormulaKey: 'c2_sch_200_004',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_005_card',
                  title: 'SD 200-005 · บานเลื่อน 1 + ฟิกซ์ 1 (เลื่อนใน)',
                  baseFormulaKey: 'c2_sch_200_003',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_006_card',
                  title: 'SD 200-006 · ฟิกซ์-เลื่อน-เลื่อน-ฟิกซ์ 4 ช่อง',
                  baseFormulaKey: 'c2_sch_200_006',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_008_card',
                  title: 'SD 200-008 · เลื่อน-เลื่อน-ฟิกซ์ 3 ช่อง',
                  baseFormulaKey: 'c2_sch_200_008',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_010_card',
                  title: 'SD 200-010 · ฟิกซ์-เลื่อน 4 บาน-ฟิกซ์ 6 ช่อง',
                  baseFormulaKey: 'c2_sch_200_010',
                ),
                PatternCardDef(
                  id: 'c2_sch_200_011_card',
                  title: 'SD 200-011 · บานเลื่อนเข้ามุม 90° เลื่อนนอก',
                  baseFormulaKey: 'c2_sch_200_011',
                  tableMode: InputTableMode.cornerW1W2,
                ),
                PatternCardDef(
                  id: 'c2_sch_200_012_card',
                  title: 'SD 200-012 · บานเลื่อนเข้ามุม 90° เลื่อนใน',
                  baseFormulaKey: 'c2_sch_200_012',
                  tableMode: InputTableMode.cornerW1W2,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_sch_250',
              title: 'HOMELIFE 250 (ประตูบานเปิด)',
              patterns: [
                PatternCardDef(
                  id: 'c2_sch_250_002_card',
                  title: '250-002 · ประตูบานเปิดเดี่ยว',
                  baseFormulaKey: 'c2_sch_250_d1',
                  tableMode: InputTableMode.singleSet,
                  optionGroups: schimmer250Options,
                ),
                PatternCardDef(
                  id: 'c2_sch_250_004_card',
                  title: '250-004-CG · ประตูบานเปิดคู่ช่องกระจกบานตาย',
                  baseFormulaKey: 'c2_sch_250_004cg',
                  tableMode: InputTableMode.singleSet,
                  auxType: AuxDimensionType.sideFixWf,
                  auxLabel: 'W_f ความกว้างช่องแสงบานตายข้าง (มม.)',
                  optionGroups: schimmer250Options,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_sch_260',
              title: 'HOMELIFE 260 (หน้าต่างบานเปิด / กระทุ้ง)',
              patterns: [
                PatternCardDef(
                  id: 'c2_sch_260_001_card',
                  title: '260-001 · หน้าต่างบานเปิดเดี่ยว',
                  baseFormulaKey: 'c2_sch_260_w1',
                  tableMode: InputTableMode.singleSet,
                  optionGroups: schimmer260Options,
                ),
                PatternCardDef(
                  id: 'c2_sch_260_cm_card',
                  title: '260-002-CM · หน้าต่างบานเปิดคู่ เฟรมประกบกลาง',
                  baseFormulaKey: 'c2_sch_260_cm',
                  tableMode: InputTableMode.singleSet,
                  auxType: AuxDimensionType.secondWidthW2,
                  auxLabel: 'W2 ความกว้างบานที่ 2 (มม.)',
                  optionGroups: schimmer260Options,
                ),
                PatternCardDef(
                  id: 'c2_sch_260_fm_card',
                  title: '260-002-FM · หน้าต่างบานเปิดคู่ เสาแบ่งกลาง',
                  baseFormulaKey: 'c2_sch_260_cm',
                  tableMode: InputTableMode.singleSet,
                  auxType: AuxDimensionType.secondWidthW2,
                  auxLabel: 'W2 ความกว้างบานที่ 2 (มม.)',
                  optionGroups: schimmer260Options,
                ),
                PatternCardDef(
                  id: 'c2_sch_260_nm_card',
                  title: '260-002-NM · หน้าต่างบานเปิดคู่ ไม่มีเสากลาง',
                  baseFormulaKey: 'c2_sch_260_cm',
                  tableMode: InputTableMode.singleSet,
                  auxType: AuxDimensionType.secondWidthW2,
                  auxLabel: 'W2 ความกว้างบานที่ 2 (มม.)',
                  optionGroups: schimmer260Options,
                ),
              ],
            ),
          ],
        ),
        BrandDef(
          id: 'c2_alumet',
          title: 'ALUMET (Smart X)',
          subtitle: 'บานเลื่อน บานเปิด บานกระทุ้ง บานติดตาย และประตู Smart X',
          priceBrandKey: 'ALUMET',
          systems: [
            SubSystemDef(
              id: 'c2_alu_sliding',
              title: 'บานเลื่อน Smart X',
              subtitle: '20 แบบ · บานเลื่อน 2–4 บาน · รางแขวน Pro Smart X · ช่องแสง · เข้ามุม 90°',
              patterns: [
                const PatternCardDef(
                  id: 'c2_alu_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c2_alu_s2',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_s2_top_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน',
                  baseFormulaKey: 'c2_alu_s2_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_s3_card',
                  title: 'บานเลื่อนแบ่ง 3 บาน',
                  baseFormulaKey: 'c2_alu_s3',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_s3_top_card',
                  title: 'บานเลื่อนแบ่ง 3 บาน + ช่องแสงบน',
                  baseFormulaKey: 'c2_alu_s3_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_s4_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
                  baseFormulaKey: 'c2_alu_s4',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_s4_top_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน',
                  baseFormulaKey: 'c2_alu_s4_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: alumetSmartXSlidingOptions,
                ),
                ..._buildAlumetExtendedSlidingCards(
                  prefix: 'c2_alu',
                  seriesKey: 'sx',
                  slidingOptions: alumetSmartXSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_corner22_card',
                  title: 'บานเลื่อนเข้ามุม 90° (2+2)',
                  baseFormulaKey: 'c2_alu_s4_corner',
                  tableMode: InputTableMode.cornerW1W2,
                ),
                const PatternCardDef(
                  id: 'c2_alu_corner23_card',
                  title: 'บานเลื่อนเข้ามุม 2+3',
                  baseFormulaKey: 'c2_alu_s5_23',
                  tableMode: InputTableMode.cornerW1W2,
                ),
                const PatternCardDef(
                  id: 'c2_alu_corner32_card',
                  title: 'บานเลื่อนเข้ามุม 3+2',
                  baseFormulaKey: 'c2_alu_s5_32',
                  tableMode: InputTableMode.cornerW1W2,
                ),
                const PatternCardDef(
                  id: 'c2_alu_corner33_card',
                  title: 'บานเลื่อนเข้ามุม 3+3',
                  baseFormulaKey: 'c2_alu_s6_33',
                  tableMode: InputTableMode.cornerW1W2,
                ),
                const PatternCardDef(
                  id: 'c2_alu_hang1_card',
                  title: 'บานเลื่อนรางแขวนบานเดี่ยว',
                  subtitle: 'Pro Smart X · รางแขวน SS-X116/SS-X113 · ฝาครอบ SS-X114 · ซอฟท์โค้ท',
                  baseFormulaKey: 'smx_hang:single',
                  optionGroups: alumetSmartXHangingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_alu_hang2_card',
                  title: 'บานเลื่อนรางแขวนบานคู่ เปิดกลาง',
                  subtitle: 'Pro Smart X · รางแขวน SS-X116/SS-X113 · บานคู่แยกซ้าย-ขวา · ซอฟท์โค้ท',
                  baseFormulaKey: 'smx_hang:double',
                  optionGroups: alumetSmartXHangingOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_alu_casement',
              title: 'หน้าต่างบานเปิด Smart X (20 แบบ)',
              subtitle: '1–5 บาน · ไม่มีช่องแสง / +ช่องแสงบน / +ช่องแสงล่าง / +บน-ล่าง',
              subTabs: _buildAlumetCasementSubTabs(
                prefix: 'c2_alu',
                seriesKey: 'sx',
                existingBySlot: const {
                  '1_plain': PatternCardDef(
                    id: 'c2_alu_win1_card',
                    title: 'หน้าต่างบานเปิดเดี่ยว',
                    baseFormulaKey: 'c2_alu_win_1',
                  ),
                  '2_top': PatternCardDef(
                    id: 'c2_alu_win3_card',
                    title: 'หน้าต่างบานเปิดคู่ + ช่องแสงบน',
                    baseFormulaKey: 'c2_alu_win_3',
                    auxType: AuxDimensionType.refHeightH1,
                    auxLabel: 'H1 ความสูงส่วนบานหน้าต่าง (มม.)',
                  ),
                },
              ),
            ),
            SubSystemDef(
              id: 'c2_alu_awning',
              title: 'หน้าต่างบานกระทุ้ง Smart X (14 แบบ)',
              subtitle: '1–5 บาน · ไม่มีช่องแสง / +ช่องแสงบน / +ช่องแสงล่าง',
              subTabs: _buildAlumetAwningSubTabs(
                prefix: 'c2_alu',
                seriesKey: 'sx',
                existingBySlot: const {
                  '1_plain': PatternCardDef(
                    id: 'c2_alu_win4_card',
                    title: 'หน้าต่างบานกระทุ้งเดี่ยว',
                    baseFormulaKey: 'c2_alu_win_4',
                  ),
                  '1_top': PatternCardDef(
                    id: 'c2_alu_win5_card',
                    title: 'หน้าต่างบานกระทุ้งเดี่ยว + ช่องแสงบน',
                    baseFormulaKey: 'c2_alu_win_5',
                    auxType: AuxDimensionType.refHeightH1,
                    auxLabel: 'H1 ความสูงส่วนบานหน้าต่าง (มม.)',
                  ),
                  '2_plain': PatternCardDef(
                    id: 'c2_alu_win6_card',
                    title: 'หน้าต่างบานกระทุ้งคู่',
                    baseFormulaKey: 'c2_alu_win_6',
                  ),
                  '2_top': PatternCardDef(
                    id: 'c2_alu_win7_card',
                    title: 'หน้าต่างบานกระทุ้งคู่ + ช่องแสงบน',
                    baseFormulaKey: 'c2_alu_win_7',
                    auxType: AuxDimensionType.refHeightH1,
                    auxLabel: 'H1 ความสูงส่วนบานหน้าต่าง (มม.)',
                  ),
                },
              ),
            ),
            const SubSystemDef(
              id: 'c2_alu_doors',
              title: 'ประตูบานเปิด',
              patterns: [
                PatternCardDef(
                  id: 'c2_alu_d1_card',
                  title: 'ประตูบานเปิดเดี่ยว',
                  baseFormulaKey: 'c2_alu_d1',
                ),
                PatternCardDef(
                  id: 'c2_alu_d2_card',
                  title: 'ประตูบานเปิดคู่ แม่-ลูก',
                  baseFormulaKey: 'c2_alu_d2_mc',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_alu_fixed',
              title: 'บานติดตาย / ช่องแสง Smart X (14 แบบ)',
              subtitle: '1–5 ช่อง · แถวเดียว / +ช่องแสงบน / +ช่องแสงบน-ล่าง',
              subTabs: _buildAlumetFixedSubTabs(
                prefix: 'c2_alu',
                seriesKey: 'sx',
              ),
            ),
          ],
        ),
        BrandDef(
          id: 'c2_alumet_nex',
          title: 'ALUMET (NEX)',
          subtitle: 'อลูเม็ท เน็กซ์ 100 / 200 · บานเลื่อน บานเปิด บานกระทุ้ง บานติดตาย',
          priceBrandKey: 'ALUMET',
          systems: [
            SubSystemDef(
              id: 'c2_nex_sliding',
              title: 'บานเลื่อน อลูเม็ท เน็กซ์ (14 แบบ)',
              subtitle: 'รองรับ เน็กซ์ 200 & เน็กซ์ 100 · ล้อตลับ / ล้อตลาด · มุ้ง 4 แบบ',
              patterns: [
                const PatternCardDef(
                  id: 'c2_nex_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  subtitle: 'เฟรม 2 ราง PS-0107 / PS-0108 · วงกบสลิม 20 มม.',
                  baseFormulaKey: 'c2_nex_s2',
                  optionGroups: alumetNexSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_nex_s2_top_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน',
                  subtitle: 'ต่อช่องแสงบนด้วยกล่องร่องสลิม PF-0103 + PS-0112',
                  baseFormulaKey: 'c2_nex_s2_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: alumetNexSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_nex_s3_card',
                  title: 'บานเลื่อนแบ่ง 3 บาน (3 ราง)',
                  subtitle: 'เฟรม 3 ราง PS-0113 / PS-0114 · วงกบสลิม 20 มม.',
                  baseFormulaKey: 'c2_nex_s3',
                  optionGroups: alumetNexSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c2_nex_s4_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
                  subtitle: 'เฟรม 2 ราง PS-0107 / PS-0108 · เปิดกลาง 4 บาน',
                  baseFormulaKey: 'c2_nex_s4',
                  optionGroups: alumetNexSlidingOptions,
                ),
                ..._buildAlumetExtendedSlidingCards(
                  prefix: 'c2_nex',
                  seriesKey: 'nex',
                  slidingOptions: alumetNexSlidingOptions,
                  comboOptions: alumetNexCasementOptions,
                  includeS3Top: true,
                  includeS4Top: true,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_nex_windows',
              title: 'บานเปิด - บานกระทุ้ง อลูเม็ท เน็กซ์ (34 แบบ)',
              subtitle: 'รองรับ เน็กซ์ 200 มัลติพอยท์ & เน็กซ์ 100 ซิงเกิลล็อก · บานเปิด 20 แบบ + กระทุ้ง 14 แบบ',
              subTabs: [
                ..._buildAlumetCasementSubTabs(
                  prefix: 'c2_nex_win',
                  seriesKey: 'nex',
                  tabPrefix: 'บานเปิด · ',
                  options: alumetNexCasementOptions,
                  existingBySlot: const {
                    '1_plain': PatternCardDef(
                      id: 'c2_nex_win1_card',
                      title: 'หน้าต่างบานกระทุ้ง / บานเปิด เดี่ยว',
                      subtitle: 'เฟรม PC-0104 / PC-0105 · กรอบบาน 45° PC-0204',
                      baseFormulaKey: 'c2_nex_win1',
                      optionGroups: alumetNexCasementOptions,
                    ),
                    '1_top': PatternCardDef(
                      id: 'c2_nex_win1_top_card',
                      title: 'หน้าต่างบานกระทุ้ง / บานเปิด เดี่ยว + ช่องแสงบน',
                      subtitle: 'ต่อช่องแสงบนด้วย ซอยเฟรม PC-0106 + คิ้ว A30274',
                      baseFormulaKey: 'c2_nex_win1_top',
                      auxType: AuxDimensionType.refHeightH1,
                      auxLabel: 'H1 ความสูงส่วนบานเปิด-กระทุ้ง (มม.)',
                      optionGroups: alumetNexCasementOptions,
                    ),
                    '1_bot': PatternCardDef(
                      id: 'c2_nex_win1_bot_card',
                      title: 'หน้าต่างบานกระทุ้ง / บานเปิด เดี่ยว + ช่องแสงล่าง',
                      subtitle: 'ต่อช่องแสงล่างด้วย ตบเฟรม PC-0107 + คิ้ว A30274',
                      baseFormulaKey: 'c2_nex_win1_bot',
                      auxType: AuxDimensionType.refHeightH1,
                      auxLabel: 'H1 ความสูงส่วนบานเปิด-กระทุ้ง (มม.)',
                      optionGroups: alumetNexCasementOptions,
                    ),
                    '2_plain': PatternCardDef(
                      id: 'c2_nex_win2_card',
                      title: 'หน้าต่างบานเปิดคู่',
                      subtitle: 'พร้อมเสาเสริมบานเปิดคู่ PC-0205',
                      baseFormulaKey: 'c2_nex_win2',
                      optionGroups: alumetNexCasementOptions,
                    ),
                  },
                ),
                ..._buildAlumetAwningSubTabs(
                  prefix: 'c2_nex_win',
                  seriesKey: 'nex',
                  tabPrefix: 'กระทุ้ง · ',
                  options: alumetNexCasementOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_nex_fixed',
              title: 'ช่องแสง / บานติดตาย อลูเม็ท เน็กซ์ 200 (15 แบบ)',
              subtitle: 'กล่องร่อง PF-0103 · กล่องเปิด PF-0101 · ฝาปิด PF-0102 · 1–5 ช่องครบชุด',
              subTabs: _buildAlumetFixedSubTabs(
                prefix: 'c2_nex',
                seriesKey: 'nex',
                existingBySlot: const {
                  '1_plain': PatternCardDef(
                    id: 'c2_nex_fix1_card',
                    title: 'ช่องแสงเดี่ยว (1 ช่อง)',
                    subtitle: 'กล่องร่องสลิม 25.4 มม. · ประกอบง่ายไม่ใช้ฉาก',
                    baseFormulaKey: 'c2_nex_fix1',
                  ),
                  '2_plain': PatternCardDef(
                    id: 'c2_nex_fix2_card',
                    title: 'ช่องแสงแบ่งซอย 2 ช่อง',
                    subtitle: 'ซอยกลางด้วยกล่องร่อง PF-0103 + ตบร่อง A10261',
                    baseFormulaKey: 'c2_nex_fix2',
                  ),
                  '3_plain': PatternCardDef(
                    id: 'c2_nex_fix3_card',
                    title: 'ช่องแสงแบ่งซอย 3 ช่อง',
                    subtitle: 'ซอย 3 ช่องด้วยกล่องร่อง PF-0103 + ตบร่อง A10261',
                    baseFormulaKey: 'c2_nex_fix3',
                  ),
                },
                extraPlainCards: const [
                  PatternCardDef(
                    id: 'c2_nex_fix4_card',
                    title: 'บานช่องแสงแบ่งซอย 4 ช่อง (2×2)',
                    subtitle: 'แบบมาตรฐานแคตตาล็อก NEX 200 หน้า 13',
                    baseFormulaKey: 'c2_nex_fix4',
                  ),
                ],
              ),
            ),
          ],
        ),
        const BrandDef(
          id: 'c2_smartplus',
          title: 'SMART PLUS (Semi Euro)',
          subtitle: 'ชุดบานเลื่อน บานเปิด และบานกระทุ้ง Semi Euro',
          priceBrandKey: 'SMART_PLUS',
          systems: [
            SubSystemDef(
              id: 'c2_sp_sliding',
              title: 'ชุดบานเลื่อน',
              patterns: [
                PatternCardDef(
                  id: 'c2_sp_s2_card',
                  title: '2 ราง แบ่ง 2',
                  baseFormulaKey: 'c2_sp_s2',
                  optionGroups: [
                    OptionGroupDef(
                      id: 'sill_height',
                      title: 'ชนิดเฟรมล่าง',
                      choices: [
                        OptionChoice(id: 'low', label: 'ขาเตี้ย'),
                        OptionChoice(id: 'high', label: 'ขาสูง'),
                      ],
                      defaultValue: 'low',
                    ),
                  ],
                ),
                PatternCardDef(
                  id: 'c2_sp_s4_card',
                  title: '2 ราง แบ่ง 4',
                  baseFormulaKey: 'c2_sp_s4_2t',
                ),
                PatternCardDef(
                  id: 'c2_sp_s3_card',
                  title: '3 ราง แบ่ง 3',
                  baseFormulaKey: 'c2_sp_s3_3t',
                ),
                PatternCardDef(
                  id: 'c2_sp_s2_sec_card',
                  title: '3 ราง แบ่ง 2 มุ้งนิรภัย',
                  baseFormulaKey: 'c2_sp_s2_3t_sec',
                ),
                PatternCardDef(
                  id: 'c2_sp_more_dis',
                  title: 'รูปแบบเพิ่มเติม',
                  enabled: false,
                  disabledBadge: 'รออัปเดตเวอร์ชันถัดไป',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_sp_case',
              title: 'บานเปิด',
              patterns: [
                PatternCardDef(
                  id: 'c2_sp_case1_card',
                  title: 'บานเปิดเดี่ยว',
                  baseFormulaKey: 'c2_sp_case1',
                ),
                PatternCardDef(
                  id: 'c2_sp_case1_top_card',
                  title: 'บานเปิดเดี่ยว + ช่องแสงบน',
                  baseFormulaKey: 'c2_sp_case1',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเปิด (มม.)',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_sp_awn',
              title: 'บานกระทุ้ง',
              patterns: [
                PatternCardDef(
                  id: 'c2_sp_awn1_card',
                  title: 'บานกระทุ้งเดี่ยว',
                  baseFormulaKey: 'c2_sp_awn1',
                ),
                PatternCardDef(
                  id: 'c2_sp_awn1_top_card',
                  title: 'บานกระทุ้งเดี่ยว + ช่องแสงบน',
                  baseFormulaKey: 'c2_sp_awn1',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานกระทุ้ง (มม.)',
                ),
              ],
            ),
          ],
        ),
        const BrandDef(
          id: 'c2_uai',
          title: 'UAI (ยูเอไอ)',
          subtitle: 'ระบบบานเลื่อน Super Frame',
          priceBrandKey: 'UAI',
          systems: [
            SubSystemDef(
              id: 'c2_uai_sf',
              title: 'บานเลื่อน Super Frame',
              patterns: [
                PatternCardDef(
                  id: 'c2_uai_s2_card',
                  title: 'บานเลื่อนแบ่งสอง',
                  baseFormulaKey: 'c2_uai_s2_real',
                  optionGroups: [
                    OptionGroupDef(
                      id: 'mosq_sash',
                      title: 'ใช้กรอบบานเป็นกรอบมุ้งลวด',
                      controlType: OptionControlType.switchToggle,
                      choices: [
                        OptionChoice(id: 'false', label: 'ปิด'),
                        OptionChoice(id: 'true', label: 'เปิด'),
                      ],
                      defaultValue: 'false',
                    ),
                  ],
                ),
                PatternCardDef(
                  id: 'c2_uai_s3_dis',
                  title: 'บานเลื่อนแบ่ง 3',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
                PatternCardDef(
                  id: 'c2_uai_s4_card',
                  title: 'บานเลื่อนแบ่ง 4',
                  baseFormulaKey: 'c2_uai_s4',
                ),
                PatternCardDef(
                  id: 'c2_uai_s6_card',
                  title: 'บานเลื่อนแบ่ง 6',
                  baseFormulaKey: 'c2_uai_s6',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_uai_0024',
              title: 'บานเปิด / บานกระทุ้ง (UAI-0024)',
              patterns: [
                PatternCardDef(
                    id: 'c2_uai_24_1',
                    title: 'บานกระทุ้งเดี่ยว',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_24_2',
                    title: 'บานเปิดเดี่ยว',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_24_3',
                    title: 'บานเปิดคู่',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
              ],
            ),
            SubSystemDef(
              id: 'c2_uai_doors',
              title: 'ประตูบานเปิด',
              emptyMessage: 'ยังไม่มีระบบที่เปิดใช้งาน',
            ),
            SubSystemDef(
              id: 'c2_uai_0025',
              title: 'ช่องแสง FIX / ชุดผสม (UAI-0025)',
              patterns: [
                PatternCardDef(
                    id: 'c2_uai_25_1',
                    title: 'ช่องแสงเดี่ยว',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_25_2',
                    title: 'ช่องแสงแบ่ง 2',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_25_3',
                    title: 'ช่องแสงแบ่ง 3',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_25_4',
                    title: 'ชุดผสมช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_25_5',
                    title: 'ชุดผสมช่องแสงล่าง',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c2_uai_25_6',
                    title: 'ชุดผสมช่องแสงซ้าย-ขวา',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
              ],
            ),
          ],
        ),
        BrandDef(
          id: 'c2_aluframe_mp',
          title: 'ALUFRAME (อลูเฟรม)',
          subtitle: 'Modern Prime 1.2/1.5 มม. · ครบชุดบานเลื่อน กระทุ้ง เปิด ตาย · SEN · บานยก · วงกบไม้',
          priceBrandKey: 'ALUFRAME',
          systems: [
            SubSystemDef(
              id: 'c2_af_mp_sliding',
              title: 'ชุดบานเลื่อน โมเดิร์น ไพร์ม (1.2 / 1.5 มม.)',
              subtitle: 'บานเลื่อน 2/3/4/6 บาน พร้อมช่องแสงบน-ล่าง เกล็ดล่าง และชุดประตู 1.5 มม. (14 แบบ)',
              patterns: const [
                PatternCardDef(
                  id: 'c2_af_mp_s2',
                  title: 'บานเลื่อนสลับ 2 บาน (1.2 มม.)',
                  subtitle: 'เฟรม 101.6 มม. · A5-001..A5-012',
                  baseFormulaKey: 'af_mp:s2_12',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s2_top',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงบน',
                  baseFormulaKey: 'af_mp_ext:sld:2:top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s2_bot',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงล่าง',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงล่าง',
                  baseFormulaKey: 'af_mp_ext:sld:2:bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s2_tb',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน-ล่าง',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงบนและล่าง',
                  baseFormulaKey: 'af_mp_ext:sld:2:tb',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน+ล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_1s1f',
                  title: 'บานเลื่อน 1 เลื่อน 1 ตาย (1.2 มม.)',
                  subtitle: 'เฟรม 101.6 มม. · A5 Series',
                  baseFormulaKey: 'af_mp:1s1f_12',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s3',
                  title: 'บานเลื่อนแบ่ง 3 บาน (1.2 มม.)',
                  subtitle: 'เลื่อนสลับ 3 บาน · A5 Series',
                  baseFormulaKey: 'af_mp:s3_12',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s4',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง (1.2 มม.)',
                  subtitle: 'ชนกลาง A5-011-12R + ตบเกี่ยวสองทาง A5-009-11',
                  baseFormulaKey: 'af_mp:s4_12',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s4_top',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงบน 3 ช่อง',
                  baseFormulaKey: 'af_mp_ext:sld:4:top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s4_bot',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงล่าง',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงล่าง 3 ช่อง',
                  baseFormulaKey: 'af_mp_ext:sld:4:bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s4_tb',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน-ล่าง',
                  subtitle: 'โมเดิร์น ไพร์ม A5 Series + ช่องแสงบนและล่าง',
                  baseFormulaKey: 'af_mp_ext:sld:4:tb',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน+ล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s6',
                  title: 'บานเลื่อนแบ่ง 6 เปิดกลาง (โมเดิร์น ไพร์ม)',
                  subtitle: 'เลื่อน 6 บาน เปิดกลาง · A5 Series',
                  baseFormulaKey: 'af_mp_ext:sld:6:none',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_s6_louver',
                  title: 'บานเลื่อนแบ่ง 6 เปิดกลาง บานเกล็ดทึบ (Louver เต็มบาน)',
                  subtitle: 'เลื่อน 6 บาน เปิดกลาง แผงลูกฟัก/บานเกล็ดทึบเต็มบาน',
                  baseFormulaKey: 'af_mp_ext:sld:6:none:louver',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_ds2',
                  title: 'ประตูบานเลื่อน 2 บาน (1.5 มม.)',
                  subtitle: 'ชุดประตู A5-022..A5-026 (1.5 มม.)',
                  baseFormulaKey: 'af_mp:ds2_15',
                ),
                PatternCardDef(
                  id: 'c2_af_mp_ds4',
                  title: 'ประตูบานเลื่อน 4 บาน เปิดกลาง (1.5 มม.)',
                  subtitle: 'ชุดประตู A5-022..A5-026 (1.5 มม.)',
                  baseFormulaKey: 'af_mp:ds4_15',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_af_mp_case',
              title: 'ชุดบานกระทุ้ง / บานเปิด / บานตาย โมเดิร์น ไพร์ม (1.2 มม.)',
              subtitle: 'ครบทั้งบานกระทุ้ง 19 แบบ · บานเปิด 20 แบบ · บานตาย 14 แบบ (A3 Series)',
              subTabs: [
                SubSystemDef(
                  id: 'c2_af_mp_tab_awn',
                  title: 'บานกระทุ้ง (19 แบบ)',
                  subtitle: 'บานกระทุ้ง 1–5 ช่อง พร้อมรุ่นไม่มีช่องแสง / บน / ล่าง / บน-ล่าง',
                  patterns: _buildAluframeAwningPatterns(isEuro: false),
                ),
                SubSystemDef(
                  id: 'c2_af_mp_tab_case',
                  title: 'บานเปิด (20 แบบ)',
                  subtitle: 'บานเปิด 1–5 ช่อง พร้อมรุ่นไม่มีช่องแสง / บน / ล่าง / บน-ล่าง',
                  patterns: _buildAluframeCasementPatterns(isEuro: false),
                ),
                SubSystemDef(
                  id: 'c2_af_mp_tab_fix',
                  title: 'บานตาย / ช่องแสง (14 แบบ)',
                  subtitle: 'บานติดตาย 1–5 ช่อง ช่องแสงบน และตาราง 3 แถว (1×3 ถึง 4×3)',
                  patterns: _buildAluframeFixedPatterns(isEuro: false),
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_af_sen',
              title: 'ชุดเฟรมสลิมภายในรุ่น SEN (ALUFRAME)',
              subtitle: 'เฟรมสลิม 1 ราง / 2 ราง (S1 Series)',
              patterns: [
                PatternCardDef(
                  id: 'c2_af_sen_1t',
                  title: 'บานเลื่อนสลิม SEN 1 ราง (1 บาน)',
                  subtitle: 'เฟรมบน S1-005-24 + เสาสลิม S1-011-20',
                  baseFormulaKey: 'af_mp:sen_1t',
                ),
                PatternCardDef(
                  id: 'c2_af_sen_2t',
                  title: 'บานเลื่อนสลิม SEN 2 ราง (2 บานสลับ)',
                  subtitle: 'เฟรมบน S1-006-24 + เสาสลิม S1-011-20',
                  baseFormulaKey: 'af_mp:sen_2t',
                ),
                PatternCardDef(
                  id: 'c2_af_sen_4p',
                  title: 'บานเลื่อนสลิม SEN 2 ราง (4 บานเปิดกลาง)',
                  subtitle: 'เฟรมบน S1-006-24 + ชนกลาง S1-002/003',
                  baseFormulaKey: 'af_mp:sen_4p',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c2_af_special',
              title: 'บานยก & ประตูวงกบไม้ (ALUFRAME)',
              subtitle: 'บานยก 16447R–16453R และประตูวงกบไม้ A4 Series',
              patterns: [
                PatternCardDef(
                  id: 'c2_af_hung',
                  title: 'หน้าต่างบานยก ALUFRAME',
                  subtitle: 'เฟรม 16452R + กรอบข้าง 16447R + มือจับ 16451R',
                  baseFormulaKey: 'af_mp:hung',
                ),
                PatternCardDef(
                  id: 'c2_af_wood_d1',
                  title: 'ประตูวงกบไม้ บานเปิดเดี่ยว (A4)',
                  subtitle: 'เฟรม A4-001-15 + กรอบบาน A4-002-15 + บังใบ A4-003-12',
                  baseFormulaKey: 'af_mp:wood_d1',
                ),
                PatternCardDef(
                  id: 'c2_af_wood_d2',
                  title: 'ประตูวงกบไม้ บานเปิดคู่ (A4)',
                  subtitle: 'เฟรม A4-001-15 + กรอบบาน A4-002-15 + บังใบคู่ A4-004-12',
                  baseFormulaKey: 'af_mp:wood_d2',
                ),
              ],
            ),
          ],
        ),
      ],
    ),

    // -------------------------------------------------------------------------
    // CATEGORY 3: ชุดยูโรโปรไฟล์
    // -------------------------------------------------------------------------
    CategoryDef(
      id: 'cat3_euro',
      title: 'ชุดยูโรโปรไฟล์',
      subtitle: 'ระบบโปรไฟล์มาตรฐานยูโรร่อง C-Groove',
      brands: [
        BrandDef(
          id: 'c3_orm_pano',
          title: 'ORM (Pano Suit)',
          subtitle: 'ระบบยูโรโปรไฟล์ Pano Suit',
          priceBrandKey: 'ORM',
          systems: [
            SubSystemDef(
              id: 'c3_orm_sliding',
              title: 'บานเลื่อน Pano Suit',
              patterns: [
                PatternCardDef(
                  id: 'c3_orm_s2_card',
                  title: 'บานเลื่อน 2 บาน',
                  baseFormulaKey: 'c3_orm_s2',
                  optionGroups: ormPanoSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_orm_s3_card',
                  title: 'บานเลื่อน 3 บาน',
                  baseFormulaKey: 'c3_orm_s3',
                  optionGroups: ormPanoSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_orm_s4_ctr_card',
                  title: 'บานเลื่อน 4 บาน เปิดกลาง',
                  baseFormulaKey: 'c3_orm_s4_center',
                  optionGroups: ormPanoSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_orm_s4_1w_card',
                  title: 'บานเลื่อน 4 บาน เปิดทางเดียว',
                  baseFormulaKey: 'c3_orm_s4_oneway',
                  optionGroups: ormPanoSlidingOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_orm_case',
              title: 'บานเปิด',
              patterns: [
                PatternCardDef(
                  id: 'c3_orm_case1_card',
                  title: 'บานเปิด · บานเดี่ยว',
                  baseFormulaKey: 'c3_orm_case1_chk',
                ),
                PatternCardDef(
                  id: 'c3_orm_case2_dis',
                  title: 'บานเปิด · บานคู่',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_orm_awn',
              title: 'บานกระทุ้ง',
              patterns: [
                PatternCardDef(
                  id: 'c3_orm_awn1_card',
                  title: 'บานกระทุ้ง · บานเดี่ยว',
                  baseFormulaKey: 'c3_orm_awn1_chk',
                ),
                PatternCardDef(
                  id: 'c3_orm_awn2_dis',
                  title: 'บานกระทุ้ง · บานคู่',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_orm_fixed_dis',
              title: 'บานตาย / ช่องแสง',
              enabled: false,
              disabledBadge: 'รออัปเดต',
            ),
            SubSystemDef(
              id: 'c3_orm_cw_dis',
              title: 'ผนังกระจก',
              enabled: false,
              disabledBadge: 'รออัปเดต',
            ),
          ],
        ),
        BrandDef(
          id: 'c3_fuji',
          title: 'Fuji Eurotech',
          subtitle: 'ระบบยูโรโปรไฟล์ Fuji Eurotech',
          priceBrandKey: 'FUJI',
          systems: [
            SubSystemDef(
              id: 'c3_fuji_sliding',
              title: 'บานเลื่อน',
              patterns: [
                PatternCardDef(
                  id: 'c3_fuji_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                  optionGroups: fujiSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s2_1s1f_card',
                  title: 'บานเลื่อน 2 บาน (เลื่อน 1 + ตาย 1)',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                  optionGroups: fujiSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s3_card',
                  title: 'บานเลื่อน 3 บาน',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                  optionGroups: fujiSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s4_ctr_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                  optionGroups: fujiSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_fuji_4t_int_card',
                  title: 'บานเลื่อน 4 ราง ภายใน',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_5t_int_card',
                  title: 'บานเลื่อน 5 ราง ภายใน',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s4_2t_card',
                  title: 'บานเลื่อน 4 บาน (2 ราง)',
                  baseFormulaKey: 'c3_fuji_s2_f7981_2t',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s4_3t_card',
                  title: 'บานเลื่อน 4 บาน (3 ราง)',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_s5_card',
                  title: 'บานเลื่อน 5 บาน',
                  baseFormulaKey: 'c3_fuji_s2_final',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                    id: 'c3_fuji_dis_1',
                    title: 'บานเลื่อนสลับ 2 + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_2',
                    title: 'บานเลื่อนสลับ 2 + ช่องแสงล่าง',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_3',
                    title: 'บานเลื่อน 3 บาน + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_4',
                    title: 'บานเลื่อน 3 บาน + ช่องแสงล่าง',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_5',
                    title: 'บานเลื่อนแบ่ง 4 + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_6',
                    title: 'บานเลื่อนแบ่ง 4 + ช่องแสงล่าง',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_7',
                    title: 'บานเลื่อน + บานตายข้างซ้าย',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_8',
                    title: 'บานเลื่อน + บานตายข้างขวา',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_9',
                    title: 'บานเลื่อนเข้ามุม 90° (2+2)',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_dis_10',
                    title: 'บานเลื่อนเข้ามุม 90° (3+3)',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
              ],
            ),
            SubSystemDef(
              id: 'c3_fuji_windows',
              title: 'บานกระทุ้ง / บานเปิด',
              patterns: [
                PatternCardDef(
                  id: 'c3_fuji_w1_card',
                  title: 'บานกระทุ้ง 1 บาน',
                  baseFormulaKey: 'c3_fuji_w1',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_w2_card',
                  title: 'บานกระทุ้ง 2 บาน / บานเปิดคู่',
                  baseFormulaKey: 'c3_fuji_w2',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_w1_mosq_card',
                  title: 'บานเปิด 1 บาน + มุ้งลวด',
                  baseFormulaKey: 'c3_fuji_w1_mosq',
                  tableMode: InputTableMode.fujiFourRow,
                ),
                PatternCardDef(
                  id: 'c3_fuji_w1_bot_card',
                  title: 'บานกระทุ้ง 1 บาน + บานตายล่าง',
                  baseFormulaKey: 'c3_fuji_w1_fixbot',
                  tableMode: InputTableMode.fujiFourRow,
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเปิด/กระทุ้ง (มม.)',
                ),
                PatternCardDef(
                  id: 'c3_fuji_w2_bot_card',
                  title: 'บานกระทุ้ง 2 บาน + บานตายล่าง',
                  baseFormulaKey: 'c3_fuji_w2_fixbot',
                  tableMode: InputTableMode.fujiFourRow,
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเปิด/กระทุ้ง (มม.)',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_fuji_doors_dis',
              title: 'ประตูบานเปิด',
              patterns: [
                PatternCardDef(
                    id: 'c3_fuji_d_dis1',
                    title: 'ประตูบานเปิดเดี่ยว',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_d_dis2',
                    title: 'ประตูบานเปิดคู่',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_d_dis3',
                    title: 'ประตูบานเปิดเดี่ยว + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_d_dis4',
                    title: 'ประตูบานเปิดคู่ + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_d_dis5',
                    title: 'ประตูบานเปิด + ช่องแสงข้าง',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_d_dis6',
                    title: 'ประตูบานเปิดคู่ + ช่องแสงข้าง',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
              ],
            ),
            SubSystemDef(
              id: 'c3_fuji_fix_dis',
              title: 'บานฟิกตาย',
              patterns: [
                PatternCardDef(
                    id: 'c3_fuji_f_dis1',
                    title: 'บานฟิกเดี่ยว',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_f_dis2',
                    title: 'บานฟิกแบ่ง 2',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_f_dis3',
                    title: 'บานฟิกแบ่ง 3',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_f_dis4',
                    title: 'บานฟิกแบ่ง 4',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
                PatternCardDef(
                    id: 'c3_fuji_f_dis5',
                    title: 'บานฟิกเข้ามุม 90°',
                    enabled: false,
                    disabledBadge: 'รอสูตรคำนวณ'),
              ],
            ),
            SubSystemDef(
              id: 'c3_fuji_wood_dis',
              title: 'ประตูวงกบไม้',
              enabled: false,
              disabledBadge: 'ระบบนี้อยู่ระหว่างจัดทำ',
            ),
          ],
        ),
        BrandDef(
          id: 'c3_alumet_iconiq',
          title: 'ALUMET (Iconiq Euro)',
          subtitle: 'ระบบยูโรโปรไฟล์ ICONIQ · บานเลื่อน บานเปิด กระทุ้ง ประตู 11 แบบ บานติดตาย',
          priceBrandKey: 'ALUMET',
          systems: [
            SubSystemDef(
              id: 'c3_alu_sliding',
              title: 'บานเลื่อน ICONIQ (17 แบบ)',
              patterns: [
                const PatternCardDef(
                  id: 'c3_alu_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c3_alu_s2',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s2_in_mosq_card',
                  title: 'ประตูบานเลื่อนภายใน + มุ้ง',
                  baseFormulaKey: 'c3_alu_s2_door_in_mosq',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s2_top_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน',
                  baseFormulaKey: 'c3_alu_s2_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s3_card',
                  title: 'บานเลื่อน 3 บาน',
                  baseFormulaKey: 'c3_alu_s3',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s4_ctr_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
                  baseFormulaKey: 'c3_alu_s4_ctr',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s4_ctr_top_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน',
                  baseFormulaKey: 'c3_alu_s4_ctr_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s4_1w_card',
                  title: 'บานเลื่อน 4 บาน เปิดทางเดียว',
                  baseFormulaKey: 'c3_alu_s4_1w',
                  optionGroups: iconiqSlidingOptions,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s4_1w_top_card',
                  title: 'บานเลื่อน 4 บาน เปิดทางเดียว + ช่องแสงบน',
                  baseFormulaKey: 'c3_alu_s4_1w_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.)',
                  optionGroups: iconiqSlidingOptions,
                ),
                ..._buildAlumetExtendedSlidingCards(
                  prefix: 'c3_alu',
                  seriesKey: 'iq',
                  slidingOptions: iconiqSlidingOptions,
                  includeS3Top: true,
                ),
                const PatternCardDef(
                  id: 'c3_alu_s6_corner_dis',
                  title: 'บานเลื่อนแบ่ง 6 เปิดกลางชนมุม 90°',
                  enabled: false,
                  disabledBadge: 'รออัปเดต',
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_alu_casement',
              title: 'หน้าต่างบานเปิด ICONIQ (20 แบบ)',
              subtitle: '1–5 บาน · ไม่มีช่องแสง / +ช่องแสงบน / +ช่องแสงล่าง / +บน-ล่าง',
              subTabs: _buildAlumetCasementSubTabs(
                prefix: 'c3_alu',
                seriesKey: 'iq',
                existingBySlot: const {
                  '1_plain': PatternCardDef(
                    id: 'c3_alu_case1_card',
                    title: 'หน้าต่างบานเปิดเดี่ยว',
                    baseFormulaKey: 'c3_alu_case1',
                  ),
                  '2_plain': PatternCardDef(
                    id: 'c3_alu_case2_card',
                    title: 'หน้าต่างบานเปิดคู่ · เปิดกลางโล่ง',
                    baseFormulaKey: 'c3_alu_case2',
                  ),
                },
              ),
            ),
            SubSystemDef(
              id: 'c3_alu_awning',
              title: 'หน้าต่างบานกระทุ้ง ICONIQ (14 แบบ)',
              subtitle: '1–5 บาน · ไม่มีช่องแสง / +ช่องแสงบน / +ช่องแสงล่าง',
              subTabs: _buildAlumetAwningSubTabs(
                prefix: 'c3_alu',
                seriesKey: 'iq',
                existingBySlot: const {
                  '1_plain': PatternCardDef(
                    id: 'c3_alu_awn1_card',
                    title: 'บานกระทุ้ง 1 บาน',
                    baseFormulaKey: 'c3_alu_awn1',
                  ),
                  '1_bot': PatternCardDef(
                    id: 'c3_alu_awn1_bot_card',
                    title: 'บานกระทุ้งเดี่ยว + ช่องแสงล่าง',
                    baseFormulaKey: 'c3_alu_awn1_bot',
                    auxType: AuxDimensionType.refHeightH1,
                    auxLabel: 'H1 ความสูงส่วนบานกระทุ้ง (มม.)',
                  ),
                },
              ),
            ),
            SubSystemDef(
              id: 'c3_alu_doors',
              title: 'ประตูบานเปิด ICONIQ (11 แบบ)',
              subtitle: 'ประตูเดี่ยว-คู่ · กระจก / เกล็ดอลูมิเนียม · ช่องแสงข้าง / บน / โค้งครึ่งวงกลม',
              patterns: _buildIconiqSwingDoorCards(),
            ),
            SubSystemDef(
              id: 'c3_alu_fixed',
              title: 'บานติดตาย / ช่องแสง ICONIQ (14 แบบ)',
              subtitle: '1–5 ช่อง · แถวเดียว / +ช่องแสงบน / +ช่องแสงบน-ล่าง',
              subTabs: _buildAlumetFixedSubTabs(
                prefix: 'c3_alu',
                seriesKey: 'iq',
              ),
            ),
          ],
        ),
        BrandDef(
          id: 'c3_smartplus_euro',
          title: 'SMART PLUS (Euro)',
          subtitle: 'ระบบบานเลื่อน บานเปิด และประตู EURO PROFILE',
          priceBrandKey: 'SMART_PLUS',
          systems: [
            SubSystemDef(
              id: 'c3_sp_sliding_hub',
              title: 'ชุดบานเลื่อน EURO',
              subTabs: [
                SubSystemDef(
                  id: 'c3_sp_45_tab',
                  title: 'เฟรมประกอบ 45°',
                  patterns: [
                    PatternCardDef(
                      id: 'c3_sp_s2_2t_card',
                      title: 'บานเลื่อน 2 ราง แบ่ง 2',
                      baseFormulaKey: 'c3_sp_s2',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s4_2t_card',
                      title: 'บานเลื่อน 2 ราง แบ่ง 4',
                      baseFormulaKey: 'c3_sp_s4_2t',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s2_3t_45_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 2',
                      baseFormulaKey: 'c3_sp_s2_3t',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s3_3t_euro_card',
                      title: 'ชุดบานเลื่อน EURO 3 ราง แบ่ง 3',
                      baseFormulaKey: 'c3_sp_s3_3t_euro',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s4_3t_45_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 4',
                      baseFormulaKey: 'c3_sp_s4_3t',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s4_4t_card',
                      title: 'บานเลื่อน 4 ราง แบ่ง 4',
                      baseFormulaKey: 'c3_sp_s4_4t',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s2_3t_sec_card',
                      title: 'ชุดบานเลื่อน EURO 3 ราง (มุ้งนิรภัย) แบ่ง 2',
                      baseFormulaKey: 'c3_sp_s2_3t_sec',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_s4_3t_sec_card',
                      title: 'ชุดบานเลื่อน EURO 3 ราง (มุ้งนิรภัย) แบ่ง 4',
                      baseFormulaKey: 'c3_sp_s4_3t_sec',
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_corner_dis',
                      title: 'บานเลื่อน 3 ราง เข้ามุม 90°',
                      enabled: false,
                      disabledBadge: 'รออัปเดต',
                    ),
                  ],
                ),
                SubSystemDef(
                  id: 'c3_sp_90_tab',
                  title: 'เฟรมประกอบ 90°',
                  patterns: [
                    PatternCardDef(
                      id: 'c3_sp_90_s2_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 2',
                      baseFormulaKey: 'c3_sp_90_s2',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_90_s2_top_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 2 + ช่องแสงบน',
                      baseFormulaKey: 'c3_sp_90_s2_top',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_90_s3_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 3',
                      baseFormulaKey: 'c3_sp_90_s3',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_90_s3_top_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 3 + ช่องแสงบน',
                      baseFormulaKey: 'c3_sp_90_s3_top',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_90_s4_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 4',
                      baseFormulaKey: 'c3_sp_s4_3t',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                    PatternCardDef(
                      id: 'c3_sp_90_s4_top_card',
                      title: 'บานเลื่อน 3 ราง แบ่ง 4 + ช่องแสงบน',
                      baseFormulaKey: 'c3_sp_90_s4_top',
                      tableMode: InputTableMode.smartPlus90FourCol,
                      optionGroups: smartPlusEuroSlidingOptions,
                    ),
                  ],
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_sp_windows',
              title: 'บานเปิด / กระทุ้ง EURO',
              patterns: [
                PatternCardDef(
                  id: 'c3_sp_win1_top_card',
                  title: 'บานเปิดเดี่ยว + ช่องแสงบน',
                  baseFormulaKey: 'c3_sp_win1_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเปิด (มม.)',
                  optionGroups: smartPlusEuroWinTopOptions,
                ),
                PatternCardDef(
                  id: 'c3_sp_win2_card',
                  title: 'บานเปิดคู่ไม่มีเสากลาง',
                  baseFormulaKey: 'c3_sp_win2',
                  optionGroups: smartPlusEuroWinOptions,
                ),
                PatternCardDef(
                  id: 'c3_sp_win2_top_card',
                  title: 'บานเปิดคู่ไม่มีเสากลาง + ช่องแสงบน',
                  baseFormulaKey: 'c3_sp_win2_top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเปิดคู่ (มม.)',
                  optionGroups: smartPlusEuroWinTopOptions,
                ),
                PatternCardDef(
                    id: 'c3_sp_w_sec1_dis',
                    title: 'หน้าต่างบานเปิดเดี่ยว มุ้งนิรภัย',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c3_sp_w_sec2_dis',
                    title: 'หน้าต่างบานเปิดคู่ มุ้งนิรภัย',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c3_sp_w_sec3_dis',
                    title: 'หน้าต่างบานกระทุ้ง มุ้งนิรภัย',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c3_sp_w_fix_dis',
                    title: 'บานติดตาย EURO',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
              ],
            ),
            SubSystemDef(
              id: 'c3_sp_doors',
              title: 'ประตูบานเปิด EURO',
              patterns: [
                PatternCardDef(
                  id: 'c3_sp_door1_card',
                  title: 'ประตูบานเปิดเดี่ยว',
                  baseFormulaKey: 'c3_sp_door1',
                  optionGroups: smartPlusEuroDoorOptions,
                ),
                PatternCardDef(
                  id: 'c3_sp_door2_card',
                  title: 'ประตูบานเปิดคู่ไม่มีเสากลาง',
                  baseFormulaKey: 'c3_sp_door2',
                  optionGroups: smartPlusEuroDoorOptions,
                ),
                PatternCardDef(
                    id: 'c3_sp_door1_top_dis',
                    title: 'ประตูบานเปิดเดี่ยว + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
                PatternCardDef(
                    id: 'c3_sp_door2_top_dis',
                    title: 'ประตูบานเปิดคู่ + ช่องแสงบน',
                    enabled: false,
                    disabledBadge: 'รออัปเดต'),
              ],
            ),
          ],
        ),
        BrandDef(
          id: 'c3_uai_euro_dis',
          title: 'UAI (Euro)',
          subtitle: 'ระบบยูโรโปรไฟล์ UAI',
          priceBrandKey: 'UAI',
          enabled: false,
          disabledBadge: 'รออัปเดต',
        ),
        BrandDef(
          id: 'c3_aluframe_euro',
          title: 'ALUFRAME (อลูเฟรม)',
          subtitle: 'ระบบบานเลื่อน บานกระทุ้ง บานเปิด และบานตายยูโร ALUFRAME (Euro Prime)',
          priceBrandKey: 'ALUFRAME',
          systems: [
            SubSystemDef(
              id: 'c3_af_sliding',
              title: 'บานเลื่อน ALUFRAME (Euro Prime)',
              subtitle: 'ครบชุดบานเลื่อน 2/3/4/6 บาน พร้อมช่องแสงบน-ล่าง และเกล็ดล่าง (13 แบบ)',
              patterns: const [
                PatternCardDef(
                  id: 'c3_af_s2_card',
                  title: 'บานเลื่อนสลับ 2 บาน',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_af_s2_top_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงบน',
                  baseFormulaKey: 'af_euro_ext:sld:2:top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s2_bot_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงล่าง',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงล่าง',
                  baseFormulaKey: 'af_euro_ext:sld:2:bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s2_tb_card',
                  title: 'บานเลื่อนสลับ 2 บาน + ช่องแสงบน-ล่าง',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงบนและล่าง',
                  baseFormulaKey: 'af_euro_ext:sld:2:tb',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน+ล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s3_card',
                  title: 'บานเลื่อน 3 บาน',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_af_s4_ctr_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_af_s4_top_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงบน 3 ช่อง',
                  baseFormulaKey: 'af_euro_ext:sld:4:top',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s4_bot_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงล่าง',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงล่าง 3 ช่อง',
                  baseFormulaKey: 'af_euro_ext:sld:4:bot',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s4_tb_card',
                  title: 'บานเลื่อนแบ่ง 4 เปิดกลาง + ช่องแสงบน-ล่าง',
                  subtitle: 'ยูโร ไพร์ม A1 Series + ช่องแสงบนและล่าง',
                  baseFormulaKey: 'af_euro_ext:sld:4:tb',
                  auxType: AuxDimensionType.refHeightH1,
                  auxLabel: 'H1 ความสูงส่วนบานเลื่อน (มม.) · ช่องแสงบน+ล่าง = H − H1',
                ),
                PatternCardDef(
                  id: 'c3_af_s4_std_card',
                  title: 'บานเลื่อนมาตรฐาน 4 บาน',
                  warningBadge: 'รางตบรอยืนยัน',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_af_s6_ctr_card',
                  title: 'บานเลื่อนแบ่ง 6 เปิดกลาง',
                  warningBadge: 'รางตบรอยืนยัน',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
                PatternCardDef(
                  id: 'c3_af_s6_louver_card',
                  title: 'บานเลื่อนแบ่ง 6 เปิดกลาง บานเกล็ดทึบ (Louver เต็มบาน)',
                  subtitle: 'ยูโร ไพร์ม A1 Series 3 ราง + แผงลูกฟัก/บานเกล็ดทึบเต็มบาน',
                  baseFormulaKey: 'af_euro_ext:sld:6:none:louver',
                ),
                PatternCardDef(
                  id: 'c3_af_s4_flush_card',
                  title: 'บานเลื่อน 4 บาน รางฝังพื้น',
                  warningBadge: 'รางตบรอยืนยัน',
                  baseFormulaKey: 'c3_af_s2',
                  optionGroups: aluframeSlidingOptions,
                ),
              ],
            ),
            SubSystemDef(
              id: 'c3_af_casement_hub',
              title: 'บานกระทุ้ง / บานเปิด / บานตาย (Euro Prime)',
              subtitle: 'ครบทั้งบานกระทุ้ง 19 แบบ · บานเปิด 20 แบบ · บานตาย 14 แบบ (A2 Series)',
              subTabs: [
                SubSystemDef(
                  id: 'c3_af_tab_awn2',
                  title: 'บานกระทุ้ง (19 แบบ)',
                  subtitle: 'บานกระทุ้ง 1–5 ช่อง พร้อมรุ่นไม่มีช่องแสง / บน / ล่าง / บน-ล่าง',
                  patterns: _buildAluframeAwningPatterns(isEuro: true),
                ),
                SubSystemDef(
                  id: 'c3_af_tab_case2',
                  title: 'บานเปิด (20 แบบ)',
                  subtitle: 'บานเปิด 1–5 ช่อง พร้อมรุ่นไม่มีช่องแสง / บน / ล่าง / บน-ล่าง',
                  patterns: _buildAluframeCasementPatterns(isEuro: true),
                ),
                SubSystemDef(
                  id: 'c3_af_tab_fix',
                  title: 'บานตาย / ช่องแสง (14 แบบ)',
                  subtitle: 'บานติดตาย 1–5 ช่อง ช่องแสงบน และตาราง 3 แถว (1×3 ถึง 4×3)',
                  patterns: _buildAluframeFixedPatterns(isEuro: true),
                ),
              ],
            ),
          ],
        ),
      ],
    ),

    // -------------------------------------------------------------------------
    // CATEGORY 4: ระบบบานเฟี้ยม (All 136 Active Cards + Disabled Badges!)
    // -------------------------------------------------------------------------
    CategoryDef(
      id: 'cat4_folding',
      title: 'ระบบบานเฟี้ยม',
      subtitle: 'ระบบบานเฟี้ยมยูโรและชุดพัฒนาครบทุกผังการจัดบาน',
      brands: [
        BrandDef(
          id: 'c4_orm_fold',
          title: 'ORM Euro Folding',
          subtitle: 'ORM PANO SUIT Folding (เฟรม 90 mm และ 101.6 mm)',
          priceBrandKey: 'ORM',
          systems: [
            SubSystemDef(
              id: 'c4_orm_90_sys',
              title: 'เฟรม 90 mm (805-01 / 02 / 03)',
              subtitle: '16 รูปแบบการจัดบาน (2-2-0 ถึง 8-4-4)',
              patterns: _buildOrmFoldingCards(is101Mm: false),
            ),
            SubSystemDef(
              id: 'c4_orm_101_sys',
              title: 'เฟรม 101.6 mm (805-12 / 13 / 14)',
              subtitle: '16 รูปแบบการจัดบาน (2-2-0 ถึง 8-4-4)',
              patterns: _buildOrmFoldingCards(is101Mm: true),
            ),
          ],
        ),
        BrandDef(
          id: 'c4_fuji_fold',
          title: 'Fuji Eurotech Folding',
          subtitle: 'รางมาตรฐาน และ ราง U (2-2-0 ถึง 10-5-5)',
          priceBrandKey: 'FUJI',
          systems: [
            SubSystemDef(
              id: 'c4_fuji_std_sys',
              title: 'รางมาตรฐาน (F7969)',
              subtitle: '32 รูปแบบการจัดบาน',
              patterns: _buildFujiFoldingCards(isUTrack: false),
            ),
            SubSystemDef(
              id: 'c4_fuji_u_sys',
              title: 'ราง U (F7932)',
              subtitle: '32 รูปแบบการจัดบาน',
              patterns: _buildFujiFoldingCards(isUTrack: true),
            ),
          ],
        ),
        const BrandDef(
          id: 'c4_schimmer_fold',
          title: 'SMS SCHIMMER',
          subtitle: 'HOMELIFE 240 — บานเฟี้ยมเปิดออกนอก',
          priceBrandKey: 'SCHIMMER',
          directPatterns: [
            PatternCardDef(
              id: 'c4_sch_2l_card',
              title: 'บานเฟี้ยม 2 บาน เปิดซ้าย (2L)',
              baseFormulaKey: 'c4_sch',
            ),
            PatternCardDef(
              id: 'c4_sch_3_1l2r_card',
              title: 'บานเฟี้ยม 3 บาน ซ้าย 1 · ขวา 2 (1L-2R)',
              baseFormulaKey: 'c4_sch_3_1l2r',
            ),
            PatternCardDef(
              id: 'c4_sch_3_3l_card',
              title: 'บานเฟี้ยม 3 บาน เปิดซ้าย (3L)',
              baseFormulaKey: 'c4_sch_3_3l',
            ),
            PatternCardDef(
              id: 'c4_sch_4_1l3r_card',
              title: 'บานเฟี้ยม 4 บาน ซ้าย 1 · ขวา 3 (1L-3R)',
              baseFormulaKey: 'c4_sch_4_1l3r',
            ),
            PatternCardDef(
              id: 'c4_sch_4_2l2r_card',
              title: 'บานเฟี้ยม 4 บาน ซ้าย 2 · ขวา 2 (2L-2R)',
              baseFormulaKey: 'c4_sch_4_2l2r',
            ),
            PatternCardDef(
              id: 'c4_sch_4_4l_card',
              title: 'บานเฟี้ยม 4 บาน เปิดซ้าย (4L)',
              baseFormulaKey: 'c4_sch_4_4l',
            ),
            PatternCardDef(
              id: 'c4_sch_5_4l1r_card',
              title: 'บานเฟี้ยม 5 บาน ซ้าย 4 · ขวา 1 (4L-1R)',
              foldingFamily: 'sch240',
              foldingTotalPanels: 5,
              foldingLeftPanels: 4,
              foldingRightPanels: 1,
            ),
          ],
        ),
        BrandDef(
          id: 'c4_smartplus_fold',
          title: 'SMART PLUS (บานเฟี้ยม EURO)',
          subtitle: 'ชุดบานเฟี้ยม EURO 19 รูปแบบ',
          priceBrandKey: 'SMART_PLUS',
          directPatterns: _buildSmartPlusFoldingCards(),
        ),
        BrandDef(
          id: 'c4_alumet_fold',
          title: 'ALUMET (Smart X Folding)',
          subtitle: 'Smart X Folding 16 รูปแบบ',
          priceBrandKey: 'ALUMET',
          directPatterns: _buildAlumetFoldingCards(),
        ),
        const BrandDef(
          id: 'c4_aluframe_fold',
          title: 'ALUFRAME (บานเฟี้ยม)',
          subtitle: 'ชุดบานเฟี้ยมเฟรม 101.6 มม. (16434) · 8 รูปแบบ (2–8 บาน)',
          priceBrandKey: 'ALUFRAME',
          directPatterns: [
            PatternCardDef(
              id: 'c4_af_fold_2_2_0',
              title: 'บานเฟี้ยม ALUFRAME 2-2-0 (เปิดข้างเดียว 2 บาน)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:2_2_0',
              foldingTotalPanels: 2,
              foldingLeftPanels: 2,
              foldingRightPanels: 0,
            ),
            PatternCardDef(
              id: 'c4_af_fold_3_3_0',
              title: 'บานเฟี้ยม ALUFRAME 3-3-0 (เปิดข้างเดียว 3 บาน)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:3_3_0',
              foldingTotalPanels: 3,
              foldingLeftPanels: 3,
              foldingRightPanels: 0,
            ),
            PatternCardDef(
              id: 'c4_af_fold_4_2_2',
              title: 'บานเฟี้ยม ALUFRAME 4-2-2 (เปิดกลาง ซ้าย 2 · ขวา 2)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:4_2_2',
              foldingTotalPanels: 4,
              foldingLeftPanels: 2,
              foldingRightPanels: 2,
            ),
            PatternCardDef(
              id: 'c4_af_fold_4_3_1',
              title: 'บานเฟี้ยม ALUFRAME 4-3-1 (ซ้าย 3 · ขวา 1)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:4_3_1',
              foldingTotalPanels: 4,
              foldingLeftPanels: 3,
              foldingRightPanels: 1,
            ),
            PatternCardDef(
              id: 'c4_af_fold_5_5_0',
              title: 'บานเฟี้ยม ALUFRAME 5-5-0 (เปิดข้างเดียว 5 บาน)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:5_5_0',
              foldingTotalPanels: 5,
              foldingLeftPanels: 5,
              foldingRightPanels: 0,
            ),
            PatternCardDef(
              id: 'c4_af_fold_6_3_3',
              title: 'บานเฟี้ยม ALUFRAME 6-3-3 (เปิดกลาง ซ้าย 3 · ขวา 3)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:6_3_3',
              foldingTotalPanels: 6,
              foldingLeftPanels: 3,
              foldingRightPanels: 3,
            ),
            PatternCardDef(
              id: 'c4_af_fold_6_5_1',
              title: 'บานเฟี้ยม ALUFRAME 6-5-1 (ซ้าย 5 · ขวา 1)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:6_5_1',
              foldingTotalPanels: 6,
              foldingLeftPanels: 5,
              foldingRightPanels: 1,
            ),
            PatternCardDef(
              id: 'c4_af_fold_8_4_4',
              title: 'บานเฟี้ยม ALUFRAME 8-4-4 (เปิดกลาง ซ้าย 4 · ขวา 4)',
              subtitle: 'เฟรม 16434/16435/16436 + กรอบบาน 16457R',
              baseFormulaKey: 'af_fold:8_4_4',
              foldingTotalPanels: 8,
              foldingLeftPanels: 4,
              foldingRightPanels: 4,
            ),
          ],
        ),
        const BrandDef(
          id: 'c4_uai_fold_dis',
          title: 'UAI Folding',
          subtitle: 'ระบบบานเฟี้ยม UAI',
          priceBrandKey: 'UAI',
          enabled: false,
          disabledBadge: 'กำหนดทดสอบ 23 ต.ค. 2569',
        ),
      ],
    ),

    // -------------------------------------------------------------------------
    // CATEGORY 5: บานเปลือย / Shower (VVP + RP Steel Glass — 4 Shower + 25 Frameless)
    // -------------------------------------------------------------------------
    CategoryDef(
      id: 'cat5_shower',
      title: 'บานเปลือย / Shower',
      subtitle: 'ชุดฉากกั้นอาบน้ำ (4 แบบ) · ประตูบานเปลือย (25 แบบ) · ประตูออโต้บานเปลือย (5 แบบ)',
      brands: [
        BrandDef(
          id: 'c5_vvp',
          title: 'VVP',
          subtitle: 'โช้คฝังพื้น · บานเปลือย · ประตูออโต้บานเปลือย · ชาวเวอร์ VVP (4+25+5 แบบ)',
          priceBrandKey: 'VVP',
          systems: _buildCat5BrandSystems(brandPrefix: 'c5_vvp', brandKey: 'VVP'),
        ),
        BrandDef(
          id: 'c5_rp',
          title: 'RP Steel Glass',
          subtitle: 'ชาวเวอร์ · บานเปลือย · ประตูออโต้บานเปลือย RP Steel Glass (4+25+5 แบบ)',
          priceBrandKey: 'RP',
          systems: _buildCat5BrandSystems(brandPrefix: 'c5_rp', brandKey: 'RP'),
        ),
      ],
    ),
  ];

  static List<OptionGroupDef> _cat5ShowerOptions(String brandKey) {
    final isRp = brandKey == 'RP';
    return [
      if (isRp)
        const OptionGroupDef(
          id: 'shower_finish',
          title: 'สีชุดอุปกรณ์สเตนเลส RP',
          choices: [
            OptionChoice(id: 'ss', label: 'สเตนเลสเงา / ด้าน'),
            OptionChoice(id: 'black', label: 'สีดำด้าน (B)'),
            OptionChoice(id: 'gold', label: 'สีทองเงา (G)'),
          ],
          defaultValue: 'ss',
        ),
      const OptionGroupDef(
        id: 'stabilizer_bar',
        title: 'คานกันแกว่งบน (ท่อสเตนเลส)',
        choices: [
          OptionChoice(id: 'yes', label: 'ใส่คานกันแกว่ง'),
          OptionChoice(id: 'no', label: 'ไม่ใส่คานกันแกว่ง'),
        ],
        defaultValue: 'yes',
      ),
      const OptionGroupDef(
        id: 'u_channel',
        title: 'การยึดกระจกบานติดตาย',
        choices: [
          OptionChoice(id: 'clamps', label: 'ตัวหนีบกระจก (0 เส้นอลูมิเนียม)'),
          OptionChoice(id: 'u_alu', label: 'เสริมรางอลูมิเนียมตัวยู'),
        ],
        defaultValue: 'clamps',
      ),
    ];
  }

  static List<OptionGroupDef> _cat5FramelessOptions(
    String brandKey, {
    required bool hasDoor,
  }) {
    return [
      if (hasDoor)
        const OptionGroupDef(
          id: 'frameless_closer',
          title: 'รุ่นโช้คประตูบานเปลือย',
          choices: [
            OptionChoice(id: 'FC 34', label: 'โช้คฝังพื้น FC 34 (มาตรฐาน)'),
            OptionChoice(id: 'FC 49', label: 'โช้คฝังพื้น FC 49 (บานใหญ่ Heavy Duty)'),
            OptionChoice(id: 'OC 35', label: 'โช้คบนฝังวงกบ OC 35'),
          ],
          defaultValue: 'FC 34',
        ),
      const OptionGroupDef(
        id: 'u_channel',
        title: 'การยึดกระจกบานติดตาย',
        choices: [
          OptionChoice(id: 'clamps', label: 'ไม่ใช้รางอลูมิเนียม (0 เส้น)'),
          OptionChoice(id: 'u_alu', label: 'เสริมรางอลูมิเนียมตัวยู'),
        ],
        defaultValue: 'clamps',
      ),
    ];
  }

  static List<SubSystemDef> _buildCat5BrandSystems({
    required String brandPrefix,
    required String brandKey,
  }) {
    final shwOpts = _cat5ShowerOptions(brandKey);
    final flDoorOpts = _cat5FramelessOptions(brandKey, hasDoor: true);
    final flFixedOpts = _cat5FramelessOptions(brandKey, hasDoor: false);

    PatternCardDef shw(String num2, String title, String subtitle) =>
        PatternCardDef(
          id: '${brandPrefix}_shw_$num2',
          title: title,
          subtitle: subtitle,
          baseFormulaKey: 'c5_shw:$brandKey:$num2',
          optionGroups: shwOpts,
        );

    PatternCardDef fl(
      String num2,
      String title,
      String subtitle, {
      bool hasTransom = false,
      bool hasDoor = true,
    }) =>
        PatternCardDef(
          id: '${brandPrefix}_fl_$num2',
          title: title,
          subtitle: subtitle,
          baseFormulaKey: 'c5_fl:$brandKey:$num2',
          auxType:
              hasTransom ? AuxDimensionType.refHeightH1 : AuxDimensionType.none,
          auxLabel: hasTransom ? 'ความสูงบานประตู H1 (มม.)' : null,
          optionGroups: hasDoor ? flDoorOpts : flFixedOpts,
        );

    return [
      SubSystemDef(
        id: '${brandPrefix}_shower_sys',
        title: 'ชุดชาวเวอร์ (ฉากกั้นอาบน้ำ · 4 แบบ)',
        subtitle: 'บานเปิดเดี่ยว · บานติดตาย Walk-in · 2 ช่อง · 3 ช่อง',
        patterns: [
          shw('01', 'ฉากกั้นอาบน้ำ 3 ช่อง (ติดตาย + บานเปิดกลาง + ติดตาย)',
              'F + D + F · บานพับกระจก-กระจก 180° + ตัวหนีบ 8 ตัว'),
          shw('02', 'ฉากกั้นอาบน้ำบานติดตายเดี่ยว (Walk-in 1 ช่อง)',
              'Fixed 1 ช่อง · ตัวหนีบผนัง-พื้น 5 ตัว + คานกันแกว่ง'),
          shw('03', 'ฉากกั้นอาบน้ำ 2 ช่อง (บานเปิด + ติดตาย 1 ข้าง)',
              'D + F · บานพับผนัง-กระจก + ตัวหนีบ 4 ตัว'),
          shw('04', 'ประตูห้องอาบน้ำบานเปิดเดี่ยว (เข้าช่องผนัง)',
              'Door 1 ช่อง · บานพับผนัง-กระจก 2 ตัว + ยางกันน้ำ'),
        ],
      ),
      SubSystemDef(
        id: '${brandPrefix}_frameless_sys',
        title: 'ชุดบานเปลือย (ประตูฟิตติ้ง · 25 แบบ)',
        subtitle: 'ครบทั้ง 25 รูปแบบบานเดี่ยว บานคู่ ช่องแสงบน และผนังกระจกเปลือย',
        subTabs: [
          SubSystemDef(
            id: '${brandPrefix}_fl_tab_basic',
            title: 'บานเดี่ยว & คู่ (8 แบบ)',
            subtitle: 'ประตูบานเปลือยเดี่ยว/คู่ และแบบมีช่องแสงบน',
            patterns: [
              fl('17', 'ประตูบานเปลือยเดี่ยว (เข้าช่องผนัง · แบบซ้าย)',
                  '1 บานเปิด · โช้ค 1 ชุด · FT10/FT20/AT190/FL50'),
              fl('18', 'ประตูบานเปลือยเดี่ยว (เข้าช่องผนัง · แบบขวา)',
                  '1 บานเปิด · โช้ค 1 ชุด · FT10/FT20/AT190/FL50'),
              fl('15', 'ประตูบานเปลือยเดี่ยว + ช่องแสงบน (ซ้าย)',
                  '1 บานเปิด + ช่องแสงบน · ตัวหนีบช่องแสง FT30',
                  hasTransom: true),
              fl('16', 'ประตูบานเปลือยเดี่ยว + ช่องแสงบน (ขวา)',
                  '1 บานเปิด + ช่องแสงบน · FT30 + FT42',
                  hasTransom: true),
              fl('03', 'ประตูบานเปลือยคู่ (เข้าช่องผนัง · มาตรฐาน)',
                  '2 บานเปิด · โช้ค 2 ชุด · FT10/FT20/AT190/FL50'),
              fl('04', 'ประตูบานเปลือยคู่ (เข้าช่องผนัง · ล็อคพื้นคู่)',
                  '2 บานเปิด · โช้ค 2 ชุด · ฟิตติ้งเต็มชุด 4 มุม'),
              fl('02', 'ประตูบานเปลือยคู่ + ช่องแสงบน (FT30)',
                  '2 บานเปิด + ช่องแสงบน · ตัวหนีบช่องแสง FT30 คู่',
                  hasTransom: true),
              fl('25', 'ประตูบานเปลือยคู่ + ช่องแสงบน (FT30 + FT42)',
                  '2 บานเปิด + ช่องแสงบน · เสริมตัวหนีบมุมบน FT42',
                  hasTransom: true),
            ],
          ),
          SubSystemDef(
            id: '${brandPrefix}_fl_tab_single_fix',
            title: 'เดี่ยว + ติดตาย (11 แบบ)',
            subtitle: 'ประตูบานเปลือยเดี่ยวร่วมกับบานติดตายข้าง 1–4 ช่อง',
            patterns: [
              fl('13', 'ประตูเดี่ยว + บานติดตาย 1 ข้าง (2 ช่อง · ชิดผนัง)',
                  'D + F · โช้ค 1 ชุด · FT10/FT20/AT190/FL50'),
              fl('14', 'ประตูเดี่ยว + บานติดตาย 1 ข้าง (2 ช่อง · เปิดชนบานฟิก)',
                  'D + F · โช้ค 1 ชุด · ยึดบานติดตายข้าง'),
              fl('10', 'ประตูเดี่ยว + ช่องแสงบน + ติดตาย 1 ข้าง (FT40)',
                  'D/Top + F · ตัวหนีบ 3 ทาง FT40 กลาง',
                  hasTransom: true),
              fl('11', 'ประตูเดี่ยว + ช่องแสงบน + ติดตาย 1 ข้าง (FT30 + FT40)',
                  'D/Top + F · ตัวหนีบช่องแสงซ้าย-ขวา FT30/FT40',
                  hasTransom: true),
              fl('07', 'ประตูเดี่ยวกลาง + ติดตายซ้าย-ขวา (3 ช่อง · แบบ A)',
                  'F + D + F · ไม่มีช่องแสงบน'),
              fl('08', 'ประตูเดี่ยวกลาง + ติดตายซ้าย-ขวา (3 ช่อง · แบบ B)',
                  'F + D + F · เสริมตัวหนีบยึดบานติดตายข้าง'),
              fl('09', 'ประตูเดี่ยวกลาง + ติดตายซ้าย-ขวา (3 ช่อง · บานเปิดขวา)',
                  'F + D + F · บานพับโช้คฝั่งขวา'),
              fl('05', 'ประตูเดี่ยวกลาง + ช่องแสงบน + ติดตายซ้าย-ขวา (FT40)',
                  'F + D/Top + F · ตัวหนีบ FT40 + FT42',
                  hasTransom: true),
              fl('06', 'ประตูเดี่ยวกลาง + ช่องแสงบน + ติดตายซ้าย-ขวา (FT41 มีครีบ)',
                  'F + D/Top + F · ตัวหนีบมีครีบกันแกว่ง FT41',
                  hasTransom: true),
              fl('01', 'ประตูเดี่ยวริมขวา + ช่องแสงบน + ติดตายซ้าย 2 ช่อง (3 ช่อง)',
                  '2F + D/Top · FT30 + FT40',
                  hasTransom: true),
              fl('12', 'ประตูเดี่ยวกลาง + ช่องแสงบน + ติดตายซ้าย 2 ขวา 2 (5 ช่อง)',
                  '2F + D/Top + 2F · ผนังร้านค้าหน้ากว้าง 5 ช่อง',
                  hasTransom: true),
            ],
          ),
          SubSystemDef(
            id: '${brandPrefix}_fl_tab_double_part',
            title: 'คู่ + ติดตาย / ผนัง (6 แบบ)',
            subtitle: 'ประตูบานเปิดคู่พร้อมบานข้าง และผนังกระจกเปลือยหลายช่อง',
            patterns: [
              fl('23', 'ประตูคู่กลาง + ติดตายซ้าย-ขวา (4 ช่อง · มาตรฐาน)',
                  'F + DD + F · โช้ค 2 ชุด · ไม่มีช่องแสงบน'),
              fl('24', 'ประตูคู่กลาง + ติดตายซ้าย-ขวา (4 ช่อง · เสริมตัวยึดข้าง)',
                  'F + DD + F · โช้ค 2 ชุด + ตัวหนีบยึดกระจกข้าง'),
              fl('21', 'ประตูคู่กลาง + ช่องแสงบน + ติดตายซ้าย-ขวา (FT40 คู่)',
                  'F + DD/Top + F · โช้ค 2 ชุด + ตัวหนีบ FT40 คู่',
                  hasTransom: true),
              fl('22', 'ประตูคู่กลาง + ช่องแสงบน + ติดตายซ้าย-ขวา (FT41 มีครีบคู่)',
                  'F + DD/Top + F · โช้ค 2 ชุด + ตัวหนีบมีครีบ FT41 คู่',
                  hasTransom: true),
              fl('19', 'ผนังกระจกเปลือยติดตาย 6 ช่อง (Partition 6F)',
                  '6 บานติดตาย · ไม่มีประตู · ยึดตัวหนีบกระจก 12 ตัว',
                  hasDoor: false),
              fl('20', 'ผนังกระจกเปลือย 7 ช่อง (ติดตาย 1 + ประตูเดี่ยว + ติดตาย 5)',
                  'F + D + 5F · โช้ค 1 ชุด + ตัวหนีบยึดผนังกระจก 12 ตัว'),
            ],
          ),
        ],
      ),
      SubSystemDef(
        id: '${brandPrefix}_auto_sys',
        title: 'ชุดประตูออโต้บานเปลือย (Auto Door · 5 แบบ)',
        subtitle: 'ประตูบานเลื่อนอัตโนมัติกระจกเทมเปอร์เปลือย พร้อมรางมอเตอร์ เซนเซอร์ และตัวหนีบ $brandKey',
        patterns: [
          PatternCardDef(
            id: '${brandPrefix}_auto_01',
            title: 'ประตูออโต้บานเปลือย 7 ช่อง (ติดตายซ้าย 2 + เลื่อนคู่ + ติดตายขวา 3)',
            subtitle: '2F + DD(Auto) + 3F · มอเตอร์ออโต้บานคู่ + ตัวหนีบกระจก $brandKey',
            baseFormulaKey: 'c5_auto:$brandKey:01',
          ),
          PatternCardDef(
            id: '${brandPrefix}_auto_02',
            title: 'ประตูออโต้บานเปลือย 6 ช่อง (ติดตายซ้าย 2 + เลื่อนคู่ + ติดตายขวา 2)',
            subtitle: '2F + DD(Auto) + 2F · มอเตอร์ออโต้บานคู่ + ตัวหนีบกระจก $brandKey',
            baseFormulaKey: 'c5_auto:$brandKey:02',
          ),
          PatternCardDef(
            id: '${brandPrefix}_auto_03',
            title: 'ประตูออโต้บานเปลือย 4 ช่อง (ติดตายซ้าย 1 + เลื่อนคู่ + ติดตายขวา 1)',
            subtitle: 'F + DD(Auto) + F · มอเตอร์ออโต้บานคู่ + ตัวหนีบกระจก $brandKey',
            baseFormulaKey: 'c5_auto:$brandKey:03',
          ),
          PatternCardDef(
            id: '${brandPrefix}_auto_04',
            title: 'ประตูออโต้บานเปลือย 2 ช่อง (เลื่อนเดี่ยว + บานติดตาย 1 ข้าง)',
            subtitle: 'D(Auto) + F · มอเตอร์ออโต้บานเดี่ยว + ตัวหนีบกระจก $brandKey',
            baseFormulaKey: 'c5_auto:$brandKey:04',
          ),
          PatternCardDef(
            id: '${brandPrefix}_auto_05',
            title: 'ประตูออโต้บานเปลือย 7 ช่อง (ติดตายซ้าย 1 + เลื่อนคู่ + ติดตายขวา 4)',
            subtitle: 'F + DD(Auto) + 4F · มอเตอร์ออโต้บานคู่ + ตัวหนีบกระจก $brandKey',
            baseFormulaKey: 'c5_auto:$brandKey:05',
          ),
        ],
      ),
    ];
  }

  static List<PatternCardDef> _buildAluframeAwningPatterns({
    required bool isEuro,
  }) {
    final seriesLabel = isEuro ? 'ยูโร ไพร์ม' : 'โมเดิร์น ไพร์ม';
    final keyPrefix = isEuro ? 'af_euro_ext' : 'af_mp_ext';
    final subBase = isEuro
        ? 'กล่องก้าน A2 Series + กรอบบานเปิด 78 mm. A2-010-15'
        : 'กล่องก้าน A3 Series + กรอบบาน A3-013-12';
    final out = <PatternCardDef>[];

    for (int cols = 1; cols <= 5; cols++) {
      final variants = cols == 2
          ? const ['none', 'top', 'bot']
          : const ['none', 'top', 'bot', 'tb'];
      for (final tb in variants) {
        final String id;
        if (isEuro) {
          id = tb == 'none'
              ? 'c3_af_awn${cols}_card'
              : 'c3_af_awn${cols}_${tb}_card';
        } else {
          id = tb == 'none' ? 'c2_af_mp_awn$cols' : 'c2_af_mp_awn${cols}_$tb';
        }

        // Preserve exact existing ground-truth cards and keys
        if (isEuro && cols == 2 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_awn2_card',
              title: 'บานกระทุ้ง 2 ช่อง (ไม่มีช่องแสง)',
              subtitle: 'ยูโร ไพร์ม · สูตรมาตรฐาน A2 Series',
              baseFormulaKey: 'c3_af_awn2',
              tableMode: InputTableMode.singleSet,
            ),
          );
          continue;
        }
        if (isEuro && cols == 2 && tb == 'top') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_awn2_top_card',
              title: 'บานกระทุ้ง 2 ช่อง + ช่องแสงบน',
              subtitle: 'ยูโร ไพร์ม · สูตรมาตรฐาน A2 Series',
              baseFormulaKey: 'c3_af_awn2_top',
              tableMode: InputTableMode.singleSet,
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนบานกระทุ้งคู่ (มม.)',
            ),
          );
          continue;
        }
        if (!isEuro && cols == 1 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c2_af_mp_awn1',
              title: 'หน้าต่างบานกระทุ้งเดี่ยว โมเดิร์น ไพร์ม',
              subtitle: 'กล่องก้าน A3-001/002 + กรอบบาน A3-013-12',
              baseFormulaKey: 'af_mp:awn1',
            ),
          );
          continue;
        }

        final tbLabel = switch (tb) {
          'top' => ' + ช่องแสงบน',
          'bot' => ' + ช่องแสงล่าง',
          'tb' => ' + ช่องแสงบน-ล่าง',
          _ => '',
        };
        final auxLabel = switch (tb) {
          'top' => 'H1 ความสูงส่วนบานกระทุ้ง (มม.) · ช่องแสงบน = H − H1',
          'bot' => 'H1 ความสูงส่วนบานกระทุ้ง (มม.) · ช่องแสงล่าง = H − H1',
          'tb' => 'H1 ความสูงส่วนบานกระทุ้ง (มม.) · ช่องแสงบน+ล่าง = H − H1',
          _ => null,
        };
        out.add(
          PatternCardDef(
            id: id,
            title: 'บานกระทุ้ง $cols ช่อง$tbLabel ($seriesLabel)',
            subtitle: subBase,
            baseFormulaKey: '$keyPrefix:awn:$cols:$tb',
            auxType: tb == 'none'
                ? AuxDimensionType.none
                : AuxDimensionType.refHeightH1,
            auxLabel: auxLabel,
          ),
        );
      }
    }
    return out;
  }

  static List<PatternCardDef> _buildAluframeCasementPatterns({
    required bool isEuro,
  }) {
    final seriesLabel = isEuro ? 'ยูโร ไพร์ม' : 'โมเดิร์น ไพร์ม';
    final keyPrefix = isEuro ? 'af_euro_ext' : 'af_mp_ext';
    final subBase = isEuro
        ? 'กล่องก้าน A2 Series + กรอบบานเปิด 78 mm. A2-010-15'
        : 'กล่องก้าน A3 Series + กรอบบาน A3-013-12';
    final out = <PatternCardDef>[];

    for (int cols = 1; cols <= 5; cols++) {
      for (final tb in const ['none', 'top', 'bot', 'tb']) {
        // Preserve exact existing ground-truth cards and keys
        if (isEuro && cols == 1 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_w1_card',
              title: 'บานเปิดเดี่ยว 1 ช่อง (ไม่มีช่องแสง)',
              subtitle: 'ยูโร ไพร์ม · เลือกวงกบมาตรฐานหรือวงกบซับปลอก',
              baseFormulaKey: 'c3_af_w1',
              tableMode: InputTableMode.singleSet,
              optionGroups: [
                OptionGroupDef(
                  id: 'frame_style',
                  title: 'รูปแบบวงกบ',
                  choices: [
                    OptionChoice(id: 'std', label: 'วงกบมาตรฐาน'),
                    OptionChoice(id: 'plaster', label: 'วงกบซับปลอก'),
                  ],
                  defaultValue: 'std',
                ),
              ],
            ),
          );
          continue;
        }
        if (isEuro && cols == 1 && tb == 'top') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_w1_top_card',
              title: 'บานเปิดเดี่ยว 1 ช่อง + ช่องแสงบน',
              subtitle: 'ยูโร ไพร์ม · สูตรมาตรฐาน A2 Series',
              baseFormulaKey: 'c3_af_w1_top',
              tableMode: InputTableMode.singleSet,
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนบานกระทุ้ง/เปิด (มม.)',
            ),
          );
          continue;
        }
        if (isEuro && cols == 2 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_case2_card',
              title: 'บานเปิดคู่ 2 ช่อง (ไม่มีช่องแสง)',
              subtitle: 'ยูโร ไพร์ม · สูตรมาตรฐาน A2 Series',
              baseFormulaKey: 'c3_af_case2',
              tableMode: InputTableMode.singleSet,
            ),
          );
          continue;
        }
        if (isEuro && cols == 2 && tb == 'top') {
          out.add(
            const PatternCardDef(
              id: 'c3_af_case2_top_card',
              title: 'บานเปิดคู่ 2 ช่อง + ช่องแสงบน',
              subtitle: 'ยูโร ไพร์ม · สูตรมาตรฐาน A2 Series',
              baseFormulaKey: 'c3_af_awn2_top',
              tableMode: InputTableMode.singleSet,
              auxType: AuxDimensionType.refHeightH1,
              auxLabel: 'H1 ความสูงส่วนบานเปิดคู่ (มม.)',
            ),
          );
          continue;
        }
        if (!isEuro && cols == 1 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c2_af_mp_case1',
              title: 'หน้าต่างบานเปิดเดี่ยว โมเดิร์น ไพร์ม',
              subtitle: 'กล่องก้าน A3-001/002 + กรอบบาน A3-013-12',
              baseFormulaKey: 'af_mp:case1',
            ),
          );
          continue;
        }
        if (!isEuro && cols == 2 && tb == 'none') {
          out.add(
            const PatternCardDef(
              id: 'c2_af_mp_case2',
              title: 'หน้าต่างบานเปิดคู่ โมเดิร์น ไพร์ม',
              subtitle: 'กรอบบาน A3-013-12 + ชนกลาง A2-016-12',
              baseFormulaKey: 'af_mp:case2',
            ),
          );
          continue;
        }

        final String id;
        if (isEuro) {
          id = tb == 'none'
              ? 'c3_af_case${cols}_card'
              : 'c3_af_case${cols}_${tb}_card';
        } else {
          id = tb == 'none' ? 'c2_af_mp_case$cols' : 'c2_af_mp_case${cols}_$tb';
        }

        final tbLabel = switch (tb) {
          'top' => ' + ช่องแสงบน',
          'bot' => ' + ช่องแสงล่าง',
          'tb' => ' + ช่องแสงบน-ล่าง',
          _ => '',
        };
        final auxLabel = switch (tb) {
          'top' => 'H1 ความสูงส่วนบานเปิด (มม.) · ช่องแสงบน = H − H1',
          'bot' => 'H1 ความสูงส่วนบานเปิด (มม.) · ช่องแสงล่าง = H − H1',
          'tb' => 'H1 ความสูงส่วนบานเปิด (มม.) · ช่องแสงบน+ล่าง = H − H1',
          _ => null,
        };
        out.add(
          PatternCardDef(
            id: id,
            title: 'บานเปิด $cols ช่อง$tbLabel ($seriesLabel)',
            subtitle: subBase,
            baseFormulaKey: '$keyPrefix:case:$cols:$tb',
            auxType: tb == 'none'
                ? AuxDimensionType.none
                : AuxDimensionType.refHeightH1,
            auxLabel: auxLabel,
          ),
        );
      }
    }
    return out;
  }

  static List<PatternCardDef> _buildAluframeFixedPatterns({
    required bool isEuro,
  }) {
    final seriesLabel = isEuro ? 'ยูโร ไพร์ม' : 'โมเดิร์น ไพร์ม';
    final keyPrefix = isEuro ? 'af_euro_ext' : 'af_mp_ext';
    final subBase = isEuro
        ? 'กล่องก้าน A2 Series + คิ้วกระจก A1-021-12'
        : 'กล่องก้าน A3 Series + คิ้วกระจก A1-021-12';
    final out = <PatternCardDef>[];

    // Row 1: 1..5 vertical bays
    for (int cols = 1; cols <= 5; cols++) {
      if (!isEuro && cols == 1) {
        out.add(
          const PatternCardDef(
            id: 'c2_af_mp_fix1',
            title: 'บานติดตาย / ช่องแสงเดี่ยว โมเดิร์น ไพร์ม',
            subtitle: 'กล่องก้าน A3-001/002 + คิ้ว A1-021-12',
            baseFormulaKey: 'af_mp:fix1',
          ),
        );
        continue;
      }
      if (!isEuro && cols == 2) {
        out.add(
          const PatternCardDef(
            id: 'c2_af_mp_fix2',
            title: 'ช่องแสงแบ่ง 2 ช่อง โมเดิร์น ไพร์ม',
            subtitle: 'กล่องก้านสองทาง A3-009-12 + คิ้ว A1-021-12',
            baseFormulaKey: 'af_mp:fix2',
          ),
        );
        continue;
      }
      out.add(
        PatternCardDef(
          id: isEuro ? 'c3_af_fix${cols}_card' : 'c2_af_mp_fix$cols',
          title: cols == 1
              ? 'บานติดตาย / ช่องแสงเดี่ยว 1 ช่อง ($seriesLabel)'
              : 'บานติดตาย / ช่องแสงแบ่ง $cols ช่อง ($seriesLabel)',
          subtitle: subBase,
          baseFormulaKey: '$keyPrefix:fix:$cols:1',
        ),
      );
    }

    // Row 2: 1..5 bays + top transom
    for (int cols = 1; cols <= 5; cols++) {
      out.add(
        PatternCardDef(
          id: isEuro ? 'c3_af_fix${cols}_top_card' : 'c2_af_mp_fix${cols}_top',
          title: 'บานติดตาย $cols ช่อง + ช่องแสงบน ($seriesLabel)',
          subtitle: subBase,
          baseFormulaKey: '$keyPrefix:fix:$cols:1:top',
          auxType: AuxDimensionType.refHeightH1,
          auxLabel: 'H1 ความสูงส่วนบานล่าง (มม.) · ช่องแสงบน = H − H1',
        ),
      );
    }

    // Row 3: 3-row partition grids (1x3 .. 4x3)
    for (int cols = 1; cols <= 4; cols++) {
      out.add(
        PatternCardDef(
          id: isEuro
              ? 'c3_af_fix_${cols}x3_card'
              : 'c2_af_mp_fix_${cols}x3',
          title: 'ผนังช่องแสงแบ่งตาราง $cols×3 ช่อง ($seriesLabel)',
          subtitle: '$subBase · แบ่ง 3 ชั้นเท่ากัน',
          baseFormulaKey: '$keyPrefix:fix:$cols:3',
        ),
      );
    }
    return out;
  }
}
