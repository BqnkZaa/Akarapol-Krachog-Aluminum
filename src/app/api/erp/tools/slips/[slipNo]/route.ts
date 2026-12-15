import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(
  request: Request,
  context: { params: Promise<{ slipNo: string }> }
) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const { slipNo: rawSlipNo } = await context.params;
  const slipNo = decodeURIComponent(rawSlipNo || "").trim();
  if (!slipNo) {
    return NextResponse.json({ error: "ไม่พบเลขที่ใบเบิกเครื่องมือ" }, { status: 400 });
  }

  const [rows, company] = await Promise.all([
    prisma.erpToolCheckout.findMany({
      where: {
        deletedAt: null,
        OR: [{ slipNo }, { checkoutNo: slipNo }],
      },
      include: {
        tool: {
          select: {
            id: true,
            toolCode: true,
            name: true,
            category: true,
            brandModel: true,
            unit: true,
            location: true,
            imageUrl: true,
          },
        },
      },
      orderBy: [{ checkoutNo: "asc" }],
    }),
    prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
  ]);

  if (rows.length === 0) {
    return NextResponse.json({ error: "ไม่พบใบเบิกเครื่องมือเลขที่นี้" }, { status: 404 });
  }

  return NextResponse.json({
    slipNo: rows[0].slipNo || rows[0].checkoutNo,
    items: rows.map((r) => ({
      ...r,
      remainingQty: r.status === "OPEN" ? round2(Math.max(0, r.qtyOut - r.qtyReturned)) : 0,
    })),
    company,
  });
}
