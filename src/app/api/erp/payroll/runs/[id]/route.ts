import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { calculatePayrollItem, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

/**
 * Computes prior SSF already deducted in OTHER runs of the exact same YYYY-MM month
 * so monthly SSF never exceeds `ssoMonthlyCap` across two half-month runs (P1-4).
 */
async function getPriorMonthlySsoMap(runId: string, periodEnd: string): Promise<Record<string, number>> {
  const ym = periodEnd.slice(0, 7);
  if (ym.length !== 7) return {};
  const otherRuns = await prisma.erpPayrollRun.findMany({
    where: {
      deletedAt: null,
      id: { not: runId },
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

export async function GET(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const run = await prisma.erpPayrollRun.findFirst({
    where: { id, deletedAt: null },
    include: { items: { orderBy: { empCode: "asc" } } },
  });
  if (!run) {
    return NextResponse.json({ error: "ไม่พบรอบจ่ายค่าแรงนี้" }, { status: 404 });
  }

  const [company, priorMonthlySso] = await Promise.all([
    prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
    getPriorMonthlySsoMap(run.id, run.periodEnd),
  ]);
  return NextResponse.json({ run, company, priorMonthlySso });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const existing = await prisma.erpPayrollRun.findFirst({
      where: { id, deletedAt: null },
      include: { items: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบรอบจ่ายค่าแรงนี้" }, { status: 404 });
    }

    const body = await request.json();
    const company = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
    const ssoRate = company?.ssoRatePercent ?? 5;
    const monthlyCap = company?.ssoMonthlyCap ?? 750;
    const priorMonthlySso = await getPriorMonthlySsoMap(existing.id, existing.periodEnd);

    // Action: Sync newly added active employees into this draft run (P1-4)
    if (body.syncNewEmployees === true) {
      const existingEmpIds = new Set(existing.items.map((it) => it.employeeId));
      const allActive = await prisma.erpEmployee.findMany({
        where: {
          deletedAt: null,
          isActive: true,
          ...(existing.paymentChannel !== "ALL"
            ? { paymentMethod: existing.paymentChannel }
            : {}),
        },
        orderBy: { empCode: "asc" },
      });
      const toAdd = allActive.filter((e) => !existingEmpIds.has(e.id));
      if (toAdd.length > 0) {
        await prisma.erpPayrollItem.createMany({
          data: toAdd.map((emp) => {
            const workDays = emp.wageType === "MONTHLY" ? 0.5 : 0;
            const remainingCap = Math.max(0, round2(monthlyCap - (priorMonthlySso[emp.id] || 0)));
            const calc = calculatePayrollItem({
              wageType: emp.wageType,
              workDays,
              wageRate: emp.baseWageRate,
              ssoEnabled: emp.ssoEnabled,
              ssoRatePercent: ssoRate,
              ssoCapForRun: remainingCap,
            });
            return {
              payrollRunId: id,
              employeeId: emp.id,
              empCode: emp.empCode,
              employeeName: emp.fullName,
              nickname: emp.nickname,
              department: emp.department,
              wageType: emp.wageType,
              paymentMethod: emp.paymentMethod,
              bankName: emp.bankName,
              bankAccountNo: emp.bankAccountNo,
              workDays,
              wageRate: emp.baseWageRate,
              basePay: calc.basePay,
              ssoEnabled: emp.ssoEnabled,
              ssoEmployee: calc.ssoEmployee,
              ssoEmployer: calc.ssoEmployer,
              grossPay: calc.grossPay,
              netPay: calc.netPay,
            };
          }),
        });
      }
      const updated = await prisma.erpPayrollRun.findUnique({
        where: { id },
        include: { items: { orderBy: { empCode: "asc" } } },
      });
      return NextResponse.json({ run: updated, addedCount: toAdd.length, priorMonthlySso });
    }

    if (Array.isArray(body.items)) {
      let totalGross = 0;
      let totalAdditions = 0;
      let totalDeductions = 0;
      let totalSso = 0;
      let totalNetPay = 0;

      const empByItemId = new Map(existing.items.map((i) => [i.id, i.employeeId]));

      await prisma.$transaction(async (tx) => {
        for (const row of body.items as Array<Record<string, unknown>>) {
          const itemId = String(row.id ?? "");
          if (!itemId) continue;

          const empId = String(row.employeeId ?? empByItemId.get(itemId) ?? "");
          const priorSso = priorMonthlySso[empId] || 0;
          const remainingMonthlyCap = Math.max(0, round2(monthlyCap - priorSso));

          const calc = calculatePayrollItem({
            wageType: String(row.wageType ?? "DAILY"),
            workDays: Number(row.workDays) || 0,
            wageRate: Number(row.wageRate) || 0,
            otAmount: Number(row.otAmount) || 0,
            allowanceAmount: Number(row.allowanceAmount) || 0,
            otherAddAmount: Number(row.otherAddAmount) || 0,
            advanceDeduct: Number(row.advanceDeduct) || 0,
            absenceDeduct: Number(row.absenceDeduct) || 0,
            otherDeduct: Number(row.otherDeduct) || 0,
            ssoEnabled: Boolean(row.ssoEnabled),
            ssoRatePercent: ssoRate,
            ssoCapForRun: remainingMonthlyCap,
            ssoManualOverride: Boolean(row.ssoManualOverride),
            ssoManualAmount: Number(row.ssoEmployee) || 0,
          });

          totalGross = round2(totalGross + calc.grossPay);
          totalAdditions = round2(totalAdditions + calc.totalAdditions);
          totalDeductions = round2(totalDeductions + calc.totalDeductions);
          totalSso = round2(totalSso + calc.ssoEmployee);
          totalNetPay = round2(totalNetPay + calc.netPay);

          await tx.erpPayrollItem.update({
            where: { id: itemId },
            data: {
              workDays: Number(row.workDays) || 0,
              wageRate: Number(row.wageRate) || 0,
              paymentMethod: row.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
              basePay: calc.basePay,
              otAmount: Number(row.otAmount) || 0,
              allowanceAmount: Number(row.allowanceAmount) || 0,
              otherAddAmount: Number(row.otherAddAmount) || 0,
              advanceDeduct: Number(row.advanceDeduct) || 0,
              absenceDeduct: Number(row.absenceDeduct) || 0,
              otherDeduct: Number(row.otherDeduct) || 0,
              ssoEnabled: Boolean(row.ssoEnabled),
              ssoManualOverride: Boolean(row.ssoManualOverride),
              ssoEmployee: calc.ssoEmployee,
              ssoEmployer: calc.ssoEmployer,
              grossPay: calc.grossPay,
              netPay: calc.netPay,
              note: String(row.note ?? ""),
            },
          });
        }

        await tx.erpPayrollRun.update({
          where: { id },
          data: {
            ...(body.title !== undefined && { title: String(body.title).trim() }),
            ...(body.payDate !== undefined && { payDate: String(body.payDate) }),
            ...(body.status !== undefined && { status: String(body.status) }),
            ...(body.note !== undefined && { note: String(body.note) }),
            totalGross,
            totalAdditions,
            totalDeductions,
            totalSso,
            totalNetPay,
          },
        });
      });
    } else {
      await prisma.erpPayrollRun.update({
        where: { id },
        data: {
          ...(body.title !== undefined && { title: String(body.title).trim() }),
          ...(body.payDate !== undefined && { payDate: String(body.payDate) }),
          ...(body.status !== undefined && { status: String(body.status) }),
          ...(body.note !== undefined && { note: String(body.note) }),
        },
      });
    }

    const updated = await prisma.erpPayrollRun.findUnique({
      where: { id },
      include: { items: { orderBy: { empCode: "asc" } } },
    });

    await logAudit(auth.user.id, "UPDATE_PAYROLL_RUN", "PAYROLL", id, {
      status: updated?.status,
      totalNetPay: updated?.totalNetPay,
    });

    return NextResponse.json({ run: updated, priorMonthlySso });
  } catch (err) {
    console.error("[api/erp/payroll/runs/[id]] PATCH error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลรอบค่าแรงไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  await prisma.erpPayrollRun.updateMany({
    where: { id },
    data: { deletedAt: new Date() },
  });
  await logAudit(auth.user.id, "DELETE_PAYROLL_RUN", "PAYROLL", id);
  return NextResponse.json({ ok: true });
}
