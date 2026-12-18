import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { computeToolAvailableQty } from "@/lib/erp-tools";

export const dynamic = "force-dynamic";

/**
 * Strictly read-only operational endpoint for Technician Mode (`โหมดช่างหน้างาน`,
 * no login required). Exposes ONLY shop tool inventory, checkout/return slips,
 * borrower/site labels, and slip signatures — NEVER financial/cost/payroll/contact data.
 * Accepts both GET and POST (read-only) so Android APK's `CloudHttpTransport.postJson`
 * and web clients can fetch live tool status seamlessly.
 */
async function buildPublicToolsStatusResponse() {
  try {
    const [rawTools, rawCheckouts] = await Promise.all([
      prisma.erpToolItem.findMany({
        where: { deletedAt: null, isActive: true },
        select: {
          id: true,
          toolCode: true,
          name: true,
          category: true,
          brandModel: true,
          unit: true,
          totalQty: true,
          checkedOutQty: true,
          maintenanceQty: true,
          location: true,
          imageUrl: true,
          note: true,
          isActive: true,
          updatedAt: true,
          deletedAt: true,
        },
        orderBy: [{ category: "asc" }, { toolCode: "asc" }],
      }),
      prisma.erpToolCheckout.findMany({
        where: { deletedAt: null },
        select: {
          id: true,
          checkoutNo: true,
          slipNo: true,
          toolId: true,
          status: true,
          qtyOut: true,
          qtyReturned: true,
          damagedQty: true,
          borrowerName: true,
          returnerName: true,
          projectName: true,
          checkoutDate: true,
          dueDate: true,
          returnedDate: true,
          returnCondition: true,
          checkedOutBy: true,
          returnedBy: true,
          receiverSignature: true,
          issuerSignature: true,
          returnerSignature: true,
          returnReceiverSignature: true,
          note: true,
          returnNote: true,
          updatedAt: true,
          deletedAt: true,
        },
        orderBy: [{ checkoutDate: "desc" }, { updatedAt: "desc" }],
        take: 400,
      }),
    ]);

    const tools = rawTools.map((t) => ({
      ...t,
      availableQty: computeToolAvailableQty(t),
      updatedAt: t.updatedAt.toISOString(),
      deletedAt: t.deletedAt ? t.deletedAt.toISOString() : null,
    }));

    const checkouts = rawCheckouts.map((c) => ({
      ...c,
      updatedAt: c.updatedAt.toISOString(),
      deletedAt: c.deletedAt ? c.deletedAt.toISOString() : null,
    }));

    return NextResponse.json({
      ok: true,
      serverTime: new Date().toISOString(),
      tools,
      checkouts,
    });
  } catch {
    return NextResponse.json(
      { ok: false, error: "ไม่สามารถโหลดข้อมูลเครื่องมือช่างได้" },
      { status: 500 }
    );
  }
}

export async function GET() {
  return buildPublicToolsStatusResponse();
}

export async function POST() {
  return buildPublicToolsStatusResponse();
}
