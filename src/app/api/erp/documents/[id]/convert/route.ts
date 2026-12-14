/**
 * src/app/api/erp/documents/[id]/convert/route.ts
 * Converts a document to the next stage in the Thai sales document chain:
 *   QT -> BL / TIV / RC (full amount OR multi-installment / deposit split!)
 *   BL -> TIV / RC
 *   TIV -> RC / CN / DN
 */

import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import {
  calculateDocumentTotals,
  calculateInstallmentSplit,
  InstallmentPlanItem,
  parseFiniteNumber,
  round2,
} from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { nextDocNumber } from "@/lib/erp-sequence";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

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

const VALID_TARGETS = ["BL", "TIV", "RC", "CN", "DN", "HO", "WR"] as const;
type ConvertTarget = (typeof VALID_TARGETS)[number];

export async function POST(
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
    let targetType: ConvertTarget = "BL";
    if (body.targetType !== undefined && body.targetType !== null && body.targetType !== "") {
      if (
        typeof body.targetType !== "string" ||
        !(VALID_TARGETS as readonly string[]).includes(body.targetType)
      ) {
        return NextResponse.json(
          { error: "ประเภทเอกสารปลายทางไม่ถูกต้อง (รองรับ BL, TIV, RC, CN, DN, HO, WR)" },
          { status: 400 }
        );
      }
      targetType = body.targetType as ConvertTarget;
    }

    const rawIssueDate = typeof body.issueDate === "string" ? body.issueDate.trim() : "";
    const issueDate = rawIssueDate || todayBangkokIso();
    const isInstallmentSplit =
      body.mode === "SPLIT" ||
      (Array.isArray(body.installments) && body.installments.length > 0);

    if (isInstallmentSplit) {
      if (!Array.isArray(body.installments) || body.installments.length === 0) {
        return NextResponse.json(
          { error: "กรุณาระบุรายการแบ่งงวดอย่างน้อย 1 งวด" },
          { status: 400 }
        );
      }
      if (targetType !== "BL" && targetType !== "TIV") {
        return NextResponse.json(
          { error: "การแบ่งจ่ายหลายงวดรองรับเฉพาะใบวางบิล (BL) หรือใบกำกับภาษี (TIV) เท่านั้น" },
          { status: 400 }
        );
      }
      const rawInstList = body.installments as unknown[];
      const plans: InstallmentPlanItem[] = [];
      for (let i = 0; i < rawInstList.length; i++) {
        const entry = rawInstList[i];
        if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
          return NextResponse.json(
            { error: "รูปแบบรายการแบ่งงวดไม่ถูกต้อง" },
            { status: 400 }
          );
        }
        const rec = entry as Record<string, unknown>;
        plans.push({
          label: String(rec.label ?? `งวดที่ ${i + 1}`),
          percent: parseFiniteNumber(rec.percent, 0),
        });
      }

      const txResult = await prisma.$transaction(
        async (tx) => {
          const locked = await tx.$queryRaw<Array<{ id: string }>>`
            SELECT id FROM "erp_documents" WHERE id = ${id} AND "deletedAt" IS NULL FOR UPDATE
          `;
          if (locked.length === 0) {
            throw new ApiHttpError(404, "ไม่พบเอกสารต้นทาง");
          }

          const source = await tx.erpDocument.findFirst({
            where: { id, deletedAt: null },
            include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
          });
          if (!source) {
            throw new ApiHttpError(404, "ไม่พบเอกสารต้นทาง");
          }
          if (source.status === "CANCELLED") {
            throw new ApiHttpError(400, "ไม่สามารถแปลงเอกสารที่ถูกยกเลิกแล้วได้");
          }
          if (source.docType !== "QT") {
            throw new ApiHttpError(400, "การแบ่งจ่ายหลายงวดรองรับเฉพาะใบเสนอราคา (QT) เท่านั้น");
          }
          if (source.status === "COMPLETED") {
            throw new ApiHttpError(409, "ใบเสนอราคานี้ปิดรายการแล้ว ไม่สามารถแบ่งงวดซ้ำได้");
          }
          const existingSplitChildren = await tx.erpDocument.findFirst({
            where: {
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: { in: ["BL", "TIV", "RC"] },
              OR: [{ parentDocId: source.id }, { rootQtId: source.id }],
            },
            select: { id: true, docNumber: true },
          });
          if (existingSplitChildren) {
            throw new ApiHttpError(
              409,
              `ใบเสนอราคานี้มีเอกสารปลายทางที่ใช้งานอยู่แล้ว (${existingSplitChildren.docNumber}) กรุณายกเลิกฉบับเดิมก่อนแบ่งงวดใหม่`
            );
          }
          const existingSplitPaid = round2(
            Math.max(
              source.paidAmount,
              source.payments.reduce((acc, p) => acc + p.amount, 0)
            )
          );
          if (source.payments.length > 0 || existingSplitPaid > 0.01) {
            throw new ApiHttpError(
              409,
              `ใบเสนอราคานี้มีการรับชำระเงินแล้ว (${existingSplitPaid.toFixed(2)} บาท) ไม่สามารถแบ่งงวดใหม่ได้ กรุณาลบรายการรับชำระเดิมก่อนหรือออกใบเสร็จรับเงิน (RC) แทน`
            );
          }

        const rootQtId =
          source.rootQtId || (source.docType === "QT" ? source.id : source.parentDocId || source.id);

        const baseTotalForSplit =
          source.vatMode === "INCLUDE_VAT" ? source.grandTotal : source.priceBeforeVat;

        let computed;
        try {
          computed = calculateInstallmentSplit(baseTotalForSplit, plans);
        } catch (splitErr) {
          throw new ApiHttpError(
            400,
            splitErr instanceof Error ? splitErr.message : "สัดส่วนเปอร์เซ็นต์การแบ่งงวดไม่ถูกต้อง"
          );
        }

        const createdDocs = [];
        for (const inst of computed) {
          const docNumber = await nextDocNumber(targetType, issueDate, tx);
          const lineDesc = `${inst.label} (${inst.percent}%) — อ้างอิง ${source.docNumber}${
            source.projectName ? ` : ${source.projectName}` : ""
          }`;
          const calc = calculateDocumentTotals({
            items: [{ quantity: 1, unitPrice: inst.baseAmount, discount: 0 }],
            vatMode: source.vatMode,
            vatRate: source.vatRate,
            discountType: "AMOUNT",
            discountValue: 0,
            whtEnabled: source.whtEnabled,
            whtRate: source.whtRate,
          });

          const doc = await tx.erpDocument.create({
            data: {
              docType: targetType,
              docNumber,
              status: "PENDING",
              issueDate,
              dueDate: "",
              referenceNo: source.docNumber,
              parentDocId: source.id,
              rootQtId,
              projectId: source.projectId,
              contactId: source.contactId,
              customerName: source.customerName,
              customerTaxId: source.customerTaxId,
              customerBranch: source.customerBranch,
              customerAddress: source.customerAddress,
              customerPhone: source.customerPhone,
              projectName: source.projectName,
              installmentNo: inst.installmentNo,
              installmentTotal: inst.installmentTotal,
              installmentLabel: inst.label,
              installmentPercent: inst.percent,
              vatMode: source.vatMode,
              vatRate: source.vatRate,
              discountType: "AMOUNT",
              discountValue: 0,
              discountAmount: calc.discountAmount,
              subtotal: calc.subtotal,
              afterDiscount: calc.afterDiscount,
              priceBeforeVat: calc.priceBeforeVat,
              vatAmount: calc.vatAmount,
              grandTotal: calc.grandTotal,
              whtEnabled: source.whtEnabled,
              whtRate: source.whtRate,
              whtAmount: calc.whtAmount,
              netPayable: calc.netPayable,
              paidAmount: 0,
              bahtText: calc.bahtText,
              showStamp: source.showStamp,
              notes: source.notes,
              paymentTerms: source.paymentTerms,
              createdById: auth.user.id,
              items: {
                create: [
                  {
                    sortOrder: 0,
                    itemCode: `INST-${inst.installmentNo}/${inst.installmentTotal}`,
                    description: lineDesc,
                    subText: `ยอดเต็มตามเอกสาร ${source.docNumber}`,
                    quantity: 1,
                    unit: "งวด",
                    unitPrice: inst.baseAmount,
                    discount: 0,
                    lineTotal: calc.itemTotals[0] ?? inst.baseAmount,
                  },
                ],
              },
            },
            include: { items: true },
          });
          createdDocs.push(doc);
        }

        await tx.erpDocument.update({
          where: { id: source.id },
          data: { status: "PARTIAL" },
        });

        if (source.docType !== "QT") {
          await syncParentQtStatus(source, tx);
        }

        return { sourceId: source.id, createdDocs };
      },
      { maxWait: 10000, timeout: 15000 }
      );

      await logAudit(auth.user.id, "SPLIT_INSTALLMENTS", "DOCUMENT", txResult.sourceId, {
        targetType,
        count: txResult.createdDocs.length,
        numbers: txResult.createdDocs.map((d) => d.docNumber),
      });

      return NextResponse.json({ documents: txResult.createdDocs }, { status: 201 });
    }

    // Mode B: Single 1-to-1 document conversion (atomic transaction)
    const txResult = await prisma.$transaction(async (tx) => {
      const locked = await tx.$queryRaw<Array<{ id: string }>>`
        SELECT id FROM "erp_documents" WHERE id = ${id} AND "deletedAt" IS NULL FOR UPDATE
      `;
      if (locked.length === 0) {
        throw new ApiHttpError(404, "ไม่พบเอกสารต้นทาง");
      }

      const source = await tx.erpDocument.findFirst({
        where: { id, deletedAt: null },
        include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
      });
      if (!source) {
        throw new ApiHttpError(404, "ไม่พบเอกสารต้นทาง");
      }
      if (source.status === "CANCELLED") {
        throw new ApiHttpError(400, "ไม่สามารถแปลงเอกสารที่ถูกยกเลิกแล้วได้");
      }

      const ALLOWED_CONVERT_TARGETS: Record<string, ReadonlySet<string>> = {
        QT: new Set(["BL", "TIV", "RC", "HO", "WR"]),
        BL: new Set(["TIV", "RC", "HO", "WR"]),
        INV: new Set(["TIV", "RC", "HO", "WR"]),
        TIV: new Set(["RC", "CN", "DN", "HO", "WR"]),
        RC: new Set(["HO", "WR"]),
        HO: new Set(["WR"]),
      };
      const allowedTargets = ALLOWED_CONVERT_TARGETS[source.docType];
      if (!allowedTargets || !allowedTargets.has(targetType)) {
        throw new ApiHttpError(
          400,
          `ไม่สามารถแปลงเอกสารประเภท ${source.docType} เป็น ${targetType} ได้`
        );
      }

      if (targetType === "BL" || targetType === "TIV" || targetType === "RC") {
        const activeChildren = await tx.erpDocument.findMany({
          where: {
            deletedAt: null,
            status: { not: "CANCELLED" },
            ...(source.docType === "QT"
              ? { OR: [{ parentDocId: source.id }, { rootQtId: source.id }] }
              : { parentDocId: source.id }),
            docType: { in: ["BL", "TIV", "RC"] },
          },
          select: { id: true, docType: true, docNumber: true },
        });
        if (targetType === "RC") {
          const existingRc = activeChildren.find((c) => c.docType === "RC");
          if (existingRc) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้มีใบเสร็จรับเงินที่ใช้งานอยู่แล้ว (${existingRc.docNumber})`
            );
          }
          if (source.docType === "QT" || source.docType === "BL" || source.docType === "INV") {
            const existingStep = activeChildren.find(
              (c) => c.docType === "TIV" || c.docType === "BL"
            );
            if (existingStep) {
              throw new ApiHttpError(
                409,
                `เอกสารนี้ถูกแปลงเป็น ${existingStep.docNumber} แล้ว กรุณาออกใบเสร็จรับเงินจากเอกสารล่าสุด`
              );
            }
          }
        } else {
          if (source.status === "COMPLETED") {
            throw new ApiHttpError(409, "เอกสารต้นทางปิดรายการแล้ว ไม่สามารถแปลงซ้ำได้");
          }
          if (activeChildren.length > 0) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้มีเอกสารปลายทางที่ใช้งานอยู่แล้ว (${activeChildren[0].docNumber}) กรุณายกเลิกฉบับเดิมก่อนแปลงใหม่`
            );
          }
          if (
            (source.docType === "QT" ||
              source.docType === "BL" ||
              source.docType === "INV") &&
            (targetType === "BL" || targetType === "TIV")
          ) {
            const existingPaid = round2(
              Math.max(
                source.paidAmount,
                source.payments.reduce((acc, p) => acc + p.amount, 0)
              )
            );
            if (source.payments.length > 0 || existingPaid > 0.01) {
              throw new ApiHttpError(
                409,
                `เอกสารนี้มีการรับชำระเงินแล้ว (${existingPaid.toFixed(2)} บาท) ไม่สามารถแปลงเป็น ${targetType} ได้ กรุณาลบรายการรับชำระเดิมก่อนหรือออกใบเสร็จรับเงิน (RC) แทน`
              );
            }
          }
        }
      }

      const rootQtId =
        source.rootQtId || (source.docType === "QT" ? source.id : source.parentDocId || source.id);

      const nonFinancialTarget = isNonFinancialDocType(targetType);
      const docNumber = await nextDocNumber(targetType, issueDate, tx);
      const customWarrantyYears =
        targetType === "WR"
          ? Math.max(1, Math.min(20, Math.round(parseFiniteNumber(body.warrantyYears, DEFAULT_WR_YEARS))))
          : DEFAULT_WR_YEARS;
      const resolvedDueDate =
        targetType === "WR"
          ? typeof body.dueDate === "string" && body.dueDate.trim()
            ? body.dueDate.trim()
            : addYearsIsoDate(issueDate, customWarrantyYears)
          : targetType === "HO"
          ? ""
          : source.dueDate;
      const resolvedInstallmentLabel =
        targetType === "HO"
          ? DEFAULT_HO_LABEL
          : targetType === "WR"
          ? `รับประกันผลงาน ${customWarrantyYears} ปี`
          : source.installmentLabel;
      const resolvedNotes =
        targetType === "HO"
          ? DEFAULT_HO_NOTES
          : targetType === "WR"
          ? DEFAULT_WR_NOTES
          : source.notes;
      const resolvedPaymentTerms =
        targetType === "HO"
          ? DEFAULT_HO_TERMS
          : targetType === "WR"
          ? DEFAULT_WR_TERMS
          : source.paymentTerms;
      const created = await tx.erpDocument.create({
        data: {
          docType: targetType,
          docNumber,
          status: targetType === "RC" || targetType === "WR" ? "COMPLETED" : "PENDING",
          issueDate,
          dueDate: resolvedDueDate,
          referenceNo: source.docNumber,
          parentDocId: source.id,
          rootQtId,
          projectId: source.projectId,
          contactId: source.contactId,
          customerName: source.customerName,
          customerTaxId: source.customerTaxId,
          customerBranch: source.customerBranch,
          customerAddress: source.customerAddress,
          customerPhone: source.customerPhone,
          projectName: source.projectName,
          installmentNo: nonFinancialTarget ? null : source.installmentNo,
          installmentTotal: nonFinancialTarget ? null : source.installmentTotal,
          installmentLabel: resolvedInstallmentLabel,
          installmentPercent: nonFinancialTarget ? null : source.installmentPercent,
          vatMode: nonFinancialTarget ? "NO_VAT" : source.vatMode,
          vatRate: nonFinancialTarget ? 0 : source.vatRate,
          discountType: nonFinancialTarget ? "AMOUNT" : source.discountType,
          discountValue: nonFinancialTarget ? 0 : source.discountValue,
          discountAmount: nonFinancialTarget ? 0 : source.discountAmount,
          subtotal: nonFinancialTarget ? 0 : source.subtotal,
          afterDiscount: nonFinancialTarget ? 0 : source.afterDiscount,
          priceBeforeVat: nonFinancialTarget ? 0 : source.priceBeforeVat,
          vatAmount: nonFinancialTarget ? 0 : source.vatAmount,
          grandTotal: nonFinancialTarget ? 0 : source.grandTotal,
          whtEnabled: nonFinancialTarget ? false : source.whtEnabled,
          whtRate: nonFinancialTarget ? 0 : source.whtRate,
          whtAmount: nonFinancialTarget ? 0 : source.whtAmount,
          netPayable: nonFinancialTarget ? 0 : source.netPayable,
          paidAmount: targetType === "RC" ? source.grandTotal : 0,
          bahtText: nonFinancialTarget ? "" : source.bahtText,
          showStamp: source.showStamp,
          notes: resolvedNotes,
          paymentTerms: resolvedPaymentTerms,
          createdById: auth.user.id,
          items: {
            create: source.items.map((it, idx) => ({
              sortOrder: idx,
              itemCode: it.itemCode,
              description: it.description,
              subText: it.subText,
              imageUrl: normalizeWebImageUrl(it.imageUrl),
              quantity: it.quantity,
              unit: it.unit,
              unitPrice: nonFinancialTarget ? 0 : it.unitPrice,
              discount: nonFinancialTarget ? 0 : it.discount,
              lineTotal: nonFinancialTarget ? 0 : it.lineTotal,
            })),
          },
        },
        include: { items: true },
      });

      // Never close/alter source billing document when issuing CN, DN, HO (Handover), or WR (Warranty)
      const shouldUpdateSource =
        targetType !== "CN" &&
        targetType !== "DN" &&
        !nonFinancialTarget &&
        (source.docType === "QT" ||
          source.docType === "BL" ||
          source.docType === "INV" ||
          targetType === "RC");

      if (shouldUpdateSource) {
        let nextSourcePaid = source.paidAmount;
        if (targetType === "RC") {
          const alreadyPaid = round2(source.payments.reduce((acc, p) => acc + p.amount, 0));
          const remaining = round2(source.grandTotal - alreadyPaid);
          if (remaining > 0.01) {
            const whtForThisPayment =
              alreadyPaid <= 0.01 && source.whtEnabled ? source.whtAmount : 0;
            await tx.erpDocumentPayment.create({
              data: {
                documentId: source.id,
                paymentDate: issueDate,
                amount: remaining,
                whtDeducted: whtForThisPayment,
                netReceived: round2(Math.max(0, remaining - whtForThisPayment)),
                paymentMethod: "TRANSFER",
                referenceNo: docNumber,
                note: `รับชำระอัตโนมัติจากการออกใบเสร็จรับเงิน ${docNumber}`,
                createdById: auth.user.id,
              },
            });
            nextSourcePaid = round2(alreadyPaid + remaining);
          } else {
            nextSourcePaid = Math.max(alreadyPaid, source.grandTotal);
          }
        }

        // Keep QT/BL/INV in PARTIAL until its child BL/TIV completes (matching syncParentQtStatus & Mode A split)
        const nextSourceStatus =
          (source.docType === "QT" || source.docType === "BL" || source.docType === "INV") &&
          targetType !== "RC"
            ? "PARTIAL"
            : "COMPLETED";

        await tx.erpDocument.update({
          where: { id: source.id },
          data: {
            status: nextSourceStatus,
            ...(targetType === "RC" ? { paidAmount: nextSourcePaid } : {}),
          },
        });

        if (source.docType !== "QT") {
          await syncParentQtStatus(source, tx);
        }
      }

      return { sourceDocNumber: source.docNumber, created };
    },
    { maxWait: 10000, timeout: 15000 }
    );

    await logAudit(auth.user.id, "CONVERT_DOCUMENT", "DOCUMENT", txResult.created.id, {
      from: txResult.sourceDocNumber,
      to: txResult.created.docNumber,
    });

    return NextResponse.json(
      { document: txResult.created, documents: [txResult.created] },
      { status: 201 }
    );
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "เลขที่เอกสารปลายทางซ้ำกับที่มีอยู่ในระบบ กรุณาลองใหม่อีกครั้ง",
      p2025: "ไม่พบเอกสารต้นทาง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/documents/[id]/convert] error:", err);
    return NextResponse.json({ error: "แปลงเอกสารไม่สำเร็จ" }, { status: 500 });
  }
}
