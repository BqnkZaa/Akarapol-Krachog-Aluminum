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
import {
  calculateDocumentTotals,
  calculateInstallmentSplit,
  InstallmentPlanItem,
  round2,
} from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import { nextDocNumber } from "@/lib/erp-sequence";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";

const VALID_TARGETS = ["BL", "TIV", "RC", "CN", "DN"] as const;

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;

  try {
    const source = await prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      include: { items: { orderBy: { sortOrder: "asc" } }, payments: true },
    });
    if (!source) {
      return NextResponse.json({ error: "ไม่พบเอกสารต้นทาง" }, { status: 404 });
    }
    if (source.status === "CANCELLED") {
      return NextResponse.json(
        { error: "ไม่สามารถแปลงเอกสารที่ถูกยกเลิกแล้วได้" },
        { status: 400 }
      );
    }

    const body = await request.json();
    const targetType = VALID_TARGETS.includes(body.targetType) ? body.targetType : "BL";
    const issueDate = String(body.issueDate ?? new Date().toISOString().slice(0, 10));
    const rootQtId = source.rootQtId || (source.docType === "QT" ? source.id : source.parentDocId || source.id);

    // Mode A: Multi-installment / deposit splitting (e.g. 50% deposit, 30% progress, 20% final)
    if (Array.isArray(body.installments) && body.installments.length > 1) {
      const plans: InstallmentPlanItem[] = body.installments.map((p: Record<string, unknown>, i: number) => ({
        label: String(p.label ?? `งวดที่ ${i + 1}`),
        percent: Number(p.percent) || 0,
      }));

      const baseTotalForSplit =
        source.vatMode === "INCLUDE_VAT" ? source.grandTotal : source.priceBeforeVat;
      const computed = calculateInstallmentSplit(baseTotalForSplit, plans);

      const createdDocs = [];
      for (const inst of computed) {
        const docNumber = await nextDocNumber(targetType, issueDate);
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

        const doc = await prisma.erpDocument.create({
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

      await prisma.erpDocument.update({
        where: { id: source.id },
        data: { status: "PARTIAL" },
      });

      await logAudit(auth.user.id, "SPLIT_INSTALLMENTS", "DOCUMENT", source.id, {
        targetType,
        count: createdDocs.length,
        numbers: createdDocs.map((d) => d.docNumber),
      });

      return NextResponse.json({ documents: createdDocs }, { status: 201 });
    }

    // Mode B: Single 1-to-1 document conversion (full carry-over)
    const docNumber = await nextDocNumber(targetType, issueDate);
    const created = await prisma.erpDocument.create({
      data: {
        docType: targetType,
        docNumber,
        status: targetType === "RC" ? "COMPLETED" : "PENDING",
        issueDate,
        dueDate: source.dueDate,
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
        installmentNo: source.installmentNo,
        installmentTotal: source.installmentTotal,
        installmentLabel: source.installmentLabel,
        installmentPercent: source.installmentPercent,
        vatMode: source.vatMode,
        vatRate: source.vatRate,
        discountType: source.discountType,
        discountValue: source.discountValue,
        discountAmount: source.discountAmount,
        subtotal: source.subtotal,
        afterDiscount: source.afterDiscount,
        priceBeforeVat: source.priceBeforeVat,
        vatAmount: source.vatAmount,
        grandTotal: source.grandTotal,
        whtEnabled: source.whtEnabled,
        whtRate: source.whtRate,
        whtAmount: source.whtAmount,
        netPayable: source.netPayable,
        paidAmount: targetType === "RC" ? source.grandTotal : 0,
        bahtText: source.bahtText,
        showStamp: source.showStamp,
        notes: source.notes,
        paymentTerms: source.paymentTerms,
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
            unitPrice: it.unitPrice,
            discount: it.discount,
            lineTotal: it.lineTotal,
          })),
        },
      },
      include: { items: true },
    });

    if (source.docType === "QT" || source.docType === "BL" || targetType === "RC") {
      let nextSourcePaid = source.paidAmount;
      if (targetType === "RC") {
        // Record an ErpDocumentPayment row for any unpaid balance so future payment edits stay consistent
        const alreadyPaid = round2(source.payments.reduce((acc, p) => acc + p.amount, 0));
        const remaining = round2(source.grandTotal - alreadyPaid);
        if (remaining > 0.01) {
          const whtForThisPayment =
            alreadyPaid <= 0.01 && source.whtEnabled ? source.whtAmount : 0;
          await prisma.erpDocumentPayment.create({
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

      await prisma.erpDocument.update({
        where: { id: source.id },
        data: {
          status: "COMPLETED",
          ...(targetType === "RC" ? { paidAmount: nextSourcePaid } : {}),
        },
      });

      if (source.docType !== "QT") {
        await syncParentQtStatus(source);
      }
    }

    await logAudit(auth.user.id, "CONVERT_DOCUMENT", "DOCUMENT", created.id, {
      from: source.docNumber,
      to: docNumber,
    });

    return NextResponse.json({ document: created, documents: [created] }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/documents/[id]/convert] error:", err);
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "แปลงเอกสารไม่สำเร็จ" },
      { status: 400 }
    );
  }
}
