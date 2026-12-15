import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber } from "@/lib/erp-calc";
import {
  computeToolAvailableQty,
  createMultiToolCheckoutTx,
  createToolCheckoutTx,
  normalizeToolReturnCondition,
  returnToolCheckoutTx,
  returnToolSlipTx,
  signToolSlipTx,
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
    if (action === "SIGN_SLIP") {
      const slipNo = String(body?.slipNo ?? "").trim();
      const res = await prisma.$transaction((tx) =>
        signToolSlipTx(tx, {
          slipNo,
          receiverSignature:
            body?.receiverSignature !== undefined
              ? String(body.receiverSignature ?? "")
              : undefined,
          issuerSignature:
            body?.issuerSignature !== undefined
              ? String(body.issuerSignature ?? "")
              : undefined,
          returnerSignature:
            body?.returnerSignature !== undefined
              ? String(body.returnerSignature ?? "")
              : undefined,
          returnReceiverSignature:
            body?.returnReceiverSignature !== undefined
              ? String(body.returnReceiverSignature ?? "")
              : undefined,
          returnerName:
            typeof body?.returnerName === "string"
              ? body.returnerName.trim()
              : undefined,
          returnedBy:
            typeof body?.returnedBy === "string"
              ? body.returnedBy.trim()
              : undefined,
        })
      );

      await logAudit(auth.user.id, "SIGN_TOOL_SLIP", "ErpToolCheckout", slipNo, {
        slipNo,
        lineCount: res.checkouts.length,
      });

      return NextResponse.json({
        ok: true,
        slipNo: res.slipNo,
        checkouts: res.checkouts,
      });
    }

    if (action === "RETURN_SLIP") {
      const slipNo = String(body?.slipNo ?? "").trim();
      const rawItems = Array.isArray(body?.items) ? body.items : undefined;
      const items = rawItems
        ? rawItems
            .filter((x): x is Record<string, unknown> => Boolean(x) && typeof x === "object" && !Array.isArray(x))
            .map((it) => {
              const q =
                it.returnQty !== undefined
                  ? parseFiniteNumber(it.returnQty, Number.NaN)
                  : undefined;
              return {
                checkoutId: String(it.checkoutId ?? "").trim(),
                returnQty: q !== undefined && Number.isFinite(q) ? q : undefined,
                returnCondition: it.returnCondition
                  ? normalizeToolReturnCondition(it.returnCondition)
                  : undefined,
              };
            })
            .filter((it) => it.checkoutId.length > 0)
        : undefined;

      const res = await prisma.$transaction((tx) =>
        returnToolSlipTx(tx, {
          slipNo,
          items,
          returnCondition: body?.returnCondition
            ? normalizeToolReturnCondition(body.returnCondition)
            : "GOOD",
          returnedDate:
            typeof body?.returnedDate === "string"
              ? body.returnedDate.trim()
              : undefined,
          returnerName:
            typeof body?.returnerName === "string"
              ? body.returnerName.trim()
              : undefined,
          returnedBy:
            String(body?.returnedBy ?? "").trim() || auth.user.displayName,
          returnerSignature:
            typeof body?.returnerSignature === "string"
              ? body.returnerSignature
              : undefined,
          returnReceiverSignature:
            typeof body?.returnReceiverSignature === "string"
              ? body.returnReceiverSignature
              : undefined,
          returnNote: String(body?.returnNote ?? "").trim(),
        })
      );

      await logAudit(
        auth.user.id,
        "RETURN_TOOL_SLIP",
        "ErpToolCheckout",
        slipNo,
        {
          slipNo,
          lineCount: res.checkouts.length,
        }
      );

      return NextResponse.json({
        ok: true,
        slipNo: res.slipNo,
        checkouts: res.checkouts,
        tools: res.tools.map((t) => ({
          ...t,
          availableQty: computeToolAvailableQty(t),
        })),
      });
    }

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
          returnerName:
            typeof body?.returnerName === "string"
              ? body.returnerName.trim()
              : undefined,
          returnedBy:
            String(body?.returnedBy ?? "").trim() || auth.user.displayName,
          returnerSignature:
            typeof body?.returnerSignature === "string"
              ? body.returnerSignature
              : undefined,
          returnReceiverSignature:
            typeof body?.returnReceiverSignature === "string"
              ? body.returnReceiverSignature
              : undefined,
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
          slipNo: res.checkout.slipNo || res.checkout.checkoutNo,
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

    // Default: CHECKOUT (supports BOTH multi-item `items: [{ toolId, qtyOut }]` and single `toolId`)
    const borrowerName = String(body?.borrowerName ?? "").trim();
    const checkedOutBy =
      String(body?.checkedOutBy ?? "").trim() || auth.user.displayName;
    const receiverSignature =
      typeof body?.receiverSignature === "string" ? body.receiverSignature : "";
    const issuerSignature =
      typeof body?.issuerSignature === "string" ? body.issuerSignature : "";

    if (Array.isArray(body?.items) && body.items.length > 0) {
      const items = body.items
        .filter((x): x is Record<string, unknown> => Boolean(x) && typeof x === "object" && !Array.isArray(x))
        .map((it) => ({
          toolId: String(it.toolId ?? "").trim(),
          qtyOut: parseFiniteNumber(it.qtyOut, 1),
        }))
        .filter((it) => it.toolId.length > 0 && it.qtyOut > 0);

      const res = await prisma.$transaction((tx) =>
        createMultiToolCheckoutTx(tx, {
          items,
          borrowerId: body?.borrowerId ? String(body.borrowerId) : null,
          borrowerName,
          projectId: body?.projectId ? String(body.projectId) : null,
          projectName: String(body?.projectName ?? "").trim(),
          checkoutDate:
            typeof body?.checkoutDate === "string"
              ? body.checkoutDate.trim()
              : undefined,
          dueDate: String(body?.dueDate ?? "").trim(),
          checkedOutBy,
          receiverSignature,
          issuerSignature,
          note: String(body?.note ?? "").trim(),
        })
      );

      await logAudit(
        auth.user.id,
        "CHECKOUT_TOOL_SLIP",
        "ErpToolCheckout",
        res.slipNo,
        {
          slipNo: res.slipNo,
          borrowerName,
          itemCount: res.checkouts.length,
        }
      );

      return NextResponse.json({
        ok: true,
        slipNo: res.slipNo,
        checkout: res.checkouts[0] ?? null,
        checkouts: res.checkouts,
        tools: res.tools.map((t) => ({
          ...t,
          availableQty: computeToolAvailableQty(t),
        })),
      });
    }

    const toolId = String(body?.toolId ?? "").trim();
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
        checkedOutBy,
        receiverSignature,
        issuerSignature,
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
        slipNo: res.checkout.slipNo || res.checkout.checkoutNo,
        toolId,
        borrowerName,
        qtyOut,
      }
    );

    return NextResponse.json({
      ok: true,
      slipNo: res.checkout.slipNo || res.checkout.checkoutNo,
      checkout: res.checkout,
      checkouts: [res.checkout],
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
