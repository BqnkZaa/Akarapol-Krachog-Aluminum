import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import {
  computeToolAvailableQty,
  DEFAULT_TOOL_CATEGORIES,
  generateNextToolCodeTx,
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

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canEditMaster = auth.user.role === "OWNER" || auth.user.role === "OFFICE";

  try {
    const { searchParams } = new URL(request.url);
    const q = (searchParams.get("q") ?? "").trim().toLowerCase();
    const categoryFilter = (searchParams.get("category") ?? "ALL").trim();

    const [rawTools, rawCheckouts, employees, projects] = await Promise.all([
      prisma.erpToolItem.findMany({
        where: { deletedAt: null, isActive: true },
        orderBy: [{ category: "asc" }, { toolCode: "asc" }],
      }),
      prisma.erpToolCheckout.findMany({
        where: { deletedAt: null },
        include: {
          tool: {
            select: {
              id: true,
              toolCode: true,
              name: true,
              category: true,
              unit: true,
              imageUrl: true,
            },
          },
        },
        orderBy: [{ checkoutDate: "desc" }, { updatedAt: "desc" }],
        take: 400,
      }),
      prisma.erpEmployee.findMany({
        where: { deletedAt: null, isActive: true },
        select: { id: true, empCode: true, fullName: true, nickname: true, position: true },
        orderBy: { empCode: "asc" },
      }),
      prisma.erpSyncProject.findMany({
        where: { deletedAt: null },
        select: { id: true, name: true, customerName: true, status: true },
        orderBy: { updatedAt: "desc" },
        take: 60,
      }),
    ]);

    const openCheckoutsByTool = new Map<
      string,
      Array<{
        id: string;
        checkoutNo: string;
        borrowerName: string;
        projectName: string;
        remainingQty: number;
        checkoutDate: string;
      }>
    >();

    for (const c of rawCheckouts) {
      if (c.status !== "OPEN") continue;
      const rem = round2(Math.max(0, c.qtyOut - c.qtyReturned));
      if (rem <= 0) continue;
      const arr = openCheckoutsByTool.get(c.toolId) ?? [];
      arr.push({
        id: c.id,
        checkoutNo: c.checkoutNo,
        borrowerName: c.borrowerName,
        projectName: c.projectName,
        remainingQty: rem,
        checkoutDate: c.checkoutDate,
      });
      openCheckoutsByTool.set(c.toolId, arr);
    }

    let totalUnits = 0;
    let availableUnits = 0;
    let checkedOutUnits = 0;
    let maintenanceUnits = 0;

    const allEnriched = rawTools.map((t) => {
      const availableQty = computeToolAvailableQty(t);
      totalUnits = round2(totalUnits + t.totalQty);
      availableUnits = round2(availableUnits + availableQty);
      checkedOutUnits = round2(checkedOutUnits + t.checkedOutQty);
      maintenanceUnits = round2(maintenanceUnits + t.maintenanceQty);
      return {
        ...t,
        availableQty,
        openCheckouts: openCheckoutsByTool.get(t.id) ?? [],
      };
    });

    const filteredTools = allEnriched.filter((t) => {
      if (categoryFilter !== "ALL" && t.category !== categoryFilter) return false;
      if (q) {
        const hay = `${t.toolCode} ${t.name} ${t.brandModel} ${t.category} ${t.location} ${t.note}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    const categories = Array.from(
      new Set([
        ...DEFAULT_TOOL_CATEGORIES,
        ...rawTools.map((t) => t.category).filter((c) => c.trim().length > 0),
      ])
    );

    const openCheckoutCount = rawCheckouts.filter(
      (c) => c.status === "OPEN" && c.qtyOut - c.qtyReturned > 1e-6
    ).length;

    return NextResponse.json({
      items: filteredTools,
      checkouts: rawCheckouts.map((c) => ({
        ...c,
        remainingQty: c.status === "OPEN" ? round2(Math.max(0, c.qtyOut - c.qtyReturned)) : 0,
      })),
      employees,
      projects,
      categories,
      summary: {
        totalTools: rawTools.length,
        totalUnits,
        availableUnits,
        checkedOutUnits,
        maintenanceUnits,
        openCheckoutCount,
      },
      canEditMaster,
    });
  } catch (err) {
    console.error("[api/erp/tools] GET error:", err);
    return NextResponse.json(
      { error: "โหลดข้อมูลสต๊อกเครื่องมือไม่สำเร็จ" },
      { status: 500 }
    );
  }
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    const name = String(body?.name ?? "").trim();
    if (!name) {
      return NextResponse.json(
        { error: "กรุณาระบุชื่อเครื่องมือ" },
        { status: 400 }
      );
    }

    const totalQty = round2(Math.max(0, parseFiniteNumber(body?.totalQty, 1)));
    const maintenanceQty = round2(
      Math.max(0, parseFiniteNumber(body?.maintenanceQty, 0))
    );
    const category =
      String(body?.category ?? "").trim() || "เครื่องมือไฟฟ้า";
    const brandModel = String(body?.brandModel ?? "").trim();
    const unit = String(body?.unit ?? "").trim() || "เครื่อง";
    const location = String(body?.location ?? "").trim();
    const note = String(body?.note ?? "").trim();
    const imageUrl = normalizeWebImageUrl(
      typeof body?.imageUrl === "string" ? body.imageUrl : ""
    );
    const preferredCode = String(body?.toolCode ?? "").trim();

    const created = await prisma.$transaction(async (tx) => {
      const toolCode = await generateNextToolCodeTx(tx, preferredCode);
      const row = await tx.erpToolItem.create({
        data: {
          toolCode,
          name,
          category,
          brandModel,
          unit,
          totalQty,
          checkedOutQty: 0,
          maintenanceQty,
          location,
          imageUrl,
          isActive: true,
          note,
        },
      });
      return recomputeToolCheckedOutQtyTx(tx, row.id);
    });

    await logAudit(
      auth.user.id,
      "CREATE_TOOL_ITEM",
      "ErpToolItem",
      created.id,
      { toolCode: created.toolCode, name: created.name, totalQty }
    );

    return NextResponse.json({
      ok: true,
      item: {
        ...created,
        availableQty: computeToolAvailableQty(created),
      },
    });
  } catch (err) {
    if (err instanceof ApiHttpError) {
      return NextResponse.json({ error: err.message }, { status: err.status });
    }
    if (isPrismaUniqueError(err)) {
      return NextResponse.json({ error: "รหัสเครื่องมือนี้มีอยู่ในระบบแล้ว" }, { status: 409 });
    }
    console.error("[api/erp/tools] POST error:", err);
    return NextResponse.json({ error: "บันทึกเครื่องมือไม่สำเร็จ" }, { status: 500 });
  }
}
