import '../models/app_models.dart';

class _GroupBucket {
  final String brand;
  final String code;
  final int stockMm;
  final String? specThickness;
  final String? specColor;
  final List<String> partNames = [];
  final List<PlacedCut> cuts = [];
  double estimatedTotalMm = 0.0;

  _GroupBucket({
    required this.brand,
    required this.code,
    required this.stockMm,
    this.specThickness,
    this.specColor,
  });

  void addPartName(String name) {
    if (name.trim().isNotEmpty && !partNames.contains(name.trim())) {
      partNames.add(name.trim());
    }
  }
}

class BinPacker {
  BinPacker._();

  /// Default total end-trim allowance per factory bar (20 mm × 2 ends = 40 mm),
  /// giving 6,360 mm usable on a 6,400 mm bar so three standard 2,100 mm door
  /// stiles + 8 mm saw kerf (6,308 mm) fit cleanly on 1 bar instead of spilling
  /// onto 2 bars. Configurable in Shop Settings (`0 / 40 / 100 mm`).
  static const int defaultEndTrimAllowanceMm = 40;
  static int activeEndTrimAllowanceMm = defaultEndTrimAllowanceMm;
  static int get endTrimAllowanceMm => activeEndTrimAllowanceMm;
  static const int sawKerfMm = 4;

  static List<OrmPriceSku>? _cachedCatalogRef;
  static int _cachedCatalogLen = -1;
  static OrmPriceSku? _cachedFirstSku;
  static OrmPriceSku? _cachedLastSku;
  static Map<String, Set<String>> _cachedThicksByBrandCode = const {};
  static Map<String, Set<String>> _cachedThicksByCode = const {};

  static ({
    Map<String, Set<String>> byBrandCode,
    Map<String, Set<String>> byCode,
  }) _getCatalogThicksIndex(
    List<OrmPriceSku> catalog,
  ) {
    final first = catalog.isNotEmpty ? catalog.first : null;
    final last = catalog.isNotEmpty ? catalog.last : null;
    if (identical(catalog, _cachedCatalogRef) &&
        catalog.length == _cachedCatalogLen &&
        identical(first, _cachedFirstSku) &&
        identical(last, _cachedLastSku)) {
      return (
        byBrandCode: _cachedThicksByBrandCode,
        byCode: _cachedThicksByCode,
      );
    }
    final byBrandCode = <String, Set<String>>{};
    final byCode = <String, Set<String>>{};
    for (final s in catalog) {
      if (!s.inStock) continue;
      final t = s.thickness.trim();
      if (t.isEmpty) continue;
      final codeUp = s.code.trim().toUpperCase();
      final k = '${s.brand.trim().toUpperCase()}|$codeUp';
      (byBrandCode[k] ??= <String>{}).add(t);
      (byCode[codeUp] ??= <String>{}).add(t);
    }
    _cachedCatalogRef = catalog;
    _cachedCatalogLen = catalog.length;
    _cachedFirstSku = first;
    _cachedLastSku = last;
    _cachedThicksByBrandCode = byBrandCode;
    _cachedThicksByCode = byCode;
    return (byBrandCode: byBrandCode, byCode: byCode);
  }

  static String _effectiveBrand(EvaluatedCutItem cut, String fallbackBrand) {
    final ov = cut.brandOverride?.trim();
    return (ov != null && ov.isNotEmpty) ? ov : fallbackBrand;
  }

  /// Normalizes identical 1.8"×4" (`44.5×101.6 mm`) Thai Market smooth-box
  /// orientation aliases onto canonical `กล่องเรียบ` so vertical jambs, headers,
  /// and sills pack together onto shared 6.40 m bars instead of inflating bar
  /// counts by 3×–4× in full-bar pricing.
  static String _canonicalBarCode(String effBrand, String rawCode) {
    if (effBrand.trim().toUpperCase() == 'MARKET') {
      final c = rawCode.trim();
      if (c == 'กล่องเรียบแนวตั้ง' ||
          c == 'กล่องเรียบแนวขวางบน' ||
          c == 'กล่องเรียบแนวขวางล่าง' ||
          c == 'เสาวงกบ (กล่องเรียบ)' ||
          c == 'ขวางวงกบบน') {
        return 'กล่องเรียบ';
      }
    }
    return rawCode;
  }

  static String? _cleanOptionSpec(String? raw) {
    final t = raw?.trim() ?? '';
    if (t.isEmpty || t == 'ไม่ระบุ' || t == 'ตามรายการ') return null;
    return t;
  }

  static String? _extractItemThickness(SavedProjectItem item) {
    final opts = item.selectedOptions;
    final p = _cleanOptionSpec(opts['pricing_alu_thick']);
    if (p != null) return p;
    final s = _cleanOptionSpec(opts['spec_alu_thick']);
    if (s != null) return s;
    final t = _cleanOptionSpec(opts['thickness']);
    if (t != null) return t.endsWith('มม.') ? t : '$t มม.';
    return null;
  }

  static String? _extractItemColor(SavedProjectItem item) {
    final opts = item.selectedOptions;
    final p = _cleanOptionSpec(opts['pricing_alu_color']);
    if (p != null) return p;
    return _cleanOptionSpec(opts['spec_alu_color']);
  }

  /// Packs cuts from a single calculation (`Tab 3 จัดเส้น` & `Single Cut PDF`).
  static List<ProfileBarGroup> packSingleCalculation({
    required String brandKey,
    required List<EvaluatedSetResult> sets,
    String? specThickness,
    String? specColor,
    int? endTrimAllowanceMm,
  }) {
    final buckets = <String, _GroupBucket>{};
    final cleanThick = _cleanOptionSpec(specThickness);
    final cleanColor = _cleanOptionSpec(specColor);

    for (final setRes in sets) {
      for (final cut in setRes.cuts) {
        if (cut.stockMm <= 0) continue;
        final effBrand = _effectiveBrand(cut, brandKey);
        final barCode = _canonicalBarCode(effBrand, cut.code);
        if (cut.isSiteMeasured) {
          if (cut.estimatedTotalMm != null && cut.estimatedTotalMm! > 0) {
            final key = '$effBrand|$barCode|${cut.stockMm}';
            final bucket = buckets.putIfAbsent(
              key,
              () => _GroupBucket(
                brand: effBrand,
                code: barCode,
                stockMm: cut.stockMm,
                specThickness: cleanThick,
                specColor: cleanColor,
              ),
            );
            bucket.addPartName(cut.name);
            bucket.estimatedTotalMm += cut.estimatedTotalMm!;
          }
        } else if (cut.lengthMm != null && cut.lengthMm! > 0) {
          final key = '$effBrand|$barCode|${cut.stockMm}';
          final bucket = buckets.putIfAbsent(
            key,
            () => _GroupBucket(
              brand: effBrand,
              code: barCode,
              stockMm: cut.stockMm,
              specThickness: cleanThick,
              specColor: cleanColor,
            ),
          );
          bucket.addPartName(cut.name);
          for (int i = 0; i < cut.totalQty; i++) {
            bucket.cuts.add(
              PlacedCut(
                lengthMm: cut.lengthMm!,
                partName: cut.name,
              ),
            );
          }
        }
      }
    }

    return _finalizeBuckets(
      buckets.values,
      trimAllowanceMm: endTrimAllowanceMm,
    );
  }

  static List<String> _expandCandidateCodes(String rawCode) {
    final clean = rawCode.trim();
    if (clean.isEmpty) return const [];
    final out = <String>[clean];
    if (clean.contains('/')) {
      for (final part in clean.split('/')) {
        final p = part.trim();
        if (p.isNotEmpty && !out.contains(p)) out.add(p);
      }
    }
    final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(clean);
    if (parenMatch != null) {
      for (final part in parenMatch.group(1)!.split('/')) {
        final p = part.trim();
        if (p.isNotEmpty && !out.contains(p)) out.add(p);
      }
    }
    return out;
  }

  /// Cross-item 1D FFD bin-packing across all saved items in a project!
  /// Tags every cut with `[01]`, `[02]`, or custom `[refCode]`.
  /// When [separateByItemMaterialSpec] is true (default), items with different
  /// selected aluminum thickness/color are packed into separate bar stock groups
  /// so different colors or thicknesses never mix on the same 6.4 m bar.
  /// When [catalog] is provided, profiles that only exist in a single
  /// manufactured thickness (e.g. Smart X `SB-0105` only in `1.5 มม.`)
  /// normalize their bucket thickness to that catalog thickness so items with
  /// differing saved default thicknesses (`1.2 มม.` vs `1.5 มม.`) share bars
  /// cleanly instead of duplicating rows and wasting stock.
  static List<ProfileBarGroup> packProjectItems(
    List<SavedProjectItem> items, {
    bool separateByItemMaterialSpec = true,
    List<OrmPriceSku>? catalog,
    int? endTrimAllowanceMm,
  }) {
    final buckets = <String, _GroupBucket>{};

    final thickIdx =
        (separateByItemMaterialSpec && catalog != null && catalog.isNotEmpty)
            ? _getCatalogThicksIndex(catalog)
            : null;

    String? resolveBucketThickness(
      String effBrand,
      String cutCode,
      String? itemThick,
    ) {
      if (!separateByItemMaterialSpec) return null;
      if (thickIdx != null) {
        final upBrand = effBrand.trim().toUpperCase();
        for (final cand in _expandCandidateCodes(cutCode)) {
          final candUp = cand.trim().toUpperCase();
          final thicks = thickIdx.byBrandCode['$upBrand|$candUp'] ??
              thickIdx.byCode[candUp];
          if (thicks != null && thicks.isNotEmpty) {
            // Single manufactured thickness in catalog -> normalize so items
            // sharing the exact same physical bar stock pack together!
            if (thicks.length == 1) {
              return thicks.first;
            }
            // Multi-thickness profile -> strictly respect each item's thickness
            return itemThick;
          }
        }
      }
      return itemThick;
    }

    for (int idx = 0; idx < items.length; idx++) {
      final item = items[idx];
      final tag = '[${item.displayOrderTag(idx + 1)}]';
      final itemThick =
          separateByItemMaterialSpec ? _extractItemThickness(item) : null;
      final itemColor =
          separateByItemMaterialSpec ? _extractItemColor(item) : null;
      for (final setRes in item.evaluatedSets) {
        for (final cut in setRes.cuts) {
          if (cut.stockMm <= 0) continue;
          final effBrand = _effectiveBrand(cut, item.priceBrandKey);
          final barCode = _canonicalBarCode(effBrand, cut.code);
          final bucketThick =
              resolveBucketThickness(effBrand, barCode, itemThick);
          final specSuffix = separateByItemMaterialSpec
              ? '|${bucketThick ?? ""}|${itemColor ?? ""}'
              : '';
          if (cut.isSiteMeasured) {
            if (cut.estimatedTotalMm != null && cut.estimatedTotalMm! > 0) {
              final key = '$effBrand|$barCode|${cut.stockMm}$specSuffix';
              final bucket = buckets.putIfAbsent(
                key,
                () => _GroupBucket(
                  brand: effBrand,
                  code: barCode,
                  stockMm: cut.stockMm,
                  specThickness: bucketThick,
                  specColor: itemColor,
                ),
              );
              bucket.addPartName(cut.name);
              bucket.estimatedTotalMm += cut.estimatedTotalMm!;
            }
          } else if (cut.lengthMm != null && cut.lengthMm! > 0) {
            final key = '$effBrand|$barCode|${cut.stockMm}$specSuffix';
            final bucket = buckets.putIfAbsent(
              key,
              () => _GroupBucket(
                brand: effBrand,
                code: barCode,
                stockMm: cut.stockMm,
                specThickness: bucketThick,
                specColor: itemColor,
              ),
            );
            bucket.addPartName(cut.name);
            for (int i = 0; i < cut.totalQty; i++) {
              bucket.cuts.add(
                PlacedCut(
                  lengthMm: cut.lengthMm!,
                  partName: cut.name,
                  itemTag: tag,
                ),
              );
            }
          }
        }
      }
    }

    return _finalizeBuckets(
      buckets.values,
      trimAllowanceMm: endTrimAllowanceMm,
    );
  }

  static List<ProfileBarGroup> _finalizeBuckets(
    Iterable<_GroupBucket> buckets, {
    int? trimAllowanceMm,
  }) {
    final trimMm = (trimAllowanceMm ?? activeEndTrimAllowanceMm).clamp(0, 500);
    final groups = <ProfileBarGroup>[];

    for (final b in buckets) {
      final usableMm = (b.stockMm - trimMm).clamp(100, 20000);
      final exactSum = b.cuts.fold(0.0, (s, c) => s + c.lengthMm);

      // Sort cuts descending (First-Fit Decreasing), preserving original order on ties
      final indexed = b.cuts.asMap().entries.toList()
        ..sort((a, c) {
          final cmp = c.value.lengthMm.compareTo(a.value.lengthMm);
          return cmp != 0 ? cmp : a.key.compareTo(c.key);
        });

      final openBars = <List<PlacedCut>>[];
      for (final entry in indexed) {
        final piece = entry.value;
        bool placed = false;
        for (final barCuts in openBars) {
          final currentUsed = barCuts.fold(0.0, (s, x) => s + x.lengthMm) +
              (barCuts.length > 1 ? (barCuts.length - 1) * sawKerfMm : 0);
          final nextUsed = currentUsed + sawKerfMm + piece.lengthMm;
          if (nextUsed <= usableMm + 1e-6) {
            barCuts.add(piece);
            placed = true;
            break;
          }
        }
        if (!placed) {
          openBars.add([piece]);
        }
      }

      final confirmed = <BarAssignment>[];
      for (int i = 0; i < openBars.length; i++) {
        confirmed.add(
          BarAssignment(
            barIndex: i + 1,
            stockLengthMm: b.stockMm,
            cuts: openBars[i],
            endTrimAllowanceMm: trimMm,
          ),
        );
      }

      int estBars = 0;
      if (b.estimatedTotalMm > 0) {
        estBars = (b.estimatedTotalMm / usableMm).ceil();
        if (estBars < 1) estBars = 1;
      }

      groups.add(
        ProfileBarGroup(
          brand: b.brand,
          code: b.code,
          combinedNames: b.partNames.isEmpty ? b.code : b.partNames.join(' / '),
          stockLengthMm: b.stockMm,
          confirmedBars: confirmed,
          estimatedBars: estBars,
          exactCutSumMm: exactSum,
          specThickness: b.specThickness,
          specColor: b.specColor,
        ),
      );
    }

    return groups;
  }
}
