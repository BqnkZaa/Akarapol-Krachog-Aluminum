import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  mapPrismaErrorResponse,
  parseJsonBody,
  sanitizeItemsJsonForStaff,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

const ALLOWED_PROJECT_STATUSES = ["DRAFT", "PRICED", "QUOTED", "COMPLETED"] as const;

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

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const name = String(body.name ?? "").trim();
    if (!name) {
      return NextResponse.json({ error: "กรุณาระบุชื่อโปรเจกต์" }, { status: 400 });
    }

    const canOffice = auth.user.role === "OWNER" || auth.user.role === "OFFICE";
    const materialCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.materialCost, 0))) : 0;
    const glassCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.glassCost, 0))) : 0;
    const hardwareCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.hardwareCost, 0))) : 0;
    const laborCost = canOffice ? round2(Math.max(0, parseFiniteNumber(body.laborCost, 0))) : 0;
    const profitPercent = canOffice
      ? round2(Math.max(0, parseFiniteNumber(body.profitPercent, 25)))
      : 25;
    const baseCost = round2(materialCost + glassCost + hardwareCost);
    const hasExplicitSelling =
      canOffice &&
      body.sellingSubtotal !== undefined &&
      body.sellingSubtotal !== null &&
      typeof body.sellingSubtotal !== "boolean" &&
      (typeof body.sellingSubtotal !== "string" || body.sellingSubtotal.trim() !== "") &&
      Number.isFinite(Number(body.sellingSubtotal));
    const sellingSubtotal = canOffice
      ? hasExplicitSelling
        ? round2(Math.max(0, Number(body.sellingSubtotal)))
        : round2(Math.max(0, baseCost * (1 + profitPercent / 100) + laborCost))
      : 0;
    const vatEnabled = body.vatEnabled !== false;
    const grandTotal = canOffice
      ? vatEnabled
        ? round2(Math.max(0, sellingSubtotal * 1.07))
        : sellingSubtotal
      : 0;

    const rawItemsJson =
      typeof body.itemsJson === "string" ? body.itemsJson : JSON.stringify(body.itemsJson ?? []);
    const itemsJson = canOffice ? rawItemsJson : sanitizeItemsJsonForStaff(rawItemsJson);

    const requestedStatus = String(body.status ?? "DRAFT");
    const status = canOffice
      ? (ALLOWED_PROJECT_STATUSES as readonly string[]).includes(requestedStatus)
        ? requestedStatus
        : "DRAFT"
      : "DRAFT";

    const pricingConfigJson = canOffice
      ? typeof body.pricingConfigJson === "string"
        ? body.pricingConfigJson
        : JSON.stringify(body.pricingConfigJson ?? {})
      : "{}";
    const costSummaryJson = canOffice
      ? typeof body.costSummaryJson === "string"
        ? body.costSummaryJson
        : JSON.stringify(body.costSummaryJson ?? {})
      : "{}";

    const project = await prisma.erpSyncProject.create({
      data: {
        name,
        note: String(body.note ?? ""),
        customerName: String(body.customerName ?? ""),
        customerPhone: String(body.customerPhone ?? ""),
        customerAddress: String(body.customerAddress ?? ""),
        customerContactId: body.customerContactId ? String(body.customerContactId) : null,
        status,
        itemsJson,
        pricingConfigJson,
        costSummaryJson,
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
    const responseProject = canOffice
      ? project
      : {
          ...project,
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
    return NextResponse.json({ project: responseProject }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err);
    if (mapped) return mapped;
    console.error("[api/erp/projects] POST error:", err);
    return NextResponse.json({ error: "สร้างโปรเจกต์ไม่สำเร็จ" }, { status: 500 });
  }
}
