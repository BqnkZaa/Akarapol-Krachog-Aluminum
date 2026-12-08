"use client";

import { useEffect, useState } from "react";
import { Plus, Upload, Trash2, Edit3, Users, CheckCircle2 } from "lucide-react";
import { formatMoney } from "@/lib/erp-calc";

interface EmployeeRow {
  id: string;
  empCode: string;
  fullName: string;
  nickname: string;
  idCardNo: string;
  department: string;
  position: string;
  phone: string;
  wageType: "DAILY" | "MONTHLY";
  baseWageRate: number;
  paymentMethod: "TRANSFER" | "CASH";
  bankName: string;
  bankAccountNo: string;
  ssoEnabled: boolean;
  isActive: boolean;
}

const EMPTY_EMP = {
  empCode: "",
  fullName: "",
  nickname: "",
  idCardNo: "",
  department: "ประกอบติดตั้ง",
  position: "ช่างอลูมิเนียม",
  phone: "",
  wageType: "DAILY" as "DAILY" | "MONTHLY",
  baseWageRate: 500,
  paymentMethod: "TRANSFER" as "TRANSFER" | "CASH",
  bankName: "กสิกรไทย",
  bankAccountNo: "",
  ssoEnabled: true,
  isActive: true,
};

export default function PayrollEmployeesPage() {
  const [employees, setEmployees] = useState<EmployeeRow[]>([]);
  const [showForm, setShowForm] = useState(false);
  const [showCsv, setShowCsv] = useState(false);
  const [csvText, setCsvText] = useState("");
  const [editingId, setEditingId] = useState<string | null>(null);
  const [form, setForm] = useState(EMPTY_EMP);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [importing, setImporting] = useState(false);
  const [deletingId, setDeletingId] = useState<string | null>(null);

  async function load() {
    try {
      const res = await fetch("/api/erp/employees");
      if (res.ok) {
        const d = await res.json();
        setEmployees(d.employees || []);
      } else if (res.status === 403) {
        setError("บัญชีนี้ไม่มีสิทธิ์เข้าถึงระบบค่าแรงลูกน้อง");
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ไม่สามารถโหลดรายชื่อช่างได้");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch("/api/erp/employees", { signal: ac.signal })
      .then(async (res) => {
        if (!active) return;
        if (res.ok) {
          const d = await res.json();
          if (active) setEmployees(d.employees || []);
        } else if (res.status === 403) {
          setError("บัญชีนี้ไม่มีสิทธิ์เข้าถึงระบบค่าแรงลูกน้อง");
        } else {
          const d = await res.json().catch(() => ({}));
          if (active) setError(d.error || "ไม่สามารถโหลดรายชื่อช่างได้");
        }
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  function notify(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 3500);
  }

  function suggestNextCode() {
    const maxNum = employees.reduce((m, e) => Math.max(m, parseInt(e.empCode, 10) || 0), 0);
    return String(maxNum + 1).padStart(3, "0");
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      const url = editingId ? `/api/erp/employees/${editingId}` : "/api/erp/employees";
      const method = editingId ? "PATCH" : "POST";
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(form),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกข้อมูลช่างไม่สำเร็จ");
        return;
      }
      setShowForm(false);
      setEditingId(null);
      setForm(EMPTY_EMP);
      notify("บันทึกข้อมูลช่างเรียบร้อยแล้ว");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function handleCsvImport(e: React.FormEvent) {
    e.preventDefault();
    if (importing) return;
    const lines = csvText
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);
    const parsed = lines
      .map((line) => {
        const cols = line.split(",").map((c) => c.trim());
        if (cols.length < 2 || cols[0] === "รหัส") return null;
        return {
          empCode: cols[0],
          fullName: cols[1],
          nickname: cols[2] || "",
          department: cols[3] || "ประกอบติดตั้ง",
          wageType: cols[4]?.toUpperCase() === "MONTHLY" ? "MONTHLY" : "DAILY",
          baseWageRate: Math.max(0, Number(cols[5]) || 500),
          paymentMethod: cols[6]?.includes("สด") || cols[6]?.toUpperCase() === "CASH" ? "CASH" : "TRANSFER",
          bankName: cols[7] || "",
          bankAccountNo: cols[8] || "",
          ssoEnabled: cols[9] !== "0" && cols[9]?.toLowerCase() !== "false",
        };
      })
      .filter(Boolean);

    if (parsed.length === 0) {
      setError("ไม่พบข้อมูลที่นำเข้าได้ กรุณาตรวจสอบรูปแบบ CSV");
      return;
    }
    setImporting(true);
    setError("");
    try {
      const res = await fetch("/api/erp/employees", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ employees: parsed }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "นำเข้าข้อมูล CSV ไม่สำเร็จ");
        return;
      }
      setShowCsv(false);
      setCsvText("");
      notify(`นำเข้าข้อมูลช่าง ${d.createdCount} คนเรียบร้อยแล้ว`);
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setImporting(false);
    }
  }

  async function handleDelete(emp: EmployeeRow) {
    if (deletingId) return;
    if (!confirm(`ลบรายชื่อช่าง ${emp.empCode} ${emp.fullName} ?`)) return;
    setDeletingId(emp.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/employees/${emp.id}`, { method: "DELETE" });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบรายชื่อช่างไม่สำเร็จ");
        return;
      }
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingId(null);
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">ทะเบียนช่าง / พนักงาน (FlowPayroll)</h1>
          <p className="text-sm text-slate-500">
            จัดการรหัส 001–011+, ค่าจ้างรายวัน/รายเดือน, ช่องทางจ่าย (เงินโอน/เงินสด) และสิทธิ์ประกันสังคม 5%
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            onClick={() => setShowCsv((v) => !v)}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-sm font-semibold"
          >
            <Upload className="w-4 h-4" />
            นำเข้า CSV ทีละหลายคน
          </button>
          <button
            type="button"
            onClick={() => {
              setEditingId(null);
              setForm({ ...EMPTY_EMP, empCode: suggestNextCode() });
              setShowForm(true);
            }}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
          >
            <Plus className="w-4 h-4" />
            เพิ่มช่างใหม่
          </button>
        </div>
      </div>

      {toast && (
        <div className="flex items-center gap-2 rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          <CheckCircle2 className="w-4 h-4" />
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {showCsv && (
        <form onSubmit={handleCsvImport} className="bg-white rounded-2xl border border-blue-200 p-5 space-y-3">
          <p className="text-sm font-bold text-slate-900">วางข้อมูล CSV เพื่อนำเข้าช่างหลายพร้อมกัน</p>
          <p className="text-xs text-slate-500 font-mono">
            รูปแบบแต่ละบรรทัด: รหัส, ชื่อ-นามสกุล, ชื่อเล่น, แผนก, DAILY/MONTHLY, ค่าแรง, เงินโอน/เงินสด, ธนาคาร, เลขบัญชี, 1(ประกันสังคม)/0
          </p>
          <textarea
            rows={5}
            value={csvText}
            onChange={(e) => setCsvText(e.target.value)}
            placeholder={"001, สมชาย ใจดี, ชาย, ประกอบติดตั้ง, DAILY, 650, เงินโอน, กสิกรไทย, 123-4-56789-0, 1\n002, สมศักดิ์ ขยันงาน, ศักดิ์, ผลิตประกอบติดตั้ง, DAILY, 500, เงินสด, , , 0"}
            className="w-full p-3 rounded-xl border border-slate-300 text-xs font-mono"
          />
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setShowCsv(false)} className="px-3 py-1.5 text-xs text-slate-600">
              ยกเลิก
            </button>
            <button
              type="submit"
              disabled={importing}
              className="px-4 py-2 rounded-xl bg-blue-700 disabled:opacity-50 text-white text-xs font-semibold"
            >
              {importing ? "กำลังนำเข้า..." : "นำเข้าทั้งหมด"}
            </button>
          </div>
        </form>
      )}

      {showForm && (
        <form onSubmit={handleSubmit} className="bg-white rounded-2xl border border-blue-200 p-6 space-y-4 shadow-sm">
          <h2 className="text-sm font-bold text-slate-900">
            {editingId ? "แก้ไขข้อมูลช่าง / พนักงาน" : "เพิ่มช่าง / พนักงานใหม่"}
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-4 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">รหัสช่าง *</label>
              <input
                required
                value={form.empCode}
                onChange={(e) => setForm({ ...form, empCode: e.target.value })}
                placeholder="001"
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อ-นามสกุล *</label>
              <input
                required
                value={form.fullName}
                onChange={(e) => setForm({ ...form, fullName: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อเล่น</label>
              <input
                value={form.nickname}
                onChange={(e) => setForm({ ...form, nickname: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">แผนก</label>
              <input
                value={form.department}
                onChange={(e) => setForm({ ...form, department: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทค่าจ้าง</label>
              <select
                value={form.wageType}
                onChange={(e) => setForm({ ...form, wageType: e.target.value as "DAILY" | "MONTHLY" })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="DAILY">รายวัน (บาท/วัน)</option>
                <option value="MONTHLY">รายเดือน (บาท/เดือน)</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">
                อัตราค่าจ้าง ({form.wageType === "DAILY" ? "บาท/วัน" : "บาท/เดือน"})
              </label>
              <input
                type="number"
                min="0"
                step="10"
                value={form.baseWageRate}
                onChange={(e) =>
                  setForm({ ...form, baseWageRate: Math.max(0, Number(e.target.value) || 0) })
                }
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">วิธีจ่ายเงิน</label>
              <select
                value={form.paymentMethod}
                onChange={(e) => setForm({ ...form, paymentMethod: e.target.value as "TRANSFER" | "CASH" })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="TRANSFER">เงินโอน (Transfer)</option>
                <option value="CASH">เงินสด (Cash)</option>
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ธนาคาร</label>
              <input
                value={form.bankName}
                onChange={(e) => setForm({ ...form, bankName: e.target.value })}
                placeholder="กสิกรไทย / ไทยพาณิชย์"
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลขบัญชีธนาคาร</label>
              <input
                value={form.bankAccountNo}
                onChange={(e) => setForm({ ...form, bankAccountNo: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลขบัตรประชาชน</label>
              <input
                value={form.idCardNo}
                onChange={(e) => setForm({ ...form, idCardNo: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div className="flex items-end pb-2">
              <label className="inline-flex items-center gap-2 text-sm font-semibold text-slate-700">
                <input
                  type="checkbox"
                  checked={form.ssoEnabled}
                  onChange={(e) => setForm({ ...form, ssoEnabled: e.target.checked })}
                  className="rounded border-slate-300"
                />
                หักประกันสังคม 5%
              </label>
            </div>
          </div>

          <div className="flex justify-end gap-2">
            <button
              type="button"
              onClick={() => setShowForm(false)}
              className="px-4 py-2 rounded-xl text-sm text-slate-600 hover:bg-slate-100"
            >
              ยกเลิก
            </button>
            <button
              type="submit"
              disabled={saving}
              className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-50 text-white text-sm font-semibold"
            >
              {saving ? "กำลังบันทึก..." : "บันทึกข้อมูลช่าง"}
            </button>
          </div>
        </form>
      )}

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">รหัส</th>
              <th className="px-4 py-3">ชื่อ-นามสกุล (ชื่อเล่น)</th>
              <th className="px-4 py-3">แผนก</th>
              <th className="px-4 py-3 text-right">อัตราค่าจ้าง</th>
              <th className="px-4 py-3">วิธีจ่าย / บัญชี</th>
              <th className="px-4 py-3">ประกันสังคม</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {employees.length === 0 ? (
              <tr>
                <td colSpan={7} className="px-4 py-12 text-center text-slate-400">
                  <Users className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีรายชื่อช่าง — กด &quot;เพิ่มช่างใหม่&quot; หรือ &quot;นำเข้า CSV&quot; ด้านบนได้เลย
                </td>
              </tr>
            ) : (
              employees.map((emp) => (
                <tr key={emp.id} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3 font-mono font-bold text-blue-700">{emp.empCode}</td>
                  <td className="px-4 py-3">
                    <p className="font-semibold text-slate-900">
                      {emp.fullName} {emp.nickname ? <span className="text-slate-500">({emp.nickname})</span> : ""}
                    </p>
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-600">{emp.department}</td>
                  <td className="px-4 py-3 text-right font-mono font-semibold">
                    ฿{formatMoney(emp.baseWageRate)}{" "}
                    <span className="text-[11px] font-sans text-slate-500">
                      /{emp.wageType === "DAILY" ? "วัน" : "เดือน"}
                    </span>
                  </td>
                  <td className="px-4 py-3 text-xs">
                    <span
                      className={`inline-block px-2 py-0.5 rounded-full font-semibold mr-1.5 ${
                        emp.paymentMethod === "TRANSFER"
                          ? "bg-blue-50 text-blue-800"
                          : "bg-amber-50 text-amber-800"
                      }`}
                    >
                      {emp.paymentMethod === "TRANSFER" ? "เงินโอน" : "เงินสด"}
                    </span>
                    {emp.paymentMethod === "TRANSFER" && emp.bankAccountNo && (
                      <span className="text-slate-500 font-mono">
                        {emp.bankName} {emp.bankAccountNo}
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-xs">
                    {emp.ssoEnabled ? (
                      <span className="px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-800 font-semibold">
                        หัก 5%
                      </span>
                    ) : (
                      <span className="text-slate-400">ไม่หัก</span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-right whitespace-nowrap space-x-1">
                    <button
                      type="button"
                      onClick={() => {
                        setEditingId(emp.id);
                        setForm({
                          empCode: emp.empCode,
                          fullName: emp.fullName,
                          nickname: emp.nickname,
                          idCardNo: emp.idCardNo,
                          department: emp.department,
                          position: emp.position,
                          phone: emp.phone,
                          wageType: emp.wageType,
                          baseWageRate: emp.baseWageRate,
                          paymentMethod: emp.paymentMethod,
                          bankName: emp.bankName,
                          bankAccountNo: emp.bankAccountNo,
                          ssoEnabled: emp.ssoEnabled,
                          isActive: emp.isActive,
                        });
                        setShowForm(true);
                      }}
                      className="p-1.5 rounded-lg text-blue-700 hover:bg-blue-50"
                    >
                      <Edit3 className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      disabled={deletingId === emp.id}
                      onClick={() => handleDelete(emp)}
                      className="p-1.5 rounded-lg text-red-600 hover:bg-red-50 disabled:opacity-40"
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
