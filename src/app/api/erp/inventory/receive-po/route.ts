import crypto from "node:crypto";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  applyStockMovementTx,
  ensureHardwareInventorySeeded,
  generateCustomSkuCodeTx,
  matchHardwareToInventory,
} from "@/lib/erp-inventory";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  try {
    const { searchParams } = new URL(request.url);
    const poId = (searchParams.get("poId") ?? "").trim();
    if (!poId) {
      return NextResponse.json({ error: "กรุณาระบุเลขที่ใบสั่งซื้อ (poId)" }, { status: 400 });
    }

    const po = await prisma.erpDocument.findFirst({
      where: { id: poId, docType: "PO", deletedAt: null },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
      },
    });

    if (!po) {
      return NextResponse.json({ error: "ไม่พบใบสั่งซื้อ (PO) นี้" }, { status: 404 });
    }
    if (po.status === "CANCELLED") {
      return NextResponse.json(
        { error: "ไม่สามารถรับสินค้าเข้าคลังจากใบสั่งซื้อ (PO) ที่ถูกยกเลิกแล้วได้" },
        { status: 400 }
      );
    }

    await ensureHardwareInventorySeeded();

    const [inventoryItems, priorTransactions] = await Promise.all([
      prisma.erpInventoryItem.findMany({
        where: { deletedAt: null, isActive: true },
        orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
      }),
      prisma.erpStockTransaction.findMany({
        where: { refType: "PO", refId: po.id },
        include: {
          item: {
            select: {
              id: true,
              skuCode: true,
              name: true,
              brand: true,
              unit: true,
            },
          },
        },
        orderBy: [{ transactedAt: "desc" }, { createdAt: "desc" }],
      }),
    ]);

    const priorReceivedByItemId: Record<string, number> = {};
    for (const txn of priorTransactions) {
      priorReceivedByItemId[txn.itemId] = round2(
        (priorReceivedByItemId[txn.itemId] ?? 0) + txn.qtyDelta
      );
    }

    const lines = po.items.map((line) => {
      const matched = matchHardwareToInventory(
        { code: line.itemCode, name: line.description },
        inventoryItems
      );
      const priorReceivedQty = matched.item
        ? (priorReceivedByItemId[matched.item.id] ?? 0)
        : 0;
      const remainingQty = round2(Math.max(0, line.quantity - priorReceivedQty));

      return {
        poItemId: line.id,
        sortOrder: line.sortOrder,
        itemCode: line.itemCode,
        description: line.description,
        subText: line.subText,
        quantity: line.quantity,
        unit: line.unit,
        unitPrice: line.unitPrice,
        matchedItemId: matched.item?.id ?? null,
        matchType: matched.matchType,
        matchedItem: matched.item
          ? {
              id: matched.item.id,
              skuCode: matched.item.skuCode,
              name: matched.item.name,
              brand: matched.item.brand,
              unit: matched.item.unit,
              unitCost: matched.item.unitCost,
              qtyOnHand: matched.item.qtyOnHand,
              minStock: matched.item.minStock,
              location: matched.item.location,
              imageUrl: matched.item.imageUrl,
            }
          : null,
        priorReceivedQty,
        remainingQty,
      };
    });

    return NextResponse.json({
      po,
      priorTransactions,
      priorReceivedByItemId,
      lines,
    });
  } catch (err) {
    console.error("[api/erp/inventory/receive-po] GET error:", err);
    return NextResponse.json({ error: "โหลดข้อมูลรับเข้าจากใบสั่งซื้อไม่สำเร็จ" }, { status: 500 });
  }
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const poId = String(body?.poId ?? "").trim();
    if (!poId) {
      return NextResponse.json({ error: "กรุณาระบุเลขที่ใบสั่งซื้อ (poId)" }, { status: 400 });
    }

    const po = await prisma.erpDocument.findFirst({
      where: { id: poId, docType: "PO", deletedAt: null },
      select: { id: true, docNumber: true, customerName: true, status: true },
    });
    if (!po) {
      return NextResponse.json({ error: "ไม่พบใบสั่งซื้อ (PO) นี้" }, { status: 404 });
    }
    if (po.status === "CANCELLED") {
      return NextResponse.json(
        { error: "ไม่สามารถรับสินค้าเข้าคลังจากใบสั่งซื้อ (PO) ที่ถูกยกเลิกแล้วได้" },
        { status: 400 }
      );
    }

    const rawLines: Record<string, unknown>[] = Array.isArray(body?.lines)
      ? body.lines.filter(
          (l): l is Record<string, unknown> =>
            Boolean(l) && typeof l === "object" && !Array.isArray(l)
        )
      : [];
    const validLines = rawLines.filter((line) => parseFiniteNumber(line?.qty, 0) > 0);
    if (validLines.length === 0) {
      return NextResponse.json(
        { error: "กรุณาระบุจำนวนรับเข้ามากกว่า 0 อย่างน้อย 1 รายการ" },
        { status: 400 }
      );
    }

    const transactedAt =
      typeof body?.transactedAt === "string" && body.transactedAt.trim()
        ? body.transactedAt.trim()
        : undefined;
    const defaultNote =
      typeof body?.note === "string" && body.note.trim()
        ? body.note.trim()
        : `รับสินค้าเข้าคลังจากใบสั่งซื้อ ${po.docNumber}`;
    const updateUnitCost = Boolean(body?.updateUnitCost);

    await ensureHardwareInventorySeeded();

    const transactions = await prisma.$transaction(async (tx) => {
      // Lock & re-verify PO inside transaction to prevent TOCTOU receipt against a concurrently cancelled/deleted PO
      const lockedPos = await tx.$queryRaw<
        Array<{ id: string; docNumber: string; status: string }>
      >`
        SELECT id, "docNumber", status
        FROM "erp_documents"
        WHERE id = ${poId} AND "docType" = 'PO' AND "deletedAt" IS NULL
        FOR UPDATE
      `;
      const lockedPo = lockedPos[0];
      if (!lockedPo) {
        throw new ApiHttpError(404, "ไม่พบใบสั่งซื้อ (PO) นี้");
      }
      if (lockedPo.status === "CANCELLED") {
        throw new ApiHttpError(
          400,
          "ไม่สามารถรับสินค้าเข้าคลังจากใบสั่งซื้อ (PO) ที่ถูกยกเลิกแล้วได้"
        );
      }

      // Pre-acquire custom SKU advisory lock before any item/sequence locks if any line creates a SKU (prevents AB/BA 40P01 deadlocks)
      if (validLines.some((l) => Boolean(l.createNew))) {
        await tx.$executeRaw`
          SELECT pg_advisory_xact_lock(hashtext('erp_custom_sku')::bigint)
        `;
      }

      // Pre-lock all distinct existing itemIds in deterministic ascending order to prevent 40P01 deadlocks
      const sortedItemIds = Array.from(
        new Set(
          validLines
            .filter((l) => !Boolean(l.createNew))
            .map((l) => String(l.itemId ?? "").trim())
            .filter(Boolean)
        )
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

      const createdTxns: Array<
        Awaited<ReturnType<typeof applyStockMovementTx>>["transaction"]
      > = [];

      for (const line of validLines) {
        const qty = round2(Math.abs(parseFiniteNumber(line.qty, 0)));
        if (qty <= 0) continue;

        const rawCost = parseFiniteNumber(line.unitCost, Number.NaN);
        const parsedCost =
          Number.isFinite(rawCost) && rawCost >= 0 ? round2(rawCost) : undefined;

        let targetItemId = String(line.itemId ?? "").trim();

        if (Boolean(line.createNew)) {
          const name = String(line.name ?? "").trim();
          if (!name) {
            throw new ApiHttpError(400, "กรุณาระบุชื่อรายการอุปกรณ์สำหรับรายการใหม่");
          }
          const skuCode = await generateCustomSkuCodeTx(
            tx,
            typeof line.skuCode === "string" ? line.skuCode : undefined
          );
          const brand = String(line.brand ?? "OTHER").trim() || "OTHER";
          const subCategory = String(line.subCategory ?? "ทั่วไป").trim() || "ทั่วไป";
          const unit = String(line.unit ?? "ชิ้น").trim() || "ชิ้น";
          const newId = `hwc_${crypto.randomBytes(10).toString("hex")}`;

          await tx.erpInventoryItem.create({
            data: {
              id: newId,
              skuCode,
              rateKey: `HW|${skuCode}|${name}`,
              name,
              brand,
              subCategory,
              unit,
              unitCost: parsedCost ?? 0,
              qtyOnHand: 0,
              minStock: 0,
              isCustom: true,
              isActive: true,
            },
          });
          targetItemId = newId;
        } else if (!targetItemId) {
          throw new ApiHttpError(
            400,
            "กรุณาจับคู่รายการอุปกรณ์ในคลัง หรือเลือกสร้างรายการใหม่"
          );
        } else {
          const exists = await tx.erpInventoryItem.findFirst({
            where: { id: targetItemId, deletedAt: null },
            select: { id: true },
          });
          if (!exists) {
            throw new ApiHttpError(404, `ไม่พบรายการอุปกรณ์ในคลัง (${targetItemId})`);
          }
        }

        const lineNote =
          typeof line.note === "string" && line.note.trim()
            ? line.note.trim()
            : defaultNote;

        const res = await applyStockMovementTx(tx, {
          itemId: targetItemId,
          txnType: "IN",
          qtyDelta: qty,
          unitCost: parsedCost,
          updateUnitCost,
          refType: "PO",
          refId: po.id,
          refNumber: po.docNumber,
          note: lineNote,
          actorName: auth.user.displayName,
          transactedAt,
          createdById: auth.user.id,
        });

        if (!res.skipped) {
          createdTxns.push(res.transaction);
        }
      }

      if (createdTxns.length === 0) {
        throw new ApiHttpError(400, "ไม่มีรายการรับเข้าสต็อกที่ถูกบันทึก");
      }

      return createdTxns;
    }, { maxWait: 10000, timeout: 20000 });

    await logAudit(auth.user.id, "RECEIVE_PO_STOCK", "DOCUMENT", po.id, {
      poNumber: po.docNumber,
      count: transactions.length,
      txnNumbers: transactions.map((t) => t.txnNumber),
    });

    return NextResponse.json({
      ok: true,
      poNumber: po.docNumber,
      count: transactions.length,
      transactions,
    });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "รหัสอุปกรณ์ (SKU) ซ้ำกับที่มีอยู่ในระบบ กรุณาลองใหม่อีกครั้ง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/inventory/receive-po] POST error:", err);
    return NextResponse.json({ error: "รับสินค้าเข้าคลังจากใบสั่งซื้อไม่สำเร็จ" }, { status: 500 });
  }
}
