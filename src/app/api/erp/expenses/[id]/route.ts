import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateExpenseTotals, parseFiniteNumber } from "@/lib/erp-calc";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpExpense.findFirst({ where: { id, deletedAt: null } });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบรายการค่าใช้จ่าย" }, { status: 404 });
    }

    const vatMode = String(body.vatMode ?? existing.vatMode);
    const vatRate =
      body.vatRate !== undefined
        ? Math.max(0, parseFiniteNumber(body.vatRate, existing.vatRate))
        : existing.vatRate;
    const whtRate =
      body.whtRate !== undefined
        ? Math.max(0, parseFiniteNumber(body.whtRate, existing.whtRate))
        : existing.whtRate;
    // When INCLUDE_VAT, calculateExpenseTotals expects VAT-inclusive gross total (totalAmount)
    const fallbackAmount =
      vatMode === "INCLUDE_VAT" ? existing.totalAmount : existing.amountBeforeVat;
    const amount =
      body.amount !== undefined
        ? Math.max(0, parseFiniteNumber(body.amount, fallbackAmount))
        : fallbackAmount;

    let vendorContactIdPatch: { vendorContactId: string | null } | undefined;
    if (body.vendorContactId !== undefined) {
      const rawVendorId =
        body.vendorContactId === null ? "" : String(body.vendorContactId).trim();
      if (!rawVendorId) {
        vendorContactIdPatch = { vendorContactId: null };
      } else {
        const contact = await prisma.erpContact.findFirst({
          where: {
            id: rawVendorId,
            ...(rawVendorId !== existing.vendorContactId ? { deletedAt: null } : {}),
          },
          select: { id: true },
        });
        if (!contact) {
          return NextResponse.json(
            { error: "ไม่พบข้อมูลผู้รับเงิน / คู่ค้าที่ระบุ" },
            { status: 400 }
          );
        }
        vendorContactIdPatch = { vendorContactId: contact.id };
      }
    }

    const calc = calculateExpenseTotals({ amount, vatMode, vatRate, whtRate });

    const expense = await prisma.erpExpense.update({
      where: { id },
      data: {
        ...(body.expenseDate !== undefined && { expenseDate: String(body.expenseDate) }),
        ...(vendorContactIdPatch ?? {}),
        ...(body.vendorName !== undefined && { vendorName: String(body.vendorName) }),
        ...(body.vendorTaxId !== undefined && { vendorTaxId: String(body.vendorTaxId) }),
        ...(body.vendorAddress !== undefined && { vendorAddress: String(body.vendorAddress) }),
        ...(body.category !== undefined && { category: String(body.category) }),
        ...(body.description !== undefined && { description: String(body.description) }),
        ...(body.referenceNo !== undefined && { referenceNo: String(body.referenceNo) }),
        ...(body.paymentMethod !== undefined && { paymentMethod: String(body.paymentMethod) }),
        ...(body.status !== undefined && { status: String(body.status) }),
        ...(body.note !== undefined && { note: String(body.note) }),
        vatMode,
        vatRate,
        amountBeforeVat: calc.amountBeforeVat,
        vatAmount: calc.vatAmount,
        totalAmount: calc.totalAmount,
        whtRate,
        whtAmount: calc.whtAmount,
        netPaid: calc.netPaid,
      },
    });
    await logAudit(auth.user.id, "UPDATE_EXPENSE", "EXPENSE", id);
    return NextResponse.json({ expense });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบรายการค่าใช้จ่าย",
      p2003: "ข้อมูลอ้างอิงไม่ถูกต้อง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/expenses/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขค่าใช้จ่ายไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const deleted = await prisma.erpExpense.updateMany({
    where: { id, deletedAt: null },
    data: { deletedAt: new Date(), status: "CANCELLED" },
  });
  if (deleted.count === 0) {
    return NextResponse.json({ error: "ไม่พบรายการค่าใช้จ่าย" }, { status: 404 });
  }
  await logAudit(auth.user.id, "DELETE_EXPENSE", "EXPENSE", id);
  return NextResponse.json({ ok: true });
}
