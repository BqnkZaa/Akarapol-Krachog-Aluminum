import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { calculateExpenseTotals, parseFiniteNumber } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const category = searchParams.get("category");
  const q = searchParams.get("q")?.trim() ?? "";

  const expenses = await prisma.erpExpense.findMany({
    where: {
      deletedAt: null,
      ...(category && category !== "ALL" ? { category } : {}),
      ...(q
        ? {
            OR: [
              { expNumber: { contains: q, mode: "insensitive" } },
              { vendorName: { contains: q, mode: "insensitive" } },
              { description: { contains: q, mode: "insensitive" } },
            ],
          }
        : {}),
    },
    include: {
      whtCerts: {
        where: { deletedAt: null },
        select: { id: true, certNumber: true, formType: true, whtAmount: true },
      },
    },
    orderBy: [{ expenseDate: "desc" }, { createdAt: "desc" }],
  });

  return NextResponse.json({ expenses });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const vendorName = String(body.vendorName ?? "").trim();
    const description = String(body.description ?? "").trim();
    const rawDate = typeof body.expenseDate === "string" ? body.expenseDate.trim() : "";
    const expenseDate = rawDate || todayBangkokIso();

    if (!vendorName || !description) {
      return NextResponse.json({ error: "กรุณาระบุชื่อผู้รับเงินและรายละเอียดค่าใช้จ่าย" }, { status: 400 });
    }

    const vatMode = String(body.vatMode ?? "NO_VAT");
    const vatRate = Math.max(0, parseFiniteNumber(body.vatRate, 7));
    const whtRate = Math.max(0, parseFiniteNumber(body.whtRate, 0));
    const calc = calculateExpenseTotals({
      amount: Math.max(0, parseFiniteNumber(body.amount, 0)),
      vatMode,
      vatRate,
      whtRate,
    });

    const expense = await prisma.$transaction(async (tx) => {
      const expNumber = await nextDocNumber("EXP", expenseDate, tx);
      return tx.erpExpense.create({
        data: {
          expNumber,
          expenseDate,
          vendorContactId: body.vendorContactId ? String(body.vendorContactId) : null,
          vendorName,
          vendorTaxId: String(body.vendorTaxId ?? "").trim(),
          vendorAddress: String(body.vendorAddress ?? "").trim(),
          category: String(body.category ?? "ค่าวัสดุอุปกรณ์ (อลูมิเนียม/กระจก/ฮาร์ดแวร์)"),
          description,
          referenceNo: String(body.referenceNo ?? "").trim(),
          vatMode,
          vatRate,
          amountBeforeVat: calc.amountBeforeVat,
          vatAmount: calc.vatAmount,
          totalAmount: calc.totalAmount,
          whtRate,
          whtAmount: calc.whtAmount,
          netPaid: calc.netPaid,
          paymentMethod: String(body.paymentMethod ?? "TRANSFER"),
          status: String(body.status ?? "PAID"),
          note: String(body.note ?? ""),
          createdById: auth.user.id,
        },
      });
    });

    await logAudit(auth.user.id, "CREATE_EXPENSE", "EXPENSE", expense.id, {
      expNumber: expense.expNumber,
      totalAmount: calc.totalAmount,
    });

    return NextResponse.json({ expense }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "เลขที่เอกสารค่าใช้จ่ายนี้มีอยู่ในระบบแล้ว",
      p2003: "ข้อมูลอ้างอิงคู่ค้าไม่ถูกต้อง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/expenses] POST error:", err);
    return NextResponse.json({ error: "บันทึกค่าใช้จ่ายไม่สำเร็จ" }, { status: 500 });
  }
}
