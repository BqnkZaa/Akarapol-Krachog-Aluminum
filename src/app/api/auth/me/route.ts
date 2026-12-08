import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { getCurrentUser } from "@/lib/auth";
import { sanitizeCompanyForRole } from "@/lib/erp-api-helpers";

export async function GET(request: Request) {
  try {
    const user = await getCurrentUser(request);
    if (!user) {
      return NextResponse.json({ authenticated: false, user: null }, { status: 401 });
    }
    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
    });
    return NextResponse.json({
      authenticated: true,
      user,
      company: sanitizeCompanyForRole(company, user.role),
    });
  } catch (err) {
    console.error("[api/auth/me] Error:", err);
    return NextResponse.json({ error: "Internal Server Error" }, { status: 500 });
  }
}
