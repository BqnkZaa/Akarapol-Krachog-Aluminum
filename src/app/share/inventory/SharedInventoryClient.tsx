"use client";

import { useEffect, useState } from "react";
import {
  Check,
  Copy,
  ExternalLink,
  Package,
  Printer,
  Search,
  Share2,
} from "lucide-react";
import { copyTextReliable } from "@/components/erp/ShareToLineButtons";
import { formatThaiDate } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";

export interface SharedInventoryItem {
  id: string;
  skuCode: string;
  name: string;
  brand: string;
  subCategory: string;
  colorNote: string;
  unit: string;
  qtyOnHand: number;
  minStock: number;
  isLowStock: boolean;
  location: string;
  imageUrl: string;
}

function buildExternalBrowserUrl(rawHref: string): string {
  try {
    const u = new URL(rawHref);
    u.searchParams.set("openExternalBrowser", "1");
    return u.toString();
  } catch {
    return rawHref.includes("?")
      ? `${rawHref}&openExternalBrowser=1`
      : `${rawHref}?openExternalBrowser=1`;
  }
}

export default function SharedInventoryClient({
  items,
  companyName,
  todayIso,
}: {
  items: SharedInventoryItem[];
  companyName: string;
  todayIso: string;
}) {
  const [filter, setFilter] = useState<"ALL" | "IN_STOCK" | "LOW">("ALL");
  const [brand, setBrand] = useState("ALL");
  const [q, setQ] = useState("");
  const [copied, setCopied] = useState(false);
  const [isLineWebView, setIsLineWebView] = useState(false);
  const [externalUrl, setExternalUrl] = useState("");
  const [showLinePrintTip, setShowLinePrintTip] = useState(false);

  useEffect(() => {
    if (typeof navigator !== "undefined" && /\bLine\//i.test(navigator.userAgent)) {
      setIsLineWebView(true);
    }
    if (typeof window !== "undefined") {
      setExternalUrl(buildExternalBrowserUrl(window.location.href));
    }
  }, []);

  const brands = Array.from(new Set(items.map((x) => x.brand || "OTHER"))).sort();
  const query = q.trim().toLowerCase();

  const visible = items.filter((it) => {
    if (brand !== "ALL" && it.brand !== brand) return false;
    if (filter === "IN_STOCK" && it.qtyOnHand <= 0) return false;
    if (filter === "LOW" && !it.isLowStock) return false;
    if (query) {
      const brandLabel = it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand;
      const hay = `${it.skuCode} ${it.name} ${it.brand} ${brandLabel} ${it.subCategory} ${it.location}`.toLowerCase();
      if (!hay.includes(query)) return false;
    }
    return true;
  });

  async function handleCopyLink() {
    if (typeof window === "undefined") return;
    const ok = await copyTextReliable(window.location.href);
    if (ok) {
      setCopied(true);
      setTimeout(() => setCopied(false), 2500);
    }
  }

  async function handleShareLine() {
    const shareUrl = window.location.href;
    const text = `ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ (${items.length} รายการ) — ${companyName}`;
    if (typeof navigator !== "undefined" && typeof navigator.share === "function") {
      try {
        await navigator.share({ title: text, text, url: shareUrl });
        return;
      } catch {
        // Fall through to LINE Social Share
      }
    }
    const lineUrl = `https://social-plugins.line.me/lineit/share?url=${encodeURIComponent(
      shareUrl
    )}&text=${encodeURIComponent(text)}`;
    window.open(lineUrl, "_blank", "noopener,noreferrer,width=640,height=640");
  }

  function handlePrintOrSavePdf() {
    if (isLineWebView) {
      setShowLinePrintTip(true);
    }
    window.print();
  }

  return (
    <div className="min-h-screen bg-slate-100 py-4 sm:py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
        }
      `}</style>

      {/* Screen Toolbar */}
      <div className="max-w-[210mm] mx-auto mb-4 px-3 sm:px-4 space-y-2.5 print:hidden">
        <div className="px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-2 shadow-sm">
          <div>
            <p className="text-[11px] text-slate-300">{companyName}</p>
            <p className="text-sm font-bold">
              ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ ({visible.length} รายการ)
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => void handleCopyLink()}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-white text-xs font-semibold cursor-pointer"
            >
              {copied ? (
                <>
                  <Check className="w-3.5 h-3.5 text-emerald-400" />
                  คัดลอกแล้ว
                </>
              ) : (
                <>
                  <Copy className="w-3.5 h-3.5" />
                  คัดลอกลิงก์
                </>
              )}
            </button>
            <button
              type="button"
              onClick={() => void handleShareLine()}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
            >
              <Share2 className="w-3.5 h-3.5" />
              แชร์ LINE
            </button>
            <button
              type="button"
              onClick={handlePrintOrSavePdf}
              className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold cursor-pointer"
            >
              <Printer className="w-4 h-4" />
              พิมพ์ A4 / PDF
            </button>
          </div>
        </div>

        {(isLineWebView || showLinePrintTip) && externalUrl && (
          <div className="rounded-xl bg-sky-50 border border-sky-200 px-3 py-2 flex flex-wrap items-center justify-between gap-2 text-xs text-sky-950">
            <span>
              หากกดบันทึก PDF ในแอป LINE โดยตรงไม่ได้ ให้กดเปิดในเบราว์เซอร์หลัก 1 ครั้ง:
            </span>
            <a
              href={externalUrl}
              className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-sky-700 hover:bg-sky-800 text-white font-bold"
            >
              <ExternalLink className="w-3.5 h-3.5" />
              เปิดใน Safari / Chrome เพื่อบันทึก PDF
            </a>
          </div>
        )}

        <div className="flex flex-wrap items-center gap-2">
          <div className="relative flex-1 min-w-[200px]">
            <Search className="w-3.5 h-3.5 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              value={q}
              onChange={(e) => setQ(e.target.value)}
              placeholder="ค้นหารหัส SKU, ชื่ออุปกรณ์, ชุดท้องตลาด..."
              className="w-full pl-8 pr-3 py-2 rounded-xl border border-slate-300 bg-white text-xs"
            />
          </div>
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
        </div>
      </div>

      {/* Printable A4 Sheet */}
      <div className="max-w-[210mm] mx-auto bg-white shadow-md print:shadow-none p-4 sm:p-8 print:p-4 text-slate-900 overflow-x-auto">
        <div className="flex items-start justify-between border-b-2 border-slate-900 pb-3 mb-4">
          <div>
            <h1 className="text-lg font-bold">{companyName}</h1>
            <p className="text-sm font-semibold text-slate-700">
              ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ (Hardware Inventory Count Sheet)
            </p>
          </div>
          <div className="text-right text-xs text-slate-600 shrink-0">
            <p>
              วันที่พิมพ์: <strong>{formatThaiDate(todayIso)}</strong>
            </p>
            <p className="font-sans tabular-nums">
              จำนวนรายการ: <strong>{visible.length}</strong> รายการ
            </p>
          </div>
        </div>

        <table className="w-full text-[11px] border-collapse">
          <thead>
            <tr className="bg-slate-100 border-y border-slate-400 font-bold">
              <th className="py-1.5 px-2 text-center border-x border-slate-300 w-9">#</th>
              <th className="py-1.5 px-1.5 text-center border-x border-slate-300 w-14">รูป</th>
              <th className="py-1.5 px-2 text-left border-x border-slate-300 w-28">รหัส SKU</th>
              <th className="py-1.5 px-2 text-left border-x border-slate-300">
                ชื่อรายการ / ยี่ห้อ / สี
              </th>
              <th className="py-1.5 px-2 text-left border-x border-slate-300 w-20">ชั้นเก็บ</th>
              <th className="py-1.5 px-2 text-right border-x border-slate-300 w-20">ยอดระบบ</th>
              <th className="py-1.5 px-2 text-center border-x border-slate-300 w-20">ยอดนับจริง</th>
              <th className="py-1.5 px-2 text-center border-x border-slate-300 w-16">ผลต่าง</th>
            </tr>
          </thead>
          <tbody>
            {visible.map((it, idx) => {
              const brandLabel = it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand;
              const imgSrc = normalizeWebImageUrl(it.imageUrl);
              return (
                <tr key={it.id} className="border-b border-slate-200 break-inside-avoid">
                  <td className="py-1.5 px-2 text-center border-x border-slate-200 font-sans tabular-nums">
                    {idx + 1}
                  </td>
                  <td className="py-1 px-1.5 text-center border-x border-slate-200">
                    {imgSrc ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={imgSrc}
                        alt={it.name}
                        loading="eager"
                        decoding="sync"
                        data-zoomable="true"
                        data-zoom-title={`${it.skuCode} · ${it.name}`}
                        data-zoom-subtitle={`${brandLabel} · ${it.subCategory}${
                          it.colorNote ? ` · ${it.colorNote}` : ""
                        }`}
                        title="คลิกเพื่อขยายดูรูปใหญ่"
                        className="w-10 h-10 mx-auto rounded border border-slate-200 bg-white object-contain p-0.5 cursor-zoom-in"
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
                      ({brandLabel}
                      {it.colorNote ? ` · ${it.colorNote}` : ""})
                    </span>
                  </td>
                  <td className="py-1.5 px-2 border-x border-slate-200 text-slate-600">
                    {it.location || "-"}
                  </td>
                  <td className="py-1.5 px-2 text-right border-x border-slate-200 font-sans tabular-nums font-bold">
                    {it.qtyOnHand} {it.unit}
                  </td>
                  <td className="py-1.5 px-2 border-x border-slate-200"></td>
                  <td className="py-1.5 px-2 border-x border-slate-200"></td>
                </tr>
              );
            })}
          </tbody>
        </table>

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
