/**
 * src/lib/erp-doc-helpers.ts
 * Shared server-side helpers for ERP sales document chain synchronization.
 */

import prisma from "@/lib/prisma";

/**
 * Syncs parent Quotation (QT) status based on all active child BL/TIV/RC documents.
 */
export async function syncParentQtStatus(doc: {
  rootQtId: string | null;
  parentDocId: string | null;
}): Promise<void> {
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
