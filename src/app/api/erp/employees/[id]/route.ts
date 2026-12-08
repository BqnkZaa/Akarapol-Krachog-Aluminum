import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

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
    const existing = await prisma.erpEmployee.findFirst({
      where: { id, deletedAt: null },
      select: { id: true, empCode: true, baseWageRate: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบข้อมูลช่าง/พนักงานนี้" }, { status: 404 });
    }

    if (body.empCode !== undefined && !String(body.empCode).trim()) {
      return NextResponse.json({ error: "รหัสพนักงานต้องไม่เป็นค่าว่าง" }, { status: 400 });
    }
    if (body.fullName !== undefined && !String(body.fullName).trim()) {
      return NextResponse.json({ error: "ชื่อ-นามสกุลต้องไม่เป็นค่าว่าง" }, { status: 400 });
    }

    const employee = await prisma.erpEmployee.update({
      where: { id },
      data: {
        ...(body.empCode !== undefined && { empCode: String(body.empCode).trim() }),
        ...(body.fullName !== undefined && { fullName: String(body.fullName).trim() }),
        ...(body.nickname !== undefined && { nickname: String(body.nickname).trim() }),
        ...(body.idCardNo !== undefined && { idCardNo: String(body.idCardNo).trim() }),
        ...(body.department !== undefined && { department: String(body.department).trim() }),
        ...(body.position !== undefined && { position: String(body.position).trim() }),
        ...(body.phone !== undefined && { phone: String(body.phone).trim() }),
        ...(body.wageType !== undefined && {
          wageType: body.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
        }),
        ...(body.baseWageRate !== undefined && {
          baseWageRate: round2(
            Math.max(0, parseFiniteNumber(body.baseWageRate, existing.baseWageRate))
          ),
        }),
        ...(body.paymentMethod !== undefined && {
          paymentMethod: body.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
        }),
        ...(body.bankName !== undefined && { bankName: String(body.bankName).trim() }),
        ...(body.bankAccountNo !== undefined && {
          bankAccountNo: String(body.bankAccountNo).trim(),
        }),
        ...(body.ssoEnabled !== undefined && { ssoEnabled: Boolean(body.ssoEnabled) }),
        ...(body.isActive !== undefined && { isActive: Boolean(body.isActive) }),
        ...(body.note !== undefined && { note: String(body.note).trim() }),
      },
    });
    await logAudit(auth.user.id, "UPDATE_EMPLOYEE", "EMPLOYEE", id);
    return NextResponse.json({ employee });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, {
      p2025: "ไม่พบข้อมูลช่าง/พนักงานนี้",
      p2002: "รหัสพนักงานนี้มีอยู่ในระบบแล้ว",
    });
    if (mapped) return mapped;
    console.error("[api/erp/employees/[id]] PATCH error:", err);
    return NextResponse.json({ error: "แก้ไขข้อมูลช่างไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const existing = await prisma.erpEmployee.findFirst({
      where: { id, deletedAt: null },
      select: { id: true, empCode: true },
    });
    if (!existing) {
      return NextResponse.json({ error: "ไม่พบข้อมูลช่าง/พนักงานนี้" }, { status: 404 });
    }

    const freedEmpCode = existing.empCode.includes("__DEL_")
      ? existing.empCode
      : `${existing.empCode}__DEL_${Date.now().toString(36).toUpperCase()}`;

    await prisma.erpEmployee.update({
      where: { id },
      data: {
        empCode: freedEmpCode,
        deletedAt: new Date(),
        isActive: false,
      },
    });
    await logAudit(auth.user.id, "DELETE_EMPLOYEE", "EMPLOYEE", id, {
      empCode: existing.empCode,
    });
    return NextResponse.json({ ok: true });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบข้อมูลช่าง/พนักงานนี้" });
    if (mapped) return mapped;
    console.error("[api/erp/employees/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบข้อมูลช่างไม่สำเร็จ" }, { status: 500 });
  }
}
