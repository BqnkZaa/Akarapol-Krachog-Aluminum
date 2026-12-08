/**
 * src/lib/erp-doc-helpers.ts
 * Shared server-side helpers for ERP sales document chain synchronization.
 */

import prisma from "@/lib/prisma";

type DocHelperDbClient =
  | typeof prisma
  | Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

/**
 * Syncs parent document chain status:
 * 1. If [doc.parentDocId] points to an active intermediate BL/INV, updates it based on its
 *    active child TIV/RC documents (reverting to payment-driven status when all children are
 *    cancelled or deleted, so the BL can be re-converted or paid directly).
 * 2. Syncs the root Quotation (QT) based on all active child BL/TIV/RC documents.
 */
export async function syncParentQtStatus(
  doc: {
    rootQtId: string | null;
    parentDocId: string | null;
  },
  db: DocHelperDbClient = prisma
): Promise<void> {
  let resolvedRootQtId = doc.rootQtId;

  // Step 1: Sync intermediate parent BL / INV if present
  if (doc.parentDocId) {
    const parentBl = await db.erpDocument.findFirst({
      where: {
        id: doc.parentDocId,
        docType: { in: ["BL", "INV"] },
        deletedAt: null,
      },
      select: {
        id: true,
        status: true,
        paidAmount: true,
        grandTotal: true,
        rootQtId: true,
        parentDocId: true,
      },
    });
    if (parentBl) {
      if (!resolvedRootQtId) {
        resolvedRootQtId = parentBl.rootQtId || parentBl.parentDocId;
      }
      if (parentBl.status !== "CANCELLED") {
        const blChildren = await db.erpDocument.findMany({
          where: {
            deletedAt: null,
            status: { not: "CANCELLED" },
            parentDocId: parentBl.id,
            docType: { in: ["TIV", "RC"] },
          },
          select: { status: true },
        });

        let nextBlStatus: string;
        if (blChildren.length === 0) {
          nextBlStatus =
            parentBl.paidAmount > 0.001
              ? parentBl.paidAmount >= parentBl.grandTotal - 0.01
                ? "COMPLETED"
                : "PARTIAL"
              : "PENDING";
        } else {
          const allBlChildrenDone = blChildren.every((c) => c.status === "COMPLETED");
          nextBlStatus =
            allBlChildrenDone ||
            (parentBl.paidAmount > 0.001 && parentBl.paidAmount >= parentBl.grandTotal - 0.01)
              ? "COMPLETED"
              : "PARTIAL";
        }

        if (parentBl.status !== nextBlStatus) {
          await db.erpDocument.update({
            where: { id: parentBl.id },
            data: { status: nextBlStatus },
          });
        }
      }
    }
  }

  // Step 2: Sync root Quotation (QT)
  const qtId = resolvedRootQtId || doc.parentDocId;
  if (!qtId) return;

  const parent = await db.erpDocument.findFirst({
    where: { id: qtId, docType: "QT", deletedAt: null },
    select: { id: true, status: true, paidAmount: true, grandTotal: true },
  });
  if (!parent || parent.status === "CANCELLED") return;

  const children = await db.erpDocument.findMany({
    where: {
      deletedAt: null,
      status: { not: "CANCELLED" },
      OR: [{ rootQtId: qtId }, { parentDocId: qtId }],
      docType: { in: ["BL", "TIV", "RC"] },
    },
    select: { status: true, installmentNo: true, installmentTotal: true },
  });

  if (children.length === 0) {
    if (parent.status === "COMPLETED" || parent.status === "PARTIAL") {
      const revertedStatus =
        parent.paidAmount > 0.001
          ? parent.paidAmount >= parent.grandTotal - 0.01
            ? "COMPLETED"
            : "PARTIAL"
          : "APPROVED";
      if (parent.status !== revertedStatus) {
        await db.erpDocument.update({
          where: { id: qtId },
          data: { status: revertedStatus },
        });
      }
    }
    return;
  }

  const allCompleted = children.every((c) => c.status === "COMPLETED");
  const maxInstallmentTotal = children.reduce(
    (max, c) => (c.installmentTotal && c.installmentTotal > max ? c.installmentTotal : max),
    0
  );
  let allInstallmentsCovered = true;
  if (maxInstallmentTotal > 1) {
    const completedSlots = new Set<number>();
    for (const c of children) {
      if (c.status === "COMPLETED" && c.installmentNo != null && c.installmentNo > 0) {
        completedSlots.add(c.installmentNo);
      }
    }
    allInstallmentsCovered = completedSlots.size >= maxInstallmentTotal;
  }
  const nextParentStatus = allCompleted && allInstallmentsCovered ? "COMPLETED" : "PARTIAL";
  if (parent.status !== nextParentStatus) {
    await db.erpDocument.update({
      where: { id: qtId },
      data: { status: nextParentStatus },
    });
  }
}
