import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import {
  computeProjectSellingSubtotal,
  parseFiniteNumber,
  parseProfitBaseMode,
  round2,
} from "@/lib/erp-calc";
import { normalizeWebImageUrl, resolveWebPatternImage } from "@/lib/pattern-image-map";
import { extractProjectHardwareBom } from "@/lib/erp-inventory";
import {
  mapPrismaErrorResponse,
  parseJsonBody,
  sanitizeItemsJsonForStaff,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

function parseJsonObject(raw: unknown): Record<string, unknown> {
  if (raw && typeof raw === "object" && !Array.isArray(raw)) {
    return { ...(raw as Record<string, unknown>) };
  }
  if (typeof raw === "string" && raw.trim()) {
    try {
      const parsed: unknown = JSON.parse(raw);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        return { ...(parsed as Record<string, unknown>) };
      }
    } catch {
      return {};
    }
  }
  return {};
}

function stripFullItemFromItemsJson(itemsJson: string): string {
  try {
    const parsed: unknown = JSON.parse(itemsJson);
    if (!Array.isArray(parsed)) return itemsJson;
    const stripped = parsed.map((item) => {
      if (item && typeof item === "object" && !Array.isArray(item)) {
        const record = { ...(item as Record<string, unknown>) };
        delete record.fullItem;
        const patternId =
          typeof record.patternId === "string"
            ? record.patternId
            : typeof record.pattern_id === "string"
            ? record.pattern_id
            : "";
        const normalizedImg =
          normalizeWebImageUrl(typeof record.imageUrl === "string" ? record.imageUrl : "") ||
          resolveWebPatternImage(patternId);
        if (normalizedImg) {
          record.imageUrl = normalizedImg;
        }
        return record;
      }
      return item;
    });
    return JSON.stringify(stripped);
  } catch {
    return itemsJson;
  }
}

export async function GET(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const project = await prisma.erpSyncProject.findFirst({
    where: { id, deletedAt: null },
    include: {
      documents: {
        where: { deletedAt: null },
        orderBy: { createdAt: "desc" },
      },
    },
  });

  if (!project) {
    return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
  }

  // Extract hardware BOM BEFORE stripping bulky fullItem blobs
  const hardwareBom = extractProjectHardwareBom(project.itemsJson);

  const stockTxns = await prisma.erpStockTransaction.findMany({
    where: { refType: "PROJECT", refId: project.id },
    orderBy: { createdAt: "desc" },
    select: {
      id: true,
      txnNumber: true,
      txnType: true,
      qtyDelta: true,
      transactedAt: true,
      createdAt: true,
    },
  });
  const stockIssueSummary = {
    totalTxns: stockTxns.length,
    outTxns: stockTxns.filter((t) => t.txnType === "OUT").length,
    returnTxns: stockTxns.filter((t) => t.txnType === "RETURN").length,
    lastTransactedAt: stockTxns[0]?.transactedAt ?? null,
  };

  // Strip bulky fullItem blobs from response only (keep raw Postgres row 100% intact)
  const lightProject = {
    ...project,
    itemsJson: stripFullItemFromItemsJson(project.itemsJson),
  };

  // P0-4 RBAC: Strip all financial/cost/profit/sales data for STAFF role (including per-opening itemsJson keys)
  if (auth.user.role === "STAFF") {
    return NextResponse.json({
      project: {
        ...lightProject,
        itemsJson: sanitizeItemsJsonForStaff(lightProject.itemsJson),
        materialCost: 0,
        glassCost: 0,
        hardwareCost: 0,
        laborCost: 0,
        profitPercent: 0,
        sellingSubtotal: 0,
        grandTotal: 0,
        pricingConfigJson: "{}",
        costSummaryJson: "{}",
        documents: [],
      },
      hardwareBom,
      stockIssueSummary,
    });
  }

  return NextResponse.json({ project: lightProject, hardwareBom, stockIssueSummary });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpSyncProject.findFirst({ where: { id, deletedAt: null } });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
    }

    const materialCost =
      body.materialCost !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.materialCost, existing.materialCost)))
        : existing.materialCost;
    const glassCost =
      body.glassCost !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.glassCost, existing.glassCost)))
        : existing.glassCost;
    const hardwareCost =
      body.hardwareCost !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.hardwareCost, existing.hardwareCost)))
        : existing.hardwareCost;
    const laborCost =
      body.laborCost !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.laborCost, existing.laborCost)))
        : existing.laborCost;
    const profitPercent =
      body.profitPercent !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.profitPercent, existing.profitPercent)))
        : existing.profitPercent;
    const vatEnabled = body.vatEnabled !== undefined ? Boolean(body.vatEnabled) : existing.vatEnabled;

    const existingPricingCfg = parseJsonObject(existing.pricingConfigJson);
    const mergedPricingCfg =
      body.pricingConfigJson !== undefined
        ? { ...existingPricingCfg, ...parseJsonObject(body.pricingConfigJson) }
        : existingPricingCfg;
    const hasExplicitProfitBaseMode =
      body.profitBaseMode === "materialOnly" || body.profitBaseMode === "materialPlusLabor";
    const profitBaseMode = hasExplicitProfitBaseMode
      ? parseProfitBaseMode(body.profitBaseMode)
      : parseProfitBaseMode(mergedPricingCfg.profitBaseMode);
    if (hasExplicitProfitBaseMode) {
      mergedPricingCfg.profitBaseMode = profitBaseMode;
    }
    const shouldUpdatePricingCfg =
      body.pricingConfigJson !== undefined || hasExplicitProfitBaseMode;

    const baseCost = round2(materialCost + glassCost + hardwareCost);
    const computedSelling = round2(
      Math.max(
        0,
        computeProjectSellingSubtotal({
          baseCost,
          laborCost,
          profitPercent,
          profitBaseMode,
        })
      )
    );
    const isFiniteNumericInput = (val: unknown): boolean =>
      val !== undefined &&
      val !== null &&
      typeof val !== "boolean" &&
      (typeof val !== "string" || val.trim() !== "") &&
      Number.isFinite(Number(val));

    const hasOverrideSelling = isFiniteNumericInput(body.overrideSellingSubtotal);
    const hasExplicitSellingSubtotal = isFiniteNumericInput(body.sellingSubtotal);
    const hasExplicitGrandTotal = isFiniteNumericInput(body.grandTotal);

    const hasCostOrMarginInput =
      body.materialCost !== undefined ||
      body.glassCost !== undefined ||
      body.hardwareCost !== undefined ||
      body.laborCost !== undefined ||
      body.profitPercent !== undefined ||
      body.profitBaseMode !== undefined ||
      body.pricingConfigJson !== undefined ||
      body.costSummaryJson !== undefined ||
      body.itemsJson !== undefined ||
      body.overrideSellingSubtotal !== undefined ||
      body.discountPercent !== undefined ||
      body.discountAmount !== undefined;

    const hasPricingInput =
      hasCostOrMarginInput ||
      body.sellingSubtotal !== undefined ||
      body.grandTotal !== undefined ||
      body.vatEnabled !== undefined;

    // Preserve existing sellingSubtotal & grandTotal verbatim on metadata-only PATCH (e.g. status/note)
    let sellingSubtotal = existing.sellingSubtotal;
    let grandTotal = existing.grandTotal;

    if (hasPricingInput) {
      if (hasOverrideSelling) {
        sellingSubtotal = round2(Math.max(0, Number(body.overrideSellingSubtotal)));
        grandTotal = vatEnabled
          ? round2(Math.max(0, sellingSubtotal * 1.07))
          : sellingSubtotal;
      } else if (hasExplicitSellingSubtotal) {
        sellingSubtotal = round2(Math.max(0, Number(body.sellingSubtotal)));
        grandTotal = hasExplicitGrandTotal
          ? round2(Math.max(0, Number(body.grandTotal)))
          : vatEnabled
          ? round2(Math.max(0, sellingSubtotal * 1.07))
          : sellingSubtotal;
      } else if (hasCostOrMarginInput) {
        sellingSubtotal = computedSelling;
        grandTotal = hasExplicitGrandTotal
          ? round2(Math.max(0, Number(body.grandTotal)))
          : vatEnabled
          ? round2(Math.max(0, sellingSubtotal * 1.07))
          : sellingSubtotal;
      } else if (hasExplicitGrandTotal) {
        grandTotal = round2(Math.max(0, Number(body.grandTotal)));
      } else if (body.vatEnabled !== undefined) {
        grandTotal = vatEnabled
          ? round2(Math.max(0, sellingSubtotal * 1.07))
          : sellingSubtotal;
      }
    }

    const project = await prisma.erpSyncProject.update({
      where: { id },
      data: {
        ...(body.name !== undefined && { name: String(body.name).trim() }),
        ...(body.note !== undefined && { note: String(body.note) }),
        ...(body.customerName !== undefined && { customerName: String(body.customerName) }),
        ...(body.customerPhone !== undefined && { customerPhone: String(body.customerPhone) }),
        ...(body.customerAddress !== undefined && { customerAddress: String(body.customerAddress) }),
        ...(body.customerContactId !== undefined && {
          customerContactId: body.customerContactId ? String(body.customerContactId) : null,
        }),
        ...(body.status !== undefined && { status: String(body.status) }),
        ...(body.itemsJson !== undefined && {
          itemsJson: typeof body.itemsJson === "string" ? body.itemsJson : JSON.stringify(body.itemsJson),
        }),
        ...(body.costSummaryJson !== undefined && {
          costSummaryJson:
            typeof body.costSummaryJson === "string"
              ? body.costSummaryJson
              : JSON.stringify(body.costSummaryJson),
        }),
        ...(shouldUpdatePricingCfg && {
          pricingConfigJson: JSON.stringify(mergedPricingCfg),
        }),
        materialCost,
        glassCost,
        hardwareCost,
        laborCost,
        profitPercent,
        sellingSubtotal,
        vatEnabled,
        grandTotal,
      },
    });

    await logAudit(auth.user.id, "UPDATE_PROJECT_PRICING", "PROJECT", id, {
      profitPercent,
      profitBaseMode,
      laborCost,
      sellingSubtotal,
      grandTotal,
    });

    return NextResponse.json({
      project: {
        ...project,
        itemsJson: stripFullItemFromItemsJson(project.itemsJson),
      },
    });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบโปรเจกต์นี้" });
    if (mapped) return mapped;
    console.error("[api/erp/projects/[id]] PATCH error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลโปรเจกต์ไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const deleted = await prisma.erpSyncProject.updateMany({
    where: { id, deletedAt: null },
    data: { deletedAt: new Date() },
  });
  if (deleted.count === 0) {
    return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
  }
  await logAudit(auth.user.id, "DELETE_PROJECT", "PROJECT", id);
  return NextResponse.json({ ok: true });
}
