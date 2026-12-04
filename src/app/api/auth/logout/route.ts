import { NextResponse } from "next/server";
import { clearSessionCookie, revokeCurrentSession } from "@/lib/auth";

export async function POST(request: Request) {
  try {
    await revokeCurrentSession(request);
    await clearSessionCookie();
    return NextResponse.json({ ok: true });
  } catch (err) {
    console.error("[api/auth/logout] Error:", err);
    return NextResponse.json({ ok: true });
  }
}
