import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { deduplicateSalesRevenueDocs, getLastDayOfMonth, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const now = new Date();
  const y = now.getFullYear();
  const m = now.getMonth() + 1;
  const lastDay = getLastDayOfMonth(y, m);
  const ym = `${y}-${String(m).padStart(2, "0")}`;
  const defaultFrom = `${ym}-01`;
  const defaultTo = `${ym}-${String(lastDay).padStart(2, "0")}`;
  const from = searchParams.get("from") || defaultFrom;
  const to = searchParams.get("to") || defaultTo;
  const canViewPayroll = auth.user.canViewPayroll || auth.user.role === "OWNER";

  const [rawSalesDocs, expenses, whtCerts, payrollRuns] = await Promise.all([
    prisma.erpDocument.findMany({
      where: {
        deletedAt: null,
        status: { not: "CANCELLED" },
        docType: { in: ["TIV", "RC", "CN", "DN"] },
        issueDate: { gte: from, lte: to },
      },
      orderBy: { issueDate: "asc" },
    }),
    prisma.erpExpense.findMany({
      where: {
        deletedAt: null,
        status: { not: "CANCELLED" },
        expenseDate: { gte: from, lte: to },
      },
      orderBy: { expenseDate: "asc" },
    }),
    prisma.erpWhtCertificate.findMany({
      where: {
        deletedAt: null,
        status: { not: "CANCELLED" },
        paymentDate: { gte: from, lte: to },
      },
      orderBy: { paymentDate: "asc" },
    }),
    canViewPayroll
      ? prisma.erpPayrollRun.findMany({
          where: {
            deletedAt: null,
            status: { in: ["APPROVED", "PAID"] },
            payDate: { gte: from, lte: to },
          },
          orderBy: { payDate: "asc" },
        })
      : [],
  ]);

  // Also check if any RC inside the range references a TIV outside the range so it is never double-counted
  const rcParentIds = rawSalesDocs
    .filter((d) => d.docType === "RC" && d.parentDocId)
    .map((d) => d.parentDocId as string);
  const externalTivParents =
    rcParentIds.length > 0
      ? await prisma.erpDocument.findMany({
          where: { id: { in: rcParentIds }, docType: "TIV", deletedAt: null, status: { not: "CANCELLED" } },
          select: { id: true },
        })
      : [];
  const externalTivSet = new Set(externalTivParents.map((p) => p.id));

  const salesDocs = deduplicateSalesRevenueDocs(rawSalesDocs).filter(
    (d) => !(d.docType === "RC" && d.parentDocId && externalTivSet.has(d.parentDocId))
  );

  let salesRevenueBeforeVat = 0;
  let vatOutput = 0;
  let salesGrandTotal = 0;
  for (const d of salesDocs) {
    const sign = d.docType === "CN" ? -1 : 1;
    salesRevenueBeforeVat = round2(salesRevenueBeforeVat + sign * d.priceBeforeVat);
    vatOutput = round2(vatOutput + sign * d.vatAmount);
    salesGrandTotal = round2(salesGrandTotal + sign * d.grandTotal);
  }

  const expenseBeforeVat = round2(expenses.reduce((a, e) => a + e.amountBeforeVat, 0));
  const vatInput = round2(expenses.reduce((a, e) => a + e.vatAmount, 0));
  const expenseTotal = round2(expenses.reduce((a, e) => a + e.totalAmount, 0));
  const payrollTotal = round2(payrollRuns.reduce((a, r) => a + r.totalNetPay, 0));
  const payrollSsoTotal = round2(payrollRuns.reduce((a, r) => a + r.totalSso, 0));
  const payrollEmployerSsoTotal = payrollSsoTotal;

  const whtByForm = {
    PND3: { count: 0, base: 0, tax: 0 },
    PND53: { count: 0, base: 0, tax: 0 },
    PND1A: { count: 0, base: 0, tax: 0 },
  };
  for (const w of whtCerts) {
    const bucket = whtByForm[w.formType as keyof typeof whtByForm];
    if (bucket) {
      bucket.count++;
      bucket.base = round2(bucket.base + w.amountPaid);
      bucket.tax = round2(bucket.tax + w.whtAmount);
    }
  }

  const expenseByCategory: Record<string, number> = {};
  for (const e of expenses) {
    expenseByCategory[e.category] = round2((expenseByCategory[e.category] || 0) + e.totalAmount);
  }

  return NextResponse.json({
    range: { from, to },
    canViewPayroll,
    summary: {
      salesCount: salesDocs.length,
      salesRevenueBeforeVat,
      vatOutput,
      salesGrandTotal,
      expenseCount: expenses.length,
      expenseBeforeVat,
      vatInput,
      expenseTotal,
      netVatPayable: round2(vatOutput - vatInput),
      payrollRunCount: payrollRuns.length,
      payrollTotal,
      payrollSsoTotal,
      payrollEmployerSsoTotal,
      // Total employer payroll outlay = net pay + employee-withheld SSF + employer SSF
      netProfitEstimate: round2(
        salesRevenueBeforeVat -
          expenseBeforeVat -
          payrollTotal -
          payrollSsoTotal -
          payrollEmployerSsoTotal
      ),
      whtCount: whtCerts.length,
      whtByForm,
      expenseByCategory,
    },
  });
}
