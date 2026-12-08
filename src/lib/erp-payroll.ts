/**
 * src/lib/erp-payroll.ts
 * Shared server-side payroll helpers for cumulative monthly SSF cap tracking,
 * default cycle workDays, and authoritative run-total aggregation.
 */

import prisma from "@/lib/prisma";
import { round2 } from "@/lib/erp-calc";

type PayrollDbClient =
  | typeof prisma
  | Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

/**
 * Computes prior SSF already deducted in OTHER active runs of the same YYYY-MM month
 * so monthly SSF never exceeds `ssoMonthlyCap` across multiple runs in the same month.
 */
export async function getPriorMonthlySsoMap(
  periodEnd: string,
  excludeRunId?: string,
  db: PayrollDbClient = prisma
): Promise<Record<string, number>> {
  const ym = String(periodEnd || "").slice(0, 7);
  if (ym.length !== 7) return {};
  const otherRuns = await db.erpPayrollRun.findMany({
    where: {
      deletedAt: null,
      ...(excludeRunId ? { id: { not: excludeRunId } } : {}),
      periodEnd: { startsWith: ym },
    },
    include: { items: { select: { employeeId: true, ssoEmployee: true } } },
  });
  const map: Record<string, number> = {};
  for (const r of otherRuns) {
    for (const it of r.items) {
      map[it.employeeId] = round2((map[it.employeeId] || 0) + it.ssoEmployee);
    }
  }
  return map;
}

/**
 * Default workDays when initializing a payroll item:
 * - MONTHLY employees: 1 for full MONTHLY cycle, 0.5 for half-month/bi-weekly cycles.
 * - DAILY employees: `dailyDefault` (clamped >= 0).
 */
export function getDefaultWorkDaysForCycle(
  wageType: string,
  cycleType: string,
  dailyDefault = 0
): number {
  if (wageType === "MONTHLY") {
    return cycleType === "MONTHLY" ? 1 : 0.5;
  }
  return Math.max(0, dailyDefault);
}

export interface PayrollItemTotalLike {
  grossPay: number;
  otAmount: number;
  allowanceAmount: number;
  otherAddAmount: number;
  advanceDeduct: number;
  absenceDeduct: number;
  otherDeduct: number;
  ssoEmployee: number;
  netPay: number;
}

export function sumPayrollRunTotals(items: PayrollItemTotalLike[]) {
  let totalGross = 0;
  let totalAdditions = 0;
  let totalDeductions = 0;
  let totalSso = 0;
  let totalNetPay = 0;

  for (const it of items) {
    totalGross = round2(totalGross + (Number(it.grossPay) || 0));
    totalAdditions = round2(
      totalAdditions +
        (Number(it.otAmount) || 0) +
        (Number(it.allowanceAmount) || 0) +
        (Number(it.otherAddAmount) || 0)
    );
    totalDeductions = round2(
      totalDeductions +
        (Number(it.advanceDeduct) || 0) +
        (Number(it.absenceDeduct) || 0) +
        (Number(it.otherDeduct) || 0)
    );
    totalSso = round2(totalSso + (Number(it.ssoEmployee) || 0));
    totalNetPay = round2(totalNetPay + (Number(it.netPay) || 0));
  }

  return {
    totalGross,
    totalAdditions,
    totalDeductions,
    totalSso,
    totalNetPay,
  };
}
