import 'dart:collection';
import '../data/app_database.dart';
import '../models/app_models.dart';
import 'bin_packer.dart';

class _ProfileCatalogIndex {
  final Map<String, OrmPriceSku> merged;
  final Map<String, List<OrmPriceSku>> inStockByBrandAndCode;
  final Map<String, Map<String, List<OrmPriceSku>>> inStockByCodeAndBrand;

  const _ProfileCatalogIndex({
    required this.merged,
    required this.inStockByBrandAndCode,
    required this.inStockByCodeAndBrand,
  });
}

class _HardwareRateIndex {
  final int sourceLen;
  final MaterialRateItem? firstItem;
  final MaterialRateItem? lastItem;
  final Map<String, MaterialRateItem> byExactRateKey;
  final Map<String, MaterialRateItem> byUpperRateKey;
  final Map<String, MaterialRateItem> byUpperCode;
  final Map<String, MaterialRateItem> byLowerName;

  const _HardwareRateIndex({
    required this.sourceLen,
    required this.firstItem,
    required this.lastItem,
    required this.byExactRateKey,
    required this.byUpperRateKey,
    required this.byUpperCode,
    required this.byLowerName,
  });
}

enum PricingMode {
  actualLength, // ตามระยะใช้จริง (default wastePct = 20%)
  fullBars, // ซื้อเต็มเส้น (resets wastePct = 0%)
}

class ProfileCostLine {
  final ProfileBarGroup group;
  final OrmPriceSku? matchedSku;
  final String matchNote;
  final double? unitPricePerBar;
  final double? lineCost;
  final String? effectiveThickness;
  final String? effectiveColor;
  final double appliedDiscountPercent;

  const ProfileCostLine({
    required this.group,
    this.matchedSku,
    required this.matchNote,
    this.unitPricePerBar,
    this.lineCost,
    this.effectiveThickness,
    this.effectiveColor,
    this.appliedDiscountPercent = 0.0,
  });

  bool get isMatched => unitPricePerBar != null && lineCost != null;
  bool get isEstimatedPrice =>
      matchedSku != null &&
      matchedSku!.customPrice == null &&
      matchedSku!.isEstimated;
  bool get isCustomPrice =>
      matchedSku != null && matchedSku!.customPrice != null;
}

class GlassCostLine {
  final EvaluatedGlassItem item;
  final double areaSqM;
  final double ratePerSqM;
  final double? lineCost;
  final String note;

  const GlassCostLine({
    required this.item,
    required this.areaSqM,
    required this.ratePerSqM,
    this.lineCost,
    required this.note,
  });

  bool get isPriced => lineCost != null;
}

class HardwareCostLine {
  final AggregatedHardwareItem item;
  final MaterialRateItem? matchedRate;
  final double? unitPrice;
  final double? lineCost;
  final String note;

  const HardwareCostLine({
    required this.item,
    this.matchedRate,
    this.unitPrice,
    this.lineCost,
    required this.note,
  });

  bool get isPriced => lineCost != null;
}

class SellingPriceBreakdown {
  final double materialCost;
  final double openingAreaSqM;
  final LaborCostMode laborMode;
  final double laborRate;
  final double laborCost;
  final double profitPercent;
  final ProfitBaseMode profitBaseMode;
  final double profitAmount;
  final double suggestedSellingPrice;

  const SellingPriceBreakdown({
    required this.materialCost,
    required this.openingAreaSqM,
    required this.laborMode,
    required this.laborRate,
    required this.laborCost,
    required this.profitPercent,
    required this.profitBaseMode,
    required this.profitAmount,
    required this.suggestedSellingPrice,
  });

  double get totalCostWithLabor => PricingEngine.round2(materialCost + laborCost);
}

class PricingSummary {
  final PricingMode mode;
  final double wastePercent;
  final String selectedThickness;
  final String selectedColor;
  final List<ProfileCostLine> lines;
  final int matchedCount;
  final int totalCount;
  final double aluminumCost;

  final bool includeGlass;
  final String selectedGlassKey;
  final double glassRatePerSqM;
  final List<GlassCostLine> glassLines;
  final double totalGlassAreaSqM;
  final double glassCost;

  final bool includeHardware;
  final List<HardwareCostLine> hardwareLines;
  final double hardwareCost;

  /// Grand total material cost based on active toggles (`aluminumCost + glass + hardware`).
  final double totalCost;

  final double openingAreaSqM;
  final LaborCostMode laborMode;
  final double laborRate;
  final double laborCost;
  final double profitPercent;
  final ProfitBaseMode profitBaseMode;
  final double profitAmount;
  final double suggestedSellingPrice;

  const PricingSummary({
    required this.mode,
    required this.wastePercent,
    required this.selectedThickness,
    required this.selectedColor,
    required this.lines,
    required this.matchedCount,
    required this.totalCount,
    required this.aluminumCost,
    this.includeGlass = false,
    this.selectedGlassKey = '',
    this.glassRatePerSqM = 0.0,
    this.glassLines = const [],
    this.totalGlassAreaSqM = 0.0,
    this.glassCost = 0.0,
    this.includeHardware = false,
    this.hardwareLines = const [],
    this.hardwareCost = 0.0,
    required this.totalCost,
    this.openingAreaSqM = 0.0,
    this.laborMode = LaborCostMode.perSqM,
    this.laborRate = 0.0,
    this.laborCost = 0.0,
    this.profitPercent = 0.0,
    this.profitBaseMode = ProfitBaseMode.materialOnly,
    this.profitAmount = 0.0,
    double? suggestedSellingPrice,
  }) : suggestedSellingPrice =
            suggestedSellingPrice ?? (totalCost + laborCost + profitAmount);
}

class PricingSpecBannerSummary {
  final String colorLabel;
  final String thicknessLabel;
  final List<String> distinctColors;
  final bool hasMultipleColors;

  const PricingSpecBannerSummary({
    required this.colorLabel,
    required this.thicknessLabel,
    required this.distinctColors,
    required this.hasMultipleColors,
  });
}

class PricingCatalogAvailability {
  final bool isComplete;
  final List<String> availableThicknesses;
  final List<String> availableColors;

  const PricingCatalogAvailability({
    required this.isComplete,
    required this.availableThicknesses,
    required this.availableColors,
  });
}

/// Per-item (per-model / per-opening) cost & selling breakdown inside a
/// multi-item project, preserving project-wide bar-packing savings while
/// allocating true aluminum/glass/hardware costs accurately to each model.
class ProjectItemPricingBreakdown {
  final SavedProjectItem item;
  final int totalUnits;
  final double openingAreaSqM;
  final double standaloneAluminumCost;
  final double standaloneGlassCost;
  final double standaloneHardwareCost;
  final double standaloneMaterialCost;
  final double allocatedMaterialCost;
  final double laborCost;
  final double profitAmount;
  final double suggestedTotalPrice;
  final double unitSellingPrice;
  final String effectiveThickness;
  final String effectiveColor;
  final String effectiveGlassLabel;

  const ProjectItemPricingBreakdown({
    required this.item,
    required this.totalUnits,
    required this.openingAreaSqM,
    required this.standaloneAluminumCost,
    required this.standaloneGlassCost,
    required this.standaloneHardwareCost,
    required this.standaloneMaterialCost,
    required this.allocatedMaterialCost,
    required this.laborCost,
    required this.profitAmount,
    required this.suggestedTotalPrice,
    required this.unitSellingPrice,
    this.effectiveThickness = '',
    this.effectiveColor = '',
    this.effectiveGlassLabel = '',
  });

  double get materialCostPerUnit => totalUnits > 0
      ? PricingEngine.round2(allocatedMaterialCost / totalUnits)
      : 0.0;
}

class ResolvedItemMaterialSpec {
  final String thickness;
  final String color;
  final bool includeGlass;
  final String glassKey;
  final double glassRatePerSqM;
  final String glassLabel;
  final bool includeHardware;

  const ResolvedItemMaterialSpec({
    required this.thickness,
    required this.color,
    required this.includeGlass,
    required this.glassKey,
    required this.glassRatePerSqM,
    required this.glassLabel,
    required this.includeHardware,
  });
}

class PricingEngine {
  PricingEngine._();

  static const List<String> standardThicknesses = [
    '0.6 มม.',
    '0.8 มม.',
    '0.9 มม.',
    '1.0 มม.',
    '1.1 มม.',
    '1.2 มม.',
    '1.3 มม.',
    '1.4 มม.',
    '1.5 มม.',
    '1.6 มม.',
    '1.7 มม.',
    '1.75 มม.',
    '1.8 มม.',
    '1.9 มม.',
    '2.0 มม.',
    '2.2 มม.',
    '2.3 มม.',
    '2.5 มม.',
    '3.0 มม.',
    '3.1 มม.',
    '3.6 มม.',
    '4.5 มม.',
    'ไม่ระบุความหนา',
  ];

  /// Official 27 ALUMET Thailand color codes (2026 Color Charts: Std + Wood DP + Wood Sublimation).
  static const List<String> alumetColors = [
    'ตัวดิบ MILL',
    'ชุบขาว (E&A)',
    'ชุบชา (512)',
    'ชุบน้ำตาล (514)',
    'ชุบดำ (518)',
    'แพลทินั่ม (502)',
    'แชมเปญ (504)',
    'ชุบชาเข้ม (510)',
    'อบขาว (8911)',
    'ขาวซาฮาร่า (8919)',
    'อบดำ (8816)',
    'อบดำเงา (8815)',
    'ดำซาฮาร่า (8819)',
    'เทาเงา (8802)',
    'อบเทา (8859)',
    'เทาซาฮาร่า (8820)',
    'ซาตินซาฮาร่า (8849)',
    'ทรายซาฮาร่า (8515)',
    'อบน้ำตาล (8823)',
    'น้ำตาลซาฮาร่า (8825)',
    'ลายไม้สักน้ำตาล (15656)',
    'ลายไม้วอลนัท (15659)',
    'ลายไม้มูจิ (15622)',
    'ลายไม้ Sandy Chiffon (23005)',
    'ลายไม้ Bracing Tea (23007)',
    'ลายไม้ Rose Coral (59010)',
    'ลายไม้ Noble Antique (59011)',
  ];

  static const List<String> standardColors = [
    'ตัวดิบ MILL',
    'ชุบขาว',
    'ชุบขาว (E&A)',
    'ชุบชา (512)',
    'ชุบน้ำตาล (514)',
    'ชุบดำ (518)',
    'แพลทินั่ม (502)',
    'แชมเปญ (504)',
    'ชุบชาเข้ม (510)',
    'อบขาว (8911)',
    'ขาวซาฮาร่า (8919)',
    'อบดำ (8816)',
    'อบดำเงา (8815)',
    'ดำซาฮาร่า (8819)',
    'เทาเงา (8802)',
    'อบเทา (8859)',
    'เทาซาฮาร่า (8820)',
    'ซาตินซาฮาร่า (8849)',
    'ทรายซาฮาร่า (8515)',
    'อบน้ำตาล (8823)',
    'น้ำตาลซาฮาร่า (8825)',
    'สีชา',
    'ลายไม้ (15656 / 15659)',
    'ลายไม้สักน้ำตาล (15656)',
    'ลายไม้วอลนัท (15659)',
    'ลายไม้มูจิ (15622)',
    'ลายไม้ Sandy Chiffon (23005)',
    'ลายไม้ Bracing Tea (23007)',
    'ลายไม้ Rose Coral (59010)',
    'ลายไม้ Noble Antique (59011)',
    'พ่นขาว คอตตอน ไวท์',
    'พ่นดำ ซุปเปอร์แบล็ค',
    'พ่นเทา แชมเปญเกรย์ (สีใหม่)',
    'พ่นเมทัลลิค (สีเดิม) / กาแล็คซี่ (สีใหม่)',
    'ลายไม้ สักทอง / โอ๊ค / เดนมาร์ค',
  ];

  static const List<String> fallbackDefaultColors = [
    'ตัวดิบ MILL',
    'ชุบขาว',
    'อบขาว (8911)',
    'อบดำ (8816)',
    'เทาซาฮาร่า (8820)',
    'ทรายซาฮาร่า (8515)',
    'ลายไม้ (15656 / 15659)',
  ];

  static const List<String> fallbackDefaultThicknesses = [
    '1.2 มม.',
    '1.5 มม.',
    '1.8 มม.',
    '2.0 มม.',
  ];

  static const List<({String key, String label, String subtitle})>
      dealerDiscountBrands = [
    (
      key: 'ALUMET',
      label: 'ALUMET',
      subtitle: 'Smart X / NEX / ICONIQ / Folding',
    ),
    (
      key: 'ORM',
      label: 'ORM',
      subtitle: 'Asian Trop / Pano Suit / Folding',
    ),
    (
      key: 'MARKET',
      label: 'MARKET',
      subtitle: 'ชุดตลาดมาตรฐาน',
    ),
    (
      key: 'ALUFRAME',
      label: 'ALUFRAME',
      subtitle: 'อลูเฟรม / Modern Prime / SEN',
    ),
    (
      key: 'SCHIMMER',
      label: 'SCHIMMER',
      subtitle: 'SMS HOMELIFE 200 / 240 / 250 / 260',
    ),
    (
      key: 'SMART_PLUS',
      label: 'SMART PLUS',
      subtitle: 'Semi Euro / Euro 45° & 90°',
    ),
    (
      key: 'FUJI',
      label: 'FUJI',
      subtitle: 'Fuji Eurotech / Folding',
    ),
    (
      key: 'UAI',
      label: 'UAI',
      subtitle: 'Super Frame / UAI-0024 / UAI-0025',
    ),
  ];

  /// Active dealer profile discount map (Brand UPPERCASE -> % off factory list price).
  /// Loaded from `ShopSelectionDefaults.brandProfileDiscounts` on startup & sync.
  static Map<String, double> activeBrandProfileDiscounts =
      const <String, double>{};

  static int get activeDiscountsSignature {
    if (activeBrandProfileDiscounts.isEmpty) return 0;
    int h = activeBrandProfileDiscounts.length;
    for (final e in activeBrandProfileDiscounts.entries) {
      h = 0x1fffffff & (h * 31 + Object.hash(e.key, e.value));
    }
    return h;
  }

  static List<OrmPriceSku>? _cachedProfileCatalogRef;
  static int _cachedProfileCatalogLen = -1;
  static OrmPriceSku? _cachedProfileFirstSku;
  static OrmPriceSku? _cachedProfileLastSku;
  static int _cachedProfileOverridesSig = -1;
  static _ProfileCatalogIndex? _cachedProfileIndex;

  static final Map<
      String,
      ({
        List<MaterialRateItem> seedRef,
        int seedLen,
        MaterialRateItem? firstItem,
        MaterialRateItem? lastItem,
        int overridesSig,
        List<MaterialRateItem> mergedList,
      })> _materialRatesCache = {};

  static int _computeProfileOverridesSig(
    Map<String, CustomPriceOverride> overrides,
  ) {
    if (overrides.isEmpty) return 0;
    int h = overrides.length;
    for (final e in overrides.entries) {
      final v = e.value;
      h = 0x1fffffff &
          (h * 31 +
              Object.hash(
                e.key,
                v.brand,
                v.code,
                v.thickness,
                v.color,
                v.stockM,
                v.pricePerBar,
                v.inStock,
              ));
    }
    return h;
  }

  static int _computeMaterialOverridesSig(
    Map<String, CustomMaterialRateOverride> overrides,
    String category,
  ) {
    if (overrides.isEmpty) return 0;
    int h = 17;
    for (final e in overrides.entries) {
      final v = e.value;
      if (v.category != category) continue;
      h = 0x1fffffff &
          (h * 31 +
              Object.hash(
                e.key,
                v.rateKey,
                v.category,
                v.code,
                v.name,
                v.unit,
                v.price,
              ));
    }
    return h;
  }

  static _ProfileCatalogIndex _getProfileCatalogIndex(
    List<OrmPriceSku> catalog,
    Map<String, CustomPriceOverride> overrides,
  ) {
    final first = catalog.isNotEmpty ? catalog.first : null;
    final last = catalog.isNotEmpty ? catalog.last : null;
    final ovSig = _computeProfileOverridesSig(overrides);
    final hit = _cachedProfileIndex;
    if (hit != null &&
        identical(catalog, _cachedProfileCatalogRef) &&
        catalog.length == _cachedProfileCatalogLen &&
        identical(first, _cachedProfileFirstSku) &&
        identical(last, _cachedProfileLastSku) &&
        ovSig == _cachedProfileOverridesSig) {
      return hit;
    }

    final merged = _buildMergedProfileCatalog(catalog, overrides);
    final byBrandAndCode = <String, List<OrmPriceSku>>{};
    final byCodeAndBrand = <String, Map<String, List<OrmPriceSku>>>{};
    for (final s in merged.values) {
      if (!s.inStock) continue;
      final brandUp = s.brand.trim().toUpperCase();
      final codeUp = s.code.trim().toUpperCase();
      final key = '$brandUp|$codeUp';
      (byBrandAndCode[key] ??= <OrmPriceSku>[]).add(s);
      ((byCodeAndBrand[codeUp] ??= <String, List<OrmPriceSku>>{})[brandUp] ??=
              <OrmPriceSku>[])
          .add(s);
    }

    final built = _ProfileCatalogIndex(
      merged: UnmodifiableMapView<String, OrmPriceSku>(merged),
      inStockByBrandAndCode: byBrandAndCode,
      inStockByCodeAndBrand: byCodeAndBrand,
    );
    _cachedProfileCatalogRef = catalog;
    _cachedProfileCatalogLen = catalog.length;
    _cachedProfileFirstSku = first;
    _cachedProfileLastSku = last;
    _cachedProfileOverridesSig = ovSig;
    _cachedProfileIndex = built;
    return built;
  }

  static double round2(double v) {
    if (!v.isFinite) return 0.0;
    if (v.abs() > 9e13) return v.isNegative ? -9e13 : 9e13;
    final scaled = v * 100.0;
    if (!scaled.isFinite) return 0.0;
    final r = scaled.round() / 100.0;
    return r == 0 ? 0.0 : r;
  }

  static String formatDiscountPercent(double pct) {
    if ((pct - pct.roundToDouble()).abs() < 0.005) {
      return pct.round().toString();
    }
    final s = pct.toStringAsFixed(2);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  static String _fmtBahtCompact(double v) {
    final isInt = (v - v.roundToDouble()).abs() < 0.005;
    final fixed = isInt ? v.round().toString() : v.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  }

  /// Returns the dealer discount percentage (clamped 0..90%) for [brand].
  static double discountPercentForBrand(
    String brand, {
    Map<String, double>? discounts,
  }) {
    final map = discounts ?? activeBrandProfileDiscounts;
    if (map.isEmpty) return 0.0;
    final upper = brand.trim().toUpperCase();
    if (upper.isEmpty) return 0.0;
    double? raw = map[upper];
    if (raw == null) {
      for (final entry in map.entries) {
        if (entry.key.trim().toUpperCase() == upper) {
          raw = entry.value;
          break;
        }
      }
    }
    if (raw == null || raw.isNaN || raw.isInfinite) return 0.0;
    return round2(raw.clamp(0.0, 90.0));
  }

  /// Computes net per-bar aluminum profile price after dealer discount.
  /// CRITICAL RULE: Never double-discount manual net overrides (`sku.customPrice != null`).
  static double applyProfileDiscount(
    OrmPriceSku sku, {
    Map<String, double>? discounts,
  }) {
    if (sku.customPrice != null) return sku.customPrice!;
    final pct = discountPercentForBrand(sku.brand, discounts: discounts);
    if (pct <= 0) return sku.factoryPrice;
    return round2(sku.factoryPrice * (1.0 - pct / 100.0));
  }

  static SellingPriceBreakdown computeSellingBreakdown({
    required double materialCost,
    double openingAreaSqM = 0.0,
    LaborCostMode laborMode = LaborCostMode.perSqM,
    double laborRate = 0.0,
    double profitPercent = 20.0,
    ProfitBaseMode profitBaseMode = ProfitBaseMode.materialOnly,
  }) {
    final safeMat = (!materialCost.isFinite || materialCost < 0) ? 0.0 : materialCost;
    final safeArea = (!openingAreaSqM.isFinite || openingAreaSqM < 0) ? 0.0 : openingAreaSqM;
    final safeLaborRate = (!laborRate.isFinite || laborRate < 0) ? 0.0 : laborRate;
    final safeProfitPct =
        profitPercent.isFinite ? profitPercent.clamp(0.0, 200.0).toDouble() : 0.0;

    final double effectiveLaborRate;
    final double laborCost;
    switch (laborMode) {
      case LaborCostMode.perSqM:
        effectiveLaborRate = safeLaborRate;
        laborCost = round2(safeArea * effectiveLaborRate);
        break;
      case LaborCostMode.flatBaht:
        effectiveLaborRate = safeLaborRate;
        laborCost = round2(effectiveLaborRate);
        break;
      case LaborCostMode.percentOfMaterial:
        effectiveLaborRate = safeLaborRate.clamp(0.0, 200.0);
        laborCost = round2(safeMat * (effectiveLaborRate / 100.0));
        break;
    }

    final profitBase = profitBaseMode == ProfitBaseMode.materialAndLabor
        ? (safeMat + laborCost)
        : safeMat;
    final profitAmount = round2(profitBase * (safeProfitPct / 100.0));
    final suggestedSellingPrice = round2(safeMat + laborCost + profitAmount);

    return SellingPriceBreakdown(
      materialCost: round2(safeMat),
      openingAreaSqM: round2(safeArea),
      laborMode: laborMode,
      laborRate: effectiveLaborRate,
      laborCost: laborCost,
      profitPercent: safeProfitPct,
      profitBaseMode: profitBaseMode,
      profitAmount: profitAmount,
      suggestedSellingPrice: suggestedSellingPrice,
    );
  }

  /// Allocates a target selling total across project items proportionally by
  /// explicit [itemWeights] (e.g. per-model cost/selling breakdown) when
  /// provided and positive, otherwise falling back to opening area or unit
  /// count, returning per-unit selling prices aligned with [items].
  static List<double> allocateUnitSellingPrices({
    required List<({double areaSqM, int qty})> items,
    required double targetTotal,
    List<double>? itemWeights,
  }) {
    if (items.isEmpty) return const [];
    if (!targetTotal.isFinite || targetTotal <= 0) {
      return List<double>.filled(items.length, 0.0);
    }

    final useExplicitWeights = itemWeights != null &&
        itemWeights.length == items.length &&
        itemWeights.every((w) => w.isFinite && w > 0);
    final allHaveArea = items.every((e) => e.areaSqM.isFinite && e.areaSqM > 0);
    final weights = List<double>.generate(items.length, (i) {
      if (useExplicitWeights) return itemWeights[i];
      final e = items[i];
      return allHaveArea ? e.areaSqM : (e.qty > 0 ? e.qty.toDouble() : 1.0);
    });
    final totalWeight = weights.fold(0.0, (s, w) => s + w);
    if (!totalWeight.isFinite || totalWeight <= 0) {
      return List<double>.filled(items.length, 0.0);
    }

    final result = <double>[];
    double allocatedSum = 0.0;
    for (int i = 0; i < items.length; i++) {
      final qty = items[i].qty > 0 ? items[i].qty : 1;
      if (i == items.length - 1 && qty == 1) {
        final rem =
            round2((targetTotal - allocatedSum).clamp(0.0, double.infinity));
        result.add(rem);
        allocatedSum = round2(allocatedSum + rem);
      } else {
        final share = targetTotal * (weights[i] / totalWeight);
        final unitPrice = round2(share / qty);
        result.add(unitPrice);
        allocatedSum = round2(allocatedSum + (unitPrice * qty));
      }
    }
    return result;
  }

  /// Allocates selling prices per quotation line using each item's true
  /// allocated [materialCost], [areaSqM], and active labor/profit settings so
  /// different profile series (e.g. ICONIQ vs Smart X vs NEX 200) of the exact
  /// same opening size receive distinct, cost-accurate unit prices while
  /// summing to [targetTotal].
  static List<double> allocateQuotationLineUnitPrices({
    required List<({double materialCost, double areaSqM, int qty})> items,
    required LaborCostMode laborMode,
    required double laborRate,
    required double profitPercent,
    required ProfitBaseMode profitBaseMode,
    required double targetTotal,
  }) {
    if (items.isEmpty) return const [];
    if (!targetTotal.isFinite || targetTotal <= 0) {
      return List<double>.filled(items.length, 0.0);
    }

    final hasCostForAll = items.every((e) => e.materialCost.isFinite && e.materialCost > 0);
    if (!hasCostForAll) {
      return allocateUnitSellingPrices(
        items: items.map((e) => (areaSqM: e.areaSqM, qty: e.qty)).toList(),
        targetTotal: targetTotal,
      );
    }

    final safeLaborRate = (!laborRate.isFinite || laborRate < 0) ? 0.0 : laborRate;
    final safeProfitPct =
        profitPercent.isFinite ? profitPercent.clamp(0.0, 200.0).toDouble() : 0.0;
    final totalArea = items.fold<double>(
      0.0,
      (s, e) => s + (e.areaSqM.isFinite && e.areaSqM > 0 ? e.areaSqM : 0.0),
    );
    final totalMat = items.fold<double>(0.0, (s, e) => s + e.materialCost);

    final sellingWeights = <double>[];
    for (final it in items) {
      final safeItemArea = (it.areaSqM.isFinite && it.areaSqM > 0) ? it.areaSqM : 0.0;
      final double itemLabor;
      switch (laborMode) {
        case LaborCostMode.perSqM:
          itemLabor = safeItemArea * safeLaborRate;
          break;
        case LaborCostMode.percentOfMaterial:
          itemLabor = it.materialCost * (safeLaborRate.clamp(0.0, 200.0) / 100.0);
          break;
        case LaborCostMode.flatBaht:
          final ratio = totalArea > 0
              ? (safeItemArea / totalArea)
              : (totalMat > 0 ? (it.materialCost / totalMat) : (1.0 / items.length));
          itemLabor = safeLaborRate * ratio;
          break;
      }
      final profitBase = profitBaseMode == ProfitBaseMode.materialAndLabor
          ? (it.materialCost + itemLabor)
          : it.materialCost;
      final itemProfit = profitBase * (safeProfitPct / 100.0);
      sellingWeights.add(it.materialCost + itemLabor + itemProfit);
    }

    return allocateUnitSellingPrices(
      items: items.map((e) => (areaSqM: e.areaSqM, qty: e.qty)).toList(),
      targetTotal: targetTotal,
      itemWeights: sellingWeights,
    );
  }

  /// Resolves a catalog glass rate entry from `(glassType, glassThick)` or explicit `glassKey`.
  static MaterialRateItem? matchGlassRateFromSpec({
    String? explicitGlassKey,
    String? glassType,
    String? glassThick,
    required List<MaterialRateItem> mergedGlassRates,
  }) {
    if (mergedGlassRates.isEmpty) return null;
    final expKey = explicitGlassKey?.trim() ?? '';
    if (expKey.isNotEmpty) {
      for (final r in mergedGlassRates) {
        if (r.rateKey == expKey) return r;
      }
      if (expKey.toUpperCase().startsWith('GLASS|')) {
        final expPayload = expKey.substring(6).trim().toUpperCase();
        if (expPayload.isNotEmpty) {
          for (final r in mergedGlassRates) {
            if (r.code.trim().toUpperCase() == expPayload) return r;
          }
        }
      }
    }
    final gType = glassType?.trim() ?? '';
    final gThick = glassThick?.trim() ?? '';
    if (gType.isEmpty || gType == 'ไม่ระบุ' || gType == 'ตามรายการ') {
      if (gThick.isNotEmpty && gThick != 'ไม่ระบุ' && gThick != 'ตามรายการ') {
        for (final r in mergedGlassRates) {
          if (r.rateKey.contains('กระจกใส') && r.rateKey.contains(gThick)) {
            return r;
          }
        }
      }
      return null;
    }
    if (gType == 'ไม่รวมกระจก') return null;

    if (gThick.isNotEmpty && gThick != 'ไม่ระบุ' && gThick != 'ตามรายการ') {
      final thickCandidates = <String>[gThick];
      // Support laminated thickness aliases (e.g. 8 มม. <-> 4+4 มม., 12 มม. <-> 6+6 มม.)
      const lamAliases = <String, String>{
        '3+3 มม.': '6 มม.',
        '6 มม.': '3+3 มม.',
        '4+4 มม.': '8 มม.',
        '8 มม.': '4+4 มม.',
        '5+5 มม.': '10 มม.',
        '10 มม.': '5+5 มม.',
        '6+6 มม.': '12 มม.',
        '12 มม.': '6+6 มม.',
      };
      final alias = lamAliases[gThick];
      if (alias != null && gType.contains('ลามิเนต')) {
        thickCandidates.add(alias);
      }

      for (final tc in thickCandidates) {
        final exactKey = 'GLASS|$gType $tc';
        for (final r in mergedGlassRates) {
          if (r.rateKey == exactKey) return r;
        }
      }
      for (final tc in thickCandidates) {
        for (final r in mergedGlassRates) {
          if (r.rateKey.contains(gType) &&
              (r.rateKey.contains(tc) || r.name.contains(tc))) {
            return r;
          }
        }
      }
    }
    // Type-only match (e.g., กระจกลามิเนต -> first available laminated SKU)
    for (final r in mergedGlassRates) {
      if (r.rateKey.contains(gType) || r.name.contains(gType)) {
        return r;
      }
    }
    // Smart family fallback (e.g., กระจกเทมเปอร์เขียวตัดแสง -> กระจกเทมเปอร์ใส, กระจกเงา -> กระจกใส)
    String? familyToken;
    if (gType.contains('เทมเปอร์')) {
      familyToken = 'กระจกเทมเปอร์';
    } else if (gType.contains('ลามิเนต')) {
      familyToken = 'กระจกลามิเนต';
    } else if (gType.contains('เงา') || gType.contains('ฝ้า')) {
      familyToken = 'กระจกใส';
    }
    if (familyToken != null) {
      if (gThick.isNotEmpty && gThick != 'ไม่ระบุ' && gThick != 'ตามรายการ') {
        for (final r in mergedGlassRates) {
          if (r.rateKey.contains(familyToken) && r.rateKey.contains(gThick)) {
            return r;
          }
        }
      }
      for (final r in mergedGlassRates) {
        if (r.rateKey.contains(familyToken)) {
          return r;
        }
      }
    }
    return null;
  }

  /// Resolves a single [SavedProjectItem]'s effective aluminum & glass specs
  /// (falling back gracefully to project-level defaults only when the item has
  /// no saved spec of its own).
  static ResolvedItemMaterialSpec resolveItemMaterialSpec({
    required SavedProjectItem item,
    required String fallbackThickness,
    required String fallbackColor,
    required bool fallbackIncludeGlass,
    required String fallbackGlassKey,
    required double fallbackGlassRatePerSqM,
    required bool fallbackIncludeHardware,
    List<MaterialRateItem> mergedGlassRates = const [],
  }) {
    final opts = item.selectedOptions;
    String pickValid(List<String?> cands, String fb) {
      for (final c in cands) {
        final t = c?.trim() ?? '';
        if (t.isNotEmpty && t != 'ไม่ระบุ' && t != 'ตามรายการ') {
          return t;
        }
      }
      return fb;
    }

    final rawThickOpt = opts['thickness']?.trim() ?? '';
    final normThickOpt = rawThickOpt.isNotEmpty
        ? (rawThickOpt.endsWith('มม.') ? rawThickOpt : '$rawThickOpt มม.')
        : '';

    final effThick = pickValid(
      [opts['pricing_alu_thick'], opts['spec_alu_thick'], normThickOpt],
      fallbackThickness,
    );
    final effColor = pickValid(
      [opts['pricing_alu_color'], opts['spec_alu_color']],
      fallbackColor,
    );

    final specGlassType = opts['spec_glass_type']?.trim() ?? '';
    final specGlassThick = opts['spec_glass_thick']?.trim() ?? '';
    final rawIncGlass = opts['pricing_include_glass']?.trim() ?? '';
    bool effIncludeGlass = fallbackIncludeGlass;
    if (rawIncGlass == 'false' || specGlassType == 'ไม่รวมกระจก') {
      effIncludeGlass = false;
    } else if (rawIncGlass == 'true') {
      effIncludeGlass = true;
    }

    final matchedGlass = matchGlassRateFromSpec(
      explicitGlassKey: opts['pricing_glass_key'],
      glassType: specGlassType,
      glassThick: specGlassThick,
      mergedGlassRates: mergedGlassRates,
    );

    final effGlassKey = matchedGlass?.rateKey ??
        ((opts['pricing_glass_key']?.trim() ?? '').isNotEmpty
            ? opts['pricing_glass_key']!.trim()
            : fallbackGlassKey);
    final effGlassRate = matchedGlass?.effectivePrice ?? fallbackGlassRatePerSqM;
    final hasExplicitSpecType = specGlassType.isNotEmpty &&
        specGlassType != 'ไม่ระบุ' &&
        specGlassType != 'ตามรายการ' &&
        specGlassType != 'ไม่รวมกระจก';
    final hasExplicitSpecThick = specGlassThick.isNotEmpty &&
        specGlassThick != 'ไม่ระบุ' &&
        specGlassThick != 'ตามรายการ';
    final effGlassLabel = !effIncludeGlass
        ? 'ไม่รวมกระจก'
        : (hasExplicitSpecType && hasExplicitSpecThick
            ? '$specGlassType $specGlassThick'
            : (matchedGlass != null
                ? matchedGlass.rateKey.replaceFirst('GLASS|', '')
                : (effGlassKey.replaceFirst('GLASS|', '').isNotEmpty
                    ? effGlassKey.replaceFirst('GLASS|', '')
                    : 'กระจกใส 6 มม.')));

    final rawIncHw = opts['pricing_include_hw']?.trim() ?? '';
    final effIncludeHw = rawIncHw == 'false'
        ? false
        : (rawIncHw == 'true' ? true : fallbackIncludeHardware);

    return ResolvedItemMaterialSpec(
      thickness: effThick,
      color: effColor,
      includeGlass: effIncludeGlass,
      glassKey: effGlassKey,
      glassRatePerSqM: effGlassRate,
      glassLabel: effGlassLabel,
      includeHardware: effIncludeHw,
    );
  }

  /// Evaluates a multi-item project accurately, preserving each item's own
  /// selected aluminum `(thickness, color)` and glass rate when
  /// [useItemOwnMaterialSpecs] is true (default), while still allowing
  /// cross-item bar packing ONLY among cuts sharing the exact same
  /// `(brand, code, stockMm, thickness, color)`.
  static PricingSummary evaluateProject({
    required List<SavedProjectItem> items,
    required PricingMode mode,
    required double wastePercent,
    required String fallbackThickness,
    required String fallbackColor,
    required List<OrmPriceSku> ormCatalog,
    required Map<String, CustomPriceOverride> customOverrides,
    required bool includeGlass,
    required String fallbackGlassKey,
    required double fallbackGlassRatePerSqM,
    required bool includeHardware,
    List<MaterialRateItem> glassCatalog = const [],
    List<MaterialRateItem> hardwareCatalog = const [],
    Map<String, CustomMaterialRateOverride> materialOverrides = const {},
    bool useItemOwnMaterialSpecs = true,
    LaborCostMode laborMode = LaborCostMode.perSqM,
    double laborRate = 0.0,
    double profitPercent = 0.0,
    ProfitBaseMode profitBaseMode = ProfitBaseMode.materialOnly,
    Map<String, double>? brandProfileDiscounts,
  }) {
    final mergedGlass = _getCachedMergedMaterialRates(
      glassCatalog,
      materialOverrides,
      category: 'GLASS',
    );
    final packedGroups = BinPacker.packProjectItems(
      items,
      separateByItemMaterialSpec: useItemOwnMaterialSpecs,
      catalog: ormCatalog,
    );

    final perItemGlassEntries = <({
      EvaluatedGlassItem glass,
      double ratePerSqM,
      String glassLabel,
      double fallbackOpeningSqM,
    })>[];

    final mergedHardwareMap = <String, AggregatedHardwareItem>{};
    double totalOpeningArea = 0.0;
    double totalFallbackGlassArea = 0.0;

    for (final it in items) {
      final itemArea = it.totalOpeningAreaSqM;
      totalOpeningArea += itemArea;
      final spec = useItemOwnMaterialSpecs
          ? resolveItemMaterialSpec(
              item: it,
              fallbackThickness: fallbackThickness,
              fallbackColor: fallbackColor,
              fallbackIncludeGlass: includeGlass,
              fallbackGlassKey: fallbackGlassKey,
              fallbackGlassRatePerSqM: fallbackGlassRatePerSqM,
              fallbackIncludeHardware: includeHardware,
              mergedGlassRates: mergedGlass,
            )
          : ResolvedItemMaterialSpec(
              thickness: fallbackThickness,
              color: fallbackColor,
              includeGlass: includeGlass,
              glassKey: fallbackGlassKey,
              glassRatePerSqM: fallbackGlassRatePerSqM,
              glassLabel: fallbackGlassKey.replaceFirst('GLASS|', ''),
              includeHardware: includeHardware,
            );

      final itemGlasses = it.evaluatedSets.expand((s) => s.glasses).toList();
      if (includeGlass && spec.includeGlass) {
        final sitePanels = itemGlasses
            .where((g) => g.siteCut || (g.widthMm ?? 0) <= 0 || (g.heightMm ?? 0) <= 0)
            .fold<int>(0, (s, g) => s + g.totalPanels);
        final itemFallbackSqM = itemArea * 0.88;
        if (sitePanels > 0) totalFallbackGlassArea += itemFallbackSqM;
        for (final g in itemGlasses) {
          final isSite = g.siteCut || (g.widthMm ?? 0) <= 0 || (g.heightMm ?? 0) <= 0;
          perItemGlassEntries.add((
            glass: g,
            ratePerSqM: spec.glassRatePerSqM,
            glassLabel: spec.glassLabel,
            fallbackOpeningSqM: (isSite && sitePanels > 0)
                ? (itemFallbackSqM * (g.totalPanels / sitePanels))
                : 0.0,
          ));
        }
      }

      if (includeHardware && spec.includeHardware) {
        for (final h in it.hardware) {
          final key = '${h.code}|${h.name}|${h.unitOrNote}';
          final ex = mergedHardwareMap[key];
          if (ex == null) {
            mergedHardwareMap[key] = h;
          } else if (ex.decimalQty != null || h.decimalQty != null) {
            final exQty = ex.effectiveQty ?? 0.0;
            final hQty = h.effectiveQty ?? 0.0;
            mergedHardwareMap[key] = AggregatedHardwareItem(
              code: ex.code,
              name: ex.name,
              decimalQty: round2(exQty + hQty),
              unitOrNote: ex.unitOrNote,
            );
          } else if (ex.numericQty != null && h.numericQty != null) {
            mergedHardwareMap[key] = AggregatedHardwareItem(
              code: ex.code,
              name: ex.name,
              numericQty: ex.numericQty! + h.numericQty!,
              unitOrNote: ex.unitOrNote,
            );
          } else if (ex.numericQty == null && h.numericQty != null) {
            mergedHardwareMap[key] = h;
          }
        }
      }
    }

    return evaluate(
      barGroups: packedGroups,
      mode: mode,
      wastePercent: wastePercent,
      selectedThickness: fallbackThickness,
      selectedColor: fallbackColor,
      useGroupSpecs: useItemOwnMaterialSpecs,
      ormCatalog: ormCatalog,
      customOverrides: customOverrides,
      glasses: perItemGlassEntries.map((e) => e.glass).toList(),
      perItemGlassEntries: perItemGlassEntries,
      openingAreaSqM: totalOpeningArea,
      fallbackOpeningAreaSqM: totalFallbackGlassArea,
      hardware: mergedHardwareMap.values.toList(),
      includeGlass: includeGlass,
      selectedGlassKey: fallbackGlassKey,
      glassRatePerSqM: fallbackGlassRatePerSqM,
      includeHardware: includeHardware,
      hardwareCatalog: hardwareCatalog,
      materialOverrides: materialOverrides,
      laborMode: laborMode,
      laborRate: laborRate,
      profitPercent: profitPercent,
      profitBaseMode: profitBaseMode,
      brandProfileDiscounts: brandProfileDiscounts,
    );
  }

  /// Evaluates each [SavedProjectItem] individually using either its own saved
  /// material specs (when [useItemOwnMaterialSpecs] is true) or [projectSummary]
  /// global specs, reconciles bar-packing savings proportionally so allocated
  /// material sums match [projectSummary.totalCost], and computes accurate
  /// per-model labor, profit, and unit selling prices.
  static List<ProjectItemPricingBreakdown> evaluateProjectItems({
    required List<SavedProjectItem> items,
    required PricingSummary projectSummary,
    required List<OrmPriceSku> ormCatalog,
    required Map<String, CustomPriceOverride> customOverrides,
    List<MaterialRateItem> glassCatalog = const [],
    List<MaterialRateItem> hardwareCatalog = const [],
    Map<String, CustomMaterialRateOverride> materialOverrides = const {},
    bool useItemOwnMaterialSpecs = true,
    Map<String, double>? brandProfileDiscounts,
  }) {
    if (items.isEmpty) return const [];

    final mergedGlass = _getCachedMergedMaterialRates(
      glassCatalog,
      materialOverrides,
      category: 'GLASS',
    );

    final standaloneEvals = <({
      SavedProjectItem item,
      int qty,
      double areaSqM,
      double alu,
      double glass,
      double hw,
      double totalMat,
      String effThick,
      String effColor,
      String effGlassLabel,
    })>[];

    for (final it in items) {
      final spec = useItemOwnMaterialSpecs
          ? resolveItemMaterialSpec(
              item: it,
              fallbackThickness: projectSummary.selectedThickness,
              fallbackColor: projectSummary.selectedColor,
              fallbackIncludeGlass: projectSummary.includeGlass,
              fallbackGlassKey: projectSummary.selectedGlassKey,
              fallbackGlassRatePerSqM: projectSummary.glassRatePerSqM,
              fallbackIncludeHardware: projectSummary.includeHardware,
              mergedGlassRates: mergedGlass,
            )
          : ResolvedItemMaterialSpec(
              thickness: projectSummary.selectedThickness,
              color: projectSummary.selectedColor,
              includeGlass: projectSummary.includeGlass,
              glassKey: projectSummary.selectedGlassKey,
              glassRatePerSqM: projectSummary.glassRatePerSqM,
              glassLabel:
                  projectSummary.selectedGlassKey.replaceFirst('GLASS|', ''),
              includeHardware: projectSummary.includeHardware,
            );

      final itemGroups = BinPacker.packSingleCalculation(
        brandKey: it.priceBrandKey,
        sets: it.evaluatedSets,
        specThickness: spec.thickness,
        specColor: spec.color,
      );
      final itemGlasses =
          it.evaluatedSets.expand((s) => s.glasses).toList();
      final itemArea = it.totalOpeningAreaSqM;
      final effIncGlass = projectSummary.includeGlass && spec.includeGlass;
      final effIncHw = projectSummary.includeHardware && spec.includeHardware;

      final ev = evaluate(
        barGroups: itemGroups,
        mode: projectSummary.mode,
        wastePercent: projectSummary.wastePercent,
        selectedThickness: spec.thickness,
        selectedColor: spec.color,
        useGroupSpecs: useItemOwnMaterialSpecs,
        ormCatalog: ormCatalog,
        customOverrides: customOverrides,
        glasses: itemGlasses,
        openingAreaSqM: itemArea,
        fallbackOpeningAreaSqM: itemArea * 0.88,
        hardware: it.hardware,
        includeGlass: effIncGlass,
        selectedGlassKey: spec.glassKey,
        glassRatePerSqM: spec.glassRatePerSqM,
        includeHardware: effIncHw,
        hardwareCatalog: hardwareCatalog,
        materialOverrides: materialOverrides,
        laborMode: LaborCostMode.perSqM,
        laborRate: 0.0,
        profitPercent: 0.0,
        profitBaseMode: projectSummary.profitBaseMode,
        brandProfileDiscounts: brandProfileDiscounts,
      );

      standaloneEvals.add((
        item: it,
        qty: it.totalUnits > 0 ? it.totalUnits : 1,
        areaSqM: itemArea,
        alu: ev.aluminumCost,
        glass: effIncGlass ? ev.glassCost : 0.0,
        hw: effIncHw ? ev.hardwareCost : 0.0,
        totalMat: ev.totalCost,
        effThick: spec.thickness,
        effColor: spec.color,
        effGlassLabel: effIncGlass ? spec.glassLabel : 'ไม่รวมกระจก',
      ));
    }

    final sumStandaloneMat =
        standaloneEvals.fold<double>(0.0, (s, e) => s + e.totalMat);
    final totalArea =
        standaloneEvals.fold<double>(0.0, (s, e) => s + e.areaSqM);
    final totalUnitsAll =
        standaloneEvals.fold<int>(0, (s, e) => s + e.qty);

    // Reconcile per-item material cost so sum == projectSummary.totalCost
    final allocatedMats = <double>[];
    double matRunning = 0.0;
    for (int i = 0; i < standaloneEvals.length; i++) {
      final e = standaloneEvals[i];
      if (i == standaloneEvals.length - 1) {
        final rem = round2(
          (projectSummary.totalCost - matRunning).clamp(0.0, double.infinity),
        );
        allocatedMats.add(rem);
        matRunning = round2(matRunning + rem);
      } else {
        final double weight;
        if (sumStandaloneMat > 0) {
          weight = e.totalMat / sumStandaloneMat;
        } else if (totalArea > 0) {
          weight = e.areaSqM / totalArea;
        } else {
          weight = totalUnitsAll > 0
              ? (e.qty / totalUnitsAll)
              : (1.0 / standaloneEvals.length);
        }
        final share = round2(projectSummary.totalCost * weight);
        allocatedMats.add(share);
        matRunning = round2(matRunning + share);
      }
    }

    // Compute cost-weighted unit selling prices via unified allocator
    final unitPrices = allocateQuotationLineUnitPrices(
      items: List.generate(
        standaloneEvals.length,
        (i) => (
          materialCost: allocatedMats[i],
          areaSqM: standaloneEvals[i].areaSqM,
          qty: standaloneEvals[i].qty,
        ),
      ),
      laborMode: projectSummary.laborMode,
      laborRate: projectSummary.laborRate,
      profitPercent: projectSummary.profitPercent,
      profitBaseMode: projectSummary.profitBaseMode,
      targetTotal: projectSummary.suggestedSellingPrice,
    );

    final out = <ProjectItemPricingBreakdown>[];
    for (int i = 0; i < standaloneEvals.length; i++) {
      final e = standaloneEvals[i];
      final allocMat = allocatedMats[i];
      final double itemLabor;
      switch (projectSummary.laborMode) {
        case LaborCostMode.perSqM:
          itemLabor = round2(e.areaSqM * projectSummary.laborRate);
          break;
        case LaborCostMode.percentOfMaterial:
          itemLabor = round2(
            allocMat * (projectSummary.laborRate.clamp(0.0, 200.0) / 100.0),
          );
          break;
        case LaborCostMode.flatBaht:
          final ratio = totalArea > 0
              ? (e.areaSqM / totalArea)
              : (projectSummary.totalCost > 0
                  ? (allocMat / projectSummary.totalCost)
                  : (1.0 / standaloneEvals.length));
          itemLabor = round2(projectSummary.laborCost * ratio);
          break;
      }
      final profitBase =
          projectSummary.profitBaseMode == ProfitBaseMode.materialAndLabor
              ? (allocMat + itemLabor)
              : allocMat;
      final itemProfit =
          round2(profitBase * (projectSummary.profitPercent / 100.0));
      final uPrice = unitPrices[i];
      final lineTotal = round2(uPrice * e.qty);

      out.add(
        ProjectItemPricingBreakdown(
          item: e.item,
          totalUnits: e.qty,
          openingAreaSqM: round2(e.areaSqM),
          standaloneAluminumCost: e.alu,
          standaloneGlassCost: e.glass,
          standaloneHardwareCost: e.hw,
          standaloneMaterialCost: e.totalMat,
          allocatedMaterialCost: allocMat,
          laborCost: itemLabor,
          profitAmount: itemProfit,
          suggestedTotalPrice: lineTotal,
          unitSellingPrice: uPrice,
          effectiveThickness: e.effThick,
          effectiveColor: e.effColor,
          effectiveGlassLabel: e.effGlassLabel,
        ),
      );
    }
    return out;
  }

  /// Alias for [evaluateProjectItems] used by Cloud Sync & ERP Quotation import
  /// to produce per-opening allocated cost & selling breakdowns.
  static List<ProjectItemPricingBreakdown> evaluateProjectBreakdown({
    required List<SavedProjectItem> items,
    required PricingSummary projectSummary,
    required List<OrmPriceSku> ormCatalog,
    required Map<String, CustomPriceOverride> customOverrides,
    List<MaterialRateItem> glassCatalog = const [],
    List<MaterialRateItem> hardwareCatalog = const [],
    Map<String, CustomMaterialRateOverride> materialOverrides = const {},
    bool useItemOwnMaterialSpecs = true,
    Map<String, double>? brandProfileDiscounts,
  }) =>
      evaluateProjectItems(
        items: items,
        projectSummary: projectSummary,
        ormCatalog: ormCatalog,
        customOverrides: customOverrides,
        glassCatalog: glassCatalog,
        hardwareCatalog: hardwareCatalog,
        materialOverrides: materialOverrides,
        useItemOwnMaterialSpecs: useItemOwnMaterialSpecs,
        brandProfileDiscounts: brandProfileDiscounts,
      );

  static String colorFamily(String rawColor) {
    final c = rawColor.trim().toLowerCase();
    if (c.contains('mill') || c.contains('ตัวดิบ')) return 'mill';
    if (c.contains('ชุบขาว') || c.contains('e&a') || c.contains('(na)')) {
      return 'na';
    }
    if (c.contains('อบขาว') ||
        c.contains('ขาวซาฮาร่า') ||
        c.contains('8911') ||
        c.contains('8919') ||
        c.contains('คอตตอน') ||
        c.contains('ไวท์') ||
        c.contains('สีขาว')) {
      return 'white';
    }
    if (c.contains('อบดำ') ||
        c.contains('ชุบดำ') ||
        c.contains('ดำซาฮาร่า') ||
        c.contains('8816') ||
        c.contains('8815') ||
        c.contains('8819') ||
        c.contains('518') ||
        c.contains('แบล็ค') ||
        c == 'สีดำ') {
      return 'black';
    }
    if (c.contains('ลายไม้') ||
        c.contains('15656') ||
        c.contains('15659') ||
        c.contains('15622') ||
        c.contains('23005') ||
        c.contains('23007') ||
        c.contains('59010') ||
        c.contains('59011')) {
      return 'wood';
    }
    if (c.contains('เทาซาฮาร่า') ||
        c.contains('เทาเงา') ||
        c.contains('อบเทา') ||
        c.contains('ซาตินซาฮาร่า') ||
        c.contains('แพลทินั่ม') ||
        c.contains('แชมเปญ') ||
        c.contains('เมทัลลิค') ||
        c.contains('กาแล็คซี่') ||
        c.contains('8802') ||
        c.contains('8820') ||
        c.contains('8849') ||
        c.contains('8859') ||
        c.contains('502') ||
        c.contains('504')) {
      return 'grey_sahara';
    }
    if (c.contains('ทรายซาฮาร่า') ||
        c.contains('น้ำตาล') ||
        c.contains('สีชา') ||
        c.contains('ชุบชา') ||
        c.contains('8515') ||
        c.contains('8823') ||
        c.contains('8825') ||
        c.contains('510') ||
        c.contains('512') ||
        c.contains('514')) {
      return 'sand_bronze';
    }
    return 'other';
  }

  static List<String> expandCandidateCodes(String rawCode) {
    final clean = rawCode.trim();
    if (clean.isEmpty) return const [];
    final out = <String>[clean];

    if (clean.contains('/')) {
      for (final part in clean.split('/')) {
        final p = part.trim();
        if (p.isNotEmpty && !out.contains(p)) {
          out.add(p);
        }
      }
    }

    final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(clean);
    if (parenMatch != null) {
      final inner = parenMatch.group(1)!;
      for (final part in inner.split('/')) {
        final p = part.trim();
        if (p.isNotEmpty && !out.contains(p)) {
          out.add(p);
        }
      }
    }

    return out;
  }

  static double? _parseThickMm(String t) {
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(t);
    if (m == null) return null;
    return double.tryParse(m.group(1)!);
  }

  static const List<String> _crossBrandFallbackPriority = [
    'ALUMET',
    'MARKET',
    'ALUFRAME',
    'ORM',
    'SCHIMMER',
    'SMART_PLUS',
    'FUJI',
    'UAI',
  ];

  /// Resolves in-stock SKUs for `(targetBrandUpper, candCodeUpper)`.
  /// 1) Strictly returns exact `targetBrandUpper|candCodeUpper` when present.
  /// 2) When `targetBrandUpper` has NO catalog entries for `candCodeUpper`
  ///    (e.g. a `MARKET` or `VVP` formula that includes `ALUMET` profiles like
  ///    `iS-0101` / `SS-X206` / `SC-X101` / `010009`), automatically falls back
  ///    to the owning catalog brand for that code.
  static List<OrmPriceSku>? _resolveSkusForCode(
    _ProfileCatalogIndex idx,
    String targetBrandUpper,
    String candCodeUpper, {
    String? preferredColor,
  }) {
    final exact = idx.inStockByBrandAndCode['$targetBrandUpper|$candCodeUpper'];
    if (exact != null && exact.isNotEmpty) return exact;

    final byBrand = idx.inStockByCodeAndBrand[candCodeUpper];
    if (byBrand == null || byBrand.isEmpty) return null;
    if (byBrand.length == 1) return byBrand.values.first;

    final prefCol = preferredColor?.trim() ?? '';
    final prefFam = prefCol.isNotEmpty ? colorFamily(prefCol) : 'other';

    int brandRank(String b) {
      final i = _crossBrandFallbackPriority.indexOf(b);
      return i >= 0 ? i : 1000;
    }

    final brands = byBrand.keys.toList()
      ..sort((a, b) {
        final listA = byBrand[a]!;
        final listB = byBrand[b]!;
        final aCustom = listA.any((s) => s.customPrice != null) ? 1 : 0;
        final bCustom = listB.any((s) => s.customPrice != null) ? 1 : 0;
        if (aCustom != bCustom) return bCustom.compareTo(aCustom);

        if (prefCol.isNotEmpty) {
          final aExactCol = listA.any((s) => s.color == prefCol) ? 1 : 0;
          final bExactCol = listB.any((s) => s.color == prefCol) ? 1 : 0;
          if (aExactCol != bExactCol) return bExactCol.compareTo(aExactCol);
          if (prefFam != 'other') {
            final aFamCol =
                listA.any((s) => colorFamily(s.color) == prefFam) ? 1 : 0;
            final bFamCol =
                listB.any((s) => colorFamily(s.color) == prefFam) ? 1 : 0;
            if (aFamCol != bFamCol) return bFamCol.compareTo(aFamCol);
          }
        }

        final rCmp = brandRank(a).compareTo(brandRank(b));
        return rCmp != 0 ? rCmp : a.compareTo(b);
      });

    return byBrand[brands.first];
  }

  /// Resolves the canonical catalog brand owning [code] (preferring [preferredBrand]
  /// when present, otherwise falling back across brands in [catalog] + [overrides]).
  static String? resolveCatalogBrandForCode({
    required String code,
    String? preferredBrand,
    required List<OrmPriceSku> catalog,
    Map<String, CustomPriceOverride> overrides = const {},
  }) {
    final idx = _getProfileCatalogIndex(catalog, overrides);
    final prefUp = (preferredBrand ?? '').trim().toUpperCase();
    for (final cand in expandCandidateCodes(code)) {
      final skus = _resolveSkusForCode(idx, prefUp, cand.trim().toUpperCase());
      if (skus != null && skus.isNotEmpty) {
        return skus.first.brand;
      }
    }
    return null;
  }

  /// 4-Step Auto-Matcher (with automatic cross-brand code fallback when
  /// [brand] has no entry for [code] in catalog):
  /// 1. Exact `(brand, code, selectedThickness, selectedColor)`
  /// 2. Wildcard thickness `(brand, code, 'ไม่ระบุความหนา', selectedColor)`
  /// 3. Single-manufactured-thickness fallback `(brand, code, *, selectedColor)`
  /// 4. Closest-manufactured-thickness + compound code (`SS-X107 / SS-0120`) + cross-brand color family fallback
  static OrmPriceSku? matchSku({
    required String brand,
    required String code,
    required String selectedThickness,
    required String selectedColor,
    required List<OrmPriceSku> catalog,
    required Map<String, CustomPriceOverride> overrides,
  }) {
    if (selectedThickness.isEmpty || selectedColor.isEmpty) return null;
    final idx = _getProfileCatalogIndex(catalog, overrides);
    final candidateCodes = expandCandidateCodes(code);
    if (candidateCodes.isEmpty) return null;

    final targetBrand = brand.trim().toUpperCase();
    final targetFam = colorFamily(selectedColor);

    for (final candCode in candidateCodes) {
      final candCodeUpper = candCode.trim().toUpperCase();
      final brandCodeSkus = _resolveSkusForCode(
        idx,
        targetBrand,
        candCodeUpper,
        preferredColor: selectedColor,
      );
      if (brandCodeSkus == null || brandCodeSkus.isEmpty) continue;

      // Exact color match first; fallback to same color family for multi-brand projects;
      // and single-manufactured-finish fallback for anodized/mill-only roller tracks (e.g. ORM 804-03)
      var colorCandidates =
          brandCodeSkus.where((s) => s.color == selectedColor).toList();
      if (colorCandidates.isEmpty && targetFam != 'other') {
        colorCandidates = brandCodeSkus
            .where((s) => colorFamily(s.color) == targetFam)
            .toList();
      }
      if (colorCandidates.isEmpty) {
        final distinctColors = brandCodeSkus.map((s) => s.color).toSet();
        if (distinctColors.length == 1 ||
            distinctColors.every(
                (c) => colorFamily(c) == 'na' || colorFamily(c) == 'mill')) {
          colorCandidates = brandCodeSkus;
        }
      }
      if (colorCandidates.isEmpty) continue;

      // Step 1: Exact thickness
      for (final c in colorCandidates) {
        if (c.thickness == selectedThickness) return c;
      }

      // Step 2: Unspecified thickness ('ไม่ระบุความหนา')
      for (final c in colorCandidates) {
        if (c.thickness == 'ไม่ระบุความหนา') return c;
      }

      // Step 3: Single-manufactured-thickness fallback
      final distinctThick = colorCandidates.map((e) => e.thickness).toSet();
      if (distinctThick.length == 1) {
        return colorCandidates.first;
      }

      // Step 4: Closest numeric thickness fallback
      final targetMm = _parseThickMm(selectedThickness);
      if (targetMm != null) {
        OrmPriceSku? best;
        double bestDiff = double.infinity;
        for (final c in colorCandidates) {
          final cMm = _parseThickMm(c.thickness);
          if (cMm != null) {
            final diff = (cMm - targetMm).abs();
            if (diff < bestDiff) {
              bestDiff = diff;
              best = c;
            }
          }
        }
        if (best != null) return best;
      }

      return colorCandidates.first;
    }

    return null;
  }

  static String _normalizedSkuKey(
    String brand,
    String code,
    String thickness,
    String color,
  ) =>
      '${brand.trim().toUpperCase()}|${code.trim().toUpperCase()}|${thickness.trim()}|${color.trim()}';

  static Map<String, OrmPriceSku> mergeProfileCatalog(
    List<OrmPriceSku> catalog,
    Map<String, CustomPriceOverride> overrides,
  ) =>
      _getProfileCatalogIndex(catalog, overrides).merged;

  static Map<String, OrmPriceSku> _buildMergedProfileCatalog(
    List<OrmPriceSku> catalog,
    Map<String, CustomPriceOverride> overrides,
  ) {
    final merged = <String, OrmPriceSku>{};
    final ovByNormKey = <String, CustomPriceOverride>{};
    for (final ov in overrides.values) {
      ovByNormKey[_normalizedSkuKey(ov.brand, ov.code, ov.thickness, ov.color)] = ov;
    }
    final consumedNormKeys = <String>{};

    for (final s in catalog) {
      final normKey = _normalizedSkuKey(s.brand, s.code, s.thickness, s.color);
      final ov = overrides[s.skuKey] ?? ovByNormKey[normKey];
      if (ov != null) {
        consumedNormKeys.add(normKey);
      }
      merged[s.skuKey] = ov != null
          ? s.withOverride(
              ov.pricePerBar,
              stock: ov.inStock,
              stockM: ov.stockM,
            )
          : s;
    }
    for (final ov in overrides.values) {
      final normKey = _normalizedSkuKey(ov.brand, ov.code, ov.thickness, ov.color);
      if (!merged.containsKey(ov.skuKey) && !consumedNormKeys.contains(normKey)) {
        consumedNormKeys.add(normKey);
        merged[ov.skuKey] = OrmPriceSku(
          brand: ov.brand,
          code: ov.code,
          name: ov.name,
          thickness: ov.thickness,
          color: ov.color,
          stockM: (ov.stockM.isFinite && ov.stockM > 0) ? ov.stockM : 6.4,
          factoryPrice: ov.pricePerBar,
          customPrice: ov.pricePerBar,
          inStock: ov.inStock,
        );
      }
    }
    return merged;
  }

  static List<MaterialRateItem> mergeMaterialRates(
    List<MaterialRateItem> seedRates,
    Map<String, CustomMaterialRateOverride> overrides, {
    required String category,
  }) =>
      List<MaterialRateItem>.of(
        _getCachedMergedMaterialRates(
          seedRates,
          overrides,
          category: category,
        ),
      );

  static List<MaterialRateItem> _getCachedMergedMaterialRates(
    List<MaterialRateItem> seedRates,
    Map<String, CustomMaterialRateOverride> overrides, {
    required String category,
  }) {
    final first = seedRates.isNotEmpty ? seedRates.first : null;
    final last = seedRates.isNotEmpty ? seedRates.last : null;
    final ovSig = _computeMaterialOverridesSig(overrides, category);
    final hit = _materialRatesCache[category];
    if (hit != null &&
        identical(seedRates, hit.seedRef) &&
        seedRates.length == hit.seedLen &&
        identical(first, hit.firstItem) &&
        identical(last, hit.lastItem) &&
        ovSig == hit.overridesSig) {
      return hit.mergedList;
    }
    final built = List<MaterialRateItem>.unmodifiable(
      _buildMergedMaterialRates(seedRates, overrides, category: category),
    );
    _materialRatesCache[category] = (
      seedRef: seedRates,
      seedLen: seedRates.length,
      firstItem: first,
      lastItem: last,
      overridesSig: ovSig,
      mergedList: built,
    );
    return built;
  }

  static List<MaterialRateItem> _buildMergedMaterialRates(
    List<MaterialRateItem> seedRates,
    Map<String, CustomMaterialRateOverride> overrides, {
    required String category,
  }) {
    final map = <String, MaterialRateItem>{};
    final consumedOverrideKeys = <String>{};
    final seedRateKeys = seedRates
        .where((r) => r.category == category)
        .map((r) => r.rateKey)
        .toSet();

    // Index legacy/Web alias keys (`HARDWARE|<code>`, `HW|<code>`, non-exact `HW|<code>|<name>`,
    // `GLASS|<code>`) so cloud overrides update matching seed rows in-place instead of appending
    // duplicates that stay shadowed behind factory seed rows.
    final aliasByCode = <String, CustomMaterialRateOverride>{};
    final aliasByName = <String, CustomMaterialRateOverride>{};
    for (final ov in overrides.values) {
      if (ov.category != category) continue;
      final rk = ov.rateKey.trim();
      final rkUpper = rk.toUpperCase();
      final ovCodeUpper = ov.code.trim().toUpperCase();
      final ovNameLower = ov.name.trim().toLowerCase();

      if (category == 'HARDWARE') {
        final isLegacyHwAlias = rkUpper.startsWith('HARDWARE|') ||
            (rkUpper.startsWith('HW|') && rk.indexOf('|', 3) < 0);
        final isNonExactHwOverride = !seedRateKeys.contains(rk);
        if (isLegacyHwAlias || isNonExactHwOverride) {
          if (ovCodeUpper.isNotEmpty && ovCodeUpper != '09') {
            aliasByCode.putIfAbsent(ovCodeUpper, () => ov);
          }
          if (isLegacyHwAlias) {
            final pipeIdx = rk.indexOf('|');
            final keyPayload = pipeIdx >= 0 ? rk.substring(pipeIdx + 1).trim() : '';
            final payloadUpper = keyPayload.toUpperCase();
            final payloadLower = keyPayload.toLowerCase();
            if (payloadUpper.isNotEmpty && payloadUpper != '09') {
              aliasByCode.putIfAbsent(payloadUpper, () => ov);
            }
            if (ovCodeUpper.isEmpty && payloadLower.isNotEmpty) {
              aliasByName.putIfAbsent(payloadLower, () => ov);
            }
          }
          if (ovCodeUpper.isEmpty && ovNameLower.isNotEmpty) {
            aliasByName.putIfAbsent(ovNameLower, () => ov);
          }
        }
      } else if (category == 'GLASS') {
        if (rkUpper.startsWith('GLASS|')) {
          final keyPayload = rk.substring(6).trim();
          final payloadUpper = keyPayload.toUpperCase();
          if (ovCodeUpper.isNotEmpty) {
            aliasByCode.putIfAbsent(ovCodeUpper, () => ov);
          }
          if (payloadUpper.isNotEmpty) {
            aliasByCode.putIfAbsent(payloadUpper, () => ov);
          }
          if (ovNameLower.isNotEmpty) {
            aliasByName.putIfAbsent(ovNameLower, () => ov);
          }
        }
      }
    }

    for (final r in seedRates) {
      if (r.category != category) continue;
      final exactOv = overrides[r.rateKey];
      CustomMaterialRateOverride? matchedOv;
      final seedCodeUpper = r.code.trim().toUpperCase();
      final seedNameLower = r.name.trim().toLowerCase();

      if (exactOv != null && exactOv.category == category) {
        matchedOv = exactOv;
        consumedOverrideKeys.add(exactOv.rateKey);
        if (seedCodeUpper.isNotEmpty && aliasByCode.containsKey(seedCodeUpper)) {
          consumedOverrideKeys.add(aliasByCode[seedCodeUpper]!.rateKey);
        }
      } else {
        CustomMaterialRateOverride? aliasOv;
        if (seedCodeUpper.isNotEmpty) {
          aliasOv = aliasByCode[seedCodeUpper];
        }
        aliasOv ??= aliasByName[seedNameLower];
        if (aliasOv != null) {
          matchedOv = aliasOv;
          consumedOverrideKeys.add(aliasOv.rateKey);
        }
      }

      map[r.rateKey] = matchedOv != null ? r.withOverride(matchedOv.price) : r;
    }

    for (final ov in overrides.values) {
      if (ov.category == category &&
          !map.containsKey(ov.rateKey) &&
          !consumedOverrideKeys.contains(ov.rateKey)) {
        final upCode = ov.code.trim().toUpperCase();
        String inferredBrand = '';
        if (category == 'HARDWARE') {
          if (upCode.startsWith('AKL-') ||
              upCode.startsWith('ACF-') ||
              upCode.startsWith('AAL-') ||
              upCode.startsWith('AHD-') ||
              upCode.startsWith('ATP-') ||
              upCode.startsWith('ASP-') ||
              upCode.startsWith('AGU-') ||
              upCode.startsWith('ADC-')) {
            inferredBrand = 'ALUMET';
          } else if (upCode.startsWith('VVP') ||
              upCode.startsWith('FC ') ||
              upCode.startsWith('FT ') ||
              upCode.startsWith('OC ') ||
              upCode.startsWith('SW ') ||
              upCode.startsWith('GC-') ||
              upCode.startsWith('SB ') ||
              upCode.startsWith('FL ') ||
              upCode.startsWith('AT ')) {
            inferredBrand = 'VVP';
          } else if (upCode.startsWith('RP-') ||
              upCode.startsWith('RPS-') ||
              upCode.startsWith('BL-') ||
              upCode.startsWith('SS-')) {
            inferredBrand = 'RP';
          } else if (upCode.startsWith('MKT-')) {
            inferredBrand = 'MARKET';
          }
        }
        map[ov.rateKey] = MaterialRateItem(
          rateKey: ov.rateKey,
          category: ov.category,
          code: ov.code,
          name: ov.name,
          unit: ov.unit,
          factoryPrice: ov.price,
          customPrice: ov.price,
          brand: inferredBrand,
        );
      }
    }
    return map.values.toList();
  }

  /// Resolves the effective glass rate per sq.m. for [fallbackGlassKey] from
  /// [glassCatalog] merged with [materialOverrides], instead of defaulting to 0.
  static double resolveFallbackGlassRate({
    required String fallbackGlassKey,
    required List<MaterialRateItem> glassCatalog,
    required Map<String, CustomMaterialRateOverride> materialOverrides,
  }) {
    final mergedGlass = _getCachedMergedMaterialRates(
      glassCatalog,
      materialOverrides,
      category: 'GLASS',
    );
    if (mergedGlass.isEmpty) return 0.0;
    final matched = matchGlassRateFromSpec(
      explicitGlassKey: fallbackGlassKey,
      mergedGlassRates: mergedGlass,
    );
    return matched?.effectivePrice ?? mergedGlass.first.effectivePrice;
  }

  static final Expando<_HardwareRateIndex> _hwRateIndexExpando =
      Expando<_HardwareRateIndex>('hwRateIndex');

  static _HardwareRateIndex _getHardwareRateIndex(
    List<MaterialRateItem> mergedHwRates,
  ) {
    final first = mergedHwRates.isNotEmpty ? mergedHwRates.first : null;
    final last = mergedHwRates.isNotEmpty ? mergedHwRates.last : null;
    final cached = _hwRateIndexExpando[mergedHwRates];
    if (cached != null &&
        cached.sourceLen == mergedHwRates.length &&
        identical(cached.firstItem, first) &&
        identical(cached.lastItem, last)) {
      return cached;
    }

    final byExactRateKey = <String, MaterialRateItem>{};
    final byUpperRateKey = <String, MaterialRateItem>{};
    final byUpperCode = <String, MaterialRateItem>{};
    final byLowerName = <String, MaterialRateItem>{};

    for (final r in mergedHwRates) {
      byExactRateKey.putIfAbsent(r.rateKey, () => r);
      final rkUpper = r.rateKey.trim().toUpperCase();
      if (rkUpper.isNotEmpty) {
        byUpperRateKey.putIfAbsent(rkUpper, () => r);
      }
      final codeUpper = r.code.trim().toUpperCase();
      if (codeUpper.isNotEmpty) {
        byUpperCode.putIfAbsent(codeUpper, () => r);
      }
      final nameLower = r.name.trim().toLowerCase();
      if (nameLower.isNotEmpty) {
        byLowerName.putIfAbsent(nameLower, () => r);
      }
    }

    final built = _HardwareRateIndex(
      sourceLen: mergedHwRates.length,
      firstItem: first,
      lastItem: last,
      byExactRateKey: byExactRateKey,
      byUpperRateKey: byUpperRateKey,
      byUpperCode: byUpperCode,
      byLowerName: byLowerName,
    );
    _hwRateIndexExpando[mergedHwRates] = built;
    return built;
  }

  static MaterialRateItem? matchHardwareRate({
    required AggregatedHardwareItem hw,
    required List<MaterialRateItem> mergedHwRates,
  }) {
    if (mergedHwRates.isEmpty) return null;
    final idx = _getHardwareRateIndex(mergedHwRates);
    final cleanCode = hw.code.trim();
    final cleanName = hw.name.trim();
    final exactKey = cleanCode.isNotEmpty
        ? 'HW|$cleanCode|$cleanName'
        : 'HW||$cleanName';

    final exactHit = idx.byExactRateKey[exactKey];
    if (exactHit != null) return exactHit;

    if (cleanCode.isNotEmpty) {
      final cleanCodeUpper = cleanCode.toUpperCase();
      final legacyHit = idx.byUpperRateKey['HARDWARE|$cleanCodeUpper'] ??
          idx.byUpperRateKey['HW|$cleanCodeUpper'];
      if (legacyHit != null) return legacyHit;

      final codeHit = idx.byUpperCode[cleanCodeUpper];
      if (codeHit != null) return codeHit;
    }

    return idx.byLowerName[cleanName.toLowerCase()];
  }

  /// Computes available thickness and color choices WITHOUT locking out dropdowns
  /// when some profile codes are awaiting user prices.
  static PricingCatalogAvailability computeAvailability({
    required List<ProfileBarGroup> barGroups,
    required List<OrmPriceSku> ormCatalog,
    required Map<String, CustomPriceOverride> customOverrides,
    String? preferredColor,
  }) {
    if (barGroups.isEmpty) {
      return const PricingCatalogAvailability(
        isComplete: true,
        availableThicknesses: fallbackDefaultThicknesses,
        availableColors: fallbackDefaultColors,
      );
    }

    final idx = _getProfileCatalogIndex(ormCatalog, customOverrides);
    final colorSet = <String>{};
    final colorCoverage = <String, int>{};

    for (final grp in barGroups) {
      final grpBrandUpper = grp.brand.trim().toUpperCase();
      final candCodes =
          expandCandidateCodes(grp.code).map((c) => c.trim().toUpperCase()).toSet();
      final grpColors = <String>{};
      for (final candUpper in candCodes) {
        final skus = _resolveSkusForCode(
          idx,
          grpBrandUpper,
          candUpper,
          preferredColor: preferredColor,
        );
        if (skus == null) continue;
        for (final s in skus) {
          grpColors.add(s.color);
          colorSet.add(s.color);
        }
      }
      for (final c in grpColors) {
        colorCoverage[c] = (colorCoverage[c] ?? 0) + 1;
      }
    }

    if (colorSet.isEmpty) {
      return const PricingCatalogAvailability(
        isComplete: false,
        availableThicknesses: fallbackDefaultThicknesses,
        availableColors: fallbackDefaultColors,
      );
    }

    final orderedColors = colorSet.toList()
      ..sort((a, b) {
        final covCmp = (colorCoverage[b] ?? 0).compareTo(colorCoverage[a] ?? 0);
        if (covCmp != 0) return covCmp;
        final ia = standardColors.indexOf(a);
        final ib = standardColors.indexOf(b);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });

    final activeColor =
        (preferredColor != null && orderedColors.contains(preferredColor))
            ? preferredColor
            : (orderedColors.contains('ตัวดิบ MILL')
                ? 'ตัวดิบ MILL'
                : orderedColors.first);
    final activeFam = colorFamily(activeColor);

    final candidateThicknesses = <String>{};
    for (final grp in barGroups) {
      final grpBrandUpper = grp.brand.trim().toUpperCase();
      final candCodes =
          expandCandidateCodes(grp.code).map((c) => c.trim().toUpperCase()).toSet();
      for (final candUpper in candCodes) {
        final skus = _resolveSkusForCode(
          idx,
          grpBrandUpper,
          candUpper,
          preferredColor: activeColor,
        );
        if (skus == null) continue;
        for (final s in skus) {
          if (s.color == activeColor ||
              (activeFam != 'other' && colorFamily(s.color) == activeFam)) {
            candidateThicknesses.add(s.thickness);
          }
        }
      }
    }

    final orderedThicknesses = <String>[
      ...standardThicknesses.where(candidateThicknesses.contains),
      ...candidateThicknesses.where((t) => !standardThicknesses.contains(t)),
    ];

    final finalThicknesses = orderedThicknesses.isNotEmpty
        ? orderedThicknesses
        : fallbackDefaultThicknesses;

    final sampleThick = finalThicknesses.contains('1.2 มม.')
        ? '1.2 มม.'
        : finalThicknesses.first;
    final allMatched = barGroups.every(
      (grp) =>
          matchSku(
            brand: grp.brand,
            code: grp.code,
            selectedThickness: sampleThick,
            selectedColor: activeColor,
            catalog: ormCatalog,
            overrides: customOverrides,
          ) !=
          null,
    );

    return PricingCatalogAvailability(
      isComplete: allMatched,
      availableThicknesses: finalThicknesses,
      availableColors: orderedColors,
    );
  }

  static PricingSummary evaluate({
    required List<ProfileBarGroup> barGroups,
    required PricingMode mode,
    required double wastePercent,
    required String selectedThickness,
    required String selectedColor,
    bool useGroupSpecs = true,
    required List<OrmPriceSku> ormCatalog,
    required Map<String, CustomPriceOverride> customOverrides,
    List<EvaluatedGlassItem> glasses = const [],
    List<({
      EvaluatedGlassItem glass,
      double ratePerSqM,
      String glassLabel,
      double fallbackOpeningSqM,
    })>? perItemGlassEntries,
    double fallbackOpeningAreaSqM = 0.0,
    double? openingAreaSqM,
    List<AggregatedHardwareItem> hardware = const [],
    bool includeGlass = false,
    String selectedGlassKey = '',
    double glassRatePerSqM = 0.0,
    bool includeHardware = false,
    List<MaterialRateItem> hardwareCatalog = const [],
    Map<String, CustomMaterialRateOverride> materialOverrides = const {},
    LaborCostMode laborMode = LaborCostMode.perSqM,
    double laborRate = 0.0,
    double profitPercent = 0.0,
    ProfitBaseMode profitBaseMode = ProfitBaseMode.materialOnly,
    Map<String, double>? brandProfileDiscounts,
  }) {
    final safeWastePct =
        wastePercent.isFinite ? wastePercent.clamp(0.0, 200.0).toDouble() : 0.0;
    final lines = <ProfileCostLine>[];
    final effectiveColors = <String>{};
    final effectiveSpecThicks = <String>{};
    int matched = 0;
    double aluSum = 0.0;

    for (final grp in barGroups) {
      final effThick = (useGroupSpecs &&
              grp.specThickness != null &&
              grp.specThickness!.trim().isNotEmpty)
          ? grp.specThickness!.trim()
          : selectedThickness;
      final effColor = (useGroupSpecs &&
              grp.specColor != null &&
              grp.specColor!.trim().isNotEmpty)
          ? grp.specColor!.trim()
          : selectedColor;
      if (effColor.trim().isNotEmpty) effectiveColors.add(effColor.trim());
      if (effThick.trim().isNotEmpty) effectiveSpecThicks.add(effThick.trim());
      final sku = matchSku(
        brand: grp.brand,
        code: grp.code,
        selectedThickness: effThick,
        selectedColor: effColor,
        catalog: ormCatalog,
        overrides: customOverrides,
      );

      if (sku == null) {
        lines.add(
          ProfileCostLine(
            group: grp,
            matchNote: 'รอตั้งราคา (${grp.brand} · ${grp.code}) — แตะเพื่อใส่ราคา',
            effectiveThickness: effThick,
            effectiveColor: effColor,
          ),
        );
        continue;
      }

      final discountPct = sku.customPrice != null
          ? 0.0
          : discountPercentForBrand(
              sku.brand,
              discounts: brandProfileDiscounts,
            );
      final barPrice = applyProfileDiscount(
        sku,
        discounts: brandProfileDiscounts,
      );
      final stockM = (sku.stockM.isFinite && sku.stockM > 0)
          ? sku.stockM
          : (grp.stockLengthMm > 0 ? grp.stockLengthMm / 1000.0 : 6.4);
      double cost;
      if (mode == PricingMode.actualLength) {
        if (grp.exactCutSumMm > 0) {
          final usedM = grp.exactCutSumMm / 1000.0;
          final exactCost = round2(
              (usedM / stockM) * barPrice * (1.0 + safeWastePct / 100.0));
          final estCost = grp.estimatedBars > 0
              ? round2(grp.estimatedBars * barPrice)
              : 0.0;
          cost = round2(exactCost + estCost);
        } else {
          // Site-measured profile with estimated bars
          cost = round2(grp.totalBars * barPrice);
        }
      } else {
        cost = round2(grp.totalBars * barPrice * (1.0 + safeWastePct / 100.0));
      }

      matched++;
      aluSum = round2(aluSum + cost);

      final isCrossBrand =
          sku.brand.trim().toUpperCase() != grp.brand.trim().toUpperCase();
      final brandHint = isCrossBrand ? '${sku.brand} · ' : '';
      final codeHint = sku.code.trim().toUpperCase() != grp.code.trim().toUpperCase()
          ? '${sku.code} · '
          : '';
      final priceOrigin = sku.customPrice != null
          ? ' · ราคาแก้เอง'
          : (sku.isEstimated ? ' · ราคาประมาณการ' : '');
      final discountNote = (discountPct > 0 && sku.customPrice == null)
          ? ' · ลด ${formatDiscountPercent(discountPct)}% จาก ฿${_fmtBahtCompact(sku.factoryPrice)}'
          : '';

      lines.add(
        ProfileCostLine(
          group: grp,
          matchedSku: sku,
          matchNote:
              '$brandHint$codeHint${sku.thickness} · ${sku.color}$priceOrigin$discountNote',
          unitPricePerBar: barPrice,
          lineCost: cost,
          effectiveThickness: effThick,
          effectiveColor: effColor,
          appliedDiscountPercent: discountPct,
        ),
      );
    }

    // Evaluate Glass Cost Lines (supports per-item distinct glass specs!)
    final glassLines = <GlassCostLine>[];
    double glassAreaSum = 0.0;
    double glassSum = 0.0;

    if (perItemGlassEntries != null) {
      for (final entry in perItemGlassEntries) {
        final g = entry.glass;
        final rate = entry.ratePerSqM;
        final labelTag = entry.glassLabel.trim().isNotEmpty
            ? ' · ${entry.glassLabel.trim()}'
            : '';
        final w = g.widthMm ?? 0.0;
        final h = g.heightMm ?? 0.0;
        if (g.siteCut || !w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
          if (entry.fallbackOpeningSqM > 0) {
            final estSqM = entry.fallbackOpeningSqM;
            final cost = round2(estSqM * rate);
            glassAreaSum = round2(glassAreaSum + estSqM);
            glassSum = round2(glassSum + cost);
            glassLines.add(
              GlassCostLine(
                item: g,
                areaSqM: round2(estSqM),
                ratePerSqM: rate,
                lineCost: cost,
                note:
                    'ประมาณการ ~${estSqM.toStringAsFixed(2)} ตร.ม. (${g.totalPanels} แผ่น · วัดตัดหน้างาน)$labelTag',
              ),
            );
          } else {
            glassLines.add(
              GlassCostLine(
                item: g,
                areaSqM: 0.0,
                ratePerSqM: rate,
                lineCost: null,
                note: 'วัดตัดหน้างาน (${g.totalPanels} แผ่น)$labelTag',
              ),
            );
          }
        } else {
          final singleSqM = (w * h) / 1000000.0;
          final totalSqM = singleSqM * g.totalPanels;
          final cost = round2(totalSqM * rate);
          glassAreaSum = round2(glassAreaSum + totalSqM);
          glassSum = round2(glassSum + cost);
          glassLines.add(
            GlassCostLine(
              item: g,
              areaSqM: round2(totalSqM),
              ratePerSqM: rate,
              lineCost: cost,
              note:
                  '${w.round()} × ${h.round()} มม. × ${g.totalPanels} แผ่น (${totalSqM.toStringAsFixed(2)} ตร.ม.)$labelTag',
            ),
          );
        }
      }
    } else {
      final siteCutItems = glasses
          .where((g) {
            final gw = g.widthMm ?? 0.0;
            final gh = g.heightMm ?? 0.0;
            return g.siteCut || !gw.isFinite || !gh.isFinite || gw <= 0 || gh <= 0;
          })
          .toList();
      final totalSitePanels =
          siteCutItems.fold<int>(0, (s, g) => s + g.totalPanels);

      for (final g in glasses) {
        final w = g.widthMm ?? 0.0;
        final h = g.heightMm ?? 0.0;
        if (g.siteCut || !w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
          if (fallbackOpeningAreaSqM > 0 && totalSitePanels > 0) {
            final estSqM =
                fallbackOpeningAreaSqM * (g.totalPanels / totalSitePanels);
            final cost = round2(estSqM * glassRatePerSqM);
            glassAreaSum = round2(glassAreaSum + estSqM);
            glassSum = round2(glassSum + cost);
            glassLines.add(
              GlassCostLine(
                item: g,
                areaSqM: round2(estSqM),
                ratePerSqM: glassRatePerSqM,
                lineCost: cost,
                note:
                    'ประมาณการจากช่องเปิด ~${estSqM.toStringAsFixed(2)} ตร.ม. (${g.totalPanels} แผ่น · วัดตัดหน้างาน)',
              ),
            );
          } else {
            glassLines.add(
              GlassCostLine(
                item: g,
                areaSqM: 0.0,
                ratePerSqM: glassRatePerSqM,
                lineCost: null,
                note: 'วัดตัดหน้างาน (${g.totalPanels} แผ่น)',
              ),
            );
          }
        } else {
          final singleSqM = (w * h) / 1000000.0;
          final totalSqM = singleSqM * g.totalPanels;
          final cost = round2(totalSqM * glassRatePerSqM);
          glassAreaSum = round2(glassAreaSum + totalSqM);
          glassSum = round2(glassSum + cost);
          glassLines.add(
            GlassCostLine(
              item: g,
              areaSqM: round2(totalSqM),
              ratePerSqM: glassRatePerSqM,
              lineCost: cost,
              note:
                  '${w.round()} × ${h.round()} มม. × ${g.totalPanels} แผ่น (${totalSqM.toStringAsFixed(2)} ตร.ม.)',
            ),
          );
        }
      }
    }

    // Evaluate Hardware Cost Lines
    final mergedHw = _getCachedMergedMaterialRates(
      hardwareCatalog,
      materialOverrides,
      category: 'HARDWARE',
    );
    final hwLines = <HardwareCostLine>[];
    double hwSum = 0.0;
    for (final h in hardware) {
      final rate = matchHardwareRate(hw: h, mergedHwRates: mergedHw);
      final qty = h.effectiveQty;
      if (qty == null || qty <= 0) {
        hwLines.add(
          HardwareCostLine(
            item: h,
            matchedRate: rate,
            unitPrice: rate?.effectivePrice,
            lineCost: null,
            note: '${h.displayQty} (ตามหน้างาน)',
          ),
        );
      } else if (rate == null) {
        hwLines.add(
          HardwareCostLine(
            item: h,
            note: '${h.displayQty} · แตะเพื่อตั้งราคาต่อหน่วย',
          ),
        );
      } else {
        final uPrice = rate.effectivePrice;
        final cost = round2(qty * uPrice);
        hwSum = round2(hwSum + cost);
        final tag = rate.customPrice != null
            ? ' · ราคาแก้เอง'
            : (rate.isEstimated ? ' · ราคาประมาณการ' : '');
        hwLines.add(
          HardwareCostLine(
            item: h,
            matchedRate: rate,
            unitPrice: uPrice,
            lineCost: cost,
            note: '${h.displayQty} × ฿${uPrice.toStringAsFixed(2)}/${rate.unit}$tag',
          ),
        );
      }
    }

    final grandTotal = round2(
      aluSum +
          (includeGlass ? glassSum : 0.0) +
          (includeHardware ? hwSum : 0.0),
    );
    final effectiveOpeningSqM = openingAreaSqM ??
        (fallbackOpeningAreaSqM > 0 ? round2(fallbackOpeningAreaSqM / 0.88) : 0.0);
    final selling = computeSellingBreakdown(
      materialCost: grandTotal,
      openingAreaSqM: effectiveOpeningSqM,
      laborMode: laborMode,
      laborRate: laborRate,
      profitPercent: profitPercent,
      profitBaseMode: profitBaseMode,
    );

    final resolvedSelectedThickness =
        (useGroupSpecs && effectiveSpecThicks.length == 1)
            ? effectiveSpecThicks.first
            : selectedThickness;
    final resolvedSelectedColor =
        (useGroupSpecs && effectiveColors.length == 1)
            ? effectiveColors.first
            : selectedColor;

    return PricingSummary(
      mode: mode,
      wastePercent: safeWastePct,
      selectedThickness: resolvedSelectedThickness,
      selectedColor: resolvedSelectedColor,
      lines: lines,
      matchedCount: matched,
      totalCount: barGroups.length,
      aluminumCost: aluSum,
      includeGlass: includeGlass,
      selectedGlassKey: selectedGlassKey,
      glassRatePerSqM: glassRatePerSqM,
      glassLines: glassLines,
      totalGlassAreaSqM: glassAreaSum,
      glassCost: glassSum,
      includeHardware: includeHardware,
      hardwareLines: hwLines,
      hardwareCost: hwSum,
      totalCost: grandTotal,
      openingAreaSqM: selling.openingAreaSqM,
      laborMode: selling.laborMode,
      laborRate: selling.laborRate,
      laborCost: selling.laborCost,
      profitPercent: selling.profitPercent,
      profitBaseMode: selling.profitBaseMode,
      profitAmount: selling.profitAmount,
      suggestedSellingPrice: selling.suggestedSellingPrice,
    );
  }

  /// Picks the closest sensible color from [availableColors] when
  /// [preferredColor] is absent, matching by [colorFamily] first (e.g.
  /// `ลายไม้วอลนัท (15659)` -> `ลายไม้สักน้ำตาล (15656)`, `สีขาวอบ` -> `พ่นขาว คอตตอน ไวท์`)
  /// before falling back to dark/painted defaults.
  static String pickBestAvailableColor(
    List<String> availableColors, {
    String? preferredColor,
  }) {
    final pref = (preferredColor ?? '').trim();
    if (availableColors.isEmpty) {
      return pref.isNotEmpty ? pref : 'อบดำ (8816)';
    }
    if (pref.isNotEmpty && availableColors.contains(pref)) {
      return pref;
    }
    if (pref.isNotEmpty) {
      final fam = colorFamily(pref);
      if (fam != 'other') {
        for (final c in availableColors) {
          if (colorFamily(c) == fam) return c;
        }
      }
    }
    if (availableColors.contains('อบดำ (8816)')) return 'อบดำ (8816)';
    if (availableColors.contains('พ่นดำ ซุปเปอร์แบล็ค')) {
      return 'พ่นดำ ซุปเปอร์แบล็ค';
    }
    final painted = availableColors.where(
      (c) => !c.contains('MILL') && !c.contains('ตัวดิบ'),
    );
    return painted.isNotEmpty ? painted.first : availableColors.first;
  }

  /// Picks the closest sensible thickness from [availableThicknesses] when
  /// [preferredThickness] is absent (e.g. preferring `1.5 มม.` instead of
  /// downgrading to a `1.0 มม.` glazing bead when `1.2 มม.` is unavailable).
  static String pickBestAvailableThickness(
    List<String> availableThicknesses, {
    String? preferredThickness,
  }) {
    final pref = (preferredThickness ?? '').trim();
    if (availableThicknesses.isEmpty) {
      return pref.isNotEmpty ? pref : '1.2 มม.';
    }
    if (pref.isNotEmpty && availableThicknesses.contains(pref)) {
      return pref;
    }
    final targetMm = _parseThicknessMm(pref);
    if (targetMm != null) {
      String? bestUp;
      double bestUpMm = double.infinity;
      String? bestAny;
      double bestDiff = double.infinity;
      for (final t in availableThicknesses) {
        final mm = _parseThicknessMm(t);
        if (mm == null) continue;
        if (mm >= targetMm - 1e-6 && mm < bestUpMm) {
          bestUpMm = mm;
          bestUp = t;
        }
        final diff = (mm - targetMm).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          bestAny = t;
        }
      }
      if (bestUp != null) return bestUp;
      if (bestAny != null) return bestAny;
    }
    if (availableThicknesses.contains('1.2 มม.')) return '1.2 มม.';
    if (availableThicknesses.contains('1.5 มม.')) return '1.5 มม.';
    return availableThicknesses.first;
  }

  static double? _parseThicknessMm(String raw) {
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  static String _fmtThicknessMm(double v) {
    if ((v - v.roundToDouble()).abs() < 1e-6) {
      return v.toStringAsFixed(1);
    }
    final s = v.toStringAsFixed(2);
    return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
  }

  /// Returns the effective color used to price [line] (never dropping fallback
  /// groups), falling back to [summary.selectedColor].
  static String effectiveLineColor(
    ProfileCostLine line,
    PricingSummary summary,
  ) {
    final lc = (line.effectiveColor ?? '').trim();
    if (lc.isNotEmpty) return lc;
    final gc = (line.group.specColor ?? '').trim();
    if (gc.isNotEmpty) return gc;
    return summary.selectedColor.trim();
  }

  /// Builds an accurate color & thickness banner summary from [summary] for
  /// both Project PDF Section 4 and Single Cut PDF.
  static PricingSpecBannerSummary summarizeSpecBanner(PricingSummary summary) {
    final distinctColors = <String>[];
    final colorSet = <String>{};
    final matchedThickSet = <String>{};
    final specThickSet = <String>{};

    for (final l in summary.lines) {
      final c = effectiveLineColor(l, summary);
      if (c.isNotEmpty && colorSet.add(c)) {
        distinctColors.add(c);
      }
      final mt = (l.matchedSku?.thickness ?? '').trim();
      if (mt.isNotEmpty) {
        matchedThickSet.add(mt);
      }
      final st = (l.effectiveThickness ?? l.group.specThickness ?? '').trim();
      if (st.isNotEmpty) {
        specThickSet.add(st);
      }
    }

    final hasMultipleColors = distinctColors.length > 1;
    final String colorLabel;
    if (distinctColors.isEmpty) {
      colorLabel = summary.selectedColor.trim().isEmpty
          ? 'ตามรายการ'
          : summary.selectedColor.trim();
    } else if (distinctColors.length == 1) {
      colorLabel = distinctColors.first;
    } else if (distinctColors.length <= 3) {
      colorLabel = 'แยกตามรายการ (${distinctColors.join(', ')})';
    } else {
      colorLabel = 'แยกตามสีแต่ละรายการ (${distinctColors.length} สี)';
    }

    final String thicknessLabel;
    if (matchedThickSet.length == 1) {
      thicknessLabel = matchedThickSet.first;
    } else if (matchedThickSet.length > 1) {
      final mmVals = matchedThickSet
          .map(_parseThicknessMm)
          .whereType<double>()
          .toList()
        ..sort();
      if (mmVals.length >= 2 && (mmVals.last - mmVals.first).abs() > 1e-6) {
        thicknessLabel =
            'ตามหน้าตัดจริง (${_fmtThicknessMm(mmVals.first)}–${_fmtThicknessMm(mmVals.last)} มม.)';
      } else {
        thicknessLabel = 'ตามหน้าตัดจริง';
      }
    } else if (specThickSet.length == 1) {
      thicknessLabel = specThickSet.first;
    } else if (specThickSet.length > 1) {
      thicknessLabel = 'แยกตามรายการ';
    } else {
      thicknessLabel = summary.selectedThickness.trim().isEmpty
          ? 'ตามรายการ'
          : summary.selectedThickness.trim();
    }

    return PricingSpecBannerSummary(
      colorLabel: colorLabel,
      thicknessLabel: thicknessLabel,
      distinctColors: distinctColors,
      hasMultipleColors: hasMultipleColors,
    );
  }
}
