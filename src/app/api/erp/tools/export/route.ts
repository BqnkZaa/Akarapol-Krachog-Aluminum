import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { computeToolAvailableQty } from "@/lib/erp-tools";

export const dynamic = "force-dynamic";

const PLAIN_NUM_RE = /^[+-]?\d+(?:\.\d+)?$/;
const FORMULA_LEAD_RE = /^[=+\-@\t\r]|^\s+[=+\-@]/;

function csvCell(val: unknown): string {
  const raw = String(val ?? "");
  const safe =
    !PLAIN_NUM_RE.test(raw) && FORMULA_LEAD_RE.test(raw) ? `'${raw}` : raw;
  if (
    safe.includes(",") ||
    safe.includes('"') ||
    safe.includes("\n") ||
    safe.includes("\r")
  ) {
    return `"${safe.replace(/"/g, '""')}"`;
  }
  return safe;
}

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const mode = (searchParams.get("mode") ?? "tools").trim().toLowerCase();

  if (mode === "checkouts") {
    const rows = await prisma.erpToolCheckout.findMany({
      where: { deletedAt: null },
      include: {
        tool: { select: { toolCode: true, name: true, unit: true } },
      },
      orderBy: [{ checkoutDate: "desc" }, { updatedAt: "desc" }],
      take: 1000,
    });

    const lines: string[] = [
      [
        "เลขที่ใบเบิก (ชุด)",
        "เลขที่รายการ",
        "วันที่เบิก",
        "รหัสเครื่องมือ",
        "ชื่อเครื่องมือ",
        "ผู้เบิก (ช่าง)",
        "หน้างาน / โปรเจกต์",
        "จำนวนเบิก",
        "คืนแล้ว",
        "ค้างคืน",
        "หน่วย",
        "สถานะ",
        "วันที่คืน",
        "สภาพตอนคืน",
        "ผู้บันทึกเบิก",
        "ผู้คืนของ",
        "ผู้รับคืน",
        "หมายเหตุ",
      ]
        .map(csvCell)
        .join(","),
    ];

    for (const r of rows) {
      const rem = Math.max(0, Number((r.qtyOut - r.qtyReturned).toFixed(2)));
      const condTh =
        r.returnCondition === "DAMAGED"
          ? "ชำรุด/ส่งซ่อม"
          : r.returnCondition === "LOST"
          ? "สูญหาย"
          : "ปกติ";
      lines.push(
        [
          r.slipNo || r.checkoutNo,
          r.checkoutNo,
          r.checkoutDate,
          r.tool?.toolCode ?? "",
          r.tool?.name ?? "",
          r.borrowerName,
          r.projectName,
          r.qtyOut,
          r.qtyReturned,
          rem,
          r.tool?.unit ?? "เครื่อง",
          r.status === "RETURNED" ? "คืนครบแล้ว" : "กำลังเบิกใช้",
          r.returnedDate,
          r.returnedDate ? condTh : "",
          r.checkedOutBy,
          r.returnerName || (r.returnedDate ? r.borrowerName : ""),
          r.returnedBy,
          [r.note, r.returnNote].filter(Boolean).join(" | "),
        ]
          .map(csvCell)
          .join(",")
      );
    }

    return new Response(`\uFEFF${lines.join("\r\n")}`, {
      status: 200,
      headers: {
        "Content-Type": "text/csv; charset=utf-8",
        "Content-Disposition": 'attachment; filename="tool-checkouts.csv"',
      },
    });
  }

  const tools = await prisma.erpToolItem.findMany({
    where: { deletedAt: null, isActive: true },
    orderBy: [{ category: "asc" }, { toolCode: "asc" }],
  });

  const lines: string[] = [
    [
      "รหัสเครื่องมือ",
      "ชื่อเครื่องมือ",
      "หมวดหมู่",
      "ยี่ห้อ / รุ่น / Serial",
      "จำนวนทั้งหมด",
      "พร้อมเบิก",
      "กำลังเบิกใช้",
      "ชำรุด/ส่งซ่อม",
      "หน่วย",
      "จุดเก็บเครื่องมือ",
      "หมายเหตุ",
    ]
      .map(csvCell)
      .join(","),
  ];

  for (const t of tools) {
    lines.push(
      [
        t.toolCode,
        t.name,
        t.category,
        t.brandModel,
        t.totalQty,
        computeToolAvailableQty(t),
        t.checkedOutQty,
        t.maintenanceQty,
        t.unit,
        t.location,
        t.note,
      ]
        .map(csvCell)
        .join(",")
    );
  }

  return new Response(`\uFEFF${lines.join("\r\n")}`, {
    status: 200,
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": 'attachment; filename="tool-stock.csv"',
    },
  });
}
