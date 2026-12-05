import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateExpenseTotals, parseFiniteNumber } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";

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

  try {
    const body = await request.json();
    const vendorName = String(body.vendorName ?? "").trim();
    const description = String(body.description ?? "").trim();
    const expenseDate = String(body.expenseDate ?? new Date().toISOString().slice(0, 10));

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

    const expNumber = await nextDocNumber("EXP", expenseDate);

    const expense = await prisma.erpExpense.create({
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

    await logAudit(auth.user.id, "CREATE_EXPENSE", "EXPENSE", expense.id, {
      expNumber,
      totalAmount: calc.totalAmount,
    });

    return NextResponse.json({ expense }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/expenses] POST error:", err);
    return NextResponse.json({ error: "บันทึกค่าใช้จ่ายไม่สำเร็จ" }, { status: 500 });
  }
}
