import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, sanitizeProfileDiscounts } from "@/lib/erp-calc";
import { parseJsonBody, sanitizeCompanyForRole } from "@/lib/erp-api-helpers";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const company = await prisma.erpCompanyProfile.upsert({
    where: { id: "default" },
    create: { id: "default" },
    update: {},
  });
  return NextResponse.json({ company: sanitizeCompanyForRole(company, auth.user.role) });
}

export async function PATCH(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    let profileDiscountsPatch: { profileDiscountsJson: string } | undefined;
    const rawDiscounts =
      body.profileDiscountsJson !== undefined
        ? body.profileDiscountsJson
        : body.profileDiscounts;
    if (rawDiscounts !== undefined) {
      const sanitized = sanitizeProfileDiscounts(rawDiscounts);
      if (sanitized === null) {
        return NextResponse.json(
          { error: "รูปแบบข้อมูลส่วนลดดีลเลอร์เส้นอะลูมิเนียม (JSON) ไม่ถูกต้อง" },
          { status: 400 }
        );
      }
      profileDiscountsPatch = { profileDiscountsJson: JSON.stringify(sanitized) };
    }

    const patchData = {
      ...(body.nameTh !== undefined && { nameTh: String(body.nameTh).trim() }),
      ...(body.nameEn !== undefined && { nameEn: String(body.nameEn).trim() }),
      ...(body.branchName !== undefined && { branchName: String(body.branchName).trim() }),
      ...(body.taxId !== undefined && { taxId: String(body.taxId).trim() }),
      ...(body.addressTh !== undefined && { addressTh: String(body.addressTh).trim() }),
      ...(body.addressEn !== undefined && { addressEn: String(body.addressEn).trim() }),
      ...(body.phone !== undefined && { phone: String(body.phone).trim() }),
      ...(body.email !== undefined && { email: String(body.email).trim() }),
      ...(body.website !== undefined && { website: String(body.website).trim() }),
      ...(body.logoUrl !== undefined && { logoUrl: String(body.logoUrl).trim() }),
      ...(body.stampUrl !== undefined && {
        stampUrl: body.stampUrl ? String(body.stampUrl).trim() : null,
      }),
      ...(body.signatureUrl !== undefined && {
        signatureUrl: body.signatureUrl ? String(body.signatureUrl).trim() : null,
      }),
      ...(body.bankInfo !== undefined && { bankInfo: String(body.bankInfo) }),
      ...(body.defaultVatMode !== undefined && { defaultVatMode: String(body.defaultVatMode) }),
      ...(body.defaultVatRate !== undefined && {
        defaultVatRate: Math.max(0, parseFiniteNumber(body.defaultVatRate, 7)),
      }),
      ...(body.defaultWhtRate !== undefined && {
        defaultWhtRate: Math.max(0, parseFiniteNumber(body.defaultWhtRate, 3)),
      }),
      ...(body.ssoRatePercent !== undefined && {
        ssoRatePercent: Math.max(0, parseFiniteNumber(body.ssoRatePercent, 5)),
      }),
      ...(body.ssoMonthlyCap !== undefined && {
        ssoMonthlyCap: Math.max(0, parseFiniteNumber(body.ssoMonthlyCap, 750)),
      }),
      ...(body.defaultDocNote !== undefined && { defaultDocNote: String(body.defaultDocNote) }),
      ...(body.defaultPayTerms !== undefined && { defaultPayTerms: String(body.defaultPayTerms) }),
      ...(body.endTrimMm !== undefined && {
        endTrimMm: Math.max(0, Math.round(parseFiniteNumber(body.endTrimMm, 40))),
      }),
      ...(profileDiscountsPatch ?? {}),
    };

    const company = await prisma.erpCompanyProfile.upsert({
      where: { id: "default" },
      create: {
        id: "default",
        ...patchData,
      },
      update: patchData,
    });
    await logAudit(auth.user.id, "UPDATE_COMPANY", "COMPANY", company.id, {
      nameTh: company.nameTh,
      ...(profileDiscountsPatch ?? {}),
    });
    return NextResponse.json({ company });
  } catch (err) {
    console.error("[api/erp/company] PATCH error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลบริษัทไม่สำเร็จ" }, { status: 500 });
  }
}
