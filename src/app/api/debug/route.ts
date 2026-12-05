export const dynamic = "force-dynamic";
import prisma from "@/lib/prisma";
import { NextResponse } from "next/server";
import { requireApiAuth } from "@/lib/auth";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER"]);
  if (auth.error) return auth.error;

  const templates = await prisma.productTemplate.findMany({
    select: { id: true, name: true, standardBarLengthMm: true },
  });
  const allComps = await prisma.templateComponent.findMany({
    select: { id: true, label: true, barLengthMm: true },
  });
  return NextResponse.json({ templates, allComps });
}
