import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";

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
      include: { items: true, payments: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    const body = await request.json();

    const metadataPatch = {
      ...(body.status !== undefined && { status: String(body.status) }),
      ...(body.issueDate !== undefined && { issueDate: String(body.issueDate) }),
      ...(body.dueDate !== undefined && { dueDate: String(body.dueDate) }),
      ...(body.referenceNo !== undefined && { referenceNo: String(body.referenceNo) }),
      ...(body.contactId !== undefined && {
        contactId: body.contactId ? String(body.contactId) : null,
      }),
      ...(body.customerName !== undefined && { customerName: String(body.customerName) }),
      ...(body.customerTaxId !== undefined && { customerTaxId: String(body.customerTaxId) }),
      ...(body.customerBranch !== undefined && { customerBranch: String(body.customerBranch) }),
      ...(body.customerAddress !== undefined && { customerAddress: String(body.customerAddress) }),
      ...(body.customerPhone !== undefined && { customerPhone: String(body.customerPhone) }),
      ...(body.projectName !== undefined && { projectName: String(body.projectName) }),
      ...(body.notes !== undefined && { notes: String(body.notes) }),
      ...(body.paymentTerms !== undefined && { paymentTerms: String(body.paymentTerms) }),
      ...(body.internalRemark !== undefined && { internalRemark: String(body.internalRemark) }),
    };

    const hasFinancialChange =
      body.items !== undefined ||
      body.vatMode !== undefined ||
      body.vatRate !== undefined ||
      body.discountType !== undefined ||
      body.discountValue !== undefined ||
      body.whtEnabled !== undefined ||
      body.whtRate !== undefined;

    // Quick status / metadata-only update (preserves accompanying notes, dueDate, etc.)
    if (!hasFinancialChange) {
      const updated = await prisma.erpDocument.update({
        where: { id },
        data: metadataPatch,
        include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
      });
      if (body.status !== undefined && existing.docType !== "QT") {
        await syncParentQtStatus(existing);
      }
      await logAudit(auth.user.id, "UPDATE_DOC_STATUS", "DOCUMENT", id, {
        status: updated.status,
        fields: Object.keys(metadataPatch),
      });
      return NextResponse.json({ document: updated });
    }

    const rawItems = Array.isArray(body.items) ? body.items : existing.items;
    const vatMode = String(body.vatMode ?? existing.vatMode);
    const vatRate =
      body.vatRate !== undefined
        ? Math.max(0, parseFiniteNumber(body.vatRate, existing.vatRate))
        : existing.vatRate;
    const discountType = body.discountType ?? existing.discountType;
    const discountValue =
      body.discountValue !== undefined
        ? Math.max(0, parseFiniteNumber(body.discountValue, existing.discountValue))
        : existing.discountValue;
    const whtEnabled =
      body.whtEnabled !== undefined ? Boolean(body.whtEnabled) : existing.whtEnabled;
    const whtRate =
      body.whtRate !== undefined
        ? Math.max(0, parseFiniteNumber(body.whtRate, existing.whtRate))
        : existing.whtRate;

    const calc = calculateDocumentTotals({
      items: rawItems.map((it: Record<string, unknown>) => ({
        quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
        unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
        discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
      })),
      vatMode,
      vatRate,
      discountType,
      discountValue,
      whtEnabled,
      whtRate,
    });

    // Recompute status after item/financial edits when payments exist so COMPLETED/PARTIAL stays accurate
    const effectivePaid =
      existing.payments.length > 0
        ? round2(existing.payments.reduce((acc, p) => acc + p.amount, 0))
        : existing.paidAmount;
    const baseStatus = body.status !== undefined ? String(body.status) : existing.status;
    let computedStatus = baseStatus;
    if (baseStatus !== "CANCELLED" && effectivePaid > 0.001) {
      computedStatus = effectivePaid >= calc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";
    }

    const updated = await prisma.$transaction(async (tx) => {
      if (Array.isArray(body.items)) {
        await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
      }
      return tx.erpDocument.update({
        where: { id },
        data: {
          ...metadataPatch,
          status: computedStatus,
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
                    imageUrl: normalizeWebImageUrl(typeof it.imageUrl === "string" ? it.imageUrl : ""),
                    quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
                    unit: String(it.unit ?? "ชุด"),
                    unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
                    discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
                    lineTotal: calc.itemTotals[idx] ?? 0,
                  })),
                },
              }
            : {}),
        },
        include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
      });
    });

    if (updated.status !== existing.status && existing.docType !== "QT") {
      await syncParentQtStatus(existing);
    }

    await logAudit(auth.user.id, "UPDATE_DOCUMENT", "DOCUMENT", id, {
      grandTotal: calc.grandTotal,
      status: updated.status,
    });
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
