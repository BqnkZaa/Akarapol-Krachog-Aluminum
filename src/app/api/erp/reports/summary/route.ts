import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const now = new Date();
  const defaultFrom = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-01`;
  const defaultTo = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-31`;
  const from = searchParams.get("from") || defaultFrom;
  const to = searchParams.get("to") || defaultTo;

  const [salesDocs, expenses, whtCerts, payrollRuns] = await Promise.all([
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
    auth.user.canViewPayroll || auth.user.role === "OWNER"
      ? prisma.erpPayrollRun.findMany({
          where: {
            deletedAt: null,
            payDate: { gte: from, lte: to },
          },
          orderBy: { payDate: "asc" },
        })
      : [],
  ]);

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
      netProfitEstimate: round2(salesRevenueBeforeVat - expenseBeforeVat - payrollTotal),
      whtCount: whtCerts.length,
      whtByForm,
      expenseByCategory,
    },
  });
}
