import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit } from "@/lib/auth";
import { parseJsonBody } from "@/lib/erp-api-helpers";
import {
  PUBLIC_HANDOVER_SELECT,
  sanitizeHandoverSignatureDataUrl,
  sanitizeHandoverSignedDate,
  sanitizeHandoverSignerName,
  serializePublicHandover,
  todayHandoverSignedDate,
} from "@/lib/erp-handover";

export const dynamic = "force-dynamic";

/**
 * Field-technician mobile signing endpoint for Work Handover (`HO`) certificates.
 * Security guarantees:
 * 1. ONLY accepts active `docType === "HO"` documents (never financial docs).
 * 2. Write-once per signature slot: once `customerSignature` or `delivererSignature`
 *    is stored on the server, unauthenticated Technician Mode CANNOT overwrite or erase it.
 *    (Only authenticated OWNER/OFFICE via `/api/erp/documents/[id]` can edit/clear.)
 * 3. Strictly validates PNG/JPEG/WEBP base64 data URLs and length bounds.
 * 4. Auto-marks `status = "COMPLETED"` and populates `dueDate` ("วันที่ตรวจรับ")
 *    when the customer signs, and records an audit log entry.
 */
export async function POST(request: Request) {
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  const id = typeof body.id === "string" ? body.id.trim() : "";
  if (!id) {
    return NextResponse.json(
      { ok: false, error: "ไม่พบรหัสใบส่งมอบงาน (id)" },
      { status: 400 }
    );
  }

  const rawCustomerSig =
    typeof body.customerSignature === "string" ? body.customerSignature.trim() : "";
  const rawDelivererSig =
    typeof body.delivererSignature === "string" ? body.delivererSignature.trim() : "";

  const incomingCustomerSig = sanitizeHandoverSignatureDataUrl(rawCustomerSig);
  const incomingDelivererSig = sanitizeHandoverSignatureDataUrl(rawDelivererSig);

  if (rawCustomerSig && !incomingCustomerSig) {
    return NextResponse.json(
      { ok: false, error: "รูปแบบไฟล์ลายเซ็นลูกค้าไม่ถูกต้องหรือมีขนาดใหญ่เกินกำหนด" },
      { status: 400 }
    );
  }
  if (rawDelivererSig && !incomingDelivererSig) {
    return NextResponse.json(
      { ok: false, error: "รูปแบบไฟล์ลายเซ็นผู้ส่งมอบไม่ถูกต้องหรือมีขนาดใหญ่เกินกำหนด" },
      { status: 400 }
    );
  }

  const incomingCustomerName = sanitizeHandoverSignerName(body.customerSignedName);
  const incomingDelivererName = sanitizeHandoverSignerName(body.delivererSignedName);
  const todayIso = todayHandoverSignedDate();
  const incomingCustomerAt = sanitizeHandoverSignedDate(
    body.customerSignedAt,
    todayIso
  );
  const incomingDelivererAt = sanitizeHandoverSignedDate(
    body.delivererSignedAt,
    todayIso
  );

  try {
    const result = await prisma.$transaction(
      async (tx) => {
        const locked = await tx.$queryRaw<Array<{ id: string }>>`
          SELECT id FROM "erp_documents" WHERE id = ${id} AND "deletedAt" IS NULL FOR UPDATE
        `;
        if (locked.length === 0) {
          return { kind: "not_found" as const };
        }

        const existing = await tx.erpDocument.findFirst({
          where: { id, deletedAt: null },
          select: PUBLIC_HANDOVER_SELECT,
        });
        if (!existing || existing.docType !== "HO") {
          return { kind: "not_found" as const };
        }
        if (existing.status === "CANCELLED") {
          return { kind: "cancelled" as const };
        }

        const hasExistingCustomer = existing.customerSignature.trim().length > 0;
        const hasExistingDeliverer = existing.delivererSignature.trim().length > 0;

        // Write-once slot guard: technician mode can only fill empty signature slots
        const willSetCustomer = !hasExistingCustomer && Boolean(incomingCustomerSig);
        const willSetDeliverer = !hasExistingDeliverer && Boolean(incomingDelivererSig);

        if (!willSetCustomer && !willSetDeliverer) {
          if (hasExistingCustomer || hasExistingDeliverer) {
            return {
              kind: "already_signed" as const,
              handover: existing,
            };
          }
          return { kind: "empty_signature" as const };
        }

        const updateData: {
          customerSignature?: string;
          customerSignedName?: string;
          customerSignedAt?: string;
          delivererSignature?: string;
          delivererSignedName?: string;
          delivererSignedAt?: string;
          status?: string;
          dueDate?: string;
        } = {};

        if (willSetCustomer) {
          updateData.customerSignature = incomingCustomerSig;
          updateData.customerSignedName =
            incomingCustomerName || existing.customerSignedName || existing.customerName;
          updateData.customerSignedAt = incomingCustomerAt;
        }
        if (willSetDeliverer) {
          updateData.delivererSignature = incomingDelivererSig;
          updateData.delivererSignedName =
            incomingDelivererName || existing.delivererSignedName;
          updateData.delivererSignedAt = incomingDelivererAt;
        }

        const finalHasCustomer = hasExistingCustomer || willSetCustomer;
        if (finalHasCustomer) {
          if (existing.status === "PENDING" || existing.status === "DRAFT") {
            updateData.status = "COMPLETED";
          }
          if (!existing.dueDate.trim()) {
            updateData.dueDate =
              updateData.customerSignedAt ||
              existing.customerSignedAt ||
              todayIso;
          }
        }

        const updated = await tx.erpDocument.update({
          where: { id },
          data: updateData,
          select: PUBLIC_HANDOVER_SELECT,
        });

        return {
          kind: "updated" as const,
          handover: updated,
          filledSlots: [
            ...(willSetCustomer ? ["customer"] : []),
            ...(willSetDeliverer ? ["deliverer"] : []),
          ],
        };
      },
      { maxWait: 10000, timeout: 15000 }
    );

    if (result.kind === "not_found") {
      return NextResponse.json(
        { ok: false, error: "ไม่พบใบส่งมอบงานนี้ในระบบ" },
        { status: 404 }
      );
    }
    if (result.kind === "cancelled") {
      return NextResponse.json(
        { ok: false, error: "ใบส่งมอบงานนี้ถูกยกเลิกแล้ว ไม่สามารถลงนามได้" },
        { status: 409 }
      );
    }
    if (result.kind === "empty_signature") {
      return NextResponse.json(
        { ok: false, error: "กรุณาเซ็นลายเซ็นอย่างน้อย 1 ช่องก่อนบันทึก" },
        { status: 400 }
      );
    }
    if (result.kind === "already_signed") {
      return NextResponse.json(
        {
          ok: false,
          alreadySigned: true,
          error:
            "ลายเซ็นในช่องนี้ถูกบันทึกและล็อกไว้แล้ว (หากต้องการแก้ไข กรุณาทำในโหมดเจ้าของ/ออฟฟิศ)",
          handover: serializePublicHandover(result.handover),
        },
        { status: 409 }
      );
    }

    await logAudit(null, "SIGN_HANDOVER_PUBLIC", "DOCUMENT", id, {
      docNumber: result.handover.docNumber,
      filledSlots: result.filledSlots,
      customerSignedName: result.handover.customerSignedName,
      delivererSignedName: result.handover.delivererSignedName,
    });

    return NextResponse.json({
      ok: true,
      serverTime: new Date().toISOString(),
      handover: serializePublicHandover(result.handover),
    });
  } catch (err) {
    console.error("[api/public/handovers/sign] Error:", err);
    return NextResponse.json(
      { ok: false, error: "บันทึกลายเซ็นใบส่งมอบงานไม่สำเร็จ" },
      { status: 500 }
    );
  }
}
