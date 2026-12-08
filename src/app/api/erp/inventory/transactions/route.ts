import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  applyStockMovementTx,
  ensureHardwareInventorySeeded,
  normalizeStockRefType,
  StockTxnType,
} from "@/lib/erp-inventory";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

const VALID_TXN_TYPES = new Set<StockTxnType>(["IN", "OUT", "ADJUST", "RETURN"]);

function parseStrictTxnType(raw: unknown): StockTxnType | null {
  const s = String(raw ?? "").trim().toUpperCase();
  if (VALID_TXN_TYPES.has(s as StockTxnType)) {
    return s as StockTxnType;
  }
  return null;
}

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canSeeCost = auth.user.role === "OWNER" || auth.user.role === "OFFICE";

  try {
    const { searchParams } = new URL(request.url);
    const itemId = (searchParams.get("itemId") ?? "").trim();
    const txnType = (searchParams.get("txnType") ?? "").trim().toUpperCase();
    const refType = (searchParams.get("refType") ?? "").trim().toUpperCase();
    const refId = (searchParams.get("refId") ?? "").trim();
    const from = (searchParams.get("from") ?? "").trim();
    const to = (searchParams.get("to") ?? "").trim();
    const q = (searchParams.get("q") ?? "").trim();
    const rawLimit = parseFiniteNumber(searchParams.get("limit"), 200);
    const limit = Math.min(1000, Math.max(1, Math.floor(rawLimit)));

    const where: Record<string, unknown> = {};
    if (itemId) where.itemId = itemId;
    if (txnType && txnType !== "ALL") where.txnType = txnType;
    if (refType && refType !== "ALL") where.refType = refType;
    if (refId) where.refId = refId;

    if (from || to) {
      const dateFilter: Record<string, string> = {};
      if (from) dateFilter.gte = from;
      if (to) dateFilter.lte = to;
      where.transactedAt = dateFilter;
    }

    if (q) {
      where.OR = [
        { txnNumber: { contains: q, mode: "insensitive" } },
        { refNumber: { contains: q, mode: "insensitive" } },
        { note: { contains: q, mode: "insensitive" } },
        { item: { skuCode: { contains: q, mode: "insensitive" } } },
        { item: { name: { contains: q, mode: "insensitive" } } },
      ];
    }

    const rawTransactions = await prisma.erpStockTransaction.findMany({
      where,
      include: {
        item: {
          select: {
            id: true,
            skuCode: true,
            name: true,
            brand: true,
            unit: true,
            imageUrl: true,
          },
        },
      },
      orderBy: [{ transactedAt: "desc" }, { createdAt: "desc" }],
      take: limit,
    });

    const transactions = canSeeCost
      ? rawTransactions
      : rawTransactions.map((t) => ({ ...t, unitCost: 0 }));

    return NextResponse.json({ transactions, canSeeCost });
  } catch (err) {
    console.error("[api/erp/inventory/transactions] GET error:", err);
    return NextResponse.json({ error: "โหลดประวัติเคลื่อนไหวสต็อกไม่สำเร็จ" }, { status: 500 });
  }
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const isStaff = auth.user.role === "STAFF";
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const isBatch = Array.isArray(body?.entries);
    const rawEntries: Record<string, unknown>[] = isBatch
      ? (body.entries as unknown[]).filter(
          (e): e is Record<string, unknown> =>
            Boolean(e) && typeof e === "object" && !Array.isArray(e)
        )
      : [body];

    if (rawEntries.length === 0) {
      return NextResponse.json(
        { error: "กรุณาระบุรายการเคลื่อนไหวสต็อกอย่างน้อย 1 รายการ" },
        { status: 400 }
      );
    }

    // Validate RBAC & basic payload shape before opening transaction
    for (const entry of rawEntries) {
      const itemId = String(entry?.itemId ?? "").trim();
      if (!itemId) {
        return NextResponse.json({ error: "กรุณาระบุรายการอุปกรณ์ (itemId)" }, { status: 400 });
      }
      const txnType = parseStrictTxnType(entry?.txnType ?? body?.txnType);
      if (!txnType) {
        return NextResponse.json(
          { error: "ประเภทการเคลื่อนไหวสต็อกไม่ถูกต้อง (ต้องเป็น IN, OUT, ADJUST หรือ RETURN)" },
          { status: 400 }
        );
      }
      if (isStaff && txnType !== "OUT" && txnType !== "RETURN") {
        return NextResponse.json(
          { error: "บัญชีช่างหน้างานสามารถทำรายการได้เฉพาะเบิกออก (OUT) หรือคืนของเข้าคลัง (RETURN) เท่านั้น" },
          { status: 403 }
        );
      }
    }

    await ensureHardwareInventorySeeded();

    const results = await prisma.$transaction(async (tx) => {
      // Pre-lock all distinct itemIds in deterministic ascending order to avoid 40P01 deadlocks
      const sortedItemIds = Array.from(
        new Set(rawEntries.map((e) => String(e.itemId).trim()).filter(Boolean))
      ).sort();
      if (sortedItemIds.length > 0) {
        await tx.$queryRaw`
          SELECT id
          FROM "erp_inventory_items"
          WHERE id = ANY(${sortedItemIds}::text[]) AND "deletedAt" IS NULL
          ORDER BY id ASC
          FOR UPDATE
        `;
      }

      const applied: Array<{
        transaction: Awaited<ReturnType<typeof applyStockMovementTx>>["transaction"];
        item: NonNullable<Awaited<ReturnType<typeof applyStockMovementTx>>["item"]>;
      }> = [];

      for (const entry of rawEntries) {
        const itemId = String(entry.itemId).trim();
        const txnType = parseStrictTxnType(entry.txnType ?? body.txnType)!;
        const note = String(entry.note ?? body.note ?? "").trim();
        const refType = normalizeStockRefType(entry.refType ?? body.refType ?? "MANUAL");
        const refIdRaw = entry.refId ?? body.refId;
        const refId = refIdRaw ? String(refIdRaw).trim() : null;
        const refNumber = String(entry.refNumber ?? body.refNumber ?? "").trim();
        const transactedAt =
          typeof (entry.transactedAt ?? body.transactedAt) === "string"
            ? String(entry.transactedAt ?? body.transactedAt).trim()
            : undefined;

        const lockedItems = await tx.$queryRaw<
          Array<{ id: string; qtyOnHand: number }>
        >`
          SELECT id, "qtyOnHand"
          FROM "erp_inventory_items"
          WHERE id = ${itemId} AND "deletedAt" IS NULL
          FOR UPDATE
        `;
        const currentItem = lockedItems[0];
        if (!currentItem) {
          throw new ApiHttpError(404, `ไม่พบรายการอุปกรณ์ในคลัง (${itemId})`);
        }

        let qtyDelta = 0;
        if (txnType === "IN" || txnType === "RETURN") {
          const rawQty = parseFiniteNumber(entry.qty ?? entry.qtyDelta, Number.NaN);
          if (!Number.isFinite(rawQty)) {
            throw new ApiHttpError(400, "กรุณาระบุจำนวนเป็นตัวเลขที่ถูกต้อง");
          }
          qtyDelta = round2(Math.abs(rawQty));
        } else if (txnType === "OUT") {
          const rawQty = parseFiniteNumber(entry.qty ?? entry.qtyDelta, Number.NaN);
          if (!Number.isFinite(rawQty)) {
            throw new ApiHttpError(400, "กรุณาระบุจำนวนเป็นตัวเลขที่ถูกต้อง");
          }
          qtyDelta = round2(-Math.abs(rawQty));
        } else {
          // ADJUST
          const hasTargetQty =
            entry.targetQty !== undefined &&
            entry.targetQty !== null &&
            (typeof entry.targetQty !== "string" || entry.targetQty.trim() !== "");
          if (hasTargetQty) {
            const target = parseFiniteNumber(entry.targetQty, Number.NaN);
            if (!Number.isFinite(target)) {
              throw new ApiHttpError(400, "กรุณาระบุยอดคงเหลือเป้าหมาย (targetQty) ให้ถูกต้อง");
            }
            qtyDelta = round2(target - currentItem.qtyOnHand);
          } else {
            const signedQty = parseFiniteNumber(entry.qtyDelta ?? entry.qty, Number.NaN);
            if (!Number.isFinite(signedQty)) {
              throw new ApiHttpError(400, "กรุณาระบุจำนวนปรับปรุงสต็อกให้ถูกต้อง");
            }
            qtyDelta = round2(signedQty);
          }
        }

        if (qtyDelta === 0) {
          const allowZeroAdjustWithNote = txnType === "ADJUST" && note.length > 0;
          if (!allowZeroAdjustWithNote) {
            if (isBatch) {
              continue;
            }
            throw new ApiHttpError(400, "จำนวนเปลี่ยนแปลงต้องไม่เท่ากับ 0");
          }
        }

        let unitCost: number | undefined;
        let updateUnitCost = false;
        if (!isStaff) {
          if (
            entry.unitCost !== undefined &&
            entry.unitCost !== null &&
            (typeof entry.unitCost !== "string" || entry.unitCost.trim() !== "")
          ) {
            const parsedCost = parseFiniteNumber(entry.unitCost, Number.NaN);
            if (Number.isFinite(parsedCost) && parsedCost >= 0) {
              unitCost = round2(parsedCost);
            }
          }
          updateUnitCost = Boolean(entry.updateUnitCost ?? body.updateUnitCost);
        }

        const res = await applyStockMovementTx(tx, {
          itemId,
          txnType,
          qtyDelta,
          unitCost,
          updateUnitCost,
          refType,
          refId,
          refNumber,
          note,
          actorName: auth.user.displayName,
          transactedAt,
          createdById: auth.user.id,
        });

        if (!res.skipped && res.item) {
          applied.push({ transaction: res.transaction, item: res.item });
        }
      }

      if (applied.length === 0) {
        throw new ApiHttpError(400, "ไม่มีรายการที่มีการเปลี่ยนแปลงยอดสต็อก (จำนวนเปลี่ยนแปลงเป็น 0)");
      }

      return applied;
    },
    { maxWait: 10000, timeout: 15000 }
    );

    await logAudit(
      auth.user.id,
      "STOCK_MOVEMENT",
      "INVENTORY",
      results.length === 1 ? results[0].transaction.itemId : "batch",
      {
        count: results.length,
        txnNumbers: results.map((r) => r.transaction.txnNumber),
      }
    );

    const maskedTransactions = isStaff
      ? results.map((r) => ({ ...r.transaction, unitCost: 0 }))
      : results.map((r) => r.transaction);
    const firstItem = results[0]?.item
      ? isStaff
        ? { ...results[0].item, unitCost: 0 }
        : results[0].item
      : null;

    return NextResponse.json(
      {
        ok: true,
        transaction: maskedTransactions[0] ?? null,
        transactions: maskedTransactions,
        item: firstItem,
      },
      { status: 201 }
    );
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err);
    if (mapped) return mapped;
    console.error("[api/erp/inventory/transactions] POST error:", err);
    return NextResponse.json({ error: "บันทึกรายการเคลื่อนไหวสต็อกไม่สำเร็จ" }, { status: 500 });
  }
}
