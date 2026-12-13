import '../data/catalog_definitions.dart';
import '../models/app_models.dart';
import 'bin_packer.dart';
import 'parametric_system_resolver.dart';

/// Pure immutable helpers for editing, swapping, adding, and deleting material
/// items (Aluminum cuts / profile groups, Glass panels, and Hardware) on a
/// [CalculationOutput], automatically re-running 1D Bin-Packing every time.
class MaterialMutationHelper {
  MaterialMutationHelper._();

  static String effectiveBrandOf(EvaluatedCutItem cut, String fallbackBrand) {
    final ov = cut.brandOverride?.trim();
    return (ov != null && ov.isNotEmpty) ? ov : fallbackBrand;
  }

  static CalculationOutput repack(
    CalculationOutput output, {
    List<EvaluatedSetResult>? sets,
    List<AggregatedHardwareItem>? hardware,
  }) {
    final nextSets = sets ?? output.sets;
    final nextHardware = hardware ?? output.hardware;
    final repacked = BinPacker.packSingleCalculation(
      brandKey: output.priceBrandKey,
      sets: nextSets,
    );
    return output.copyWith(
      sets: nextSets,
      hardware: nextHardware,
      barGroups: repacked,
    );
  }

  /// Reconstructs a live editable [CalculationOutput] from a saved project item.
  static CalculationOutput fromSavedProjectItem(SavedProjectItem item) {
    final sets = item.evaluatedSets.isNotEmpty
        ? item.evaluatedSets
        : [
            EvaluatedSetResult(
              setIndex: 1,
              sizeRow: item.sizeRows.isNotEmpty
                  ? item.sizeRows.first
                  : const SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1),
              cuts: const [],
              glasses: const [],
            ),
          ];
    return CalculationOutput(
      brandTitle: item.brandTitle,
      priceBrandKey: item.priceBrandKey,
      systemTitle: item.systemTitle,
      patternId: item.patternId,
      patternTitle: item.patternTitle,
      selectedOptions: item.selectedOptions,
      sets: sets,
      hardware: item.hardware,
      barGroups: BinPacker.packSingleCalculation(
        brandKey: item.priceBrandKey,
        sets: sets,
      ),
    );
  }

  /// Helper for creating a direct-bar (site-measured) aluminum profile entry.
  static EvaluatedCutItem buildDirectBarCut({
    required String section,
    required String code,
    required String name,
    required int stockMm,
    required int barCount,
    int? qtyPerSet,
    String? brandOverride,
  }) {
    final safeBars = barCount < 1 ? 1 : barCount;
    final usableMm =
        (stockMm - BinPacker.endTrimAllowanceMm).clamp(100, 20000);
    return EvaluatedCutItem(
      section: section.trim().isEmpty ? 'เพิ่มเติม' : section.trim(),
      code: code.trim(),
      name: name.trim(),
      stockMm: stockMm,
      isSiteMeasured: true,
      lengthMm: null,
      estimatedTotalMm: (safeBars * usableMm).toDouble(),
      qtyPerSet: qtyPerSet ?? safeBars,
      totalQty: safeBars,
      angle: 'สั่งเต็มเส้น',
      brandOverride:
          brandOverride?.trim().isNotEmpty == true ? brandOverride!.trim() : null,
    );
  }

  /// Helper for creating a cut-length aluminum entry that feeds into 1D Bin-Packing.
  static EvaluatedCutItem buildCutLengthItem({
    required String section,
    required String code,
    required String name,
    required int stockMm,
    required double lengthMm,
    required int totalQty,
    int? qtyPerSet,
    String angle = '90° / 90°',
    String? brandOverride,
  }) {
    final safeQty = totalQty < 1 ? 1 : totalQty;
    final safeLen = lengthMm < 1 ? 1.0 : lengthMm;
    return EvaluatedCutItem(
      section: section.trim().isEmpty ? 'เพิ่มเติม' : section.trim(),
      code: code.trim(),
      name: name.trim(),
      stockMm: stockMm,
      isSiteMeasured: false,
      lengthMm: safeLen,
      estimatedTotalMm: null,
      qtyPerSet: qtyPerSet ?? safeQty,
      totalQty: safeQty,
      angle: angle.trim().isEmpty ? '90° / 90°' : angle.trim(),
      brandOverride:
          brandOverride?.trim().isNotEmpty == true ? brandOverride!.trim() : null,
    );
  }

  /// Normalizes a manually added/edited cut against the target row's set qty so
  /// storing a total quantity across multiple sets never causes double-scaling
  /// when `updateProjectItemQuantities` runs later.
  static EvaluatedCutItem _normalizeCutQtyPerSetForRow(
    EvaluatedCutItem cut,
    int rowQty,
  ) {
    if (rowQty <= 1) return cut;
    if (cut.qtyPerSet == cut.totalQty) {
      final normalizedPerSet =
          (cut.totalQty % rowQty == 0) ? (cut.totalQty ~/ rowQty) : 0;
      return cut.copyWith(qtyPerSet: normalizedPerSet);
    }
    return cut;
  }

  // --- Aluminum: Individual Cut Piece Operations (Tab 1) ---

  static CalculationOutput addCutItem(
    CalculationOutput output, {
    int setListIndex = 0,
    required EvaluatedCutItem cut,
  }) {
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    if (nextSets.isEmpty) {
      nextSets.add(
        EvaluatedSetResult(
          setIndex: 1,
          sizeRow: const SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1),
          cuts: [cut],
          glasses: const [],
        ),
      );
    } else {
      final idx = setListIndex.clamp(0, nextSets.length - 1);
      final target = nextSets[idx];
      final normalizedCut =
          _normalizeCutQtyPerSetForRow(cut, target.sizeRow.qty);
      nextSets[idx] = target.copyWith(cuts: [...target.cuts, normalizedCut]);
    }
    return repack(output, sets: nextSets);
  }

  static CalculationOutput updateCutItem(
    CalculationOutput output, {
    required int setListIndex,
    required int cutIndex,
    required EvaluatedCutItem cut,
  }) {
    if (setListIndex < 0 || setListIndex >= output.sets.length) return output;
    final target = output.sets[setListIndex];
    if (cutIndex < 0 || cutIndex >= target.cuts.length) return output;

    final nextCuts = List<EvaluatedCutItem>.from(target.cuts);
    nextCuts[cutIndex] = _normalizeCutQtyPerSetForRow(cut, target.sizeRow.qty);
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    nextSets[setListIndex] = target.copyWith(cuts: nextCuts);
    return repack(output, sets: nextSets);
  }

  static CalculationOutput deleteCutItem(
    CalculationOutput output, {
    required int setListIndex,
    required int cutIndex,
  }) {
    if (setListIndex < 0 || setListIndex >= output.sets.length) return output;
    final target = output.sets[setListIndex];
    if (cutIndex < 0 || cutIndex >= target.cuts.length) return output;

    final nextCuts = List<EvaluatedCutItem>.from(target.cuts)
      ..removeAt(cutIndex);
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    nextSets[setListIndex] = target.copyWith(cuts: nextCuts);
    return repack(output, sets: nextSets);
  }

  // --- Aluminum: Grouped Profile Operations (Tab 2 & Tab 4) ---

  /// Swaps all cut pieces matching `(oldBrand, oldCode, oldStockMm)` to a new
  /// profile (optionally from another brand) while keeping cut lengths intact.
  /// If [overrideDirectBars] is set, replaces matching pieces with a single
  /// direct-bar entry of that bar count.
  static CalculationOutput swapProfileGroup(
    CalculationOutput output, {
    required String oldBrand,
    required String oldCode,
    required int oldStockMm,
    required String newBrand,
    required String newCode,
    required String newName,
    required int newStockMm,
    int? overrideDirectBars,
  }) {
    final normOldBrand = oldBrand.trim().toUpperCase();
    final normOldCode = oldCode.trim();
    final cleanNewBrand = newBrand.trim();
    final brandOverride =
        cleanNewBrand.toUpperCase() == output.priceBrandKey.trim().toUpperCase()
            ? null
            : cleanNewBrand;

    if (overrideDirectBars != null && overrideDirectBars > 0) {
      final withoutOld = deleteProfileGroup(
        output,
        brand: oldBrand,
        code: oldCode,
        stockMm: oldStockMm,
      );
      return addCutItem(
        withoutOld,
        setListIndex: 0,
        cut: buildDirectBarCut(
          section: 'เพิ่มเติม',
          code: newCode,
          name: newName,
          stockMm: newStockMm,
          barCount: overrideDirectBars,
          brandOverride: brandOverride,
        ),
      );
    }

    final nextSets = output.sets.map((s) {
      final nextCuts = s.cuts.map((c) {
        final effBrand = effectiveBrandOf(c, output.priceBrandKey).toUpperCase();
        if (effBrand == normOldBrand &&
            c.code.trim() == normOldCode &&
            c.stockMm == oldStockMm) {
          final isCodeChanged = c.code.trim() != newCode.trim();
          final updatedName = (isCodeChanged || newName.trim().isNotEmpty)
              ? newName.trim()
              : c.name;
          return c.copyWith(
            code: newCode.trim(),
            name: updatedName,
            stockMm: newStockMm,
            brandOverride: brandOverride,
            clearBrandOverride: brandOverride == null,
          );
        }
        return c;
      }).toList();
      return s.copyWith(cuts: nextCuts);
    }).toList();

    return repack(output, sets: nextSets);
  }

  static CalculationOutput deleteProfileGroup(
    CalculationOutput output, {
    required String brand,
    required String code,
    required int stockMm,
  }) {
    final normBrand = brand.trim().toUpperCase();
    final normCode = code.trim();
    final nextSets = output.sets.map((s) {
      final nextCuts = s.cuts.where((c) {
        final effBrand = effectiveBrandOf(c, output.priceBrandKey).toUpperCase();
        return !(effBrand == normBrand &&
            c.code.trim() == normCode &&
            c.stockMm == stockMm);
      }).toList();
      return s.copyWith(cuts: nextCuts);
    }).toList();
    return repack(output, sets: nextSets);
  }

  // --- Glass Operations (Tab 1, Tab 2, Tab 4) ---

  static CalculationOutput addGlassItem(
    CalculationOutput output, {
    int setListIndex = 0,
    required EvaluatedGlassItem glass,
  }) {
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    if (nextSets.isEmpty) {
      nextSets.add(
        EvaluatedSetResult(
          setIndex: 1,
          sizeRow: const SizeRowInput(widthMm: 1000, heightMm: 1000, qty: 1),
          cuts: const [],
          glasses: [glass],
        ),
      );
    } else {
      final idx = setListIndex.clamp(0, nextSets.length - 1);
      final target = nextSets[idx];
      nextSets[idx] = target.copyWith(
        glasses: [...target.glasses, glass.copyWith(setIndex: target.setIndex)],
      );
    }
    return output.copyWith(sets: nextSets);
  }

  static CalculationOutput updateGlassByFlatIndex(
    CalculationOutput output, {
    required int flatIndex,
    required EvaluatedGlassItem glass,
  }) {
    int cursor = 0;
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    for (int si = 0; si < nextSets.length; si++) {
      final gList = nextSets[si].glasses;
      if (flatIndex >= cursor && flatIndex < cursor + gList.length) {
        final localIdx = flatIndex - cursor;
        final updated = List<EvaluatedGlassItem>.from(gList);
        updated[localIdx] = glass.copyWith(setIndex: nextSets[si].setIndex);
        nextSets[si] = nextSets[si].copyWith(glasses: updated);
        return output.copyWith(sets: nextSets);
      }
      cursor += gList.length;
    }
    return output;
  }

  static CalculationOutput deleteGlassByFlatIndex(
    CalculationOutput output, {
    required int flatIndex,
  }) {
    int cursor = 0;
    final nextSets = List<EvaluatedSetResult>.from(output.sets);
    for (int si = 0; si < nextSets.length; si++) {
      final gList = nextSets[si].glasses;
      if (flatIndex >= cursor && flatIndex < cursor + gList.length) {
        final localIdx = flatIndex - cursor;
        final updated = List<EvaluatedGlassItem>.from(gList)
          ..removeAt(localIdx);
        nextSets[si] = nextSets[si].copyWith(glasses: updated);
        return output.copyWith(sets: nextSets);
      }
      cursor += gList.length;
    }
    return output;
  }

  // --- Hardware Operations (Tab 2 & Tab 4) ---

  static CalculationOutput addHardwareItem(
    CalculationOutput output,
    AggregatedHardwareItem item,
  ) {
    return output.copyWith(hardware: [...output.hardware, item]);
  }

  static CalculationOutput updateHardwareItem(
    CalculationOutput output,
    int index,
    AggregatedHardwareItem item,
  ) {
    if (index < 0 || index >= output.hardware.length) return output;
    final next = List<AggregatedHardwareItem>.from(output.hardware);
    next[index] = item;
    return output.copyWith(hardware: next);
  }

  static CalculationOutput deleteHardwareItem(
    CalculationOutput output,
    int index,
  ) {
    if (index < 0 || index >= output.hardware.length) return output;
    final next = List<AggregatedHardwareItem>.from(output.hardware)
      ..removeAt(index);
    return output.copyWith(hardware: next);
  }

  // --- Project Item Quantity Scaling (Preserves Custom Material Edits!) ---

  /// Updates the set quantities for each [SizeRowInput] of a [SavedProjectItem],
  /// scaling every evaluated cut piece, glass panel, and hardware item cleanly
  /// while preserving any user-customized material swaps/additions from v0.1.10.
  static SavedProjectItem updateProjectItemQuantities(
    SavedProjectItem item,
    List<int> newRowQtys,
  ) {
    if (item.sizeRows.isEmpty) return item;

    final nextRows = <SizeRowInput>[];
    for (int i = 0; i < item.sizeRows.length; i++) {
      final oldRow = item.sizeRows[i];
      final requested = i < newRowQtys.length ? newRowQtys[i] : oldRow.qty;
      final clamped = requested.clamp(1, 9999);
      nextRows.add(oldRow.copyWith(qty: clamped));
    }

    final oldTotalUnits = item.totalUnits > 0 ? item.totalUnits : 1;
    final newTotalUnits = nextRows.fold<int>(0, (s, r) => s + r.qty);
    final oldArea = item.totalOpeningAreaSqM;
    final newArea = nextRows.fold<double>(
      0.0,
      (s, r) =>
          s +
          ((r.effectiveOverallWidthMmForPattern(item.patternId) *
                  r.totalOverallHeightMm) /
              1000000.0) *
              r.qty,
    );

    final nextSets = <EvaluatedSetResult>[];
    for (int i = 0; i < item.evaluatedSets.length; i++) {
      final s = item.evaluatedSets[i];
      final oldQty = s.sizeRow.qty > 0 ? s.sizeRow.qty : 1;
      final nextRow = i < nextRows.length
          ? nextRows[i]
          : s.sizeRow.copyWith(qty: oldQty);
      final newQty = nextRow.qty;

      final nextCuts = s.cuts.map((c) {
        // Guard against legacy manual-added cuts on multi-set items where
        // qtyPerSet was saved equal to totalQty instead of per-set qty.
        final isLegacyTotalAsPerSet = oldQty > 1 && c.qtyPerSet == c.totalQty;
        final scaledTotalQty = (c.qtyPerSet > 0 && !isLegacyTotalAsPerSet)
            ? c.qtyPerSet * newQty
            : ((c.totalQty / oldQty) * newQty).round().clamp(1, 999999);
        final scaledEstMm = c.estimatedTotalMm != null
            ? (c.estimatedTotalMm! / oldQty) * newQty
            : null;
        return c.copyWith(
          qtyPerSet: isLegacyTotalAsPerSet ? 0 : c.qtyPerSet,
          totalQty: scaledTotalQty,
          estimatedTotalMm: scaledEstMm,
        );
      }).toList();

      final nextGlasses = s.glasses.map((g) {
        final scaledPanels =
            ((g.totalPanels / oldQty) * newQty).round().clamp(1, 999999);
        return g.copyWith(totalPanels: scaledPanels);
      }).toList();

      nextSets.add(
        s.copyWith(
          sizeRow: nextRow,
          cuts: nextCuts,
          glasses: nextGlasses,
        ),
      );
    }

    final nextHw = item.hardware.map((h) {
      if (h.decimalQty != null) {
        final isAreaBased = h.unitOrNote.trim() == 'ตร.ม.' ||
            const {
              'MS-PLEATED',
              'MS-PLEATED-SEC',
              'MS-MESH-SEC',
              'MS-MESH-FIBER',
            }.contains(h.code.trim().toUpperCase());
        final ratio = (isAreaBased && oldArea > 0)
            ? (newArea / oldArea)
            : (newTotalUnits / oldTotalUnits);
        final nextDec = ((h.decimalQty! * ratio) * 100.0).round() / 100.0;
        return h.copyWith(decimalQty: nextDec > 0 ? nextDec : 0.01);
      }
      if (h.numericQty != null) {
        final scaled =
            ((h.numericQty! / oldTotalUnits) * newTotalUnits).round();
        return h.copyWith(numericQty: scaled < 1 ? 1 : scaled);
      }
      return h;
    }).toList();

    return item.copyWith(
      sizeRows: nextRows,
      evaluatedSets: nextSets,
      hardware: nextHw,
    );
  }

  // --- Split Multi-Size Calculation / SavedProjectItem Into Per-Size Items ("แยกให้เป็นชุดใครชุดมัน") ---

  static bool _hardwareListEquals(
    List<AggregatedHardwareItem> a,
    List<AggregatedHardwareItem> b,
  ) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.code.trim() != y.code.trim() ||
          x.name.trim() != y.name.trim() ||
          x.unitOrNote.trim() != y.unitOrNote.trim() ||
          x.numericQty != y.numericQty) {
        return false;
      }
      final xd = x.decimalQty;
      final yd = y.decimalQty;
      if ((xd == null) != (yd == null)) return false;
      if (xd != null && yd != null && (xd - yd).abs() > 0.02) return false;
    }
    return true;
  }

  static List<AggregatedHardwareItem> _allocateCustomHardwareForRow({
    required List<AggregatedHardwareItem> combinedHardware,
    required List<SizeRowInput> allRows,
    required int rowIndex,
    required String patternId,
  }) {
    if (combinedHardware.isEmpty || allRows.isEmpty) return combinedHardware;
    final row = allRows[rowIndex];
    final totalUnits = allRows.fold<int>(0, (s, r) => s + r.qty);
    final safeTotalUnits = totalUnits > 0 ? totalUnits : 1;
    final totalArea = allRows.fold<double>(
      0.0,
      (s, r) =>
          s +
          ((r.effectiveOverallWidthMmForPattern(patternId) *
                  r.totalOverallHeightMm) /
              1000000.0) *
              r.qty,
    );
    final rowArea = ((row.effectiveOverallWidthMmForPattern(patternId) *
                row.totalOverallHeightMm) /
            1000000.0) *
        row.qty;

    return combinedHardware.map((h) {
      if (h.decimalQty != null) {
        final isAreaBased = h.unitOrNote.trim() == 'ตร.ม.' ||
            const {
              'MS-PLEATED',
              'MS-PLEATED-SEC',
              'MS-MESH-SEC',
              'MS-MESH-FIBER',
            }.contains(h.code.trim().toUpperCase());
        final ratio = (isAreaBased && totalArea > 0)
            ? (rowArea / totalArea)
            : (row.qty / safeTotalUnits);
        final nextDec = ((h.decimalQty! * ratio) * 100.0).round() / 100.0;
        return h.copyWith(decimalQty: nextDec > 0 ? nextDec : 0.01);
      }
      if (h.numericQty != null) {
        // Compute integer allocation preserving exact total sum across all rows
        final totalNum = h.numericQty!;
        int prevAccum = 0;
        int prevUnits = 0;
        for (int k = 0; k < rowIndex; k++) {
          prevUnits += allRows[k].qty;
          prevAccum = ((totalNum * prevUnits) / safeTotalUnits).round();
        }
        final curUnits = prevUnits + row.qty;
        final curAccum = ((totalNum * curUnits) / safeTotalUnits).round();
        final allocated = curAccum - prevAccum;
        return h.copyWith(numericQty: allocated < 1 ? 1 : allocated);
      }
      return h;
    }).toList();
  }

  /// Splits a multi-size [CalculationOutput] + [sizeRows] into one
  /// [SavedProjectItem] per size row so each size gets its own project item,
  /// exact cuts/glass/hardware, and separate quotation line & price.
  static List<SavedProjectItem> buildPerSizeProjectItems({
    required int projectId,
    required CalculationOutput output,
    required List<SizeRowInput> sizeRows,
    bool hasMaterialEdits = false,
    String refCode = '',
    String installLocation = '',
  }) {
    if (sizeRows.length <= 1) {
      return [
        SavedProjectItem(
          projectId: projectId,
          sortIndex: 0,
          refCode: refCode,
          installLocation: installLocation,
          brandTitle: output.brandTitle,
          priceBrandKey: output.priceBrandKey,
          systemTitle: output.systemTitle,
          patternId: output.patternId,
          patternTitle: output.patternTitle,
          selectedOptions: output.selectedOptions,
          sizeRows: sizeRows,
          evaluatedSets: output.sets,
          hardware: output.hardware,
        ),
      ];
    }

    final foundPat = CatalogDefinitions.findPatternById(output.patternId);
    bool canUseFormulaHardware = false;
    if (foundPat != null) {
      if (!hasMaterialEdits) {
        canUseFormulaHardware = true;
      } else {
        final baselineAll = ParametricSystemResolver.calculate(
          brandTitle: output.brandTitle,
          priceBrandKey: output.priceBrandKey,
          systemTitle: output.systemTitle,
          pattern: foundPat.pattern,
          selectedOptions: output.selectedOptions,
          sizeRows: sizeRows,
        );
        canUseFormulaHardware =
            _hardwareListEquals(output.hardware, baselineAll.hardware);
      }
    }

    final result = <SavedProjectItem>[];
    for (int i = 0; i < sizeRows.length; i++) {
      final row = sizeRows[i];
      if (!hasMaterialEdits && foundPat != null) {
        final singleOut = ParametricSystemResolver.calculate(
          brandTitle: output.brandTitle,
          priceBrandKey: output.priceBrandKey,
          systemTitle: output.systemTitle,
          pattern: foundPat.pattern,
          selectedOptions: output.selectedOptions,
          sizeRows: [row],
        );
        result.add(
          SavedProjectItem(
            projectId: projectId,
            sortIndex: i,
            refCode: refCode.trim().isEmpty ? '' : '${refCode.trim()}-${i + 1}',
            installLocation: installLocation,
            brandTitle: output.brandTitle,
            priceBrandKey: output.priceBrandKey,
            systemTitle: output.systemTitle,
            patternId: output.patternId,
            patternTitle: output.patternTitle,
            selectedOptions: output.selectedOptions,
            sizeRows: [row],
            evaluatedSets: singleOut.sets,
            hardware: singleOut.hardware,
          ),
        );
      } else {
        final baseSet = i < output.sets.length
            ? output.sets[i]
            : EvaluatedSetResult(
                setIndex: 1,
                sizeRow: row,
                cuts: const [],
                glasses: const [],
              );
        final singleSet = EvaluatedSetResult(
          setIndex: 1,
          sizeRow: row,
          cuts: baseSet.cuts,
          glasses: baseSet.glasses
              .map((g) => g.copyWith(setIndex: 1))
              .toList(),
        );
        final rowHw = (canUseFormulaHardware && foundPat != null)
            ? ParametricSystemResolver.calculate(
                brandTitle: output.brandTitle,
                priceBrandKey: output.priceBrandKey,
                systemTitle: output.systemTitle,
                pattern: foundPat.pattern,
                selectedOptions: output.selectedOptions,
                sizeRows: [row],
              ).hardware
            : _allocateCustomHardwareForRow(
                combinedHardware: output.hardware,
                allRows: sizeRows,
                rowIndex: i,
                patternId: output.patternId,
              );
        result.add(
          SavedProjectItem(
            projectId: projectId,
            sortIndex: i,
            refCode: refCode.trim().isEmpty ? '' : '${refCode.trim()}-${i + 1}',
            installLocation: installLocation,
            brandTitle: output.brandTitle,
            priceBrandKey: output.priceBrandKey,
            systemTitle: output.systemTitle,
            patternId: output.patternId,
            patternTitle: output.patternTitle,
            selectedOptions: output.selectedOptions,
            sizeRows: [row],
            evaluatedSets: [singleSet],
            hardware: rowHw,
          ),
        );
      }
    }
    return result;
  }

  /// Splits an existing saved multi-size [SavedProjectItem] into separate
  /// single-size [SavedProjectItem]s while preserving custom material edits,
  /// material specs, and installLocation.
  static List<SavedProjectItem> splitSavedProjectItemPerSizeRow(
    SavedProjectItem item,
  ) {
    if (item.sizeRows.length <= 1) return [item];
    final reconstructed = fromSavedProjectItem(item);
    final foundPat = CatalogDefinitions.findPatternById(item.patternId);
    bool isUneditedStandard = false;
    if (foundPat != null) {
      final baseline = ParametricSystemResolver.calculate(
        brandTitle: item.brandTitle,
        priceBrandKey: item.priceBrandKey,
        systemTitle: item.systemTitle,
        pattern: foundPat.pattern,
        selectedOptions: item.selectedOptions,
        sizeRows: item.sizeRows,
      );
      if (baseline.sets.length == item.evaluatedSets.length &&
          _hardwareListEquals(baseline.hardware, item.hardware)) {
        bool setsMatch = true;
        for (int i = 0; i < baseline.sets.length; i++) {
          final a = baseline.sets[i];
          final b = item.evaluatedSets[i];
          if (a.cuts.length != b.cuts.length ||
              a.glasses.length != b.glasses.length) {
            setsMatch = false;
            break;
          }
          for (int ci = 0; ci < a.cuts.length; ci++) {
            final ac = a.cuts[ci];
            final bc = b.cuts[ci];
            if (ac.code != bc.code ||
                ac.totalQty != bc.totalQty ||
                ac.brandOverride != bc.brandOverride ||
                ((ac.lengthMm ?? -1) - (bc.lengthMm ?? -1)).abs() > 0.05) {
              setsMatch = false;
              break;
            }
          }
          if (!setsMatch) break;
        }
        isUneditedStandard = setsMatch;
      }
    }

    return buildPerSizeProjectItems(
      projectId: item.projectId,
      output: reconstructed,
      sizeRows: item.sizeRows,
      hasMaterialEdits: !isUneditedStandard,
      refCode: item.refCode,
      installLocation: item.installLocation,
    );
  }
}
