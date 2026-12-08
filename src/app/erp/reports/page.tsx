"use client";

import { useEffect, useRef, useState } from "react";
import { Download, BarChart3, Calendar } from "lucide-react";
import { formatMoney, getLastDayOfMonth } from "@/lib/erp-calc";
import { currentBangkokYearMonth } from "@/lib/bangkok-date";

interface ReportSummary {
  salesCount: number;
  salesRevenueBeforeVat: number;
  vatOutput: number;
  salesGrandTotal: number;
  expenseCount: number;
  expenseBeforeVat: number;
  vatInput: number;
  expenseTotal: number;
  netVatPayable: number;
  payrollRunCount: number;
  payrollTotal: number;
  payrollSsoTotal: number;
  payrollEmployerSsoTotal: number;
  netProfitEstimate: number;
  whtCount: number;
  whtByForm: {
    PND3: { count: number; base: number; tax: number };
    PND53: { count: number; base: number; tax: number };
    PND1A: { count: number; base: number; tax: number };
  };
  expenseByCategory: Record<string, number>;
}

export default function ErpReportsPage() {
  const { year: y, month: m, ym } = currentBangkokYearMonth();
  const lastDay = String(getLastDayOfMonth(y, m)).padStart(2, "0");
  const [from, setFrom] = useState(`${ym}-01`);
  const [to, setTo] = useState(`${ym}-${lastDay}`);
  const [summary, setSummary] = useState<ReportSummary | null>(null);
  const [canViewPayroll, setCanViewPayroll] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const abortRef = useRef<AbortController | null>(null);
  const reqSeqRef = useRef(0);

  async function load(f = from, t = to) {
    if (abortRef.current) abortRef.current.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    setLoading(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/reports/summary?from=${f}&to=${t}`, {
        signal: ac.signal,
      });
      if (seq !== reqSeqRef.current) return;
      if (res.ok) {
        const d = await res.json();
        if (seq !== reqSeqRef.current) return;
        setSummary(d.summary);
        setCanViewPayroll(Boolean(d.canViewPayroll));
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== reqSeqRef.current) return;
        setError(d.error || "ไม่สามารถโหลดข้อมูลรายงานได้");
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== reqSeqRef.current) return;
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      if (seq === reqSeqRef.current) setLoading(false);
    }
  }

  useEffect(() => {
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;
    fetch(`/api/erp/reports/summary?from=${from}&to=${to}`, { signal: ac.signal })
      .then(async (res) => {
        if (seq !== reqSeqRef.current) return;
        if (!res.ok) {
          const d = await res.json().catch(() => ({}));
          if (seq !== reqSeqRef.current) return;
          setError(d.error || "ไม่สามารถโหลดข้อมูลรายงานได้");
          setLoading(false);
          return;
        }
        const d = await res.json();
        if (seq !== reqSeqRef.current) return;
        setError("");
        setSummary(d.summary);
        setCanViewPayroll(Boolean(d.canViewPayroll));
        setLoading(false);
      })
      .catch((err) => {
        if (err?.name === "AbortError" || seq !== reqSeqRef.current) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      });
    return () => {
      ac.abort();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">ศูนย์รายงาน & ส่งออกให้สำนักงานบัญชี</h1>
          <p className="text-sm text-slate-500">
            สรุปรายรับ-รายจ่าย, ภาษีขาย/ภาษีซื้อ (ภ.พ.30), สรุป 50 ทวิ (ภ.ง.ด.3/53) และค่าแรง พร้อมไฟล์ CSV เปิดใน Excel ได้ทันที
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2 bg-white border border-slate-200 rounded-xl p-2">
          <Calendar className="w-4 h-4 text-slate-400 ml-1" />
          <input
            type="date"
            value={from}
            onChange={(e) => setFrom(e.target.value)}
            className="text-xs px-2 py-1 border border-slate-200 rounded-lg"
          />
          <span className="text-xs text-slate-400">ถึง</span>
          <input
            type="date"
            value={to}
            onChange={(e) => setTo(e.target.value)}
            className="text-xs px-2 py-1 border border-slate-200 rounded-lg"
          />
          <button
            type="button"
            onClick={() => load(from, to)}
            className="px-3 py-1.5 rounded-lg bg-blue-700 text-white text-xs font-semibold hover:bg-blue-800"
          >
            ดูรายงาน
          </button>
        </div>
      </div>

      {/* Export Buttons Bar */}
      <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-3">
        <p className="text-xs font-bold text-slate-600 uppercase tracking-wider">
          ดาวน์โหลดตารางสรุปส่งสำนักงานบัญชี (Excel CSV — รองรับภาษาไทย UTF-8 BOM)
        </p>
        <div className="flex flex-wrap gap-2.5">
          <a
            href={`/api/erp/reports/export?type=sales&from=${from}&to=${to}`}
            download
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-blue-50 hover:bg-blue-100 text-blue-800 border border-blue-200 text-xs font-semibold"
          >
            <Download className="w-4 h-4" />
            รายงานเอกสารขาย / ภาษีขาย (CSV)
          </a>
          <a
            href={`/api/erp/reports/export?type=expenses&from=${from}&to=${to}`}
            download
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-amber-50 hover:bg-amber-100 text-amber-900 border border-amber-200 text-xs font-semibold"
          >
            <Download className="w-4 h-4" />
            รายงานค่าใช้จ่าย / ภาษีซื้อ (CSV)
          </a>
          <a
            href={`/api/erp/reports/export?type=wht&from=${from}&to=${to}`}
            download
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-indigo-50 hover:bg-indigo-100 text-indigo-800 border border-indigo-200 text-xs font-semibold"
          >
            <Download className="w-4 h-4" />
            รายงานหัก ณ ที่จ่าย 50 ทวิ ภ.ง.ด.3/53 (CSV)
          </a>
          {canViewPayroll && (
            <a
              href={`/api/erp/payroll/export?year=${from.slice(0, 4)}`}
              download
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-emerald-50 hover:bg-emerald-100 text-emerald-800 border border-emerald-200 text-xs font-semibold"
            >
              <Download className="w-4 h-4" />
              รายงานค่าแรงลูกน้องสะสมทั้งปี (CSV)
            </a>
          )}
          <a
            href="/api/erp/reports/export?type=inventory"
            download
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-teal-50 hover:bg-teal-100 text-teal-800 border border-teal-200 text-xs font-semibold"
          >
            <Download className="w-4 h-4" />
            ยอดคงเหลือ & มูลค่าสต็อกอุปกรณ์ (CSV)
          </a>
          <a
            href={`/api/erp/reports/export?type=stock_ledger&from=${from}&to=${to}`}
            download
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-800 border border-slate-300 text-xs font-semibold"
          >
            <Download className="w-4 h-4" />
            ประวัติรับเข้า–เบิกออก Stock Card (CSV)
          </a>
        </div>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {loading && !summary && (
        <div className="p-10 text-center text-sm text-slate-400">กำลังโหลดข้อมูลรายงาน...</div>
      )}

      {summary && (
        <>
          <div className={`grid grid-cols-1 sm:grid-cols-2 ${canViewPayroll ? "lg:grid-cols-4" : "lg:grid-cols-3"} gap-4`}>
            <div className="bg-white rounded-2xl border border-slate-200 p-5">
              <p className="text-xs font-semibold text-slate-500">รายได้ก่อน VAT ({summary.salesCount} ฉบับ)</p>
              <p className="text-2xl font-bold text-emerald-700 font-mono mt-1">
                ฿{formatMoney(summary.salesRevenueBeforeVat)}
              </p>
              <p className="text-xs text-slate-500 mt-1">ภาษีขาย (VAT Output): ฿{formatMoney(summary.vatOutput)}</p>
            </div>
            <div className="bg-white rounded-2xl border border-slate-200 p-5">
              <p className="text-xs font-semibold text-slate-500">ค่าใช้จ่ายร้าน ({summary.expenseCount} รายการ)</p>
              <p className="text-2xl font-bold text-amber-700 font-mono mt-1">
                ฿{formatMoney(summary.expenseTotal)}
              </p>
              <p className="text-xs text-slate-500 mt-1">ภาษีซื้อ (VAT Input): ฿{formatMoney(summary.vatInput)}</p>
            </div>
            {canViewPayroll && (
              <div className="bg-white rounded-2xl border border-slate-200 p-5">
                <p className="text-xs font-semibold text-slate-500">ค่าแรงลูกน้อง ({summary.payrollRunCount} งวด)</p>
                <p className="text-2xl font-bold text-indigo-700 font-mono mt-1">
                  ฿{formatMoney(summary.payrollTotal)}
                </p>
                <p className="text-xs text-slate-500 mt-1">
                  ปกส. ลูกจ้าง+นายจ้าง: ฿{formatMoney(summary.payrollSsoTotal + (summary.payrollEmployerSsoTotal ?? summary.payrollSsoTotal))}
                </p>
              </div>
            )}
            <div className="bg-slate-900 text-white rounded-2xl p-5">
              <p className="text-xs font-semibold text-slate-400">
                {canViewPayroll
                  ? "กำไรเบื้องต้น (รายรับ − ค่าใช้จ่าย − ค่าแรงและ ปกส.)"
                  : "กำไรเบื้องต้น (รายรับ − ค่าใช้จ่าย)"}
              </p>
              <p className="text-2xl font-bold text-emerald-400 font-mono mt-1">
                ฿{formatMoney(summary.netProfitEstimate)}
              </p>
              <p className="text-xs text-slate-400 mt-1">
                VAT สุทธิ (ขาย − ซื้อ): ฿{formatMoney(summary.netVatPayable)}
              </p>
            </div>
          </div>

          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
            <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-3">
              <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                <BarChart3 className="w-4 h-4 text-indigo-600" />
                สรุปภาษีหัก ณ ที่จ่าย (50 ทวิ) แยกตามแบบยื่น
              </h2>
              <table className="w-full text-xs">
                <thead className="bg-slate-50 border-y border-slate-200 font-bold text-slate-600">
                  <tr>
                    <th className="p-2.5 text-left">แบบภาษี</th>
                    <th className="p-2.5 text-right">จำนวนฉบับ</th>
                    <th className="p-2.5 text-right">ฐานเงินได้รวม</th>
                    <th className="p-2.5 text-right">ภาษีหักนำส่งรวม</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {[
                    { k: "PND3" as const, label: "ภ.ง.ด.3 (บุคคลธรรมดา)" },
                    { k: "PND53" as const, label: "ภ.ง.ด.53 (นิติบุคคล)" },
                    { k: "PND1A" as const, label: "ภ.ง.ด.1ก (เงินเดือน 40(1))" },
                  ].map((r) => (
                    <tr key={r.k}>
                      <td className="p-2.5 font-semibold text-slate-800">{r.label}</td>
                      <td className="p-2.5 text-right font-mono">{summary.whtByForm[r.k].count}</td>
                      <td className="p-2.5 text-right font-mono">฿{formatMoney(summary.whtByForm[r.k].base)}</td>
                      <td className="p-2.5 text-right font-mono font-bold text-amber-800">
                        ฿{formatMoney(summary.whtByForm[r.k].tax)}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-3">
              <h2 className="text-sm font-bold text-slate-900">สรุปค่าใช้จ่ายแยกหมวดหมู่</h2>
              {Object.keys(summary.expenseByCategory).length === 0 ? (
                <p className="text-xs text-slate-400 py-6 text-center">ยังไม่มีค่าใช้จ่ายในช่วงวันที่เลือก</p>
              ) : (
                <div className="space-y-2">
                  {Object.entries(summary.expenseByCategory)
                    .sort((a, b) => b[1] - a[1])
                    .map(([cat, total]) => (
                      <div key={cat} className="flex justify-between items-center text-xs bg-slate-50 px-3 py-2 rounded-xl">
                        <span className="font-medium text-slate-700">{cat}</span>
                        <span className="font-mono font-bold text-slate-900">฿{formatMoney(total)}</span>
                      </div>
                    ))}
                </div>
              )}
            </div>
          </div>
        </>
      )}
    </div>
  );
}
