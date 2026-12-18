import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import '../data/alupro_image_registry.dart';
import '../data/app_database.dart';
import '../data/catalog_definitions.dart';
import '../data/seed_repository.dart';
import '../engine/bin_packer.dart';
import '../engine/clipboard_formatter.dart';
import '../engine/formula_evaluator.dart';
import '../engine/material_mutation_helper.dart';
import '../engine/parametric_system_resolver.dart';
import '../engine/pricing_engine.dart';
import '../engine/quotation_spec_formatter.dart';
import '../models/app_models.dart';
import '../pdf/single_cut_pdf.dart';
import '../services/cloud_sync_service.dart';
import 'alupro_thumbnail_widgets.dart';
import 'custom_system_studio_screens.dart';
import 'material_editor_sheets.dart';
import 'projects_and_quotation_screens.dart';
import 'theme_tokens.dart';

bool _isStaffLoggedIn([CloudSyncState? st]) {
  final s = st ?? CloudSyncService.instance.state.value;
  return s.isRestrictedStaff;
}

Widget _wrapOfficeOnlyDialog(BuildContext context, Widget Function(BuildContext ctx) builder) {
  return ValueListenableBuilder<CloudSyncState>(
    valueListenable: CloudSyncService.instance.state,
    builder: (ctx, syncState, _) {
      if (_isStaffLoggedIn(syncState)) {
        return AlertDialog(
          title: const Text('จำกัดสิทธิ์การใช้งาน'),
          content: const Text('เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ปิด'),
            ),
          ],
        );
      }
      return builder(ctx);
    },
  );
}

Widget _buildStaffRestrictedBody() {
  return const Center(
    child: SingleChildScrollView(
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
            'บัญชีช่าง (STAFF) ไม่มีสิทธิ์เข้าถึงหน้าทำราคา จัดการราคา หรือตั้งค่าร้าน',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: ToolkitColors.slateMuted,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildStaffRestrictedScaffold(BuildContext context, String title) {
  return Scaffold(
    backgroundColor: ToolkitColors.bgScaffold,
    appBar: AppBar(title: Text(title)),
    body: _buildStaffRestrictedBody(),
  );
}

final NumberFormat _bahtFmt = NumberFormat('#,##0.00', 'en_US');

class ResultScreen extends StatefulWidget {
  final CalculationOutput output;
  final List<SizeRowInput> sizeRows;
  final int? targetProjectId;
  final SavedProjectItem? editingProjectItem;

  const ResultScreen({
    super.key,
    required this.output,
    required this.sizeRows,
    this.targetProjectId,
    this.editingProjectItem,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen>
    with TickerProviderStateMixin {
  bool get _isStaff => _isStaffLoggedIn();
  late TabController _tabController;
  late CloudSyncState _lastSyncState;
  late CalculationOutput _workingOut;
  PricingSummary? _latestTab4Summary;
  bool _hasMaterialEdits = false;
  bool _checkedNotice = false;
  bool _userChangedGlassInTab4 = false;
  bool _userChangedThickInTab4 = false;
  bool _userChangedColorInTab4 = false;
  bool _savingItem = false;
  bool _pdfBusy = false;

  CalculationOutput _outputWithSelectedPricingSpecs() {
    final opts = Map<String, String>.from(_workingOut.selectedOptions);
    final s = _latestTab4Summary;
    if (s != null) {
      if (s.selectedThickness.trim().isNotEmpty) {
        opts['pricing_alu_thick'] = s.selectedThickness.trim();
        final existingAluThick = (opts['spec_alu_thick'] ?? '').trim();
        final hasSavedAluThick = existingAluThick.isNotEmpty &&
            existingAluThick != 'ไม่ระบุ' &&
            existingAluThick != 'ตามรายการ';
        if (_userChangedThickInTab4 || !hasSavedAluThick) {
          opts['spec_alu_thick'] = s.selectedThickness.trim();
        }
      }
      if (s.selectedColor.trim().isNotEmpty) {
        opts['pricing_alu_color'] = s.selectedColor.trim();
        final existingAluColor = (opts['spec_alu_color'] ?? '').trim();
        final hasSavedAluColor = existingAluColor.isNotEmpty &&
            existingAluColor != 'ไม่ระบุ' &&
            existingAluColor != 'ตามรายการ';
        if (_userChangedColorInTab4 || !hasSavedAluColor) {
          final normCol = QuotationSpecFormatter.normalizePricingColorForQuotation(
            s.selectedColor,
            brandKey: _workingOut.priceBrandKey,
          );
          if (normCol != 'ตามรายการ' && normCol != 'ไม่ระบุ') {
            opts['spec_alu_color'] = normCol;
          }
        }
      }
      opts['pricing_include_glass'] = s.includeGlass ? 'true' : 'false';
      if (s.includeGlass && s.selectedGlassKey.trim().isNotEmpty) {
        opts['pricing_glass_key'] = s.selectedGlassKey.trim();
        final existingType = opts['spec_glass_type']?.trim() ?? '';
        final existingThick = opts['spec_glass_thick']?.trim() ?? '';
        final hasSavedType = existingType.isNotEmpty &&
            existingType != 'ไม่ระบุ' &&
            existingType != 'ตามรายการ' &&
            existingType != 'ไม่รวมกระจก';
        final hasSavedThick = existingThick.isNotEmpty &&
            existingThick != 'ไม่ระบุ' &&
            existingThick != 'ตามรายการ';
        final parsed =
            QuotationSpecFormatter.parseGlassRateKey(s.selectedGlassKey);
        if (_userChangedGlassInTab4 || !hasSavedType) {
          if (parsed.glassType != 'ไม่ระบุ') {
            opts['spec_glass_type'] = parsed.glassType;
          }
        }
        if (_userChangedGlassInTab4 || !hasSavedThick) {
          if (parsed.glassThickness != 'ไม่ระบุ') {
            opts['spec_glass_thick'] = parsed.glassThickness;
          }
        }
      } else if (!s.includeGlass) {
        opts['spec_glass_type'] = 'ไม่รวมกระจก';
      }
      opts['pricing_include_hw'] = s.includeHardware ? 'true' : 'false';
    }
    return CalculationOutput(
      brandTitle: _workingOut.brandTitle,
      priceBrandKey: _workingOut.priceBrandKey,
      systemTitle: _workingOut.systemTitle,
      patternId: _workingOut.patternId,
      patternTitle: _workingOut.patternTitle,
      selectedOptions: opts,
      sets: _workingOut.sets,
      hardware: _workingOut.hardware,
      barGroups: _workingOut.barGroups,
    );
  }

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    _workingOut = widget.output;
    _tabController = TabController(length: _isStaff ? 3 : 4, vsync: this);
    _tabController.addListener(_onTabChanged);
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
  }

  void _onTabChanged() {
    if (!_isStaff &&
        !_tabController.indexIsChanging &&
        _tabController.index == 3) {
      _maybeShowPricingBetaDialog();
    }
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      final desired = _isStaff ? 3 : 4;
      if (_tabController.length != desired) {
        final old = _tabController;
        final prevIdx = old.index.clamp(0, desired - 1);
        old.removeListener(_onTabChanged);
        _tabController = TabController(
          length: desired,
          initialIndex: prevIdx,
          vsync: this,
        );
        _tabController.addListener(_onTabChanged);
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      setState(() {});
    }
  }

  void _applyMutation(CalculationOutput next, {String? snackMessage}) {
    if (!mounted) return;
    setState(() {
      _workingOut = next;
      _hasMaterialEdits = true;
    });
    if (snackMessage != null && mounted) {
      showToolkitSnackBar(context, snackMessage);
    }
  }

  void _resetToOriginalFormula() {
    setState(() {
      _workingOut = widget.output;
      _hasMaterialEdits = false;
    });
    showToolkitSnackBar(context, 'คืนค่าชิ้นส่วนวัสดุตามสูตรเดิมแล้ว');
  }

  Future<void> _openAddAluminumCut({int setListIndex = 0}) async {
    final overrides = await AppDatabase.instance.getAllCustomPrices();
    if (!mounted) return;
    final res = await showAluminumCutEditorSheet(
      context: context,
      defaultBrandKey: _workingOut.priceBrandKey,
      customPriceOverrides: overrides,
    );
    if (!mounted) return;
    if (res == null || res.type != MaterialEditActionType.save || res.cut == null) {
      return;
    }
    _applyMutation(
      MaterialMutationHelper.addCutItem(
        _workingOut,
        setListIndex: setListIndex,
        cut: res.cut!,
      ),
      snackMessage: 'เพิ่มเส้น ${res.cut!.code} และจัดเส้น + คำนวณราคาใหม่แล้ว',
    );
  }

  Future<void> _openEditAluminumCut({
    required int setListIndex,
    required int cutIndex,
    required EvaluatedCutItem cut,
  }) async {
    final overrides = await AppDatabase.instance.getAllCustomPrices();
    if (!mounted) return;
    final res = await showAluminumCutEditorSheet(
      context: context,
      defaultBrandKey: _workingOut.priceBrandKey,
      existingCut: cut,
      customPriceOverrides: overrides,
    );
    if (!mounted || res == null) return;
    if (res.type == MaterialEditActionType.delete) {
      _applyMutation(
        MaterialMutationHelper.deleteCutItem(
          _workingOut,
          setListIndex: setListIndex,
          cutIndex: cutIndex,
        ),
        snackMessage: 'ลบรายการ ${cut.code} ออกแล้ว',
      );
    } else if (res.cut != null) {
      _applyMutation(
        MaterialMutationHelper.updateCutItem(
          _workingOut,
          setListIndex: setListIndex,
          cutIndex: cutIndex,
          cut: res.cut!,
        ),
        snackMessage: 'อัปเดตชิ้นส่วน ${res.cut!.code} และคำนวณใหม่แล้ว',
      );
    }
  }

  Future<void> _openSwapOrDeleteProfileGroup(ProfileBarGroup grp) async {
    final overrides = await AppDatabase.instance.getAllCustomPrices();
    if (!mounted) return;
    final res = await showAluminumCutEditorSheet(
      context: context,
      defaultBrandKey: _workingOut.priceBrandKey,
      existingGroup: grp,
      customPriceOverrides: overrides,
    );
    if (!mounted || res == null) return;
    if (res.type == MaterialEditActionType.delete) {
      _applyMutation(
        MaterialMutationHelper.deleteProfileGroup(
          _workingOut,
          brand: grp.brand,
          code: grp.code,
          stockMm: grp.stockLengthMm,
        ),
        snackMessage: 'ลบหน้าตัด ${grp.code} ออกแล้ว',
      );
    } else if (res.newCode != null) {
      _applyMutation(
        MaterialMutationHelper.swapProfileGroup(
          _workingOut,
          oldBrand: grp.brand,
          oldCode: grp.code,
          oldStockMm: grp.stockLengthMm,
          newBrand: res.newBrand ?? grp.brand,
          newCode: res.newCode!,
          newName: res.newName ?? grp.combinedNames,
          newStockMm: res.newStockMm ?? grp.stockLengthMm,
          overrideDirectBars: res.overrideDirectBars,
        ),
        snackMessage: 'เปลี่ยนหน้าตัดเป็น ${res.newCode!} และจับคู่ราคาใหม่แล้ว',
      );
    }
  }

  Future<void> _openAddGlass({int setListIndex = 0}) async {
    final res = await showGlassItemEditorSheet(context: context);
    if (!mounted) return;
    if (res == null ||
        res.type != MaterialEditActionType.save ||
        res.glass == null) {
      return;
    }
    _applyMutation(
      MaterialMutationHelper.addGlassItem(
        _workingOut,
        setListIndex: setListIndex,
        glass: res.glass!,
      ),
      snackMessage: 'เพิ่มรายการกระจก ${res.glass!.name} แล้ว',
    );
  }

  Future<void> _openEditGlass(int flatIndex, EvaluatedGlassItem glass) async {
    final res = await showGlassItemEditorSheet(
      context: context,
      existingGlass: glass,
    );
    if (!mounted || res == null) return;
    if (res.type == MaterialEditActionType.delete) {
      _applyMutation(
        MaterialMutationHelper.deleteGlassByFlatIndex(
          _workingOut,
          flatIndex: flatIndex,
        ),
        snackMessage: 'ลบรายการกระจก ${glass.name} แล้ว',
      );
    } else if (res.glass != null) {
      _applyMutation(
        MaterialMutationHelper.updateGlassByFlatIndex(
          _workingOut,
          flatIndex: flatIndex,
          glass: res.glass!,
        ),
        snackMessage: 'อัปเดตรายการกระจก ${res.glass!.name} แล้ว',
      );
    }
  }

  Future<void> _openAddHardware() async {
    final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
    if (!mounted) return;
    final res = await showHardwareItemEditorSheet(
      context: context,
      materialOverrides: matOv,
    );
    if (!mounted) return;
    if (res == null ||
        res.type != MaterialEditActionType.save ||
        res.hardware == null) {
      return;
    }
    _applyMutation(
      MaterialMutationHelper.addHardwareItem(_workingOut, res.hardware!),
      snackMessage: 'เพิ่มอุปกรณ์ ${res.hardware!.name} แล้ว',
    );
  }

  Future<void> _openEditHardware(int index, AggregatedHardwareItem hw) async {
    final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
    if (!mounted) return;
    final res = await showHardwareItemEditorSheet(
      context: context,
      existingHardware: hw,
      materialOverrides: matOv,
    );
    if (!mounted || res == null) return;
    if (res.type == MaterialEditActionType.delete) {
      _applyMutation(
        MaterialMutationHelper.deleteHardwareItem(_workingOut, index),
        snackMessage: 'ลบอุปกรณ์ ${hw.name} แล้ว',
      );
    } else if (res.hardware != null) {
      _applyMutation(
        MaterialMutationHelper.updateHardwareItem(
            _workingOut, index, res.hardware!),
        snackMessage: 'อัปเดตอุปกรณ์ ${res.hardware!.name} แล้ว',
      );
    }
  }

  Future<void> _saveEditedProjectItem() async {
    if (_savingItem) return;
    final it = widget.editingProjectItem;
    if (it == null || it.id == null) return;
    setState(() => _savingItem = true);
    try {
      final outToSave = _outputWithSelectedPricingSpecs();
      await AppDatabase.instance.updateProjectItemFull(
        it.copyWith(
          brandTitle: outToSave.brandTitle,
          priceBrandKey: outToSave.priceBrandKey,
          systemTitle: outToSave.systemTitle,
          patternId: outToSave.patternId,
          patternTitle: outToSave.patternTitle,
          selectedOptions: outToSave.selectedOptions,
          sizeRows: widget.sizeRows,
          evaluatedSets: outToSave.sets,
          hardware: outToSave.hardware,
        ),
      );
      if (!mounted) return;
      showToolkitSnackBar(context, 'บันทึกการแก้ไขงานลงโปรเจกต์แล้ว');
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกการแก้ไขงานได้: $e');
      }
    } finally {
      if (mounted) setState(() => _savingItem = false);
    }
  }

  Future<void> _maybeShowPricingBetaDialog() async {
    if (_checkedNotice) return;
    _checkedNotice = true;
    final seen = await AppDatabase.instance.hasSeenPricingNotice();
    if (!seen && mounted) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('คำแนะนำระบบทำราคาเบื้องต้น'),
          content: const Text(
            'ระบบทำราคาช่วยประเมินต้นทุนเส้นอลูมิเนียมจากฐานข้อมูลราคาอ้างอิงและราคาที่คุณตั้งค่าเอง '
            'กรุณาตรวจสอบความหนา สี/ผิว เปอร์เซ็นต์เผื่อเสีย และราคาขายจริงอีกครั้งก่อนเสนอราคาลูกค้า',
            style: TextStyle(fontSize: 14, height: 1.5),
          ),
          actions: [
            FilledButton(
              onPressed: () async {
                await AppDatabase.instance.markPricingNoticeSeen();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('รับทราบ'),
            ),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _shareSingleCutPdf() async {
    if (_pdfBusy) return;
    setState(() => _pdfBusy = true);
    try {
      final ov = await AppDatabase.instance.getAllCustomPrices();
      final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
      final shopDefaults = await AppDatabase.instance.getShopSelectionDefaults();
      if (!mounted) return;

      final mergedGlass = PricingEngine.mergeMaterialRates(
        SeedRepository.instance.glassRates,
        matOv,
        category: 'GLASS',
      );
      final isAlumetBrand =
          _workingOut.priceBrandKey.toUpperCase() == 'ALUMET' ||
              _workingOut.barGroups.any((g) => g.brand.toUpperCase() == 'ALUMET');

      final isStaff = _isStaffLoggedIn();
      bool includePrices = !isStaff;
      PricingMode mode = _latestTab4Summary?.mode ??
          (shopDefaults.pricingMode == 'fullBars'
              ? PricingMode.fullBars
              : PricingMode.actualLength);
      double wastePct = _latestTab4Summary?.wastePercent ??
          shopDefaults.pricingWastePct ??
          (mode == PricingMode.fullBars ? 0.0 : 20.0);
      final preSpecThick = (_workingOut.selectedOptions['pricing_alu_thick'] ??
              _workingOut.selectedOptions['spec_alu_thick'] ??
              '')
          .trim();
      final preSpecColor = (_workingOut.selectedOptions['pricing_alu_color'] ??
              _workingOut.selectedOptions['spec_alu_color'] ??
              '')
          .trim();
      final matchedPreGlass = PricingEngine.matchGlassRateFromSpec(
        explicitGlassKey: _workingOut.selectedOptions['pricing_glass_key'],
        glassType: _workingOut.selectedOptions['spec_glass_type'],
        glassThick: _workingOut.selectedOptions['spec_glass_thick'],
        mergedGlassRates: mergedGlass,
      );
      final preSpecGlass = (matchedPreGlass?.rateKey ??
              _workingOut.selectedOptions['pricing_glass_key'] ??
              '')
          .trim();
      final preferredColorHint = _latestTab4Summary?.selectedColor ??
          (preSpecColor.isNotEmpty ? preSpecColor : null);
      final availBase = PricingEngine.computeAvailability(
        barGroups: _workingOut.barGroups,
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: ov,
        preferredColor: preferredColorHint,
      );
      String selColor = PricingEngine.pickBestAvailableColor(
        availBase.availableColors,
        preferredColor: preferredColorHint,
      );
      var avail = PricingEngine.computeAvailability(
        barGroups: _workingOut.barGroups,
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: ov,
        preferredColor: selColor.isNotEmpty ? selColor : null,
      );
      String selThick = PricingEngine.pickBestAvailableThickness(
        avail.availableThicknesses,
        preferredThickness: _latestTab4Summary?.selectedThickness ??
            (preSpecThick.isNotEmpty ? preSpecThick : null),
      );
      final rawIncGlassOpt =
          _workingOut.selectedOptions['pricing_include_glass']?.trim() ?? '';
      final explicitNoGlass = rawIncGlassOpt == 'false' ||
          (_workingOut.selectedOptions['spec_glass_type']?.trim() ==
              'ไม่รวมกระจก');
      final effectiveIncludeGlass = _latestTab4Summary?.includeGlass ??
          (explicitNoGlass
              ? false
              : (rawIncGlassOpt == 'true'
                  ? true
                  : (shopDefaults.pricingIncludeGlass ?? true)));
      final rawIncHwOpt =
          _workingOut.selectedOptions['pricing_include_hw']?.trim() ?? '';
      final effectiveIncludeHw = _latestTab4Summary?.includeHardware ??
          (rawIncHwOpt == 'false'
              ? false
              : (rawIncHwOpt == 'true'
                  ? true
                  : (shopDefaults.pricingIncludeHw ?? true)));
      String selGlassKey =
          _latestTab4Summary?.selectedGlassKey.isNotEmpty == true
              ? _latestTab4Summary!.selectedGlassKey
              : (preSpecGlass.isNotEmpty &&
                      mergedGlass.any((r) => r.rateKey == preSpecGlass)
                  ? preSpecGlass
                  : (mergedGlass
                          .where((r) => r.rateKey == 'GLASS|กระจกใส 6 มม.')
                          .firstOrNull
                          ?.rateKey ??
                      (mergedGlass.isNotEmpty ? mergedGlass.first.rateKey : '')));
      if (mergedGlass.isNotEmpty &&
          !mergedGlass.any((r) => r.rateKey == selGlassKey)) {
        selGlassKey = mergedGlass.first.rateKey;
      }
      final allGlassesPreview =
          _workingOut.sets.expand((s) => s.glasses).toList();

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => ValueListenableBuilder<CloudSyncState>(
          valueListenable: CloudSyncService.instance.state,
          builder: (ctx, syncState, _) {
            final liveIsStaff = _isStaffLoggedIn(syncState);
            return StatefulBuilder(
              builder: (ctx, setModal) => AlertDialog(
                title: const Text('สร้างเอกสาร PDF ใบสั่งตัด / ถอดรายการ'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!liveIsStaff)
                        CheckboxListTile(
                          key: const ValueKey('single_pdf_include_prices'),
                          contentPadding: EdgeInsets.zero,
                          value: includePrices,
                          title: const Text(
                            'แสดงราคาตามในระบบ',
                            style:
                                TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          subtitle: const Text(
                            'แสดงราคา/หน่วย ยอดรวม และสรุปต้นทุน (เส้นอลูมิเนียม · กระจก · อุปกรณ์)',
                            style: TextStyle(fontSize: 12),
                          ),
                          onChanged: (v) => setModal(() => includePrices = v ?? true),
                        )
                      else
                        const Text(
                          'สร้างเอกสาร PDF ใบสั่งตัด / ถอดรายการ (ไม่แสดงราคา)',
                          style: TextStyle(
                            fontSize: 13,
                            color: ToolkitColors.slateMuted,
                          ),
                        ),
                      if (includePrices && !liveIsStaff) ...[
                    const Divider(height: 14),
                    if (avail.availableColors.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        initialValue: selColor,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'สีอลูมิเนียมสำหรับคิดราคา',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: avail.availableColors
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child: AlumetColorLabelRow(
                                  colorName: c,
                                  showSwatch: isAlumetBrand,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setModal(() {
                              selColor = v;
                              avail = PricingEngine.computeAvailability(
                                barGroups: _workingOut.barGroups,
                                ormCatalog:
                                    SeedRepository.instance.allCatalogPrices,
                                customOverrides: ov,
                                preferredColor: selColor,
                              );
                              if (avail.availableThicknesses.isNotEmpty &&
                                  !avail.availableThicknesses
                                      .contains(selThick)) {
                                selThick =
                                    PricingEngine.pickBestAvailableThickness(
                                  avail.availableThicknesses,
                                  preferredThickness: selThick,
                                );
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (avail.availableThicknesses.length > 1) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('single_pdf_thick_$selColor'),
                        initialValue:
                            avail.availableThicknesses.contains(selThick)
                                ? selThick
                                : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'ความหนาอลูมิเนียม',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: avail.availableThicknesses
                            .map((t) => DropdownMenuItem(
                                value: t,
                                child: Text(t,
                                    style: const TextStyle(fontSize: 13))))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setModal(() => selThick = v);
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    DropdownButtonFormField<PricingMode>(
                      initialValue: mode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'โหมดคิดราคาเส้นอลูมิเนียม',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: PricingMode.fullBars,
                          child: Text('ซื้อเต็มเส้น (ตามจำนวนเส้นสั่งซื้อ)',
                              style: TextStyle(fontSize: 13)),
                        ),
                        DropdownMenuItem(
                          value: PricingMode.actualLength,
                          child: Text('คิดตามระยะใช้จริง (+เผื่อเสีย)',
                              style: TextStyle(fontSize: 13)),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModal(() {
                            mode = v;
                            if (mode == PricingMode.fullBars) {
                              wastePct = 0.0;
                            } else if (wastePct == 0.0) {
                              wastePct = 20.0;
                            }
                          });
                        }
                      },
                    ),
                    if (effectiveIncludeGlass &&
                        allGlassesPreview.isNotEmpty &&
                        mergedGlass.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selGlassKey,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'ชนิดกระจกสำหรับคิดราคา',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: mergedGlass
                            .map((r) => DropdownMenuItem(
                                  value: r.rateKey,
                                  child: Text(
                                    '${r.name} (฿${r.effectivePrice.toStringAsFixed(0)}/ตร.ม.)',
                                    style: const TextStyle(fontSize: 12.5),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setModal(() => selGlassKey = v);
                        },
                      ),
                    ],
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('ยกเลิก'),
              ),
              FilledButton.icon(
                key: const ValueKey('btn_confirm_single_pdf'),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('สร้าง PDF'),
              ),
            ],
          ),
            );
          },
        ),
      );
      if (confirmed != true || !mounted) return;

      final isStaffNow = _isStaffLoggedIn();
      PricingSummary? pdfPricing;
      if (includePrices && !isStaffNow) {
        final allGlasses = _workingOut.sets.expand((s) => s.glasses).toList();
        final openingSqM = widget.sizeRows.fold<double>(
          0.0,
          (s, r) =>
              s +
              ((r.effectiveOverallWidthMmForPattern(_workingOut.patternId) *
                      r.totalOverallHeightMm) /
                  1000000.0) *
                  r.qty,
        );
        final glassRate = mergedGlass
                .where((r) => r.rateKey == selGlassKey)
                .firstOrNull
                ?.effectivePrice ??
            0.0;
        pdfPricing = PricingEngine.evaluate(
          barGroups: _workingOut.barGroups,
          mode: mode,
          wastePercent: wastePct,
          selectedThickness: selThick,
          selectedColor: selColor,
          ormCatalog: SeedRepository.instance.allCatalogPrices,
          customOverrides: ov,
          glasses: allGlasses,
          fallbackOpeningAreaSqM: openingSqM * 0.88,
          openingAreaSqM: openingSqM,
          hardware: _workingOut.hardware,
          includeGlass: effectiveIncludeGlass && allGlasses.isNotEmpty,
          selectedGlassKey: selGlassKey,
          glassRatePerSqM: glassRate,
          includeHardware: effectiveIncludeHw && _workingOut.hardware.isNotEmpty,
          hardwareCatalog: SeedRepository.instance.hardwareRates,
          materialOverrides: matOv,
        );
      }

      var outForPdf = _outputWithSelectedPricingSpecs();
      final pdfOpts = Map<String, String>.from(outForPdf.selectedOptions);
      bool pdfOptsChanged = false;
      if (!effectiveIncludeGlass) {
        pdfOpts['pricing_include_glass'] = 'false';
        pdfOptsChanged = true;
      } else if (pdfPricing != null &&
          pdfPricing.includeGlass &&
          selGlassKey.trim().isNotEmpty) {
        pdfOpts['pricing_include_glass'] = 'true';
        pdfOpts['pricing_glass_key'] = selGlassKey.trim();
        final parsedGlass = QuotationSpecFormatter.parseGlassRateKey(selGlassKey);
        if (parsedGlass.glassType != 'ไม่ระบุ') {
          pdfOpts['spec_glass_type'] = parsedGlass.glassType;
        } else {
          pdfOpts.remove('spec_glass_type');
        }
        if (parsedGlass.glassThickness != 'ไม่ระบุ') {
          pdfOpts['spec_glass_thick'] = parsedGlass.glassThickness;
        } else {
          pdfOpts.remove('spec_glass_thick');
        }
        pdfOptsChanged = true;
      }
      if (!effectiveIncludeHw) {
        pdfOpts['pricing_include_hw'] = 'false';
        pdfOptsChanged = true;
      }
      if (pdfOptsChanged) {
        outForPdf = CalculationOutput(
          brandTitle: outForPdf.brandTitle,
          priceBrandKey: outForPdf.priceBrandKey,
          systemTitle: outForPdf.systemTitle,
          patternId: outForPdf.patternId,
          patternTitle: outForPdf.patternTitle,
          selectedOptions: pdfOpts,
          sets: outForPdf.sets,
          barGroups: outForPdf.barGroups,
          hardware: outForPdf.hardware,
        );
      }

      final bytes = await SingleCutPdfGenerator.generate(
        outForPdf,
        pricingSummary: pdfPricing,
      );
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfPreviewAndShareScreen(
              title: 'Toolkit - ใบสั่งตัด',
              fileName: SingleCutPdfGenerator.suggestedFileName(),
              pdfBytes: bytes,
              containsPricing: pdfPricing != null,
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

  Future<void> _openFormulaOverrideEditor() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final found = CatalogDefinitions.findPatternById(_workingOut.patternId);
    final pat = found?.pattern ??
        PatternCardDef(
          id: _workingOut.patternId,
          title: _workingOut.patternTitle,
          baseFormulaKey: _workingOut.patternId,
        );
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => FormulaOverrideEditorScreen(
          pattern: pat,
          brandTitle: _workingOut.brandTitle,
          priceBrandKey: _workingOut.priceBrandKey,
          systemTitle: _workingOut.systemTitle,
          selectedOptions: _workingOut.selectedOptions,
        ),
      ),
    );
    if (changed == true && mounted) {
      final recalculated = ParametricSystemResolver.calculate(
        brandTitle: _workingOut.brandTitle,
        priceBrandKey: _workingOut.priceBrandKey,
        systemTitle: _workingOut.systemTitle,
        pattern: pat,
        selectedOptions: _workingOut.selectedOptions,
        sizeRows: widget.sizeRows,
      );
      setState(() {
        _workingOut = recalculated;
        _hasMaterialEdits = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final out = _workingOut;
    final isEditingSaved = widget.editingProjectItem != null;
    final hasCustomFormula =
        SeedRepository.instance.getFormulaOverride(out.patternId) != null;
    return PopScope(
      canPop: !_savingItem,
      child: Scaffold(
        appBar: AppBar(
        title: Text('${out.brandTitle} | ${out.patternTitle}'),
        actions: [
          if (!_isStaff)
            TextButton.icon(
              key: const ValueKey('btn_result_edit_formula'),
              onPressed: _openFormulaOverrideEditor,
              icon: Icon(
                Icons.tune_rounded,
                size: 17,
                color: hasCustomFormula
                    ? ToolkitColors.vipGoldText
                    : ToolkitColors.royalBlue,
              ),
              label: Text(
                hasCustomFormula ? 'สูตรแก้เอง' : 'แก้ไขสูตร',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: hasCustomFormula
                      ? ToolkitColors.vipGoldText
                      : ToolkitColors.royalBlue,
                ),
              ),
            ),
          if (_hasMaterialEdits)
            TextButton.icon(
              key: const ValueKey('btn_reset_materials'),
              onPressed: _resetToOriginalFormula,
              icon: const Icon(Icons.restore_rounded, size: 17),
              label: const Text(
                'คืนค่าเดิม',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
        ],
        bottom: TabBar(
          key: ValueKey('result_tabbar_${_tabController.length}'),
          controller: _tabController,
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          labelColor: ToolkitColors.royalBlue,
          unselectedLabelColor: ToolkitColors.slateMuted,
          indicatorColor: ToolkitColors.royalBlue,
          labelStyle:
              const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          tabs: [
            const Tab(text: 'ระยะตัด'),
            const Tab(text: 'ถอดรายการ'),
            const Tab(text: 'จัดเส้น'),
            if (_tabController.length == 4) const Tab(text: 'ทำราคา'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: TabBarView(
              key: ValueKey('result_tabview_${_tabController.length}'),
              controller: _tabController,
              children: [
                _buildTab1CutLengths(out),
                _buildTab2BomSummary(out),
                _buildTab3BarPacking(out),
                if (_tabController.length == 4)
                  (_isStaff
                      ? _buildStaffRestrictedBody()
                      : PricingWorkspaceWidget(
                    barGroups: out.barGroups,
                    glasses: out.sets.expand((s) => s.glasses).toList(),
                    openingAreaSqM: out.sets.fold<double>(
                      0.0,
                      (sum, s) =>
                          sum +
                          ((s.sizeRow.effectiveOverallWidthMmForPattern(
                                      out.patternId) *
                                  s.sizeRow.totalOverallHeightMm) /
                              1000000.0) *
                              s.sizeRow.qty,
                    ),
                    fallbackOpeningAreaSqM: out.sets.fold(
                      0.0,
                      (sum, s) =>
                          sum +
                          ((s.sizeRow.effectiveOverallWidthMmForPattern(
                                      out.patternId) *
                                  s.sizeRow.totalOverallHeightMm) /
                              1000000.0) *
                              s.sizeRow.qty *
                              0.88,
                    ),
                    hardware: out.hardware,
                    initialSelectedOptions:
                        _outputWithSelectedPricingSpecs().selectedOptions,
                    onSummaryChanged: (s) {
                      _latestTab4Summary = s;
                    },
                    onUserChangedGlass: () {
                      _userChangedGlassInTab4 = true;
                    },
                    onUserChangedThickness: () {
                      _userChangedThickInTab4 = true;
                    },
                    onUserChangedColor: () {
                      _userChangedColorInTab4 = true;
                    },
                    onAddAluminum: () => _openAddAluminumCut(),
                    onEditProfileGroup: _openSwapOrDeleteProfileGroup,
                    onAddGlass: () => _openAddGlass(),
                    onEditGlass: _openEditGlass,
                    onAddHardware: _openAddHardware,
                    onEditHardware: _openEditHardware,
                  )),
              ],
            ),
          ),

          // Persistent 3-Button Bottom Bar across ALL 4 tabs (hidden while keyboard is open to avoid landscape overflow)
          if (MediaQuery.viewInsetsOf(context).bottom <= 0)
            Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: ToolkitColors.cardBorder)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ToolkitColors.deepNavy,
                        side: const BorderSide(color: ToolkitColors.cardBorder),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: () {
                        final txt = ClipboardFormatter.formatCalculation(out);
                        Clipboard.setData(ClipboardData(text: txt));
                        showToolkitSnackBar(
                            context, 'คัดลอกรายการลงคลิปบอร์ดแล้ว');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text(
                        'คัดลอกรายการ',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('btn_save_result_middle'),
                      style: FilledButton.styleFrom(
                        backgroundColor: isEditingSaved
                            ? ToolkitColors.successGreen
                            : ToolkitColors.deepNavy,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: isEditingSaved
                          ? (_savingItem ? null : _saveEditedProjectItem)
                          : () {
                              showDialog(
                                context: context,
                                builder: (_) => SaveToProjectDialog(
                                  output: _outputWithSelectedPricingSpecs(),
                                  sizeRows: widget.sizeRows,
                                  preselectedProjectId: widget.targetProjectId,
                                  hasMaterialEdits: _hasMaterialEdits,
                                ),
                              );
                            },
                      icon: Icon(
                        isEditingSaved
                            ? Icons.save_outlined
                            : Icons.bookmark_add_outlined,
                        size: 17,
                      ),
                      label: Text(
                        isEditingSaved ? 'บันทึกการแก้ไข' : 'บันทึกงาน',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ToolkitColors.royalBlue,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _pdfBusy ? null : _shareSingleCutPdf,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                      label: const Text(
                        'แชร์ PDF',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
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

  Widget _buildTab1CutLengths(CalculationOutput out) {
    final allGlasses = out.sets.expand((s) => s.glasses).toList();
    return ListView(
      cacheExtent: 600,
      padding: const EdgeInsets.all(14),
      children: [
        ...List.generate(out.sets.length, (setListIdx) {
          final s = out.sets[setListIdx];
          final wStr = FormulaEvaluator.formatMm(s.sizeRow.widthMm);
          final hStr = FormulaEvaluator.formatMm(s.sizeRow.heightMm);
          final grouped = <String, List<({int cutIdx, EvaluatedCutItem cut})>>{};
          for (int ci = 0; ci < s.cuts.length; ci++) {
            final c = s.cuts[ci];
            grouped.putIfAbsent(c.section, () => []).add((cutIdx: ci, cut: c));
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ToolkitColors.cardBorder),
            ),
            child: ExpansionTile(
              initiallyExpanded: s.setIndex == 1,
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
              title: Text(
                s.sizeRow.hasSupplementalLights
                    ? 'ชุดที่ ${s.setIndex} — รวม ${FormulaEvaluator.formatMm(s.sizeRow.totalOverallWidthMm)} × ${FormulaEvaluator.formatMm(s.sizeRow.totalOverallHeightMm)} มม. | จำนวน ${s.sizeRow.qty} ชุด'
                    : 'ชุดที่ ${s.setIndex} — $wStr × $hStr มม. | จำนวน ${s.sizeRow.qty} ชุด',
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateDark,
                ),
              ),
              subtitle: Text(
                s.sizeRow.hasSupplementalLights
                    ? 'บานหลัก $wStr × $hStr + ${s.sizeRow.supplementalLightsSummary} · แตะชิ้นส่วนเพื่อแก้ไข'
                    : 'แตะชิ้นส่วนใดก็ได้เพื่อเปลี่ยนรหัส / แก้ระยะตัด / ลบ',
                style: const TextStyle(
                    fontSize: 11.5, color: ToolkitColors.royalBlue),
              ),
              children: [
                ...grouped.entries.map((entry) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: ToolkitColors.softBlueBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            entry.key,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: ToolkitColors.royalBlue,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...entry.value.map((rec) {
                          final c = rec.cut;
                          final effBrand = MaterialMutationHelper.effectiveBrandOf(
                            c,
                            out.priceBrandKey,
                          );
                          final cutVal = c.isSiteMeasured
                              ? (c.angle == 'สั่งเต็มเส้น'
                                  ? 'สั่งเต็มเส้น ${c.totalQty} เส้น'
                                  : 'วัดตามจริง')
                              : 'ตัด ${FormulaEvaluator.formatMm(c.lengthMm ?? 0)} มม.';
                          final profImg = AluproImageRegistry.instance
                              .resolveProfileAsset(
                            code: c.code,
                            name: c.name,
                            brandKey: effBrand,
                          );
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _openEditAluminumCut(
                              setListIndex: setListIdx,
                              cutIndex: rec.cutIdx,
                              cut: c,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 5, horizontal: 2),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (profImg != null) ...[
                                    AluproThumbnail(
                                      assetPath: profImg,
                                      width: 50,
                                      height: 38,
                                      showZoomBadge: true,
                                      zoomTitle: '${c.code} · ${c.name}',
                                      zoomSubtitle:
                                          '$effBrand · $cutVal (${c.totalQty} ชิ้น)',
                                    ),
                                    const SizedBox(width: 10),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                c.code,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      ToolkitColors.royalBlue,
                                                ),
                                              ),
                                            ),
                                            if (c.brandOverride != null &&
                                                c.brandOverride!
                                                    .trim()
                                                    .isNotEmpty) ...[
                                              const SizedBox(width: 5),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFFEF3C7),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  c.brandOverride!,
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF92400E),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          c.name,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            color: ToolkitColors.slateDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        cutVal,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: ToolkitColors.slateDark,
                                        ),
                                      ),
                                      Text(
                                        '${c.totalQty} ชิ้น · ${c.angle}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: ToolkitColors.slateMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 16,
                                    color: ToolkitColors.slateMuted,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  );
                }),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: ValueKey('tab1_add_cut_$setListIdx'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ToolkitColors.royalBlue,
                        side: BorderSide(
                          color: ToolkitColors.royalBlue.withValues(alpha: 0.35),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () =>
                          _openAddAluminumCut(setListIndex: setListIdx),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text(
                        'เพิ่มเส้นอลูมิเนียมนอกสูตร',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),

        // Extra / Glass Accordion
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: ExpansionTile(
            initiallyExpanded: true,
            tilePadding:
                const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
            title: const Text(
              'รายการเพิ่มเติม | กระจกและรายการเตรียมเพิ่มเติม',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ToolkitColors.slateDark,
              ),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
                child: Column(
                  children: [
                    if (allGlasses.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'ไม่มีรายการกระจก',
                          style: TextStyle(color: ToolkitColors.slateMuted),
                        ),
                      )
                    else
                      ...List.generate(allGlasses.length, (gi) {
                        final g = allGlasses[gi];
                        final dimTxt = g.siteCut
                            ? 'วัดตัดหน้างาน · ${g.totalPanels} แผ่น'
                            : 'ขนาดสั่งตัดกระจก: ${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม. · ${g.totalPanels} แผ่น';
                        final glassImg =
                            AluproImageRegistry.instance.glassAsset;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openEditGlass(gi, g),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 5, horizontal: 2),
                            child: Row(
                              children: [
                                if (glassImg != null) ...[
                                  AluproThumbnail(
                                    assetPath: glassImg,
                                    width: 46,
                                    height: 34,
                                    zoomTitle: g.name,
                                    zoomSubtitle: dimTxt,
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: Text(
                                    g.name,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    dimTxt,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.royalBlue,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.edit_outlined,
                                  size: 15,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('tab1_add_glass'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ToolkitColors.royalBlue,
                          side: BorderSide(
                            color:
                                ToolkitColors.royalBlue.withValues(alpha: 0.35),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _openAddGlass(),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text(
                          'เพิ่มกระจกนอกสูตร',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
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
    );
  }

  Widget _buildTab2BomSummary(CalculationOutput out) {
    final allGlasses = out.sets.expand((s) => s.glasses).toList();
    final glassImg = AluproImageRegistry.instance.glassAsset;
    return ListView(
      cacheExtent: 600,
      padding: const EdgeInsets.all(14),
      children: [
        _summarySectionCard(
          title: 'อลูมิเนียมที่ต้องสั่งซื้อ',
          trailing: TextButton.icon(
            key: const ValueKey('tab2_add_alu'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _openAddAluminumCut(),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text(
              'เพิ่มเส้น',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          children: out.barGroups.isEmpty
              ? [const Text('ไม่มีรายการอลูมิเนียม')]
              : out.barGroups.map((g) {
                  final profImg =
                      AluproImageRegistry.instance.resolveProfileAsset(
                    code: g.code,
                    name: g.combinedNames,
                    brandKey: g.brand,
                  );
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openSwapOrDeleteProfileGroup(g),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 5, horizontal: 2),
                      child: Row(
                        children: [
                          if (profImg != null) ...[
                            AluproThumbnail(
                              assetPath: profImg,
                              width: 50,
                              height: 38,
                              showZoomBadge: true,
                              zoomTitle: '${g.code} · ${g.combinedNames}',
                              zoomSubtitle:
                                  '${g.brand} · เส้นโรงงาน ${g.stockLengthMm} มม. · ${g.totalBars} เส้น',
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${g.code} · ${g.combinedNames}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${g.brand} · เส้นโรงงาน ${g.stockLengthMm} มม.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: ToolkitColors.slateMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${g.totalBars} เส้น',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ToolkitColors.royalBlue,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.swap_horiz_rounded,
                            size: 16,
                            color: ToolkitColors.slateMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
        ),
        const SizedBox(height: 12),
        _summarySectionCard(
          title: 'กระจกที่ต้องสั่ง',
          trailing: TextButton.icon(
            key: const ValueKey('tab2_add_glass'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _openAddGlass(),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text(
              'เพิ่มกระจก',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          children: allGlasses.isEmpty
              ? [const Text('ไม่มีรายการกระจก')]
              : List.generate(allGlasses.length, (gi) {
                  final g = allGlasses[gi];
                  final subTxt = g.siteCut
                      ? 'วัดตัดหน้างาน'
                      : '${FormulaEvaluator.formatMm(g.widthMm ?? 0)} × ${FormulaEvaluator.formatMm(g.heightMm ?? 0)} มม.';
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openEditGlass(gi, g),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 5, horizontal: 2),
                      child: Row(
                        children: [
                          if (glassImg != null) ...[
                            AluproThumbnail(
                              assetPath: glassImg,
                              width: 48,
                              height: 36,
                              zoomTitle: g.name,
                              zoomSubtitle: '$subTxt · ${g.totalPanels} แผ่น',
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  g.name,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  subTxt,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: ToolkitColors.slateMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${g.totalPanels} แผ่น',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.edit_outlined,
                            size: 15,
                            color: ToolkitColors.slateMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
        ),
        const SizedBox(height: 12),
        _summarySectionCard(
          title: 'อุปกรณ์ประกอบ',
          trailing: TextButton.icon(
            key: const ValueKey('tab2_add_hw'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _openAddHardware,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text(
              'เพิ่มอุปกรณ์',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          children: out.hardware.isEmpty
              ? [const Text('ไม่มีรายการอุปกรณ์ประกอบ')]
              : List.generate(out.hardware.length, (hi) {
                  final h = out.hardware[hi];
                  final hwImg = AluproImageRegistry.instance
                      .resolveHardwareAsset(code: h.code, name: h.name);
                  final hwLabel =
                      h.code.isNotEmpty ? '${h.code} · ${h.name}' : h.name;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openEditHardware(hi, h),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 5, horizontal: 2),
                      child: Row(
                        children: [
                          if (hwImg != null) ...[
                            AluproThumbnail(
                              assetPath: hwImg,
                              width: 48,
                              height: 36,
                              showZoomBadge: true,
                              zoomTitle: hwLabel,
                              zoomSubtitle: h.displayQty,
                            ),
                            const SizedBox(width: 10),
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
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: ToolkitColors.slateDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 118),
                            child: Text(
                              h.displayQty,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.swap_horiz_rounded,
                            size: 16,
                            color: ToolkitColors.slateMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
        ),
      ],
    );
  }

  Widget _buildTab3BarPacking(CalculationOutput out) {
    return ListView(
      cacheExtent: 600,
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ToolkitColors.royalBlue,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'สรุปการจัดเส้นสั่งซื้อ',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'รวม ${out.totalStockBars} เส้น',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Builder(
                builder: (_) {
                  final endTrimMm = out.barGroups
                          .expand((g) => g.confirmedBars)
                          .firstOrNull
                          ?.endTrimAllowanceMm ??
                      BinPacker.activeEndTrimAllowanceMm;
                  return Text(
                    'กันระยะปลายเส้น $endTrimMm mm ตามระบบจัดท่อน · ใบเลื่อย 4 mm · เศษคงเหลือรวม ${FormulaEvaluator.formatMm(out.totalRemnantMm)} mm',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFFDBEAFE)),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...out.barGroups.map((grp) => ProfileBarGroupCard(group: grp)),
      ],
    );
  }

  Widget _summarySectionCard({
    required String title,
    Widget? trailing,
    required List<Widget> children,
  }) {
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
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const Divider(),
          ...children,
        ],
      ),
    );
  }
}

// =============================================================================
// Visual Proportional Bar Diagram Card (Shared by Result Tab 3 & Project Detail)
// =============================================================================
class ProfileBarGroupCard extends StatelessWidget {
  final ProfileBarGroup group;

  const ProfileBarGroupCard({super.key, required this.group});

  @override
  Widget build(BuildContext context) {
    final profImg = AluproImageRegistry.instance.resolveProfileAsset(
      code: group.code,
      name: group.combinedNames,
      brandKey: group.brand,
    );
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
            children: [
              if (profImg != null) ...[
                AluproThumbnail(
                  assetPath: profImg,
                  width: 50,
                  height: 38,
                  showZoomBadge: true,
                  zoomTitle: '${group.code} — ${group.combinedNames}',
                  zoomSubtitle:
                      '${group.totalBars} เส้น (${group.stockLengthMm} mm)',
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  '${group.code} — ${group.combinedNames}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: ToolkitColors.softBlueBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${group.totalBars} เส้น (${group.stockLengthMm} mm)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.royalBlue,
                  ),
                ),
              ),
            ],
          ),
          if (group.estimatedBars > 0 && group.confirmedBars.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'รายการวัดตัดหน้างาน · ประมาณการ ${group.estimatedBars} เส้น',
              style: const TextStyle(
                  fontSize: 12.5, color: ToolkitColors.slateMuted),
            ),
          ],
          const SizedBox(height: 10),
          ...group.confirmedBars.map((bar) {
            final usable = bar.usableLengthMm.toDouble();
            final rem = bar.remnantMm < 0 ? 0.0 : bar.remnantMm;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      height: 24,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        border: Border.all(color: ToolkitColors.cardBorder),
                      ),
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          final maxW = constraints.maxWidth;
                          if (maxW <= 0 || usable <= 0 || bar.cuts.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final cutWeights = bar.cuts
                              .map((c) => c.lengthMm > 0 ? c.lengthMm : 1.0)
                              .toList();
                          final remWeight = rem > 1 ? rem : 0.0;
                          final totalWeight = cutWeights.fold<double>(
                                0.0,
                                (s, v) => s + v,
                              ) +
                              remWeight;
                          final denom = totalWeight > 0 ? totalWeight : usable;
                          return Row(
                            children: [
                              for (int i = 0; i < bar.cuts.length; i++)
                                Expanded(
                                  flex: (cutWeights[i] * 10)
                                      .round()
                                      .clamp(1, 1000000),
                                  child: Builder(
                                    builder: (_) {
                                      final c = bar.cuts[i];
                                      final estW =
                                          (cutWeights[i] / denom) * maxW;
                                      final lbl = c.itemTag != null
                                          ? '${c.itemTag} ${FormulaEvaluator.formatMm(c.lengthMm)}'
                                          : FormulaEvaluator.formatMm(
                                              c.lengthMm);
                                      return Container(
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF2563EB),
                                          border: Border(
                                            right: BorderSide(
                                              color: Colors.white,
                                              width: 1.2,
                                            ),
                                          ),
                                        ),
                                        child: estW >= 38
                                            ? Text(
                                                lbl,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      );
                                    },
                                  ),
                                ),
                              if (rem > 1)
                                Expanded(
                                  flex: (remWeight * 10)
                                      .round()
                                      .clamp(1, 1000000),
                                  child: Center(
                                    child: Text(
                                      rem >= 450 &&
                                              ((remWeight / denom) * maxW) >= 48
                                          ? 'เหลือ ${FormulaEvaluator.formatMm(rem)}'
                                          : '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: ToolkitColors.slateBody,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'เส้นที่ #${bar.barIndex}: ใช้ ${FormulaEvaluator.formatMm(bar.usedLengthMm)} mm · เหลือ ${FormulaEvaluator.formatMm(rem)} mm · ใบเลื่อย 4 mm',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: ToolkitColors.slateMuted,
                    ),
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

// =============================================================================
// Reusable Tab 4 Pricing Workspace (Shared by Result Tab 4 & ProjectPricingScreen)
// =============================================================================
class PricingWorkspaceWidget extends StatefulWidget {
  final List<ProfileBarGroup> barGroups;
  final List<EvaluatedGlassItem> glasses;
  final double? openingAreaSqM;
  final double fallbackOpeningAreaSqM;
  final List<AggregatedHardwareItem> hardware;
  final List<SavedProjectItem>? projectItems;
  final int? projectId;
  final Map<String, String>? initialSelectedOptions;
  final ValueChanged<PricingSummary>? onSummaryChanged;
  final VoidCallback? onUserChangedGlass;
  final VoidCallback? onUserChangedThickness;
  final VoidCallback? onUserChangedColor;
  final ValueChanged<bool>? onUseItemOwnSpecsChanged;
  final ValueChanged<List<ProjectItemPricingBreakdown>>?
      onProjectItemBreakdownsChanged;
  final void Function(int index, SavedProjectItem updatedItem)?
      onUpdateProjectItemSpec;
  final VoidCallback? onAddAluminum;
  final ValueChanged<ProfileBarGroup>? onEditProfileGroup;
  final VoidCallback? onAddGlass;
  final void Function(int index, EvaluatedGlassItem glass)? onEditGlass;
  final VoidCallback? onAddHardware;
  final void Function(int index, AggregatedHardwareItem hw)? onEditHardware;

  const PricingWorkspaceWidget({
    super.key,
    required this.barGroups,
    this.glasses = const [],
    this.openingAreaSqM,
    this.fallbackOpeningAreaSqM = 0.0,
    this.hardware = const [],
    this.projectItems,
    this.projectId,
    this.initialSelectedOptions,
    this.onSummaryChanged,
    this.onUserChangedGlass,
    this.onUserChangedThickness,
    this.onUserChangedColor,
    this.onUseItemOwnSpecsChanged,
    this.onProjectItemBreakdownsChanged,
    this.onUpdateProjectItemSpec,
    this.onAddAluminum,
    this.onEditProfileGroup,
    this.onAddGlass,
    this.onEditGlass,
    this.onAddHardware,
    this.onEditHardware,
  });

  @override
  State<PricingWorkspaceWidget> createState() => _PricingWorkspaceWidgetState();
}

class _PricingWorkspaceWidgetState extends State<PricingWorkspaceWidget>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  PricingMode _mode = PricingMode.actualLength;
  double _wastePct = 20.0;
  late final TextEditingController _wasteCtrl;
  bool _useItemOwnMaterialSpecs = true;
  String _selectedThickness = '';
  String _selectedColor = '';
  bool _includeGlass = false;
  String _selectedGlassKey = 'GLASS|กระจกใส 6 มม.';
  bool _includeHardware = false;

  // Profit % & Labor Cost Controls
  double _profitPct = 20.0;
  ProfitBaseMode _profitBaseMode = ProfitBaseMode.materialOnly;
  LaborCostMode _laborMode = LaborCostMode.perSqM;
  double _laborRate = 0.0;
  bool _markupLoaded = false;
  late final TextEditingController _profitCtrl;
  late final TextEditingController _laborCtrl;

  Map<String, CustomPriceOverride> _overrides = {};
  Map<String, CustomMaterialRateOverride> _materialOverrides = {};
  bool _loading = true;
  late CloudSyncState _lastSyncState;

  Object? _cachedEvalKey;
  PricingCatalogAvailability? _cachedAvail;
  PricingSummary? _cachedSummary;
  List<ProjectItemPricingBreakdown>? _cachedItemBreakdowns;

  bool get _isProjectMode =>
      widget.projectItems != null && widget.projectItems!.isNotEmpty;

  static String _fmtNumInput(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) {
      return v.round().toString();
    }
    return v.toStringAsFixed(2);
  }

  void _seedFromInitialOptions(Map<String, String>? opts) {
    if (opts == null || opts.isEmpty) return;
    final rawThick = (opts['pricing_alu_thick']?.trim() ?? '').isNotEmpty
        ? opts['pricing_alu_thick']!.trim()
        : ((opts['spec_alu_thick']?.trim() ?? '').isNotEmpty
            ? opts['spec_alu_thick']!.trim()
            : (opts['thickness']?.trim() ?? ''));
    if (rawThick.isNotEmpty && rawThick != 'ไม่ระบุ' && rawThick != 'ตามรายการ') {
      _selectedThickness =
          rawThick.endsWith('มม.') ? rawThick : '$rawThick มม.';
    }
    final rawColor = (opts['pricing_alu_color']?.trim() ?? '').isNotEmpty
        ? opts['pricing_alu_color']!.trim()
        : (opts['spec_alu_color']?.trim() ?? '');
    if (rawColor.isNotEmpty && rawColor != 'ไม่ระบุ' && rawColor != 'ตามรายการ') {
      _selectedColor = rawColor;
    }
    final rawIncGlass = opts['pricing_include_glass']?.trim() ?? '';
    final specGType = opts['spec_glass_type']?.trim() ?? '';
    if (rawIncGlass == 'false' || specGType == 'ไม่รวมกระจก') {
      _includeGlass = false;
    } else if (rawIncGlass == 'true') {
      _includeGlass = true;
    }
    final matchedGlass = PricingEngine.matchGlassRateFromSpec(
      explicitGlassKey: opts['pricing_glass_key'],
      glassType: specGType,
      glassThick: opts['spec_glass_thick'],
      mergedGlassRates: _mergedGlassRates(),
    );
    if (matchedGlass != null) {
      _selectedGlassKey = matchedGlass.rateKey;
    } else if ((opts['pricing_glass_key']?.trim() ?? '').isNotEmpty) {
      _selectedGlassKey = opts['pricing_glass_key']!.trim();
    }
    final rawIncHw = opts['pricing_include_hw']?.trim() ?? '';
    if (rawIncHw == 'false') {
      _includeHardware = false;
    } else if (rawIncHw == 'true') {
      _includeHardware = true;
    }
  }

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _wasteCtrl = TextEditingController(text: '20');
    _profitCtrl = TextEditingController(text: '20');
    _laborCtrl = TextEditingController(text: '0');
    _includeGlass = widget.glasses.isNotEmpty &&
        (widget.glasses.any((g) => !g.siteCut && (g.widthMm ?? 0) > 0) ||
            widget.fallbackOpeningAreaSqM > 0);
    _includeHardware = widget.hardware.any((h) => (h.effectiveQty ?? 0) > 0);
    _seedFromInitialOptions(
      widget.initialSelectedOptions ??
          (widget.projectItems != null && widget.projectItems!.isNotEmpty
              ? widget.projectItems!.first.selectedOptions
              : null),
    );
    _reloadOverrides();
  }

  @override
  void didUpdateWidget(covariant PricingWorkspaceWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _markupLoaded = false;
      _reloadOverrides();
      return;
    }
    if (oldWidget.barGroups != widget.barGroups ||
        oldWidget.glasses != widget.glasses ||
        oldWidget.hardware != widget.hardware ||
        oldWidget.openingAreaSqM != widget.openingAreaSqM ||
        oldWidget.projectItems != widget.projectItems) {
      if (oldWidget.glasses.isEmpty && widget.glasses.isNotEmpty) {
        _includeGlass = true;
      }
      if (oldWidget.hardware.isEmpty &&
          widget.hardware.any((h) => (h.effectiveQty ?? 0) > 0)) {
        _includeHardware = true;
      }
      if (!_loading) {
        _syncValidSelection(_overrides);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notifyParent(persistProject: false);
        });
      }
    }
  }

  List<MaterialRateItem> _mergedGlassRates() {
    return PricingEngine.mergeMaterialRates(
      SeedRepository.instance.glassRates,
      _materialOverrides,
      category: 'GLASS',
    );
  }

  void _syncValidSelection(Map<String, CustomPriceOverride> ov) {
    final avail = PricingEngine.computeAvailability(
      barGroups: widget.barGroups,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: ov,
      preferredColor: _selectedColor.isNotEmpty ? _selectedColor : null,
    );
    if (avail.availableColors.isEmpty) {
      _selectedColor = 'อบดำ (8816)';
    } else if (!avail.availableColors.contains(_selectedColor)) {
      // Try family match first (e.g. 'สีดำ' -> 'อบดำ (8816)' / 'พ่นดำ ซุปเปอร์แบล็ค')
      String? famMatch;
      if (_selectedColor.trim().isNotEmpty) {
        final fam = PricingEngine.colorFamily(_selectedColor);
        if (fam != 'other') {
          for (final c in avail.availableColors) {
            if (PricingEngine.colorFamily(c) == fam) {
              famMatch = c;
              break;
            }
          }
        }
      }
      if (famMatch != null) {
        _selectedColor = famMatch;
      } else if (avail.availableColors.contains('อบดำ (8816)')) {
        _selectedColor = 'อบดำ (8816)';
      } else if (avail.availableColors.contains('พ่นดำ ซุปเปอร์แบล็ค')) {
        _selectedColor = 'พ่นดำ ซุปเปอร์แบล็ค';
      } else {
        final painted = avail.availableColors.where(
          (c) => !c.contains('MILL') && !c.contains('ตัวดิบ'),
        );
        _selectedColor = painted.isNotEmpty
            ? painted.first
            : avail.availableColors.first;
      }
    }

    final availForColor = PricingEngine.computeAvailability(
      barGroups: widget.barGroups,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: ov,
      preferredColor: _selectedColor,
    );
    if (availForColor.availableThicknesses.isEmpty) {
      _selectedThickness =
          _selectedThickness.trim().isNotEmpty ? _selectedThickness : '1.2 มม.';
    } else if (!availForColor.availableThicknesses
        .contains(_selectedThickness)) {
      _selectedThickness = PricingEngine.pickBestAvailableThickness(
        availForColor.availableThicknesses,
        preferredThickness: _selectedThickness,
      );
    }

    final gRates = _mergedGlassRates();
    if (gRates.isNotEmpty &&
        !gRates.any((r) => r.rateKey == _selectedGlassKey)) {
      final clear6 =
          gRates.where((r) => r.rateKey == 'GLASS|กระจกใส 6 มม.');
      _selectedGlassKey =
          clear6.isNotEmpty ? clear6.first.rateKey : gRates.first.rateKey;
    }
  }

  Future<void> _reloadOverrides() async {
    final ov = await AppDatabase.instance.getAllCustomPrices();
    final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
    final loadedShopDefs = await AppDatabase.instance.getShopSelectionDefaults();
    final projCfg = (widget.projectId != null && !_markupLoaded)
        ? await AppDatabase.instance.getProjectPricingConfig(widget.projectId!)
        : null;
    final markupDefaults = (!_markupLoaded && projCfg == null)
        ? await AppDatabase.instance.getPricingMarkupDefaults()
        : null;
    final shopDefaults = (!_markupLoaded && projCfg == null)
        ? loadedShopDefs
        : null;
    if (!mounted) return;
    setState(() {
      _overrides = ov;
      _materialOverrides = matOv;
      if (projCfg != null && !_markupLoaded) {
        _mode = projCfg.modeName == 'fullBars'
            ? PricingMode.fullBars
            : PricingMode.actualLength;
        _wastePct = projCfg.wastePercent;
        _wasteCtrl.text = _fmtNumInput(_wastePct);
        _useItemOwnMaterialSpecs = projCfg.useItemOwnMaterialSpecs;
        if (projCfg.selectedThickness.isNotEmpty) {
          _selectedThickness = projCfg.selectedThickness;
        }
        if (projCfg.selectedColor.isNotEmpty) {
          _selectedColor = projCfg.selectedColor;
        }
        // If every project item now shares a single explicit color/thickness and
        // per-item specs are active, keep the project dropdown synced to the
        // items' real color so stale projCfg never misleads the user.
        if (_isProjectMode &&
            _useItemOwnMaterialSpecs &&
            widget.projectItems != null &&
            widget.projectItems!.isNotEmpty) {
          String cleanOpt(String? raw) {
            final t = (raw ?? '').trim();
            if (t.isEmpty || t == 'ไม่ระบุ' || t == 'ตามรายการ') return '';
            return t;
          }
          final itemCols = widget.projectItems!
              .map((it) {
                final p = cleanOpt(it.selectedOptions['pricing_alu_color']);
                return p.isNotEmpty
                    ? p
                    : cleanOpt(it.selectedOptions['spec_alu_color']);
              })
              .where((c) => c.isNotEmpty)
              .toList();
          if (itemCols.length == widget.projectItems!.length &&
              itemCols.toSet().length == 1) {
            _selectedColor = itemCols.first;
          }
          final itemThicks = widget.projectItems!
              .map((it) {
                final p = cleanOpt(it.selectedOptions['pricing_alu_thick']);
                if (p.isNotEmpty) return p;
                return cleanOpt(it.selectedOptions['spec_alu_thick']);
              })
              .where((t) => t.isNotEmpty)
              .toList();
          if (itemThicks.length == widget.projectItems!.length &&
              itemThicks.toSet().length == 1) {
            _selectedThickness = itemThicks.first;
          }
        }
        _includeGlass = projCfg.includeGlass;
        if (projCfg.selectedGlassKey.isNotEmpty) {
          _selectedGlassKey = projCfg.selectedGlassKey;
        }
        _includeHardware = projCfg.includeHardware;
        _profitPct = projCfg.profitPercent;
        _profitBaseMode = projCfg.profitBaseMode;
        _laborMode = projCfg.laborMode;
        _laborRate = projCfg.laborRate;
        _profitCtrl.text = _fmtNumInput(_profitPct);
        _laborCtrl.text = _fmtNumInput(_laborRate);
        _markupLoaded = true;
      } else if (markupDefaults != null && !_markupLoaded) {
        _profitPct = markupDefaults.profitPercent;
        _profitBaseMode = markupDefaults.profitBaseMode;
        _laborMode = markupDefaults.laborMode;
        _laborRate = markupDefaults.laborRate;
        _profitCtrl.text = _fmtNumInput(_profitPct);
        _laborCtrl.text = _fmtNumInput(_laborRate);
        if (shopDefaults != null) {
          if (shopDefaults.pricingMode == 'fullBars') {
            _mode = PricingMode.fullBars;
          } else if (shopDefaults.pricingMode == 'actualLength') {
            _mode = PricingMode.actualLength;
          }
          if (shopDefaults.pricingWastePct != null) {
            _wastePct = shopDefaults.pricingWastePct!;
            _wasteCtrl.text = _fmtNumInput(_wastePct);
          }
          if (shopDefaults.pricingUseItemOwnSpecs != null) {
            _useItemOwnMaterialSpecs = shopDefaults.pricingUseItemOwnSpecs!;
          }
          if (shopDefaults.pricingIncludeGlass != null &&
              widget.initialSelectedOptions?['pricing_include_glass'] == null) {
            _includeGlass = shopDefaults.pricingIncludeGlass!;
          }
          if (shopDefaults.pricingIncludeHw != null &&
              widget.initialSelectedOptions?['pricing_include_hw'] == null) {
            _includeHardware = shopDefaults.pricingIncludeHw!;
          }
        }
        _markupLoaded = true;
      }
      _markupLoaded = true;
      _syncValidSelection(ov);
      _loading = false;
    });
    _notifyParent(persistProject: false);
  }

  Future<void> _persistProjectConfigIfNeeded() async {
    if (_isStaffLoggedIn()) return;
    final pid = widget.projectId;
    if (pid == null || !_markupLoaded) return;
    try {
      await AppDatabase.instance.saveProjectPricingConfig(
        pid,
        ProjectPricingConfig(
          modeName: _mode.name,
          wastePercent: _wastePct,
          useItemOwnMaterialSpecs: _useItemOwnMaterialSpecs,
          selectedThickness: _selectedThickness,
          selectedColor: _selectedColor,
          includeGlass: _includeGlass,
          selectedGlassKey: _selectedGlassKey,
          includeHardware: _includeHardware,
          profitPercent: _profitPct,
          profitBaseMode: _profitBaseMode,
          laborMode: _laborMode,
          laborRate: _laborRate,
        ),
      );
    } catch (_) {
      // Guard against teardown / closed DB during rapid transitions.
    }
  }

  Future<void> _saveMarkupAsShopDefault() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    await AppDatabase.instance.savePricingMarkupDefaults(
      PricingMarkupDefaults(
        profitPercent: _profitPct,
        profitBaseMode: _profitBaseMode,
        laborMode: _laborMode,
        laborRate: _laborRate,
      ),
    );
    final cur = await AppDatabase.instance.getShopSelectionDefaults();
    final nextColors = Map<String, String>.from(cur.brandAluColors);
    final nextThicks = Map<String, String>.from(cur.brandAluThicknesses);
    final primaryBrand = widget.barGroups.isNotEmpty
        ? widget.barGroups.first.brand.trim().toUpperCase()
        : '';
    if (primaryBrand.isNotEmpty) {
      if (_selectedColor.isNotEmpty) nextColors[primaryBrand] = _selectedColor;
      if (_selectedThickness.isNotEmpty) {
        nextThicks[primaryBrand] = _selectedThickness;
      }
    }
    await AppDatabase.instance.saveShopSelectionDefaults(
      cur.copyWith(
        brandAluColors: nextColors,
        brandAluThicknesses: nextThicks,
        pricingMode: _mode.name,
        pricingWastePct: _wastePct,
        pricingUseItemOwnSpecs: _useItemOwnMaterialSpecs,
        pricingIncludeGlass: _includeGlass,
        pricingIncludeHw: _includeHardware,
      ),
    );
    if (!mounted) return;
    showToolkitSnackBar(
      context,
      'จำค่าตั้งต้นร้าน (วิธีคิดราคา, วัสดุ, กำไร ${_fmtNumInput(_profitPct)}% และค่าแรง) เรียบร้อยแล้ว',
    );
  }

  Object _buildEvalCacheKey() => (
        widget.projectId,
        widget.barGroups,
        widget.glasses,
        widget.hardware,
        widget.openingAreaSqM,
        widget.fallbackOpeningAreaSqM,
        widget.projectItems,
        _mode,
        _wastePct,
        _useItemOwnMaterialSpecs,
        _selectedThickness,
        _selectedColor,
        _includeGlass,
        _selectedGlassKey,
        _includeHardware,
        _profitPct,
        _profitBaseMode,
        _laborMode,
        _laborRate,
        _overrides,
        _overrides.length,
        _materialOverrides,
        _materialOverrides.length,
        PricingEngine.activeDiscountsSignature,
      );

  ({
    PricingCatalogAvailability avail,
    PricingSummary summary,
    List<ProjectItemPricingBreakdown> itemBreakdowns,
  }) _evaluateCurrentPricing() {
    final key = _buildEvalCacheKey();
    if (_cachedEvalKey == key &&
        _cachedAvail != null &&
        _cachedSummary != null &&
        _cachedItemBreakdowns != null) {
      return (
        avail: _cachedAvail!,
        summary: _cachedSummary!,
        itemBreakdowns: _cachedItemBreakdowns!,
      );
    }
    final avail = PricingEngine.computeAvailability(
      barGroups: widget.barGroups,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: _overrides,
      preferredColor: _selectedColor.isNotEmpty ? _selectedColor : null,
    );
    final summary = _computeSummary();
    final itemBreakdowns = _computeItemBreakdowns(summary);
    _cachedEvalKey = key;
    _cachedAvail = avail;
    _cachedSummary = summary;
    _cachedItemBreakdowns = itemBreakdowns;
    return (
      avail: avail,
      summary: summary,
      itemBreakdowns: itemBreakdowns,
    );
  }

  void _notifyParent({bool persistProject = true}) {
    if (persistProject) {
      _persistProjectConfigIfNeeded();
    }
    widget.onUseItemOwnSpecsChanged?.call(_useItemOwnMaterialSpecs);
    if (widget.onSummaryChanged != null ||
        widget.onProjectItemBreakdownsChanged != null) {
      final evaluated = _evaluateCurrentPricing();
      widget.onSummaryChanged?.call(evaluated.summary);
      if (widget.onProjectItemBreakdownsChanged != null) {
        widget.onProjectItemBreakdownsChanged!(evaluated.itemBreakdowns);
      }
    }
  }

  List<ProjectItemPricingBreakdown> _computeItemBreakdowns(
    PricingSummary summary,
  ) {
    final items = widget.projectItems;
    if (items == null || items.isEmpty) return const [];
    return PricingEngine.evaluateProjectItems(
      items: items,
      projectSummary: summary,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: _overrides,
      glassCatalog: SeedRepository.instance.glassRates,
      hardwareCatalog: SeedRepository.instance.hardwareRates,
      materialOverrides: _materialOverrides,
      useItemOwnMaterialSpecs: _useItemOwnMaterialSpecs,
    );
  }

  PricingSummary _computeSummary() {
    final gRates = _mergedGlassRates();
    final activeGlass = gRates.where((r) => r.rateKey == _selectedGlassKey);
    final glassRate = activeGlass.isNotEmpty
        ? activeGlass.first.effectivePrice
        : (gRates.isNotEmpty ? gRates.first.effectivePrice : 205.0);

    if (_isProjectMode) {
      return PricingEngine.evaluateProject(
        items: widget.projectItems!,
        mode: _mode,
        wastePercent: _wastePct,
        fallbackThickness: _selectedThickness,
        fallbackColor: _selectedColor,
        ormCatalog: SeedRepository.instance.allCatalogPrices,
        customOverrides: _overrides,
        includeGlass: _includeGlass,
        fallbackGlassKey: _selectedGlassKey,
        fallbackGlassRatePerSqM: glassRate,
        includeHardware: _includeHardware,
        glassCatalog: SeedRepository.instance.glassRates,
        hardwareCatalog: SeedRepository.instance.hardwareRates,
        materialOverrides: _materialOverrides,
        useItemOwnMaterialSpecs: _useItemOwnMaterialSpecs,
        laborMode: _laborMode,
        laborRate: _laborRate,
        profitPercent: _profitPct,
        profitBaseMode: _profitBaseMode,
      );
    }

    return PricingEngine.evaluate(
      barGroups: widget.barGroups,
      mode: _mode,
      wastePercent: _wastePct,
      selectedThickness: _selectedThickness,
      selectedColor: _selectedColor,
      useGroupSpecs: false,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: _overrides,
      glasses: widget.glasses,
      openingAreaSqM: widget.openingAreaSqM,
      fallbackOpeningAreaSqM: widget.fallbackOpeningAreaSqM,
      hardware: widget.hardware,
      includeGlass: _includeGlass,
      selectedGlassKey: _selectedGlassKey,
      glassRatePerSqM: glassRate,
      includeHardware: _includeHardware,
      hardwareCatalog: SeedRepository.instance.hardwareRates,
      materialOverrides: _materialOverrides,
      laborMode: _laborMode,
      laborRate: _laborRate,
      profitPercent: _profitPct,
      profitBaseMode: _profitBaseMode,
    );
  }

  Future<void> _openPerItemMaterialSpecDialog(
    int idx,
    ProjectItemPricingBreakdown b,
  ) async {
    final it = b.item;
    final cb = widget.onUpdateProjectItemSpec;
    if (cb == null) return;
    final itemGroups = BinPacker.packSingleCalculation(
      brandKey: it.priceBrandKey,
      sets: it.evaluatedSets,
    );
    final availBase = PricingEngine.computeAvailability(
      barGroups: itemGroups,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: _overrides,
      preferredColor: b.effectiveColor,
    );
    final gRates = _mergedGlassRates();
    String selColor = PricingEngine.pickBestAvailableColor(
      availBase.availableColors,
      preferredColor: b.effectiveColor,
    );
    final avail = PricingEngine.computeAvailability(
      barGroups: itemGroups,
      ormCatalog: SeedRepository.instance.allCatalogPrices,
      customOverrides: _overrides,
      preferredColor: selColor.isNotEmpty ? selColor : null,
    );
    String selThick = PricingEngine.pickBestAvailableThickness(
      avail.availableThicknesses,
      preferredThickness: b.effectiveThickness,
    );
    final origThick = selThick;
    final origColor = selColor;
    bool userChangedThick = false;
    bool userChangedColor = false;
    final resolved = PricingEngine.resolveItemMaterialSpec(
      item: it,
      fallbackThickness: _selectedThickness,
      fallbackColor: _selectedColor,
      fallbackIncludeGlass: _includeGlass,
      fallbackGlassKey: _selectedGlassKey,
      fallbackGlassRatePerSqM: 205.0,
      fallbackIncludeHardware: _includeHardware,
      mergedGlassRates: gRates,
    );
    bool incGlass = resolved.includeGlass;
    String selGlassKey = gRates.any((r) => r.rateKey == resolved.glassKey)
        ? resolved.glassKey
        : (gRates.isNotEmpty ? gRates.first.rateKey : _selectedGlassKey);
    final origGlassKey = selGlassKey;

    await showDialog<void>(
      context: context,
      builder: (ctx) => _wrapOfficeOnlyDialog(
        ctx,
        (ctx) => StatefulBuilder(
          builder: (ctx, setModal) {
          final liveAvail = PricingEngine.computeAvailability(
            barGroups: itemGroups,
            ormCatalog: SeedRepository.instance.allCatalogPrices,
            customOverrides: _overrides,
            preferredColor: selColor,
          );
          if (liveAvail.availableThicknesses.isNotEmpty &&
              !liveAvail.availableThicknesses.contains(selThick)) {
            selThick = PricingEngine.pickBestAvailableThickness(
              liveAvail.availableThicknesses,
              preferredThickness: selThick,
            );
          }
          return AlertDialog(
          title: Text('สเปกวัสดุเฉพาะรายการ · ${it.displayOrderTag(idx + 1)}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${it.patternTitle} (${it.brandTitle})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.slateDark,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('item_spec_thick_$selColor'),
                  isExpanded: true,
                  initialValue: liveAvail.availableThicknesses.contains(selThick)
                      ? selThick
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'ความหนาอลูมิเนียมของรายการนี้',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: liveAvail.availableThicknesses
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setModal(() {
                        selThick = v;
                        userChangedThick = true;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: liveAvail.availableColors.contains(selColor)
                      ? selColor
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'สีอลูมิเนียมของรายการนี้',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: liveAvail.availableColors
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: AlumetColorLabelRow(
                              colorName: c,
                              showSwatch:
                                  it.priceBrandKey.toUpperCase() == 'ALUMET',
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setModal(() {
                        selColor = v;
                        userChangedColor = true;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('รวมกระจกสำหรับรายการนี้'),
                  value: incGlass,
                  onChanged: (v) => setModal(() => incGlass = v),
                ),
                if (incGlass && gRates.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: gRates.any((r) => r.rateKey == selGlassKey)
                        ? selGlassKey
                        : gRates.first.rateKey,
                    decoration: const InputDecoration(
                      labelText: 'ชนิดกระจกของรายการนี้',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: gRates
                        .map((r) => DropdownMenuItem(
                              value: r.rateKey,
                              child: Text(
                                '${r.rateKey.replaceFirst("GLASS|", "")} · ฿${r.effectivePrice.toStringAsFixed(0)}/ตร.ม.',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModal(() => selGlassKey = v);
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () {
                if (_isStaffLoggedIn()) {
                  Navigator.pop(ctx);
                  return;
                }
                final nextOpts = Map<String, String>.from(it.selectedOptions);
                final thickChanged = userChangedThick || selThick != origThick;
                final existingAluThick =
                    nextOpts['spec_alu_thick']?.trim() ?? '';
                final hasSavedAluThick = existingAluThick.isNotEmpty &&
                    existingAluThick != 'ไม่ระบุ' &&
                    existingAluThick != 'ตามรายการ';
                if (thickChanged || !hasSavedAluThick) {
                  nextOpts['pricing_alu_thick'] = selThick;
                  nextOpts['spec_alu_thick'] = selThick;
                }

                final colorChanged = userChangedColor || selColor != origColor;
                final existingAluColor =
                    nextOpts['spec_alu_color']?.trim() ?? '';
                final hasSavedAluColor = existingAluColor.isNotEmpty &&
                    existingAluColor != 'ไม่ระบุ' &&
                    existingAluColor != 'ตามรายการ';
                if (colorChanged || !hasSavedAluColor) {
                  nextOpts['pricing_alu_color'] = selColor;
                  final normCol =
                      QuotationSpecFormatter.normalizePricingColorForQuotation(
                    selColor,
                    brandKey: it.priceBrandKey,
                  );
                  if (normCol != 'ตามรายการ' && normCol != 'ไม่ระบุ') {
                    nextOpts['spec_alu_color'] = normCol;
                  }
                }
                nextOpts['pricing_include_glass'] =
                    incGlass ? 'true' : 'false';
                if (incGlass) {
                  nextOpts['pricing_glass_key'] = selGlassKey;
                  final userChanged = selGlassKey != origGlassKey;
                  final existingType = nextOpts['spec_glass_type']?.trim() ?? '';
                  final existingThick =
                      nextOpts['spec_glass_thick']?.trim() ?? '';
                  final hasSavedType = existingType.isNotEmpty &&
                      existingType != 'ไม่ระบุ' &&
                      existingType != 'ตามรายการ' &&
                      existingType != 'ไม่รวมกระจก';
                  final hasSavedThick = existingThick.isNotEmpty &&
                      existingThick != 'ไม่ระบุ' &&
                      existingThick != 'ตามรายการ';
                  final parsed =
                      QuotationSpecFormatter.parseGlassRateKey(selGlassKey);
                  if (userChanged || !hasSavedType) {
                    if (parsed.glassType != 'ไม่ระบุ') {
                      nextOpts['spec_glass_type'] = parsed.glassType;
                    }
                  }
                  if (userChanged || !hasSavedThick) {
                    if (parsed.glassThickness != 'ไม่ระบุ') {
                      nextOpts['spec_glass_thick'] = parsed.glassThickness;
                    }
                  }
                } else {
                  nextOpts['spec_glass_type'] = 'ไม่รวมกระจก';
                  nextOpts.remove('spec_glass_thick');
                }
                Navigator.pop(ctx);
                cb(idx, it.copyWith(selectedOptions: nextOpts));
              },
              child: const Text('บันทึกเฉพาะรายการนี้'),
            ),
          ],
        );
        },
        ),
      ),
    );
  }

  Future<void> _openInlineProfilePriceDialog(ProfileCostLine ln) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final grp = ln.group;
    final sku = ln.matchedSku;
    final targetCode = sku?.code ??
        PricingEngine.expandCandidateCodes(grp.code).firstOrNull ??
        grp.code.trim();
    final targetThick = sku?.thickness ??
        (_selectedThickness.isNotEmpty ? _selectedThickness : '1.2 มม.');
    final targetColor = sku?.color ??
        (_selectedColor.isNotEmpty ? _selectedColor : 'อบดำ (8816)');
    final stockM = sku?.stockM ?? (grp.stockLengthMm / 1000.0);

    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _InlineProfilePriceDialog(
        line: ln,
        targetCode: targetCode,
        targetThick: targetThick,
        targetColor: targetColor,
        stockM: stockM,
        overrides: _overrides,
      ),
    );
    if (changed == true && mounted) {
      await _reloadOverrides();
    }
  }

  Future<void> _openInlineGlassRateDialog(MaterialRateItem rate) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _InlineGlassRateDialog(rate: rate),
    );
    if (changed == true && mounted) {
      await _reloadOverrides();
    }
  }

  Future<void> _openInlineHardwareRateDialog(HardwareCostLine ln) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _InlineHardwareRateDialog(line: ln),
    );
    if (changed == true && mounted) {
      await _reloadOverrides();
    }
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      if (_isStaffLoggedIn()) {
        setState(() {});
      } else {
        _reloadOverrides();
      }
    }
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _wasteCtrl.dispose();
    _profitCtrl.dispose();
    _laborCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDealerDiscountsDialog() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final updated = await showDealerProfileDiscountsDialog(context);
    if (updated != null && mounted) {
      setState(() {});
      _notifyParent(persistProject: false);
      showToolkitSnackBar(
        context,
        'อัปเดตส่วนลดดีลเลอร์เส้นอะลูมิเนียมเรียบร้อยแล้ว',
      );
    }
  }

  Widget? _buildDealerDiscountPill(PricingSummary summary) {
    if (widget.barGroups.isEmpty) return null;
    final brandsInJob = <String>[];
    if (summary.lines.isNotEmpty) {
      for (final ln in summary.lines) {
        final b = (ln.matchedSku?.brand ?? ln.group.brand).trim().toUpperCase();
        if (b.isNotEmpty && !brandsInJob.contains(b)) {
          brandsInJob.add(b);
        }
      }
    } else {
      for (final g in widget.barGroups) {
        final b = g.brand.trim().toUpperCase();
        if (b.isNotEmpty && !brandsInJob.contains(b)) {
          brandsInJob.add(b);
        }
      }
    }
    final activeLabels = <String>[];
    for (final b in brandsInJob) {
      final pct = PricingEngine.discountPercentForBrand(b);
      if (pct > 0) {
        activeLabels.add('$b -${PricingEngine.formatDiscountPercent(pct)}%');
      }
    }
    if (activeLabels.isEmpty) return null;

    final text = 'ส่วนลดเส้น ${activeLabels.join(', ')} · แตะปรับ';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        key: const ValueKey('pricing_dealer_discount_chip'),
        borderRadius: BorderRadius.circular(10),
        onTap: _openDealerDiscountsDialog,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF6EE7B7)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.local_offer_outlined,
                size: 15,
                color: Color(0xFF047857),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF065F46),
                  ),
                ),
              ),
              const Icon(
                Icons.tune_rounded,
                size: 15,
                color: Color(0xFF047857),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedBody();
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final evaluated = _evaluateCurrentPricing();
    final avail = evaluated.avail;
    final summary = evaluated.summary;
    final itemBreakdowns = evaluated.itemBreakdowns;
    final glassRates = _mergedGlassRates();
    final activeGlassItem =
        glassRates.where((r) => r.rateKey == _selectedGlassKey).firstOrNull ??
            (glassRates.isNotEmpty ? glassRates.first : null);
    final hasAnyEstimated = summary.lines.any((l) => l.isEstimatedPrice);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        // Quick Action Pills (Compact single-row horizontal bar on phone screens)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ActionChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: const Icon(Icons.price_change_outlined,
                    size: 16, color: ToolkitColors.royalBlue),
                label: const Text('ศูนย์จัดการ/อัปเดตราคา',
                    style: TextStyle(fontSize: 12.5)),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CustomPriceScreen()),
                  );
                  _reloadOverrides();
                },
              ),
              const SizedBox(width: 6),
              ActionChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: const Icon(Icons.architecture_rounded,
                    size: 16, color: ToolkitColors.royalBlue),
                label: const Text('เพิ่มชุดโปรไฟล์ใหม่',
                    style: TextStyle(fontSize: 12.5)),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CustomSystemListScreen(),
                    ),
                  );
                  _reloadOverrides();
                },
              ),
              const SizedBox(width: 6),
              ActionChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: const Icon(Icons.storefront_outlined,
                    size: 16, color: ToolkitColors.royalBlue),
                label: const Text('ข้อมูลร้านของฉัน',
                    style: TextStyle(fontSize: 12.5)),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ShopInfoScreen()),
                  );
                  _reloadOverrides();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Controls Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'วิธีคิดต้นทุนอลูมิเนียม',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              SegmentedButton<PricingMode>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: PricingMode.actualLength,
                    label: Text('ตามระยะใช้จริง'),
                  ),
                  ButtonSegment(
                    value: PricingMode.fullBars,
                    label: Text('ซื้อเต็มเส้น'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) {
                  final next = sel.first;
                  setState(() {
                    _mode = next;
                    if (next == PricingMode.fullBars) {
                      _wastePct = 0.0;
                      _wasteCtrl.text = '0';
                    } else {
                      _wastePct = 20.0;
                      _wasteCtrl.text = '20';
                    }
                  });
                  _notifyParent();
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text(
                    'เผื่อเสีย (%)',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: _wasteCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration(
                        suffixText: '%',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final parsed = double.tryParse(v.trim());
                        if (parsed != null && parsed.isFinite) {
                          setState(() => _wastePct = parsed.clamp(0.0, 100.0));
                          _notifyParent();
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 12),
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                      ),
                      child: Slider(
                        value: _wastePct.clamp(0.0, 50.0),
                        min: 0,
                        max: 50,
                        divisions: 50,
                        label: '${_wastePct.round()}%',
                        onChanged: (v) {
                          final next = v.roundToDouble();
                          if (next == _wastePct) return;
                          setState(() {
                            _wastePct = next;
                            _wasteCtrl.text = _wastePct.round().toString();
                          });
                          _notifyParent(persistProject: false);
                        },
                        onChangeEnd: (_) {
                          _persistProjectConfigIfNeeded();
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_isProjectMode) ...[
                SegmentedButton<bool>(
                  key: const ValueKey('pricing_item_spec_mode_seg'),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('แยกสเปกแต่ละรายการ',
                          style: TextStyle(fontSize: 12)),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('ใช้สเปกเดียวทั้งโปรเจกต์',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  selected: {_useItemOwnMaterialSpecs},
                  onSelectionChanged: (sel) {
                    setState(() => _useItemOwnMaterialSpecs = sel.first);
                    _notifyParent();
                  },
                ),
                const SizedBox(height: 4),
                Text(
                  _useItemOwnMaterialSpecs
                      ? 'รายการแต่ละชุดใช้อลูมิเนียม/กระจกที่เลือกไว้แยกกัน (ค่าด้านล่างใช้เป็นค่าตั้งต้นเฉพาะรายการที่ยังไม่ระบุ)'
                      : 'บังคับใช้ความหนา สีอลูมิเนียม และกระจกด้านล่างกับทุกรายการในโปรเจกต์นี้เท่านั้น',
                  style: const TextStyle(
                    fontSize: 11.2,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (widget.barGroups.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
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
                          'ไม่ใช้เส้นอลูมิเนียม (0 เส้น) — คำนวณราคากระจกและอุปกรณ์ฟิตติ้งด้านล่างทันที',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        key: ValueKey(
                            'thick_${_selectedThickness}_${avail.availableThicknesses.join(",")}'),
                        initialValue: avail.availableThicknesses
                                .contains(_selectedThickness)
                            ? _selectedThickness
                            : null,
                        decoration: InputDecoration(
                          labelText: (_isProjectMode && _useItemOwnMaterialSpecs)
                              ? 'ความหนาตั้งต้น'
                              : 'ความหนาอลูมิเนียม',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: avail.availableThicknesses
                            .map((t) => DropdownMenuItem(
                                value: t,
                                child: Text(t,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13))))
                            .toList(),
                        onChanged: avail.availableThicknesses.isEmpty
                            ? null
                            : (v) {
                                if (v != null) {
                                  widget.onUserChangedThickness?.call();
                                  setState(() => _selectedThickness = v);
                                  _notifyParent();
                                }
                              },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        key: ValueKey(
                            'color_${_selectedColor}_${avail.availableColors.join(",")}'),
                        initialValue:
                            avail.availableColors.contains(_selectedColor)
                                ? _selectedColor
                                : null,
                        decoration: InputDecoration(
                          labelText: (_isProjectMode && _useItemOwnMaterialSpecs)
                              ? 'สีตั้งต้น'
                              : 'สีอลูมิเนียม',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: avail.availableColors
                            .map((c) => DropdownMenuItem(
                                  value: c,
                                  child: AlumetColorLabelRow(
                                    colorName: c,
                                    showSwatch: widget.barGroups.any(
                                          (g) =>
                                              g.brand.toUpperCase() == 'ALUMET',
                                        ) ||
                                        summary.lines.any(
                                          (l) =>
                                              l.matchedSku?.brand
                                                  .toUpperCase() ==
                                              'ALUMET',
                                        ),
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ))
                            .toList(),
                        onChanged: avail.availableColors.isEmpty
                            ? null
                            : (v) {
                                if (v != null) {
                                  widget.onUserChangedColor?.call();
                                  setState(() {
                                    _selectedColor = v;
                                    _syncValidSelection(_overrides);
                                  });
                                  _notifyParent();
                                }
                              },
                      ),
                    ),
                  ],
                ),
              ?_buildDealerDiscountPill(summary),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('btn_pricing_material_shop_defaults'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                  ),
                  onPressed: _saveMarkupAsShopDefault,
                  icon: const Icon(Icons.bookmark_added_outlined, size: 15),
                  label: const Text(
                    'จำค่าตั้งต้นร้าน',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (summary.matchedCount < summary.totalCount) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Text(
                    'มีบางรหัสที่รอตั้งราคา: แตะที่แถวรายการด้านล่างเพื่อกรอกราคาต่อเส้นได้ทันที ระบบจะคำนวณรวมให้สดทันที',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF92400E),
                      height: 1.4,
                    ),
                  ),
                ),
              ] else if (hasAnyEstimated) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: ToolkitColors.softBlueBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: ToolkitColors.royalBlue.withValues(alpha: 0.25),
                    ),
                  ),
                  child: const Text(
                    'หมายเหตุ: บางรหัสใช้ราคาอ้างอิงประมาณการ คุณสามารถแตะที่แถวหน้าตัดใดก็ได้เพื่อปรับเป็นราคาซื้อจริงของร้านคุณทันที',
                    style: TextStyle(
                      fontSize: 12,
                      color: ToolkitColors.deepNavy,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Grand Total Cost & Suggested Selling Price Banner (Immediately visible on screen!)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ToolkitColors.slateDark,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (_includeGlass || _includeHardware)
                              ? 'ต้นทุนวัสดุรวมสุทธิ'
                              : 'ต้นทุนเส้นอลูมิเนียมรวม',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        Text(
                          'จับคู่ราคาเส้นได้ ${summary.matchedCount}/${summary.totalCount} รายการ',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF93C5FD),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '฿${_bahtFmt.format(summary.totalCost)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              if (_includeGlass || _includeHardware) ...[
                const Divider(color: Color(0xFF334155), height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 2,
                  children: [
                    Text(
                      'อลูมิเนียม: ฿${_bahtFmt.format(summary.aluminumCost)}',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFFE2E8F0)),
                    ),
                    if (_includeGlass)
                      Text(
                        'กระจก (${summary.totalGlassAreaSqM.toStringAsFixed(2)} ตร.ม.): ฿${_bahtFmt.format(summary.glassCost)}',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFFBAE6FD)),
                      ),
                    if (_includeHardware)
                      Text(
                        'อุปกรณ์: ฿${_bahtFmt.format(summary.hardwareCost)}',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFFFDE68A)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (summary.laborCost > 0 || summary.profitAmount > 0) ...[
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        children: [
                          if (summary.laborCost > 0)
                            Text(
                              '+ ค่าแรง: ฿${_bahtFmt.format(summary.laborCost)}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFFFCD34D),
                              ),
                            ),
                          if (summary.profitAmount > 0)
                            Text(
                              '+ กำไร (${_fmtNumInput(summary.profitPercent)}%): ฿${_bahtFmt.format(summary.profitAmount)}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF86EFAC),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'ราคาเสนอขายแนะนำสุทธิ',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                summary.profitBaseMode ==
                                        ProfitBaseMode.materialAndLabor
                                    ? 'รวมต้นทุน + ค่าแรง + กำไรจากยอดรวม'
                                    : 'รวมต้นทุน + กำไรจากวัสดุ + ค่าแรง',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '฿${_bahtFmt.format(summary.suggestedSellingPrice)}',
                          key: const ValueKey('pricing_suggested_selling_price'),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF4ADE80),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Compact Profit % & Labor Cost Controls Card (Right underneath Summary Banner!)
        Container(
          padding: const EdgeInsets.all(11),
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
                  const Expanded(
                    child: Text(
                      'ปรับเปอร์เซ็นต์กำไร (%) และค่าแรงติดตั้ง',
                      style: TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _saveMarkupAsShopDefault,
                    icon: const Icon(Icons.bookmark_added_outlined, size: 14),
                    label: const Text(
                      'จำค่าตั้งต้นร้าน',
                      style:
                          TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),

              // Profit % inline TextField + Slider
              Row(
                children: [
                  const Text(
                    'กำไร',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 68,
                    child: TextField(
                      key: const ValueKey('pricing_profit_pct_field'),
                      controller: _profitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration(
                        suffixText: '%',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final parsed = double.tryParse(v.trim());
                        if (parsed != null && parsed.isFinite) {
                          setState(
                              () => _profitPct = parsed.clamp(0.0, 200.0));
                          _notifyParent();
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 12),
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                      ),
                      child: Slider(
                        key: const ValueKey('pricing_profit_pct_slider'),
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
                          });
                          _notifyParent(persistProject: false);
                        },
                        onChangeEnd: (_) {
                          _persistProjectConfigIfNeeded();
                        },
                      ),
                    ),
                  ),
                ],
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ...[15.0, 20.0, 25.0, 30.0, 40.0, 50.0].map((pct) {
                      final selected = (_profitPct - pct).abs() < 0.01;
                      return Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          label: Text('${pct.round()}%',
                              style: const TextStyle(fontSize: 11.5)),
                          selected: selected,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) {
                            setState(() {
                              _profitPct = pct;
                              _profitCtrl.text = pct.round().toString();
                            });
                            _notifyParent();
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: const Text(
                        'คิดกำไรจากต้นทุนวัสดุ',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected: _profitBaseMode == ProfitBaseMode.materialOnly,
                      selectedColor: ToolkitColors.softBlueBg,
                      onSelected: (_) {
                        setState(() =>
                            _profitBaseMode = ProfitBaseMode.materialOnly);
                        _notifyParent();
                      },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: const Text(
                        'คิดกำไรรวมค่าแรงด้วย',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected:
                          _profitBaseMode == ProfitBaseMode.materialAndLabor,
                      selectedColor: ToolkitColors.softBlueBg,
                      onSelected: (_) {
                        setState(() =>
                            _profitBaseMode = ProfitBaseMode.materialAndLabor);
                        _notifyParent();
                      },
                    ),
                  ],
                ),
              ),

              const Divider(height: 12),

              // Labor Cost Mode: Row 1 = all 3 modes 100% visible on phone; Row 2 = input + quick presets
              Row(
                children: [
                  const Text(
                    'ค่าแรง',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding:
                              const EdgeInsets.symmetric(horizontal: 5),
                          label: const Text('บาท/ตร.ม.',
                              style: TextStyle(fontSize: 11.5)),
                          selected: _laborMode == LaborCostMode.perSqM,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) {
                            setState(() => _laborMode = LaborCostMode.perSqM);
                            _notifyParent();
                          },
                        ),
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding:
                              const EdgeInsets.symmetric(horizontal: 5),
                          label: const Text('เหมาทั้งงาน (บาท)',
                              style: TextStyle(fontSize: 11.5)),
                          selected: _laborMode == LaborCostMode.flatBaht,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) {
                            setState(() => _laborMode = LaborCostMode.flatBaht);
                            _notifyParent();
                          },
                        ),
                        ChoiceChip(
                          key: const ValueKey('pricing_labor_pct_chip'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding:
                              const EdgeInsets.symmetric(horizontal: 5),
                          label: const Text('% ค่าของ',
                              style: TextStyle(fontSize: 11.5)),
                          selected:
                              _laborMode == LaborCostMode.percentOfMaterial,
                          selectedColor: ToolkitColors.softBlueBg,
                          onSelected: (_) {
                            setState(() {
                              _laborMode = LaborCostMode.percentOfMaterial;
                              if (_laborRate > 200.0) {
                                _laborRate = 20.0;
                                _laborCtrl.text = '20';
                              }
                            });
                            _notifyParent();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  SizedBox(
                    width: 108,
                    child: TextField(
                      key: const ValueKey('pricing_labor_rate_field'),
                      controller: _laborCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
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
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final parsed = double.tryParse(v.trim());
                        if (parsed != null && parsed.isFinite && parsed >= 0) {
                          setState(() {
                            _laborRate =
                                _laborMode == LaborCostMode.percentOfMaterial
                                    ? parsed.clamp(0.0, 200.0)
                                    : parsed.clamp(0.0, 1e9);
                          });
                          _notifyParent();
                        } else if (v.trim().isEmpty) {
                          setState(() => _laborRate = 0.0);
                          _notifyParent();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: (_laborMode == LaborCostMode.perSqM
                                ? const [0.0, 300.0, 400.0, 500.0, 600.0]
                                : (_laborMode == LaborCostMode.percentOfMaterial
                                    ? const [0.0, 10.0, 15.0, 20.0, 25.0, 30.0]
                                    : const [
                                        0.0,
                                        1000.0,
                                        2000.0,
                                        3000.0,
                                        5000.0,
                                      ]))
                            .map((rate) {
                          final selected = (_laborRate - rate).abs() < 0.01;
                          final lbl = rate == 0
                              ? 'ไม่คิด'
                              : (_laborMode == LaborCostMode.percentOfMaterial
                                  ? '${rate.round()}%'
                                  : '฿${NumberFormat('#,##0', 'en_US').format(rate)}');
                          return Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              label: Text(lbl,
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: selected,
                              selectedColor: ToolkitColors.softBlueBg,
                              onSelected: (_) {
                                setState(() {
                                  _laborRate = rate;
                                  _laborCtrl.text = _fmtNumInput(rate);
                                });
                                _notifyParent();
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _laborMode == LaborCostMode.perSqM
                    ? (summary.laborCost > 0
                        ? 'พื้นที่ช่องเปิดรวม ${summary.openingAreaSqM.toStringAsFixed(2)} ตร.ม. × ฿${_fmtNumInput(_laborRate)} = ค่าแรงรวม ฿${_bahtFmt.format(summary.laborCost)}'
                        : 'พื้นที่ช่องเปิดรวม ${summary.openingAreaSqM.toStringAsFixed(2)} ตร.ม. · ยังไม่รวมค่าแรง')
                    : (_laborMode == LaborCostMode.percentOfMaterial
                        ? (summary.laborCost > 0
                            ? 'ต้นทุนวัสดุ ฿${_bahtFmt.format(summary.totalCost)} × ${_fmtNumInput(_laborRate)}% = ค่าแรงรวม ฿${_bahtFmt.format(summary.laborCost)}'
                            : 'คิดค่าแรงเป็น % ของต้นทุนวัสดุ · ยังไม่รวมค่าแรง')
                        : (summary.laborCost > 0
                            ? 'ค่าแรงเหมาทั้งงานรวม ฿${_bahtFmt.format(summary.laborCost)}'
                            : 'ยังไม่รวมค่าแรงเหมาทั้งงาน')),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: ToolkitColors.slateMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Per-Model / Per-Opening Cost & Selling Breakdown (Multi-model project clarity!)
        if (itemBreakdowns.isNotEmpty) ...[
          Container(
            key: const ValueKey('pricing_per_model_breakdown_card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: ToolkitColors.royalBlue.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.analytics_outlined,
                      size: 18,
                      color: ToolkitColors.royalBlue,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'สรุปต้นทุนและราคาขายแยกรายรุ่น (${itemBreakdowns.length} รายการ)',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: ToolkitColors.deepNavy,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  'คำนวณแยกราคาขายตามต้นทุนหน้าตัดจริงของแต่ละรุ่น (ยังคงส่วนประหยัดจากการแชร์เส้นรวมทั้งโปรเจกต์)',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
                const Divider(height: 14),
                ...List.generate(itemBreakdowns.length, (idx) {
                  final b = itemBreakdowns[idx];
                  final it = b.item;
                  final tag = it.displayOrderTag(idx + 1);
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: idx == itemBreakdowns.length - 1 ? 0 : 10,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ToolkitColors.bgScaffold,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ToolkitColors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: ToolkitColors.softBlueBg,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  tag,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: ToolkitColors.royalBlue,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      it.patternTitle,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: ToolkitColors.slateDark,
                                      ),
                                    ),
                                    Text(
                                      '${it.brandTitle} · ${b.totalUnits} ชุด · ${b.openingAreaSqM.toStringAsFixed(2)} ตร.ม.',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: ToolkitColors.slateMuted,
                                      ),
                                    ),
                                    if (b.effectiveThickness.isNotEmpty ||
                                        b.effectiveColor.isNotEmpty ||
                                        b.effectiveGlassLabel.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          [
                                            if (b.effectiveThickness.isNotEmpty)
                                              b.effectiveThickness,
                                            if (b.effectiveColor.isNotEmpty)
                                              b.effectiveColor,
                                            if (b.effectiveGlassLabel.isNotEmpty)
                                              b.effectiveGlassLabel,
                                          ].join(' · '),
                                          key: ValueKey(
                                              'proj_model_spec_label_$idx'),
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: ToolkitColors.deepNavy,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '฿${_bahtFmt.format(b.unitSellingPrice)} / ชุด',
                                    key: ValueKey('proj_model_unit_price_$idx'),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: ToolkitColors.royalBlue,
                                    ),
                                  ),
                                  Text(
                                    'รวม ฿${_bahtFmt.format(b.suggestedTotalPrice)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: ToolkitColors.successGreen,
                                    ),
                                  ),
                                  if (widget.onUpdateProjectItemSpec != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: InkWell(
                                        key: ValueKey(
                                            'btn_edit_item_material_$idx'),
                                        onTap: () =>
                                            _openPerItemMaterialSpecDialog(
                                                idx, b),
                                        child: const Text(
                                          'แก้สี/กระจก',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: ToolkitColors.royalBlue,
                                            decoration:
                                                TextDecoration.underline,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'ต้นทุนวัสดุจัดสรร ฿${_bahtFmt.format(b.allocatedMaterialCost)} (เฉลี่ย ฿${_bahtFmt.format(b.materialCostPerUnit)}/ชุด)'
                            '${b.laborCost > 0 ? ' · ค่าแรง ฿${_bahtFmt.format(b.laborCost)}' : ''}'
                            '${b.profitAmount > 0 ? ' · กำไร ฿${_bahtFmt.format(b.profitAmount)}' : ''}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 1. Aluminum Breakdown Table (1-Tap Price Edit + Swap/Add Part!)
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
                  const Expanded(
                    child: Text(
                      '1. รายละเอียดต้นทุนเส้นอลูมิเนียม',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onAddAluminum != null)
                    TextButton.icon(
                      key: const ValueKey('tab4_add_alu'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: widget.onAddAluminum,
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label: const Text(
                        'เพิ่มเส้น',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    const Text(
                      'แตะแถวเพื่อแก้ราคา',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: ToolkitColors.royalBlue,
                      ),
                    ),
                ],
              ),
              const Divider(),
              ...summary.lines.map((ln) {
                final g = ln.group;
                final usedM = (g.exactCutSumMm / 1000.0).toStringAsFixed(2);
                final profImg =
                    AluproImageRegistry.instance.resolveProfileAsset(
                  code: g.code,
                  name: g.combinedNames,
                  brandKey: ln.matchedSku?.brand ?? g.brand,
                );
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openInlineProfilePriceDialog(ln),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (profImg != null) ...[
                          AluproThumbnail(
                            assetPath: profImg,
                            width: 48,
                            height: 36,
                            showZoomBadge: true,
                            zoomTitle: '${g.code} · ${g.combinedNames}',
                            zoomSubtitle:
                                '${ln.matchNote} · ใช้รวม $usedM ม. (${g.totalBars} เส้น)',
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${g.code} · ${g.combinedNames}',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${ln.matchNote} · ใช้รวม $usedM ม. (${g.totalBars} เส้น)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ln.isMatched
                                      ? (ln.isCustomPrice
                                          ? ToolkitColors.vipGoldText
                                          : ToolkitColors.slateMuted)
                                      : const Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ln.isMatched
                                      ? '฿${_bahtFmt.format(ln.lineCost!)}'
                                      : 'แตะตั้งราคา',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: ln.isMatched
                                        ? ToolkitColors.royalBlue
                                        : const Color(0xFFDC2626),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.edit_outlined,
                                  size: 13,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ],
                            ),
                            if (ln.unitPricePerBar != null)
                              Text(
                                '฿${_bahtFmt.format(ln.unitPricePerBar!)} / เส้น',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ),
                          ],
                        ),
                        if (widget.onEditProfileGroup != null) ...[
                          const SizedBox(width: 2),
                          IconButton(
                            tooltip: 'เปลี่ยน / ลบหน้าตัดนี้',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 30, minHeight: 30),
                            onPressed: () => widget.onEditProfileGroup!(g),
                            icon: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 18,
                              color: ToolkitColors.royalBlue,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),

        // 2. Glass Costing Card
        if (widget.glasses.isNotEmpty) ...[
          const SizedBox(height: 12),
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
                    const Expanded(
                      child: Text(
                        '2. ต้นทุนกระจกสั่งตัด',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      _includeGlass
                          ? '฿${_bahtFmt.format(summary.glassCost)}'
                          : 'ไม่รวม',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _includeGlass
                            ? ToolkitColors.royalBlue
                            : ToolkitColors.slateMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Switch(
                      value: _includeGlass,
                      onChanged: (v) {
                        setState(() => _includeGlass = v);
                        widget.onUserChangedGlass?.call();
                        _notifyParent();
                      },
                    ),
                  ],
                ),
                if (_includeGlass && glassRates.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          key: ValueKey('gls_$_selectedGlassKey'),
                          initialValue: glassRates
                                  .any((r) => r.rateKey == _selectedGlassKey)
                              ? _selectedGlassKey
                              : glassRates.first.rateKey,
                          decoration: const InputDecoration(
                            labelText: 'เลือกชนิดและความหนากระจก',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: glassRates
                              .map(
                                (r) => DropdownMenuItem(
                                  value: r.rateKey,
                                  child: Text(
                                    '${r.name} · ฿${r.effectivePrice.toStringAsFixed(0)}/ตร.ม.',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedGlassKey = v);
                              widget.onUserChangedGlass?.call();
                              _notifyParent();
                            }
                          },
                        ),
                      ),
                      if (activeGlassItem != null) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _openInlineGlassRateDialog(activeGlassItem),
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('แก้ราคา'),
                        ),
                      ],
                    ],
                  ),
                  const Divider(height: 18),
                  ...List.generate(summary.glassLines.length, (gi) {
                    final gl = summary.glassLines[gi];
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: widget.onEditGlass != null
                          ? () => widget.onEditGlass!(gi, gl.item)
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 4, horizontal: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    gl.item.name,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    gl.note,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              gl.lineCost != null
                                  ? '฿${_bahtFmt.format(gl.lineCost!)}'
                                  : 'วัดหน้างาน',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                            if (widget.onEditGlass != null) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.swap_horiz_rounded,
                                size: 16,
                                color: ToolkitColors.royalBlue,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                  if (widget.onAddGlass != null) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const ValueKey('tab4_add_glass'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.onAddGlass,
                        icon: const Icon(Icons.add_rounded, size: 15),
                        label: const Text(
                          'เพิ่มกระจกนอกสูตร',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],

        // 3. Hardware Costing Card (1-Tap Price Edit + Swap/Add Part!)
        if (widget.hardware.isNotEmpty) ...[
          const SizedBox(height: 12),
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
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '3. ต้นทุนอุปกรณ์ประกอบ',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'แตะที่รายการเพื่อแก้ราคา / เปลี่ยนรูปอุปกรณ์',
                            style: TextStyle(
                              fontSize: 11,
                              color: ToolkitColors.slateMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _includeHardware
                          ? '฿${_bahtFmt.format(summary.hardwareCost)}'
                          : 'ไม่รวม',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _includeHardware
                            ? ToolkitColors.royalBlue
                            : ToolkitColors.slateMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Switch(
                      value: _includeHardware,
                      onChanged: (v) {
                        setState(() => _includeHardware = v);
                        _notifyParent();
                      },
                    ),
                  ],
                ),
                if (_includeHardware) ...[
                  const Divider(height: 14),
                  ...List.generate(summary.hardwareLines.length, (hi) {
                    final hl = summary.hardwareLines[hi];
                    final h = hl.item;
                    final hwImg = AluproImageRegistry.instance
                        .resolveHardwareAsset(code: h.code, name: h.name);
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _openInlineHardwareRateDialog(hl),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 5, horizontal: 2),
                        child: Row(
                          children: [
                            if (hwImg != null) ...[
                              AluproThumbnail(
                                assetPath: hwImg,
                                width: 42,
                                height: 32,
                                showZoomBadge: false,
                              ),
                              const SizedBox(width: 8),
                            ] else ...[
                              Container(
                                width: 42,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: ToolkitColors.cardBorder,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.add_a_photo_outlined,
                                  size: 15,
                                  color: ToolkitColors.slateMuted,
                                ),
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
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: ToolkitColors.royalBlue,
                                      ),
                                    ),
                                  Text(
                                    h.name,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    hl.note,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: ToolkitColors.slateMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  hl.lineCost != null
                                      ? '฿${_bahtFmt.format(hl.lineCost!)}'
                                      : 'ตามหน้างาน',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: hl.lineCost != null
                                        ? ToolkitColors.slateDark
                                        : ToolkitColors.slateMuted,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.edit_outlined,
                                  size: 13,
                                  color: ToolkitColors.slateMuted,
                                ),
                              ],
                            ),
                            if (widget.onEditHardware != null) ...[
                              const SizedBox(width: 2),
                              IconButton(
                                tooltip: 'เปลี่ยน / ลบอุปกรณ์นี้',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                onPressed: () =>
                                    widget.onEditHardware!(hi, h),
                                icon: const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 17,
                                  color: ToolkitColors.royalBlue,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                  if (widget.onAddHardware != null) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const ValueKey('tab4_add_hw'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.onAddHardware,
                        icon: const Icon(Icons.add_rounded, size: 15),
                        label: const Text(
                          'เพิ่มอุปกรณ์นอกสูตร',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],

        // Quick Add Buttons if Glass or Hardware card is currently empty
        if ((widget.glasses.isEmpty && widget.onAddGlass != null) ||
            (widget.hardware.isEmpty && widget.onAddHardware != null)) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (widget.glasses.isEmpty && widget.onAddGlass != null)
                OutlinedButton.icon(
                  onPressed: widget.onAddGlass,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('เพิ่มกระจกนอกสูตร'),
                ),
              if (widget.hardware.isEmpty && widget.onAddHardware != null)
                OutlinedButton.icon(
                  onPressed: widget.onAddHardware,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('เพิ่มอุปกรณ์นอกสูตร'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// =============================================================================
// PDF Preview & Share Screen (Single Cut & Project PDF)
// =============================================================================
class PdfPreviewAndShareScreen extends StatefulWidget {
  final String title;
  final String fileName;
  final Uint8List pdfBytes;
  final bool containsPricing;
  final Future<CloudShareLinkResult> Function()? onCreateShareLink;
  final String? shareLinkDocTitle;
  final String? shareLinkDescription;

  const PdfPreviewAndShareScreen({
    super.key,
    required this.title,
    required this.fileName,
    required this.pdfBytes,
    this.containsPricing = false,
    this.onCreateShareLink,
    this.shareLinkDocTitle,
    this.shareLinkDescription,
  });

  @override
  State<PdfPreviewAndShareScreen> createState() =>
      _PdfPreviewAndShareScreenState();
}

class _PdfPreviewAndShareScreenState extends State<PdfPreviewAndShareScreen> {
  bool _busy = false;
  bool _sharingLink = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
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

  bool get _isRestrictedNow => widget.containsPricing && _isStaffLoggedIn();

  Future<void> _share() async {
    if (_busy) return;
    if (_isRestrictedNow) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _busy = true);
    try {
      await Printing.sharePdf(
        bytes: widget.pdfBytes,
        filename: widget.fileName,
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถแชร์ PDF ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() async {
    if (_busy) return;
    if (_isRestrictedNow) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _busy = true);
    try {
      await Printing.layoutPdf(
        name: widget.fileName,
        onLayout: (_) async => widget.pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถพิมพ์/บันทึก PDF ได้: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareLinkToLine() async {
    final cb = widget.onCreateShareLink;
    if (cb == null || _sharingLink || _busy) return;
    if (_isRestrictedNow) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _sharingLink = true);
    try {
      final res = await cb();
      if (!mounted) return;
      if (res.ok && res.shareUrl.isNotEmpty) {
        await copyAndShowShareLinkSheet(
          context,
          docTitle: widget.shareLinkDocTitle ?? widget.title,
          shareUrl: res.shareUrl,
          shareText: res.shareText,
          descriptionText: widget.shareLinkDescription ??
              'เปิดแชทใน LINE หรือ LINE@ แล้วกดค้างเพื่อ "วาง" (Paste) ส่งได้เลย หรือกดปุ่มสีเขียวเพื่อส่งเข้า LINE / LINE@ ทันที ผู้รับเปิดดูเอกสาร A4 (พร้อมรูปเส้นและอุปกรณ์) และบันทึก PDF ได้โดยไม่ต้องล็อกอิน',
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
      if (mounted) setState(() => _sharingLink = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isRestrictedNow) {
      return _buildStaffRestrictedScaffold(context, widget.title);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.onCreateShareLink != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.icon(
                key: const ValueKey('pdf_preview_share_line_link_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: ToolkitColors.lineGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: (_busy || _sharingLink) ? null : _shareLinkToLine,
                icon: _sharingLink
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.link_rounded, size: 17),
                label: const Text(
                  'แชร์ลิงก์ LINE',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          IconButton(
            tooltip: 'แชร์ PDF',
            onPressed: _busy ? null : _share,
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
            tooltip: 'พิมพ์ / บันทึก PDF',
            onPressed: _busy ? null : _print,
            icon: const Icon(Icons.print_outlined),
          ),
        ],
      ),
      body: PdfPreview(
        build: (_) async => widget.pdfBytes,
        pdfFileName: widget.fileName,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
      ),
    );
  }
}

// =============================================================================
// 3-Tab Price Management & Bulk Update Center (ศูนย์จัดการและอัปเดตราคา)
// =============================================================================
class CustomPriceScreen extends StatefulWidget {
  final int initialTabIndex;

  const CustomPriceScreen({super.key, this.initialTabIndex = 0});

  @override
  State<CustomPriceScreen> createState() => _CustomPriceScreenState();
}

class _CustomPriceScreenState extends State<CustomPriceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _matSearchCtrl = TextEditingController();

  String _brandFilter = 'ทั้งหมด';
  String _thickFilter = 'ทั้งหมด';
  String _colorFilter = 'ทั้งหมด';
  String _stockFilter = 'ทั้งหมด';
  String _matCategoryFilter = 'ทั้งหมด'; // 'ทั้งหมด' | 'GLASS' | 'HARDWARE'
  String _matHwBrandFilter = 'ทั้งหมด'; // 'ทั้งหมด' | 'ALUMET' | 'VVP' | 'RP'
  String _matHwSubCatFilter = 'ทั้งหมด';

  // Bulk Update Controls
  String _bulkBrand = 'ทั้งหมด';
  String _bulkColor = 'ทั้งหมด';
  final TextEditingController _bulkPctCtrl = TextEditingController(text: '5');
  final TextEditingController _bulkFlatCtrl = TextEditingController(text: '0');

  Map<String, CustomPriceOverride> _overrides = {};
  Map<String, CustomMaterialRateOverride> _matOverrides = {};
  bool _loading = true;
  bool _bulkBusy = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _load();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      if (_isStaffLoggedIn()) {
        setState(() {});
      } else {
        _load();
      }
    }
  }

  Future<void> _load() async {
    final ov = await AppDatabase.instance.getAllCustomPrices();
    final matOv = await AppDatabase.instance.getAllCustomMaterialRates();
    if (!mounted) return;
    setState(() {
      _overrides = ov;
      _matOverrides = matOv;
      final merged = _allMergedProfiles();
      final validBrands = _availableBrands(merged);
      final validColors = _availableColors(merged);
      if (!validBrands.contains(_brandFilter)) _brandFilter = 'ทั้งหมด';
      if (!validBrands.contains(_bulkBrand)) _bulkBrand = 'ทั้งหมด';
      if (!validColors.contains(_colorFilter)) _colorFilter = 'ทั้งหมด';
      if (!validColors.contains(_bulkColor)) _bulkColor = 'ทั้งหมด';
      _loading = false;
    });
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _matSearchCtrl.dispose();
    _bulkPctCtrl.dispose();
    _bulkFlatCtrl.dispose();
    super.dispose();
  }

  List<OrmPriceSku> _allMergedProfiles() {
    return PricingEngine.mergeProfileCatalog(
      SeedRepository.instance.allCatalogPrices,
      _overrides,
    ).values.toList();
  }

  List<String> _availableBrands(List<OrmPriceSku> all) {
    final base = <String>[
      'ALUMET',
      'ORM',
      'MARKET',
      'SCHIMMER',
      'SMART_PLUS',
      'FUJI',
      'UAI',
      'ALUFRAME',
    ];
    for (final s in all) {
      final b = s.brand.trim();
      if (b.isEmpty || b == 'ทั้งหมด' || b == '__CUSTOM__') continue;
      if (!base.contains(b)) {
        base.add(b);
      }
    }
    return ['ทั้งหมด', ...base];
  }

  List<String> _availableColors(List<OrmPriceSku> all) {
    final cols = <String>{...PricingEngine.standardColors};
    for (final s in all) {
      final c = s.color.trim();
      if (c.isEmpty || c == 'ทั้งหมด') continue;
      cols.add(c);
    }
    return ['ทั้งหมด', ...cols];
  }

  List<OrmPriceSku> _filteredProfiles(List<OrmPriceSku> all) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return all.where((s) {
      if (_brandFilter != 'ทั้งหมด' && s.brand != _brandFilter) return false;
      if (_thickFilter != 'ทั้งหมด' && s.thickness != _thickFilter) {
        return false;
      }
      if (_colorFilter != 'ทั้งหมด' && s.color != _colorFilter) return false;
      if (_stockFilter == 'มีสต็อก' && !s.inStock) return false;
      if (_stockFilter == 'หมดสต็อก' && s.inStock) return false;
      if (q.isNotEmpty) {
        return s.code.toLowerCase().contains(q) ||
            s.name.toLowerCase().contains(q) ||
            s.brand.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  List<String> _availableHwSubCategories(List<MaterialRateItem> hws) {
    final cats = <String>{};
    for (final h in hws) {
      if (_matHwBrandFilter != 'ทั้งหมด' && h.brand != _matHwBrandFilter) {
        continue;
      }
      if (h.subCategory.trim().isNotEmpty) {
        cats.add(h.subCategory.trim());
      }
    }
    const order = [
      'บานเลื่อน',
      'ประตูบานสวิง',
      'บานเลื่อนรางแขวน',
      'บานกระทุ้ง / บานเปิด',
      'ยางอัดกระจก / ยางขอบบาน',
      'บานเปิด',
      'บานกระทุ้ง',
      'บานเฟี้ยม',
      'สกรู / ทั่วไป',
      'โช้คประตู (บานเปลือย)',
      'ตัวหนีบกระจก (บานเปลือย)',
      'บานพับชาวเวอร์',
      'ตัวหนีบกระจกชาวเวอร์',
      'มือจับ & ตัวยึดกันแกว่ง',
      'ตัวยึดกันแกว่ง & แป๊ป',
      'มือจับประตูห้องน้ำ',
      'กุญแจล็อค & ยางกันน้ำ',
    ];
    final out = <String>['ทั้งหมด'];
    for (final o in order) {
      if (cats.contains(o)) out.add(o);
    }
    for (final c in cats) {
      if (!out.contains(c)) out.add(c);
    }
    return out;
  }

  List<MaterialRateItem> _filteredMaterials() {
    final glasses = PricingEngine.mergeMaterialRates(
      SeedRepository.instance.glassRates,
      _matOverrides,
      category: 'GLASS',
    );
    final hws = PricingEngine.mergeMaterialRates(
      SeedRepository.instance.visibleHardwareRates,
      _matOverrides,
      category: 'HARDWARE',
    ).where((h) {
      if (_matHwBrandFilter != 'ทั้งหมด' && h.brand != _matHwBrandFilter) {
        return false;
      }
      if (_matHwSubCatFilter != 'ทั้งหมด' &&
          h.subCategory != _matHwSubCatFilter) {
        return false;
      }
      return true;
    }).toList();
    final combined = <MaterialRateItem>[
      if (_matCategoryFilter == 'ทั้งหมด' || _matCategoryFilter == 'GLASS')
        ...glasses,
      if (_matCategoryFilter == 'ทั้งหมด' || _matCategoryFilter == 'HARDWARE')
        ...hws,
    ];
    final q = _matSearchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return combined;
    return combined
        .where(
          (m) =>
              m.code.toLowerCase().contains(q) ||
              m.name.toLowerCase().contains(q) ||
              m.brand.toLowerCase().contains(q) ||
              (m.brand == 'MARKET' && 'ชุดท้องตลาด ชุดตลาด'.contains(q)) ||
              m.subCategory.toLowerCase().contains(q),
        )
        .toList();
  }

  Future<void> _editSkuDialog(OrmPriceSku sku) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _EditSkuDialog(sku: sku),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _addCustomSkuDialog(List<String> brandOptions) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _AddCustomSkuDialog(brandOptions: brandOptions),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _editMaterialRateDialog(MaterialRateItem item) async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _EditMaterialRateDialog(item: item),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _addCustomMaterialDialog() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _AddCustomMaterialDialog(),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _importBackupDialog() async {
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    final msg = await showDialog<String>(
      context: context,
      builder: (_) => const _ImportPriceBackupDialog(),
    );
    if (msg != null && mounted) {
      await _load();
      if (mounted) {
        showToolkitSnackBar(context, msg);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(
        context,
        'ศูนย์จัดการและอัปเดตราคา',
      );
    }
    final allMerged = _loading ? <OrmPriceSku>[] : _allMergedProfiles();
    final brandOptions = _availableBrands(allMerged);
    final colorOptions = _availableColors(allMerged);

    return Scaffold(
      appBar: AppBar(
        title: const Text('ศูนย์จัดการและอัปเดตราคา'),
        actions: [
          IconButton(
            tooltip: 'เพิ่มรายการราคาใหม่',
            onPressed: () {
              if (_tabCtrl.index == 1) {
                _addCustomMaterialDialog();
              } else {
                _addCustomSkuDialog(brandOptions);
              }
            },
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: ToolkitColors.royalBlue,
          unselectedLabelColor: ToolkitColors.slateMuted,
          indicatorColor: ToolkitColors.royalBlue,
          labelStyle:
              const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          tabs: const [
            Tab(text: 'เส้นอลูมิเนียม'),
            Tab(text: 'กระจก & อุปกรณ์'),
            Tab(text: 'ปรับราคาทั้งชุด'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabCtrl,
              children: [
                _buildTab1Aluminum(allMerged, brandOptions, colorOptions),
                _buildTab2GlassAndHardware(),
                _buildTab3BulkAndBackup(allMerged, brandOptions, colorOptions),
              ],
            ),
    );
  }

  Widget _buildTab1Aluminum(
    List<OrmPriceSku> allMerged,
    List<String> brandOptions,
    List<String> colorOptions,
  ) {
    final items = _filteredProfiles(allMerged);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText:
                        'ค้นหารหัสหน้าตัด หรือชื่อโปรไฟล์ (เช่น SS-X110, 801-01)...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _miniFilterDropdown(
                        label: 'ผู้ผลิต',
                        value: brandOptions.contains(_brandFilter)
                            ? _brandFilter
                            : 'ทั้งหมด',
                        options: brandOptions,
                        onChanged: (v) => setState(() => _brandFilter = v),
                      ),
                      const SizedBox(width: 8),
                      _miniFilterDropdown(
                        label: 'ความหนา',
                        value: _thickFilter,
                        options: [
                          'ทั้งหมด',
                          ...PricingEngine.standardThicknesses,
                        ],
                        onChanged: (v) => setState(() => _thickFilter = v),
                      ),
                      const SizedBox(width: 8),
                      _miniFilterDropdown(
                        label: 'สี/ผิว',
                        value: colorOptions.contains(_colorFilter)
                            ? _colorFilter
                            : 'ทั้งหมด',
                        options: colorOptions,
                        onChanged: (v) => setState(() => _colorFilter = v),
                      ),
                      const SizedBox(width: 8),
                      _miniFilterDropdown(
                        label: 'สต็อก',
                        value: _stockFilter,
                        options: const ['ทั้งหมด', 'มีสต็อก', 'หมดสต็อก'],
                        onChanged: (v) => setState(() => _stockFilter = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(14),
          sliver: SliverList.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final s = items[i];
              final skuImg = AluproImageRegistry.instance.resolveProfileAsset(
                code: s.code,
                name: s.name,
                brandKey: s.brand,
              );
              final statusLabel = s.customPrice != null
                  ? 'ราคาที่แก้เอง (ตั้งต้น ฿${_bahtFmt.format(s.factoryPrice)})'
                  : (s.isEstimated
                      ? 'ราคาประมาณการ — แตะเพื่อแก้ราคาจริง'
                      : 'ราคาอ้างอิงโรงงาน');
              final statusColor = s.customPrice != null
                  ? ToolkitColors.vipGoldText
                  : (s.isEstimated
                      ? const Color(0xFFB45309)
                      : ToolkitColors.slateMuted);

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _editSkuDialog(s),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      if (skuImg != null) ...[
                        AluproThumbnail(
                          assetPath: skuImg,
                          width: 48,
                          height: 36,
                          showZoomBadge: true,
                          zoomTitle: '${s.brand} · ${s.code}',
                          zoomSubtitle:
                              '${s.name} (${s.thickness} · ${s.color})',
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.brand} · ${s.code}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.royalBlue,
                              ),
                            ),
                            Text(
                              s.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${s.thickness} · ${s.color} · ${s.stockM} ม.',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 132),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '฿${_bahtFmt.format(s.effectivePrice)} / เส้น',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                            Text(
                              statusLabel,
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTab2GlassAndHardware() {
    final allVisibleHw = PricingEngine.mergeMaterialRates(
      SeedRepository.instance.visibleHardwareRates,
      _matOverrides,
      category: 'HARDWARE',
    );
    final hwSubCats = _availableHwSubCategories(allVisibleHw);
    if (!hwSubCats.contains(_matHwSubCatFilter)) {
      _matHwSubCatFilter = 'ทั้งหมด';
    }
    final items = _filteredMaterials();
    final showHwFilters =
        _matCategoryFilter == 'ทั้งหมด' || _matCategoryFilter == 'HARDWARE';

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _matSearchCtrl,
                  decoration: InputDecoration(
                    hintText:
                        'ค้นหากระจก หรือ อุปกรณ์ ชุดท้องตลาด · ALUMET · VVP · RP (เช่น ล้อ, ยาง #01, มือจับ, FC 34)...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('ทั้งหมด', 'ทั้งหมด'),
                        ('GLASS', 'กระจก (บาท/ตร.ม.)'),
                        ('HARDWARE', 'อุปกรณ์ (ชุดท้องตลาด · ALUMET · VVP · RP)'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(entry.$2),
                            selected: _matCategoryFilter == entry.$1,
                            selectedColor: ToolkitColors.softBlueBg,
                            onSelected: (_) =>
                                setState(() => _matCategoryFilter = entry.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                if (showHwFilters) ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final b in const [
                          ('ทั้งหมด', 'ทุกแบรนด์อุปกรณ์'),
                          ('MARKET', 'ชุดท้องตลาด'),
                          ('ALUMET', 'ALUMET'),
                          ('VVP', 'VVP'),
                          ('RP', 'RP Steel Glass'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(b.$2,
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: _matHwBrandFilter == b.$1,
                              selectedColor: const Color(0xFFDBEAFE),
                              onSelected: (_) => setState(() {
                                _matHwBrandFilter = b.$1;
                                _matHwSubCatFilter = 'ทั้งหมด';
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (hwSubCats.length > 1) ...[
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: hwSubCats
                            .map(
                              (sc) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(sc,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: _matHwSubCatFilter == sc,
                                  selectedColor: const Color(0xFFCCFBF1),
                                  onSelected: (_) =>
                                      setState(() => _matHwSubCatFilter = sc),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(14),
          sliver: SliverList.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final m = items[i];
              final isGlass = m.category == 'GLASS';
              final hwImg = !isGlass
                  ? (m.imageAssetPath ??
                      AluproImageRegistry.instance
                          .resolveHardwareAsset(code: m.code, name: m.name))
                  : null;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _editMaterialRateDialog(m),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      if (hwImg != null)
                        AluproThumbnail(
                          assetPath: hwImg,
                          width: 48,
                          height: 42,
                          zoomTitle: '${m.code} · ${m.name}',
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isGlass
                                ? const Color(0xFFE0F2FE)
                                : ToolkitColors.softBlueBg,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            isGlass
                                ? Icons.crop_portrait_rounded
                                : Icons.handyman_outlined,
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
                              m.code.isNotEmpty
                                  ? '${m.code} · ${m.name}'
                                  : m.name,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              isGlass
                                  ? 'หมวดกระจกสั่งตัด · คิดตามพื้นที่จริง'
                                  : '${m.brand.isNotEmpty ? "${m.brand} · " : ""}${m.subCategory.isNotEmpty ? "${m.subCategory} · " : ""}หน่วย ${m.unit}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 132),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '฿${_bahtFmt.format(m.effectivePrice)} / ${m.unit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ToolkitColors.slateDark,
                    ),
                  ),
                  Text(
                    m.customPrice != null
                        ? 'ราคาที่แก้เอง'
                        : (m.isEstimated
                            ? 'ราคาประมาณการ'
                            : 'ราคามาตรฐาน'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11,
                      color: m.customPrice != null
                          ? ToolkitColors.vipGoldText
                          : ToolkitColors.slateMuted,
                    ),
                  ),
                ],
              ),
            ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTab3BulkAndBackup(
    List<OrmPriceSku> allMerged,
    List<String> brandOptions,
    List<String> colorOptions,
  ) {
    final matchCount = allMerged.where((s) {
      if (_bulkBrand != 'ทั้งหมด' && s.brand != _bulkBrand) return false;
      if (_bulkColor != 'ทั้งหมด' && s.color != _bulkColor) return false;
      return true;
    }).length;

    return ListView(
      padding: const EdgeInsets.all(15),
      children: [
        // Card 1: Bulk % / Flat Baht Adjustment
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.trending_up_rounded,
                      color: ToolkitColors.royalBlue),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ปรับราคาเส้นอลูมิเนียมขึ้น / ลง ทั้งชุด',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'ใช้กรณีโรงงานประกาศปรับราคาอลูมิเนียมขึ้นหรือลงทั้งแบรนด์หรือเฉพาะสี ระบบจะคำนวณราคาใหม่ให้ครบทุกรหัสในคลิกเดียว',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey('bb_$_bulkBrand'),
                initialValue:
                    brandOptions.contains(_bulkBrand) ? _bulkBrand : 'ทั้งหมด',
                decoration: const InputDecoration(
                  labelText: 'เลือกแบรนด์ที่ต้องการปรับราคา',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: brandOptions
                    .map((b) => DropdownMenuItem(
                          value: b,
                          child: Text(b, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _bulkBrand = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey('bc_$_bulkColor'),
                initialValue:
                    colorOptions.contains(_bulkColor) ? _bulkColor : 'ทั้งหมด',
                decoration: const InputDecoration(
                  labelText: 'เลือกสี / ผิว',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: colorOptions
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(c, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _bulkColor = v);
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in const [
                    ('+3%', '3'),
                    ('+5%', '5'),
                    ('+10%', '10'),
                    ('-3%', '-3'),
                    ('-5%', '-5'),
                  ])
                    ActionChip(
                      label: Text(preset.$1),
                      onPressed: () =>
                          setState(() => _bulkPctCtrl.text = preset.$2),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bulkPctCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'ปรับเป็นเปอร์เซ็นต์ (%)',
                        suffixText: '%',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _bulkFlatCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'บวก/ลบเพิ่ม (บาท/เส้น)',
                        suffixText: '฿',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ToolkitColors.softBlueBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'รายการที่จะถูกปรับราคา: $matchCount รายการ (${_bulkBrand == 'ทั้งหมด' ? 'ทุกแบรนด์' : _bulkBrand})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ToolkitColors.deepNavy,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ToolkitColors.royalBlue,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: (matchCount == 0 || _bulkBusy)
                      ? null
                      : () async {
                          if (_bulkBusy) return;
                          if (_isStaffLoggedIn()) {
                            showToolkitSnackBar(
                              context,
                              'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                            );
                            return;
                          }
                          final pctRaw = _bulkPctCtrl.text.trim();
                          final flatRaw = _bulkFlatCtrl.text.trim();
                          final pct = pctRaw.isEmpty
                              ? 0.0
                              : double.tryParse(pctRaw);
                          final flat = flatRaw.isEmpty
                              ? 0.0
                              : double.tryParse(flatRaw);
                          if (pct == null ||
                              !pct.isFinite ||
                              pct < -99.0 ||
                              pct > 500.0 ||
                              flat == null ||
                              !flat.isFinite ||
                              flat.abs() > 1e9) {
                            showToolkitSnackBar(
                              context,
                              'กรุณากรอกเปอร์เซ็นต์ (-99 ถึง 500%) และจำนวนเงินให้ถูกต้อง',
                            );
                            return;
                          }
                          setState(() => _bulkBusy = true);
                          try {
                            final updated = await AppDatabase.instance
                                .applyBulkPriceAdjustment(
                              currentMergedSkus: allMerged,
                              brandFilter: _bulkBrand,
                              colorFilter: _bulkColor,
                              percentDelta: pct,
                              flatBahtDelta: flat,
                            );
                            await _load();
                            if (!mounted) return;
                            showToolkitSnackBar(
                              context,
                              'อัปเดตราคาสำเร็จ $updated รายการ',
                            );
                          } catch (e) {
                            if (mounted) {
                              showToolkitSnackBar(
                                context,
                                'ไม่สามารถอัปเดตราคาทั้งชุดได้: $e',
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _bulkBusy = false);
                          }
                        },
                  icon: const Icon(Icons.bolt_rounded),
                  label: const Text(
                    'ยืนยันอัปเดตราคาทั้งชุด',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _bulkBusy
                      ? null
                      : () async {
                          if (_bulkBusy) return;
                          if (_isStaffLoggedIn()) {
                            showToolkitSnackBar(
                              context,
                              'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                            );
                            return;
                          }
                          setState(() => _bulkBusy = true);
                          try {
                            final removed = await AppDatabase.instance
                                .resetBrandCustomPrices(
                                    brandFilter: _bulkBrand);
                            await _load();
                            if (!mounted) return;
                            showToolkitSnackBar(
                              context,
                              'คืนค่าราคาตั้งต้นแล้ว ($removed รายการ)',
                            );
                          } catch (e) {
                            if (mounted) {
                              showToolkitSnackBar(
                                context,
                                'ไม่สามารถคืนค่าราคาตั้งต้นได้: $e',
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _bulkBusy = false);
                          }
                        },
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: Text(
                    _bulkBrand == 'ทั้งหมด'
                        ? 'คืนค่าราคาตั้งต้นทุกแบรนด์'
                        : 'คืนค่าราคาตั้งต้นเฉพาะ $_bulkBrand',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Card 2: Export / Import Backup JSON
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: ToolkitColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.sync_alt_rounded, color: ToolkitColors.royalBlue),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'สำรองและส่งต่อตารางราคาข้ามเครื่อง (.json)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: ToolkitColors.slateDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'คัดลอกตารางราคาที่แก้ไขไว้ส่งทาง LINE หรือบันทึกเก็บไว้ แล้วกดนำเข้าที่มือถือ/แท็บเล็ตอีกเครื่องในร้านได้ทันที',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _bulkBusy
                          ? null
                          : () async {
                              if (_bulkBusy) return;
                              if (_isStaffLoggedIn()) {
                                showToolkitSnackBar(
                                  context,
                                  'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                                );
                                return;
                              }
                              setState(() => _bulkBusy = true);
                              try {
                                final jsonStr = await AppDatabase.instance
                                    .exportPricesBackupJson();
                                await Clipboard.setData(
                                    ClipboardData(text: jsonStr));
                                if (!mounted) return;
                                showToolkitSnackBar(
                                  context,
                                  'คัดลอกข้อมูลสำรองราคา (.json) ลงคลิปบอร์ดแล้ว',
                                );
                              } catch (e) {
                                if (mounted) {
                                  showToolkitSnackBar(
                                    context,
                                    'ไม่สามารถส่งออกข้อมูลราคาได้: $e',
                                  );
                                }
                              } finally {
                                if (mounted) setState(() => _bulkBusy = false);
                              }
                            },
                      icon: const Icon(Icons.upload_outlined, size: 18),
                      label: const Text('ส่งออก (.json)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _bulkBusy ? null : _importBackupDialog,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('นำเข้า (.json)'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _miniFilterDropdown({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ToolkitColors.bgScaffold,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ToolkitColors.cardBorder),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          items: options
              .map((o) => DropdownMenuItem(
                    value: o,
                    child: Text('$label: $o',
                        style: const TextStyle(fontSize: 12)),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

// =============================================================================
// Dealer Profile Discounts Dialog (ส่วนลดดีลเลอร์เส้นอะลูมิเนียมรายแบรนด์ %)
// =============================================================================
Future<Map<String, double>?> showDealerProfileDiscountsDialog(
  BuildContext context,
) async {
  if (_isStaffLoggedIn()) {
    showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
    return null;
  }
  final defs = await AppDatabase.instance.getShopSelectionDefaults();
  if (!context.mounted) return null;
  return showDialog<Map<String, double>>(
    context: context,
    builder: (_) => DealerProfileDiscountsDialog(
      initialDiscounts: defs.brandProfileDiscounts,
    ),
  );
}

class DealerProfileDiscountsDialog extends StatefulWidget {
  final Map<String, double> initialDiscounts;

  const DealerProfileDiscountsDialog({
    super.key,
    required this.initialDiscounts,
  });

  @override
  State<DealerProfileDiscountsDialog> createState() =>
      _DealerProfileDiscountsDialogState();
}

class _DealerProfileDiscountsDialogState
    extends State<DealerProfileDiscountsDialog> {
  late final List<({String key, String label, String subtitle})> _brands;
  late final Map<String, TextEditingController> _ctrls;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final knownKeys =
        PricingEngine.dealerDiscountBrands.map((b) => b.key).toSet();
    final extraBrands = widget.initialDiscounts.keys
        .map((k) => k.trim().toUpperCase())
        .where((k) => k.isNotEmpty && !knownKeys.contains(k))
        .map((k) => (key: k, label: k, subtitle: 'แบรนด์กำหนดเอง'))
        .toList();
    _brands = [...PricingEngine.dealerDiscountBrands, ...extraBrands];
    _ctrls = {
      for (final b in _brands)
        b.key: TextEditingController(
          text: () {
            final pct = PricingEngine.discountPercentForBrand(
              b.key,
              discounts: widget.initialDiscounts,
            );
            return pct > 0 ? PricingEngine.formatDiscountPercent(pct) : '0';
          }(),
        ),
    };
  }

  @override
  void dispose() {
    for (final ctrl in _ctrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _persistAndClose(Map<String, double> nextMap) async {
    if (_saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    setState(() => _saving = true);
    try {
      final normalized =
          ShopSelectionDefaults.normalizeBrandProfileDiscounts(nextMap);
      final curDefs = await AppDatabase.instance.getShopSelectionDefaults();
      await AppDatabase.instance.saveShopSelectionDefaults(
        curDefs.copyWith(brandProfileDiscounts: normalized),
      );
      PricingEngine.activeBrandProfileDiscounts = normalized;
      await AppDatabase.instance.markCompanyDiscountsDirty(true);
      if (!mounted) return;
      Navigator.pop(context, normalized);
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกส่วนลดได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final nextMap = <String, double>{};
    for (final b in _brands) {
      final raw = _ctrls[b.key]?.text.trim() ?? '';
      final parsed = double.tryParse(raw.replaceAll(',', ''));
      final safe = (parsed != null && parsed.isFinite) ? parsed : 0.0;
      final clamped = PricingEngine.round2(safe.clamp(0.0, 90.0));
      if (clamped > 0) {
        nextMap[b.key] = clamped;
      }
    }
    await _persistAndClose(nextMap);
  }

  Future<void> _resetAllToZero() async {
    for (final ctrl in _ctrls.values) {
      ctrl.text = '0';
    }
    await _persistAndClose(const <String, double>{});
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final rawAlumetVal =
        double.tryParse((_ctrls['ALUMET']?.text ?? '').trim());
    final alumetVal =
        (rawAlumetVal != null && rawAlumetVal.isFinite) ? rawAlumetVal : 0.0;

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
      title: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.local_offer_outlined,
                size: 20, color: ToolkitColors.royalBlue),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'ส่วนลดดีลเลอร์เส้นอะลูมิเนียม (%)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 2),
                Text(
                  'ค่าเริ่มต้น 0% (ใช้ราคาตั้งโรงงานเต็ม)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: ToolkitColors.slateMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: const Text(
                  'หักเฉพาะราคาตั้งจากใบราคาโรงงาน (0–90%) · ไม่หักซ้ำกับรหัสที่ตั้งราคาซื้อสุทธิเอง และไม่หักกระจก/ฮาร์ดแวร์ · ซิงค์ 2 ทางกับเว็บ ERP อัตโนมัติ',
                  style: TextStyle(
                    fontSize: 11.8,
                    color: ToolkitColors.deepNavy,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'ทางลัดส่วนลด ALUMET:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ToolkitColors.slateDark,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: const [0.0, 20.0, 25.0, 28.0, 30.0, 35.0].map((p) {
                  final selected = (alumetVal - p).abs() < 0.01;
                  return ChoiceChip(
                    key: ValueKey('dealer_alumet_preset_${p.round()}'),
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${p.round()}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _ctrls['ALUMET']?.text = p.round().toString();
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              ..._brands.map((b) {
                final isPrimary = b.key == 'ALUMET';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: isPrimary
                        ? const Color(0xFFF0FDF4)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isPrimary
                          ? const Color(0xFF86EFAC)
                          : ToolkitColors.cardBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              b.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isPrimary
                                    ? const Color(0xFF065F46)
                                    : ToolkitColors.slateDark,
                              ),
                            ),
                            Text(
                              b.subtitle,
                              style: const TextStyle(
                                fontSize: 11,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 86,
                        child: TextField(
                          key: ValueKey('dealer_discount_field_${b.key}'),
                          controller: _ctrls[b.key],
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textAlign: TextAlign.right,
                          onChanged: (_) {
                            if (isPrimary) setState(() {});
                          },
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: const InputDecoration(
                            suffixText: '%',
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                            border: OutlineInputBorder(),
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
      ),
      actions: [
        TextButton(
          key: const ValueKey('dealer_discount_reset_zero_btn'),
          onPressed: _saving ? null : _resetAllToZero,
          child: const Text('รีเซ็ต 0% ทั้งหมด'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, null),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          key: const ValueKey('dealer_discount_save_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: ToolkitColors.royalBlue,
          ),
          onPressed: _saving ? null : _save,
          child: const Text(
            'บันทึกส่วนลด',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
      ),
    );
  }
}

// =============================================================================
// Shop Info Screen (ข้อมูลร้านของฉัน — 7 Fields + Logo <= 2 MB)
// =============================================================================
class ShopInfoScreen extends StatefulWidget {
  const ShopInfoScreen({super.key});

  @override
  State<ShopInfoScreen> createState() => _ShopInfoScreenState();
}

class _ShopInfoScreenState extends State<ShopInfoScreen> {
  final _shopNameCtrl = TextEditingController();
  final _docTitleCtrl = TextEditingController(text: 'ใบเสนอราคา');
  final _proposerCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _taxIdCtrl = TextEditingController();
  String? _logoPath;
  Uint8List? _pendingLogoBytes;
  String? _pendingLogoExt;
  int _endTrimAllowanceMm = BinPacker.defaultEndTrimAllowanceMm;
  Map<String, double> _brandProfileDiscounts =
      ShopSelectionDefaults.defaultBrandProfileDiscounts;
  bool _loading = true;
  bool _saving = false;
  late CloudSyncState _lastSyncState;

  @override
  void initState() {
    super.initState();
    _lastSyncState = CloudSyncService.instance.state.value;
    CloudSyncService.instance.state.addListener(_onSyncStateChanged);
    _load();
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    final next = CloudSyncService.instance.state.value;
    final prev = _lastSyncState;
    _lastSyncState = next;
    if (CloudSyncService.didAuthOrSyncChange(prev, next)) {
      if (_isStaffLoggedIn()) {
        setState(() {});
      } else if (!_saving && !_loading) {
        AppDatabase.instance.getShopSelectionDefaults().then((defs) {
          if (!mounted) return;
          setState(() {
            _brandProfileDiscounts =
                Map<String, double>.from(defs.brandProfileDiscounts);
          });
        }).catchError((_) {});
      }
    }
  }

  Future<void> _load() async {
    final info = await AppDatabase.instance.getShopInfo();
    final defs = await AppDatabase.instance.getShopSelectionDefaults();
    if (!mounted) return;
    setState(() {
      _shopNameCtrl.text = info.shopName;
      _docTitleCtrl.text =
          info.defaultDocTitle.isEmpty ? 'ใบเสนอราคา' : info.defaultDocTitle;
      _proposerCtrl.text = info.proposerName;
      _addressCtrl.text = info.address;
      _phoneCtrl.text = info.phone;
      _emailCtrl.text = info.email;
      _taxIdCtrl.text = info.taxId;
      _logoPath = info.logoPath;
      _endTrimAllowanceMm =
          defs.endTrimAllowanceMm ?? BinPacker.defaultEndTrimAllowanceMm;
      _brandProfileDiscounts =
          Map<String, double>.from(defs.brandProfileDiscounts);
      _loading = false;
    });
  }

  @override
  void dispose() {
    CloudSyncService.instance.state.removeListener(_onSyncStateChanged);
    _shopNameCtrl.dispose();
    _docTitleCtrl.dispose();
    _proposerCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _taxIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    if (_saving) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: ImageSource.gallery);
      if (xfile == null) return;
      final bytes = await xfile.readAsBytes();
      if (bytes.lengthInBytes > 2 * 1024 * 1024) {
        if (mounted) {
          showToolkitSnackBar(context, 'ไฟล์โลโก้ต้องมีขนาดไม่เกิน 2 MB');
        }
        return;
      }
      final ext =
          p.extension(xfile.path).isEmpty ? '.png' : p.extension(xfile.path);
      if (!mounted) return;
      setState(() {
        _pendingLogoBytes = bytes;
        _pendingLogoExt = ext;
      });
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถเลือกรูปโลโก้ได้: $e');
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    if (_isStaffLoggedIn()) {
      showToolkitSnackBar(context, 'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น');
      return;
    }
    if (_shopNameCtrl.text.trim().isEmpty) {
      // Exact Verbatim SnackBar #2 from Toolkit v0.1.7!
      showToolkitSnackBar(context, 'กรุณากรอกชื่อร้านหรือบริษัท');
      return;
    }
    setState(() => _saving = true);
    try {
      String? savedLogoPath = _logoPath;
      if (_pendingLogoBytes != null) {
        final appDir = await getApplicationDocumentsDirectory();
        final ext = (_pendingLogoExt == null || _pendingLogoExt!.isEmpty)
            ? '.png'
            : _pendingLogoExt!;
        final dest = File(
          p.join(
            appDir.path,
            'shop_logo_${DateTime.now().millisecondsSinceEpoch}$ext',
          ),
        );
        await dest.writeAsBytes(_pendingLogoBytes!);
        if (_logoPath != null && _logoPath != dest.path) {
          await FileImage(File(_logoPath!)).evict();
        }
        savedLogoPath = dest.path;
        _logoPath = savedLogoPath;
        _pendingLogoBytes = null;
        _pendingLogoExt = null;
      }
      final info = ShopInfo(
        shopName: _shopNameCtrl.text.trim(),
        defaultDocTitle: _docTitleCtrl.text.trim().isEmpty
            ? 'ใบเสนอราคา'
            : _docTitleCtrl.text.trim(),
        proposerName: _proposerCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        taxId: _taxIdCtrl.text.trim(),
        logoPath: savedLogoPath,
      );
      await AppDatabase.instance.saveShopInfo(info);
      final curDefs = await AppDatabase.instance.getShopSelectionDefaults();
      await AppDatabase.instance.saveShopSelectionDefaults(
        curDefs.copyWith(
          endTrimAllowanceMm: _endTrimAllowanceMm,
        ),
      );
      if (!mounted) return;
      showToolkitSnackBar(context, 'บันทึกข้อมูลร้านเรียบร้อยแล้ว');
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        showToolkitSnackBar(context, 'ไม่สามารถบันทึกข้อมูลร้านได้: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffLoggedIn()) {
      return _buildStaffRestrictedScaffold(context, 'ข้อมูลร้านของฉัน');
    }
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('ข้อมูลร้านของฉัน')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Logo Picker Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: ToolkitColors.bgScaffold,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: _pendingLogoBytes != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(11),
                                child: Image.memory(
                                  _pendingLogoBytes!,
                                  fit: BoxFit.contain,
                                ),
                              )
                            : (_logoPath != null &&
                                    File(_logoPath!).existsSync())
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: Image.file(
                                      File(_logoPath!),
                                      key: ValueKey(_logoPath),
                                      fit: BoxFit.contain,
                                    ),
                                  )
                                : const Icon(
                                    Icons.store_mall_directory_outlined,
                                    color: ToolkitColors.slateMuted,
                                    size: 30,
                                  ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'โลโก้ร้าน / บริษัท (ไม่เกิน 2 MB)',
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _saving ? null : _pickLogo,
                                  icon: const Icon(Icons.upload_file_rounded,
                                      size: 17),
                                  label: const Text('เลือกรูปโลโก้'),
                                ),
                                if (_logoPath != null ||
                                    _pendingLogoBytes != null)
                                  TextButton(
                                    onPressed: _saving
                                        ? null
                                        : () => setState(() {
                                              _logoPath = null;
                                              _pendingLogoBytes = null;
                                              _pendingLogoExt = null;
                                            }),
                                    child: const Text('ลบโลโก้'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 7 Form Fields
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Column(
                    children: [
                      _field(_shopNameCtrl, 'ชื่อร้านหรือบริษัท *'),
                      _field(_docTitleCtrl, 'หัวเอกสารเริ่มต้น'),
                      _field(_proposerCtrl, 'ชื่อผู้เสนอราคา'),
                      _field(_addressCtrl, 'ที่อยู่ร้าน / บริษัท', maxLines: 2),
                      _field(_phoneCtrl, 'เบอร์โทรศัพท์'),
                      _field(_emailCtrl, 'อีเมล'),
                      _field(_taxIdCtrl, 'เลขประจำตัวผู้เสียภาษี'),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ToolkitColors.bgScaffold,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: ToolkitColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'เผื่อตัดหัว-ท้ายเส้นอลูมิเนียม (จัดเส้น 6.4 ม.)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: ToolkitColors.slateDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'ค่าแนะนำ 40 มม. (ข้างละ 20 มม.) ช่วยให้ประตูสูง 2,100 มม. ตัดลง 1 เส้นได้ 3 ท่อนพอดี ไม่เด้งเส้นเกินจริง',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: const [
                                (0, '0 มม. (เต็มเส้น)'),
                                (40, '40 มม. (แนะนำ)'),
                                (100, '100 มม. (เผื่อมาก)'),
                              ].map((opt) {
                                final selected = _endTrimAllowanceMm == opt.$1;
                                return ChoiceChip(
                                  key: ValueKey('trim_allowance_${opt.$1}'),
                                  label: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  selected: selected,
                                  onSelected: (_) => setState(
                                      () => _endTrimAllowanceMm = opt.$1),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.local_offer_outlined,
                                    size: 16, color: Color(0xFF047857)),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'ส่วนลดดีลเลอร์เส้นอะลูมิเนียม (%)',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF065F46),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'หักเฉพาะราคาตั้งจากใบราคาโรงงาน ไม่หักซ้ำกับรหัสที่ตั้งราคาซื้อสุทธิเอง และซิงค์ 2 ทางกับเว็บ ERP',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ToolkitColors.slateMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: () {
                                final active = _brandProfileDiscounts.entries
                                    .where((e) => e.value > 0)
                                    .toList();
                                if (active.isEmpty) {
                                  return [
                                    const Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        'ยังไม่ตั้งส่วนลด (ใช้ราคาตั้งเต็ม 100%)',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  ];
                                }
                                return active
                                    .map(
                                      (e) => Chip(
                                        visualDensity: VisualDensity.compact,
                                        backgroundColor: Colors.white,
                                        side: const BorderSide(
                                            color: Color(0xFF86EFAC)),
                                        label: Text(
                                          '${e.key} -${PricingEngine.formatDiscountPercent(e.value)}%',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF065F46),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList();
                              }(),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: const ValueKey(
                                  'shop_info_dealer_discounts_btn'),
                              onPressed: () async {
                                final updated =
                                    await showDealerProfileDiscountsDialog(
                                        context);
                                if (updated != null && context.mounted) {
                                  setState(
                                    () => _brandProfileDiscounts =
                                        Map<String, double>.from(updated),
                                  );
                                  showToolkitSnackBar(
                                    context,
                                    'บันทึกส่วนลดดีลเลอร์เส้นอะลูมิเนียมเรียบร้อยแล้ว',
                                  );
                                }
                              },
                              icon: const Icon(Icons.tune_rounded, size: 17),
                              label: const Text(
                                'ตั้งค่าส่วนลดดีลเลอร์รายแบรนด์ (%)',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: ToolkitColors.royalBlue,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _saving ? null : _save,
                          child: const Text(
                            'บันทึกข้อมูลร้าน',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}

// =============================================================================
// ORM Dealers Screen (ตัวแทนจำหน่าย ORM — 4 Province Filters + @kcinterframe)
// =============================================================================
class OrmDealersScreen extends StatefulWidget {
  const OrmDealersScreen({super.key});

  @override
  State<OrmDealersScreen> createState() => _OrmDealersScreenState();
}

class _OrmDealersScreenState extends State<OrmDealersScreen> {
  String _selectedProv = 'ทุกจังหวัด';

  @override
  Widget build(BuildContext context) {
    final content = SeedRepository.instance.staticContent;
    final filters =
        (content['dealerProvinceFilters'] as List<dynamic>? ??
                ['ทุกจังหวัด', 'กรุงเทพมหานคร', 'ฉะเชิงเทรา', 'ปทุมธานี'])
            .cast<String>();
    final dealers =
        (content['ormDealers'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();

    final filtered = dealers.where((d) {
      if (_selectedProv == 'ทุกจังหวัด') return true;
      final provs = (d['provinces'] as List<dynamic>? ?? []).cast<String>();
      return provs.contains(_selectedProv);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('ตัวแทนจำหน่าย ORM')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: filters.map((f) {
                final sel = _selectedProv == f;
                return ChoiceChip(
                  label: Text(f),
                  selected: sel,
                  selectedColor: ToolkitColors.softBlueBg,
                  onSelected: (_) => setState(() => _selectedProv = f),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: filtered.length,
              itemBuilder: (ctx, i) {
                final d = filtered[i];
                final name = d['name'] as String? ?? '';
                final lineId = d['lineId'] as String? ?? '';
                final provs =
                    (d['provinces'] as List<dynamic>? ?? []).cast<String>();
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ToolkitColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'พื้นที่บริการ: ${provs.join(", ")}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: ToolkitColors.slateMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'LINE Official: $lineId',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF16A34A),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: lineId));
                              showToolkitSnackBar(
                                  context, 'คัดลอก LINE ID: $lineId แล้ว');
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text('คัดลอก LINE'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Proper StatefulWidget Price/Rate/Import Dialogs (Safe Controller Disposal)
// =============================================================================
class _InlineProfilePriceDialog extends StatefulWidget {
  final ProfileCostLine line;
  final String targetCode;
  final String targetThick;
  final String targetColor;
  final double stockM;
  final Map<String, CustomPriceOverride> overrides;

  const _InlineProfilePriceDialog({
    required this.line,
    required this.targetCode,
    required this.targetThick,
    required this.targetColor,
    required this.stockM,
    required this.overrides,
  });

  @override
  State<_InlineProfilePriceDialog> createState() =>
      _InlineProfilePriceDialogState();
}

class _InlineProfilePriceDialogState extends State<_InlineProfilePriceDialog> {
  late final TextEditingController _priceCtrl;
  late bool _applyToUnpricedColors;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _priceCtrl = TextEditingController(
      text: widget.line.unitPricePerBar != null
          ? widget.line.unitPricePerBar!.toStringAsFixed(2)
          : '',
    );
    _applyToUnpricedColors = !widget.line.isMatched;
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final grp = widget.line.group;
    final sku = widget.line.matchedSku;
    final effectiveBrand =
        (sku != null && sku.brand.trim().isNotEmpty) ? sku.brand.trim() : grp.brand;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
      title: Text('$effectiveBrand · ${grp.code}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              grp.combinedNames,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: ToolkitColors.slateDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'สเปกที่กำลังคำนวณ: ${widget.targetThick} · ${widget.targetColor} · ยาว ${widget.stockM.toStringAsFixed(1)} ม./เส้น',
              style: const TextStyle(
                fontSize: 12,
                color: ToolkitColors.slateMuted,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'ราคาต่อเส้น (บาท) *',
                hintText: 'เช่น 1680',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _applyToUnpricedColors,
              title: const Text(
                'ใช้ราคานี้เป็นฐานให้สีอื่นของรหัสนี้ที่ยังไม่มีราคาด้วย',
                style: TextStyle(fontSize: 12.5),
              ),
              onChanged: (v) =>
                  setState(() => _applyToUnpricedColors = v ?? false),
            ),
          ],
        ),
      ),
      actions: [
        if (sku?.customPrice != null)
          TextButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      await AppDatabase.instance.deleteCustomPrice(sku!.skuKey);
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'ไม่สามารถคืนค่าราคาตั้งต้นได้: $e',
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            child: const Text('คืนค่าราคาตั้งต้น'),
          ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        FilledButton(
          onPressed: _saving
              ? null
              : () async {
                  if (_isStaffLoggedIn()) {
                    showToolkitSnackBar(
                      context,
                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                    );
                    return;
                  }
                  final val = double.tryParse(_priceCtrl.text.trim());
                  if (val == null || !val.isFinite || val < 0 || val > 1e12) {
                    showToolkitSnackBar(
                      context,
                      'กรุณากรอกราคาต่อเส้นให้ถูกต้อง (>= 0)',
                    );
                    return;
                  }
                  setState(() => _saving = true);
                  try {
                    final batch = <CustomPriceOverride>[
                      CustomPriceOverride(
                        skuKey:
                            '$effectiveBrand|${widget.targetCode}|${widget.targetThick}|${widget.targetColor}',
                        brand: effectiveBrand,
                        code: widget.targetCode,
                        name: grp.combinedNames,
                        thickness: widget.targetThick,
                        color: widget.targetColor,
                        stockM: widget.stockM,
                        pricePerBar: val,
                      ),
                    ];

                    if (_applyToUnpricedColors) {
                      final merged = PricingEngine.mergeProfileCatalog(
                        SeedRepository.instance.allCatalogPrices,
                        widget.overrides,
                      );
                      for (final col in PricingEngine.fallbackDefaultColors) {
                        if (col == widget.targetColor) continue;
                        final exists = merged.values.any(
                          (s) =>
                              s.brand.toUpperCase() ==
                                  effectiveBrand.toUpperCase() &&
                              s.code.trim().toUpperCase() ==
                                  widget.targetCode.trim().toUpperCase() &&
                              s.color == col,
                        );
                        if (!exists) {
                          batch.add(
                            CustomPriceOverride(
                              skuKey:
                                  '$effectiveBrand|${widget.targetCode}|${widget.targetThick}|$col',
                              brand: effectiveBrand,
                              code: widget.targetCode,
                              name: grp.combinedNames,
                              thickness: widget.targetThick,
                              color: col,
                              stockM: widget.stockM,
                              pricePerBar: val,
                            ),
                          );
                        }
                      }
                    }

                    await AppDatabase.instance.upsertCustomPricesBatch(batch);
                    if (context.mounted) Navigator.pop(context, true);
                  } catch (e) {
                    if (context.mounted) {
                      showToolkitSnackBar(
                        context,
                        'ไม่สามารถบันทึกราคาได้: $e',
                      );
                    }
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
          child: const Text('บันทึกราคา'),
        ),
      ],
      ),
    );
  }
}

class _InlineGlassRateDialog extends StatefulWidget {
  final MaterialRateItem rate;

  const _InlineGlassRateDialog({required this.rate});

  @override
  State<_InlineGlassRateDialog> createState() => _InlineGlassRateDialogState();
}

class _InlineGlassRateDialogState extends State<_InlineGlassRateDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.rate.effectivePrice.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final rate = widget.rate;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('แก้ไขราคากระจกต่อ ตร.ม.'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                rate.name,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ราคาต่อตารางเมตร (บาท / ตร.ม.)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (rate.customPrice != null)
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (_isStaffLoggedIn()) {
                        showToolkitSnackBar(
                          context,
                          'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                        );
                        return;
                      }
                      setState(() => _saving = true);
                      try {
                        await AppDatabase.instance
                            .deleteCustomMaterialRate(rate.rateKey);
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          showToolkitSnackBar(
                            context,
                            'ไม่สามารถคืนค่าเริ่มต้นได้: $e',
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: const Text('คืนค่าเริ่มต้น'),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    final v = double.tryParse(_ctrl.text.trim());
                    if (v == null || !v.isFinite || v < 0 || v > 1e12) {
                      showToolkitSnackBar(
                        context,
                        'กรุณากรอกราคาต่อตร.ม.ให้ถูกต้อง (>= 0)',
                      );
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      await AppDatabase.instance.upsertCustomMaterialRate(
                        CustomMaterialRateOverride(
                          rateKey: rate.rateKey,
                          category: 'GLASS',
                          code: rate.code,
                          name: rate.name,
                          unit: 'ตร.ม.',
                          price: v,
                        ),
                      );
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'ไม่สามารถบันทึกราคากระจกได้: $e',
                        );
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

class _InlineHardwareRateDialog extends StatefulWidget {
  final HardwareCostLine line;

  const _InlineHardwareRateDialog({required this.line});

  @override
  State<_InlineHardwareRateDialog> createState() =>
      _InlineHardwareRateDialogState();
}

class _InlineHardwareRateDialogState extends State<_InlineHardwareRateDialog> {
  late final TextEditingController _ctrl;
  String? _customImageUri;
  bool _photoTouched = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final h = widget.line.item;
    _customImageUri = AluproImageRegistry.instance.resolveUserHardwareOverride(
      code: h.code,
      name: h.name,
    );
    _ctrl = TextEditingController(
      text: widget.line.unitPrice != null
          ? widget.line.unitPrice!.toStringAsFixed(2)
          : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final h = widget.line.item;
    final rate = widget.line.matchedRate;
    final unit = rate?.unit ??
        (h.unitOrNote.trim().isNotEmpty ? h.unitOrNote.trim() : 'ชิ้น');
    final rKey = rate?.rateKey ??
        (h.code.trim().isNotEmpty
            ? 'HW|${h.code.trim()}|${h.name.trim()}'
            : 'HW||${h.name.trim()}');
    final defaultImg =
        AluproImageRegistry.instance.resolveDefaultHardwareAsset(
              code: h.code,
              name: h.name,
            ) ??
            rate?.imageAssetPath;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(h.code.isNotEmpty ? '${h.code} · ${h.name}' : h.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HardwarePhotoEditorSection(
                currentImagePath: _customImageUri ?? defaultImg,
                defaultImagePath: defaultImg,
                hasCustomPhoto:
                    _customImageUri != null && _customImageUri!.isNotEmpty,
                zoomTitle: h.code.isNotEmpty ? '${h.code} · ${h.name}' : h.name,
                enabled: !_saving,
                onPhotoChanged: (nextUri) {
                  setState(() {
                    _customImageUri = nextUri;
                    _photoTouched = true;
                  });
                },
              ),
              const SizedBox(height: 10),
              Text(
                'จำนวนที่ใช้ในงานนี้: ${h.displayQty}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'ราคาต่อหน่วย (บาท / $unit)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (rate?.customPrice != null)
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (_isStaffLoggedIn()) {
                        showToolkitSnackBar(
                          context,
                          'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                        );
                        return;
                      }
                      setState(() => _saving = true);
                      try {
                        await AppDatabase.instance
                            .deleteCustomMaterialRate(rKey);
                        if (CloudSyncService.instance.state.value.loggedIn) {
                          CloudSyncService.instance.syncNow();
                        }
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          showToolkitSnackBar(
                            context,
                            'ไม่สามารถคืนค่าเริ่มต้นได้: $e',
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: const Text('คืนค่าราคาเริ่มต้น'),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    final rawPriceText = _ctrl.text.replaceAll(',', '').trim();
                    double? v;
                    if (rawPriceText.isNotEmpty) {
                      v = double.tryParse(rawPriceText);
                      if (v == null || !v.isFinite || v < 0 || v > 1e12) {
                        showToolkitSnackBar(
                          context,
                          'กรุณากรอกราคาต่อหน่วยให้ถูกต้อง (>= 0)',
                        );
                        return;
                      }
                    } else if (!_photoTouched) {
                      showToolkitSnackBar(
                        context,
                        'กรุณากรอกราคาต่อหน่วย หรือเลือกรูปอุปกรณ์ใหม่',
                      );
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      if (_photoTouched) {
                        await AppDatabase.instance.saveCustomHardwarePhoto(
                          code: h.code.trim(),
                          name: h.name.trim(),
                          imageDataUri: _customImageUri,
                        );
                      }
                      final initialPriceStr = widget.line.unitPrice != null
                          ? widget.line.unitPrice!.toStringAsFixed(2)
                          : '';
                      final priceChanged = rawPriceText != initialPriceStr;
                      if (v != null && (!_photoTouched || priceChanged || rate?.customPrice != null)) {
                        await AppDatabase.instance.upsertCustomMaterialRate(
                          CustomMaterialRateOverride(
                            rateKey: rKey,
                            category: 'HARDWARE',
                            code: h.code.trim(),
                            name: h.name.trim(),
                            unit: unit,
                            price: v,
                          ),
                        );
                      }
                      if (CloudSyncService.instance.state.value.loggedIn) {
                        CloudSyncService.instance.syncNow();
                      }
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'ไม่สามารถบันทึกข้อมูลอุปกรณ์ได้: $e',
                        );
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

class _EditSkuDialog extends StatefulWidget {
  final OrmPriceSku sku;

  const _EditSkuDialog({required this.sku});

  @override
  State<_EditSkuDialog> createState() => _EditSkuDialogState();
}

class _EditSkuDialogState extends State<_EditSkuDialog> {
  late final TextEditingController _priceCtrl;
  late bool _inStock;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _priceCtrl = TextEditingController(
      text: widget.sku.effectivePrice.toStringAsFixed(2),
    );
    _inStock = widget.sku.inStock;
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final sku = widget.sku;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('${sku.brand} · ${sku.code}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${sku.name}\n${sku.thickness} · ${sku.color} · ${sku.stockM} ม.',
                style: const TextStyle(
                    fontSize: 13, color: ToolkitColors.slateMuted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _priceCtrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'ราคาต่อเส้น (บาท)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('มีของในสต็อก'),
                value: _inStock,
                onChanged: (v) => setState(() => _inStock = v),
              ),
            ],
          ),
        ),
        actions: [
          if (sku.customPrice != null)
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (_isStaffLoggedIn()) {
                        showToolkitSnackBar(
                          context,
                          'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                        );
                        return;
                      }
                      setState(() => _saving = true);
                      try {
                        await AppDatabase.instance
                            .deleteCustomPrice(sku.skuKey);
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          showToolkitSnackBar(
                            context,
                            'ไม่สามารถคืนค่าราคาตั้งต้นได้: $e',
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: const Text('คืนค่าราคาตั้งต้น'),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    final pVal = double.tryParse(_priceCtrl.text.trim());
                    if (pVal == null ||
                        !pVal.isFinite ||
                        pVal < 0 ||
                        pVal > 1e12) {
                      showToolkitSnackBar(
                        context,
                        'กรุณากรอกราคาต่อเส้นให้ถูกต้อง (>= 0)',
                      );
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      await AppDatabase.instance.upsertCustomPrice(
                        CustomPriceOverride(
                          skuKey: sku.skuKey,
                          brand: sku.brand,
                          code: sku.code,
                          name: sku.name,
                          thickness: sku.thickness,
                          color: sku.color,
                          stockM: sku.stockM,
                          pricePerBar: pVal,
                          inStock: _inStock,
                        ),
                      );
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'ไม่สามารถบันทึกราคาได้: $e',
                        );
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

class _AddCustomSkuDialog extends StatefulWidget {
  final List<String> brandOptions;

  const _AddCustomSkuDialog({required this.brandOptions});

  @override
  State<_AddCustomSkuDialog> createState() => _AddCustomSkuDialogState();
}

class _AddCustomSkuDialogState extends State<_AddCustomSkuDialog> {
  late final List<String> _cleanBrands;
  late String _brand;
  final TextEditingController _customBrandCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  String _thick = '1.2 มม.';
  String _color = 'อบดำ (8816)';
  final TextEditingController _stockCtrl = TextEditingController(text: '6.4');
  final TextEditingController _priceCtrl = TextEditingController();
  String? _errorMsg;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cleanBrands = widget.brandOptions
        .where((b) => b != 'ทั้งหมด' && b != '__CUSTOM__' && b.trim().isNotEmpty)
        .toSet()
        .toList();
    _brand = _cleanBrands.contains('ALUMET')
        ? 'ALUMET'
        : (_cleanBrands.isNotEmpty ? _cleanBrands.first : '__CUSTOM__');
  }

  @override
  void dispose() {
    _customBrandCtrl.dispose();
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _stockCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
      title: const Text('เพิ่มรหัสราคาเส้นอลูมิเนียม'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _brand,
              decoration: const InputDecoration(
                labelText: 'ผู้ผลิต / แบรนด์',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                ..._cleanBrands.map(
                  (b) => DropdownMenuItem(
                    value: b,
                    child: Text(b, overflow: TextOverflow.ellipsis),
                  ),
                ),
                const DropdownMenuItem(
                  value: '__CUSTOM__',
                  child: Text(
                    '+ พิมพ์ชื่อแบรนด์ใหม่',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _brand = v ?? 'ALUMET'),
            ),
            if (_brand == '__CUSTOM__') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _customBrandCtrl,
                decoration: const InputDecoration(
                  labelText: 'รหัสแบรนด์ใหม่ (ภาษาอังกฤษ/ไทย) *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _codeCtrl,
              decoration: const InputDecoration(
                labelText: 'รหัสหน้าตัด *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'ชื่อหน้าตัด',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _thick,
              decoration: const InputDecoration(
                labelText: 'ความหนา',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: PricingEngine.standardThicknesses
                  .map(
                    (t) => DropdownMenuItem(
                      value: t,
                      child: Text(t, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _thick = v ?? '1.2 มม.'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: PricingEngine.standardColors.contains(_color)
                  ? _color
                  : PricingEngine.standardColors.first,
              decoration: const InputDecoration(
                labelText: 'สี / ผิว',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: PricingEngine.standardColors
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _color = v ?? 'ตัวดิบ MILL'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _stockCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ยาว (ม./เส้น)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ราคา/เส้น (฿) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_errorMsg != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMsg!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
                  if (_isStaffLoggedIn()) {
                    showToolkitSnackBar(
                      context,
                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                    );
                    return;
                  }
                  final effBrand = _brand == '__CUSTOM__'
                      ? _customBrandCtrl.text.trim().toUpperCase()
                      : _brand;
                  final cd = _codeCtrl.text.trim();
                  final pr = double.tryParse(_priceCtrl.text.trim());
                  final stM = double.tryParse(_stockCtrl.text.trim());
                  if (effBrand.isEmpty || cd.isEmpty) {
                    setState(() => _errorMsg = 'กรุณากรอกแบรนด์และรหัสหน้าตัด');
                    return;
                  }
                  if (effBrand == 'ทั้งหมด' || effBrand == '__CUSTOM__') {
                    setState(
                      () => _errorMsg = 'ไม่สามารถใช้ชื่อแบรนด์สงวน "$effBrand" ได้',
                    );
                    return;
                  }
                  if (pr == null || !pr.isFinite || pr < 0 || pr > 1e12) {
                    setState(() => _errorMsg = 'กรุณากรอกราคาต่อเส้น (>= 0)');
                    return;
                  }
                  if (stM == null || !stM.isFinite || stM <= 0 || stM > 100) {
                    setState(
                      () => _errorMsg = 'ความยาวต่อเส้นต้องอยู่ระหว่าง 0.1 - 100 ม.',
                    );
                    return;
                  }
                  setState(() {
                    _errorMsg = null;
                    _saving = true;
                  });
                  try {
                    final skuKey = '$effBrand|$cd|$_thick|$_color';
                    await AppDatabase.instance.upsertCustomPrice(
                      CustomPriceOverride(
                        skuKey: skuKey,
                        brand: effBrand,
                        code: cd,
                        name: _nameCtrl.text.trim().isEmpty
                            ? cd
                            : _nameCtrl.text.trim(),
                        thickness: _thick,
                        color: _color,
                        stockM: stM,
                        pricePerBar: pr,
                      ),
                    );
                    if (context.mounted) Navigator.pop(context, true);
                  } catch (e) {
                    if (mounted) {
                      setState(
                        () => _errorMsg = 'ไม่สามารถบันทึกราคาได้: $e',
                      );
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

class _EditMaterialRateDialog extends StatefulWidget {
  final MaterialRateItem item;

  const _EditMaterialRateDialog({required this.item});

  @override
  State<_EditMaterialRateDialog> createState() =>
      _EditMaterialRateDialogState();
}

class _EditMaterialRateDialogState extends State<_EditMaterialRateDialog> {
  late final TextEditingController _priceCtrl;
  String? _customImageUri;
  bool _photoTouched = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.category == 'HARDWARE') {
      _customImageUri = AluproImageRegistry.instance.resolveUserHardwareOverride(
        code: widget.item.code,
        name: widget.item.name,
      );
    }
    _priceCtrl = TextEditingController(
      text: widget.item.effectivePrice.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    final item = widget.item;
    final isHw = item.category == 'HARDWARE';
    final defaultImg = isHw
        ? (item.imageAssetPath ??
            AluproImageRegistry.instance.resolveDefaultHardwareAsset(
              code: item.code,
              name: item.name,
            ))
        : null;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(
            item.code.isNotEmpty ? '${item.code} · ${item.name}' : item.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isHw) ...[
                HardwarePhotoEditorSection(
                  currentImagePath: _customImageUri ?? defaultImg,
                  defaultImagePath: defaultImg,
                  hasCustomPhoto:
                      _customImageUri != null && _customImageUri!.isNotEmpty,
                  zoomTitle: item.code.isNotEmpty
                      ? '${item.code} · ${item.name}'
                      : item.name,
                  enabled: !_saving,
                  onPhotoChanged: (nextUri) {
                    setState(() {
                      _customImageUri = nextUri;
                      _photoTouched = true;
                    });
                  },
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'หมวด: ${item.category == 'GLASS' ? 'กระจก' : 'อุปกรณ์ประกอบ'} · หน่วย: ${item.unit}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: ToolkitColors.slateMuted,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _priceCtrl,
                autofocus: !isHw,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'ราคาต่อ ${item.unit} (บาท)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (item.customPrice != null)
            TextButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (_isStaffLoggedIn()) {
                        showToolkitSnackBar(
                          context,
                          'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                        );
                        return;
                      }
                      setState(() => _saving = true);
                      try {
                        await AppDatabase.instance
                            .deleteCustomMaterialRate(item.rateKey);
                        if (CloudSyncService.instance.state.value.loggedIn) {
                          CloudSyncService.instance.syncNow();
                        }
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          showToolkitSnackBar(
                            context,
                            'ไม่สามารถคืนค่าเริ่มต้นได้: $e',
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: const Text('คืนค่าราคาเริ่มต้น'),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    final v = double.tryParse(
                      _priceCtrl.text.replaceAll(',', '').trim(),
                    );
                    if (v == null || !v.isFinite || v < 0 || v > 1e12) {
                      showToolkitSnackBar(
                        context,
                        'กรุณากรอกราคาต่อหน่วยให้ถูกต้อง (>= 0)',
                      );
                      return;
                    }
                    setState(() => _saving = true);
                    try {
                      if (isHw && _photoTouched) {
                        await AppDatabase.instance.saveCustomHardwarePhoto(
                          code: item.code,
                          name: item.name,
                          imageDataUri: _customImageUri,
                        );
                      }
                      final priceChanged =
                          (v - item.effectivePrice).abs() > 1e-6;
                      if (!isHw || !_photoTouched || priceChanged || item.customPrice != null) {
                        await AppDatabase.instance.upsertCustomMaterialRate(
                          CustomMaterialRateOverride(
                            rateKey: item.rateKey,
                            category: item.category,
                            code: item.code,
                            name: item.name,
                            unit: item.unit,
                            price: v,
                          ),
                        );
                      }
                      if (CloudSyncService.instance.state.value.loggedIn) {
                        CloudSyncService.instance.syncNow();
                      }
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'ไม่สามารถบันทึกข้อมูลได้: $e',
                        );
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

class _AddCustomMaterialDialog extends StatefulWidget {
  const _AddCustomMaterialDialog();

  @override
  State<_AddCustomMaterialDialog> createState() =>
      _AddCustomMaterialDialogState();
}

class _AddCustomMaterialDialogState extends State<_AddCustomMaterialDialog> {
  String _cat = 'GLASS';
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _unitCtrl = TextEditingController(text: 'ตร.ม.');
  final TextEditingController _priceCtrl = TextEditingController();
  String? _errorMsg;
  bool _saving = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _unitCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _wrapOfficeOnlyDialog(context, _buildDialog);

  Widget _buildDialog(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
      title: const Text('เพิ่มราคากระจก / อุปกรณ์ใหม่'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _cat,
              decoration: const InputDecoration(
                labelText: 'หมวดวัสดุ',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: 'GLASS', child: Text('กระจก')),
                DropdownMenuItem(
                  value: 'HARDWARE',
                  child: Text('อุปกรณ์ฮาร์ดแวร์'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _cat = v;
                    _unitCtrl.text = v == 'GLASS' ? 'ตร.ม.' : 'ชิ้น';
                  });
                }
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _codeCtrl,
              decoration: const InputDecoration(
                labelText: 'รหัสวัสดุ (ถ้ามี)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'ชื่อกระจก หรือ ชื่ออุปกรณ์ *',
                hintText: 'เช่น กระจกเขียวตัดแสง 10 มม.',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'หน่วยนับ',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ราคาต่อหน่วย (฿) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_errorMsg != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMsg!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
                  if (_isStaffLoggedIn()) {
                    showToolkitSnackBar(
                      context,
                      'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                    );
                    return;
                  }
                  final nm = _nameCtrl.text.trim();
                  final pr = double.tryParse(_priceCtrl.text.trim());
                  if (nm.isEmpty) {
                    setState(() => _errorMsg = 'กรุณากรอกชื่อรายการวัสดุ');
                    return;
                  }
                  if (pr == null || !pr.isFinite || pr < 0 || pr > 1e12) {
                    setState(() => _errorMsg = 'กรุณากรอกราคาต่อหน่วย (>= 0)');
                    return;
                  }
                  setState(() {
                    _errorMsg = null;
                    _saving = true;
                  });
                  try {
                    final cd = _codeCtrl.text.trim();
                    final un = _unitCtrl.text.trim().isEmpty
                        ? 'ชิ้น'
                        : _unitCtrl.text.trim();
                    final rKey = _cat == 'GLASS'
                        ? 'GLASS|$nm'
                        : (cd.isNotEmpty ? 'HW|$cd|$nm' : 'HW||$nm');
                    await AppDatabase.instance.upsertCustomMaterialRate(
                      CustomMaterialRateOverride(
                        rateKey: rKey,
                        category: _cat,
                        code: cd,
                        name: nm,
                        unit: un,
                        price: pr,
                      ),
                    );
                    if (context.mounted) Navigator.pop(context, true);
                  } catch (e) {
                    if (mounted) {
                      setState(
                        () => _errorMsg = 'ไม่สามารถบันทึกราคาได้: $e',
                      );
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

class _ImportPriceBackupDialog extends StatefulWidget {
  const _ImportPriceBackupDialog();

  @override
  State<_ImportPriceBackupDialog> createState() =>
      _ImportPriceBackupDialogState();
}

class _ImportPriceBackupDialogState extends State<_ImportPriceBackupDialog> {
  final TextEditingController _ctrl = TextEditingController();
  bool _importing = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_importing,
      child: AlertDialog(
        title: const Text('นำเข้าข้อมูลตารางราคา (.json)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'วางข้อมูลสำรองตารางราคา (.json) ที่คัดลอกไว้ ระบบจะอัปเดตราคาเส้นอลูมิเนียม กระจก และอุปกรณ์ทั้งหมดให้ทันที',
                style:
                    TextStyle(fontSize: 12.5, color: ToolkitColors.slateMuted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: '{ "type": "akkaraphon_price_backup", ... }',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _importing
                ? null
                : () async {
                    final clip = await Clipboard.getData('text/plain');
                    if (mounted && clip?.text != null) {
                      _ctrl.text = clip!.text!;
                    }
                  },
            child: const Text('วางจากคลิปบอร์ด'),
          ),
          TextButton(
            onPressed: _importing ? null : () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: _importing
                ? null
                : () async {
                    if (_isStaffLoggedIn()) {
                      showToolkitSnackBar(
                        context,
                        'เฉพาะฝ่ายออฟฟิศ / เจ้าของกิจการเท่านั้น',
                      );
                      return;
                    }
                    setState(() => _importing = true);
                    try {
                      final res = await AppDatabase.instance
                          .importPricesBackupJson(_ctrl.text.trim());
                      if (context.mounted) {
                        Navigator.pop(
                          context,
                          'นำเข้าสำเร็จ: อลูมิเนียม ${res.profilesImported} รายการ, กระจก/อุปกรณ์ ${res.materialsImported} รายการ',
                        );
                      }
                    } catch (_) {
                      if (!mounted) return;
                      setState(() => _importing = false);
                      if (context.mounted) {
                        showToolkitSnackBar(
                          context,
                          'รูปแบบไฟล์ JSON ไม่ถูกต้อง',
                        );
                      }
                    }
                  },
            child: const Text('นำเข้าราคา'),
          ),
        ],
      ),
    );
  }
}
