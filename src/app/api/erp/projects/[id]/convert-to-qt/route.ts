import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { calculateDocumentTotals, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { nextDocNumber } from "@/lib/erp-sequence";
import { normalizeWebImageUrl, resolveWebPatternImage } from "@/lib/pattern-image-map";
import { mapPrismaErrorResponse, parseJsonBodyOptional } from "@/lib/erp-api-helpers";
import {
  DEFAULT_HO_LABEL,
  DEFAULT_HO_NOTES,
  DEFAULT_HO_TERMS,
  DEFAULT_WR_LABEL,
  DEFAULT_WR_NOTES,
  DEFAULT_WR_TERMS,
  DEFAULT_WR_YEARS,
  addYearsIsoDate,
  isNonFinancialDocType,
} from "@/components/erp/erp-labels";

const DEFAULT_QT_PAY_TERMS =
  "มัดจำ 50% เมื่อสั่งผลิต ชำระ 30% เมื่อติดตั้งโครงเสร็จ ชำระ 20% เมื่อติดตั้งเสร็จ";
const DEFAULT_QT_DOC_NOTE =
  "ยืนราคา 30 วัน นับจากวันที่เสนอราคา · ระยะเวลาดำเนินงาน 30-45 วันทำการ หลังยืนยันแบบและรับมัดจำ · รับประกันงานติดตั้งและอุปกรณ์ 5 ปี · ราคานี้ยังไม่รวมทำความสะอาดกระจกและอลูมิเนียม";
const LEGACY_DEFAULT_PAY_TERMS = "มัดจำ 50% ก่อนผลิต ส่วนที่เหลือชำระวันส่งมอบงาน";
const LEGACY_DEFAULT_DOC_NOTE = "ยืนราคา 30 วัน นับจากวันที่เสนอราคา";

function resolveDefaultPayTerms(raw?: string | null): string {
  const clean = (raw ?? "").trim();
  if (!clean || clean === LEGACY_DEFAULT_PAY_TERMS) return DEFAULT_QT_PAY_TERMS;
  return clean;
}

function resolveDefaultDocNote(raw?: string | null): string {
  const clean = (raw ?? "").trim();
  if (!clean || clean === LEGACY_DEFAULT_DOC_NOTE) return DEFAULT_QT_DOC_NOTE;
  return clean;
}

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBodyOptional(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const rawTarget =
      typeof body.targetType === "string" ? body.targetType.trim().toUpperCase() : "QT";
    const targetType: "QT" | "HO" | "WR" =
      rawTarget === "HO" || rawTarget === "WR" ? rawTarget : "QT";
    const nonFinancialTarget = isNonFinancialDocType(targetType);
    const mode = body.mode === "LUMP_SUM" ? "LUMP_SUM" : "ITEMIZED";
    const rawIssueDate = typeof body.issueDate === "string" ? body.issueDate.trim() : "";
    const issueDate = rawIssueDate || todayBangkokIso();
    const vatMode = nonFinancialTarget ? "NO_VAT" : String(body.vatMode ?? "EXCLUDE_VAT");
    const whtEnabled = nonFinancialTarget ? false : Boolean(body.whtEnabled);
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
      if (Array.isArray(raw)) {
        parsedItems = raw.filter(
          (x): x is Record<string, unknown> =>
            Boolean(x) && typeof x === "object" && !Array.isArray(x)
        );
      }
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

    const vatRate = Math.max(0, parseFiniteNumber(company?.defaultVatRate, 7));
    const projectVatRate = 7;
    // Always compute VAT-exclusive base first so LUMP_SUM never double-applies VAT
    const baseSellingExVat = round2(
      Math.max(
        0,
        project.sellingSubtotal > 0
          ? project.sellingSubtotal
          : project.grandTotal > 0
          ? project.vatEnabled
            ? project.grandTotal / (1 + projectVatRate / 100)
            : project.grandTotal
          : 0
      )
    );
    const totalSelling =
      vatMode === "INCLUDE_VAT"
        ? project.vatEnabled &&
          project.grandTotal > 0 &&
          Math.abs(vatRate - projectVatRate) < 0.001 &&
          Math.abs(
            round2(baseSellingExVat * (1 + projectVatRate / 100)) - round2(project.grandTotal)
          ) <= 0.02
          ? round2(project.grandTotal)
          : round2(baseSellingExVat * (1 + vatRate / 100))
        : baseSellingExVat;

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
          unitPrice: totalSelling,
          discount: 0,
        },
      ];
    } else {
      const customPatternImageMap = new Map<string, string>();
      const rawPatOverrides = await prisma.erpFormulaOverride.findMany({
        where: { patternId: { startsWith: "__pat_img__:" }, deletedAt: null },
        select: { patternId: true, formulaJson: true },
      });
      for (const row of rawPatOverrides) {
        const innerPid = row.patternId.slice("__pat_img__:".length).trim();
        if (!innerPid) continue;
        try {
          const parsed = JSON.parse(row.formulaJson) as Record<string, unknown>;
          const safeUrl = normalizeWebImageUrl(
            typeof parsed.imageUrl === "string" ? parsed.imageUrl : ""
          );
          if (safeUrl) {
            customPatternImageMap.set(innerPid, safeUrl);
          }
        } catch {
          // ignore malformed JSON
        }
      }

      const prepared = parsedItems.map((item, idx) => {
        const refCode = String(item.refCode ?? item.ref_code ?? `W${idx + 1}`);
        const brandTitle = String(item.brandTitle ?? item.brand_title ?? "");
        const systemTitle = String(item.systemTitle ?? item.system_title ?? "");
        const patternTitle = String(item.patternTitle ?? item.pattern_title ?? "งานอลูมิเนียม");
        const patternId = String(item.patternId ?? item.pattern_id ?? "");
        const location = String(item.installLocation ?? item.install_location ?? "").trim();
        const sizeRows = Array.isArray(item.sizeRows)
          ? (item.sizeRows as unknown[]).filter(
              (r): r is Record<string, unknown> =>
                Boolean(r) && typeof r === "object" && !Array.isArray(r)
            )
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
          customPatternImageMap.get(patternId) ||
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
    const whtRate = nonFinancialTarget
      ? 0
      : round2(Math.min(15, Math.max(0, parseFiniteNumber(body.whtRate, fallbackWhtRate))));
    const effectiveVatRate = nonFinancialTarget ? 0 : vatRate;
    const effectiveLines = nonFinancialTarget
      ? docLines.map((l) => ({ ...l, unitPrice: 0, discount: 0 }))
      : docLines;

    const calc = calculateDocumentTotals({
      items: effectiveLines,
      vatMode,
      vatRate: effectiveVatRate,
      discountType: "AMOUNT",
      discountValue: 0,
      whtEnabled,
      whtRate,
    });

    const warrantyYears = Math.max(
      1,
      Math.min(20, Math.round(parseFiniteNumber(body.warrantyYears, DEFAULT_WR_YEARS)))
    );

    const created = await prisma.$transaction(async (tx) => {
      const docNumber = await nextDocNumber(targetType, issueDate, tx);

      const doc = await tx.erpDocument.create({
        data: {
          docType: targetType,
          docNumber,
          status: targetType === "WR" ? "COMPLETED" : "PENDING",
          issueDate,
          dueDate:
            targetType === "WR" ? addYearsIsoDate(issueDate, warrantyYears) : "",
          projectId: project.id,
          contactId: contact?.id ?? null,
          customerName: project.customerName.trim() || contact?.name || "ลูกค้าทั่วไป",
          customerTaxId: contact?.taxId || "",
          customerBranch: contact?.branchName || "สำนักงานใหญ่",
          customerAddress: project.customerAddress.trim() || contact?.address || "",
          customerPhone: project.customerPhone.trim() || contact?.phone || "",
          projectName: project.name,
          installmentLabel:
            targetType === "HO"
              ? DEFAULT_HO_LABEL
              : targetType === "WR"
              ? `รับประกันผลงาน ${warrantyYears} ปี`
              : "",
          vatMode,
          vatRate: effectiveVatRate,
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
          bahtText: nonFinancialTarget ? "" : calc.bahtText,
          showStamp,
          notes:
            targetType === "HO"
              ? DEFAULT_HO_NOTES
              : targetType === "WR"
              ? DEFAULT_WR_NOTES
              : resolveDefaultDocNote(company?.defaultDocNote),
          paymentTerms:
            targetType === "HO"
              ? DEFAULT_HO_TERMS
              : targetType === "WR"
              ? DEFAULT_WR_TERMS
              : resolveDefaultPayTerms(company?.defaultPayTerms),
          createdById: auth.user.id,
          items: {
            create: effectiveLines.map((l, idx) => ({
              sortOrder: idx,
              itemCode: l.itemCode,
              description: l.description,
              subText: l.subText,
              imageUrl: l.imageUrl,
              quantity: l.quantity,
              unit: l.unit,
              unitPrice: l.unitPrice,
              discount: l.discount,
              lineTotal: nonFinancialTarget ? 0 : calc.itemTotals[idx] ?? 0,
            })),
          },
        },
        include: { items: true },
      });

      if (targetType === "QT") {
        await tx.erpSyncProject.update({
          where: { id: project.id },
          data: { status: "QUOTED" },
        });
      }

      return doc;
    });

    await logAudit(
      auth.user.id,
      targetType === "HO"
        ? "CONVERT_PROJECT_TO_HO"
        : targetType === "WR"
        ? "CONVERT_PROJECT_TO_WR"
        : "CONVERT_PROJECT_TO_QT",
      "DOCUMENT",
      created.id,
      {
        projectId: project.id,
        docType: targetType,
        docNumber: created.docNumber,
        whtEnabled,
        whtRate,
      }
    );

    return NextResponse.json({ document: created }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "เลขที่ใบเสนอราคาซ้ำกับที่มีอยู่ในระบบ กรุณาลองใหม่อีกครั้ง",
      p2025: "ไม่พบโปรเจกต์นี้",
    });
    if (mapped) return mapped;
    console.error("[api/erp/projects/[id]/convert-to-qt] error:", err);
    return NextResponse.json({ error: "แปลงโปรเจกต์เป็นใบเสนอราคาไม่สำเร็จ" }, { status: 500 });
  }
}
