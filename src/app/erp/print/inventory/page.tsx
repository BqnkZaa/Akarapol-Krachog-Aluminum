"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { Printer, ArrowLeft } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";
import { InventoryItemDto } from "@/components/erp/InventoryModals";

export default function PrintInventoryCountSheetPage() {
  const [items, setItems] = useState<InventoryItemDto[]>([]);
  const [companyName, setCompanyName] = useState("บริษัท อัครพลกระจกอลูมิเนียม จำกัด");
  const [filter, setFilter] = useState<"ALL" | "IN_STOCK" | "LOW">("ALL");
  const [brand, setBrand] = useState("ALL");
  const [loading, setLoading] = useState(true);
  const [canSeeCost, setCanSeeCost] = useState(false);

  useEffect(() => {
    Promise.all([
      fetch("/api/erp/inventory").then((r) => (r.ok ? r.json() : null)),
      fetch("/api/erp/company").then((r) => (r.ok ? r.json() : null)),
    ]).then(([inv, comp]) => {
      if (inv?.items) {
        setItems(inv.items);
        setCanSeeCost(Boolean(inv.canSeeCost));
      }
      if (comp?.company?.nameTh) setCompanyName(comp.company.nameTh);
      setLoading(false);
    });
  }, []);

  const brands = Array.from(new Set(items.map((x) => x.brand || "OTHER"))).sort();
  const visible = items.filter((it) => {
    if (brand !== "ALL" && it.brand !== brand) return false;
    if (filter === "IN_STOCK" && it.qtyOnHand <= 0) return false;
    if (filter === "LOW" && !it.isLowStock) return false;
    return true;
  });

  const now = new Date();
  const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(
    now.getDate()
  ).padStart(2, "0")}`;

  return (
    <div className="min-h-screen bg-slate-100 py-6 print:bg-white print:py-0">
      {/* Screen Toolbar */}
      <div className="max-w-[210mm] mx-auto mb-4 px-4 flex flex-wrap items-center justify-between gap-2 print:hidden">
        <Link
          href="/erp/inventory"
          className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-slate-200 text-xs font-semibold text-slate-700 hover:bg-slate-50"
        >
          <ArrowLeft className="w-4 h-4" />
          กลับคลังสต็อก
        </Link>
        <div className="flex flex-wrap items-center gap-2">
          <select
            value={filter}
            onChange={(e) => setFilter(e.target.value as "ALL" | "IN_STOCK" | "LOW")}
            className="px-3 py-2 rounded-xl border border-slate-300 bg-white text-xs font-semibold"
          >
            <option value="ALL">แสดงทั้งหมด ({items.length})</option>
            <option value="IN_STOCK">เฉพาะที่มีของในคลัง</option>
            <option value="LOW">เฉพาะรายการใกล้หมด</option>
          </select>
          <select
            value={brand}
            onChange={(e) => setBrand(e.target.value)}
            className="px-3 py-2 rounded-xl border border-slate-300 bg-white text-xs font-semibold"
          >
            <option value="ALL">ทุกยี่ห้อ</option>
            {brands.map((b) => (
              <option key={b} value={b}>
                {b}
              </option>
            ))}
          </select>
          <button
            type="button"
            onClick={() => window.print()}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-bold"
          >
            <Printer className="w-4 h-4" />
            พิมพ์ใบตรวจนับสต็อก A4
          </button>
        </div>
      </div>

      {/* A4 Page */}
      <div className="max-w-[210mm] mx-auto bg-white shadow-md print:shadow-none p-8 print:p-4 text-slate-900">
        <div className="flex items-start justify-between border-b-2 border-slate-900 pb-3 mb-4">
          <div>
            <h1 className="text-lg font-bold">{companyName}</h1>
            <p className="text-sm font-semibold text-slate-700">
              ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ (Hardware Inventory Count Sheet)
            </p>
          </div>
          <div className="text-right text-xs text-slate-600">
            <p>วันที่พิมพ์: <strong>{formatThaiDate(todayIso)}</strong></p>
            <p className="font-sans tabular-nums">จำนวนรายการ: <strong>{visible.length}</strong> รายการ</p>
          </div>
        </div>

        {loading ? (
          <p className="py-10 text-center text-sm text-slate-400">กำลังเตรียมใบตรวจนับสต็อก...</p>
        ) : (
          <table className="w-full text-[11px] border-collapse">
            <thead>
              <tr className="bg-slate-100 border-y border-slate-400 font-bold">
                <th className="py-1.5 px-2 text-center border-x border-slate-300 w-9">#</th>
                <th className="py-1.5 px-2 text-left border-x border-slate-300 w-28">รหัส SKU</th>
                <th className="py-1.5 px-2 text-left border-x border-slate-300">ชื่อรายการ / ยี่ห้อ / สี</th>
                <th className="py-1.5 px-2 text-left border-x border-slate-300 w-20">ชั้นเก็บ</th>
                <th className="py-1.5 px-2 text-right border-x border-slate-300 w-20">ยอดระบบ</th>
                {canSeeCost && (
                  <th className="py-1.5 px-2 text-right border-x border-slate-300 w-20">ต้นทุน</th>
                )}
                <th className="py-1.5 px-2 text-center border-x border-slate-300 w-20">ยอดนับจริง</th>
                <th className="py-1.5 px-2 text-center border-x border-slate-300 w-16">ผลต่าง</th>
              </tr>
            </thead>
            <tbody>
              {visible.map((it, idx) => (
                <tr key={it.id} className="border-b border-slate-200 break-inside-avoid">
                  <td className="py-1.5 px-2 text-center border-x border-slate-200 font-sans tabular-nums">
                    {idx + 1}
                  </td>
                  <td className="py-1.5 px-2 font-mono font-semibold border-x border-slate-200">
                    {it.skuCode}
                  </td>
                  <td className="py-1.5 px-2 border-x border-slate-200">
                    <span className="font-semibold">{it.name}</span>
                    <span className="text-slate-500 ml-1">
                      ({it.brand}{it.colorNote ? ` · ${it.colorNote}` : ""})
                    </span>
                  </td>
                  <td className="py-1.5 px-2 border-x border-slate-200 text-slate-600">
                    {it.location || "-"}
                  </td>
                  <td className="py-1.5 px-2 text-right border-x border-slate-200 font-sans tabular-nums font-bold">
                    {it.qtyOnHand} {it.unit}
                  </td>
                  {canSeeCost && (
                    <td className="py-1.5 px-2 text-right border-x border-slate-200 font-sans tabular-nums">
                      {formatMoney(it.unitCost)}
                    </td>
                  )}
                  <td className="py-1.5 px-2 border-x border-slate-200"></td>
                  <td className="py-1.5 px-2 border-x border-slate-200"></td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        <div className="grid grid-cols-2 gap-12 mt-10 pt-4 text-xs text-center break-inside-avoid">
          <div className="space-y-8">
            <p className="font-semibold">ผู้ตรวจนับสต็อก</p>
            <p className="border-t border-slate-400 pt-1 text-slate-500">
              ลงชื่อ .................................................. วันที่ ....../....../......
            </p>
          </div>
          <div className="space-y-8">
            <p className="font-semibold">ผู้ตรวจสอบ / ผู้อนุมัติ</p>
            <p className="border-t border-slate-400 pt-1 text-slate-500">
              ลงชื่อ .................................................. วันที่ ....../....../......
            </p>
          </div>
        </div>
      </div>
    </div>
  );
}
