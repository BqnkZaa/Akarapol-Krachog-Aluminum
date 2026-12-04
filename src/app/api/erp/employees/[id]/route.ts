import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";

export async function PATCH(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requirePayrollApiAuth(request);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  try {
    const body = await request.json();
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
        ...(body.wageType !== undefined && { wageType: body.wageType === "MONTHLY" ? "MONTHLY" : "DAILY" }),
        ...(body.baseWageRate !== undefined && { baseWageRate: Number(body.baseWageRate) || 0 }),
        ...(body.paymentMethod !== undefined && {
          paymentMethod: body.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
        }),
        ...(body.bankName !== undefined && { bankName: String(body.bankName).trim() }),
        ...(body.bankAccountNo !== undefined && { bankAccountNo: String(body.bankAccountNo).trim() }),
        ...(body.ssoEnabled !== undefined && { ssoEnabled: Boolean(body.ssoEnabled) }),
        ...(body.isActive !== undefined && { isActive: Boolean(body.isActive) }),
        ...(body.note !== undefined && { note: String(body.note).trim() }),
      },
    });
    await logAudit(auth.user.id, "UPDATE_EMPLOYEE", "EMPLOYEE", id);
    return NextResponse.json({ employee });
  } catch (err) {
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
  await prisma.erpEmployee.updateMany({
    where: { id },
    data: { deletedAt: new Date(), isActive: false },
  });
  await logAudit(auth.user.id, "DELETE_EMPLOYEE", "EMPLOYEE", id);
  return NextResponse.json({ ok: true });
}
