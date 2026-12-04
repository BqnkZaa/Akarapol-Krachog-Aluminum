import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { calculatePayrollItem, round2 } from "@/lib/erp-calc";

export const dynamic = "force-dynamic";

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

  const company = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
  return NextResponse.json({ run, company });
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
    const ssoCap =
      existing.cycleType === "MONTHLY"
        ? company?.ssoMonthlyCap ?? 750
        : round2((company?.ssoMonthlyCap ?? 750) / 2);

    if (Array.isArray(body.items)) {
      let totalGross = 0;
      let totalAdditions = 0;
      let totalDeductions = 0;
      let totalSso = 0;
      let totalNetPay = 0;

      await prisma.$transaction(async (tx) => {
        for (const row of body.items as Array<Record<string, unknown>>) {
          const itemId = String(row.id ?? "");
          if (!itemId) continue;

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
            ssoCapForRun: ssoCap,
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

    return NextResponse.json({ run: updated });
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
