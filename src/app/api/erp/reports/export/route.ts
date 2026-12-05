import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { buildUtf8BomCsv, deduplicateSalesRevenueDocs, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const type = searchParams.get("type") || "sales";
  const from = searchParams.get("from") || "2000-01-01";
  const to = searchParams.get("to") || "2099-12-31";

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
        "Content-Disposition": `attachment; filename="sales-report-${from}_to_${to}.csv"`,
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
        "Content-Disposition": `attachment; filename="expenses-report-${from}_to_${to}.csv"`,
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
      "Content-Disposition": `attachment; filename="wht-50tawi-${from}_to_${to}.csv"`,
    },
  });
}
