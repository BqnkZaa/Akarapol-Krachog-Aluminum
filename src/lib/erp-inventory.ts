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

const DEFAULT_CATALOG_IMAGE_BY_ID = new Map<string, string>();
const DEFAULT_CATALOG_IMAGE_BY_SKU = new Map<string, string>();
for (const entry of HARDWARE_CATALOG_SEED) {
  if (entry.id && entry.imageUrl) {
    DEFAULT_CATALOG_IMAGE_BY_ID.set(entry.id, entry.imageUrl);
  }
  if (entry.skuCode && entry.imageUrl) {
    DEFAULT_CATALOG_IMAGE_BY_SKU.set(entry.skuCode.trim().toUpperCase(), entry.imageUrl);
  }
}

export function resolveDefaultCatalogImageUrl(id?: string | null, skuCode?: string | null): string {
  if (id) {
    const byId = DEFAULT_CATALOG_IMAGE_BY_ID.get(id.trim());
    if (byId) return byId;
  }
  if (skuCode) {
    const bySku = DEFAULT_CATALOG_IMAGE_BY_SKU.get(skuCode.trim().toUpperCase());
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
 * Idempotently ensures all 284 official hardware catalog items exist in Postgres.
 * Safe to call repeatedly; uses skipDuplicates and caches after first check per process.
 */
export async function ensureHardwareInventorySeeded(force = false): Promise<{
  inserted: number;
  totalCatalog: number;
}> {
  if (catalogSeedChecked && !force) {
    return { inserted: 0, totalCatalog: HARDWARE_CATALOG_SEED.length };
  }

  const existingCount = await prisma.erpInventoryItem.count({
    where: { isCustom: false },
  });

  if (existingCount >= HARDWARE_CATALOG_SEED.length && !force) {
    catalogSeedChecked = true;
    return { inserted: 0, totalCatalog: HARDWARE_CATALOG_SEED.length };
  }

  const result = await prisma.erpInventoryItem.createMany({
    data: HARDWARE_CATALOG_SEED.map((entry) => ({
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

  catalogSeedChecked = true;
  return { inserted: result.count, totalCatalog: HARDWARE_CATALOG_SEED.length };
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

      const key = code
        ? `CODE:${normalizeSkuKey(code)}`
        : `NAME:${normalizeHardwareName(name)}`;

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
  query: { code?: string; name?: string },
  inventory: T[]
): { item: T | null; matchType: "CODE" | "NAME" | "NONE" } {
  const cleanCode = normalizeSkuKey(query.code ?? "");
  const cleanName = (query.name ?? "").trim().toLowerCase();
  const normName = normalizeHardwareName(query.name ?? "");

  if (cleanCode) {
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
