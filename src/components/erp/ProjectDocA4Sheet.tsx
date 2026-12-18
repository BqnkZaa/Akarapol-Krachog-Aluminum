"use client";

import { useState } from "react";
import { X, ZoomIn } from "lucide-react";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";
import type {
  ProjectShareDocData,
  ProjectShareSections,
} from "@/lib/project-share-builder";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";

function fmtBaht(v: number | null | undefined): string {
  if (v === null || v === undefined || !Number.isFinite(v)) return "-";
  return formatMoney(v);
}

export default function ProjectDocA4Sheet({
  company,
  data,
  sections,
}: {
  company: PrintCompany;
  data: ProjectShareDocData;
  sections: ProjectShareSections;
}) {
  const [zoomImg, setZoomImg] = useState<{
    src: string;
    title: string;
    subtitle?: string;
  } | null>(null);

  const showImages = sections.includeMaterialImages;
  const showPrices = sections.includePrices && Boolean(data.pricingTotals);
  const pricing = data.pricingTotals;
  const isActualMode = pricing?.mode === "actualLength";
  const showGlassPrices = showPrices && Boolean(pricing?.includeGlass);
  const showHwPrices = showPrices && Boolean(pricing?.includeHardware);
  const dateLabel = formatThaiDate(data.updatedAtIso.slice(0, 10));

  return (
    <div className="a4-sheet bg-white text-slate-900 shadow-lg print:shadow-none mx-auto w-[210mm] min-h-[256mm] print:min-h-0 px-[10mm] py-[9mm] print:p-0 box-border text-[11px] leading-snug">
      {/* Header */}
      <div className="flex items-start justify-between gap-4 pb-3 border-b-2 border-[#1E3A8A]">
        <div className="flex items-start gap-3 min-w-0">
          {company.logoUrl && (
            // eslint-disable-next-line @next/next/no-img-element
            <img
              src={company.logoUrl}
              alt={company.nameTh}
              className="w-12 h-12 object-contain shrink-0 rounded-lg border border-slate-200 bg-white p-0.5"
            />
          )}
          <div className="min-w-0">
            <h1 className="text-[15px] font-extrabold text-[#1E3A8A] leading-tight">
              {company.nameTh}
            </h1>
            {company.addressTh && (
              <p className="text-[10px] text-slate-600 mt-0.5 leading-snug">
                {company.addressTh}
              </p>
            )}
            <div className="flex flex-wrap gap-x-3 gap-y-0.5 text-[9.5px] text-slate-500 mt-0.5">
              {company.taxId && <span>เลขประจำตัวผู้เสียภาษี: {company.taxId}</span>}
              {company.phone && <span>โทร: {company.phone}</span>}
            </div>
          </div>
        </div>

        <div className="text-right shrink-0">
          <div className="inline-block px-2.5 py-1 rounded-md bg-[#1E3A8A] text-white text-[11px] font-extrabold tracking-wide">
            เอกสารโครงการ Toolkit
          </div>
          <p className="text-[10px] text-slate-600 mt-1">วันที่อัปเดต: {dateLabel}</p>
          <p className="text-[10px] text-slate-500">
            {data.totalOpenings} รายการ · {data.totalUnits} ชุด
          </p>
        </div>
      </div>

      {/* Project & Customer Summary Box */}
      <div className="mt-3 p-3 rounded-lg bg-slate-50 border border-slate-200 grid grid-cols-12 gap-2">
        <div className="col-span-7 space-y-0.5">
          <p className="text-[10px] font-bold text-slate-500 uppercase tracking-wide">
            ชื่อโครงการ / หน้างาน
          </p>
          <p className="text-[13px] font-extrabold text-slate-900">
            {data.projectName}
          </p>
          {data.note && (
            <p className="text-[10px] text-slate-600">หมายเหตุ: {data.note}</p>
          )}
        </div>
        <div className="col-span-5 space-y-0.5 border-l border-slate-200 pl-3">
          <p className="text-[10px] font-bold text-slate-500 uppercase tracking-wide">
            ข้อมูลลูกค้า / สถานที่ติดตั้ง
          </p>
          <p className="text-[11px] font-bold text-slate-800">
            {data.customerName || "-"}
            {data.customerPhone ? ` · ${data.customerPhone}` : ""}
          </p>
          {data.customerAddress && (
            <p className="text-[10px] text-slate-600 leading-snug">
              {data.customerAddress}
            </p>
          )}
        </div>
      </div>

      {/* Section 1: Summary */}
      {sections.includeSummary && data.summaryItems.length > 0 && (
        <section className="mt-4">
          <div className="px-2.5 py-1.5 rounded bg-[#1E3A8A] text-white text-[11.5px] font-extrabold">
            1. สรุปรายการชุดบานทั้งโครงการ ({data.summaryItems.length} รายการ · {data.totalUnits} ชุด)
          </div>
          <table className="w-full mt-2 border-collapse border border-slate-300 text-[10.5px]">
            <thead>
              <tr className="bg-slate-100 text-slate-800 font-bold">
                <th className="border border-slate-300 px-1.5 py-1.5 w-11 text-center">
                  ลำดับ
                </th>
                {showImages && (
                  <th className="border border-slate-300 px-1.5 py-1.5 w-14 text-center">
                    รูปแบบ
                  </th>
                )}
                <th className="border border-slate-300 px-2 py-1.5 text-left">
                  รายการ / รุ่นระบบ
                </th>
                <th className="border border-slate-300 px-2 py-1.5 text-left w-[150px]">
                  ขนาด (มม.)
                </th>
                <th className="border border-slate-300 px-2 py-1.5 text-right w-16">
                  จำนวน
                </th>
              </tr>
            </thead>
            <tbody>
              {data.summaryItems.map((it, idx) => (
                <tr key={`${it.tag}-${idx}`} className="break-inside-avoid">
                  <td className="border border-slate-300 px-1.5 py-1.5 text-center font-bold text-[#1E3A8A]">
                    {it.tag}
                  </td>
                  {showImages && (
                    <td className="border border-slate-300 p-1 text-center align-middle">
                      {it.patternImageUrl ? (
                        <button
                          type="button"
                          onClick={() =>
                            setZoomImg({
                              src: it.patternImageUrl,
                              title: it.title,
                              subtitle: it.sizeSummary,
                            })
                          }
                          className="group relative inline-flex items-center justify-center w-11 h-9 rounded border border-slate-200 bg-white overflow-hidden cursor-zoom-in print:cursor-default"
                        >
                          {/* eslint-disable-next-line @next/next/no-img-element */}
                          <img
                            src={it.patternImageUrl}
                            alt={it.title}
                            className="max-w-full max-h-full object-contain"
                          />
                        </button>
                      ) : (
                        <span className="text-slate-300">-</span>
                      )}
                    </td>
                  )}
                  <td className="border border-slate-300 px-2 py-1.5">
                    <div className="font-bold text-slate-900">{it.title}</div>
                    {it.subtitle && (
                      <div className="text-[9.5px] text-slate-600 mt-0.5">
                        {it.subtitle}
                      </div>
                    )}
                  </td>
                  <td className="border border-slate-300 px-2 py-1.5 text-slate-700">
                    {it.sizeSummary || "-"}
                  </td>
                  <td className="border border-slate-300 px-2 py-1.5 text-right font-bold tabular-nums">
                    {it.totalUnits} ชุด
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      )}

      {/* Section 2: Cut List per Item */}
      {sections.includeCutList && data.cutItems.length > 0 && (
        <section className="mt-4">
          <div className="px-2.5 py-1.5 rounded bg-[#1E3A8A] text-white text-[11.5px] font-extrabold">
            2. ใบสั่งตัดแยกตามรายการ ({data.cutItems.length} รายการ)
          </div>
          <div className="space-y-3 mt-2">
            {data.cutItems.map((item, idx) => (
              <div
                key={`cut-${item.tag}-${idx}`}
                className="border border-slate-300 rounded-md overflow-hidden break-inside-avoid"
              >
                <div className="px-2.5 py-1.5 bg-slate-100 border-b border-slate-300 flex items-center justify-between gap-2">
                  <div className="font-bold text-slate-900 text-[11px]">
                    {item.title}
                  </div>
                  {item.subtitle && (
                    <div className="text-[9.5px] text-slate-600 shrink-0">
                      {item.subtitle}
                    </div>
                  )}
                </div>
                {item.sets.map((s, si) => (
                  <div key={`set-${si}`} className="p-2 border-b last:border-b-0 border-slate-200">
                    <p className="text-[10px] font-bold text-[#1E3A8A] mb-1">
                      ชุดที่ {s.setIndex}: ขนาด {s.widthMm} × {s.heightMm} มม. · จำนวน {s.qty} ชุด
                    </p>
                    {s.cuts.length > 0 && (
                      <table className="w-full border-collapse border border-slate-300 text-[10px]">
                        <thead>
                          <tr className="bg-slate-50 font-bold text-slate-700">
                            {showImages && (
                              <th className="border border-slate-300 px-1 py-1 w-11 text-center">
                                รูป
                              </th>
                            )}
                            <th className="border border-slate-300 px-1.5 py-1 w-20 text-left">
                              รหัส
                            </th>
                            <th className="border border-slate-300 px-1.5 py-1 text-left">
                              ชิ้นส่วน
                            </th>
                            <th className="border border-slate-300 px-1.5 py-1 w-24 text-right">
                              ความยาวตัด
                            </th>
                            <th className="border border-slate-300 px-1.5 py-1 w-14 text-right">
                              จำนวน
                            </th>
                            <th className="border border-slate-300 px-1.5 py-1 w-14 text-center">
                              องศา
                            </th>
                          </tr>
                        </thead>
                        <tbody>
                          {s.cuts.map((c, ci) => (
                            <tr key={`c-${ci}`} className="break-inside-avoid">
                              {showImages && (
                                <td className="border border-slate-300 p-0.5 text-center align-middle">
                                  {c.imageUrl ? (
                                    <button
                                      type="button"
                                      onClick={() =>
                                        setZoomImg({
                                          src: c.imageUrl,
                                          title: `${c.brand} · ${c.code}`,
                                          subtitle: c.name,
                                        })
                                      }
                                      className="inline-flex items-center justify-center w-9 h-7 bg-white rounded border border-slate-200 overflow-hidden cursor-zoom-in print:cursor-default"
                                    >
                                      {/* eslint-disable-next-line @next/next/no-img-element */}
                                      <img
                                        src={c.imageUrl}
                                        alt={c.code}
                                        className="max-w-full max-h-full object-contain"
                                      />
                                    </button>
                                  ) : (
                                    <span className="text-slate-300">-</span>
                                  )}
                                </td>
                              )}
                              <td className="border border-slate-300 px-1.5 py-1 font-bold text-slate-800">
                                {c.code}
                              </td>
                              <td className="border border-slate-300 px-1.5 py-1">
                                {c.name}
                              </td>
                              <td className="border border-slate-300 px-1.5 py-1 text-right tabular-nums">
                                {c.lengthLabel}
                              </td>
                              <td className="border border-slate-300 px-1.5 py-1 text-right font-bold tabular-nums">
                                {c.qty} ท่อน
                              </td>
                              <td className="border border-slate-300 px-1.5 py-1 text-center">
                                {c.angle || "-"}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    )}
                  </div>
                ))}
              </div>
            ))}
          </div>
        </section>
      )}

      {/* Section 3: Bar Optimization */}
      {sections.includeBarOpt &&
        data.aluminumGroups.some((g) => g.bars.length > 0) && (
          <section className="mt-4">
            <div className="px-2.5 py-1.5 rounded bg-[#1E3A8A] text-white text-[11.5px] font-extrabold">
              3. ใบคำนวณบริหารเส้นอลูมิเนียม (ตัดรวมทั้งโครงการ {data.totalBars} เส้น)
            </div>
            <div className="space-y-2.5 mt-2">
              {data.aluminumGroups
                .filter((g) => g.bars.length > 0)
                .map((g, gi) => (
                  <div
                    key={`bar-${g.brand}-${g.code}-${gi}`}
                    className="border border-slate-300 rounded-md p-2 break-inside-avoid"
                  >
                    <div className="flex items-center justify-between gap-2 mb-1.5">
                      <div className="flex items-center gap-2 min-w-0">
                        {showImages && g.imageUrl && (
                          <button
                            type="button"
                            onClick={() =>
                              setZoomImg({
                                src: g.imageUrl,
                                title: `${g.brand} · ${g.code}`,
                                subtitle: g.partLabel,
                              })
                            }
                            className="inline-flex items-center justify-center w-10 h-8 rounded border border-slate-200 bg-white shrink-0 overflow-hidden cursor-zoom-in print:cursor-default"
                          >
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={g.imageUrl}
                              alt={g.code}
                              className="max-w-full max-h-full object-contain"
                            />
                          </button>
                        )}
                        <div className="min-w-0">
                          <span className="font-extrabold text-[#1E3A8A]">
                            {g.brand} · {g.code}
                          </span>
                          <span className="text-slate-700 ml-1.5">
                            {g.partLabel}
                          </span>
                        </div>
                      </div>
                      <span className="shrink-0 font-bold text-slate-800 text-[10.5px]">
                        เส้น {g.stockLengthMm} มม. · รวม {g.totalBars} เส้น
                      </span>
                    </div>
                    <div className="space-y-1">
                      {g.bars.map((bar) => {
                        const usedPct = Math.min(
                          100,
                          Math.round((bar.usedMm / g.stockLengthMm) * 100)
                        );
                        return (
                          <div
                            key={`b-${bar.barIndex}`}
                            className="flex items-center gap-2 text-[9.5px]"
                          >
                            <span className="w-12 shrink-0 font-bold text-slate-600">
                              เส้น #{bar.barIndex}
                            </span>
                            <div className="flex-1 h-5 rounded bg-slate-200 border border-slate-300 overflow-hidden flex">
                              {bar.segments.map((seg, si) => {
                                const wPct = Math.max(
                                  4,
                                  (seg.lengthMm / g.stockLengthMm) * 100
                                );
                                return (
                                  <div
                                    key={`seg-${si}`}
                                    style={{ width: `${wPct}%` }}
                                    className="h-full bg-[#2563EB] text-white border-r border-white/60 flex items-center justify-center px-1 truncate font-bold text-[8.5px]"
                                    title={`${seg.tag} ${seg.label}: ${seg.lengthMm} มม.`}
                                  >
                                    {seg.lengthMm}
                                  </div>
                                );
                              })}
                            </div>
                            <span className="w-28 shrink-0 text-right text-slate-600 tabular-nums">
                              ใช้ {usedPct}% · เหลือ {Math.round(bar.remnantMm)} มม.
                            </span>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                ))}
            </div>
          </section>
        )}

      {/* Section 4: Consolidated BOM (Aluminum, Glass, Hardware) */}
      {sections.includeBom && (
        <section className="mt-4">
          <div className="px-2.5 py-1.5 rounded bg-[#1E3A8A] text-white text-[11.5px] font-extrabold">
            4. รายการวัสดุรวม (อลูมิเนียม กระจก และอุปกรณ์)
          </div>

          {showPrices && pricing?.specBanner && (
            <div className="mt-2 px-2.5 py-1.5 rounded bg-slate-50 border border-slate-300 text-[10px] font-bold text-[#1E3A8A]">
              สเปกราคาที่คำนวณ: {pricing.specBanner}
            </div>
          )}

          {/* 4.1 Consolidated Aluminum */}
          <h2 className="mt-3 mb-1.5 text-[11.5px] font-extrabold text-slate-900 break-after-avoid">
            อลูมิเนียมสั่งซื้อรวมทั้งโครงการ ({data.totalBars} เส้น)
          </h2>
          {data.aluminumGroups.length === 0 ? (
            <p className="text-[10.5px] text-slate-500">ไม่มีรายการอลูมิเนียม</p>
          ) : (
            <>
              <table className="w-full border-collapse border border-slate-300 text-[10px]">
                <thead>
                  <tr className="bg-slate-100 text-slate-800 font-bold">
                    {showImages && (
                      <th className="border border-slate-300 px-1 py-1.5 w-14 text-center">
                        รูปหน้าตัด
                      </th>
                    )}
                    <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-left">
                      แบรนด์
                    </th>
                    <th className="border border-slate-300 px-1.5 py-1.5 w-24 text-left">
                      รหัสหน้าตัด
                    </th>
                    <th className="border border-slate-300 px-2 py-1.5 text-left">
                      ชื่อชิ้นส่วน
                    </th>
                    <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-center">
                      เส้นโรงงาน
                    </th>
                    <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-right">
                      {showPrices ? "จำนวน" : "จำนวนเส้นรวม"}
                    </th>
                    {showPrices && (
                      <>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-18 text-right">
                          ราคา/เส้น
                        </th>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-right">
                          รวม (บาท)
                        </th>
                      </>
                    )}
                  </tr>
                </thead>
                <tbody>
                  {data.aluminumGroups.map((g, idx) => (
                    <tr
                      key={`alu-${g.brand}-${g.code}-${idx}`}
                      className="break-inside-avoid"
                    >
                      {showImages && (
                        <td className="border border-slate-300 p-1 text-center align-middle">
                          {g.imageUrl ? (
                            <button
                              type="button"
                              onClick={() =>
                                setZoomImg({
                                  src: g.imageUrl,
                                  title: `${g.brand} · ${g.code}`,
                                  subtitle: `${g.partLabel} (${g.totalBars} เส้น)`,
                                })
                              }
                              className="group relative inline-flex items-center justify-center w-12 h-10 rounded border border-slate-200 bg-white p-0.5 overflow-hidden cursor-zoom-in print:cursor-default"
                              title="กดเพื่อดูรูปหน้าตัดขนาดใหญ่"
                            >
                              {/* eslint-disable-next-line @next/next/no-img-element */}
                              <img
                                src={g.imageUrl}
                                alt={`${g.brand} ${g.code}`}
                                className="max-w-full max-h-full object-contain"
                              />
                              <span className="print:hidden opacity-0 group-hover:opacity-100 absolute bottom-0 right-0 bg-slate-900/70 text-white p-0.5 rounded-tl">
                                <ZoomIn className="w-2.5 h-2.5" />
                              </span>
                            </button>
                          ) : (
                            <span className="text-slate-300 text-[9px]">-</span>
                          )}
                        </td>
                      )}
                      <td className="border border-slate-300 px-1.5 py-1.5 font-semibold text-slate-700">
                        {g.brand || "-"}
                      </td>
                      <td className="border border-slate-300 px-1.5 py-1.5 font-extrabold text-[#1E3A8A]">
                        {g.code || "-"}
                      </td>
                      <td className="border border-slate-300 px-2 py-1.5 text-slate-800">
                        {g.partLabel || "-"}
                      </td>
                      <td className="border border-slate-300 px-1.5 py-1.5 text-center tabular-nums">
                        {g.stockLengthMm} มม.
                      </td>
                      <td className="border border-slate-300 px-1.5 py-1.5 text-right font-bold tabular-nums">
                        <div>{g.totalBars} เส้น</div>
                        {showPrices && isActualMode && g.exactCutSumMm > 0 && (
                          <div className="text-[8.5px] font-normal text-slate-500">
                            (ใช้ {(g.exactCutSumMm / 1000).toFixed(2)} ม.)
                          </div>
                        )}
                      </td>
                      {showPrices && (
                        <>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right tabular-nums">
                            {fmtBaht(g.unitPricePerBar)}
                          </td>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right font-bold tabular-nums">
                            {fmtBaht(g.lineCost)}
                          </td>
                        </>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
              {showPrices && pricing && (
                <p className="text-right mt-1 text-[10.5px] font-extrabold text-[#1E3A8A] tabular-nums">
                  รวมค่าเส้นอลูมิเนียม: {fmtBaht(pricing.aluminumCost)} บาท
                </p>
              )}
            </>
          )}

          {/* 4.2 Consolidated Glass */}
          <h2 className="mt-3.5 mb-1.5 text-[11.5px] font-extrabold text-slate-900 break-after-avoid">
            กระจกสั่งตัดรวมทั้งโครงการ ({data.totalGlassPanels} แผ่น)
          </h2>
          {data.glassRows.length === 0 ? (
            <p className="text-[10.5px] text-slate-500">
              {data.excludedGlassTags.length > 0
                ? `ไม่รวมกระจก (${data.excludedGlassTags.join(", ")})`
                : "ไม่มีรายการกระจก"}
            </p>
          ) : (
            <>
              <table className="w-full border-collapse border border-slate-300 text-[10px]">
                <thead>
                  <tr className="bg-slate-100 text-slate-800 font-bold">
                    <th className="border border-slate-300 px-1.5 py-1.5 w-14 text-center">
                      รายการ
                    </th>
                    <th className="border border-slate-300 px-2 py-1.5 text-left">
                      ชนิดกระจก
                    </th>
                    <th className="border border-slate-300 px-2 py-1.5 w-36 text-left">
                      ขนาด
                    </th>
                    <th className="border border-slate-300 px-1.5 py-1.5 w-18 text-right">
                      จำนวน
                    </th>
                    {showGlassPrices && (
                      <>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-14 text-right">
                          ตร.ม.
                        </th>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-18 text-right">
                          ราคา/ตร.ม.
                        </th>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-right">
                          รวม (บาท)
                        </th>
                      </>
                    )}
                  </tr>
                </thead>
                <tbody>
                  {data.glassRows.map((g, idx) => (
                    <tr key={`glass-${idx}`} className="break-inside-avoid">
                      <td className="border border-slate-300 px-1.5 py-1.5 text-center font-bold text-[#1E3A8A]">
                        {g.tag}
                      </td>
                      <td className="border border-slate-300 px-2 py-1.5">
                        {g.name}
                      </td>
                      <td className="border border-slate-300 px-2 py-1.5 tabular-nums">
                        {g.sizeText}
                      </td>
                      <td className="border border-slate-300 px-1.5 py-1.5 text-right font-bold tabular-nums">
                        {g.totalPanels} แผ่น
                      </td>
                      {showGlassPrices && (
                        <>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right tabular-nums">
                            {g.areaSqM && g.areaSqM > 0
                              ? g.areaSqM.toFixed(2)
                              : "-"}
                          </td>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right tabular-nums">
                            {g.ratePerSqM && g.ratePerSqM > 0
                              ? fmtBaht(g.ratePerSqM)
                              : "-"}
                          </td>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right font-bold tabular-nums">
                            {fmtBaht(g.lineCost)}
                          </td>
                        </>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.excludedGlassTags.length > 0 && (
                <p className="mt-1 text-[9.5px] text-slate-500">
                  หมายเหตุ: รายการ {data.excludedGlassTags.join(", ")} ไม่รวมกระจก
                </p>
              )}
              {showGlassPrices && pricing && (
                <p className="text-right mt-1 text-[10.5px] font-extrabold text-[#1E3A8A] tabular-nums">
                  รวมค่ากระจก ({pricing.totalGlassAreaSqM.toFixed(2)} ตร.ม.):{" "}
                  {fmtBaht(pricing.glassCost)} บาท
                </p>
              )}
            </>
          )}

          {/* 4.3 Consolidated Hardware */}
          <h2 className="mt-3.5 mb-1.5 text-[11.5px] font-extrabold text-slate-900 break-after-avoid">
            อุปกรณ์ประกอบรวมทั้งโครงการ ({data.hardwareRows.length} รายการ)
          </h2>
          {data.hardwareRows.length === 0 ? (
            <p className="text-[10.5px] text-slate-500">
              {data.excludedHwTags.length > 0
                ? `ไม่รวมอุปกรณ์ประกอบ (${data.excludedHwTags.join(", ")})`
                : "ไม่มีรายการอุปกรณ์ประกอบ"}
            </p>
          ) : (
            <>
              <table className="w-full border-collapse border border-slate-300 text-[10px]">
                <thead>
                  <tr className="bg-slate-100 text-slate-800 font-bold">
                    {showImages && (
                      <th className="border border-slate-300 px-1 py-1.5 w-14 text-center">
                        รูปอุปกรณ์
                      </th>
                    )}
                    <th className="border border-slate-300 px-2 py-1.5 w-28 text-left">
                      รหัส
                    </th>
                    <th className="border border-slate-300 px-2 py-1.5 text-left">
                      รายการอุปกรณ์
                    </th>
                    <th className="border border-slate-300 px-2 py-1.5 w-28 text-right">
                      จำนวนรวม
                    </th>
                    {showHwPrices && (
                      <>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-20 text-right">
                          ราคา/หน่วย
                        </th>
                        <th className="border border-slate-300 px-1.5 py-1.5 w-22 text-right">
                          รวม (บาท)
                        </th>
                      </>
                    )}
                  </tr>
                </thead>
                <tbody>
                  {data.hardwareRows.map((h, idx) => (
                    <tr
                      key={`hw-${h.code}-${idx}`}
                      className="break-inside-avoid"
                    >
                      {showImages && (
                        <td className="border border-slate-300 p-1 text-center align-middle">
                          {h.imageUrl ? (
                            <button
                              type="button"
                              onClick={() =>
                                setZoomImg({
                                  src: h.imageUrl,
                                  title: h.code ? `${h.code} · ${h.name}` : h.name,
                                  subtitle: `จำนวนรวม: ${h.displayQty}`,
                                })
                              }
                              className="group relative inline-flex items-center justify-center w-12 h-11 rounded border border-slate-200 bg-white p-0.5 overflow-hidden cursor-zoom-in print:cursor-default"
                              title="กดเพื่อดูรูปอุปกรณ์ขนาดใหญ่"
                            >
                              {/* eslint-disable-next-line @next/next/no-img-element */}
                              <img
                                src={h.imageUrl}
                                alt={h.name}
                                className="max-w-full max-h-full object-contain"
                              />
                              <span className="print:hidden opacity-0 group-hover:opacity-100 absolute bottom-0 right-0 bg-slate-900/70 text-white p-0.5 rounded-tl">
                                <ZoomIn className="w-2.5 h-2.5" />
                              </span>
                            </button>
                          ) : (
                            <span className="text-slate-300 text-[9px]">-</span>
                          )}
                        </td>
                      )}
                      <td className="border border-slate-300 px-2 py-1.5 font-extrabold text-[#1E3A8A]">
                        {h.code || "-"}
                      </td>
                      <td className="border border-slate-300 px-2 py-1.5 text-slate-800">
                        <div>{h.name}</div>
                        {h.colorHint && (
                          <div className="text-[9px] text-slate-500">
                            สีอ้างอิง: {h.colorHint}
                          </div>
                        )}
                      </td>
                      <td className="border border-slate-300 px-2 py-1.5 text-right font-bold tabular-nums">
                        {h.displayQty}
                      </td>
                      {showHwPrices && (
                        <>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right tabular-nums">
                            {fmtBaht(h.unitPrice)}
                          </td>
                          <td className="border border-slate-300 px-1.5 py-1.5 text-right font-bold tabular-nums">
                            {fmtBaht(h.lineCost)}
                          </td>
                        </>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.excludedHwTags.length > 0 && (
                <p className="mt-1 text-[9.5px] text-slate-500">
                  หมายเหตุ: รายการ {data.excludedHwTags.join(", ")} ไม่รวมอุปกรณ์ประกอบ
                </p>
              )}
              {showHwPrices && pricing && (
                <p className="text-right mt-1 text-[10.5px] font-extrabold text-[#1E3A8A] tabular-nums">
                  รวมค่าอุปกรณ์ประกอบ: {fmtBaht(pricing.hardwareCost)} บาท
                </p>
              )}
            </>
          )}

          {/* Optional Material Cost Summary Box */}
          {showPrices && pricing && (
            <div className="mt-4 p-3 rounded-lg bg-slate-50 border border-[#1E3A8A] break-inside-avoid">
              <p className="text-[11px] font-extrabold text-[#1E3A8A] mb-1.5">
                สรุปต้นทุนวัสดุรวมทั้งโครงการ (ตามราคาในระบบ)
              </p>
              <div className="space-y-1 text-[10.5px]">
                <div className="flex justify-between">
                  <span>ค่าเส้นอลูมิเนียมรวม</span>
                  <span className="tabular-nums">
                    {fmtBaht(pricing.aluminumCost)} บาท
                  </span>
                </div>
                {pricing.includeGlass && (
                  <div className="flex justify-between">
                    <span>
                      ค่ากระจกรวม
                      {pricing.totalGlassAreaSqM > 0
                        ? ` (${pricing.totalGlassAreaSqM.toFixed(2)} ตร.ม.)`
                        : ""}
                    </span>
                    <span className="tabular-nums">
                      {fmtBaht(pricing.glassCost)} บาท
                    </span>
                  </div>
                )}
                {pricing.includeHardware && (
                  <div className="flex justify-between">
                    <span>ค่าอุปกรณ์ประกอบรวม</span>
                    <span className="tabular-nums">
                      {fmtBaht(pricing.hardwareCost)} บาท
                    </span>
                  </div>
                )}
                <div className="pt-1.5 mt-1 border-t border-slate-300 flex justify-between font-extrabold text-[#1E3A8A] text-[11.5px]">
                  <span>รวมต้นทุนวัสดุทั้งหมด (ก่อนค่าแรง/กำไร/VAT)</span>
                  <span className="tabular-nums">
                    {fmtBaht(pricing.totalCost)} บาท
                  </span>
                </div>
              </div>
              <p className="mt-1 text-[9px] text-slate-500">
                หมายเหตุ: ราคาอ้างอิงจากฐานข้อมูลและราคาที่ตั้งไว้ในระบบ (ยังไม่รวมค่าแรง กำไร และ VAT 7%)
              </p>
            </div>
          )}
        </section>
      )}

      {/* Footer */}
      <div className="mt-5 pt-2 border-t border-slate-200 flex items-center justify-between text-[9px] text-slate-400">
        <span>
          สร้างจากระบบ {company.nameTh} (AP App Aluminum Profile)
        </span>
        <span>อัปเดตล่าสุด {dateLabel}</span>
      </div>

      {/* Tap-to-Zoom Lightbox (Hidden on Print) */}
      {zoomImg && (
        <div
          className="fixed inset-0 z-50 bg-slate-900/75 flex items-center justify-center p-4 print:hidden"
          onClick={() => setZoomImg(null)}
        >
          <div
            className="bg-white rounded-2xl max-w-md w-full p-4 shadow-2xl border border-slate-200"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-start justify-between gap-2 mb-3">
              <div className="min-w-0">
                <h3 className="text-sm font-extrabold text-slate-900 truncate">
                  {zoomImg.title}
                </h3>
                {zoomImg.subtitle && (
                  <p className="text-xs text-slate-500 mt-0.5">
                    {zoomImg.subtitle}
                  </p>
                )}
              </div>
              <button
                type="button"
                onClick={() => setZoomImg(null)}
                className="p-1.5 rounded-lg text-slate-500 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            <div className="bg-slate-50 rounded-xl border border-slate-200 p-4 flex items-center justify-center min-h-[220px]">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={zoomImg.src}
                alt={zoomImg.title}
                className="max-h-[340px] max-w-full object-contain"
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
