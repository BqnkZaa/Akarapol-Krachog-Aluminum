import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const company = await prisma.erpCompanyProfile.upsert({
    where: { id: "default" },
    create: { id: "default" },
    update: {},
  });
  return NextResponse.json({ company });
}

export async function PATCH(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  try {
    const body = await request.json();
    const company = await prisma.erpCompanyProfile.upsert({
      where: { id: "default" },
      create: { id: "default" },
      update: {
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
        ...(body.stampUrl !== undefined && { stampUrl: body.stampUrl ? String(body.stampUrl).trim() : null }),
        ...(body.bankInfo !== undefined && { bankInfo: String(body.bankInfo) }),
        ...(body.defaultVatMode !== undefined && { defaultVatMode: String(body.defaultVatMode) }),
        ...(body.defaultVatRate !== undefined && { defaultVatRate: Number(body.defaultVatRate) || 7 }),
        ...(body.defaultWhtRate !== undefined && { defaultWhtRate: Number(body.defaultWhtRate) || 3 }),
        ...(body.ssoRatePercent !== undefined && { ssoRatePercent: Number(body.ssoRatePercent) || 5 }),
        ...(body.ssoMonthlyCap !== undefined && { ssoMonthlyCap: Number(body.ssoMonthlyCap) || 750 }),
        ...(body.defaultDocNote !== undefined && { defaultDocNote: String(body.defaultDocNote) }),
        ...(body.defaultPayTerms !== undefined && { defaultPayTerms: String(body.defaultPayTerms) }),
        ...(body.endTrimMm !== undefined && { endTrimMm: Math.max(0, Number(body.endTrimMm) || 40) }),
      },
    });
    await logAudit(auth.user.id, "UPDATE_COMPANY", "COMPANY", company.id, { nameTh: company.nameTh });
    return NextResponse.json({ company });
  } catch (err) {
    console.error("[api/erp/company] PATCH error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลบริษัทไม่สำเร็จ" }, { status: 500 });
  }
}
