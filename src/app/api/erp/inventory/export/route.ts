import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { buildUtf8BomCsv, round2 } from "@/lib/erp-calc";
import {
  ensureHardwareInventorySeeded,
  formatStockRefTypeThai,
  formatStockTxnTypeThai,
  isLowStockItem,
  todayIsoDate,
} from "@/lib/erp-inventory";
import { sanitizeCsvFilenameToken } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

function formatStockStatus(item: { qtyOnHand: number; minStock: number }): string {
  if (item.qtyOnHand < 0) return "ติดลบ";
  if (isLowStockItem(item)) return "ใกล้หมด";
  if (item.qtyOnHand === 0) return "หมดสต็อก";
  return "ปกติ";
}

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  try {
    const { searchParams } = new URL(request.url);
    const type = (searchParams.get("type") ?? "stock").trim().toLowerCase();
    const from = (searchParams.get("from") ?? "").trim();
    const to = (searchParams.get("to") ?? "").trim();
    const itemId = (searchParams.get("itemId") ?? "").trim();

    if (type === "ledger") {
      const where: Record<string, unknown> = {};
      if (itemId) where.itemId = itemId;
      if (from || to) {
        const dateFilter: Record<string, string> = {};
        if (from) dateFilter.gte = from;
        if (to) dateFilter.lte = to;
        where.transactedAt = dateFilter;
      }

      const txns = await prisma.erpStockTransaction.findMany({
        where,
        include: {
          item: {
            select: {
              skuCode: true,
              name: true,
            },
          },
        },
        orderBy: [{ transactedAt: "asc" }, { createdAt: "asc" }],
      });

      const csv = buildUtf8BomCsv(
        [
          "วันที่",
          "เลขที่รายการ",
          "ประเภท",
          "รหัสอุปกรณ์",
          "ชื่อรายการ",
          "จำนวนเปลี่ยนแปลง",
          "ยอดก่อนหน้า",
          "ยอดคงเหลือ",
          "ต้นทุน/หน่วย",
          "อ้างอิงประเภท",
          "เลขที่อ้างอิง/โปรเจกต์",
          "ผู้ทำรายการ",
          "หมายเหตุ",
        ],
        txns.map((t) => [
          t.transactedAt,
          t.txnNumber,
          formatStockTxnTypeThai(t.txnType),
          t.item.skuCode,
          t.item.name,
          round2(t.qtyDelta),
          round2(t.qtyBefore),
          round2(t.qtyAfter),
          round2(t.unitCost),
          formatStockRefTypeThai(t.refType),
          t.refNumber,
          t.actorName,
          t.note,
        ])
      );

      const safeFrom = sanitizeCsvFilenameToken(from, "start");
      const safeTo = sanitizeCsvFilenameToken(to, "end");
      const dateTag = from || to ? `${safeFrom}_to_${safeTo}` : todayIsoDate();
      return new NextResponse(csv, {
        headers: {
          "Content-Type": "text/csv; charset=utf-8",
          "Content-Disposition": `attachment; filename="stock-ledger-${dateTag}.csv"`,
        },
      });
    }

    await ensureHardwareInventorySeeded();
    const items = await prisma.erpInventoryItem.findMany({
      where: { deletedAt: null },
      orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
    });

    const csv = buildUtf8BomCsv(
      [
        "รหัสอุปกรณ์",
        "ชื่อรายการ",
        "ยี่ห้อ",
        "หมวดหมู่",
        "สี/หมายเหตุ",
        "หน่วย",
        "คงเหลือ",
        "จุดสั่งซื้อ(Min)",
        "ต้นทุน/หน่วย",
        "มูลค่าสต็อกรวม",
        "ตำแหน่งชั้นเก็บ",
        "สถานะ",
      ],
      items.map((item) => [
        item.skuCode,
        item.name,
        item.brand,
        item.subCategory,
        item.colorNote,
        item.unit,
        round2(item.qtyOnHand),
        round2(item.minStock),
        round2(item.unitCost),
        round2(Math.max(0, item.qtyOnHand) * item.unitCost),
        item.location,
        formatStockStatus(item),
      ])
    );

    return new NextResponse(csv, {
      headers: {
        "Content-Type": "text/csv; charset=utf-8",
        "Content-Disposition": `attachment; filename="inventory-stock-${todayIsoDate()}.csv"`,
      },
    });
  } catch (err) {
    console.error("[api/erp/inventory/export] GET error:", err);
    return NextResponse.json({ error: "ส่งออกไฟล์ CSV คลังสต็อกไม่สำเร็จ" }, { status: 500 });
  }
}
