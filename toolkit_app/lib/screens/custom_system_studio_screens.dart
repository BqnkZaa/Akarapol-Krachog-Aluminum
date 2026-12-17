import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/catalog_definitions.dart';
import '../data/seed_repository.dart';
import '../engine/formula_evaluator.dart';
import '../engine/parametric_system_resolver.dart';
import '../engine/pricing_engine.dart';
import '../models/app_models.dart';
import '../services/cloud_sync_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'catalog_and_input_screens.dart';
import 'material_editor_sheets.dart';
import 'theme_tokens.dart';

bool _isStaffLoggedIn([CloudSyncState? st]) {
  final s = st ?? CloudSyncService.instance.state.value;
  return s.isRestrictedStaff;
}

String _normalizeCategoryId(String? rawId) {
  if (rawId != null &&
      CatalogDefinitions.categories.any((c) => c.id == rawId)) {
    return rawId;
  }
  return CatalogDefinitions.categories.any((c) => c.id == 'cat2_pattana')
      ? 'cat2_pattana'
      : CatalogDefinitions.categories.first.id;
}

void _disposeControllersAfterFrame(Iterable<VoidCallback> disposers) {
  final list = disposers.toList(growable: false);
  if (list.isEmpty) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    for (final fn in list) {
      fn();
    }
  });
}

Widget _buildStaffRestrictedScaffold(BuildContext context, String title) {
  return Scaffold(
    backgroundColor: ToolkitColors.bgScaffold,
    appBar: AppBar(title: Text(title)),
    body: const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 48,
              color: ToolkitColors.slateMuted,
            ),
            SizedBox(height: 12),
            Text(
              'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: ToolkitColors.slateDark,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'บัญชีช่าง (STAFF) ไม่มีสิทธิ์แก้ไขชุดโปรไฟล์หรือสูตรคำนวณ',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: ToolkitColors.slateMuted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TemplateEntry {
  final String categoryId;
  final String categoryTitle;
  final String brandTitle;
  final String priceBrandKey;
  final String systemTitle;
  final PatternCardDef pattern;

  const _TemplateEntry({
    required this.categoryId,
    required this.categoryTitle,
    required this.brandTitle,
    required this.priceBrandKey,
    required this.systemTitle,
    required this.pattern,
  });
}

/// Returns the ordered list of existing sub-system titles (e.g. บานเลื่อน, ประตูบานสวิง, บานตาย / ช่องแสง)
/// for a given [categoryId] and optional [brandId], merging catalog defaults + user custom systems.
List<String> catalogSubSystemTitlesFor(
  String categoryId, {
  String? brandId,
}) {
  final out = <String>[];
  final seen = <String>{};
  void addUnique(String raw) {
    final t = raw.trim();
    if (t.isEmpty || t == '__CUSTOM__' || t == 'ทั้งหมด') return;
    final key = t.toLowerCase();
    if (seen.add(key)) out.add(t);
  }

  final cat = CatalogDefinitions.categories.firstWhere(
    (c) => c.id == categoryId,
    orElse: () => CatalogDefinitions.categories.first,
  );
  if (categoryId == 'cat1_market' ||
      (cat.directSystems.isNotEmpty && cat.brands.isEmpty)) {
    for (final s in cat.directSystems) {
      addUnique(s.title);
    }
    for (final cs in SeedRepository.instance.customSystems) {
      if (cs.categoryId == categoryId) addUnique(cs.systemTitle);
    }
    return out;
  }

  if (brandId != null && brandId != '__NEW__') {
    for (final b in cat.brands) {
      if (b.id == brandId) {
        for (final s in b.systems) {
          addUnique(s.title);
        }
        if (b.systems.isEmpty && b.subtitle.trim().isNotEmpty) {
          addUnique(b.subtitle);
        }
      }
    }
    for (final cs in SeedRepository.instance.customSystems) {
      if (cs.categoryId == categoryId && cs.brandId == brandId) {
        addUnique(cs.systemTitle);
      }
    }
  }
  return out;
}

// =============================================================================
// Custom Profile System Studio — List & Management Screen
// =============================================================================
class CustomSystemListScreen extends StatefulWidget {
  final String? initialCategoryId;

  const CustomSystemListScreen({super.key, this.initialCategoryId});

  @override
  State<CustomSystemListScreen> createState() => _CustomSystemListScreenState();
}

class _CustomSystemListScreenState extends State<CustomSystemListScreen> {
  List<CustomProfileSystem> _systems = [];
  bool _loading = true;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _reload();
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final list = await AppDatabase.instance.listCustomProfileSystems();
    SeedRepository.instance.setCustomSystemsInMemory(list);
    if (!mounted) return;
    setState(() {
      _systems = list;
      _loading = false;
    });
  }

  List<_TemplateEntry> _collectTemplates() {
    final out = <_TemplateEntry>[];
    for (final cat in CatalogDefinitions.categories) {
      for (final sys in cat.directSystems) {
        for (final pat in sys.patterns.where((p) => p.enabled)) {
          out.add(
            _TemplateEntry(
              categoryId: cat.id,
              categoryTitle: cat.title,
              brandTitle: cat.title,
              priceBrandKey: 'MARKET',
              systemTitle: sys.title,
              pattern: pat,
            ),
          );
        }
      }
      for (final brand in cat.brands.where((b) => b.enabled)) {
        for (final pat in brand.directPatterns.where((p) => p.enabled)) {
          out.add(
            _TemplateEntry(
              categoryId: cat.id,
              categoryTitle: cat.title,
              brandTitle: brand.title,
              priceBrandKey: brand.priceBrandKey,
              systemTitle: brand.subtitle.isNotEmpty
                  ? brand.subtitle
                  : 'ชุดระบบโปรไฟล์',
              pattern: pat,
            ),
          );
        }
        for (final sys in brand.systems.where((s) => s.enabled)) {
          for (final pat in sys.patterns.where((p) => p.enabled)) {
            out.add(
              _TemplateEntry(
                categoryId: cat.id,
                categoryTitle: cat.title,
                brandTitle: brand.title,
                priceBrandKey: brand.priceBrandKey,
                systemTitle: sys.title,
                pattern: pat,
              ),
            );
          }
          for (final tab in sys.subTabs.where((t) => t.enabled)) {
            for (final pat in tab.patterns.where((p) => p.enabled)) {
              out.add(
                _TemplateEntry(
                  categoryId: cat.id,
                  categoryTitle: cat.title,
                  brandTitle: brand.title,
                  priceBrandKey: brand.priceBrandKey,
                  systemTitle: '${sys.title} (${tab.title})',
                  pattern: pat,
                ),
              );
            }
          }
        }
      }
    }
    return out;
  }

  Future<void> _openTemplatePicker() async {
    final templates = _collectTemplates();
    String query = '';
    _TemplateEntry? picked;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final q = query.trim().toLowerCase();
          final filtered = templates.where((t) {
            if (q.isEmpty) return true;
            return t.pattern.title.toLowerCase().contains(q) ||
                t.brandTitle.toLowerCase().contains(q) ||
                t.systemTitle.toLowerCase().contains(q);
          }).toList();

          return Dialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'เลือกต้นแบบระบบเพื่อคัดลอกสูตร',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: ToolkitColors.slateDark,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => Navigator.pop(ctx),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          const Text(
                            'ระบบจะคัดลอกรายการชิ้นส่วน สูตรตัด กระจก และอุปกรณ์มาให้ คุณสามารถเปลี่ยนชื่อรุ่น รหัสเส้น และตัวเลขหักระยะได้ทันที',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const ValueKey('template_picker_search'),
                            decoration: InputDecoration(
                              hintText:
                                  'ค้นหา เช่น บานเลื่อนสลับ, บานเปิดคู่, กระทุ้ง, ALUMET...',
                              prefixIcon: const Icon(Icons.search_rounded),
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onChanged: (v) => setModal(() => query = v),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ),
                    ),
                    if (filtered.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              'ไม่พบรูปแบบที่ค้นหา',
                              style: TextStyle(color: ToolkitColors.slateMuted),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverList.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final t = filtered[i];
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            title: Text(
                              t.pattern.title,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${t.categoryTitle} · ${t.brandTitle} · ${t.systemTitle}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                            trailing: const Icon(
                              Icons.copy_all_rounded,
                              size: 19,
                              color: ToolkitColors.royalBlue,
                            ),
                            onTap: () {
                              picked = t;
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (picked == null || !mounted) return;
    final tpl = picked!;
    final defaultOpts = <String, String>{
      for (final g in tpl.pattern.optionGroups) g.id: g.defaultValue,
    };
    final resolvedTbl = ParametricSystemResolver.resolveFormulaTable(
      pattern: tpl.pattern,
      selectedOptions: defaultOpts,
      seed: SeedRepository.instance,
    );

    final newId = 'cust_sys_${DateTime.now().millisecondsSinceEpoch}';
    final draft = CustomProfileSystem(
      id: newId,
      categoryId: widget.initialCategoryId ?? tpl.categoryId,
      brandId: 'cust_brand_${DateTime.now().millisecondsSinceEpoch}',
      brandTitle: '${tpl.brandTitle} (รุ่นใหม่)',
      priceBrandKey: tpl.priceBrandKey,
      systemTitle: tpl.systemTitle,
      patternTitle: '${tpl.pattern.title} (กำหนดเอง)',
      patternSubtitle: 'คัดลอกจาก ${tpl.brandTitle}',
      tableMode: tpl.pattern.tableMode == InputTableMode.cornerW1W2
          ? InputTableMode.cornerW1W2
          : InputTableMode.standardMultiRow,
      auxType: tpl.pattern.auxType,
      auxLabel: tpl.pattern.auxLabel,
      formulaTable: VerifiedFormulaTable(
        key: newId,
        header: '${tpl.pattern.title} (กำหนดเอง)',
        cuts: resolvedTbl.cuts.map((c) => c.copyWith()).toList(),
        glasses: List<GlassPieceSpec>.from(resolvedTbl.glasses),
        hardware: List<HardwareItemSpec>.from(resolvedTbl.hardware),
      ),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomSystemEditorScreen(
          initialSystem: draft,
          isNewClone: true,
        ),
      ),
    );
    _reload();
  }

  Future<void> _openCreateBlank() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomSystemEditorScreen(
          defaultCategoryId: widget.initialCategoryId ?? 'cat2_pattana',
        ),
      ),
    );
    _reload();
  }

  Future<void> _importSystemDialog() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final importedMsg = await showDialog<String>(
      context: context,
      builder: (_) => const _ImportSystemDialog(),
    );
    if (importedMsg != null && mounted) {
      await _reload();
      if (mounted) {
        showToolkitSnackBar(context, importedMsg);
      }
    }
  }

  Future<void> _moveCategoryDialog(CustomProfileSystem sys) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final res = await showDialog<_MoveCategoryResult>(
      context: context,
      builder: (_) => _MoveCategoryDialog(sys: sys),
    );
    if (res == null || !mounted) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }

    final selectedCatId = _normalizeCategoryId(res.selectedCatId);
    final selectedBrandId = res.selectedBrandId;
    final targetSubTitle = res.targetSubTitle.trim();

    List<BrandDef> brandsFor(String cid) {
      final c = CatalogDefinitions.categories.firstWhere(
        (e) => e.id == cid,
        orElse: () => CatalogDefinitions.categories.first,
      );
      return c.brands;
    }

    String nextBrandId = sys.brandId;
    String nextBrandTitle = sys.brandTitle;
    String nextPriceKey = sys.priceBrandKey;

    if (selectedCatId == 'cat1_market') {
      nextBrandId = 'cat1_market';
      nextBrandTitle = 'ชุดตลาด';
      nextPriceKey = 'MARKET';
    } else if (selectedBrandId != '__KEEP__') {
      final hit = brandsFor(selectedCatId)
          .where((b) => b.id == selectedBrandId)
          .firstOrNull;
      if (hit != null) {
        nextBrandId = hit.id;
        nextBrandTitle = hit.title;
        nextPriceKey = hit.priceBrandKey;
      }
    }

    final updated = CustomProfileSystem(
      id: sys.id,
      categoryId: selectedCatId,
      brandId: nextBrandId,
      brandTitle: nextBrandTitle,
      priceBrandKey: nextPriceKey,
      brandLogoPath: sys.brandLogoPath,
      systemTitle:
          (targetSubTitle.isEmpty || targetSubTitle == '__CUSTOM__' || targetSubTitle == 'ทั้งหมด')
              ? (sys.systemTitle == '__CUSTOM__' || sys.systemTitle == 'ทั้งหมด'
                  ? 'ระบบกำหนดเอง'
                  : sys.systemTitle)
              : targetSubTitle,
      patternTitle: sys.patternTitle,
      patternSubtitle: sys.patternSubtitle,
      patternImagePath: sys.patternImagePath,
      tableMode: sys.tableMode,
      auxType: sys.auxType,
      auxLabel: sys.auxLabel,
      formulaTable: sys.formulaTable,
      profileImagePaths: sys.profileImagePaths,
      enabled: sys.enabled,
      createdAt: sys.createdAt,
      updatedAt: DateTime.now(),
    );
    await AppDatabase.instance.upsertCustomProfileSystem(updated);
    await SeedRepository.instance.reloadCustomSystems();
    await _reload();
    if (mounted) {
      showToolkitSnackBar(
        context,
        'ย้าย "${sys.patternTitle}" ไปยัง "${_categoryLabel(selectedCatId)} · ${updated.systemTitle}" เรียบร้อยแล้ว',
      );
    }
  }

  Future<void> _exportAllFormulasBackup() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final jsonStr = await AppDatabase.instance.exportFormulasBackupJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;
    showToolkitSnackBar(
      context,
      'คัดลอกข้อมูลชุดโปรไฟล์และสูตรแก้ไขทั้งหมด (JSON) แล้ว นำไปวางที่เครื่องอื่นได้ทันที',
    );
  }

  String _categoryLabel(String catId) {
    for (int i = 0; i < CatalogDefinitions.categories.length; i++) {
      final c = CatalogDefinitions.categories[i];
      if (c.id == catId) return '${i + 1}. ${c.title}';
    }
    return catId;
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(
        context,
        'จัดการ / เพิ่มชุดโปรไฟล์ใหม่',
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('จัดการ / เพิ่มชุดโปรไฟล์ใหม่'),
        actions: [
          IconButton(
            tooltip: 'ส่งออก/คัดลอกชุดสูตรทั้งหมด (.json)',
            onPressed: _exportAllFormulasBackup,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'นำเข้าชุดโปรไฟล์ (.json)',
            onPressed: _importSystemDialog,
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                // Intro & Primary Action Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.architecture_rounded,
                            color: ToolkitColors.royalBlue,
                            size: 24,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'เพิ่มชุดโปรไฟล์และสูตรตัดใหม่ได้ไม่จำกัด',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'รองรับเมื่อโรงงานออกชุดโปรไฟล์รุ่นใหม่ในอนาคต เมื่อบันทึกแล้วระบบจะซิงก์เข้าเมนูคำนวณหลัก จัดเส้น ทำราคา และออกใบเสนอราคา PDF ทันที',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.royalBlue,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: _openTemplatePicker,
                          icon: const Icon(Icons.copy_all_rounded, size: 19),
                          label: const Text(
                            'คัดลอกต้นแบบจากระบบที่มีอยู่ (แนะนำ)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: _openCreateBlank,
                          icon: const Icon(Icons.add_circle_outline_rounded,
                              size: 19),
                          label: const Text(
                            'สร้างชุดโปรไฟล์ใหม่ตั้งแต่ต้น',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ชุดโปรไฟล์ที่สร้างไว้ (${_systems.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                    ),
                    if (_systems.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          if (_isStaffLoggedIn()) {
                            showToolkitSnackBar(
                              context,
                              'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                            );
                            return;
                          }
                          final allJson = const JsonEncoder.withIndent('  ')
                              .convert(
                                  _systems.map((e) => e.toJson()).toList());
                          Clipboard.setData(ClipboardData(text: allJson));
                          showToolkitSnackBar(
                            context,
                            'คัดลอกข้อมูลทุกชุดโปรไฟล์ (.json) ลงคลิปบอร์ดแล้ว',
                          );
                        },
                        icon: const Icon(Icons.share_outlined, size: 16),
                        label: const Text('คัดลอกทั้งหมด'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),

                if (_systems.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ToolkitColors.cardBorder),
                    ),
                    child: const Column(
                      children: [
                        Icon(
                          Icons.layers_clear_outlined,
                          size: 46,
                          color: ToolkitColors.slateMuted,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'ยังไม่มีชุดโปรไฟล์ที่สร้างเพิ่มเอง',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'กดปุ่ม "คัดลอกต้นแบบ" หรือ "สร้างชุดโปรไฟล์ใหม่ตั้งแต่ต้น" ด้านบนเพื่อเริ่มต้น',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ..._systems.map((sys) {
                    final cutsCount = sys.formulaTable.cuts.length;
                    final glsCount = sys.formulaTable.glasses.length;
                    final hwCount = sys.formulaTable.hardware.length;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ToolkitColors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (sys.patternImagePath != null &&
                                  sys.patternImagePath!.isNotEmpty) ...[
                                AluproThumbnail(
                                  assetPath: sys.patternImagePath,
                                  width: 56,
                                  height: 44,
                                  zoomTitle: sys.patternTitle,
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      sys.patternTitle,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: ToolkitColors.slateDark,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_categoryLabel(sys.categoryId)} · ${sys.brandTitle} · ${sys.systemTitle}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: ToolkitColors.royalBlue,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'อลูมิเนียม $cutsCount รายการ · กระจก $glsCount รายการ · อุปกรณ์ $hwCount รายการ',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: ToolkitColors.slateMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: sys.enabled,
                                onChanged: (v) async {
                                  if (_isStaffLoggedIn()) {
                                    showToolkitSnackBar(
                                      context,
                                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                                    );
                                    return;
                                  }
                                  final updated = CustomProfileSystem(
                                    id: sys.id,
                                    categoryId: sys.categoryId,
                                    brandId: sys.brandId,
                                    brandTitle: sys.brandTitle,
                                    priceBrandKey: sys.priceBrandKey,
                                    brandLogoPath: sys.brandLogoPath,
                                    systemTitle: sys.systemTitle,
                                    patternTitle: sys.patternTitle,
                                    patternSubtitle: sys.patternSubtitle,
                                    patternImagePath: sys.patternImagePath,
                                    tableMode: sys.tableMode,
                                    auxType: sys.auxType,
                                    auxLabel: sys.auxLabel,
                                    formulaTable: sys.formulaTable,
                                    profileImagePaths: sys.profileImagePaths,
                                    enabled: v,
                                    createdAt: sys.createdAt,
                                    updatedAt: DateTime.now(),
                                  );
                                  await AppDatabase.instance
                                      .upsertCustomProfileSystem(updated);
                                  _reload();
                                },
                              ),
                            ],
                          ),
                          const Divider(height: 18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => SizeAndSpecInputScreen(
                                        brandTitle: sys.brandTitle,
                                        priceBrandKey: sys.priceBrandKey,
                                        systemTitle: sys.systemTitle,
                                        pattern: sys.toPatternCardDef(),
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.calculate_outlined,
                                    size: 17),
                                label: const Text('คำนวณทันที'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CustomSystemEditorScreen(
                                        initialSystem: sys,
                                      ),
                                    ),
                                  );
                                  _reload();
                                },
                                icon: const Icon(Icons.edit_outlined, size: 17),
                                label: const Text('แก้ไขสูตร'),
                              ),
                              OutlinedButton.icon(
                                key: ValueKey('move_custom_sys_${sys.id}'),
                                onPressed: () => _moveCategoryDialog(sys),
                                icon: const Icon(
                                  Icons.drive_file_move_outlined,
                                  size: 17,
                                ),
                                label: const Text('ย้ายหมวดหมู่'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  if (_isStaffLoggedIn()) {
                                    showToolkitSnackBar(
                                      context,
                                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                                    );
                                    return;
                                  }
                                  final raw =
                                      const JsonEncoder.withIndent('  ')
                                          .convert(sys.toJson());
                                  Clipboard.setData(ClipboardData(text: raw));
                                  showToolkitSnackBar(
                                    context,
                                    'คัดลอกชุดโปรไฟล์ "${sys.patternTitle}" (.json) แล้ว',
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 16),
                                label: const Text('แชร์ JSON'),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626),
                                ),
                                onPressed: () async {
                                  if (_isStaffLoggedIn()) {
                                    showToolkitSnackBar(
                                      context,
                                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                                    );
                                    return;
                                  }
                                  await AppDatabase.instance
                                      .deleteCustomProfileSystem(sys.id);
                                  if (SeedRepository.instance
                                          .getFormulaOverride(sys.id) !=
                                      null) {
                                    await AppDatabase.instance
                                        .deleteFormulaOverride(sys.id);
                                    await SeedRepository.instance
                                        .reloadFormulaOverrides();
                                  }
                                  await _reload();
                                  if (context.mounted) {
                                    showToolkitSnackBar(
                                      context,
                                      'ลบชุดโปรไฟล์ "${sys.patternTitle}" แล้ว',
                                    );
                                  }
                                },
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 17),
                                label: const Text('ลบ'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}

class _ImportSystemDialog extends StatefulWidget {
  const _ImportSystemDialog();

  @override
  State<_ImportSystemDialog> createState() => _ImportSystemDialogState();
}

class _ImportSystemDialogState extends State<_ImportSystemDialog> {
  final TextEditingController _ctrl = TextEditingController();
  bool _importing = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _doImport() async {
    if (_importing) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) return;
    setState(() => _importing = true);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded['type'] == 'akkaraphon_formulas_backup') {
        final res = await AppDatabase.instance.importFormulasBackupJson(raw);
        await SeedRepository.instance.reloadCustomSystems();
        await SeedRepository.instance.reloadFormulaOverrides();
        if (mounted) {
          Navigator.pop(
            context,
            'นำเข้าชุดโปรไฟล์ ${res.systemsImported} ชุด และสูตรแก้ไข ${res.overridesImported} สูตรเรียบร้อยแล้ว',
          );
        }
        return;
      } else if (decoded is List) {
        for (final item in decoded) {
          final sys = CustomProfileSystem.fromJson(
            item as Map<String, dynamic>,
          );
          await AppDatabase.instance.upsertCustomProfileSystem(sys);
        }
      } else if (decoded is Map<String, dynamic>) {
        final sys = CustomProfileSystem.fromJson(decoded);
        await AppDatabase.instance.upsertCustomProfileSystem(sys);
      } else {
        throw const FormatException('Invalid JSON structure');
      }
      if (mounted) {
        Navigator.pop(context, 'นำเข้าชุดโปรไฟล์ใหม่เรียบร้อยแล้ว');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _importing = false);
        showToolkitSnackBar(
          context,
          'รูปแบบข้อมูล JSON ไม่ถูกต้อง กรุณาตรวจสอบอีกครั้ง',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_importing,
      child: AlertDialog(
        title: const Text('นำเข้าชุดโปรไฟล์ใหม่ (.json)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'คัดลอก JSON จากหน้าเว็บสร้างสูตรบนคอม (/formula-studio) หรือจากเครื่องอื่น แล้วกดวางด้านล่างเพื่อนำเข้าทันที',
                style: TextStyle(fontSize: 13, color: ToolkitColors.slateMuted),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('import_paste_clipboard_now'),
                  onPressed: _importing
                      ? null
                      : () async {
                          final data = await Clipboard.getData('text/plain');
                          if (mounted &&
                              data?.text != null &&
                              data!.text!.trim().isNotEmpty) {
                            _ctrl.text = data.text!;
                          }
                        },
                  icon: const Icon(Icons.content_paste_go_rounded, size: 18),
                  label: const Text('วางจากคลิปบอร์ดทันที'),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: '{ "type": "akkaraphon_formulas_backup", ... }',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _importing ? null : () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _importing ? null : _doImport,
            child: const Text('นำเข้า'),
          ),
        ],
      ),
    );
  }
}

class _MoveCategoryResult {
  final String selectedCatId;
  final String selectedBrandId;
  final String targetSubTitle;

  const _MoveCategoryResult({
    required this.selectedCatId,
    required this.selectedBrandId,
    required this.targetSubTitle,
  });
}

class _MoveCategoryDialog extends StatefulWidget {
  final CustomProfileSystem sys;

  const _MoveCategoryDialog({required this.sys});

  @override
  State<_MoveCategoryDialog> createState() => _MoveCategoryDialogState();
}

class _MoveCategoryDialogState extends State<_MoveCategoryDialog> {
  late String _selectedCatId;
  late String _selectedBrandId;
  late String _selectedSub;
  late final TextEditingController _customSubCtrl;

  List<BrandDef> _brandsFor(String cid) {
    final c = CatalogDefinitions.categories.firstWhere(
      (e) => e.id == cid,
      orElse: () => CatalogDefinitions.categories.first,
    );
    return c.brands;
  }

  String _matchSub(String raw, List<String> opts) {
    final norm = raw.trim().toLowerCase();
    for (final o in opts) {
      if (o.trim().toLowerCase() == norm) return o;
    }
    return '__CUSTOM__';
  }

  @override
  void initState() {
    super.initState();
    final sys = widget.sys;
    _selectedCatId = _normalizeCategoryId(sys.categoryId);
    _selectedBrandId = _brandsFor(_selectedCatId).any((b) => b.id == sys.brandId)
        ? sys.brandId
        : '__KEEP__';
    final subOptions = catalogSubSystemTitlesFor(
      _selectedCatId,
      brandId: _selectedBrandId == '__KEEP__' ? sys.brandId : _selectedBrandId,
    );
    _selectedSub = _matchSub(sys.systemTitle, subOptions);
    _customSubCtrl = TextEditingController(text: sys.systemTitle);
  }

  @override
  void dispose() {
    _customSubCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sys = widget.sys;
    final catBrands = _brandsFor(_selectedCatId);
    final subOptions = catalogSubSystemTitlesFor(
      _selectedCatId,
      brandId: _selectedBrandId == '__KEEP__' ? sys.brandId : _selectedBrandId,
    );
    if (_selectedSub != '__CUSTOM__' && !subOptions.contains(_selectedSub)) {
      _selectedSub = subOptions.isNotEmpty ? subOptions.first : '__CUSTOM__';
    }

    return AlertDialog(
      title: Text('ย้ายหมวดหมู่: ${sys.patternTitle}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'เลือกหมวดระบบหลักและหมวดหมู่ย่อยที่ต้องการให้รูปแบบบานนี้ไปแสดงในหน้าหลัก',
              style: TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('mv_cat_$_selectedCatId'),
              initialValue: _normalizeCategoryId(_selectedCatId),
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'หมวดระบบหลัก',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (int i = 0; i < CatalogDefinitions.categories.length; i++)
                  DropdownMenuItem(
                    value: CatalogDefinitions.categories[i].id,
                    child: Text(
                      '${i + 1}. ${CatalogDefinitions.categories[i].title}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _selectedCatId = v;
                  final nb = _brandsFor(v);
                  _selectedBrandId = nb.isNotEmpty ? nb.first.id : '__KEEP__';
                  final ns = catalogSubSystemTitlesFor(
                    v,
                    brandId: _selectedBrandId == '__KEEP__'
                        ? null
                        : _selectedBrandId,
                  );
                  _selectedSub = ns.isNotEmpty ? ns.first : '__CUSTOM__';
                  if (_selectedSub != '__CUSTOM__') {
                    _customSubCtrl.text = _selectedSub;
                  }
                });
              },
            ),
            if (_selectedCatId != 'cat1_market' && catBrands.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('mv_brand_${_selectedCatId}_$_selectedBrandId'),
                initialValue: catBrands.any((b) => b.id == _selectedBrandId)
                    ? _selectedBrandId
                    : '__KEEP__',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'แบรนด์ผู้ผลิต',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: '__KEEP__',
                    child: Text(
                      'ใช้แบรนด์เดิม (${sys.brandTitle})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  ...catBrands.map(
                    (b) => DropdownMenuItem(
                      value: b.id,
                      child: Text(
                        b.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _selectedBrandId = v;
                    final ns = catalogSubSystemTitlesFor(
                      _selectedCatId,
                      brandId: v == '__KEEP__' ? sys.brandId : v,
                    );
                    _selectedSub = ns.isNotEmpty ? ns.first : '__CUSTOM__';
                    if (_selectedSub != '__CUSTOM__') {
                      _customSubCtrl.text = _selectedSub;
                    }
                  });
                },
              ),
            ],
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(
                  'mv_sub_${_selectedCatId}_${_selectedBrandId}_$_selectedSub'),
              initialValue: _selectedSub,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'หมวดหมู่ย่อย / กลุ่มบาน',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                ...subOptions.map(
                  (s) => DropdownMenuItem(
                    value: s,
                    child: Text(
                      s,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
                const DropdownMenuItem(
                  value: '__CUSTOM__',
                  child: Text(
                    '+ พิมพ์ชื่อหมวดหมู่ย่อยใหม่...',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.royalBlue,
                    ),
                  ),
                ),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _selectedSub = v;
                  if (v != '__CUSTOM__') {
                    _customSubCtrl.text = v;
                  }
                });
              },
            ),
            if (_selectedSub == '__CUSTOM__') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _customSubCtrl,
                decoration: const InputDecoration(
                  labelText: 'ระบุชื่อหมวดหมู่ย่อยใหม่',
                  hintText: 'เช่น ประตูบานสวิง, บานเลื่อน',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: () {
            if (_isStaffLoggedIn()) {
              showToolkitSnackBar(
                context,
                'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
              );
              Navigator.pop(context);
              return;
            }
            final targetSub = (_selectedSub == '__CUSTOM__'
                    ? _customSubCtrl.text.trim()
                    : _selectedSub.trim())
                .trim();
            if (targetSub == '__CUSTOM__' || targetSub == 'ทั้งหมด') {
              showToolkitSnackBar(
                context,
                'ไม่สามารถใช้คำสงวนระบบ ("__CUSTOM__" หรือ "ทั้งหมด") เป็นชื่อหมวดหมู่ย่อยได้',
              );
              return;
            }
            Navigator.pop(
              context,
              _MoveCategoryResult(
                selectedCatId: _selectedCatId,
                selectedBrandId: _selectedBrandId,
                targetSubTitle: targetSub,
              ),
            );
          },
          child: const Text('ย้ายหมวดหมู่'),
        ),
      ],
    );
  }
}

// =============================================================================
// Editable Row Models for Custom System Editor
// =============================================================================
List<MaterialRateItem> _studioHardwareCatalogRates() =>
    SeedRepository.instance.hardwareRates
        .where((h) =>
            h.visibleInCatalog ||
            h.code.startsWith('MKT-') ||
            h.code.startsWith('AUTO-') ||
            h.code == 'GEN-SIL-01')
        .toList();

String? _computeCutBrandOverride(String? candidateBrand, String parentBrand) {
  final cand = (candidateBrand ?? '').trim();
  if (cand.isEmpty) return null;
  final parentUp = parentBrand.trim().toUpperCase();
  if (parentUp.isNotEmpty && cand.toUpperCase() == parentUp) return null;
  return cand;
}

String? _resolveCutBrandOverride({
  required String code,
  String? explicitBrand,
  required String parentBrand,
  required Map<String, CustomPriceOverride> overrides,
}) {
  final cleanCode = code.trim();
  final exp = _computeCutBrandOverride(explicitBrand, parentBrand);
  if (cleanCode.isEmpty) return exp;
  final resolved = PricingEngine.resolveCatalogBrandForCode(
    code: cleanCode,
    preferredBrand: exp ?? parentBrand,
    catalog: SeedRepository.instance.allCatalogPrices,
    overrides: overrides,
  );
  if (resolved != null && resolved.trim().isNotEmpty) {
    return _computeCutBrandOverride(resolved, parentBrand);
  }
  return exp;
}

class _EditableCutRow {
  String section;
  final TextEditingController codeCtrl;
  final TextEditingController nameCtrl;
  final TextEditingController formulaCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController qtyFormulaCtrl;
  final TextEditingController stockMmCtrl;
  String angle;
  final TextEditingController initPriceCtrl;
  bool userEditedInitPrice = false;
  bool showQtyFormula;
  String? brandOverride;
  String? imagePath;
  String? imageUrl;

  _EditableCutRow({
    this.section = 'วงกบ / เฟรม',
    String code = '',
    String name = '',
    String formula = 'W',
    int qty = 1,
    String? qtyFormula,
    int stockMm = 6400,
    this.angle = '90° / 90°',
    String initPrice = '',
    this.brandOverride,
    this.imagePath,
    this.imageUrl,
  })  : codeCtrl = TextEditingController(text: code),
        nameCtrl = TextEditingController(text: name),
        formulaCtrl = TextEditingController(text: formula),
        qtyCtrl = TextEditingController(text: qty.toString()),
        qtyFormulaCtrl = TextEditingController(text: qtyFormula ?? ''),
        showQtyFormula = qtyFormula != null && qtyFormula.trim().isNotEmpty,
        stockMmCtrl = TextEditingController(text: stockMm.toString()),
        initPriceCtrl = TextEditingController(text: initPrice);

  void dispose() {
    codeCtrl.dispose();
    nameCtrl.dispose();
    formulaCtrl.dispose();
    qtyCtrl.dispose();
    qtyFormulaCtrl.dispose();
    stockMmCtrl.dispose();
    initPriceCtrl.dispose();
  }
}

class _EditableGlassRow {
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController qtyFormulaCtrl;
  bool showQtyFormula;
  bool siteCut;
  final TextEditingController wFormulaCtrl;
  final TextEditingController hFormulaCtrl;

  _EditableGlassRow({
    String name = 'กระจกบานหลัก',
    int qty = 2,
    String? qtyFormula,
    this.siteCut = false,
    String wFormula = '(W / 2) - 68',
    String hFormula = 'H - 140',
  })  : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty.toString()),
        qtyFormulaCtrl = TextEditingController(text: qtyFormula ?? ''),
        showQtyFormula = qtyFormula != null && qtyFormula.trim().isNotEmpty,
        wFormulaCtrl = TextEditingController(text: wFormula),
        hFormulaCtrl = TextEditingController(text: hFormula);

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    qtyFormulaCtrl.dispose();
    wFormulaCtrl.dispose();
    hFormulaCtrl.dispose();
  }
}

class _EditableHwRow {
  final TextEditingController codeCtrl;
  final TextEditingController nameCtrl;
  final TextEditingController qtyTextCtrl;
  final TextEditingController unitPriceCtrl;
  String? imageUrl;

  _EditableHwRow({
    String code = '',
    String name = '',
    String qtyText = '1 ชุด',
    String unitPrice = '',
    this.imageUrl,
  })  : codeCtrl = TextEditingController(text: code),
        nameCtrl = TextEditingController(text: name),
        qtyTextCtrl = TextEditingController(text: qtyText),
        unitPriceCtrl = TextEditingController(text: unitPrice);

  void dispose() {
    codeCtrl.dispose();
    nameCtrl.dispose();
    qtyTextCtrl.dispose();
    unitPriceCtrl.dispose();
  }
}

enum _PatternCopyScope { hardwareOnly, cutsOnly, cutsAndHardware }

class _PatternCopyResult {
  final _TemplateEntry template;
  final VerifiedFormulaTable resolvedTable;
  final bool replaceExisting;

  const _PatternCopyResult({
    required this.template,
    required this.resolvedTable,
    required this.replaceExisting,
  });
}

List<_TemplateEntry> _collectAllFormulaTemplates() {
  final out = <_TemplateEntry>[];
  for (final cat in CatalogDefinitions.categories.where((c) => c.enabled)) {
    for (final sys in cat.directSystems.where((s) => s.enabled)) {
      for (final pat in sys.patterns.where((p) => p.enabled)) {
        out.add(
          _TemplateEntry(
            categoryId: cat.id,
            categoryTitle: cat.title,
            brandTitle: cat.title,
            priceBrandKey: 'MARKET',
            systemTitle: sys.title,
            pattern: pat,
          ),
        );
      }
      for (final tab in sys.subTabs.where((t) => t.enabled)) {
        for (final pat in tab.patterns.where((p) => p.enabled)) {
          out.add(
            _TemplateEntry(
              categoryId: cat.id,
              categoryTitle: cat.title,
              brandTitle: cat.title,
              priceBrandKey: 'MARKET',
              systemTitle: '${sys.title} (${tab.title})',
              pattern: pat,
            ),
          );
        }
      }
    }
    for (final brand in cat.brands.where((b) => b.enabled)) {
      for (final pat in brand.directPatterns.where((p) => p.enabled)) {
        out.add(
          _TemplateEntry(
            categoryId: cat.id,
            categoryTitle: cat.title,
            brandTitle: brand.title,
            priceBrandKey: brand.priceBrandKey,
            systemTitle: brand.subtitle.isNotEmpty
                ? brand.subtitle
                : 'ชุดระบบโปรไฟล์',
            pattern: pat,
          ),
        );
      }
      for (final sys in brand.systems.where((s) => s.enabled)) {
        for (final pat in sys.patterns.where((p) => p.enabled)) {
          out.add(
            _TemplateEntry(
              categoryId: cat.id,
              categoryTitle: cat.title,
              brandTitle: brand.title,
              priceBrandKey: brand.priceBrandKey,
              systemTitle: sys.title,
              pattern: pat,
            ),
          );
        }
        for (final tab in sys.subTabs.where((t) => t.enabled)) {
          for (final pat in tab.patterns.where((p) => p.enabled)) {
            out.add(
              _TemplateEntry(
                categoryId: cat.id,
                categoryTitle: cat.title,
                brandTitle: brand.title,
                priceBrandKey: brand.priceBrandKey,
                systemTitle: '${sys.title} (${tab.title})',
                pattern: pat,
              ),
            );
          }
        }
      }
    }
  }
  // Include user-created CustomProfileSystems so users can copy from their own saved patterns too!
  for (final cs in SeedRepository.instance.customSystems.where((s) => s.enabled)) {
    final pat = PatternCardDef(
      id: cs.id,
      title: cs.patternTitle,
      subtitle: cs.patternSubtitle,
      baseFormulaKey: cs.id,
      tableMode: cs.tableMode,
      auxType: cs.auxType,
    );
    out.add(
      _TemplateEntry(
        categoryId: cs.categoryId,
        categoryTitle: 'โปรไฟล์ที่สร้างเอง',
        brandTitle: cs.brandTitle,
        priceBrandKey: cs.priceBrandKey,
        systemTitle: cs.systemTitle,
        pattern: pat,
      ),
    );
  }
  return out;
}

Future<_PatternCopyResult?> _showBulkCopyFromPatternDialog(
  BuildContext context, {
  required _PatternCopyScope scope,
  String preferredBrandKey = '',
}) async {
  final templates = _collectAllFormulaTemplates();
  final brands = <String>{};
  for (final t in templates) {
    final bk = t.priceBrandKey.trim().toUpperCase();
    if (bk.isNotEmpty) brands.add(bk);
  }
  final prefUpper = preferredBrandKey.trim().toUpperCase();
  final orderedBrands = <String>[
    'ทั้งหมด',
    if (prefUpper.isNotEmpty && brands.contains(prefUpper)) prefUpper,
    if (brands.contains('ALUMET') && prefUpper != 'ALUMET') 'ALUMET',
    ...brands.where((b) => b != prefUpper && b != 'ALUMET').toList()..sort(),
  ];

  String query = '';
  String selectedBrand =
      (prefUpper.isNotEmpty && brands.contains(prefUpper)) ? prefUpper : 'ทั้งหมด';
  bool replaceExisting = true;
  _TemplateEntry? picked;

  final titleText = switch (scope) {
    _PatternCopyScope.hardwareOnly => 'คัดลอกอุปกรณ์ทั้งหมดจากรุ่นอื่น',
    _PatternCopyScope.cutsOnly => 'คัดลอกเส้นอลูมิเนียมทั้งหมดจากรุ่นอื่น',
    _PatternCopyScope.cutsAndHardware => 'คัดลอกเส้น + อุปกรณ์ทั้งชุดจากรุ่นอื่น',
  };
  final subText = switch (scope) {
    _PatternCopyScope.hardwareOnly =>
      'เลือกรูปแบบต้นแบบที่ใช้อุปกรณ์ชุดเดียวกัน ระบบจะดึงรายการอุปกรณ์พร้อมรหัสและจำนวนมาวางทีเดียว',
    _PatternCopyScope.cutsOnly =>
      'เลือกรูปแบบต้นแบบที่ใช้หน้าตัดเดียวกัน ระบบจะดึงรายการเส้นและสูตรตัดทั้งหมดมาวางทีเดียว',
    _PatternCopyScope.cutsAndHardware =>
      'เลือกรูปแบบต้นแบบ ระบบจะดึงทั้งรายการเส้นอลูมิเนียมและอุปกรณ์ทั้งหมดมาวางในครั้งเดียว',
  };

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModal) {
        final q = query.trim().toLowerCase();
        final qTokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        final filtered = templates.where((t) {
          if (selectedBrand != 'ทั้งหมด' &&
              t.priceBrandKey.trim().toUpperCase() != selectedBrand) {
            return false;
          }
          if (qTokens.isEmpty) return true;
          final rawHay =
              '${t.pattern.title} ${t.brandTitle} ${t.systemTitle} ${t.categoryTitle}'
                  .toLowerCase();
          final hay = '$rawHay '
              '${rawHay.contains('alumet') ? 'อลูเมท ' : ''}'
              '${rawHay.contains('smart') ? 'สมาร์ท เอ็กซ์ ' : ''}'
              '${rawHay.contains('iconiq') ? 'ไอคอนิค ยูโร ' : ''}'
              '${rawHay.contains('nex') ? 'เน็กซ์ ' : ''}';
          return qTokens.every((tok) => hay.contains(tok));
        }).toList();

        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 650),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                titleText,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: ToolkitColors.slateDark,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        Text(
                          subText,
                          style: const TextStyle(
                            fontSize: 12,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Replace vs Append toggle
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                key: const ValueKey('copy_mode_replace'),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                label: const Center(
                                  child: Text('แทนที่รายการเดิม',
                                      style: TextStyle(fontSize: 12)),
                                ),
                                selected: replaceExisting,
                                selectedColor: ToolkitColors.softBlueBg,
                                onSelected: (_) =>
                                    setModal(() => replaceExisting = true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                key: const ValueKey('copy_mode_append'),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                label: const Center(
                                  child: Text('เพิ่มต่อท้ายรายการเดิม',
                                      style: TextStyle(fontSize: 12)),
                                ),
                                selected: !replaceExisting,
                                selectedColor: ToolkitColors.softBlueBg,
                                onSelected: (_) =>
                                    setModal(() => replaceExisting = false),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const ValueKey('bulk_copy_pattern_search'),
                          decoration: InputDecoration(
                            hintText:
                                'ค้นหาชื่อรุ่น เช่น บานเลื่อน 2 บาน, บานเปิด, ไอคอนิค, Smart X...',
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onChanged: (v) => setModal(() => query = v),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 34,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: orderedBrands.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final b = orderedBrands[i];
                              final sel = selectedBrand == b;
                              return ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(b,
                                    style: const TextStyle(fontSize: 11.5)),
                                selected: sel,
                                selectedColor: ToolkitColors.softBlueBg,
                                onSelected: (_) =>
                                    setModal(() => selectedBrand = b),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'พบ ${filtered.length} รูปแบบ — แตะที่รุ่นเพื่อคัดลอกทันที',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                        const Divider(height: 10),
                      ],
                    ),
                  ),
                  if (filtered.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'ไม่พบรูปแบบที่ค้นหา',
                            style: TextStyle(color: ToolkitColors.slateMuted),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final t = filtered[i];
                        return ListTile(
                          key: ValueKey('bulk_copy_pick_${t.pattern.id}_$i'),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          title: Text(
                            t.pattern.title,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${t.brandTitle} · ${t.systemTitle}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.copy_all_rounded,
                            size: 19,
                            color: ToolkitColors.royalBlue,
                          ),
                          onTap: () {
                            picked = t;
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  if (picked == null) return null;
  final tpl = picked!;
  CustomProfileSystem? customHit;
  for (final cs in SeedRepository.instance.customSystems) {
    if (cs.id == tpl.pattern.id) {
      customHit = cs;
      break;
    }
  }
  final VerifiedFormulaTable resolved;
  if (customHit != null) {
    resolved = customHit.formulaTable;
  } else {
    final defaultOpts = <String, String>{
      for (final g in tpl.pattern.optionGroups) g.id: g.defaultValue,
    };
    resolved = ParametricSystemResolver.resolveFormulaTable(
      pattern: tpl.pattern,
      selectedOptions: defaultOpts,
      seed: SeedRepository.instance,
    );
  }
  return _PatternCopyResult(
    template: tpl,
    resolvedTable: resolved,
    replaceExisting: replaceExisting,
  );
}

// =============================================================================
// Custom Profile System Editor Screen
// =============================================================================
String _fmtEditablePrice(double price) {
  if (!price.isFinite) return '';
  return price == price.roundToDouble()
      ? price.round().toString()
      : price.toStringAsFixed(2);
}

class CustomSystemEditorScreen extends StatefulWidget {
  final CustomProfileSystem? initialSystem;
  final String defaultCategoryId;
  final bool isNewClone;

  const CustomSystemEditorScreen({
    super.key,
    this.initialSystem,
    this.defaultCategoryId = 'cat2_pattana',
    this.isNewClone = false,
  });

  @override
  State<CustomSystemEditorScreen> createState() =>
      _CustomSystemEditorScreenState();
}

class _CustomSystemEditorScreenState extends State<CustomSystemEditorScreen> {
  late String _systemId;
  late String _categoryId;
  late String _selectedBrandPreset; // existing brand id or '__NEW__'
  late String _selectedSubSystemPreset; // existing sub-system title or '__CUSTOM__'
  late final TextEditingController _brandTitleCtrl;
  late final TextEditingController _priceBrandKeyCtrl;
  late final TextEditingController _systemTitleCtrl;
  late final TextEditingController _patternTitleCtrl;
  late final TextEditingController _patternSubtitleCtrl;
  String? _brandLogoPath;
  String? _patternImagePath;
  late String _dimMode; // 'WH' | 'WH_H1' | 'WH_WF' | 'W1_W2_H' | 'WH_LIGHTS' | 'CORNER_W1W2'

  // Live Formula Test Bench Inputs
  final TextEditingController _testWCtrl = TextEditingController(text: '2000');
  final TextEditingController _testHCtrl = TextEditingController(text: '2050');
  final TextEditingController _testAuxCtrl =
      TextEditingController(text: '1650');
  final TextEditingController _testSlCtrl = TextEditingController(text: '3000');
  final TextEditingController _testSrCtrl = TextEditingController(text: '4000');
  final TextEditingController _testThCtrl = TextEditingController(text: '600');
  final TextEditingController _testNlCtrl = TextEditingController(text: '3');
  final TextEditingController _testNrCtrl = TextEditingController(text: '4');
  final TextEditingController _testNtCtrl = TextEditingController(text: '1');

  final List<_EditableCutRow> _cuts = [];
  final List<_EditableGlassRow> _glasses = [];
  final List<_EditableHwRow> _hardware = [];

  List<CatalogProfileOption> _catalogProfiles = const [];
  List<MaterialRateItem> _catalogHardware = const [];
  Map<String, CustomPriceOverride> _priceOverrides = const {};
  Map<String, CustomMaterialRateOverride> _matOverrides = const {};
  bool _saving = false;
  late CloudSyncState _lastSyncState;

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      setState(() {});
    }
  }

  void _initCatalogCaches() {
    _catalogProfiles = buildCatalogProfileOptions(
      catalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: const {},
    );
    _catalogHardware = _studioHardwareCatalogRates();
    _refreshCatalogCachesFromDb();
  }

  Future<void> _refreshCatalogCachesFromDb() async {
    try {
      final pOv = await AppDatabase.instance.getAllCustomPrices();
      final mOv = await AppDatabase.instance.getAllCustomMaterialRates();
      if (!mounted) return;
      setState(() {
        _priceOverrides = pOv;
        _matOverrides = mOv;
        _catalogProfiles = buildCatalogProfileOptions(
          catalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: pOv,
        );
        _catalogHardware = PricingEngine.mergeMaterialRates(
          _studioHardwareCatalogRates(),
          mOv,
          category: 'HARDWARE',
        );
      });
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _initCatalogCaches();
    final init = widget.initialSystem;
    _systemId = init?.id ?? 'cust_sys_${DateTime.now().millisecondsSinceEpoch}';
    _categoryId =
        _normalizeCategoryId(init?.categoryId ?? widget.defaultCategoryId);

    final existingBrands = _brandsForCategory(_categoryId);
    if (init != null && existingBrands.any((b) => b.id == init.brandId)) {
      _selectedBrandPreset = init.brandId;
    } else {
      _selectedBrandPreset = '__NEW__';
    }

    _brandTitleCtrl = TextEditingController(
      text: init?.brandTitle ??
          (_categoryId == 'cat1_market' ? 'ชุดตลาด' : 'แบรนด์โปรไฟล์ใหม่'),
    );
    _priceBrandKeyCtrl = TextEditingController(
      text: init?.priceBrandKey ??
          (_categoryId == 'cat1_market' ? 'MARKET' : 'CUSTOM'),
    );
    final initSubs = catalogSubSystemTitlesFor(
      _categoryId,
      brandId: _selectedBrandPreset,
    );
    final rawInitSub = init?.systemTitle.trim() ?? '';
    String matchedSub = '__CUSTOM__';
    if (rawInitSub.isNotEmpty) {
      for (final s in initSubs) {
        if (s.trim().toLowerCase() == rawInitSub.toLowerCase()) {
          matchedSub = s;
          break;
        }
      }
    } else if (initSubs.isNotEmpty) {
      matchedSub = initSubs.first;
    }
    _selectedSubSystemPreset = matchedSub;
    _systemTitleCtrl = TextEditingController(
      text: rawInitSub.isNotEmpty
          ? rawInitSub
          : (matchedSub != '__CUSTOM__' ? matchedSub : 'บานเลื่อน'),
    );
    _patternTitleCtrl = TextEditingController(
      text: init?.patternTitle ?? 'บานเลื่อนสลับ 2 บาน (ชุดใหม่)',
    );
    _patternSubtitleCtrl = TextEditingController(
      text: init?.patternSubtitle ?? '',
    );
    _brandLogoPath = init?.brandLogoPath;
    _patternImagePath = init?.patternImagePath;

    final hasLightVarsInInit = init != null &&
        (init.formulaTable.cuts.any((c) =>
                RegExp(r'\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b').hasMatch(
                  '${c.formula} ${c.qtyFormula ?? ''}',
                )) ||
            init.formulaTable.glasses.any((g) =>
                RegExp(r'\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b').hasMatch(
                  '${g.wFormula} ${g.hFormula} ${g.qtyFormula ?? ''}',
                )));
    if (init?.tableMode == InputTableMode.cornerW1W2) {
      _dimMode = 'CORNER_W1W2';
    } else if (hasLightVarsInInit) {
      _dimMode = 'WH_LIGHTS';
    } else if (init?.auxType == AuxDimensionType.refHeightH1 ||
        init?.auxType == AuxDimensionType.transomHeightHt) {
      _dimMode = 'WH_H1';
    } else if (init?.auxType == AuxDimensionType.sideFixWf) {
      _dimMode = 'WH_WF';
    } else if (init?.auxType == AuxDimensionType.secondWidthW2) {
      _dimMode = 'W1_W2_H';
    } else {
      _dimMode = 'WH';
    }

    if (init != null) {
      for (final c in init.formulaTable.cuts) {
        _cuts.add(
          _EditableCutRow(
            section: c.section,
            code: c.code,
            name: c.name,
            formula: c.formula,
            qty: c.qty,
            qtyFormula: c.qtyFormula,
            stockMm: c.stockMm,
            angle: c.angle,
            brandOverride: c.brandOverride,
            imagePath: init.profileImagePaths[c.code],
            imageUrl: c.imageUrl,
          ),
        );
      }
      for (final g in init.formulaTable.glasses) {
        _glasses.add(
          _EditableGlassRow(
            name: g.name,
            qty: g.qty,
            qtyFormula: g.qtyFormula,
            siteCut: g.siteCut,
            wFormula: g.wFormula,
            hFormula: g.hFormula,
          ),
        );
      }
      for (final h in init.formulaTable.hardware) {
        _hardware.add(
          _EditableHwRow(
            code: h.code,
            name: h.name,
            qtyText: h.qtyText,
            imageUrl: h.imageUrl,
          ),
        );
      }
    } else {
      // Starter rows for blank creation
      _cuts.addAll([
        _EditableCutRow(
          section: 'วงกบ / เฟรม',
          code: 'NEW-101',
          name: 'เฟรมบน',
          formula: 'W - 50',
          qty: 1,
        ),
        _EditableCutRow(
          section: 'วงกบ / เฟรม',
          code: 'NEW-102',
          name: 'เฟรมล่าง',
          formula: 'W - 50',
          qty: 1,
        ),
        _EditableCutRow(
          section: 'วงกบ / เฟรม',
          code: 'NEW-103',
          name: 'เฟรมข้าง',
          formula: 'H',
          qty: 2,
        ),
        _EditableCutRow(
          section: 'กรอบบาน',
          code: 'NEW-201',
          name: 'เสากรอบบานตั้ง',
          formula: 'H - 65',
          qty: 4,
        ),
        _EditableCutRow(
          section: 'กรอบบาน',
          code: 'NEW-202',
          name: 'ขวางบน/ล่างกรอบบาน',
          formula: '(W / 2) - 8',
          qty: 4,
        ),
      ]);
      _glasses.add(
        _EditableGlassRow(
          name: 'กระจกบานเลื่อน',
          qty: 2,
          siteCut: false,
          wFormula: '(W / 2) - 68',
          hFormula: 'H - 140',
        ),
      );
      _hardware.addAll([
        _EditableHwRow(code: 'HW-01', name: 'ล้อบานเลื่อนคู่', qtyText: '2 คู่'),
        _EditableHwRow(code: 'HW-02', name: 'ชุดมือจับล็อก', qtyText: '1 ชุด'),
      ]);
    }
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _brandTitleCtrl.dispose();
    _priceBrandKeyCtrl.dispose();
    _systemTitleCtrl.dispose();
    _patternTitleCtrl.dispose();
    _patternSubtitleCtrl.dispose();
    _testWCtrl.dispose();
    _testHCtrl.dispose();
    _testAuxCtrl.dispose();
    _testSlCtrl.dispose();
    _testSrCtrl.dispose();
    _testThCtrl.dispose();
    _testNlCtrl.dispose();
    _testNrCtrl.dispose();
    _testNtCtrl.dispose();
    for (final c in _cuts) {
      c.dispose();
    }
    for (final g in _glasses) {
      g.dispose();
    }
    for (final h in _hardware) {
      h.dispose();
    }
    super.dispose();
  }

  List<BrandDef> _brandsForCategory(String catId) {
    final cat = CatalogDefinitions.categories.firstWhere(
      (c) => c.id == catId,
      orElse: () => CatalogDefinitions.categories[1],
    );
    return cat.brands;
  }

  static double _parseFiniteOr(String raw, double fallback, {double min = 0.0}) {
    final v = double.tryParse(raw.trim());
    if (v == null || !v.isFinite) return fallback;
    return v < min ? min : v;
  }

  Map<String, double> _testVariables() {
    final w = _parseFiniteOr(_testWCtrl.text, 2000.0, min: 1.0);
    final h = _parseFiniteOr(_testHCtrl.text, 2050.0, min: 1.0);
    final safeH = h < 100.0 ? 100.0 : h;
    final defaultAux = _dimMode == 'WH_WF'
        ? 900.0
        : (_dimMode == 'W1_W2_H' ? 1000.0 : 1650.0);
    final aux = _parseFiniteOr(_testAuxCtrl.text, defaultAux, min: 0.0);
    final sl = _parseFiniteOr(_testSlCtrl.text, 0.0, min: 0.0);
    final sr = _parseFiniteOr(_testSrCtrl.text, 0.0, min: 0.0);
    final th = _parseFiniteOr(_testThCtrl.text, 0.0, min: 0.0);
    final nl = sl > 0
        ? (int.tryParse(_testNlCtrl.text.trim()) ?? 1).clamp(1, 99).toDouble()
        : 0.0;
    final nr = sr > 0
        ? (int.tryParse(_testNrCtrl.text.trim()) ?? 1).clamp(1, 99).toDouble()
        : 0.0;
    final nt = th > 0
        ? (int.tryParse(_testNtCtrl.text.trim()) ?? 1).clamp(1, 99).toDouble()
        : 0.0;
    return {
      'W': w,
      'H': h,
      'W1': w,
      'W2': (_dimMode == 'CORNER_W1W2' || _dimMode == 'W1_W2_H') ? aux : w,
      'H1': _dimMode == 'WH_H1' ? aux : h,
      'H_t': (safeH - aux).clamp(100.0, safeH).toDouble(),
      'W_f': _dimMode == 'WH_WF' ? aux : 800.0,
      'N': 2.0,
      'DripLen': w,
      'SL': sl,
      'NL': nl,
      'SR': sr,
      'NR': nr,
      'TH': th,
      'NT': nt,
      'W_ALL': w + sl + sr,
      'H_ALL': h + th,
    };
  }

  Future<String?> _pickAndSaveImage(String prefix) async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(source: ImageSource.gallery);
    if (xfile == null) return null;
    final bytes = await xfile.readAsBytes();
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, 'custom_systems'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final ext =
        p.extension(xfile.path).isEmpty ? '.png' : p.extension(xfile.path);
    final dest = File(
      p.join(dir.path, '${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext'),
    );
    await dest.writeAsBytes(bytes);
    return dest.path;
  }

  void _appendFormulaToken(TextEditingController ctrl, String token) {
    if (token == 'วัดตามจริง') {
      setState(() => ctrl.text = 'วัดตามจริง');
      return;
    }
    final cur = ctrl.text.trim();
    if (cur == 'วัดตามจริง' || cur.isEmpty) {
      setState(() => ctrl.text = token);
    } else {
      setState(() => ctrl.text = '$cur $token');
    }
  }

  Future<void> _saveSystem() async {
    if (_saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final patTitle = _patternTitleCtrl.text.trim();
    final bTitle = _brandTitleCtrl.text.trim();
    final sysTitle = _systemTitleCtrl.text.trim();
    if (patTitle.isEmpty) {
      showToolkitSnackBar(context, 'กรุณากรอกชื่อรูปแบบบาน');
      return;
    }
    if (sysTitle == '__CUSTOM__' || sysTitle == 'ทั้งหมด') {
      showToolkitSnackBar(
        context,
        'ไม่สามารถใช้คำสงวนระบบ ("__CUSTOM__" หรือ "ทั้งหมด") เป็นชื่อหมวดหมู่ย่อยได้',
      );
      return;
    }
    if (_categoryId != 'cat1_market' && bTitle.isEmpty) {
      showToolkitSnackBar(context, 'กรุณากรอกชื่อแบรนด์ผู้ผลิต');
      return;
    }
    final hasAnyCut = _cuts.any((c) => c.codeCtrl.text.trim().isNotEmpty);
    final hasAnyGlass = _glasses.any((g) => g.nameCtrl.text.trim().isNotEmpty);
    final hasAnyHw = _hardware.any((h) =>
        h.nameCtrl.text.trim().isNotEmpty || h.codeCtrl.text.trim().isNotEmpty);
    if (!hasAnyCut && !hasAnyGlass && !hasAnyHw) {
      showToolkitSnackBar(
        context,
        'กรุณาเพิ่มรายการอย่างน้อย 1 รายการ (หน้าตัดอลูมิเนียม, กระจก, หรืออุปกรณ์)',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final candidateBrandKey = _categoryId == 'cat1_market'
          ? 'MARKET'
          : (_priceBrandKeyCtrl.text.trim().isEmpty
              ? 'CUSTOM'
              : _priceBrandKeyCtrl.text.trim().toUpperCase());
      final rawBrandKey = (candidateBrandKey == 'ทั้งหมด' ||
              candidateBrandKey == '__CUSTOM__')
          ? 'CUSTOM'
          : candidateBrandKey;

      final resolvedBrandId = _selectedBrandPreset != '__NEW__'
          ? _selectedBrandPreset
          : (widget.initialSystem?.brandId.startsWith('cust_brand_') == true
              ? widget.initialSystem!.brandId
              : 'cust_brand_${rawBrandKey.toLowerCase()}');

      final cutSpecs = <CutPieceSpec>[];
      final profImgMap = <String, String>{};
      final priceBatch = <CustomPriceOverride>[];

      for (final c in _cuts) {
        final code = c.codeCtrl.text.trim();
        if (code.isEmpty) continue;
        final name =
            c.nameCtrl.text.trim().isEmpty ? code : c.nameCtrl.text.trim();
        final qty = (int.tryParse(c.qtyCtrl.text.trim()) ?? 1).clamp(1, 999);
        final rawStock = int.tryParse(c.stockMmCtrl.text.trim());
        final stockMm = rawStock == 0 ? 0 : (rawStock ?? 6400).clamp(1000, 12000);
        final formula = c.formulaCtrl.text.trim().isEmpty
            ? 'วัดตามจริง'
            : c.formulaCtrl.text.trim();

        final qtyFormula = c.qtyFormulaCtrl.text.trim();
        final resolvedBrandOv = _resolveCutBrandOverride(
          code: code,
          explicitBrand: c.brandOverride,
          parentBrand: rawBrandKey,
          overrides: _priceOverrides,
        );
        final effectiveRowBrand =
            (resolvedBrandOv ?? rawBrandKey).trim().toUpperCase();
        cutSpecs.add(
          CutPieceSpec(
            section: c.section,
            code: code,
            name: name,
            stockMm: stockMm,
            qty: qty,
            qtyText: qtyFormula.isNotEmpty ? '$qtyFormula ชิ้น' : '$qty ชิ้น',
            angle: c.angle,
            formula: formula,
            brandOverride: resolvedBrandOv,
            qtyFormula: qtyFormula.isNotEmpty ? qtyFormula : null,
            imageUrl: c.imageUrl,
          ),
        );

        if (c.imagePath != null && c.imagePath!.trim().isNotEmpty) {
          profImgMap[code] = c.imagePath!.trim();
        }

        final initPrice = double.tryParse(c.initPriceCtrl.text.trim());
        final existsInCatalog = SeedRepository.instance.allCatalogPrices.any(
          (s) =>
              s.brand.trim().toUpperCase() == effectiveRowBrand &&
              s.code.trim().toUpperCase() == code.toUpperCase(),
        );
        if (initPrice != null &&
            initPrice > 0 &&
            (!existsInCatalog || c.userEditedInitPrice)) {
          for (final col in const [
            'ตัวดิบ MILL',
            'ชุบขาว',
            'อบขาว (8911)',
            'อบดำ (8816)',
            'เทาซาฮาร่า (8820)',
            'ลายไม้ (15656 / 15659)',
          ]) {
            priceBatch.add(
              CustomPriceOverride(
                skuKey: '$effectiveRowBrand|$code|1.2 มม.|$col',
                brand: effectiveRowBrand,
                code: code,
                name: name,
                thickness: '1.2 มม.',
                color: col,
                stockM: stockMm / 1000.0,
                pricePerBar: initPrice,
              ),
            );
          }
        }
      }

      final glassSpecs = <GlassPieceSpec>[];
      for (final g in _glasses) {
        final name = g.nameCtrl.text.trim();
        if (name.isEmpty) continue;
        final qty = (int.tryParse(g.qtyCtrl.text.trim()) ?? 1).clamp(1, 99);
        final qtyFormula = g.qtyFormulaCtrl.text.trim();
        glassSpecs.add(
          GlassPieceSpec(
            name: name,
            qty: qty,
            qtyText: qtyFormula.isNotEmpty ? '$qtyFormula แผ่น' : '$qty แผ่น',
            siteCut: g.siteCut,
            wFormula: g.siteCut ? '' : g.wFormulaCtrl.text.trim(),
            hFormula: g.siteCut ? '' : g.hFormulaCtrl.text.trim(),
            qtyFormula: qtyFormula.isNotEmpty ? qtyFormula : null,
          ),
        );
      }

      final hwSpecs = <HardwareItemSpec>[];
      for (final h in _hardware) {
        final name = h.nameCtrl.text.trim();
        final code = h.codeCtrl.text.trim();
        if (name.isEmpty && code.isEmpty) continue;
        final effName = name.isEmpty ? code : name;
        final qt = h.qtyTextCtrl.text.trim().isEmpty
            ? '1 ชิ้น'
            : h.qtyTextCtrl.text.trim();
        hwSpecs.add(
          HardwareItemSpec(
            code: code,
            name: effName,
            qtyText: qt,
            imageUrl: h.imageUrl,
          ),
        );

        final uPrice = double.tryParse(h.unitPriceCtrl.text.trim());
        if (uPrice != null && uPrice >= 0) {
          final existingCatalogHw = code.isNotEmpty
              ? _catalogHardware
                  .where((r) =>
                      r.code.trim().toUpperCase() == code.toUpperCase())
                  .firstOrNull
              : null;
          final isUnchangedCatalogPrice = existingCatalogHw != null &&
              (existingCatalogHw.effectivePrice - uPrice).abs() < 0.01;
          if (!isUnchangedCatalogPrice) {
            final m = RegExp(r'^(\d+(?:\.\d+)?)\s*(.*)$').firstMatch(qt);
            final unit = m != null && m.group(2)!.trim().isNotEmpty
                ? m.group(2)!.trim()
                : (existingCatalogHw?.unit ?? 'ชิ้น');
            final rKey = existingCatalogHw?.rateKey ??
                (code.isNotEmpty ? 'HW|$code|$effName' : 'HW||$effName');
            await AppDatabase.instance.upsertCustomMaterialRate(
              CustomMaterialRateOverride(
                rateKey: rKey,
                category: 'HARDWARE',
                code: code,
                name: existingCatalogHw?.name ?? effName,
                unit: unit,
                price: uPrice,
              ),
            );
          }
        }
      }

      if (priceBatch.isNotEmpty) {
        await AppDatabase.instance.upsertCustomPricesBatch(priceBatch);
      }

      final tableMode = _dimMode == 'CORNER_W1W2'
          ? InputTableMode.cornerW1W2
          : InputTableMode.standardMultiRow;
      final AuxDimensionType auxType = switch (_dimMode) {
        'WH_H1' =>
          widget.initialSystem?.auxType == AuxDimensionType.transomHeightHt
              ? AuxDimensionType.transomHeightHt
              : AuxDimensionType.refHeightH1,
        'WH_WF' => AuxDimensionType.sideFixWf,
        'W1_W2_H' => AuxDimensionType.secondWidthW2,
        _ => AuxDimensionType.none,
      };
      final existingAuxLabel = widget.initialSystem?.auxLabel?.trim();
      final String? auxLabel = auxType == AuxDimensionType.none
          ? null
          : (widget.initialSystem?.auxType == auxType &&
                  existingAuxLabel != null &&
                  existingAuxLabel.isNotEmpty)
              ? existingAuxLabel
              : switch (auxType) {
                  AuxDimensionType.refHeightH1 => 'สูงบานหลัก H1 (มม.)',
                  AuxDimensionType.transomHeightHt => 'สูงช่องแสง H_t (มม.)',
                  AuxDimensionType.sideFixWf => 'กว้างช่องแสง/บานหลัก W_f (มม.)',
                  AuxDimensionType.secondWidthW2 => 'กว้างชุดที่ 2 W2 (มม.)',
                  AuxDimensionType.none => null,
                };

      final now = DateTime.now();
      final savedSys = CustomProfileSystem(
        id: _systemId,
        categoryId: _categoryId,
        brandId: resolvedBrandId,
        brandTitle: _categoryId == 'cat1_market' ? 'ชุดตลาด' : bTitle,
        priceBrandKey: rawBrandKey,
        brandLogoPath: _brandLogoPath,
        systemTitle: sysTitle.isEmpty ? 'ชุดโปรไฟล์' : sysTitle,
        patternTitle: patTitle,
        patternSubtitle: _patternSubtitleCtrl.text.trim(),
        patternImagePath: _patternImagePath,
        tableMode: tableMode,
        auxType: auxType,
        auxLabel: auxLabel,
        formulaTable: VerifiedFormulaTable(
          key: _systemId,
          header: patTitle,
          cuts: cutSpecs,
          glasses: glassSpecs,
          hardware: hwSpecs,
        ),
        profileImagePaths: profImgMap,
        enabled: widget.initialSystem?.enabled ?? true,
        createdAt: widget.initialSystem?.createdAt ?? now,
        updatedAt: now,
      );

      await AppDatabase.instance.upsertCustomProfileSystem(savedSys);
      await SeedRepository.instance.reloadCustomSystems();
      if (SeedRepository.instance.getFormulaOverride(_systemId) != null) {
        await AppDatabase.instance.deleteFormulaOverride(_systemId);
        await SeedRepository.instance.reloadFormulaOverrides();
      }

      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'บันทึกชุดโปรไฟล์ "$patTitle" พร้อมซิงก์เข้าเมนูคำนวณแล้ว',
      );
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, savedSys);
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกชุดโปรไฟล์ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickMultiProfilesForCustomSystem() async {
    final prefBrand = _categoryId == 'cat1_market'
        ? 'MARKET'
        : _priceBrandKeyCtrl.text.trim();
    final pickedList = await showMultiProfileCatalogPicker(
      context: context,
      currentBrandKey: prefBrand,
      customOverrides: _priceOverrides,
    );
    if (pickedList == null || pickedList.isEmpty || !mounted) return;
    setState(() {
      for (final opt in pickedList) {
        _cuts.add(
          _EditableCutRow(
            section: 'กรอบบาน',
            code: opt.code,
            name: opt.name,
            formula: 'W',
            qty: 2,
            stockMm: opt.stockMm,
            brandOverride: _computeCutBrandOverride(opt.brand, prefBrand),
          ),
        );
      }
    });
    showToolkitSnackBar(
      context,
      'เพิ่มรหัสเส้นที่เลือก ${pickedList.length} รายการเข้าตารางแล้ว',
    );
  }

  Future<void> _pickMultiHardwareForCustomSystem() async {
    final pickedList = await showMultiHardwareCatalogPicker(
      context: context,
      materialOverrides: _matOverrides,
    );
    if (pickedList == null || pickedList.isEmpty || !mounted) return;
    setState(() {
      for (final hw in pickedList) {
        final unit = hw.unit.trim().isNotEmpty ? hw.unit.trim() : 'ชิ้น';
        final priceStr = hw.effectivePrice > 0
            ? _fmtEditablePrice(hw.effectivePrice)
            : '';
        _hardware.add(
          _EditableHwRow(
            code: hw.code,
            name: hw.name,
            qtyText: '1 $unit',
            unitPrice: priceStr,
          ),
        );
      }
    });
    showToolkitSnackBar(
      context,
      'เพิ่มอุปกรณ์ที่เลือก ${pickedList.length} รายการเข้าตารางแล้ว',
    );
  }

  Future<void> _bulkCopyFromPattern(_PatternCopyScope scope) async {
    final res = await _showBulkCopyFromPatternDialog(
      context,
      scope: scope,
      preferredBrandKey: _priceBrandKeyCtrl.text.trim(),
    );
    if (res == null || !mounted) return;
    final tbl = res.resolvedTable;
    final copyCuts = scope == _PatternCopyScope.cutsOnly ||
        scope == _PatternCopyScope.cutsAndHardware;
    final copyHw = scope == _PatternCopyScope.hardwareOnly ||
        scope == _PatternCopyScope.cutsAndHardware;

    final hwRateByCode = <String, MaterialRateItem>{
      for (final r in _catalogHardware)
        if (r.code.trim().isNotEmpty) r.code.trim().toUpperCase(): r,
    };

    final List<VoidCallback> toDispose = [];
    setState(() {
      if (copyCuts) {
        if (res.replaceExisting) {
          for (final c in _cuts) {
            toDispose.add(c.dispose);
          }
          _cuts.clear();
        }
        final targetBrand = _categoryId == 'cat1_market'
            ? 'MARKET'
            : _priceBrandKeyCtrl.text.trim();
        for (final c in tbl.cuts) {
          final srcBrand =
              (c.brandOverride != null && c.brandOverride!.trim().isNotEmpty)
                  ? c.brandOverride!.trim()
                  : res.template.priceBrandKey.trim();
          _cuts.add(
            _EditableCutRow(
              section: c.section,
              code: c.code,
              name: c.name,
              formula: c.formula,
              qty: c.qty,
              qtyFormula: c.qtyFormula,
              stockMm: c.stockMm,
              angle: c.angle,
              brandOverride: _computeCutBrandOverride(srcBrand, targetBrand),
              imageUrl: c.imageUrl,
            ),
          );
        }
      }
      if (copyHw) {
        if (res.replaceExisting) {
          for (final h in _hardware) {
            toDispose.add(h.dispose);
          }
          _hardware.clear();
        }
        for (final h in tbl.hardware) {
          final rate = hwRateByCode[h.code.trim().toUpperCase()];
          final priceStr = rate != null && rate.effectivePrice > 0
              ? _fmtEditablePrice(rate.effectivePrice)
              : '';
          _hardware.add(
            _EditableHwRow(
              code: h.code,
              name: h.name,
              qtyText: h.qtyText,
              unitPrice: priceStr,
              imageUrl: h.imageUrl,
            ),
          );
        }
      }
    });
    _disposeControllersAfterFrame(toDispose);

    final patName = res.template.pattern.title;
    final msg = switch (scope) {
      _PatternCopyScope.hardwareOnly =>
        'คัดลอกอุปกรณ์ ${tbl.hardware.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
      _PatternCopyScope.cutsOnly =>
        'คัดลอกเส้นอลูมิเนียม ${tbl.cuts.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
      _PatternCopyScope.cutsAndHardware =>
        'คัดลอกเส้น ${tbl.cuts.length} รายการ + อุปกรณ์ ${tbl.hardware.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
    };
    showToolkitSnackBar(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.initialSystem == null || widget.isNewClone;
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(
        context,
        isNew ? 'เพิ่มชุดโปรไฟล์ใหม่' : 'แก้ไขชุดโปรไฟล์',
      );
    }
    final vars = _testVariables();
    final catBrands = _brandsForCategory(_categoryId);

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(isNew ? 'เพิ่มชุดโปรไฟล์ใหม่' : 'แก้ไขชุดโปรไฟล์'),
          actions: [
            TextButton.icon(
              onPressed: _saving ? null : _saveSystem,
              icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
              label: const Text(
                'บันทึก',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
        children: [
          // 1. Metadata & Brand Section
          _sectionCard(
            title: '1. หมวดระบบ แบรนด์ และชื่อชุดโปรไฟล์',
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('cat_$_categoryId'),
                initialValue: _normalizeCategoryId(_categoryId),
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'หมวดระบบหลัก *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (int i = 0; i < CatalogDefinitions.categories.length; i++)
                    DropdownMenuItem(
                      value: CatalogDefinitions.categories[i].id,
                      child: Text(
                        '${i + 1}. ${CatalogDefinitions.categories[i].title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _categoryId = v;
                    _selectedBrandPreset = '__NEW__';
                    if (v == 'cat1_market') {
                      _brandTitleCtrl.text = 'ชุดตลาด';
                      _priceBrandKeyCtrl.text = 'MARKET';
                    }
                    final subs = catalogSubSystemTitlesFor(v);
                    if (subs.isNotEmpty) {
                      _selectedSubSystemPreset = subs.first;
                      _systemTitleCtrl.text = subs.first;
                    } else {
                      _selectedSubSystemPreset = '__CUSTOM__';
                    }
                  });
                },
              ),
              const SizedBox(height: 12),
              if (_categoryId != 'cat1_market') ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('bpreset_${_categoryId}_$_selectedBrandPreset'),
                  initialValue: catBrands.any((b) => b.id == _selectedBrandPreset)
                      ? _selectedBrandPreset
                      : '__NEW__',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'แบรนด์ผู้ผลิต (เลือกของเดิม หรือสร้างแบรนด์ใหม่)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '__NEW__',
                      child: Text(
                        '+ สร้างแบรนด์ใหม่ / พิมพ์ชื่อเอง',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ToolkitColors.royalBlue,
                        ),
                      ),
                    ),
                    ...catBrands.map(
                      (b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(
                          b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _selectedBrandPreset = v;
                      if (v != '__NEW__') {
                        final b = catBrands.firstWhere((e) => e.id == v);
                        _brandTitleCtrl.text = b.title;
                        _priceBrandKeyCtrl.text = b.priceBrandKey;
                      }
                      final subs = catalogSubSystemTitlesFor(
                        _categoryId,
                        brandId: v,
                      );
                      if (subs.isNotEmpty) {
                        _selectedSubSystemPreset = subs.first;
                        _systemTitleCtrl.text = subs.first;
                      } else {
                        _selectedSubSystemPreset = '__CUSTOM__';
                      }
                    });
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _brandTitleCtrl,
                        enabled: _selectedBrandPreset == '__NEW__',
                        decoration: const InputDecoration(
                          labelText: 'ชื่อแบรนด์ผู้ผลิต *',
                          hintText: 'เช่น THAI METAL, ALUMET',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _priceBrandKeyCtrl,
                        enabled: _selectedBrandPreset == '__NEW__',
                        decoration: const InputDecoration(
                          labelText: 'รหัสกลุ่มราคา *',
                          hintText: 'เช่น ALUMET',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Builder(
                builder: (_) {
                  final subOptions = catalogSubSystemTitlesFor(
                    _categoryId,
                    brandId: _selectedBrandPreset,
                  );
                  final effectiveSub = (_selectedSubSystemPreset != '__CUSTOM__' &&
                          subOptions.contains(_selectedSubSystemPreset))
                      ? _selectedSubSystemPreset
                      : '__CUSTOM__';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (subOptions.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                              'subsys_${_categoryId}_${_selectedBrandPreset}_$effectiveSub'),
                          initialValue: effectiveSub,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'หมวดหมู่ย่อย / กลุ่มบาน *',
                            helperText:
                                'เลือกกลุ่มเดิมเพื่อให้รูปแบบบานแสดงรวมในหมวดนั้นทันที หรือเลือกสร้างใหม่',
                            helperMaxLines: 2,
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            ...subOptions.map(
                              (s) => DropdownMenuItem(
                                value: s,
                                child: Text(
                                  s,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              ),
                            ),
                            const DropdownMenuItem(
                              value: '__CUSTOM__',
                              child: Text(
                                '+ สร้างหมวดหมู่ย่อยใหม่ / พิมพ์ชื่อเอง',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: ToolkitColors.royalBlue,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _selectedSubSystemPreset = v;
                              if (v != '__CUSTOM__') {
                                _systemTitleCtrl.text = v;
                              }
                            });
                          },
                        ),
                        if (effectiveSub == '__CUSTOM__')
                          const SizedBox(height: 10),
                      ],
                      if (subOptions.isEmpty ||
                          effectiveSub == '__CUSTOM__')
                        TextField(
                          controller: _systemTitleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'ชื่อระบบย่อย / ซีรีส์โปรไฟล์ *',
                            hintText: 'เช่น บานเลื่อน, ประตูบานสวิง, บานกระทุ้ง',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _patternTitleCtrl,
                decoration: const InputDecoration(
                  labelText: 'ชื่อรูปแบบบาน *',
                  hintText: 'เช่น บานเลื่อนสลับ 2 บาน, ประตูบานเปิดคู่',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _patternSubtitleCtrl,
                decoration: const InputDecoration(
                  labelText: 'คำอธิบายเพิ่มเติม (ไม่บังคับ)',
                  hintText: 'เช่น เฟรม 100 มม. ร่องยูโร',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('dim_$_dimMode'),
                initialValue: _dimMode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'ตัวแปรขนาดช่องเปิดที่ใช้ในสูตร',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'WH',
                    child: Text(
                      'กว้าง W × สูง H (มาตรฐาน)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'WH_H1',
                    child: Text(
                      'กว้าง W × สูงรวม H × สูงบานหลัก H1 (มีช่องแสง)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'WH_WF',
                    child: Text(
                      'กว้างรวม W × สูง H × กว้างช่องแสง/บานหลัก W_f',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'W1_W2_H',
                    child: Text(
                      'กว้างซ้าย W × กว้างขวา W2 × สูง H (ชุดต่อ 2 ฝั่ง)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'WH_LIGHTS',
                    child: Text(
                      'กว้างหลัก W × สูงหลัก H + ช่องแสงซ้าย/ขวา/บน (SL/SR/TH)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'CORNER_W1W2',
                    child: Text(
                      'กว้างซ้าย W1 × กว้างขวา W2 × สูง H (เข้ามุม)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _dimMode = v);
                },
              ),
              if (_dimMode == 'WH_LIGHTS') ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: ToolkitColors.softBlueBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: ToolkitColors.royalBlue.withValues(alpha: 0.25),
                    ),
                  ),
                  child: const Text(
                    'กรอกจำนวนช่องแสงซ้าย (NL), ขวา (NR), บน (NT) ได้ไม่จำกัด (1–99 ช่อง) และตั้ง "สูตรจำนวนชิ้น" ให้ปรับอัตโนมัติ (เช่น เสาแบ่งช่องซ้าย = NL - 1, กระจกซ้าย = NL)\n'
                    '• เคล็ดลับ: หากเขียนเฉพาะสูตรบานหลัก (W × H) เวลาใช้งานจริงเพียงเปิดสวิตช์ "เพิ่มช่องแสงเสริม" แอปจะแบ่งช่องแสงซ้าย/ขวา/บนให้อัตโนมัติ',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: ToolkitColors.deepNavy,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final p = await _pickAndSaveImage('pattern');
                      if (p != null && mounted) {
                        setState(() => _patternImagePath = p);
                      }
                    },
                    icon: const Icon(Icons.image_outlined, size: 17),
                    label: Text(
                      _patternImagePath != null
                          ? 'เปลี่ยนรูปผังบาน ✓'
                          : 'แนบรูปผังบาน',
                    ),
                  ),
                  if (_selectedBrandPreset == '__NEW__' &&
                      _categoryId != 'cat1_market')
                    OutlinedButton.icon(
                      onPressed: () async {
                        final p = await _pickAndSaveImage('brand');
                        if (p != null && mounted) {
                          setState(() => _brandLogoPath = p);
                        }
                      },
                      icon: const Icon(Icons.shield_outlined, size: 17),
                      label: Text(
                        _brandLogoPath != null
                            ? 'เปลี่ยนโลโก้แบรนด์ ✓'
                            : 'แนบโลโก้แบรนด์',
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Live Formula Test Bench
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ToolkitColors.softBlueBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: ToolkitColors.royalBlue.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.science_outlined,
                      size: 18,
                      color: ToolkitColors.royalBlue,
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'ขนาดจำลองสำหรับเช็กผลลัพธ์สูตรตัดแบบสด (มม.)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.deepNavy,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _testWCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: _dimMode == 'CORNER_W1W2'
                              ? 'กว้าง W1'
                              : 'กว้าง W',
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _testHCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'สูง H',
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    if (_dimMode == 'WH_H1' ||
                        _dimMode == 'WH_WF' ||
                        _dimMode == 'W1_W2_H' ||
                        _dimMode == 'CORNER_W1W2') ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _testAuxCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: _dimMode == 'CORNER_W1W2' ||
                                    _dimMode == 'W1_W2_H'
                                ? 'กว้าง W2'
                                : (_dimMode == 'WH_WF'
                                    ? 'กว้าง W_f'
                                    : 'สูง H1'),
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ],
                ),
                if (_dimMode == 'WH_LIGHTS') ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_sl'),
                          controller: _testSlCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'ช่องซ้าย SL',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_sr'),
                          controller: _testSrCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'ช่องขวา SR',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_th'),
                          controller: _testThCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'ช่องบน TH',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_nl'),
                          controller: _testNlCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'จำนวนช่องซ้าย NL',
                            hintText: '1–99',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_nr'),
                          controller: _testNrCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'จำนวนช่องขวา NR',
                            hintText: '1–99',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('editor_test_nt'),
                          controller: _testNtCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'จำนวนช่องบน NT',
                            hintText: '1–99',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. Aluminum Profile Cuts Section
          _sectionCard(
            title: '2. ตารางสูตรตัดเส้นอลูมิเนียม (${_cuts.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              onPressed: () {
                setState(() {
                  _cuts.add(
                    _EditableCutRow(
                      section: 'กรอบบาน',
                      code: 'NEW-${100 + _cuts.length + 1}',
                      name: 'ชิ้นส่วนใหม่',
                      formula: 'W',
                      qty: 1,
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('เพิ่มรหัสเส้น'),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    FilledButton.tonalIcon(
                      key: const ValueKey('btn_custom_pick_multi_profiles'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _pickMultiProfilesForCustomSystem,
                      icon: const Icon(Icons.checklist_rounded, size: 16),
                      label: const Text(
                        'เลือกจากคลัง (ติ๊กหลายอัน)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('btn_custom_copy_cuts_from_pattern'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: ToolkitColors.royalBlue,
                        side: const BorderSide(color: Color(0xFFBFDBFE)),
                      ),
                      onPressed: () =>
                          _bulkCopyFromPattern(_PatternCopyScope.cutsOnly),
                      icon: const Icon(Icons.copy_all_rounded, size: 15),
                      label: const Text(
                        'คัดลอกเส้นจากรุ่นอื่น',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('btn_custom_copy_all_from_pattern'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: const Color(0xFF0F766E),
                        side: const BorderSide(color: Color(0xFF99F6E4)),
                      ),
                      onPressed: () => _bulkCopyFromPattern(
                          _PatternCopyScope.cutsAndHardware),
                      icon: const Icon(Icons.auto_awesome_motion_rounded,
                          size: 15),
                      label: const Text(
                        'คัดลอกเส้น+อุปกรณ์ทั้งชุด',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_cuts.isNotEmpty)
                      TextButton.icon(
                        key: const ValueKey('btn_clear_all_aluminum_cuts'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          final removed = List<_EditableCutRow>.from(_cuts);
                          setState(() {
                            _cuts.clear();
                          });
                          _disposeControllersAfterFrame(
                            removed.map((c) => c.dispose),
                          );
                        },
                        icon: const Icon(Icons.layers_clear_outlined, size: 16),
                        label: const Text(
                          'ล้างเป็น 0 เส้น',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
              if (_cuts.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.check_circle_outline_rounded,
                          size: 18, color: Color(0xFF0D9488)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'ไม่ใช้เส้นอลูมิเนียม (0 เส้น) — เหมาะสำหรับงานบานเปลือยและฉากกั้นอาบน้ำ (คำนวณเฉพาะกระจกและอุปกรณ์)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              for (int i = 0; i < _cuts.length; i++) ...[
                if (i > 0) const Divider(height: 22),
                _buildCutEditorItem(i, _cuts[i], vars),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // 4. Glass Formulas Section
          _sectionCard(
            title: '3. ตารางสูตรตัดกระจก (${_glasses.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              onPressed: () {
                setState(() {
                  _glasses.add(
                    _EditableGlassRow(
                      name: 'กระจกชุดที่ ${_glasses.length + 1}',
                      qty: 1,
                      siteCut: false,
                      wFormula: 'W - 80',
                      hFormula: 'H - 140',
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('เพิ่มกระจก'),
            ),
            children: [
              if (_glasses.isEmpty)
                const Text(
                  'ไม่มีรายการกระจก (กด + เพิ่มกระจก หากชุดนี้ใช้กระจก)',
                  style: TextStyle(
                      fontSize: 12.5, color: ToolkitColors.slateMuted),
                ),
              for (int i = 0; i < _glasses.length; i++) ...[
                if (i > 0) const Divider(height: 20),
                _buildGlassEditorItem(i, _glasses[i], vars),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // 5. Hardware Section
          _sectionCard(
            title: '4. รายการอุปกรณ์ประกอบ (${_hardware.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              onPressed: () {
                setState(() {
                  _hardware.add(
                    _EditableHwRow(
                      code: '',
                      name: 'อุปกรณ์ประกอบ',
                      qtyText: '1 ชุด',
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('เพิ่มอุปกรณ์'),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    FilledButton.tonalIcon(
                      key: const ValueKey('btn_custom_pick_multi_hw'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _pickMultiHardwareForCustomSystem,
                      icon: const Icon(Icons.checklist_rounded, size: 16),
                      label: const Text(
                        'เลือกจากคลัง (ติ๊กหลายอัน)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('btn_custom_copy_hw_from_pattern'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: ToolkitColors.royalBlue,
                        side: const BorderSide(color: Color(0xFFBFDBFE)),
                      ),
                      onPressed: () =>
                          _bulkCopyFromPattern(_PatternCopyScope.hardwareOnly),
                      icon: const Icon(Icons.copy_all_rounded, size: 16),
                      label: const Text(
                        'คัดลอกอุปกรณ์จากรุ่นอื่น (ทั้งชุด)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              if (_hardware.isEmpty)
                const Text(
                  'ไม่มีรายการอุปกรณ์ประกอบ',
                  style: TextStyle(
                      fontSize: 12.5, color: ToolkitColors.slateMuted),
                ),
              for (int i = 0; i < _hardware.length; i++) ...[
                if (i > 0) const Divider(height: 18),
                _buildHwEditorItem(i, _hardware[i]),
              ],
            ],
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ToolkitColors.royalBlue,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _saving ? null : _saveSystem,
              icon: const Icon(Icons.save_outlined),
              label: const Text(
                'บันทึกชุดโปรไฟล์ใหม่เข้าสู่ระบบคำนวณ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildCutEditorItem(
    int idx,
    _EditableCutRow row,
    Map<String, double> vars,
  ) {
    final evalRes = FormulaEvaluator.evaluate(row.formulaCtrl.text, vars);
    final rawFormula = row.formulaCtrl.text.trim();
    final rawQtyFormula = row.qtyFormulaCtrl.text.trim();
    final evalQty = rawQtyFormula.isNotEmpty
        ? FormulaEvaluator.evaluateNumber(rawQtyFormula, vars).round()
        : (int.tryParse(row.qtyCtrl.text.trim()) ?? 1).clamp(1, 999);
    final qtySuffix = rawQtyFormula.isNotEmpty
        ? (evalQty <= 0 ? ' · 0 ชิ้น (ไม่ตัด)' : ' · × $evalQty ชิ้น')
        : '';
    final isExplicitSite = rawFormula.contains('วัดตามจริง');
    final previewText = isExplicitSite
        ? 'วัดตัดหน้างาน$qtySuffix'
        : (!evalRes.isSiteMeasured && evalRes.valueMm != null
            ? 'ระยะตัดสด = ${FormulaEvaluator.formatMm(evalRes.valueMm!)} มม.$qtySuffix'
            : 'ตรวจสอบตัวแปรในสูตร');
    final previewOk =
        isExplicitSite || (!evalRes.isSiteMeasured && evalRes.valueMm != null);
    final showDynamicQty = _dimMode == 'WH_LIGHTS' || row.showQtyFormula;
    final codeClean = row.codeCtrl.text.trim();
    final nameClean = row.nameCtrl.text.trim();
    final prefBrand = _categoryId == 'cat1_market'
        ? 'MARKET'
        : _priceBrandKeyCtrl.text.trim();
    final effectiveRowBrand =
        (row.brandOverride != null && row.brandOverride!.trim().isNotEmpty)
            ? row.brandOverride!.trim()
            : prefBrand;
    final profImg = (row.imagePath != null && row.imagePath!.trim().isNotEmpty)
        ? row.imagePath!.trim()
        : (row.imageUrl != null && row.imageUrl!.trim().isNotEmpty)
            ? row.imageUrl!.trim()
            : AluproImageRegistry.instance.resolveProfileAsset(
                code: codeClean,
                name: nameClean,
                brandKey: effectiveRowBrand,
              );

    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (profImg != null) ...[
              AluproThumbnail(
                key: ValueKey('custom_cut_thumb_$idx'),
                assetPath: profImg,
                width: 42,
                height: 34,
                zoomTitle:
                    codeClean.isNotEmpty ? '$codeClean — $nameClean' : nameClean,
                zoomSubtitle: effectiveRowBrand,
                showZoomBadge: true,
              ),
              const SizedBox(width: 8),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: ToolkitColors.softBlueBg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'เส้นที่ #${idx + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            ),
            if (row.brandOverride != null &&
                row.brandOverride!.trim().isNotEmpty &&
                row.brandOverride!.trim().toUpperCase() !=
                    prefBrand.trim().toUpperCase()) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF6EE7B7)),
                ),
                child: Text(
                  row.brandOverride!.trim(),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                previewText,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: previewOk
                      ? const Color(0xFF15803D)
                      : const Color(0xFFB45309),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'ลบรายการนี้',
              onPressed: () {
                final removed = _cuts[idx];
                setState(() {
                  _cuts.removeAt(idx);
                });
                _disposeControllersAfterFrame([removed.dispose]);
              },
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ProfileAutocompleteFields(
          codeFieldKey: ValueKey('custom_cut_code_$idx'),
          nameFieldKey: ValueKey('custom_cut_name_$idx'),
          toggleKey: ValueKey('custom_cut_toggle_$idx'),
          codeCtrl: row.codeCtrl,
          nameCtrl: row.nameCtrl,
          codeLabel: 'รหัสหน้าตัด *',
          nameLabel: 'ชื่อชิ้นส่วน *',
          profileOptions: _catalogProfiles,
          preferredBrand: _categoryId == 'cat1_market'
              ? 'MARKET'
              : _priceBrandKeyCtrl.text.trim(),
          customPriceOverrides: _priceOverrides,
          onProfilePicked: (opt) {
            setState(() {
              row.stockMmCtrl.text = opt.stockMm.toString();
              row.brandOverride =
                  _computeCutBrandOverride(opt.brand, prefBrand);
            });
          },
          onTextChanged: () => setState(() {
            row.brandOverride = _resolveCutBrandOverride(
              code: row.codeCtrl.text.trim(),
              explicitBrand: null,
              parentBrand: prefBrand,
              overrides: _priceOverrides,
            );
          }),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: row.formulaCtrl,
          decoration: const InputDecoration(
            labelText: 'สูตรคำนวณระยะตัด (มม.) *',
            hintText: 'เช่น W - 76 หรือ (W / 2) + 12 หรือ วัดตามจริง',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tok in [
                'W',
                'H',
                if (_dimMode == 'WH_H1') 'H1',
                if (_dimMode == 'WH_WF') 'W_f',
                if (_dimMode == 'W1_W2_H') 'W2',
                if (_dimMode == 'CORNER_W1W2') ...['W1', 'W2'],
                if (_dimMode == 'WH_LIGHTS') ...[
                  'SL',
                  'NL',
                  'SR',
                  'NR',
                  'TH',
                  'NT',
                  'W_ALL',
                  'H_ALL',
                ],
                '+',
                '-',
                '/ 2',
                '/ 3',
                '/ 4',
                '(',
                ')',
                'วัดตามจริง',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    label: Text(
                      tok,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () => _appendFormulaToken(row.formulaCtrl, tok),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: row.qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'จำนวน/ชุด',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: row.stockMmCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'เส้นยาว (มม.)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey('ang_${idx}_${row.angle}'),
                initialValue: const [
                  '90° / 90°',
                  '45° / 45°',
                  '45° / 90°',
                ].contains(row.angle)
                    ? row.angle
                    : '90° / 90°',
                decoration: const InputDecoration(
                  labelText: 'มุมตัด',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: '90° / 90°',
                    child: Text('90°/90°',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12)),
                  ),
                  DropdownMenuItem(
                    value: '45° / 45°',
                    child: Text('45°/45°',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12)),
                  ),
                  DropdownMenuItem(
                    value: '45° / 90°',
                    child: Text('45°/90°',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => row.angle = v);
                },
              ),
            ),
          ],
        ),
        if (showDynamicQty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: ToolkitColors.royalBlue.withValues(alpha: 0.22),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: ValueKey('custom_cut_qty_formula_$idx'),
                  controller: row.qtyFormulaCtrl,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'สูตรจำนวนชิ้นตามช่องแสง (เว้นว่าง = คงที่ตามช่องด้านบน)',
                    hintText: 'เช่น NL - 1 หรือ NR - 1 หรือ NL * 2',
                    labelStyle: TextStyle(fontSize: 11.5),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in const [
                        ('', 'คงที่'),
                        ('NL', 'ช่องซ้าย (NL)'),
                        ('NL - 1', 'เสาแบ่งซ้าย (NL-1)'),
                        ('NR', 'ช่องขวา (NR)'),
                        ('NR - 1', 'เสาแบ่งขวา (NR-1)'),
                        ('NT', 'ช่องบน (NT)'),
                        ('NT - 1', 'เสาแบ่งบน (NT-1)'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              preset.$2,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: row.qtyFormulaCtrl.text.trim() == preset.$1,
                            onSelected: (_) => setState(
                              () => row.qtyFormulaCtrl.text = preset.$1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey('sec_${idx}_${row.section}'),
                initialValue: const [
                  'วงกบ / เฟรม',
                  'กรอบบาน',
                  'คิ้ว / อุปกรณ์เส้น',
                ].contains(row.section)
                    ? row.section
                    : 'วงกบ / เฟรม',
                decoration: const InputDecoration(
                  labelText: 'กลุ่มชิ้นส่วน',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'วงกบ / เฟรม',
                    child: Text('วงกบ / เฟรม',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5)),
                  ),
                  DropdownMenuItem(
                    value: 'กรอบบาน',
                    child: Text('กรอบบาน',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5)),
                  ),
                  DropdownMenuItem(
                    value: 'คิ้ว / อุปกรณ์เส้น',
                    child: Text('คิ้ว / เสริม',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => row.section = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: TextField(
                controller: row.initPriceCtrl,
                onChanged: (_) => row.userEditedInitPrice = true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ราคาเส้น (฿)',
                  hintText: '1650',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
              onPressed: () async {
                final p = await _pickAndSaveImage('prof_$idx');
                if (p != null && mounted) {
                  setState(() => row.imagePath = p);
                }
              },
              icon: Icon(
                row.imagePath != null
                    ? Icons.check_circle_rounded
                    : Icons.add_photo_alternate_outlined,
                size: 16,
              ),
              label: Text(
                row.imagePath != null ? 'มีรูป' : 'รูปตัด',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGlassEditorItem(
    int idx,
    _EditableGlassRow row,
    Map<String, double> vars,
  ) {
    final gw = FormulaEvaluator.evaluateNumber(row.wFormulaCtrl.text, vars);
    final gh = FormulaEvaluator.evaluateNumber(row.hFormulaCtrl.text, vars);
    final rawQtyFormula = row.qtyFormulaCtrl.text.trim();
    final evalQty = rawQtyFormula.isNotEmpty
        ? FormulaEvaluator.evaluateNumber(rawQtyFormula, vars).round()
        : (int.tryParse(row.qtyCtrl.text.trim()) ?? 1).clamp(1, 99);
    final qtyTag = rawQtyFormula.isNotEmpty
        ? (evalQty <= 0 ? ' · 0 แผ่น' : ' · × $evalQty แผ่น')
        : '';
    final preview = row.siteCut
        ? 'วัดตัดหน้างาน$qtyTag'
        : '${FormulaEvaluator.formatMm(gw)} × ${FormulaEvaluator.formatMm(gh)} มม.$qtyTag';
    final showDynamicQty = _dimMode == 'WH_LIGHTS' || row.showQtyFormula;

    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'กระจกรายการที่ #${idx + 1} · $preview',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final r = _glasses[idx];
                setState(() {
                  _glasses.removeAt(idx);
                });
                _disposeControllersAfterFrame([r.dispose]);
              },
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: row.nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'ชื่อรายการกระจก',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 1,
              child: TextField(
                controller: row.qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'จำนวนแผ่น',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        if (showDynamicQty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: ToolkitColors.royalBlue.withValues(alpha: 0.22),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: ValueKey('custom_glass_qty_formula_$idx'),
                  controller: row.qtyFormulaCtrl,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'สูตรจำนวนแผ่นตามช่องแสง (เว้นว่าง = คงที่)',
                    hintText: 'เช่น NL หรือ NR หรือ NT',
                    labelStyle: TextStyle(fontSize: 11.5),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in const [
                        ('', 'คงที่'),
                        ('NL', 'ช่องซ้าย (NL)'),
                        ('NR', 'ช่องขวา (NR)'),
                        ('NT', 'ช่องบน (NT)'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              preset.$2,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: row.qtyFormulaCtrl.text.trim() == preset.$1,
                            onSelected: (_) => setState(
                              () => row.qtyFormulaCtrl.text = preset.$1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'วัดตัดกระจกตามหน้างานจริง',
            style: TextStyle(fontSize: 13),
          ),
          value: row.siteCut,
          onChanged: (v) => setState(() => row.siteCut = v),
        ),
        if (!row.siteCut)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.wFormulaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'สูตรกว้างกระจก (มม.)',
                    hintText: '(W / 2) - 68 หรือ (SL / NL) - 65',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.hFormulaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'สูตรสูงกระจก (มม.)',
                    hintText: 'H - 140 หรือ H_ALL - 80',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildHwEditorItem(int idx, _EditableHwRow row) {
    final codeClean = row.codeCtrl.text.trim();
    final nameClean = row.nameCtrl.text.trim();
    final hwImg = (row.imageUrl != null && row.imageUrl!.trim().isNotEmpty)
        ? row.imageUrl!.trim()
        : AluproImageRegistry.instance.resolveHardwareAsset(
            code: codeClean,
            name: nameClean,
          );
    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (hwImg != null)
              AluproThumbnail(
                key: ValueKey('custom_hw_thumb_$idx'),
                assetPath: hwImg,
                width: 44,
                height: 38,
                zoomTitle:
                    codeClean.isNotEmpty ? '$codeClean — $nameClean' : nameClean,
                showZoomBadge: true,
              )
            else
              Container(
                width: 44,
                height: 38,
                decoration: BoxDecoration(
                  color: ToolkitColors.softBlueBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: const Icon(
                  Icons.hardware_rounded,
                  size: 18,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            const SizedBox(width: 8),
            Text(
              'อุปกรณ์ #${idx + 1}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: ToolkitColors.royalBlue,
              ),
            ),
            const Spacer(),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final r = _hardware[idx];
                setState(() {
                  _hardware.removeAt(idx);
                });
                _disposeControllersAfterFrame([r.dispose]);
              },
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        HardwareAutocompleteFields(
          codeFieldKey: ValueKey('custom_hw_code_$idx'),
          nameFieldKey: ValueKey('custom_hw_name_$idx'),
          toggleKey: ValueKey('custom_hw_toggle_$idx'),
          codeCtrl: row.codeCtrl,
          nameCtrl: row.nameCtrl,
          hardwareItems: _catalogHardware,
          preferredBrand: _priceBrandKeyCtrl.text.trim(),
          materialOverrides: _matOverrides,
          onTextChanged: () => setState(() {}),
          onHardwarePicked: (hw) {
            setState(() {
              row.unitPriceCtrl.text = _fmtEditablePrice(hw.effectivePrice);
              final curQty = row.qtyTextCtrl.text.trim();
              final m = RegExp(r'^(\d+(?:\.\d+)?)').firstMatch(curQty);
              final numStr = m?.group(1) ?? '1';
              final unit = hw.unit.trim().isNotEmpty ? hw.unit.trim() : 'ชิ้น';
              row.qtyTextCtrl.text = '$numStr $unit';
            });
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: row.qtyTextCtrl,
                decoration: const InputDecoration(
                  labelText: 'จำนวนต่อชุด',
                  hintText: 'เช่น 2 คู่, 1 ชุด',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: row.unitPriceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ราคาต่อหน่วย (฿)',
                  hintText: 'เช่น 135',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
          const Divider(height: 18),
          ...children,
        ],
      ),
    );
  }
}

// =============================================================================
// Built-in Pattern Formula Override Editor (Edit ANY built-in formula + 0-bar!)
// =============================================================================
class FormulaOverrideEditorScreen extends StatefulWidget {
  final PatternCardDef pattern;
  final String brandTitle;
  final String priceBrandKey;
  final String systemTitle;
  final Map<String, String> selectedOptions;

  const FormulaOverrideEditorScreen({
    super.key,
    required this.pattern,
    required this.brandTitle,
    required this.priceBrandKey,
    required this.systemTitle,
    this.selectedOptions = const {},
  });

  @override
  State<FormulaOverrideEditorScreen> createState() =>
      _FormulaOverrideEditorScreenState();
}

class _FormulaOverrideEditorScreenState
    extends State<FormulaOverrideEditorScreen> {
  final TextEditingController _testWCtrl = TextEditingController(text: '2000');
  final TextEditingController _testHCtrl = TextEditingController(text: '2100');
  final TextEditingController _testH1Ctrl = TextEditingController(text: '1700');

  final List<_EditableCutRow> _cuts = [];
  final List<_EditableGlassRow> _glasses = [];
  final List<_EditableHwRow> _hardware = [];

  List<CatalogProfileOption> _catalogProfiles = const [];
  List<MaterialRateItem> _catalogHardware = const [];
  Map<String, CustomPriceOverride> _priceOverrides = const {};
  Map<String, CustomMaterialRateOverride> _matOverrides = const {};
  bool _saving = false;
  late CloudSyncState _lastSyncState;

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      setState(() {});
    }
  }

  bool _hasActiveOverride = false;
  bool _didMutate = false;
  late String _tableKey;
  late String _tableHeader;

  bool get _usesH1 =>
      widget.pattern.auxType == AuxDimensionType.refHeightH1 ||
      widget.pattern.auxType == AuxDimensionType.transomHeightHt ||
      widget.pattern.tableMode == InputTableMode.smartPlus90FourCol;

  void _initCatalogCaches() {
    _catalogProfiles = buildCatalogProfileOptions(
      catalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: const {},
    );
    _catalogHardware = _studioHardwareCatalogRates();
    _refreshCatalogCachesFromDb();
  }

  Future<void> _refreshCatalogCachesFromDb() async {
    try {
      final pOv = await AppDatabase.instance.getAllCustomPrices();
      final mOv = await AppDatabase.instance.getAllCustomMaterialRates();
      if (!mounted) return;
      setState(() {
        _priceOverrides = pOv;
        _matOverrides = mOv;
        _catalogProfiles = buildCatalogProfileOptions(
          catalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: pOv,
        );
        _catalogHardware = PricingEngine.mergeMaterialRates(
          _studioHardwareCatalogRates(),
          mOv,
          category: 'HARDWARE',
        );
      });
    } catch (_) {}
  }

  Future<void> _pickProfileFromCatalog() async {
    final pickedList = await showMultiProfileCatalogPicker(
      context: context,
      currentBrandKey: widget.priceBrandKey,
      customOverrides: _priceOverrides,
    );
    if (pickedList != null && pickedList.isNotEmpty && mounted) {
      setState(() {
        for (final picked in pickedList) {
          _cuts.add(
            _EditableCutRow(
              section: 'กรอบบาน',
              code: picked.code,
              name: picked.name,
              formula: 'W',
              qty: 1,
              stockMm: picked.stockMm,
              brandOverride:
                  _computeCutBrandOverride(picked.brand, widget.priceBrandKey),
            ),
          );
        }
      });
      showToolkitSnackBar(
        context,
        'เพิ่มรหัสเส้นที่เลือก ${pickedList.length} รายการเข้าสูตรแล้ว',
      );
    }
  }

  /// Options stripped of dynamic mosquito screen toggles so formula overrides
  /// edit/save ONLY the clean base pattern formula (preventing duplicate MS-* rows).
  Map<String, String> get _baseFormulaOptions => {
        ...widget.selectedOptions,
        'mosquito': 'none',
      };

  String? get _activeMosquitoLabel {
    final m = (widget.selectedOptions['mosquito'] ?? '').trim();
    if (m == 'security') return 'มุ้งนิรภัย';
    if (m == 'pleated_security') return 'มุ้งจีบนิรภัย';
    if (m == 'pleated') return 'มุ้งจีบ';
    if (m == 'fiber' || m == 'small_mkt' || m == 'true') return 'มุ้งไฟเบอร์';
    return null;
  }

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _initCatalogCaches();
    _hasActiveOverride =
        SeedRepository.instance.getFormulaOverride(widget.pattern.id) != null;
    final table = SeedRepository.stripDynamicMosquitoItems(
      ParametricSystemResolver.resolveFormulaTable(
        pattern: widget.pattern,
        selectedOptions: _baseFormulaOptions,
        seed: SeedRepository.instance,
      ),
    );
    _loadFromTable(table);
  }

  void _loadFromTable(VerifiedFormulaTable table) {
    final List<VoidCallback> toDispose = [
      for (final c in _cuts) c.dispose,
      for (final g in _glasses) g.dispose,
      for (final h in _hardware) h.dispose,
    ];
    _cuts.clear();
    _glasses.clear();
    _hardware.clear();
    _disposeControllersAfterFrame(toDispose);

    _tableKey = table.key;
    _tableHeader = table.header;

    for (final c in table.cuts) {
      _cuts.add(
        _EditableCutRow(
          section: c.section,
          code: c.code,
          name: c.name,
          formula: c.formula,
          qty: c.qty,
          qtyFormula: c.qtyFormula,
          stockMm: c.stockMm,
          angle: c.angle,
          brandOverride: c.brandOverride,
          imageUrl: c.imageUrl,
        ),
      );
    }
    for (final g in table.glasses) {
      _glasses.add(
        _EditableGlassRow(
          name: g.name,
          qty: g.qty,
          qtyFormula: g.qtyFormula,
          siteCut: g.siteCut,
          wFormula: g.wFormula,
          hFormula: g.hFormula,
        ),
      );
    }
    for (final h in table.hardware) {
      _hardware.add(
        _EditableHwRow(
          code: h.code,
          name: h.name,
          qtyText: h.qtyText,
          imageUrl: h.imageUrl,
        ),
      );
    }
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _testWCtrl.dispose();
    _testHCtrl.dispose();
    _testH1Ctrl.dispose();
    for (final c in _cuts) {
      c.dispose();
    }
    for (final g in _glasses) {
      g.dispose();
    }
    for (final h in _hardware) {
      h.dispose();
    }
    super.dispose();
  }

  Map<String, double> _testVars() {
    final rawW = double.tryParse(_testWCtrl.text.trim());
    final w = (rawW != null && rawW.isFinite && rawW > 0) ? rawW : 2000.0;
    final rawH = double.tryParse(_testHCtrl.text.trim());
    final h = (rawH != null && rawH.isFinite && rawH >= 0.0) ? rawH : 2100.0;
    final rawH1 = double.tryParse(_testH1Ctrl.text.trim());
    final h1 = (rawH1 != null && rawH1.isFinite && rawH1 >= 0.0)
        ? rawH1
        : math.max(0.0, h - 400.0);
    return {
      'W': w,
      'H': h,
      'W1': w,
      'W2': w,
      'H1': h1,
      'H_t': (h - h1).clamp(0.0, h).toDouble(),
      'W_f': w * 0.35,
      'N': (widget.pattern.foldingTotalPanels ?? 2).toDouble(),
      'DripLen': w,
      'SL': 1000.0,
      'NL': 1.0,
      'SR': 1000.0,
      'NR': 1.0,
      'TH': 450.0,
      'NT': 1.0,
      'W_ALL': w + 2000.0,
      'H_ALL': h + 450.0,
    };
  }

  Future<void> _saveOverride() async {
    if (_saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final cutSpecs = <CutPieceSpec>[];
    for (final c in _cuts) {
      final code = c.codeCtrl.text.trim();
      final name = c.nameCtrl.text.trim();
      if (code.isEmpty && name.isEmpty) continue;
      final qty = (int.tryParse(c.qtyCtrl.text.trim()) ?? 1).clamp(1, 999);
      final rawStock = int.tryParse(c.stockMmCtrl.text.trim());
      final stockMm = rawStock == 0 ? 0 : (rawStock ?? 6400).clamp(500, 12000);
      final qtyFormula = c.qtyFormulaCtrl.text.trim();
      final effectiveCode = code.isEmpty ? name : code;
      final resolvedBrandOv = _resolveCutBrandOverride(
        code: effectiveCode,
        explicitBrand: c.brandOverride,
        parentBrand: widget.priceBrandKey,
        overrides: _priceOverrides,
      );
      cutSpecs.add(
        CutPieceSpec(
          section: c.section,
          code: effectiveCode,
          name: name.isEmpty ? code : name,
          stockMm: stockMm,
          qty: qty,
          qtyText: qtyFormula.isNotEmpty ? '$qtyFormula ชิ้น' : '$qty ชิ้น',
          angle: c.angle,
          formula: c.formulaCtrl.text.trim().isEmpty
              ? 'วัดตามจริง'
              : c.formulaCtrl.text.trim(),
          brandOverride: resolvedBrandOv,
          qtyFormula: qtyFormula.isNotEmpty ? qtyFormula : null,
          imageUrl: c.imageUrl,
        ),
      );
    }

    final glassSpecs = <GlassPieceSpec>[];
    for (final g in _glasses) {
      final name = g.nameCtrl.text.trim();
      if (name.isEmpty) continue;
      final qty = (int.tryParse(g.qtyCtrl.text.trim()) ?? 1).clamp(1, 99);
      final qtyFormula = g.qtyFormulaCtrl.text.trim();
      glassSpecs.add(
        GlassPieceSpec(
          name: name,
          qty: qty,
          qtyText: qtyFormula.isNotEmpty ? '$qtyFormula แผ่น' : '$qty แผ่น',
          siteCut: g.siteCut,
          wFormula: g.siteCut ? '' : g.wFormulaCtrl.text.trim(),
          hFormula: g.siteCut ? '' : g.hFormulaCtrl.text.trim(),
          qtyFormula: qtyFormula.isNotEmpty ? qtyFormula : null,
        ),
      );
    }

    final hwSpecs = <HardwareItemSpec>[];
    for (final h in _hardware) {
      final code = h.codeCtrl.text.trim();
      final name = h.nameCtrl.text.trim();
      if (code.isEmpty && name.isEmpty) continue;
      hwSpecs.add(
        HardwareItemSpec(
          code: code,
          name: name.isEmpty ? code : name,
          qtyText: h.qtyTextCtrl.text.trim().isEmpty
              ? '1 ชิ้น'
              : h.qtyTextCtrl.text.trim(),
          imageUrl: h.imageUrl,
        ),
      );
    }

    if (cutSpecs.isEmpty && glassSpecs.isEmpty && hwSpecs.isEmpty) {
      showToolkitSnackBar(
        context,
        'กรุณามีรายการอย่างน้อย 1 รายการ (อลูมิเนียม, กระจก หรืออุปกรณ์)',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final cleanedTable = SeedRepository.stripDynamicMosquitoItems(
        VerifiedFormulaTable(
          key: _tableKey,
          header: _tableHeader,
          cuts: cutSpecs,
          glasses: glassSpecs,
          hardware: hwSpecs,
        ),
      );
      final ov = PatternFormulaOverride(
        patternId: widget.pattern.id,
        formulaTable: cleanedTable,
        updatedAt: DateTime.now(),
      );

      await AppDatabase.instance.saveFormulaOverride(ov);
      await SeedRepository.instance.reloadFormulaOverrides();
      if (!mounted) return;
      _didMutate = true;
      showToolkitSnackBar(
        context,
        'บันทึกสูตรคำนวณใหม่สำหรับ "${widget.pattern.title}" เรียบร้อยแล้ว',
      );
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกสูตรคำนวณได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetToFactory() async {
    if (_saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _saving = true);
    try {
      await AppDatabase.instance.deleteFormulaOverride(widget.pattern.id);
      await SeedRepository.instance.reloadFormulaOverrides();
      final factoryTable = SeedRepository.stripDynamicMosquitoItems(
        ParametricSystemResolver.resolveFormulaTable(
          pattern: widget.pattern,
          selectedOptions: _baseFormulaOptions,
          seed: SeedRepository.instance,
          ignoreUserOverride: true,
        ),
      );
      if (!mounted) return;
      setState(() {
        _hasActiveOverride = false;
        _didMutate = true;
        _loadFromTable(factoryTable);
      });
      showToolkitSnackBar(context, 'คืนค่าสูตรคำนวณมาตรฐานโรงงานเรียบร้อยแล้ว');
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถคืนค่าสูตรมาตรฐานได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickHardwareFromCatalog() async {
    final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
    if (!mounted) return;
    final pickedList = await showMultiHardwareCatalogPicker(
      context: context,
      materialOverrides: matOv,
    );
    if (pickedList != null && pickedList.isNotEmpty && mounted) {
      setState(() {
        for (final picked in pickedList) {
          _hardware.add(
            _EditableHwRow(
              code: picked.code,
              name: picked.name,
              qtyText: '1 ${picked.unit.isNotEmpty ? picked.unit : "ชิ้น"}',
            ),
          );
        }
      });
      showToolkitSnackBar(
        context,
        'เพิ่มอุปกรณ์ที่เลือก ${pickedList.length} รายการเข้าสูตรแล้ว',
      );
    }
  }

  Future<void> _bulkCopyFromPattern(_PatternCopyScope scope) async {
    final res = await _showBulkCopyFromPatternDialog(
      context,
      scope: scope,
      preferredBrandKey: widget.priceBrandKey,
    );
    if (res == null || !mounted) return;
    final tbl = res.resolvedTable;
    final copyCuts = scope == _PatternCopyScope.cutsOnly ||
        scope == _PatternCopyScope.cutsAndHardware;
    final copyHw = scope == _PatternCopyScope.hardwareOnly ||
        scope == _PatternCopyScope.cutsAndHardware;

    final List<VoidCallback> toDispose = [];
    setState(() {
      if (copyCuts) {
        if (res.replaceExisting) {
          for (final c in _cuts) {
            toDispose.add(c.dispose);
          }
          _cuts.clear();
        }
        for (final c in tbl.cuts) {
          final srcBrand =
              (c.brandOverride != null && c.brandOverride!.trim().isNotEmpty)
                  ? c.brandOverride!.trim()
                  : res.template.priceBrandKey.trim();
          _cuts.add(
            _EditableCutRow(
              section: c.section,
              code: c.code,
              name: c.name,
              formula: c.formula,
              qty: c.qty,
              qtyFormula: c.qtyFormula,
              stockMm: c.stockMm,
              angle: c.angle,
              brandOverride:
                  _computeCutBrandOverride(srcBrand, widget.priceBrandKey),
              imageUrl: c.imageUrl,
            ),
          );
        }
      }
      if (copyHw) {
        if (res.replaceExisting) {
          for (final h in _hardware) {
            toDispose.add(h.dispose);
          }
          _hardware.clear();
        }
        for (final h in tbl.hardware) {
          _hardware.add(
            _EditableHwRow(
              code: h.code,
              name: h.name,
              qtyText: h.qtyText,
              imageUrl: h.imageUrl,
            ),
          );
        }
      }
    });
    _disposeControllersAfterFrame(toDispose);

    final patName = res.template.pattern.title;
    final msg = switch (scope) {
      _PatternCopyScope.hardwareOnly =>
        'คัดลอกอุปกรณ์ ${tbl.hardware.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
      _PatternCopyScope.cutsOnly =>
        'คัดลอกเส้นอลูมิเนียม ${tbl.cuts.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
      _PatternCopyScope.cutsAndHardware =>
        'คัดลอกเส้น ${tbl.cuts.length} รายการ + อุปกรณ์ ${tbl.hardware.length} รายการ จาก "$patName" เรียบร้อยแล้ว',
    };
    showToolkitSnackBar(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(context, 'แก้ไขสูตรคำนวณ');
    }
    final vars = _testVars();
    return PopScope(
      canPop: !_saving && !_didMutate,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _saving) return;
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop(_didMutate);
        }
      },
      child: Scaffold(
        backgroundColor: ToolkitColors.bgScaffold,
        appBar: AppBar(
          title: const Text('แก้ไขสูตรคำนวณ'),
          actions: [
            if (_hasActiveOverride)
              TextButton.icon(
                key: const ValueKey('btn_reset_formula_override'),
                onPressed: _saving ? null : _resetToFactory,
                icon: const Icon(Icons.restore_rounded, size: 17),
                label: const Text(
                  'คืนค่าสูตรเดิม',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          // Header banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.pattern.title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.slateDark,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _hasActiveOverride
                            ? ToolkitColors.vipGoldBg
                            : ToolkitColors.softBlueBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _hasActiveOverride ? 'สูตรที่ร้านแก้ไขไว้' : 'สูตรมาตรฐาน',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _hasActiveOverride
                              ? ToolkitColors.vipGoldText
                              : ToolkitColors.royalBlue,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${widget.brandTitle} · ${widget.systemTitle}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
                if (_activeMosquitoLabel != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: ToolkitColors.softBlueBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: ToolkitColors.royalBlue.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: ToolkitColors.royalBlue,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'หน้านี้แก้ไขเฉพาะสูตรพื้นฐานของบาน — เส้นและอุปกรณ์ของ "$_activeMosquitoLabel" ระบบจะคำนวณเสริมให้อัตโนมัติ 1 ชุดตอนกดคำนวณ (เพื่อไม่ให้ซ้ำซ้อน)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: ToolkitColors.slateDark,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _testWCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'ทดสอบกว้าง W (มม.)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _testHCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'ทดสอบสูง H (มม.)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    if (_usesH1) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _testH1Ctrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'สูง H1',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 1. Aluminum Cuts (supports 0 bars!)
          _formulaCard(
            title: '1. สูตรตัดเส้นอลูมิเนียม (${_cuts.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              key: const ValueKey('btn_override_pick_profile'),
              onPressed: _pickProfileFromCatalog,
              icon: const Icon(Icons.search_rounded, size: 17),
              label: const Text('เลือกจากคลัง'),
            ),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('btn_override_copy_cuts_from_pattern'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: ToolkitColors.royalBlue,
                      side: const BorderSide(color: Color(0xFFBFDBFE)),
                    ),
                    onPressed: () =>
                        _bulkCopyFromPattern(_PatternCopyScope.cutsOnly),
                    icon: const Icon(Icons.copy_all_rounded, size: 15),
                    label: const Text(
                      'คัดลอกเส้นจากรุ่นอื่น',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('btn_override_add_blank_cut'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      setState(() {
                        _cuts.add(
                          _EditableCutRow(
                            section: 'กรอบบาน',
                            code: '',
                            name: '',
                            formula: 'W',
                            qty: 1,
                          ),
                        );
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'เพิ่มเส้นพิมพ์เอง',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_cuts.isNotEmpty)
                    TextButton.icon(
                      key: const ValueKey('btn_override_clear_cuts'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () {
                        final removed = List<_EditableCutRow>.from(_cuts);
                        setState(() {
                          _cuts.clear();
                        });
                        _disposeControllersAfterFrame(
                          removed.map((c) => c.dispose),
                        );
                      },
                      icon: const Icon(Icons.layers_clear_outlined, size: 16),
                      label: const Text(
                        'ล้างเป็น 0 เส้น',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
              if (_cuts.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: const Text(
                    '0 เส้นอลูมิเนียม — คำนวณเฉพาะกระจกและอุปกรณ์ (เหมาะสำหรับบานเปลือย / ชาวเวอร์)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                ),
              for (int i = 0; i < _cuts.length; i++) ...[
                if (i > 0) const Divider(height: 20),
                _buildOverrideCutRow(i, _cuts[i], vars),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // 2. Glass Cuts
          _formulaCard(
            title: '2. สูตรตัดกระจก (${_glasses.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              onPressed: () {
                setState(() {
                  _glasses.add(
                    _EditableGlassRow(
                      name: 'กระจกชุดที่ ${_glasses.length + 1}',
                      qty: 1,
                      siteCut: false,
                      wFormula: 'W - 10',
                      hFormula: 'H - 12',
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('เพิ่มกระจก'),
            ),
            children: [
              if (_glasses.isEmpty)
                const Text(
                  'ไม่มีรายการกระจก',
                  style: TextStyle(
                      fontSize: 12.5, color: ToolkitColors.slateMuted),
                ),
              for (int i = 0; i < _glasses.length; i++) ...[
                if (i > 0) const Divider(height: 20),
                _buildOverrideGlassRow(i, _glasses[i], vars),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // 3. Hardware
          _formulaCard(
            title: '3. รายการอุปกรณ์ (${_hardware.length} รายการ)',
            trailing: FilledButton.tonalIcon(
              onPressed: _pickHardwareFromCatalog,
              icon: const Icon(Icons.search_rounded, size: 17),
              label: const Text('เลือกจากคลัง'),
            ),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('btn_override_copy_hw_from_pattern'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: ToolkitColors.royalBlue,
                      side: const BorderSide(color: Color(0xFFBFDBFE)),
                    ),
                    onPressed: () =>
                        _bulkCopyFromPattern(_PatternCopyScope.hardwareOnly),
                    icon: const Icon(Icons.copy_all_rounded, size: 15),
                    label: const Text(
                      'คัดลอกอุปกรณ์จากรุ่นอื่น (ทั้งชุด)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _hardware.add(
                          _EditableHwRow(
                            code: '',
                            name: 'อุปกรณ์เพิ่มเติม',
                            qtyText: '1 ชิ้น',
                          ),
                        );
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('เพิ่มรายการพิมพ์เอง',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              for (int i = 0; i < _hardware.length; i++) ...[
                if (i > 0) const Divider(height: 16),
                _buildOverrideHwRow(i, _hardware[i]),
              ],
            ],
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('btn_save_formula_override'),
              style: FilledButton.styleFrom(
                backgroundColor: ToolkitColors.royalBlue,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _saving ? null : _saveOverride,
              icon: const Icon(Icons.save_outlined),
              label: const Text(
                'บันทึกสูตรคำนวณนี้',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildOverrideCutRow(
    int idx,
    _EditableCutRow row,
    Map<String, double> vars,
  ) {
    final rawText = row.formulaCtrl.text.trim();
    final isExplicitSite =
        rawText.contains('วัดตามจริง') || rawText.contains('หน้างาน');
    final res = FormulaEvaluator.evaluate(rawText, vars);
    final isPositiveValid = res.valueMm != null && res.valueMm! > 0;
    final preview = isExplicitSite
        ? 'วัดตามจริง'
        : (res.valueMm != null
            ? (res.valueMm! > 0
                ? '= ${FormulaEvaluator.formatMm(res.valueMm!)} มม.'
                : 'ค่าติดลบ/ศูนย์ (${FormulaEvaluator.formatMm(res.valueMm!)} มม.)')
            : 'ตรวจสอบสูตร');
    final codeClean = row.codeCtrl.text.trim();
    final nameClean = row.nameCtrl.text.trim();
    final effectiveRowBrand =
        (row.brandOverride != null && row.brandOverride!.trim().isNotEmpty)
            ? row.brandOverride!.trim()
            : widget.priceBrandKey;
    final profImg = (row.imageUrl != null && row.imageUrl!.trim().isNotEmpty)
        ? row.imageUrl!.trim()
        : AluproImageRegistry.instance.resolveProfileAsset(
            code: codeClean,
            name: nameClean,
            brandKey: effectiveRowBrand,
          );
    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (profImg != null) ...[
              AluproThumbnail(
                key: ValueKey('override_cut_thumb_$idx'),
                assetPath: profImg,
                width: 42,
                height: 34,
                zoomTitle:
                    codeClean.isNotEmpty ? '$codeClean — $nameClean' : nameClean,
                zoomSubtitle: effectiveRowBrand,
                showZoomBadge: true,
              ),
              const SizedBox(width: 8),
            ],
            Text(
              'เส้น #${idx + 1}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: ToolkitColors.royalBlue,
              ),
            ),
            if (row.brandOverride != null &&
                row.brandOverride!.trim().isNotEmpty &&
                row.brandOverride!.trim().toUpperCase() !=
                    widget.priceBrandKey.trim().toUpperCase()) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF6EE7B7)),
                ),
                child: Text(
                  row.brandOverride!.trim(),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            ],
            const Spacer(),
            Text(
              preview,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: (isExplicitSite || isPositiveValid)
                    ? const Color(0xFF15803D)
                    : const Color(0xFFDC2626),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final rem = _cuts[idx];
                setState(() {
                  _cuts.removeAt(idx);
                });
                _disposeControllersAfterFrame([rem.dispose]);
              },
              icon: const Icon(Icons.delete_outline_rounded,
                  size: 18, color: Color(0xFFEF4444)),
            ),
          ],
        ),
        ProfileAutocompleteFields(
          codeFieldKey: ValueKey('override_cut_code_$idx'),
          nameFieldKey: ValueKey('override_cut_name_$idx'),
          toggleKey: ValueKey('override_cut_toggle_$idx'),
          codeCtrl: row.codeCtrl,
          nameCtrl: row.nameCtrl,
          profileOptions: _catalogProfiles,
          preferredBrand: widget.priceBrandKey,
          customPriceOverrides: _priceOverrides,
          onProfilePicked: (opt) {
            setState(() {
              row.stockMmCtrl.text = opt.stockMm.toString();
              row.brandOverride =
                  _computeCutBrandOverride(opt.brand, widget.priceBrandKey);
            });
          },
          onTextChanged: () => setState(() {
            row.brandOverride = _resolveCutBrandOverride(
              code: row.codeCtrl.text.trim(),
              explicitBrand: null,
              parentBrand: widget.priceBrandKey,
              overrides: _priceOverrides,
            );
          }),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                key: ValueKey('override_cut_formula_$idx'),
                controller: row.formulaCtrl,
                decoration: InputDecoration(
                  labelText: _usesH1
                      ? 'สูตรระยะตัด (เช่น W - 90, H1 - 65, H - H1 - 90)'
                      : 'สูตรระยะตัด (เช่น W - 36, H - 90)',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 1,
              child: TextField(
                controller: row.qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'จำนวน',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (row.showQtyFormula ||
                      row.qtyFormulaCtrl.text.trim().isNotEmpty) {
                    setState(() {
                      row.qtyFormulaCtrl.clear();
                      row.showQtyFormula = false;
                    });
                  }
                },
              ),
            ),
          ],
        ),
        if (_usesH1) ...[
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final tok in const ['W', 'H', 'H1', 'H - H1 - 90', 'วัดตามจริง'])
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  label: Text(
                    tok,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.royalBlue,
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      if (tok == 'วัดตามจริง') {
                        row.formulaCtrl.text = tok;
                      } else {
                        final cur = row.formulaCtrl.text.trim();
                        row.formulaCtrl.text = cur.isEmpty ? tok : '$cur $tok';
                      }
                    });
                  },
                ),
            ],
          ),
        ],
        if (row.showQtyFormula) ...[
          const SizedBox(height: 6),
          TextField(
            key: ValueKey('override_cut_qty_formula_$idx'),
            controller: row.qtyFormulaCtrl,
            decoration: InputDecoration(
              labelText: 'สูตรจำนวนชิ้น (ใช้แทนช่องจำนวนอัตโนมัติ)',
              hintText: 'เช่น ((H - 80) / 100) * 2',
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'ล้างสูตรเพื่อใช้ค่าจำนวนคงที่',
                onPressed: () => setState(() {
                  row.qtyFormulaCtrl.clear();
                  row.showQtyFormula = false;
                }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ],
    );
  }

  Widget _buildOverrideGlassRow(
    int idx,
    _EditableGlassRow row,
    Map<String, double> vars,
  ) {
    final gw = row.siteCut
        ? null
        : FormulaEvaluator.evaluateNumber(row.wFormulaCtrl.text, vars);
    final gh = row.siteCut
        ? null
        : FormulaEvaluator.evaluateNumber(row.hFormulaCtrl.text, vars);
    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: row.nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'ชื่อรายการกระจก',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 68,
              child: TextField(
                controller: row.qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'แผ่น',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (row.showQtyFormula ||
                      row.qtyFormulaCtrl.text.trim().isNotEmpty) {
                    setState(() {
                      row.qtyFormulaCtrl.clear();
                      row.showQtyFormula = false;
                    });
                  }
                },
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final rem = _glasses[idx];
                setState(() {
                  _glasses.removeAt(idx);
                });
                _disposeControllersAfterFrame([rem.dispose]);
              },
              icon: const Icon(Icons.delete_outline_rounded,
                  size: 18, color: Color(0xFFEF4444)),
            ),
          ],
        ),
        if (row.showQtyFormula) ...[
          const SizedBox(height: 6),
          TextField(
            key: ValueKey('override_glass_qty_formula_$idx'),
            controller: row.qtyFormulaCtrl,
            decoration: InputDecoration(
              labelText: 'สูตรจำนวนแผ่นกระจก (ใช้แทนช่องแผ่นอัตโนมัติ)',
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'ล้างสูตรเพื่อใช้จำนวนแผ่นคงที่',
                onPressed: () => setState(() {
                  row.qtyFormulaCtrl.clear();
                  row.showQtyFormula = false;
                }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        SwitchListTile(
          key: ValueKey('override_glass_sitecut_$idx'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            row.siteCut
                ? 'วัดตัดหน้างาน (ปิดสวิตช์เพื่อกรอกสูตรกระจกเอง)'
                : 'คำนวณขนาดกระจกจากสูตรอัตโนมัติ',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: row.siteCut
                  ? ToolkitColors.slateMuted
                  : ToolkitColors.royalBlue,
            ),
          ),
          value: row.siteCut,
          onChanged: (v) {
            setState(() {
              row.siteCut = v;
              if (!v) {
                if (row.wFormulaCtrl.text.trim().isEmpty) {
                  row.wFormulaCtrl.text = 'W - 80';
                }
                if (row.hFormulaCtrl.text.trim().isEmpty) {
                  row.hFormulaCtrl.text = 'H - 140';
                }
              }
            });
          },
        ),
        if (!row.siteCut) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('override_glass_w_$idx'),
                  controller: row.wFormulaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'สูตรกว้างกระจก',
                    hintText: 'เช่น (W / 2) - 68',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: ValueKey('override_glass_h_$idx'),
                  controller: row.hFormulaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'สูตรสูงกระจก',
                    hintText: 'เช่น H - 140',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (gw != null && gh != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                (gw > 0 && gh > 0)
                    ? 'ขนาดกระจกทดสอบ = ${FormulaEvaluator.formatMm(gw)} × ${FormulaEvaluator.formatMm(gh)} มม.'
                    : 'ขนาดกระจกติดลบ/ศูนย์ (${FormulaEvaluator.formatMm(gw)} × ${FormulaEvaluator.formatMm(gh)} มม.) — ตรวจสอบ H1 < H',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: (gw > 0 && gh > 0)
                      ? const Color(0xFF15803D)
                      : const Color(0xFFDC2626),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildOverrideHwRow(int idx, _EditableHwRow row) {
    final codeClean = row.codeCtrl.text.trim();
    final nameClean = row.nameCtrl.text.trim();
    final hwImg = (row.imageUrl != null && row.imageUrl!.trim().isNotEmpty)
        ? row.imageUrl!.trim()
        : AluproImageRegistry.instance.resolveHardwareAsset(
            code: codeClean,
            name: nameClean,
          );
    return Column(
      key: ObjectKey(row),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (hwImg != null)
              AluproThumbnail(
                key: ValueKey('override_hw_thumb_$idx'),
                assetPath: hwImg,
                width: 44,
                height: 38,
                zoomTitle:
                    codeClean.isNotEmpty ? '$codeClean — $nameClean' : nameClean,
                showZoomBadge: true,
              )
            else
              Container(
                width: 44,
                height: 38,
                decoration: BoxDecoration(
                  color: ToolkitColors.softBlueBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ToolkitColors.cardBorder),
                ),
                child: const Icon(
                  Icons.hardware_rounded,
                  size: 18,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            const SizedBox(width: 8),
            Text(
              'อุปกรณ์ #${idx + 1}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: ToolkitColors.royalBlue,
              ),
            ),
            const Spacer(),
            SizedBox(
              width: 112,
              child: TextField(
                controller: row.qtyTextCtrl,
                decoration: const InputDecoration(
                  labelText: 'จำนวน',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final rem = _hardware[idx];
                setState(() {
                  _hardware.removeAt(idx);
                });
                _disposeControllersAfterFrame([rem.dispose]);
              },
              icon: const Icon(Icons.delete_outline_rounded,
                  size: 18, color: Color(0xFFEF4444)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        HardwareAutocompleteFields(
          codeFieldKey: ValueKey('override_hw_code_$idx'),
          nameFieldKey: ValueKey('override_hw_name_$idx'),
          toggleKey: ValueKey('override_hw_toggle_$idx'),
          codeCtrl: row.codeCtrl,
          nameCtrl: row.nameCtrl,
          hardwareItems: _catalogHardware,
          preferredBrand: widget.priceBrandKey,
          materialOverrides: _matOverrides,
          onTextChanged: () => setState(() {}),
          onHardwarePicked: (hw) {
            setState(() {
              final curQty = row.qtyTextCtrl.text.trim();
              final m = RegExp(r'^(\d+)').firstMatch(curQty);
              final numStr = m?.group(1) ?? '1';
              final unit = hw.unit.trim().isNotEmpty ? hw.unit.trim() : 'ชิ้น';
              row.qtyTextCtrl.text = '$numStr $unit';
            });
          },
        ),
      ],
    );
  }

  Widget _formulaCard({
    required String title,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const Divider(height: 16),
          ...children,
        ],
      ),
    );
  }
}
