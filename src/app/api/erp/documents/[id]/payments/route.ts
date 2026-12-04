import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { round2 } from "@/lib/erp-calc";

async function syncParentQtStatus(doc: { rootQtId: string | null; parentDocId: string | null }) {
  const qtId = doc.rootQtId || doc.parentDocId;
  if (!qtId) return;
  const parent = await prisma.erpDocument.findFirst({
    where: { id: qtId, docType: "QT", deletedAt: null },
  });
  if (!parent || parent.status === "CANCELLED") return;

  const children = await prisma.erpDocument.findMany({
    where: {
      deletedAt: null,
      status: { not: "CANCELLED" },
      OR: [{ rootQtId: qtId }, { parentDocId: qtId }],
      docType: { in: ["BL", "TIV", "RC"] },
    },
    select: { status: true, installmentTotal: true },
  });
  if (children.length === 0) return;

  const allCompleted = children.every((c) => c.status === "COMPLETED");
  const nextParentStatus = allCompleted ? "COMPLETED" : "PARTIAL";
  if (parent.status !== nextParentStatus) {
    await prisma.erpDocument.update({
      where: { id: qtId },
      data: { status: nextParentStatus },
    });
  }
}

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

    const newPaid = round2(doc.payments.reduce((acc, p) => acc + p.amount, 0) + amount);
    const nextStatus = newPaid >= doc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";

    const updated = await prisma.erpDocument.update({
      where: { id },
      data: { paidAmount: newPaid, status: nextStatus },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
        payments: { orderBy: { paymentDate: "asc" } },
      },
    });

    await syncParentQtStatus(doc);

    await logAudit(auth.user.id, "RECORD_PAYMENT", "DOCUMENT", id, {
      amount,
      whtDeducted,
      netReceived,
      nextStatus,
    });

    return NextResponse.json({ payment, document: updated }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/documents/[id]/payments] POST error:", err);
    return NextResponse.json({ error: "บันทึกรับชำระเงินไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const { searchParams } = new URL(request.url);
  const paymentId = searchParams.get("paymentId");
  if (!paymentId) {
    return NextResponse.json({ error: "กรุณาระบุ paymentId" }, { status: 400 });
  }

  try {
    const doc = await prisma.erpDocument.findFirst({ where: { id, deletedAt: null } });
    if (!doc) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    await prisma.erpDocumentPayment.deleteMany({
      where: { id: paymentId, documentId: id },
    });

    const remainingPayments = await prisma.erpDocumentPayment.findMany({
      where: { documentId: id },
      orderBy: { paymentDate: "asc" },
    });
    const newPaid = round2(remainingPayments.reduce((acc, p) => acc + p.amount, 0));
    const nextStatus =
      newPaid <= 0.001
        ? "PENDING"
        : newPaid >= doc.grandTotal - 0.01
        ? "COMPLETED"
        : "PARTIAL";

    const updated = await prisma.erpDocument.update({
      where: { id },
      data: { paidAmount: newPaid, status: nextStatus },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
        payments: { orderBy: { paymentDate: "asc" } },
      },
    });

    await syncParentQtStatus(doc);
    await logAudit(auth.user.id, "DELETE_PAYMENT", "DOCUMENT", id, { paymentId, newPaid });

    return NextResponse.json({ ok: true, document: updated });
  } catch (err) {
    console.error("[api/erp/documents/[id]/payments] DELETE error:", err);
    return NextResponse.json({ error: "ลบรายการรับชำระไม่สำเร็จ" }, { status: 500 });
  }
}
