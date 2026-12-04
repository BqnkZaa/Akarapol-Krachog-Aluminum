/**
 * src/app/api/sync/bundle/route.ts
 * Atomic offline-first delta pull + batch outbox push endpoint for Android APK <-> Cloud DB.
 * Enforces RBAC (OWNER / OFFICE / STAFF) and Last-Write-Wins (updatedAt UTC) with soft-delete tombstones.
 */

import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { calculateDocumentTotals, calculateExpenseTotals, round2, thaiBahtText } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

function parseIsoOrNull(val: unknown): Date | null {
  if (!val || typeof val !== "string") return null;
  const d = new Date(val);
  return Number.isNaN(d.getTime()) ? null : d;
}

function isIncomingNewer(incomingIso: unknown, existingUpdatedAt: Date | null): boolean {
  if (!existingUpdatedAt) return true;
  const incoming = parseIsoOrNull(incomingIso);
  if (!incoming) return true;
  // Allow 1s clock skew favor incoming mutation on tie
  return incoming.getTime() >= existingUpdatedAt.getTime() - 1000;
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const user = auth.user;
  const canOffice = user.role === "OWNER" || user.role === "OFFICE";
  const canPayroll = user.role === "OWNER" || (user.role === "OFFICE" && user.canViewPayroll);

  try {
    const body = await request.json().catch(() => ({}));
    const sinceDate = parseIsoOrNull(body.since);
    const mutations = body.mutations ?? {};
    const appliedCounts: Record<string, number> = {
      projects: 0,
      formulaOverrides: 0,
      customSystems: 0,
      priceOverrides: 0,
      contacts: 0,
      documents: 0,
      employees: 0,
      payrollRuns: 0,
      expenses: 0,
      whtCerts: 0,
    };

    // 1. Projects (all roles can push field measurements)
    if (Array.isArray(mutations.projects)) {
      for (const p of mutations.projects) {
        const id = String(p.id ?? "").trim();
        if (!id) continue;
        const existing = await prisma.erpSyncProject.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(p.updatedAt, existing?.updatedAt ?? null)) continue;

        const data = {
          localDeviceId: p.localDeviceId ? String(p.localDeviceId) : null,
          name: String(p.name ?? "โปรเจกต์หน้างาน"),
          note: String(p.note ?? ""),
          customerName: String(p.customerName ?? ""),
          customerPhone: String(p.customerPhone ?? ""),
          customerAddress: String(p.customerAddress ?? ""),
          customerContactId: p.customerContactId ? String(p.customerContactId) : null,
          status: String(p.status ?? "DRAFT"),
          itemsJson: typeof p.itemsJson === "string" ? p.itemsJson : JSON.stringify(p.itemsJson ?? []),
          pricingConfigJson: typeof p.pricingConfigJson === "string" ? p.pricingConfigJson : JSON.stringify(p.pricingConfigJson ?? {}),
          costSummaryJson: typeof p.costSummaryJson === "string" ? p.costSummaryJson : JSON.stringify(p.costSummaryJson ?? {}),
          materialCost: Number(p.materialCost) || 0,
          glassCost: Number(p.glassCost) || 0,
          hardwareCost: Number(p.hardwareCost) || 0,
          laborCost: Number(p.laborCost) || 0,
          profitPercent: Number.isFinite(Number(p.profitPercent)) ? Number(p.profitPercent) : 25,
          sellingSubtotal: Number(p.sellingSubtotal) || 0,
          vatEnabled: p.vatEnabled !== false,
          grandTotal: Number(p.grandTotal) || 0,
          createdById: user.id,
          deletedAt: parseIsoOrNull(p.deletedAt),
        };

        await prisma.erpSyncProject.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.projects++;
      }
    }

    // 2. Formula Overrides / Custom Systems / Price Overrides (OWNER & OFFICE push)
    if (canOffice && Array.isArray(mutations.formulaOverrides)) {
      for (const f of mutations.formulaOverrides) {
        const patternId = String(f.patternId ?? "").trim();
        if (!patternId) continue;
        const existing = await prisma.erpFormulaOverride.findUnique({ where: { patternId }, select: { updatedAt: true } });
        if (!isIncomingNewer(f.updatedAt, existing?.updatedAt ?? null)) continue;

        await prisma.erpFormulaOverride.upsert({
          where: { patternId },
          create: {
            patternId,
            formulaJson: typeof f.formulaJson === "string" ? f.formulaJson : JSON.stringify(f.formulaJson ?? {}),
            updatedById: user.id,
            deletedAt: parseIsoOrNull(f.deletedAt),
          },
          update: {
            formulaJson: typeof f.formulaJson === "string" ? f.formulaJson : JSON.stringify(f.formulaJson ?? {}),
            updatedById: user.id,
            deletedAt: parseIsoOrNull(f.deletedAt),
          },
        });
        appliedCounts.formulaOverrides++;
      }
    }

    if (canOffice && Array.isArray(mutations.customSystems)) {
      for (const s of mutations.customSystems) {
        const id = String(s.id ?? "").trim();
        if (!id) continue;
        const existing = await prisma.erpCustomSystem.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(s.updatedAt, existing?.updatedAt ?? null)) continue;

        const data = {
          categoryId: String(s.categoryId ?? "custom"),
          brandId: String(s.brandId ?? "custom"),
          brandTitle: String(s.brandTitle ?? "Custom"),
          priceBrandKey: String(s.priceBrandKey ?? "CUSTOM"),
          brandLogoPath: s.brandLogoPath ? String(s.brandLogoPath) : null,
          systemTitle: String(s.systemTitle ?? "ระบบกำหนดเอง"),
          patternTitle: String(s.patternTitle ?? "รูปแบบกำหนดเอง"),
          patternSubtitle: String(s.patternSubtitle ?? ""),
          patternImagePath: s.patternImagePath ? String(s.patternImagePath) : null,
          tableMode: String(s.tableMode ?? "standardMultiRow"),
          auxType: String(s.auxType ?? "none"),
          auxLabel: s.auxLabel ? String(s.auxLabel) : null,
          formulaJson: typeof s.formulaJson === "string" ? s.formulaJson : JSON.stringify(s.formulaJson ?? {}),
          profileImagesJson: typeof s.profileImagesJson === "string" ? s.profileImagesJson : "{}",
          enabled: s.enabled !== false,
          updatedById: user.id,
          deletedAt: parseIsoOrNull(s.deletedAt),
        };
        await prisma.erpCustomSystem.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.customSystems++;
      }
    }

    if (canOffice && Array.isArray(mutations.priceOverrides)) {
      for (const p of mutations.priceOverrides) {
        const key = String(p.key ?? "").trim();
        if (!key) continue;
        const existing = await prisma.erpPriceOverride.findUnique({ where: { key }, select: { updatedAt: true } });
        if (!isIncomingNewer(p.updatedAt, existing?.updatedAt ?? null)) continue;

        await prisma.erpPriceOverride.upsert({
          where: { key },
          create: {
            key,
            kind: String(p.kind ?? "PROFILE"),
            payloadJson: typeof p.payloadJson === "string" ? p.payloadJson : JSON.stringify(p.payloadJson ?? {}),
            updatedById: user.id,
            deletedAt: parseIsoOrNull(p.deletedAt),
          },
          update: {
            kind: String(p.kind ?? "PROFILE"),
            payloadJson: typeof p.payloadJson === "string" ? p.payloadJson : JSON.stringify(p.payloadJson ?? {}),
            updatedById: user.id,
            deletedAt: parseIsoOrNull(p.deletedAt),
          },
        });
        appliedCounts.priceOverrides++;
      }
    }

    // 3. Contacts (OWNER & OFFICE)
    if (canOffice && Array.isArray(mutations.contacts)) {
      for (const c of mutations.contacts) {
        const id = String(c.id ?? "").trim();
        if (!id) continue;
        const existing = await prisma.erpContact.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(c.updatedAt, existing?.updatedAt ?? null)) continue;

        const data = {
          contactType: String(c.contactType ?? "CUSTOMER"),
          code: String(c.code ?? ""),
          name: String(c.name ?? ""),
          branchName: String(c.branchName ?? "สำนักงานใหญ่"),
          taxId: String(c.taxId ?? ""),
          address: String(c.address ?? ""),
          contactName: String(c.contactName ?? ""),
          phone: String(c.phone ?? ""),
          email: String(c.email ?? ""),
          note: String(c.note ?? ""),
          deletedAt: parseIsoOrNull(c.deletedAt),
        };
        await prisma.erpContact.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.contacts++;
      }
    }

    // 4. Sales & PO Documents (OWNER & OFFICE)
    if (canOffice && Array.isArray(mutations.documents)) {
      for (const d of mutations.documents) {
        const id = String(d.id ?? "").trim();
        const docNumber = String(d.docNumber ?? "").trim();
        if (!id || !docNumber) continue;
        const existing = await prisma.erpDocument.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(d.updatedAt, existing?.updatedAt ?? null)) continue;

        const rawItems = Array.isArray(d.items) ? d.items : [];
        const calc = calculateDocumentTotals({
          items: rawItems.map((it: Record<string, unknown>) => ({
            quantity: Number(it.quantity) || 0,
            unitPrice: Number(it.unitPrice) || 0,
            discount: Number(it.discount) || 0,
          })),
          vatMode: String(d.vatMode ?? "EXCLUDE_VAT"),
          vatRate: Number.isFinite(Number(d.vatRate)) ? Number(d.vatRate) : 7,
          discountType: String(d.discountType ?? "AMOUNT"),
          discountValue: Number(d.discountValue) || 0,
          whtEnabled: Boolean(d.whtEnabled),
          whtRate: Number.isFinite(Number(d.whtRate)) ? Number(d.whtRate) : 3,
        });

        const docData = {
          docType: String(d.docType ?? "QT"),
          docNumber,
          status: String(d.status ?? "PENDING"),
          issueDate: String(d.issueDate ?? new Date().toISOString().slice(0, 10)),
          dueDate: String(d.dueDate ?? ""),
          referenceNo: String(d.referenceNo ?? ""),
          parentDocId: d.parentDocId ? String(d.parentDocId) : null,
          rootQtId: d.rootQtId ? String(d.rootQtId) : null,
          projectId: d.projectId ? String(d.projectId) : null,
          contactId: d.contactId ? String(d.contactId) : null,
          customerName: String(d.customerName ?? ""),
          customerTaxId: String(d.customerTaxId ?? ""),
          customerBranch: String(d.customerBranch ?? "สำนักงานใหญ่"),
          customerAddress: String(d.customerAddress ?? ""),
          customerPhone: String(d.customerPhone ?? ""),
          projectName: String(d.projectName ?? ""),
          installmentNo: d.installmentNo != null ? Number(d.installmentNo) : null,
          installmentTotal: d.installmentTotal != null ? Number(d.installmentTotal) : null,
          installmentLabel: String(d.installmentLabel ?? ""),
          installmentPercent: d.installmentPercent != null ? Number(d.installmentPercent) : null,
          vatMode: String(d.vatMode ?? "EXCLUDE_VAT"),
          vatRate: Number.isFinite(Number(d.vatRate)) ? Number(d.vatRate) : 7,
          discountType: String(d.discountType ?? "AMOUNT"),
          discountValue: Number(d.discountValue) || 0,
          discountAmount: calc.discountAmount,
          subtotal: calc.subtotal,
          afterDiscount: calc.afterDiscount,
          priceBeforeVat: calc.priceBeforeVat,
          vatAmount: calc.vatAmount,
          grandTotal: calc.grandTotal,
          whtEnabled: Boolean(d.whtEnabled),
          whtRate: Number.isFinite(Number(d.whtRate)) ? Number(d.whtRate) : 3,
          whtAmount: calc.whtAmount,
          netPayable: calc.netPayable,
          paidAmount: Number(d.paidAmount) || 0,
          bahtText: calc.bahtText,
          notes: String(d.notes ?? ""),
          paymentTerms: String(d.paymentTerms ?? ""),
          internalRemark: String(d.internalRemark ?? ""),
          createdById: user.id,
          deletedAt: parseIsoOrNull(d.deletedAt),
        };

        await prisma.$transaction(async (tx) => {
          await tx.erpDocument.upsert({
            where: { id },
            create: { id, ...docData },
            update: docData,
          });
          await tx.erpDocumentItem.deleteMany({ where: { documentId: id } });
          if (rawItems.length > 0) {
            await tx.erpDocumentItem.createMany({
              data: rawItems.map((it: Record<string, unknown>, idx: number) => ({
                documentId: id,
                sortOrder: idx,
                itemCode: String(it.itemCode ?? ""),
                description: String(it.description ?? ""),
                subText: String(it.subText ?? ""),
                quantity: Number(it.quantity) || 0,
                unit: String(it.unit ?? "ชุด"),
                unitPrice: Number(it.unitPrice) || 0,
                discount: Number(it.discount) || 0,
                lineTotal: calc.itemTotals[idx] ?? 0,
              })),
            });
          }
        });
        appliedCounts.documents++;
      }
    }

    // 5. Expenses & WHT 50 Tawi (OWNER & OFFICE)
    if (canOffice && Array.isArray(mutations.expenses)) {
      for (const e of mutations.expenses) {
        const id = String(e.id ?? "").trim();
        const expNumber = String(e.expNumber ?? "").trim();
        if (!id || !expNumber) continue;
        const existing = await prisma.erpExpense.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(e.updatedAt, existing?.updatedAt ?? null)) continue;

        const calc = calculateExpenseTotals({
          amount: Number(e.amountBeforeVat ?? e.totalAmount) || 0,
          vatMode: String(e.vatMode ?? "NO_VAT"),
          vatRate: Number(e.vatRate) || 7,
          whtRate: Number(e.whtRate) || 0,
        });

        const data = {
          expNumber,
          expenseDate: String(e.expenseDate ?? new Date().toISOString().slice(0, 10)),
          vendorContactId: e.vendorContactId ? String(e.vendorContactId) : null,
          vendorName: String(e.vendorName ?? ""),
          vendorTaxId: String(e.vendorTaxId ?? ""),
          vendorAddress: String(e.vendorAddress ?? ""),
          category: String(e.category ?? "ค่าวัสดุอุปกรณ์"),
          description: String(e.description ?? ""),
          referenceNo: String(e.referenceNo ?? ""),
          vatMode: String(e.vatMode ?? "NO_VAT"),
          vatRate: Number(e.vatRate) || 7,
          amountBeforeVat: calc.amountBeforeVat,
          vatAmount: calc.vatAmount,
          totalAmount: calc.totalAmount,
          whtRate: Number(e.whtRate) || 0,
          whtAmount: calc.whtAmount,
          netPaid: calc.netPaid,
          paymentMethod: String(e.paymentMethod ?? "TRANSFER"),
          status: String(e.status ?? "PAID"),
          note: String(e.note ?? ""),
          createdById: user.id,
          deletedAt: parseIsoOrNull(e.deletedAt),
        };
        await prisma.erpExpense.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.expenses++;
      }
    }

    if (canOffice && Array.isArray(mutations.whtCerts)) {
      for (const w of mutations.whtCerts) {
        const id = String(w.id ?? "").trim();
        const certNumber = String(w.certNumber ?? "").trim();
        if (!id || !certNumber) continue;
        const existing = await prisma.erpWhtCertificate.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(w.updatedAt, existing?.updatedAt ?? null)) continue;

        const amountPaid = round2(Number(w.amountPaid) || 0);
        const whtRate = round2(Number(w.whtRate) || 3);
        const whtAmount = round2(amountPaid * (whtRate / 100));

        const data = {
          certNumber,
          bookNo: String(w.bookNo ?? ""),
          seqNo: String(w.seqNo ?? ""),
          formType: String(w.formType ?? "PND3"),
          payeeContactId: w.payeeContactId ? String(w.payeeContactId) : null,
          payeeName: String(w.payeeName ?? ""),
          payeeTaxId: String(w.payeeTaxId ?? ""),
          payeeAddress: String(w.payeeAddress ?? ""),
          paymentDate: String(w.paymentDate ?? new Date().toISOString().slice(0, 10)),
          incomeTypeCode: String(w.incomeTypeCode ?? "40_8_SERVICE"),
          incomeDescription: String(w.incomeDescription ?? "ค่าจ้างทำของ / ค่าบริการติดตั้ง"),
          amountPaid,
          whtRate,
          whtAmount,
          bahtText: thaiBahtText(whtAmount),
          payerCondition: String(w.payerCondition ?? "WITHHOLD"),
          linkedExpenseId: w.linkedExpenseId ? String(w.linkedExpenseId) : null,
          status: String(w.status ?? "ISSUED"),
          note: String(w.note ?? ""),
          createdById: user.id,
          deletedAt: parseIsoOrNull(w.deletedAt),
        };
        await prisma.erpWhtCertificate.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.whtCerts++;
      }
    }

    // 6. Employees & Payroll (canPayroll only)
    if (canPayroll && Array.isArray(mutations.employees)) {
      for (const emp of mutations.employees) {
        const id = String(emp.id ?? "").trim();
        const empCode = String(emp.empCode ?? "").trim();
        if (!id || !empCode) continue;
        const existing = await prisma.erpEmployee.findUnique({ where: { id }, select: { updatedAt: true } });
        if (!isIncomingNewer(emp.updatedAt, existing?.updatedAt ?? null)) continue;

        const data = {
          empCode,
          fullName: String(emp.fullName ?? ""),
          nickname: String(emp.nickname ?? ""),
          idCardNo: String(emp.idCardNo ?? ""),
          department: String(emp.department ?? "ประกอบติดตั้ง"),
          position: String(emp.position ?? "ช่างอลูมิเนียม"),
          phone: String(emp.phone ?? ""),
          wageType: String(emp.wageType ?? "DAILY"),
          baseWageRate: Number(emp.baseWageRate) || 500,
          paymentMethod: String(emp.paymentMethod ?? "TRANSFER"),
          bankName: String(emp.bankName ?? ""),
          bankAccountNo: String(emp.bankAccountNo ?? ""),
          ssoEnabled: emp.ssoEnabled !== false,
          isActive: emp.isActive !== false,
          startDate: String(emp.startDate ?? ""),
          note: String(emp.note ?? ""),
          deletedAt: parseIsoOrNull(emp.deletedAt),
        };
        await prisma.erpEmployee.upsert({
          where: { id },
          create: { id, ...data },
          update: data,
        });
        appliedCounts.employees++;
      }
    }

    // ─── PULL DELTA ────────────────────────────────────────────
    const serverTime = new Date().toISOString();
    const updatedFilter = sinceDate ? { updatedAt: { gt: sinceDate } } : {};

    const [company, projects, formulaOverrides, customSystems, priceOverrides] = await Promise.all([
      prisma.erpCompanyProfile.upsert({
        where: { id: "default" },
        create: { id: "default" },
        update: {},
      }),
      prisma.erpSyncProject.findMany({ where: updatedFilter, orderBy: { updatedAt: "desc" } }),
      prisma.erpFormulaOverride.findMany({ where: updatedFilter }),
      prisma.erpCustomSystem.findMany({ where: updatedFilter }),
      prisma.erpPriceOverride.findMany({ where: updatedFilter }),
    ]);

    const [contacts, documents, expenses, whtCerts] = canOffice
      ? await Promise.all([
          prisma.erpContact.findMany({ where: updatedFilter, orderBy: { updatedAt: "desc" } }),
          prisma.erpDocument.findMany({
            where: updatedFilter,
            include: { items: { orderBy: { sortOrder: "asc" } }, payments: { orderBy: { paymentDate: "asc" } } },
            orderBy: { updatedAt: "desc" },
          }),
          prisma.erpExpense.findMany({ where: updatedFilter, orderBy: { updatedAt: "desc" } }),
          prisma.erpWhtCertificate.findMany({ where: updatedFilter, orderBy: { updatedAt: "desc" } }),
        ])
      : [[], [], [], []];

    const [employees, payrollRuns] = canPayroll
      ? await Promise.all([
          prisma.erpEmployee.findMany({ where: updatedFilter, orderBy: { empCode: "asc" } }),
          prisma.erpPayrollRun.findMany({
            where: updatedFilter,
            include: { items: { orderBy: { empCode: "asc" } } },
            orderBy: { periodStart: "desc" },
          }),
        ])
      : [[], []];

    return NextResponse.json({
      ok: true,
      serverTime,
      user,
      company,
      appliedCounts,
      delta: {
        projects,
        formulaOverrides,
        customSystems,
        priceOverrides,
        contacts,
        documents,
        employees,
        payrollRuns,
        expenses,
        whtCerts,
      },
    });
  } catch (err) {
    console.error("[api/sync/bundle] Error:", err);
    return NextResponse.json({ error: "ซิงค์ข้อมูลไม่สำเร็จ" }, { status: 500 });
  }
}
