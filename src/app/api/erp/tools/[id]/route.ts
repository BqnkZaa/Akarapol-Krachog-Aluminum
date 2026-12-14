import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import {
  computeToolAvailableQty,
  recomputeToolCheckedOutQtyTx,
} from "@/lib/erp-tools";
import {
  ApiHttpError,
  parseJsonBody,
} from "@/lib/erp-api-helpers";

function isPrismaUniqueError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: unknown }).code === "P2002"
  );
}

export const dynamic = "force-dynamic";

export async function PUT(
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
    const existing = await prisma.erpToolItem.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json(
        { error: "ไม่พบรายการเครื่องมือนี้" },
        { status: 404 }
      );
    }

    const action = String(body?.action ?? "").trim().toUpperCase();
    if (action === "REPAIR_COMPLETE") {
      const reqRepair =
        body?.repairedQty !== undefined
          ? round2(Math.max(0, parseFiniteNumber(body.repairedQty, 0)))
          : existing.maintenanceQty;
      const nextMaint = round2(Math.max(0, existing.maintenanceQty - reqRepair));
      const updated = await prisma.$transaction(async (tx) => {
        await tx.erpToolItem.update({
          where: { id: existing.id },
          data: { maintenanceQty: nextMaint },
        });
        return recomputeToolCheckedOutQtyTx(tx, existing.id);
      });
      return NextResponse.json({
        ok: true,
        item: {
          ...updated,
          availableQty: computeToolAvailableQty(updated),
        },
      });
    }

    const name =
      body?.name !== undefined ? String(body.name).trim() : existing.name;
    if (!name) {
      return NextResponse.json(
        { error: "กรุณาระบุชื่อเครื่องมือ" },
        { status: 400 }
      );
    }

    let nextCode = existing.toolCode;
    if (body?.toolCode !== undefined) {
      const cand = String(body.toolCode)
        .trim()
        .toUpperCase()
        .replace(/[^A-Z0-9\-_]/g, "");
      if (cand && cand !== existing.toolCode) {
        const dup = await prisma.erpToolItem.findUnique({
          where: { toolCode: cand },
          select: { id: true },
        });
        if (dup && dup.id !== existing.id) {
          throw new ApiHttpError(409, `รหัสเครื่องมือ ${cand} มีอยู่ในระบบแล้ว`);
        }
        nextCode = cand;
      }
    }

    const totalQty =
      body?.totalQty !== undefined
        ? round2(Math.max(0, parseFiniteNumber(body.totalQty, existing.totalQty)))
        : existing.totalQty;
    const maintenanceQty =
      body?.maintenanceQty !== undefined
        ? round2(
            Math.max(
              0,
              parseFiniteNumber(body.maintenanceQty, existing.maintenanceQty)
            )
          )
        : existing.maintenanceQty;

    const updated = await prisma.$transaction(async (tx) => {
      await tx.erpToolItem.update({
        where: { id: existing.id },
        data: {
          toolCode: nextCode,
          name,
          category:
            body?.category !== undefined
              ? String(body.category).trim() || "เครื่องมือไฟฟ้า"
              : existing.category,
          brandModel:
            body?.brandModel !== undefined
              ? String(body.brandModel).trim()
              : existing.brandModel,
          unit:
            body?.unit !== undefined
              ? String(body.unit).trim() || "เครื่อง"
              : existing.unit,
          totalQty,
          maintenanceQty,
          location:
            body?.location !== undefined
              ? String(body.location).trim()
              : existing.location,
          imageUrl:
            body?.imageUrl !== undefined
              ? normalizeWebImageUrl(
                  typeof body.imageUrl === "string" ? body.imageUrl : ""
                )
              : existing.imageUrl,
          note:
            body?.note !== undefined
              ? String(body.note).trim()
              : existing.note,
        },
      });
      return recomputeToolCheckedOutQtyTx(tx, existing.id);
    });

    await logAudit(
      auth.user.id,
      "UPDATE_TOOL_ITEM",
      "ErpToolItem",
      updated.id,
      { toolCode: updated.toolCode, totalQty: updated.totalQty }
    );

    return NextResponse.json({
      ok: true,
      item: {
        ...updated,
        availableQty: computeToolAvailableQty(updated),
      },
    });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    if (isPrismaUniqueError(err)) {
      return NextResponse.json({ error: "รหัสเครื่องมือซ้ำกับรายการอื่น" }, { status: 409 });
    }
    console.error("[api/erp/tools/[id]] PUT error:", err);
    return NextResponse.json({ error: "อัปเดตข้อมูลเครื่องมือไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ id: string }> }
) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { id } = await context.params;

  try {
    const existing = await prisma.erpToolItem.findFirst({
      where: { id, deletedAt: null },
    });
    if (!existing) {
      return NextResponse.json(
        { error: "ไม่พบรายการเครื่องมือนี้" },
        { status: 404 }
      );
    }

    const delCode = existing.toolCode.includes("__DEL_")
      ? existing.toolCode
      : `${existing.toolCode}__DEL_${Date.now().toString(36).toUpperCase()}`;

    await prisma.erpToolItem.update({
      where: { id: existing.id },
      data: {
        toolCode: delCode,
        isActive: false,
        deletedAt: new Date(),
      },
    });

    await logAudit(
      auth.user.id,
      "DELETE_TOOL_ITEM",
      "ErpToolItem",
      existing.id,
      { toolCode: existing.toolCode, name: existing.name }
    );

    return NextResponse.json({ ok: true });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    console.error("[api/erp/tools/[id]] DELETE error:", err);
    return NextResponse.json({ error: "ลบรายการเครื่องมือไม่สำเร็จ" }, { status: 500 });
  }
}
