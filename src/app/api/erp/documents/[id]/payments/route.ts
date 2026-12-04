import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { round2 } from "@/lib/erp-calc";

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;

  try {
    const doc = await prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      include: { payments: true },
    });
    if (!doc) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    const body = await request.json();
    const amount = round2(Math.max(0, Number(body.amount) || 0));
    const whtDeducted = round2(Math.max(0, Number(body.whtDeducted) || 0));
    const netReceived =
      body.netReceived !== undefined
        ? round2(Math.max(0, Number(body.netReceived)))
        : round2(Math.max(0, amount - whtDeducted));

    if (amount <= 0) {
      return NextResponse.json({ error: "กรุณาระบุจำนวนเงินรับชำระมากกว่า 0" }, { status: 400 });
    }

    const payment = await prisma.erpDocumentPayment.create({
      data: {
        documentId: id,
        paymentDate: String(body.paymentDate ?? new Date().toISOString().slice(0, 10)),
        amount,
        whtDeducted,
        netReceived,
        paymentMethod: String(body.paymentMethod ?? "TRANSFER"),
        bankAccount: String(body.bankAccount ?? ""),
        referenceNo: String(body.referenceNo ?? ""),
        note: String(body.note ?? ""),
        createdById: auth.user.id,
      },
    });

    const newPaid = round2(
      doc.payments.reduce((acc, p) => acc + p.amount, 0) + amount
    );
    const nextStatus =
      newPaid >= doc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";

    const updated = await prisma.erpDocument.update({
      where: { id },
      data: { paidAmount: newPaid, status: nextStatus },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
        payments: { orderBy: { paymentDate: "asc" } },
      },
    });

    await logAudit(auth.user.id, "RECORD_PAYMENT", "DOCUMENT", id, {
      amount,
      whtDeducted,
      netReceived,
      nextStatus,
    });

    return NextResponse.json({ payment, document: updated }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/documents/[id]/payments] error:", err);
    return NextResponse.json({ error: "บันทึกรับชำระเงินไม่สำเร็จ" }, { status: 500 });
  }
}
