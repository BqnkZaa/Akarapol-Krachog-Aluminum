import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { hashPassword, logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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
  return NextResponse.json({
    users: users.map((u) => ({
      ...u,
      canViewPayroll: u.role === "OWNER" || (u.role === "OFFICE" && u.canViewPayroll),
    })),
  });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const email = String(body.email ?? "").trim().toLowerCase();
    const displayName = String(body.displayName ?? "").trim();
    const password = String(body.password ?? "");
    const role =
      typeof body.role === "string" && ["OWNER", "OFFICE", "STAFF"].includes(body.role)
        ? body.role
        : "STAFF";
    const canViewPayroll =
      role === "OWNER" ? true : role === "OFFICE" ? Boolean(body.canViewPayroll) : false;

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
    const mapped = mapPrismaErrorResponse(err, { p2002: "อีเมลนี้ถูกใช้งานแล้ว" });
    if (mapped) return mapped;
    console.error("[api/erp/users] POST error:", err);
    return NextResponse.json({ error: "สร้างบัญชีผู้ใช้ไม่สำเร็จ" }, { status: 500 });
  }
}
