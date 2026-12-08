import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { parseFiniteNumber, round2, thaiBahtText } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const payeeName = String(body.payeeName ?? "").trim();
    const rawDate = typeof body.paymentDate === "string" ? body.paymentDate.trim() : "";
    const paymentDate = rawDate || todayBangkokIso();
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

    const cert = await prisma.$transaction(async (tx) => {
      const certNumber = await nextDocNumber("WT", paymentDate, tx);
      return tx.erpWhtCertificate.create({
        data: {
          certNumber,
          bookNo: String(body.bookNo ?? "").trim(),
          seqNo: String(body.seqNo ?? certNumber).trim(),
          formType:
            typeof body.formType === "string" && ["PND3", "PND53", "PND1A"].includes(body.formType)
              ? body.formType
              : "PND3",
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
          payerCondition:
            typeof body.payerCondition === "string" &&
            ["WITHHOLD", "PAY_ALWAYS", "PAY_ONCE"].includes(body.payerCondition)
              ? body.payerCondition
              : "WITHHOLD",
          linkedExpenseId: body.linkedExpenseId ? String(body.linkedExpenseId) : null,
          status: "ISSUED",
          note: String(body.note ?? ""),
          createdById: auth.user.id,
        },
      });
    });

    await logAudit(auth.user.id, "CREATE_WHT_50TAWI", "WHT", cert.id, {
      certNumber: cert.certNumber,
      formType: cert.formType,
      whtAmount,
    });

    return NextResponse.json({ cert }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "เลขที่หนังสือรับรอง 50 ทวินี้มีอยู่ในระบบแล้ว",
      p2003: "ข้อมูลอ้างอิงผู้ถูกหักภาษีหรือรายจ่ายไม่ถูกต้อง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/wht] POST error:", err);
    return NextResponse.json({ error: "ออกหนังสือรับรอง 50 ทวิไม่สำเร็จ" }, { status: 500 });
  }
}
