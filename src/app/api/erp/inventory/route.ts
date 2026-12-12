import crypto from "node:crypto";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  applyStockMovementTx,
  ensureHardwareInventorySeeded,
  generateCustomSkuCodeTx,
  isLowStockItem,
  resolveDefaultCatalogImageUrl,
  suggestedReorderQty,
  todayIsoDate,
} from "@/lib/erp-inventory";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

class ApiHttpError extends Error {
  constructor(
    public status: number,
    message: string
  ) {
    super(message);
  }
}

function isPrismaUniqueError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: unknown }).code === "P2002"
  );
}

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canSeeCost = auth.user.role === "OWNER" || auth.user.role === "OFFICE";

  try {
    await ensureHardwareInventorySeeded();

    const { searchParams } = new URL(request.url);
    const q = (searchParams.get("q") ?? "").trim().toLowerCase();
    const brand = (searchParams.get("brand") ?? "").trim();
    const subCategory = (searchParams.get("subCategory") ?? "").trim();
    const status = (searchParams.get("status") ?? "ALL").trim().toUpperCase();
    const lowStockParam = searchParams.get("lowStock");
    const lowStockOnly = lowStockParam === "1" || lowStockParam === "true";
    const activeOnly = searchParams.get("activeOnly") === "1";
    const idsParam = (searchParams.get("ids") ?? "").trim();
    const idSet = idsParam
      ? new Set(
          idsParam
            .split(",")
            .map((s) => s.trim())
            .filter(Boolean)
        )
      : null;

    const currentYearMonth = todayIsoDate().slice(0, 7);

    const [allItems, monthTxnCount] = await Promise.all([
      prisma.erpInventoryItem.findMany({
        where: {
          deletedAt: null,
          ...(activeOnly ? { isActive: true } : {}),
        },
        orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
      }),
      prisma.erpStockTransaction.count({
        where: {
          transactedAt: { startsWith: currentYearMonth },
        },
      }),
    ]);

    let inStockCount = 0;
    let lowStockCount = 0;
    let outOfStockCount = 0;
    let negativeCount = 0;
    let totalValuation = 0;
    const brandSet = new Set<string>();
    const subCategorySet = new Set<string>();

    for (const item of allItems) {
      if (item.brand) brandSet.add(item.brand);
      if (item.subCategory) subCategorySet.add(item.subCategory);

      if (item.qtyOnHand > 0) inStockCount++;
      else if (item.qtyOnHand < 0) negativeCount++;
      else outOfStockCount++;

      if (isLowStockItem(item)) lowStockCount++;

      if (canSeeCost && item.qtyOnHand > 0 && item.unitCost > 0) {
        totalValuation = round2(totalValuation + round2(item.qtyOnHand * item.unitCost));
      }
    }

    const brands = Array.from(brandSet).sort((a, b) => a.localeCompare(b, "th"));
    const subCategories = Array.from(subCategorySet).sort((a, b) => a.localeCompare(b, "th"));

    const filtered = allItems.filter((item) => {
      if (idSet && !idSet.has(item.id)) return false;

      if (brand && brand !== "ALL") {
        if (brand === "__CUSTOM__") {
          if (!item.isCustom) return false;
        } else if (item.brand.toUpperCase() !== brand.toUpperCase()) {
          return false;
        }
      }

      if (subCategory && subCategory !== "ALL") {
        if (item.subCategory !== subCategory) return false;
      }

      if (lowStockOnly || status === "LOW") {
        if (!isLowStockItem(item)) return false;
      } else if (status === "IN_STOCK") {
        if (!(item.qtyOnHand > 0)) return false;
      } else if (status === "ZERO") {
        if (item.qtyOnHand !== 0) return false;
      } else if (status === "NEGATIVE") {
        if (!(item.qtyOnHand < 0)) return false;
      }

      if (q) {
        const hay = [
          item.skuCode,
          item.name,
          item.brand,
          item.subCategory,
          item.colorNote,
          item.location,
          item.note,
        ]
          .join(" ")
          .toLowerCase();
        if (!hay.includes(q)) return false;
      }

      return true;
    });

    const items = filtered.map((item) => {
      const unitCost = canSeeCost ? item.unitCost : 0;
      const stockValue = canSeeCost
        ? round2(Math.max(0, item.qtyOnHand) * item.unitCost)
        : 0;
      return {
        ...item,
        unitCost,
        defaultImageUrl: resolveDefaultCatalogImageUrl(item.id, item.skuCode),
        isLowStock: isLowStockItem(item),
        suggestedReorderQty: suggestedReorderQty(item),
        stockValue,
      };
    });

    return NextResponse.json({
      items,
      stats: {
        totalItems: allItems.length,
        inStockCount,
        lowStockCount,
        outOfStockCount,
        negativeCount,
        totalValuation: canSeeCost ? round2(totalValuation) : 0,
        monthTxnCount,
      },
      brands,
      subCategories,
      canSeeCost,
    });
  } catch (err) {
    console.error("[api/erp/inventory] GET error:", err);
    return NextResponse.json({ error: "โหลดข้อมูลคลังอุปกรณ์ไม่สำเร็จ" }, { status: 500 });
  }
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const name = String(body.name ?? "").trim();
    if (!name) {
      return NextResponse.json({ error: "กรุณาระบุชื่อรายการอุปกรณ์" }, { status: 400 });
    }

    const rawSkuCode = String(body.skuCode ?? "").trim().toUpperCase();
    const brand = String(body.brand ?? "OTHER").trim() || "OTHER";
    const subCategory = String(body.subCategory ?? "ทั่วไป").trim() || "ทั่วไป";
    const colorNote = String(body.colorNote ?? "").trim();
    const unit = String(body.unit ?? "ชิ้น").trim() || "ชิ้น";
    const unitCost = round2(Math.max(0, parseFiniteNumber(body.unitCost, 0)));
    const minStock = round2(Math.max(0, parseFiniteNumber(body.minStock, 0)));
    const location = String(body.location ?? "").trim();
    const note = String(body.note ?? "").trim();
    const imageUrl = normalizeWebImageUrl(typeof body.imageUrl === "string" ? body.imageUrl : "");
    const initialQty = round2(parseFiniteNumber(body.initialQty, 0));

    const result = await prisma.$transaction(async (tx) => {
      let skuCode: string;
      if (rawSkuCode) {
        const existing = await tx.erpInventoryItem.findUnique({
          where: { skuCode: rawSkuCode },
          select: { id: true },
        });
        if (existing) {
          throw new ApiHttpError(409, `รหัสอุปกรณ์ ${rawSkuCode} มีอยู่ในระบบแล้ว`);
        }
        skuCode = rawSkuCode;
      } else {
        skuCode = await generateCustomSkuCodeTx(tx);
      }

      const id = `hwc_${crypto.randomBytes(10).toString("hex")}`;
      const created = await tx.erpInventoryItem.create({
        data: {
          id,
          skuCode,
          rateKey: `HW|${skuCode}|${name}`,
          name,
          brand,
          subCategory,
          colorNote,
          unit,
          unitCost,
          qtyOnHand: 0,
          minStock,
          location,
          imageUrl,
          isCustom: true,
          isActive: true,
          note,
        },
      });

      if (initialQty !== 0) {
        const move = await applyStockMovementTx(tx, {
          itemId: created.id,
          txnType: initialQty > 0 ? "IN" : "ADJUST",
          qtyDelta: initialQty,
          unitCost,
          refType: "COUNT",
          refNumber: "OPENING",
          note: "ยอดยกมาเริ่มต้น",
          actorName: auth.user.displayName,
          createdById: auth.user.id,
        });
        return { item: move.item ?? created, transaction: move.transaction };
      }

      return { item: created, transaction: null };
    });

    await logAudit(auth.user.id, "CREATE_INVENTORY_ITEM", "INVENTORY", result.item.id, {
      skuCode: result.item.skuCode,
      name: result.item.name,
      initialQty,
    });

    const enrichedItem = {
      ...result.item,
      isLowStock: isLowStockItem(result.item),
      suggestedReorderQty: suggestedReorderQty(result.item),
      stockValue: round2(Math.max(0, result.item.qtyOnHand) * result.item.unitCost),
    };

    return NextResponse.json(
      { item: enrichedItem, transaction: result.transaction },
      { status: 201 }
    );
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    if (isPrismaUniqueError(err)) {
      return NextResponse.json({ error: "รหัสอุปกรณ์นี้มีอยู่ในระบบแล้ว" }, { status: 409 });
    }
    console.error("[api/erp/inventory] POST error:", err);
    return NextResponse.json({ error: "เพิ่มรายการอุปกรณ์ไม่สำเร็จ" }, { status: 500 });
  }
}
