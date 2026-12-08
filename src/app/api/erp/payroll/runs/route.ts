import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { calculatePayrollItem, parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { getDefaultWorkDaysForCycle, getPriorMonthlySsoMap } from "@/lib/erp-payroll";
import { nextDocNumber } from "@/lib/erp-sequence";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const runs = await prisma.erpPayrollRun.findMany({
    where: { deletedAt: null },
    include: {
      items: { orderBy: { empCode: "asc" } },
    },
    orderBy: [{ periodStart: "desc" }, { createdAt: "desc" }],
  });

  return NextResponse.json({ runs });
}

export async function POST(request: Request) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const title = String(body.title ?? "").trim();
    const periodStart = String(body.periodStart ?? "").trim();
    const periodEnd = String(body.periodEnd ?? "").trim();
    const payDate = String(body.payDate ?? periodEnd).trim();
    const cycleType = String(body.cycleType ?? "SECOND_HALF");
    const paymentChannel =
      typeof body.paymentChannel === "string" &&
      ["ALL", "TRANSFER", "CASH"].includes(body.paymentChannel)
        ? body.paymentChannel
        : "ALL";

    if (!title || !periodStart || !periodEnd) {
      return NextResponse.json({ error: "กรุณาระบุชื่อรอบจ่ายและวันที่เริ่ม-สิ้นสุดงวด" }, { status: 400 });
    }

    const [company, priorMonthlySso] = await Promise.all([
      prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
      getPriorMonthlySsoMap(periodEnd),
    ]);
    const ssoRate = company?.ssoRatePercent ?? 5;
    const monthlyCap = company?.ssoMonthlyCap ?? 750;

    const employees = await prisma.erpEmployee.findMany({
      where: {
        deletedAt: null,
        isActive: true,
        ...(paymentChannel !== "ALL" ? { paymentMethod: paymentChannel } : {}),
      },
      orderBy: { empCode: "asc" },
    });

    const defaultWorkDays = Math.max(0, parseFiniteNumber(body.defaultWorkDays, 0));

    const itemCreates = employees.map((emp) => {
      const workDays = getDefaultWorkDaysForCycle(emp.wageType, cycleType, defaultWorkDays);
      const remainingMonthlyCap = Math.max(
        0,
        round2(monthlyCap - (priorMonthlySso[emp.id] || 0))
      );
      const calc = calculatePayrollItem({
        wageType: emp.wageType,
        workDays,
        wageRate: emp.baseWageRate,
        ssoEnabled: emp.ssoEnabled,
        ssoRatePercent: ssoRate,
        ssoCapForRun: remainingMonthlyCap,
      });
      return {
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
        otAmount: 0,
        allowanceAmount: 0,
        otherAddAmount: 0,
        advanceDeduct: 0,
        absenceDeduct: 0,
        otherDeduct: 0,
        ssoEnabled: emp.ssoEnabled,
        ssoEmployee: calc.ssoEmployee,
        ssoEmployer: calc.ssoEmployer,
        ssoManualOverride: false,
        grossPay: calc.grossPay,
        netPay: calc.netPay,
        note: "",
      };
    });

    const totalGross = round2(itemCreates.reduce((a, b) => a + b.grossPay, 0));
    const totalSso = round2(itemCreates.reduce((a, b) => a + b.ssoEmployee, 0));
    const totalNetPay = round2(itemCreates.reduce((a, b) => a + b.netPay, 0));

    const run = await prisma.$transaction(async (tx) => {
      const runCode = await nextDocNumber("PR", periodEnd, tx);
      return tx.erpPayrollRun.create({
        data: {
          runCode,
          title,
          cycleType,
          periodStart,
          periodEnd,
          payDate,
          paymentChannel,
          status: "DRAFT",
          totalGross,
          totalAdditions: 0,
          totalDeductions: 0,
          totalSso,
          totalNetPay,
          note: String(body.note ?? ""),
          createdById: auth.user.id,
          items: { create: itemCreates },
        },
        include: { items: { orderBy: { empCode: "asc" } } },
      });
    });

    await logAudit(auth.user.id, "CREATE_PAYROLL_RUN", "PAYROLL", run.id, {
      runCode: run.runCode,
      count: itemCreates.length,
    });

    return NextResponse.json({ run }, { status: 201 });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "รหัสรอบจ่ายค่าแรงนี้มีอยู่ในระบบแล้ว",
      p2003: "ข้อมูลพนักงานอ้างอิงไม่ถูกต้อง",
    });
    if (mapped) return mapped;
    console.error("[api/erp/payroll/runs] POST error:", err);
    return NextResponse.json({ error: "สร้างรอบจ่ายค่าแรงไม่สำเร็จ" }, { status: 500 });
  }
}
