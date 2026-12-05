import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2, thaiBahtText } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const formType = searchParams.get("formType");

  const certs = await prisma.erpWhtCertificate.findMany({
    where: {
      deletedAt: null,
      ...(formType && formType !== "ALL" ? { formType } : {}),
    },
    orderBy: [{ paymentDate: "desc" }, { createdAt: "desc" }],
  });

  return NextResponse.json({ certs });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  try {
    const body = await request.json();
    const payeeName = String(body.payeeName ?? "").trim();
    const paymentDate = String(body.paymentDate ?? new Date().toISOString().slice(0, 10));
    if (!payeeName) {
      return NextResponse.json({ error: "กรุณาระบุชื่อผู้ถูกหักภาษี ณ ที่จ่าย" }, { status: 400 });
    }

    const amountPaid = round2(Math.max(0, parseFiniteNumber(body.amountPaid, 0)));
    const whtRate = round2(Math.max(0, parseFiniteNumber(body.whtRate, 3)));
    const hasExplicitWhtAmount =
      body.whtAmount !== undefined &&
      body.whtAmount !== null &&
      typeof body.whtAmount !== "boolean" &&
      (typeof body.whtAmount !== "string" || body.whtAmount.trim() !== "") &&
      Number.isFinite(Number(body.whtAmount));
    const whtAmount = hasExplicitWhtAmount
      ? round2(Math.max(0, Number(body.whtAmount)))
      : round2(amountPaid * (whtRate / 100));

    const certNumber = await nextDocNumber("WT", paymentDate);

    const cert = await prisma.erpWhtCertificate.create({
      data: {
        certNumber,
        bookNo: String(body.bookNo ?? "").trim(),
        seqNo: String(body.seqNo ?? certNumber).trim(),
        formType: ["PND3", "PND53", "PND1A"].includes(body.formType) ? body.formType : "PND3",
        payeeContactId: body.payeeContactId ? String(body.payeeContactId) : null,
        payeeName,
        payeeTaxId: String(body.payeeTaxId ?? "").trim(),
        payeeAddress: String(body.payeeAddress ?? "").trim(),
        paymentDate,
        incomeTypeCode: String(body.incomeTypeCode ?? "40_8_SERVICE"),
        incomeDescription: String(body.incomeDescription ?? "ค่าจ้างทำของ / ค่าบริการติดตั้ง"),
        amountPaid,
        whtRate,
        whtAmount,
        bahtText: thaiBahtText(whtAmount),
        payerCondition: ["WITHHOLD", "PAY_ALWAYS", "PAY_ONCE"].includes(body.payerCondition)
          ? body.payerCondition
          : "WITHHOLD",
        linkedExpenseId: body.linkedExpenseId ? String(body.linkedExpenseId) : null,
        status: "ISSUED",
        note: String(body.note ?? ""),
        createdById: auth.user.id,
      },
    });

    await logAudit(auth.user.id, "CREATE_WHT_50TAWI", "WHT", cert.id, {
      certNumber,
      formType: cert.formType,
      whtAmount,
    });

    return NextResponse.json({ cert }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/wht] POST error:", err);
    return NextResponse.json({ error: "ออกหนังสือรับรอง 50 ทวิไม่สำเร็จ" }, { status: 500 });
  }
}
