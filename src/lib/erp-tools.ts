/**
 * src/lib/erp-tools.ts
 * Shop Tool Stock & Tool Checkout / Return domain helpers (v0.3.26):
 * - Empty-by-default tool registry (shop owner populates their own tools)
 * - Atomic checkout / partial-or-full return / damaged-to-maintenance / repair-complete
 * - Self-healing checkedOutQty calculation from active OPEN checkouts
 * - Offline-first 2-way sync reconciliation helpers
 */

import prisma from "@/lib/prisma";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { nextDocNumber, syncDocSequenceForward } from "@/lib/erp-sequence";
import { ApiHttpError } from "@/lib/erp-api-helpers";

export const DEFAULT_TOOL_CATEGORIES = [
  "เครื่องมือไฟฟ้า",
  "เครื่องมือไร้สาย/แบตเตอรี่",
  "เครื่องมือตัด/เจาะ",
  "เครื่องมือวัด/ระดับ",
  "เครื่องมือมือ (Hand Tools)",
  "บันได/นั่งร้าน/เซฟตี้",
  "อื่นๆ",
] as const;

export type ToolReturnCondition = "GOOD" | "DAMAGED" | "LOST";

export function normalizeToolReturnCondition(raw: unknown): ToolReturnCondition {
  const s = String(raw ?? "GOOD").trim().toUpperCase();
  if (s === "DAMAGED" || s === "LOST") return s;
  return "GOOD";
}

export function computeToolAvailableQty(tool: {
  totalQty: number;
  checkedOutQty: number;
  maintenanceQty: number;
}): number {
  const rem =
    parseFiniteNumber(tool.totalQty, 0) -
    parseFiniteNumber(tool.checkedOutQty, 0) -
    parseFiniteNumber(tool.maintenanceQty, 0);
  return rem > 0 ? round2(rem) : 0;
}

type PrismaTxClient = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

export async function nextToolCheckoutNoTx(
  tx: PrismaTxClient,
  isoDate?: string
): Promise<string> {
  return nextDocNumber("TL", isoDate, tx);
}

export async function syncToolCheckoutSeqForwardTx(
  tx: PrismaTxClient,
  checkoutNo: string
): Promise<void> {
  await syncDocSequenceForward("TL", checkoutNo, tx);
}

export async function generateNextToolCodeTx(
  tx: PrismaTxClient,
  preferredCode?: string
): Promise<string> {
  await tx.$executeRaw`
    SELECT pg_advisory_xact_lock(hashtext('erp_tool_code')::bigint)
  `;

  const cleaned = (preferredCode ?? "")
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9\-_]/g, "");

  if (cleaned) {
    const exists = await tx.erpToolItem.findUnique({
      where: { toolCode: cleaned },
      select: { id: true },
    });
    if (!exists) return cleaned;
  }

  const basePrefix = cleaned ? `${cleaned}-` : "TOOL-";
  for (let i = 1; i <= 9999; i++) {
    const candidate = `${basePrefix}${String(i).padStart(3, "0")}`;
    const exists = await tx.erpToolItem.findUnique({
      where: { toolCode: candidate },
      select: { id: true },
    });
    if (!exists) return candidate;
  }
  return `TOOL-${Date.now().toString(36).toUpperCase()}`;
}

/**
 * Recomputes `checkedOutQty` on `erp_tool_items` from the exact sum of
 * remaining open quantities (`qtyOut - qtyReturned`) across active `OPEN` checkouts.
 */
export async function recomputeToolCheckedOutQtyTx(
  tx: PrismaTxClient,
  toolId: string
) {
  const openRows = await tx.erpToolCheckout.findMany({
    where: {
      toolId,
      status: "OPEN",
      deletedAt: null,
    },
    select: {
      qtyOut: true,
      qtyReturned: true,
    },
  });

  let sumOut = 0;
  for (const r of openRows) {
    const rem = round2(
      Math.max(0, parseFiniteNumber(r.qtyOut, 0) - parseFiniteNumber(r.qtyReturned, 0))
    );
    sumOut = round2(sumOut + rem);
  }

  return tx.erpToolItem.update({
    where: { id: toolId },
    data: { checkedOutQty: sumOut },
  });
}

export interface CreateToolCheckoutInput {
  id?: string;
  checkoutNo?: string;
  toolId: string;
  qtyOut: number;
  borrowerId?: string | null;
  borrowerName: string;
  projectId?: string | null;
  projectName?: string;
  checkoutDate?: string;
  dueDate?: string;
  checkedOutBy?: string;
  note?: string;
}

export async function createToolCheckoutTx(
  tx: PrismaTxClient,
  input: CreateToolCheckoutInput
) {
  const lockedTools = await tx.$queryRaw<
    Array<{
      id: string;
      name: string;
      totalQty: number;
      checkedOutQty: number;
      maintenanceQty: number;
    }>
  >`
    SELECT id, name, "totalQty", "checkedOutQty", "maintenanceQty"
    FROM "erp_tool_items"
    WHERE id = ${input.toolId} AND "deletedAt" IS NULL
    FOR UPDATE
  `;
  const tool = lockedTools[0];
  if (!tool) {
    throw new ApiHttpError(404, "ไม่พบรายการเครื่องมือในคลัง");
  }

  const qtyOut = round2(Math.max(0, parseFiniteNumber(input.qtyOut, 0)));
  if (qtyOut <= 0) {
    throw new ApiHttpError(400, "กรุณาระบุจำนวนเครื่องมือที่ต้องการเบิกมากกว่า 0");
  }

  const borrowerName = (input.borrowerName ?? "").trim();
  if (!borrowerName) {
    throw new ApiHttpError(400, "กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ");
  }

  const available = computeToolAvailableQty(tool);
  if (qtyOut > available + 1e-6) {
    throw new ApiHttpError(
      400,
      `เครื่องมือ "${tool.name}" พร้อมให้เบิกเพียง ${available} (ต้องการเบิก ${qtyOut})`
    );
  }

  const checkoutDate =
    input.checkoutDate && /^\d{4}-\d{2}-\d{2}$/.test(input.checkoutDate.trim())
      ? input.checkoutDate.trim()
      : todayBangkokIso();

  let checkoutNo = (input.checkoutNo ?? "").trim();
  let rekeyedFrom: string | null = null;
  if (!checkoutNo) {
    checkoutNo = await nextToolCheckoutNoTx(tx, checkoutDate);
  } else {
    const conflict = await tx.erpToolCheckout.findUnique({
      where: { checkoutNo },
      select: { id: true },
    });
    if (conflict && conflict.id !== input.id) {
      rekeyedFrom = checkoutNo;
      checkoutNo = await nextToolCheckoutNoTx(tx, checkoutDate);
    } else {
      await syncToolCheckoutSeqForwardTx(tx, checkoutNo);
    }
  }

  const checkout = await tx.erpToolCheckout.create({
    data: {
      ...(input.id ? { id: input.id } : {}),
      checkoutNo,
      toolId: tool.id,
      status: "OPEN",
      qtyOut,
      qtyReturned: 0,
      damagedQty: 0,
      borrowerId: input.borrowerId ? String(input.borrowerId) : null,
      borrowerName,
      projectId: input.projectId ? String(input.projectId) : null,
      projectName: String(input.projectName ?? "").trim(),
      checkoutDate,
      dueDate: String(input.dueDate ?? "").trim(),
      returnedDate: "",
      returnCondition: "GOOD",
      checkedOutBy: String(input.checkedOutBy ?? "").trim(),
      returnedBy: "",
      note: String(input.note ?? "").trim(),
      returnNote: "",
    },
  });

  const updatedTool = await recomputeToolCheckedOutQtyTx(tx, tool.id);
  return { checkout, tool: updatedTool, rekeyedFrom };
}

export interface ReturnToolCheckoutInput {
  checkoutId: string;
  returnQty?: number;
  returnCondition?: ToolReturnCondition;
  returnedDate?: string;
  returnedBy?: string;
  returnNote?: string;
}

export async function returnToolCheckoutTx(
  tx: PrismaTxClient,
  input: ReturnToolCheckoutInput
) {
  const existing = await tx.erpToolCheckout.findFirst({
    where: { id: input.checkoutId, deletedAt: null },
  });
  if (!existing) {
    throw new ApiHttpError(404, "ไม่พบรายการเบิกเครื่องมือนี้");
  }
  if (existing.status === "RETURNED") {
    const tool = await tx.erpToolItem.findUnique({ where: { id: existing.toolId } });
    return { checkout: existing, tool };
  }

  const remaining = round2(Math.max(0, existing.qtyOut - existing.qtyReturned));
  const requestedQty =
    input.returnQty !== undefined && Number.isFinite(input.returnQty)
      ? round2(Math.max(0, input.returnQty))
      : remaining;
  if (requestedQty <= 0) {
    throw new ApiHttpError(400, "กรุณาระบุจำนวนที่รับคืนมากกว่า 0");
  }
  const actualReturn = round2(Math.min(remaining, requestedQty));
  const nextReturned = round2(existing.qtyReturned + actualReturn);
  const isFullyReturned = nextReturned >= existing.qtyOut - 1e-6;
  const cond = normalizeToolReturnCondition(input.returnCondition);
  const addedDamaged = cond === "DAMAGED" || cond === "LOST" ? actualReturn : 0;
  const returnedDate =
    input.returnedDate && /^\d{4}-\d{2}-\d{2}$/.test(input.returnedDate.trim())
      ? input.returnedDate.trim()
      : todayBangkokIso();

  const updatedCheckout = await tx.erpToolCheckout.update({
    where: { id: existing.id },
    data: {
      qtyReturned: isFullyReturned ? existing.qtyOut : nextReturned,
      damagedQty: round2(existing.damagedQty + addedDamaged),
      status: isFullyReturned ? "RETURNED" : "OPEN",
      returnedDate,
      returnCondition: cond,
      returnedBy: String(input.returnedBy ?? existing.returnedBy ?? "").trim(),
      returnNote: String(input.returnNote ?? existing.returnNote ?? "").trim(),
    },
  });

  if (addedDamaged > 0) {
    const toolRow = await tx.erpToolItem.findUnique({
      where: { id: existing.toolId },
      select: { totalQty: true, maintenanceQty: true },
    });
    if (toolRow) {
      if (cond === "LOST") {
        await tx.erpToolItem.update({
          where: { id: existing.toolId },
          data: {
            totalQty: round2(Math.max(0, toolRow.totalQty - addedDamaged)),
          },
        });
      } else {
        await tx.erpToolItem.update({
          where: { id: existing.toolId },
          data: {
            maintenanceQty: round2(toolRow.maintenanceQty + addedDamaged),
          },
        });
      }
    }
  }

  const updatedTool = await recomputeToolCheckedOutQtyTx(tx, existing.toolId);
  return { checkout: updatedCheckout, tool: updatedTool };
}
