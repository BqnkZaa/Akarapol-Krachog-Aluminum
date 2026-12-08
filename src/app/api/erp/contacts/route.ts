import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const type = searchParams.get("type");
  const q = searchParams.get("q")?.trim() ?? "";

  const contacts = await prisma.erpContact.findMany({
    where: {
      deletedAt: null,
      ...(type && type !== "ALL"
        ? { OR: [{ contactType: type }, { contactType: "BOTH" }] }
        : {}),
      ...(q
        ? {
            OR: [
              { name: { contains: q, mode: "insensitive" } },
              { taxId: { contains: q, mode: "insensitive" } },
              { phone: { contains: q, mode: "insensitive" } },
              { contactName: { contains: q, mode: "insensitive" } },
            ],
          }
        : {}),
    },
    orderBy: { updatedAt: "desc" },
  });

  return NextResponse.json({ contacts });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const name = String(body.name ?? "").trim();
    if (!name) {
      return NextResponse.json({ error: "กรุณาระบุชื่อลูกค้า / คู่ค้า" }, { status: 400 });
    }

    const contact = await prisma.erpContact.create({
      data: {
        contactType:
          typeof body.contactType === "string" &&
          ["CUSTOMER", "VENDOR", "BOTH"].includes(body.contactType)
            ? body.contactType
            : "CUSTOMER",
        code: String(body.code ?? "").trim(),
        name,
        branchName: String(body.branchName ?? "สำนักงานใหญ่").trim(),
        taxId: String(body.taxId ?? "").trim(),
        address: String(body.address ?? "").trim(),
        contactName: String(body.contactName ?? "").trim(),
        phone: String(body.phone ?? "").trim(),
        email: String(body.email ?? "").trim(),
        note: String(body.note ?? "").trim(),
      },
    });

    await logAudit(auth.user.id, "CREATE_CONTACT", "CONTACT", contact.id, { name });
    return NextResponse.json({ contact }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err);
    if (mapped) return mapped;
    console.error("[api/erp/contacts] POST error:", err);
    return NextResponse.json({ error: "บันทึกลูกค้า/คู่ค้าไม่สำเร็จ" }, { status: 500 });
  }
}
