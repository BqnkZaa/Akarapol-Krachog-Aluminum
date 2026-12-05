import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, round2 } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const body = await request.json().catch(() => ({}));
    const mode = body.mode === "LUMP_SUM" ? "LUMP_SUM" : "ITEMIZED";
    const issueDate = String(body.issueDate ?? new Date().toISOString().slice(0, 10));
    const vatMode = String(body.vatMode ?? "EXCLUDE_VAT");
    const whtEnabled = Boolean(body.whtEnabled);

    const project = await prisma.erpSyncProject.findFirst({
      where: { id, deletedAt: null },
    });
    if (!project) {
      return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
    }

    const company = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
    const contact = project.customerContactId
      ? await prisma.erpContact.findUnique({ where: { id: project.customerContactId } })
      : null;

    let parsedItems: Array<Record<string, unknown>> = [];
    try {
      const raw = JSON.parse(project.itemsJson);
      if (Array.isArray(raw)) parsedItems = raw;
    } catch {
      parsedItems = [];
    }

    let docLines: Array<{
      itemCode: string;
      description: string;
      subText: string;
      quantity: number;
      unit: string;
      unitPrice: number;
      discount: number;
    }> = [];

    const vatRate = company?.defaultVatRate ?? 7;
    const grossFactor = vatMode === "INCLUDE_VAT" ? 1 + vatRate / 100 : 1;
    const lumpSumUnitPrice =
      vatMode === "INCLUDE_VAT"
        ? project.vatEnabled && project.grandTotal > 0 && Math.abs(vatRate - 7) < 0.001
          ? round2(project.grandTotal)
          : round2((project.sellingSubtotal || project.grandTotal) * grossFactor)
        : round2(project.sellingSubtotal || project.grandTotal);

    if (mode === "LUMP_SUM" || parsedItems.length === 0) {
      docLines = [
        {
          itemCode: "JOB-01",
          description: `งานผลิตและติดตั้งกระจกอลูมิเนียม — ${project.name}`,
          subText:
            parsedItems.length > 0
              ? `จำนวนรวม ${parsedItems.length} รายการ ตามแบบถอดหน้างาน`
              : project.note,
          quantity: 1,
          unit: "งาน",
          unitPrice: lumpSumUnitPrice,
          discount: 0,
        },
      ];
    } else {
      const totalSelling =
        vatMode === "INCLUDE_VAT" ? lumpSumUnitPrice : round2(project.sellingSubtotal || 0);
      const count = parsedItems.length;
      const perItemFallback = count > 0 ? round2(totalSelling / count) : 0;

      docLines = parsedItems.map((item, idx) => {
        const refCode = String(item.refCode ?? item.ref_code ?? `W${idx + 1}`);
        const brandTitle = String(item.brandTitle ?? item.brand_title ?? "");
        const systemTitle = String(item.systemTitle ?? item.system_title ?? "");
        const patternTitle = String(item.patternTitle ?? item.pattern_title ?? "งานอลูมิเนียม");
        const location = String(item.installLocation ?? item.install_location ?? "");
        const sizeRows = Array.isArray(item.sizeRows)
          ? (item.sizeRows as Array<Record<string, unknown>>)
          : [];
        const totalSets =
          sizeRows.reduce((s, r) => s + (Number(r.sets ?? r.qty ?? 1) || 1), 0) || 1;
        const sizeSummary = sizeRows
          .map((r) => `${r.widthMm ?? r.w ?? ""}×${r.heightMm ?? r.h ?? ""} มม.`)
          .filter((s) => s !== "× มม.")
          .join(", ");

        const itemPrice =
          Number(item.sellingPrice ?? item.unitSellingPrice) > 0
            ? round2(Number(item.sellingPrice ?? item.unitSellingPrice) * grossFactor)
            : round2(perItemFallback / totalSets);

        return {
          itemCode: refCode,
          description: `${brandTitle ? `${brandTitle} ` : ""}${systemTitle ? `${systemTitle} — ` : ""}${patternTitle}`,
          subText: [location ? `ตำแหน่ง: ${location}` : "", sizeSummary ? `ขนาด: ${sizeSummary}` : ""]
            .filter(Boolean)
            .join(" | "),
          quantity: totalSets,
          unit: "ชุด",
          unitPrice: itemPrice,
          discount: 0,
        };
      });
    }

    const calc = calculateDocumentTotals({
      items: docLines,
      vatMode,
      vatRate: company?.defaultVatRate ?? 7,
      discountType: "AMOUNT",
      discountValue: 0,
      whtEnabled,
      whtRate: company?.defaultWhtRate ?? 3,
    });

    const docNumber = await nextDocNumber("QT", issueDate);

    const created = await prisma.erpDocument.create({
      data: {
        docType: "QT",
        docNumber,
        status: "PENDING",
        issueDate,
        dueDate: "",
        projectId: project.id,
        contactId: contact?.id ?? null,
        customerName: contact?.name || project.customerName || "ลูกค้าทั่วไป",
        customerTaxId: contact?.taxId || "",
        customerBranch: contact?.branchName || "สำนักงานใหญ่",
        customerAddress: contact?.address || project.customerAddress || "",
        customerPhone: contact?.phone || project.customerPhone || "",
        projectName: project.name,
        vatMode,
        vatRate: company?.defaultVatRate ?? 7,
        discountType: "AMOUNT",
        discountValue: 0,
        discountAmount: calc.discountAmount,
        subtotal: calc.subtotal,
        afterDiscount: calc.afterDiscount,
        priceBeforeVat: calc.priceBeforeVat,
        vatAmount: calc.vatAmount,
        grandTotal: calc.grandTotal,
        whtEnabled,
        whtRate: company?.defaultWhtRate ?? 3,
        whtAmount: calc.whtAmount,
        netPayable: calc.netPayable,
        bahtText: calc.bahtText,
        notes: company?.defaultDocNote ?? "",
        paymentTerms: company?.defaultPayTerms ?? "",
        createdById: auth.user.id,
        items: {
          create: docLines.map((l, idx) => ({
            sortOrder: idx,
            itemCode: l.itemCode,
            description: l.description,
            subText: l.subText,
            quantity: l.quantity,
            unit: l.unit,
            unitPrice: l.unitPrice,
            discount: l.discount,
            lineTotal: calc.itemTotals[idx] ?? 0,
          })),
        },
      },
      include: { items: true },
    });

    await prisma.erpSyncProject.update({
      where: { id: project.id },
      data: { status: "QUOTED" },
    });

    await logAudit(auth.user.id, "CONVERT_PROJECT_TO_QT", "DOCUMENT", created.id, {
      projectId: project.id,
      docNumber,
    });

    return NextResponse.json({ document: created }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/projects/[id]/convert-to-qt] error:", err);
    return NextResponse.json({ error: "แปลงโปรเจกต์เป็นใบเสนอราคาไม่สำเร็จ" }, { status: 500 });
  }
}
