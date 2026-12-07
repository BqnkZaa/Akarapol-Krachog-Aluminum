import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

function stripFullItemFromItemsJson(itemsJson: string): string {
  try {
    const parsed: unknown = JSON.parse(itemsJson);
    if (!Array.isArray(parsed)) return itemsJson;
    const stripped = parsed.map((item) => {
      if (item && typeof item === "object" && !Array.isArray(item)) {
        const record = { ...(item as Record<string, unknown>) };
        delete record.fullItem;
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

  // Strip bulky fullItem blobs from response only (keep raw Postgres row 100% intact)
  const lightProject = {
    ...project,
    itemsJson: stripFullItemFromItemsJson(project.itemsJson),
  };

  // P0-4 RBAC: Strip all financial/cost/profit/sales data for STAFF role
  if (auth.user.role === "STAFF") {
    return NextResponse.json({
      project: {
        ...lightProject,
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
    });
  }

  return NextResponse.json({ project: lightProject });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const body = await request.json();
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
        ? parseFiniteNumber(body.profitPercent, existing.profitPercent)
        : existing.profitPercent;
    const vatEnabled = body.vatEnabled !== undefined ? Boolean(body.vatEnabled) : existing.vatEnabled;

    const baseCost = round2(materialCost + glassCost + hardwareCost);
    const computedSelling = round2(baseCost * (1 + profitPercent / 100) + laborCost);
    const hasOverrideSelling =
      body.overrideSellingSubtotal !== undefined &&
      body.overrideSellingSubtotal !== null &&
      typeof body.overrideSellingSubtotal !== "boolean" &&
      (typeof body.overrideSellingSubtotal !== "string" ||
        body.overrideSellingSubtotal.trim() !== "") &&
      Number.isFinite(Number(body.overrideSellingSubtotal));
    const sellingSubtotal = hasOverrideSelling
      ? round2(Math.max(0, Number(body.overrideSellingSubtotal)))
      : computedSelling;
    const grandTotal = vatEnabled ? round2(sellingSubtotal * 1.07) : sellingSubtotal;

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
        ...(body.pricingConfigJson !== undefined && {
          pricingConfigJson:
            typeof body.pricingConfigJson === "string"
              ? body.pricingConfigJson
              : JSON.stringify(body.pricingConfigJson),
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
  await prisma.erpSyncProject.updateMany({
    where: { id },
    data: { deletedAt: new Date() },
  });
  await logAudit(auth.user.id, "DELETE_PROJECT", "PROJECT", id);
  return NextResponse.json({ ok: true });
}
