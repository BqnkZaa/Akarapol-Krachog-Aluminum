import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { calculatePayrollItem, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  getDefaultWorkDaysForCycle,
  getPriorMonthlySsoMap,
  sumPayrollRunTotals,
} from "@/lib/erp-payroll";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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

  const [company, priorMonthlySso] = await Promise.all([
    prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
    getPriorMonthlySsoMap(run.periodEnd, run.id),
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
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const existing = await prisma.erpPayrollRun.findFirst({
      where: { id, deletedAt: null },
      include: { items: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบรอบจ่ายค่าแรงนี้" }, { status: 404 });
    }

    const company = await prisma.erpCompanyProfile.findUnique({ where: { id: "default" } });
    const ssoRate = company?.ssoRatePercent ?? 5;
    const monthlyCap = company?.ssoMonthlyCap ?? 750;
    const priorMonthlySso = await getPriorMonthlySsoMap(existing.periodEnd, existing.id);

    const existingItemById = new Map(existing.items.map((i) => [i.id, i]));
    const incomingItems = Array.isArray(body.items)
      ? body.items.filter(
          (row): row is Record<string, unknown> =>
            Boolean(row) && typeof row === "object" && !Array.isArray(row)
        )
      : null;

    // Action: Sync newly added active employees into this run (also applies any unsaved item edits if sent!)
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
      const updated = await prisma.$transaction(async (tx) => {
        if (incomingItems && incomingItems.length > 0) {
          for (const row of incomingItems) {
            const itemId = String(row.id ?? "");
            if (!itemId) continue;
            const existingItem = existingItemById.get(itemId);
            if (!existingItem) continue;

            const empId = existingItem.employeeId;
            const remainingMonthlyCap = Math.max(0, round2(monthlyCap - (priorMonthlySso[empId] || 0)));
            const workDays = Math.max(0, parseFiniteNumber(row.workDays, existingItem.workDays));
            const wageRate = Math.max(0, parseFiniteNumber(row.wageRate, existingItem.wageRate));
            const otAmount = Math.max(0, parseFiniteNumber(row.otAmount, existingItem.otAmount));
            const allowanceAmount = Math.max(0, parseFiniteNumber(row.allowanceAmount, existingItem.allowanceAmount));
            const otherAddAmount = Math.max(0, parseFiniteNumber(row.otherAddAmount, existingItem.otherAddAmount));
            const advanceDeduct = Math.max(0, parseFiniteNumber(row.advanceDeduct, existingItem.advanceDeduct));
            const absenceDeduct = Math.max(0, parseFiniteNumber(row.absenceDeduct, existingItem.absenceDeduct));
            const otherDeduct = Math.max(0, parseFiniteNumber(row.otherDeduct, existingItem.otherDeduct));
            const ssoEnabled =
              row.ssoEnabled !== undefined ? Boolean(row.ssoEnabled) : existingItem.ssoEnabled;
            const ssoManualOverride =
              row.ssoManualOverride !== undefined
                ? Boolean(row.ssoManualOverride)
                : existingItem.ssoManualOverride;
            const ssoManualAmount = Math.max(0, parseFiniteNumber(row.ssoEmployee, existingItem.ssoEmployee));
            const paymentMethod =
              row.paymentMethod !== undefined
                ? row.paymentMethod === "CASH"
                  ? "CASH"
                  : "TRANSFER"
                : existingItem.paymentMethod;
            const wageType = String(row.wageType ?? existingItem.wageType);
            const calc = calculatePayrollItem({
              wageType,
              workDays,
              wageRate,
              otAmount,
              allowanceAmount,
              otherAddAmount,
              advanceDeduct,
              absenceDeduct,
              otherDeduct,
              ssoEnabled,
              ssoRatePercent: ssoRate,
              ssoCapForRun: remainingMonthlyCap,
              ssoManualOverride,
              ssoManualAmount,
            });
            await tx.erpPayrollItem.updateMany({
              where: { id: itemId, payrollRunId: id },
              data: {
                workDays,
                wageRate,
                paymentMethod,
                basePay: calc.basePay,
                otAmount,
                allowanceAmount,
                otherAddAmount,
                advanceDeduct,
                absenceDeduct,
                otherDeduct,
                ssoEnabled,
                ssoManualOverride,
                ssoEmployee: calc.ssoEmployee,
                ssoEmployer: calc.ssoEmployer,
                grossPay: calc.grossPay,
                netPay: calc.netPay,
                ...(row.note !== undefined && { note: String(row.note) }),
              },
            });
          }
        }

        let addedCount = 0;
        if (toAdd.length > 0) {
          const inserted = await tx.erpPayrollItem.createMany({
            data: toAdd.map((emp) => {
              const workDays = getDefaultWorkDaysForCycle(emp.wageType, existing.cycleType, 0);
              const remainingCap = Math.max(
                0,
                round2(monthlyCap - (priorMonthlySso[emp.id] || 0))
              );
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
            skipDuplicates: true,
          });
          addedCount = inserted.count;
        }
        const allItems = await tx.erpPayrollItem.findMany({
          where: { payrollRunId: id },
          orderBy: { empCode: "asc" },
        });
        const totals = sumPayrollRunTotals(allItems);
        const run = await tx.erpPayrollRun.update({
          where: { id },
          data: totals,
          include: { items: { orderBy: { empCode: "asc" } } },
        });
        return { run, addedCount };
      }, { maxWait: 10000, timeout: 20000 });
      return NextResponse.json({
        run: updated.run,
        addedCount: updated.addedCount,
        priorMonthlySso,
      });
    }

    if (incomingItems) {
      await prisma.$transaction(async (tx) => {
        for (const row of incomingItems) {
          const itemId = String(row.id ?? "");
          if (!itemId) continue;
          const existingItem = existingItemById.get(itemId);
          // Strictly scope updates to items belonging to this payroll run
          if (!existingItem) continue;

          const empId = existingItem.employeeId;
          const priorSso = priorMonthlySso[empId] || 0;
          const remainingMonthlyCap = Math.max(0, round2(monthlyCap - priorSso));

          const workDays = Math.max(0, parseFiniteNumber(row.workDays, existingItem.workDays));
          const wageRate = Math.max(0, parseFiniteNumber(row.wageRate, existingItem.wageRate));
          const otAmount = Math.max(0, parseFiniteNumber(row.otAmount, existingItem.otAmount));
          const allowanceAmount = Math.max(
            0,
            parseFiniteNumber(row.allowanceAmount, existingItem.allowanceAmount)
          );
          const otherAddAmount = Math.max(
            0,
            parseFiniteNumber(row.otherAddAmount, existingItem.otherAddAmount)
          );
          const advanceDeduct = Math.max(
            0,
            parseFiniteNumber(row.advanceDeduct, existingItem.advanceDeduct)
          );
          const absenceDeduct = Math.max(
            0,
            parseFiniteNumber(row.absenceDeduct, existingItem.absenceDeduct)
          );
          const otherDeduct = Math.max(
            0,
            parseFiniteNumber(row.otherDeduct, existingItem.otherDeduct)
          );
          const ssoEnabled =
            row.ssoEnabled !== undefined ? Boolean(row.ssoEnabled) : existingItem.ssoEnabled;
          const ssoManualOverride =
            row.ssoManualOverride !== undefined
              ? Boolean(row.ssoManualOverride)
              : existingItem.ssoManualOverride;
          const ssoManualAmount = Math.max(
            0,
            parseFiniteNumber(row.ssoEmployee, existingItem.ssoEmployee)
          );
          const paymentMethod =
            row.paymentMethod !== undefined
              ? row.paymentMethod === "CASH"
                ? "CASH"
                : "TRANSFER"
              : existingItem.paymentMethod;
          const wageType = String(row.wageType ?? existingItem.wageType);

          const calc = calculatePayrollItem({
            wageType,
            workDays,
            wageRate,
            otAmount,
            allowanceAmount,
            otherAddAmount,
            advanceDeduct,
            absenceDeduct,
            otherDeduct,
            ssoEnabled,
            ssoRatePercent: ssoRate,
            ssoCapForRun: remainingMonthlyCap,
            ssoManualOverride,
            ssoManualAmount,
          });

          await tx.erpPayrollItem.updateMany({
            where: { id: itemId, payrollRunId: id },
            data: {
              workDays,
              wageRate,
              paymentMethod,
              basePay: calc.basePay,
              otAmount,
              allowanceAmount,
              otherAddAmount,
              advanceDeduct,
              absenceDeduct,
              otherDeduct,
              ssoEnabled,
              ssoManualOverride,
              ssoEmployee: calc.ssoEmployee,
              ssoEmployer: calc.ssoEmployer,
              grossPay: calc.grossPay,
              netPay: calc.netPay,
              ...(row.note !== undefined && { note: String(row.note) }),
            },
          });
        }

        // Always recompute run totals from ALL items in the run (handles partial PATCH cleanly)
        const allRunItems = await tx.erpPayrollItem.findMany({
          where: { payrollRunId: id },
        });
        const totals = sumPayrollRunTotals(allRunItems);

        await tx.erpPayrollRun.update({
          where: { id },
          data: {
            ...(body.title !== undefined && { title: String(body.title).trim() }),
            ...(body.payDate !== undefined && { payDate: String(body.payDate) }),
            ...(body.status !== undefined && { status: String(body.status) }),
            ...(body.note !== undefined && { note: String(body.note) }),
            ...totals,
          },
        });
      }, { maxWait: 10000, timeout: 20000 });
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
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบรอบจ่ายค่าแรงนี้",
      p2002: "ข้อมูลรายการค่าแรงซ้ำกันในรอบนี้",
      p2003: "ข้อมูลพนักงานอ้างอิงไม่ถูกต้อง",
    });
    if (mapped) return mapped;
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
  const deleted = await prisma.erpPayrollRun.updateMany({
    where: { id, deletedAt: null },
    data: { deletedAt: new Date() },
  });
  if (deleted.count === 0) {
    return NextResponse.json({ error: "ไม่พบรอบจ่ายค่าแรงนี้" }, { status: 404 });
  }
  await logAudit(auth.user.id, "DELETE_PAYROLL_RUN", "PAYROLL", id);
  return NextResponse.json({ ok: true });
}
