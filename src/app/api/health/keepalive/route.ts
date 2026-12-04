import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";

export const dynamic = "force-dynamic";

export async function GET() {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return NextResponse.json({
      ok: true,
      service: "akkaraphon-online-erp",
      timestamp: new Date().toISOString(),
    });
  } catch (err) {
    console.error("[api/health/keepalive] DB ping failed:", err);
    return NextResponse.json({ ok: false }, { status: 500 });
  }
}
