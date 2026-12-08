import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requirePayrollApiAuth } from "@/lib/auth";
import { currentBangkokYearMonth } from "@/lib/bangkok-date";
import { buildUtf8BomCsv, round2 } from "@/lib/erp-calc";
import { sanitizeCsvFilenameToken } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  try {
    const { searchParams } = new URL(request.url);
    const runId = searchParams.get("runId");
    const defaultYear = String(currentBangkokYearMonth().year);
    const year = searchParams.get("year")?.trim() || defaultYear;

    if (runId) {
      const run = await prisma.erpPayrollRun.findFirst({
        where: { id: runId, deletedAt: null },
        include: { items: { orderBy: { empCode: "asc" } } },
      });
      if (!run) {
        return NextResponse.json({ error: "ไม่พบรอบจ่าย" }, { status: 404 });
      }

      const headers = [
        "รหัส",
        "ชื่อ-นามสกุล",
        "ชื่อเล่น",
        "แผนก",
        "วิธีจ่าย",
        "ธนาคาร",
        "เลขบัญชี",
        "วันทำงาน",
        "อัตราค่าจ้าง",
        "ค่าจ้างพื้นฐาน",
        "OT",
        "เบี้ยเลี้ยง",
        "ปรับเพิ่มอื่นๆ",
        "เบิกล่วงหน้า",
        "หักขาด/สาย",
        "หักอื่นๆ",
        "ประกันสังคม (ลูกจ้าง)",
        "ประกันสังคม (นายจ้าง)",
        "ยอดจ่ายสุทธิ",
        "หมายเหตุ",
      ];
      const rows = run.items.map((it) => [
        it.empCode,
        it.employeeName,
        it.nickname,
        it.department,
        it.paymentMethod === "TRANSFER" ? "เงินโอน" : "เงินสด",
        it.bankName,
        it.bankAccountNo,
        it.workDays,
        it.wageRate,
        it.basePay,
        it.otAmount,
        it.allowanceAmount,
        it.otherAddAmount,
        it.advanceDeduct,
        it.absenceDeduct,
        it.otherDeduct,
        it.ssoEmployee,
        it.ssoEmployer,
        it.netPay,
        it.note,
      ]);

      const csv = buildUtf8BomCsv(headers, rows);
      const safeRunCode = sanitizeCsvFilenameToken(run.runCode, "run");
      return new NextResponse(csv, {
        headers: {
          "Content-Type": "text/csv; charset=utf-8",
          "Content-Disposition": `attachment; filename="payroll-${safeRunCode}.csv"`,
        },
      });
    }

    // YTD Cumulative summary by employee for accountant — APPROVED/PAID runs only, filtered by payDate
    const runs = await prisma.erpPayrollRun.findMany({
      where: {
        deletedAt: null,
        status: { in: ["APPROVED", "PAID"] },
        payDate: { startsWith: year },
      },
      include: { items: true },
    });

    const acc = new Map<
      string,
      {
        empCode: string;
        employeeName: string;
        nickname: string;
        department: string;
        periods: number;
        workDays: number;
        basePay: number;
        additions: number;
        deductions: number;
        ssoEmployee: number;
        ssoEmployer: number;
        netPay: number;
      }
    >();

    for (const run of runs) {
      for (const it of run.items) {
        const cur = acc.get(it.employeeId) ?? {
          empCode: it.empCode,
          employeeName: it.employeeName,
          nickname: it.nickname,
          department: it.department,
          periods: 0,
          workDays: 0,
          basePay: 0,
          additions: 0,
          deductions: 0,
          ssoEmployee: 0,
          ssoEmployer: 0,
          netPay: 0,
        };
        cur.periods += 1;
        cur.workDays = round2(cur.workDays + it.workDays);
        cur.basePay = round2(cur.basePay + it.basePay);
        cur.additions = round2(cur.additions + it.otAmount + it.allowanceAmount + it.otherAddAmount);
        cur.deductions = round2(cur.deductions + it.advanceDeduct + it.absenceDeduct + it.otherDeduct);
        cur.ssoEmployee = round2(cur.ssoEmployee + it.ssoEmployee);
        cur.ssoEmployer = round2(cur.ssoEmployer + it.ssoEmployer);
        cur.netPay = round2(cur.netPay + it.netPay);
        acc.set(it.employeeId, cur);
      }
    }

    const sorted = Array.from(acc.values()).sort((a, b) => a.empCode.localeCompare(b.empCode));
    const headers = [
      "ปี",
      "รหัส",
      "ชื่อ-นามสกุล",
      "ชื่อเล่น",
      "แผนก",
      "จำนวนงวด",
      "วันทำงานสะสม",
      "ค่าจ้างพื้นฐานสะสม",
      "ปรับเพิ่มสะสม (OT/เบี้ยเลี้ยง)",
      "หักสะสม (เบิกล่วงหน้า/ขาด)",
      "ประกันสังคมลูกจ้างสะสม",
      "ประกันสังคมนายจ้างสะสม",
      "รับสุทธิสะสมทั้งปี",
    ];
    const rows = sorted.map((s) => [
      year,
      s.empCode,
      s.employeeName,
      s.nickname,
      s.department,
      s.periods,
      s.workDays,
      s.basePay,
      s.additions,
      s.deductions,
      s.ssoEmployee,
      s.ssoEmployer,
      s.netPay,
    ]);

    const csv = buildUtf8BomCsv(headers, rows);
    const safeYear = sanitizeCsvFilenameToken(year, defaultYear);
    return new NextResponse(csv, {
      headers: {
        "Content-Type": "text/csv; charset=utf-8",
        "Content-Disposition": `attachment; filename="payroll-ytd-${safeYear}.csv"`,
      },
    });
  } catch (err) {
    console.error("[api/erp/payroll/export] GET error:", err);
    return NextResponse.json({ error: "ส่งออกไฟล์ CSV ค่าแรงไม่สำเร็จ" }, { status: 500 });
  }
}
