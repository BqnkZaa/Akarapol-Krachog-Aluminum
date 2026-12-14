import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber } from "@/lib/erp-calc";
import {
  computeToolAvailableQty,
  createToolCheckoutTx,
  normalizeToolReturnCondition,
  returnToolCheckoutTx,
} from "@/lib/erp-tools";
import {
  ApiHttpError,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function POST(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  const action = String(body?.action ?? "CHECKOUT").trim().toUpperCase();

  try {
    if (action === "RETURN") {
      const checkoutId = String(body?.checkoutId ?? "").trim();
      if (!checkoutId) {
        return NextResponse.json(
          { error: "กรุณาระบุรหัสรายการเบิก (checkoutId)" },
          { status: 400 }
        );
      }
      const rawReturnQty =
        body?.returnQty !== undefined
          ? parseFiniteNumber(body.returnQty, Number.NaN)
          : undefined;
      const res = await prisma.$transaction((tx) =>
        returnToolCheckoutTx(tx, {
          checkoutId,
          returnQty: Number.isFinite(rawReturnQty) ? rawReturnQty : undefined,
          returnCondition: normalizeToolReturnCondition(body?.returnCondition),
          returnedDate:
            typeof body?.returnedDate === "string"
              ? body.returnedDate.trim()
              : undefined,
          returnedBy:
            String(body?.returnedBy ?? "").trim() || auth.user.displayName,
          returnNote: String(body?.returnNote ?? "").trim(),
        })
      );

      await logAudit(
        auth.user.id,
        "RETURN_TOOL",
        "ErpToolCheckout",
        res.checkout.id,
        {
          checkoutNo: res.checkout.checkoutNo,
          qtyReturned: res.checkout.qtyReturned,
          status: res.checkout.status,
        }
      );

      return NextResponse.json({
        ok: true,
        checkout: res.checkout,
        tool: res.tool
          ? {
              ...res.tool,
              availableQty: computeToolAvailableQty(res.tool),
            }
          : null,
      });
    }

    // Default: CHECKOUT
    const toolId = String(body?.toolId ?? "").trim();
    const borrowerName = String(body?.borrowerName ?? "").trim();
    const qtyOut = parseFiniteNumber(body?.qtyOut, 1);

    const res = await prisma.$transaction((tx) =>
      createToolCheckoutTx(tx, {
        toolId,
        qtyOut,
        borrowerId: body?.borrowerId ? String(body.borrowerId) : null,
        borrowerName,
        projectId: body?.projectId ? String(body.projectId) : null,
        projectName: String(body?.projectName ?? "").trim(),
        checkoutDate:
          typeof body?.checkoutDate === "string"
            ? body.checkoutDate.trim()
            : undefined,
        dueDate: String(body?.dueDate ?? "").trim(),
        checkedOutBy:
          String(body?.checkedOutBy ?? "").trim() || auth.user.displayName,
        note: String(body?.note ?? "").trim(),
      })
    );

    await logAudit(
      auth.user.id,
      "CHECKOUT_TOOL",
      "ErpToolCheckout",
      res.checkout.id,
      {
        checkoutNo: res.checkout.checkoutNo,
        toolId,
        borrowerName,
        qtyOut,
      }
    );

    return NextResponse.json({
      ok: true,
      checkout: res.checkout,
      tool: {
        ...res.tool,
        availableQty: computeToolAvailableQty(res.tool),
      },
    });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    console.error("[api/erp/tools/checkouts] POST error:", err);
    return NextResponse.json({ error: "บันทึกรายการเบิก-คืนเครื่องมือไม่สำเร็จ" }, { status: 500 });
  }
}
