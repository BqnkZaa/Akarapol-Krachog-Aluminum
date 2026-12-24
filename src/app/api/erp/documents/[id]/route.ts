import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { ApiHttpError, mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";
import { isNonFinancialDocType } from "@/components/erp/erp-labels";
import {
  sanitizeHandoverSignatureDataUrl,
  sanitizeHandoverSignedDate,
  sanitizeHandoverSignerName,
  todayHandoverSignedDate,
} from "@/lib/erp-handover";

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
      parentDocId: true,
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
    const ALLOWED_DOC_STATUSES = new Set([
      "DRAFT",
      "PENDING",
      "APPROVED",
      "PARTIAL",
      "COMPLETED",
      "CANCELLED",
    ]);
    let validatedStatus: string | undefined;
    if (body.status !== undefined) {
      const normalized =
        body.status !== null ? String(body.status).trim().toUpperCase() : "";
      if (!normalized || !ALLOWED_DOC_STATUSES.has(normalized)) {
        return NextResponse.json(
          { error: `สถานะเอกสารไม่ถูกต้อง (${normalized || "ว่าง"})` },
          { status: 400 }
        );
      }
      validatedStatus = normalized;
    }

    const metadataPatch = {
      ...(validatedStatus !== undefined && { status: validatedStatus }),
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
      ...(body.installmentLabel !== undefined && {
        installmentLabel: String(body.installmentLabel),
      }),
      ...(body.showStamp !== undefined && { showStamp: Boolean(body.showStamp) }),
      ...(body.notes !== undefined && { notes: String(body.notes) }),
      ...(body.paymentTerms !== undefined && { paymentTerms: String(body.paymentTerms) }),
      ...(body.internalRemark !== undefined && { internalRemark: String(body.internalRemark) }),
      ...(body.customerSignature !== undefined && {
        customerSignature: sanitizeHandoverSignatureDataUrl(body.customerSignature),
      }),
      ...(body.customerSignedName !== undefined && {
        customerSignedName: sanitizeHandoverSignerName(body.customerSignedName),
      }),
      ...(body.customerSignedAt !== undefined && {
        customerSignedAt: sanitizeHandoverSignedDate(body.customerSignedAt),
      }),
      ...(body.delivererSignature !== undefined && {
        delivererSignature: sanitizeHandoverSignatureDataUrl(body.delivererSignature),
      }),
      ...(body.delivererSignedName !== undefined && {
        delivererSignedName: sanitizeHandoverSignerName(body.delivererSignedName),
      }),
      ...(body.delivererSignedAt !== undefined && {
        delivererSignedAt: sanitizeHandoverSignedDate(body.delivererSignedAt),
      }),
    };

    const hasFinancialChange =
      body.items !== undefined ||
      body.vatMode !== undefined ||
      body.vatRate !== undefined ||
      body.discountType !== undefined ||
      body.discountValue !== undefined ||
      body.whtEnabled !== undefined ||
      body.whtRate !== undefined;

    const hasIncomingItems = Array.isArray(body.items);
    const incomingItems: Array<Record<string, unknown>> = hasIncomingItems
      ? (body.items as unknown[]).filter(
          (it): it is Record<string, unknown> =>
            Boolean(it) && typeof it === "object" && !Array.isArray(it)
        )
      : [];
    if (hasFinancialChange && hasIncomingItems && incomingItems.length === 0) {
      return NextResponse.json(
        { error: "กรุณาเพิ่มอย่างน้อย 1 รายการในเอกสาร" },
        { status: 400 }
      );
    }

    const txResult = await prisma.$transaction(
      async (tx) => {
        const locked = await tx.$queryRaw<Array<{ id: string }>>`
          SELECT id FROM "erp_documents" WHERE id = ${id} AND "deletedAt" IS NULL FOR UPDATE
        `;
        if (locked.length === 0) {
          return null;
        }

        const existing = await tx.erpDocument.findFirst({
          where: { id, deletedAt: null },
          include: {
            items: { orderBy: { sortOrder: "asc" } },
            payments: { orderBy: { paymentDate: "asc" } },
          },
        });
        if (!existing) {
          return null;
        }

        // Quick status / metadata-only update (e.g. toggling showStamp or status without changing financial totals)
        if (!hasFinancialChange) {
          const effectivePaid =
            existing.payments.length > 0
              ? round2(existing.payments.reduce((acc, p) => acc + p.amount, 0))
              : existing.paidAmount;
          const nextStatus =
            metadataPatch.status !== undefined ? metadataPatch.status : existing.status;

          let statusPaidOverride: { status?: string; paidAmount?: number; dueDate?: string } = {};
          if (existing.docType === "RC") {
            statusPaidOverride =
              nextStatus === "CANCELLED"
                ? { status: "CANCELLED", paidAmount: 0 }
                : { status: "COMPLETED", paidAmount: existing.grandTotal };
          } else if (existing.docType === "HO") {
            const nextCustSig =
              metadataPatch.customerSignature !== undefined
                ? metadataPatch.customerSignature
                : existing.customerSignature;
            if (
              nextCustSig &&
              validatedStatus === undefined &&
              (existing.status === "PENDING" || existing.status === "DRAFT")
            ) {
              statusPaidOverride.status = "COMPLETED";
            }
            if (
              nextCustSig &&
              metadataPatch.dueDate === undefined &&
              !existing.dueDate.trim()
            ) {
              statusPaidOverride.dueDate =
                metadataPatch.customerSignedAt ||
                existing.customerSignedAt ||
                todayHandoverSignedDate();
            }
          } else if (nextStatus !== "CANCELLED" && effectivePaid > 0.001) {
            statusPaidOverride = {
              status:
                effectivePaid >= existing.grandTotal - 0.01
                  ? "COMPLETED"
                  : "PARTIAL",
              paidAmount: effectivePaid,
            };
          }

          const updated = await tx.erpDocument.update({
            where: { id },
            data: {
              ...metadataPatch,
              ...statusPaidOverride,
            },
            include: {
              items: { orderBy: { sortOrder: "asc" } },
              payments: { orderBy: { paymentDate: "asc" } },
            },
          });
          let finalUpdated = updated;
          if (updated.status !== existing.status) {
            if (updated.status !== "CANCELLED" && existing.docType === "QT") {
              const activeQtChildren = await tx.erpDocument.count({
                where: {
                  deletedAt: null,
                  status: { not: "CANCELLED" },
                  OR: [{ rootQtId: id }, { parentDocId: id }],
                  docType: { in: ["BL", "TIV", "RC"] },
                },
              });
              if (activeQtChildren > 0) {
                await syncParentQtStatus({ rootQtId: id, parentDocId: null }, tx);
                const refreshed = await tx.erpDocument.findUnique({
                  where: { id },
                  include: {
                    items: { orderBy: { sortOrder: "asc" } },
                    payments: { orderBy: { paymentDate: "asc" } },
                  },
                });
                if (refreshed) finalUpdated = refreshed;
              }
            } else if (
              updated.status !== "CANCELLED" &&
              (existing.docType === "BL" || existing.docType === "INV")
            ) {
              const activeBlChildren = await tx.erpDocument.count({
                where: {
                  parentDocId: id,
                  deletedAt: null,
                  status: { not: "CANCELLED" },
                  docType: { in: ["TIV", "RC"] },
                },
              });
              if (activeBlChildren > 0) {
                await syncParentQtStatus(
                  { rootQtId: existing.rootQtId, parentDocId: id },
                  tx
                );
                const refreshed = await tx.erpDocument.findUnique({
                  where: { id },
                  include: {
                    items: { orderBy: { sortOrder: "asc" } },
                    payments: { orderBy: { paymentDate: "asc" } },
                  },
                });
                if (refreshed) finalUpdated = refreshed;
              } else {
                await syncParentQtStatus(existing, tx);
              }
            } else if (existing.docType !== "QT" && !isNonFinancialDocType(existing.docType)) {
              await syncParentQtStatus(existing, tx);
            }
          }
          return {
            updated: finalUpdated,
            auditAction: "UPDATE_DOC_STATUS" as const,
            auditMeta: {
              status: finalUpdated.status,
              fields: Object.keys(metadataPatch),
            },
          };
        }

        const nonFinancial = isNonFinancialDocType(existing.docType);
        const vatMode = nonFinancial
          ? "NO_VAT"
          : body.vatMode !== undefined
          ? String(body.vatMode)
          : existing.vatMode;
        const vatRate = nonFinancial
          ? 0
          : body.vatRate !== undefined
          ? Math.max(0, parseFiniteNumber(body.vatRate, existing.vatRate))
          : existing.vatRate;
        const discountType =
          body.discountType !== undefined
            ? body.discountType === "PERCENT"
              ? "PERCENT"
              : "AMOUNT"
            : existing.discountType;
        const discountValue = nonFinancial
          ? 0
          : body.discountValue !== undefined
          ? Math.max(0, parseFiniteNumber(body.discountValue, existing.discountValue))
          : existing.discountValue;
        const whtEnabled = nonFinancial
          ? false
          : body.whtEnabled !== undefined
          ? Boolean(body.whtEnabled)
          : existing.whtEnabled;
        const whtRate = nonFinancial
          ? 0
          : body.whtRate !== undefined
          ? Math.max(0, parseFiniteNumber(body.whtRate, existing.whtRate))
          : existing.whtRate;

        const calc = calculateDocumentTotals({
          items: hasIncomingItems
            ? incomingItems.map((it) => ({
                quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
                unitPrice: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
                discount: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.discount, 0)),
              }))
            : existing.items.map((it) => ({
                quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
                unitPrice: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
                discount: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.discount, 0)),
              })),
          vatMode,
          vatRate,
          discountType,
          discountValue,
          whtEnabled,
          whtRate,
        });

        // Recompute status & paidAmount under row lock so concurrent payments or RC edits stay accurate
        const effectivePaid =
          existing.payments.length > 0
            ? round2(existing.payments.reduce((acc, p) => acc + p.amount, 0))
            : existing.paidAmount;
        const baseStatus =
          validatedStatus !== undefined ? validatedStatus : existing.status;
        let computedStatus = baseStatus;
        let resolvedPaidAmount = effectivePaid;

        if (
          existing.docType !== "RC" &&
          baseStatus !== "CANCELLED" &&
          effectivePaid > 0.01 &&
          calc.grandTotal < effectivePaid - 0.01
        ) {
          throw new ApiHttpError(
            409,
            `ไม่สามารถแก้ไขยอดสุทธิ (${calc.grandTotal.toFixed(2)} บาท) ให้ต่ำกว่ายอดที่รับชำระแล้ว (${effectivePaid.toFixed(2)} บาท) กรุณาลบรายการรับชำระก่อนแก้ไขยอด`
          );
        }

        if (existing.docType === "RC") {
          if (baseStatus === "CANCELLED") {
            computedStatus = "CANCELLED";
            resolvedPaidAmount = 0;
          } else {
            computedStatus = "COMPLETED";
            resolvedPaidAmount = calc.grandTotal;
          }
        } else if (baseStatus !== "CANCELLED" && effectivePaid > 0.001) {
          computedStatus = effectivePaid >= calc.grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";
        }

        const headerUpdateData = {
          ...metadataPatch,
          status: computedStatus,
          paidAmount: resolvedPaidAmount,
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
          bahtText: nonFinancial ? "" : calc.bahtText,
        };

        if (hasIncomingItems) {
          await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
        }
        const updated = await tx.erpDocument.update({
          where: { id },
          data: hasIncomingItems
            ? {
                ...headerUpdateData,
                items: {
                  create: incomingItems.map((it, idx) => ({
                    sortOrder: idx,
                    itemCode: String(it.itemCode ?? ""),
                    description: String(it.description ?? ""),
                    subText: String(it.subText ?? ""),
                    imageUrl: normalizeWebImageUrl(
                      typeof it.imageUrl === "string" ? it.imageUrl : ""
                    ),
                    quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
                    unit: String(it.unit ?? "ชุด"),
                    unitPrice: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
                    discount: nonFinancial ? 0 : Math.max(0, parseFiniteNumber(it.discount, 0)),
                    lineTotal: nonFinancial ? 0 : calc.itemTotals[idx] ?? 0,
                  })),
                },
              }
            : headerUpdateData,
          include: {
            items: { orderBy: { sortOrder: "asc" } },
            payments: { orderBy: { paymentDate: "asc" } },
          },
        });

        let finalUpdated = updated;
        if (updated.status !== existing.status) {
          if (updated.status !== "CANCELLED" && existing.docType === "QT") {
            const activeQtChildren = await tx.erpDocument.count({
              where: {
                deletedAt: null,
                status: { not: "CANCELLED" },
                OR: [{ rootQtId: id }, { parentDocId: id }],
                docType: { in: ["BL", "TIV", "RC"] },
              },
            });
            if (activeQtChildren > 0) {
              await syncParentQtStatus({ rootQtId: id, parentDocId: null }, tx);
              const refreshed = await tx.erpDocument.findUnique({
                where: { id },
                include: {
                  items: { orderBy: { sortOrder: "asc" } },
                  payments: { orderBy: { paymentDate: "asc" } },
                },
              });
              if (refreshed) finalUpdated = refreshed;
            }
          } else if (
            updated.status !== "CANCELLED" &&
            (existing.docType === "BL" || existing.docType === "INV")
          ) {
            const activeBlChildren = await tx.erpDocument.count({
              where: {
                parentDocId: id,
                deletedAt: null,
                status: { not: "CANCELLED" },
                docType: { in: ["TIV", "RC"] },
              },
            });
            if (activeBlChildren > 0) {
              await syncParentQtStatus(
                { rootQtId: existing.rootQtId, parentDocId: id },
                tx
              );
              const refreshed = await tx.erpDocument.findUnique({
                where: { id },
                include: {
                  items: { orderBy: { sortOrder: "asc" } },
                  payments: { orderBy: { paymentDate: "asc" } },
                },
              });
              if (refreshed) finalUpdated = refreshed;
            } else {
              await syncParentQtStatus(existing, tx);
            }
          } else if (existing.docType !== "QT") {
            await syncParentQtStatus(existing, tx);
          }
        }

        return {
          updated: finalUpdated,
          auditAction: "UPDATE_DOCUMENT" as const,
          auditMeta: {
            grandTotal: calc.grandTotal,
            status: finalUpdated.status,
          },
        };
      },
      { maxWait: 10000, timeout: 15000 }
    );

    if (!txResult) {
      return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
    }

    await logAudit(auth.user.id, txResult.auditAction, "DOCUMENT", id, txResult.auditMeta);
    return NextResponse.json({ document: txResult.updated });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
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
      if (existing.docType !== "QT" && !isNonFinancialDocType(existing.docType)) {
        await syncParentQtStatus(existing, tx);
      }
    });

    await logAudit(auth.user.id, "DELETE_DOCUMENT", "DOCUMENT", id);
    return NextResponse.json({ ok: true });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบเอกสารนี้" });
    if (mapped) return mapped;
    console.error("[api/erp/documents/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบเอกสารไม่สำเร็จ" }, { status: 500 });
  }
}
