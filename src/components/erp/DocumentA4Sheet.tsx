"use client";

import { formatMoney, formatThaiDate, round2 } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { formatCleanCustomerHeader } from "@/lib/thai-tax-lookup";
import { DOC_TYPE_META, isNonFinancialDocType } from "@/components/erp/erp-labels";

export interface PrintCompany {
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

export interface PrintDoc {
  id: string;
  docType: string;
  docNumber: string;
  status?: string;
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
  customerSignature?: string;
  customerSignedName?: string;
  customerSignedAt?: string;
  delivererSignature?: string;
  delivererSignedName?: string;
  delivererSignedAt?: string;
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

export default function DocumentA4Sheet({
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
  const isHo = doc.docType === "HO";
  const isWr = doc.docType === "WR";
  const isNonFinancial = isNonFinancialDocType(doc.docType);
  const isOriginal = copyMode === "ORIGINAL";
  const isCancelled = doc.status === "CANCELLED";
  const hasLineDiscount = !isNonFinancial && doc.items.some((it) => it.discount > 0);
  const hasItemImages = doc.items.some((it) => Boolean(normalizeWebImageUrl(it.imageUrl)));
  const isCompactPrint = doc.items.length >= 6;
  const totalUnitQty = round2(doc.items.reduce((acc, it) => acc + (Number(it.quantity) || 0), 0));
  const afterDiscount =
    doc.afterDiscount !== undefined
      ? doc.afterDiscount
      : round2(Math.max(0, doc.subtotal - doc.discountAmount));
  const formattedCustomer = formatCleanCustomerHeader({
    customerName: doc.customerName,
    customerBranch: doc.customerBranch,
    customerTaxId: doc.customerTaxId,
    customerAddress: doc.customerAddress,
    customerPhone: doc.customerPhone,
  });

  return (
    <div
      className={`a4-sheet relative bg-white text-slate-900 w-[210mm] min-h-[297mm] print:w-auto ${
        isCompactPrint ? "print:min-h-0" : "print:min-h-[256mm]"
      } mx-auto p-[12mm] print:p-0 shadow-lg print:shadow-none print:m-0 flex flex-col justify-between text-[12px] leading-snug ${
        isCompactPrint ? "print:text-[11px] print:leading-tight" : ""
      }`}
    >
      {isCancelled && (
        <div className="mb-3 rounded-lg border border-red-300 bg-red-50 px-3 py-1.5 text-center text-xs font-bold text-red-700">
          เอกสารฉบับนี้ถูกยกเลิกแล้ว (CANCELLED)
        </div>
      )}
      <div className={isCompactPrint ? "space-y-4 print:space-y-2.5" : "space-y-4 print:space-y-3"}>
        {/* Top Brand + Doc Title Banner */}
        <div className={`flex items-start justify-between gap-4 pb-3 ${isCompactPrint ? "print:pb-2" : ""} border-b-2`} style={{ borderColor: meta.accentHex }}>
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

        {/* Customer & Metadata Grid (FlowAccount-Style Proportions) */}
        <div className={`grid grid-cols-12 gap-4 ${isCompactPrint ? "print:gap-2.5" : ""}`}>
          <div className={`col-span-7 rounded-lg border border-slate-200 p-3.5 ${isCompactPrint ? "print:p-2.5 print:space-y-0.5" : ""} space-y-1`}>
            <p
              className="text-[11px] font-bold"
              style={{ color: meta.accentHex }}
            >
              {doc.docType === "PO" ? "ผู้ขาย" : "ลูกค้า"}
            </p>
            <p className="font-bold text-[13.5px] text-slate-900 leading-snug">
              {formattedCustomer.displayNameWithBranch}
            </p>
            {formattedCustomer.cleanAddress && (
              <p className="text-[11.5px] text-slate-700 leading-relaxed whitespace-pre-line">
                {formattedCustomer.cleanAddress}
              </p>
            )}
            {formattedCustomer.cleanTaxId && (
              <p className="text-[11.5px] text-slate-800">
                เลขประจำตัวผู้เสียภาษี {formattedCustomer.cleanTaxId}
              </p>
            )}
            {formattedCustomer.cleanPhone && (
              <p className="text-[11px] text-slate-600">
                {formattedCustomer.cleanPhone.startsWith("ผู้ติดต่อ") ||
                formattedCustomer.cleanPhone.startsWith("โทร")
                  ? formattedCustomer.cleanPhone
                  : `โทร. ${formattedCustomer.cleanPhone}`}
              </p>
            )}
          </div>

          <div className={`col-span-5 rounded-lg border border-slate-200 p-3 ${isCompactPrint ? "print:p-2.5 print:space-y-0.5" : ""} space-y-1 text-[11px]`}>
            <div className="flex justify-between">
              <span className="text-slate-500 font-semibold">เลขที่ / No.:</span>
              <span className="font-bold font-mono">{doc.docNumber}</span>
            </div>
            <div className="flex justify-between">
              <span className="text-slate-500 font-semibold">
                {isHo ? "วันที่ส่งมอบ / Date:" : isWr ? "วันเริ่มรับประกัน:" : "วันที่ / Date:"}
              </span>
              <span className="font-semibold">{formatThaiDate(doc.issueDate)}</span>
            </div>
            {doc.dueDate && (
              <div className="flex justify-between">
                <span className="text-slate-500 font-semibold">
                  {isHo ? "วันที่ตรวจรับ:" : isWr ? "วันหมดรับประกัน:" : "ครบกำหนด / Due:"}
                </span>
                <span className={isWr ? "font-bold text-indigo-800" : ""}>
                  {formatThaiDate(doc.dueDate)}
                </span>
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

        {/* Special Certificate Banner for Handover (HO) & Warranty (WR) */}
        {isWr && (
          <div className="rounded-xl border-2 border-indigo-200 bg-indigo-50/70 px-4 py-3 grid grid-cols-3 gap-3 text-[11.5px]">
            <div>
              <p className="text-[10px] font-bold text-indigo-600 uppercase">ระยะเวลารับประกัน / Period</p>
              <p className="font-bold text-indigo-950 text-[13px] mt-0.5">
                {doc.installmentLabel || "รับประกันผลงานตามเงื่อนไข"}
              </p>
            </div>
            <div>
              <p className="text-[10px] font-bold text-indigo-600 uppercase">วันเริ่มคุ้มครอง / Start Date</p>
              <p className="font-bold text-slate-900 mt-0.5">{formatThaiDate(doc.issueDate)}</p>
            </div>
            <div>
              <p className="text-[10px] font-bold text-indigo-600 uppercase">วันสิ้นสุดความคุ้มครอง / Expiry</p>
              <p className="font-bold text-indigo-900 mt-0.5">
                {doc.dueDate ? formatThaiDate(doc.dueDate) : "ตามเงื่อนไขในเอกสาร"}
              </p>
            </div>
          </div>
        )}
        {isHo && (
          <div className="rounded-xl border border-cyan-200 bg-cyan-50/70 px-4 py-2.5 flex items-center justify-between gap-3 text-[11.5px]">
            <div>
              <span className="text-cyan-800 font-bold">สถานะการส่งมอบ: </span>
              <span className="font-semibold text-slate-900">
                {doc.installmentLabel || "ส่งมอบงานครบถ้วนสมบูรณ์"}
              </span>
            </div>
            <div className="font-bold text-cyan-900 whitespace-nowrap font-sans tabular-nums">
              รวม {doc.items.length} รายการ ({totalUnitQty} หน่วย)
            </div>
          </div>
        )}

        {/* Items Table */}
        <table className="w-full border-collapse">
          <thead>
            <tr style={{ backgroundColor: meta.accentHex }} className="text-white text-[11px]">
              <th className="py-2 px-2 text-center w-9 border border-slate-300">#</th>
              {hasItemImages && (
                <th className="py-2 px-1.5 text-center w-[68px] border border-slate-300">รูปแบบ</th>
              )}
              <th className="py-2 px-2 text-left border border-slate-300">
                {isHo
                  ? "รายการงานที่ส่งมอบ / Delivered Scope"
                  : isWr
                  ? "รายการผลงานและอุปกรณ์ที่รับประกัน / Covered Works"
                  : "รายละเอียด / Description"}
              </th>
              <th className="py-2 px-2 text-right w-20 border border-slate-300">จำนวน</th>
              {isNonFinancial ? (
                <th className="py-2 px-2 text-center w-36 border border-slate-300">
                  {isHo ? "ผลการตรวจรับ" : "ความคุ้มครอง"}
                </th>
              ) : (
                <>
                  <th className="py-2 px-2 text-right w-26 border border-slate-300">ราคาต่อหน่วย</th>
                  {hasLineDiscount && (
                    <th className="py-2 px-2 text-right w-22 border border-slate-300">ส่วนลด</th>
                  )}
                  <th className="py-2 px-2 text-right w-28 border border-slate-300">จำนวนเงิน (บาท)</th>
                </>
              )}
            </tr>
          </thead>
          <tbody>
            {doc.items.map((it, idx) => {
              const imgSrc = normalizeWebImageUrl(it.imageUrl);
              return (
                <tr key={it.id} className={`break-inside-avoid ${idx % 2 === 1 ? "bg-slate-50/70" : ""}`}>
                  <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-center border border-slate-200 align-top`}>
                    {idx + 1}
                  </td>
                  {hasItemImages && (
                    <td className={`py-1.5 px-1.5 ${isCompactPrint ? "print:py-1 print:px-1" : ""} text-center border border-slate-200 align-top`}>
                      {imgSrc ? (
                        <div
                          data-zoomable-wrap="true"
                          title="คลิกเพื่อขยายดูรูปใหญ่"
                          className={`w-[56px] h-[56px] ${isCompactPrint ? "print:w-[40px] print:h-[40px] print:p-0.5" : ""} mx-auto rounded-md border border-slate-200 hover:border-blue-400 bg-white p-1 flex items-center justify-center overflow-hidden cursor-zoom-in transition-colors`}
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
                  <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} border border-slate-200 align-top`}>
                    <p className="font-semibold text-slate-900">{it.description}</p>
                    {it.subText && (
                      <p className={`text-[10.5px] ${isCompactPrint ? "print:text-[9.5px] print:leading-tight" : ""} text-slate-600 mt-0.5 whitespace-pre-line leading-snug`}>
                        {it.subText}
                      </p>
                    )}
                  </td>
                  <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-right border border-slate-200 align-top whitespace-nowrap font-sans tabular-nums`}>
                    {it.quantity} {it.unit}
                  </td>
                  {isNonFinancial ? (
                    <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-center border border-slate-200 align-top text-[10.5px]`}>
                      {isHo ? (
                        doc.customerSignature || doc.status === "COMPLETED" ? (
                          <span className="inline-flex items-center gap-1 text-emerald-700 font-semibold whitespace-nowrap">
                            <span>☑ ผ่าน (ตรวจรับแล้ว)</span>
                          </span>
                        ) : (
                          <span className="inline-flex items-center gap-2 text-slate-700 whitespace-nowrap">
                            <span>☐ ผ่าน</span>
                            <span>☐ แก้ไข</span>
                          </span>
                        )
                      ) : (
                        <span className="inline-block px-2 py-0.5 rounded bg-indigo-50 text-indigo-800 font-semibold border border-indigo-100">
                          คุ้มครองตามเงื่อนไข
                        </span>
                      )}
                    </td>
                  ) : (
                    <>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-right border border-slate-200 align-top font-sans tabular-nums`}>
                        {formatMoney(it.unitPrice)}
                      </td>
                      {hasLineDiscount && (
                        <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-right border border-slate-200 align-top font-sans tabular-nums text-red-700`}>
                          {it.discount > 0 ? `-${formatMoney(it.discount)}` : "-"}
                        </td>
                      )}
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1 print:px-1.5" : ""} text-right border border-slate-200 align-top font-sans tabular-nums font-semibold`}>
                        {formatMoney(it.lineTotal)}
                      </td>
                    </>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>

        {/* Totals (Financial) OR Official Handover/Warranty Terms Box (Non-Financial) */}
        {isNonFinancial ? (
          <div className="space-y-3 break-inside-avoid">
            {doc.paymentTerms && (
              <div
                className={`rounded-xl border p-3.5 text-[11.5px] leading-relaxed ${
                  isWr
                    ? "border-indigo-200 bg-indigo-50/40"
                    : "border-cyan-200 bg-cyan-50/40"
                }`}
              >
                <p
                  className="font-bold text-[12px] mb-1"
                  style={{ color: meta.accentHex }}
                >
                  {isHo
                    ? "คำรับรองการตรวจรับและส่งมอบงาน"
                    : "ขอบเขตและเงื่อนไขการรับประกันผลงาน"}
                </p>
                <p className="whitespace-pre-line text-slate-800">{doc.paymentTerms}</p>
              </div>
            )}
            {doc.notes && (
              <div className="rounded-lg border border-slate-200 bg-slate-50/70 px-3.5 py-2.5 text-[11px] text-slate-700">
                <span className="font-bold text-slate-800">
                  {isHo ? "หมายเหตุ / รายการแก้ไขเพิ่มเติม: " : "หมายเหตุ / การแจ้งเคลมบริการหลังการขาย: "}
                </span>
                <span className="whitespace-pre-line">{doc.notes}</span>
              </div>
            )}
          </div>
        ) : (
        <div className="grid grid-cols-12 gap-4 items-start break-inside-avoid">
          <div className="col-span-7 space-y-2">
            <div className="rounded-lg bg-slate-100 px-3 py-2 text-center font-bold text-[12px] text-slate-800 border border-slate-200">
              ( {doc.bahtText} )
            </div>
            {doc.paymentTerms && (
              <div className="text-[11px]">
                <span className="font-bold">เงื่อนไขการชำระเงิน: </span>
                <span className="whitespace-pre-line">{doc.paymentTerms}</span>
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
                <span className="whitespace-pre-line">{doc.notes}</span>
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
        )}
      </div>

      {/* Signature Footer */}
      <div className={`pt-8 ${isCompactPrint ? "print:pt-3" : "print:pt-5"} grid grid-cols-3 gap-6 text-center text-[11px] break-inside-avoid`}>
        <div className="flex flex-col justify-between">
          <p className="font-semibold text-slate-700">
            {isHo
              ? "ผู้รับมอบงาน / ลูกค้าตรวจรับ"
              : isWr
              ? "ผู้รับใบรับประกัน / ลูกค้า"
              : "ผู้รับสินค้า / ลูกค้าอนุมัติ"}
          </p>
          <div className={`${isCompactPrint ? "h-16 print:h-11" : "h-16 print:h-14"} flex items-center justify-center py-1`}>
            {doc.customerSignature && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={doc.customerSignature}
                alt="ลายเซ็นผู้รับมอบงาน"
                data-no-zoom="true"
                className={`${isCompactPrint ? "max-h-14 print:max-h-10" : "max-h-14"} max-w-[140px] object-contain pointer-events-none`}
              />
            )}
          </div>
          <div className="border-t border-slate-400 pt-1.5">
            <p className="truncate">
              ( {doc.customerSignedName?.trim() || "...................................................."} )
            </p>
            <p className="text-[10px] text-slate-500 mt-0.5">
              วันที่{" "}
              {doc.customerSignedAt?.trim()
                ? formatThaiDate(doc.customerSignedAt)
                : "........ / ........ / ............"}
            </p>
          </div>
        </div>
        <div className="flex flex-col justify-between">
          <p className="font-semibold text-slate-700">
            {isHo ? "ผู้ส่งมอบงาน / หัวหน้าช่างติดตั้ง" : "ผู้จัดทำเอกสาร"}
          </p>
          <div className={`${isCompactPrint ? "h-16 print:h-11" : "h-16 print:h-14"} flex items-center justify-center py-1`}>
            {doc.delivererSignature && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={doc.delivererSignature}
                alt="ลายเซ็นผู้ส่งมอบงาน"
                data-no-zoom="true"
                className={`${isCompactPrint ? "max-h-14 print:max-h-10" : "max-h-14"} max-w-[140px] object-contain pointer-events-none`}
              />
            )}
          </div>
          <div className="border-t border-slate-400 pt-1.5">
            <p className="truncate">
              ( {doc.delivererSignedName?.trim() || "...................................................."} )
            </p>
            <p className="text-[10px] text-slate-500 mt-0.5">
              วันที่ {formatThaiDate(doc.delivererSignedAt?.trim() || doc.issueDate)}
            </p>
          </div>
        </div>
        <div className="flex flex-col justify-between relative">
          <p className="font-semibold text-slate-700">ผู้มีอำนาจลงนาม / {company.nameTh}</p>
          <div className={`${isCompactPrint ? "h-16 print:h-11" : "h-16 print:h-14"} flex items-center justify-center gap-1.5 py-1`}>
            {showStamp && company.signatureUrl && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={company.signatureUrl}
                alt="ลายเซ็นอิเล็กทรอนิกส์"
                data-no-zoom="true"
                className={`${isCompactPrint ? "max-h-14 print:max-h-10" : "max-h-14"} max-w-[125px] object-contain pointer-events-none`}
              />
            )}
            {showStamp && company.stampUrl && (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={company.stampUrl}
                alt="ตราประทับบริษัท"
                data-no-zoom="true"
                className={`${isCompactPrint ? "w-16 h-16 print:w-12 print:h-12" : "w-16 h-16 print:w-14 print:h-14"} object-contain opacity-90 pointer-events-none ${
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
