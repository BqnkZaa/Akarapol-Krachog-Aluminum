"use client";

import { useEffect, useRef, useState } from "react";
import { useParams } from "next/navigation";
import { Printer, ArrowLeft, Stamp, Minimize2 } from "lucide-react";
import Link from "next/link";
import DocumentA4Sheet, {
  PrintCompany,
  PrintDoc,
} from "@/components/erp/DocumentA4Sheet";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";

export default function PrintDocumentPage() {
  const params = useParams();
  const id = String(params.id);

  const [doc, setDoc] = useState<PrintDoc | null>(null);
  const [company, setCompany] = useState<PrintCompany | null>(null);
  const [loadError, setLoadError] = useState("");
  const [mode, setMode] = useState<"ORIGINAL" | "COPY" | "BOTH">("ORIGINAL");
  const [showStampOnPrint, setShowStampOnPrint] = useState(true);
  const [fitOnePage, setFitOnePage] = useState(false);
  const [printZoom, setPrintZoom] = useState(1);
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
      // Printable A4 height with 8mm top/bottom margins = 281mm (~1062px); target 980px (~259mm) for safe margin
      const nextZoom = measuredPx > 980 ? Math.max(0.55, Number((980 / measuredPx).toFixed(3))) : 1;
      setPrintZoom(nextZoom);
    });
    return () => window.cancelAnimationFrame(raf);
  }, [fitOnePage, doc, mode, showStampOnPrint]);

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    Promise.all([
      fetch(`/api/erp/documents/${id}`, { signal: ac.signal }),
      fetch("/api/erp/company", { signal: ac.signal }),
    ])
      .then(async ([dRes, cRes]) => {
        if (!active) return;
        if (!dRes.ok) {
          const d = await dRes.json().catch(() => ({}));
          if (!active) return;
          setLoadError(
            d.error ||
              (dRes.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงเอกสารนี้"
                : "ไม่พบเอกสารสำหรับพิมพ์")
          );
          return;
        }
        if (!cRes.ok) {
          setLoadError("โหลดข้อมูลบริษัทไม่สำเร็จ");
          return;
        }
        const docJson = await dRes.json();
        const compJson = await cRes.json();
        if (!active) return;
        const loadedDoc = docJson.document as PrintDoc;
        setLoadError("");
        setDoc(loadedDoc);
        setShowStampOnPrint(loadedDoc.showStamp !== false);
        setCompany(compJson.company);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถโหลดเอกสารได้ กรุณาลองใหม่");
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [id]);

  if (loadError) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 p-8 max-w-md w-full text-center space-y-4">
          <p className="text-sm font-bold text-red-700">{loadError}</p>
          <Link
            href="/erp/sales"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            กลับไปหน้ารายการเอกสาร
          </Link>
        </div>
      </div>
    );
  }

  if (!doc || !company) {
    return <div className="p-12 text-center text-sm text-slate-500">กำลังเตรียมเอกสาร A4...</div>;
  }

  return (
    <div className="min-h-screen bg-slate-200 py-6 print:min-h-0 print:bg-white print:py-0">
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

      {/* Print Toolbar (hidden on print) */}
      <div className="max-w-[210mm] mx-auto mb-4 px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-3 print:hidden">
        <div className="flex items-center gap-3">
          <Link href={`/erp/sales/${doc.id}`} className="text-slate-300 hover:text-white inline-flex items-center gap-1 text-xs font-semibold">
            <ArrowLeft className="w-4 h-4" />
            กลับ
          </Link>
          <span className="text-sm font-bold">{doc.docNumber}</span>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => setShowStampOnPrint((v) => !v)}
            className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold border transition-colors ${
              showStampOnPrint
                ? "bg-sky-600/20 border-sky-400/60 text-sky-200 hover:bg-sky-600/30"
                : "bg-slate-800 border-slate-700 text-slate-400 hover:bg-slate-700"
            }`}
          >
            <Stamp className="w-3.5 h-3.5" />
            ลายเซ็น/ตรายาง: {showStampOnPrint ? "แสดง" : "ซ่อน"}
          </button>
          {(["ORIGINAL", "COPY", "BOTH"] as const).map((m) => (
            <button
              key={m}
              type="button"
              onClick={() => setMode(m)}
              className={`px-3 py-1.5 rounded-lg text-xs font-semibold ${
                mode === m ? "bg-blue-600 text-white" : "bg-slate-800 text-slate-300 hover:bg-slate-700"
              }`}
            >
              {m === "ORIGINAL" ? "ต้นฉบับ (1 หน้า)" : m === "COPY" ? "สำเนา (1 หน้า)" : "ต้นฉบับ + สำเนา (2 หน้า)"}
            </button>
          ))}
          <button
            type="button"
            onClick={() => setFitOnePage((v) => !v)}
            title="ย่อสเกลตอนสั่งพิมพ์ให้พอดี 1 หน้ากระดาษ A4"
            className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold border transition-colors ${
              fitOnePage
                ? "bg-amber-500/20 border-amber-400/70 text-amber-200 hover:bg-amber-500/30"
                : "bg-slate-800 border-slate-700 text-slate-300 hover:bg-slate-700"
            }`}
          >
            <Minimize2 className="w-3.5 h-3.5" />
            ย่อพอดี 1 หน้า{fitOnePage && printZoom < 1 ? ` (${Math.round(printZoom * 100)}%)` : ""}
          </button>
          <ShareToLineButtons kind="doc" docId={doc.id} darkToolbar />
          <button
            type="button"
            onClick={() => window.print()}
            className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold"
          >
            <Printer className="w-4 h-4" />
            พิมพ์ / บันทึก PDF
          </button>
        </div>
      </div>

      <div ref={sheetsRef} className="space-y-6 print:space-y-0">
        {(mode === "ORIGINAL" || mode === "BOTH") && (
          <DocumentA4Sheet
            company={company}
            doc={doc}
            copyMode="ORIGINAL"
            showStamp={showStampOnPrint}
          />
        )}
        {(mode === "COPY" || mode === "BOTH") && (
          <DocumentA4Sheet
            company={company}
            doc={doc}
            copyMode="COPY"
            showStamp={showStampOnPrint}
          />
        )}
      </div>
    </div>
  );
}
