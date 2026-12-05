import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2, thaiBahtText } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const cert = await prisma.erpWhtCertificate.findFirst({
    where: { id, deletedAt: null },
  });
  if (!cert) {
    return NextResponse.json({ error: "ไม่พบหนังสือรับรอง 50 ทวิ" }, { status: 404 });
  }
  const company = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
  return NextResponse.json({ cert, company });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const existing = await prisma.erpWhtCertificate.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบหนังสือรับรอง 50 ทวิ" }, { status: 404 });
    }

    const body = await request.json();
    const amountPaid =
      body.amountPaid !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.amountPaid, existing.amountPaid)))
        : existing.amountPaid;
    const whtRate =
      body.whtRate !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.whtRate, existing.whtRate)))
        : existing.whtRate;
    const hasExplicitWhtAmount =
      body.whtAmount !== undefined &&
      body.whtAmount !== null &&
      typeof body.whtAmount !== "boolean" &&
      (typeof body.whtAmount !== "string" || body.whtAmount.trim() !== "") &&
      Number.isFinite(Number(body.whtAmount));
    const whtAmount = hasExplicitWhtAmount
      ? round2(Math.max(0, Number(body.whtAmount)))
      : round2(amountPaid * (whtRate / 100));

    const cert = await prisma.erpWhtCertificate.update({
      where: { id },
      data: {
        ...(body.formType && ["PND3", "PND53", "PND1A"].includes(body.formType)
          ? { formType: body.formType }
          : {}),
        ...(body.bookNo !== undefined && { bookNo: String(body.bookNo).trim() }),
        ...(body.seqNo !== undefined && { seqNo: String(body.seqNo).trim() }),
        ...(body.payeeName !== undefined && { payeeName: String(body.payeeName).trim() }),
        ...(body.payeeTaxId !== undefined && { payeeTaxId: String(body.payeeTaxId).trim() }),
        ...(body.payeeAddress !== undefined && { payeeAddress: String(body.payeeAddress).trim() }),
        ...(body.paymentDate !== undefined && { paymentDate: String(body.paymentDate) }),
        ...(body.incomeTypeCode !== undefined && { incomeTypeCode: String(body.incomeTypeCode) }),
        ...(body.incomeDescription !== undefined && { incomeDescription: String(body.incomeDescription) }),
        ...(body.payerCondition && ["WITHHOLD", "PAY_ALWAYS", "PAY_ONCE"].includes(body.payerCondition)
          ? { payerCondition: body.payerCondition }
          : {}),
        ...(body.note !== undefined && { note: String(body.note) }),
        amountPaid,
        whtRate,
        whtAmount,
        bahtText: thaiBahtText(whtAmount),
      },
    });

    await logAudit(auth.user.id, "UPDATE_WHT_50TAWI", "WHT", id, { whtAmount });
    return NextResponse.json({ cert });
  } catch (err) {
    console.error("[api/erp/wht/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขหนังสือรับรอง 50 ทวิไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  await prisma.erpWhtCertificate.updateMany({
    where: { id },
    data: { deletedAt: new Date(), status: "CANCELLED" },
  });
  await logAudit(auth.user.id, "DELETE_WHT_50TAWI", "WHT", id);
  return NextResponse.json({ ok: true });
}
