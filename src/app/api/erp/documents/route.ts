import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, parseFiniteNumber } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";

export const dynamic = "force-dynamic";

const ALLOWED_DOC_TYPES = ["QT", "BL", "TIV", "RC", "CN", "DN", "PO"] as const;

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const docType = searchParams.get("docType");
  const group = searchParams.get("group"); // SALES (exclude PO) | PO
  const status = searchParams.get("status");
  const q = searchParams.get("q")?.trim() ?? "";

  const where: Record<string, unknown> = { deletedAt: null };
  if (docType && docType !== "ALL") {
    where.docType = docType;
  } else if (group === "SALES") {
    where.docType = { in: ["QT", "BL", "TIV", "RC", "CN", "DN"] };
  } else if (group === "PO") {
    where.docType = "PO";
  }
  if (status && status !== "ALL") {
    where.status = status;
  }
  if (q) {
    where.OR = [
      { docNumber: { contains: q, mode: "insensitive" } },
      { customerName: { contains: q, mode: "insensitive" } },
      { projectName: { contains: q, mode: "insensitive" } },
      { referenceNo: { contains: q, mode: "insensitive" } },
    ];
  }

  const documents = await prisma.erpDocument.findMany({
    where,
    include: {
      items: { orderBy: { sortOrder: "asc" } },
      payments: { orderBy: { paymentDate: "desc" } },
    },
    orderBy: [{ issueDate: "desc" }, { createdAt: "desc" }],
  });

  return NextResponse.json({ documents });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  try {
    const body = await request.json();
    const docType = ALLOWED_DOC_TYPES.includes(body.docType) ? body.docType : "QT";
    const issueDate = String(body.issueDate ?? new Date().toISOString().slice(0, 10));
    const customerName = String(body.customerName ?? "").trim();

    if (!customerName) {
      return NextResponse.json({ error: "กรุณาระบุชื่อลูกค้า / คู่ค้า" }, { status: 400 });
    }

    const rawItems = Array.isArray(body.items) ? body.items : [];
    if (rawItems.length === 0) {
      return NextResponse.json({ error: "กรุณาเพิ่มอย่างน้อย 1 รายการในเอกสาร" }, { status: 400 });
    }

    const vatMode = String(body.vatMode ?? "EXCLUDE_VAT");
    const vatRate = Math.max(0, parseFiniteNumber(body.vatRate, 7));
    const discountType = body.discountType === "PERCENT" ? "PERCENT" : "AMOUNT";
    const discountValue = Math.max(0, parseFiniteNumber(body.discountValue, 0));
    const whtEnabled = Boolean(body.whtEnabled);
    const whtRate = Math.max(0, parseFiniteNumber(body.whtRate, 3));
    const showStamp = body.showStamp !== false;

    const calc = calculateDocumentTotals({
      items: rawItems.map((it: Record<string, unknown>) => ({
        quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
        unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
        discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
      })),
      vatMode,
      vatRate,
      discountType,
      discountValue,
      whtEnabled,
      whtRate,
    });

    const docNumber =
      body.docNumber && String(body.docNumber).trim()
        ? String(body.docNumber).trim()
        : await nextDocNumber(docType, issueDate);

    const document = await prisma.erpDocument.create({
      data: {
        docType,
        docNumber,
        status: String(body.status ?? "PENDING"),
        issueDate,
        dueDate: String(body.dueDate ?? ""),
        referenceNo: String(body.referenceNo ?? ""),
        parentDocId: body.parentDocId ? String(body.parentDocId) : null,
        rootQtId: body.rootQtId ? String(body.rootQtId) : null,
        projectId: body.projectId ? String(body.projectId) : null,
        contactId: body.contactId ? String(body.contactId) : null,
        customerName,
        customerTaxId: String(body.customerTaxId ?? ""),
        customerBranch: String(body.customerBranch ?? "สำนักงานใหญ่"),
        customerAddress: String(body.customerAddress ?? ""),
        customerPhone: String(body.customerPhone ?? ""),
        projectName: String(body.projectName ?? ""),
        installmentNo: body.installmentNo != null ? Number(body.installmentNo) : null,
        installmentTotal: body.installmentTotal != null ? Number(body.installmentTotal) : null,
        installmentLabel: String(body.installmentLabel ?? ""),
        installmentPercent: body.installmentPercent != null ? Number(body.installmentPercent) : null,
        vatMode,
        vatRate,
        discountType,
        discountValue,
        discountAmount: calc.discountAmount,
        subtotal: calc.subtotal,
        afterDiscount: calc.afterDiscount,
        priceBeforeVat: calc.priceBeforeVat,
        vatAmount: calc.vatAmount,
        grandTotal: calc.grandTotal,
        whtEnabled,
        whtRate,
        whtAmount: calc.whtAmount,
        netPayable: calc.netPayable,
        paidAmount: 0,
        bahtText: calc.bahtText,
        showStamp,
        notes: String(body.notes ?? ""),
        paymentTerms: String(body.paymentTerms ?? ""),
        internalRemark: String(body.internalRemark ?? ""),
        createdById: auth.user.id,
        items: {
          create: rawItems.map((it: Record<string, unknown>, idx: number) => ({
            sortOrder: idx,
            itemCode: String(it.itemCode ?? ""),
            description: String(it.description ?? ""),
            subText: String(it.subText ?? ""),
            imageUrl: normalizeWebImageUrl(typeof it.imageUrl === "string" ? it.imageUrl : ""),
            quantity: Math.max(0, parseFiniteNumber(it.quantity, 0)),
            unit: String(it.unit ?? "ชุด"),
            unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
            discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
            lineTotal: calc.itemTotals[idx] ?? 0,
          })),
        },
      },
      include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
    });

    await logAudit(auth.user.id, "CREATE_DOCUMENT", "DOCUMENT", document.id, {
      docType,
      docNumber,
      grandTotal: calc.grandTotal,
    });

    return NextResponse.json({ document }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/documents] POST error:", err);
    return NextResponse.json({ error: "สร้างเอกสารไม่สำเร็จ" }, { status: 500 });
  }
}
