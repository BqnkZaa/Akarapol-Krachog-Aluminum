import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import {
  createErpSession,
  logAudit,
  setSessionCookie,
  verifyPassword,
} from "@/lib/auth";
import { sanitizeCompanyForRole } from "@/lib/erp-api-helpers";

export async function POST(request: Request) {
  let body: Record<string, unknown>;
  try {
    const parsed = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return NextResponse.json({ error: "รูปแบบข้อมูลไม่ถูกต้อง" }, { status: 400 });
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "รูปแบบ JSON ไม่ถูกต้อง" }, { status: 400 });
  }

  try {
    const email = String(body.email ?? "").trim().toLowerCase();
    const password = String(body.password ?? "");
    const channel = body.channel === "APK" ? "APK" : "WEB";
    const deviceName = String(body.deviceName ?? (channel === "APK" ? "Android Device" : "Web Browser"));

    if (!email || !password) {
      return NextResponse.json(
        { error: "กรุณากรอกอีเมลและรหัสผ่าน" },
        { status: 400 }
      );
    }

    const user = await prisma.erpUser.findUnique({ where: { email } });
    if (!user || !user.isActive || !verifyPassword(password, user.passwordHash)) {
      return NextResponse.json(
        { error: "อีเมลหรือรหัสผ่านไม่ถูกต้อง" },
        { status: 401 }
      );
    }

    const { token, expiresAt } = await createErpSession(user.id, channel, deviceName);

    if (channel === "WEB") {
      await setSessionCookie(token, expiresAt);
    }

    await logAudit(user.id, "LOGIN", "USER", user.id, { channel, deviceName });

    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
    });

    return NextResponse.json({
      ok: true,
      token: channel === "APK" ? token : undefined,
      expiresAt: expiresAt.toISOString(),
      user: {
        id: user.id,
        email: user.email,
        displayName: user.displayName,
        role: user.role,
        canViewPayroll:
          user.role === "OWNER" || (user.role === "OFFICE" && user.canViewPayroll),
      },
      company: sanitizeCompanyForRole(company, user.role),
    });
  } catch (err) {
    console.error("[api/auth/login] Error:", err);
    return NextResponse.json(
      { error: "ไม่สามารถเข้าสู่ระบบได้ กรุณาลองใหม่อีกครั้ง" },
      { status: 500 }
    );
  }
}
