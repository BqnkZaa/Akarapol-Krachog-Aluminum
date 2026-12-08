import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { getCurrentSessionTokenHash, hashPassword, logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpUser.findUnique({
      where: { id },
      select: { id: true, role: true, canViewPayroll: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบบัญชีผู้ใช้นี้" }, { status: 404 });
    }

    const data: Record<string, unknown> = {};
    let passwordReset = false;

    if (body.displayName !== undefined) {
      const trimmed = String(body.displayName).trim();
      if (!trimmed) {
        return NextResponse.json({ error: "กรุณาระบุชื่อแสดง" }, { status: 400 });
      }
      data.displayName = trimmed;
    }
    if (body.password !== undefined && body.password !== null && String(body.password) !== "") {
      const pwd = String(body.password);
      if (pwd.length < 6) {
        return NextResponse.json(
          { error: "รหัสผ่านต้องมีความยาวอย่างน้อย 6 ตัวอักษร" },
          { status: 400 }
        );
      }
      data.passwordHash = hashPassword(pwd);
      passwordReset = true;
    }

    if (auth.user.role === "OWNER") {
      if (
        typeof body.role === "string" &&
        ["OWNER", "OFFICE", "STAFF"].includes(body.role)
      ) {
        if (isSelf && body.role !== "OWNER") {
          return NextResponse.json(
            { error: "ไม่สามารถลดสิทธิ์บัญชีผู้ดูแลระบบ (OWNER) ที่กำลังใช้งานอยู่ได้" },
            { status: 400 }
          );
        }
        data.role = body.role;
      }

      const effectiveRole = (data.role as string | undefined) ?? existing.role;
      if (effectiveRole === "STAFF") {
        // STAFF accounts must never retain canViewPayroll = true (including demotion from OFFICE)
        data.canViewPayroll = false;
      } else if (effectiveRole === "OWNER") {
        if (data.role === "OWNER" || body.canViewPayroll !== undefined) {
          data.canViewPayroll = true;
        }
      } else if (body.canViewPayroll !== undefined) {
        data.canViewPayroll = Boolean(body.canViewPayroll);
      }

      if (body.isActive !== undefined) {
        if (isSelf && !Boolean(body.isActive)) {
          return NextResponse.json(
            { error: "ไม่สามารถปิดการใช้งานบัญชีที่กำลังใช้งานอยู่ได้" },
            { status: 400 }
          );
        }
        if (!isSelf) {
          data.isActive = Boolean(body.isActive);
        }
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

    const roleChanged = updated.role !== existing.role;
    const existingEffectivePayroll =
      existing.role === "OWNER" || (existing.role === "OFFICE" && existing.canViewPayroll);
    const updatedEffectivePayroll =
      updated.role === "OWNER" || (updated.role === "OFFICE" && updated.canViewPayroll);
    const payrollRevoked =
      (existing.canViewPayroll && !updated.canViewPayroll) ||
      (existingEffectivePayroll && !updatedEffectivePayroll);

    if (data.isActive === false || roleChanged || payrollRevoked) {
      await prisma.erpSession.deleteMany({
        where: { userId: id },
      });
    } else if (passwordReset) {
      const currentTokenHash = isSelf ? await getCurrentSessionTokenHash(request) : null;
      await prisma.erpSession.deleteMany({
        where: {
          userId: id,
          ...(currentTokenHash ? { tokenHash: { not: currentTokenHash } } : {}),
        },
      });
    }

    await logAudit(auth.user.id, "UPDATE_USER", "USER", id, { fields: Object.keys(data) });
    return NextResponse.json({
      user: {
        ...updated,
        canViewPayroll:
          updated.role === "OWNER" || (updated.role === "OFFICE" && updated.canViewPayroll),
      },
    });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบบัญชีผู้ใช้นี้",
      p2002: "อีเมลนี้ถูกใช้งานแล้ว",
    });
    if (mapped) return mapped;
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
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบบัญชีผู้ใช้นี้" });
    if (mapped) return mapped;
    console.error("[api/erp/users/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบผู้ใช้ไม่สำเร็จ" }, { status: 500 });
  }
}
