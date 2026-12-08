import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

const ALLOWED_CONTACT_TYPES = ["CUSTOMER", "VENDOR", "BOTH"] as const;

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
    const existing = await prisma.erpContact.findFirst({
      where: { id, deletedAt: null },
      select: { id: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบข้อมูลลูกค้า/คู่ค้านี้" }, { status: 404 });
    }

    if (body.contactType !== undefined) {
      if (
        typeof body.contactType !== "string" ||
        !(ALLOWED_CONTACT_TYPES as readonly string[]).includes(body.contactType)
      ) {
        return NextResponse.json(
          { error: "ประเภทคู่ค้าไม่ถูกต้อง (ต้องเป็น CUSTOMER, VENDOR หรือ BOTH)" },
          { status: 400 }
        );
      }
    }

    if (body.name !== undefined) {
      const trimmedName = String(body.name).trim();
      if (!trimmedName) {
        return NextResponse.json({ error: "กรุณาระบุชื่อลูกค้า / คู่ค้า" }, { status: 400 });
      }
    }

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
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบข้อมูลลูกค้า/คู่ค้านี้",
      p2002: "ข้อมูลลูกค้า/คู่ค้าซ้ำกับที่มีอยู่ในระบบ",
    });
    if (mapped) return mapped;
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
  const deleted = await prisma.erpContact.updateMany({
    where: { id, deletedAt: null },
    data: { deletedAt: new Date() },
  });
  if (deleted.count === 0) {
    return NextResponse.json({ error: "ไม่พบข้อมูลลูกค้า/คู่ค้านี้" }, { status: 404 });
  }
  await logAudit(auth.user.id, "DELETE_CONTACT", "CONTACT", id);
  return NextResponse.json({ ok: true });
}
