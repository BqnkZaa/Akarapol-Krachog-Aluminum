import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/catalog_definitions.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/formula_evaluator.dart';
import '../engine/material_mutation_helper.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
import '../engine/thai_baht_text.dart';
import '../models/app_models.dart';
import '../pdf/project_pdf.dart';
import '../pdf/quotation_pdf.dart';
import '../services/cloud_sync_service.dart';
import '../services/thai_tax_lookup_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'catalog_and_input_screens.dart';
import 'erp_inventory_screen.dart';
import 'result_and_pricing_screens.dart';
import 'theme_tokens.dart';

bool _isStaffLoggedIn([CloudSyncState? st]) {
  final s = st ?? CloudSyncService.instance.state.value;
  return s.isRestrictedStaff;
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
              'บัญชีช่าง (STAFF) ไม่มีสิทธิ์เข้าถึงหน้าทำราคาและใบเสนอราคา',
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

final NumberFormat _moneyFmt = NumberFormat('#,##0.00', 'en_US');

class _ProjectQuotationCostContext {
  final PricingSummary? summary;
  final double estimatedMaterialCost;
  final List<double>? itemMaterialCosts;
  final String? selectedThickness;
  final String? selectedColor;
  final String? selectedGlassKey;
  final bool includeGlass;
  final bool useItemOwnMaterialSpecs;
  final double openingAreaSqM;
  final double? profitPercent;
  final ProfitBaseMode? profitBaseMode;
  final LaborCostMode? laborMode;
  final double? laborRate;

  const _ProjectQuotationCostContext({
    this.summary,
    this.estimatedMaterialCost = 0.0,
    this.itemMaterialCosts,
    this.selectedThickness,
    this.selectedColor,
    this.selectedGlassKey,
    this.includeGlass = true,
    this.useItemOwnMaterialSpecs = true,
    this.openingAreaSqM = 0.0,
    this.profitPercent,
    this.profitBaseMode,
    this.laborMode,
    this.laborRate,
  });
}

Future<_ProjectQuotationCostContext> _computeProjectQuotationCostContext(
  SavedProject proj,
) async {
  final openingArea = proj.totalOpeningAreaSqM;
  if (proj.items.isEmpty) {
    return _ProjectQuotationCostContext(openingAreaSqM: openingArea);
  }
  final ov = await AppDatabase.instance.getAllCustomPrices();
  final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
  final projCfg = proj.id != null
      ? await AppDatabase.instance.getProjectPricingConfig(proj.id!)
      : null;
  final shopDef = await AppDatabase.instance.getShopSelectionDefaults();
  final markupDef = projCfg == null
      ? await AppDatabase.instance.getPricingMarkupDefaults()
      : null;
  final useOwnSpecs = projCfg?.useItemOwnMaterialSpecs ??
      shopDef.pricingUseItemOwnSpecs ??
      true;
  final groups = BinPacker.packProjectItems(
    proj.items,
    separateByItemMaterialSpec: useOwnSpecs,
    catalog: SeedRepository.instance.allCatalogPrices,
  );

  String cleanSpec(String? raw) {
    final t = (raw ?? '').trim();
    if (t.isEmpty || t == 'ไม่ระบุ' || t == 'ตามรายการ') {
      return '';
    }
    return t;
  }

  final itemColors = proj.items
      .map((it) {
        final p = cleanSpec(it.selectedOptions['pricing_alu_color']);
        return p.isNotEmpty
            ? p
            : cleanSpec(it.selectedOptions['spec_alu_color']);
      })
      .where((c) => c.isNotEmpty)
      .toList();
  final distinctItemColors = itemColors.toSet();
  final allItemsHaveColor =
      proj.items.isNotEmpty && itemColors.length == proj.items.length;

  final itemThicks = proj.items
      .map((it) {
        final p = cleanSpec(it.selectedOptions['pricing_alu_thick']);
        if (p.isNotEmpty) return p;
        final s = cleanSpec(it.selectedOptions['spec_alu_thick']);
        if (s.isNotEmpty) return s;
        final t = cleanSpec(it.selectedOptions['thickness']);
        if (t.isNotEmpty) {
          return t.endsWith('มม.') ? t : '$t มม.';
        }
        return '';
      })
      .where((t) => t.isNotEmpty)
      .toList();

  final prefColor = (useOwnSpecs &&
          allItemsHaveColor &&
          distinctItemColors.length == 1)
      ? distinctItemColors.first
      : ((projCfg != null && projCfg.selectedColor.isNotEmpty)
          ? projCfg.selectedColor
          : (itemColors.isNotEmpty ? itemColors.first : null));

  final availColor = PricingEngine.computeAvailability(
    barGroups: groups,
    ormCatalog: SeedRepository.instance.allCatalogPrices,
    customOverrides: ov,
    preferredColor: prefColor,
  );
  final selColor = PricingEngine.pickBestAvailableColor(
    availColor.availableColors,
    preferredColor: prefColor,
  );
  // Second pass with resolved catalog color so color-dependent thicknesses match accurately
  final avail = PricingEngine.computeAvailability(
    barGroups: groups,
    ormCatalog: SeedRepository.instance.allCatalogPrices,
    customOverrides: ov,
    preferredColor: selColor,
  );
  final mode = (projCfg?.modeName ?? shopDef.pricingMode) == 'fullBars'
      ? PricingMode.fullBars
      : PricingMode.actualLength;
  final wastePct = projCfg?.wastePercent ??
      shopDef.pricingWastePct ??
      (mode == PricingMode.fullBars ? 0.0 : 20.0);
  final prefThick = (projCfg != null && projCfg.selectedThickness.isNotEmpty)
      ? projCfg.selectedThickness
      : (itemThicks.isNotEmpty ? itemThicks.first : null);
  final selThick = PricingEngine.pickBestAvailableThickness(
    avail.availableThicknesses,
    preferredThickness: prefThick,
  );

  final mergedGlass = PricingEngine.mergeMaterialRates(
    SeedRepository.instance.glassRates,
    matOv,
    category: 'GLASS',
  );
  String? firstItemGlassKey;
  for (final it in proj.items) {
    final mg = PricingEngine.matchGlassRateFromSpec(
      explicitGlassKey: it.selectedOptions['pricing_glass_key'],
      glassType: it.selectedOptions['spec_glass_type'],
      glassThick: it.selectedOptions['spec_glass_thick'],
      mergedGlassRates: mergedGlass,
    );
    if (mg != null) {
      firstItemGlassKey = mg.rateKey;
      break;
    }
  }
  final glassKey = (projCfg != null && projCfg.selectedGlassKey.isNotEmpty)
      ? projCfg.selectedGlassKey
      : (firstItemGlassKey ??
          mergedGlass
              .where((r) => r.rateKey == 'GLASS|กระจกใส 6 มม.')
              .firstOrNull
              ?.rateKey ??
          (mergedGlass.isNotEmpty ? mergedGlass.first.rateKey : ''));
  final glassRate = mergedGlass
          .where((r) => r.rateKey == glassKey)
          .firstOrNull
          ?.effectivePrice ??
      0.0;
  final allGlasses =
      proj.items.expand((it) => it.evaluatedSets.expand((s) => s.glasses)).toList();
  final hasAnyHw = proj.items.any((it) => it.hardware.isNotEmpty);
  final includeGlass =
      (projCfg?.includeGlass ?? shopDef.pricingIncludeGlass ?? true) &&
          allGlasses.isNotEmpty;
  final includeHardware =
      (projCfg?.includeHardware ?? shopDef.pricingIncludeHw ?? true) &&
          hasAnyHw;
  final profitPct = projCfg?.profitPercent ?? markupDef?.profitPercent ?? 20.0;
  final profitBaseMode = projCfg?.profitBaseMode ??
      markupDef?.profitBaseMode ??
      ProfitBaseMode.materialOnly;
  final laborMode =
      projCfg?.laborMode ?? markupDef?.laborMode ?? LaborCostMode.perSqM;
  final laborRate = projCfg?.laborRate ?? markupDef?.laborRate ?? 0.0;

  final summary = PricingEngine.evaluateProject(
    items: proj.items,
    mode: mode,
    wastePercent: wastePct,
    fallbackThickness: selThick,
    fallbackColor: selColor,
    ormCatalog: SeedRepository.instance.allCatalogPrices,
    customOverrides: ov,
    includeGlass: includeGlass,
    fallbackGlassKey: glassKey,
    fallbackGlassRatePerSqM: glassRate,
    includeHardware: includeHardware,
    glassCatalog: SeedRepository.instance.glassRates,
    hardwareCatalog: SeedRepository.instance.hardwareRates,
    materialOverrides: matOv,
    useItemOwnMaterialSpecs: useOwnSpecs,
    laborMode: laborMode,
    laborRate: laborRate,
    profitPercent: profitPct,
    profitBaseMode: profitBaseMode,
  );
  final itemBreakdowns = PricingEngine.evaluateProjectItems(
    items: proj.items,
    projectSummary: summary,
    ormCatalog: SeedRepository.instance.allCatalogPrices,
    customOverrides: ov,
    glassCatalog: SeedRepository.instance.glassRates,
    hardwareCatalog: SeedRepository.instance.hardwareRates,
    materialOverrides: matOv,
    useItemOwnMaterialSpecs: useOwnSpecs,
  );
  final itemCosts = itemBreakdowns.length == proj.items.length
      ? itemBreakdowns.map((b) => b.allocatedMaterialCost).toList()
      : null;

  return _ProjectQuotationCostContext(
    summary: summary,
    estimatedMaterialCost: summary.totalCost,
    itemMaterialCosts: itemCosts,
    selectedThickness: selThick,
    selectedColor: selColor,
    selectedGlassKey: glassKey,
    includeGlass: includeGlass,
    useItemOwnMaterialSpecs: useOwnSpecs,
    openingAreaSqM: openingArea,
    profitPercent: profitPct,
    profitBaseMode: profitBaseMode,
    laborMode: laborMode,
    laborRate: laborRate,
  );
}

// =============================================================================
// Save Calculation Modal (บันทึกงานเข้าโปรเจกต์ + ข้อมูลลูกค้า + แยกชุดตามขนาด)
// =============================================================================
class SaveToProjectDialog extends StatefulWidget {
  final CalculationOutput output;
  final List<SizeRowInput> sizeRows;
  final int? preselectedProjectId;
  final bool hasMaterialEdits;

  const SaveToProjectDialog({
    super.key,
    required this.output,
    required this.sizeRows,
    this.preselectedProjectId,
    this.hasMaterialEdits = false,
  });

  @override
  State<SaveToProjectDialog> createState() => _SaveToProjectDialogState();
}

class _SaveToProjectDialogState extends State<SaveToProjectDialog> {
  List<SavedProject> _projects = [];
  int? _destProjectId; // null == สร้างโปรเจกต์ใหม่
  late final TextEditingController _nameCtrl;
  final TextEditingController _noteCtrl = TextEditingController();

  // Customer info fields (saved directly to project + quotation customer draft)
  String _custEntityType = 'INDIVIDUAL';
  final TextEditingController _custNameCtrl = TextEditingController();
  final TextEditingController _custTaxIdCtrl = TextEditingController();
  final TextEditingController _custBranchCtrl =
      TextEditingController(text: 'สำนักงานใหญ่');
  final TextEditingController _custAddrCtrl = TextEditingController();
  final TextEditingController _custPostalCtrl = TextEditingController();
  final TextEditingController _custPhoneCtrl = TextEditingController();
  final TextEditingController _projLocCtrl = TextEditingController();

  bool _splitMultiSizes = true;
  bool _lookingUpTaxId = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: '${widget.output.patternTitle} (${widget.output.totalSetsCount} ชุด)',
    );
    _destProjectId = widget.preselectedProjectId;
    _loadProjects();
  }

  Future<void> _hydrateCustomerForProject(SavedProject? sel) async {
    if (sel == null || sel.id == null) {
      if (!mounted) return;
      setState(() {
        _custEntityType = 'INDIVIDUAL';
        _custNameCtrl.clear();
        _custTaxIdCtrl.clear();
        _custBranchCtrl.text = 'สำนักงานใหญ่';
        _custAddrCtrl.clear();
        _custPostalCtrl.clear();
        _custPhoneCtrl.clear();
        _projLocCtrl.clear();
      });
      return;
    }
    ProjectQuotationCustomerDraft? draft;
    if (!_isStaffLoggedIn()) {
      try {
        draft =
            await AppDatabase.instance.getProjectQuotationCustomerDraft(sel.id!);
      } catch (_) {}
    }
    if (!mounted || _destProjectId != sel.id) return;
    final rawAddr = (draft?.customerAddress.trim().isNotEmpty == true)
        ? draft!.customerAddress.trim()
        : sel.customerAddress.trim();
    final rawPostal = draft?.customerPostalCode.trim() ?? '';
    final rawCustName = (draft?.customerName.trim().isNotEmpty == true &&
            draft!.customerName.trim() != sel.name.trim())
        ? draft.customerName.trim()
        : sel.customerName.trim();
    final rawPhone = (draft?.customerContact.trim().isNotEmpty == true)
        ? draft!.customerContact.trim()
        : sel.customerPhone.trim();
    final rawTax = draft?.customerTaxId.trim() ?? '';
    setState(() {
      _custEntityType = (draft?.customerEntityType.trim().isNotEmpty == true)
          ? draft!.customerEntityType.trim()
          : ((rawTax.isNotEmpty ||
                  ThaiCustomerHeaderFormatter.isLikelyCorporateName(rawCustName))
              ? 'CORPORATE'
              : 'INDIVIDUAL');
      _custNameCtrl.text = rawCustName;
      _custTaxIdCtrl.text = rawTax;
      _custBranchCtrl.text = (draft?.customerBranch.trim().isNotEmpty == true)
          ? draft!.customerBranch.trim()
          : 'สำนักงานใหญ่';
      _custAddrCtrl.text = rawAddr;
      _custPostalCtrl.text = rawPostal;
      _custPhoneCtrl.text = rawPhone;
      _projLocCtrl.text = draft?.projectLocation.trim() ?? '';
    });
  }

  Future<void> _loadProjects() async {
    try {
      final list = await AppDatabase.instance.listProjects();
      if (!mounted) return;
      SavedProject? selectedProj;
      if (_destProjectId != null &&
          !list.any((p) => p.id == _destProjectId)) {
        _destProjectId = null;
      }
      if (_destProjectId != null) {
        selectedProj = list.firstWhere((p) => p.id == _destProjectId);
      }
      setState(() {
        _projects = list;
        if (selectedProj != null) {
          _nameCtrl.text = selectedProj.name;
          _noteCtrl.text = selectedProj.note;
        }
        _loading = false;
      });
      if (selectedProj != null) {
        await _hydrateCustomerForProject(selectedProj);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showToolkitSnackBar(context, 'ไม่สามารถโหลดรายการโปรเจกต์ได้: $e');
    }
  }

  Future<void> _openCustomerHistoryPicker() async {
    if (_isStaffLoggedIn()) return;
    final history = await AppDatabase.instance.listSavedCustomerHistory();
    if (!mounted) return;
    if (history.isEmpty) {
      showToolkitSnackBar(
        context,
        'ยังไม่มีประวัติลูกค้าเดิม — กรอกชื่อและที่อยู่ลูกค้าด้านล่างได้เลย ระบบจะจำไว้ให้อัตโนมัติครับ',
      );
      return;
    }
    final picked = await showModalBottomSheet<SavedCustomerHistoryEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CustomerHistoryPickerSheet(entries: history),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.customerEntityType.isNotEmpty) {
        _custEntityType = picked.customerEntityType;
      } else if (picked.customerTaxId.isNotEmpty ||
          ThaiCustomerHeaderFormatter.isLikelyCorporateName(
            picked.customerName,
          )) {
        _custEntityType = 'CORPORATE';
      } else {
        _custEntityType = 'INDIVIDUAL';
      }
      _custNameCtrl.text = picked.customerName;
      _custTaxIdCtrl.text = picked.customerTaxId;
      if (picked.customerBranch.isNotEmpty) {
        _custBranchCtrl.text = picked.customerBranch;
      }
      _custAddrCtrl.text = picked.customerAddress;
      _custPostalCtrl.text = picked.customerPostalCode;
      _custPhoneCtrl.text = picked.customerContact;
      if (picked.projectLocation.trim().isNotEmpty &&
          _projLocCtrl.text.trim().isEmpty) {
        _projLocCtrl.text = picked.projectLocation.trim();
      }
    });
  }

  Future<void> _lookupCustomerByTaxId() async {
    if (_lookingUpTaxId || _isStaffLoggedIn()) return;
    final clean = ThaiTaxLookupService.sanitizeTaxId(_custTaxIdCtrl.text);
    if (!ThaiTaxLookupService.isValid13DigitTaxId(clean)) {
      showToolkitSnackBar(
        context,
        'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลักก่อนกดค้นหา',
      );
      return;
    }
    setState(() => _lookingUpTaxId = true);
    try {
      final res = await ThaiTaxLookupService.instance.lookupByTaxId(clean);
      if (!mounted) return;
      if (!res.ok || res.profile == null) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      final p = res.profile!;
      setState(() {
        _custEntityType = 'CORPORATE';
        _custTaxIdCtrl.text = p.taxId;
        _custNameCtrl.text = p.companyName;
        _custBranchCtrl.text =
            p.branchName.isNotEmpty ? p.branchName : 'สำนักงานใหญ่';
        _custAddrCtrl.text = p.streetAddress;
        _custPostalCtrl.text = p.postalCode;
        if (p.phone.isNotEmpty && _custPhoneCtrl.text.trim().isEmpty) {
          _custPhoneCtrl.text = p.phone;
        }
      });
      showToolkitSnackBar(context, res.message);
    } finally {
      if (mounted) setState(() => _lookingUpTaxId = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    _custNameCtrl.dispose();
    _custTaxIdCtrl.dispose();
    _custBranchCtrl.dispose();
    _custAddrCtrl.dispose();
    _custPostalCtrl.dispose();
    _custPhoneCtrl.dispose();
    _projLocCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndOpen() async {
    if (_saving || _loading) return;
    final cleanProjName = _nameCtrl.text.trim();
    final cleanCustName = _custNameCtrl.text.trim();
    if (_destProjectId == null &&
        cleanProjName.isEmpty &&
        cleanCustName.isEmpty) {
      showToolkitSnackBar(context, 'กรุณากรอกชื่อโปรเจกต์ หรือชื่อลูกค้า');
      return;
    }
    setState(() => _saving = true);
    try {
      final isStaff = _isStaffLoggedIn();
      final effectiveProjName =
          cleanProjName.isNotEmpty ? cleanProjName : cleanCustName;
      final cleanAddr = _custAddrCtrl.text.trim();
      final cleanPostal = isStaff ? '' : _custPostalCtrl.text.trim();
      final fullAddr = (cleanPostal.isNotEmpty &&
              cleanAddr.isNotEmpty &&
              !cleanAddr.endsWith(cleanPostal))
          ? '$cleanAddr $cleanPostal'
          : (cleanAddr.isNotEmpty ? cleanAddr : cleanPostal);
      final cleanPhone = _custPhoneCtrl.text.trim();
      final cleanTax = isStaff ? '' : _custTaxIdCtrl.text.trim();
      final cleanBranch = isStaff ? '' : _custBranchCtrl.text.trim();
      final cleanLoc = isStaff ? '' : _projLocCtrl.text.trim();

      int projectId;
      if (_destProjectId == null) {
        projectId = await AppDatabase.instance.createProject(
          name: effectiveProjName,
          note: _noteCtrl.text.trim(),
          customerName: cleanCustName,
          customerPhone: cleanPhone,
          customerAddress: fullAddr,
        );
      } else {
        projectId = _destProjectId!;
        await AppDatabase.instance.updateProjectMeta(
          projectId,
          name: effectiveProjName.isEmpty ? 'โปรเจกต์' : effectiveProjName,
          note: _noteCtrl.text.trim(),
          customerName: cleanCustName,
          customerPhone: cleanPhone,
          customerAddress: fullAddr,
        );
      }

      if (!isStaff &&
          (cleanCustName.isNotEmpty ||
              cleanTax.isNotEmpty ||
              cleanAddr.isNotEmpty ||
              cleanPostal.isNotEmpty ||
              cleanPhone.isNotEmpty ||
              cleanLoc.isNotEmpty)) {
        final prevDraft = await AppDatabase.instance
            .getProjectQuotationCustomerDraft(projectId);
        await AppDatabase.instance.saveProjectQuotationCustomerDraft(
          projectId,
          ProjectQuotationCustomerDraft(
            docTitle: prevDraft?.docTitle ?? '',
            customerEntityType: _custEntityType,
            customerName: cleanCustName,
            customerTaxId: cleanTax,
            customerBranch:
                cleanBranch.isNotEmpty ? cleanBranch : 'สำนักงานใหญ่',
            customerAddress: cleanAddr,
            customerPostalCode: cleanPostal,
            customerContactPerson: prevDraft?.customerContactPerson ?? '',
            customerContact: cleanPhone,
            customerEmail: prevDraft?.customerEmail ?? '',
            projectName: effectiveProjName,
            projectLocation: cleanLoc,
          ),
          syncProjectCustomerColumns: true,
          recordGlobalHistory: true,
        );
      }

      final shouldSplit = _splitMultiSizes && widget.sizeRows.length > 1;
      if (shouldSplit) {
        final splitItems = MaterialMutationHelper.buildPerSizeProjectItems(
          projectId: projectId,
          output: widget.output,
          sizeRows: widget.sizeRows,
          hasMaterialEdits: widget.hasMaterialEdits,
        );
        for (final it in splitItems) {
          await AppDatabase.instance.addProjectItem(it);
        }
      } else {
        final item = SavedProjectItem(
          projectId: projectId,
          sortIndex: 0,
          brandTitle: widget.output.brandTitle,
          priceBrandKey: widget.output.priceBrandKey,
          systemTitle: widget.output.systemTitle,
          patternId: widget.output.patternId,
          patternTitle: widget.output.patternTitle,
          selectedOptions: widget.output.selectedOptions,
          sizeRows: widget.sizeRows,
          evaluatedSets: widget.output.sets,
          hardware: widget.output.hardware,
        );
        await AppDatabase.instance.addProjectItem(item);
      }

      if (!mounted) return;
      final nav = Navigator.of(context);
      if (ModalRoute.of(context)?.isCurrent == true) {
        nav.pop(); // close modal
        nav.push(
          MaterialPageRoute(
            builder: (_) => ProjectDetailScreen(projectId: projectId),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกงานเข้าโปรเจกต์ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isStaff = _isStaffLoggedIn();
    final hasMultipleSizes = widget.sizeRows.length > 1;
    final isCorporate = _custEntityType == 'CORPORATE' ||
        _custTaxIdCtrl.text.trim().isNotEmpty ||
        ThaiCustomerHeaderFormatter.isLikelyCorporateName(_custNameCtrl.text);

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        title: const Text('บันทึกเข้าแฟ้มงานโปรเจกต์'),
        content: _loading
            ? const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<int?>(
                        initialValue: _destProjectId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'ปลายทางแฟ้มงาน',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text(
                              'สร้างโปรเจกต์ใหม่',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ..._projects.map(
                            (p) => DropdownMenuItem<int?>(
                              value: p.id,
                              child: Text(
                                p.customerName.trim().isNotEmpty &&
                                        p.customerName.trim() != p.name.trim()
                                    ? '${p.name} (${p.customerName.trim()})'
                                    : p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) async {
                                SavedProject? sel;
                                if (v != null) {
                                  sel = _projects.firstWhere((e) => e.id == v);
                                }
                                setState(() {
                                  _destProjectId = v;
                                  if (sel == null) {
                                    _nameCtrl.text =
                                        '${widget.output.patternTitle} (${widget.output.totalSetsCount} ชุด)';
                                    _noteCtrl.clear();
                                  } else {
                                    _nameCtrl.text = sel.name;
                                    _noteCtrl.text = sel.note;
                                  }
                                });
                                await _hydrateCustomerForProject(sel);
                              },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('save_proj_name_input'),
                        controller: _nameCtrl,
                        enabled: !_saving,
                        decoration: const InputDecoration(
                          labelText: 'ชื่อโปรเจกต์ / หน้างาน *',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (hasMultipleSizes) ...[
                        const SizedBox(height: 10),
                        Container(
                          decoration: BoxDecoration(
                            color: _splitMultiSizes
                                ? const Color(0xFFEFF6FF)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _splitMultiSizes
                                  ? ToolkitColors.royalBlue
                                  : ToolkitColors.cardBorder,
                            ),
                          ),
                          child: CheckboxListTile(
                            key: const ValueKey(
                                'save_proj_split_sizes_checkbox'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 2,
                            ),
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _splitMultiSizes,
                            onChanged: _saving
                                ? null
                                : (val) => setState(
                                    () => _splitMultiSizes = val ?? true),
                            title: Text(
                              'แยกรายการตามขนาด — ชุดใครชุดมัน (${widget.sizeRows.length} รายการ)',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: ToolkitColors.deepNavy,
                              ),
                            ),
                            subtitle: const Text(
                              'เวลาออกใบเสนอราคาจะแยกราคาแต่ละขนาดคนละบรรทัดให้เลย ส่วนการจัดเส้นรวมทั้งโครงการยังคำนวณรวมกันประหยัดเหมือนเดิม',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ToolkitColors.slateBody,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.person_pin_circle_outlined,
                                      size: 17,
                                      color: ToolkitColors.royalBlue,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        isStaff
                                            ? 'ชื่อและที่อยู่ลูกค้า / หน้างาน'
                                            : 'ข้อมูลลูกค้าและที่อยู่ (นำไปออกใบเสนอราคาต่อได้ทันที)',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: ToolkitColors.deepNavy,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (!isStaff)
                                  OutlinedButton.icon(
                                    key: const ValueKey(
                                        'save_proj_btn_pick_customer_history'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: _saving
                                        ? null
                                        : _openCustomerHistoryPicker,
                                    icon: const Icon(
                                      Icons.history_rounded,
                                      size: 14,
                                    ),
                                    label: const Text(
                                      'ดึงประวัติลูกค้าเดิม',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (!isStaff) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ChoiceChip(
                                    label: const Text(
                                      'บุคคลธรรมดา',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    selected: !isCorporate,
                                    onSelected: _saving
                                        ? null
                                        : (_) => setState(() =>
                                            _custEntityType = 'INDIVIDUAL'),
                                  ),
                                  ChoiceChip(
                                    label: const Text(
                                      'นิติบุคคล (บริษัท/หจก.)',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    selected: isCorporate,
                                    onSelected: _saving
                                        ? null
                                        : (_) => setState(() =>
                                            _custEntityType = 'CORPORATE'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                          'save_proj_cust_tax_id'),
                                      controller: _custTaxIdCtrl,
                                      enabled: !_saving && !_lookingUpTaxId,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'เลขผู้เสียภาษี 13 หลัก',
                                        hintText: 'พิมพ์ 13 หลักแล้วกดค้นหา',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  FilledButton.tonalIcon(
                                    key: const ValueKey(
                                        'save_proj_btn_tax_lookup'),
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 11,
                                      ),
                                    ),
                                    onPressed: (_saving || _lookingUpTaxId)
                                        ? null
                                        : _lookupCustomerByTaxId,
                                    icon: _lookingUpTaxId
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.manage_search_rounded,
                                            size: 17,
                                          ),
                                    label: const Text(
                                      'ค้นหาบริษัท',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('save_proj_cust_name'),
                              controller: _custNameCtrl,
                              enabled: !_saving,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: isStaff
                                    ? 'ชื่อลูกค้า'
                                    : 'ชื่อลูกค้า / ชื่อบริษัท',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('save_proj_cust_address'),
                              controller: _custAddrCtrl,
                              enabled: !_saving,
                              maxLines: 2,
                              decoration: InputDecoration(
                                labelText: isStaff
                                    ? 'ที่อยู่ลูกค้า / สถานที่ติดตั้ง'
                                    : 'ที่อยู่ลูกค้า',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                            if (!isStaff) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                          'save_proj_cust_postal'),
                                      controller: _custPostalCtrl,
                                      enabled: !_saving,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'รหัสไปรษณีย์',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.white,
                                      ),
                                    ),
                                  ),
                                  if (isCorporate) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        key: const ValueKey(
                                            'save_proj_cust_branch'),
                                        controller: _custBranchCtrl,
                                        enabled: !_saving,
                                        decoration: const InputDecoration(
                                          labelText: 'สาขา',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                          filled: true,
                                          fillColor: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('save_proj_cust_phone'),
                              controller: _custPhoneCtrl,
                              enabled: !_saving,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'เบอร์โทรศัพท์ติดต่อ',
                                border: OutlineInputBorder(),
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                            if (!isStaff) ...[
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey('save_proj_location'),
                                controller: _projLocCtrl,
                                enabled: !_saving,
                                decoration: const InputDecoration(
                                  labelText:
                                      'สถานที่ติดตั้ง (ถ้าต่างจากที่อยู่ลูกค้า)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _noteCtrl,
                        enabled: !_saving,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'โน้ตเพิ่มเติม',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            key: const ValueKey('save_proj_btn_submit'),
            style: FilledButton.styleFrom(
              backgroundColor: ToolkitColors.royalBlue,
            ),
            onPressed: (_loading || _saving) ? null : _saveAndOpen,
            child: const Text('บันทึกและเปิดแฟ้มงาน'),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// My Projects Screen (โปรเจกต์ของฉัน — Immediate Trash Delete 1:1)
// =============================================================================
class MyProjectsScreen extends StatefulWidget {
  const MyProjectsScreen({super.key});

  @override
  State<MyProjectsScreen> createState() => _MyProjectsScreenState();
}

class _MyProjectsScreenState extends State<MyProjectsScreen> {
  List<SavedProject> _projects = [];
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
    final list = await AppDatabase.instance.listProjects();
    if (!mounted) return;
    setState(() {
      _projects = list;
      _loading = false;
    });
  }

  Future<void> _deleteImmediately(SavedProject p) async {
    if (p.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบโปรเจกต์'),
        content: Text(
          'ยืนยันลบโปรเจกต์ "${p.name}" และรายการช่องเปิดทั้งหมดในโปรเจกต์นี้ใช่ไหม?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await AppDatabase.instance.deleteProject(p.id!);
    CloudSyncService.instance.syncNow();
    if (!mounted) return;
    showToolkitSnackBar(context, 'ลบโปรเจกต์ "${p.name}" แล้ว');
    _reload();
  }

  Future<void> _duplicateProjectDialog(SavedProject p) async {
    if (p.id == null) return;
    final res = await showDialog<_DuplicateProjectDialogResult>(
      context: context,
      builder: (_) => _DuplicateProjectDialog(
        project: p,
        showCopyOnlyButton: true,
        showCopyCustomerCheckbox: true,
      ),
    );
    if (res == null || !mounted) return;
    final newName =
        res.name.trim().isNotEmpty ? res.name.trim() : '${p.name} (สำเนา)';
    try {
      final newId = await AppDatabase.instance.duplicateProject(
        p.id!,
        newName: newName,
        copyCustomerInfo: res.copyCustomer,
        copyPricingConfig: res.copyCustomer,
      );
      CloudSyncService.instance.syncNow();
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'คัดลอกโปรเจกต์ "$newName" เรียบร้อยแล้ว',
      );
      if (res.openAfterCopy) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProjectDetailScreen(projectId: newId),
          ),
        );
      }
      if (mounted) _reload();
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'คัดลอกโปรเจกต์ไม่สำเร็จ: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('โปรเจกต์ของฉัน')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _projects.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.folder_off_outlined,
                          size: 54, color: ToolkitColors.slateMuted),
                      SizedBox(height: 12),
                      Text(
                        'ยังไม่มีโปรเจกต์ที่บันทึกไว้',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _projects.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (ctx, i) {
                    final p = _projects[i];
                    final totalSets =
                        p.items.fold(0, (s, it) => s + it.totalUnits);
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ProjectDetailScreen(projectId: p.id!),
                          ),
                        );
                        _reload();
                      },
                      child: Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: ToolkitColors.softBlueBg,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(
                                Icons.folder_outlined,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.slateDark,
                                    ),
                                  ),
                                  if (p.customerName.trim().isNotEmpty ||
                                      p.customerPhone.trim().isNotEmpty ||
                                      p.customerAddress.trim().isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        [
                                          if (p.customerName.trim().isNotEmpty)
                                            'ลูกค้า: ${p.customerName.trim()}',
                                          if (p.customerPhone.trim().isNotEmpty)
                                            'โทร ${p.customerPhone.trim()}',
                                          if (p.customerAddress
                                              .trim()
                                              .isNotEmpty)
                                            p.customerAddress.trim(),
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: ToolkitColors.royalBlue,
                                        ),
                                      ),
                                    ),
                                  if (p.note.trim().isNotEmpty)
                                    Text(
                                      p.note,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: ToolkitColors.slateMuted,
                                      ),
                                    ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${p.items.length} รายการ (รวม $totalSets ชุด) · อัปเดต ${DateFormat('dd/MM/yyyy HH:mm').format(p.updatedAt.toLocal())}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: ValueKey('my_proj_duplicate_${p.id}'),
                              tooltip: 'สร้างซ้ำ / คัดลอกโปรเจกต์',
                              onPressed: () => _duplicateProjectDialog(p),
                              icon: const Icon(
                                Icons.copy_all_rounded,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                            IconButton(
                              key: ValueKey('my_proj_delete_${p.id}'),
                              tooltip: 'ลบโปรเจกต์',
                              onPressed: () => _deleteImmediately(p),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

// =============================================================================
// Project Detail Screen (4 AppBar Icons + 4 Accordions + 4-Option PDF Dialog)
// =============================================================================
class ProjectDetailScreen extends StatefulWidget {
  final int projectId;

  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  SavedProject? _project;
  List<SavedQuotation> _quotations = [];
  bool _useItemOwnSpecs = true;
  bool _loading = true;
  bool _pdfBusy = false;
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
    try {
      final proj = await AppDatabase.instance.getProject(widget.projectId);
      if (proj == null) {
        if (!mounted) return;
        setState(() {
          _project = null;
          _quotations = [];
          _loading = false;
        });
        return;
      }
      final qts =
          await AppDatabase.instance.listQuotationsForProject(widget.projectId);
      final projCfg =
          await AppDatabase.instance.getProjectPricingConfig(widget.projectId);
      final shopDef = await AppDatabase.instance.getShopSelectionDefaults();
      final useOwnSpecs = projCfg?.useItemOwnMaterialSpecs ??
          shopDef.pricingUseItemOwnSpecs ??
          true;
      if (!mounted) return;
      setState(() {
        _project = proj;
        _quotations = qts;
        _useItemOwnSpecs = useOwnSpecs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showToolkitSnackBar(context, 'ไม่สามารถโหลดข้อมูลโปรเจกต์ได้: $e');
    }
  }

  Future<void> _editProjectDialog() async {
    final proj = _project;
    if (proj == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditProjectMetaDialog(project: proj),
    );
    if (saved == true && mounted) {
      await _reload();
    }
  }

  Future<void> _editItemMetaDialog(SavedProjectItem item) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditItemMetaDialog(item: item),
    );
    if (saved == true && mounted) {
      await _reload();
    }
  }

  Future<void> _openSwitchBrandKeepingSizes(SavedProjectItem item) async {
    final picked = await Navigator.push<PickedPatternSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => const CategorySelectScreen(pickMode: true),
      ),
    );
    if (picked == null || !mounted) return;
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SizeAndSpecInputScreen(
          brandTitle: picked.brandTitle,
          priceBrandKey: picked.priceBrandKey,
          systemTitle: picked.systemTitle,
          pattern: picked.pattern,
          targetProjectId: item.projectId,
          editingProjectItem: item,
        ),
      ),
    );
    if (updated == true && mounted) {
      await _reload();
      if (mounted) {
        showToolkitSnackBar(
          context,
          'เปลี่ยนเป็น ${picked.brandTitle} · ${picked.pattern.title} (คงขนาดเดิม) เรียบร้อยแล้ว',
        );
      }
    }
  }

  Future<void> _cloneItemWithAnotherBrand(SavedProjectItem item) async {
    if (item.id == null) return;
    final picked = await Navigator.push<PickedPatternSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => const CategorySelectScreen(pickMode: true),
      ),
    );
    if (picked == null || !mounted) return;
    final clonedId = await AppDatabase.instance.duplicateProjectItem(
      item.id!,
      overrideRefCode: item.refCode.trim().isNotEmpty
          ? '${item.refCode.trim()}-${picked.priceBrandKey}'
          : '',
    );
    final refreshedProj = await AppDatabase.instance.getProject(item.projectId);
    final clonedItem = refreshedProj?.items
        .where((it) => it.id == clonedId)
        .firstOrNull;
    if (clonedItem == null || !mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SizeAndSpecInputScreen(
          brandTitle: picked.brandTitle,
          priceBrandKey: picked.priceBrandKey,
          systemTitle: picked.systemTitle,
          pattern: picked.pattern,
          targetProjectId: item.projectId,
          editingProjectItem: clonedItem,
        ),
      ),
    );
    if (saved != true) {
      // User cancelled before saving the new-brand clone -> clean up temp copy
      await AppDatabase.instance.deleteProjectItem(clonedId, item.projectId);
    } else if (mounted) {
      showToolkitSnackBar(
        context,
        'เพิ่มรายการแบรนด์ ${picked.brandTitle} ในขนาดเดิมเรียบร้อยแล้ว',
      );
    }
    if (mounted) await _reload();
  }

  Future<void> _duplicateCurrentProject() async {
    final proj = _project;
    if (proj == null || proj.id == null) return;
    final res = await showDialog<_DuplicateProjectDialogResult>(
      context: context,
      builder: (_) => _DuplicateProjectDialog(
        project: proj,
        showCopyOnlyButton: false,
        showCopyCustomerCheckbox: true,
      ),
    );
    if (res == null || !mounted) return;
    final newName =
        res.name.trim().isNotEmpty ? res.name.trim() : '${proj.name} (สำเนา)';
    final newId = await AppDatabase.instance.duplicateProject(
      proj.id!,
      newName: newName,
      copyCustomerInfo: res.copyCustomer,
      copyPricingConfig: res.copyCustomer,
    );
    CloudSyncService.instance.syncNow();
    if (!mounted) return;
    showToolkitSnackBar(
      context,
      'สร้างซ้ำโปรเจกต์ "$newName" แล้ว',
    );
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ProjectDetailScreen(projectId: newId),
      ),
    );
  }

  Future<void> _openEditPatternAndSpecs(SavedProjectItem item) async {
    final found = CatalogDefinitions.findPatternById(item.patternId);
    if (found != null) {
      final updated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => SizeAndSpecInputScreen(
            brandTitle: item.brandTitle,
            priceBrandKey: item.priceBrandKey,
            systemTitle: item.systemTitle,
            pattern: found.pattern,
            targetProjectId: item.projectId,
            editingProjectItem: item,
          ),
        ),
      );
      if (updated == true) _reload();
      return;
    }

    // Fallback if pattern came from a deleted custom system: let user pick replacement pattern while keeping sizes
    final picked = await Navigator.push<PickedPatternSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => const CategorySelectScreen(pickMode: true),
      ),
    );
    if (picked == null || !mounted) return;
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SizeAndSpecInputScreen(
          brandTitle: picked.brandTitle,
          priceBrandKey: picked.priceBrandKey,
          systemTitle: picked.systemTitle,
          pattern: picked.pattern,
          targetProjectId: item.projectId,
          editingProjectItem: item,
        ),
      ),
    );
    if (updated == true) _reload();
  }

  Future<void> _applyItemQuantityUpdate(
    SavedProjectItem item,
    List<int> nextRowQtys,
  ) async {
    if (item.id == null) return;
    final updated =
        MaterialMutationHelper.updateProjectItemQuantities(item, nextRowQtys);
    await AppDatabase.instance.updateProjectItemFull(updated);
    if (!mounted) return;
    await _reload();
  }

  Future<void> _openItemQtyDialog(SavedProjectItem item) async {
    final result = await showDialog<List<int>>(
      context: context,
      builder: (_) => _ProjectItemQtyDialog(item: item),
    );
    if (result == null || !mounted) return;
    await _applyItemQuantityUpdate(item, result);
  }

  Future<void> _splitMultiSizeItem(SavedProjectItem item) async {
    final proj = _project;
    if (proj == null || proj.id == null || item.id == null) return;
    if (item.sizeRows.length <= 1) return;
    try {
      final splitItems =
          MaterialMutationHelper.splitSavedProjectItemPerSizeRow(item);
      await AppDatabase.instance.replaceProjectItemWithSplitItems(
        projectId: proj.id!,
        existingItemId: item.id!,
        splitItems: splitItems,
      );
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      showToolkitSnackBar(
        context,
        'แยกรายการออกเป็น ${splitItems.length} ขนาด (ชุดใครชุดมัน) เรียบร้อยแล้ว',
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถแยกรายการได้: $e');
      }
    }
  }

  Future<void> _shareProjectLineLink(
    SavedProject proj, {
    required ProjectPdfOptions options,
    PricingSummary? pricingSummary,
    bool? useOwnSpecs,
  }) async {
    if (_pdfBusy) return;
    final isStaffNow = _isStaffLoggedIn();
    final safeOpts = ProjectPdfOptions(
      includeSummary: options.includeSummary,
      includeCutList: options.includeCutList,
      includeBarOpt: options.includeBarOpt,
      includeBom: options.includeBom,
      includePrices: !isStaffNow && options.includePrices,
      includeMaterialImages: options.includeMaterialImages,
    );

    setState(() => _pdfBusy = true);
    try {
      PricingSummary? projPricing = pricingSummary;
      bool effUseOwnSpecs = useOwnSpecs ?? _useItemOwnSpecs;
      if (safeOpts.includePrices && projPricing == null) {
        final costCtx = await _computeProjectQuotationCostContext(proj);
        projPricing = costCtx.summary;
        effUseOwnSpecs = costCtx.useItemOwnMaterialSpecs;
      }
      final res = await CloudSyncService.instance.publishProjectShareLink(
        proj,
        safeOpts,
        pricingSummary: safeOpts.includePrices ? projPricing : null,
        useItemOwnMaterialSpecs: effUseOwnSpecs,
      );
      if (!mounted) return;
      if (res.ok && res.shareUrl.isNotEmpty) {
        await copyAndShowShareLinkSheet(
          context,
          docTitle: 'เอกสารโครงการ — ${proj.name}',
          shareUrl: res.shareUrl,
          shareText: res.shareText,
          descriptionText:
              'เปิดแชทใน LINE หรือ LINE@ แล้วกดค้างเพื่อ "วาง" (Paste) ส่งได้เลย หรือกดปุ่มสีเขียวเพื่อส่งเข้า LINE / LINE@ ทันที ผู้รับเปิดดูเอกสารโครงการ A4 (พร้อมรูปเส้นและอุปกรณ์) และบันทึก PDF ได้โดยไม่ต้องล็อกอิน',
          urlLabel: 'ลิงก์เอกสารโครงการสำหรับส่ง LINE / LINE@:',
          summaryButtonLabel: 'คัดลอกข้อความสรุป + ลิงก์ (วางใน LINE / LINE@)',
        );
      } else {
        showToolkitSnackBar(context, res.message);
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'สร้างลิงก์แชร์ไม่สำเร็จ: $e');
      }
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  Future<void> _showExportPdfDialog() async {
    if (_pdfBusy) return;
    final proj = _project;
    if (proj == null) return;
    final isStaff = _isStaffLoggedIn();
    bool s1 = true,
        s2 = true,
        s3 = true,
        s4 = true,
        includeMaterialImages = true,
        showPrices = !isStaff;

    final result = await showDialog<({ProjectPdfOptions options, bool shareLink})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('เลือกหมวดเอกสารโครงการ PDF'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s1,
                  title: const Text('1. สรุปโครงการ'),
                  onChanged: (v) => setModal(() => s1 = v ?? true),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s2,
                  title: const Text('2. ใบสั่งตัดแยกตามรายการ'),
                  onChanged: (v) => setModal(() => s2 = v ?? true),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s3,
                  title: const Text('3. ใบคำนวณบริหารเส้น (A4 แนวนอน)'),
                  onChanged: (v) => setModal(() => s3 = v ?? true),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s4,
                  title: const Text('4. รายการวัสดุรวม'),
                  onChanged: (v) => setModal(() => s4 = v ?? true),
                ),
                if (s4) ...[
                  const Divider(height: 8),
                  CheckboxListTile(
                    key: const ValueKey('proj_pdf_include_material_images'),
                    contentPadding: EdgeInsets.zero,
                    value: includeMaterialImages,
                    title: const Text(
                      'แสดงรูปเส้นอลูมิเนียมและรูปอุปกรณ์ (ในส่วนที่ 4)',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'แทรกรูปหน้าตัดเส้นอลูมิเนียมและรูปสินค้าอุปกรณ์ในตารางวัสดุรวม',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    onChanged: (v) =>
                        setModal(() => includeMaterialImages = v ?? true),
                  ),
                ],
                if (s4 && !isStaff) ...[
                  CheckboxListTile(
                    key: const ValueKey('proj_pdf_include_prices'),
                    contentPadding: EdgeInsets.zero,
                    value: showPrices,
                    title: const Text(
                      'แสดงราคาตามในระบบ (ในส่วนที่ 4)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'แสดงราคา/หน่วย ยอดรวม และสรุปต้นทุนวัสดุทั้งโครงการ',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    onChanged: (v) => setModal(() => showPrices = v ?? true),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ยกเลิก'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('btn_share_proj_line_link_dialog'),
              style: OutlinedButton.styleFrom(
                foregroundColor: ToolkitColors.lineGreenDark,
                side: const BorderSide(color: ToolkitColors.lineGreen),
              ),
              onPressed: (!s1 && !s2 && !s3 && !s4)
                  ? null
                  : () {
                      Navigator.pop(
                        ctx,
                        (
                          options: ProjectPdfOptions(
                            includeSummary: s1,
                            includeCutList: s2,
                            includeBarOpt: s3,
                            includeBom: s4,
                            includePrices: !isStaff && s4 && showPrices,
                            includeMaterialImages: s4 && includeMaterialImages,
                          ),
                          shareLink: true,
                        ),
                      );
                    },
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('แชร์ลิงก์ LINE'),
            ),
            FilledButton.icon(
              key: const ValueKey('btn_confirm_proj_pdf'),
              onPressed: (!s1 && !s2 && !s3 && !s4)
                  ? null
                  : () {
                      Navigator.pop(
                        ctx,
                        (
                          options: ProjectPdfOptions(
                            includeSummary: s1,
                            includeCutList: s2,
                            includeBarOpt: s3,
                            includeBom: s4,
                            includePrices: !isStaff && s4 && showPrices,
                            includeMaterialImages: s4 && includeMaterialImages,
                          ),
                          shareLink: false,
                        ),
                      );
                    },
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('สร้าง PDF'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted || _pdfBusy) return;
    final opts = result.options;

    // Re-check live RBAC after dialog closes so mid-session downgrade/401 cannot leak prices
    final isStaffNow = _isStaffLoggedIn();
    final safeOpts = ProjectPdfOptions(
      includeSummary: opts.includeSummary,
      includeCutList: opts.includeCutList,
      includeBarOpt: opts.includeBarOpt,
      includeBom: opts.includeBom,
      includePrices: !isStaffNow && opts.includePrices,
      includeMaterialImages: opts.includeMaterialImages,
    );

    if (result.shareLink) {
      await _shareProjectLineLink(proj, options: safeOpts);
      return;
    }

    setState(() => _pdfBusy = true);
    try {
      PricingSummary? projPricing;
      bool useOwnSpecsForPdf = _useItemOwnSpecs;
      if (safeOpts.includePrices) {
        final costCtx = await _computeProjectQuotationCostContext(proj);
        projPricing = costCtx.summary;
        useOwnSpecsForPdf = costCtx.useItemOwnMaterialSpecs;
      }
      final bytes = await ProjectPdfGenerator.generate(
        proj,
        safeOpts,
        pricingSummary: projPricing,
        useItemOwnMaterialSpecs: useOwnSpecsForPdf,
      );
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfPreviewAndShareScreen(
              title: 'เอกสารโครงการ Toolkit',
              fileName: ProjectPdfGenerator.suggestedFileName(),
              pdfBytes: bytes,
              containsPricing: projPricing != null,
              shareLinkDocTitle: 'เอกสารโครงการ — ${proj.name}',
              onCreateShareLink: () =>
                  CloudSyncService.instance.publishProjectShareLink(
                proj,
                safeOpts,
                pricingSummary: projPricing,
                useItemOwnMaterialSpecs: useOwnSpecsForPdf,
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถสร้างไฟล์ PDF ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final proj = _project;
    final isStaff = _isStaffLoggedIn();
    final packedGroups = proj == null
        ? <ProfileBarGroup>[]
        : BinPacker.packProjectItems(
            proj.items,
            separateByItemMaterialSpec: _useItemOwnSpecs,
            catalog: SeedRepository.instance.allCatalogPrices,
          );
    final projectGlasses = proj == null
        ? <({String tag, EvaluatedGlassItem glass})>[]
        : [
            for (int idx = 0; idx < proj.items.length; idx++)
              if (!_useItemOwnSpecs ||
                  (QuotationSpecFormatter.detectItemGlassSpec(proj.items[idx])
                              .glassType !=
                          'ไม่รวมกระจก' &&
                      proj.items[idx].selectedOptions['pricing_include_glass']
                              ?.trim() !=
                          'false'))
                for (final s in proj.items[idx].evaluatedSets)
                  for (final g in s.glasses)
                    (tag: proj.items[idx].displayOrderTag(idx + 1), glass: g),
          ];
    final projectHardware = proj == null
        ? <AggregatedHardwareItem>[]
        : _ProjectPricingScreenState._mergeProjectHardware(
            _useItemOwnSpecs
                ? proj.items
                    .where((it) =>
                        it.selectedOptions['pricing_include_hw']?.trim() !=
                        'false')
                    .toList()
                : proj.items,
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(proj?.name ?? 'รายละเอียดโปรเจกต์'),
        actions: [
          if (!isStaff) ...[
            // 1. ทำราคา
            IconButton(
              tooltip: 'ทำราคาและออกใบเสนอราคา',
              onPressed: proj == null
                  ? null
                  : () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ProjectPricingScreen(project: proj),
                        ),
                      );
                      _reload();
                    },
              icon: const Icon(Icons.request_quote_outlined),
            ),
            // 2. ประวัติใบเสนอราคา (Enabled ONLY when saved quotations > 0!)
            IconButton(
              tooltip: 'ประวัติใบเสนอราคา',
              onPressed: (_quotations.isEmpty || proj == null)
                  ? null
                  : () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              QuotationHistoryScreen(projectId: proj.id!),
                        ),
                      );
                      _reload();
                    },
              icon: const Icon(Icons.history_rounded),
            ),
          ],
          // 3. แก้ไขชื่อโปรเจกต์
          IconButton(
            tooltip: 'แก้ไขชื่อโปรเจกต์',
            onPressed: proj == null ? null : _editProjectDialog,
            icon: const Icon(Icons.edit_outlined),
          ),
          // 3.2 สร้างซ้ำ / คัดลอกโปรเจกต์นี้
          IconButton(
            key: const ValueKey('proj_detail_btn_duplicate'),
            tooltip: 'สร้างซ้ำ / คัดลอกโปรเจกต์',
            onPressed: proj == null ? null : _duplicateCurrentProject,
            icon: const Icon(Icons.copy_all_rounded),
          ),
          // 3.5 แชร์ลิงก์เอกสารโครงการไป LINE / LINE@
          IconButton(
            key: const ValueKey('proj_detail_btn_share_line_link'),
            tooltip: 'แชร์ลิงก์เอกสารโครงการ (LINE / LINE@)',
            onPressed: (proj == null || _pdfBusy)
                ? null
                : () => _shareProjectLineLink(
                      proj,
                      options: const ProjectPdfOptions(
                        includeSummary: true,
                        includeCutList: true,
                        includeBarOpt: true,
                        includeBom: true,
                        includePrices: false,
                        includeMaterialImages: true,
                      ),
                    ),
            icon: const Icon(
              Icons.link_rounded,
              color: ToolkitColors.lineGreen,
            ),
          ),
          // 4. ส่งออก PDF
          IconButton(
            tooltip: 'ส่งออก PDF โครงการ',
            onPressed: (proj == null || _pdfBusy) ? null : _showExportPdfDialog,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : proj == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.folder_off_outlined,
                          size: 52,
                          color: ToolkitColors.slateMuted,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'ไม่พบข้อมูลโปรเจกต์นี้ (อาจถูกลบออกจากระบบแล้ว)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.royalBlue,
                          ),
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          },
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          label: const Text('ย้อนกลับ'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (proj.customerName.trim().isNotEmpty ||
                    proj.customerAddress.trim().isNotEmpty ||
                    proj.customerPhone.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      key: const ValueKey('proj_detail_customer_card'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: _editProjectDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: ToolkitColors.softBlueBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.person_pin_circle_outlined,
                                size: 20,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    proj.customerName.trim().isNotEmpty
                                        ? proj.customerName.trim()
                                        : 'ข้อมูลลูกค้าโครงการ',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: ToolkitColors.slateDark,
                                    ),
                                  ),
                                  if (proj.customerAddress.trim().isNotEmpty ||
                                      proj.customerPhone.trim().isNotEmpty)
                                    Text(
                                      [
                                        if (proj.customerAddress
                                            .trim()
                                            .isNotEmpty)
                                          proj.customerAddress.trim(),
                                        if (proj.customerPhone
                                            .trim()
                                            .isNotEmpty)
                                          'โทร ${proj.customerPhone.trim()}',
                                      ].join(' · '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: ToolkitColors.slateBody,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.edit_outlined,
                              size: 17,
                              color: ToolkitColors.royalBlue,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                // Quick Action Row: เบิก/ตัดสต็อกอุปกรณ์ + เพิ่มข้อมูลลูกค้า (0px extra height when customer empty!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('proj_btn_issue_stock'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF047857),
                            side: const BorderSide(color: Color(0xFFA7F3D0)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              openProjectStockIssueSheet(context, proj),
                          icon:
                              const Icon(Icons.inventory_2_outlined, size: 18),
                          label: Text(
                            projectHardware.isNotEmpty
                                ? 'เบิก/ตัดสต็อกอุปกรณ์ (${projectHardware.length} รายการ)'
                                : 'เบิก/ตัดสต็อกอุปกรณ์โครงการ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      if (proj.customerName.trim().isEmpty &&
                          proj.customerAddress.trim().isEmpty &&
                          proj.customerPhone.trim().isEmpty) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          key: const ValueKey('proj_detail_customer_card'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: ToolkitColors.royalBlue,
                            side: const BorderSide(
                                color: ToolkitColors.cardBorder),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _editProjectDialog,
                          icon: const Icon(
                            Icons.person_add_alt_1_outlined,
                            size: 17,
                          ),
                          label: const Text(
                            'ข้อมูลลูกค้า',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // Accordion 1: รายการบานในโครงการ
                _accordionCard(
                  initiallyExpanded: true,
                  title: '1. รายการบานในโครงการ (${proj.items.length} รายการ)',
                  children: [
                    ...List.generate(proj.items.length, (idx) {
                      final it = proj.items[idx];
                      final tag = it.displayOrderTag(idx + 1);
                      final patImg = AluproImageRegistry.instance
                          .resolvePatternAsset(it.patternId);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ToolkitColors.bgScaffold,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: ToolkitColors.royalBlue,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '[$tag]',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                if (patImg != null) ...[
                                  const SizedBox(height: 6),
                                  AluproThumbnail(
                                    assetPath: patImg,
                                    width: 58,
                                    height: 42,
                                    showZoomBadge: true,
                                    zoomTitle:
                                        '[$tag] ${it.brandTitle} · ${it.patternTitle}',
                                    zoomSubtitle:
                                        'ขนาด: ${it.sizeSummaryText} · รวม ${it.totalUnits} ชุด',
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${it.brandTitle} · ${it.patternTitle}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'ขนาด: ${it.sizeSummaryText}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: ToolkitColors.slateBody,
                                    ),
                                  ),
                                  Builder(
                                    builder: (_) {
                                      final specLine =
                                          _formatProjectItemSpecSummary(it);
                                      final hasOwnSpec = specLine.isNotEmpty;
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Container(
                                          key: ValueKey(
                                              'proj_item_spec_${it.id ?? idx}'),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2.5),
                                          decoration: BoxDecoration(
                                            color: hasOwnSpec
                                                ? ToolkitColors.softBlueBg
                                                : ToolkitColors.disabledPillBg,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            hasOwnSpec
                                                ? 'สเปก: $specLine'
                                                : 'สเปก: ใช้สี/กระจกตั้งต้นของโครงการ',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: hasOwnSpec
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: hasOwnSpec
                                                  ? ToolkitColors.deepNavy
                                                  : ToolkitColors.slateMuted,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  Builder(
                                    builder: (_) {
                                      final mosqNote = QuotationSpecFormatter
                                          .detectMosquitoNote(it);
                                      final isFixedOrShower = CatalogDefinitions
                                              .isFixedOnlyPattern(
                                            PatternCardDef(
                                              id: it.patternId,
                                              title: it.patternTitle,
                                              baseFormulaKey: '',
                                            ),
                                          ) ||
                                          it.priceBrandKey.toUpperCase() ==
                                              'VVP' ||
                                          it.priceBrandKey.toUpperCase() ==
                                              'RP';
                                      final lightNotes = it.sizeRows
                                          .where((r) => r.hasSupplementalLights)
                                          .map((r) =>
                                              r.supplementalLightsSummary)
                                          .where((s) => s.isNotEmpty)
                                          .toList();
                                      if (mosqNote == null &&
                                          isFixedOrShower &&
                                          lightNotes.isEmpty) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (mosqNote != null ||
                                                !isFixedOrShower)
                                              Container(
                                                key: ValueKey(
                                                    'proj_item_mosq_${it.id ?? idx}'),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: mosqNote != null
                                                      ? const Color(0xFFECFDF5)
                                                      : const Color(0xFFF1F5F9),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: mosqNote != null
                                                        ? const Color(
                                                            0xFFA7F3D0)
                                                        : const Color(
                                                            0xFFCBD5E1),
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      mosqNote != null
                                                          ? Icons
                                                              .grid_on_rounded
                                                          : Icons
                                                              .grid_off_rounded,
                                                      size: 13,
                                                      color: mosqNote != null
                                                          ? const Color(
                                                              0xFF047857)
                                                          : ToolkitColors
                                                              .slateMuted,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Flexible(
                                                      child: Text(
                                                        mosqNote != null
                                                            ? 'มุ้งลวด: $mosqNote'
                                                            : 'มุ้งลวด: ไม่มีมุ้ง',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              mosqNote != null
                                                                  ? FontWeight
                                                                      .w700
                                                                  : FontWeight
                                                                      .w500,
                                                          color: mosqNote !=
                                                                  null
                                                              ? const Color(
                                                                  0xFF065F46)
                                                              : ToolkitColors
                                                                  .slateMuted,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            if (lightNotes.isNotEmpty)
                                              Container(
                                                key: ValueKey(
                                                    'proj_item_lights_${it.id ?? idx}'),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFEEF2FF),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFFC7D2FE),
                                                  ),
                                                ),
                                                child: Text(
                                                  'ช่องแสงเสริม: ${lightNotes.join(' / ')}',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF3730A3),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  if (it.installLocation.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Text(
                                        'ตำแหน่งติดตั้ง: ${it.installLocation}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: ToolkitColors.royalBlue,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                  // Inline Quantity Stepper (กำหนดจำนวนชุดก่อนทำใบเสนอราคา)
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      const Text(
                                        'จำนวน:',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: ToolkitColors.slateMuted,
                                        ),
                                      ),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: _CompactQtyStepper(
                                          minusKey: ValueKey(
                                              'proj_qty_minus_${it.id ?? idx}'),
                                          valueKey: ValueKey(
                                              'proj_qty_val_${it.id ?? idx}'),
                                          plusKey: ValueKey(
                                              'proj_qty_plus_${it.id ?? idx}'),
                                          qty: it.totalUnits,
                                          onMinus: it.sizeRows.length == 1 &&
                                                  it.totalUnits > 1
                                              ? () => _applyItemQuantityUpdate(
                                                    it,
                                                    [it.sizeRows.first.qty - 1],
                                                  )
                                              : (it.sizeRows.length > 1
                                                  ? () => _openItemQtyDialog(it)
                                                  : null),
                                          onPlus: it.sizeRows.length == 1
                                              ? () => _applyItemQuantityUpdate(
                                                    it,
                                                    [it.sizeRows.first.qty + 1],
                                                  )
                                              : () => _openItemQtyDialog(it),
                                          onTapNumber: () =>
                                              _openItemQtyDialog(it),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton.icon(
                                        key: ValueKey(
                                            'proj_edit_pattern_${it.id ?? idx}'),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          foregroundColor:
                                              ToolkitColors.deepNavy,
                                          side: BorderSide(
                                            color: ToolkitColors.deepNavy
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        onPressed: () =>
                                            _openEditPatternAndSpecs(it),
                                        icon: const Icon(
                                          Icons.tune_rounded,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'แก้ไขแบบ / ขนาด',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        key: ValueKey(
                                            'proj_edit_mat_${it.id ?? idx}'),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          foregroundColor:
                                              ToolkitColors.royalBlue,
                                          side: BorderSide(
                                            color: ToolkitColors.royalBlue
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        onPressed: () async {
                                          final updated =
                                              await Navigator.push<bool>(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => ResultScreen(
                                                output: MaterialMutationHelper
                                                    .fromSavedProjectItem(it),
                                                sizeRows: it.sizeRows,
                                                editingProjectItem: it,
                                              ),
                                            ),
                                          );
                                          if (updated == true) _reload();
                                        },
                                        icon: const Icon(
                                          Icons.swap_horiz_rounded,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'แก้ไข / เปลี่ยนวัสดุ',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (it.sizeRows.length > 1)
                                        FilledButton.tonalIcon(
                                          key: ValueKey(
                                              'proj_split_sizes_${it.id ?? idx}'),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 4),
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                            backgroundColor:
                                                const Color(0xFFFEF3C7),
                                            foregroundColor:
                                                const Color(0xFF92400E),
                                          ),
                                          onPressed: () =>
                                              _splitMultiSizeItem(it),
                                          icon: const Icon(
                                            Icons.call_split_rounded,
                                            size: 14,
                                          ),
                                          label: Text(
                                            'แยกเป็น ${it.sizeRows.length} รายการ (ชุดละขนาด)',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (action) async {
                                if (action == 'pattern') {
                                  await _openEditPatternAndSpecs(it);
                                } else if (action == 'switch_brand') {
                                  await _openSwitchBrandKeepingSizes(it);
                                } else if (action == 'clone_brand') {
                                  await _cloneItemWithAnotherBrand(it);
                                } else if (action == 'clone_same') {
                                  if (it.id != null) {
                                    await AppDatabase.instance
                                        .duplicateProjectItem(it.id!);
                                    if (mounted) {
                                      showToolkitSnackBar(
                                        this.context,
                                        'คัดลอกรายการขนาดเดิมเพิ่มเข้าโปรเจกต์แล้ว',
                                      );
                                      await _reload();
                                    }
                                  }
                                } else if (action == 'split') {
                                  await _splitMultiSizeItem(it);
                                } else if (action == 'qty') {
                                  await _openItemQtyDialog(it);
                                } else if (action == 'materials') {
                                  final updated = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ResultScreen(
                                        output: MaterialMutationHelper
                                            .fromSavedProjectItem(it),
                                        sizeRows: it.sizeRows,
                                        editingProjectItem: it,
                                      ),
                                    ),
                                  );
                                  if (updated == true) _reload();
                                } else if (action == 'meta') {
                                  await _editItemMetaDialog(it);
                                } else if (action == 'del') {
                                  await AppDatabase.instance
                                      .deleteProjectItem(it.id!, proj.id!);
                                  _reload();
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'switch_brand',
                                  child: Text('เปลี่ยนแบรนด์/รุ่น (คงขนาดเดิม)'),
                                ),
                                const PopupMenuItem(
                                  value: 'clone_brand',
                                  child: Text('คัดลอกเพิ่มอีกแบรนด์ (คงขนาดเดิม)'),
                                ),
                                const PopupMenuItem(
                                  value: 'clone_same',
                                  child: Text('คัดลอกรายการนี้ (สร้างซ้ำ)'),
                                ),
                                const PopupMenuDivider(),
                                const PopupMenuItem(
                                  value: 'pattern',
                                  child: Text('แก้ไขแบบ / ขนาด / เปลี่ยนโปรไฟล์'),
                                ),
                                if (it.sizeRows.length > 1)
                                  PopupMenuItem(
                                    value: 'split',
                                    child: Text(
                                      'แยกเป็น ${it.sizeRows.length} รายการ (ชุดใครชุดมัน)',
                                    ),
                                  ),
                                const PopupMenuItem(
                                  value: 'qty',
                                  child: Text('ปรับจำนวนชุด'),
                                ),
                                const PopupMenuItem(
                                  value: 'materials',
                                  child: Text('แก้ไข / เปลี่ยนชิ้นส่วนวัสดุ'),
                                ),
                                const PopupMenuItem(
                                  value: 'meta',
                                  child: Text('แก้ไขเลขอ้างอิง / ตำแหน่งติดตั้ง'),
                                ),
                                const PopupMenuItem(
                                  value: 'del',
                                  child: Text('ลบรายการนี้'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CategorySelectScreen(
                                targetProjectId: proj.id,
                              ),
                            ),
                          );
                          _reload();
                        },
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('เพิ่มงานคำนวณ'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Accordion 2: ใบสั่งตัดแยกตามรายการ
                _accordionCard(
                  title: '2. ใบสั่งตัดแยกตามรายการ',
                  children: List.generate(proj.items.length, (idx) {
                    final it = proj.items[idx];
                    final tag = it.displayOrderTag(idx + 1);
                    final itemCuts =
                        it.evaluatedSets.expand((s) => s.cuts).toList();
                    final itemGlasses =
                        it.evaluatedSets.expand((s) => s.glasses).toList();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '[$tag] ${it.brandTitle} — ${it.patternTitle}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: ToolkitColors.royalBlue,
                            ),
                          ),
                          if (itemCuts.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                'ไม่มีรายการเส้นอลูมิเนียม (บานเปลือย / ชาวเวอร์)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ),
                            )
                          else
                            ...itemCuts.map(
                              (c) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${c.code} · ${c.name}',
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                    Text(
                                      c.isSiteMeasured
                                          ? 'วัดตามจริง · ${c.totalQty} ชิ้น'
                                          : '${FormulaEvaluator.formatMm(c.lengthMm ?? 0)} มม. × ${c.totalQty} ชิ้น',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (itemGlasses.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            ...itemGlasses.map(
                              (g) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 1.5),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'กระจก: ${g.name}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: ToolkitColors.slateBody,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      g.siteCut
                                          ? 'วัดตัดหน้างาน · ${g.totalPanels} แผ่น'
                                          : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม. · ${g.totalPanels} แผ่น',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: ToolkitColors.royalBlue,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (it.hardware.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            ...it.hardware.map(
                              (h) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 1.5),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        h.code.isNotEmpty
                                            ? 'อุปกรณ์: ${h.code} · ${h.name}'
                                            : 'อุปกรณ์: ${h.name}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: ToolkitColors.slateBody,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      h.displayQty,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const Divider(),
                        ],
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),

                // Accordion 3: การบริหารเส้นรวมทั้งโครงการ (Cross-Item Bin-Packing)
                _accordionCard(
                  title: '3. การบริหารเส้นรวมทั้งโครงการ (${packedGroups.fold(0, (s, g) => s + g.totalBars)} เส้น)',
                  children: packedGroups.isEmpty
                      ? const [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'ไม่มีรายการเส้นอลูมิเนียมในโครงการนี้',
                              style: TextStyle(
                                fontSize: 13,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ),
                        ]
                      : packedGroups
                          .map((grp) => ProfileBarGroupCard(group: grp))
                          .toList(),
                ),
                const SizedBox(height: 12),

                // Accordion 4: รายการวัสดุรวม (อลูมิเนียม + กระจก + อุปกรณ์ประกอบ)
                _accordionCard(
                  key: const ValueKey('proj_detail_bom_accordion'),
                  title:
                      '4. รายการวัสดุรวม (อลูมิเนียม ${packedGroups.length} · กระจก ${projectGlasses.length} · อุปกรณ์ ${projectHardware.length})',
                  children: [
                    // 4.1 อลูมิเนียมสั่งซื้อรวมทั้งโครงการ
                    _bomSubHeader(
                      'อลูมิเนียมสั่งซื้อรวมทั้งโครงการ (${packedGroups.fold(0, (s, g) => s + g.totalBars)} เส้น)',
                    ),
                    if (packedGroups.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          'ไม่มีรายการอลูมิเนียม',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      )
                    else
                      ...() {
                        final rawCols = packedGroups
                            .map((g) => (g.specColor ?? '').trim())
                            .toSet();
                        final showColorLabel =
                            rawCols.where((c) => c.isNotEmpty).length > 1 ||
                                (rawCols.contains('') &&
                                    rawCols.any((c) => c.isNotEmpty));
                        return packedGroups.map((g) {
                          final profImg = AluproImageRegistry.instance
                              .resolveProfileAsset(
                            code: g.code,
                            name: g.combinedNames,
                            brandKey: g.brand,
                          );
                          final colTxt = (g.specColor ?? '').trim();
                          final colorSuffix = colTxt.isNotEmpty
                              ? ' · สี $colTxt'
                              : (showColorLabel ? ' · สีตั้งต้นโครงการ' : '');
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                if (profImg != null) ...[
                                  AluproThumbnail(
                                    assetPath: profImg,
                                    width: 44,
                                    height: 34,
                                    showZoomBadge: false,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${g.brand} · ${g.code}$colorSuffix',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: ToolkitColors.royalBlue,
                                        ),
                                      ),
                                      Text(
                                        g.combinedNames,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: ToolkitColors.slateDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '${g.totalBars} เส้น',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList();
                      }(),
                    const Divider(height: 18),

                    // 4.2 กระจกสั่งตัดรวมทั้งโครงการ
                    _bomSubHeader(
                      'กระจกสั่งตัดรวมทั้งโครงการ (${projectGlasses.fold(0, (s, e) => s + e.glass.totalPanels)} แผ่น)',
                    ),
                    if (projectGlasses.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          'ไม่มีรายการกระจก',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      )
                    else
                      ...projectGlasses.map((entry) {
                        final g = entry.glass;
                        final glassImg = AluproImageRegistry.instance.glassAsset;
                        final dimTxt = g.siteCut
                            ? 'วัดตัดหน้างาน'
                            : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              if (glassImg != null) ...[
                                AluproThumbnail(
                                  assetPath: glassImg,
                                  width: 44,
                                  height: 34,
                                  showZoomBadge: false,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '[${entry.tag}] ${g.name}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      dimTxt,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: ToolkitColors.slateMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${g.totalPanels} แผ่น',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    const Divider(height: 18),

                    // 4.3 อุปกรณ์ประกอบรวมทั้งโครงการ
                    Row(
                      children: [
                        Expanded(
                          child: _bomSubHeader(
                            'อุปกรณ์ประกอบรวมทั้งโครงการ (${projectHardware.length} รายการ)',
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          key: const ValueKey('proj_bom_btn_issue_stock'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: const Color(0xFF047857),
                            side: const BorderSide(color: Color(0xFF6EE7B7)),
                          ),
                          onPressed: () =>
                              openProjectStockIssueSheet(context, proj),
                          icon: const Icon(
                            Icons.inventory_2_outlined,
                            size: 14,
                          ),
                          label: const Text(
                            'เบิกสต็อก',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (projectHardware.isEmpty)
                      const Text(
                        'ไม่มีรายการอุปกรณ์ประกอบ',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ToolkitColors.slateMuted,
                        ),
                      )
                    else
                      ...projectHardware.map((h) {
                        final hwImg = AluproImageRegistry.instance
                            .resolveHardwareAsset(code: h.code, name: h.name);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              if (hwImg != null) ...[
                                AluproThumbnail(
                                  assetPath: hwImg,
                                  width: 44,
                                  height: 34,
                                  showZoomBadge: true,
                                  zoomTitle: h.code.isNotEmpty
                                      ? '${h.code} · ${h.name}'
                                      : h.name,
                                  zoomSubtitle: h.displayQty,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (h.code.isNotEmpty)
                                      Text(
                                        h.code,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: ToolkitColors.royalBlue,
                                        ),
                                      ),
                                    Text(
                                      h.name,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: ToolkitColors.slateDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                h.displayQty,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: ToolkitColors.slateDark,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ],
            ),
    );
  }

  String _formatProjectItemSpecSummary(SavedProjectItem it) {
    final opts = it.selectedOptions;
    String clean(String? raw) {
      final t = (raw ?? '').trim();
      if (t.isEmpty || t == 'ไม่ระบุ' || t == 'ตามรายการ') return '';
      return t;
    }

    final parts = <String>[];
    final col = clean(opts['pricing_alu_color']).isNotEmpty
        ? clean(opts['pricing_alu_color'])
        : clean(opts['spec_alu_color']);
    if (col.isNotEmpty) parts.add(col);

    final thick = clean(opts['spec_alu_thick']).isNotEmpty
        ? clean(opts['spec_alu_thick'])
        : (clean(opts['pricing_alu_thick']).isNotEmpty
            ? clean(opts['pricing_alu_thick'])
            : (clean(opts['thickness']).isNotEmpty
                ? (clean(opts['thickness']).endsWith('มม.')
                    ? clean(opts['thickness'])
                    : '${clean(opts['thickness'])} มม.')
                : ''));
    if (thick.isNotEmpty) parts.add(thick);

    final rawIncGlass = (opts['pricing_include_glass'] ?? '').trim();
    final gType = clean(opts['spec_glass_type']);
    final gThick = clean(opts['spec_glass_thick']);
    final gKey = clean(opts['pricing_glass_key']).replaceFirst('GLASS|', '');
    if (rawIncGlass == 'false' || gType == 'ไม่รวมกระจก') {
      parts.add('ไม่รวมกระจก');
    } else if (gType.isNotEmpty && gThick.isNotEmpty) {
      parts.add('$gType $gThick');
    } else if (gKey.isNotEmpty) {
      parts.add(gKey);
    } else if (gType.isNotEmpty) {
      parts.add(gType);
    }

    return parts.join(' · ');
  }

  Widget _bomSubHeader(String title) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ToolkitColors.softBlueBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: ToolkitColors.royalBlue,
        ),
      ),
    );
  }

  Widget _accordionCard({
    Key? key,
    required String title,
    required List<Widget> children,
    bool initiallyExpanded = false,
  }) {
    return Container(
      key: key,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        tilePadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: ToolkitColors.slateDark,
          ),
        ),
        children: children,
      ),
    );
  }
}

// =============================================================================
// Project Pricing Screen -> สร้างใบเสนอราคา (Checks Shop Info First!)
// =============================================================================
class ProjectPricingScreen extends StatefulWidget {
  final SavedProject project;

  const ProjectPricingScreen({super.key, required this.project});

  @override
  State<ProjectPricingScreen> createState() => _ProjectPricingScreenState();
}

class _ProjectPricingScreenState extends State<ProjectPricingScreen> {
  late SavedProject _workingProject;
  PricingSummary? _latestSummary;
  List<ProjectItemPricingBreakdown> _latestItemBreakdowns = const [];
  late List<ProfileBarGroup> _packedGroups;
  late List<EvaluatedGlassItem> _projectGlasses;
  late List<AggregatedHardwareItem> _projectHardware;
  late double _projectOpeningAreaSqM;
  bool _showQtyPanel = false;
  bool _useItemOwnSpecs = true;
  bool _openingQuotation = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _workingProject = widget.project;
    _recomputeProjectAggregates();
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
      setState(() {});
    }
  }

  void _recomputeProjectAggregates() {
    _packedGroups = BinPacker.packProjectItems(
      _workingProject.items,
      separateByItemMaterialSpec: _useItemOwnSpecs,
      catalog: SeedRepository.instance.allCatalogPrices,
    );
    _projectGlasses = _workingProject.items
        .expand((it) => it.evaluatedSets.expand((s) => s.glasses))
        .toList();
    _projectHardware = _mergeProjectHardware(_workingProject.items);
    _projectOpeningAreaSqM = _workingProject.totalOpeningAreaSqM;
  }

  Future<void> _updatePricingItemSpec(
    int idx,
    SavedProjectItem updatedItem,
  ) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    if (idx < 0 || idx >= _workingProject.items.length) return;
    if (updatedItem.id != null) {
      await AppDatabase.instance.updateProjectItemFull(updatedItem);
    }
    if (!mounted || idx < 0 || idx >= _workingProject.items.length) return;
    final nextItems = List<SavedProjectItem>.from(_workingProject.items);
    nextItems[idx] = updatedItem;
    setState(() {
      _workingProject = SavedProject(
        id: _workingProject.id,
        name: _workingProject.name,
        note: _workingProject.note,
        customerName: _workingProject.customerName,
        customerPhone: _workingProject.customerPhone,
        customerAddress: _workingProject.customerAddress,
        customerContactId: _workingProject.customerContactId,
        status: _workingProject.status,
        vatEnabled: _workingProject.vatEnabled,
        costSummaryJson: _workingProject.costSummaryJson,
        createdAt: _workingProject.createdAt,
        updatedAt: DateTime.now(),
        items: nextItems,
      );
      _recomputeProjectAggregates();
    });
    showToolkitSnackBar(
      context,
      'อัปเดตสเปกวัสดุเฉพาะรายการ ${updatedItem.displayOrderTag(idx + 1)} แล้ว',
    );
  }

  Future<void> _updatePricingItemQty(int idx, List<int> nextRowQtys) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    if (idx < 0 || idx >= _workingProject.items.length) return;
    final oldItem = _workingProject.items[idx];
    final updatedItem = MaterialMutationHelper.updateProjectItemQuantities(
      oldItem,
      nextRowQtys,
    );
    if (updatedItem.id != null) {
      await AppDatabase.instance.updateProjectItemFull(updatedItem);
    }
    if (!mounted || idx < 0 || idx >= _workingProject.items.length) return;
    final nextItems = List<SavedProjectItem>.from(_workingProject.items);
    nextItems[idx] = updatedItem;
    setState(() {
      _workingProject = SavedProject(
        id: _workingProject.id,
        name: _workingProject.name,
        note: _workingProject.note,
        customerName: _workingProject.customerName,
        customerPhone: _workingProject.customerPhone,
        customerAddress: _workingProject.customerAddress,
        customerContactId: _workingProject.customerContactId,
        status: _workingProject.status,
        vatEnabled: _workingProject.vatEnabled,
        costSummaryJson: _workingProject.costSummaryJson,
        createdAt: _workingProject.createdAt,
        updatedAt: DateTime.now(),
        items: nextItems,
      );
      _recomputeProjectAggregates();
    });
  }

  static List<AggregatedHardwareItem> _mergeProjectHardware(
    List<SavedProjectItem> items,
  ) {
    final map = <String, AggregatedHardwareItem>{};
    for (final it in items) {
      for (final h in it.hardware) {
        final key = '${h.code}|${h.name}|${h.unitOrNote}';
        final ex = map[key];
        if (ex == null) {
          map[key] = h;
        } else if (ex.numericQty != null &&
            h.numericQty != null &&
            ex.decimalQty == null &&
            h.decimalQty == null) {
          map[key] = AggregatedHardwareItem(
            code: ex.code,
            name: ex.name,
            numericQty: ex.numericQty! + h.numericQty!,
            unitOrNote: ex.unitOrNote,
          );
        } else if (ex.effectiveQty != null && h.effectiveQty != null) {
          map[key] = AggregatedHardwareItem(
            code: ex.code,
            name: ex.name,
            decimalQty: PricingEngine.round2(ex.effectiveQty! + h.effectiveQty!),
            unitOrNote: ex.unitOrNote,
          );
        } else if (ex.effectiveQty == null && h.effectiveQty != null) {
          map[key] = h;
        }
      }
    }
    return map.values.toList();
  }

  Future<void> _onTapCreateQuotation() async {
    if (_openingQuotation || _latestSummary == null) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _openingQuotation = true);
    try {
      final shop = await AppDatabase.instance.getShopInfo();
      if (!mounted) return;
      if (_isStaffLoggedIn()) {
        showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
        return;
      }
      if (!shop.isConfigured) {
        // Exact Verbatim SnackBar #1 from Toolkit v0.1.7!
        showToolkitSnackBar(context, 'กรุณาบันทึกข้อมูลร้านก่อนออกใบเสนอราคา');
        return;
      }
      final s = _latestSummary;
      if (s == null) return;
      final itemMatCosts =
          _latestItemBreakdowns.length == _workingProject.items.length
              ? _latestItemBreakdowns
                  .map((b) => b.allocatedMaterialCost)
                  .toList()
              : null;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => QuotationBuilderScreen(
            project: _workingProject,
            shopInfo: shop,
            estimatedAluminumCost: s.totalCost,
            itemMaterialCosts: itemMatCosts,
            initialAluminumThickness: s.selectedThickness,
            initialAluminumColor: s.selectedColor,
            initialGlassKey: s.includeGlass ? s.selectedGlassKey : null,
            useItemOwnMaterialSpecs: _useItemOwnSpecs,
            openingAreaSqM: _projectOpeningAreaSqM,
            initialProfitPercent: s.profitPercent,
            initialProfitBaseMode: s.profitBaseMode,
            initialLaborMode: s.laborMode,
            initialLaborRate: s.laborRate,
          ),
        ),
      );
      if (_workingProject.id != null && mounted) {
        final freshAfter =
            await AppDatabase.instance.getProject(_workingProject.id!);
        if (freshAfter != null && mounted) {
          setState(() => _workingProject = freshAfter);
        }
      }
    } finally {
      if (mounted) setState(() => _openingQuotation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(
        context,
        'ทำราคาโปรเจกต์ · ${_workingProject.name}',
      );
    }
    final suggestedPrice = _latestSummary?.suggestedSellingPrice ?? 0.0;
    final totalSets =
        _workingProject.items.fold<int>(0, (s, it) => s + it.totalUnits);
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(title: Text('ทำราคาโปรเจกต์ · ${_workingProject.name}')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final qtyPanelMaxH = (constraints.maxHeight * 0.35).clamp(0.0, 200.0);
          return Column(
            children: [
              // Quick Quantity Adjuster Bar before Quotation (keep fixed slot so
              // Expanded(PricingWorkspaceWidget) NEVER remounts/loses focus when keyboard opens)
              (_workingProject.items.isNotEmpty && !kbOpen)
                  ? Container(
                  key: const ValueKey('proj_pricing_qty_bar'),
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border:
                        Border(bottom: BorderSide(color: ToolkitColors.cardBorder)),
                  ),
                  child: Column(
                    children: [
                      InkWell(
                        key: const ValueKey('proj_pricing_qty_toggle'),
                        onTap: () => setState(() => _showQtyPanel = !_showQtyPanel),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 9),
                          child: Row(
                            children: [
                              const Icon(Icons.layers_outlined,
                                  size: 17, color: ToolkitColors.royalBlue),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'รายการบาน ${_workingProject.items.length} รายการ · รวม $totalSets ชุด (แตะปรับจำนวนชุดก่อนทำใบเสนอราคา)',
                                  style: const TextStyle(
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w700,
                                    color: ToolkitColors.deepNavy,
                                  ),
                                ),
                              ),
                              Icon(
                                _showQtyPanel
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 20,
                                color: ToolkitColors.royalBlue,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showQtyPanel && qtyPanelMaxH >= 48)
                        Container(
                          constraints: BoxConstraints(maxHeight: qtyPanelMaxH),
                      color: ToolkitColors.bgScaffold,
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                        itemCount: _workingProject.items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final it = _workingProject.items[idx];
                          final tag = it.displayOrderTag(idx + 1);
                          return Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '[$tag] ${it.patternTitle} (${it.brandTitle})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _CompactQtyStepper(
                                minusKey: ValueKey('pp_qty_minus_$idx'),
                                valueKey: ValueKey('pp_qty_val_$idx'),
                                plusKey: ValueKey('pp_qty_plus_$idx'),
                                qty: it.totalUnits,
                                onMinus: it.sizeRows.length == 1 &&
                                        it.totalUnits > 1
                                    ? () => _updatePricingItemQty(
                                          idx,
                                          [it.sizeRows.first.qty - 1],
                                        )
                                    : (it.sizeRows.length > 1
                                        ? () async {
                                            final res = await showDialog<
                                                List<int>>(
                                              context: context,
                                              builder: (_) =>
                                                  _ProjectItemQtyDialog(
                                                      item: it),
                                            );
                                            if (!mounted) return;
                                            if (res != null) {
                                              await _updatePricingItemQty(
                                                  idx, res);
                                            }
                                          }
                                        : null),
                                onPlus: it.sizeRows.length == 1
                                    ? () => _updatePricingItemQty(
                                          idx,
                                          [it.sizeRows.first.qty + 1],
                                        )
                                    : () async {
                                        final res =
                                            await showDialog<List<int>>(
                                          context: context,
                                          builder: (_) =>
                                              _ProjectItemQtyDialog(item: it),
                                        );
                                        if (!mounted) return;
                                        if (res != null) {
                                          await _updatePricingItemQty(idx, res);
                                        }
                                      },
                                onTapNumber: () async {
                                  final res = await showDialog<List<int>>(
                                    context: context,
                                    builder: (_) =>
                                        _ProjectItemQtyDialog(item: it),
                                  );
                                  if (!mounted) return;
                                  if (res != null) {
                                    await _updatePricingItemQty(idx, res);
                                  }
                                },
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            )
                  : const SizedBox.shrink(key: ValueKey('proj_pricing_qty_hidden')),
          Expanded(
            key: const ValueKey('proj_pricing_workspace_expanded'),
            child: PricingWorkspaceWidget(
              key: ValueKey('proj_pricing_workspace_${_workingProject.id ?? 'local'}'),
              barGroups: _packedGroups,
              glasses: _projectGlasses,
              openingAreaSqM: _projectOpeningAreaSqM,
              fallbackOpeningAreaSqM: _projectOpeningAreaSqM * 0.88,
              hardware: _projectHardware,
              projectItems: _workingProject.items,
              projectId: _workingProject.id,
              onUpdateProjectItemSpec: _updatePricingItemSpec,
              onUseItemOwnSpecsChanged: (v) {
                _useItemOwnSpecs = v;
              },
              onProjectItemBreakdownsChanged: (b) {
                _latestItemBreakdowns = b;
              },
              onSummaryChanged: (s) {
                final prev = _latestSummary;
                final changed = prev == null ||
                    (prev.totalCost - s.totalCost).abs() > 0.005 ||
                    (prev.suggestedSellingPrice - s.suggestedSellingPrice)
                            .abs() >
                        0.005 ||
                    (prev.profitPercent - s.profitPercent).abs() > 0.005 ||
                    (prev.laborRate - s.laborRate).abs() > 0.005 ||
                    prev.laborMode != s.laborMode ||
                    prev.profitBaseMode != s.profitBaseMode ||
                    prev.selectedThickness != s.selectedThickness ||
                    prev.selectedColor != s.selectedColor ||
                    prev.selectedGlassKey != s.selectedGlassKey ||
                    prev.includeGlass != s.includeGlass;
                if (changed) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      setState(() => _latestSummary = s);
                    }
                  });
                }
              },
            ),
          ),
          (!kbOpen)
              ? Container(
            key: const ValueKey('proj_pricing_cta_bar'),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: ToolkitColors.cardBorder)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ToolkitColors.deepNavy,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: (_latestSummary == null || _openingQuotation)
                      ? null
                      : _onTapCreateQuotation,
                  icon: const Icon(Icons.description_outlined),
                  label: Text(
                    _latestSummary == null
                        ? 'กำลังคำนวณต้นทุน...'
                        : (suggestedPrice > 0
                            ? 'สร้างใบเสนอราคา · ฿${_moneyFmt.format(suggestedPrice)}'
                            : 'สร้างใบเสนอราคา'),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          )
              : const SizedBox.shrink(key: ValueKey('proj_pricing_cta_hidden')),
        ],
      );
        },
      ),
    );
  }
}

// =============================================================================
// Quotation Builder Screen (All Verbatim Validations + Itemized & Lump Sum)
// =============================================================================
class _EditableQtLine {
  final SavedProjectItem? sourceItem;
  final String? patternId;
  final String? imageAssetPath;
  final TextEditingController labelCtrl;
  final TextEditingController subtitleCtrl;
  final String sizeText;
  final TextEditingController qtyCtrl;
  final TextEditingController unitPriceCtrl;
  final double baseMaterialCost;
  final double baseAreaSqM;
  final int initialQty;
  bool confirmed;
  bool editingSpec;
  bool userCustomizedSubtitle;
  bool userEditedPrice;

  _EditableQtLine({
    this.sourceItem,
    this.patternId,
    this.imageAssetPath,
    required String label,
    required String subtitle,
    required this.sizeText,
    required int qty,
    required double suggestedUnitPrice,
    this.baseMaterialCost = 0.0,
    double? baseAreaSqM,
    bool initialConfirmed = true,
    bool initialCustomizedSubtitle = false,
    bool initialEditedPrice = false,
  })  : baseAreaSqM = baseAreaSqM ?? (sourceItem?.totalOpeningAreaSqM ?? 0.0),
        initialQty = qty.clamp(1, 9999),
        labelCtrl = TextEditingController(text: label),
        subtitleCtrl = TextEditingController(text: subtitle),
        qtyCtrl = TextEditingController(text: qty.clamp(1, 9999).toString()),
        unitPriceCtrl = TextEditingController(
            text: suggestedUnitPrice.toStringAsFixed(2)),
        confirmed = initialConfirmed,
        editingSpec = false,
        userCustomizedSubtitle = initialCustomizedSubtitle,
        userEditedPrice = initialEditedPrice;

  String get label => labelCtrl.text.trim();
  String get subtitle => subtitleCtrl.text.trim();
  int get qty => (int.tryParse(qtyCtrl.text.trim()) ?? 1).clamp(1, 9999);
  double get unitPrice {
    final raw = double.tryParse(unitPriceCtrl.text.trim()) ?? 0.0;
    if (!raw.isFinite || raw < 0.0) return 0.0;
    return raw > 1e12 ? 1e12 : raw;
  }
  double get lineTotal => PricingEngine.round2(unitPrice * qty);

  double get effectiveMaterialCost {
    if (baseMaterialCost <= 0) return 0.0;
    final orig = initialQty > 0 ? initialQty : 1;
    return PricingEngine.round2((baseMaterialCost / orig) * qty);
  }

  double get effectiveAreaSqM {
    if (baseAreaSqM <= 0) return 0.0;
    final orig = initialQty > 0 ? initialQty : 1;
    return (baseAreaSqM / orig) * qty;
  }

  void setQty(int next) {
    qtyCtrl.text = next.clamp(1, 9999).toString();
  }

  void dispose() {
    labelCtrl.dispose();
    subtitleCtrl.dispose();
    qtyCtrl.dispose();
    unitPriceCtrl.dispose();
  }
}

class QuotationBuilderScreen extends StatefulWidget {
  final SavedProject project;
  final ShopInfo shopInfo;
  final double estimatedAluminumCost;
  final List<double>? itemMaterialCosts;
  final String? initialAluminumThickness;
  final String? initialAluminumColor;
  final String? initialGlassKey;
  final bool useItemOwnMaterialSpecs;
  final double? openingAreaSqM;
  final double? initialProfitPercent;
  final ProfitBaseMode? initialProfitBaseMode;
  final LaborCostMode? initialLaborMode;
  final double? initialLaborRate;
  final SavedQuotation? editingQuotation;
  final SavedQuotation? duplicateFromQuotation;

  const QuotationBuilderScreen({
    super.key,
    required this.project,
    required this.shopInfo,
    required this.estimatedAluminumCost,
    this.itemMaterialCosts,
    this.initialAluminumThickness,
    this.initialAluminumColor,
    this.initialGlassKey,
    this.useItemOwnMaterialSpecs = true,
    this.openingAreaSqM,
    this.initialProfitPercent,
    this.initialProfitBaseMode,
    this.initialLaborMode,
    this.initialLaborRate,
    this.editingQuotation,
    this.duplicateFromQuotation,
  });

  @override
  State<QuotationBuilderScreen> createState() => _QuotationBuilderScreenState();
}

class _QuotationBuilderScreenState extends State<QuotationBuilderScreen> {
  late SavedProject _workingProject;
  String? _mode; // Defaults to ITEMIZED so every selectable control starts ready
  bool _includeImages = true;
  late final TextEditingController _docTitleCtrl;
  late final TextEditingController _qtNumCtrl;
  late final TextEditingController _issueDateCtrl;
  late final TextEditingController _validUntilCtrl;
  late final TextEditingController _custNameCtrl;
  String _custEntityType = 'CORPORATE';
  late final TextEditingController _custTaxIdCtrl;
  late final TextEditingController _custBranchCtrl;
  late final TextEditingController _custAddrCtrl;
  late final TextEditingController _custPostalCtrl;
  late final TextEditingController _custPersonCtrl;
  late final TextEditingController _custContactCtrl;
  late final TextEditingController _custEmailCtrl;
  bool _lookingUpTaxId = false;
  late final TextEditingController _projNameCtrl;
  late final TextEditingController _projLocCtrl;
  final Set<String> _userEditedDocFields = {};
  bool _hydratingCustomerDraft = false;
  Timer? _customerDraftDebounce;
  late final TextEditingController _lumpSumCtrl;
  late final TextEditingController _discountCtrl;
  bool _discountIsPercent = false;
  bool _vatEnabled = false;
  late final TextEditingController _payTermsCtrl;
  late final TextEditingController _leadTimeCtrl;
  late final TextEditingController _warrantyCtrl;
  late final TextEditingController _remarksCtrl;

  // Live Profit % & Labor Cost Controls
  late double _effectiveMaterialCost;
  Map<String, CustomPriceOverride> _customOverrides = const {};
  Map<String, CustomMaterialRateOverride> _materialOverrides = const {};
  late double _openingAreaSqM;
  late double _profitPct;
  late ProfitBaseMode _profitBaseMode;
  late LaborCostMode _laborMode;
  late double _laborRate;
  late final TextEditingController _profitCtrl;
  late final TextEditingController _laborCtrl;
  bool _lumpSumManuallyEdited = false;

  // Global Quotation Material Spec Controls (default 'ตามรายการ' when items carry own specs!)
  late String _globalAluThick;
  late String _globalAluColor;
  String _globalGlassType = 'ตามรายการ';
  String _globalGlassThick = 'ตามรายการ';
  final TextEditingController _customGlassNoteCtrl = TextEditingController();

  final List<_EditableQtLine> _lines = [];
  bool _syncingFromProject = false;
  bool _previewBusy = false;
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

  static String _fmtNumInput(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) {
      return v.round().toString();
    }
    return v.toStringAsFixed(2);
  }

  double get _scaledMaterialCost {
    if (_lines.isEmpty || _effectiveMaterialCost <= 0) {
      return _effectiveMaterialCost;
    }
    final qtyChanged = _lines.any((l) => l.qty != l.initialQty);
    if (!qtyChanged) return _effectiveMaterialCost;
    final sumBase = _lines.fold<double>(0.0, (s, l) => s + l.baseMaterialCost);
    if (sumBase > 0) {
      final sumScaled =
          _lines.fold<double>(0.0, (s, l) => s + l.effectiveMaterialCost);
      return PricingEngine.round2(
        _effectiveMaterialCost * (sumScaled / sumBase),
      );
    }
    final origQtySum = _lines.fold<int>(0, (s, l) => s + l.initialQty);
    final curQtySum = _lines.fold<int>(0, (s, l) => s + l.qty);
    if (origQtySum > 0 && curQtySum > 0) {
      return PricingEngine.round2(
        _effectiveMaterialCost * (curQtySum / origQtySum),
      );
    }
    return _effectiveMaterialCost;
  }

  double get _scaledOpeningAreaSqM {
    if (_lines.isEmpty || _openingAreaSqM <= 0) {
      return _openingAreaSqM;
    }
    final qtyChanged = _lines.any((l) => l.qty != l.initialQty);
    if (!qtyChanged) return _openingAreaSqM;
    final sumBaseArea = _lines.fold<double>(
      0.0,
      (s, l) => s + l.baseAreaSqM,
    );
    if (sumBaseArea > 0) {
      final sumScaledArea =
          _lines.fold<double>(0.0, (s, l) => s + l.effectiveAreaSqM);
      return _openingAreaSqM * (sumScaledArea / sumBaseArea);
    }
    final origQtySum = _lines.fold<int>(0, (s, l) => s + l.initialQty);
    final curQtySum = _lines.fold<int>(0, (s, l) => s + l.qty);
    if (origQtySum > 0 && curQtySum > 0) {
      return _openingAreaSqM * (curQtySum / origQtySum);
    }
    return _openingAreaSqM;
  }

  SellingPriceBreakdown get _breakdown => PricingEngine.computeSellingBreakdown(
        materialCost: _scaledMaterialCost,
        openingAreaSqM: _scaledOpeningAreaSqM,
        laborMode: _laborMode,
        laborRate: _laborRate,
        profitPercent: _profitPct,
        profitBaseMode: _profitBaseMode,
      );

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _workingProject = widget.project;
    _effectiveMaterialCost = widget.estimatedAluminumCost;
    final edit = widget.editingQuotation ?? widget.duplicateFromQuotation;
    final isEditingExisting = widget.editingQuotation != null;
    final now = DateTime.now();
    final rand6 = (100000 + Random().nextInt(900000)).toString();

    _mode = edit?.mode ?? 'ITEMIZED';
    _includeImages = edit != null
        ? edit.lines.any((l) => (l.imageAssetPath ?? '').trim().isNotEmpty)
        : true;
    _docTitleCtrl = TextEditingController(
      text: edit != null
          ? edit.docTitle
          : (widget.shopInfo.defaultDocTitle.isEmpty
              ? 'ใบเสนอราคา'
              : widget.shopInfo.defaultDocTitle),
    );
    _qtNumCtrl = TextEditingController(
      text: isEditingExisting
          ? widget.editingQuotation!.qtNumber
          : 'QT-${DateFormat('yyyyMMdd').format(now)}-$rand6',
    );
    _issueDateCtrl = TextEditingController(
      text: isEditingExisting
          ? widget.editingQuotation!.issueDate
          : DateFormat('dd/MM/yyyy').format(now),
    );
    _validUntilCtrl = TextEditingController(
      text: isEditingExisting
          ? widget.editingQuotation!.validUntil
          : DateFormat('dd/MM/yyyy')
              .format(now.add(const Duration(days: 30))),
    );
    final initProjCustName = _workingProject.customerName.trim();
    _custEntityType = (edit != null && edit.customerEntityType.trim().isNotEmpty)
        ? edit.customerEntityType.trim()
        : 'CORPORATE';
    _custNameCtrl = TextEditingController(
      text: edit?.customerName ??
          (initProjCustName.isNotEmpty ? initProjCustName : _workingProject.name),
    );
    _custTaxIdCtrl = TextEditingController(text: edit?.customerTaxId ?? '');
    _custBranchCtrl = TextEditingController(
      text: (edit != null && edit.customerBranch.trim().isNotEmpty)
          ? edit.customerBranch.trim()
          : 'สำนักงานใหญ่',
    );
    _custAddrCtrl = TextEditingController(
      text: edit?.customerAddress ?? _workingProject.customerAddress,
    );
    _custPostalCtrl =
        TextEditingController(text: edit?.customerPostalCode ?? '');
    _custPersonCtrl =
        TextEditingController(text: edit?.customerContactPerson ?? '');
    _custContactCtrl = TextEditingController(
      text: edit?.customerContact ?? _workingProject.customerPhone,
    );
    _custEmailCtrl = TextEditingController(text: edit?.customerEmail ?? '');
    _projNameCtrl =
        TextEditingController(text: edit?.projectName ?? _workingProject.name);
    _projLocCtrl = TextEditingController(text: edit?.projectLocation ?? '');
    _attachCustomerDraftListeners();
    _discountCtrl = TextEditingController(
      text: edit != null ? _fmtNumInput(edit.discount) : '0',
    );
    _vatEnabled = edit?.vatEnabled ?? false;
    _payTermsCtrl = TextEditingController(
      text: edit != null
          ? edit.paymentTerms
          : ShopSelectionDefaults.defaultQuotationPaymentTerms,
    );
    _leadTimeCtrl = TextEditingController(
      text: edit != null
          ? edit.leadTime
          : ShopSelectionDefaults.defaultQuotationLeadTime,
    );
    _warrantyCtrl = TextEditingController(
      text: edit != null
          ? edit.warranty
          : ShopSelectionDefaults.defaultQuotationWarranty,
    );
    _remarksCtrl = TextEditingController(
      text: edit != null
          ? edit.remarks
          : ShopSelectionDefaults.defaultQuotationRemarks,
    );

    _openingAreaSqM =
        widget.openingAreaSqM ?? _workingProject.totalOpeningAreaSqM;
    _profitPct = (widget.initialProfitPercent ?? 20.0).clamp(0.0, 200.0);
    _profitBaseMode =
        widget.initialProfitBaseMode ?? ProfitBaseMode.materialOnly;
    _laborMode = widget.initialLaborMode ?? LaborCostMode.perSqM;
    _laborRate = (widget.initialLaborRate ?? 0.0).clamp(0.0, 10000000.0);
    _profitCtrl = TextEditingController(text: _fmtNumInput(_profitPct));
    _laborCtrl = TextEditingController(text: _fmtNumInput(_laborRate));

    // Preserve each item's own saved material specs when present so items never
    // overwrite each other; fall back to project-level initial specs for legacy items.
    final hasAnyItemOwnSpec = _workingProject.items.any((it) {
      final o = it.selectedOptions;
      final c = (o['pricing_alu_color'] ?? o['spec_alu_color'] ?? '').trim();
      final g = (o['pricing_glass_key'] ?? o['spec_glass_type'] ?? '').trim();
      return (c.isNotEmpty && c != 'ไม่ระบุ' && c != 'ตามรายการ') ||
          (g.isNotEmpty && g != 'ไม่ระบุ' && g != 'ตามรายการ');
    });

    if (widget.useItemOwnMaterialSpecs && hasAnyItemOwnSpec) {
      _globalAluThick = 'ตามรายการ';
      _globalAluColor = 'ตามรายการ';
      _globalGlassType = 'ตามรายการ';
      _globalGlassThick = 'ตามรายการ';
    } else {
      final initThick = widget.initialAluminumThickness?.trim() ?? '';
      _globalAluThick =
          QuotationSpecFormatter.aluminumThicknessChoices.contains(initThick)
              ? initThick
              : 'ตามรายการ';
      final firstBrand = _workingProject.items.isNotEmpty
          ? _workingProject.items.first.priceBrandKey
          : null;
      _globalAluColor = QuotationSpecFormatter.normalizePricingColorForQuotation(
        widget.initialAluminumColor,
        brandKey: firstBrand,
      );
      if ((widget.initialGlassKey ?? '').trim().isNotEmpty) {
        final parsedGlass =
            QuotationSpecFormatter.parseGlassRateKey(widget.initialGlassKey);
        if (parsedGlass.glassType != 'ไม่ระบุ') {
          _globalGlassType = parsedGlass.glassType;
        }
        if (parsedGlass.glassThickness != 'ไม่ระบุ') {
          _globalGlassThick = parsedGlass.glassThickness;
        }
      }
    }

    if (edit != null) {
      final editItemMatCosts = _resolveItemMaterialCosts(
        _workingProject,
        isInit: true,
      );
      final usedProjIndices = <int>{};
      final matchedIndices = List<int>.filled(edit.lines.length, -1);

      // Pass 1: exact (patternId, sizeText) matches (or exact sizeText for legacy lines)
      for (int i = 0; i < edit.lines.length; i++) {
        final e = edit.lines[i];
        final savedPatId = (e.patternId ?? '').trim();
        for (int j = 0; j < _workingProject.items.length; j++) {
          if (usedProjIndices.contains(j)) continue;
          final candidate = _workingProject.items[j];
          final sameSize =
              QuotationSpecFormatter.formatQuotationSize(candidate) ==
                  e.sizeText;
          if (!sameSize) continue;
          if (savedPatId.isEmpty || candidate.patternId == savedPatId) {
            matchedIndices[i] = j;
            usedProjIndices.add(j);
            break;
          }
        }
      }

      // Pass 2: relaxed fallback for remaining lines without stealing Pass 1 exact matches
      for (int i = 0; i < edit.lines.length; i++) {
        if (matchedIndices[i] >= 0) continue;
        final e = edit.lines[i];
        final savedPatId = (e.patternId ?? '').trim();
        if (savedPatId.isNotEmpty) {
          for (int j = 0; j < _workingProject.items.length; j++) {
            if (usedProjIndices.contains(j)) continue;
            if (_workingProject.items[j].patternId == savedPatId) {
              matchedIndices[i] = j;
              usedProjIndices.add(j);
              break;
            }
          }
        } else if (i < _workingProject.items.length &&
            !usedProjIndices.contains(i)) {
          matchedIndices[i] = i;
          usedProjIndices.add(i);
        }
      }

      bool anyMatched = false;
      double sumMatchedScaledMat = 0.0;
      double sumMatchedScaledArea = 0.0;

      for (int i = 0; i < edit.lines.length; i++) {
        final e = edit.lines[i];
        final matchedIdx = matchedIndices[i];
        SavedProjectItem? matchedSrc;
        if (matchedIdx >= 0) {
          matchedSrc = _workingProject.items[matchedIdx];
          anyMatched = true;
        }

        final patId = e.patternId ?? matchedSrc?.patternId;
        final imgPath = e.imageAssetPath ??
            (patId != null
                ? AluproImageRegistry.instance.resolvePatternAsset(patId)
                : null);

        final rawMat = (matchedIdx >= 0 && matchedIdx < editItemMatCosts.length)
            ? editItemMatCosts[matchedIdx]
            : 0.0;
        double lineMat = 0.0;
        double lineArea = 0.0;
        if (matchedSrc != null) {
          final srcUnits = matchedSrc.totalUnits > 0 ? matchedSrc.totalUnits : 1;
          if (rawMat > 0) {
            lineMat = e.qty == srcUnits
                ? rawMat
                : PricingEngine.round2((rawMat / srcUnits) * e.qty);
          }
          if (matchedSrc.totalOpeningAreaSqM > 0) {
            lineArea = e.qty == srcUnits
                ? matchedSrc.totalOpeningAreaSqM
                : (matchedSrc.totalOpeningAreaSqM / srcUnits) * e.qty;
          }
          sumMatchedScaledMat += lineMat;
          sumMatchedScaledArea += lineArea;
        }

        final expectedDefaultSub = matchedSrc != null
            ? QuotationSpecFormatter.buildItemSpecSubtitle(
                item: matchedSrc,
                globalAluThickness: _globalAluThick,
                globalAluColor: _globalAluColor,
                globalGlassType: _globalGlassType,
                globalGlassThickness: _globalGlassThick,
                customGlassNote: _customGlassNoteCtrl.text,
              )
            : '';
        final isSubtitleCustomized =
            matchedSrc == null || e.subtitle.trim() != expectedDefaultSub.trim();

        _lines.add(
          _EditableQtLine(
            sourceItem: matchedSrc,
            patternId: patId,
            imageAssetPath: imgPath,
            label: e.label,
            subtitle: e.subtitle,
            sizeText: e.sizeText,
            qty: e.qty,
            suggestedUnitPrice: e.unitPrice,
            baseMaterialCost: lineMat,
            baseAreaSqM: lineArea,
            initialConfirmed: true,
            initialCustomizedSubtitle: isSubtitleCustomized,
            initialEditedPrice: true,
          ),
        );
      }

      if (anyMatched) {
        _effectiveMaterialCost = PricingEngine.round2(sumMatchedScaledMat);
        _openingAreaSqM = sumMatchedScaledArea;
      } else {
        _effectiveMaterialCost = 0.0;
        _openingAreaSqM = 0.0;
      }
      _lumpSumCtrl =
          TextEditingController(text: edit.lumpSumPrice.toStringAsFixed(2));
      _lumpSumManuallyEdited = true;
      return;
    }

    _populateLinesFromProject(_workingProject, isInit: true);
    _loadShopQuotationDefaults();
    _loadSavedProjectCustomerInfo();
  }

  void _attachCustomerDraftListeners() {
    void bind(TextEditingController ctrl, String fieldKey) {
      ctrl.addListener(() {
        if (_hydratingCustomerDraft) return;
        _userEditedDocFields.add(fieldKey);
        _scheduleCustomerDraftSave();
      });
    }

    bind(_docTitleCtrl, 'docTitle');
    bind(_custNameCtrl, 'customerName');
    bind(_custTaxIdCtrl, 'customerTaxId');
    bind(_custBranchCtrl, 'customerBranch');
    bind(_custAddrCtrl, 'customerAddress');
    bind(_custPostalCtrl, 'customerPostalCode');
    bind(_custPersonCtrl, 'customerContactPerson');
    bind(_custContactCtrl, 'customerContact');
    bind(_custEmailCtrl, 'customerEmail');
    bind(_projNameCtrl, 'projectName');
    bind(_projLocCtrl, 'projectLocation');
  }

  void _scheduleCustomerDraftSave() {
    if (_workingProject.id == null || _isStaffLoggedIn()) return;
    _customerDraftDebounce?.cancel();
    _customerDraftDebounce = Timer(const Duration(milliseconds: 250), () {
      _persistCustomerDraftNow();
    });
  }

  ProjectQuotationCustomerDraft _buildCurrentCustomerDraft() =>
      ProjectQuotationCustomerDraft(
        docTitle: _docTitleCtrl.text.trim(),
        customerName: _custNameCtrl.text.trim(),
        customerEntityType: _custEntityType,
        customerTaxId: _custTaxIdCtrl.text.trim(),
        customerBranch: _custEntityType == 'INDIVIDUAL'
            ? ''
            : _custBranchCtrl.text.trim(),
        customerAddress: _custAddrCtrl.text.trim(),
        customerPostalCode: _custPostalCtrl.text.trim(),
        customerContactPerson: _custPersonCtrl.text.trim(),
        customerContact: _custContactCtrl.text.trim(),
        customerEmail: _custEmailCtrl.text.trim(),
        projectName: _projNameCtrl.text.trim(),
        projectLocation: _projLocCtrl.text.trim(),
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );

  Future<void> _persistCustomerDraftNow({bool recordHistory = false}) async {
    final pid = _workingProject.id;
    if (pid == null || _isStaffLoggedIn()) return;
    _customerDraftDebounce?.cancel();
    _customerDraftDebounce = null;
    try {
      await AppDatabase.instance.saveProjectQuotationCustomerDraft(
        pid,
        _buildCurrentCustomerDraft(),
        syncProjectCustomerColumns: true,
        recordGlobalHistory: recordHistory,
      );
    } catch (_) {}
  }

  Future<void> _loadSavedProjectCustomerInfo() async {
    if (widget.editingQuotation != null) return;
    final pid = _workingProject.id;
    if (pid == null) return;
    try {
      final draft =
          await AppDatabase.instance.getProjectQuotationCustomerDraft(pid);
      final savedQts =
          await AppDatabase.instance.listQuotationsForProject(pid);
      final latestQt = savedQts.isNotEmpty ? savedQts.first : null;
      final freshProj = await AppDatabase.instance.getProject(pid);
      if (!mounted) return;

      String pickFirstNonEmpty(List<String?> candidates) {
        for (final c in candidates) {
          final v = c?.trim() ?? '';
          if (v.isNotEmpty) return v;
        }
        return '';
      }

      final baseProjTitle = (freshProj?.name ?? _workingProject.name).trim();
      String pickCustomerName() {
        for (final raw in [
          draft?.customerName,
          latestQt?.customerName,
          freshProj?.customerName,
        ]) {
          final v = raw?.trim() ?? '';
          if (v.isNotEmpty && v != baseProjTitle) return v;
        }
        return pickFirstNonEmpty([
          draft?.customerName,
          latestQt?.customerName,
          freshProj?.customerName,
          baseProjTitle,
        ]);
      }

      final nextDocTitle = pickFirstNonEmpty([
        draft?.docTitle,
        latestQt?.docTitle,
      ]);
      final nextEntityType = pickFirstNonEmpty([
        draft?.customerEntityType,
        latestQt?.customerEntityType,
      ]);
      final nextCustName = pickCustomerName();
      final nextCustTax = pickFirstNonEmpty([
        draft?.customerTaxId,
        latestQt?.customerTaxId,
      ]);
      final nextCustBranch = pickFirstNonEmpty([
        draft?.customerBranch,
        latestQt?.customerBranch,
      ]);
      final nextCustAddr = pickFirstNonEmpty([
        draft?.customerAddress,
        latestQt?.customerAddress,
        freshProj?.customerAddress,
      ]);
      final nextCustPostal = pickFirstNonEmpty([
        draft?.customerPostalCode,
        latestQt?.customerPostalCode,
      ]);
      final nextCustPerson = pickFirstNonEmpty([
        draft?.customerContactPerson,
        latestQt?.customerContactPerson,
      ]);
      final nextCustContact = pickFirstNonEmpty([
        draft?.customerContact,
        latestQt?.customerContact,
        freshProj?.customerPhone,
      ]);
      final nextCustEmail = pickFirstNonEmpty([
        draft?.customerEmail,
        latestQt?.customerEmail,
      ]);
      final nextProjName = pickFirstNonEmpty([
        draft?.projectName,
        latestQt?.projectName,
        baseProjTitle,
      ]);
      final nextProjLoc = pickFirstNonEmpty([
        draft?.projectLocation,
        latestQt?.projectLocation,
      ]);

      _hydratingCustomerDraft = true;
      try {
        setState(() {
          if (freshProj != null) {
            _workingProject = freshProj;
          }
          if (!_userEditedDocFields.contains('docTitle') &&
              nextDocTitle.isNotEmpty) {
            _docTitleCtrl.text = nextDocTitle;
          }
          if (!_userEditedDocFields.contains('customerEntityType') &&
              nextEntityType.isNotEmpty) {
            _custEntityType = nextEntityType;
          }
          if (!_userEditedDocFields.contains('customerName') &&
              nextCustName.isNotEmpty) {
            _custNameCtrl.text = nextCustName;
          }
          if (!_userEditedDocFields.contains('customerTaxId') &&
              nextCustTax.isNotEmpty) {
            _custTaxIdCtrl.text = nextCustTax;
          }
          if (!_userEditedDocFields.contains('customerBranch') &&
              nextCustBranch.isNotEmpty) {
            _custBranchCtrl.text = nextCustBranch;
          }
          if (!_userEditedDocFields.contains('customerAddress') &&
              nextCustAddr.isNotEmpty) {
            _custAddrCtrl.text = nextCustAddr;
          }
          if (!_userEditedDocFields.contains('customerPostalCode') &&
              nextCustPostal.isNotEmpty) {
            _custPostalCtrl.text = nextCustPostal;
          }
          if (!_userEditedDocFields.contains('customerContactPerson') &&
              nextCustPerson.isNotEmpty) {
            _custPersonCtrl.text = nextCustPerson;
          }
          if (!_userEditedDocFields.contains('customerContact') &&
              nextCustContact.isNotEmpty) {
            _custContactCtrl.text = nextCustContact;
          }
          if (!_userEditedDocFields.contains('customerEmail') &&
              nextCustEmail.isNotEmpty) {
            _custEmailCtrl.text = nextCustEmail;
          }
          if (!_userEditedDocFields.contains('projectName') &&
              nextProjName.isNotEmpty) {
            _projNameCtrl.text = nextProjName;
          }
          if (!_userEditedDocFields.contains('projectLocation') &&
              nextProjLoc.isNotEmpty) {
            _projLocCtrl.text = nextProjLoc;
          }
        });
      } finally {
        _hydratingCustomerDraft = false;
      }
    } catch (_) {}
  }

  Future<void> _openCustomerHistoryPicker() async {
    if (_isStaffLoggedIn()) return;
    final history = await AppDatabase.instance.listSavedCustomerHistory();
    if (!mounted) return;
    if (history.isEmpty) {
      showToolkitSnackBar(
        context,
        'ยังไม่มีประวัติลูกค้าเดิม — เมื่อกรอกและบันทึกใบเสนอราคา ระบบจะจำไว้ให้เลือกอัตโนมัติครับ',
      );
      return;
    }
    final picked = await showModalBottomSheet<SavedCustomerHistoryEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CustomerHistoryPickerSheet(entries: history),
    );
    if (picked == null || !mounted) return;

    _hydratingCustomerDraft = true;
    try {
      setState(() {
        if (picked.customerEntityType.isNotEmpty) {
          _custEntityType = picked.customerEntityType;
        } else if (picked.customerTaxId.isNotEmpty ||
            ThaiCustomerHeaderFormatter.isLikelyCorporateName(
              picked.customerName,
            )) {
          _custEntityType = 'CORPORATE';
        }
        _custNameCtrl.text = picked.customerName;
        _custTaxIdCtrl.text = picked.customerTaxId;
        if (picked.customerBranch.isNotEmpty) {
          _custBranchCtrl.text = picked.customerBranch;
        }
        _custAddrCtrl.text = picked.customerAddress;
        _custPostalCtrl.text = picked.customerPostalCode;
        _custPersonCtrl.text = picked.customerContactPerson;
        _custContactCtrl.text = picked.customerContact;
        _custEmailCtrl.text = picked.customerEmail;
        if (picked.projectLocation.trim().isNotEmpty &&
            _projLocCtrl.text.trim().isEmpty) {
          _projLocCtrl.text = picked.projectLocation.trim();
        }
        _userEditedDocFields.addAll([
          'customerEntityType',
          'customerName',
          'customerTaxId',
          'customerBranch',
          'customerAddress',
          'customerPostalCode',
          'customerContactPerson',
          'customerContact',
          'customerEmail',
          if (picked.projectLocation.trim().isNotEmpty) 'projectLocation',
        ]);
      });
    } finally {
      _hydratingCustomerDraft = false;
    }
    await _persistCustomerDraftNow(recordHistory: true);
    if (mounted) {
      showToolkitSnackBar(
        context,
        'ดึงข้อมูลลูกค้า "${picked.customerName}" เรียบร้อยแล้ว',
      );
    }
  }

  Future<void> _lookupCustomerByTaxId() async {
    if (_lookingUpTaxId || _isStaffLoggedIn()) return;
    final raw = _custTaxIdCtrl.text.trim();
    final clean = ThaiTaxLookupService.sanitizeTaxId(raw);
    if (!ThaiTaxLookupService.isValid13DigitTaxId(clean)) {
      showToolkitSnackBar(
        context,
        'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลักก่อนกดค้นหา',
      );
      return;
    }

    setState(() => _lookingUpTaxId = true);
    try {
      final res = await ThaiTaxLookupService.instance.lookupByTaxId(clean);
      if (!mounted) return;
      if (!res.ok || res.profile == null) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      final p = res.profile!;
      _hydratingCustomerDraft = true;
      try {
        setState(() {
          _custEntityType = 'CORPORATE';
          _custTaxIdCtrl.text = p.taxId;
          _custNameCtrl.text = p.companyName;
          _custBranchCtrl.text =
              p.branchName.isNotEmpty ? p.branchName : 'สำนักงานใหญ่';
          _custAddrCtrl.text = p.streetAddress;
          _custPostalCtrl.text = p.postalCode;
          if (p.contactPerson.isNotEmpty &&
              _custPersonCtrl.text.trim().isEmpty) {
            _custPersonCtrl.text = p.contactPerson;
          }
          if (p.phone.isNotEmpty && _custContactCtrl.text.trim().isEmpty) {
            _custContactCtrl.text = p.phone;
          }
          if (p.email.isNotEmpty && _custEmailCtrl.text.trim().isEmpty) {
            _custEmailCtrl.text = p.email;
          }
          _userEditedDocFields.addAll([
            'customerEntityType',
            'customerName',
            'customerTaxId',
            'customerBranch',
            'customerAddress',
            'customerPostalCode',
          ]);
        });
      } finally {
        _hydratingCustomerDraft = false;
      }

      await _persistCustomerDraftNow(recordHistory: true);
      if (mounted) {
        showToolkitSnackBar(context, res.message);
      }
    } finally {
      if (mounted) setState(() => _lookingUpTaxId = false);
    }
  }

  Future<void> _loadShopQuotationDefaults() async {
    if (widget.editingQuotation != null) return;
    final defs = await AppDatabase.instance.getShopSelectionDefaults();
    if (!mounted) return;
    setState(() {
      if (defs.qtMode == 'ITEMIZED' || defs.qtMode == 'LUMP_SUM') {
        _mode = defs.qtMode!;
      }
      if (defs.qtIncludeImages != null) {
        _includeImages = defs.qtIncludeImages!;
      }
      if (defs.qtVatEnabled != null) {
        _vatEnabled = defs.qtVatEnabled!;
      }
      _payTermsCtrl.text =
          ShopSelectionDefaults.resolveEffectivePaymentTerms(defs.qtPaymentTerms);
      _leadTimeCtrl.text =
          ShopSelectionDefaults.resolveEffectiveLeadTime(defs.qtLeadTime);
      _warrantyCtrl.text =
          ShopSelectionDefaults.resolveEffectiveWarranty(defs.qtWarranty);
      _remarksCtrl.text =
          ShopSelectionDefaults.resolveEffectiveRemarks(defs.qtRemarks);
    });
  }

  Future<void> _saveQuotationDefaultsAsShopDefault() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final cur = await AppDatabase.instance.getShopSelectionDefaults();
    await AppDatabase.instance.saveShopSelectionDefaults(
      cur.copyWith(
        qtMode: _mode,
        qtIncludeImages: _includeImages,
        qtVatEnabled: _vatEnabled,
        qtPaymentTerms: _payTermsCtrl.text.trim(),
        qtLeadTime: _leadTimeCtrl.text.trim(),
        qtWarranty: _warrantyCtrl.text.trim(),
        qtRemarks: _remarksCtrl.text.trim(),
      ),
    );
    if (!mounted) return;
    showToolkitSnackBar(
      context,
      'ล็อกเงื่อนไขและหมายเหตุชุดนี้เป็นข้อความตัวอย่างตั้งต้นของร้านแล้ว',
    );
  }

  void _resetTermsToStandardTemplate() {
    setState(() {
      _payTermsCtrl.text = ShopSelectionDefaults.defaultQuotationPaymentTerms;
      _leadTimeCtrl.text = ShopSelectionDefaults.defaultQuotationLeadTime;
      _warrantyCtrl.text = ShopSelectionDefaults.defaultQuotationWarranty;
      _remarksCtrl.text = ShopSelectionDefaults.defaultQuotationRemarks;
    });
    showToolkitSnackBar(context, 'คืนค่าข้อความตัวอย่างมาตรฐานทั้ง 4 ช่องแล้ว');
  }

  List<double> _resolveItemMaterialCosts(
    SavedProject proj, {
    required bool isInit,
    List<double>? precomputedItemCosts,
  }) {
    if (proj.items.isEmpty) return const [];
    if (precomputedItemCosts != null &&
        precomputedItemCosts.length == proj.items.length &&
        precomputedItemCosts.every((c) => c >= 0) &&
        precomputedItemCosts.any((c) => c > 0)) {
      return precomputedItemCosts;
    }
    final passed = widget.itemMaterialCosts;
    if (isInit &&
        passed != null &&
        passed.length == proj.items.length &&
        passed.every((c) => c >= 0) &&
        passed.any((c) => c > 0)) {
      return passed;
    }
    if (_effectiveMaterialCost <= 0) {
      return List<double>.filled(proj.items.length, 0.0);
    }
    // Fallback: estimate relative per-model material cost weights directly from
    // catalog prices (including aluminum, glass, hardware, and SQLite overrides)
    // so callers without explicit itemMaterialCosts split prices accurately across
    // different series (e.g. ICONIQ vs Smart X vs NEX) and glass specs.
    final catalog = SeedRepository.instance.allCatalogPrices;
    if (catalog.isEmpty) {
      return List<double>.filled(proj.items.length, 0.0);
    }
    final mergedGlass = PricingEngine.mergeMaterialRates(
      SeedRepository.instance.glassRates,
      _materialOverrides,
      category: 'GLASS',
    );
    final initGlassKey = (widget.initialGlassKey ?? '').trim();
    final fallbackGlassKey = initGlassKey.isNotEmpty
        ? initGlassKey
        : (mergedGlass.isNotEmpty
            ? mergedGlass.first.rateKey
            : 'GLASS|กระจกใส 6 มม.');
    double fallbackGlassRate = 250.0;
    for (final r in mergedGlass) {
      if (r.rateKey == fallbackGlassKey) {
        fallbackGlassRate = r.effectivePrice;
        break;
      }
    }
    final dummySummary = PricingSummary(
      mode: PricingMode.actualLength,
      wastePercent: 20.0,
      selectedThickness: (widget.initialAluminumThickness ?? '').isNotEmpty
          ? widget.initialAluminumThickness!
          : '1.2 มม.',
      selectedColor: (widget.initialAluminumColor ?? '').isNotEmpty
          ? widget.initialAluminumColor!
          : 'อบดำ (8816)',
      lines: const [],
      matchedCount: 0,
      totalCount: 0,
      aluminumCost: _effectiveMaterialCost,
      includeGlass: true,
      selectedGlassKey: fallbackGlassKey,
      glassRatePerSqM: fallbackGlassRate,
      includeHardware: true,
      totalCost: _effectiveMaterialCost,
      openingAreaSqM: _openingAreaSqM,
      laborMode: _laborMode,
      laborRate: _laborRate,
      profitPercent: _profitPct,
      profitBaseMode: _profitBaseMode,
      suggestedSellingPrice: _breakdown.suggestedSellingPrice,
    );
    final evaluated = PricingEngine.evaluateProjectItems(
      items: proj.items,
      projectSummary: dummySummary,
      ormCatalog: catalog,
      customOverrides: _customOverrides,
      glassCatalog: SeedRepository.instance.glassRates,
      hardwareCatalog: SeedRepository.instance.hardwareRates,
      materialOverrides: _materialOverrides,
      useItemOwnMaterialSpecs: widget.useItemOwnMaterialSpecs,
    );
    return evaluated.map((b) => b.allocatedMaterialCost).toList();
  }

  void _populateLinesFromProject(
    SavedProject proj, {
    bool isInit = false,
    List<double>? precomputedItemCosts,
  }) {
    if (!isInit) {
      final oldLines = List<_EditableQtLine>.from(_lines);
      _lines.clear();
      if (oldLines.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final l in oldLines) {
            l.dispose();
          }
        });
      }
    }
    _openingAreaSqM = isInit
        ? (widget.openingAreaSqM ?? proj.totalOpeningAreaSqM)
        : proj.totalOpeningAreaSqM;

    final initBreakdown = _breakdown;
    final hasCost = _effectiveMaterialCost > 0;
    final itemMatCosts = _resolveItemMaterialCosts(
      proj,
      isInit: isInit,
      precomputedItemCosts: precomputedItemCosts,
    );
    final unitPrices = hasCost
        ? PricingEngine.allocateQuotationLineUnitPrices(
            items: List.generate(
              proj.items.length,
              (i) => (
                materialCost: i < itemMatCosts.length ? itemMatCosts[i] : 0.0,
                areaSqM: proj.items[i].totalOpeningAreaSqM,
                qty: proj.items[i].totalUnits,
              ),
            ),
            laborMode: _laborMode,
            laborRate: _laborRate,
            profitPercent: _profitPct,
            profitBaseMode: _profitBaseMode,
            targetTotal: initBreakdown.suggestedSellingPrice,
          )
        : List<double>.filled(proj.items.length, 3500.0);

    double sumInit = 0.0;
    for (int i = 0; i < proj.items.length; i++) {
      final it = proj.items[i];
      final imgPath =
          AluproImageRegistry.instance.resolvePatternAsset(it.patternId);
      final line = _EditableQtLine(
        sourceItem: it,
        patternId: it.patternId,
        imageAssetPath: imgPath,
        label: QuotationSpecFormatter.formatLineTitle(it, i + 1),
        subtitle: QuotationSpecFormatter.buildItemSpecSubtitle(
          item: it,
          globalAluThickness: _globalAluThick,
          globalAluColor: _globalAluColor,
          globalGlassType: _globalGlassType,
          globalGlassThickness: _globalGlassThick,
          customGlassNote: _customGlassNoteCtrl.text,
        ),
        sizeText: QuotationSpecFormatter.formatQuotationSize(it),
        qty: it.totalUnits,
        suggestedUnitPrice: unitPrices[i],
        baseMaterialCost: i < itemMatCosts.length ? itemMatCosts[i] : 0.0,
        initialConfirmed: true,
      );
      sumInit += line.lineTotal;
      _lines.add(line);
    }
    final initLump =
        hasCost ? initBreakdown.suggestedSellingPrice : PricingEngine.round2(sumInit);
    if (isInit) {
      _lumpSumCtrl = TextEditingController(text: initLump.toStringAsFixed(2));
    } else {
      _lumpSumCtrl.text = initLump.toStringAsFixed(2);
      _lumpSumManuallyEdited = false;
    }
  }

  Future<void> _openEditProjectPatterns() async {
    final pid = _workingProject.id;
    if (pid == null) return;
    await _persistCustomerDraftNow(recordHistory: true);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProjectDetailScreen(projectId: pid)),
    );
    await _syncLatestFromProject(showSnack: true);
  }

  Future<void> _syncLatestFromProject({bool showSnack = true}) async {
    if (_syncingFromProject) return;
    final pid = _workingProject.id;
    if (pid == null) return;
    _syncingFromProject = true;
    try {
      final latest = await AppDatabase.instance.getProject(pid);
      if (latest == null || !mounted) return;
      final customOv = await AppDatabase.instance.getAllCustomPrices();
      final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
      final ctx = latest.items.isNotEmpty
          ? await _computeProjectQuotationCostContext(latest)
          : null;
      if (!mounted) return;

      final nextEffectiveMatCost = ctx?.estimatedMaterialCost ?? 0.0;
      final resyncedItemCosts = ctx?.itemMaterialCosts;

      setState(() {
        _customOverrides = customOv;
        _materialOverrides = matOv;
        _effectiveMaterialCost = nextEffectiveMatCost;
        _workingProject = latest;
        _populateLinesFromProject(
          latest,
          isInit: false,
          precomputedItemCosts: resyncedItemCosts,
        );
      });
      if (showSnack) {
        showToolkitSnackBar(
          context,
          'อัปเดตรายการบานและจำนวนชุดล่าสุดจากโปรเจกต์แล้ว (${latest.items.length} รายการ)',
        );
      }
    } finally {
      _syncingFromProject = false;
    }
  }

  void _applyMarkupToSellingPrices({bool forceAll = false}) {
    if (_effectiveMaterialCost <= 0) return;
    final target = _breakdown.suggestedSellingPrice;
    final unitPrices = PricingEngine.allocateQuotationLineUnitPrices(
      items: _lines
          .map((l) => (
                materialCost: l.effectiveMaterialCost,
                areaSqM: l.effectiveAreaSqM,
                qty: l.qty,
              ))
          .toList(),
      laborMode: _laborMode,
      laborRate: _laborRate,
      profitPercent: _profitPct,
      profitBaseMode: _profitBaseMode,
      targetTotal: target,
    );
    for (int i = 0; i < _lines.length; i++) {
      final ln = _lines[i];
      if (forceAll || !ln.userEditedPrice) {
        final nextText = unitPrices[i].toStringAsFixed(2);
        if (ln.unitPriceCtrl.text != nextText) {
          ln.unitPriceCtrl.text = nextText;
          ln.confirmed = false;
        }
        if (forceAll) ln.userEditedPrice = false;
      }
    }
    if (forceAll || !_lumpSumManuallyEdited) {
      _lumpSumCtrl.text = target.toStringAsFixed(2);
      if (forceAll) _lumpSumManuallyEdited = false;
    }
  }

  void _syncSubtitlesFromSpec({bool forceResetAll = false}) {
    for (final ln in _lines) {
      if (ln.sourceItem == null) continue;
      if (forceResetAll) {
        ln.userCustomizedSubtitle = false;
      }
      if (!ln.userCustomizedSubtitle) {
        ln.subtitleCtrl.text = QuotationSpecFormatter.buildItemSpecSubtitle(
          item: ln.sourceItem!,
          globalAluThickness: _globalAluThick,
          globalAluColor: _globalAluColor,
          globalGlassType: _globalGlassType,
          globalGlassThickness: _globalGlassThick,
          customGlassNote: _customGlassNoteCtrl.text,
        );
      }
    }
  }

  @override
  void dispose() {
    final shouldFlushDraft =
        _customerDraftDebounce != null || _userEditedDocFields.isNotEmpty;
    _customerDraftDebounce?.cancel();
    _customerDraftDebounce = null;
    if (shouldFlushDraft &&
        _workingProject.id != null &&
        !_isStaffLoggedIn()) {
      final pid = _workingProject.id!;
      final snapshot = _buildCurrentCustomerDraft();
      AppDatabase.instance
          .saveProjectQuotationCustomerDraft(
            pid,
            snapshot,
            syncProjectCustomerColumns: true,
            recordGlobalHistory: snapshot.hasAnyCustomerDetail,
          )
          .catchError((_) {});
    }
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _docTitleCtrl.dispose();
    _qtNumCtrl.dispose();
    _issueDateCtrl.dispose();
    _validUntilCtrl.dispose();
    _custNameCtrl.dispose();
    _custTaxIdCtrl.dispose();
    _custBranchCtrl.dispose();
    _custAddrCtrl.dispose();
    _custPostalCtrl.dispose();
    _custPersonCtrl.dispose();
    _custContactCtrl.dispose();
    _custEmailCtrl.dispose();
    _projNameCtrl.dispose();
    _projLocCtrl.dispose();
    _lumpSumCtrl.dispose();
    _discountCtrl.dispose();
    _payTermsCtrl.dispose();
    _leadTimeCtrl.dispose();
    _warrantyCtrl.dispose();
    _remarksCtrl.dispose();
    _customGlassNoteCtrl.dispose();
    _profitCtrl.dispose();
    _laborCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  double get _subtotal {
    if (_mode == 'LUMP_SUM') {
      final raw = double.tryParse(_lumpSumCtrl.text.trim()) ?? 0.0;
      if (!raw.isFinite || raw < 0.0) return 0.0;
      return raw > 1e12 ? 1e12 : raw;
    }
    final sum = PricingEngine.round2(
      _lines.fold(0.0, (s, l) => s + l.lineTotal),
    );
    return (!sum.isFinite || sum < 0.0) ? 0.0 : sum;
  }

  double get _discount {
    final raw = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    if (!raw.isFinite || raw <= 0) return 0.0;
    final sub = _subtotal < 0.0 ? 0.0 : _subtotal;
    if (_discountIsPercent) {
      final pct = raw.clamp(0.0, 100.0).toDouble();
      return PricingEngine.round2(sub * (pct / 100.0));
    }
    return raw.clamp(0.0, sub).toDouble();
  }

  double get _afterDiscount =>
      PricingEngine.round2((_subtotal - _discount).clamp(0.0, double.infinity));

  double get _vatAmount =>
      _vatEnabled ? PricingEngine.round2(_afterDiscount * 0.07) : 0.0;

  double get _netTotal => PricingEngine.round2(_afterDiscount + _vatAmount);

  Future<void> _onPreviewQuotation() async {
    if (_previewBusy) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    // Validation #3: Must choose quotation mode first!
    if (_mode == null) {
      showToolkitSnackBar(context, 'กรุณาเลือกประเภทใบเสนอราคา');
      return;
    }

    // Validation #4: In ITEMIZED mode, every line must have confirmation checked!
    if (_mode == 'ITEMIZED' && _lines.any((l) => !l.confirmed)) {
      showToolkitSnackBar(context, 'กรุณาตรวจราคาและยืนยันราคาขายทุกบรรทัด');
      return;
    }

    final qtNo = _qtNumCtrl.text.trim();
    if (qtNo.isEmpty) {
      showToolkitSnackBar(context, 'กรุณากรอกเลขที่ใบเสนอราคา');
      return;
    }

    _previewBusy = true;
    try {
      // Validation #5: Duplicate quotation number check (allows keeping own qt_number when editing!)
      final used = await AppDatabase.instance.isQuotationNumberUsed(
        qtNo,
        excludeQuotationId: widget.editingQuotation?.id,
      );
      if (!mounted) return;
      if (_isStaffLoggedIn()) {
        showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
        return;
      }
      if (used) {
        showToolkitSnackBar(
          context,
          'เลขที่ใบเสนอราคานี้ถูกใช้งานแล้ว กรุณาใช้เลขที่ใหม่',
        );
        return;
      }

      final rawLump = double.tryParse(_lumpSumCtrl.text.trim()) ?? 0.0;
      final safeLump = (rawLump.isFinite && rawLump > 0.0)
          ? (rawLump > 1e12 ? 1e12 : rawLump)
          : 0.0;

      final draft = SavedQuotation(
        id: widget.editingQuotation?.id,
        projectId: _workingProject.id!,
        qtNumber: qtNo,
        docTitle: _docTitleCtrl.text.trim().isEmpty
            ? 'ใบเสนอราคา'
            : _docTitleCtrl.text.trim(),
        mode: _mode!,
        issueDate: _issueDateCtrl.text.trim(),
        validUntil: _validUntilCtrl.text.trim(),
        customerName: _custNameCtrl.text.trim(),
        customerEntityType: _custEntityType,
        customerTaxId: _custTaxIdCtrl.text.trim(),
        customerBranch: _custEntityType == 'INDIVIDUAL'
            ? ''
            : _custBranchCtrl.text.trim(),
        customerAddress: _custAddrCtrl.text.trim(),
        customerPostalCode: _custPostalCtrl.text.trim(),
        customerContactPerson: _custPersonCtrl.text.trim(),
        customerContact: _custContactCtrl.text.trim(),
        customerEmail: _custEmailCtrl.text.trim(),
        projectName: _projNameCtrl.text.trim(),
        projectLocation: _projLocCtrl.text.trim(),
        lines: _lines
            .map(
              (l) => QuotationLineEntry(
                label: l.label,
                subtitle: l.subtitle,
                sizeText: l.sizeText,
                qty: l.qty,
                unitPrice: l.unitPrice,
                confirmed: l.confirmed,
                patternId: l.patternId,
                imageAssetPath: _includeImages ? l.imageAssetPath : null,
              ),
            )
            .toList(),
        lumpSumPrice: safeLump,
        discount: _discount,
        vatEnabled: _vatEnabled,
        subtotal: _subtotal,
        vatAmount: _vatAmount,
        netTotal: _netTotal,
        paymentTerms: _payTermsCtrl.text.trim(),
        leadTime: _leadTimeCtrl.text.trim(),
        warranty: _warrantyCtrl.text.trim(),
        remarks: _remarksCtrl.text.trim(),
        revisionTag: 'ตัวอย่างก่อนบันทึก',
        createdAt: DateTime.now(),
      );

      await _persistCustomerDraftNow(recordHistory: true);
      if (!mounted) return;

      final updated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => QuotationPreviewScreen(
            quotation: draft,
            shopInfo: widget.shopInfo,
            isAlreadySaved: false,
            editingQuotationId: widget.editingQuotation?.id,
          ),
        ),
      );
      if (widget.editingQuotation != null &&
          updated == true &&
          mounted &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } finally {
      _previewBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditingQt = widget.editingQuotation != null;
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(
        context,
        isEditingQt ? 'แก้ไขใบเสนอราคา' : 'สร้างใบเสนอราคา',
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEditingQt
              ? 'แก้ไขใบเสนอราคา · ${widget.editingQuotation!.qtNumber}'
              : 'สร้างใบเสนอราคา',
        ),
        actions: [
          if (_workingProject.id != null)
            IconButton(
              tooltip: 'แก้ไขแบบบานในโปรเจกต์',
              onPressed: _openEditProjectPatterns,
              icon: const Icon(Icons.tune_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(15),
              children: [
                if (isEditingQt && _workingProject.id != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ToolkitColors.softBlueBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ToolkitColors.royalBlue.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'กำลังแก้ไขใบเสนอราคาเดิม — ปรับจำนวน ราคา สเปก หรือกลับไปแก้แบบบานโดยไม่ต้องลบได้ทันที',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: ToolkitColors.deepNavy,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              key: const ValueKey(
                                  'qt_btn_edit_project_patterns'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: ToolkitColors.deepNavy,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: _openEditProjectPatterns,
                              icon: const Icon(Icons.tune_rounded, size: 15),
                              label: const Text(
                                'แก้ไขแบบ / ขนาดในโปรเจกต์',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('qt_btn_sync_project_items'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: ToolkitColors.royalBlue,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () =>
                                  _syncLatestFromProject(showSnack: true),
                              icon: const Icon(Icons.sync_rounded, size: 15),
                              label: const Text(
                                'ดึงรายการบานล่าสุดจากโปรเจกต์',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // 1. ประเภทใบเสนอราคา (Unselected initially!)
                _card(
                  title: '1. เลือกประเภทใบเสนอราคา *',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const SizedBox(
                              width: double.infinity,
                              child: Text(
                                'แยกรายการ',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            selected: _mode == 'ITEMIZED',
                            selectedColor: ToolkitColors.softBlueBg,
                            onSelected: (_) =>
                                setState(() => _mode = 'ITEMIZED'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ChoiceChip(
                            label: const SizedBox(
                              width: double.infinity,
                              child: Text(
                                'เหมาทั้งโครงการ',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            selected: _mode == 'LUMP_SUM',
                            selectedColor: ToolkitColors.softBlueBg,
                            onSelected: (_) =>
                                setState(() => _mode = 'LUMP_SUM'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 2. ข้อมูลเอกสาร & ลูกค้า
                _card(
                  title: '2. ข้อมูลเอกสารและลูกค้า',
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ระบบบันทึกข้อมูลลูกค้าไว้ในงานนี้ให้อัตโนมัติ (ย้อนกลับไปแก้ขนาดก็ไม่หาย)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              key: const ValueKey(
                                  'qt_pick_customer_history_btn'),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: _openCustomerHistoryPicker,
                              icon: const Icon(
                                Icons.person_search_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                'ดึงประวัติลูกค้าเดิม',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _tf(_docTitleCtrl, 'หัวเอกสาร'),
                    _tf(_qtNumCtrl, 'เลขที่ใบเสนอราคา *'),
                    Row(
                      children: [
                        Expanded(child: _tf(_issueDateCtrl, 'วันที่ออกเอกสาร')),
                        const SizedBox(width: 10),
                        Expanded(
                            child: _tf(_validUntilCtrl, 'ยืนราคาถึง (+30 วัน)')),
                      ],
                    ),
                    const Divider(height: 16),
                    // Structured Company / Contact Sub-Section (FlowAccount-Style + 13-Digit Tax ID Search)
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'ประเภทผู้ติดต่อ:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        ChoiceChip(
                          key: const ValueKey('qt_entity_corporate_chip'),
                          visualDensity: VisualDensity.compact,
                          selectedColor: ToolkitColors.softBlueBg,
                          label: const Text(
                            'นิติบุคคล',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          selected: _custEntityType != 'INDIVIDUAL',
                          onSelected: (_) {
                            setState(() {
                              _custEntityType = 'CORPORATE';
                              if (_custBranchCtrl.text.trim().isEmpty) {
                                _custBranchCtrl.text = 'สำนักงานใหญ่';
                              }
                              _userEditedDocFields.add('customerEntityType');
                            });
                            _scheduleCustomerDraftSave();
                          },
                        ),
                        ChoiceChip(
                          key: const ValueKey('qt_entity_individual_chip'),
                          visualDensity: VisualDensity.compact,
                          selectedColor: ToolkitColors.softBlueBg,
                          label: const Text(
                            'บุคคลธรรมดา',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          selected: _custEntityType == 'INDIVIDUAL',
                          onSelected: (_) {
                            setState(() {
                              _custEntityType = 'INDIVIDUAL';
                              _userEditedDocFields.add('customerEntityType');
                            });
                            _scheduleCustomerDraftSave();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // 13-Digit Tax ID Auto-Search Row
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: ToolkitColors.softBlueBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: ToolkitColors.royalBlue.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('qt_tax_id_field'),
                                  controller: _custTaxIdCtrl,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => _lookupCustomerByTaxId(),
                                  decoration: const InputDecoration(
                                    labelText: 'เลขประจำตัวผู้เสียภาษี (13 หลัก)',
                                    hintText: 'กรอกเลข 13 หลักแล้วกดค้นหา',
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                key: const ValueKey('qt_tax_lookup_btn'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: ToolkitColors.royalBlue,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                ),
                                onPressed: _lookingUpTaxId
                                    ? null
                                    : _lookupCustomerByTaxId,
                                icon: _lookingUpTaxId
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.search_rounded, size: 18),
                                label: Text(
                                  _lookingUpTaxId ? 'กำลังค้นหา...' : 'ค้นหาบริษัท',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'กรอกเฉพาะเลขผู้เสียภาษี 13 หลักเพื่อดึงชื่อบริษัท ที่อยู่ รหัสไปรษณีย์ และสาขาอัตโนมัติ',
                            style: TextStyle(
                              fontSize: 11,
                              color: ToolkitColors.deepNavy,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _tf(_custNameCtrl, 'ชื่อลูกค้า / ผู้ว่าจ้าง'),
                    _tf(_custAddrCtrl, 'ที่อยู่ลูกค้า', maxLines: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TextField(
                              key: const ValueKey('qt_postal_code_field'),
                              controller: _custPostalCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'รหัสไปรษณีย์',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ),
                        if (_custEntityType != 'INDIVIDUAL') ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextField(
                                key: const ValueKey('qt_branch_field'),
                                controller: _custBranchCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'ชื่อ/รหัสสาขา',
                                  hintText: 'สำนักงานใหญ่',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'ข้อมูลผู้ติดต่อ (ไม่บังคับ — หากเว้นว่างจะไม่แสดงเครื่องหมาย - บนใบเสนอราคา)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ToolkitColors.slateBody,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _tf(_custPersonCtrl, 'ชื่อผู้ติดต่อ'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _tf(_custContactCtrl, 'เบอร์โทรศัพท์ / ติดต่อลูกค้า'),
                        ),
                      ],
                    ),
                    _tf(_custEmailCtrl, 'อีเมลผู้ติดต่อ'),
                    const Divider(height: 16),
                    _tf(_projNameCtrl, 'ชื่อโครงการ'),
                    _tf(_projLocCtrl, 'สถานที่ติดตั้ง'),
                  ],
                ),
                const SizedBox(height: 12),

                // 2.5 สเปกโปรไฟล์ ความหนา และกระจกสำหรับแสดงในตารางใบเสนอราคา
                RepaintBoundary(child: _buildGlobalMaterialSpecCard()),
                const SizedBox(height: 12),

                // 3. กำหนดราคาขายตามโหมด (wrapped in RepaintBoundary for smooth keyboard typing in Section 5)
                if (_mode == 'ITEMIZED')
                  RepaintBoundary(
                    child: _card(
                      title: '3. กำหนดราคาขายแยกรายการ (ยืนยันทุกบรรทัด)',
                    children: [
                      _buildProfitLaborAdjusterPanel(),
                      ...List.generate(_lines.length, (i) {
                        final ln = _lines[i];
                        return Container(
                          key: ObjectKey(ln),
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ToolkitColors.bgScaffold,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: ln.confirmed
                                  ? ToolkitColors.successGreen
                                  : ToolkitColors.cardBorder,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildLineSpecPreviewAndEditor(ln, i),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: ln.unitPriceCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'ราคาขาย / ชุด (บาท)',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                      onChanged: (_) => setState(() {
                                        ln.userEditedPrice = true;
                                      }),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'รวม ฿${_moneyFmt.format(ln.lineTotal)}',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                value: ln.confirmed,
                                title: const Text(
                                  'ตรวจสอบและยืนยันราคาบรรทัดนี้แล้ว',
                                  style: TextStyle(fontSize: 13),
                                ),
                                onChanged: (v) => setState(
                                    () => ln.confirmed = v ?? false),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                )
                else if (_mode == 'LUMP_SUM')
                  RepaintBoundary(
                    child: _card(
                      title: '3. กำหนดราคาเหมารวมทั้งโครงการ',
                      children: [
                        _buildProfitLaborAdjusterPanel(),
                        TextField(
                          controller: _lumpSumCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'ราคาเหมารวมทั้งโครงการ (บาท) *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {
                            _lumpSumManuallyEdited = true;
                          }),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'ตัวอย่างรายการและสเปกที่จะแสดงในตารางใบเสนอราคา:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateBody,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...List.generate(_lines.length, (i) {
                          final ln = _lines[i];
                          return Container(
                            key: ObjectKey(ln),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: ToolkitColors.bgScaffold,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: ToolkitColors.cardBorder),
                            ),
                            child: _buildLineSpecPreviewAndEditor(ln, i),
                          );
                        }),
                      ],
                    ),
                  ),

                const SizedBox(height: 12),

                // 4. ส่วนลด & VAT 7%
                _card(
                  title: '4. ส่วนลดและภาษีมูลค่าเพิ่ม',
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('qt_discount_field'),
                            controller: _discountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: _discountIsPercent
                                  ? 'ส่วนลด (%)'
                                  : 'ส่วนลด (บาท)',
                              suffixText: _discountIsPercent ? '%' : 'บาท',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('บาท'),
                          selected: !_discountIsPercent,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) =>
                              setState(() => _discountIsPercent = false),
                        ),
                        const SizedBox(width: 4),
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('%'),
                          selected: _discountIsPercent,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) =>
                              setState(() => _discountIsPercent = true),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _vatEnabled,
                      title: const Text('คิดภาษีมูลค่าเพิ่ม 7% (VAT)'),
                      onChanged: (v) => setState(() => _vatEnabled = v),
                    ),
                    const Divider(),
                    _totRow('รวมเป็นเงิน', '฿${_moneyFmt.format(_subtotal)}'),
                    if (_discount > 0)
                      _totRow('ส่วนลด', '-฿${_moneyFmt.format(_discount)}'),
                    if (_vatEnabled)
                      _totRow(
                          'ภาษีมูลค่าเพิ่ม 7%', '฿${_moneyFmt.format(_vatAmount)}'),
                    _totRow(
                      'ยอดสุทธิ',
                      '฿${_moneyFmt.format(_netTotal)}',
                      bold: true,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ตัวอักษร: (${ThaiBahtText.convert(_netTotal)})',
                      style: const TextStyle(
                        fontSize: 12,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 5. เงื่อนไขและหมายเหตุ
                _card(
                  title: '5. เงื่อนไขและหมายเหตุ',
                  children: [
                    _tf(_payTermsCtrl, 'เงื่อนไขการชำระเงิน (เช่น มัดจำ 50%)'),
                    _tf(_leadTimeCtrl, 'ระยะเวลาดำเนินงาน / ติดตั้ง'),
                    _tf(_warrantyCtrl, 'การรับประกันงานติดตั้ง'),
                    _tf(_remarksCtrl, 'หมายเหตุเพิ่มเติม', maxLines: 2),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('qt_btn_lock_terms_default'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: ToolkitColors.royalBlue,
                          ),
                          onPressed: _saveQuotationDefaultsAsShopDefault,
                          icon: const Icon(Icons.push_pin_outlined, size: 15),
                          label: const Text(
                            'ล็อกข้อความชุดนี้เป็นค่าตั้งต้น',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('qt_btn_reset_terms_template'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: ToolkitColors.slateBody,
                          ),
                          onPressed: _resetTermsToStandardTemplate,
                          icon: const Icon(Icons.restore_rounded, size: 15),
                          label: const Text(
                            'คืนค่าตัวอย่างมาตรฐาน',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Bottom Preview CTA
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: ToolkitColors.cardBorder)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ToolkitColors.royalBlue,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _onPreviewQuotation,
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text(
                    'ดูตัวอย่างใบเสนอราคา',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: ToolkitColors.slateDark,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _tf(TextEditingController c, String label, {int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  Widget _totRow(String k, String v, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            k,
            style: TextStyle(
              fontSize: bold ? 14.5 : 13,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          Text(
            v,
            style: TextStyle(
              fontSize: bold ? 15.5 : 13.5,
              fontWeight: FontWeight.w700,
              color: bold ? ToolkitColors.royalBlue : ToolkitColors.slateDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfitLaborAdjusterPanel() {
    final bd = _breakdown;
    final totalCostPlusLabor = bd.totalCostWithLabor;
    final actualNetProfit = PricingEngine.round2(_afterDiscount - totalCostPlusLabor);
    final profitBaseForPct =
        _profitBaseMode == ProfitBaseMode.materialAndLabor
            ? totalCostPlusLabor
            : bd.materialCost;
    final actualProfitPct = profitBaseForPct > 0
        ? PricingEngine.round2((actualNetProfit / profitBaseForPct) * 100.0)
        : 0.0;
    final anyManualEdit =
        _lumpSumManuallyEdited || _lines.any((l) => l.userEditedPrice);

    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: ToolkitColors.softBlueBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ToolkitColors.royalBlue.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                'ต้นทุนวัสดุ: ฿${_moneyFmt.format(bd.materialCost)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: ToolkitColors.slateDark,
                ),
              ),
              if (bd.laborCost > 0)
                Text(
                  'ค่าแรง: ฿${_moneyFmt.format(bd.laborCost)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFB45309),
                  ),
                ),
              Text(
                'ราคาขายรวม: ฿${_moneyFmt.format(_subtotal)}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            ],
          ),
          if (bd.materialCost > 0) ...[
            const SizedBox(height: 3),
            Text(
              actualNetProfit >= 0
                  ? 'กำไรสุทธิจริง (หลังหักส่วนลด): ฿${_moneyFmt.format(actualNetProfit)} (${actualProfitPct.toStringAsFixed(1)}%) · ใช้ภายในร้าน ไม่แสดงบน PDF'
                  : 'คำเตือน: ราคาขายต่ำกว่าต้นทุน+ค่าแรง ฿${_moneyFmt.format(actualNetProfit.abs())}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: actualNetProfit >= 0
                    ? ToolkitColors.successGreen
                    : const Color(0xFFDC2626),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                'กำไร',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 68,
                child: TextField(
                  key: const ValueKey('qt_profit_pct_field'),
                  controller: _profitCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(
                    suffixText: '%',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.trim());
                    if (parsed != null && parsed.isFinite) {
                      setState(() {
                        _profitPct = parsed.clamp(0.0, 200.0).toDouble();
                        _applyMarkupToSellingPrices();
                      });
                    }
                  },
                ),
              ),
              Expanded(
                child: Slider(
                  key: const ValueKey('qt_profit_pct_slider'),
                  value: _profitPct.clamp(0.0, 100.0),
                  min: 0,
                  max: 100,
                  divisions: 100,
                  label: '${_profitPct.round()}%',
                  onChanged: (v) {
                    final next = v.roundToDouble();
                    if (next == _profitPct) return;
                    setState(() {
                      _profitPct = next;
                      _profitCtrl.text = _profitPct.round().toString();
                      _applyMarkupToSellingPrices();
                    });
                  },
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [15.0, 20.0, 30.0, 40.0, 50.0].map((pct) {
              final sel = (_profitPct - pct).abs() < 0.01;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                label: Text('${pct.round()}%',
                    style: const TextStyle(fontSize: 11.5)),
                selected: sel,
                selectedColor: Colors.white,
                onSelected: (_) {
                  setState(() {
                    _profitPct = pct;
                    _profitCtrl.text = pct.round().toString();
                    _applyMarkupToSellingPrices();
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 5,
            runSpacing: 6,
            children: [
              const Text(
                'ค่าแรง',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                label: const Text('บ./ตร.ม.', style: TextStyle(fontSize: 11.5)),
                selected: _laborMode == LaborCostMode.perSqM,
                selectedColor: Colors.white,
                onSelected: (_) {
                  setState(() {
                    _laborMode = LaborCostMode.perSqM;
                    _applyMarkupToSellingPrices();
                  });
                },
              ),
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                label: const Text('เหมา', style: TextStyle(fontSize: 11.5)),
                selected: _laborMode == LaborCostMode.flatBaht,
                selectedColor: Colors.white,
                onSelected: (_) {
                  setState(() {
                    _laborMode = LaborCostMode.flatBaht;
                    _applyMarkupToSellingPrices();
                  });
                },
              ),
              ChoiceChip(
                key: const ValueKey('qt_labor_pct_chip'),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                label: const Text('% ค่าของ', style: TextStyle(fontSize: 11.5)),
                selected: _laborMode == LaborCostMode.percentOfMaterial,
                selectedColor: Colors.white,
                onSelected: (_) {
                  setState(() {
                    _laborMode = LaborCostMode.percentOfMaterial;
                    if (_laborRate > 200.0) {
                      _laborRate = 20.0;
                      _laborCtrl.text = '20';
                    }
                    _applyMarkupToSellingPrices();
                  });
                },
              ),
              SizedBox(
                width: 96,
                child: TextField(
                  key: const ValueKey('qt_labor_rate_field'),
                  controller: _laborCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    suffixText: _laborMode == LaborCostMode.perSqM
                        ? ' /ตร.ม.'
                        : (_laborMode == LaborCostMode.percentOfMaterial
                            ? ' %'
                            : ' ฿'),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 7),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.trim());
                    setState(() {
                      final rawVal =
                          (parsed != null && parsed.isFinite && parsed >= 0)
                              ? parsed
                              : 0.0;
                      _laborRate =
                          _laborMode == LaborCostMode.percentOfMaterial
                              ? rawVal.clamp(0.0, 200.0).toDouble()
                              : rawVal.clamp(0.0, 10000000.0).toDouble();
                      _applyMarkupToSellingPrices();
                    });
                  },
                ),
              ),
            ],
          ),
          if (anyManualEdit && bd.materialCost > 0) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  setState(() => _applyMarkupToSellingPrices(forceAll: true));
                },
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text(
                  'คำนวณราคาทุกรายการใหม่ตามกำไร/ค่าแรง',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGlobalMaterialSpecCard() {
    Widget specRow({
      required String title,
      required List<String> choices,
      required String current,
      required ValueChanged<String> onSelected,
      bool showAlumetSwatches = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 12.8,
                fontWeight: FontWeight.w600,
                color: ToolkitColors.slateBody,
              ),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: choices.map((ch) {
                final sel = current == ch;
                return ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: AlumetColorLabelRow(
                    colorName: ch,
                    showSwatch: showAlumetSwatches,
                  ),
                  selected: sel,
                  selectedColor: ToolkitColors.softBlueBg,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel
                        ? ToolkitColors.royalBlue
                        : ToolkitColors.slateBody,
                  ),
                  side: BorderSide(
                    color: sel
                        ? ToolkitColors.royalBlue
                        : ToolkitColors.cardBorder,
                  ),
                  onSelected: (_) => onSelected(ch),
                );
              }).toList(),
            ),
          ],
        ),
      );
    }

    final hasAlumetInProject = _workingProject.items.any(
      (it) =>
          it.priceBrandKey.toUpperCase() == 'ALUMET' ||
          it.evaluatedSets.any(
            (s) => s.cuts.any(
              (c) =>
                  c.brandOverride?.trim().toUpperCase() == 'ALUMET' ||
                  AluproImageRegistry.instance.inferBrandForProfileCode(
                        c.code,
                      ) ==
                      'ALUMET',
            ),
          ),
    );

    return _card(
      title: 'สเปกโปรไฟล์ ความหนา และประเภทกระจก (แสดงในช่องรายการ)',
      children: [
        const Text(
          'ระบบระบุชื่อชุดโปรไฟล์ให้อัตโนมัติ เลือกความหนา สี และกระจกเพื่อให้แสดงครบในใบเสนอราคา (หรือกดแก้ไขแยกแต่ละบานได้)',
          style: TextStyle(
            fontSize: 12,
            color: ToolkitColors.slateMuted,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        specRow(
          title: 'ความหนาอลูมิเนียม',
          choices: QuotationSpecFormatter.aluminumThicknessChoices,
          current: _globalAluThick,
          onSelected: (v) => setState(() {
            _globalAluThick = v;
            _syncSubtitlesFromSpec();
          }),
        ),
        specRow(
          title: hasAlumetInProject
              ? 'สีอลูมิเนียม ALUMET (27 รหัสสี พร้อมตัวอย่างเนื้อสี)'
              : 'สีอลูมิเนียม',
          showAlumetSwatches: hasAlumetInProject,
          choices: () {
            final list = List<String>.from(
              hasAlumetInProject
                  ? QuotationSpecFormatter.aluminumColorChoicesForBrand(
                      'ALUMET',
                      includePerItemOption: true,
                      includeUnspecifiedOption: true,
                    )
                  : QuotationSpecFormatter.aluminumColorChoices,
            );
            if (_globalAluColor.isNotEmpty && !list.contains(_globalAluColor)) {
              list.insert(1, _globalAluColor);
            }
            return list;
          }(),
          current: _globalAluColor,
          onSelected: (v) => setState(() {
            _globalAluColor = v;
            _syncSubtitlesFromSpec();
          }),
        ),
        specRow(
          title: 'ประเภทกระจก',
          choices: QuotationSpecFormatter.glassTypeChoices,
          current: _globalGlassType,
          onSelected: (v) => setState(() {
            _globalGlassType = v;
            _syncSubtitlesFromSpec();
          }),
        ),
        if (_globalGlassType != 'ไม่รวมกระจก')
          specRow(
            title: 'ความหนากระจก',
            choices: QuotationSpecFormatter.glassThicknessChoices,
            current: _globalGlassThick,
            onSelected: (v) => setState(() {
              _globalGlassThick = v;
              _syncSubtitlesFromSpec();
            }),
          ),
        TextField(
          controller: _customGlassNoteCtrl,
          decoration: const InputDecoration(
            labelText: 'ระบุสเปกกระจกเพิ่มเติมเอง (ถ้ามี เช่น ลามิเนตใส 5+5 มม.)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() => _syncSubtitlesFromSpec()),
        ),
        if (_lines.any((l) => l.sourceItem != null && l.userCustomizedSubtitle)) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('qt_force_sync_specs_btn'),
              onPressed: () {
                setState(() => _syncSubtitlesFromSpec(forceResetAll: true));
                showToolkitSnackBar(
                  context,
                  'อัปเดตสเปกคำอธิบายให้ทุกรายการตามที่เลือกแล้ว',
                );
              },
              icon: const Icon(Icons.sync_rounded, size: 16),
              label: const Text(
                'บังคับอัปเดตสเปกคำอธิบายทุกรายการ',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
        const SizedBox(height: 6),
        SwitchListTile(
          key: const ValueKey('qt_include_images_switch'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _includeImages,
          title: const Text(
            'แสดงรูปภาพประกอบแบบบานในใบเสนอราคา (PDF)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          subtitle: const Text(
            'เพิ่มคอลัมน์รูปแบบบานข้างรายการทั้งแบบแยกราคาและแบบเหมา',
            style: TextStyle(fontSize: 11.5),
          ),
          onChanged: (v) => setState(() => _includeImages = v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('btn_qt_save_shop_defaults'),
            onPressed: _saveQuotationDefaultsAsShopDefault,
            icon: const Icon(Icons.bookmark_added_outlined, size: 16),
            label: const Text(
              'จำค่าตั้งต้นร้าน (รูปแบบ · รูปภาพ · VAT · เงื่อนไข)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLineSpecPreviewAndEditor(_EditableQtLine ln, int lineIdx) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_includeImages && (ln.imageAssetPath ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: InkWell(
                  onTap: () => showAluproImageZoomDialog(
                    context,
                    assetPath: ln.imageAssetPath!,
                    title: ln.label.isEmpty ? 'รูปแบบบาน' : ln.label,
                    subtitle: ln.sizeText.replaceAll('\n', ', '),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 54,
                    height: 54,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ToolkitColors.cardBorder),
                    ),
                    child: buildAssetOrFileImage(
                      ln.imageAssetPath!,
                      fit: BoxFit.contain,
                      cacheWidth: 162,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.window_outlined,
                        size: 24,
                        color: ToolkitColors.slateMuted,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ln.label.isEmpty ? '-' : ln.label,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                  if (ln.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      ln.subtitle,
                      style: const TextStyle(
                        fontSize: 12.2,
                        color: ToolkitColors.royalBlue,
                        height: 1.35,
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'ขนาด: ${ln.sizeText.replaceAll('\n', ', ')}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _CompactQtyStepper(
                          minusKey: ValueKey('qt_line_qty_minus_$lineIdx'),
                          valueKey: ValueKey('qt_line_qty_val_$lineIdx'),
                          plusKey: ValueKey('qt_line_qty_plus_$lineIdx'),
                          qty: ln.qty,
                          onMinus: ln.qty > 1
                              ? () => setState(() {
                                    ln.setQty(ln.qty - 1);
                                    if (!_lumpSumManuallyEdited &&
                                        _effectiveMaterialCost > 0) {
                                      _lumpSumCtrl.text = _breakdown
                                          .suggestedSellingPrice
                                          .toStringAsFixed(2);
                                    }
                                  })
                              : null,
                          onPlus: () => setState(() {
                            ln.setQty(ln.qty + 1);
                            if (!_lumpSumManuallyEdited &&
                                _effectiveMaterialCost > 0) {
                              _lumpSumCtrl.text = _breakdown
                                  .suggestedSellingPrice
                                  .toStringAsFixed(2);
                            }
                          }),
                          onTapNumber: () async {
                            final picked = await showDialog<int>(
                              context: context,
                              builder: (_) => _SingleIntQtyDialog(
                                title: ln.label.isEmpty
                                    ? 'กำหนดจำนวนชุด'
                                    : ln.label,
                                initialQty: ln.qty,
                              ),
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                ln.setQty(picked);
                                if (!_lumpSumManuallyEdited &&
                                    _effectiveMaterialCost > 0) {
                                  _lumpSumCtrl.text = _breakdown
                                      .suggestedSellingPrice
                                      .toStringAsFixed(2);
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: () =>
                  setState(() => ln.editingSpec = !ln.editingSpec),
              icon: Icon(
                ln.editingSpec ? Icons.expand_less : Icons.edit_note_rounded,
                size: 17,
              ),
              label: Text(
                ln.editingSpec ? 'พับเก็บ' : 'แก้สเปก',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        if (ln.editingSpec) ...[
          const SizedBox(height: 8),
          TextField(
            controller: ln.labelCtrl,
            decoration: const InputDecoration(
              labelText: 'ชื่อรายการหลัก',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: ln.subtitleCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'รายละเอียดโปรไฟล์ / ความหนา / กระจก / ตำแหน่ง',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => setState(() {
              ln.userCustomizedSubtitle = true;
            }),
          ),
        ],
      ],
    );
  }
}

// =============================================================================
// 2-State Quotation Preview Screen (Save First -> Unlock Share / Save / Print!)
// =============================================================================
class QuotationPreviewScreen extends StatefulWidget {
  final SavedQuotation quotation;
  final ShopInfo shopInfo;
  final bool isAlreadySaved;
  final int? editingQuotationId;

  const QuotationPreviewScreen({
    super.key,
    required this.quotation,
    required this.shopInfo,
    required this.isAlreadySaved,
    this.editingQuotationId,
  });

  @override
  State<QuotationPreviewScreen> createState() => _QuotationPreviewScreenState();
}

class _QuotationPreviewScreenState extends State<QuotationPreviewScreen> {
  late SavedQuotation _qt;
  late bool _isSaved;
  bool _saving = false;
  bool _didSaveOrUpdate = false;
  bool _openingEdit = false;
  bool _pdfActionBusy = false;
  bool _copyingLink = false;
  Uint8List? _pdfBytes;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _qt = widget.quotation;
    _isSaved = widget.isAlreadySaved;
    if (!_isStaffLoggedIn()) {
      _buildPdf();
    }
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
      setState(() {
        if (_isStaffLoggedIn()) {
          _pdfBytes = null;
        }
      });
    }
  }

  Future<void> _buildPdf() async {
    try {
      final bytes = await QuotationPdfGenerator.generate(
        quotation: _qt,
        shopInfo: widget.shopInfo,
      );
      if (!mounted) return;
      setState(() => _pdfBytes = bytes);
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถสร้างตัวอย่าง PDF ได้: $e');
      }
    }
  }

  Future<void> _sharePdf(String fileName) async {
    if (_pdfActionBusy || !_isSaved || _pdfBytes == null) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _pdfActionBusy = true);
    try {
      await Printing.sharePdf(bytes: _pdfBytes!, filename: fileName);
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถแชร์ PDF ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _pdfActionBusy = false);
    }
  }

  Future<void> _printPdf(String fileName) async {
    if (_pdfActionBusy || !_isSaved || _pdfBytes == null) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _pdfActionBusy = true);
    try {
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => _pdfBytes!,
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถพิมพ์/บันทึก PDF ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _pdfActionBusy = false);
    }
  }

  Future<SavedQuotation?> _persistQuotationInternal({
    bool asNewRevision = false,
    bool awaitPdfRebuild = true,
  }) async {
    if (_isSaved) return _qt;
    if (_saving) return null;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return null;
    }
    setState(() => _saving = true);
    try {
      final existing = await AppDatabase.instance
          .listQuotationsForProject(_qt.projectId);
      final editId = widget.editingQuotationId;
      final updateExisting = editId != null && !asNewRevision;

      final revTag = updateExisting
          ? 'แก้ไขล่าสุด ${DateFormat('dd/MM HH:mm').format(DateTime.now())}'
          : 'R${existing.length + 1}-${DateTime.now().millisecondsSinceEpoch}';

      String finalQtNumber = _qt.qtNumber;
      if (asNewRevision && editId != null) {
        final baseNo = _qt.qtNumber.replaceAll(RegExp(r'-R\d+$'), '');
        int revIdx = existing.length + 1;
        String candidate = '$baseNo-R$revIdx';
        while (await AppDatabase.instance.isQuotationNumberUsed(candidate)) {
          revIdx++;
          candidate = '$baseNo-R$revIdx';
        }
        finalQtNumber = candidate;
      } else if (!updateExisting &&
          await AppDatabase.instance.isQuotationNumberUsed(finalQtNumber)) {
        if (mounted) {
          showToolkitSnackBar(
            context,
            'เลขที่ใบเสนอราคา $finalQtNumber ถูกใช้งานแล้ว กรุณาใช้เลขที่ใหม่',
          );
        }
        return null;
      }

      final toSave = SavedQuotation(
        id: updateExisting ? editId : null,
        projectId: _qt.projectId,
        qtNumber: finalQtNumber,
        docTitle: _qt.docTitle,
        mode: _qt.mode,
        issueDate: _qt.issueDate,
        validUntil: _qt.validUntil,
        customerName: _qt.customerName,
        customerEntityType: _qt.customerEntityType,
        customerTaxId: _qt.customerTaxId,
        customerBranch: _qt.customerBranch,
        customerAddress: _qt.customerAddress,
        customerPostalCode: _qt.customerPostalCode,
        customerContactPerson: _qt.customerContactPerson,
        customerContact: _qt.customerContact,
        customerEmail: _qt.customerEmail,
        projectName: _qt.projectName,
        projectLocation: _qt.projectLocation,
        lines: _qt.lines,
        lumpSumPrice: _qt.lumpSumPrice,
        discount: _qt.discount,
        vatEnabled: _qt.vatEnabled,
        subtotal: _qt.subtotal,
        vatAmount: _qt.vatAmount,
        netTotal: _qt.netTotal,
        paymentTerms: _qt.paymentTerms,
        leadTime: _qt.leadTime,
        warranty: _qt.warranty,
        remarks: _qt.remarks,
        revisionTag: revTag,
        createdAt: DateTime.now(),
      );

      SavedQuotation persisted;
      if (updateExisting) {
        await AppDatabase.instance.updateQuotation(toSave);
        persisted = toSave;
      } else {
        final newId = await AppDatabase.instance.saveQuotation(toSave);
        persisted = SavedQuotation(
          id: newId,
          projectId: toSave.projectId,
          qtNumber: toSave.qtNumber,
          docTitle: toSave.docTitle,
          mode: toSave.mode,
          issueDate: toSave.issueDate,
          validUntil: toSave.validUntil,
          customerName: toSave.customerName,
          customerEntityType: toSave.customerEntityType,
          customerTaxId: toSave.customerTaxId,
          customerBranch: toSave.customerBranch,
          customerAddress: toSave.customerAddress,
          customerPostalCode: toSave.customerPostalCode,
          customerContactPerson: toSave.customerContactPerson,
          customerContact: toSave.customerContact,
          customerEmail: toSave.customerEmail,
          projectName: toSave.projectName,
          projectLocation: toSave.projectLocation,
          lines: toSave.lines,
          lumpSumPrice: toSave.lumpSumPrice,
          discount: toSave.discount,
          vatEnabled: toSave.vatEnabled,
          subtotal: toSave.subtotal,
          vatAmount: toSave.vatAmount,
          netTotal: toSave.netTotal,
          paymentTerms: toSave.paymentTerms,
          leadTime: toSave.leadTime,
          warranty: toSave.warranty,
          remarks: toSave.remarks,
          revisionTag: toSave.revisionTag,
          createdAt: toSave.createdAt,
        );
      }

      await AppDatabase.instance.saveProjectQuotationCustomerDraft(
        persisted.projectId,
        ProjectQuotationCustomerDraft(
          docTitle: persisted.docTitle,
          customerName: persisted.customerName,
          customerEntityType: persisted.customerEntityType,
          customerTaxId: persisted.customerTaxId,
          customerBranch: persisted.customerBranch,
          customerAddress: persisted.customerAddress,
          customerPostalCode: persisted.customerPostalCode,
          customerContactPerson: persisted.customerContactPerson,
          customerContact: persisted.customerContact,
          customerEmail: persisted.customerEmail,
          projectName: persisted.projectName,
          projectLocation: persisted.projectLocation,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ),
        syncProjectCustomerColumns: true,
        recordGlobalHistory: true,
      );

      if (awaitPdfRebuild) {
        final bytes = await QuotationPdfGenerator.generate(
          quotation: persisted,
          shopInfo: widget.shopInfo,
        );
        if (!mounted) return persisted;
        setState(() {
          _qt = persisted;
          _isSaved = true;
          _didSaveOrUpdate = true;
          _pdfBytes = bytes;
        });
      } else {
        if (!mounted) return persisted;
        setState(() {
          _qt = persisted;
          _isSaved = true;
          _didSaveOrUpdate = true;
        });
        unawaited(_buildPdf());
      }

      if (mounted) {
        showToolkitSnackBar(
          context,
          updateExisting
              ? 'อัปเดตใบเสนอราคา ${_qt.qtNumber} แล้ว'
              : 'บันทึกใบเสนอราคา ${_qt.qtNumber} แล้ว',
        );
      }
      return persisted;
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกใบเสนอราคาได้: $e');
      }
      return null;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveQuotationNow({bool asNewRevision = false}) async {
    await _persistQuotationInternal(
      asNewRevision: asNewRevision,
      awaitPdfRebuild: true,
    );
  }

  Future<void> _copyShareLinkNow() async {
    if (_copyingLink || _saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }

    SavedQuotation targetQt = _qt;
    if (!_isSaved) {
      final saved = await _persistQuotationInternal(
        asNewRevision: false,
        awaitPdfRebuild: false,
      );
      if (saved == null || !mounted) return;
      targetQt = saved;
    }

    setState(() => _copyingLink = true);
    try {
      final res =
          await CloudSyncService.instance.publishSavedQuotationShareLink(
        targetQt,
      );
      if (!mounted) return;
      if (!res.ok || res.shareUrl.isEmpty) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      await copyAndShowShareLinkSheet(
        context,
        docTitle: 'ใบเสนอราคา ${targetQt.qtNumber} — ${targetQt.customerName}',
        shareUrl: res.shareUrl,
        shareText: res.shareText,
      );
    } finally {
      if (mounted) setState(() => _copyingLink = false);
    }
  }

  Future<void> _openEditSavedQuotation() async {
    if (_openingEdit || _saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _openingEdit = true);
    try {
      final proj = await AppDatabase.instance.getProject(_qt.projectId);
      final targetProj = proj ??
          SavedProject(
            id: _qt.projectId,
            name: _qt.projectName,
            createdAt: _qt.createdAt,
            updatedAt: _qt.createdAt,
          );
      final costCtx = await _computeProjectQuotationCostContext(targetProj);
      if (!mounted) return;
      final updated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => QuotationBuilderScreen(
            project: targetProj,
            shopInfo: widget.shopInfo,
            estimatedAluminumCost: costCtx.estimatedMaterialCost,
            itemMaterialCosts: costCtx.itemMaterialCosts,
            initialAluminumThickness: costCtx.selectedThickness,
            initialAluminumColor: costCtx.selectedColor,
            initialGlassKey:
                costCtx.includeGlass ? costCtx.selectedGlassKey : null,
            useItemOwnMaterialSpecs: costCtx.useItemOwnMaterialSpecs,
            openingAreaSqM: costCtx.openingAreaSqM,
            initialProfitPercent: costCtx.profitPercent,
            initialProfitBaseMode: costCtx.profitBaseMode,
            initialLaborMode: costCtx.laborMode,
            initialLaborRate: costCtx.laborRate,
            editingQuotation: _qt,
          ),
        ),
      );
      if (updated == true && mounted) {
        _didSaveOrUpdate = true;
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถเปิดหน้าแก้ไขใบเสนอราคาได้: $e');
      }
    } finally {
      if (mounted) setState(() => _openingEdit = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(context, _qt.qtNumber);
    }
    final fileName = '${_qt.qtNumber}.pdf';
    final isUpdatingExisting = widget.editingQuotationId != null;
    return PopScope(
      canPop: !_saving && !_didSaveOrUpdate,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _saving) return;
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop(_didSaveOrUpdate);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_qt.qtNumber),
          actions: [
            if (!_isSaved)
              IconButton(
                tooltip: isUpdatingExisting
                    ? 'บันทึกทับฉบับเดิม'
                    : 'บันทึกใบเสนอราคา',
                onPressed: _saving
                    ? null
                    : () => _saveQuotationNow(asNewRevision: false),
                icon: const Icon(
                  Icons.check_circle_rounded,
                  color: ToolkitColors.successGreen,
                ),
              )
            else
              IconButton(
                key: const ValueKey('qt_preview_edit_btn'),
                tooltip: 'แก้ไขใบเสนอราคา',
                onPressed: _openingEdit ? null : _openEditSavedQuotation,
                icon: const Icon(Icons.edit_note_rounded),
              ),
            IconButton(
              key: const ValueKey('qt_preview_appbar_copy_link_btn'),
              tooltip: 'คัดลอกลิงก์ (วางใน LINE / LINE@)',
              onPressed: (_saving || _copyingLink) ? null : _copyShareLinkNow,
              icon: const Icon(
                Icons.link_rounded,
                color: ToolkitColors.lineGreen,
              ),
            ),
            IconButton(
              tooltip: 'แชร์ PDF',
              onPressed: (_isSaved && _pdfBytes != null && !_pdfActionBusy)
                  ? () => _sharePdf(fileName)
                  : null,
              icon: const Icon(Icons.share_outlined),
            ),
            IconButton(
              tooltip: 'พิมพ์ / บันทึก PDF',
              onPressed: (_isSaved && _pdfBytes != null && !_pdfActionBusy)
                  ? () => _printPdf(fileName)
                  : null,
              icon: const Icon(Icons.print_outlined),
            ),
          ],
        ),
        body: Column(
          children: [
            // State 1 Warning Banner (Unsaved Preview)
            if (!_isSaved)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                color: const Color(0xFFFEF3C7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: ToolkitColors.vipGoldText,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isUpdatingExisting
                                ? 'กำลังดูตัวอย่างฉบับแก้ไข กดบันทึกเพื่ออัปเดตเอกสารก่อนแชร์หรือพิมพ์'
                                : 'กำลังดูตัวอย่าง กรุณาตรวจเอกสารแล้วกดบันทึกก่อนแชร์ บันทึก PDF หรือพิมพ์',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: ToolkitColors.vipGoldText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton(
                          key: const ValueKey('qt_preview_save_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.successGreen,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: _saving
                              ? null
                              : () => _saveQuotationNow(asNewRevision: false),
                          child: Text(
                            isUpdatingExisting
                                ? 'บันทึกทับฉบับเดิม'
                                : 'บันทึกใบเสนอราคา',
                          ),
                        ),
                        FilledButton.icon(
                          key: const ValueKey(
                              'qt_preview_save_and_copy_link_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.lineGreen,
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed:
                              (_saving || _copyingLink) ? null : _copyShareLinkNow,
                          icon: const Icon(Icons.link_rounded, size: 16),
                          label: const Text('บันทึก & คัดลอกลิงก์ (LINE@)'),
                        ),
                        if (isUpdatingExisting)
                          OutlinedButton(
                            key: const ValueKey('qt_preview_save_rev_btn'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: ToolkitColors.deepNavy,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _saving
                                ? null
                                : () => _saveQuotationNow(asNewRevision: true),
                            child: const Text('บันทึกเป็นฉบับใหม่ (Rev)'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

            Expanded(
              child: _pdfBytes == null
                  ? const Center(child: CircularProgressIndicator())
                  : PdfPreview(
                      build: (_) async => _pdfBytes!,
                      pdfFileName: fileName,
                      allowPrinting: _isSaved,
                      allowSharing: _isSaved,
                      canChangeOrientation: false,
                      canChangePageFormat: false,
                      canDebug: false,
                    ),
            ),

            // State 2 Unlocked Bottom Bar (Instant Copy Link for LINE / LINE@ + Share PDF + Print)
            if (_isSaved)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border:
                      Border(top: BorderSide(color: ToolkitColors.cardBorder)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const ValueKey('qt_preview_copy_link_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.lineGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: _copyingLink ? null : _copyShareLinkNow,
                          icon: _copyingLink
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.link_rounded, size: 19),
                          label: Text(
                            _copyingLink
                                ? 'กำลังสร้างลิงก์แชร์...'
                                : 'คัดลอกลิงก์ส่งลูกค้า (วางใน LINE / LINE@)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: ToolkitColors.deepNavy,
                              side: const BorderSide(
                                  color: ToolkitColors.cardBorder),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 11),
                            ),
                            onPressed:
                                _openingEdit ? null : _openEditSavedQuotation,
                            icon:
                                const Icon(Icons.edit_note_rounded, size: 18),
                            label: const Text('แก้ไข'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: ToolkitColors.deepNavy,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                              ),
                              onPressed: (_pdfActionBusy || _pdfBytes == null)
                                  ? null
                                  : () => _sharePdf(fileName),
                              icon: const Icon(Icons.share_outlined, size: 18),
                              label: const Text('แชร์ PDF'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: ToolkitColors.royalBlue,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                              ),
                              onPressed: (_pdfActionBusy || _pdfBytes == null)
                                  ? null
                                  : () => _printPdf(fileName),
                              icon: const Icon(Icons.print_outlined, size: 18),
                              label: const Text('บันทึก / พิมพ์'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Quotation History Screen (ประวัติใบเสนอราคา — R1-... Cards + Edit Button)
// =============================================================================
class QuotationHistoryScreen extends StatefulWidget {
  final int projectId;

  const QuotationHistoryScreen({super.key, required this.projectId});

  @override
  State<QuotationHistoryScreen> createState() => _QuotationHistoryScreenState();
}

class _QuotationHistoryScreenState extends State<QuotationHistoryScreen> {
  List<SavedQuotation> _list = [];
  ShopInfo _shop = const ShopInfo();
  bool _loading = true;
  bool _openingEdit = false;
  bool _copyingLink = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _load();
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
      _load();
    }
  }

  Future<void> _load() async {
    final qts =
        await AppDatabase.instance.listQuotationsForProject(widget.projectId);
    final shop = await AppDatabase.instance.getShopInfo();
    if (!mounted) return;
    setState(() {
      _list = qts;
      _shop = shop;
      _loading = false;
    });
  }

  Future<void> _editQuotation(SavedQuotation q) async {
    if (_openingEdit) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _openingEdit = true);
    try {
      final proj = await AppDatabase.instance.getProject(widget.projectId);
      final targetProj = proj ??
          SavedProject(
            id: widget.projectId,
            name: q.projectName,
            createdAt: q.createdAt,
            updatedAt: q.createdAt,
          );
      final costCtx = await _computeProjectQuotationCostContext(targetProj);
      if (!mounted) return;
      final updated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => QuotationBuilderScreen(
            project: targetProj,
            shopInfo: _shop,
            estimatedAluminumCost: costCtx.estimatedMaterialCost,
            itemMaterialCosts: costCtx.itemMaterialCosts,
            initialAluminumThickness: costCtx.selectedThickness,
            initialAluminumColor: costCtx.selectedColor,
            initialGlassKey:
                costCtx.includeGlass ? costCtx.selectedGlassKey : null,
            useItemOwnMaterialSpecs: costCtx.useItemOwnMaterialSpecs,
            openingAreaSqM: costCtx.openingAreaSqM,
            initialProfitPercent: costCtx.profitPercent,
            initialProfitBaseMode: costCtx.profitBaseMode,
            initialLaborMode: costCtx.laborMode,
            initialLaborRate: costCtx.laborRate,
            editingQuotation: q,
          ),
        ),
      );
      if (updated == true && mounted) _load();
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถเปิดหน้าแก้ไขใบเสนอราคาได้: $e');
      }
    } finally {
      if (mounted) setState(() => _openingEdit = false);
    }
  }

  Future<void> _duplicateQuotation(SavedQuotation q) async {
    if (_openingEdit) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _openingEdit = true);
    try {
      final proj = await AppDatabase.instance.getProject(widget.projectId);
      final targetProj = proj ??
          SavedProject(
            id: widget.projectId,
            name: q.projectName,
            createdAt: q.createdAt,
            updatedAt: q.createdAt,
          );
      final costCtx = await _computeProjectQuotationCostContext(targetProj);
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => QuotationBuilderScreen(
            project: targetProj,
            shopInfo: _shop,
            estimatedAluminumCost: costCtx.estimatedMaterialCost,
            itemMaterialCosts: costCtx.itemMaterialCosts,
            initialAluminumThickness: costCtx.selectedThickness,
            initialAluminumColor: costCtx.selectedColor,
            initialGlassKey:
                costCtx.includeGlass ? costCtx.selectedGlassKey : null,
            useItemOwnMaterialSpecs: costCtx.useItemOwnMaterialSpecs,
            openingAreaSqM: costCtx.openingAreaSqM,
            initialProfitPercent: costCtx.profitPercent,
            initialProfitBaseMode: costCtx.profitBaseMode,
            initialLaborMode: costCtx.laborMode,
            initialLaborRate: costCtx.laborRate,
            duplicateFromQuotation: q,
          ),
        ),
      );
      if (saved == true && mounted) _load();
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถสร้างซ้ำใบเสนอราคาได้: $e');
      }
    } finally {
      if (mounted) setState(() => _openingEdit = false);
    }
  }

  Future<void> _deleteQuotation(SavedQuotation q) async {
    if (q.id == null) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบใบเสนอราคา'),
        content: Text(
          'ยืนยันลบใบเสนอราคา ${q.qtNumber} (ลูกค้า: ${q.customerName}) ออกจากประวัติใช่ไหม?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันลบ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppDatabase.instance.deleteQuotation(q.id!);
    if (!mounted) return;
    showToolkitSnackBar(context, 'ลบใบเสนอราคา ${q.qtNumber} เรียบร้อยแล้ว');
    await _load();
  }

  Future<void> _copyHistoryQuotationLink(SavedQuotation q) async {
    if (_copyingLink) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _copyingLink = true);
    try {
      final res =
          await CloudSyncService.instance.publishSavedQuotationShareLink(q);
      if (!mounted) return;
      if (!res.ok || res.shareUrl.isEmpty) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      await copyAndShowShareLinkSheet(
        context,
        docTitle: 'ใบเสนอราคา ${q.qtNumber} — ${q.customerName}',
        shareUrl: res.shareUrl,
        shareText: res.shareText,
      );
    } finally {
      if (mounted) setState(() => _copyingLink = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(context, 'ประวัติใบเสนอราคา');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ประวัติใบเสนอราคา')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _list.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(
                          Icons.receipt_long_outlined,
                          size: 48,
                          color: ToolkitColors.slateMuted,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'ยังไม่มีประวัติใบเสนอราคา',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: ToolkitColors.slateDark,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'เมื่อออกใบเสนอราคาจากโปรเจกต์ ระบบจะเก็บประวัติไว้ที่นี่เพื่อให้แก้ไข สร้างซ้ำ หรือลบได้',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final q = _list[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final changed = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => QuotationPreviewScreen(
                          quotation: q,
                          shopInfo: _shop,
                          isAlreadySaved: true,
                        ),
                      ),
                    );
                    if (changed == true) _load();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ToolkitColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    q.qtNumber,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.royalBlue,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${q.modeThaiLabel} · ลูกค้า: ${q.customerName}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${q.revisionTag} · วันที่ออก ${q.issueDate}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '฿${_moneyFmt.format(q.netTotal)}',
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              key: ValueKey('qt_hist_copy_link_$i'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: ToolkitColors.lineGreenDark,
                                backgroundColor: const Color(0xFFF0FDF4),
                                side: const BorderSide(
                                  color: Color(0xFF6EE7B7),
                                ),
                              ),
                              onPressed: _copyingLink
                                  ? null
                                  : () => _copyHistoryQuotationLink(q),
                              icon: const Icon(Icons.link_rounded, size: 15),
                              label: const Text(
                                'คัดลอกลิงก์ (LINE@)',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: ValueKey('qt_hist_edit_$i'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: ToolkitColors.royalBlue,
                                side: BorderSide(
                                  color: ToolkitColors.royalBlue
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              onPressed: _openingEdit
                                  ? null
                                  : () => _editQuotation(q),
                              icon: const Icon(Icons.edit_note_rounded,
                                  size: 15),
                              label: const Text(
                                'แก้ไข',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: ValueKey('qt_hist_dup_$i'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: const Color(0xFF0E7490),
                                side: const BorderSide(
                                  color: Color(0xFF67E8F9),
                                ),
                              ),
                              onPressed: _openingEdit
                                  ? null
                                  : () => _duplicateQuotation(q),
                              icon: const Icon(Icons.copy_all_rounded,
                                  size: 15),
                              label: const Text(
                                'สร้างซ้ำ',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: ValueKey('qt_hist_del_$i'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: const Color(0xFFDC2626),
                                side: const BorderSide(
                                  color: Color(0xFFFCA5A5),
                                ),
                              ),
                              onPressed: q.id == null
                                  ? null
                                  : () => _deleteQuotation(q),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 15),
                              label: const Text(
                                'ลบ',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// =============================================================================
// Reusable Compact Quantity Stepper & Multi-Row Qty Editor Dialog
// =============================================================================
class _CompactQtyStepper extends StatelessWidget {
  final Key? minusKey;
  final Key? valueKey;
  final Key? plusKey;
  final int qty;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final VoidCallback? onTapNumber;

  const _CompactQtyStepper({
    this.minusKey,
    this.valueKey,
    this.plusKey,
    required this.qty,
    this.onMinus,
    this.onPlus,
    this.onTapNumber,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: minusKey,
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(7)),
            onTap: onMinus,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Icon(
                Icons.remove_rounded,
                size: 16,
                color: onMinus != null
                    ? ToolkitColors.deepNavy
                    : ToolkitColors.cardBorder,
              ),
            ),
          ),
          InkWell(
            key: valueKey,
            onTap: onTapNumber,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: const BoxDecoration(
                border: Border.symmetric(
                  vertical: BorderSide(color: ToolkitColors.cardBorder),
                ),
              ),
              child: Text(
                '$qty ชุด',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.royalBlue,
                ),
              ),
            ),
          ),
          InkWell(
            key: plusKey,
            borderRadius:
                const BorderRadius.horizontal(right: Radius.circular(7)),
            onTap: onPlus,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Icon(
                Icons.add_rounded,
                size: 16,
                color: ToolkitColors.royalBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectItemQtyDialog extends StatefulWidget {
  final SavedProjectItem item;

  const _ProjectItemQtyDialog({required this.item});

  @override
  State<_ProjectItemQtyDialog> createState() => _ProjectItemQtyDialogState();
}

class _ProjectItemQtyDialogState extends State<_ProjectItemQtyDialog> {
  late final List<TextEditingController> _ctrls;

  @override
  void initState() {
    super.initState();
    _ctrls = widget.item.sizeRows
        .map((r) => TextEditingController(text: r.qty.toString()))
        .toList();
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('กำหนดจำนวนชุด · ${widget.item.patternTitle}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ปรับจำนวนชุดได้ทันที ระบบจะคำนวณระยะตัด จัดเส้น และต้นทุนใหม่ให้อัตโนมัติ',
              style: TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
            ),
            const SizedBox(height: 12),
            ...List.generate(widget.item.sizeRows.length, (i) {
              final r = widget.item.sizeRows[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ขนาด #${i + 1}: ${FormulaEvaluator.formatMm(r.widthMm)} × ${FormulaEvaluator.formatMm(r.heightMm)} มม.',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 82,
                      child: TextField(
                        key: ValueKey('qty_dialog_input_$i'),
                        controller: _ctrls[i],
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          labelText: 'ชุด',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          key: const ValueKey('qty_dialog_save_btn'),
          onPressed: () {
            final qtys = _ctrls
                .map((c) => (int.tryParse(c.text.trim()) ?? 1).clamp(1, 9999))
                .toList();
            Navigator.pop(context, qtys);
          },
          child: const Text('บันทึกจำนวนชุด'),
        ),
      ],
    );
  }
}

class _SingleIntQtyDialog extends StatefulWidget {
  final String title;
  final int initialQty;

  const _SingleIntQtyDialog({
    required this.title,
    required this.initialQty,
  });

  @override
  State<_SingleIntQtyDialog> createState() => _SingleIntQtyDialogState();
}

class _SingleIntQtyDialogState extends State<_SingleIntQtyDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialQty.toString());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        decoration: const InputDecoration(
          labelText: 'จำนวนชุด *',
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: () {
            final v = (int.tryParse(_ctrl.text.trim()) ?? widget.initialQty)
                .clamp(1, 9999);
            Navigator.pop(context, v);
          },
          child: const Text('ตกลง'),
        ),
      ],
    );
  }
}

class _EditProjectMetaDialog extends StatefulWidget {
  final SavedProject project;

  const _EditProjectMetaDialog({required this.project});

  @override
  State<_EditProjectMetaDialog> createState() => _EditProjectMetaDialogState();
}

class _EditProjectMetaDialogState extends State<_EditProjectMetaDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _noteCtrl;
  String _custEntityType = 'INDIVIDUAL';
  final TextEditingController _custNameCtrl = TextEditingController();
  final TextEditingController _custTaxIdCtrl = TextEditingController();
  final TextEditingController _custBranchCtrl =
      TextEditingController(text: 'สำนักงานใหญ่');
  final TextEditingController _custAddrCtrl = TextEditingController();
  final TextEditingController _custPostalCtrl = TextEditingController();
  final TextEditingController _custPhoneCtrl = TextEditingController();
  final TextEditingController _projLocCtrl = TextEditingController();
  bool _lookingUpTaxId = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.project.name);
    _noteCtrl = TextEditingController(text: widget.project.note);
    _custNameCtrl.text = widget.project.customerName;
    _custAddrCtrl.text = widget.project.customerAddress;
    _custPhoneCtrl.text = widget.project.customerPhone;
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    if (widget.project.id == null || _isStaffLoggedIn()) return;
    try {
      final draft = await AppDatabase.instance
          .getProjectQuotationCustomerDraft(widget.project.id!);
      if (!mounted || draft == null) return;
      setState(() {
        if (draft.customerEntityType.trim().isNotEmpty) {
          _custEntityType = draft.customerEntityType.trim();
        } else if (draft.customerTaxId.trim().isNotEmpty ||
            ThaiCustomerHeaderFormatter.isLikelyCorporateName(
              draft.customerName,
            )) {
          _custEntityType = 'CORPORATE';
        }
        if (draft.customerName.trim().isNotEmpty &&
            draft.customerName.trim() != widget.project.name.trim()) {
          _custNameCtrl.text = draft.customerName.trim();
        }
        if (draft.customerTaxId.trim().isNotEmpty) {
          _custTaxIdCtrl.text = draft.customerTaxId.trim();
        }
        if (draft.customerBranch.trim().isNotEmpty) {
          _custBranchCtrl.text = draft.customerBranch.trim();
        }
        if (draft.customerAddress.trim().isNotEmpty) {
          _custAddrCtrl.text = draft.customerAddress.trim();
        }
        if (draft.customerPostalCode.trim().isNotEmpty) {
          _custPostalCtrl.text = draft.customerPostalCode.trim();
        }
        if (draft.customerContact.trim().isNotEmpty) {
          _custPhoneCtrl.text = draft.customerContact.trim();
        }
        if (draft.projectLocation.trim().isNotEmpty) {
          _projLocCtrl.text = draft.projectLocation.trim();
        }
      });
    } catch (_) {}
  }

  Future<void> _openCustomerHistoryPicker() async {
    if (_isStaffLoggedIn()) return;
    final history = await AppDatabase.instance.listSavedCustomerHistory();
    if (!mounted) return;
    if (history.isEmpty) {
      showToolkitSnackBar(
        context,
        'ยังไม่มีประวัติลูกค้าเดิม — กรอกข้อมูลด้านล่างแล้วบันทึกได้เลยครับ',
      );
      return;
    }
    final picked = await showModalBottomSheet<SavedCustomerHistoryEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CustomerHistoryPickerSheet(entries: history),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custEntityType = picked.customerEntityType.isNotEmpty
          ? picked.customerEntityType
          : (picked.customerTaxId.isNotEmpty ||
                  ThaiCustomerHeaderFormatter.isLikelyCorporateName(
                    picked.customerName,
                  )
              ? 'CORPORATE'
              : 'INDIVIDUAL');
      _custNameCtrl.text = picked.customerName;
      _custTaxIdCtrl.text = picked.customerTaxId;
      if (picked.customerBranch.isNotEmpty) {
        _custBranchCtrl.text = picked.customerBranch;
      }
      _custAddrCtrl.text = picked.customerAddress;
      _custPostalCtrl.text = picked.customerPostalCode;
      _custPhoneCtrl.text = picked.customerContact;
      if (picked.projectLocation.trim().isNotEmpty &&
          _projLocCtrl.text.trim().isEmpty) {
        _projLocCtrl.text = picked.projectLocation.trim();
      }
    });
  }

  Future<void> _lookupCustomerByTaxId() async {
    if (_lookingUpTaxId || _isStaffLoggedIn()) return;
    final clean = ThaiTaxLookupService.sanitizeTaxId(_custTaxIdCtrl.text);
    if (!ThaiTaxLookupService.isValid13DigitTaxId(clean)) {
      showToolkitSnackBar(
        context,
        'กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลักก่อนกดค้นหา',
      );
      return;
    }
    setState(() => _lookingUpTaxId = true);
    try {
      final res = await ThaiTaxLookupService.instance.lookupByTaxId(clean);
      if (!mounted) return;
      if (!res.ok || res.profile == null) {
        showToolkitSnackBar(context, res.message);
        return;
      }
      final p = res.profile!;
      setState(() {
        _custEntityType = 'CORPORATE';
        _custTaxIdCtrl.text = p.taxId;
        _custNameCtrl.text = p.companyName;
        _custBranchCtrl.text =
            p.branchName.isNotEmpty ? p.branchName : 'สำนักงานใหญ่';
        _custAddrCtrl.text = p.streetAddress;
        _custPostalCtrl.text = p.postalCode;
        if (p.phone.isNotEmpty && _custPhoneCtrl.text.trim().isEmpty) {
          _custPhoneCtrl.text = p.phone;
        }
      });
      showToolkitSnackBar(context, res.message);
    } finally {
      if (mounted) setState(() => _lookingUpTaxId = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    _custNameCtrl.dispose();
    _custTaxIdCtrl.dispose();
    _custBranchCtrl.dispose();
    _custAddrCtrl.dispose();
    _custPostalCtrl.dispose();
    _custPhoneCtrl.dispose();
    _projLocCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStaff = _isStaffLoggedIn();
    final isCorporate = _custEntityType == 'CORPORATE' ||
        _custTaxIdCtrl.text.trim().isNotEmpty ||
        ThaiCustomerHeaderFormatter.isLikelyCorporateName(_custNameCtrl.text);

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        title: const Text('แก้ไขข้อมูลโปรเจกต์และลูกค้า'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('edit_proj_name_input'),
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อโปรเจกต์ / หน้างาน *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          const Text(
                            'ข้อมูลลูกค้าและที่อยู่',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: ToolkitColors.deepNavy,
                            ),
                          ),
                          if (!isStaff)
                            OutlinedButton.icon(
                              key: const ValueKey(
                                  'edit_proj_btn_pick_customer_history'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed:
                                  _saving ? null : _openCustomerHistoryPicker,
                              icon:
                                  const Icon(Icons.history_rounded, size: 14),
                              label: const Text(
                                'ดึงประวัติลูกค้าเดิม',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (!isStaff) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text(
                                'บุคคลธรรมดา',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: !isCorporate,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _custEntityType = 'INDIVIDUAL'),
                            ),
                            ChoiceChip(
                              label: const Text(
                                'นิติบุคคล (บริษัท/หจก.)',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: isCorporate,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _custEntityType = 'CORPORATE'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                key: const ValueKey('edit_proj_cust_tax_id'),
                                controller: _custTaxIdCtrl,
                                enabled: !_saving && !_lookingUpTaxId,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'เลขผู้เสียภาษี 13 หลัก',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            FilledButton.tonalIcon(
                              key: const ValueKey('edit_proj_btn_tax_lookup'),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                              ),
                              onPressed: (_saving || _lookingUpTaxId)
                                  ? null
                                  : _lookupCustomerByTaxId,
                              icon: _lookingUpTaxId
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.manage_search_rounded,
                                      size: 17,
                                    ),
                              label: const Text(
                                'ค้นหาบริษัท',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('edit_proj_cust_name'),
                        controller: _custNameCtrl,
                        enabled: !_saving,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: isStaff
                              ? 'ชื่อลูกค้า'
                              : 'ชื่อลูกค้า / ชื่อบริษัท',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('edit_proj_cust_address'),
                        controller: _custAddrCtrl,
                        enabled: !_saving,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: isStaff
                              ? 'ที่อยู่ลูกค้า / สถานที่ติดตั้ง'
                              : 'ที่อยู่ลูกค้า',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                      if (!isStaff) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const ValueKey('edit_proj_cust_postal'),
                                controller: _custPostalCtrl,
                                enabled: !_saving,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'รหัสไปรษณีย์',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                            if (isCorporate) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('edit_proj_cust_branch'),
                                  controller: _custBranchCtrl,
                                  enabled: !_saving,
                                  decoration: const InputDecoration(
                                    labelText: 'สาขา',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('edit_proj_cust_phone'),
                        controller: _custPhoneCtrl,
                        enabled: !_saving,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'เบอร์โทรศัพท์ติดต่อ',
                          border: OutlineInputBorder(),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                      if (!isStaff) ...[
                        const SizedBox(height: 8),
                        TextField(
                          key: const ValueKey('edit_proj_location'),
                          controller: _projLocCtrl,
                          enabled: !_saving,
                          decoration: const InputDecoration(
                            labelText:
                                'สถานที่ติดตั้ง (ถ้าต่างจากที่อยู่ลูกค้า)',
                            border: OutlineInputBorder(),
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'โน้ตเพิ่มเติม',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            key: const ValueKey('edit_proj_btn_save'),
            onPressed: _saving
                ? null
                : () async {
                    if (_nameCtrl.text.trim().isEmpty &&
                        _custNameCtrl.text.trim().isEmpty) {
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      final pid = widget.project.id!;
                      final effectiveName = _nameCtrl.text.trim().isNotEmpty
                          ? _nameCtrl.text.trim()
                          : _custNameCtrl.text.trim();
                      final cleanCust = _custNameCtrl.text.trim();
                      final cleanAddr = _custAddrCtrl.text.trim();
                      final cleanPostal =
                          isStaff ? '' : _custPostalCtrl.text.trim();
                      final fullAddr = (cleanPostal.isNotEmpty &&
                              cleanAddr.isNotEmpty &&
                              !cleanAddr.endsWith(cleanPostal))
                          ? '$cleanAddr $cleanPostal'
                          : (cleanAddr.isNotEmpty ? cleanAddr : cleanPostal);
                      final cleanPhone = _custPhoneCtrl.text.trim();

                      await AppDatabase.instance.updateProjectMeta(
                        pid,
                        name: effectiveName,
                        note: _noteCtrl.text.trim(),
                        customerName: cleanCust,
                        customerPhone: cleanPhone,
                        customerAddress: fullAddr,
                      );

                      if (!isStaff) {
                        final prevDraft = await AppDatabase.instance
                            .getProjectQuotationCustomerDraft(pid);
                        await AppDatabase.instance
                            .saveProjectQuotationCustomerDraft(
                          pid,
                          ProjectQuotationCustomerDraft(
                            docTitle: prevDraft?.docTitle ?? '',
                            customerEntityType: _custEntityType,
                            customerName: cleanCust,
                            customerTaxId: _custTaxIdCtrl.text.trim(),
                            customerBranch:
                                _custBranchCtrl.text.trim().isNotEmpty
                                    ? _custBranchCtrl.text.trim()
                                    : 'สำนักงานใหญ่',
                            customerAddress: cleanAddr,
                            customerPostalCode: cleanPostal,
                            customerContactPerson:
                                prevDraft?.customerContactPerson ?? '',
                            customerContact: cleanPhone,
                            customerEmail: prevDraft?.customerEmail ?? '',
                            projectName: effectiveName,
                            projectLocation: _projLocCtrl.text.trim(),
                          ),
                          syncProjectCustomerColumns: true,
                          recordGlobalHistory: true,
                        );
                      }

                      if (context.mounted &&
                          ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.pop(context, true);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                            context, 'ไม่สามารถบันทึกข้อมูลโปรเจกต์ได้: $e');
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }
}

class _DuplicateProjectDialogResult {
  final String name;
  final bool copyCustomer;
  final bool openAfterCopy;

  const _DuplicateProjectDialogResult({
    required this.name,
    required this.copyCustomer,
    required this.openAfterCopy,
  });
}

class _DuplicateProjectDialog extends StatefulWidget {
  final SavedProject project;
  final bool showCopyOnlyButton;
  final bool showCopyCustomerCheckbox;

  const _DuplicateProjectDialog({
    required this.project,
    required this.showCopyOnlyButton,
    required this.showCopyCustomerCheckbox,
  });

  @override
  State<_DuplicateProjectDialog> createState() =>
      _DuplicateProjectDialogState();
}

class _DuplicateProjectDialogState extends State<_DuplicateProjectDialog> {
  late final TextEditingController _nameCtrl;
  bool _copyCustomer = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: '${widget.project.name} (สำเนา)');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('สร้างซ้ำ / คัดลอกโปรเจกต์'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'คัดลอกรายการช่องเปิดทั้งหมด (${widget.project.items.length} รายการ) พร้อมขนาดกว้าง×สูงเดิม โดยไม่ต้องคีย์ใหม่ (สามารถเข้าไปเปลี่ยนแบรนด์/รุ่นในขนาดเดิมได้ทันที)',
              style: const TextStyle(
                fontSize: 12.5,
                color: ToolkitColors.slateMuted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('dup_proj_name_field'),
              controller: _nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'ชื่อโปรเจกต์ใหม่',
                hintText: 'เช่น สุขุมวิท43 - ALUFRAME Euro',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (widget.showCopyCustomerCheckbox) ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _copyCustomer,
                onChanged: (v) => setState(() => _copyCustomer = v ?? true),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'คัดลอกข้อมูลลูกค้าและการตั้งค่าราคาเดิมมาด้วย',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('ยกเลิก'),
        ),
        if (widget.showCopyOnlyButton)
          OutlinedButton(
            key: const ValueKey('dup_proj_btn_copy_only'),
            onPressed: () => Navigator.pop(
              context,
              _DuplicateProjectDialogResult(
                name: _nameCtrl.text.trim(),
                copyCustomer: _copyCustomer,
                openAfterCopy: false,
              ),
            ),
            child: const Text('คัดลอกไว้ก่อน'),
          ),
        FilledButton.icon(
          key: const ValueKey('dup_proj_btn_copy_and_open'),
          style: FilledButton.styleFrom(
            backgroundColor: ToolkitColors.royalBlue,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(
            context,
            _DuplicateProjectDialogResult(
              name: _nameCtrl.text.trim(),
              copyCustomer: _copyCustomer,
              openAfterCopy: true,
            ),
          ),
          icon: const Icon(Icons.copy_all_rounded, size: 17),
          label: const Text('คัดลอกและเปิดทันที'),
        ),
      ],
    );
  }
}

class _EditItemMetaDialog extends StatefulWidget {
  final SavedProjectItem item;

  const _EditItemMetaDialog({required this.item});

  @override
  State<_EditItemMetaDialog> createState() => _EditItemMetaDialogState();
}

class _EditItemMetaDialogState extends State<_EditItemMetaDialog> {
  late final TextEditingController _refCtrl;
  late final TextEditingController _locCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _refCtrl = TextEditingController(text: widget.item.refCode);
    _locCtrl = TextEditingController(text: widget.item.installLocation);
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    _locCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('เลขอ้างอิง & ตำแหน่งติดตั้ง'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _refCtrl,
                decoration: const InputDecoration(
                  labelText: 'รหัสอ้างอิงบาน (เช่น D1, W1)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _locCtrl,
                decoration: const InputDecoration(
                  labelText: 'ตำแหน่งติดตั้ง (เช่น ชั้น 1 ห้องรับแขก)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    try {
                      await AppDatabase.instance.updateProjectItemMeta(
                        widget.item.id!,
                        refCode: _refCtrl.text.trim(),
                        installLocation: _locCtrl.text.trim(),
                      );
                      if (context.mounted &&
                          ModalRoute.of(context)?.isCurrent == true) {
                        Navigator.pop(context, true);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                            context, 'ไม่สามารถบันทึกข้อมูลรายการได้: $e');
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }
}

class _CustomerHistoryPickerSheet extends StatefulWidget {
  final List<SavedCustomerHistoryEntry> entries;

  const _CustomerHistoryPickerSheet({required this.entries});

  @override
  State<_CustomerHistoryPickerSheet> createState() =>
      _CustomerHistoryPickerSheetState();
}

class _CustomerHistoryPickerSheetState
    extends State<_CustomerHistoryPickerSheet> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.entries
        : widget.entries.where((e) {
            final hay =
                '${e.customerName} ${e.customerContact} ${e.customerAddress} ${e.projectLocation}'
                    .toLowerCase();
            return hay.contains(q);
          }).toList();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.person_search_outlined,
                  color: ToolkitColors.royalBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'เลือกจากประวัติลูกค้าเดิม (${widget.entries.length} รายชื่อ)',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'ค้นหาชื่อลูกค้า, เบอร์โทร, ที่อยู่...',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: filtered.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'ไม่พบรายชื่อลูกค้าที่ค้นหา',
                          style: TextStyle(color: ToolkitColors.slateMuted),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final e = filtered[idx];
                        final details = <String>[
                          if (e.customerTaxId.isNotEmpty)
                            'เลขภาษี: ${e.customerTaxId}',
                          if (e.customerContact.isNotEmpty)
                            'โทร: ${e.customerContact}',
                          if (e.customerAddress.isNotEmpty)
                            e.customerPostalCode.isNotEmpty &&
                                    !e.customerAddress
                                        .endsWith(e.customerPostalCode)
                                ? '${e.customerAddress} ${e.customerPostalCode}'
                                : e.customerAddress,
                          if (e.projectLocation.isNotEmpty)
                            'ติดตั้ง: ${e.projectLocation}',
                        ];
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(context, e),
                          child: Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: ToolkitColors.cardBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.customerName,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: ToolkitColors.slateDark,
                                        ),
                                      ),
                                      if (details.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          details.join(' · '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: ToolkitColors.slateBody,
                                          ),
                                        ),
                                      ],
                                      if (e.sourceLabel.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          e.sourceLabel,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: ToolkitColors.royalBlue,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: ToolkitColors.royalBlue,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
