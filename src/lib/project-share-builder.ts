/**
 * src/lib/project-share-builder.ts
 * Normalizes & builds A4 `เอกสารโครงการ Toolkit` data for `/share/project/[id]`:
 * - Supports instant high-fidelity `shareSnapshot` published directly from the Android APK
 *   (preserving exact bin-packed bars, colors, thicknesses, cross-brand profile codes, and optional pricing).
 * - Automatically falls back to computing Section 1–4 (including 1D FFD bin packing, glass cuts,
 *   and consolidated hardware BOM) directly from `ErpSyncProject.itemsJson` when shared from Web ERP.
 * - Hydrates profile CAD cross-section images, hardware product photos (DB custom + catalog), and pattern diagrams.
 * - Strictly strips all cost/price fields unless `allowPrices === true`.
 */

import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  normalizeWebImageUrl,
  resolveWebPatternImage,
} from "@/lib/pattern-image-map";
import {
  inferBrandForWebProfileCode,
  resolveWebHardwareImage,
  resolveWebProfileImage,
  sanitizeStudioCustomImageUrl,
} from "@/lib/studio-asset-map";

export interface ProjectShareSections {
  includeSummary: boolean;
  includeCutList: boolean;
  includeBarOpt: boolean;
  includeBom: boolean;
  includePrices: boolean;
  includeMaterialImages: boolean;
}

export interface ProjectShareSummaryItem {
  tag: string;
  title: string;
  subtitle: string;
  sizeSummary: string;
  totalUnits: number;
  areaSqM: number;
  patternImageUrl: string;
}

export interface ProjectShareCutRow {
  section: string;
  brand: string;
  code: string;
  name: string;
  lengthLabel: string;
  qty: number;
  angle: string;
  stockMm: number;
  imageUrl: string;
}

export interface ProjectShareGlassRow {
  tag: string;
  name: string;
  sizeText: string;
  totalPanels: number;
  areaSqM?: number | null;
  ratePerSqM?: number | null;
  lineCost?: number | null;
}

export interface ProjectShareCutSet {
  setIndex: number;
  widthMm: number;
  heightMm: number;
  qty: number;
  cuts: ProjectShareCutRow[];
  glasses: ProjectShareGlassRow[];
}

export interface ProjectShareCutItem {
  tag: string;
  title: string;
  subtitle: string;
  patternImageUrl: string;
  sets: ProjectShareCutSet[];
}

export interface ProjectShareBarCutSegment {
  lengthMm: number;
  label: string;
  tag: string;
}

export interface ProjectShareBarVisual {
  barIndex: number;
  usedMm: number;
  remnantMm: number;
  segments: ProjectShareBarCutSegment[];
}

export interface ProjectShareAluminumGroup {
  brand: string;
  code: string;
  partLabel: string;
  stockLengthMm: number;
  totalBars: number;
  exactCutSumMm: number;
  imageUrl: string;
  unitPricePerBar?: number | null;
  lineCost?: number | null;
  bars: ProjectShareBarVisual[];
}

export interface ProjectShareHardwareRow {
  code: string;
  name: string;
  displayQty: string;
  colorHint?: string;
  imageUrl: string;
  unitPrice?: number | null;
  lineCost?: number | null;
}

export interface ProjectSharePricingTotals {
  mode: string;
  specBanner: string;
  aluminumCost: number;
  glassCost: number;
  hardwareCost: number;
  totalCost: number;
  totalGlassAreaSqM: number;
  includeGlass: boolean;
  includeHardware: boolean;
}

export interface ProjectShareDocData {
  projectId: string;
  projectName: string;
  note: string;
  customerName: string;
  customerPhone: string;
  customerAddress: string;
  updatedAtIso: string;
  totalOpenings: number;
  totalUnits: number;
  totalBars: number;
  totalGlassPanels: number;
  totalHardwareTypes: number;
  defaultSections: ProjectShareSections;
  summaryItems: ProjectShareSummaryItem[];
  cutItems: ProjectShareCutItem[];
  aluminumGroups: ProjectShareAluminumGroup[];
  glassRows: ProjectShareGlassRow[];
  hardwareRows: ProjectShareHardwareRow[];
  excludedGlassTags: string[];
  excludedHwTags: string[];
  pricingTotals: ProjectSharePricingTotals | null;
}

export interface InventoryImageLookup {
  bySkuUpper: Map<string, string>;
  byNameNorm: Map<string, string>;
}

const KERF_MM = 5;

function isRecord(v: unknown): v is Record<string, unknown> {
  return Boolean(v) && typeof v === "object" && !Array.isArray(v);
}

function parseJsonSafe(raw: unknown): unknown {
  if (typeof raw !== "string") return raw;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  try {
    return JSON.parse(trimmed);
  } catch {
    return null;
  }
}

function formatMm(v: number): string {
  if (!Number.isFinite(v)) return "0";
  const rounded = Math.round(v * 10) / 10;
  return Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
}

function normalizeHwNameKey(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ")
    .replace(/[()[\]{}.,/\\\-–—]/g, "")
    .replace(/\s+/g, "");
}

function lookupHardwareImage(
  code: string,
  name: string,
  rawImageUrl: unknown,
  inventoryLookup?: InventoryImageLookup
): string {
  const explicit = sanitizeStudioCustomImageUrl(
    typeof rawImageUrl === "string" ? rawImageUrl : ""
  );
  if (explicit) return explicit;

  const cleanCode = code.trim().toUpperCase();
  const strippedCode = cleanCode.replace(
    /-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$/i,
    ""
  );
  if (inventoryLookup) {
    const bySku =
      (cleanCode && inventoryLookup.bySkuUpper.get(cleanCode)) ||
      (strippedCode && inventoryLookup.bySkuUpper.get(strippedCode)) ||
      "";
    if (bySku) return sanitizeStudioCustomImageUrl(bySku) || bySku;

    const byName = inventoryLookup.byNameNorm.get(normalizeHwNameKey(name)) || "";
    if (byName) return sanitizeStudioCustomImageUrl(byName) || byName;
  }

  return resolveWebHardwareImage(code, name);
}

function lookupProfileImage(
  code: string,
  brandKey: string,
  rawImageUrl: unknown
): string {
  const explicit = sanitizeStudioCustomImageUrl(
    typeof rawImageUrl === "string" ? rawImageUrl : ""
  );
  if (explicit) return explicit;
  return resolveWebProfileImage(code, brandKey);
}

function lookupPatternImage(patternId: string, rawImageUrl: unknown): string {
  const explicit = sanitizeStudioCustomImageUrl(
    typeof rawImageUrl === "string" ? rawImageUrl : ""
  );
  if (explicit) return explicit;
  const normalized = normalizeWebImageUrl(
    typeof rawImageUrl === "string" ? rawImageUrl : ""
  );
  if (normalized) return normalized;
  return resolveWebPatternImage(patternId);
}

/**
 * Strips all financial fields from an incoming APK `shareSnapshot` payload
 * before saving to Postgres when `allowPrices === false` (STAFF or unpriced link).
 */
export function sanitizeShareSnapshotForStorage(
  rawSnapshot: unknown,
  allowPrices: boolean
): Record<string, unknown> | null {
  if (!isRecord(rawSnapshot)) return null;
  const out: Record<string, unknown> = {
    version: 1,
    generatedAt:
      typeof rawSnapshot.generatedAt === "string"
        ? rawSnapshot.generatedAt
        : new Date().toISOString(),
  };

  if (isRecord(rawSnapshot.options)) {
    out.options = {
      includeSummary: rawSnapshot.options.includeSummary !== false,
      includeCutList: rawSnapshot.options.includeCutList !== false,
      includeBarOpt: rawSnapshot.options.includeBarOpt !== false,
      includeBom: rawSnapshot.options.includeBom !== false,
      includePrices: allowPrices && Boolean(rawSnapshot.options.includePrices),
      includeMaterialImages: rawSnapshot.options.includeMaterialImages !== false,
    };
  }

  if (Array.isArray(rawSnapshot.aluminumGroups)) {
    out.aluminumGroups = rawSnapshot.aluminumGroups
      .filter(isRecord)
      .slice(0, 300)
      .map((g) => {
        const clean: Record<string, unknown> = {
          brand: String(g.brand ?? "").trim(),
          code: String(g.code ?? "").trim(),
          partLabel: String(g.partLabel ?? g.combinedNames ?? "").trim(),
          stockLengthMm: Math.max(
            1000,
            Math.round(parseFiniteNumber(g.stockLengthMm, 6000))
          ),
          totalBars: Math.max(0, Math.round(parseFiniteNumber(g.totalBars, 0))),
          exactCutSumMm: round2(
            Math.max(0, parseFiniteNumber(g.exactCutSumMm, 0))
          ),
          imageUrl: sanitizeStudioCustomImageUrl(
            typeof g.imageUrl === "string" ? g.imageUrl : ""
          ),
          bars: Array.isArray(g.bars)
            ? g.bars
                .filter(isRecord)
                .slice(0, 120)
                .map((b, bi) => ({
                  barIndex: Math.round(parseFiniteNumber(b.barIndex, bi + 1)),
                  usedMm: round2(Math.max(0, parseFiniteNumber(b.usedMm, 0))),
                  remnantMm: round2(
                    Math.max(0, parseFiniteNumber(b.remnantMm, 0))
                  ),
                  segments: Array.isArray(b.segments)
                    ? b.segments
                        .filter(isRecord)
                        .slice(0, 80)
                        .map((seg) => ({
                          lengthMm: round2(
                            Math.max(0, parseFiniteNumber(seg.lengthMm, 0))
                          ),
                          label: String(seg.label ?? "").trim(),
                          tag: String(seg.tag ?? "").trim(),
                        }))
                    : [],
                }))
            : [],
        };
        if (allowPrices) {
          if (g.unitPricePerBar !== undefined && g.unitPricePerBar !== null) {
            clean.unitPricePerBar = round2(
              parseFiniteNumber(g.unitPricePerBar, 0)
            );
          }
          if (g.lineCost !== undefined && g.lineCost !== null) {
            clean.lineCost = round2(parseFiniteNumber(g.lineCost, 0));
          }
        }
        return clean;
      });
  }

  if (Array.isArray(rawSnapshot.glassRows)) {
    out.glassRows = rawSnapshot.glassRows
      .filter(isRecord)
      .slice(0, 400)
      .map((g) => {
        const clean: Record<string, unknown> = {
          tag: String(g.tag ?? "").trim(),
          name: String(g.name ?? "").trim(),
          sizeText: String(g.sizeText ?? "").trim(),
          totalPanels: Math.max(
            0,
            Math.round(parseFiniteNumber(g.totalPanels, 0))
          ),
        };
        if (allowPrices) {
          if (g.areaSqM !== undefined && g.areaSqM !== null) {
            clean.areaSqM = round2(parseFiniteNumber(g.areaSqM, 0));
          }
          if (g.ratePerSqM !== undefined && g.ratePerSqM !== null) {
            clean.ratePerSqM = round2(parseFiniteNumber(g.ratePerSqM, 0));
          }
          if (g.lineCost !== undefined && g.lineCost !== null) {
            clean.lineCost = round2(parseFiniteNumber(g.lineCost, 0));
          }
        }
        return clean;
      });
  }

  if (Array.isArray(rawSnapshot.hardwareRows)) {
    out.hardwareRows = rawSnapshot.hardwareRows
      .filter(isRecord)
      .slice(0, 400)
      .map((h) => {
        const clean: Record<string, unknown> = {
          code: String(h.code ?? "").trim(),
          name: String(h.name ?? "").trim(),
          displayQty: String(h.displayQty ?? "").trim(),
          colorHint: String(h.colorHint ?? "").trim(),
          imageUrl: sanitizeStudioCustomImageUrl(
            typeof h.imageUrl === "string" ? h.imageUrl : ""
          ),
        };
        if (allowPrices) {
          if (h.unitPrice !== undefined && h.unitPrice !== null) {
            clean.unitPrice = round2(parseFiniteNumber(h.unitPrice, 0));
          }
          if (h.lineCost !== undefined && h.lineCost !== null) {
            clean.lineCost = round2(parseFiniteNumber(h.lineCost, 0));
          }
        }
        return clean;
      });
  }

  if (Array.isArray(rawSnapshot.excludedGlassTags)) {
    out.excludedGlassTags = rawSnapshot.excludedGlassTags
      .map((t) => String(t ?? "").trim())
      .filter(Boolean)
      .slice(0, 100);
  }
  if (Array.isArray(rawSnapshot.excludedHwTags)) {
    out.excludedHwTags = rawSnapshot.excludedHwTags
      .map((t) => String(t ?? "").trim())
      .filter(Boolean)
      .slice(0, 100);
  }

  if (allowPrices && isRecord(rawSnapshot.pricingTotals)) {
    const pt = rawSnapshot.pricingTotals;
    out.pricingTotals = {
      mode: String(pt.mode ?? "actualLength"),
      specBanner: String(pt.specBanner ?? "").trim(),
      aluminumCost: round2(parseFiniteNumber(pt.aluminumCost, 0)),
      glassCost: round2(parseFiniteNumber(pt.glassCost, 0)),
      hardwareCost: round2(parseFiniteNumber(pt.hardwareCost, 0)),
      totalCost: round2(parseFiniteNumber(pt.totalCost, 0)),
      totalGlassAreaSqM: round2(parseFiniteNumber(pt.totalGlassAreaSqM, 0)),
      includeGlass: pt.includeGlass !== false,
      includeHardware: pt.includeHardware !== false,
    };
  }

  return out;
}

interface RawPieceForPack {
  lengthMm: number;
  label: string;
  tag: string;
}

function packPiecesFfd(
  pieces: RawPieceForPack[],
  stockLengthMm: number
): ProjectShareBarVisual[] {
  const stock = Math.max(1000, stockLengthMm);
  const sorted = [...pieces].sort((a, b) => b.lengthMm - a.lengthMm);
  const bins: Array<{ usedMm: number; segments: ProjectShareBarCutSegment[] }> =
    [];

  for (const piece of sorted) {
    if (piece.lengthMm <= 0) continue;
    let placed = false;
    for (const bin of bins) {
      const kerf = bin.segments.length > 0 ? KERF_MM : 0;
      if (bin.usedMm + kerf + piece.lengthMm <= stock + 0.001) {
        bin.usedMm = round2(bin.usedMm + kerf + piece.lengthMm);
        bin.segments.push({
          lengthMm: round2(piece.lengthMm),
          label: piece.label,
          tag: piece.tag,
        });
        placed = true;
        break;
      }
    }
    if (!placed) {
      bins.push({
        usedMm: round2(piece.lengthMm),
        segments: [
          {
            lengthMm: round2(piece.lengthMm),
            label: piece.label,
            tag: piece.tag,
          },
        ],
      });
    }
  }

  return bins.map((b, i) => ({
    barIndex: i + 1,
    usedMm: b.usedMm,
    remnantMm: round2(Math.max(0, stock - b.usedMm)),
    segments: b.segments,
  }));
}

function extractItemMaterialSpec(opts: Record<string, unknown>): {
  color: string;
  thickness: string;
  glassSpec: string;
  excludeGlass: boolean;
  excludeHw: boolean;
} {
  let color = "";
  let thickness = "";
  let glassType = "";
  let glassThick = "";
  for (const [k, rawV] of Object.entries(opts)) {
    const lk = k.toLowerCase();
    const v = String(rawV ?? "").trim();
    if (!v || v === "ไม่ระบุ") continue;
    if (!color && (lk.includes("color") || lk.includes("finish"))) {
      color = v;
    } else if (
      !thickness &&
      (lk.includes("thick") || lk.includes("profile_thick")) &&
      !lk.includes("glass")
    ) {
      thickness = v;
    } else if (lk === "glass_type" || lk === "glasstype") {
      glassType = v;
    } else if (lk === "glass_thickness" || lk === "glassthickness") {
      glassThick = v;
    }
  }
  const excludeGlass =
    glassType === "ไม่รวมกระจก" ||
    String(opts.pricing_include_glass ?? "").trim() === "false";
  const excludeHw = String(opts.pricing_include_hw ?? "").trim() === "false";
  const glassSpec =
    !excludeGlass && glassType && glassType !== "ไม่ระบุ"
      ? glassThick && glassThick !== "ไม่ระบุ"
        ? `${glassType} ${glassThick}`
        : glassType
      : "";
  return { color, thickness, glassSpec, excludeGlass, excludeHw };
}

export function buildProjectShareDocumentData(params: {
  project: {
    id: string;
    name: string;
    note: string;
    customerName: string;
    customerPhone: string;
    customerAddress: string;
    itemsJson: string;
    costSummaryJson: string;
    materialCost: number;
    glassCost: number;
    hardwareCost: number;
    updatedAt: Date;
  };
  allowPrices: boolean;
  queryPhotos?: string | null;
  querySections?: string | null;
  inventoryLookup?: InventoryImageLookup;
}): ProjectShareDocData {
  const { project, allowPrices, queryPhotos, querySections, inventoryLookup } =
    params;

  const rawCostSummary = parseJsonSafe(project.costSummaryJson);
  const costSummaryObj = isRecord(rawCostSummary) ? rawCostSummary : {};
  const snapshot = isRecord(costSummaryObj.shareSnapshot)
    ? costSummaryObj.shareSnapshot
    : null;
  const snapOpts = isRecord(snapshot?.options) ? snapshot!.options : null;

  // Parse raw itemsJson
  const rawItemsParsed = parseJsonSafe(project.itemsJson);
  const rawItems = Array.isArray(rawItemsParsed)
    ? rawItemsParsed.filter(isRecord)
    : [];

  const summaryItems: ProjectShareSummaryItem[] = [];
  const cutItems: ProjectShareCutItem[] = [];

  // Fallback accumulators (used when snapshot lacks pre-packed BOM)
  const packBuckets = new Map<
    string,
    {
      brand: string;
      code: string;
      names: Set<string>;
      color: string;
      thickness: string;
      stockLengthMm: number;
      pieces: RawPieceForPack[];
      siteEstimatedMm: number;
      exactCutSumMm: number;
    }
  >();
  const fallbackGlassRows: ProjectShareGlassRow[] = [];
  const fallbackExcludedGlassTags: string[] = [];
  const fallbackExcludedHwTags: string[] = [];
  const fallbackHwMap = new Map<
    string,
    {
      code: string;
      name: string;
      qty: number;
      hasNumeric: boolean;
      unitOrNote: string;
      colorHint: string;
    }
  >();

  let totalUnits = 0;

  for (let idx = 0; idx < rawItems.length; idx++) {
    const item = rawItems[idx];
    const fullItem = isRecord(item.fullItem) ? item.fullItem : null;

    const refCode = String(
      item.refCode ?? fullItem?.ref_code ?? ""
    ).trim();
    const tag = refCode || `#${idx + 1}`;
    const brandTitle = String(
      item.brandTitle ?? fullItem?.brand_title ?? ""
    ).trim();
    const priceBrandKey = String(
      item.priceBrandKey ?? fullItem?.price_brand_key ?? brandTitle
    ).trim();
    const systemTitle = String(
      item.systemTitle ?? fullItem?.system_title ?? ""
    ).trim();
    const patternId = String(
      item.patternId ?? fullItem?.pattern_id ?? ""
    ).trim();
    const patternTitle = String(
      item.patternTitle ?? fullItem?.pattern_title ?? ""
    ).trim();
    const installLocation = String(
      item.installLocation ?? fullItem?.install_location ?? ""
    ).trim();

    const specTitle =
      String(item.specTitle ?? "").trim() ||
      [
        refCode ? `[${refCode}]` : `[#${idx + 1}]`,
        patternTitle || systemTitle || "รายการชุดบาน",
        installLocation ? `(${installLocation})` : "",
      ]
        .filter(Boolean)
        .join(" ");

    const specSubtitle =
      String(item.specSubtitle ?? "").trim() ||
      [brandTitle, systemTitle].filter(Boolean).join(" · ");

    const rawOpts = parseJsonSafe(
      fullItem?.selected_options_json ??
        item.selected_options_json ??
        item.selectedOptions
    );
    const optsObj = isRecord(rawOpts) ? rawOpts : {};
    const matSpec = extractItemMaterialSpec(optsObj);

    const rawSizeRows = parseJsonSafe(
      item.sizeRows ?? fullItem?.size_rows_json
    );
    const sizeRows = Array.isArray(rawSizeRows)
      ? rawSizeRows.filter(isRecord)
      : [];
    const itemUnitsFromRows = sizeRows.reduce(
      (s, r) => s + Math.max(0, Math.round(parseFiniteNumber(r.qty, 1))),
      0
    );
    const itemUnits = Math.max(
      1,
      Math.round(parseFiniteNumber(item.totalUnits, itemUnitsFromRows || 1))
    );
    totalUnits += itemUnits;

    const itemAreaSqM = round2(
      parseFiniteNumber(
        item.openingAreaSqM,
        sizeRows.reduce((s, r) => {
          const w = parseFiniteNumber(r.widthMm, 0);
          const h = parseFiniteNumber(r.heightMm, 0);
          const q = Math.max(1, parseFiniteNumber(r.qty, 1));
          return s + (w * h * q) / 1_000_000;
        }, 0)
      )
    );

    const sizeSummary =
      String(item.sizeSummary ?? "").trim() ||
      sizeRows
        .map(
          (r) =>
            `${formatMm(parseFiniteNumber(r.widthMm, 0))}×${formatMm(
              parseFiniteNumber(r.heightMm, 0)
            )} มม. (${Math.max(1, Math.round(parseFiniteNumber(r.qty, 1)))} ชุด)`
        )
        .join(", ");

    const patternImageUrl = lookupPatternImage(patternId, item.imageUrl);

    summaryItems.push({
      tag,
      title: specTitle,
      subtitle: specSubtitle,
      sizeSummary,
      totalUnits: itemUnits,
      areaSqM: itemAreaSqM,
      patternImageUrl,
    });

    // Evaluated sets (cuts & glasses)
    const rawEvalSets = parseJsonSafe(
      fullItem?.evaluated_sets_json ?? item.evaluatedSets
    );
    const evalSets = Array.isArray(rawEvalSets)
      ? rawEvalSets.filter(isRecord)
      : [];

    const parsedSets: ProjectShareCutSet[] = [];
    for (let si = 0; si < evalSets.length; si++) {
      const es = evalSets[si];
      const sr = isRecord(es.sizeRow) ? es.sizeRow : {};
      const widthMm = parseFiniteNumber(sr.widthMm, 0);
      const heightMm = parseFiniteNumber(sr.heightMm, 0);
      const qty = Math.max(1, Math.round(parseFiniteNumber(sr.qty, 1)));

      const rawCuts = Array.isArray(es.cuts) ? es.cuts.filter(isRecord) : [];
      const cutRows: ProjectShareCutRow[] = [];

      for (const c of rawCuts) {
        const code = String(c.code ?? "").trim();
        const name = String(c.name ?? "").trim();
        const section = String(c.section ?? "").trim();
        const stockMm = Math.max(
          1000,
          Math.round(parseFiniteNumber(c.stockMm, 6000))
        );
        const isSiteMeasured = Boolean(c.isSiteMeasured);
        const lengthMm =
          c.lengthMm !== null && c.lengthMm !== undefined
            ? parseFiniteNumber(c.lengthMm, 0)
            : 0;
        const estimatedTotalMm =
          c.estimatedTotalMm !== null && c.estimatedTotalMm !== undefined
            ? parseFiniteNumber(c.estimatedTotalMm, 0)
            : 0;
        const totalQty = Math.max(
          0,
          Math.round(parseFiniteNumber(c.totalQty, 0))
        );
        const angle = String(c.angle ?? "").trim();
        const brandOverride = String(c.brandOverride ?? "").trim();
        const effectiveBrand =
          brandOverride ||
          inferBrandForWebProfileCode(code) ||
          priceBrandKey ||
          brandTitle;

        const profileImageUrl = lookupProfileImage(
          code,
          effectiveBrand,
          c.imageUrl
        );
        const lengthLabel = isSiteMeasured
          ? estimatedTotalMm > 0
            ? `วัดตัดหน้างาน (~${formatMm(estimatedTotalMm)} มม.)`
            : "วัดตัดหน้างาน"
          : `${formatMm(lengthMm)} มม.`;

        cutRows.push({
          section,
          brand: effectiveBrand,
          code,
          name,
          lengthLabel,
          qty: totalQty,
          angle,
          stockMm,
          imageUrl: profileImageUrl,
        });

        // Accumulate into 1D bin-packing bucket
        if (code && totalQty > 0) {
          const bKey = `${effectiveBrand}|${code}|${stockMm}|${matSpec.color}|${matSpec.thickness}`;
          let bucket = packBuckets.get(bKey);
          if (!bucket) {
            bucket = {
              brand: effectiveBrand,
              code,
              names: new Set<string>(),
              color: matSpec.color,
              thickness: matSpec.thickness,
              stockLengthMm: stockMm,
              pieces: [],
              siteEstimatedMm: 0,
              exactCutSumMm: 0,
            };
            packBuckets.set(bKey, bucket);
          }
          if (name) bucket.names.add(name);
          if (isSiteMeasured) {
            const est = estimatedTotalMm > 0 ? estimatedTotalMm : 0;
            bucket.siteEstimatedMm += est;
            bucket.exactCutSumMm += est;
          } else if (lengthMm > 0) {
            bucket.exactCutSumMm += lengthMm * totalQty;
            for (let k = 0; k < totalQty; k++) {
              bucket.pieces.push({
                lengthMm,
                label: name || code,
                tag: `[${tag}]`,
              });
            }
          }
        }
      }

      const rawGlasses = Array.isArray(es.glasses)
        ? es.glasses.filter(isRecord)
        : [];
      const setGlasses: ProjectShareGlassRow[] = [];
      for (const g of rawGlasses) {
        const gName = String(g.name ?? "").trim() || "กระจก";
        const siteCut = Boolean(g.siteCut);
        const gw = parseFiniteNumber(g.widthMm, 0);
        const gh = parseFiniteNumber(g.heightMm, 0);
        const totalPanels = Math.max(
          0,
          Math.round(parseFiniteNumber(g.totalPanels, 0))
        );
        const sizeText = siteCut
          ? "วัดตัดหน้างาน"
          : `${formatMm(gw)} × ${formatMm(gh)} มม.`;
        const displayName =
          matSpec.glassSpec && !gName.includes(matSpec.glassSpec)
            ? `${gName} (${matSpec.glassSpec})`
            : gName;
        const row: ProjectShareGlassRow = {
          tag: `[${tag}]`,
          name: displayName,
          sizeText,
          totalPanels,
        };
        setGlasses.push(row);
        if (!matSpec.excludeGlass) {
          fallbackGlassRows.push(row);
        }
      }

      if (cutRows.length > 0 || setGlasses.length > 0) {
        parsedSets.push({
          setIndex: Math.round(parseFiniteNumber(es.setIndex, si + 1)),
          widthMm,
          heightMm,
          qty,
          cuts: cutRows,
          glasses: setGlasses,
        });
      }
    }

    if (matSpec.excludeGlass) {
      fallbackExcludedGlassTags.push(`[${tag}]`);
    }
    if (matSpec.excludeHw) {
      fallbackExcludedHwTags.push(`[${tag}]`);
    } else {
      const rawHw = parseJsonSafe(
        fullItem?.hardware_json ?? item.hardware_json ?? item.hardware
      );
      const hwList = Array.isArray(rawHw) ? rawHw.filter(isRecord) : [];
      for (const h of hwList) {
        const hCode = String(h.code ?? "").trim();
        const hName = String(h.name ?? "").trim();
        if (!hCode && !hName) continue;
        const unitOrNote = String(h.unitOrNote ?? h.unit ?? "").trim();
        const decVal =
          h.decimalQty !== undefined && h.decimalQty !== null
            ? parseFiniteNumber(h.decimalQty, NaN)
            : NaN;
        const numVal =
          h.numericQty !== undefined && h.numericQty !== null
            ? parseFiniteNumber(h.numericQty, NaN)
            : NaN;
        const qtyVal = Number.isFinite(decVal)
          ? decVal
          : Number.isFinite(numVal)
          ? numVal
          : NaN;
        const hasNum = Number.isFinite(qtyVal) && qtyVal > 0;
        const hk = `${hCode}|${hName}|${unitOrNote}`;
        const prev = fallbackHwMap.get(hk);
        if (prev) {
          if (hasNum) {
            prev.qty = round2(prev.qty + qtyVal);
            prev.hasNumeric = true;
          }
        } else {
          fallbackHwMap.set(hk, {
            code: hCode,
            name: hName || hCode,
            qty: hasNum ? round2(qtyVal) : 0,
            hasNumeric: hasNum,
            unitOrNote,
            colorHint: matSpec.color,
          });
        }
      }
    }

    if (parsedSets.length > 0) {
      cutItems.push({
        tag,
        title: specTitle,
        subtitle: specSubtitle,
        patternImageUrl,
        sets: parsedSets,
      });
    }
  }

  // Build Section 3 & 4 Aluminum Groups (prefer APK snapshot if present)
  let aluminumGroups: ProjectShareAluminumGroup[] = [];
  if (snapshot && Array.isArray(snapshot.aluminumGroups)) {
    aluminumGroups = snapshot.aluminumGroups
      .filter(isRecord)
      .map((g) => {
        const brand = String(g.brand ?? "").trim();
        const code = String(g.code ?? "").trim();
        const bars = Array.isArray(g.bars)
          ? g.bars.filter(isRecord).map((b, bi) => ({
              barIndex: Math.round(parseFiniteNumber(b.barIndex, bi + 1)),
              usedMm: round2(parseFiniteNumber(b.usedMm, 0)),
              remnantMm: round2(parseFiniteNumber(b.remnantMm, 0)),
              segments: Array.isArray(b.segments)
                ? b.segments.filter(isRecord).map((seg) => ({
                    lengthMm: round2(parseFiniteNumber(seg.lengthMm, 0)),
                    label: String(seg.label ?? "").trim(),
                    tag: String(seg.tag ?? "").trim(),
                  }))
                : [],
            }))
          : [];
        return {
          brand,
          code,
          partLabel: String(g.partLabel ?? "").trim(),
          stockLengthMm: Math.max(
            1000,
            Math.round(parseFiniteNumber(g.stockLengthMm, 6000))
          ),
          totalBars: Math.max(0, Math.round(parseFiniteNumber(g.totalBars, 0))),
          exactCutSumMm: round2(parseFiniteNumber(g.exactCutSumMm, 0)),
          imageUrl: lookupProfileImage(code, brand, g.imageUrl),
          unitPricePerBar:
            allowPrices && g.unitPricePerBar !== undefined && g.unitPricePerBar !== null
              ? round2(parseFiniteNumber(g.unitPricePerBar, 0))
              : null,
          lineCost:
            allowPrices && g.lineCost !== undefined && g.lineCost !== null
              ? round2(parseFiniteNumber(g.lineCost, 0))
              : null,
          bars,
        };
      });
  } else {
    const rawColors = new Set<string>();
    for (const b of packBuckets.values()) rawColors.add(b.color);
    const showColor =
      [...rawColors].filter(Boolean).length > 1 ||
      (rawColors.has("") && [...rawColors].some(Boolean));

    for (const b of packBuckets.values()) {
      const bars = packPiecesFfd(b.pieces, b.stockLengthMm);
      const siteBars =
        b.siteEstimatedMm > 0
          ? Math.ceil(b.siteEstimatedMm / b.stockLengthMm)
          : 0;
      const totalBars = Math.max(1, bars.length + siteBars);
      const baseNames = [...b.names].join(" / ") || b.code;
      const suffixes = [
        showColor && b.color ? `สี ${b.color}` : "",
        b.thickness ? b.thickness : "",
      ].filter(Boolean);
      const partLabel =
        suffixes.length > 0 ? `${baseNames} (${suffixes.join(" · ")})` : baseNames;

      aluminumGroups.push({
        brand: b.brand,
        code: b.code,
        partLabel,
        stockLengthMm: b.stockLengthMm,
        totalBars,
        exactCutSumMm: round2(b.exactCutSumMm),
        imageUrl: lookupProfileImage(b.code, b.brand, ""),
        unitPricePerBar: null,
        lineCost: null,
        bars,
      });
    }
  }

  // Section 4 Glass
  const glassRows: ProjectShareGlassRow[] =
    snapshot && Array.isArray(snapshot.glassRows)
      ? snapshot.glassRows.filter(isRecord).map((g) => ({
          tag: String(g.tag ?? "").trim(),
          name: String(g.name ?? "").trim(),
          sizeText: String(g.sizeText ?? "").trim(),
          totalPanels: Math.max(
            0,
            Math.round(parseFiniteNumber(g.totalPanels, 0))
          ),
          areaSqM:
            allowPrices && g.areaSqM !== undefined && g.areaSqM !== null
              ? round2(parseFiniteNumber(g.areaSqM, 0))
              : null,
          ratePerSqM:
            allowPrices && g.ratePerSqM !== undefined && g.ratePerSqM !== null
              ? round2(parseFiniteNumber(g.ratePerSqM, 0))
              : null,
          lineCost:
            allowPrices && g.lineCost !== undefined && g.lineCost !== null
              ? round2(parseFiniteNumber(g.lineCost, 0))
              : null,
        }))
      : fallbackGlassRows;

  // Section 4 Hardware
  const hardwareRows: ProjectShareHardwareRow[] =
    snapshot && Array.isArray(snapshot.hardwareRows)
      ? snapshot.hardwareRows.filter(isRecord).map((h) => {
          const code = String(h.code ?? "").trim();
          const name = String(h.name ?? "").trim();
          return {
            code,
            name,
            displayQty: String(h.displayQty ?? "").trim(),
            colorHint: String(h.colorHint ?? "").trim(),
            imageUrl: lookupHardwareImage(code, name, h.imageUrl, inventoryLookup),
            unitPrice:
              allowPrices && h.unitPrice !== undefined && h.unitPrice !== null
                ? round2(parseFiniteNumber(h.unitPrice, 0))
                : null,
            lineCost:
              allowPrices && h.lineCost !== undefined && h.lineCost !== null
                ? round2(parseFiniteNumber(h.lineCost, 0))
                : null,
          };
        })
      : [...fallbackHwMap.values()].map((h) => {
          const qtyStr = h.hasNumeric
            ? Number.isInteger(h.qty)
              ? String(h.qty)
              : h.qty.toFixed(2).replace(/\.?0+$/, "")
            : "";
          const displayQty = h.hasNumeric
            ? h.unitOrNote
              ? `${qtyStr} ${h.unitOrNote}`
              : qtyStr
            : h.unitOrNote || "-";
          return {
            code: h.code,
            name: h.name,
            displayQty,
            colorHint: h.colorHint,
            imageUrl: lookupHardwareImage(
              h.code,
              h.name,
              "",
              inventoryLookup
            ),
            unitPrice: null,
            lineCost: null,
          };
        });

  const excludedGlassTags =
    snapshot && Array.isArray(snapshot.excludedGlassTags)
      ? snapshot.excludedGlassTags.map((t) => String(t ?? "")).filter(Boolean)
      : fallbackExcludedGlassTags;
  const excludedHwTags =
    snapshot && Array.isArray(snapshot.excludedHwTags)
      ? snapshot.excludedHwTags.map((t) => String(t ?? "")).filter(Boolean)
      : fallbackExcludedHwTags;

  let pricingTotals: ProjectSharePricingTotals | null = null;
  if (allowPrices) {
    if (snapshot && isRecord(snapshot.pricingTotals)) {
      const pt = snapshot.pricingTotals;
      pricingTotals = {
        mode: String(pt.mode ?? "actualLength"),
        specBanner: String(pt.specBanner ?? "").trim(),
        aluminumCost: round2(parseFiniteNumber(pt.aluminumCost, 0)),
        glassCost: round2(parseFiniteNumber(pt.glassCost, 0)),
        hardwareCost: round2(parseFiniteNumber(pt.hardwareCost, 0)),
        totalCost: round2(parseFiniteNumber(pt.totalCost, 0)),
        totalGlassAreaSqM: round2(parseFiniteNumber(pt.totalGlassAreaSqM, 0)),
        includeGlass: pt.includeGlass !== false,
        includeHardware: pt.includeHardware !== false,
      };
    } else if (
      project.materialCost > 0 ||
      project.glassCost > 0 ||
      project.hardwareCost > 0
    ) {
      pricingTotals = {
        mode: "actualLength",
        specBanner: "",
        aluminumCost: round2(project.materialCost),
        glassCost: round2(project.glassCost),
        hardwareCost: round2(project.hardwareCost),
        totalCost: round2(
          project.materialCost + project.glassCost + project.hardwareCost
        ),
        totalGlassAreaSqM: 0,
        includeGlass: project.glassCost > 0,
        includeHardware: project.hardwareCost > 0,
      };
    }
  }

  // Resolve active default sections from URL query params or stored snapshot options
  let includeSummary = snapOpts ? snapOpts.includeSummary !== false : true;
  let includeCutList = snapOpts ? snapOpts.includeCutList !== false : true;
  let includeBarOpt = snapOpts ? snapOpts.includeBarOpt !== false : true;
  let includeBom = snapOpts ? snapOpts.includeBom !== false : true;

  if (querySections && querySections.trim()) {
    const tokens = new Set(
      querySections
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean)
    );
    if (tokens.size > 0) {
      includeSummary = tokens.has("1");
      includeCutList = tokens.has("2");
      includeBarOpt = tokens.has("3");
      includeBom = tokens.has("4");
      if (!includeSummary && !includeCutList && !includeBarOpt && !includeBom) {
        includeBom = true;
      }
    }
  }

  const includeMaterialImages =
    queryPhotos === "0"
      ? false
      : queryPhotos === "1"
      ? true
      : snapOpts
      ? snapOpts.includeMaterialImages !== false
      : true;

  return {
    projectId: project.id,
    projectName: project.name || "โครงการกระจกอลูมิเนียม",
    note: project.note || "",
    customerName: project.customerName || "",
    customerPhone: project.customerPhone || "",
    customerAddress: project.customerAddress || "",
    updatedAtIso: project.updatedAt.toISOString(),
    totalOpenings: summaryItems.length,
    totalUnits,
    totalBars: aluminumGroups.reduce((s, g) => s + g.totalBars, 0),
    totalGlassPanels: glassRows.reduce((s, g) => s + g.totalPanels, 0),
    totalHardwareTypes: hardwareRows.length,
    defaultSections: {
      includeSummary,
      includeCutList,
      includeBarOpt,
      includeBom,
      includePrices: allowPrices && Boolean(pricingTotals),
      includeMaterialImages,
    },
    summaryItems,
    cutItems,
    aluminumGroups,
    glassRows,
    hardwareRows,
    excludedGlassTags,
    excludedHwTags,
    pricingTotals,
  };
}
