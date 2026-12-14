"use client";

import { useEffect, useState } from "react";
import { useParams, useRouter } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Save, Printer, Download, CheckCircle2, UserPlus, Sparkles, Trash2 } from "lucide-react";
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
  const router = useRouter();
  const id = String(params.id);

  const [run, setRun] = useState<PayrollRunDetail | null>(null);
  const [ssoRate, setSsoRate] = useState(5);
  const [monthlySsoCap, setMonthlySsoCap] = useState(750);
  const [priorMonthlySso, setPriorMonthlySso] = useState<Record<string, number>>({});
  const [channelFilter, setChannelFilter] = useState<"ALL" | "TRANSFER" | "CASH">("ALL");
  const [saving, setSaving] = useState(false);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const [loadErrorState, setLoadErrorState] = useState<{ runId: string; message: string }>({
    runId: "",
    message: "",
  });
  const loadError = loadErrorState.runId === id ? loadErrorState.message : "";

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch(`/api/erp/payroll/runs/${id}`, { signal: ac.signal })
      .then(async (res) => {
        if (!active) return;
        if (res.ok) {
          const d = await res.json();
          if (!active) return;
          setLoadErrorState({ runId: id, message: "" });
          setRun(d.run);
          setSsoRate(d.company?.ssoRatePercent ?? 5);
          setMonthlySsoCap(d.company?.ssoMonthlyCap ?? 750);
          setPriorMonthlySso(d.priorMonthlySso || {});
        } else {
          const d = await res.json().catch(() => ({}));
          if (!active) return;
          setLoadErrorState({
            runId: id,
            message:
              d.error ||
              (res.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงระบบค่าแรง"
                : "ไม่พบรอบจ่ายค่าแรงนี้"),
          });
        }
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadErrorState({
          runId: id,
          message: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่",
        });
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [id]);

  function recalcRow(row: PayrollItemRow): PayrollItemRow {
    const prior = priorMonthlySso[row.employeeId] || 0;
    const remainingCap = Math.max(0, round2(monthlySsoCap - prior));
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
      ssoCapForRun: remainingCap,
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

  function bulkFillDailyWorkDays(days: number) {
    setRun((prev) => {
      if (!prev) return prev;
      return {
        ...prev,
        items: prev.items.map((it) =>
          it.wageType === "DAILY" ? recalcRow({ ...it, workDays: days }) : it
        ),
      };
    });
    setToast(`กรอก ${days} วันให้ช่างรายวันทุกคนแล้ว (แก้เฉพาะคนที่ขาด/ทำครึ่งวันได้เลย)`);
    setTimeout(() => setToast(""), 3500);
  }

  async function syncNewEmployees() {
    if (!run || saving) return;
    setSaving(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/payroll/runs/${run.id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          syncNewEmployees: true,
          items: run.items,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        setRun(d.run);
        setPriorMonthlySso(d.priorMonthlySso || {});
        setToast(
          d.addedCount > 0
            ? `บันทึกข้อมูลปัจจุบันและดึงช่างที่เพิ่มใหม่เข้าตาราง ${d.addedCount} คนแล้ว`
            : "บันทึกข้อมูลปัจจุบันแล้ว — รายชื่อช่างในงวดนี้ครบทุกคนแล้ว"
        );
        setTimeout(() => setToast(""), 3500);
      } else {
        setError(d.error || "ดึงรายชื่อช่างเพิ่มใหม่ไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function saveSheet(nextStatus?: string) {
    if (!run || saving) return;
    setSaving(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/payroll/runs/${run.id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          status: nextStatus ?? run.status,
          items: run.items,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        setRun(d.run);
        setToast(nextStatus === "PAID" ? "ปิดรอบและบันทึกสถานะจ่ายแล้วเรียบร้อย" : "บันทึกตารางค่าแรงเรียบร้อยแล้ว");
        setTimeout(() => setToast(""), 3500);
      } else {
        setError(d.error || "บันทึกตารางค่าแรงไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  if (loadError) {
    return (
      <div className="p-10 text-center space-y-3">
        <p className="text-sm font-semibold text-red-700">{loadError}</p>
        <Link
          href="/erp/payroll/runs"
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          กลับไปหน้ารอบจ่ายค่าแรง
        </Link>
      </div>
    );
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

  async function handleDeleteRun() {
    if (!run || saving) return;
    if (
      !confirm(
        `ยืนยันลบรอบจ่ายค่าแรง "${run.title}" (${run.runCode}) ?\nรอบนี้จะถูกลบออกจากทั้งบนเว็บและแอป`
      )
    ) {
      return;
    }
    setSaving(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/payroll/runs/${run.id}`, {
        method: "DELETE",
      });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบรอบจ่ายค่าแรงไม่สำเร็จ");
        return;
      }
      router.push("/erp/payroll/runs");
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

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
              {formatThaiDate(run.payDate)} · ประกันสังคม {ssoRate}% (เพดานสะสมรายเดือน {monthlySsoCap} บาท)
            </p>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            disabled={saving}
            onClick={syncNewEmployees}
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-xs font-semibold"
          >
            <UserPlus className="w-3.5 h-3.5 text-blue-700" />
            ดึงช่างเพิ่มใหม่
          </button>
          <a
            href={`/api/erp/payroll/export?runId=${run.id}`}
            download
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
          <button
            type="button"
            disabled={saving}
            onClick={() => void handleDeleteRun()}
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-red-200 hover:bg-red-50 text-red-600 text-xs font-semibold"
          >
            <Trash2 className="w-3.5 h-3.5" />
            ลบรอบนี้
          </button>
        </div>
      </div>

      {toast && (
        <div className="rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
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
          <p className="text-xs text-slate-500 font-semibold">ประกันสังคมลูกจ้างรวม ({ssoRate}%)</p>
          <p className="text-xl font-bold text-slate-800 font-mono mt-1">฿{formatMoney(totalSso)}</p>
        </div>
        <div className="bg-slate-900 text-white rounded-2xl p-4">
          <p className="text-xs text-slate-400 font-semibold">ยอดจ่ายสุทธิรวมทั้งงวด</p>
          <p className="text-xl font-bold text-emerald-400 font-mono mt-1">฿{formatMoney(grandNet)}</p>
        </div>
      </div>

      {/* Filter Tabs + FlowPayroll Quick-Fill Workdays Shortcut */}
      <div className="flex flex-wrap items-center justify-between gap-3">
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

        <div className="flex flex-wrap items-center gap-1.5 text-xs">
          <span className="inline-flex items-center gap-1 text-slate-500 font-semibold mr-1">
            <Sparkles className="w-3.5 h-3.5 text-blue-600" />
            กรอกวันรายวันด่วน:
          </span>
          {[12, 13, 14, 15].map((d) => (
            <button
              key={d}
              type="button"
              onClick={() => bulkFillDailyWorkDays(d)}
              className="px-2.5 py-1 rounded-lg bg-blue-50 hover:bg-blue-100 text-blue-800 border border-blue-200 font-semibold"
            >
              ใส่ {d} วันทุกคน
            </button>
          ))}
        </div>
      </div>

      {/* Spreadsheet Grid */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-xs">
          <thead className="bg-slate-50 border-b border-slate-200 font-bold text-slate-600">
            <tr>
              <th className="px-3 py-3 text-left sticky left-0 bg-slate-50 z-10 min-w-[155px]">ช่าง / พนักงาน</th>
              <th className="px-2 py-3 text-center w-16">จ่ายแบบ</th>
              <th className="px-2 py-3 text-right w-20">วัน (0.5 ได้)</th>
              <th className="px-2 py-3 text-right w-20">ค่าแรง</th>
              <th className="px-2 py-3 text-right w-22">พื้นฐาน</th>
              <th className="px-2 py-3 text-right w-20 text-emerald-700">+ OT</th>
              <th className="px-2 py-3 text-right w-20 text-emerald-700">+ เบี้ยเลี้ยง</th>
              <th className="px-2 py-3 text-right w-20 text-emerald-700">+ อื่นๆ</th>
              <th className="px-2 py-3 text-right w-20 text-red-700">− เบิก</th>
              <th className="px-2 py-3 text-right w-20 text-red-700">− ขาด/สาย</th>
              <th className="px-2 py-3 text-right w-20 text-red-700">− หักอื่นๆ</th>
              <th className="px-2 py-3 text-right w-22 text-amber-700">− ปกส. {ssoRate}%</th>
              <th className="px-3 py-3 text-right w-26 bg-blue-50/70 text-blue-900">รับสุทธิ</th>
              <th className="px-2 py-3 text-left min-w-[110px]">หมายเหตุ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {visibleItems.map((it) => {
              const prior = priorMonthlySso[it.employeeId] || 0;
              return (
                <tr key={it.id} className="hover:bg-slate-50/70">
                  <td className="px-3 py-2.5 sticky left-0 bg-white border-r border-slate-100">
                    <p className="font-bold text-slate-900">
                      <span className="font-mono text-blue-700 mr-1">{it.empCode}</span>
                      {it.employeeName}
                    </p>
                    <p className="text-[10.5px] text-slate-500">
                      {it.nickname ? `(${it.nickname}) · ` : ""}
                      {it.department}
                      {prior > 0 ? ` · ปกส.งวดก่อน ฿${prior}` : ""}
                    </p>
                  </td>
                  <td className="px-1 py-2 text-center">
                    <select
                      value={it.paymentMethod}
                      onChange={(e) =>
                        updateRow(it.id, { paymentMethod: e.target.value as "TRANSFER" | "CASH" })
                      }
                      className="px-1 py-1 rounded border border-slate-200 text-[11px] bg-white"
                    >
                      <option value="TRANSFER">โอน</option>
                      <option value="CASH">สด</option>
                    </select>
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      step="0.5"
                      min="0"
                      value={it.workDays}
                      onChange={(e) =>
                        updateRow(it.id, { workDays: Math.max(0, Number(e.target.value) || 0) })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-blue-300 bg-blue-50/30 text-right font-mono font-bold"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.wageRate}
                      onChange={(e) =>
                        updateRow(it.id, { wageRate: Math.max(0, Number(e.target.value) || 0) })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-slate-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-2 py-2 text-right font-mono font-semibold text-slate-700">
                    {formatMoney(it.basePay)}
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.otAmount}
                      onChange={(e) =>
                        updateRow(it.id, { otAmount: Math.max(0, Number(e.target.value) || 0) })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-emerald-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.allowanceAmount}
                      onChange={(e) =>
                        updateRow(it.id, {
                          allowanceAmount: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-emerald-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.otherAddAmount}
                      onChange={(e) =>
                        updateRow(it.id, {
                          otherAddAmount: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-emerald-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.advanceDeduct}
                      onChange={(e) =>
                        updateRow(it.id, {
                          advanceDeduct: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-red-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.absenceDeduct}
                      onChange={(e) =>
                        updateRow(it.id, {
                          absenceDeduct: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-red-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      min="0"
                      step="10"
                      value={it.otherDeduct}
                      onChange={(e) =>
                        updateRow(it.id, {
                          otherDeduct: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className="w-full px-1.5 py-1.5 rounded-lg border border-red-200 text-right font-mono"
                    />
                  </td>
                  <td className="px-1 py-2">
                    <input
                      type="number"
                      step="1"
                      min="0"
                      value={it.ssoEmployee}
                      onChange={(e) =>
                        updateRow(it.id, {
                          ssoManualOverride: true,
                          ssoEmployee: Math.max(0, Number(e.target.value) || 0),
                        })
                      }
                      className={`w-full px-1.5 py-1.5 rounded-lg border text-right font-mono ${
                        it.ssoManualOverride
                          ? "border-amber-500 bg-amber-50/60"
                          : "border-amber-200"
                      }`}
                      title={`เพดานสะสมรายเดือน ${monthlySsoCap} บาท (งวดก่อนหักไปแล้ว ${prior} บาท)`}
                    />
                    {it.ssoManualOverride && (
                      <button
                        type="button"
                        onClick={() => updateRow(it.id, { ssoManualOverride: false })}
                        className="mt-0.5 block w-full text-right text-[10px] font-semibold text-blue-700 hover:underline"
                        title="กลับไปคำนวณประกันสังคมอัตโนมัติ"
                      >
                        คืนค่าอัตโนมัติ
                      </button>
                    )}
                  </td>
                  <td className="px-3 py-2 text-right font-mono font-bold text-blue-900 bg-blue-50/40 text-sm">
                    {formatMoney(it.netPay)}
                  </td>
                  <td className="px-1 py-2">
                    <input
                      value={it.note}
                      onChange={(e) => updateRow(it.id, { note: e.target.value })}
                      placeholder="หมายเหตุ..."
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-xs"
                    />
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </div>
  );
}
