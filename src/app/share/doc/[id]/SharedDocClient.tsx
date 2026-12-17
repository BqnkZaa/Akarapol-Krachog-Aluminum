"use client";

import { useEffect, useRef, useState } from "react";
import {
  Check,
  Copy,
  ExternalLink,
  Maximize2,
  Minimize2,
  Printer,
  Share2,
} from "lucide-react";
import DocumentA4Sheet, {
  PrintCompany,
  PrintDoc,
} from "@/components/erp/DocumentA4Sheet";
import { copyTextReliable } from "@/components/erp/ShareToLineButtons";
import { DOC_TYPE_META, isNonFinancialDocType } from "@/components/erp/erp-labels";
import { formatMoney } from "@/lib/erp-calc";

const A4_PX_WIDTH = 794; // 210mm @ 96 DPI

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

export default function SharedDocClient({
  doc,
  company,
}: {
  doc: PrintDoc;
  company: PrintCompany;
}) {
  const [mode, setMode] = useState<"ORIGINAL" | "COPY" | "BOTH">("ORIGINAL");
  const [fitOnePage, setFitOnePage] = useState(false);
  const [printZoom, setPrintZoom] = useState(1);
  const sheetsRef = useRef<HTMLDivElement | null>(null);
  const [copied, setCopied] = useState(false);
  const [fitMobile, setFitMobile] = useState(true);
  const [mobileScale, setMobileScale] = useState(1);
  const [isNarrowScreen, setIsNarrowScreen] = useState(false);
  const [isLineWebView, setIsLineWebView] = useState(false);
  const [externalUrl, setExternalUrl] = useState("");
  const [showLinePrintTip, setShowLinePrintTip] = useState(false);
  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;

  useEffect(() => {
    function updateViewport() {
      if (typeof window === "undefined") return;
      const vw = window.innerWidth;
      if (vw > 0 && vw < 820) {
        setIsNarrowScreen(true);
        const target = Math.max(0.36, Math.min(1, (vw - 16) / A4_PX_WIDTH));
        setMobileScale(Number(target.toFixed(3)));
      } else {
        setIsNarrowScreen(false);
        setMobileScale(1);
      }
    }
    updateViewport();
    if (typeof navigator !== "undefined" && /\bLine\//i.test(navigator.userAgent)) {
      setIsLineWebView(true);
    }
    if (typeof window !== "undefined") {
      setExternalUrl(buildExternalBrowserUrl(window.location.href));
      window.addEventListener("resize", updateViewport);
      return () => window.removeEventListener("resize", updateViewport);
    }
  }, []);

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
    const text = isNonFinancialDocType(doc.docType)
      ? `${meta.th} ${doc.docNumber} — ${doc.customerName}${doc.projectName ? ` (${doc.projectName})` : ""}`
      : `${meta.th} ${doc.docNumber} — ${doc.customerName} (ยอดสุทธิ ฿${formatMoney(doc.grandTotal)})`;
    if (typeof navigator !== "undefined" && typeof navigator.share === "function") {
      try {
        await navigator.share({ title: text, text, url: shareUrl });
        return;
      } catch {
        // User dismissed or unsupported -> fall through to LINE Social Share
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
  }, [fitOnePage, doc, mode]);

  const effectiveZoom = isNarrowScreen && fitMobile ? mobileScale : 1;

  return (
    <div className="min-h-screen bg-slate-200 py-3 sm:py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
          ${
            mode === "BOTH"
              ? `.a4-sheet { break-after: page; page-break-after: always; }
                 .a4-sheet:last-of-type { break-after: auto; page-break-after: auto; }`
              : `.a4-sheet { break-after: auto; page-break-after: auto; }`
          }
          .a4-zoom-stage { zoom: 1 !important; }
          ${
            fitOnePage
              ? `.a4-sheet { zoom: ${printZoom}; min-height: 0 !important; }`
              : ""
          }
        }
      `}</style>

      {/* Top Action Bar (hidden when printing to PDF) */}
      <div className="max-w-[210mm] mx-auto mb-3 sm:mb-4 px-2.5 sm:px-4 print:hidden">
        <div className="px-3.5 sm:px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-2.5 shadow-md">
          <div className="min-w-0">
            <p className="text-[11px] text-slate-300 truncate">{company.nameTh}</p>
            <p className="text-sm font-bold truncate">
              {meta.th} · {doc.docNumber}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-1.5 sm:gap-2">
            {(["ORIGINAL", "COPY", "BOTH"] as const).map((m) => (
              <button
                key={m}
                type="button"
                onClick={() => setMode(m)}
                className={`px-2.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer ${
                  mode === m
                    ? "bg-blue-600 text-white"
                    : "bg-slate-800 text-slate-300 hover:bg-slate-700"
                }`}
              >
                {m === "ORIGINAL" ? "ต้นฉบับ" : m === "COPY" ? "สำเนา" : "2 หน้า"}
              </button>
            ))}

            {isNarrowScreen && (
              <button
                type="button"
                onClick={() => setFitMobile((v) => !v)}
                className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-sky-300 text-xs font-semibold cursor-pointer"
              >
                {fitMobile ? (
                  <>
                    <Maximize2 className="w-3.5 h-3.5" />
                    ขยาย 100%
                  </>
                ) : (
                  <>
                    <Minimize2 className="w-3.5 h-3.5" />
                    พอดีจอ
                  </>
                )}
              </button>
            )}

            <button
              type="button"
              onClick={() => setFitOnePage((v) => !v)}
              title="ย่อสเกลตอนสั่งพิมพ์ให้พอดี 1 หน้ากระดาษ A4"
              className={`inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg text-xs font-semibold border cursor-pointer ${
                fitOnePage
                  ? "bg-amber-500/20 border-amber-400/70 text-amber-200 hover:bg-amber-500/30"
                  : "bg-slate-800 border-slate-700 text-slate-300 hover:bg-slate-700"
              }`}
            >
              <Minimize2 className="w-3.5 h-3.5" />
              พอดี 1 หน้า
            </button>

            <button
              type="button"
              onClick={() => void handleCopyLink()}
              className="inline-flex items-center gap-1.5 px-2.5 sm:px-3 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-white text-xs font-semibold cursor-pointer"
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
              className="inline-flex items-center gap-1.5 px-2.5 sm:px-3 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
            >
              <Share2 className="w-3.5 h-3.5" />
              แชร์ LINE
            </button>

            <button
              type="button"
              onClick={handlePrintOrSavePdf}
              className="inline-flex items-center gap-1.5 px-3 sm:px-3.5 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold cursor-pointer"
            >
              <Printer className="w-4 h-4" />
              พิมพ์ / บันทึก PDF
            </button>
          </div>
        </div>

        {(isLineWebView || showLinePrintTip) && externalUrl && (
          <div className="mt-2 rounded-xl bg-sky-50 border border-sky-200 px-3 py-2 flex flex-wrap items-center justify-between gap-2 text-xs text-sky-950">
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

        <p className="text-[11px] text-slate-600 mt-1.5 text-center sm:text-right">
          คลิกหรือแตะที่รูปแบบบานในตารางเพื่อขยายดูรูปใหญ่ได้ทันที
        </p>
      </div>

      {/* Auto-Fit on Mobile + Exact 210mm A4 on Desktop & Print */}
      <div className="overflow-x-auto px-2 sm:px-4 print:overflow-visible print:px-0">
        <div
          ref={sheetsRef}
          className="a4-zoom-stage space-y-6 print:space-y-0 mx-auto w-fit print:w-auto"
          style={effectiveZoom < 1 ? { zoom: effectiveZoom } : undefined}
        >
          {(mode === "ORIGINAL" || mode === "BOTH") && (
            <DocumentA4Sheet
              company={company}
              doc={doc}
              copyMode="ORIGINAL"
              showStamp={doc.showStamp !== false}
            />
          )}
          {(mode === "COPY" || mode === "BOTH") && (
            <DocumentA4Sheet
              company={company}
              doc={doc}
              copyMode="COPY"
              showStamp={doc.showStamp !== false}
            />
          )}
        </div>
      </div>
    </div>
  );
}
