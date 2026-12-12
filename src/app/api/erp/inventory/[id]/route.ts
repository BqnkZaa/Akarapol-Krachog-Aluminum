import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  ensureHardwareInventorySeeded,
  isLowStockItem,
  resolveDefaultCatalogImageUrl,
  suggestedReorderQty,
} from "@/lib/erp-inventory";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

function isPrismaUniqueError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: unknown }).code === "P2002"
  );
}

export async function GET(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canSeeCost = auth.user.role === "OWNER" || auth.user.role === "OFFICE";
  const { id } = await context.params;

  try {
    await ensureHardwareInventorySeeded();
    const item = await prisma.erpInventoryItem.findFirst({
      where: { id, deletedAt: null },
    });

    if (!item) {
      return NextResponse.json({ error: "ไม่พบรายการอุปกรณ์นี้ในคลัง" }, { status: 404 });
    }

    const rawTransactions = await prisma.erpStockTransaction.findMany({
      where: { itemId: id },
      orderBy: [{ transactedAt: "desc" }, { createdAt: "desc" }],
      take: 100,
    });

    const sanitizedItem = {
      ...item,
      unitCost: canSeeCost ? item.unitCost : 0,
      defaultImageUrl: resolveDefaultCatalogImageUrl(item.id, item.skuCode),
      isLowStock: isLowStockItem(item),
      suggestedReorderQty: suggestedReorderQty(item),
      stockValue: canSeeCost ? round2(Math.max(0, item.qtyOnHand) * item.unitCost) : 0,
    };

    const transactions = canSeeCost
      ? rawTransactions
      : rawTransactions.map((t) => ({ ...t, unitCost: 0 }));

    return NextResponse.json({
      item: sanitizedItem,
      transactions,
      canSeeCost,
    });
  } catch (err) {
    console.error("[api/erp/inventory/[id]] GET error:", err);
    return NextResponse.json({ error: "โหลดรายละเอียดอุปกรณ์ไม่สำเร็จ" }, { status: 500 });
  }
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
    const existing = await prisma.erpInventoryItem.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบรายการอุปกรณ์นี้ในคลัง" }, { status: 404 });
    }

    const updateData: Record<string, unknown> = {};

    if (body.skuCode !== undefined) {
      const nextSkuCode = String(body.skuCode ?? "").trim().toUpperCase();
      if (!nextSkuCode) {
        return NextResponse.json({ error: "รหัสอุปกรณ์ต้องไม่เป็นค่าว่าง" }, { status: 400 });
      }
      if (nextSkuCode !== existing.skuCode) {
        const conflict = await prisma.erpInventoryItem.findUnique({
          where: { skuCode: nextSkuCode },
          select: { id: true },
        });
        if (conflict && conflict.id !== id) {
          return NextResponse.json(
            { error: `รหัสอุปกรณ์ ${nextSkuCode} มีอยู่ในระบบแล้ว` },
            { status: 409 }
          );
        }
      }
      updateData.skuCode = nextSkuCode;
    }

    if (body.name !== undefined) {
      const nextName = String(body.name ?? "").trim();
      if (!nextName) {
        return NextResponse.json({ error: "ชื่อรายการอุปกรณ์ต้องไม่เป็นค่าว่าง" }, { status: 400 });
      }
      updateData.name = nextName;
    }

    if (body.brand !== undefined) {
      updateData.brand = String(body.brand ?? "").trim() || "OTHER";
    }
    if (body.subCategory !== undefined) {
      updateData.subCategory = String(body.subCategory ?? "").trim() || "ทั่วไป";
    }
    if (body.colorNote !== undefined) {
      updateData.colorNote = String(body.colorNote ?? "").trim();
    }
    if (body.unit !== undefined) {
      updateData.unit = String(body.unit ?? "").trim() || "ชิ้น";
    }
    if (body.unitCost !== undefined) {
      updateData.unitCost = round2(
        Math.max(0, parseFiniteNumber(body.unitCost, existing.unitCost))
      );
    }
    if (body.minStock !== undefined) {
      updateData.minStock = round2(
        Math.max(0, parseFiniteNumber(body.minStock, existing.minStock))
      );
    }
    if (body.location !== undefined) {
      updateData.location = String(body.location ?? "").trim();
    }
    if (body.note !== undefined) {
      updateData.note = String(body.note ?? "").trim();
    }
    if (body.isActive !== undefined) {
      updateData.isActive = Boolean(body.isActive);
    }
    if (body.restoreDefaultImage === true) {
      updateData.imageUrl = resolveDefaultCatalogImageUrl(existing.id, existing.skuCode);
    } else if (body.imageUrl !== undefined) {
      updateData.imageUrl = normalizeWebImageUrl(
        typeof body.imageUrl === "string" ? body.imageUrl : ""
      );
    }

    const updated = await prisma.erpInventoryItem.update({
      where: { id },
      data: updateData,
    });

    await logAudit(auth.user.id, "UPDATE_INVENTORY_ITEM", "INVENTORY", id, {
      skuCode: updated.skuCode,
      name: updated.name,
      unitCost: updated.unitCost,
      minStock: updated.minStock,
      location: updated.location,
      isActive: updated.isActive,
    });

    return NextResponse.json({
      item: {
        ...updated,
        defaultImageUrl: resolveDefaultCatalogImageUrl(updated.id, updated.skuCode),
        isLowStock: isLowStockItem(updated),
        suggestedReorderQty: suggestedReorderQty(updated),
        stockValue: round2(Math.max(0, updated.qtyOnHand) * updated.unitCost),
      },
    });
  } catch (err) {
    if (isPrismaUniqueError(err)) {
      return NextResponse.json({ error: "รหัสอุปกรณ์นี้มีอยู่ในระบบแล้ว" }, { status: 409 });
    }
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบรายการอุปกรณ์นี้ในคลัง",
      p2002: "รหัสอุปกรณ์นี้มีอยู่ในระบบแล้ว",
    });
    if (mapped) return mapped;
    console.error("[api/erp/inventory/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขข้อมูลอุปกรณ์ไม่สำเร็จ" }, { status: 500 });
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
    const existing = await prisma.erpInventoryItem.findFirst({
      where: { id, deletedAt: null },
      select: { id: true, skuCode: true, name: true, isCustom: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบรายการอุปกรณ์นี้ในคลัง" }, { status: 404 });
    }
    if (!existing.isCustom) {
      return NextResponse.json(
        { error: "ไม่สามารถลบอุปกรณ์มาตรฐานในแคตตาล็อก 258 รายการได้ (ลบได้เฉพาะรายการที่เพิ่มเอง)" },
        { status: 400 }
      );
    }

    const freedSkuCode = `${existing.skuCode}__DEL_${Date.now().toString(36).toUpperCase()}`;
    await prisma.erpInventoryItem.update({
      where: { id },
      data: {
        skuCode: freedSkuCode,
        deletedAt: new Date(),
        isActive: false,
      },
    });

    await logAudit(auth.user.id, "DELETE_INVENTORY_ITEM", "INVENTORY", id, {
      skuCode: existing.skuCode,
      name: existing.name,
    });

    return NextResponse.json({ ok: true });
  } catch (err) {
    console.error("[api/erp/inventory/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบรายการอุปกรณ์ไม่สำเร็จ" }, { status: 500 });
  }
}
