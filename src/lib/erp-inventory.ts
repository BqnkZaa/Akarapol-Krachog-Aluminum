/**
 * src/lib/erp-inventory.ts
 * Core Hardware Inventory & Stock Control domain helpers (v0.3.0):
 * - Deterministic 284-SKU catalog seeding (matches Android APK IDs 1:1)
 * - Project Hardware BOM extractor from ErpSyncProject.itemsJson
 * - Smart SKU / Name matching for Project BOM & PO receiving
 * - Atomic ledger-driven stock movement helper
 */

import prisma from "@/lib/prisma";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { nextDocNumber, syncDocSequenceForward } from "@/lib/erp-sequence";
import { ApiHttpError } from "@/lib/erp-api-helpers";
import hardwareCatalogSeedRaw from "@/data/hardware-catalog-seed.json";

export interface HardwareCatalogSeedEntry {
  id: string;
  skuCode: string;
  rateKey: string;
  name: string;
  brand: string;
  subCategory: string;
  colorNote: string;
  unit: string;
  unitCost: number;
  imageUrl: string;
  sortOrder: number;
}

export const HARDWARE_CATALOG_SEED: HardwareCatalogSeedEntry[] =
  hardwareCatalogSeedRaw as HardwareCatalogSeedEntry[];

const NON_MULTI_COLOR_HARDWARE_NOTES = new Set<string>([
  "GET ON PAT. 300D",
  "Mill",
  "ดำ",
  "พร้อมแขนและจุดหมุนบน-ล่าง",
  "พร้อมไส้กุญแจ",
  "ยางดำ",
  "ล้อไนล่อนคู่ 8 ล้อ",
  "สีดำ (ม้วนมาตรฐาน)",
  "สเตนเลส 304",
  "สแตนเลส PBM",
  "สแตนเลส ซ้าย-ขวา",
  "ไม่มีสี",
]);

/**
 * Splits a combined multi-color `colorNote` (e.g. "ขาว, ดำ", "ขาว / ดำ / ชา / บรอนซ์",
 * "สเตนเลสเงา (PS) / ด้าน (SS)") into distinct per-color stock labels.
 * Must stay 100% 1:1 with `splitHardwareCatalogColors` in `toolkit_app/lib/models/erp_models.dart`.
 */
export function splitHardwareCatalogColors(rawColorNote: string): string[] {
  let c = (rawColorNote ?? "").trim();
  if (!c) return [""];
  if (NON_MULTI_COLOR_HARDWARE_NOTES.has(c)) return [c];
  if (c === "สเตนเลสเงา (PS) / ด้าน (SS)") {
    return ["สเตนเลสเงา (PS)", "สเตนเลสด้าน (SS)"];
  }

  let suffixMod = "";
  const lrMatch = /^(.+?)\s*(\((?:ซ้าย|ขวา)[^)]*\))$/.exec(c);
  if (lrMatch && (lrMatch[1].includes("/") || lrMatch[1].includes(","))) {
    c = lrMatch[1].trim();
    suffixMod = ` ${lrMatch[2].trim()}`;
  }

  if (!c.includes(",") && !c.includes("/")) {
    return [`${c}${suffixMod}`];
  }

  const parts = c
    .split(/[,/]/)
    .map((p) => p.trim())
    .filter((p) => p.length > 0);
  if (parts.length <= 1) {
    return [`${c}${suffixMod}`];
  }

  return parts.map((p) => {
    let clean = p;
    if (clean.startsWith("สี") && clean !== "สีดำ (ม้วนมาตรฐาน)") {
      const stripped = clean.slice(2).trim();
      if (stripped) clean = stripped;
    }
    return `${clean}${suffixMod}`;
  });
}

/** Deterministic uppercase SKU suffix for a color variant (1:1 with Dart `hardwareColorVariantSuffix`). */
export function hardwareColorVariantSuffix(colorLabel: string): string {
  const s = (colorLabel ?? "").trim();
  if (s.includes("สเตนเลสด้าน") || s.includes("(SS)")) return "SS";
  if (s.includes("สเตนเลสเงา") || s.includes("(PS)")) return "PS";
  if (s.startsWith("ขาว")) return "WHT";
  if (s.startsWith("ดำ")) return "BLK";
  if (s.startsWith("เงิน")) return "SLV";
  if (s.startsWith("ชา")) return "BRN";
  if (s.startsWith("บรอนซ์")) return "BRZ";
  if (s.startsWith("เทา")) return "GRY";
  if (s.startsWith("ไม่มีสี")) return "RAW";
  const slug = s.replace(/[^a-zA-Z0-9]+/g, "").toUpperCase();
  return slug || "VAR";
}

export function stripInventoryColorSuffix(skuCode: string): string {
  return (skuCode ?? "")
    .trim()
    .replace(/-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$/i, "");
}

export function inferInventoryColorSuffix(rawColorHint: string): string {
  const s = (rawColorHint ?? "").trim().toLowerCase();
  if (!s) return "";
  if (s.includes("สเตนเลสด้าน") || s.includes("(ss)")) return "SS";
  if (s.includes("สเตนเลสเงา") || s.includes("(ps)")) return "PS";
  if (s.includes("ดำ") || s.includes("black")) return "BLK";
  if (s.includes("ขาว") || s.includes("white")) return "WHT";
  if (
    s.includes("เทา") ||
    s.includes("ซาฮาร่า") ||
    s.includes("grey") ||
    s.includes("gray")
  ) {
    return "GRY";
  }
  if (s.includes("ชา")) return "BRN";
  if (s.includes("บรอนซ์") || s.includes("bronze")) return "BRZ";
  if (
    s.includes("เงิน") ||
    s.includes("อโนไดซ์") ||
    s.includes("ธรรมชาติ") ||
    s.includes("silver")
  ) {
    return "SLV";
  }
  return "";
}

export function formatHardwareColorBadgeLabel(colorNote: string): string {
  const c = (colorNote ?? "").trim();
  if (!c) return "";
  if (["ขาว", "ดำ", "เงิน", "ชา", "บรอนซ์", "เทา"].includes(c)) {
    return `สี${c}`;
  }
  if (
    c.startsWith("ขาว (") ||
    c.startsWith("ดำ (") ||
    c.startsWith("บรอนซ์ (") ||
    c.startsWith("ชา (") ||
    c.startsWith("เทา (") ||
    c.startsWith("เงิน (")
  ) {
    return `สี${c}`;
  }
  return c;
}

export interface ExpandedHardwareInventorySeedEntry extends HardwareCatalogSeedEntry {
  legacyCombinedColorNote: string;
  isPrimaryVariant: boolean;
}

export const EXPANDED_HARDWARE_INVENTORY_SEED: ExpandedHardwareInventorySeedEntry[] =
  (() => {
    const out: ExpandedHardwareInventorySeedEntry[] = [];
    let sortIdx = 1;
    for (const entry of HARDWARE_CATALOG_SEED) {
      const rawNote = (entry.colorNote ?? "").trim();
      const colors = splitHardwareCatalogColors(rawNote);
      const baseSku = entry.skuCode.trim();
      const baseId = entry.id.trim();
      for (let i = 0; i < colors.length; i++) {
        const col = colors[i];
        const suf = hardwareColorVariantSuffix(col);
        const itemId = i === 0 ? baseId : `${baseId}__${suf.toLowerCase()}`;
        const skuCode = i === 0 ? baseSku : `${baseSku}-${suf}`;
        out.push({
          ...entry,
          id: itemId,
          skuCode,
          colorNote: col,
          sortOrder: sortIdx++,
          legacyCombinedColorNote: colors.length > 1 ? rawNote : "",
          isPrimaryVariant: i === 0,
        });
      }
    }
    return out;
  })();

const DEFAULT_CATALOG_IMAGE_BY_ID = new Map<string, string>();
const DEFAULT_CATALOG_IMAGE_BY_SKU = new Map<string, string>();
for (const entry of EXPANDED_HARDWARE_INVENTORY_SEED) {
  if (entry.id && entry.imageUrl) {
    DEFAULT_CATALOG_IMAGE_BY_ID.set(entry.id, entry.imageUrl);
  }
  if (entry.skuCode && entry.imageUrl) {
    DEFAULT_CATALOG_IMAGE_BY_SKU.set(entry.skuCode.trim().toUpperCase(), entry.imageUrl);
  }
}

export function resolveDefaultCatalogImageUrl(id?: string | null, skuCode?: string | null): string {
  if (id) {
    const cleanId = id.trim();
    const byId =
      DEFAULT_CATALOG_IMAGE_BY_ID.get(cleanId) ??
      DEFAULT_CATALOG_IMAGE_BY_ID.get(cleanId.replace(/__[a-z0-9]+$/i, ""));
    if (byId) return byId;
  }
  if (skuCode) {
    const cleanSku = skuCode.trim().toUpperCase();
    const bySku =
      DEFAULT_CATALOG_IMAGE_BY_SKU.get(cleanSku) ??
      DEFAULT_CATALOG_IMAGE_BY_SKU.get(stripInventoryColorSuffix(cleanSku));
    if (bySku) return bySku;
  }
  return "";
}

export type StockTxnType = "IN" | "OUT" | "ADJUST" | "RETURN";
export type StockRefType = "MANUAL" | "PO" | "PROJECT" | "COUNT";

export interface ProjectHardwareBomLine {
  key: string;
  code: string;
  name: string;
  colorHint: string;
  qty: number;
  unit: string;
  hasNumericQty: boolean;
  refCodes: string[];
}

export interface InventoryLookupItem {
  id: string;
  skuCode: string;
  rateKey: string;
  name: string;
  brand: string;
  subCategory: string;
  colorNote: string;
  unit: string;
  unitCost: number;
  qtyOnHand: number;
  minStock: number;
  location: string;
  imageUrl: string;
}

let catalogSeedChecked = false;

export function buildHardwareCatalogItemId(skuCode: string): string {
  const slug = skuCode
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "");
  return `hw_${slug || "item"}`;
}

export function normalizeSkuKey(raw: string): string {
  return raw.trim().toUpperCase();
}

export function normalizeHardwareName(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ")
    .replace(/[()[\]{}.,/\\\-–—]/g, "")
    .replace(/\s+/g, "");
}

export function isLowStockItem(item: { qtyOnHand: number; minStock: number }): boolean {
  if (item.qtyOnHand < 0) return true;
  if (item.minStock > 0 && item.qtyOnHand <= item.minStock) return true;
  return false;
}

export function suggestedReorderQty(item: { qtyOnHand: number; minStock: number }): number {
  if (item.minStock > 0) {
    const target = Math.max(item.minStock * 2, item.minStock + 1);
    return Math.max(1, Math.ceil(target - item.qtyOnHand));
  }
  if (item.qtyOnHand < 0) {
    return Math.max(1, Math.ceil(Math.abs(item.qtyOnHand)));
  }
  return 10;
}

export function normalizeStockTxnType(raw: unknown): StockTxnType {
  const s = String(raw ?? "IN").trim().toUpperCase();
  if (s === "OUT" || s === "ADJUST" || s === "RETURN") return s;
  return "IN";
}

export function normalizeStockRefType(raw: unknown): StockRefType {
  const s = String(raw ?? "MANUAL").trim().toUpperCase();
  if (s === "PO" || s === "PROJECT" || s === "COUNT") return s;
  return "MANUAL";
}

export function formatStockTxnTypeThai(txnType: string): string {
  switch (txnType.trim().toUpperCase()) {
    case "IN":
      return "รับเข้า";
    case "OUT":
      return "เบิกออก";
    case "RETURN":
      return "คืนคลัง";
    case "ADJUST":
      return "ปรับยอดนับ";
    default:
      return txnType;
  }
}

export function formatStockRefTypeThai(refType: string): string {
  switch (refType.trim().toUpperCase()) {
    case "PO":
      return "ใบสั่งซื้อ (PO)";
    case "PROJECT":
      return "โปรเจกต์";
    case "COUNT":
      return "ตรวจนับสต็อก";
    default:
      return "ทำรายการเอง";
  }
}

export function todayIsoDate(): string {
  return todayBangkokIso();
}

/**
 * Idempotently ensures all 434 per-color hardware catalog items exist in Postgres
 * and non-destructively upgrades legacy combined-color rows (e.g. "ขาว, ดำ" -> "ขาว").
 */
export async function ensureHardwareInventorySeeded(force = false): Promise<{
  inserted: number;
  totalCatalog: number;
}> {
  const targetTotal = EXPANDED_HARDWARE_INVENTORY_SEED.length;
  if (catalogSeedChecked && !force) {
    return { inserted: 0, totalCatalog: targetTotal };
  }

  const existingCount = await prisma.erpInventoryItem.count({
    where: { isCustom: false },
  });

  let insertedCount = 0;
  if (existingCount < targetTotal || force) {
    const result = await prisma.erpInventoryItem.createMany({
      data: EXPANDED_HARDWARE_INVENTORY_SEED.map((entry) => ({
        id: entry.id,
        skuCode: entry.skuCode,
        rateKey: entry.rateKey,
        name: entry.name,
        brand: entry.brand,
        subCategory: entry.subCategory,
        colorNote: entry.colorNote,
        unit: entry.unit,
        unitCost: round2(entry.unitCost),
        qtyOnHand: 0,
        minStock: 0,
        location: "",
        imageUrl: entry.imageUrl,
        isCustom: false,
        isActive: true,
        note: "",
      })),
      skipDuplicates: true,
    });
    insertedCount = result.count;

    // Upgrade existing primary rows that still hold combined multi-color strings (e.g. "ขาว, ดำ")
    const primaryUpgrades = EXPANDED_HARDWARE_INVENTORY_SEED.filter(
      (e) => e.isPrimaryVariant && e.legacyCombinedColorNote.length > 0
    );
    if (primaryUpgrades.length > 0) {
      const legacyRows = await prisma.erpInventoryItem.findMany({
        where: {
          id: { in: primaryUpgrades.map((e) => e.id) },
          isCustom: false,
        },
        select: { id: true, colorNote: true },
      });
      const targetById = new Map(primaryUpgrades.map((e) => [e.id, e]));
      const toMigrate = legacyRows.filter((row) => {
        const spec = targetById.get(row.id);
        return (
          spec &&
          row.colorNote.trim() === spec.legacyCombinedColorNote &&
          row.colorNote.trim() !== spec.colorNote
        );
      });
      if (toMigrate.length > 0) {
        await prisma.$transaction(
          toMigrate.map((row) =>
            prisma.erpInventoryItem.update({
              where: { id: row.id },
              data: { colorNote: targetById.get(row.id)!.colorNote },
            })
          )
        );
      }
    }
  }

  catalogSeedChecked = true;
  return { inserted: insertedCount, totalCatalog: targetTotal };
}

/**
 * Extracts and aggregates all hardware lines across all openings in ErpSyncProject.itemsJson.
 */
export function extractProjectHardwareBom(itemsJson: string): ProjectHardwareBomLine[] {
  let items: unknown[] = [];
  try {
    const parsed: unknown = JSON.parse(itemsJson);
    if (Array.isArray(parsed)) items = parsed;
  } catch {
    return [];
  }

  const byKey = new Map<string, ProjectHardwareBomLine>();

  for (let idx = 0; idx < items.length; idx++) {
    const rawItem = items[idx];
    if (!rawItem || typeof rawItem !== "object" || Array.isArray(rawItem)) continue;
    const itemObj = rawItem as Record<string, unknown>;
    const refCode = String(
      itemObj.refCode ?? itemObj.ref_code ?? `#${idx + 1}`
    ).trim();

    const fullItem =
      itemObj.fullItem && typeof itemObj.fullItem === "object" && !Array.isArray(itemObj.fullItem)
        ? (itemObj.fullItem as Record<string, unknown>)
        : null;

    let itemColorHint = "";
    const rawOpts =
      fullItem?.selected_options_json ??
      itemObj.selected_options_json ??
      itemObj.selectedOptions ??
      null;
    let optsObj: Record<string, unknown> | null = null;
    if (rawOpts && typeof rawOpts === "object" && !Array.isArray(rawOpts)) {
      optsObj = rawOpts as Record<string, unknown>;
    } else if (typeof rawOpts === "string" && rawOpts.trim()) {
      try {
        const parsedOpts: unknown = JSON.parse(rawOpts);
        if (parsedOpts && typeof parsedOpts === "object" && !Array.isArray(parsedOpts)) {
          optsObj = parsedOpts as Record<string, unknown>;
        }
      } catch {
        optsObj = null;
      }
    }
    if (optsObj) {
      for (const [optKey, optVal] of Object.entries(optsObj)) {
        const k = optKey.toLowerCase();
        if (k.includes("color") || k.includes("finish")) {
          const v = String(optVal ?? "").trim();
          if (inferInventoryColorSuffix(v)) {
            itemColorHint = v;
            break;
          }
        }
      }
    }
    if (!itemColorHint && typeof itemObj.profileColor === "string") {
      itemColorHint = itemObj.profileColor.trim();
    }
    const colorSuffixKey = inferInventoryColorSuffix(itemColorHint);

    const rawHwSource =
      fullItem?.hardware_json ?? itemObj.hardware_json ?? itemObj.hardware ?? null;

    let hwList: unknown[] = [];
    if (Array.isArray(rawHwSource)) {
      hwList = rawHwSource;
    } else if (typeof rawHwSource === "string" && rawHwSource.trim()) {
      try {
        const parsedHw: unknown = JSON.parse(rawHwSource);
        if (Array.isArray(parsedHw)) hwList = parsedHw;
      } catch {
        hwList = [];
      }
    }

    for (const rawHw of hwList) {
      if (!rawHw || typeof rawHw !== "object" || Array.isArray(rawHw)) continue;
      const hw = rawHw as Record<string, unknown>;
      const code = String(hw.code ?? "").trim();
      const name = String(hw.name ?? "").trim();
      if (!code && !name) continue;

      const unitOrNote = String(hw.unitOrNote ?? hw.unit ?? "ชิ้น").trim() || "ชิ้น";
      const decVal =
        hw.decimalQty !== undefined && hw.decimalQty !== null
          ? parseFiniteNumber(hw.decimalQty, NaN)
          : NaN;
      const numVal =
        hw.numericQty !== undefined && hw.numericQty !== null
          ? parseFiniteNumber(hw.numericQty, NaN)
          : NaN;
      const qtyVal = Number.isFinite(decVal)
        ? decVal
        : Number.isFinite(numVal)
        ? numVal
        : NaN;
      const hasNumericQty = Number.isFinite(qtyVal) && qtyVal > 0;
      const effectiveQty = hasNumericQty ? round2(qtyVal) : 0;

      const baseKey = code
        ? `CODE:${normalizeSkuKey(code)}`
        : `NAME:${normalizeHardwareName(name)}`;
      const key = colorSuffixKey ? `${baseKey}::${colorSuffixKey}` : baseKey;

      const existing = byKey.get(key);
      if (existing) {
        existing.qty = round2(existing.qty + effectiveQty);
        existing.hasNumericQty = existing.hasNumericQty || hasNumericQty;
        if (refCode && !existing.refCodes.includes(refCode)) {
          existing.refCodes.push(refCode);
        }
      } else {
        byKey.set(key, {
          key,
          code,
          name: name || code,
          colorHint: itemColorHint,
          qty: effectiveQty,
          unit: unitOrNote,
          hasNumericQty,
          refCodes: refCode ? [refCode] : [],
        });
      }
    }
  }

  return Array.from(byKey.values());
}

/**
 * Matches a BOM line or PO line item against inventory items by SKU code, rateKey, or name.
 */
export function matchHardwareToInventory<T extends InventoryLookupItem>(
  query: { code?: string; name?: string; colorHint?: string },
  inventory: T[]
): { item: T | null; matchType: "CODE" | "NAME" | "NONE" } {
  const cleanCode = normalizeSkuKey(query.code ?? "");
  const cleanName = (query.name ?? "").trim().toLowerCase();
  const normName = normalizeHardwareName(query.name ?? "");
  const wantedSuffix = inferInventoryColorSuffix(query.colorHint ?? "");

  if (cleanCode) {
    if (wantedSuffix) {
      const baseCode = stripInventoryColorSuffix(cleanCode);
      const suffixedCode = `${baseCode}-${wantedSuffix}`;
      const byColorSku = inventory.find(
        (it) => normalizeSkuKey(it.skuCode) === suffixedCode
      );
      if (byColorSku) return { item: byColorSku, matchType: "CODE" };
      const byBaseColorNote = inventory.find(
        (it) =>
          normalizeSkuKey(it.skuCode) === baseCode &&
          inferInventoryColorSuffix(it.colorNote) === wantedSuffix
      );
      if (byBaseColorNote) return { item: byBaseColorNote, matchType: "CODE" };
    }
    const byCode = inventory.find((it) => normalizeSkuKey(it.skuCode) === cleanCode);
    if (byCode) return { item: byCode, matchType: "CODE" };
  }

  //If cleanCode is an explicit Market/Auto/Mosquito/Generic SKU that isn't in inventory,
  // never fuzzy-match by generic Thai name onto a different brand's (e.g. ALUMET) SKU!
  const isScopedNonAlumetCode =
    cleanCode.startsWith("MKT") ||
    cleanCode.startsWith("AUTO") ||
    cleanCode.startsWith("MS") ||
    cleanCode.startsWith("GEN");
  if (isScopedNonAlumetCode) {
    return { item: null, matchType: "NONE" };
  }

  if (cleanName) {
    const byExactName = inventory.find(
      (it) => it.name.trim().toLowerCase() === cleanName
    );
    if (byExactName) return { item: byExactName, matchType: "NAME" };
  }

  if (normName && normName.length >= 3) {
    const byNormName = inventory.find(
      (it) => normalizeHardwareName(it.name) === normName
    );
    if (byNormName) return { item: byNormName, matchType: "NAME" };

    // Also try matching when PO description starts with "[SKU] Name" or "SKU — Name"
    if (!cleanCode) {
      const byEmbeddedCode = inventory.find((it) => {
        const sc = normalizeSkuKey(it.skuCode);
        return sc.length >= 4 && (query.name ?? "").toUpperCase().includes(sc);
      });
      if (byEmbeddedCode) return { item: byEmbeddedCode, matchType: "CODE" };
    }
  }

  return { item: null, matchType: "NONE" };
}

type PrismaTxClient = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

export async function nextStockTxnNumberTx(
  tx: PrismaTxClient,
  isoDate?: string
): Promise<string> {
  return nextDocNumber("STK", isoDate, tx);
}

async function syncStockSequenceForwardTx(
  tx: PrismaTxClient,
  txnNumber: string
): Promise<void> {
  await syncDocSequenceForward("STK", txnNumber, tx);
}

export async function generateCustomSkuCodeTx(
  tx: PrismaTxClient,
  preferredCode?: string
): Promise<string> {
  // Serialize concurrent custom SKU code allocation so two transactions never pick the same code
  await tx.$executeRaw`
    SELECT pg_advisory_xact_lock(hashtext('erp_custom_sku')::bigint)
  `;

  const cleaned = (preferredCode ?? "")
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9\-_]/g, "");

  if (cleaned) {
    const exists = await tx.erpInventoryItem.findUnique({
      where: { skuCode: cleaned },
      select: { id: true },
    });
    if (!exists) return cleaned;
  }

  const basePrefix = cleaned ? `${cleaned}-` : "HW-CUSTOM-";
  for (let i = 1; i <= 9999; i++) {
    const candidate = `${basePrefix}${String(i).padStart(3, "0")}`;
    const exists = await tx.erpInventoryItem.findUnique({
      where: { skuCode: candidate },
      select: { id: true },
    });
    if (!exists) return candidate;
  }
  return `HW-${Date.now().toString(36).toUpperCase()}`;
}

export interface ApplyStockMoveInput {
  id?: string; // Optional client-provided ID for offline idempotency
  txnNumber?: string;
  itemId: string;
  txnType: StockTxnType;
  qtyDelta: number; // Signed delta (for ADJUST, caller passes targetQty - currentQty or signed delta)
  unitCost?: number;
  updateUnitCost?: boolean;
  refType?: StockRefType;
  refId?: string | null;
  refNumber?: string;
  note?: string;
  actorName?: string;
  transactedAt?: string;
  createdById?: string | null;
}

/**
 * Atomically records an immutable stock transaction and updates ErpInventoryItem.qtyOnHand.
 * If `id` already exists, returns { skipped: true } for idempotent offline sync!
 */
export async function applyStockMovementTx(
  tx: PrismaTxClient,
  input: ApplyStockMoveInput
) {
  if (input.id) {
    const existingTxn = await tx.erpStockTransaction.findUnique({
      where: { id: input.id },
    });
    if (existingTxn) {
      return { skipped: true as const, transaction: existingTxn, item: null, rekeyedFrom: null };
    }
  }

  const lockedItems = await tx.$queryRaw<
    Array<{ id: string; qtyOnHand: number; unitCost: number }>
  >`
    SELECT id, "qtyOnHand", "unitCost"
    FROM "erp_inventory_items"
    WHERE id = ${input.itemId} AND "deletedAt" IS NULL
    FOR UPDATE
  `;
  const item = lockedItems[0];
  if (!item) {
    throw new ApiHttpError(404, `ไม่พบรายการอุปกรณ์ในคลัง (${input.itemId})`);
  }

  const delta = round2(parseFiniteNumber(input.qtyDelta, 0));
  const qtyBefore = round2(parseFiniteNumber(item.qtyOnHand, 0));
  const qtyAfter = round2(qtyBefore + delta);
  const transactedAt =
    input.transactedAt && /^\d{4}-\d{2}-\d{2}$/.test(input.transactedAt)
      ? input.transactedAt
      : todayIsoDate();

  let txnNumber = (input.txnNumber ?? "").trim();
  let rekeyedFrom: string | null = null;
  if (!txnNumber) {
    txnNumber = await nextStockTxnNumberTx(tx, transactedAt);
  } else {
    const conflict = await tx.erpStockTransaction.findUnique({
      where: { txnNumber },
      select: { id: true },
    });
    if (conflict) {
      rekeyedFrom = txnNumber;
      txnNumber = await nextStockTxnNumberTx(tx, transactedAt);
    } else {
      await syncStockSequenceForwardTx(tx, txnNumber);
    }
  }

  const effectiveUnitCost =
    input.unitCost !== undefined && Number.isFinite(input.unitCost) && input.unitCost >= 0
      ? round2(input.unitCost)
      : round2(parseFiniteNumber(item.unitCost, 0));

  const transaction = await tx.erpStockTransaction.create({
    data: {
      ...(input.id ? { id: input.id } : {}),
      txnNumber,
      itemId: item.id,
      txnType: input.txnType,
      qtyDelta: delta,
      qtyBefore,
      qtyAfter,
      unitCost: effectiveUnitCost,
      refType: input.refType ?? "MANUAL",
      refId: input.refId ? String(input.refId) : null,
      refNumber: String(input.refNumber ?? ""),
      note: String(input.note ?? ""),
      actorName: String(input.actorName ?? ""),
      transactedAt,
      createdById: input.createdById ?? null,
    },
  });

  const updatedItem = await tx.erpInventoryItem.update({
    where: { id: item.id },
    data: {
      qtyOnHand: qtyAfter,
      ...(input.updateUnitCost && effectiveUnitCost > 0
        ? { unitCost: effectiveUnitCost }
        : {}),
    },
  });

  return {
    skipped: false as const,
    transaction,
    item: updatedItem,
    rekeyedFrom,
  };
}
