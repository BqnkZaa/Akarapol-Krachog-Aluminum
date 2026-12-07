import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";
import { normalizeWebImageUrl, resolveWebPatternImage } from "@/lib/pattern-image-map";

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
    const showStamp = body.showStamp !== false;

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
      imageUrl: string;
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
          imageUrl: "",
          quantity: 1,
          unit: "งาน",
          unitPrice: lumpSumUnitPrice,
          discount: 0,
        },
      ];
    } else {
      const totalSelling =
        vatMode === "INCLUDE_VAT"
          ? lumpSumUnitPrice
          : round2(
              project.sellingSubtotal > 0
                ? project.sellingSubtotal
                : project.grandTotal > 0
                ? project.vatEnabled
                  ? project.grandTotal / (1 + vatRate / 100)
                  : project.grandTotal
                : 0
            );

      const prepared = parsedItems.map((item, idx) => {
        const refCode = String(item.refCode ?? item.ref_code ?? `W${idx + 1}`);
        const brandTitle = String(item.brandTitle ?? item.brand_title ?? "");
        const systemTitle = String(item.systemTitle ?? item.system_title ?? "");
        const patternTitle = String(item.patternTitle ?? item.pattern_title ?? "งานอลูมิเนียม");
        const patternId = String(item.patternId ?? item.pattern_id ?? "");
        const location = String(item.installLocation ?? item.install_location ?? "").trim();
        const sizeRows = Array.isArray(item.sizeRows)
          ? (item.sizeRows as Array<Record<string, unknown>>)
          : [];
        const sizeRowsSets = sizeRows.reduce(
          (s, r) => s + (Number(r.sets ?? r.qty ?? 1) || 1),
          0
        );
        const rawTotalUnits = Number(item.totalUnits);
        const totalSets =
          sizeRowsSets > 0
            ? sizeRowsSets
            : Number.isFinite(rawTotalUnits) && rawTotalUnits > 0
            ? Math.round(rawTotalUnits)
            : 1;
        const fallbackSizeSummary = sizeRows
          .map((r) => `${r.widthMm ?? r.w ?? ""}×${r.heightMm ?? r.h ?? ""} มม.`)
          .filter((s) => s !== "× มม.")
          .join(", ");

        const specTitle = String(item.specTitle ?? "").trim();
        const specSubtitle = String(item.specSubtitle ?? "").trim();
        const rawSizeSummary = String(item.sizeSummary ?? "").trim();
        const effectiveSizeSummary =
          rawSizeSummary && rawSizeSummary !== "-" ? rawSizeSummary : fallbackSizeSummary;

        const description =
          specTitle ||
          `${brandTitle ? `${brandTitle} ` : ""}${systemTitle ? `${systemTitle} — ` : ""}${patternTitle}`;

        const subText = specSubtitle
          ? [specSubtitle, effectiveSizeSummary ? `ขนาด: ${effectiveSizeSummary}` : ""]
              .filter(Boolean)
              .join("\n")
          : [
              location ? `ตำแหน่งติดตั้ง: ${location}` : "",
              effectiveSizeSummary ? `ขนาด: ${effectiveSizeSummary}` : "",
            ]
              .filter(Boolean)
              .join("\n");

        const imageUrl =
          normalizeWebImageUrl(typeof item.imageUrl === "string" ? item.imageUrl : "") ||
          resolveWebPatternImage(patternId);

        // Determine proportional weight per opening:
        // 1. Exact total line sellingPrice from PricingEngine.evaluateProjectBreakdown
        // 2. Per-unit sellingPrice * totalSets
        // 3. Legacy pre-v0.2.4 fallback: total opening area (m^2), fallback 1.0
        const rawSellingPrice = Number(item.sellingPrice);
        const rawUnitSellingPrice = Number(item.unitSellingPrice);
        const rawOpeningArea = Number(item.openingAreaSqM);
        let weight = 1.0;
        if (Number.isFinite(rawSellingPrice) && rawSellingPrice > 0) {
          weight = rawSellingPrice;
        } else if (Number.isFinite(rawUnitSellingPrice) && rawUnitSellingPrice > 0) {
          weight = rawUnitSellingPrice * totalSets;
        } else if (Number.isFinite(rawOpeningArea) && rawOpeningArea > 0) {
          weight = rawOpeningArea;
        } else {
          const areaSum = sizeRows.reduce((acc, r) => {
            const w = Number(r.widthMm ?? r.w ?? 0);
            const h = Number(r.heightMm ?? r.h ?? 0);
            const qty = Number(r.sets ?? r.qty ?? 1) || 1;
            return (
              acc +
              (Number.isFinite(w) && Number.isFinite(h) && w > 0 && h > 0
                ? ((w * h) / 1_000_000) * qty
                : 0)
            );
          }, 0);
          weight = areaSum > 0 ? areaSum : 1.0;
        }

        return {
          itemCode: refCode,
          description,
          subText,
          imageUrl,
          totalSets,
          weight,
        };
      });

      const totalWeight = prepared.reduce((acc, p) => acc + p.weight, 0);
      const unitPrices = prepared.map((p) => {
        const targetLineTotal =
          totalWeight > 0
            ? (totalSelling * p.weight) / totalWeight
            : totalSelling / prepared.length;
        return round2(Math.max(0, targetLineTotal / p.totalSets));
      });

      // Reconcile rounding residual so sum(unitPrice * qty) matches totalSelling accurately
      // without ever placing lineTotal into unitPrice for multi-set rows.
      const allocatedSum = round2(
        prepared.reduce((acc, p, i) => acc + round2(unitPrices[i] * p.totalSets), 0)
      );
      const residual = round2(totalSelling - allocatedSum);
      if (Math.abs(residual) >= 0.01 && prepared.length > 0) {
        let singleSetIdx = -1;
        let singleSetMaxWeight = -1;
        for (let i = 0; i < prepared.length; i++) {
          if (prepared[i].totalSets === 1 && unitPrices[i] + residual >= 0) {
            if (prepared[i].weight >= singleSetMaxWeight) {
              singleSetMaxWeight = prepared[i].weight;
              singleSetIdx = i;
            }
          }
        }
        if (singleSetIdx >= 0) {
          unitPrices[singleSetIdx] = round2(unitPrices[singleSetIdx] + residual);
        } else {
          let bestIdx = -1;
          let bestErr = Number.POSITIVE_INFINITY;
          for (let i = 0; i < prepared.length; i++) {
            const qty = prepared[i].totalSets;
            const unitAdj = round2(residual / qty);
            if (unitAdj === 0 || unitPrices[i] + unitAdj < 0) continue;
            const err = Math.abs(round2(residual - unitAdj * qty));
            if (err < bestErr) {
              bestErr = err;
              bestIdx = i;
            }
          }
          if (bestIdx >= 0) {
            const unitAdj = round2(residual / prepared[bestIdx].totalSets);
            unitPrices[bestIdx] = round2(unitPrices[bestIdx] + unitAdj);
          }
        }
      }

      docLines = prepared.map((p, idx) => ({
        itemCode: p.itemCode,
        description: p.description,
        subText: p.subText,
        imageUrl: p.imageUrl,
        quantity: p.totalSets,
        unit: "ชุด",
        unitPrice: unitPrices[idx],
        discount: 0,
      }));
    }

    const fallbackWhtRate = company?.defaultWhtRate ?? 3;
    const whtRate = round2(
      Math.min(15, Math.max(0, parseFiniteNumber(body.whtRate, fallbackWhtRate)))
    );

    const calc = calculateDocumentTotals({
      items: docLines,
      vatMode,
      vatRate: company?.defaultVatRate ?? 7,
      discountType: "AMOUNT",
      discountValue: 0,
      whtEnabled,
      whtRate,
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
        whtRate,
        whtAmount: calc.whtAmount,
        netPayable: calc.netPayable,
        bahtText: calc.bahtText,
        showStamp,
        notes: company?.defaultDocNote ?? "",
        paymentTerms: company?.defaultPayTerms ?? "",
        createdById: auth.user.id,
        items: {
          create: docLines.map((l, idx) => ({
            sortOrder: idx,
            itemCode: l.itemCode,
            description: l.description,
            subText: l.subText,
            imageUrl: l.imageUrl,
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
      whtEnabled,
      whtRate,
    });

    return NextResponse.json({ document: created }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/projects/[id]/convert-to-qt] error:", err);
    return NextResponse.json({ error: "แปลงโปรเจกต์เป็นใบเสนอราคาไม่สำเร็จ" }, { status: 500 });
  }
}
