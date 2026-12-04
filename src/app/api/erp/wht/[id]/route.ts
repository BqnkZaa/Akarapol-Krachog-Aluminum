import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";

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
