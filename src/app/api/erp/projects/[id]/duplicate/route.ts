import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBodyOptional } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBodyOptional(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpSyncProject.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json(
        { error: "ไม่พบโปรเจกต์ต้นฉบับสำหรับคัดลอก" },
        { status: 404 }
      );
    }

    const rawName = typeof body.name === "string" ? body.name.trim() : "";
    const copyCustomer = body.copyCustomer !== false;
    const nextName = rawName || `${existing.name} (สำเนา)`;

    const created = await prisma.erpSyncProject.create({
      data: {
        name: nextName,
        note: existing.note,
        customerName: copyCustomer ? existing.customerName : "",
        customerPhone: copyCustomer ? existing.customerPhone : "",
        customerAddress: copyCustomer ? existing.customerAddress : "",
        customerContactId: copyCustomer ? existing.customerContactId : null,
        status: "DRAFT",
        itemsJson: existing.itemsJson,
        pricingConfigJson: existing.pricingConfigJson,
        costSummaryJson: existing.costSummaryJson,
        materialCost: existing.materialCost,
        glassCost: existing.glassCost,
        hardwareCost: existing.hardwareCost,
        laborCost: existing.laborCost,
        profitPercent: existing.profitPercent,
        sellingSubtotal: existing.sellingSubtotal,
        vatEnabled: existing.vatEnabled,
        grandTotal: existing.grandTotal,
        createdById: auth.user.id,
      },
      include: {
        documents: {
          where: { deletedAt: null },
          select: { id: true, docType: true, docNumber: true, status: true },
        },
      },
    });

    await logAudit(auth.user.id, "DUPLICATE_PROJECT", "PROJECT", created.id, {
      sourceProjectId: existing.id,
      name: created.name,
    });

    return NextResponse.json({ project: created }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบโปรเจกต์ต้นฉบับสำหรับคัดลอก",
    });
    if (mapped) return mapped;
    console.error("[api/erp/projects/[id]/duplicate] POST error:", err);
    return NextResponse.json(
      { error: "คัดลอกโปรเจกต์ไม่สำเร็จ" },
      { status: 500 }
    );
  }
}
