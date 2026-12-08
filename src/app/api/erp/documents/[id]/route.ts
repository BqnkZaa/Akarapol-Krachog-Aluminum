import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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

  // Fetch child/related documents in the same sales chain (supports standalone BL/TIV roots too)
  const rootId = document.rootQtId || document.parentDocId || document.id;
  const relatedDocs = await prisma.erpDocument.findMany({
    where: {
      deletedAt: null,
      OR: [
        { id: rootId },
        { rootQtId: rootId },
        { parentDocId: rootId },
        { parentDocId: document.id },
      ],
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
  });

  return NextResponse.json({ document, relatedDocs });
}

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
    const existing = await prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
        payments: { orderBy: { paymentDate: "asc" } },
      },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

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
      ...(body.showStamp !== undefined && { showStamp: Boolean(body.showStamp) }),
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

    // Quick status / metadata-only update (e.g. toggling showStamp or status without changing financial totals)
    if (!hasFinancialChange) {
      const updated = await prisma.erpDocument.update({
        where: { id },
        data: metadataPatch,
        include: {
          items: { orderBy: { sortOrder: "asc" } },
          payments: { orderBy: { paymentDate: "asc" } },
        },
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

    const hasIncomingItems = Array.isArray(body.items);
    const incomingItems: Array<Record<string, unknown>> = hasIncomingItems
      ? (body.items as unknown[]).filter(
          (it): it is Record<string, unknown> =>
            Boolean(it) && typeof it === "object" && !Array.isArray(it)
        )
      : [];
    if (hasIncomingItems && incomingItems.length === 0) {
      return NextResponse.json(
        { error: "กรุณาเพิ่มอย่างน้อย 1 รายการในเอกสาร" },
        { status: 400 }
      );
    }
    const vatMode = body.vatMode !== undefined ? String(body.vatMode) : existing.vatMode;
    const vatRate =
      body.vatRate !== undefined
        ? Math.max(0, parseFiniteNumber(body.vatRate, existing.vatRate))
        : existing.vatRate;
    const discountType =
      body.discountType !== undefined
        ? body.discountType === "PERCENT"
          ? "PERCENT"
          : "AMOUNT"
        : existing.discountType;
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
      items: hasIncomingItems
        ? incomingItems.map((it) => ({
            quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
            unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
            discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
          }))
        : existing.items.map((it) => ({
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

    const headerUpdateData = {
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
    };

    const updated = hasIncomingItems
      ? await prisma.$transaction(async (tx) => {
          await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
          return tx.erpDocument.update({
            where: { id },
            data: {
              ...headerUpdateData,
              items: {
                create: incomingItems.map((it, idx) => ({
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
            },
            include: {
              items: { orderBy: { sortOrder: "asc" } },
              payments: { orderBy: { paymentDate: "asc" } },
            },
          });
        })
      : await prisma.erpDocument.update({
          where: { id },
          data: headerUpdateData,
          include: {
            items: { orderBy: { sortOrder: "asc" } },
            payments: { orderBy: { paymentDate: "asc" } },
          },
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
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบเอกสารนี้",
      p2002: "เลขที่เอกสารนี้มีอยู่ในระบบแล้ว",
      p2003: "ข้อมูลอ้างอิงลูกค้าไม่ถูกต้อง",
    });
    if (mapped) return mapped;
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
  try {
    const existing = await prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      select: { id: true, docType: true, rootQtId: true, parentDocId: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    await prisma.$transaction(async (tx) => {
      await tx.erpDocument.update({
        where: { id },
        data: { deletedAt: new Date(), status: "CANCELLED" },
      });
      if (existing.docType !== "QT") {
        await syncParentQtStatus(existing, tx);
      }
    });

    await logAudit(auth.user.id, "DELETE_DOCUMENT", "DOCUMENT", id);
    return NextResponse.json({ ok: true });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบเอกสารนี้" });
    if (mapped) return mapped;
    console.error("[api/erp/documents/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบเอกสารไม่สำเร็จ" }, { status: 500 });
  }
}
