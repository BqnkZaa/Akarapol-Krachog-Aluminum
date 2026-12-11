"use client";

import { useEffect, useState } from "react";
import { useParams } from "next/navigation";
import { Printer, ArrowLeft, Stamp } from "lucide-react";
import Link from "next/link";
import { formatMoney, formatThaiDate, round2 } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { DOC_TYPE_META } from "@/components/erp/erp-labels";

interface PrintCompany {
  nameTh: string;
  nameEn: string;
  branchName: string;
  taxId: string;
  addressTh: string;
  addressEn: string;
  phone: string;
  email: string;
  logoUrl: string;
  stampUrl?: string | null;
  signatureUrl?: string | null;
  bankInfo: string;
}

interface PrintDoc {
  id: string;
  docType: string;
  docNumber: string;
  issueDate: string;
  dueDate: string;
  referenceNo: string;
  customerName: string;
  customerTaxId: string;
  customerBranch: string;
  customerAddress: string;
  customerPhone: string;
  projectName: string;
  installmentLabel: string;
  vatMode: string;
  vatRate: number;
  discountType?: string;
  discountValue?: number;
  subtotal: number;
  discountAmount: number;
  afterDiscount?: number;
  priceBeforeVat: number;
  vatAmount: number;
  grandTotal: number;
  whtEnabled: boolean;
  whtRate: number;
  whtAmount: number;
  netPayable: number;
  bahtText: string;
  showStamp?: boolean;
  notes: string;
  paymentTerms: string;
  items: {
    id: string;
    itemCode: string;
    description: string;
    subText: string;
    imageUrl?: string;
    quantity: number;
    unit: string;
    unitPrice: number;
    discount: number;
    lineTotal: number;
  }[];
}

function DocumentA4Sheet({
  company,
  doc,
  copyMode,
  showStamp,
}: {
  company: PrintCompany;
  doc: PrintDoc;
  copyMode: "ORIGINAL" | "COPY";
  showStamp: boolean;
}) {
  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
  const isOriginal = copyMode === "ORIGINAL";
  const hasLineDiscount = doc.items.some((it) => it.discount > 0);
  const hasItemImages = doc.items.some((it) => Boolean(normalizeWebImageUrl(it.imageUrl)));
  const afterDiscount =
    doc.afterDiscount !== undefined
      ? doc.afterDiscount
      : round2(Math.max(0, doc.subtotal - doc.discountAmount));

  return (
    <div className="a4-sheet bg-white text-slate-900 w-[210mm] min-h-[297mm] print:w-auto print:min-h-[275mm] mx-auto p-[12mm] print:p-0 shadow-lg print:shadow-none print:m-0 flex flex-col justify-between text-[12px] leading-snug">
      <div className="space-y-4">
        {/* Top Brand + Doc Title Banner */}
        <div className="flex items-start justify-between gap-4 pb-3 border-b-2" style={{ borderColor: meta.accentHex }}>
          <div className="flex items-start gap-3">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={company.logoUrl || "/downloads/app-logo-3d.png"}
              alt="Logo"
              data-no-zoom="true"
              className="w-16 h-16 object-contain rounded-lg border border-slate-200 p-1 shrink-0"
            />
            <div>
              <h1 className="text-[15px] font-bold text-slate-900">{company.nameTh}</h1>
              <p className="text-[11px] font-semibold text-slate-600">{company.nameEn}</p>
              <p className="text-[11px] text-slate-700 mt-0.5">{company.addressTh}</p>
              {company.addressEn && <p className="text-[10px] text-slate-500">{company.addressEn}</p>}
              <p className="text-[11px] text-slate-700 mt-0.5">
                เลขประจำตัวผู้เสียภาษี {company.taxId} ({company.branchName})
                {company.phone ? ` · โทร. ${company.phone}` : ""}
              </p>
            </div>
          </div>

          <div className="text-right shrink-0">
            <div
              className="inline-block px-3 py-1 rounded text-white text-[11px] font-bold mb-1.5"
              style={{ backgroundColor: isOriginal ? meta.accentHex : "#64748B" }}
            >
              {isOriginal ? "ต้นฉบับ / ORIGINAL" : "สำเนา / COPY"}
            </div>
            <h2 className="text-[18px] font-bold leading-tight" style={{ color: meta.accentHex }}>
              {meta.th}
            </h2>
            <p className="text-[11px] font-bold tracking-wide text-slate-500">{meta.en}</p>
          </div>
        </div>

        {/* Customer & Metadata Grid */}
        <div className="grid grid-cols-12 gap-4">
          <div className="col-span-7 rounded-lg border border-slate-200 p-3 space-y-1">
            <p className="text-[10px] font-bold uppercase text-slate-400">
              {doc.docType === "PO" ? "ผู้ขาย / Vendor" : "ลูกค้า / Customer"}
            </p>
            <p className="font-bold text-[13px] text-slate-900">{doc.customerName}</p>
            <p className="text-[11px] text-slate-700">{doc.customerAddress || "-"}</p>
            <p className="text-[11px] text-slate-700">
              เลขประจำตัวผู้เสียภาษี: {doc.customerTaxId || "-"}{" "}
              {doc.customerBranch ? `(${doc.customerBranch})` : ""}
            </p>
            {doc.customerPhone && <p className="text-[11px] text-slate-700">โทร: {doc.customerPhone}</p>}
          </div>

          <div className="col-span-5 rounded-lg border border-slate-200 p-3 space-y-1 text-[11px]">
            <div className="flex justify-between">
              <span className="text-slate-500 font-semibold">เลขที่ / No.:</span>
              <span className="font-bold font-mono">{doc.docNumber}</span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-500 font-semibold">วันที่ / Date:</span>
              <span className="font-semibold">{formatThaiDate(doc.issueDate)}</span>
            </div>
            {doc.dueDate && (
              <div className="flex justify-between">
                <span className="text-slate-500 font-semibold">ครบกำหนด / Due:</span>
                <span>{formatThaiDate(doc.dueDate)}</span>
              </div>
            )}
            {doc.referenceNo && (
              <div className="flex justify-between">
                <span className="text-slate-500 font-semibold">อ้างอิง / Ref.:</span>
                <span className="font-mono">{doc.referenceNo}</span>
              </div>
            )}
            {doc.projectName && (
              <div className="flex justify-between gap-2">
                <span className="text-slate-500 font-semibold shrink-0">โครงการ:</span>
                <span className="text-right truncate">{doc.projectName}</span>
              </div>
            )}
            {doc.installmentLabel && (
              <div className="pt-1 border-t border-slate-100 text-right font-bold" style={{ color: meta.accentHex }}>
                {doc.installmentLabel}
              </div>
            )}
          </div>
        </div>

        {/* Items Table */}
        <table className="w-full border-collapse">
          <thead>
            <tr style={{ backgroundColor: meta.accentHex }} className="text-white text-[11px]">
              <th className="py-2 px-2 text-center w-9 border border-slate-300">#</th>
              {hasItemImages && (
                <th className="py-2 px-1.5 text-center w-[68px] border border-slate-300">รูปแบบ</th>
              )}
              <th className="py-2 px-2 text-left border border-slate-300">รายละเอียด / Description</th>
              <th className="py-2 px-2 text-right w-20 border border-slate-300">จำนวน</th>
              <th className="py-2 px-2 text-right w-26 border border-slate-300">ราคาต่อหน่วย</th>
              {hasLineDiscount && (
                <th className="py-2 px-2 text-right w-22 border border-slate-300">ส่วนลด</th>
              )}
              <th className="py-2 px-2 text-right w-28 border border-slate-300">จำนวนเงิน (บาท)</th>
            </tr>
          </thead>
          <tbody>
            {doc.items.map((it, idx) => {
              const imgSrc = normalizeWebImageUrl(it.imageUrl);
              return (
                <tr key={it.id} className={`break-inside-avoid ${idx % 2 === 1 ? "bg-slate-50/70" : ""}`}>
                  <td className="py-2 px-2 text-center border border-slate-200 align-top">
                    {idx + 1}
                  </td>
                  {hasItemImages && (
                    <td className="py-1.5 px-1.5 text-center border border-slate-200 align-top">
                      {imgSrc ? (
                        <div
                          data-zoomable-wrap="true"
                          title="คลิกเพื่อขยายดูรูปใหญ่"
                          className="w-[56px] h-[56px] mx-auto rounded-md border border-slate-200 hover:border-blue-400 bg-white p-1 flex items-center justify-center overflow-hidden cursor-zoom-in transition-colors"
                        >
                          {/* eslint-disable-next-line @next/next/no-img-element */}
                          <img
                            src={imgSrc}
                            alt={it.description}
                            data-zoomable="true"
                            data-zoom-title={it.description}
                            data-zoom-subtitle={it.subText ? it.subText.split("\n")[0] : ""}
                            className="max-w-full max-h-full object-contain cursor-zoom-in"
                          />
                        </div>
                      ) : (
                        <span className="text-[10px] text-slate-300">—</span>
                      )}
                    </td>
                  )}
                  <td className="py-2 px-2 border border-slate-200 align-top">
                    <p className="font-semibold text-slate-900">{it.description}</p>
                    {it.subText && (
                      <p className="text-[10.5px] text-slate-600 mt-0.5 whitespace-pre-line leading-snug">
                        {it.subText}
                      </p>
                    )}
                  </td>
                  <td className="py-2 px-2 text-right border border-slate-200 align-top whitespace-nowrap font-sans tabular-nums">
                    {it.quantity} {it.unit}
                  </td>
                  <td className="py-2 px-2 text-right border border-slate-200 align-top font-sans tabular-nums">
                    {formatMoney(it.unitPrice)}
                  </td>
                  {hasLineDiscount && (
                    <td className="py-2 px-2 text-right border border-slate-200 align-top font-sans tabular-nums text-red-700">
                      {it.discount > 0 ? `-${formatMoney(it.discount)}` : "-"}
                    </td>
                  )}
                  <td className="py-2 px-2 text-right border border-slate-200 align-top font-sans tabular-nums font-semibold">
                    {formatMoney(it.lineTotal)}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>

        {/* Totals & Baht Text */}
        <div className="grid grid-cols-12 gap-4 items-start break-inside-avoid">
          <div className="col-span-7 space-y-2">
            <div className="rounded-lg bg-slate-100 px-3 py-2 text-center font-bold text-[12px] text-slate-800 border border-slate-200">
              ( {doc.bahtText} )
            </div>
            {doc.paymentTerms && (
              <div className="text-[11px]">
                <span className="font-bold">เงื่อนไขการชำระเงิน: </span>
                <span>{doc.paymentTerms}</span>
              </div>
            )}
            {company.bankInfo && (
              <div className="text-[11px] bg-blue-50/60 border border-blue-100 rounded-lg p-2">
                <p className="font-bold text-blue-900">ช่องทางโอนเงิน / Bank Transfer</p>
                <p className="whitespace-pre-line text-slate-700">{company.bankInfo}</p>
              </div>
            )}
            {doc.notes && (
              <div className="text-[11px] text-slate-600">
                <span className="font-bold text-slate-700">หมายเหตุ: </span>
                {doc.notes}
              </div>
            )}
          </div>

          <div className="col-span-5 border border-slate-200 rounded-lg overflow-hidden text-[11.5px]">
            <div className="divide-y divide-slate-200">
              <div className="flex justify-between px-3 py-1.5">
                <span className="text-slate-600">รวมเป็นเงิน</span>
                <span className="font-sans tabular-nums">฿{formatMoney(doc.subtotal)}</span>
              </div>
              {doc.discountAmount > 0 && (
                <div className="flex justify-between px-3 py-1.5 text-red-700">
                  <span>
                    ส่วนลด
                    {doc.discountType === "PERCENT" && doc.discountValue
                      ? ` (${doc.discountValue}%)`
                      : ""}
                  </span>
                  <span className="font-sans tabular-nums">-฿{formatMoney(doc.discountAmount)}</span>
                </div>
              )}
              <div className="flex justify-between px-3 py-1.5">
                <span className="text-slate-600">จำนวนเงินหลังหักส่วนลด</span>
                <span className="font-sans tabular-nums">฿{formatMoney(afterDiscount)}</span>
              </div>
              {doc.vatMode === "INCLUDE_VAT" && (
                <div className="flex justify-between px-3 py-1.5 text-[10.5px] text-slate-500">
                  <span>มูลค่าก่อนภาษีมูลค่าเพิ่ม</span>
                  <span className="font-sans tabular-nums">฿{formatMoney(doc.priceBeforeVat)}</span>
                </div>
              )}
              <div className="flex justify-between px-3 py-1.5">
                <span className="text-slate-600">
                  ภาษีมูลค่าเพิ่ม {doc.vatMode === "NO_VAT" ? 0 : doc.vatRate}%
                </span>
                <span className="font-sans tabular-nums">฿{formatMoney(doc.vatAmount)}</span>
              </div>
              <div
                className="flex justify-between px-3 py-2 font-bold text-[13px] text-white"
                style={{ backgroundColor: meta.accentHex }}
              >
                <span>รวมทั้งสิ้น</span>
                <span className="font-sans tabular-nums">฿{formatMoney(doc.grandTotal)}</span>
              </div>
              {doc.whtEnabled && (
                <>
                  <div className="flex justify-between px-3 py-1.5 text-amber-800 font-semibold bg-amber-50/50">
                    <span>ภาษีหัก ณ ที่จ่าย {doc.whtRate}%</span>
                    <span className="font-sans tabular-nums">-฿{formatMoney(doc.whtAmount)}</span>
                  </div>
                  <div className="flex justify-between px-3 py-1.5 font-bold text-emerald-800 bg-emerald-50/60">
                    <span>ยอดชำระ</span>
                    <span className="font-sans tabular-nums">฿{formatMoney(doc.netPayable)}</span>
                  </div>
                </>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Signature Footer */}
      <div className="pt-8 grid grid-cols-3 gap-6 text-center text-[11px] break-inside-avoid">
        <div className="flex flex-col justify-between">
          <p className="font-semibold text-slate-700">ผู้รับสินค้า / ลูกค้าอนุมัติ</p>
          <div className="h-16" />
          <div className="border-t border-slate-400 pt-1.5">
            <p>( .................................................... )</p>
            <p className="text-[10px] text-slate-500 mt-0.5">วันที่ ........ / ........ / ............</p>
          </div>
        </div>
        <div className="flex flex-col justify-between">
          <p className="font-semibold text-slate-700">ผู้จัดทำเอกสาร</p>
          <div className="h-16" />
          <div className="border-t border-slate-400 pt-1.5">
            <p>( .................................................... )</p>
            <p className="text-[10px] text-slate-500 mt-0.5">วันที่ {formatThaiDate(doc.issueDate)}</p>
          </div>
        </div>
        <div className="flex flex-col justify-between relative">
          <p className="font-semibold text-slate-700">ผู้มีอำนาจลงนาม / {company.nameTh}</p>
          <div className="h-16 flex items-center justify-center gap-1.5 py-1">
            {showStamp && company.signatureUrl && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={company.signatureUrl}
                alt="ลายเซ็นอิเล็กทรอนิกส์"
                data-no-zoom="true"
                className="max-h-14 max-w-[125px] object-contain pointer-events-none"
              />
            )}
            {showStamp && company.stampUrl && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={company.stampUrl}
                alt="ตราประทับบริษัท"
                data-no-zoom="true"
                className={`w-16 h-16 object-contain opacity-90 pointer-events-none ${
                  company.signatureUrl ? "-ml-3" : ""
                }`}
              />
            )}
          </div>
          <div className="border-t border-slate-400 pt-1.5">
            <p>( .................................................... )</p>
            <p className="text-[10px] text-slate-500 mt-0.5">ประทับตราบริษัท (ถ้ามี)</p>
          </div>
        </div>
      </div>
    </div>
  );
}

export default function PrintDocumentPage() {
  const params = useParams();
  const id = String(params.id);

  const [doc, setDoc] = useState<PrintDoc | null>(null);
  const [company, setCompany] = useState<PrintCompany | null>(null);
  const [loadError, setLoadError] = useState("");
  const [mode, setMode] = useState<"ORIGINAL" | "COPY" | "BOTH">("BOTH");
  const [showStampOnPrint, setShowStampOnPrint] = useState(true);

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
    <div className="min-h-screen bg-slate-200 py-6 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4; margin: 10mm; }
          .a4-sheet { page-break-after: always; }
          .a4-sheet:last-child { page-break-after: auto; }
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
              {m === "ORIGINAL" ? "ต้นฉบับเท่านั้น" : m === "COPY" ? "สำเนาเท่านั้น" : "ต้นฉบับ + สำเนา (2 หน้า)"}
            </button>
          ))}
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

      <div className="space-y-6 print:space-y-0">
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
