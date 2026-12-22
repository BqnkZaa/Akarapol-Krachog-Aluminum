import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import {
  PUBLIC_HANDOVER_SELECT,
  serializePublicHandover,
} from "@/lib/erp-handover";

export const dynamic = "force-dynamic";

/**
 * Strictly non-financial operational endpoint for Technician Mode (`โหมดช่างหน้างาน`,
 * no login required). Exposes ONLY active Work Handover (`HO`) certificates
 * (customer/site info, scope quantities/images, terms, and digital handover signatures)
 * — NEVER exposes QT/BL/TIV/RC/PO financial totals, prices, tax IDs, or internal remarks.
 * Accepts both GET and POST so Android APK's `CloudHttpTransport.postJson` works seamlessly.
 */
async function buildPublicHandoversResponse() {
  try {
    const rawHandovers = await prisma.erpDocument.findMany({
      where: {
        docType: "HO",
        deletedAt: null,
        status: { not: "CANCELLED" },
      },
      select: PUBLIC_HANDOVER_SELECT,
      orderBy: [{ issueDate: "desc" }, { updatedAt: "desc" }],
      take: 200,
    });

    return NextResponse.json({
      ok: true,
      serverTime: new Date().toISOString(),
      handovers: rawHandovers.map(serializePublicHandover),
    });
  } catch (err) {
    console.error("[api/public/handovers] Error:", err);
    return NextResponse.json(
      { ok: false, error: "ไม่สามารถโหลดรายการใบส่งมอบงานได้" },
      { status: 500 }
    );
  }
}

export async function GET() {
  return buildPublicHandoversResponse();
}

export async function POST() {
  return buildPublicHandoversResponse();
}
