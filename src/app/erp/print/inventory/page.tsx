"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { Package, Printer, ArrowLeft } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { InventoryItemDto } from "@/components/erp/InventoryModals";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";

export default function PrintInventoryCountSheetPage() {
  const [items, setItems] = useState<InventoryItemDto[]>([]);
  const [companyName, setCompanyName] = useState("บริษัท อัครพลกระจกอลูมิเนียม จำกัด");
  const [filter, setFilter] = useState<"ALL" | "IN_STOCK" | "LOW">("ALL");
  const [brand, setBrand] = useState("ALL");
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [canSeeCost, setCanSeeCost] = useState(false);

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    Promise.all([
      fetch("/api/erp/inventory", { signal: ac.signal }),
      fetch("/api/erp/company", { signal: ac.signal }),
    ])
      .then(async ([invRes, compRes]) => {
        if (!active) return;
        if (!invRes.ok) {
          const d = await invRes.json().catch(() => ({}));
          if (!active) return;
          setLoadError(
            d.error ||
              (invRes.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงข้อมูลคลังสต็อก"
                : "ไม่สามารถโหลดรายการสต็อกได้")
          );
          setLoading(false);
          return;
        }
        const inv = await invRes.json();
        const comp = compRes.ok ? await compRes.json().catch(() => null) : null;
        if (!active) return;
        setLoadError("");
        if (inv?.items) {
          setItems(inv.items);
          setCanSeeCost(Boolean(inv.canSeeCost));
        }
        if (comp?.company?.nameTh) setCompanyName(comp.company.nameTh);
        setLoading(false);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์เพื่อโหลดรายการสต็อกได้ กรุณาลองใหม่");
        setLoading(false);
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  const brands = Array.from(new Set(items.map((x) => x.brand || "OTHER"))).sort();
  const visible = items.filter((it) => {
    if (brand !== "ALL" && it.brand !== brand) return false;
    if (filter === "IN_STOCK" && it.qtyOnHand <= 0) return false;
    if (filter === "LOW" && !it.isLowStock) return false;
    return true;
  });

  const todayIso = todayBangkokIso();

  if (loadError) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 p-8 max-w-md w-full text-center space-y-4">
          <p className="text-sm font-bold text-red-700">{loadError}</p>
          <Link
            href="/erp/inventory"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            กลับคลังสต็อก
          </Link>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-slate-100 py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
        }
      `}</style>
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
                {b === "MARKET" ? "ชุดท้องตลาด" : b}
              </option>
            ))}
          </select>
          <ShareToLineButtons kind="inventory" />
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
                <th className="py-1.5 px-1.5 text-center border-x border-slate-300 w-14">รูป</th>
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
              {visible.map((it, idx) => {
                const brandLabel = it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand;
                return (
                  <tr key={it.id} className="border-b border-slate-200 break-inside-avoid">
                    <td className="py-1.5 px-2 text-center border-x border-slate-200 font-sans tabular-nums">
                      {idx + 1}
                    </td>
                    <td className="py-1 px-1.5 text-center border-x border-slate-200">
                      {it.imageUrl ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img
                          src={it.imageUrl}
                          alt={it.name}
                          loading="eager"
                          decoding="sync"
                          data-zoomable="true"
                          data-zoom-title={`${it.skuCode} · ${it.name}`}
                          data-zoom-subtitle={`${brandLabel} · ${it.subCategory}${it.colorNote ? ` · ${it.colorNote}` : ""}`}
                          title="คลิกเพื่อขยายดูรูปใหญ่"
                          className="w-10 h-10 mx-auto rounded border border-slate-200 bg-white object-contain p-0.5"
                        />
                      ) : (
                        <div className="w-10 h-10 mx-auto rounded border border-slate-200 bg-slate-50 flex items-center justify-center">
                          <Package className="w-4 h-4 text-slate-300" />
                        </div>
                      )}
                    </td>
                    <td className="py-1.5 px-2 font-mono font-semibold border-x border-slate-200">
                      {it.skuCode}
                    </td>
                    <td className="py-1.5 px-2 border-x border-slate-200">
                      <span className="font-semibold">{it.name}</span>
                      <span className="text-slate-500 ml-1">
                        ({brandLabel}{it.colorNote ? ` · ${it.colorNote}` : ""})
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
                );
              })}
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
