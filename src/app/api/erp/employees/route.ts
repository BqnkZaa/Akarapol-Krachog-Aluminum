import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const activeOnly = searchParams.get("activeOnly") === "1";

  const employees = await prisma.erpEmployee.findMany({
    where: {
      deletedAt: null,
      ...(activeOnly ? { isActive: true } : {}),
    },
    orderBy: [{ empCode: "asc" }],
  });

  return NextResponse.json({ employees });
}

export async function POST(request: Request) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    // Support bulk array creation (e.g. CSV import) — never resurrect/hijack soft-deleted employees
    if (Array.isArray(body.employees)) {
      let createdCount = 0;
      for (const raw of body.employees) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const item = raw as Record<string, unknown>;
        const empCode = String(item.empCode ?? "").trim();
        const fullName = String(item.fullName ?? "").trim();
        if (!empCode || !fullName) continue;

        const baseWageRate = round2(Math.max(0, parseFiniteNumber(item.baseWageRate, 500)));

        await prisma.$transaction(async (tx) => {
          const existing = await tx.erpEmployee.findUnique({
            where: { empCode },
            select: { id: true, empCode: true, deletedAt: true },
          });

          if (existing && !existing.deletedAt) {
            await tx.erpEmployee.update({
              where: { id: existing.id },
              data: {
                fullName,
                nickname: String(item.nickname ?? "").trim(),
                department: String(item.department ?? "ประกอบติดตั้ง").trim(),
                wageType: item.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
                baseWageRate,
                paymentMethod: item.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
                bankName: String(item.bankName ?? "").trim(),
                bankAccountNo: String(item.bankAccountNo ?? "").trim(),
                ssoEnabled: item.ssoEnabled !== false,
              },
            });
            return;
          }

          // If a legacy soft-deleted employee still occupies empCode, free its code first
          // so the new hire gets a fresh row and never inherits ex-employee payroll history.
          if (existing && existing.deletedAt) {
            const freed = `${existing.empCode}__DEL_${Date.now().toString(36).toUpperCase()}_${createdCount}`;
            await tx.erpEmployee.update({
              where: { id: existing.id },
              data: { empCode: freed },
            });
          }

          await tx.erpEmployee.create({
            data: {
              empCode,
              fullName,
              nickname: String(item.nickname ?? "").trim(),
              idCardNo: String(item.idCardNo ?? "").trim(),
              department: String(item.department ?? "ประกอบติดตั้ง").trim(),
              position: String(item.position ?? "ช่างอลูมิเนียม").trim(),
              phone: String(item.phone ?? "").trim(),
              wageType: item.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
              baseWageRate,
              paymentMethod: item.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
              bankName: String(item.bankName ?? "").trim(),
              bankAccountNo: String(item.bankAccountNo ?? "").trim(),
              ssoEnabled: item.ssoEnabled !== false,
              isActive: true,
              startDate: String(item.startDate ?? "").trim(),
              note: String(item.note ?? "").trim(),
            },
          });
        });
        createdCount++;
      }
      await logAudit(auth.user.id, "BULK_IMPORT_EMPLOYEES", "EMPLOYEE", "batch", { createdCount });
      return NextResponse.json({ ok: true, createdCount }, { status: 201 });
    }

    const empCode = String(body.empCode ?? "").trim();
    const fullName = String(body.fullName ?? "").trim();
    if (!empCode || !fullName) {
      return NextResponse.json({ error: "กรุณาระบุรหัสพนักงานและชื่อ-นามสกุล" }, { status: 400 });
    }

    const baseWageRate = round2(Math.max(0, parseFiniteNumber(body.baseWageRate, 500)));

    const employee = await prisma.$transaction(async (tx) => {
      const exists = await tx.erpEmployee.findUnique({
        where: { empCode },
        select: { id: true, empCode: true, deletedAt: true },
      });
      if (exists && !exists.deletedAt) {
        throw new ApiHttpError(409, `รหัสพนักงาน ${empCode} มีอยู่ในระบบแล้ว`);
      }

      // Free legacy soft-deleted row's empCode instead of overwriting/resurrecting ex-employee history
      if (exists && exists.deletedAt) {
        const freed = `${exists.empCode}__DEL_${Date.now().toString(36).toUpperCase()}`;
        await tx.erpEmployee.update({
          where: { id: exists.id },
          data: { empCode: freed },
        });
      }

      return tx.erpEmployee.create({
        data: {
          empCode,
          fullName,
          nickname: String(body.nickname ?? "").trim(),
          idCardNo: String(body.idCardNo ?? "").trim(),
          department: String(body.department ?? "ประกอบติดตั้ง").trim(),
          position: String(body.position ?? "ช่างอลูมิเนียม").trim(),
          phone: String(body.phone ?? "").trim(),
          wageType: body.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
          baseWageRate,
          paymentMethod: body.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
          bankName: String(body.bankName ?? "").trim(),
          bankAccountNo: String(body.bankAccountNo ?? "").trim(),
          ssoEnabled: body.ssoEnabled !== false,
          isActive: body.isActive !== false,
          startDate: String(body.startDate ?? "").trim(),
          note: String(body.note ?? "").trim(),
        },
      });
    });

    await logAudit(auth.user.id, "CREATE_EMPLOYEE", "EMPLOYEE", employee.id, { empCode, fullName });
    return NextResponse.json({ employee }, { status: 201 });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, {
      p2002: "รหัสพนักงานนี้มีอยู่ในระบบแล้ว",
    });
    if (mapped) return mapped;
    console.error("[api/erp/employees] POST error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลช่างไม่สำเร็จ" }, { status: 500 });
  }
}
