"use client";

import { useEffect, useState } from "react";
import { useParams } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Save, Printer, Download, CheckCircle2 } from "lucide-react";
import { calculatePayrollItem, formatMoney, formatThaiDate, round2 } from "@/lib/erp-calc";

interface PayrollItemRow {
  id: string;
  employeeId: string;
  empCode: string;
  employeeName: string;
  nickname: string;
  department: string;
  wageType: string;
  paymentMethod: "TRANSFER" | "CASH";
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
  ssoEnabled: boolean;
  ssoManualOverride: boolean;
  ssoEmployee: number;
  ssoEmployer: number;
  grossPay: number;
  netPay: number;
  note: string;
}

interface PayrollRunDetail {
  id: string;
  runCode: string;
  title: string;
  cycleType: string;
  periodStart: string;
  periodEnd: string;
  payDate: string;
  status: string;
  items: PayrollItemRow[];
}

export default function PayrollRunSheetPage() {
  const params = useParams();
  const id = String(params.id);

  const [run, setRun] = useState<PayrollRunDetail | null>(null);
  const [ssoRate, setSsoRate] = useState(5);
  const [ssoCap, setSsoCap] = useState(375);
  const [channelFilter, setChannelFilter] = useState<"ALL" | "TRANSFER" | "CASH">("ALL");
  const [saving, setSaving] = useState(false);
  const [toast, setToast] = useState("");

  async function load() {
    const res = await fetch(`/api/erp/payroll/runs/${id}`);
    if (res.ok) {
      const d = await res.json();
      setRun(d.run);
      const rate = d.company?.ssoRatePercent ?? 5;
      const monthlyCap = d.company?.ssoMonthlyCap ?? 750;
      setSsoRate(rate);
      setSsoCap(d.run.cycleType === "MONTHLY" ? monthlyCap : round2(monthlyCap / 2));
    }
  }

  useEffect(() => {
    void load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id]);

  function recalcRow(row: PayrollItemRow): PayrollItemRow {
    const calc = calculatePayrollItem({
      wageType: row.wageType,
      workDays: row.workDays,
      wageRate: row.wageRate,
      otAmount: row.otAmount,
      allowanceAmount: row.allowanceAmount,
      otherAddAmount: row.otherAddAmount,
      advanceDeduct: row.advanceDeduct,
      absenceDeduct: row.absenceDeduct,
      otherDeduct: row.otherDeduct,
      ssoEnabled: row.ssoEnabled,
      ssoRatePercent: ssoRate,
      ssoCapForRun: ssoCap,
      ssoManualOverride: row.ssoManualOverride,
      ssoManualAmount: row.ssoEmployee,
    });
    return {
      ...row,
      basePay: calc.basePay,
      ssoEmployee: calc.ssoEmployee,
      ssoEmployer: calc.ssoEmployer,
      grossPay: calc.grossPay,
      netPay: calc.netPay,
    };
  }

  function updateRow(itemId: string, patch: Partial<PayrollItemRow>) {
    setRun((prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        items: prev.items.map((it) => (it.id === itemId ? recalcRow({ ...it, ...patch }) : it)),
      };
    });
  }

  async function saveSheet(nextStatus?: string) {
    if (!run) return;
    setSaving(true);
    const res = await fetch(`/api/erp/payroll/runs/${run.id}`, {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        status: nextStatus ?? run.status,
        items: run.items,
      }),
    });
    setSaving(false);
    if (res.ok) {
      const d = await res.json();
      setRun(d.run);
      setToast(nextStatus === "PAID" ? "ปิดรอบและบันทึกสถานะจ่ายแล้วเรียบร้อย" : "บันทึกตารางค่าแรงเรียบร้อยแล้ว");
      setTimeout(() => setToast(""), 3500);
    }
  }

  if (!run) {
    return <div className="p-10 text-center text-sm text-slate-500">กำลังโหลดตารางค่าแรง...</div>;
  }

  const visibleItems =
    channelFilter === "ALL" ? run.items : run.items.filter((it) => it.paymentMethod === channelFilter);

  const transferTotal = round2(
    run.items.filter((i) => i.paymentMethod === "TRANSFER").reduce((a, b) => a + b.netPay, 0)
  );
  const cashTotal = round2(
    run.items.filter((i) => i.paymentMethod === "CASH").reduce((a, b) => a + b.netPay, 0)
  );
  const totalSso = round2(run.items.reduce((a, b) => a + b.ssoEmployee, 0));
  const grandNet = round2(transferTotal + cashTotal);

  return (
    <div className="space-y-5">
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            href="/erp/payroll/runs"
            className="p-2 rounded-xl bg-white border border-slate-200 text-slate-600 hover:bg-slate-50"
          >
            <ArrowLeft className="w-4 h-4" />
          </Link>
          <div>
            <h1 className="text-xl font-bold text-slate-900">{run.title}</h1>
            <p className="text-xs text-slate-500">
              {run.runCode} · {formatThaiDate(run.periodStart)} – {formatThaiDate(run.periodEnd)} · วันจ่าย{" "}
              {formatThaiDate(run.payDate)} · ประกันสังคม {ssoRate}% (เพดานงวดนี้ {ssoCap} บาท)
            </p>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <a
            href={`/api/erp/payroll/export?runId=${run.id}`}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-xs font-semibold"
          >
            <Download className="w-4 h-4 text-emerald-700" />
            ส่งออก CSV
          </a>
          <Link
            href={`/erp/print/payslip/${run.id}`}
            target="_blank"
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-semibold"
          >
            <Printer className="w-4 h-4" />
            พิมพ์สลิป PDF
          </Link>
          <button
            type="button"
            disabled={saving}
            onClick={() => saveSheet()}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-semibold shadow-sm"
          >
            <Save className="w-4 h-4" />
            {saving ? "กำลังบันทึก..." : "บันทึกตารางค่าแรง"}
          </button>
          {run.status !== "PAID" && (
            <button
              type="button"
              disabled={saving}
              onClick={() => saveSheet("PAID")}
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-semibold"
            >
              <CheckCircle2 className="w-4 h-4" />
              ยืนยันจ่ายแล้ว
            </button>
          )}
        </div>
      </div>

      {toast && (
        <div className="rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          {toast}
        </div>
      )}

      {/* Transfer vs Cash Summary Strip */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
        <div className="bg-white rounded-2xl border border-slate-200 p-4">
          <p className="text-xs text-slate-500 font-semibold">ยอดโอนธนาคาร (Transfer)</p>
          <p className="text-xl font-bold text-blue-700 font-mono mt-1">฿{formatMoney(transferTotal)}</p>
        </div>
        <div className="bg-white rounded-2xl border border-slate-200 p-4">
          <p className="text-xs text-slate-500 font-semibold">ยอดเตรียมเงินสด (Cash)</p>
          <p className="text-xl font-bold text-amber-700 font-mono mt-1">฿{formatMoney(cashTotal)}</p>
        </div>
        <div className="bg-white rounded-2xl border border-slate-200 p-4">
          <p className="text-xs text-slate-500 font-semibold">ประกันสังคมลูกจ้างรวม (5%)</p>
          <p className="text-xl font-bold text-slate-800 font-mono mt-1">฿{formatMoney(totalSso)}</p>
        </div>
        <div className="bg-slate-900 text-white rounded-2xl p-4">
          <p className="text-xs text-slate-400 font-semibold">ยอดจ่ายสุทธิรวมทั้งงวด</p>
          <p className="text-xl font-bold text-emerald-400 font-mono mt-1">฿{formatMoney(grandNet)}</p>
        </div>
      </div>

      {/* Filter Tabs */}
      <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1 text-xs font-semibold">
        {(["ALL", "TRANSFER", "CASH"] as const).map((ch) => (
          <button
            key={ch}
            type="button"
            onClick={() => setChannelFilter(ch)}
            className={`px-3.5 py-1.5 rounded-lg ${
              channelFilter === ch ? "bg-blue-700 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            {ch === "ALL"
              ? `ทั้งหมด (${run.items.length})`
              : ch === "TRANSFER"
              ? `เงินโอน (${run.items.filter((x) => x.paymentMethod === "TRANSFER").length})`
              : `เงินสด (${run.items.filter((x) => x.paymentMethod === "CASH").length})`}
          </button>
        ))}
      </div>

      {/* Spreadsheet Grid */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-xs">
          <thead className="bg-slate-50 border-b border-slate-200 font-bold text-slate-600">
            <tr>
              <th className="px-3 py-3 text-left sticky left-0 bg-slate-50 z-10 min-w-[160px]">ช่าง / พนักงาน</th>
              <th className="px-2 py-3 text-center w-20">จ่ายแบบ</th>
              <th className="px-2 py-3 text-right w-20">วัน (0.5 ได้)</th>
              <th className="px-2 py-3 text-right w-24">ค่าแรง/หน่วย</th>
              <th className="px-2 py-3 text-right w-24">ค่าจ้างพื้นฐาน</th>
              <th className="px-2 py-3 text-right w-24 text-emerald-700">+ OT</th>
              <th className="px-2 py-3 text-right w-24 text-emerald-700">+ เบี้ยเลี้ยง</th>
              <th className="px-2 py-3 text-right w-24 text-red-700">− เบิกล่วงหน้า</th>
              <th className="px-2 py-3 text-right w-24 text-red-700">− หักอื่นๆ</th>
              <th className="px-2 py-3 text-right w-24 text-amber-700">− ประกันสังคม</th>
              <th className="px-3 py-3 text-right w-28 bg-blue-50/70 text-blue-900">รับสุทธิ (บาท)</th>
              <th className="px-2 py-3 text-left min-w-[120px]">หมายเหตุ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {visibleItems.map((it) => (
              <tr key={it.id} className="hover:bg-slate-50/70">
                <td className="px-3 py-2.5 sticky left-0 bg-white border-r border-slate-100">
                  <p className="font-bold text-slate-900">
                    <span className="font-mono text-blue-700 mr-1">{it.empCode}</span>
                    {it.employeeName}
                  </p>
                  <p className="text-[10.5px] text-slate-500">
                    {it.nickname ? `(${it.nickname}) · ` : ""}
                    {it.department}
                  </p>
                </td>
                <td className="px-1.5 py-2 text-center">
                  <select
                    value={it.paymentMethod}
                    onChange={(e) =>
                      updateRow(it.id, { paymentMethod: e.target.value as "TRANSFER" | "CASH" })
                    }
                    className="px-1.5 py-1 rounded border border-slate-200 text-[11px] bg-white"
                  >
                    <option value="TRANSFER">โอน</option>
                    <option value="CASH">สด</option>
                  </select>
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="0.5"
                    min="0"
                    value={it.workDays}
                    onChange={(e) => updateRow(it.id, { workDays: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-blue-300 bg-blue-50/30 text-right font-mono font-bold"
                  />
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="10"
                    value={it.wageRate}
                    onChange={(e) => updateRow(it.id, { wageRate: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-right font-mono"
                  />
                </td>
                <td className="px-2 py-2 text-right font-mono font-semibold text-slate-700">
                  {formatMoney(it.basePay)}
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="10"
                    value={it.otAmount}
                    onChange={(e) => updateRow(it.id, { otAmount: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-emerald-200 text-right font-mono"
                  />
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="10"
                    value={it.allowanceAmount}
                    onChange={(e) => updateRow(it.id, { allowanceAmount: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-emerald-200 text-right font-mono"
                  />
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="10"
                    value={it.advanceDeduct}
                    onChange={(e) => updateRow(it.id, { advanceDeduct: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-red-200 text-right font-mono"
                  />
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="10"
                    value={it.otherDeduct}
                    onChange={(e) => updateRow(it.id, { otherDeduct: Number(e.target.value) || 0 })}
                    className="w-full px-2 py-1.5 rounded-lg border border-red-200 text-right font-mono"
                  />
                </td>
                <td className="px-1.5 py-2">
                  <input
                    type="number"
                    step="1"
                    value={it.ssoEmployee}
                    onChange={(e) =>
                      updateRow(it.id, {
                        ssoManualOverride: true,
                        ssoEmployee: Number(e.target.value) || 0,
                      })
                    }
                    className="w-full px-2 py-1.5 rounded-lg border border-amber-200 text-right font-mono"
                    title="คำนวณ 5% อัตโนมัติ หรือพิมพ์แก้เองได้"
                  />
                </td>
                <td className="px-3 py-2 text-right font-mono font-bold text-blue-900 bg-blue-50/40 text-sm">
                  {formatMoney(it.netPay)}
                </td>
                <td className="px-1.5 py-2">
                  <input
                    value={it.note}
                    onChange={(e) => updateRow(it.id, { note: e.target.value })}
                    placeholder="หมายเหตุ..."
                    className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-xs"
                  />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
