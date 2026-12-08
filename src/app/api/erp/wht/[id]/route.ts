import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2, thaiBahtText } from "@/lib/erp-calc";
import {
  mapPrismaErrorResponse,
  parseJsonBody,
  sanitizeCompanyForRole,
} from "@/lib/erp-api-helpers";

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
  const company = await prisma.erpCompanyProfile.upsert({
    where: { id: "default" },
    create: { id: "default" },
    update: {},
  });
  return NextResponse.json({ cert, company: sanitizeCompanyForRole(company, auth.user.role) });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpWhtCertificate.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบหนังสือรับรอง 50 ทวิ" }, { status: 404 });
    }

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
    const baseOrRateChanged =
      Math.abs(amountPaid - existing.amountPaid) > 0.0001 ||
      Math.abs(whtRate - existing.whtRate) > 0.0001;
    // Preserve custom whtAmount (e.g. gross-up PAY_ALWAYS) on metadata-only edits
    const whtAmount = hasExplicitWhtAmount
      ? round2(Math.max(0, Number(body.whtAmount)))
      : baseOrRateChanged
      ? round2(amountPaid * (whtRate / 100))
      : existing.whtAmount;

    let payeeContactIdPatch: { payeeContactId: string | null } | undefined;
    if (body.payeeContactId !== undefined) {
      const rawPayeeId =
        body.payeeContactId === null ? "" : String(body.payeeContactId).trim();
      if (!rawPayeeId) {
        payeeContactIdPatch = { payeeContactId: null };
      } else {
        const contact = await prisma.erpContact.findFirst({
          where: {
            id: rawPayeeId,
            ...(rawPayeeId !== existing.payeeContactId ? { deletedAt: null } : {}),
          },
          select: { id: true },
        });
        if (!contact) {
          return NextResponse.json(
            { error: "ไม่พบข้อมูลผู้ถูกหักภาษี (คู่ค้า) ที่ระบุ" },
            { status: 400 }
          );
        }
        payeeContactIdPatch = { payeeContactId: contact.id };
      }
    }

    const cert = await prisma.erpWhtCertificate.update({
      where: { id },
      data: {
        ...(typeof body.formType === "string" &&
        ["PND3", "PND53", "PND1A"].includes(body.formType)
          ? { formType: body.formType }
          : {}),
        ...(payeeContactIdPatch ?? {}),
        ...(body.bookNo !== undefined && { bookNo: String(body.bookNo).trim() }),
        ...(body.seqNo !== undefined && { seqNo: String(body.seqNo).trim() }),
        ...(body.payeeName !== undefined && { payeeName: String(body.payeeName).trim() }),
        ...(body.payeeTaxId !== undefined && { payeeTaxId: String(body.payeeTaxId).trim() }),
        ...(body.payeeAddress !== undefined && { payeeAddress: String(body.payeeAddress).trim() }),
        ...(body.paymentDate !== undefined && { paymentDate: String(body.paymentDate) }),
        ...(body.incomeTypeCode !== undefined && { incomeTypeCode: String(body.incomeTypeCode) }),
        ...(body.incomeDescription !== undefined && {
          incomeDescription: String(body.incomeDescription),
        }),
        ...(typeof body.payerCondition === "string" &&
        ["WITHHOLD", "PAY_ALWAYS", "PAY_ONCE"].includes(body.payerCondition)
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
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบหนังสือรับรอง 50 ทวิ",
      p2003: "ข้อมูลอ้างอิงไม่ถูกต้อง",
    });
    if (mapped) return mapped;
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
  const deleted = await prisma.erpWhtCertificate.updateMany({
    where: { id, deletedAt: null },
    data: { deletedAt: new Date(), status: "CANCELLED" },
  });
  if (deleted.count === 0) {
    return NextResponse.json({ error: "ไม่พบหนังสือรับรอง 50 ทวิ" }, { status: 404 });
  }
  await logAudit(auth.user.id, "DELETE_WHT_50TAWI", "WHT", id);
  return NextResponse.json({ ok: true });
}
