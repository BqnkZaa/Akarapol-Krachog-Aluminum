"use client";

import { useState } from "react";
import { X } from "lucide-react";
import { formatThaiDate } from "@/lib/erp-calc";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";

export interface ToolSlipLineDto {
  id: string;
  checkoutNo: string;
  slipNo: string;
  toolId: string;
  status: string;
  qtyOut: number;
  qtyReturned: number;
  remainingQty?: number;
  damagedQty: number;
  borrowerName: string;
  returnerName: string;
  projectName: string;
  checkoutDate: string;
  dueDate: string;
  returnedDate: string;
  returnCondition: string;
  checkedOutBy: string;
  returnedBy: string;
  receiverSignature: string;
  issuerSignature: string;
  returnerSignature: string;
  returnReceiverSignature: string;
  note: string;
  returnNote: string;
  tool?: {
    id: string;
    toolCode: string;
    name: string;
    category: string;
    brandModel?: string;
    unit: string;
    location?: string;
    imageUrl: string;
  };
}

function fmtQty(v: number): string {
  if (!Number.isFinite(v)) return "0";
  if (Math.abs(v - Math.round(v)) < 1e-6) return Math.round(v).toLocaleString("en-US");
  return v.toFixed(2).replace(/\.?0+$/, "");
}

function conditionLabel(cond: string, returnedDate: string): string {
  if (!returnedDate) return "—";
  if (cond === "DAMAGED") return "ชำรุด/ส่งซ่อม";
  if (cond === "LOST") return "สูญหาย";
  return "ปกติ";
}

function pickFirstNonEmpty(values: Array<string | undefined | null>): string {
  for (const v of values) {
    const s = (v ?? "").trim();
    if (s) return s;
  }
  return "";
}

export default function ToolSlipA4Sheet({
  company,
  slipNo,
  lines,
  copyMode = "ORIGINAL",
}: {
  company: PrintCompany;
  slipNo: string;
  lines: ToolSlipLineDto[];
  copyMode?: "ORIGINAL" | "COPY";
}) {
  const [zoomImg, setZoomImg] = useState<{ src: string; title: string } | null>(null);

  const first = lines[0];
  const borrowerName = pickFirstNonEmpty(lines.map((l) => l.borrowerName));
  const projectName = pickFirstNonEmpty(lines.map((l) => l.projectName));
  const checkoutDate = pickFirstNonEmpty(lines.map((l) => l.checkoutDate));
  const dueDate = pickFirstNonEmpty(lines.map((l) => l.dueDate));
  const checkedOutBy = pickFirstNonEmpty(lines.map((l) => l.checkedOutBy));
  const returnedDate = pickFirstNonEmpty(
    [...lines].reverse().map((l) => l.returnedDate)
  );
  const returnerName =
    pickFirstNonEmpty(lines.map((l) => l.returnerName)) ||
    (returnedDate ? borrowerName : "");
  const returnedBy = pickFirstNonEmpty(lines.map((l) => l.returnedBy));

  const receiverSig = pickFirstNonEmpty(lines.map((l) => l.receiverSignature));
  const issuerSig = pickFirstNonEmpty(lines.map((l) => l.issuerSignature));
  const returnerSig = pickFirstNonEmpty(lines.map((l) => l.returnerSignature));
  const returnReceiverSig = pickFirstNonEmpty(
    lines.map((l) => l.returnReceiverSignature)
  );

  const checkoutNotes = Array.from(
    new Set(lines.map((l) => (l.note || "").trim()).filter(Boolean))
  ).join(" / ");
  const returnNotes = Array.from(
    new Set(lines.map((l) => (l.returnNote || "").trim()).filter(Boolean))
  ).join(" / ");

  const totalOut = lines.reduce((s, l) => s + (l.qtyOut || 0), 0);
  const totalReturned = lines.reduce((s, l) => s + (l.qtyReturned || 0), 0);
  const totalRemaining = lines.reduce(
    (s, l) =>
      s +
      (l.status === "RETURNED"
        ? 0
        : Math.max(0, Number(((l.qtyOut || 0) - (l.qtyReturned || 0)).toFixed(2)))),
    0
  );
  const isAllReturned = lines.length > 0 && totalRemaining <= 1e-6;
  const isPartial = !isAllReturned && totalReturned > 1e-6;
  const statusText = isAllReturned
    ? "คืนครบเรียบร้อยแล้ว"
    : isPartial
    ? "คืนบางส่วน (ยังมีค้างคืน)"
    : "กำลังเบิกใช้งาน";

  const logoSrc = company.logoUrl || "/downloads/app-logo-3d.png";
  const stampSrc = company.stampUrl || "/downloads/app-logo-3d.png";
  const isCompactPrint = lines.length >= 7;

  return (
    <>
      <div
        className={`a4-sheet bg-white text-slate-900 w-[210mm] min-h-[297mm] mx-auto px-[12mm] py-[10mm] shadow-lg print:shadow-none print:w-auto ${
          isCompactPrint ? "print:min-h-0" : "print:min-h-[256mm]"
        } print:p-0 flex flex-col justify-between box-border text-[12px] leading-[1.45] ${
          isCompactPrint ? "print:text-[11px] print:leading-snug" : ""
        }`}
      >
        <div>
          {/* Top Corporate Header */}
          <div className="flex items-start justify-between gap-4 pb-3 border-b-2 border-[#B45309]">
            <div className="flex items-start gap-3 min-w-0">
              <div className="w-[62px] h-[62px] rounded-xl border border-slate-200 bg-white p-1 flex items-center justify-center shrink-0 overflow-hidden">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img
                  src={logoSrc}
                  alt={company.nameTh}
                  className="w-full h-full object-contain"
                />
              </div>
              <div className="min-w-0">
                <h1 className="text-[16px] font-extrabold text-slate-900 leading-tight">
                  {company.nameTh}
                </h1>
                {company.nameEn && (
                  <p className="text-[10.5px] font-semibold text-slate-600 tracking-wide">
                    {company.nameEn}
                  </p>
                )}
                <p className="text-[10.5px] text-slate-600 mt-0.5 leading-snug">
                  {company.addressTh}
                </p>
                {company.addressEn && (
                  <p className="text-[9.5px] text-slate-500 leading-snug">
                    {company.addressEn}
                  </p>
                )}
                <p className="text-[10.5px] text-slate-700 mt-0.5">
                  เลขประจำตัวผู้เสียภาษี {company.taxId} ({company.branchName || "สำนักงานใหญ่"})
                  {company.phone ? ` · โทร. ${company.phone}` : ""}
                </p>
              </div>
            </div>

            <div className="text-right shrink-0">
              <span
                className="inline-block px-3 py-1 rounded-md text-[10.5px] font-bold tracking-wide text-white"
                style={{
                  backgroundColor: copyMode === "ORIGINAL" ? "#B45309" : "#475569",
                }}
              >
                {copyMode === "ORIGINAL" ? "ต้นฉบับ / ORIGINAL" : "สำเนา / COPY"}
              </span>
              <h2 className="text-[18px] font-extrabold text-[#B45309] mt-1.5 leading-tight">
                ใบเบิก-คืนเครื่องมือช่าง
              </h2>
              <p className="text-[10px] font-bold text-slate-500 tracking-wider">
                TOOL CHECKOUT &amp; RETURN SLIP
              </p>
            </div>
          </div>

          {/* Borrower & Slip Metadata */}
          <div className="grid grid-cols-12 gap-3 mt-3">
            <div className="col-span-7 rounded-xl border border-slate-200 bg-slate-50/70 px-3.5 py-2.5">
              <p className="text-[10.5px] font-bold text-[#B45309] mb-1">
                ข้อมูลผู้เบิกและหน้างาน / Borrower &amp; Site
              </p>
              <p className="text-[13.5px] font-extrabold text-slate-900">
                ผู้เบิก (ช่าง): {borrowerName || "—"}
              </p>
              <p className="text-[11.5px] text-slate-700 mt-0.5">
                หน้างาน / โปรเจกต์:{" "}
                <span className="font-semibold">{projectName || "งานทั่วไป / หน้าร้าน"}</span>
              </p>
              <div className="grid grid-cols-2 gap-2 mt-1.5 text-[11px] text-slate-600">
                <div>
                  ผู้จ่ายเครื่องมือ:{" "}
                  <span className="font-semibold text-slate-800">{checkedOutBy || "—"}</span>
                </div>
                <div>
                  ผู้คืนของ:{" "}
                  <span className="font-semibold text-slate-800">
                    {returnerName || "—"}
                  </span>
                </div>
              </div>
            </div>

            <div className="col-span-5 rounded-xl border border-slate-200 bg-white px-3.5 py-2.5 text-[11px] space-y-1">
              <div className="flex justify-between gap-2">
                <span className="text-slate-500">เลขที่ใบเบิก / Slip No.:</span>
                <span className="font-extrabold text-slate-900 font-mono">
                  {slipNo || first?.checkoutNo || "—"}
                </span>
              </div>
              <div className="flex justify-between gap-2">
                <span className="text-slate-500">วันที่เบิก / Checkout:</span>
                <span className="font-semibold text-slate-900">
                  {checkoutDate ? formatThaiDate(checkoutDate) : "—"}
                </span>
              </div>
              {dueDate && (
                <div className="flex justify-between gap-2">
                  <span className="text-slate-500">กำหนดคืน / Due:</span>
                  <span className="font-semibold text-slate-900">
                    {formatThaiDate(dueDate)}
                  </span>
                </div>
              )}
              {returnedDate && (
                <div className="flex justify-between gap-2">
                  <span className="text-slate-500">วันที่คืน / Returned:</span>
                  <span className="font-semibold text-emerald-700">
                    {formatThaiDate(returnedDate)}
                  </span>
                </div>
              )}
              <div className="flex justify-between gap-2 pt-0.5 border-t border-slate-100">
                <span className="text-slate-500">สถานะ:</span>
                <span
                  className={`font-bold ${
                    isAllReturned
                      ? "text-emerald-700"
                      : isPartial
                      ? "text-amber-700"
                      : "text-blue-700"
                  }`}
                >
                  {statusText}
                </span>
              </div>
            </div>
          </div>

          {/* Summary Strip */}
          <div className="mt-2.5 rounded-lg border border-amber-200 bg-amber-50/70 px-3.5 py-1.5 flex items-center justify-between text-[11.5px]">
            <span className="font-bold text-amber-950">
              รวมรายการเครื่องมือในใบเบิก: {lines.length} รายการ (เบิกรวม {fmtQty(totalOut)} ชิ้น)
            </span>
            <span className="font-bold text-slate-700">
              คืนแล้ว {fmtQty(totalReturned)} · ค้างคืน{" "}
              <span className={totalRemaining > 0 ? "text-amber-800" : "text-emerald-700"}>
                {fmtQty(totalRemaining)}
              </span>
            </span>
          </div>

          {/* Tool Items Table */}
          <div className="mt-2.5 rounded-xl border border-slate-200 overflow-hidden">
            <table className="w-full border-collapse text-[11px]">
              <thead>
                <tr className="bg-[#B45309] text-white">
                  <th className="py-2 px-2 text-center w-[28px] font-bold">#</th>
                  <th className="py-2 px-2 text-center w-[46px] font-bold">รูป</th>
                  <th className="py-2 px-2.5 text-left font-bold">
                    รหัส / รายการเครื่องมือช่าง (Tools)
                  </th>
                  <th className="py-2 px-2 text-center w-[56px] font-bold">เบิก</th>
                  <th className="py-2 px-2 text-center w-[56px] font-bold">คืนแล้ว</th>
                  <th className="py-2 px-2 text-center w-[56px] font-bold">ค้างคืน</th>
                  <th className="py-2 px-2 text-center w-[78px] font-bold">สภาพตอนคืน</th>
                  <th className="py-2 px-2 text-center w-[108px] font-bold">ตรวจรับ / คืน</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-200">
                {lines.map((line, idx) => {
                  const rem =
                    line.status === "RETURNED"
                      ? 0
                      : Math.max(0, Number((line.qtyOut - line.qtyReturned).toFixed(2)));
                  const unit = line.tool?.unit || "ชิ้น";
                  const toolName = line.tool?.name || line.toolId;
                  const toolCode = line.tool?.toolCode || "";
                  const brandModel = line.tool?.brandModel || "";
                  const imgUrl = line.tool?.imageUrl || "";
                  const rowReturned = line.status === "RETURNED" || rem <= 1e-6;
                  return (
                    <tr key={line.id} className="align-middle break-inside-avoid">
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center text-slate-600 font-semibold`}>
                        {idx + 1}
                      </td>
                      <td className={`py-1.5 px-1.5 ${isCompactPrint ? "print:py-1" : ""} text-center`}>
                        {imgUrl ? (
                          <button
                            type="button"
                            onClick={() => setZoomImg({ src: imgUrl, title: toolName })}
                            className={`w-9 h-9 ${isCompactPrint ? "print:w-7 print:h-7" : ""} mx-auto rounded-md border border-slate-200 bg-white overflow-hidden flex items-center justify-center print:pointer-events-none cursor-zoom-in`}
                            title="คลิกเพื่อขยายดูรูป"
                          >
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={imgUrl}
                              alt={toolName}
                              className="w-full h-full object-cover"
                            />
                          </button>
                        ) : (
                          <div className={`w-9 h-9 ${isCompactPrint ? "print:w-7 print:h-7" : ""} mx-auto rounded-md border border-dashed border-slate-200 bg-slate-50 flex items-center justify-center text-[9px] text-slate-400`}>
                            —
                          </div>
                        )}
                      </td>
                      <td className={`py-2 px-2.5 ${isCompactPrint ? "print:py-1" : ""}`}>
                        <div className="font-bold text-slate-900 leading-snug">
                          {toolName}
                        </div>
                        <div className="text-[10px] text-slate-500 mt-0.5">
                          {[toolCode, line.tool?.category, brandModel]
                            .filter(Boolean)
                            .join(" · ")}
                        </div>
                      </td>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center font-bold text-slate-900 whitespace-nowrap`}>
                        {fmtQty(line.qtyOut)} {unit}
                      </td>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center font-semibold text-emerald-700 whitespace-nowrap`}>
                        {fmtQty(line.qtyReturned)}
                      </td>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center font-bold whitespace-nowrap`}>
                        <span className={rem > 0 ? "text-amber-700" : "text-slate-400"}>
                          {fmtQty(rem)}
                        </span>
                      </td>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center text-[10.5px]`}>
                        <span
                          className={
                            line.returnCondition === "DAMAGED"
                              ? "text-amber-700 font-bold"
                              : line.returnCondition === "LOST"
                              ? "text-red-700 font-bold"
                              : "text-slate-700"
                          }
                        >
                          {conditionLabel(line.returnCondition, line.returnedDate)}
                        </span>
                      </td>
                      <td className={`py-2 px-2 ${isCompactPrint ? "print:py-1" : ""} text-center text-[10.5px] text-slate-700 whitespace-nowrap`}>
                        {rowReturned ? (
                          <span className="font-bold text-emerald-700">☑ รับ · ☑ คืนครบ</span>
                        ) : (
                          <span>☐ รับครบ &nbsp; ☐ คืนครบ</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>

          {/* Notes & Responsibility Box */}
          <div className="mt-3 rounded-xl border border-slate-200 bg-slate-50/70 px-3.5 py-2.5 text-[11px] space-y-1">
            <p className="font-bold text-slate-800">ข้อตกลงการเบิก-คืนเครื่องมือช่าง</p>
            <p className="text-slate-600 leading-relaxed">
              ผู้เบิกได้ตรวจรับเครื่องมือตามรายการและจำนวนข้างต้นอยู่ในสภาพพร้อมใช้งาน และรับผิดชอบดูแลรักษาพร้อมนำส่งคืนตามกำหนด หากเครื่องมือชำรุดหรือสูญหายให้แจ้งหัวหน้างาน/คลังเครื่องมือทันที
            </p>
            {checkoutNotes && (
              <p className="text-slate-700 pt-1 border-t border-slate-200/80">
                <span className="font-bold">หมายเหตุตอนเบิก:</span> {checkoutNotes}
              </p>
            )}
            {returnNotes && (
              <p className="text-slate-700">
                <span className="font-bold">หมายเหตุตอนคืน:</span> {returnNotes}
              </p>
            )}
          </div>
        </div>

        {/* 4-Party Signature Block: 2 Checkout + 2 Return */}
        <div className={`mt-5 pt-3 ${isCompactPrint ? "print:mt-2.5 print:pt-2" : "print:mt-3 print:pt-2"} border-t border-slate-200 break-inside-avoid`}>
          <div className="grid grid-cols-2 gap-3">
            {/* Section 1: Checkout */}
            <div className={`rounded-xl border border-amber-200/90 bg-amber-50/30 p-3 ${isCompactPrint ? "print:p-2" : ""}`}>
              <p className="text-[10.5px] font-extrabold text-amber-900 mb-2 text-center">
                ส่วนที่ 1 : ตอนเบิกเครื่องมือ (รับของ)
              </p>
              <div className="grid grid-cols-2 gap-3 text-center">
                {/* 1. Receiver (ผู้เบิก / ผู้รับของ) */}
                <div className="flex flex-col justify-between">
                  <p className="text-[11px] font-bold text-slate-800">ผู้เบิก / ผู้รับของ</p>
                  <div className={`${isCompactPrint ? "h-[58px] print:h-[46px]" : "h-[58px]"} flex items-end justify-center pb-1`}>
                    {receiverSig ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={receiverSig}
                        alt="ลายเซ็นผู้รับของ"
                        className="max-h-[54px] max-w-full object-contain"
                      />
                    ) : null}
                  </div>
                  <div className="border-t border-slate-400 pt-1 text-[10px] text-slate-600">
                    <div>( {borrowerName || "...................................."} )</div>
                    <div className="text-slate-500">
                      วันที่ {checkoutDate ? formatThaiDate(checkoutDate) : "..... / ..... / ......."}
                    </div>
                  </div>
                </div>

                {/* 2. Issuer (ผู้จ่ายเครื่องมือ) */}
                <div className="flex flex-col justify-between">
                  <p className="text-[11px] font-bold text-slate-800">ผู้จ่ายเครื่องมือ</p>
                  <div className={`${isCompactPrint ? "h-[58px] print:h-[46px]" : "h-[58px]"} flex items-end justify-center pb-1`}>
                    {issuerSig ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={issuerSig}
                        alt="ลายเซ็นผู้จ่ายเครื่องมือ"
                        className="max-h-[54px] max-w-full object-contain"
                      />
                    ) : null}
                  </div>
                  <div className="border-t border-slate-400 pt-1 text-[10px] text-slate-600">
                    <div>( {checkedOutBy || "...................................."} )</div>
                    <div className="text-slate-500">
                      วันที่ {checkoutDate ? formatThaiDate(checkoutDate) : "..... / ..... / ......."}
                    </div>
                  </div>
                </div>
              </div>
            </div>

            {/* Section 2: Return */}
            <div className={`rounded-xl border border-emerald-200/90 bg-emerald-50/30 p-3 ${isCompactPrint ? "print:p-2" : ""}`}>
              <p className="text-[10.5px] font-extrabold text-emerald-900 mb-2 text-center">
                ส่วนที่ 2 : ตอนนำเครื่องมือมาคืน (คืนของ / ผู้รับคืน)
              </p>
              <div className="grid grid-cols-2 gap-3 text-center">
                {/* 3. Returner (ผู้คืนของ) */}
                <div className="flex flex-col justify-between">
                  <p className="text-[11px] font-bold text-slate-800">ผู้คืนของ</p>
                  <div className={`${isCompactPrint ? "h-[58px] print:h-[46px]" : "h-[58px]"} flex items-end justify-center pb-1`}>
                    {returnerSig ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={returnerSig}
                        alt="ลายเซ็นผู้คืนของ"
                        className="max-h-[54px] max-w-full object-contain"
                      />
                    ) : null}
                  </div>
                  <div className="border-t border-slate-400 pt-1 text-[10px] text-slate-600">
                    <div>( {returnerName || "...................................."} )</div>
                    <div className="text-slate-500">
                      วันที่ {returnedDate ? formatThaiDate(returnedDate) : "..... / ..... / ......."}
                    </div>
                  </div>
                </div>

                {/* 4. Return Receiver (ผู้รับคืน / ผู้ตรวจรับ) */}
                <div className="flex flex-col justify-between">
                  <p className="text-[11px] font-bold text-slate-800">ผู้รับคืน / ผู้ตรวจรับ</p>
                  <div className={`${isCompactPrint ? "h-[58px] print:h-[46px]" : "h-[58px]"} flex items-end justify-center pb-1 relative`}>
                    {returnReceiverSig ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={returnReceiverSig}
                        alt="ลายเซ็นผู้รับคืน"
                        className="max-h-[54px] max-w-full object-contain relative z-10"
                      />
                    ) : isAllReturned ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={stampSrc}
                        alt="ตราประทับบริษัท"
                        className="w-12 h-12 object-contain opacity-30"
                      />
                    ) : null}
                  </div>
                  <div className="border-t border-slate-400 pt-1 text-[10px] text-slate-600">
                    <div>( {returnedBy || "...................................."} )</div>
                    <div className="text-slate-500">
                      วันที่ {returnedDate ? formatThaiDate(returnedDate) : "..... / ..... / ......."}
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* Image Zoom Lightbox */}
      {zoomImg && (
        <div
          className="fixed inset-0 z-50 bg-black/75 flex items-center justify-center p-4 print:hidden"
          onClick={() => setZoomImg(null)}
        >
          <div
            className="bg-white rounded-2xl max-w-lg w-full overflow-hidden shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-center justify-between px-4 py-3 border-b border-slate-200">
              <p className="font-bold text-slate-900 text-sm truncate">{zoomImg.title}</p>
              <button
                type="button"
                onClick={() => setZoomImg(null)}
                className="p-1.5 rounded-lg hover:bg-slate-100 text-slate-600 cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            <div className="p-4 bg-slate-50 flex items-center justify-center">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={zoomImg.src}
                alt={zoomImg.title}
                className="max-h-[70vh] object-contain rounded-lg"
              />
            </div>
          </div>
        </div>
      )}
    </>
  );
}
