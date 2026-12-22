/**
 * src/app/api/sync/bundle/route.ts
 * Atomic offline-first delta pull + batch outbox push endpoint for Android APK <-> Cloud DB.
 * Enforces RBAC (OWNER / OFFICE / STAFF) and Last-Write-Wins (updatedAt UTC) with soft-delete tombstones.
 */

import { gunzipSync } from "node:zlib";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import {
  calculateDocumentTotals,
  calculateExpenseTotals,
  calculatePayrollItem,
  parseFiniteNumber,
  round2,
  sanitizeProfileDiscounts,
  thaiBahtText,
} from "@/lib/erp-calc";
import { getPriorMonthlySsoMap } from "@/lib/erp-payroll";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { isNonFinancialDocType } from "@/components/erp/erp-labels";
import { nextDocNumber, syncDocSequenceForward } from "@/lib/erp-sequence";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import {
  applyStockMovementTx,
  ensureHardwareInventorySeeded,
  normalizeStockRefType,
  normalizeStockTxnType,
} from "@/lib/erp-inventory";
import {
  nextToolCheckoutNoTx,
  normalizeToolReturnCondition,
  recomputeToolCheckedOutQtyTx,
  sanitizeToolSignatureDataUrl,
  syncToolCheckoutSeqForwardTx,
} from "@/lib/erp-tools";
import {
  sanitizeHandoverSignatureDataUrl,
  sanitizeHandoverSignedDate,
  sanitizeHandoverSignerName,
} from "@/lib/erp-handover";
import {
  ApiHttpError,
  parseOptionalNonNegativeFloat,
  parseOptionalPositiveInt,
  sanitizeCompanyForRole,
  sanitizeItemsJsonForStaff,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";
export const maxDuration = 60;

function isPrismaUniqueConflict(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: unknown }).code === "P2002"
  );
}

function parseStringIdList(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return Array.from(
    new Set(
      raw
        .map((x) => (typeof x === "string" ? x.trim() : ""))
        .filter((x) => x.length > 0)
    )
  );
}

const MAX_GZIP_DECOMPRESSED_BYTES = 30 * 1024 * 1024;
const MAX_PROJECT_PAGE_BYTES = 700_000;
const MAX_TOOL_PAGE_BYTES = 850_000;

type JsonRecord = Record<string, unknown>;
type SyncProjectRow = Awaited<ReturnType<typeof prisma.erpSyncProject.findMany>>[number];
type SyncToolItemRow = Awaited<ReturnType<typeof prisma.erpToolItem.findMany>>[number];

function isPlainObject(val: unknown): val is JsonRecord {
  return Boolean(val) && typeof val === "object" && !Array.isArray(val);
}

async function parseSyncRequestBody(
  request: Request
): Promise<{ body: JsonRecord } | { error: NextResponse }> {
  const contentEncoding = request.headers.get("content-encoding")?.toLowerCase() ?? "";
  if (contentEncoding.includes("gzip")) {
    try {
      const compressed = Buffer.from(await request.arrayBuffer());
      const decompressed = gunzipSync(compressed, {
        maxOutputLength: MAX_GZIP_DECOMPRESSED_BYTES,
      });
      const parsed: unknown = JSON.parse(decompressed.toString("utf8"));
      if (!isPlainObject(parsed)) {
        return {
          error: NextResponse.json(
            { error: "รูปแบบข้อมูลซิงค์ (JSON) ไม่ถูกต้อง" },
            { status: 400 }
          ),
        };
      }
      return { body: parsed };
    } catch (err) {
      console.error("[api/sync/bundle] Invalid gzip/JSON body:", err);
      return {
        error: NextResponse.json(
          { error: "ข้อมูลคำขอ (gzip/JSON) ไม่ถูกต้องหรือมีขนาดเกินกำหนด" },
          { status: 400 }
        ),
      };
    }
  }

  try {
    const text = await request.text();
    if (!text.trim()) {
      return { body: {} };
    }
    const parsed: unknown = JSON.parse(text);
    if (!isPlainObject(parsed)) {
      return {
        error: NextResponse.json(
          { error: "รูปแบบข้อมูลซิงค์ (JSON) ไม่ถูกต้อง" },
          { status: 400 }
        ),
      };
    }
    return { body: parsed };
  } catch {
    return {
      error: NextResponse.json(
        { error: "รูปแบบ JSON ไม่ถูกต้อง" },
        { status: 400 }
      ),
    };
  }
}

function sanitizeProjectForRole(p: SyncProjectRow, canOffice: boolean): SyncProjectRow {
  if (canOffice) return p;
  return {
    ...p,
    itemsJson: sanitizeItemsJsonForStaff(p.itemsJson),
    materialCost: 0,
    glassCost: 0,
    hardwareCost: 0,
    laborCost: 0,
    profitPercent: 0,
    sellingSubtotal: 0,
    grandTotal: 0,
    pricingConfigJson: "{}",
    costSummaryJson: "{}",
  };
}

function paginateProjects(rawProjects: SyncProjectRow[], canOffice: boolean) {
  // P0-4 RBAC: Strip cost/pricing numbers AND per-opening cost/price keys inside itemsJson for STAFF
  const sanitizedProjects = rawProjects.map((p) => sanitizeProjectForRole(p, canOffice));

  const pageProjects: SyncProjectRow[] = [];
  let pageBytes = 0;
  for (const proj of sanitizedProjects) {
    const projBytes = Buffer.byteLength(JSON.stringify(proj), "utf8");
    if (pageProjects.length > 0 && pageBytes + projBytes > MAX_PROJECT_PAGE_BYTES) {
      break;
    }
    pageProjects.push(proj);
    pageBytes += projBytes;
  }

  const hasMore = pageProjects.length < sanitizedProjects.length;
  const nextCursor =
    hasMore && pageProjects.length > 0
      ? pageProjects[pageProjects.length - 1].id
      : null;

  return { pageProjects, hasMore, nextCursor };
}

function paginateToolItems(rawTools: SyncToolItemRow[]) {
  const pageToolItems: SyncToolItemRow[] = [];
  let pageBytes = 0;
  for (const tool of rawTools) {
    const toolBytes = Buffer.byteLength(JSON.stringify(tool), "utf8");
    if (pageToolItems.length > 0 && pageBytes + toolBytes > MAX_TOOL_PAGE_BYTES) {
      break;
    }
    pageToolItems.push(tool);
    pageBytes += toolBytes;
  }
  const hasMoreTools = pageToolItems.length < rawTools.length;
  const nextToolCursor =
    hasMoreTools && pageToolItems.length > 0
      ? pageToolItems[pageToolItems.length - 1].id
      : null;
  return { pageToolItems, hasMoreTools, nextToolCursor };
}

function parseIsoOrNull(val: unknown): Date | null {
  if (!val || typeof val !== "string") return null;
  const d = new Date(val);
  return Number.isNaN(d.getTime()) ? null : d;
}

function isIncomingNewer(incomingIso: unknown, existingUpdatedAt: Date | null): boolean {
  if (!existingUpdatedAt) return true;
  const incoming = parseIsoOrNull(incomingIso);
  if (!incoming) return true;
  // Allow 1s clock skew favor incoming mutation on tie
  return incoming.getTime() >= existingUpdatedAt.getTime() - 1000;
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const user = auth.user;
  const canOffice = user.role === "OWNER" || user.role === "OFFICE";
  const canPayroll = user.role === "OWNER" || (user.role === "OFFICE" && user.canViewPayroll);

  try {
    const parsedReq = await parseSyncRequestBody(request);
    if ("error" in parsedReq) return parsedReq.error;
    const body = parsedReq.body;
    const sinceDate = parseIsoOrNull(body.since);
    const mutations: JsonRecord =
      body.mutations && typeof body.mutations === "object" && !Array.isArray(body.mutations)
        ? (body.mutations as JsonRecord)
        : {};
    const appliedCounts: Record<string, number> = {
      projects: 0,
      formulaOverrides: 0,
      customSystems: 0,
      priceOverrides: 0,
      contacts: 0,
      documents: 0,
      employees: 0,
      payrollRuns: 0,
      expenses: 0,
      whtCerts: 0,
      companyProfileDiscounts: 0,
      inventoryItems: 0,
      stockTransactions: 0,
      toolItems: 0,
      toolCheckouts: 0,
    };
    const appliedProjectIds: string[] = [];
    const rejectedProjectIds: string[] = [];
    const appliedStockTxnIds: string[] = [];
    const rejectedStockTxnIds: string[] = [];
    const appliedToolItemIds: string[] = [];
    const appliedToolCheckoutIds: string[] = [];
    const rejectedToolCheckoutIds: string[] = [];
    const rekeyedNumbers: Record<string, string> = {};
    const rekeyedDocIds: string[] = [];
    const reconciledDocIds: string[] = [];
    const rekeyedExpIds: string[] = [];
    const rekeyedWhtIds: string[] = [];
    const rekeyedRunIds: string[] = [];
    const rekeyedStkIds: string[] = [];
    const touchedInventoryItemIds: string[] = [];
    const touchedToolItemIds: string[] = [];
    const rekeyedToolCheckoutIds: string[] = [];
    const staleContactIds: string[] = [];
    const staleEmployeeIds: string[] = [];
    const staleFormulaIds: string[] = [];
    const staleSystemIds: string[] = [];
    const stalePriceKeys: string[] = [];

    // 1. Projects (all roles can push field measurements; STAFF cannot overwrite pricing/costs,
    //    cannot soft-delete projects, and cannot mutate QUOTED/COMPLETED projects)
    if (Array.isArray(mutations.projects)) {
      for (const raw of mutations.projects) {
        if (!isPlainObject(raw)) continue;
        const p = raw;
        const id = String(p.id ?? "").trim();
        if (!id) continue;
        const incomingDeletedAt = parseIsoOrNull(p.deletedAt);
        const rawItemsJson =
          typeof p.itemsJson === "string" ? p.itemsJson : JSON.stringify(p.itemsJson ?? []);

        const projOutcome = await prisma.$transaction(
          async (tx) => {
            await tx.$executeRaw`
              SELECT pg_advisory_xact_lock(hashtext(${`erp_proj:${id}`})::bigint)
            `;
            const existing = await tx.erpSyncProject.findUnique({
              where: { id },
              select: { updatedAt: true, status: true, deletedAt: true },
            });

            const isFieldOnlyPush = !canOffice || p.fieldOnly === true;

            if (isFieldOnlyPush) {
              // If a STAFF user deleted a local-only project that never existed on the server,
              // acknowledge it as applied so the local soft-delete tombstone can be purged cleanly.
              if (!existing && incomingDeletedAt !== null) {
                return "ack_deleted_local" as const;
              }
              // STAFF / fieldOnly RBAC: cannot soft-delete existing server projects and cannot mutate QUOTED/COMPLETED/deleted projects
              if (
                incomingDeletedAt !== null ||
                (existing &&
                  (existing.deletedAt !== null ||
                    existing.status === "QUOTED" ||
                    existing.status === "COMPLETED"))
              ) {
                return "rejected" as const;
              }
            }

            if (!isIncomingNewer(p.updatedAt, existing?.updatedAt ?? null)) {
              return existing ? ("lww_stale" as const) : ("skipped" as const);
            }

            if (isFieldOnlyPush) {
              const staffFieldData = {
                localDeviceId: p.localDeviceId ? String(p.localDeviceId) : null,
                name: String(p.name ?? "โปรเจกต์หน้างาน"),
                note: String(p.note ?? ""),
                customerName: String(p.customerName ?? ""),
                customerPhone: String(p.customerPhone ?? ""),
                customerAddress: String(p.customerAddress ?? ""),
                customerContactId: p.customerContactId ? String(p.customerContactId) : null,
                itemsJson: sanitizeItemsJsonForStaff(rawItemsJson),
              };

              if (existing) {
                // Atomic status/deletedAt guard prevents TOCTOU against concurrent Web conversion/delete
                const updated = await tx.erpSyncProject.updateMany({
                  where: {
                    id,
                    deletedAt: null,
                    status: { notIn: ["QUOTED", "COMPLETED"] },
                  },
                  data: staffFieldData,
                });
                if (updated.count === 0) {
                  return "rejected" as const;
                }
              } else {
                await tx.erpSyncProject.create({
                  data: {
                    id,
                    ...staffFieldData,
                    status: "DRAFT",
                    pricingConfigJson: "{}",
                    costSummaryJson: "{}",
                    materialCost: 0,
                    glassCost: 0,
                    hardwareCost: 0,
                    laborCost: 0,
                    profitPercent: 25,
                    sellingSubtotal: 0,
                    vatEnabled: true,
                    grandTotal: 0,
                    deletedAt: null,
                    createdById: user.id,
                  },
                });
              }
            } else {
              const officeData = {
                localDeviceId: p.localDeviceId ? String(p.localDeviceId) : null,
                name: String(p.name ?? "โปรเจกต์หน้างาน"),
                note: String(p.note ?? ""),
                customerName: String(p.customerName ?? ""),
                customerPhone: String(p.customerPhone ?? ""),
                customerAddress: String(p.customerAddress ?? ""),
                customerContactId: p.customerContactId ? String(p.customerContactId) : null,
                itemsJson: rawItemsJson,
                deletedAt: incomingDeletedAt,
                status: String(p.status ?? "DRAFT"),
                pricingConfigJson:
                  typeof p.pricingConfigJson === "string"
                    ? p.pricingConfigJson
                    : JSON.stringify(p.pricingConfigJson ?? {}),
                costSummaryJson:
                  typeof p.costSummaryJson === "string"
                    ? p.costSummaryJson
                    : JSON.stringify(p.costSummaryJson ?? {}),
                materialCost: round2(Math.max(0, parseFiniteNumber(p.materialCost, 0))),
                glassCost: round2(Math.max(0, parseFiniteNumber(p.glassCost, 0))),
                hardwareCost: round2(Math.max(0, parseFiniteNumber(p.hardwareCost, 0))),
                laborCost: round2(Math.max(0, parseFiniteNumber(p.laborCost, 0))),
                profitPercent: round2(Math.max(0, parseFiniteNumber(p.profitPercent, 25))),
                sellingSubtotal: round2(Math.max(0, parseFiniteNumber(p.sellingSubtotal, 0))),
                vatEnabled: p.vatEnabled !== false,
                grandTotal: round2(Math.max(0, parseFiniteNumber(p.grandTotal, 0))),
              };

              await tx.erpSyncProject.upsert({
                where: { id },
                create: { id, ...officeData, createdById: user.id },
                update: officeData,
              });
            }

            return "applied" as const;
          },
          { maxWait: 10000, timeout: 15000 }
        );

        if (projOutcome === "ack_deleted_local") {
          if (!appliedProjectIds.includes(id)) {
            appliedProjectIds.push(id);
          }
          continue;
        }
        if (projOutcome === "rejected" || projOutcome === "lww_stale") {
          if (!rejectedProjectIds.includes(id)) {
            rejectedProjectIds.push(id);
          }
          continue;
        }
        if (projOutcome === "skipped") continue;

        appliedCounts.projects++;
        if (!appliedProjectIds.includes(id)) {
          appliedProjectIds.push(id);
        }
      }
    }

    // 2. Formula Overrides / Custom Systems / Price Overrides (OWNER & OFFICE push)
    // Batch-prefetch existing timestamps in 1 query per entity type so large initial
    // pushes never hit serverless timeouts (even on legacy APKs pushing 700+ cached rows).
    if (canOffice && Array.isArray(mutations.formulaOverrides) && mutations.formulaOverrides.length > 0) {
      const validFormulas: Array<{ f: JsonRecord; patternId: string }> = [];
      for (const raw of mutations.formulaOverrides) {
        if (!isPlainObject(raw)) continue;
        const patternId = String(raw.patternId ?? "").trim();
        if (!patternId) continue;
        validFormulas.push({ f: raw, patternId });
      }
      if (validFormulas.length > 0) {
        const existingRows = await prisma.erpFormulaOverride.findMany({
          where: { patternId: { in: Array.from(new Set(validFormulas.map((x) => x.patternId))) } },
          select: { patternId: true, updatedAt: true, formulaJson: true, deletedAt: true },
        });
        const existingMap = new Map(existingRows.map((r) => [r.patternId, r]));
        const toUpsert: Array<{
          patternId: string;
          formulaJson: string;
          deletedAt: Date | null;
        }> = [];
        for (const { f, patternId } of validFormulas) {
          const existing = existingMap.get(patternId) ?? null;
          if (!isIncomingNewer(f.updatedAt, existing?.updatedAt ?? null)) {
            if (existing && !staleFormulaIds.includes(patternId)) {
              staleFormulaIds.push(patternId);
            }
            continue;
          }
          const nextFormulaJson =
            typeof f.formulaJson === "string"
              ? f.formulaJson
              : JSON.stringify(f.formulaJson ?? {});
          const nextDeletedAt = parseIsoOrNull(f.deletedAt);
          if (
            existing &&
            existing.formulaJson === nextFormulaJson &&
            Boolean(existing.deletedAt) === Boolean(nextDeletedAt)
          ) {
            continue;
          }
          toUpsert.push({
            patternId,
            formulaJson: nextFormulaJson,
            deletedAt: nextDeletedAt,
          });
        }
        for (let i = 0; i < toUpsert.length; i += 20) {
          const batch = toUpsert.slice(i, i + 20);
          await prisma.$transaction(
            batch.map((item) =>
              prisma.erpFormulaOverride.upsert({
                where: { patternId: item.patternId },
                create: {
                  patternId: item.patternId,
                  formulaJson: item.formulaJson,
                  updatedById: user.id,
                  deletedAt: item.deletedAt,
                },
                update: {
                  formulaJson: item.formulaJson,
                  updatedById: user.id,
                  deletedAt: item.deletedAt,
                },
              })
            )
          );
          appliedCounts.formulaOverrides += batch.length;
        }
      }
    }

    if (canOffice && Array.isArray(mutations.customSystems) && mutations.customSystems.length > 0) {
      const validSystems: Array<{ s: JsonRecord; id: string }> = [];
      for (const raw of mutations.customSystems) {
        if (!isPlainObject(raw)) continue;
        const id = String(raw.id ?? "").trim();
        if (!id) continue;
        validSystems.push({ s: raw, id });
      }
      if (validSystems.length > 0) {
        const existingRows = await prisma.erpCustomSystem.findMany({
          where: { id: { in: Array.from(new Set(validSystems.map((x) => x.id))) } },
          select: { id: true, updatedAt: true },
        });
        const existingMap = new Map(existingRows.map((r) => [r.id, r.updatedAt]));
        const ops = [];
        for (const { s, id } of validSystems) {
          const existingUpd = existingMap.get(id) ?? null;
          if (!isIncomingNewer(s.updatedAt, existingUpd)) {
            if (existingUpd && !staleSystemIds.includes(id)) {
              staleSystemIds.push(id);
            }
            continue;
          }
          const profileImagesJsonValue =
            s.profileImagesJson !== undefined
              ? typeof s.profileImagesJson === "string"
                ? s.profileImagesJson
                : JSON.stringify(s.profileImagesJson ?? {})
              : undefined;
          const baseData = {
            categoryId:
              typeof s.categoryId === "string" && s.categoryId.trim() && s.categoryId.trim() !== "custom"
                ? s.categoryId.trim()
                : "cat2_pattana",
            brandId: String(s.brandId ?? "custom"),
            brandTitle: String(s.brandTitle ?? "Custom"),
            priceBrandKey: String(s.priceBrandKey ?? "CUSTOM"),
            systemTitle: String(s.systemTitle ?? "ระบบกำหนดเอง"),
            patternTitle: String(s.patternTitle ?? "รูปแบบกำหนดเอง"),
            patternSubtitle: String(s.patternSubtitle ?? ""),
            tableMode: String(s.tableMode ?? "standardMultiRow"),
            auxType: String(s.auxType ?? "none"),
            auxLabel: s.auxLabel ? String(s.auxLabel) : null,
            formulaJson: typeof s.formulaJson === "string" ? s.formulaJson : JSON.stringify(s.formulaJson ?? {}),
            enabled: s.enabled !== false,
            updatedById: user.id,
            deletedAt: parseIsoOrNull(s.deletedAt),
          };
          ops.push(
            prisma.erpCustomSystem.upsert({
              where: { id },
              create: {
                id,
                ...baseData,
                brandLogoPath: s.brandLogoPath ? String(s.brandLogoPath) : null,
                patternImagePath: s.patternImagePath ? String(s.patternImagePath) : null,
                profileImagesJson: profileImagesJsonValue ?? "{}",
              },
              update: {
                ...baseData,
                ...(s.brandLogoPath !== undefined && {
                  brandLogoPath: s.brandLogoPath ? String(s.brandLogoPath) : null,
                }),
                ...(s.patternImagePath !== undefined && {
                  patternImagePath: s.patternImagePath ? String(s.patternImagePath) : null,
                }),
                ...(profileImagesJsonValue !== undefined && {
                  profileImagesJson: profileImagesJsonValue,
                }),
              },
            })
          );
        }
        for (let i = 0; i < ops.length; i += 15) {
          const batch = ops.slice(i, i + 15);
          await prisma.$transaction(batch);
          appliedCounts.customSystems += batch.length;
        }
      }
    }

    if (canOffice && Array.isArray(mutations.priceOverrides) && mutations.priceOverrides.length > 0) {
      const validPrices: Array<{ p: JsonRecord; key: string }> = [];
      for (const raw of mutations.priceOverrides) {
        if (!isPlainObject(raw)) continue;
        const key = String(raw.key ?? "").trim();
        if (!key) continue;
        validPrices.push({ p: raw, key });
      }
      if (validPrices.length > 0) {
        const existingRows = await prisma.erpPriceOverride.findMany({
          where: { key: { in: Array.from(new Set(validPrices.map((x) => x.key))) } },
          select: { key: true, updatedAt: true, payloadJson: true, deletedAt: true },
        });
        const existingMap = new Map(existingRows.map((r) => [r.key, r]));
        const toUpsert: Array<{
          key: string;
          kind: string;
          payloadJson: string;
          deletedAt: Date | null;
        }> = [];
        for (const { p, key } of validPrices) {
          const existing = existingMap.get(key) ?? null;
          if (!isIncomingNewer(p.updatedAt, existing?.updatedAt ?? null)) {
            if (existing && !stalePriceKeys.includes(key)) {
              stalePriceKeys.push(key);
            }
            continue;
          }
          const nextPayloadJson =
            typeof p.payloadJson === "string"
              ? p.payloadJson
              : JSON.stringify(p.payloadJson ?? {});
          const nextDeletedAt = parseIsoOrNull(p.deletedAt);
          // Skip no-op re-uploads when payload & deletion state are identical
          if (
            existing &&
            existing.payloadJson === nextPayloadJson &&
            Boolean(existing.deletedAt) === Boolean(nextDeletedAt)
          ) {
            continue;
          }
          toUpsert.push({
            key,
            kind: String(p.kind ?? "PROFILE"),
            payloadJson: nextPayloadJson,
            deletedAt: nextDeletedAt,
          });
        }
        for (let i = 0; i < toUpsert.length; i += 40) {
          const batch = toUpsert.slice(i, i + 40);
          await prisma.$transaction(
            batch.map((item) =>
              prisma.erpPriceOverride.upsert({
                where: { key: item.key },
                create: {
                  key: item.key,
                  kind: item.kind,
                  payloadJson: item.payloadJson,
                  updatedById: user.id,
                  deletedAt: item.deletedAt,
                },
                update: {
                  kind: item.kind,
                  payloadJson: item.payloadJson,
                  updatedById: user.id,
                  deletedAt: item.deletedAt,
                },
              })
            )
          );
          appliedCounts.priceOverrides += batch.length;
        }
      }
    }

    // 3. Contacts (OWNER & OFFICE)
    if (canOffice && Array.isArray(mutations.contacts)) {
      for (const raw of mutations.contacts) {
        if (!isPlainObject(raw)) continue;
        const c = raw;
        const id = String(c.id ?? "").trim();
        if (!id) continue;
        const existing = await prisma.erpContact.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(c.updatedAt, existing?.updatedAt ?? null)) {
          if (existing && !staleContactIds.includes(id)) staleContactIds.push(id);
          continue;
        }

        const data = {
          contactType: String(c.contactType ?? "CUSTOMER"),
          code: String(c.code ?? ""),
          name: String(c.name ?? ""),
          branchName: String(c.branchName ?? "สำนักงานใหญ่"),
          taxId: String(c.taxId ?? ""),
          address: String(c.address ?? ""),
          contactName: String(c.contactName ?? ""),
          phone: String(c.phone ?? ""),
          email: String(c.email ?? ""),
          note: String(c.note ?? ""),
          deletedAt: parseIsoOrNull(c.deletedAt),
        };
        await prisma.erpContact.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.contacts++;
      }
    }

    // FK existence caches (positive hits only so newly upserted parents in earlier sections are always visible)
    const knownProjectIds = new Set<string>();
    const knownContactIds = new Set<string>();
    const knownExpenseIds = new Set<string>();

    const resolveExistingProjectId = async (rawId: unknown): Promise<string | null> => {
      const candidate = rawId ? String(rawId).trim() : "";
      if (!candidate) return null;
      if (knownProjectIds.has(candidate)) return candidate;
      const found = await prisma.erpSyncProject.findUnique({
        where: { id: candidate },
        select: { id: true },
      });
      if (found) {
        knownProjectIds.add(candidate);
        return candidate;
      }
      return null;
    };

    const resolveExistingContactId = async (rawId: unknown): Promise<string | null> => {
      const candidate = rawId ? String(rawId).trim() : "";
      if (!candidate) return null;
      if (knownContactIds.has(candidate)) return candidate;
      const found = await prisma.erpContact.findUnique({
        where: { id: candidate },
        select: { id: true },
      });
      if (found) {
        knownContactIds.add(candidate);
        return candidate;
      }
      return null;
    };

    const resolveExistingExpenseId = async (rawId: unknown): Promise<string | null> => {
      const candidate = rawId ? String(rawId).trim() : "";
      if (!candidate) return null;
      if (knownExpenseIds.has(candidate)) return candidate;
      const found = await prisma.erpExpense.findUnique({
        where: { id: candidate },
        select: { id: true },
      });
      if (found) {
        knownExpenseIds.add(candidate);
        return candidate;
      }
      return null;
    };

    // 4. Sales & PO Documents (OWNER & OFFICE) — P0-2 Auto-Rekey + sequence sync + FK validation + payment reconciliation
    if (canOffice && Array.isArray(mutations.documents)) {
      const syncedChildParentRefs: Array<{
        rootQtId: string | null;
        parentDocId: string | null;
        selfDocId?: string;
        selfDocType?: string;
        fallbackParentDocId?: string | null;
      }> = [];

      for (const raw of mutations.documents) {
        if (!isPlainObject(raw)) continue;
        const d = raw;
        const id = String(d.id ?? "").trim();
        const incomingDocNumber = String(d.docNumber ?? "").trim();
        const docType = String(d.docType ?? "QT").trim().toUpperCase() || "QT";
        const rawIssueDate = typeof d.issueDate === "string" ? d.issueDate.trim() : "";
        const issueDate = rawIssueDate || todayBangkokIso();
        if (!id || !incomingDocNumber) continue;

        const [validProjectId, validContactId] = await Promise.all([
          resolveExistingProjectId(d.projectId),
          resolveExistingContactId(d.contactId),
        ]);

        const nonFinancial = isNonFinancialDocType(docType);
        const rawItems = Array.isArray(d.items)
          ? d.items.filter((it): it is JsonRecord => isPlainObject(it))
          : [];
        const docVatMode = nonFinancial ? "NO_VAT" : String(d.vatMode ?? "EXCLUDE_VAT");
        const docVatRate = nonFinancial ? 0 : Math.max(0, parseFiniteNumber(d.vatRate, 7));
        const docWhtRate = nonFinancial ? 0 : Math.max(0, parseFiniteNumber(d.whtRate, 3));
        const docDiscountValue = nonFinancial ? 0 : Math.max(0, parseFiniteNumber(d.discountValue, 0));
        const docWhtEnabled = nonFinancial ? false : Boolean(d.whtEnabled);
        const calc = calculateDocumentTotals({
          items: rawItems.map((it) => ({
            quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
            unitPrice: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
            discount: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.discount, 0)),
          })),
          vatMode: docVatMode,
          vatRate: docVatRate,
          discountType: String(d.discountType ?? "AMOUNT"),
          discountValue: docDiscountValue,
          whtEnabled: docWhtEnabled,
          whtRate: docWhtRate,
        });

        const incomingPaid = nonFinancial
          ? 0
          : round2(Math.max(0, parseFiniteNumber(d.paidAmount, 0)));
        const incomingDeletedAt = parseIsoOrNull(d.deletedAt);
        const ALLOWED_SYNC_DOC_STATUSES = new Set([
          "DRAFT",
          "PENDING",
          "APPROVED",
          "PARTIAL",
          "COMPLETED",
          "CANCELLED",
        ]);
        const parsedRawStatus = String(d.status ?? "PENDING").trim().toUpperCase();
        const normalizedRawStatus =
          parsedRawStatus === "PAID"
            ? "COMPLETED"
            : ALLOWED_SYNC_DOC_STATUSES.has(parsedRawStatus)
            ? parsedRawStatus
            : "PENDING";
        const rawStatus = incomingDeletedAt !== null ? "CANCELLED" : normalizedRawStatus;
        const isPayableNonRc =
          docType === "QT" || docType === "BL" || docType === "TIV" || docType === "INV";
        const parentDocId = d.parentDocId
          ? String(d.parentDocId)
          : d.sourceDocId
          ? String(d.sourceDocId)
          : null;
        const rootQtId = d.rootQtId ? String(d.rootQtId) : null;

        let txOutcome:
          | {
              skipped: true;
              lwwStale: boolean;
              reconciled: false;
              parentSyncRef: null;
              rekeyedFrom: null;
              finalDocNumber: string;
            }
          | {
              skipped: false;
              lwwStale: false;
              reconciled: boolean;
              parentSyncRef: { rootQtId: string | null; parentDocId: string | null } | null;
              rekeyedFrom: string | null;
              finalDocNumber: string;
            }
          | null = null;

        for (let docAttempt = 0; docAttempt < 3; docAttempt++) {
          try {
            txOutcome = await prisma.$transaction(
              async (tx) => {
                // Serialize concurrent sync pushes (including new-doc creates) per document ID
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_doc:${id}`})::bigint)
                `;

                const existing = await tx.erpDocument.findUnique({
                  where: { id },
                  select: {
                    updatedAt: true,
                    docNumber: true,
                    showStamp: true,
                    parentDocId: true,
                    rootQtId: true,
                    customerSignature: true,
                    customerSignedName: true,
                    customerSignedAt: true,
                    delivererSignature: true,
                    delivererSignedName: true,
                    delivererSignedAt: true,
                  },
                });
                if (!isIncomingNewer(d.updatedAt, existing?.updatedAt ?? null)) {
                  return {
                    skipped: true as const,
                    lwwStale: Boolean(existing),
                    reconciled: false as const,
                    parentSyncRef: null,
                    rekeyedFrom: null,
                    finalDocNumber: incomingDocNumber,
                  };
                }

                let existingPaySum = 0;
                if (existing) {
                  // Also lock the document row FOR UPDATE so concurrent Web payments/PATCH serialize cleanly
                  await tx.$queryRaw`
                    SELECT id FROM "erp_documents" WHERE id = ${id} FOR UPDATE
                  `;
                  const existingPayments = await tx.erpDocumentPayment.findMany({
                    where: { documentId: id },
                    select: { amount: true },
                  });
                  existingPaySum = round2(
                    existingPayments.reduce((acc, p) => acc + p.amount, 0)
                  );
                }

                let finalDocNumber = incomingDocNumber;
                let rekeyedFrom: string | null = null;
                const conflict = await tx.erpDocument.findUnique({
                  where: { docNumber: finalDocNumber },
                  select: { id: true },
                });
                if ((conflict && conflict.id !== id) || docAttempt > 0) {
                  rekeyedFrom = incomingDocNumber;
                  finalDocNumber =
                    existing && existing.docNumber && docAttempt === 0
                      ? existing.docNumber
                      : await nextDocNumber(docType, issueDate, tx);
                }

                let effectivePaid = incomingPaid;
                let effectiveStatus = rawStatus;
                let deltaPayAmount = 0;

                if (docType === "RC") {
                  if (incomingDeletedAt === null && rawStatus !== "CANCELLED") {
                    effectiveStatus = "COMPLETED";
                    effectivePaid = calc.grandTotal;
                  } else {
                    effectiveStatus = "CANCELLED";
                    effectivePaid = 0;
                  }
                } else if (isPayableNonRc) {
                  if (incomingDeletedAt === null && rawStatus !== "CANCELLED") {
                    const cappedIncomingPaid =
                      calc.grandTotal > 0 ? Math.min(incomingPaid, calc.grandTotal) : 0;
                    effectivePaid = Math.max(cappedIncomingPaid, existingPaySum);
                    if (cappedIncomingPaid > existingPaySum + 0.005) {
                      deltaPayAmount = round2(cappedIncomingPaid - existingPaySum);
                    }
                    if (effectivePaid > 0.005) {
                      effectiveStatus =
                        effectivePaid >= calc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";
                    }
                  } else {
                    effectiveStatus = "CANCELLED";
                    effectivePaid = existingPaySum;
                  }
                } else if (incomingDeletedAt === null && rawStatus !== "CANCELLED") {
                  const cappedIncomingPaid =
                    calc.grandTotal > 0 ? Math.min(incomingPaid, calc.grandTotal) : 0;
                  effectivePaid = Math.max(cappedIncomingPaid, existingPaySum);
                  if (effectivePaid > 0.005) {
                    effectiveStatus =
                      effectivePaid >= calc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";
                  }
                } else {
                  effectiveStatus = "CANCELLED";
                  effectivePaid = existingPaySum;
                }

                const resolvedCustomerSignature =
                  d.customerSignature !== undefined
                    ? sanitizeHandoverSignatureDataUrl(d.customerSignature)
                    : (existing?.customerSignature ?? "");
                const resolvedCustomerSignedName =
                  d.customerSignedName !== undefined
                    ? sanitizeHandoverSignerName(d.customerSignedName)
                    : (existing?.customerSignedName ?? "");
                const resolvedCustomerSignedAt =
                  d.customerSignedAt !== undefined
                    ? sanitizeHandoverSignedDate(d.customerSignedAt)
                    : (existing?.customerSignedAt ?? "");
                const resolvedDelivererSignature =
                  d.delivererSignature !== undefined
                    ? sanitizeHandoverSignatureDataUrl(d.delivererSignature)
                    : (existing?.delivererSignature ?? "");
                const resolvedDelivererSignedName =
                  d.delivererSignedName !== undefined
                    ? sanitizeHandoverSignerName(d.delivererSignedName)
                    : (existing?.delivererSignedName ?? "");
                const resolvedDelivererSignedAt =
                  d.delivererSignedAt !== undefined
                    ? sanitizeHandoverSignedDate(d.delivererSignedAt)
                    : (existing?.delivererSignedAt ?? "");

                if (
                  docType === "HO" &&
                  incomingDeletedAt === null &&
                  effectiveStatus !== "CANCELLED" &&
                  resolvedCustomerSignature &&
                  (effectiveStatus === "PENDING" || effectiveStatus === "DRAFT")
                ) {
                  effectiveStatus = "COMPLETED";
                }

                const docData = {
                  docType,
                  docNumber: finalDocNumber,
                  issueDate,
                  dueDate:
                    String(d.dueDate ?? "").trim() ||
                    (docType === "HO" && resolvedCustomerSignature
                      ? resolvedCustomerSignedAt || todayBangkokIso()
                      : ""),
                  referenceNo: String(d.referenceNo ?? ""),
                  parentDocId,
                  rootQtId,
                  projectId: validProjectId,
                  contactId: validContactId,
                  customerName: String(d.customerName ?? ""),
                  customerTaxId: String(d.customerTaxId ?? ""),
                  customerBranch: String(d.customerBranch ?? "สำนักงานใหญ่"),
                  customerAddress: String(d.customerAddress ?? ""),
                  customerPhone: String(d.customerPhone ?? ""),
                  projectName: String(d.projectName ?? ""),
                  installmentNo: parseOptionalPositiveInt(d.installmentNo),
                  installmentTotal: parseOptionalPositiveInt(d.installmentTotal),
                  installmentLabel: String(d.installmentLabel ?? ""),
                  installmentPercent: parseOptionalNonNegativeFloat(d.installmentPercent),
                  vatMode: docVatMode,
                  vatRate: docVatRate,
                  discountType: String(d.discountType ?? "AMOUNT"),
                  discountValue: docDiscountValue,
                  discountAmount: calc.discountAmount,
                  subtotal: calc.subtotal,
                  afterDiscount: calc.afterDiscount,
                  priceBeforeVat: calc.priceBeforeVat,
                  vatAmount: calc.vatAmount,
                  grandTotal: calc.grandTotal,
                  whtEnabled: docWhtEnabled,
                  whtRate: docWhtRate,
                  whtAmount: calc.whtAmount,
                  netPayable: calc.netPayable,
                  bahtText: nonFinancial ? "" : calc.bahtText,
                  showStamp:
                    d.showStamp !== undefined
                      ? Boolean(d.showStamp)
                      : (existing?.showStamp ?? true),
                  notes: String(d.notes ?? ""),
                  paymentTerms: String(d.paymentTerms ?? ""),
                  internalRemark: String(d.internalRemark ?? ""),
                  customerSignature: resolvedCustomerSignature,
                  customerSignedName: resolvedCustomerSignedName,
                  customerSignedAt: resolvedCustomerSignedAt,
                  delivererSignature: resolvedDelivererSignature,
                  delivererSignedName: resolvedDelivererSignedName,
                  delivererSignedAt: resolvedDelivererSignedAt,
                  deletedAt: incomingDeletedAt,
                  status: effectiveStatus,
                  paidAmount: effectivePaid,
                };

                await tx.erpDocument.upsert({
                  where: { id },
                  create: { id, ...docData, createdById: user.id },
                  update: docData,
                });
                await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
                if (rawItems.length > 0) {
                  await tx.erpDocumentItem.createMany({
                    data: rawItems.map((it, idx) => ({
                      documentId: id,
                      sortOrder: idx,
                      itemCode: String(it.itemCode ?? ""),
                      description: String(it.description ?? ""),
                      subText: String(it.subText ?? ""),
                      imageUrl: normalizeWebImageUrl(
                        typeof it.imageUrl === "string" ? it.imageUrl : ""
                      ),
                      quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
                      unit: String(it.unit ?? "ชุด"),
                      unitPrice: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
                      discount: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.discount, 0)),
                      lineTotal: nonFinancial ? 0 : calc.itemTotals[idx] ?? 0,
                    })),
                  });
                }

                if (deltaPayAmount > 0.005) {
                  await tx.erpDocumentPayment.create({
                    data: {
                      documentId: id,
                      paymentDate: todayBangkokIso(),
                      amount: deltaPayAmount,
                      whtDeducted: 0,
                      netReceived: deltaPayAmount,
                      paymentMethod: "OTHER",
                      bankAccount: "",
                      referenceNo: "",
                      note: "รับเงินจากแอปมือถือ (Sync)",
                      createdById: user.id,
                    },
                  });
                }

                await syncDocSequenceForward(docType, finalDocNumber, tx);

                const resolvedRootQt = rootQtId ?? existing?.rootQtId ?? null;
                const resolvedParentDoc = parentDocId ?? existing?.parentDocId ?? null;
                let parentSyncRef: {
                  rootQtId: string | null;
                  parentDocId: string | null;
                  selfDocId?: string;
                  selfDocType?: string;
                  fallbackParentDocId?: string | null;
                } | null = null;
                if (!nonFinancial) {
                  if (incomingDeletedAt === null && effectiveStatus !== "CANCELLED") {
                    if (docType === "QT") {
                      parentSyncRef = {
                        rootQtId: id,
                        parentDocId: null,
                        selfDocId: id,
                        selfDocType: "QT",
                      };
                    } else if (docType === "BL" || docType === "INV") {
                      parentSyncRef = {
                        rootQtId: resolvedRootQt,
                        parentDocId: id,
                        selfDocId: id,
                        selfDocType: docType,
                        fallbackParentDocId: resolvedParentDoc,
                      };
                    } else {
                      parentSyncRef = { rootQtId: resolvedRootQt, parentDocId: resolvedParentDoc };
                    }
                  } else if (docType !== "QT") {
                    parentSyncRef = { rootQtId: resolvedRootQt, parentDocId: resolvedParentDoc };
                  }
                }

                return {
                  skipped: false as const,
                  lwwStale: false as const,
                  reconciled:
                    Math.abs(effectivePaid - incomingPaid) > 0.005 ||
                    effectiveStatus !== parsedRawStatus ||
                    deltaPayAmount > 0.005,
                  parentSyncRef,
                  rekeyedFrom,
                  finalDocNumber,
                };
              },
              { maxWait: 10000, timeout: 15000 }
            );
            break;
          } catch (docErr) {
            if (isPrismaUniqueConflict(docErr) && docAttempt < 2) {
              continue;
            }
            throw docErr;
          }
        }

        if (!txOutcome || txOutcome.skipped) {
          if (txOutcome?.lwwStale && !reconciledDocIds.includes(id)) {
            reconciledDocIds.push(id);
          }
          continue;
        }
        if (txOutcome.rekeyedFrom) {
          rekeyedNumbers[txOutcome.rekeyedFrom] = txOutcome.finalDocNumber;
          rekeyedDocIds.push(id);
        }
        if (txOutcome.reconciled && !reconciledDocIds.includes(id)) {
          reconciledDocIds.push(id);
        }
        if (
          txOutcome.parentSyncRef &&
          (txOutcome.parentSyncRef.rootQtId || txOutcome.parentSyncRef.parentDocId)
        ) {
          syncedChildParentRefs.push(txOutcome.parentSyncRef);
          for (const pid of [
            txOutcome.parentSyncRef.parentDocId,
            txOutcome.parentSyncRef.rootQtId,
          ]) {
            if (pid && !reconciledDocIds.includes(pid)) {
              reconciledDocIds.push(pid);
            }
          }
        }
        appliedCounts.documents++;
      }

      // Sync parent BL/INV and root QT status AFTER child transactions commit (prevents 40P01 AB/BA deadlock with /convert)
      if (syncedChildParentRefs.length > 0) {
        const seenParentPairs = new Set<string>();
        for (const ref of syncedChildParentRefs) {
          if (ref.selfDocType === "QT" && ref.selfDocId) {
            const activeQtChildren = await prisma.erpDocument.count({
              where: {
                deletedAt: null,
                status: { not: "CANCELLED" },
                OR: [{ rootQtId: ref.selfDocId }, { parentDocId: ref.selfDocId }],
                docType: { in: ["BL", "TIV", "RC"] },
              },
            });
            if (activeQtChildren === 0) continue;
            const pairKey = `|${ref.selfDocId}`;
            if (seenParentPairs.has(pairKey)) continue;
            seenParentPairs.add(pairKey);
            await syncParentQtStatus({ rootQtId: ref.selfDocId, parentDocId: null });
          } else if (
            (ref.selfDocType === "BL" || ref.selfDocType === "INV") &&
            ref.selfDocId
          ) {
            const activeBlChildren = await prisma.erpDocument.count({
              where: {
                deletedAt: null,
                status: { not: "CANCELLED" },
                parentDocId: ref.selfDocId,
                docType: { in: ["TIV", "RC"] },
              },
            });
            const effectiveRef =
              activeBlChildren > 0
                ? { rootQtId: ref.rootQtId, parentDocId: ref.selfDocId }
                : { rootQtId: ref.rootQtId, parentDocId: ref.fallbackParentDocId ?? null };
            const pairKey = `${effectiveRef.parentDocId ?? ""}|${effectiveRef.rootQtId ?? ""}`;
            if (pairKey === "|" || seenParentPairs.has(pairKey)) continue;
            seenParentPairs.add(pairKey);
            await syncParentQtStatus(effectiveRef);
          } else {
            const pairKey = `${ref.parentDocId ?? ""}|${ref.rootQtId ?? ""}`;
            if (pairKey === "|" || seenParentPairs.has(pairKey)) continue;
            seenParentPairs.add(pairKey);
            await syncParentQtStatus(ref);
          }
        }
      }
    }

    // 5. Expenses & WHT 50 Tawi (OWNER & OFFICE) — with P0-2 Auto-Rekey + sequence sync + FK validation
    if (canOffice && Array.isArray(mutations.expenses)) {
      for (const raw of mutations.expenses) {
        if (!isPlainObject(raw)) continue;
        const e = raw;
        const id = String(e.id ?? "").trim();
        const incomingExpNumber = String(e.expNumber ?? "").trim();
        const rawExpenseDate = typeof e.expenseDate === "string" ? e.expenseDate.trim() : "";
        const expenseDate = rawExpenseDate || todayBangkokIso();
        if (!id || !incomingExpNumber) continue;

        const validVendorContactId = await resolveExistingContactId(e.vendorContactId);
        const expVatMode = String(e.vatMode ?? "NO_VAT");
        const expVatRate = Math.max(0, parseFiniteNumber(e.vatRate, 7));
        const expWhtRate = Math.max(0, parseFiniteNumber(e.whtRate, 0));
        // INCLUDE_VAT requires totalAmount (gross); EXCLUDE_VAT / NO_VAT require amountBeforeVat
        const expAmount =
          expVatMode === "INCLUDE_VAT"
            ? parseFiniteNumber(
                e.totalAmount,
                parseFiniteNumber(e.amount, parseFiniteNumber(e.amountBeforeVat, 0))
              )
            : parseFiniteNumber(
                e.amountBeforeVat,
                parseFiniteNumber(e.amount, parseFiniteNumber(e.totalAmount, 0))
              );
        const calc = calculateExpenseTotals({
          amount: Math.max(0, expAmount),
          vatMode: expVatMode,
          vatRate: expVatRate,
          whtRate: expWhtRate,
        });

        let expOutcome: { skipped: boolean; lwwStale: boolean; rekeyedFrom: string | null; finalNum: string } | null = null;
        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            expOutcome = await prisma.$transaction(
              async (tx) => {
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_exp:${id}`})::bigint)
                `;
                const existing = await tx.erpExpense.findUnique({
                  where: { id },
                  select: { updatedAt: true, expNumber: true },
                });
                if (!isIncomingNewer(e.updatedAt, existing?.updatedAt ?? null)) {
                  return { skipped: true, lwwStale: Boolean(existing), rekeyedFrom: null, finalNum: incomingExpNumber };
                }

                let finalNum = incomingExpNumber;
                let rekeyedFrom: string | null = null;
                const conflict = await tx.erpExpense.findUnique({
                  where: { expNumber: finalNum },
                  select: { id: true },
                });
                if ((conflict && conflict.id !== id) || attempt > 0) {
                  rekeyedFrom = incomingExpNumber;
                  finalNum =
                    existing && existing.expNumber && attempt === 0
                      ? existing.expNumber
                      : await nextDocNumber("EXP", expenseDate, tx);
                }

                const data = {
                  expNumber: finalNum,
                  expenseDate,
                  vendorContactId: validVendorContactId,
                  vendorName: String(e.vendorName ?? ""),
                  vendorTaxId: String(e.vendorTaxId ?? ""),
                  vendorAddress: String(e.vendorAddress ?? ""),
                  category: String(e.category ?? "ค่าวัสดุอุปกรณ์"),
                  description: String(e.description ?? ""),
                  referenceNo: String(e.referenceNo ?? ""),
                  vatMode: expVatMode,
                  vatRate: expVatRate,
                  amountBeforeVat: calc.amountBeforeVat,
                  vatAmount: calc.vatAmount,
                  totalAmount: calc.totalAmount,
                  whtRate: expWhtRate,
                  whtAmount: calc.whtAmount,
                  netPaid: calc.netPaid,
                  paymentMethod: String(e.paymentMethod ?? "TRANSFER"),
                  status: String(e.status ?? "PAID"),
                  note: String(e.note ?? ""),
                  deletedAt: parseIsoOrNull(e.deletedAt),
                };
                await tx.erpExpense.upsert({
                  where: { id },
                  create: { id, ...data, createdById: user.id },
                  update: data,
                });
                await syncDocSequenceForward("EXP", finalNum, tx);
                return { skipped: false, lwwStale: false, rekeyedFrom, finalNum };
              },
              { maxWait: 10000, timeout: 15000 }
            );
            break;
          } catch (expErr) {
            if (isPrismaUniqueConflict(expErr) && attempt < 2) continue;
            throw expErr;
          }
        }
        if (!expOutcome || expOutcome.skipped) {
          if (expOutcome?.lwwStale && !rekeyedExpIds.includes(id)) {
            rekeyedExpIds.push(id);
          }
          continue;
        }
        if (expOutcome.rekeyedFrom) {
          rekeyedNumbers[expOutcome.rekeyedFrom] = expOutcome.finalNum;
          if (!rekeyedExpIds.includes(id)) rekeyedExpIds.push(id);
        }
        knownExpenseIds.add(id);
        appliedCounts.expenses++;
      }
    }

    if (canOffice && Array.isArray(mutations.whtCerts)) {
      for (const raw of mutations.whtCerts) {
        if (!isPlainObject(raw)) continue;
        const w = raw;
        const id = String(w.id ?? "").trim();
        const incomingCertNumber = String(w.certNumber ?? "").trim();
        const rawPayDate = typeof w.paymentDate === "string" ? w.paymentDate.trim() : "";
        const paymentDate = rawPayDate || todayBangkokIso();
        if (!id || !incomingCertNumber) continue;

        const [validPayeeContactId, validLinkedExpenseId] = await Promise.all([
          resolveExistingContactId(w.payeeContactId),
          resolveExistingExpenseId(w.linkedExpenseId),
        ]);

        const amountPaid = round2(Math.max(0, parseFiniteNumber(w.amountPaid, 0)));
        const whtRate = round2(Math.max(0, parseFiniteNumber(w.whtRate, 3)));
        const hasExplicitWhtAmount =
          w.whtAmount !== undefined &&
          w.whtAmount !== null &&
          typeof w.whtAmount !== "boolean" &&
          (typeof w.whtAmount !== "string" || w.whtAmount.trim() !== "") &&
          Number.isFinite(Number(w.whtAmount));
        const whtAmount = hasExplicitWhtAmount
          ? round2(Math.max(0, Number(w.whtAmount)))
          : round2(amountPaid * (whtRate / 100));

        let whtOutcome: { skipped: boolean; lwwStale: boolean; rekeyedFrom: string | null; finalNum: string } | null = null;
        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            whtOutcome = await prisma.$transaction(
              async (tx) => {
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_wht:${id}`})::bigint)
                `;
                const existing = await tx.erpWhtCertificate.findUnique({
                  where: { id },
                  select: { updatedAt: true, certNumber: true },
                });
                if (!isIncomingNewer(w.updatedAt, existing?.updatedAt ?? null)) {
                  return { skipped: true, lwwStale: Boolean(existing), rekeyedFrom: null, finalNum: incomingCertNumber };
                }

                let finalNum = incomingCertNumber;
                let rekeyedFrom: string | null = null;
                const conflict = await tx.erpWhtCertificate.findUnique({
                  where: { certNumber: finalNum },
                  select: { id: true },
                });
                if ((conflict && conflict.id !== id) || attempt > 0) {
                  rekeyedFrom = incomingCertNumber;
                  finalNum =
                    existing && existing.certNumber && attempt === 0
                      ? existing.certNumber
                      : await nextDocNumber("WT", paymentDate, tx);
                }

                const data = {
                  certNumber: finalNum,
                  bookNo: String(w.bookNo ?? ""),
                  seqNo: String(w.seqNo ?? ""),
                  formType: String(w.formType ?? "PND3"),
                  payeeContactId: validPayeeContactId,
                  payeeName: String(w.payeeName ?? ""),
                  payeeTaxId: String(w.payeeTaxId ?? ""),
                  payeeAddress: String(w.payeeAddress ?? ""),
                  paymentDate,
                  incomeTypeCode: String(w.incomeTypeCode ?? "40_8_SERVICE"),
                  incomeDescription: String(w.incomeDescription ?? "ค่าจ้างทำของ / ค่าบริการติดตั้ง"),
                  amountPaid,
                  whtRate,
                  whtAmount,
                  bahtText: thaiBahtText(whtAmount),
                  payerCondition: String(w.payerCondition ?? "WITHHOLD"),
                  linkedExpenseId: validLinkedExpenseId,
                  status: String(w.status ?? "ISSUED"),
                  note: String(w.note ?? ""),
                  deletedAt: parseIsoOrNull(w.deletedAt),
                };
                await tx.erpWhtCertificate.upsert({
                  where: { id },
                  create: { id, ...data, createdById: user.id },
                  update: data,
                });
                await syncDocSequenceForward("WT", finalNum, tx);
                return { skipped: false, lwwStale: false, rekeyedFrom, finalNum };
              },
              { maxWait: 10000, timeout: 15000 }
            );
            break;
          } catch (whtErr) {
            if (isPrismaUniqueConflict(whtErr) && attempt < 2) continue;
            throw whtErr;
          }
        }
        if (!whtOutcome || whtOutcome.skipped) {
          if (whtOutcome?.lwwStale && !rekeyedWhtIds.includes(id)) {
            rekeyedWhtIds.push(id);
          }
          continue;
        }
        if (whtOutcome.rekeyedFrom) {
          rekeyedNumbers[whtOutcome.rekeyedFrom] = whtOutcome.finalNum;
          if (!rekeyedWhtIds.includes(id)) rekeyedWhtIds.push(id);
        }
        appliedCounts.whtCerts++;
      }
    }

    // 6. Employees & Payroll Runs (canPayroll only) — with empCode soft-delete freeing & uniqueness loop
    if (canPayroll && Array.isArray(mutations.employees)) {
      for (const raw of mutations.employees) {
        if (!isPlainObject(raw)) continue;
        const emp = raw;
        const id = String(emp.id ?? "").trim();
        const incomingEmpCode = String(emp.empCode ?? "").trim();
        if (!id || !incomingEmpCode) continue;
        const incomingDeletedAt = parseIsoOrNull(emp.deletedAt);

        let empOutcome: { skipped: boolean; lwwStale: boolean } | null = null;
        for (let outerAttempt = 0; outerAttempt < 3; outerAttempt++) {
          try {
            empOutcome = await prisma.$transaction(
              async (tx) => {
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_emp:${id}`})::bigint)
                `;
                const existing = await tx.erpEmployee.findUnique({ where: { id }, select: { updatedAt: true } });
                if (!isIncomingNewer(emp.updatedAt, existing?.updatedAt ?? null)) {
                  return { skipped: true, lwwStale: Boolean(existing) };
                }

                let empCode = incomingEmpCode;
                if (incomingDeletedAt && !empCode.includes("__DEL_")) {
                  empCode = `${empCode}__DEL_${Date.now().toString(36).toUpperCase()}`;
                }

                const baseEmpCode = empCode;
                for (let attempt = outerAttempt; attempt < 25; attempt++) {
                  const codeConflict = await tx.erpEmployee.findUnique({
                    where: { empCode },
                    select: { id: true, deletedAt: true },
                  });
                  if (!codeConflict || codeConflict.id === id) break;

                  // If conflicting row is a legacy soft-deleted employee, free its empCode instead of mangling active employee
                  if (codeConflict.deletedAt && !incomingDeletedAt) {
                    const freed = `${baseEmpCode}__DEL_${Date.now().toString(36).toUpperCase()}_${attempt}`;
                    await tx.erpEmployee.update({
                      where: { id: codeConflict.id },
                      data: { empCode: freed },
                    });
                    break;
                  }

                  if (attempt === 0) {
                    empCode = `${baseEmpCode}-${id.slice(-3).toUpperCase()}`;
                  } else if (attempt < 15) {
                    empCode = `${baseEmpCode}-${id.slice(-4).toUpperCase()}-${attempt}`;
                  } else {
                    empCode = `${baseEmpCode}-${Date.now().toString(36).toUpperCase()}-${attempt}`;
                  }
                }

                const data = {
                  empCode,
                  fullName: String(emp.fullName ?? ""),
                  nickname: String(emp.nickname ?? ""),
                  idCardNo: String(emp.idCardNo ?? ""),
                  department: String(emp.department ?? "ประกอบติดตั้ง"),
                  position: String(emp.position ?? "ช่างอลูมิเนียม"),
                  phone: String(emp.phone ?? ""),
                  wageType: String(emp.wageType ?? "DAILY"),
                  baseWageRate: round2(Math.max(0, parseFiniteNumber(emp.baseWageRate, 500))),
                  paymentMethod: String(emp.paymentMethod ?? "TRANSFER"),
                  bankName: String(emp.bankName ?? ""),
                  bankAccountNo: String(emp.bankAccountNo ?? ""),
                  ssoEnabled: emp.ssoEnabled !== false,
                  isActive: incomingDeletedAt ? false : emp.isActive !== false,
                  startDate: String(emp.startDate ?? ""),
                  note: String(emp.note ?? ""),
                  deletedAt: incomingDeletedAt,
                };
                await tx.erpEmployee.upsert({
                  where: { id },
                  create: { id, ...data },
                  update: data,
                });
                return { skipped: false, lwwStale: false };
              },
              { maxWait: 10000, timeout: 15000 }
            );
            break;
          } catch (empErr) {
            if (isPrismaUniqueConflict(empErr) && outerAttempt < 2) continue;
            throw empErr;
          }
        }
        if (!empOutcome || empOutcome.skipped) {
          if (empOutcome?.lwwStale && !staleEmployeeIds.includes(id)) {
            staleEmployeeIds.push(id);
          }
          continue;
        }
        appliedCounts.employees++;
      }
    }

    // Two-way Payroll Runs push from Android APK (P1-3) — serialized per run ID with P2002 retry
    if (canPayroll && Array.isArray(mutations.payrollRuns)) {
      const companyCfg = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
      const ssoRate = companyCfg?.ssoRatePercent ?? 5;
      const monthlyCap = companyCfg?.ssoMonthlyCap ?? 750;

      for (const raw of mutations.payrollRuns) {
        if (!isPlainObject(raw)) continue;
        const run = raw;
        const id = String(run.id ?? "").trim();
        const incomingRunCode = String(run.runCode ?? "").trim();
        const rawPeriodEnd = typeof run.periodEnd === "string" ? run.periodEnd.trim() : "";
        const periodEnd = rawPeriodEnd || todayBangkokIso();
        if (!id || !incomingRunCode) continue;

        const rawItems = Array.isArray(run.items)
          ? run.items.filter((it): it is JsonRecord => isPlainObject(it))
          : [];
        const dedupedByEmp = new Map<string, JsonRecord>();
        for (const it of rawItems) {
          const empId = String(it.employeeId ?? "").trim();
          if (!empId) continue;
          dedupedByEmp.set(empId, it);
        }

        let runOutcome: { skipped: boolean; lwwStale: boolean; rekeyedFrom: string | null; finalCode: string } | null = null;
        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            runOutcome = await prisma.$transaction(
              async (tx) => {
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_pr:${id}`})::bigint)
                `;
                const existing = await tx.erpPayrollRun.findUnique({
                  where: { id },
                  select: { updatedAt: true, runCode: true },
                });
                if (!isIncomingNewer(run.updatedAt, existing?.updatedAt ?? null)) {
                  return { skipped: true, lwwStale: Boolean(existing), rekeyedFrom: null, finalCode: incomingRunCode };
                }

                let runCode = incomingRunCode;
                let rekeyedFrom: string | null = null;
                const codeConflict = await tx.erpPayrollRun.findUnique({ where: { runCode }, select: { id: true } });
                if ((codeConflict && codeConflict.id !== id) || attempt > 0) {
                  rekeyedFrom = incomingRunCode;
                  runCode =
                    existing && existing.runCode && attempt === 0
                      ? existing.runCode
                      : await nextDocNumber("PR", periodEnd, tx);
                }

                const priorMonthlySso = await getPriorMonthlySsoMap(periodEnd, id, tx);

                let totalGross = 0;
                let totalAdditions = 0;
                let totalDeductions = 0;
                let totalSso = 0;
                let totalNetPay = 0;

                const computedItems: Array<{
                  employeeId: string;
                  empCode: string;
                  employeeName: string;
                  nickname: string;
                  department: string;
                  wageType: string;
                  paymentMethod: string;
                  bankName: string;
                  bankAccountNo: string;
                  workDays: number;
                  wageRate: number;
                  basePay: number;
                  otAmount: number;
                  allowanceAmount: number;
                  otherAddAmount: number;
                  advanceDeduct: number;
                  absenceDeduct: number;
                  otherDeduct: number;
                  ssoEnabled: boolean;
                  ssoManualOverride: boolean;
                  ssoEmployee: number;
                  ssoEmployer: number;
                  grossPay: number;
                  netPay: number;
                  note: string;
                }> = [];

                for (const [empId, it] of dedupedByEmp.entries()) {
                  const empExists = await tx.erpEmployee.findUnique({ where: { id: empId }, select: { id: true } });
                  if (!empExists) continue;

                  const workDays = Math.max(0, parseFiniteNumber(it.workDays, 0));
                  const wageRate = Math.max(0, parseFiniteNumber(it.wageRate, 0));
                  const otAmount = Math.max(0, parseFiniteNumber(it.otAmount, 0));
                  const allowanceAmount = Math.max(0, parseFiniteNumber(it.allowanceAmount, 0));
                  const otherAddAmount = Math.max(0, parseFiniteNumber(it.otherAddAmount, 0));
                  const advanceDeduct = Math.max(0, parseFiniteNumber(it.advanceDeduct, 0));
                  const absenceDeduct = Math.max(0, parseFiniteNumber(it.absenceDeduct, 0));
                  const otherDeduct = Math.max(0, parseFiniteNumber(it.otherDeduct, 0));
                  const ssoManualAmount = Math.max(0, parseFiniteNumber(it.ssoEmployee, 0));
                  const remainingMonthlyCap = Math.max(0, round2(monthlyCap - (priorMonthlySso[empId] || 0)));

                  const calc = calculatePayrollItem({
                    wageType: String(it.wageType ?? "DAILY"),
                    workDays,
                    wageRate,
                    otAmount,
                    allowanceAmount,
                    otherAddAmount,
                    advanceDeduct,
                    absenceDeduct,
                    otherDeduct,
                    ssoEnabled: it.ssoEnabled !== false,
                    ssoRatePercent: ssoRate,
                    ssoCapForRun: remainingMonthlyCap,
                    ssoManualOverride: Boolean(it.ssoManualOverride),
                    ssoManualAmount,
                  });
                  totalGross = round2(totalGross + calc.grossPay);
                  totalAdditions = round2(totalAdditions + calc.totalAdditions);
                  totalDeductions = round2(totalDeductions + calc.totalDeductions);
                  totalSso = round2(totalSso + calc.ssoEmployee);
                  totalNetPay = round2(totalNetPay + calc.netPay);
                  computedItems.push({
                    employeeId: empId,
                    empCode: String(it.empCode ?? ""),
                    employeeName: String(it.employeeName ?? ""),
                    nickname: String(it.nickname ?? ""),
                    department: String(it.department ?? ""),
                    wageType: String(it.wageType ?? "DAILY"),
                    paymentMethod: it.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
                    bankName: String(it.bankName ?? ""),
                    bankAccountNo: String(it.bankAccountNo ?? ""),
                    workDays,
                    wageRate,
                    basePay: calc.basePay,
                    otAmount,
                    allowanceAmount,
                    otherAddAmount,
                    advanceDeduct,
                    absenceDeduct,
                    otherDeduct,
                    ssoEnabled: it.ssoEnabled !== false,
                    ssoManualOverride: Boolean(it.ssoManualOverride),
                    ssoEmployee: calc.ssoEmployee,
                    ssoEmployer: calc.ssoEmployer,
                    grossPay: calc.grossPay,
                    netPay: calc.netPay,
                    note: String(it.note ?? ""),
                  });
                }

                const runData = {
                  runCode,
                  title: String(run.title ?? runCode),
                  cycleType: String(run.cycleType ?? "SECOND_HALF"),
                  periodStart: String(run.periodStart ?? periodEnd),
                  periodEnd,
                  payDate: String(run.payDate ?? periodEnd),
                  paymentChannel: String(run.paymentChannel ?? "ALL"),
                  status: String(run.status ?? "DRAFT"),
                  totalGross,
                  totalAdditions,
                  totalDeductions,
                  totalSso,
                  totalNetPay,
                  note: String(run.note ?? ""),
                  deletedAt: parseIsoOrNull(run.deletedAt),
                };

                await tx.erpPayrollRun.upsert({
                  where: { id },
                  create: { id, ...runData, createdById: user.id },
                  update: runData,
                });
                await tx.erpPayrollItem.deleteMany({ where: { payrollRunId: id } });
                if (computedItems.length > 0) {
                  await tx.erpPayrollItem.createMany({
                    data: computedItems.map((ci) => ({ payrollRunId: id, ...ci })),
                    skipDuplicates: true,
                  });
                }
                await syncDocSequenceForward("PR", runCode, tx);
                return { skipped: false, lwwStale: false, rekeyedFrom, finalCode: runCode };
              },
              { maxWait: 10000, timeout: 20000 }
            );
            break;
          } catch (runErr) {
            if (isPrismaUniqueConflict(runErr) && attempt < 2) continue;
            throw runErr;
          }
        }
        if (!runOutcome || runOutcome.skipped) {
          if (runOutcome?.lwwStale && !rekeyedRunIds.includes(id)) {
            rekeyedRunIds.push(id);
          }
          continue;
        }
        if (runOutcome.rekeyedFrom) {
          rekeyedNumbers[runOutcome.rekeyedFrom] = runOutcome.finalCode;
          if (!rekeyedRunIds.includes(id)) rekeyedRunIds.push(id);
        }
        appliedCounts.payrollRuns++;
      }
    }

    // 7. Company Profile Dealer Discounts (OWNER & OFFICE 2-way sync with LWW guard)
    if (
      canOffice &&
      mutations.companyProfileDiscounts !== undefined &&
      mutations.companyProfileDiscounts !== null
    ) {
      let rawDiscountsPayload: unknown = mutations.companyProfileDiscounts;
      let discountsUpdatedAt: unknown = mutations.companyProfileDiscountsUpdatedAt;
      if (
        isPlainObject(mutations.companyProfileDiscounts) &&
        "discounts" in mutations.companyProfileDiscounts &&
        isPlainObject(mutations.companyProfileDiscounts.discounts)
      ) {
        rawDiscountsPayload = mutations.companyProfileDiscounts.discounts;
        if (discountsUpdatedAt === undefined) {
          discountsUpdatedAt = mutations.companyProfileDiscounts.updatedAt;
        }
      }

      const sanitizedDiscounts = sanitizeProfileDiscounts(rawDiscountsPayload);
      if (sanitizedDiscounts !== null) {
        const existingCompany = await prisma.erpCompanyProfile.findUnique({
          where: { id: "default" },
          select: { updatedAt: true },
        });
        if (isIncomingNewer(discountsUpdatedAt, existingCompany?.updatedAt ?? null)) {
          const serialized = JSON.stringify(sanitizedDiscounts);
          await prisma.erpCompanyProfile.upsert({
            where: { id: "default" },
            create: { id: "default", profileDiscountsJson: serialized },
            update: { profileDiscountsJson: serialized },
          });
          appliedCounts.companyProfileDiscounts++;
        }
      }
    }

    // 8. Hardware Inventory Items metadata (OWNER & OFFICE 2-way sync; NEVER overwrite qtyOnHand on update!)
    if (
      canOffice &&
      Array.isArray(mutations.inventoryItems) &&
      mutations.inventoryItems.length > 0
    ) {
      await ensureHardwareInventorySeeded();
      for (const raw of mutations.inventoryItems) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const it = raw as JsonRecord;
        const id = String(it.id ?? "").trim();
        const incomingSkuCode = String(it.skuCode ?? "").trim().toUpperCase();
        if (!id || !incomingSkuCode) continue;

        let invOutcome: { skipped: boolean; lwwStale: boolean } | null = null;
        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            invOutcome = await prisma.$transaction(
              async (tx) => {
                await tx.$executeRaw`
                  SELECT pg_advisory_xact_lock(hashtext(${`erp_inv:${id}`})::bigint)
                `;
                const existing = await tx.erpInventoryItem.findUnique({
                  where: { id },
                  select: { updatedAt: true, isCustom: true },
                });
                if (!isIncomingNewer(it.updatedAt, existing?.updatedAt ?? null)) {
                  return { skipped: true, lwwStale: Boolean(existing) };
                }

                let skuCode = incomingSkuCode;
                const incomingDeletedAt = parseIsoOrNull(it.deletedAt);
                const allowDelete = existing ? existing.isCustom : Boolean(it.isCustom);
                const effectiveDeletedAt = allowDelete ? incomingDeletedAt : null;

                if (effectiveDeletedAt && !skuCode.includes("__DEL_")) {
                  skuCode = `${skuCode}__DEL_${Date.now().toString(36).toUpperCase()}`;
                }

                const skuConflict = await tx.erpInventoryItem.findUnique({
                  where: { skuCode },
                  select: { id: true },
                });
                if ((skuConflict && skuConflict.id !== id) || attempt > 0) {
                  const oldSku = skuCode;
                  skuCode = `${skuCode}-${id.slice(-4).toUpperCase()}${attempt > 0 ? `-${attempt}` : ""}`;
                  const skuConflict2 = await tx.erpInventoryItem.findUnique({
                    where: { skuCode },
                    select: { id: true },
                  });
                  if (skuConflict2 && skuConflict2.id !== id) {
                    skuCode = `${oldSku}-${Date.now().toString(36).toUpperCase()}-${attempt}`;
                  }
                }

                const metaData = {
                  skuCode,
                  rateKey: String(it.rateKey ?? ""),
                  name: String(it.name ?? skuCode),
                  brand: String(it.brand ?? "OTHER"),
                  subCategory: String(it.subCategory ?? "ทั่วไป"),
                  colorNote: String(it.colorNote ?? ""),
                  unit: String(it.unit ?? "ชิ้น"),
                  unitCost: round2(Math.max(0, parseFiniteNumber(it.unitCost, 0))),
                  minStock: round2(Math.max(0, parseFiniteNumber(it.minStock, 0))),
                  location: String(it.location ?? ""),
                  imageUrl: normalizeWebImageUrl(
                    typeof it.imageUrl === "string" ? it.imageUrl : ""
                  ),
                  isCustom: existing ? existing.isCustom : Boolean(it.isCustom),
                  isActive: effectiveDeletedAt ? false : it.isActive !== false,
                  note: String(it.note ?? ""),
                  deletedAt: effectiveDeletedAt,
                };

                await tx.erpInventoryItem.upsert({
                  where: { id },
                  create: { id, ...metaData, qtyOnHand: 0 },
                  update: metaData,
                });
                return { skipped: false, lwwStale: false };
              },
              { maxWait: 10000, timeout: 15000 }
            );
            break;
          } catch (invErr) {
            if (isPrismaUniqueConflict(invErr) && attempt < 2) continue;
            throw invErr;
          }
        }
        if (!invOutcome || invOutcome.skipped) {
          if (invOutcome?.lwwStale && !touchedInventoryItemIds.includes(id)) {
            touchedInventoryItemIds.push(id);
          }
          continue;
        }
        appliedCounts.inventoryItems++;
        if (!touchedInventoryItemIds.includes(id)) {
          touchedInventoryItemIds.push(id);
        }
      }
    }

    // 9. Stock Ledger Transactions (Idempotent offline-first push; RBAC enforced)
    if (
      Array.isArray(mutations.stockTransactions) &&
      mutations.stockTransactions.length > 0
    ) {
      await ensureHardwareInventorySeeded();
      for (const raw of mutations.stockTransactions) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const t = raw as JsonRecord;
        const id = String(t.id ?? "").trim();
        const itemId = String(t.itemId ?? "").trim();
        if (!id || !itemId) continue;

        const rawTxnType = String(t.txnType ?? "").trim().toUpperCase();
        if (!["IN", "OUT", "ADJUST", "RETURN"].includes(rawTxnType)) {
          if (!rejectedStockTxnIds.includes(id)) rejectedStockTxnIds.push(id);
          if (!touchedInventoryItemIds.includes(itemId)) touchedInventoryItemIds.push(itemId);
          continue;
        }
        const txnType = normalizeStockTxnType(rawTxnType);

        // RBAC: STAFF may only push OUT or RETURN movements
        if (!canOffice && txnType !== "OUT" && txnType !== "RETURN") {
          if (!rejectedStockTxnIds.includes(id)) rejectedStockTxnIds.push(id);
          if (!touchedInventoryItemIds.includes(itemId)) touchedInventoryItemIds.push(itemId);
          continue;
        }

        const rawDelta = parseFiniteNumber(t.qtyDelta, Number.NaN);
        if (!Number.isFinite(rawDelta)) {
          if (!rejectedStockTxnIds.includes(id)) rejectedStockTxnIds.push(id);
          if (!touchedInventoryItemIds.includes(itemId)) touchedInventoryItemIds.push(itemId);
          continue;
        }
        const qtyDelta =
          txnType === "IN" || txnType === "RETURN"
            ? round2(Math.abs(rawDelta))
            : txnType === "OUT"
            ? round2(-Math.abs(rawDelta))
            : round2(rawDelta);
        if (qtyDelta === 0 && txnType !== "ADJUST") {
          if (!rejectedStockTxnIds.includes(id)) rejectedStockTxnIds.push(id);
          if (!touchedInventoryItemIds.includes(itemId)) touchedInventoryItemIds.push(itemId);
          continue;
        }

        const rawUnitCost = canOffice ? parseFiniteNumber(t.unitCost, Number.NaN) : Number.NaN;
        const unitCost =
          canOffice && Number.isFinite(rawUnitCost) && rawUnitCost >= 0
            ? round2(rawUnitCost)
            : undefined;
        const updateUnitCost = canOffice ? Boolean(t.updateUnitCost) : false;
        const incomingTxnNumber =
          typeof t.txnNumber === "string" ? t.txnNumber.trim() : "";

        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            const res = await prisma.$transaction((tx) =>
              applyStockMovementTx(tx, {
                id,
                txnNumber:
                  attempt === 0 && incomingTxnNumber ? incomingTxnNumber : undefined,
                itemId,
                txnType,
                qtyDelta,
                unitCost,
                updateUnitCost,
                refType: normalizeStockRefType(t.refType),
                refId: t.refId ? String(t.refId) : null,
                refNumber: String(t.refNumber ?? ""),
                note: String(t.note ?? ""),
                actorName: String(t.actorName ?? user.displayName),
                transactedAt:
                  typeof t.transactedAt === "string" && t.transactedAt.trim()
                    ? t.transactedAt.trim()
                    : todayBangkokIso(),
                createdById: user.id,
              })
            );

            if (!appliedStockTxnIds.includes(id)) {
              appliedStockTxnIds.push(id);
            }
            if (!res.skipped) {
              appliedCounts.stockTransactions++;
            }
            if (!touchedInventoryItemIds.includes(itemId)) {
              touchedInventoryItemIds.push(itemId);
            }
            const effectiveRekeyedFrom =
              res.rekeyedFrom ??
              (incomingTxnNumber && res.transaction.txnNumber !== incomingTxnNumber
                ? incomingTxnNumber
                : null);
            if (effectiveRekeyedFrom) {
              rekeyedNumbers[effectiveRekeyedFrom] = res.transaction.txnNumber;
              if (!rekeyedStkIds.includes(res.transaction.id)) {
                rekeyedStkIds.push(res.transaction.id);
              }
            } else if (res.skipped && !rekeyedStkIds.includes(res.transaction.id)) {
              rekeyedStkIds.push(res.transaction.id);
            }
            break;
          } catch (stkErr) {
            if (isPrismaUniqueConflict(stkErr) && attempt < 2) {
              continue;
            }
            if (stkErr instanceof ApiHttpError && stkErr.status === 404) {
              if (!rejectedStockTxnIds.includes(id)) {
                rejectedStockTxnIds.push(id);
              }
            }
            console.warn("[api/sync/bundle] Skipping stockTransaction:", id, stkErr);
            break;
          }
        }
      }
    }

    // 10. Shop Tool Items metadata (OWNER & OFFICE 2-way LWW sync)
    if (
      canOffice &&
      Array.isArray(mutations.toolItems) &&
      mutations.toolItems.length > 0
    ) {
      for (const raw of mutations.toolItems) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const it = raw as JsonRecord;
        const id = String(it.id ?? "").trim();
        if (!id) continue;
        const cleanedCode = String(it.toolCode ?? "")
          .trim()
          .toUpperCase()
          .replace(/[^A-Z0-9\-_]/g, "");
        const incomingCode =
          cleanedCode || `TOOL-${id.replace(/[^A-Za-z0-9]/g, "").slice(-6).toUpperCase() || "ITEM"}`;

        let toolOutcome: { skipped: boolean; lwwStale: boolean } | null = null;
        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            toolOutcome = await prisma.$transaction(async (tx) => {
              await tx.$executeRaw`
                SELECT pg_advisory_xact_lock(hashtext(${`erp_tool:${id}`})::bigint)
              `;
              const existing = await tx.erpToolItem.findUnique({
                where: { id },
                select: { updatedAt: true },
              });
              if (!isIncomingNewer(it.updatedAt, existing?.updatedAt ?? null)) {
                return { skipped: true, lwwStale: Boolean(existing) };
              }

              let toolCode = incomingCode;
              const incomingDeletedAt = parseIsoOrNull(it.deletedAt);
              if (incomingDeletedAt && !toolCode.includes("__DEL_")) {
                toolCode = `${toolCode}__DEL_${Date.now().toString(36).toUpperCase()}`;
              }

              const codeConflict = await tx.erpToolItem.findUnique({
                where: { toolCode },
                select: { id: true },
              });
              if ((codeConflict && codeConflict.id !== id) || attempt > 0) {
                toolCode = `${toolCode}-${id.slice(-4).toUpperCase()}${attempt > 0 ? `-${attempt}` : ""}`;
              }

              const metaData = {
                toolCode,
                name: String(it.name ?? toolCode).trim() || toolCode,
                category: String(it.category ?? "เครื่องมือไฟฟ้า").trim() || "เครื่องมือไฟฟ้า",
                brandModel: String(it.brandModel ?? "").trim(),
                unit: String(it.unit ?? "เครื่อง").trim() || "เครื่อง",
                totalQty: round2(Math.max(0, parseFiniteNumber(it.totalQty, 1))),
                maintenanceQty: round2(
                  Math.max(0, parseFiniteNumber(it.maintenanceQty, 0))
                ),
                location: String(it.location ?? "").trim(),
                imageUrl: normalizeWebImageUrl(
                  typeof it.imageUrl === "string" ? it.imageUrl : ""
                ),
                isActive: incomingDeletedAt ? false : it.isActive !== false,
                note: String(it.note ?? "").trim(),
                deletedAt: incomingDeletedAt,
              };

              await tx.erpToolItem.upsert({
                where: { id },
                create: { id, ...metaData, checkedOutQty: 0 },
                update: metaData,
              });
              if (existing) {
                await recomputeToolCheckedOutQtyTx(tx, id);
              }
              return { skipped: false, lwwStale: false };
            }, { maxWait: 10000, timeout: 15000 });
            break;
          } catch (tErr) {
            if (isPrismaUniqueConflict(tErr) && attempt < 2) continue;
            console.warn("[api/sync/bundle] Skipping toolItem:", id, tErr);
            break;
          }
        }

        if (!toolOutcome) {
          continue;
        }
        if (!appliedToolItemIds.includes(id)) {
          appliedToolItemIds.push(id);
        }
        if (toolOutcome.skipped) {
          if (toolOutcome.lwwStale && !touchedToolItemIds.includes(id)) {
            touchedToolItemIds.push(id);
          }
          continue;
        }
        appliedCounts.toolItems++;
        if (!touchedToolItemIds.includes(id)) {
          touchedToolItemIds.push(id);
        }
      }
    }

    // 11. Shop Tool Checkouts & Returns (All roles: OWNER, OFFICE, STAFF)
    if (
      Array.isArray(mutations.toolCheckouts) &&
      mutations.toolCheckouts.length > 0
    ) {
      const slipRekeyMap = new Map<string, string>();
      for (const raw of mutations.toolCheckouts) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const c = raw as JsonRecord;
        const id = String(c.id ?? "").trim();
        const toolId = String(c.toolId ?? "").trim();
        const borrowerName = String(c.borrowerName ?? "").trim();
        if (!id || !toolId || !borrowerName) continue;

        for (let attempt = 0; attempt < 3; attempt++) {
          try {
            const chkRes = await prisma.$transaction(async (tx) => {
              await tx.$executeRaw`
                SELECT pg_advisory_xact_lock(hashtext(${`erp_tool:${toolId}`})::bigint)
              `;
              const toolExists = await tx.erpToolItem.findUnique({
                where: { id: toolId },
                select: { id: true, totalQty: true, maintenanceQty: true },
              });
              if (!toolExists) {
                return { notFound: true as const };
              }

              const existing = await tx.erpToolCheckout.findUnique({
                where: { id },
              });
              if (
                existing &&
                !isIncomingNewer(c.updatedAt, existing.updatedAt)
              ) {
                return {
                  notFound: false as const,
                  skipped: true as const,
                  checkout: existing,
                  rekeyedFrom: null as string | null,
                };
              }

              const checkoutDate =
                typeof c.checkoutDate === "string" &&
                /^\d{4}-\d{2}-\d{2}$/.test(c.checkoutDate.trim())
                  ? c.checkoutDate.trim()
                  : todayBangkokIso();
              const incomingSlipNo = String(c.slipNo ?? "").trim();
              let checkoutNo = String(c.checkoutNo ?? "").trim();
              let slipNo = incomingSlipNo;
              let rekeyedFrom: string | null = null;

              if (existing) {
                checkoutNo = existing.checkoutNo;
                slipNo = existing.slipNo || incomingSlipNo || existing.checkoutNo;
              } else {
                // If an earlier line of this offline multi-item slip was rekeyed, keep same slipNo!
                if (incomingSlipNo && slipRekeyMap.has(incomingSlipNo)) {
                  const mappedSlip = slipRekeyMap.get(incomingSlipNo)!;
                  const lineSuffix = checkoutNo.startsWith(`${incomingSlipNo}-`)
                    ? checkoutNo.slice(incomingSlipNo.length)
                    : "";
                  rekeyedFrom = checkoutNo || incomingSlipNo;
                  slipNo = mappedSlip;
                  checkoutNo = lineSuffix ? `${mappedSlip}${lineSuffix}` : mappedSlip;
                }

                if (!checkoutNo || attempt > 0) {
                  if (checkoutNo) rekeyedFrom = checkoutNo;
                  const freshNo = await nextToolCheckoutNoTx(tx, checkoutDate);
                  checkoutNo = freshNo;
                  slipNo = freshNo;
                } else {
                  const conflict = await tx.erpToolCheckout.findUnique({
                    where: { checkoutNo },
                    select: { id: true },
                  });
                  if (conflict && conflict.id !== id) {
                    rekeyedFrom = checkoutNo;
                    const freshSlip = await nextToolCheckoutNoTx(tx, checkoutDate);
                    if (incomingSlipNo && checkoutNo.startsWith(`${incomingSlipNo}-`)) {
                      const suffix = checkoutNo.slice(incomingSlipNo.length);
                      slipRekeyMap.set(incomingSlipNo, freshSlip);
                      slipNo = freshSlip;
                      checkoutNo = `${freshSlip}${suffix}`;
                    } else {
                      if (incomingSlipNo) slipRekeyMap.set(incomingSlipNo, freshSlip);
                      slipNo = freshSlip;
                      checkoutNo = freshSlip;
                    }
                  } else {
                    const baseForSeq =
                      (slipNo || checkoutNo).replace(/-\d+$/, "");
                    await syncToolCheckoutSeqForwardTx(tx, baseForSeq);
                  }
                }
                if (!slipNo) {
                  slipNo = checkoutNo.replace(/-\d+$/, "") || checkoutNo;
                }
              }

              const qtyOut = round2(Math.max(0.01, parseFiniteNumber(c.qtyOut, 1)));
              const qtyReturned = round2(
                Math.min(qtyOut, Math.max(0, parseFiniteNumber(c.qtyReturned, 0)))
              );
              const isReturned =
                String(c.status ?? "OPEN").trim().toUpperCase() === "RETURNED" ||
                qtyReturned >= qtyOut - 1e-6;
              const returnCondition = normalizeToolReturnCondition(
                c.returnCondition
              );
              const incomingDamaged = round2(
                Math.max(0, parseFiniteNumber(c.damagedQty, 0))
              );
              const prevDamaged = existing ? round2(existing.damagedQty) : 0;
              const addedDamaged = round2(Math.max(0, incomingDamaged - prevDamaged));
              const incomingDeletedAt = canOffice
                ? parseIsoOrNull(c.deletedAt)
                : existing?.deletedAt ?? null;

              const incomingRecSig = sanitizeToolSignatureDataUrl(c.receiverSignature);
              const incomingIssSig = sanitizeToolSignatureDataUrl(c.issuerSignature);
              const incomingRetSig = sanitizeToolSignatureDataUrl(c.returnerSignature);
              const incomingRetRecSig = sanitizeToolSignatureDataUrl(
                c.returnReceiverSignature
              );
              const returnerName =
                String(c.returnerName ?? "").trim() ||
                existing?.returnerName ||
                "";

              const saved = await tx.erpToolCheckout.upsert({
                where: { id },
                create: {
                  id,
                  checkoutNo,
                  slipNo,
                  toolId,
                  status: isReturned ? "RETURNED" : "OPEN",
                  qtyOut,
                  qtyReturned: isReturned ? qtyOut : qtyReturned,
                  damagedQty: incomingDamaged,
                  borrowerId: c.borrowerId ? String(c.borrowerId) : null,
                  borrowerName,
                  returnerName,
                  projectId: c.projectId ? String(c.projectId) : null,
                  projectName: String(c.projectName ?? "").trim(),
                  checkoutDate,
                  dueDate: String(c.dueDate ?? "").trim(),
                  returnedDate: String(c.returnedDate ?? "").trim(),
                  returnCondition,
                  checkedOutBy:
                    String(c.checkedOutBy ?? "").trim() || user.displayName,
                  returnedBy: String(c.returnedBy ?? "").trim(),
                  receiverSignature: incomingRecSig,
                  issuerSignature: incomingIssSig,
                  returnerSignature: incomingRetSig,
                  returnReceiverSignature: incomingRetRecSig,
                  note: String(c.note ?? "").trim(),
                  returnNote: String(c.returnNote ?? "").trim(),
                  deletedAt: incomingDeletedAt,
                },
                update: {
                  slipNo,
                  status: isReturned ? "RETURNED" : "OPEN",
                  qtyOut,
                  qtyReturned: isReturned ? qtyOut : qtyReturned,
                  damagedQty: incomingDamaged,
                  borrowerId: c.borrowerId ? String(c.borrowerId) : null,
                  borrowerName,
                  returnerName,
                  projectId: c.projectId ? String(c.projectId) : null,
                  projectName: String(c.projectName ?? "").trim(),
                  checkoutDate,
                  dueDate: String(c.dueDate ?? "").trim(),
                  returnedDate: String(c.returnedDate ?? "").trim(),
                  returnCondition,
                  returnedBy: String(c.returnedBy ?? "").trim(),
                  receiverSignature:
                    c.receiverSignature !== undefined
                      ? incomingRecSig
                      : existing?.receiverSignature ?? "",
                  issuerSignature:
                    c.issuerSignature !== undefined
                      ? incomingIssSig
                      : existing?.issuerSignature ?? "",
                  returnerSignature:
                    c.returnerSignature !== undefined
                      ? incomingRetSig
                      : existing?.returnerSignature ?? "",
                  returnReceiverSignature:
                    c.returnReceiverSignature !== undefined
                      ? incomingRetRecSig
                      : existing?.returnReceiverSignature ?? "",
                  note: String(c.note ?? "").trim(),
                  returnNote: String(c.returnNote ?? "").trim(),
                  deletedAt: incomingDeletedAt,
                },
              });

              // If STAFF (not pushing toolItems) recorded a DAMAGED/LOST return offline, reflect delta on tool
              if (!canOffice && addedDamaged > 0) {
                if (returnCondition === "LOST") {
                  await tx.erpToolItem.update({
                    where: { id: toolId },
                    data: {
                      totalQty: round2(
                        Math.max(0, toolExists.totalQty - addedDamaged)
                      ),
                    },
                  });
                } else if (returnCondition === "DAMAGED") {
                  await tx.erpToolItem.update({
                    where: { id: toolId },
                    data: {
                      maintenanceQty: round2(
                        toolExists.maintenanceQty + addedDamaged
                      ),
                    },
                  });
                }
              }

              await recomputeToolCheckedOutQtyTx(tx, toolId);
              return {
                notFound: false as const,
                skipped: false as const,
                checkout: saved,
                rekeyedFrom,
              };
            }, { maxWait: 10000, timeout: 15000 });

            if (chkRes.notFound) {
              if (!rejectedToolCheckoutIds.includes(id)) {
                rejectedToolCheckoutIds.push(id);
              }
              break;
            }
            if (!appliedToolCheckoutIds.includes(id)) {
              appliedToolCheckoutIds.push(id);
            }
            if (!chkRes.skipped) {
              appliedCounts.toolCheckouts++;
            }
            if (!touchedToolItemIds.includes(toolId)) {
              touchedToolItemIds.push(toolId);
            }
            if (chkRes.rekeyedFrom) {
              rekeyedNumbers[chkRes.rekeyedFrom] = chkRes.checkout.checkoutNo;
              if (!rekeyedToolCheckoutIds.includes(chkRes.checkout.id)) {
                rekeyedToolCheckoutIds.push(chkRes.checkout.id);
              }
            } else if (
              chkRes.skipped &&
              !rekeyedToolCheckoutIds.includes(chkRes.checkout.id)
            ) {
              rekeyedToolCheckoutIds.push(chkRes.checkout.id);
            }
            break;
          } catch (chkErr) {
            if (isPrismaUniqueConflict(chkErr) && attempt < 2) continue;
            console.warn("[api/sync/bundle] Skipping toolCheckout:", id, chkErr);
            break;
          }
        }
      }
    }

    const pushForceDeltaIds = {
      formulaOverrides: staleFormulaIds,
      customSystems: staleSystemIds,
      priceOverrides: stalePriceKeys,
      contacts: staleContactIds,
      documents: Array.from(new Set([...rekeyedDocIds, ...reconciledDocIds])),
      expenses: rekeyedExpIds,
      whtCerts: rekeyedWhtIds,
      employees: staleEmployeeIds,
      payrollRuns: rekeyedRunIds,
      inventoryItems: touchedInventoryItemIds,
      stockTransactions: rekeyedStkIds,
      toolItems: touchedToolItemIds,
      toolCheckouts: rekeyedToolCheckoutIds,
    };

    // Fast-path pushOnly batch mode: skip Pull Delta queries completely
    if (body.pushOnly === true) {
      return NextResponse.json({
        ok: true,
        pushOnly: true,
        serverTime: new Date().toISOString(),
        user,
        appliedCounts,
        appliedProjectIds,
        rejectedProjectIds,
        appliedStockTxnIds,
        rejectedStockTxnIds,
        appliedToolItemIds,
        appliedToolCheckoutIds,
        rejectedToolCheckoutIds,
        forceDeltaIds: pushForceDeltaIds,
        rekeyedNumbers,
      });
    }

    // ─── PULL DELTA (Byte-Budgeted Keyset-Paginated) ──────────
    const supportsToolPagination = body.supportsToolPagination === true;
    const pullCursor =
      typeof body.pullCursor === "string" && body.pullCursor.trim().length > 0
        ? body.pullCursor.trim()
        : null;
    const toolPullCursor =
      supportsToolPagination &&
      typeof body.toolPullCursor === "string" &&
      body.toolPullCursor.trim().length > 0
        ? body.toolPullCursor.trim()
        : null;
    const snapshotDate = parseIsoOrNull(body.snapshotAt) ?? new Date();
    const snapshotIso = snapshotDate.toISOString();
    const excludeProjectIds = Array.isArray(body.excludeProjectIds)
      ? Array.from(
          new Set(
            body.excludeProjectIds
              .map((x) => (typeof x === "string" ? x.trim() : ""))
              .filter((x) => x.length > 0)
          )
        )
      : [];
    const forceIncludeProjectIds = Array.from(
      new Set([
        ...rejectedProjectIds,
        ...(Array.isArray(body.rejectedProjectIds)
          ? body.rejectedProjectIds
              .map((x) => (typeof x === "string" ? x.trim() : ""))
              .filter((x) => x.length > 0)
          : []),
      ])
    );

    const reqForceDelta: JsonRecord =
      body.forceDeltaIds && typeof body.forceDeltaIds === "object" && !Array.isArray(body.forceDeltaIds)
        ? (body.forceDeltaIds as JsonRecord)
        : {};
    const mergeForceIds = (local: string[], key: string) =>
      Array.from(new Set([...local, ...parseStringIdList(reqForceDelta[key])]));
    const forceToolIds = mergeForceIds(touchedToolItemIds, "toolItems");

    const updatedFilter = sinceDate ? { updatedAt: { gt: sinceDate } } : {};
    const projectUpdatedAtFilter = sinceDate
      ? { gt: sinceDate, lte: snapshotDate }
      : { lte: snapshotDate };
    const projectIdFilter: { gt?: string; notIn?: string[] } = {};
    if (pullCursor) {
      projectIdFilter.gt = pullCursor;
    }
    if (excludeProjectIds.length > 0) {
      projectIdFilter.notIn = excludeProjectIds;
    }
    const projectWhere = {
      updatedAt: projectUpdatedAtFilter,
      ...(Object.keys(projectIdFilter).length > 0 ? { id: projectIdFilter } : {}),
    };

    const toolPaginatedBaseWhere =
      sinceDate && forceToolIds.length > 0
        ? { OR: [{ updatedAt: projectUpdatedAtFilter }, { id: { in: forceToolIds } }] }
        : { updatedAt: projectUpdatedAtFilter };

    // Page 2+: pull remaining projects and/or toolItems only; skip other entities and return company: null
    if (pullCursor !== null || toolPullCursor !== null) {
      const [rawProjects, rawTools] = await Promise.all([
        pullCursor !== null
          ? prisma.erpSyncProject.findMany({
              where: projectWhere,
              orderBy: { id: "asc" },
            })
          : Promise.resolve([] as SyncProjectRow[]),
        toolPullCursor !== null
          ? prisma.erpToolItem.findMany({
              where: {
                AND: [toolPaginatedBaseWhere, { id: { gt: toolPullCursor } }],
              },
              orderBy: { id: "asc" },
            })
          : Promise.resolve([] as SyncToolItemRow[]),
      ]);
      const {
        pageProjects,
        hasMore: hasMoreProjects,
        nextCursor,
      } = pullCursor !== null
        ? paginateProjects(rawProjects, canOffice)
        : { pageProjects: [] as SyncProjectRow[], hasMore: false, nextCursor: null };
      const {
        pageToolItems,
        hasMoreTools,
        nextToolCursor,
      } = toolPullCursor !== null
        ? paginateToolItems(rawTools)
        : { pageToolItems: [] as SyncToolItemRow[], hasMoreTools: false, nextToolCursor: null };

      return NextResponse.json({
        ok: true,
        serverTime: snapshotIso,
        snapshotAt: snapshotIso,
        hasMore: hasMoreProjects || hasMoreTools,
        nextCursor,
        hasMoreTools,
        nextToolCursor,
        user,
        company: null,
        appliedCounts,
        appliedProjectIds,
        rejectedProjectIds,
        appliedStockTxnIds,
        rejectedStockTxnIds,
        appliedToolItemIds,
        appliedToolCheckoutIds,
        rejectedToolCheckoutIds,
        rekeyedNumbers,
        delta: {
          projects: pageProjects,
          formulaOverrides: [],
          customSystems: [],
          priceOverrides: [],
          contacts: [],
          documents: [],
          employees: [],
          payrollRuns: [],
          expenses: [],
          whtCerts: [],
          inventoryItems: [],
          stockTransactions: [],
          toolItems: pageToolItems,
          toolCheckouts: [],
        },
      });
    }

    // Page 1: pull non-project entities + first byte-budgeted page of projects & toolItems
    await ensureHardwareInventorySeeded();

    const forceFormulaIds = mergeForceIds(staleFormulaIds, "formulaOverrides");
    const forceSystemIds = mergeForceIds(staleSystemIds, "customSystems");
    const forcePriceKeys = mergeForceIds(stalePriceKeys, "priceOverrides");
    const forceContactIds = mergeForceIds(staleContactIds, "contacts");
    const forceDeltaDocIds = mergeForceIds(
      Array.from(new Set([...rekeyedDocIds, ...reconciledDocIds])),
      "documents"
    );
    const forceExpIds = mergeForceIds(rekeyedExpIds, "expenses");
    const forceWhtIds = mergeForceIds(rekeyedWhtIds, "whtCerts");
    const forceEmpIds = mergeForceIds(staleEmployeeIds, "employees");
    const forceRunIds = mergeForceIds(rekeyedRunIds, "payrollRuns");
    const forceInvIds = mergeForceIds(touchedInventoryItemIds, "inventoryItems");
    const forceStkIds = mergeForceIds(rekeyedStkIds, "stockTransactions");
    const forceToolChkIds = mergeForceIds(rekeyedToolCheckoutIds, "toolCheckouts");

    const formulaWhere =
      sinceDate && forceFormulaIds.length > 0
        ? { OR: [updatedFilter, { patternId: { in: forceFormulaIds } }] }
        : updatedFilter;
    const sysWhere =
      sinceDate && forceSystemIds.length > 0
        ? { OR: [updatedFilter, { id: { in: forceSystemIds } }] }
        : updatedFilter;
    const priceWhere =
      sinceDate && forcePriceKeys.length > 0
        ? { OR: [updatedFilter, { key: { in: forcePriceKeys } }] }
        : updatedFilter;
    const invWhere =
      sinceDate && forceInvIds.length > 0
        ? { OR: [updatedFilter, { id: { in: forceInvIds } }] }
        : updatedFilter;
    const stkWhere = sinceDate
      ? {
          OR: [
            { createdAt: { gt: sinceDate } },
            ...(forceStkIds.length > 0 ? [{ id: { in: forceStkIds } }] : []),
          ],
        }
      : {};
    const toolWhere =
      sinceDate && forceToolIds.length > 0
        ? { OR: [updatedFilter, { id: { in: forceToolIds } }] }
        : updatedFilter;
    const toolChkWhere =
      sinceDate && forceToolChkIds.length > 0
        ? { OR: [updatedFilter, { id: { in: forceToolChkIds } }] }
        : updatedFilter;

    const [
      company,
      rawProjects,
      rawRejectedProjects,
      formulaOverrides,
      customSystems,
      priceOverrides,
      rawInventoryItems,
      rawStockTransactions,
      toolItems,
      toolCheckouts,
    ] = await Promise.all([
      prisma.erpCompanyProfile.upsert({
        where: { id: "default" },
        create: { id: "default" },
        update: {},
      }),
      prisma.erpSyncProject.findMany({ where: projectWhere, orderBy: { id: "asc" } }),
      forceIncludeProjectIds.length > 0
        ? prisma.erpSyncProject.findMany({
            where: { id: { in: forceIncludeProjectIds } },
            orderBy: { id: "asc" },
          })
        : Promise.resolve([] as SyncProjectRow[]),
      prisma.erpFormulaOverride.findMany({ where: formulaWhere }),
      prisma.erpCustomSystem.findMany({ where: sysWhere }),
      canOffice
        ? prisma.erpPriceOverride.findMany({ where: priceWhere })
        : Promise.resolve([]),
      prisma.erpInventoryItem.findMany({
        where: invWhere,
        orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
      }),
      prisma.erpStockTransaction.findMany({
        where: stkWhere,
        orderBy: { createdAt: "desc" },
        take: sinceDate ? 1000 : 300,
      }),
      prisma.erpToolItem.findMany({
        where: supportsToolPagination ? toolPaginatedBaseWhere : toolWhere,
        orderBy: supportsToolPagination
          ? { id: "asc" }
          : [{ category: "asc" }, { toolCode: "asc" }],
      }),
      prisma.erpToolCheckout.findMany({
        where: toolChkWhere,
        orderBy: [{ checkoutDate: "desc" }, { updatedAt: "desc" }],
        take: sinceDate ? 1000 : 400,
      }),
    ]);

    const inventoryItems = canOffice
      ? rawInventoryItems
      : rawInventoryItems.map((it) => ({ ...it, unitCost: 0 }));
    const stockTransactions = canOffice
      ? rawStockTransactions
      : rawStockTransactions.map((t) => ({ ...t, unitCost: 0 }));

    const { pageProjects, hasMore: hasMoreProjects, nextCursor } = paginateProjects(
      rawProjects,
      canOffice
    );
    const {
      pageToolItems,
      hasMoreTools,
      nextToolCursor,
    } = supportsToolPagination
      ? paginateToolItems(toolItems)
      : { pageToolItems: toolItems, hasMoreTools: false, nextToolCursor: null };
    const hasMore = hasMoreProjects || hasMoreTools;
    if (rawRejectedProjects.length > 0) {
      const existingPageIds = new Set(pageProjects.map((p) => p.id));
      for (const rp of rawRejectedProjects) {
        if (!existingPageIds.has(rp.id)) {
          pageProjects.push(sanitizeProjectForRole(rp, canOffice));
          existingPageIds.add(rp.id);
        }
      }
    }

    const contactWhere =
      forceContactIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceContactIds } }] }
        : updatedFilter;
    const docWhere =
      forceDeltaDocIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceDeltaDocIds } }] }
        : updatedFilter;
    const expWhere =
      forceExpIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceExpIds } }] }
        : updatedFilter;
    const whtWhere =
      forceWhtIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceWhtIds } }] }
        : updatedFilter;
    const empWhere =
      forceEmpIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceEmpIds } }] }
        : updatedFilter;
    const runWhere =
      forceRunIds.length > 0 && sinceDate
        ? { OR: [updatedFilter, { id: { in: forceRunIds } }] }
        : updatedFilter;

    const [contacts, documents, expenses, whtCerts] = canOffice
      ? await Promise.all([
          prisma.erpContact.findMany({ where: contactWhere, orderBy: { updatedAt: "desc" } }),
          prisma.erpDocument.findMany({
            where: docWhere,
            include: { items: { orderBy: { sortOrder: "asc" } }, payments: { orderBy: { paymentDate: "asc" } } },
            orderBy: { updatedAt: "desc" },
          }),
          prisma.erpExpense.findMany({ where: expWhere, orderBy: { updatedAt: "desc" } }),
          prisma.erpWhtCertificate.findMany({ where: whtWhere, orderBy: { updatedAt: "desc" } }),
        ])
      : [[], [], [], []];

    const [employees, payrollRuns] = canPayroll
      ? await Promise.all([
          prisma.erpEmployee.findMany({ where: empWhere, orderBy: { empCode: "asc" } }),
          prisma.erpPayrollRun.findMany({
            where: runWhere,
            include: { items: { orderBy: { empCode: "asc" } } },
            orderBy: { periodStart: "desc" },
          }),
        ])
      : [[], []];

    const pageForceDeltaIds = {
      formulaOverrides: forceFormulaIds,
      customSystems: forceSystemIds,
      priceOverrides: forcePriceKeys,
      contacts: forceContactIds,
      documents: forceDeltaDocIds,
      expenses: forceExpIds,
      whtCerts: forceWhtIds,
      employees: forceEmpIds,
      payrollRuns: forceRunIds,
      inventoryItems: forceInvIds,
      stockTransactions: forceStkIds,
      toolItems: forceToolIds,
      toolCheckouts: forceToolChkIds,
    };

    return NextResponse.json({
      ok: true,
      serverTime: snapshotIso,
      snapshotAt: snapshotIso,
      hasMore,
      nextCursor,
      hasMoreTools,
      nextToolCursor,
      user,
      company: sanitizeCompanyForRole(company, user.role),
      appliedCounts,
      appliedProjectIds,
      rejectedProjectIds,
      appliedStockTxnIds,
      rejectedStockTxnIds,
      appliedToolItemIds,
      appliedToolCheckoutIds,
      rejectedToolCheckoutIds,
      forceDeltaIds: pageForceDeltaIds,
      rekeyedNumbers,
      delta: {
        projects: pageProjects,
        formulaOverrides,
        customSystems,
        priceOverrides,
        contacts,
        documents,
        employees,
        payrollRuns,
        expenses,
        whtCerts,
        inventoryItems,
        stockTransactions,
        toolItems: pageToolItems,
        toolCheckouts,
      },
    });
  } catch (err) {
    console.error("[api/sync/bundle] Error:", err);
    return NextResponse.json({ error: "ซิงค์ข้อมูลไม่สำเร็จ" }, { status: 500 });
  }
}
