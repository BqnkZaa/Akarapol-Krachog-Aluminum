import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { buildUtf8BomCsv, deduplicateSalesRevenueDocs, round2 } from "@/lib/erp-calc";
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
    const type = searchParams.get("type") || "sales";
    const from = searchParams.get("from") || "2000-01-01";
    const to = searchParams.get("to") || "2099-12-31";
    const safeFrom = sanitizeCsvFilenameToken(from, "start");
    const safeTo = sanitizeCsvFilenameToken(to, "end");

    if (type === "sales") {
      const rawDocs = await prisma.erpDocument.findMany({
        where: {
          deletedAt: null,
          status: { not: "CANCELLED" },
          docType: { in: ["TIV", "RC", "CN", "DN"] },
          issueDate: { gte: from, lte: to },
        },
        orderBy: { issueDate: "asc" },
      });

      // Exclude child RC referencing an active TIV (even if the TIV is outside the selected date range)
      const rcParentIds = rawDocs
        .filter((d) => d.docType === "RC" && d.parentDocId)
        .map((d) => d.parentDocId as string);
      const externalTivParents =
        rcParentIds.length > 0
          ? await prisma.erpDocument.findMany({
              where: {
                id: { in: rcParentIds },
                docType: "TIV",
                deletedAt: null,
                status: { not: "CANCELLED" },
              },
              select: { id: true },
            })
          : [];
      const externalTivSet = new Set(externalTivParents.map((p) => p.id));

      const docs = deduplicateSalesRevenueDocs(rawDocs).filter(
        (d) => !(d.docType === "RC" && d.parentDocId && externalTivSet.has(d.parentDocId))
      );

      const csv = buildUtf8BomCsv(
        [
          "วันที่",
          "ประเภท",
          "เลขที่เอกสาร",
          "สถานะ",
          "ชื่อลูกค้า",
          "เลขผู้เสียภาษีลูกค้า",
          "โปรเจกต์",
          "มูลค่าก่อน VAT",
          "VAT 7%",
          "ยอดรวมสุทธิ",
          "หัก ณ ที่จ่าย",
          "รับชำระแล้ว",
        ],
        docs.map((d) => {
          const sign = d.docType === "CN" ? -1 : 1;
          return [
            d.issueDate,
            d.docType,
            d.docNumber,
            d.status,
            d.customerName,
            d.customerTaxId,
            d.projectName,
            round2(sign * d.priceBeforeVat),
            round2(sign * d.vatAmount),
            round2(sign * d.grandTotal),
            round2(sign * d.whtAmount),
            round2(sign * d.paidAmount),
          ];
        })
      );
      return new NextResponse(csv, {
        headers: {
          "Content-Type": "text/csv; charset=utf-8",
          "Content-Disposition": `attachment; filename="sales-report-${safeFrom}_to_${safeTo}.csv"`,
        },
      });
    }

    if (type === "expenses") {
      const expenses = await prisma.erpExpense.findMany({
        where: {
          deletedAt: null,
          status: { not: "CANCELLED" },
          expenseDate: { gte: from, lte: to },
        },
        orderBy: { expenseDate: "asc" },
      });
      const csv = buildUtf8BomCsv(
        [
          "วันที่",
          "เลขที่ EXP",
          "หมวดหมู่",
          "ผู้รับเงิน/ร้านค้า",
          "เลขผู้เสียภาษี",
          "รายละเอียด",
          "ยอดก่อน VAT",
          "VAT ซื้อ",
          "ยอดรวม",
          "หัก ณ ที่จ่าย",
          "จ่ายสุทธิ",
          "ช่องทางจ่าย",
        ],
        expenses.map((e) => [
          e.expenseDate,
          e.expNumber,
          e.category,
          e.vendorName,
          e.vendorTaxId,
          e.description,
          e.amountBeforeVat,
          e.vatAmount,
          e.totalAmount,
          e.whtAmount,
          e.netPaid,
          e.paymentMethod,
        ])
      );
      return new NextResponse(csv, {
        headers: {
          "Content-Type": "text/csv; charset=utf-8",
          "Content-Disposition": `attachment; filename="expenses-report-${safeFrom}_to_${safeTo}.csv"`,
        },
      });
    }

    if (type === "inventory") {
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
    }

    if (type === "stock_ledger") {
      const itemId = (searchParams.get("itemId") ?? "").trim();
      const txns = await prisma.erpStockTransaction.findMany({
        where: {
          transactedAt: { gte: from, lte: to },
          ...(itemId ? { itemId } : {}),
        },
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
      return new NextResponse(csv, {
        headers: {
          "Content-Type": "text/csv; charset=utf-8",
          "Content-Disposition": `attachment; filename="stock-ledger-${safeFrom}_to_${safeTo}.csv"`,
        },
      });
    }

    // WHT 50 Tawi CSV for PND3 / PND53 filing
    const certs = await prisma.erpWhtCertificate.findMany({
      where: {
        deletedAt: null,
        status: { not: "CANCELLED" },
        paymentDate: { gte: from, lte: to },
      },
      orderBy: { paymentDate: "asc" },
    });
    const csv = buildUtf8BomCsv(
      [
        "วันจ่ายเงิน",
        "เลขที่ 50 ทวิ",
        "ประเภทแบบ",
        "ชื่อผู้ถูกหักภาษี",
        "เลขผู้เสียภาษีผู้ถูกหัก",
        "ที่อยู่",
        "ประเภทเงินได้",
        "จำนวนเงินที่จ่าย",
        "อัตราหัก (%)",
        "ภาษีที่หักนำส่ง",
      ],
      certs.map((c) => [
        c.paymentDate,
        c.certNumber,
        c.formType,
        c.payeeName,
        c.payeeTaxId,
        c.payeeAddress,
        c.incomeDescription,
        c.amountPaid,
        c.whtRate,
        c.whtAmount,
      ])
    );
    return new NextResponse(csv, {
      headers: {
        "Content-Type": "text/csv; charset=utf-8",
        "Content-Disposition": `attachment; filename="wht-50tawi-${safeFrom}_to_${safeTo}.csv"`,
      },
    });
  } catch (err) {
    console.error("[api/erp/reports/export] GET error:", err);
    return NextResponse.json({ error: "ส่งออกไฟล์ CSV รายงานไม่สำเร็จ" }, { status: 500 });
  }
}
