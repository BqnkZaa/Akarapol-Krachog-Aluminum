import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

function countItemsJson(itemsJson: string): number {
  try {
    const parsed = JSON.parse(itemsJson);
    return Array.isArray(parsed) ? parsed.length : 0;
  } catch {
    return 0;
  }
}

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const q = searchParams.get("q")?.trim() ?? "";

  const projects = await prisma.erpSyncProject.findMany({
    where: {
      deletedAt: null,
      ...(q
        ? {
            OR: [
              { name: { contains: q, mode: "insensitive" } },
              { customerName: { contains: q, mode: "insensitive" } },
              { note: { contains: q, mode: "insensitive" } },
            ],
          }
        : {}),
    },
    include: {
      documents: {
        where: { deletedAt: null },
        select: { id: true, docType: true, docNumber: true, status: true, grandTotal: true },
        orderBy: { createdAt: "desc" },
      },
    },
    orderBy: { updatedAt: "desc" },
  });

  // Compute itemCount server-side and trim heavy itemsJson from list payload (DB remains untouched)
  const lightProjects = projects.map((p) => ({
    ...p,
    itemCount: countItemsJson(p.itemsJson),
    itemsJson: "[]",
  }));

  // P0-4 RBAC: Strip all financial/cost/profit/sales data for STAFF role
  if (auth.user.role === "STAFF") {
    return NextResponse.json({
      projects: lightProjects.map((p) => ({
        ...p,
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
      })),
    });
  }

  return NextResponse.json({ projects: lightProjects });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  try {
    const body = await request.json();
    const name = String(body.name ?? "").trim();
    if (!name) {
      return NextResponse.json({ error: "กรุณาระบุชื่อโปรเจกต์" }, { status: 400 });
    }

    const canOffice = auth.user.role === "OWNER" || auth.user.role === "OFFICE";
    const materialCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.materialCost, 0))) : 0;
    const glassCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.glassCost, 0))) : 0;
    const hardwareCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.hardwareCost, 0))) : 0;
    const laborCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.laborCost, 0))) : 0;
    const profitPercent = canOffice ? parseFiniteNumber(body.profitPercent, 25) : 25;
    const baseCost = round2(materialCost + glassCost + hardwareCost);
    const hasExplicitSelling =
      canOffice &&
      body.sellingSubtotal !== undefined &&
      body.sellingSubtotal !== null &&
      typeof body.sellingSubtotal !== "boolean" &&
      (typeof body.sellingSubtotal !== "string" || body.sellingSubtotal.trim() !== "") &&
      Number.isFinite(Number(body.sellingSubtotal));
    const sellingSubtotal = hasExplicitSelling
      ? round2(Math.max(0, Number(body.sellingSubtotal)))
      : round2(baseCost * (1 + profitPercent / 100) + laborCost);
    const vatEnabled = body.vatEnabled !== false;
    const grandTotal = canOffice
      ? vatEnabled
        ? round2(sellingSubtotal * 1.07)
        : sellingSubtotal
      : 0;

    const project = await prisma.erpSyncProject.create({
      data: {
        name,
        note: String(body.note ?? ""),
        customerName: String(body.customerName ?? ""),
        customerPhone: String(body.customerPhone ?? ""),
        customerAddress: String(body.customerAddress ?? ""),
        customerContactId: body.customerContactId ? String(body.customerContactId) : null,
        status: String(body.status ?? "DRAFT"),
        itemsJson: typeof body.itemsJson === "string" ? body.itemsJson : JSON.stringify(body.itemsJson ?? []),
        pricingConfigJson:
          typeof body.pricingConfigJson === "string"
            ? body.pricingConfigJson
            : JSON.stringify(body.pricingConfigJson ?? {}),
        costSummaryJson:
          typeof body.costSummaryJson === "string"
            ? body.costSummaryJson
            : JSON.stringify(body.costSummaryJson ?? {}),
        materialCost,
        glassCost,
        hardwareCost,
        laborCost,
        profitPercent,
        sellingSubtotal,
        vatEnabled,
        grandTotal,
        createdById: auth.user.id,
      },
    });

    await logAudit(auth.user.id, "CREATE_PROJECT", "PROJECT", project.id, { name });
    return NextResponse.json({ project }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/projects] POST error:", err);
    return NextResponse.json({ error: "สร้างโปรเจกต์ไม่สำเร็จ" }, { status: 500 });
  }
}
