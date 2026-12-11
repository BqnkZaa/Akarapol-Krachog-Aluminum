"use client";

import { useState } from "react";
import { Check, Copy, Printer, Share2 } from "lucide-react";
import DocumentA4Sheet, {
  PrintCompany,
  PrintDoc,
} from "@/components/erp/DocumentA4Sheet";
import { DOC_TYPE_META } from "@/components/erp/erp-labels";
import { formatMoney } from "@/lib/erp-calc";

export default function SharedDocClient({
  doc,
  company,
}: {
  doc: PrintDoc;
  company: PrintCompany;
}) {
  const [mode, setMode] = useState<"ORIGINAL" | "COPY" | "BOTH">("ORIGINAL");
  const [copied, setCopied] = useState(false);
  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;

  async function handleCopyLink() {
    try {
      await navigator.clipboard.writeText(window.location.href);
      setCopied(true);
      setTimeout(() => setCopied(false), 2500);
    } catch {
      // Fallback
    }
  }

  async function handleShareLine() {
    const shareUrl = window.location.href;
    const text = `${meta.th} ${doc.docNumber} — ${doc.customerName} (ยอดสุทธิ ฿${formatMoney(doc.grandTotal)})`;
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

  return (
    <div className="min-h-screen bg-slate-200 py-4 sm:py-6 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4; margin: 10mm; }
          .a4-sheet { page-break-after: always; }
          .a4-sheet:last-child { page-break-after: auto; }
        }
      `}</style>

      {/* Top Action Bar (hidden when printing to PDF) */}
      <div className="max-w-[210mm] mx-auto mb-4 px-3 sm:px-4 print:hidden">
        <div className="px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-3 shadow-md">
          <div className="min-w-0">
            <p className="text-[11px] text-slate-300 truncate">{company.nameTh}</p>
            <p className="text-sm font-bold truncate">
              {meta.th} · {doc.docNumber}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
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
              onClick={() => window.print()}
              className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold cursor-pointer"
            >
              <Printer className="w-4 h-4" />
              พิมพ์ / บันทึก PDF
            </button>
          </div>
        </div>
        <p className="text-[11px] text-slate-600 mt-2 text-center sm:text-right">
          คลิกหรือแตะที่รูปแบบบานในตารางเพื่อขยายดูรูปใหญ่ได้ทันที
        </p>
      </div>

      {/* Responsive Scroll Wrapper on Mobile + Exact A4 on Desktop/Print */}
      <div className="overflow-x-auto px-2 sm:px-4 print:overflow-visible print:px-0">
        <div className="space-y-6 print:space-y-0 min-w-[210mm] print:min-w-0">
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
