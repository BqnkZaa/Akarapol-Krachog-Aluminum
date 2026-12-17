"use client";

import { useEffect, useState } from "react";
import { useParams } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Printer } from "lucide-react";
import { formatMoney, formatThaiDate, round2 } from "@/lib/erp-calc";

interface SlipItem {
  id: string;
  empCode: string;
  employeeName: string;
  nickname: string;
  department: string;
  wageType: string;
  paymentMethod: string;
  bankName: string;
  bankAccountNo: string;
  workDays: number;
  wageRate: number;
  basePay: number;
  otAmount: number;
  allowanceAmount: number;
  otherAddAmount: number;
  advanceDeduct: number;
  absenceDeduct: number;
  otherDeduct: number;
  ssoEmployee: number;
  grossPay: number;
  netPay: number;
  note: string;
}

interface SlipRun {
  id: string;
  runCode: string;
  title: string;
  periodStart: string;
  periodEnd: string;
  payDate: string;
  totalGross: number;
  totalSso: number;
  totalNetPay: number;
  items: SlipItem[];
}

export default function PrintPayslipPage() {
  const params = useParams();
  const runId = String(params.runId);

  const [run, setRun] = useState<SlipRun | null>(null);
  const [companyName, setCompanyName] = useState("บริษัท อัครพลกระจกอลูมิเนียม จำกัด");
  const [ssoRate, setSsoRate] = useState(5);
  const [loadError, setLoadError] = useState("");
  const [viewMode, setViewMode] = useState<"SLIPS" | "SUMMARY">("SLIPS");

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch(`/api/erp/payroll/runs/${runId}`, { signal: ac.signal })
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setLoadError(
            d.error ||
              (r.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงสลิปค่าแรง"
                : "ไม่พบรอบจ่ายค่าแรงนี้")
          );
          return;
        }
        const d = await r.json();
        if (!active) return;
        setLoadError("");
        if (d?.run) setRun(d.run);
        if (d?.company?.nameTh) setCompanyName(d.company.nameTh);
        if (d?.company?.ssoRatePercent !== undefined) setSsoRate(d.company.ssoRatePercent);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถโหลดสลิปค่าจ้างได้ กรุณาลองใหม่");
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [runId]);

  if (loadError) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 p-8 max-w-md w-full text-center space-y-4">
          <p className="text-sm font-bold text-red-700">{loadError}</p>
          <Link
            href="/erp/payroll/runs"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            กลับไปหน้ารอบจ่ายค่าแรง
          </Link>
        </div>
      </div>
    );
  }

  if (!run) {
    return <div className="p-12 text-center text-sm text-slate-500">กำลังเตรียมสลิปค่าจ้าง...</div>;
  }

  return (
    <div className="min-h-screen bg-slate-200 py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
          .payslip-card { break-inside: avoid; }
        }
      `}</style>

      <div className="max-w-[210mm] mx-auto mb-4 px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-3 print:hidden">
        <div className="flex items-center gap-3">
          <Link href={`/erp/payroll/runs/${run.id}`} className="text-slate-300 hover:text-white inline-flex items-center gap-1 text-xs font-semibold">
            <ArrowLeft className="w-4 h-4" />
            กลับ
          </Link>
          <span className="text-sm font-bold">{run.title}</span>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => setViewMode("SLIPS")}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold ${
              viewMode === "SLIPS" ? "bg-blue-600 text-white" : "bg-slate-800 text-slate-300"
            }`}
          >
            สลิปรายบุคคล ({run.items.length})
          </button>
          <button
            type="button"
            onClick={() => setViewMode("SUMMARY")}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold ${
              viewMode === "SUMMARY" ? "bg-blue-600 text-white" : "bg-slate-800 text-slate-300"
            }`}
          >
            ตารางสรุปส่งสำนักงานบัญชี
          </button>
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

      {viewMode === "SLIPS" ? (
        <div className="max-w-[210mm] mx-auto space-y-4">
          {run.items.map((it) => {
            const totalDeduct = round2(it.advanceDeduct + it.absenceDeduct + it.otherDeduct + it.ssoEmployee);
            return (
              <div
                key={it.id}
                className="payslip-card bg-white border border-slate-300 rounded-xl p-5 shadow-xs print:shadow-none text-[12px]"
              >
                <div className="flex items-start justify-between border-b-2 border-blue-800 pb-2.5 mb-3">
                  <div>
                    <p className="font-bold text-[14px] text-slate-900">{companyName}</p>
                    <p className="text-[11px] text-slate-600">
                      ใบแจ้งยอดจ่ายค่าจ้าง / PAYSLIP · งวด {formatThaiDate(run.periodStart)} – {formatThaiDate(run.periodEnd)}
                    </p>
                  </div>
                  <div className="text-right text-[11px]">
                    <p className="font-bold text-blue-800">{run.runCode}</p>
                    <p className="text-slate-600">วันจ่าย: {formatThaiDate(run.payDate)}</p>
                  </div>
                </div>

                <div className="grid grid-cols-3 gap-2 bg-slate-50 rounded-lg p-2.5 mb-3 text-[11.5px]">
                  <div>
                    <span className="text-slate-500">รหัส / ชื่อ: </span>
                    <span className="font-bold">
                      {it.empCode} {it.employeeName} {it.nickname ? `(${it.nickname})` : ""}
                    </span>
                  </div>
                  <div>
                    <span className="text-slate-500">แผนก: </span>
                    <span className="font-semibold">{it.department}</span>
                  </div>
                  <div className="text-right">
                    <span className="text-slate-500">วิธีจ่าย: </span>
                    <span className="font-bold">
                      {it.paymentMethod === "TRANSFER"
                        ? `โอน ${it.bankName} ${it.bankAccountNo}`
                        : "เงินสด"}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-2 gap-4">
                  <div className="border border-slate-200 rounded-lg p-3 space-y-1">
                    <p className="font-bold text-emerald-800 border-b border-slate-100 pb-1">รายการรับ (Earnings)</p>
                    <div className="flex justify-between">
                      <span>
                        ค่าจ้าง ({it.workDays} {it.wageType === "DAILY" ? "วัน" : "งวด"} × ฿{formatMoney(it.wageRate)})
                      </span>
                      <span className="font-mono">{formatMoney(it.basePay)}</span>
                    </div>
                    {it.otAmount > 0 && (
                      <div className="flex justify-between">
                        <span>ค่าล่วงเวลา (OT)</span>
                        <span className="font-mono">{formatMoney(it.otAmount)}</span>
                      </div>
                    )}
                    {it.allowanceAmount > 0 && (
                      <div className="flex justify-between">
                        <span>เบี้ยเลี้ยง / ค่าเดินทาง</span>
                        <span className="font-mono">{formatMoney(it.allowanceAmount)}</span>
                      </div>
                    )}
                    {it.otherAddAmount > 0 && (
                      <div className="flex justify-between">
                        <span>ปรับเพิ่มอื่นๆ</span>
                        <span className="font-mono">{formatMoney(it.otherAddAmount)}</span>
                      </div>
                    )}
                    <div className="flex justify-between font-bold pt-1 border-t border-slate-100">
                      <span>รวมรายได้</span>
                      <span className="font-mono">฿{formatMoney(it.grossPay)}</span>
                    </div>
                  </div>

                  <div className="border border-slate-200 rounded-lg p-3 space-y-1">
                    <p className="font-bold text-red-800 border-b border-slate-100 pb-1">รายการหัก (Deductions)</p>
                    {it.advanceDeduct > 0 && (
                      <div className="flex justify-between">
                        <span>หักเบิกล่วงหน้า</span>
                        <span className="font-mono">{formatMoney(it.advanceDeduct)}</span>
                      </div>
                    )}
                    {it.absenceDeduct > 0 && (
                      <div className="flex justify-between">
                        <span>หักขาด / สาย</span>
                        <span className="font-mono">{formatMoney(it.absenceDeduct)}</span>
                      </div>
                    )}
                    {it.otherDeduct > 0 && (
                      <div className="flex justify-between">
                        <span>หักอื่นๆ</span>
                        <span className="font-mono">{formatMoney(it.otherDeduct)}</span>
                      </div>
                    )}
                    <div className="flex justify-between">
                      <span>ประกันสังคม ({ssoRate}%)</span>
                      <span className="font-mono">{formatMoney(it.ssoEmployee)}</span>
                    </div>
                    <div className="flex justify-between font-bold pt-1 border-t border-slate-100">
                      <span>รวมรายการหัก</span>
                      <span className="font-mono">฿{formatMoney(totalDeduct)}</span>
                    </div>
                  </div>
                </div>

                <div className="mt-3 flex items-center justify-between bg-blue-900 text-white rounded-lg px-4 py-2">
                  <span className="font-bold">ยอดรับสุทธิ (Net Pay)</span>
                  <span className="font-mono font-bold text-[15px]">฿{formatMoney(it.netPay)}</span>
                </div>
              </div>
            );
          })}
        </div>
      ) : (
        <div className="max-w-[210mm] mx-auto bg-white p-8 shadow-lg print:shadow-none text-[11.5px]">
          <div className="border-b-2 border-slate-900 pb-3 mb-4 flex justify-between">
            <div>
              <h1 className="text-[15px] font-bold">{companyName}</h1>
              <p className="text-slate-600">รายงานสรุปค่าจ้างประจำงวด — {run.title}</p>
            </div>
            <div className="text-right">
              <p className="font-bold">{run.runCode}</p>
              <p className="text-slate-600">วันจ่าย: {formatThaiDate(run.payDate)}</p>
            </div>
          </div>
          <table className="w-full border-collapse">
            <thead>
              <tr className="bg-slate-900 text-white text-[10.5px]">
                <th className="p-2 text-left border border-slate-300">รหัส</th>
                <th className="p-2 text-left border border-slate-300">ชื่อ-นามสกุล</th>
                <th className="p-2 text-center border border-slate-300">จ่ายแบบ</th>
                <th className="p-2 text-right border border-slate-300">วัน</th>
                <th className="p-2 text-right border border-slate-300">รายได้รวม</th>
                <th className="p-2 text-right border border-slate-300">เบิกล่วงหน้า/หัก</th>
                <th className="p-2 text-right border border-slate-300">ประกันสังคม</th>
                <th className="p-2 text-right border border-slate-300">รับสุทธิ</th>
              </tr>
            </thead>
            <tbody>
              {run.items.map((it) => (
                <tr key={it.id} className="break-inside-avoid">
                  <td className="p-1.5 border border-slate-200 font-mono">{it.empCode}</td>
                  <td className="p-1.5 border border-slate-200">
                    {it.employeeName} {it.nickname ? `(${it.nickname})` : ""}
                  </td>
                  <td className="p-1.5 border border-slate-200 text-center">
                    {it.paymentMethod === "TRANSFER" ? "โอน" : "สด"}
                  </td>
                  <td className="p-1.5 border border-slate-200 text-right font-mono">{it.workDays}</td>
                  <td className="p-1.5 border border-slate-200 text-right font-mono">{formatMoney(it.grossPay)}</td>
                  <td className="p-1.5 border border-slate-200 text-right font-mono">
                    {formatMoney(it.advanceDeduct + it.absenceDeduct + it.otherDeduct)}
                  </td>
                  <td className="p-1.5 border border-slate-200 text-right font-mono">{formatMoney(it.ssoEmployee)}</td>
                  <td className="p-1.5 border border-slate-200 text-right font-mono font-bold">{formatMoney(it.netPay)}</td>
                </tr>
              ))}
              <tr className="bg-slate-100 font-bold break-inside-avoid">
                <td colSpan={4} className="p-2 border border-slate-300 text-right">
                  รวมทั้งสิ้น ({run.items.length} คน)
                </td>
                <td className="p-2 border border-slate-300 text-right font-mono">{formatMoney(run.totalGross)}</td>
                <td className="p-2 border border-slate-300 text-right font-mono">
                  {formatMoney(
                    run.items.reduce((a, i) => a + i.advanceDeduct + i.absenceDeduct + i.otherDeduct, 0)
                  )}
                </td>
                <td className="p-2 border border-slate-300 text-right font-mono">{formatMoney(run.totalSso)}</td>
                <td className="p-2 border border-slate-300 text-right font-mono">฿{formatMoney(run.totalNetPay)}</td>
              </tr>
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
