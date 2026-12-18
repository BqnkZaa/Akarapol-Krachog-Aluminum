"use client";

import { useEffect, useRef, useState } from "react";
import {
  Check,
  Copy,
  ExternalLink,
  Image as ImageIcon,
  Layers,
  Maximize2,
  Minimize2,
  Package,
  Printer,
  Share2,
} from "lucide-react";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";
import ProjectDocA4Sheet from "@/components/erp/ProjectDocA4Sheet";
import { copyTextReliable } from "@/components/erp/ShareToLineButtons";
import type {
  ProjectShareDocData,
  ProjectShareSections,
} from "@/lib/project-share-builder";

const A4_PX_WIDTH = 794;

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

export default function SharedProjectClient({
  data,
  company,
}: {
  data: ProjectShareDocData;
  company: PrintCompany;
}) {
  const [sections, setSections] = useState<ProjectShareSections>(
    data.defaultSections
  );
  const [bomOnlyMode, setBomOnlyMode] = useState<boolean>(
    !data.defaultSections.includeSummary &&
      !data.defaultSections.includeCutList &&
      !data.defaultSections.includeBarOpt &&
      data.defaultSections.includeBom
  );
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
    if (
      typeof navigator !== "undefined" &&
      /\bLine\//i.test(navigator.userAgent)
    ) {
      setIsLineWebView(true);
    }
    if (typeof window !== "undefined") {
      setExternalUrl(buildExternalBrowserUrl(window.location.href));
      window.addEventListener("resize", updateViewport);
      return () => window.removeEventListener("resize", updateViewport);
    }
  }, []);

  useEffect(() => {
    if (!fitOnePage) {
      setPrintZoom(1);
      return;
    }
    const raf = window.requestAnimationFrame(() => {
      const sheet = sheetsRef.current?.querySelector(
        ".a4-sheet"
      ) as HTMLElement | null;
      if (!sheet) return;
      const measuredPx = sheet.scrollHeight;
      const nextZoom =
        measuredPx > 980
          ? Math.max(0.55, Number((980 / measuredPx).toFixed(3)))
          : 1;
      setPrintZoom(nextZoom);
    });
    return () => window.cancelAnimationFrame(raf);
  }, [fitOnePage, sections, bomOnlyMode]);

  function handleSelectViewMode(nextBomOnly: boolean) {
    setBomOnlyMode(nextBomOnly);
    if (nextBomOnly) {
      setSections((prev) => ({
        ...prev,
        includeSummary: false,
        includeCutList: false,
        includeBarOpt: false,
        includeBom: true,
      }));
    } else {
      setSections((prev) => ({
        ...prev,
        includeSummary: true,
        includeCutList: true,
        includeBarOpt: true,
        includeBom: true,
      }));
    }
  }

  function handleToggleMaterialImages() {
    setSections((prev) => ({
      ...prev,
      includeMaterialImages: !prev.includeMaterialImages,
    }));
  }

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
    const parts = [
      `เอกสารโครงการ — ${data.projectName}`,
      data.customerName ? `ลูกค้า: ${data.customerName}` : "",
      `สรุป: ${data.totalOpenings} รายการ (${data.totalUnits} ชุด) · อลูมิเนียม ${data.totalBars} เส้น · อุปกรณ์ ${data.totalHardwareTypes} รายการ`,
    ].filter(Boolean);
    const text = parts.join("\n");

    if (
      typeof navigator !== "undefined" &&
      typeof navigator.share === "function"
    ) {
      try {
        await navigator.share({ title: data.projectName, text, url: shareUrl });
        return;
      } catch {
        // Fallback to LINE share URL
      }
    }
    const lineUrl = `https://social-plugins.line.me/lineit/share?url=${encodeURIComponent(
      shareUrl
    )}&text=${encodeURIComponent(text)}`;
    window.open(lineUrl, "_blank", "noopener,noreferrer,width=640,height=640");
  }

  function handlePrintOrSavePdf() {
    if (isLineWebView) setShowLinePrintTip(true);
    window.print();
  }

  const effectiveZoom = isNarrowScreen && fitMobile ? mobileScale : 1;

  return (
    <div className="min-h-screen bg-slate-200 py-3 sm:py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
          .a4-sheet { break-after: auto; page-break-after: auto; }
          .a4-zoom-stage { zoom: 1 !important; }
          thead { display: table-header-group; }
          ${
            fitOnePage
              ? `.a4-sheet { zoom: ${printZoom}; min-height: 0 !important; }`
              : ""
          }
        }
      `}</style>

      {/* Top Toolbar (Hidden when printing) */}
      <div className="max-w-[210mm] mx-auto mb-3 sm:mb-4 px-2.5 sm:px-4 print:hidden">
        <div className="px-3.5 sm:px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-2.5 shadow-md">
          <div className="min-w-0">
            <p className="text-[11px] text-slate-300 truncate">
              {company.nameTh}
            </p>
            <p className="text-sm font-extrabold truncate">
              เอกสารโครงการ — {data.projectName}
            </p>
            <p className="text-[11px] text-slate-400">
              {data.totalOpenings} รายการ ({data.totalUnits} ชุด) · อลูมิเนียม{" "}
              {data.totalBars} เส้น · อุปกรณ์ {data.totalHardwareTypes} รายการ
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-1.5 sm:gap-2">
            {/* View Mode Toggle: Full Project vs BOM Only (Section 4) */}
            <div className="inline-flex rounded-lg bg-slate-800 p-0.5 border border-slate-700">
              <button
                type="button"
                onClick={() => handleSelectViewMode(false)}
                className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-bold cursor-pointer transition ${
                  !bomOnlyMode
                    ? "bg-blue-600 text-white"
                    : "text-slate-300 hover:text-white"
                }`}
              >
                <Layers className="w-3.5 h-3.5" />
                ครบทุกหมวด
              </button>
              <button
                type="button"
                onClick={() => handleSelectViewMode(true)}
                className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-bold cursor-pointer transition ${
                  bomOnlyMode
                    ? "bg-blue-600 text-white"
                    : "text-slate-300 hover:text-white"
                }`}
              >
                <Package className="w-3.5 h-3.5" />
                เฉพาะวัสดุรวม (หมวด 4)
              </button>
            </div>

            {/* Material Images Toggle */}
            <button
              type="button"
              onClick={handleToggleMaterialImages}
              className={`inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg text-xs font-bold border cursor-pointer transition ${
                sections.includeMaterialImages
                  ? "bg-emerald-600 border-emerald-500 text-white"
                  : "bg-slate-800 border-slate-700 text-slate-300 hover:text-white"
              }`}
              title="เปิด/ปิด การแสดงรูปหน้าตัดเส้นอลูมิเนียมและรูปสินค้าอุปกรณ์"
            >
              <ImageIcon className="w-3.5 h-3.5" />
              {sections.includeMaterialImages
                ? "แสดงรูปเส้น & อุปกรณ์"
                : "ซ่อนรูป"}
            </button>

            {/* Fit 1 Page Toggle */}
            <button
              type="button"
              onClick={() => setFitOnePage((v) => !v)}
              className={`inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg text-xs font-bold border cursor-pointer transition ${
                fitOnePage
                  ? "bg-amber-500 border-amber-400 text-slate-950"
                  : "bg-slate-800 border-slate-700 text-slate-200 hover:bg-slate-700"
              }`}
              title="ย่อสเกลให้พอดี 1 หน้ากระดาษ A4 ตอนสั่งพิมพ์"
            >
              <Minimize2 className="w-3.5 h-3.5" />
              ย่อพอดี 1 หน้า
            </button>

            {isNarrowScreen && (
              <button
                type="button"
                onClick={() => setFitMobile((v) => !v)}
                className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 border border-slate-700 text-xs font-semibold text-white cursor-pointer"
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
              onClick={() => void handleCopyLink()}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 border border-slate-700 text-xs font-bold text-white cursor-pointer"
            >
              {copied ? (
                <>
                  <Check className="w-3.5 h-3.5 text-emerald-400" />
                  คัดลอกลิงก์แล้ว!
                </>
              ) : (
                <>
                  <Copy className="w-3.5 h-3.5" />
                  คัดลอกลิงก์ (LINE / LINE@)
                </>
              )}
            </button>

            <button
              type="button"
              onClick={() => void handleShareLine()}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-extrabold cursor-pointer"
            >
              <Share2 className="w-3.5 h-3.5" />
              แชร์เข้า LINE
            </button>

            <button
              type="button"
              onClick={handlePrintOrSavePdf}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-extrabold cursor-pointer"
            >
              <Printer className="w-3.5 h-3.5" />
              พิมพ์ / บันทึก PDF
            </button>
          </div>
        </div>

        {(isLineWebView || showLinePrintTip) && externalUrl && (
          <div className="mt-2 px-3.5 py-2.5 rounded-xl bg-amber-50 border border-amber-300 text-amber-950 text-xs flex flex-wrap items-center justify-between gap-2">
            <span>
              หากเปิดผ่านแอป LINE และกดบันทึก PDF ไม่ขึ้น ให้กดเปิดในเบราว์เซอร์ (Chrome / Safari)
            </span>
            <a
              href={externalUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-amber-600 hover:bg-amber-700 text-white font-bold text-[11px]"
            >
              <ExternalLink className="w-3 h-3" />
              เปิดในเบราว์เซอร์
            </a>
          </div>
        )}
      </div>

      {/* A4 Sheet Stage */}
      <div
        ref={sheetsRef}
        className="w-full overflow-x-auto pb-8 print:overflow-visible print:pb-0"
      >
        <div
          className="a4-zoom-stage mx-auto"
          style={
            effectiveZoom < 1
              ? {
                  zoom: effectiveZoom,
                  width: `${A4_PX_WIDTH}px`,
                }
              : undefined
          }
        >
          <ProjectDocA4Sheet
            company={company}
            data={data}
            sections={sections}
          />
        </div>
      </div>
    </div>
  );
}
