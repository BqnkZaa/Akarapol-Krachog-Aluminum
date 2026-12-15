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

const TOOL_SIG_DATA_URL_RE = /^data:image\/(?:png|jpeg|jpg|webp);base64,[A-Za-z0-9+/=]+$/i;
const MAX_TOOL_SIGNATURE_LEN = 140_000;

export function sanitizeToolSignatureDataUrl(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > MAX_TOOL_SIGNATURE_LEN) return "";
  return TOOL_SIG_DATA_URL_RE.test(trimmed) ? trimmed : "";
}

export function effectiveToolSlipNo(row: {
  slipNo?: string | null;
  checkoutNo: string;
}): string {
  const s = (row.slipNo ?? "").trim();
  return s || row.checkoutNo;
}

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
  slipNo?: string;
  toolId: string;
  qtyOut: number;
  borrowerId?: string | null;
  borrowerName: string;
  projectId?: string | null;
  projectName?: string;
  checkoutDate?: string;
  dueDate?: string;
  checkedOutBy?: string;
  receiverSignature?: string;
  issuerSignature?: string;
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

  const slipNo = (input.slipNo ?? "").trim() || checkoutNo;
  const receiverSignature = sanitizeToolSignatureDataUrl(input.receiverSignature);
  const issuerSignature = sanitizeToolSignatureDataUrl(input.issuerSignature);

  const checkout = await tx.erpToolCheckout.create({
    data: {
      ...(input.id ? { id: input.id } : {}),
      checkoutNo,
      slipNo,
      toolId: tool.id,
      status: "OPEN",
      qtyOut,
      qtyReturned: 0,
      damagedQty: 0,
      borrowerId: input.borrowerId ? String(input.borrowerId) : null,
      borrowerName,
      returnerName: "",
      projectId: input.projectId ? String(input.projectId) : null,
      projectName: String(input.projectName ?? "").trim(),
      checkoutDate,
      dueDate: String(input.dueDate ?? "").trim(),
      returnedDate: "",
      returnCondition: "GOOD",
      checkedOutBy: String(input.checkedOutBy ?? "").trim(),
      returnedBy: "",
      receiverSignature,
      issuerSignature,
      returnerSignature: "",
      returnReceiverSignature: "",
      note: String(input.note ?? "").trim(),
      returnNote: "",
    },
  });

  const updatedTool = await recomputeToolCheckedOutQtyTx(tx, tool.id);
  return { checkout, tool: updatedTool, rekeyedFrom };
}

export interface CreateMultiToolCheckoutInput {
  items: Array<{ toolId: string; qtyOut: number }>;
  borrowerId?: string | null;
  borrowerName: string;
  projectId?: string | null;
  projectName?: string;
  checkoutDate?: string;
  dueDate?: string;
  checkedOutBy?: string;
  receiverSignature?: string;
  issuerSignature?: string;
  note?: string;
}

/**
 * Atomically checks out 1 or more distinct tools under a single shared `slipNo`
 * (e.g., slipNo = "TL2026120001", line checkoutNos = "TL2026120001-01", "-02", ...).
 */
export async function createMultiToolCheckoutTx(
  tx: PrismaTxClient,
  input: CreateMultiToolCheckoutInput
) {
  const borrowerName = (input.borrowerName ?? "").trim();
  if (!borrowerName) {
    throw new ApiHttpError(400, "กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ");
  }

  const mergedMap = new Map<string, number>();
  for (const rawItem of input.items ?? []) {
    const tid = String(rawItem?.toolId ?? "").trim();
    const qty = round2(Math.max(0, parseFiniteNumber(rawItem?.qtyOut, 0)));
    if (!tid || qty <= 0) continue;
    mergedMap.set(tid, round2((mergedMap.get(tid) ?? 0) + qty));
  }
  const merged = Array.from(mergedMap.entries()).map(([toolId, qtyOut]) => ({
    toolId,
    qtyOut,
  }));
  if (merged.length === 0) {
    throw new ApiHttpError(400, "กรุณาเลือกเครื่องมืออย่างน้อย 1 รายการ (จำนวนมากกว่า 0)");
  }

  // Deterministic lock ordering by toolId prevents concurrent deadlocks
  const sortedIds = [...merged.map((m) => m.toolId)].sort();
  const lockedById = new Map<
    string,
    {
      id: string;
      name: string;
      totalQty: number;
      checkedOutQty: number;
      maintenanceQty: number;
    }
  >();

  for (const tid of sortedIds) {
    const rows = await tx.$queryRaw<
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
      WHERE id = ${tid} AND "deletedAt" IS NULL
      FOR UPDATE
    `;
    if (!rows[0]) {
      throw new ApiHttpError(404, "ไม่พบรายการเครื่องมือบางรายการในคลัง");
    }
    lockedById.set(tid, rows[0]);
  }

  // Validate availability across ALL selected tools before inserting any row
  for (const item of merged) {
    const tool = lockedById.get(item.toolId)!;
    const avail = computeToolAvailableQty(tool);
    if (item.qtyOut > avail + 1e-6) {
      throw new ApiHttpError(
        400,
        `เครื่องมือ "${tool.name}" พร้อมให้เบิกเพียง ${avail} (ต้องการเบิก ${item.qtyOut})`
      );
    }
  }

  const checkoutDate =
    input.checkoutDate && /^\d{4}-\d{2}-\d{2}$/.test(input.checkoutDate.trim())
      ? input.checkoutDate.trim()
      : todayBangkokIso();
  const slipNo = await nextToolCheckoutNoTx(tx, checkoutDate);
  const receiverSignature = sanitizeToolSignatureDataUrl(input.receiverSignature);
  const issuerSignature = sanitizeToolSignatureDataUrl(input.issuerSignature);
  const checkedOutBy = String(input.checkedOutBy ?? "").trim();
  const projectName = String(input.projectName ?? "").trim();
  const dueDate = String(input.dueDate ?? "").trim();
  const note = String(input.note ?? "").trim();

  const createdCheckouts = [];
  const updatedTools = [];

  for (let i = 0; i < merged.length; i++) {
    const item = merged[i];
    const lineNo =
      merged.length === 1
        ? slipNo
        : `${slipNo}-${String(i + 1).padStart(2, "0")}`;

    const chk = await tx.erpToolCheckout.create({
      data: {
        checkoutNo: lineNo,
        slipNo,
        toolId: item.toolId,
        status: "OPEN",
        qtyOut: item.qtyOut,
        qtyReturned: 0,
        damagedQty: 0,
        borrowerId: input.borrowerId ? String(input.borrowerId) : null,
        borrowerName,
        returnerName: "",
        projectId: input.projectId ? String(input.projectId) : null,
        projectName,
        checkoutDate,
        dueDate,
        returnedDate: "",
        returnCondition: "GOOD",
        checkedOutBy,
        returnedBy: "",
        receiverSignature,
        issuerSignature,
        returnerSignature: "",
        returnReceiverSignature: "",
        note,
        returnNote: "",
      },
      include: {
        tool: {
          select: {
            id: true,
            toolCode: true,
            name: true,
            category: true,
            unit: true,
            imageUrl: true,
          },
        },
      },
    });
    createdCheckouts.push(chk);
    const updatedTool = await recomputeToolCheckedOutQtyTx(tx, item.toolId);
    updatedTools.push(updatedTool);
  }

  return { slipNo, checkouts: createdCheckouts, tools: updatedTools };
}

export interface ReturnToolCheckoutInput {
  checkoutId: string;
  returnQty?: number;
  returnCondition?: ToolReturnCondition;
  returnedDate?: string;
  returnerName?: string;
  returnedBy?: string;
  returnerSignature?: string;
  returnReceiverSignature?: string;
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

  const incomingRetSig = sanitizeToolSignatureDataUrl(input.returnerSignature);
  const incomingRecRetSig = sanitizeToolSignatureDataUrl(
    input.returnReceiverSignature
  );
  const nextReturnerName =
    String(input.returnerName ?? "").trim() ||
    existing.returnerName ||
    existing.borrowerName;
  const nextReturnedBy =
    String(input.returnedBy ?? "").trim() || existing.returnedBy;

  if (existing.status === "RETURNED") {
    const sigUpdated =
      (incomingRetSig && incomingRetSig !== existing.returnerSignature) ||
      (incomingRecRetSig &&
        incomingRecRetSig !== existing.returnReceiverSignature);
    const finalRow = sigUpdated
      ? await tx.erpToolCheckout.update({
          where: { id: existing.id },
          data: {
            returnerName: nextReturnerName,
            returnedBy: nextReturnedBy,
            ...(incomingRetSig ? { returnerSignature: incomingRetSig } : {}),
            ...(incomingRecRetSig
              ? { returnReceiverSignature: incomingRecRetSig }
              : {}),
          },
        })
      : existing;
    const tool = await tx.erpToolItem.findUnique({ where: { id: existing.toolId } });
    return { checkout: finalRow, tool };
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
      returnerName: nextReturnerName,
      returnedBy: nextReturnedBy,
      returnerSignature: incomingRetSig || existing.returnerSignature,
      returnReceiverSignature:
        incomingRecRetSig || existing.returnReceiverSignature,
      returnNote:
        String(input.returnNote ?? "").trim() || existing.returnNote,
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

export interface ReturnToolSlipInput {
  slipNo: string;
  items?: Array<{
    checkoutId: string;
    returnQty?: number;
    returnCondition?: ToolReturnCondition;
  }>;
  returnCondition?: ToolReturnCondition;
  returnedDate?: string;
  returnerName?: string;
  returnedBy?: string;
  returnerSignature?: string;
  returnReceiverSignature?: string;
  returnNote?: string;
}

export async function returnToolSlipTx(
  tx: PrismaTxClient,
  input: ReturnToolSlipInput
) {
  const slipNo = String(input.slipNo ?? "").trim();
  if (!slipNo) {
    throw new ApiHttpError(400, "กรุณาระบุเลขที่ใบเบิก (slipNo)");
  }

  const slipRows = await tx.erpToolCheckout.findMany({
    where: {
      deletedAt: null,
      OR: [{ slipNo }, { checkoutNo: slipNo }],
    },
    orderBy: [{ checkoutNo: "asc" }],
  });
  if (slipRows.length === 0) {
    throw new ApiHttpError(404, "ไม่พบใบเบิกเครื่องมือเลขที่นี้");
  }

  const perItemOverrides = new Map<
    string,
    { returnQty?: number; returnCondition?: ToolReturnCondition }
  >();
  if (Array.isArray(input.items) && input.items.length > 0) {
    for (const it of input.items) {
      const cid = String(it?.checkoutId ?? "").trim();
      if (!cid) continue;
      perItemOverrides.set(cid, {
        returnQty:
          it.returnQty !== undefined && Number.isFinite(it.returnQty)
            ? round2(Math.max(0, it.returnQty))
            : undefined,
        returnCondition: it.returnCondition
          ? normalizeToolReturnCondition(it.returnCondition)
          : undefined,
      });
    }
  }

  const returnedCheckouts = [];
  const updatedToolsById = new Map<string, Awaited<ReturnType<typeof recomputeToolCheckedOutQtyTx>>>();
  const retSig = sanitizeToolSignatureDataUrl(input.returnerSignature);
  const recRetSig = sanitizeToolSignatureDataUrl(input.returnReceiverSignature);

  for (const row of slipRows) {
    const override = perItemOverrides.get(row.id);
    if (perItemOverrides.size > 0 && !override) {
      // Still stamp return signatures across the slip if provided so PDF stays unified
      if (retSig || recRetSig) {
        const stamped = await tx.erpToolCheckout.update({
          where: { id: row.id },
          data: {
            ...(input.returnerName ? { returnerName: input.returnerName.trim() } : {}),
            ...(input.returnedBy ? { returnedBy: input.returnedBy.trim() } : {}),
            ...(retSig ? { returnerSignature: retSig } : {}),
            ...(recRetSig ? { returnReceiverSignature: recRetSig } : {}),
          },
        });
        returnedCheckouts.push(stamped);
      } else {
        returnedCheckouts.push(row);
      }
      continue;
    }
    if (override && override.returnQty !== undefined && override.returnQty <= 0) {
      returnedCheckouts.push(row);
      continue;
    }
    const res = await returnToolCheckoutTx(tx, {
      checkoutId: row.id,
      returnQty: override?.returnQty,
      returnCondition: override?.returnCondition ?? input.returnCondition,
      returnedDate: input.returnedDate,
      returnerName: input.returnerName,
      returnedBy: input.returnedBy,
      returnerSignature: retSig,
      returnReceiverSignature: recRetSig,
      returnNote: input.returnNote,
    });
    returnedCheckouts.push(res.checkout);
    if (res.tool) {
      updatedToolsById.set(res.tool.id, res.tool);
    }
  }

  return {
    slipNo,
    checkouts: returnedCheckouts,
    tools: Array.from(updatedToolsById.values()),
  };
}

export interface SignToolSlipInput {
  slipNo: string;
  receiverSignature?: string | null;
  issuerSignature?: string | null;
  returnerSignature?: string | null;
  returnReceiverSignature?: string | null;
  returnerName?: string;
  returnedBy?: string;
}

export async function signToolSlipTx(
  tx: PrismaTxClient,
  input: SignToolSlipInput
) {
  const slipNo = String(input.slipNo ?? "").trim();
  if (!slipNo) {
    throw new ApiHttpError(400, "กรุณาระบุเลขที่ใบเบิก (slipNo)");
  }
  const slipRows = await tx.erpToolCheckout.findMany({
    where: {
      deletedAt: null,
      OR: [{ slipNo }, { checkoutNo: slipNo }],
    },
  });
  if (slipRows.length === 0) {
    throw new ApiHttpError(404, "ไม่พบใบเบิกเครื่องมือเลขที่นี้");
  }

  const updateData: Record<string, string> = {};
  if (input.receiverSignature !== undefined) {
    updateData.receiverSignature = sanitizeToolSignatureDataUrl(
      input.receiverSignature
    );
  }
  if (input.issuerSignature !== undefined) {
    updateData.issuerSignature = sanitizeToolSignatureDataUrl(
      input.issuerSignature
    );
  }
  if (input.returnerSignature !== undefined) {
    updateData.returnerSignature = sanitizeToolSignatureDataUrl(
      input.returnerSignature
    );
  }
  if (input.returnReceiverSignature !== undefined) {
    updateData.returnReceiverSignature = sanitizeToolSignatureDataUrl(
      input.returnReceiverSignature
    );
  }
  if (typeof input.returnerName === "string" && input.returnerName.trim()) {
    updateData.returnerName = input.returnerName.trim();
  }
  if (typeof input.returnedBy === "string" && input.returnedBy.trim()) {
    updateData.returnedBy = input.returnedBy.trim();
  }

  if (Object.keys(updateData).length > 0) {
    await tx.erpToolCheckout.updateMany({
      where: {
        id: { in: slipRows.map((r) => r.id) },
      },
      data: updateData,
    });
  }

  const refreshed = await tx.erpToolCheckout.findMany({
    where: { id: { in: slipRows.map((r) => r.id) } },
    orderBy: [{ checkoutNo: "asc" }],
  });
  return { slipNo, checkouts: refreshed };
}
