import crypto from "node:crypto";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  applyStockMovementTx,
  ensureHardwareInventorySeeded,
  extractProjectHardwareBom,
  generateCustomSkuCodeTx,
  matchHardwareToInventory,
  StockTxnType,
} from "@/lib/erp-inventory";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canSeeCost = auth.user.role === "OWNER" || auth.user.role === "OFFICE";

  try {
    const { searchParams } = new URL(request.url);
    const projectId = (searchParams.get("projectId") ?? "").trim();
    if (!projectId) {
      return NextResponse.json({ error: "กรุณาระบุรหัสโปรเจกต์ (projectId)" }, { status: 400 });
    }

    const project = await prisma.erpSyncProject.findFirst({
      where: { id: projectId, deletedAt: null },
      select: {
        id: true,
        name: true,
        customerName: true,
        status: true,
        itemsJson: true,
      },
    });

    if (!project) {
      return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
    }

    await ensureHardwareInventorySeeded();

    const bomLines = extractProjectHardwareBom(project.itemsJson);

    const [inventoryItems, rawPriorTransactions] = await Promise.all([
      prisma.erpInventoryItem.findMany({
        where: { deletedAt: null, isActive: true },
        orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
      }),
      prisma.erpStockTransaction.findMany({
        where: { refType: "PROJECT", refId: project.id },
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

    // Net issued quantity per item: OUT has negative qtyDelta (-5 => +5 issued), RETURN has positive (+2 => -2 issued)
    const priorIssuedByItemId: Record<string, number> = {};
    for (const txn of rawPriorTransactions) {
      priorIssuedByItemId[txn.itemId] = round2(
        (priorIssuedByItemId[txn.itemId] ?? 0) - txn.qtyDelta
      );
    }

    const priorTransactions = canSeeCost
      ? rawPriorTransactions
      : rawPriorTransactions.map((t) => ({ ...t, unitCost: 0 }));

    const lines = bomLines.map((bom) => {
      const matched = matchHardwareToInventory(
        { code: bom.code, name: bom.name, colorHint: bom.colorHint },
        inventoryItems
      );
      const priorIssuedQty = matched.item
        ? (priorIssuedByItemId[matched.item.id] ?? 0)
        : 0;
      const remainingQty = round2(Math.max(0, bom.qty - priorIssuedQty));

      return {
        key: bom.key,
        code: bom.code,
        name: bom.name,
        colorHint: bom.colorHint,
        qty: bom.qty,
        unit: bom.unit,
        hasNumericQty: bom.hasNumericQty,
        refCodes: bom.refCodes,
        matchedItemId: matched.item?.id ?? null,
        matchType: matched.matchType,
        matchedItem: matched.item
          ? {
              id: matched.item.id,
              skuCode: matched.item.skuCode,
              name: matched.item.name,
              brand: matched.item.brand,
              unit: matched.item.unit,
              unitCost: canSeeCost ? matched.item.unitCost : 0,
              qtyOnHand: matched.item.qtyOnHand,
              minStock: matched.item.minStock,
              location: matched.item.location,
              imageUrl: matched.item.imageUrl,
            }
          : null,
        priorIssuedQty,
        remainingQty,
      };
    });

    return NextResponse.json({
      project: {
        id: project.id,
        name: project.name,
        customerName: project.customerName,
        status: project.status,
      },
      priorTransactions,
      priorIssuedByItemId,
      lines,
      canSeeCost,
    });
  } catch (err) {
    console.error("[api/erp/inventory/issue-project] GET error:", err);
    return NextResponse.json(
      { error: "โหลดรายการอุปกรณ์สำหรับเบิกตามโปรเจกต์ไม่สำเร็จ" },
      { status: 500 }
    );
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
    const projectId = String(body?.projectId ?? "").trim();
    if (!projectId) {
      return NextResponse.json({ error: "กรุณาระบุรหัสโปรเจกต์ (projectId)" }, { status: 400 });
    }

    const project = await prisma.erpSyncProject.findFirst({
      where: { id: projectId, deletedAt: null },
      select: { id: true, name: true },
    });
    if (!project) {
      return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
    }

    const modeRaw = String(body?.mode ?? "OUT").trim().toUpperCase();
    const txnType: StockTxnType = modeRaw === "RETURN" ? "RETURN" : "OUT";

    const rawLines: Record<string, unknown>[] = Array.isArray(body?.lines)
      ? body.lines.filter(
          (l): l is Record<string, unknown> =>
            Boolean(l) && typeof l === "object" && !Array.isArray(l)
        )
      : [];
    const validLines = rawLines.filter((line) => parseFiniteNumber(line?.qty, 0) > 0);
    if (validLines.length === 0) {
      return NextResponse.json(
        { error: "กรุณาระบุจำนวนเบิก/คืนมากกว่า 0 อย่างน้อย 1 รายการ" },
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
        : txnType === "RETURN"
        ? `คืนอุปกรณ์จากโปรเจกต์ ${project.name}`
        : `เบิกอุปกรณ์สำหรับโปรเจกต์ ${project.name}`;

    await ensureHardwareInventorySeeded();

    const rawTransactions = await prisma.$transaction(async (tx) => {
      // Pre-acquire custom SKU advisory lock before any item/sequence locks if any line creates a SKU (prevents AB/BA 40P01 deadlocks)
      if (!isStaff && validLines.some((l) => Boolean(l.createNew))) {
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

        let targetItemId = String(line.itemId ?? "").trim();

        if (Boolean(line.createNew)) {
          if (isStaff) {
            throw new ApiHttpError(
              403,
              "บัญชีช่างหน้างานไม่สามารถสร้างรหัสอุปกรณ์ใหม่ได้ กรุณาจับคู่กับรหัสที่มีในคลัง"
            );
          }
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
          const unitCost = isStaff
            ? 0
            : round2(Math.max(0, parseFiniteNumber(line.unitCost, 0)));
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
              unitCost,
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

        const qtyDelta = txnType === "RETURN" ? qty : round2(-qty);
        const lineNote =
          typeof line.note === "string" && line.note.trim()
            ? line.note.trim()
            : defaultNote;

        const res = await applyStockMovementTx(tx, {
          itemId: targetItemId,
          txnType,
          qtyDelta,
          refType: "PROJECT",
          refId: project.id,
          refNumber: project.name,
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
        throw new ApiHttpError(400, "ไม่มีรายการเบิก/คืนสต็อกที่ถูกบันทึก");
      }

      return createdTxns;
    }, { maxWait: 10000, timeout: 20000 });

    await logAudit(
      auth.user.id,
      txnType === "RETURN" ? "RETURN_PROJECT_STOCK" : "ISSUE_PROJECT_STOCK",
      "PROJECT",
      project.id,
      {
        projectName: project.name,
        mode: txnType,
        count: rawTransactions.length,
        txnNumbers: rawTransactions.map((t) => t.txnNumber),
      }
    );

    const transactions = isStaff
      ? rawTransactions.map((t) => ({ ...t, unitCost: 0 }))
      : rawTransactions;

    return NextResponse.json({
      ok: true,
      projectName: project.name,
      mode: txnType,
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
    console.error("[api/erp/inventory/issue-project] POST error:", err);
    return NextResponse.json(
      { error: "บันทึกการเบิก/คืนอุปกรณ์ตามโปรเจกต์ไม่สำเร็จ" },
      { status: 500 }
    );
  }
}
