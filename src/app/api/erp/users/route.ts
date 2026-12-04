import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { hashPassword, logAudit, requireApiAuth } from "@/lib/auth";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  const users = await prisma.erpUser.findMany({
    orderBy: { createdAt: "asc" },
    select: {
      id: true,
      email: true,
      displayName: true,
      role: true,
      canViewPayroll: true,
      isActive: true,
      lastLoginAt: true,
      createdAt: true,
    },
  });
  return NextResponse.json({ users });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  try {
    const body = await request.json();
    const email = String(body.email ?? "").trim().toLowerCase();
    const displayName = String(body.displayName ?? "").trim();
    const password = String(body.password ?? "");
    const role = ["OWNER", "OFFICE", "STAFF"].includes(body.role) ? body.role : "STAFF";
    const canViewPayroll = role === "OWNER" ? true : Boolean(body.canViewPayroll);

    if (!email || !displayName || password.length < 6) {
      return NextResponse.json(
        { error: "กรุณากรอกอีเมล ชื่อแสดง และรหัสผ่านอย่างน้อย 6 ตัวอักษร" },
        { status: 400 }
      );
    }

    const exists = await prisma.erpUser.findUnique({ where: { email } });
    if (exists) {
      return NextResponse.json({ error: "อีเมลนี้ถูกใช้งานแล้ว" }, { status: 409 });
    }

    const created = await prisma.erpUser.create({
      data: {
        email,
        displayName,
        passwordHash: hashPassword(password),
        role,
        canViewPayroll,
        isActive: true,
      },
      select: {
        id: true,
        email: true,
        displayName: true,
        role: true,
        canViewPayroll: true,
        isActive: true,
        createdAt: true,
      },
    });

    await logAudit(auth.user.id, "CREATE_USER", "USER", created.id, { email, role });
    return NextResponse.json({ user: created }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/users] POST error:", err);
    return NextResponse.json({ error: "สร้างบัญชีผู้ใช้ไม่สำเร็จ" }, { status: 500 });
  }
}
