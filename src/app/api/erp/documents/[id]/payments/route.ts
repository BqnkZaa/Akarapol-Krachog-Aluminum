import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { syncParentQtStatus } from "@/lib/erp-doc-helpers";
import {
  ApiHttpError,
  mapPrismaErrorResponse,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

const PAYABLE_DOC_TYPES = new Set(["BL", "TIV", "INV"]);

interface LockedDocumentRow {
  id: string;
  docType: string;
  status: string;
  grandTotal: number;
  rootQtId: string | null;
  parentDocId: string | null;
}

export async function POST(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const amount = round2(Math.max(0, parseFiniteNumber(body.amount, 0)));
    const whtDeducted = round2(Math.max(0, parseFiniteNumber(body.whtDeducted, 0)));
    const hasExplicitNet =
      body.netReceived !== undefined &&
      body.netReceived !== null &&
      typeof body.netReceived !== "boolean" &&
      (typeof body.netReceived !== "string" || body.netReceived.trim() !== "") &&
      Number.isFinite(Number(body.netReceived));
    const netReceived = hasExplicitNet
      ? round2(Math.max(0, Number(body.netReceived)))
      : round2(Math.max(0, amount - whtDeducted));

    if (amount <= 0) {
      return NextResponse.json({ error: "กรุณาระบุจำนวนเงินรับชำระมากกว่า 0" }, { status: 400 });
    }

    const rawPayDate = typeof body.paymentDate === "string" ? body.paymentDate.trim() : "";
    const paymentDate = rawPayDate || todayBangkokIso();

    const result = await prisma.$transaction(
      async (tx) => {
        const lockedDocs = await tx.$queryRaw<LockedDocumentRow[]>`
          SELECT id, "docType", status, "grandTotal", "rootQtId", "parentDocId"
          FROM "erp_documents"
          WHERE id = ${id} AND "deletedAt" IS NULL
          FOR UPDATE
        `;
        const doc = lockedDocs[0];
        if (!doc) {
          throw new ApiHttpError(404, "ไม่พบเอกสารนี้");
        }
        if (!PAYABLE_DOC_TYPES.has(doc.docType.toUpperCase())) {
          throw new ApiHttpError(400, "เอกสารประเภทนี้ไม่สามารถบันทึกรับชำระเงินได้");
        }
        if (doc.status === "CANCELLED") {
          throw new ApiHttpError(400, "ไม่สามารถบันทึกรับชำระเงินสำหรับเอกสารที่ถูกยกเลิกแล้วได้");
        }
        if (doc.status === "COMPLETED") {
          throw new ApiHttpError(400, "เอกสารนี้ชำระเงินครบถ้วนแล้ว ไม่สามารถรับชำระซ้ำได้");
        }

        if (doc.docType === "BL" || doc.docType === "INV") {
          const supersededChild = await tx.erpDocument.findFirst({
            where: {
              parentDocId: doc.id,
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: { in: ["TIV", "RC"] },
            },
            select: { docNumber: true },
          });
          if (supersededChild) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้ถูกแปลงเป็น ${supersededChild.docNumber} แล้ว กรุณาบันทึกรับชำระที่เอกสารล่าสุด`
            );
          }
        } else if (doc.docType === "TIV") {
          const activeChildRc = await tx.erpDocument.findFirst({
            where: {
              parentDocId: doc.id,
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: "RC",
            },
            select: { docNumber: true },
          });
          if (activeChildRc) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้ถูกออกใบเสร็จรับเงิน ${activeChildRc.docNumber} แล้ว กรุณายกเลิกใบเสร็จรับเงินก่อนบันทึกรับชำระ`
            );
          }
        }

        const existingPayments = await tx.erpDocumentPayment.findMany({
          where: { documentId: id },
          select: { amount: true },
        });
        const alreadyPaid = round2(existingPayments.reduce((acc, p) => acc + p.amount, 0));
        const grandTotal = round2(parseFiniteNumber(doc.grandTotal, 0));
        if (grandTotal <= 0) {
          throw new ApiHttpError(
            400,
            "เอกสารมียอดสุทธิ 0.00 บาท ไม่สามารถบันทึกการรับชำระเงินได้"
          );
        }
        const remaining = round2(Math.max(0, grandTotal - alreadyPaid));
        if (remaining <= 0.01) {
          throw new ApiHttpError(400, "เอกสารนี้ชำระเงินครบตามยอดสุทธิแล้ว");
        }
        if (round2(alreadyPaid + amount) > grandTotal + 0.01) {
          throw new ApiHttpError(
            400,
            `ยอดรับชำระ (${amount.toFixed(2)}) เกินยอดค้างชำระคงเหลือ (${remaining.toFixed(2)})`
          );
        }

        const payment = await tx.erpDocumentPayment.create({
          data: {
            documentId: id,
            paymentDate,
            amount,
            whtDeducted,
            netReceived,
            paymentMethod: String(body.paymentMethod ?? "TRANSFER"),
            bankAccount: String(body.bankAccount ?? ""),
            referenceNo: String(body.referenceNo ?? ""),
            note: String(body.note ?? ""),
            createdById: auth.user.id,
          },
        });

        const newPaid = round2(alreadyPaid + amount);
        const nextStatus = newPaid >= grandTotal - 0.01 ? "COMPLETED" : "PARTIAL";

        const updated = await tx.erpDocument.update({
          where: { id },
          data: { paidAmount: newPaid, status: nextStatus },
          include: {
            items: { orderBy: { sortOrder: "asc" } },
            payments: { orderBy: { paymentDate: "asc" } },
          },
        });

        if (doc.docType !== "QT") {
          await syncParentQtStatus(doc, tx);
        }

        return { payment, updated, nextStatus };
      },
      { maxWait: 10000, timeout: 15000 }
    );

    await logAudit(auth.user.id, "RECORD_PAYMENT", "DOCUMENT", id, {
      amount,
      whtDeducted,
      netReceived,
      nextStatus: result.nextStatus,
    });

    return NextResponse.json(
      { payment: result.payment, document: result.updated },
      { status: 201 }
    );
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบเอกสารนี้" });
    if (mapped) return mapped;
    console.error("[api/erp/documents/[id]/payments] POST error:", err);
    return NextResponse.json({ error: "บันทึกรับชำระเงินไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;
  const { searchParams } = new URL(request.url);
  const paymentId = searchParams.get("paymentId")?.trim();
  if (!paymentId) {
    return NextResponse.json({ error: "กรุณาระบุ paymentId" }, { status: 400 });
  }

  try {
    const result = await prisma.$transaction(
      async (tx) => {
        const lockedDocs = await tx.$queryRaw<LockedDocumentRow[]>`
          SELECT id, "docType", status, "grandTotal", "rootQtId", "parentDocId"
          FROM "erp_documents"
          WHERE id = ${id} AND "deletedAt" IS NULL
          FOR UPDATE
        `;
        const doc = lockedDocs[0];
        if (!doc) {
          throw new ApiHttpError(404, "ไม่พบเอกสารนี้");
        }
        if (doc.status === "CANCELLED") {
          throw new ApiHttpError(400, "ไม่สามารถแก้ไขรายการรับชำระของเอกสารที่ถูกยกเลิกแล้วได้");
        }

        if (doc.docType === "BL" || doc.docType === "INV") {
          const activeChild = await tx.erpDocument.findFirst({
            where: {
              parentDocId: doc.id,
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: { in: ["TIV", "RC"] },
            },
            select: { docNumber: true },
          });
          if (activeChild) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้มีเอกสารปลายทาง ${activeChild.docNumber} ที่ใช้งานอยู่ กรุณายกเลิก ${activeChild.docNumber} ก่อนลบรายการรับชำระ`
            );
          }
        } else if (doc.docType === "TIV") {
          const activeChildRc = await tx.erpDocument.findFirst({
            where: {
              parentDocId: doc.id,
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: "RC",
            },
            select: { docNumber: true },
          });
          if (activeChildRc) {
            throw new ApiHttpError(
              409,
              `เอกสารนี้ถูกออกใบเสร็จรับเงิน ${activeChildRc.docNumber} แล้ว กรุณายกเลิกใบเสร็จรับเงินก่อนลบรายการรับชำระ`
            );
          }
        } else if (doc.docType === "QT") {
          const activeQtChild = await tx.erpDocument.findFirst({
            where: {
              deletedAt: null,
              status: { not: "CANCELLED" },
              OR: [{ parentDocId: doc.id }, { rootQtId: doc.id }],
              docType: { in: ["BL", "TIV", "RC"] },
            },
            select: { docNumber: true },
          });
          if (activeQtChild) {
            throw new ApiHttpError(
              409,
              `ใบเสนอราคานี้มีเอกสารปลายทาง ${activeQtChild.docNumber} ที่ใช้งานอยู่ กรุณายกเลิก ${activeQtChild.docNumber} ก่อนลบรายการรับชำระ`
            );
          }
        }

        const deleted = await tx.erpDocumentPayment.deleteMany({
          where: { id: paymentId, documentId: id },
        });
        if (deleted.count === 0) {
          throw new ApiHttpError(404, "ไม่พบรายการรับชำระเงินนี้");
        }

        const remainingPayments = await tx.erpDocumentPayment.findMany({
          where: { documentId: id },
          select: { amount: true },
        });
        const newPaid = round2(remainingPayments.reduce((acc, p) => acc + p.amount, 0));
        const grandTotal = round2(parseFiniteNumber(doc.grandTotal, 0));
        const nextStatus =
          newPaid <= 0.001
            ? "PENDING"
            : newPaid >= grandTotal - 0.01
            ? "COMPLETED"
            : "PARTIAL";

        const updated = await tx.erpDocument.update({
          where: { id },
          data: { paidAmount: newPaid, status: nextStatus },
          include: {
            items: { orderBy: { sortOrder: "asc" } },
            payments: { orderBy: { paymentDate: "asc" } },
          },
        });

        if (doc.docType === "QT") {
          await syncParentQtStatus({ rootQtId: doc.id, parentDocId: null }, tx);
          const refreshedQt = await tx.erpDocument.findUnique({
            where: { id },
            include: {
              items: { orderBy: { sortOrder: "asc" } },
              payments: { orderBy: { paymentDate: "asc" } },
            },
          });
          return { updated: refreshedQt ?? updated, newPaid };
        } else if (doc.docType === "BL" || doc.docType === "INV") {
          // Step 1 restores BL/INV status from active child TIV/RC before Step 2 syncs root QT
          await syncParentQtStatus({ rootQtId: doc.rootQtId, parentDocId: doc.id }, tx);
          const refreshedBl = await tx.erpDocument.findUnique({
            where: { id },
            include: {
              items: { orderBy: { sortOrder: "asc" } },
              payments: { orderBy: { paymentDate: "asc" } },
            },
          });
          return { updated: refreshedBl ?? updated, newPaid };
        } else {
          await syncParentQtStatus(doc, tx);
        }

        return { updated, newPaid };
      },
      { maxWait: 10000, timeout: 15000 }
    );

    await logAudit(auth.user.id, "DELETE_PAYMENT", "DOCUMENT", id, {
      paymentId,
      newPaid: result.newPaid,
    });

    return NextResponse.json({ ok: true, document: result.updated });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    const mapped = mapPrismaErrorResponse(err, { p2025: "ไม่พบเอกสารนี้" });
    if (mapped) return mapped;
    console.error("[api/erp/documents/[id]/payments] DELETE error:", err);
    return NextResponse.json({ error: "ลบรายการรับชำระไม่สำเร็จ" }, { status: 500 });
  }
}
