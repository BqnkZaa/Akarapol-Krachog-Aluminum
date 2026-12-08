/**
 * src/lib/auth.ts
 * Dual-channel authentication & RBAC for Akkaraphon Online ERP.
 * - PC Web: HttpOnly SameSite=Lax session cookie (`erp_session`)
 * - Android APK: `Authorization: Bearer <token>` header
 * Uses Node built-in `crypto.scryptSync` + SHA-256 hashed opaque session tokens.
 */

import crypto from "node:crypto";
import { cookies } from "next/headers";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";

export const ERP_SESSION_COOKIE = "erp_session";
export const SESSION_TTL_DAYS = 30;

export type ErpRole = "OWNER" | "OFFICE" | "STAFF";

export interface AuthenticatedUser {
  id: string;
  email: string;
  displayName: string;
  role: ErpRole;
  canViewPayroll: boolean;
  isActive: boolean;
}

export function hashPassword(password: string): string {
  const salt = crypto.randomBytes(16).toString("hex");
  const derived = crypto.scryptSync(password, salt, 64).toString("hex");
  return `scrypt$${salt}$${derived}`;
}

export function verifyPassword(password: string, storedHash: string): boolean {
  const parts = storedHash.split("$");
  if (parts.length !== 3 || parts[0] !== "scrypt") return false;
  const [, salt, expectedHex] = parts;
  const actualBuf = crypto.scryptSync(password, salt, 64);
  const expectedBuf = Buffer.from(expectedHex, "hex");
  if (actualBuf.length !== expectedBuf.length) return false;
  return crypto.timingSafeEqual(actualBuf, expectedBuf);
}

export function hashSessionToken(token: string): string {
  return crypto.createHash("sha256").update(token).digest("hex");
}

export function generateSessionToken(): string {
  return crypto.randomBytes(32).toString("hex");
}

export async function createErpSession(
  userId: string,
  channel: "WEB" | "APK" = "WEB",
  deviceName = ""
): Promise<{ token: string; expiresAt: Date }> {
  const token = generateSessionToken();
  const tokenHash = hashSessionToken(token);
  const expiresAt = new Date(Date.now() + SESSION_TTL_DAYS * 24 * 60 * 60 * 1000);

  await prisma.erpSession.create({
    data: {
      userId,
      tokenHash,
      channel,
      deviceName: deviceName.slice(0, 120),
      expiresAt,
    },
  });

  await prisma.erpUser.update({
    where: { id: userId },
    data: { lastLoginAt: new Date() },
  });

  return { token, expiresAt };
}

export async function setSessionCookie(token: string, expiresAt: Date): Promise<void> {
  const cookieStore = await cookies();
  cookieStore.set(ERP_SESSION_COOKIE, token, {
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "lax",
    path: "/",
    expires: expiresAt,
  });
}

export async function clearSessionCookie(): Promise<void> {
  const cookieStore = await cookies();
  cookieStore.delete(ERP_SESSION_COOKIE);
}

async function extractToken(request?: Request): Promise<string | null> {
  if (request) {
    const authHeader = request.headers.get("authorization") ?? request.headers.get("Authorization");
    if (authHeader && authHeader.toLowerCase().startsWith("bearer ")) {
      const token = authHeader.slice(7).trim();
      if (token) return token;
    }
  }
  try {
    const cookieStore = await cookies();
    const cookieToken = cookieStore.get(ERP_SESSION_COOKIE)?.value?.trim();
    if (cookieToken) return cookieToken;
  } catch {
    // Request outside Next.js cookie context
  }
  return null;
}

export async function getCurrentUser(request?: Request): Promise<AuthenticatedUser | null> {
  const token = await extractToken(request);
  if (!token) return null;

  const tokenHash = hashSessionToken(token);
  const session = await prisma.erpSession.findUnique({
    where: { tokenHash },
    include: { user: true },
  });

  if (!session) return null;
  if (session.revokedAt !== null) return null;
  if (session.expiresAt.getTime() < Date.now()) return null;
  if (!session.user || !session.user.isActive) return null;

  const role = (session.user.role as ErpRole) || "STAFF";
  return {
    id: session.user.id,
    email: session.user.email,
    displayName: session.user.displayName,
    role,
    canViewPayroll: role === "OWNER" || (role === "OFFICE" && session.user.canViewPayroll),
    isActive: session.user.isActive,
  };
}

export async function getCurrentSessionTokenHash(request?: Request): Promise<string | null> {
  const token = await extractToken(request);
  return token ? hashSessionToken(token) : null;
}

export async function revokeCurrentSession(request?: Request): Promise<void> {
  const token = await extractToken(request);
  if (!token) return;
  const tokenHash = hashSessionToken(token);
  await prisma.erpSession.updateMany({
    where: { tokenHash, revokedAt: null },
    data: { revokedAt: new Date() },
  });
}

export async function requireApiAuth(
  request: Request,
  allowedRoles?: ErpRole[]
): Promise<{ user: AuthenticatedUser; error?: never } | { user?: never; error: NextResponse }> {
  const user = await getCurrentUser(request);
  if (!user) {
    return {
      error: NextResponse.json(
        { error: "กรุณาเข้าสู่ระบบก่อนใช้งาน (Unauthorized)" },
        { status: 401 }
      ),
    };
  }
  if (allowedRoles && !allowedRoles.includes(user.role)) {
    return {
      error: NextResponse.json(
        { error: "บัญชีนี้ไม่มีสิทธิ์ใช้งานส่วนนี้ (Forbidden)" },
        { status: 403 }
      ),
    };
  }
  return { user };
}

export async function requirePayrollApiAuth(
  request: Request
): Promise<{ user: AuthenticatedUser; error?: never } | { user?: never; error: NextResponse }> {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth;
  if (!auth.user.canViewPayroll && auth.user.role !== "OWNER") {
    return {
      error: NextResponse.json(
        { error: "บัญชีนี้ไม่ได้เปิดสิทธิ์เข้าถึงระบบค่าแรง/เงินเดือน" },
        { status: 403 }
      ),
    };
  }
  return auth;
}

export async function logAudit(
  userId: string | null,
  action: string,
  entityType: string,
  entityId: string,
  detail: Record<string, unknown> = {}
): Promise<void> {
  try {
    await prisma.erpAuditLog.create({
      data: {
        userId,
        action,
        entityType,
        entityId,
        detailJson: JSON.stringify(detail),
      },
    });
  } catch {
    // Non-fatal audit logging
  }
}
