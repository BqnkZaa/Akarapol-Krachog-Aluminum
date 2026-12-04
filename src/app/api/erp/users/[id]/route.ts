import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { hashPassword, logAudit, requireApiAuth } from "@/lib/auth";

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const isSelf = auth.user.id === id;
  if (!isSelf && auth.user.role !== "OWNER") {
    return NextResponse.json({ error: "ไม่มีสิทธิ์แก้ไขผู้ใช้อื่น" }, { status: 403 });
  }

  try {
    const body = await request.json();
    const data: Record<string, unknown> = {};

    if (body.displayName !== undefined) {
      data.displayName = String(body.displayName).trim();
    }
    if (body.password && String(body.password).length >= 6) {
      data.passwordHash = hashPassword(String(body.password));
    }

    if (auth.user.role === "OWNER") {
      if (body.role && ["OWNER", "OFFICE", "STAFF"].includes(body.role)) {
        data.role = body.role;
      }
      if (body.canViewPayroll !== undefined) {
        data.canViewPayroll = Boolean(body.canViewPayroll);
      }
      if (body.isActive !== undefined && !isSelf) {
        data.isActive = Boolean(body.isActive);
      }
    }

    const updated = await prisma.erpUser.update({
      where: { id },
      data,
      select: {
        id: true,
        email: true,
        displayName: true,
        role: true,
        canViewPayroll: true,
        isActive: true,
        lastLoginAt: true,
      },
    });

    if (data.isActive === false) {
      await prisma.erpSession.updateMany({
        where: { userId: id, revokedAt: null },
        data: { revokedAt: new Date() },
      });
    }

    await logAudit(auth.user.id, "UPDATE_USER", "USER", id, { fields: Object.keys(data) });
    return NextResponse.json({ user: updated });
  } catch (err) {
    console.error("[api/erp/users/[id]] PATCH error:", err);
    return NextResponse.json({ error: "อัปเดตข้อมูลผู้ใช้ไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  if (auth.user.id === id) {
    return NextResponse.json({ error: "ไม่สามารถลบบัญชีที่กำลังใช้งานอยู่ได้" }, { status: 400 });
  }

  try {
    await prisma.erpUser.delete({ where: { id } });
    await logAudit(auth.user.id, "DELETE_USER", "USER", id);
    return NextResponse.json({ ok: true });
  } catch (err) {
    console.error("[api/erp/users/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบผู้ใช้ไม่สำเร็จ" }, { status: 500 });
  }
}
