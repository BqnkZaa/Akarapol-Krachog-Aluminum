import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const body = await request.json();
    const contact = await prisma.erpContact.update({
      where: { id },
      data: {
        ...(body.contactType !== undefined && { contactType: String(body.contactType) }),
        ...(body.code !== undefined && { code: String(body.code).trim() }),
        ...(body.name !== undefined && { name: String(body.name).trim() }),
        ...(body.branchName !== undefined && { branchName: String(body.branchName).trim() }),
        ...(body.taxId !== undefined && { taxId: String(body.taxId).trim() }),
        ...(body.address !== undefined && { address: String(body.address).trim() }),
        ...(body.contactName !== undefined && { contactName: String(body.contactName).trim() }),
        ...(body.phone !== undefined && { phone: String(body.phone).trim() }),
        ...(body.email !== undefined && { email: String(body.email).trim() }),
        ...(body.note !== undefined && { note: String(body.note).trim() }),
      },
    });
    await logAudit(auth.user.id, "UPDATE_CONTACT", "CONTACT", id);
    return NextResponse.json({ contact });
  } catch (err) {
    console.error("[api/erp/contacts/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขข้อมูลลูกค้า/คู่ค้าไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  await prisma.erpContact.updateMany({
    where: { id },
    data: { deletedAt: new Date() },
  });
  await logAudit(auth.user.id, "DELETE_CONTACT", "CONTACT", id);
  return NextResponse.json({ ok: true });
}
