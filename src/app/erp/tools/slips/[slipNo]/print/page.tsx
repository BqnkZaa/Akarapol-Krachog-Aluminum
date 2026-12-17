"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useParams } from "next/navigation";
import { ArrowLeft, Check, Copy, Minimize2, Printer, Share2 } from "lucide-react";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";
import ToolSlipA4Sheet, {
  type ToolSlipLineDto,
} from "@/components/erp/ToolSlipA4Sheet";
import { copyTextReliable } from "@/components/erp/ShareToLineButtons";

const FALLBACK_COMPANY: PrintCompany = {
  nameTh: "บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
  nameEn: "AKARAPOL KRACHOG ALUMINUM CO., LTD.",
  branchName: "สำนักงานใหญ่",
  taxId: "0135565024403",
  addressTh: "43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170",
  addressEn: "43/19 Moo 3, Bueng Ka Sam, Nong Suea, Pathum Thani 12170, Thailand",
  phone: "",
  email: "",
  logoUrl: "/downloads/app-logo-3d.png",
  stampUrl: null,
  signatureUrl: null,
  bankInfo: "",
};

export default function ToolSlipPrintPage() {
  const params = useParams<{ slipNo: string }>();
  const slipNoParam = decodeURIComponent(String(params?.slipNo ?? "")).trim();

  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [slipNo, setSlipNo] = useState(slipNoParam);
  const [lines, setLines] = useState<ToolSlipLineDto[]>([]);
  const [company, setCompany] = useState<PrintCompany>(FALLBACK_COMPANY);
  const [mode, setMode] = useState<"ORIGINAL" | "COPY" | "BOTH">("ORIGINAL");
  const [fitOnePage, setFitOnePage] = useState(false);
  const [printZoom, setPrintZoom] = useState(1);
  const [sharing, setSharing] = useState(false);
  const [copied, setCopied] = useState(false);
  const sheetsRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!fitOnePage) {
      setPrintZoom(1);
      return;
    }
    const raf = window.requestAnimationFrame(() => {
      const sheet = sheetsRef.current?.querySelector(".a4-sheet") as HTMLElement | null;
      if (!sheet) return;
      const measuredPx = sheet.scrollHeight;
      const nextZoom = measuredPx > 980 ? Math.max(0.55, Number((980 / measuredPx).toFixed(3))) : 1;
      setPrintZoom(nextZoom);
    });
    return () => window.cancelAnimationFrame(raf);
  }, [fitOnePage, lines, mode]);

  useEffect(() => {
    if (!slipNoParam) return;
    let active = true;
    (async () => {
      setLoading(true);
      setError("");
      try {
        const res = await fetch(
          `/api/erp/tools/slips/${encodeURIComponent(slipNoParam)}`,
          { cache: "no-store" }
        );
        const data = await res.json();
        if (!res.ok) {
          throw new Error(data?.error || "โหลดใบเบิกเครื่องมือไม่สำเร็จ");
        }
        if (!active) return;
        setSlipNo(data.slipNo || slipNoParam);
        setLines(Array.isArray(data.items) ? data.items : []);
        if (data.company) {
          setCompany({
            ...FALLBACK_COMPANY,
            ...data.company,
            logoUrl: data.company.logoUrl || FALLBACK_COMPANY.logoUrl,
          });
        }
      } catch (e) {
        if (active) {
          setError(e instanceof Error ? e.message : "โหลดใบเบิกเครื่องมือไม่สำเร็จ");
        }
      } finally {
        if (active) setLoading(false);
      }
    })();
    return () => {
      active = false;
    };
  }, [slipNoParam]);

  async function handleCopyShareLink() {
    if (!slipNo || sharing) return;
    setSharing(true);
    try {
      const res = await fetch(
        `/api/erp/share-link?kind=tool_slip&slipNo=${encodeURIComponent(slipNo)}`
      );
      const data = await res.json();
      if (!res.ok || !data.shareUrl) {
        throw new Error(data?.error || "สร้างลิงก์แชร์ไม่สำเร็จ");
      }
      const ok = await copyTextReliable(data.shareUrl);
      if (ok) {
        setCopied(true);
        setTimeout(() => setCopied(false), 2500);
      }
    } catch (e) {
      alert(e instanceof Error ? e.message : "สร้างลิงก์แชร์ไม่สำเร็จ");
    } finally {
      setSharing(false);
    }
  }

  async function handleShareLine() {
    if (!slipNo || sharing) return;
    setSharing(true);
    try {
      const res = await fetch(
        `/api/erp/share-link?kind=tool_slip&slipNo=${encodeURIComponent(slipNo)}`
      );
      const data = await res.json();
      if (!res.ok || !data.shareUrl) {
        throw new Error(data?.error || "สร้างลิงก์แชร์ไม่สำเร็จ");
      }
      const lineUrl = `https://social-plugins.line.me/lineit/share?url=${encodeURIComponent(
        data.shareUrl
      )}&text=${encodeURIComponent(data.shareText || `ใบเบิกเครื่องมือ ${slipNo}`)}`;
      window.open(lineUrl, "_blank", "noopener,noreferrer,width=640,height=640");
    } catch (e) {
      alert(e instanceof Error ? e.message : "แชร์ LINE ไม่สำเร็จ");
    } finally {
      setSharing(false);
    }
  }

  if (loading) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6 text-slate-600 text-sm">
        กำลังโหลดใบเบิก-คืนเครื่องมือช่าง...
      </div>
    );
  }

  if (error || lines.length === 0) {
    return (
      <div className="min-h-screen bg-slate-100 flex flex-col items-center justify-center p-6 gap-4">
        <p className="text-red-600 font-bold text-sm">{error || "ไม่พบใบเบิกเครื่องมือนี้"}</p>
        <Link
          href="/erp/tools"
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg bg-slate-900 text-white text-xs font-bold"
        >
          <ArrowLeft className="w-4 h-4" />
          กลับไปหน้าสต๊อกเครื่องมือช่าง
        </Link>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-slate-200 py-4 sm:py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
          ${
            mode === "BOTH"
              ? `.a4-sheet { break-after: page; page-break-after: always; }
                 .a4-sheet:last-of-type { break-after: auto; page-break-after: auto; }`
              : `.a4-sheet { break-after: auto; page-break-after: auto; }`
          }
          ${
            fitOnePage
              ? `.a4-sheet { zoom: ${printZoom}; min-height: 0 !important; }`
              : ""
          }
        }
      `}</style>

      <div className="max-w-[210mm] mx-auto mb-4 px-3 sm:px-0 print:hidden">
        <div className="px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-3 shadow-md">
          <div className="flex items-center gap-3 min-w-0">
            <Link
              href="/erp/tools"
              className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-xs font-semibold"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              กลับ
            </Link>
            <div className="min-w-0">
              <p className="text-[11px] text-slate-300 truncate">ใบเบิก-คืนเครื่องมือช่าง</p>
              <p className="text-sm font-bold truncate">
                {slipNo} · {lines.length} รายการ
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {(["ORIGINAL", "COPY", "BOTH"] as const).map((m) => (
              <button
                key={m}
                type="button"
                onClick={() => setMode(m)}
                className={`px-2.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer ${
                  mode === m
                    ? "bg-amber-600 text-white"
                    : "bg-slate-800 text-slate-300 hover:bg-slate-700"
                }`}
              >
                {m === "ORIGINAL" ? "ต้นฉบับ" : m === "COPY" ? "สำเนา" : "2 หน้า"}
              </button>
            ))}

            <button
              type="button"
              onClick={() => setFitOnePage((v) => !v)}
              title="ย่อสเกลตอนสั่งพิมพ์ให้พอดี 1 หน้ากระดาษ A4"
              className={`inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg text-xs font-semibold border cursor-pointer ${
                fitOnePage
                  ? "bg-amber-500/20 border-amber-400/70 text-amber-200 hover:bg-amber-500/30"
                  : "bg-slate-800 border-slate-700 text-slate-300 hover:bg-slate-700"
              }`}
            >
              <Minimize2 className="w-3.5 h-3.5" />
              ย่อพอดี 1 หน้า{fitOnePage && printZoom < 1 ? ` (${Math.round(printZoom * 100)}%)` : ""}
            </button>

            <button
              type="button"
              onClick={() => void handleCopyShareLink()}
              disabled={sharing}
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
              disabled={sharing}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
            >
              <Share2 className="w-3.5 h-3.5" />
              แชร์ LINE
            </button>

            <button
              type="button"
              onClick={() => window.print()}
              className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold cursor-pointer"
            >
              <Printer className="w-4 h-4" />
              พิมพ์ / บันทึก PDF
            </button>
          </div>
        </div>
      </div>

      <div ref={sheetsRef} className="space-y-6 print:space-y-0 px-2 sm:px-0 print:px-0">
        {(mode === "ORIGINAL" || mode === "BOTH") && (
          <ToolSlipA4Sheet
            company={company}
            slipNo={slipNo}
            lines={lines}
            copyMode="ORIGINAL"
          />
        )}
        {(mode === "COPY" || mode === "BOTH") && (
          <ToolSlipA4Sheet
            company={company}
            slipNo={slipNo}
            lines={lines}
            copyMode="COPY"
          />
        )}
      </div>
    </div>
  );
}
