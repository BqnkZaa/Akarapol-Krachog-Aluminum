import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const document = await prisma.erpDocument.findFirst({
    where: { id, deletedAt: null },
    include: {
      items: { orderBy: { sortOrder: "asc" } },
      payments: { orderBy: { paymentDate: "asc" } },
    },
  });

  if (!document) {
    return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
  }

  // Fetch child/related documents in the same sales chain
  const rootId = document.rootQtId || (document.docType === "QT" ? document.id : document.parentDocId);
  const relatedDocs = rootId
    ? await prisma.erpDocument.findMany({
        where: {
          deletedAt: null,
          OR: [{ id: rootId }, { rootQtId: rootId }, { parentDocId: document.id }],
        },
        select: {
          id: true,
          docType: true,
          docNumber: true,
          status: true,
          issueDate: true,
          installmentNo: true,
          installmentTotal: true,
          installmentLabel: true,
          grandTotal: true,
          paidAmount: true,
        },
        orderBy: [{ createdAt: "asc" }],
      })
    : [];

  return NextResponse.json({ document, relatedDocs });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const existing = await prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      include: { items: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    const body = await request.json();

    // Quick status-only update
    if (body.status && body.items === undefined && body.customerName === undefined) {
      const updated = await prisma.erpDocument.update({
        where: { id },
        data: { status: String(body.status) },
        include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
      });
      await logAudit(auth.user.id, "UPDATE_DOC_STATUS", "DOCUMENT", id, { status: body.status });
      return NextResponse.json({ document: updated });
    }

    const rawItems = Array.isArray(body.items) ? body.items : existing.items;
    const vatMode = String(body.vatMode ?? existing.vatMode);
    const vatRate = body.vatRate !== undefined ? Number(body.vatRate) : existing.vatRate;
    const discountType = body.discountType ?? existing.discountType;
    const discountValue =
      body.discountValue !== undefined ? Number(body.discountValue) || 0 : existing.discountValue;
    const whtEnabled =
      body.whtEnabled !== undefined ? Boolean(body.whtEnabled) : existing.whtEnabled;
    const whtRate = body.whtRate !== undefined ? Number(body.whtRate) : existing.whtRate;

    const calc = calculateDocumentTotals({
      items: rawItems.map((it: Record<string, unknown>) => ({
        quantity: Number(it.quantity) || 0,
        unitPrice: Number(it.unitPrice) || 0,
        discount: Number(it.discount) || 0,
      })),
      vatMode,
      vatRate,
      discountType,
      discountValue,
      whtEnabled,
      whtRate,
    });

    const updated = await prisma.$transaction(async (tx) => {
      if (Array.isArray(body.items)) {
        await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
      }
      return tx.erpDocument.update({
        where: { id },
        data: {
          ...(body.status !== undefined && { status: String(body.status) }),
          ...(body.issueDate !== undefined && { issueDate: String(body.issueDate) }),
          ...(body.dueDate !== undefined && { dueDate: String(body.dueDate) }),
          ...(body.referenceNo !== undefined && { referenceNo: String(body.referenceNo) }),
          ...(body.contactId !== undefined && { contactId: body.contactId ? String(body.contactId) : null }),
          ...(body.customerName !== undefined && { customerName: String(body.customerName) }),
          ...(body.customerTaxId !== undefined && { customerTaxId: String(body.customerTaxId) }),
          ...(body.customerBranch !== undefined && { customerBranch: String(body.customerBranch) }),
          ...(body.customerAddress !== undefined && { customerAddress: String(body.customerAddress) }),
          ...(body.customerPhone !== undefined && { customerPhone: String(body.customerPhone) }),
          ...(body.projectName !== undefined && { projectName: String(body.projectName) }),
          ...(body.notes !== undefined && { notes: String(body.notes) }),
          ...(body.paymentTerms !== undefined && { paymentTerms: String(body.paymentTerms) }),
          ...(body.internalRemark !== undefined && { internalRemark: String(body.internalRemark) }),
          vatMode,
          vatRate,
          discountType,
          discountValue,
          discountAmount: calc.discountAmount,
          subtotal: calc.subtotal,
          afterDiscount: calc.afterDiscount,
          priceBeforeVat: calc.priceBeforeVat,
          vatAmount: calc.vatAmount,
          grandTotal: calc.grandTotal,
          whtEnabled,
          whtRate,
          whtAmount: calc.whtAmount,
          netPayable: calc.netPayable,
          bahtText: calc.bahtText,
          ...(Array.isArray(body.items)
            ? {
                items: {
                  create: rawItems.map((it: Record<string, unknown>, idx: number) => ({
                    sortOrder: idx,
                    itemCode: String(it.itemCode ?? ""),
                    description: String(it.description ?? ""),
                    subText: String(it.subText ?? ""),
                    quantity: Number(it.quantity) || 0,
                    unit: String(it.unit ?? "ชุด"),
                    unitPrice: Number(it.unitPrice) || 0,
                    discount: Number(it.discount) || 0,
                    lineTotal: calc.itemTotals[idx] ?? 0,
                  })),
                },
              }
            : {}),
        },
        include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
      });
    });

    await logAudit(auth.user.id, "UPDATE_DOCUMENT", "DOCUMENT", id, { grandTotal: calc.grandTotal });
    return NextResponse.json({ document: updated });
  } catch (err) {
    console.error("[api/erp/documents/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขเอกสารไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  await prisma.erpDocument.updateMany({
    where: { id },
    data: { deletedAt: new Date(), status: "CANCELLED" },
  });
  await logAudit(auth.user.id, "DELETE_DOCUMENT", "DOCUMENT", id);
  return NextResponse.json({ ok: true });
}
