/**
 * src/lib/erp-doc-helpers.ts
 * Shared server-side helpers for ERP sales document chain synchronization.
 */

import prisma from "@/lib/prisma";

type DocHelperDbClient =
  | typeof prisma
  | Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

/**
 * Syncs parent Quotation (QT) status based on all active child BL/TIV/RC documents.
 * When all children have been deleted or cancelled, reverts a COMPLETED/PARTIAL QT
 * back to APPROVED (or keeps payment-driven status if direct payments exist on the QT).
 */
export async function syncParentQtStatus(
  doc: {
    rootQtId: string | null;
    parentDocId: string | null;
  },
  db: DocHelperDbClient = prisma
): Promise<void> {
  const qtId = doc.rootQtId || doc.parentDocId;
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
    select: { status: true, installmentTotal: true },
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
  const nextParentStatus = allCompleted ? "COMPLETED" : "PARTIAL";
  if (parent.status !== nextParentStatus) {
    await db.erpDocument.update({
      where: { id: qtId },
      data: { status: nextParentStatus },
    });
  }
}
