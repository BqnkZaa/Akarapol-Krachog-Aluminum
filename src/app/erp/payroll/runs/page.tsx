"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Plus, Wallet, Download, Printer, Calendar, Trash2 } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";

interface RunRow {
  id: string;
  runCode: string;
  title: string;
  cycleType: string;
  periodStart: string;
  periodEnd: string;
  payDate: string;
  paymentChannel: string;
  status: string;
  totalGross: number;
  totalSso: number;
  totalNetPay: number;
  items: { id: string; paymentMethod: string; netPay: number }[];
}

export default function PayrollRunsPage() {
  const router = useRouter();
  const [runs, setRuns] = useState<RunRow[]>([]);
  const [showNew, setShowNew] = useState(false);
  const [title, setTitle] = useState("");
  const [cycleType, setCycleType] = useState<"FIRST_HALF" | "SECOND_HALF" | "CUSTOM">("SECOND_HALF");
  const [periodStart, setPeriodStart] = useState("");
  const [periodEnd, setPeriodEnd] = useState("");
  const [payDate, setPayDate] = useState("");
  const [paymentChannel, setPaymentChannel] = useState<"ALL" | "TRANSFER" | "CASH">("ALL");
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState("");

  const currentYear = new Date().getFullYear();

  function applyPreset(preset: "FIRST_HALF" | "SECOND_HALF") {
    const now = new Date();
    const y = now.getFullYear();
    const m = now.getMonth() + 1;
    const pad = (n: number) => String(n).padStart(2, "0");

    if (preset === "FIRST_HALF") {
      const prevDate = new Date(y, m - 2, 26);
      const py = prevDate.getFullYear();
      const pm = prevDate.getMonth() + 1;
      setCycleType("FIRST_HALF");
      setPeriodStart(`${py}-${pad(pm)}-26`);
      setPeriodEnd(`${y}-${pad(m)}-10`);
      setPayDate(`${y}-${pad(m)}-15`);
      setTitle(`รอบครึ่งเดือนแรก (26/${pm} – 10/${m}/${y + 543})`);
    } else {
      const lastDay = new Date(y, m, 0).getDate();
      setCycleType("SECOND_HALF");
      setPeriodStart(`${y}-${pad(m)}-11`);
      setPeriodEnd(`${y}-${pad(m)}-25`);
      setPayDate(`${y}-${pad(m)}-${pad(lastDay)}`);
      setTitle(`รอบครึ่งเดือนหลัง (11 – 25/${m}/${y + 543})`);
    }
  }

  async function load() {
    const res = await fetch("/api/erp/payroll/runs");
    if (res.ok) {
      const d = await res.json();
      setRuns(d.runs || []);
    }
  }

  useEffect(() => {
    void load();
    applyPreset("SECOND_HALF");
  }, []);

  async function handleCreate(e: React.FormEvent) {
    e.preventDefault();
    if (creating) return;
    setCreating(true);
    setError("");
    const res = await fetch("/api/erp/payroll/runs", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        title,
        cycleType,
        periodStart,
        periodEnd,
        payDate,
        paymentChannel,
      }),
    });
    setCreating(false);
    if (res.ok) {
      const d = await res.json();
      router.push(`/erp/payroll/runs/${d.run.id}`);
    } else {
      const d = await res.json().catch(() => ({}));
      setError(d.error || "สร้างรอบจ่ายค่าแรงไม่สำเร็จ");
    }
  }

  async function handleDelete(r: RunRow) {
    if (!confirm(`ลบรอบจ่าย "${r.title}" ?`)) return;
    await fetch(`/api/erp/payroll/runs/${r.id}`, { method: "DELETE" });
    await load();
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">รอบจ่ายค่าแรงครึ่งเดือน (FlowPayroll)</h1>
          <p className="text-sm text-slate-500">
            รอบ 26–10 (จ่าย 14/15) และรอบ 11–25 (จ่าย 30/31) แยกเงินโอน/เงินสด พร้อมประกันสังคม 5% และสลิป PDF
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <a
            href={`/api/erp/payroll/export?year=${currentYear}`}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-sm font-semibold"
          >
            <Download className="w-4 h-4 text-emerald-700" />
            ส่งออกสะสมทั้งปี {currentYear + 543} (CSV)
          </a>
          <button
            type="button"
            onClick={() => setShowNew((v) => !v)}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
          >
            <Plus className="w-4 h-4" />
            สร้างรอบจ่ายใหม่
          </button>
        </div>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {showNew && (
        <form onSubmit={handleCreate} className="bg-white rounded-2xl border border-blue-200 p-6 space-y-4 shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
              <Calendar className="w-4 h-4 text-blue-600" />
              สร้างรอบจ่ายค่าแรงใหม่ (ดึงรายชื่อช่างที่ใช้งานอยู่อัตโนมัติ)
            </h2>
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => applyPreset("FIRST_HALF")}
                className={`px-3 py-1.5 rounded-lg text-xs font-semibold border ${
                  cycleType === "FIRST_HALF"
                    ? "bg-blue-50 border-blue-600 text-blue-800"
                    : "border-slate-200 text-slate-600"
                }`}
              >
                รอบ 26–10 (จ่าย 15)
              </button>
              <button
                type="button"
                onClick={() => applyPreset("SECOND_HALF")}
                className={`px-3 py-1.5 rounded-lg text-xs font-semibold border ${
                  cycleType === "SECOND_HALF"
                    ? "bg-blue-50 border-blue-600 text-blue-800"
                    : "border-slate-200 text-slate-600"
                }`}
              >
                รอบ 11–25 (จ่ายสิ้นเดือน)
              </button>
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-5 gap-3">
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อรอบจ่าย *</label>
              <input
                required
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ตั้งแต่วันที่</label>
              <input
                type="date"
                required
                value={periodStart}
                onChange={(e) => setPeriodStart(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ถึงวันที่</label>
              <input
                type="date"
                required
                value={periodEnd}
                onChange={(e) => setPeriodEnd(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">วันจ่ายเงิน</label>
              <input
                type="date"
                required
                value={payDate}
                onChange={(e) => setPayDate(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2 text-xs">
              <span className="font-semibold text-slate-600">กลุ่มการจ่าย:</span>
              {(["ALL", "TRANSFER", "CASH"] as const).map((ch) => (
                <button
                  key={ch}
                  type="button"
                  onClick={() => setPaymentChannel(ch)}
                  className={`px-3 py-1.5 rounded-lg font-semibold border ${
                    paymentChannel === ch
                      ? "bg-blue-600 text-white border-blue-600"
                      : "bg-white text-slate-600 border-slate-200"
                  }`}
                >
                  {ch === "ALL" ? "รวมทั้งหมด (แยกแท็บโอน/สด)" : ch === "TRANSFER" ? "เฉพาะเงินโอน" : "เฉพาะเงินสด"}
                </button>
              ))}
            </div>
            <div className="flex gap-2">
              <button type="button" onClick={() => setShowNew(false)} className="px-4 py-2 text-sm text-slate-600">
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={creating}
                className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold"
              >
                {creating ? "กำลังสร้างงวด..." : "สร้างและกรอกวันทำงาน"}
              </button>
            </div>
          </div>
        </form>
      )}

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">รหัสงวด / ชื่อรอบจ่าย</th>
              <th className="px-4 py-3">ช่วงวันที่ / วันจ่าย</th>
              <th className="px-4 py-3 text-right">จำนวนช่าง</th>
              <th className="px-4 py-3 text-right">ประกันสังคม</th>
              <th className="px-4 py-3 text-right">ยอดจ่ายสุทธิ</th>
              <th className="px-4 py-3">สถานะ</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {runs.length === 0 ? (
              <tr>
                <td colSpan={7} className="px-4 py-12 text-center text-slate-400">
                  <Wallet className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีรอบจ่ายค่าแรง — กด &quot;สร้างรอบจ่ายใหม่&quot; ด้านบนได้เลย
                </td>
              </tr>
            ) : (
              runs.map((r) => (
                <tr key={r.id} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3">
                    <Link href={`/erp/payroll/runs/${r.id}`} className="font-bold text-blue-700 hover:underline">
                      {r.title}
                    </Link>
                    <p className="text-[11px] font-mono text-slate-400">{r.runCode}</p>
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-600 whitespace-nowrap">
                    {formatThaiDate(r.periodStart)} – {formatThaiDate(r.periodEnd)}
                    <p className="text-[11px] text-slate-400">จ่าย: {formatThaiDate(r.payDate)}</p>
                  </td>
                  <td className="px-4 py-3 text-right font-mono">{r.items.length} คน</td>
                  <td className="px-4 py-3 text-right font-mono text-amber-700">฿{formatMoney(r.totalSso)}</td>
                  <td className="px-4 py-3 text-right font-mono font-bold text-slate-900">
                    ฿{formatMoney(r.totalNetPay)}
                  </td>
                  <td className="px-4 py-3">
                    <span
                      className={`text-[11px] font-semibold px-2.5 py-0.5 rounded-full ${
                        r.status === "PAID"
                          ? "bg-emerald-100 text-emerald-800"
                          : r.status === "APPROVED"
                          ? "bg-blue-100 text-blue-800"
                          : "bg-amber-100 text-amber-800"
                      }`}
                    >
                      {r.status === "PAID" ? "จ่ายแล้ว" : r.status === "APPROVED" ? "อนุมัติแล้ว" : "กำลังทำรายการ"}
                    </span>
                  </td>
                  <td className="px-4 py-3 text-right whitespace-nowrap space-x-1.5">
                    <Link
                      href={`/erp/print/payslip/${r.id}`}
                      target="_blank"
                      className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-semibold"
                    >
                      <Printer className="w-3.5 h-3.5" />
                      สลิป PDF
                    </Link>
                    <Link
                      href={`/erp/payroll/runs/${r.id}`}
                      className="inline-flex items-center px-2.5 py-1.5 rounded-lg bg-blue-50 hover:bg-blue-100 text-blue-700 text-xs font-semibold"
                    >
                      กรอก/แก้ไข
                    </Link>
                    <button
                      type="button"
                      onClick={() => handleDelete(r)}
                      className="p-1.5 rounded-lg text-slate-400 hover:text-red-600"
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
