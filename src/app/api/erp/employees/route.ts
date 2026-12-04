import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requirePayrollApiAuth } from "@/lib/auth";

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

  try {
    const body = await request.json();

    // Support bulk array creation (e.g. CSV import)
    if (Array.isArray(body.employees)) {
      let createdCount = 0;
      for (const item of body.employees) {
        const empCode = String(item.empCode ?? "").trim();
        const fullName = String(item.fullName ?? "").trim();
        if (!empCode || !fullName) continue;
        await prisma.erpEmployee.upsert({
          where: { empCode },
          create: {
            empCode,
            fullName,
            nickname: String(item.nickname ?? "").trim(),
            idCardNo: String(item.idCardNo ?? "").trim(),
            department: String(item.department ?? "ประกอบติดตั้ง").trim(),
            position: String(item.position ?? "ช่างอลูมิเนียม").trim(),
            phone: String(item.phone ?? "").trim(),
            wageType: item.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
            baseWageRate: Number(item.baseWageRate) || 500,
            paymentMethod: item.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
            bankName: String(item.bankName ?? "").trim(),
            bankAccountNo: String(item.bankAccountNo ?? "").trim(),
            ssoEnabled: item.ssoEnabled !== false,
            isActive: true,
            startDate: String(item.startDate ?? "").trim(),
            note: String(item.note ?? "").trim(),
            deletedAt: null,
          },
          update: {
            fullName,
            nickname: String(item.nickname ?? "").trim(),
            department: String(item.department ?? "ประกอบติดตั้ง").trim(),
            wageType: item.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
            baseWageRate: Number(item.baseWageRate) || 500,
            paymentMethod: item.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
            bankName: String(item.bankName ?? "").trim(),
            bankAccountNo: String(item.bankAccountNo ?? "").trim(),
            ssoEnabled: item.ssoEnabled !== false,
            deletedAt: null,
          },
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

    const exists = await prisma.erpEmployee.findUnique({ where: { empCode } });
    if (exists && !exists.deletedAt) {
      return NextResponse.json({ error: `รหัสพนักงาน ${empCode} มีอยู่ในระบบแล้ว` }, { status: 409 });
    }

    const employee = exists
      ? await prisma.erpEmployee.update({
          where: { id: exists.id },
          data: {
            fullName,
            nickname: String(body.nickname ?? "").trim(),
            idCardNo: String(body.idCardNo ?? "").trim(),
            department: String(body.department ?? "ประกอบติดตั้ง").trim(),
            position: String(body.position ?? "ช่างอลูมิเนียม").trim(),
            phone: String(body.phone ?? "").trim(),
            wageType: body.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
            baseWageRate: Number(body.baseWageRate) || 500,
            paymentMethod: body.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
            bankName: String(body.bankName ?? "").trim(),
            bankAccountNo: String(body.bankAccountNo ?? "").trim(),
            ssoEnabled: body.ssoEnabled !== false,
            isActive: body.isActive !== false,
            startDate: String(body.startDate ?? "").trim(),
            note: String(body.note ?? "").trim(),
            deletedAt: null,
          },
        })
      : await prisma.erpEmployee.create({
          data: {
            empCode,
            fullName,
            nickname: String(body.nickname ?? "").trim(),
            idCardNo: String(body.idCardNo ?? "").trim(),
            department: String(body.department ?? "ประกอบติดตั้ง").trim(),
            position: String(body.position ?? "ช่างอลูมิเนียม").trim(),
            phone: String(body.phone ?? "").trim(),
            wageType: body.wageType === "MONTHLY" ? "MONTHLY" : "DAILY",
            baseWageRate: Number(body.baseWageRate) || 500,
            paymentMethod: body.paymentMethod === "CASH" ? "CASH" : "TRANSFER",
            bankName: String(body.bankName ?? "").trim(),
            bankAccountNo: String(body.bankAccountNo ?? "").trim(),
            ssoEnabled: body.ssoEnabled !== false,
            isActive: body.isActive !== false,
            startDate: String(body.startDate ?? "").trim(),
            note: String(body.note ?? "").trim(),
          },
        });

    await logAudit(auth.user.id, "CREATE_EMPLOYEE", "EMPLOYEE", employee.id, { empCode, fullName });
    return NextResponse.json({ employee }, { status: 201 });
  } catch (err) {
    console.error("[api/erp/employees] POST error:", err);
    return NextResponse.json({ error: "บันทึกข้อมูลช่างไม่สำเร็จ" }, { status: 500 });
  }
}
