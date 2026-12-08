"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import Link from "next/link";
import { Plus, Receipt, FileCheck2, Trash2, CheckCircle2, Edit3 } from "lucide-react";
import { calculateExpenseTotals, formatMoney, formatThaiDate } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { EXPENSE_CATEGORIES } from "@/components/erp/erp-labels";

interface ExpenseRow {
  id: string;
  expNumber: string;
  expenseDate: string;
  vendorContactId?: string | null;
  vendorName: string;
  vendorTaxId: string;
  vendorAddress: string;
  category: string;
  description: string;
  vatMode: string;
  amountBeforeVat: number;
  vatAmount: number;
  totalAmount: number;
  whtRate: number;
  whtAmount: number;
  netPaid: number;
  paymentMethod: string;
  whtCerts: { id: string; certNumber: string; formType: string }[];
}

interface VendorOption {
  id: string;
  name: string;
  taxId: string;
  address: string;
}

export default function ErpExpensesPage() {
  const router = useRouter();
  const [expenses, setExpenses] = useState<ExpenseRow[]>([]);
  const [vendors, setVendors] = useState<VendorOption[]>([]);
  const [showForm, setShowForm] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [issuingId, setIssuingId] = useState<string | null>(null);
  const [deletingId, setDeletingId] = useState<string | null>(null);

  const [expenseDate, setExpenseDate] = useState(() => todayBangkokIso());
  const [vendorContactId, setVendorContactId] = useState("");
  const [vendorName, setVendorName] = useState("");
  const [vendorTaxId, setVendorTaxId] = useState("");
  const [vendorAddress, setVendorAddress] = useState("");
  const [category, setCategory] = useState(EXPENSE_CATEGORIES[0]);
  const [description, setDescription] = useState("");
  const [amount, setAmount] = useState(0);
  const [vatMode, setVatMode] = useState("NO_VAT");
  const [whtRate, setWhtRate] = useState(0);
  const [paymentMethod, setPaymentMethod] = useState("TRANSFER");

  async function load() {
    try {
      const [eRes, vRes] = await Promise.all([
        fetch("/api/erp/expenses"),
        fetch("/api/erp/contacts?type=VENDOR"),
      ]);
      let loadErr = "";
      if (eRes.ok) {
        setExpenses((await eRes.json()).expenses || []);
      } else {
        const d = await eRes.json().catch(() => ({}));
        loadErr = d.error || "ไม่สามารถโหลดรายการค่าใช้จ่ายได้";
      }
      if (vRes.ok) {
        setVendors((await vRes.json()).contacts || []);
      } else if (!loadErr) {
        const d = await vRes.json().catch(() => ({}));
        loadErr = d.error || "ไม่สามารถโหลดรายชื่อคู่ค้าได้";
      }
      setError(loadErr);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    Promise.all([
      fetch("/api/erp/expenses", { signal: ac.signal }),
      fetch("/api/erp/contacts?type=VENDOR", { signal: ac.signal }),
    ])
      .then(async ([eRes, vRes]) => {
        if (!active) return;
        let loadErr = "";
        if (eRes.ok) {
          const eData = await eRes.json();
          if (active) setExpenses(eData.expenses || []);
        } else {
          const d = await eRes.json().catch(() => ({}));
          if (active) loadErr = d.error || "ไม่สามารถโหลดรายการค่าใช้จ่ายได้";
        }
        if (vRes.ok) {
          const vData = await vRes.json();
          if (active) setVendors(vData.contacts || []);
        } else if (!loadErr) {
          const d = await vRes.json().catch(() => ({}));
          if (active) loadErr = d.error || "ไม่สามารถโหลดรายชื่อคู่ค้าได้";
        }
        if (active) setError(loadErr);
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

  const preview = calculateExpenseTotals({ amount, vatMode, vatRate: 7, whtRate });

  function openNew() {
    setEditingId(null);
    setExpenseDate(todayBangkokIso());
    setVendorContactId("");
    setVendorName("");
    setVendorTaxId("");
    setVendorAddress("");
    setCategory(EXPENSE_CATEGORIES[0]);
    setDescription("");
    setAmount(0);
    setVatMode("NO_VAT");
    setWhtRate(0);
    setPaymentMethod("TRANSFER");
    setShowForm(true);
  }

  function openEdit(exp: ExpenseRow) {
    setEditingId(exp.id);
    setExpenseDate(exp.expenseDate);
    setVendorContactId(exp.vendorContactId ?? "");
    setVendorName(exp.vendorName);
    setVendorTaxId(exp.vendorTaxId);
    setVendorAddress(exp.vendorAddress);
    setCategory(exp.category);
    setDescription(exp.description);
    setVatMode(exp.vatMode || "NO_VAT");
    setAmount(exp.vatMode === "INCLUDE_VAT" ? exp.totalAmount : exp.amountBeforeVat);
    setWhtRate(exp.whtRate);
    setPaymentMethod(exp.paymentMethod || "TRANSFER");
    setShowForm(true);
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      const url = editingId ? `/api/erp/expenses/${editingId}` : "/api/erp/expenses";
      const method = editingId ? "PATCH" : "POST";
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          expenseDate,
          vendorContactId: vendorContactId || null,
          vendorName,
          vendorTaxId,
          vendorAddress,
          category,
          description,
          amount,
          vatMode,
          whtRate,
          paymentMethod,
        }),
      });
      if (res.ok) {
        setShowForm(false);
        setEditingId(null);
        setToast(editingId ? "แก้ไขรายการค่าใช้จ่ายเรียบร้อยแล้ว" : "บันทึกค่าใช้จ่ายเรียบร้อยแล้ว");
        setTimeout(() => setToast(""), 3500);
        await load();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "บันทึกค่าใช้จ่ายไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function issue50Tawi(exp: ExpenseRow) {
    if (issuingId) return;
    setIssuingId(exp.id);
    setError("");
    try {
      const isJuristic =
        /(บริษัท|บจก|บมจ|หจก|ห้างหุ้นส่วน|จำกัด|co\.?\s*,?\s*ltd|ltd\.?|inc\.?)/i.test(
          exp.vendorName
        );
      const res = await fetch("/api/erp/wht", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          formType: isJuristic ? "PND53" : "PND3",
          payeeContactId: exp.vendorContactId || null,
          payeeName: exp.vendorName,
          payeeTaxId: exp.vendorTaxId,
          payeeAddress: exp.vendorAddress,
          paymentDate: exp.expenseDate,
          incomeTypeCode: "40_8_SERVICE",
          incomeDescription: exp.description,
          amountPaid: exp.amountBeforeVat,
          whtRate: exp.whtRate > 0 ? exp.whtRate : 3,
          linkedExpenseId: exp.id,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok && d.cert?.id) {
        router.push(`/erp/print/wht/${d.cert.id}`);
      } else {
        setError(d.error || "ออกหนังสือรับรอง 50 ทวิไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setIssuingId(null);
    }
  }

  async function handleDelete(exp: ExpenseRow) {
    if (deletingId) return;
    if (!confirm(`ลบรายการค่าใช้จ่าย ${exp.expNumber} ?`)) return;
    setDeletingId(exp.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/expenses/${exp.id}`, { method: "DELETE" });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบรายการค่าใช้จ่ายไม่สำเร็จ");
        return;
      }
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingId(null);
    }
  }

  const totalSum = expenses.reduce((a, e) => a + e.totalAmount, 0);

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">บันทึกค่าใช้จ่าย (EXP)</h1>
          <p className="text-sm text-slate-500">
            บันทึกค่าวัสดุ ค่าช่างรับเหมา ค่าขนส่ง เงินเดือนผู้บริหาร แก้ไขย้อนหลังได้ พร้อมปุ่มออก 50 ทวิ ใน 1 คลิก
          </p>
        </div>
        <button
          type="button"
          onClick={openNew}
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
        >
          <Plus className="w-4 h-4" />
          บันทึกค่าใช้จ่ายใหม่
        </button>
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

      {showForm && (
        <form onSubmit={handleSubmit} className="bg-white rounded-2xl border border-blue-200 p-6 space-y-4 shadow-sm">
          <h2 className="text-sm font-bold text-slate-900">
            {editingId ? "แก้ไขรายการค่าใช้จ่าย" : "บันทึกค่าใช้จ่ายใหม่"}
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">วันที่จ่าย</label>
              <input
                type="date"
                required
                value={expenseDate}
                onChange={(e) => setExpenseDate(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">หมวดหมู่ค่าใช้จ่าย</label>
              <select
                value={category}
                onChange={(e) => setCategory(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                {EXPENSE_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {c}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลือกคู่ค้า / ร้านค้า</label>
              <select
                value={vendorContactId}
                onChange={(e) => {
                  const nextId = e.target.value;
                  setVendorContactId(nextId);
                  const v = vendors.find((x) => x.id === nextId);
                  if (v) {
                    setVendorName(v.name);
                    setVendorTaxId(v.taxId);
                    setVendorAddress(v.address);
                  } else if (!nextId) {
                    setVendorAddress("");
                  }
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="">-- พิมพ์ชื่อเอง --</option>
                {vendorContactId && !vendors.some((v) => v.id === vendorContactId) && (
                  <option value={vendorContactId}>{vendorName || "คู่ค้าเดิม"} (คู่ค้าเดิม)</option>
                )}
                {vendors.map((v) => (
                  <option key={v.id} value={v.id}>
                    {v.name}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อผู้รับเงิน / ร้านค้า *</label>
              <input
                required
                value={vendorName}
                onChange={(e) => setVendorName(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลขผู้เสียภาษี / บัตร ปชช.</label>
              <input
                value={vendorTaxId}
                onChange={(e) => setVendorTaxId(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ช่องทางจ่าย</label>
              <select
                value={paymentMethod}
                onChange={(e) => setPaymentMethod(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="TRANSFER">เงินโอนธนาคาร</option>
                <option value="CASH">เงินสด</option>
                <option value="CHEQUE">เช็ค</option>
              </select>
            </div>
            <div className="md:col-span-3">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่ผู้รับเงิน / ร้านค้า (ใช้พิมพ์ใน 50 ทวิ)</label>
              <input
                value={vendorAddress}
                onChange={(e) => setVendorAddress(e.target.value)}
                placeholder="เช่น 123 ถ.สุขุมวิท ต.บางเมือง อ.เมือง จ.สมุทรปราการ 10270"
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div className="md:col-span-3">
              <label className="block text-xs font-semibold text-slate-600 mb-1">รายละเอียดค่าใช้จ่าย *</label>
              <input
                required
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                placeholder="เช่น ค่าจ้างรับเหมาติดตั้งงานบ้านคุณ..., ค่าซื้อเส้นอลูมิเนียม..."
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">จำนวนเงิน (บาท)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={amount}
                onChange={(e) => setAmount(Math.max(0, Number(e.target.value) || 0))}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono font-bold"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ภาษีซื้อ (VAT 7%)</label>
              <select
                value={vatMode}
                onChange={(e) => setVatMode(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="NO_VAT">ไม่มี VAT</option>
                <option value="EXCLUDE_VAT">ไม่รวม VAT (บวก 7%)</option>
                <option value="INCLUDE_VAT">รวม VAT 7% แล้ว</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">หัก ณ ที่จ่าย (WHT)</label>
              <select
                value={whtRate}
                onChange={(e) => setWhtRate(Number(e.target.value))}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value={0}>ไม่หัก (0%)</option>
                <option value={1}>1% (ขนส่ง)</option>
                <option value={2}>2% (โฆษณา)</option>
                <option value={3}>3% (ค่าบริการ/รับเหมา)</option>
                <option value={5}>5% (ค่าเช่า)</option>
              </select>
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-3 pt-3 border-t border-slate-100">
            <div className="text-xs text-slate-600 space-x-4">
              <span>ยอดรวมบิล: <strong>฿{formatMoney(preview.totalAmount)}</strong></span>
              {preview.whtAmount > 0 && (
                <span className="text-amber-700">หัก ณ ที่จ่าย: <strong>-฿{formatMoney(preview.whtAmount)}</strong></span>
              )}
              <span className="text-blue-700">จ่ายจริงสุทธิ: <strong>฿{formatMoney(preview.netPaid)}</strong></span>
            </div>
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => {
                  setShowForm(false);
                  setEditingId(null);
                }}
                className="px-4 py-2 text-sm text-slate-600"
              >
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={saving}
                className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-60 text-white text-sm font-semibold"
              >
                {saving ? "กำลังบันทึก..." : editingId ? "บันทึกการแก้ไข" : "บันทึกค่าใช้จ่าย"}
              </button>
            </div>
          </div>
        </form>
      )}

      <div className="flex justify-end">
        <span className="text-xs font-semibold bg-white border border-slate-200 px-3.5 py-2 rounded-xl text-slate-600">
          รวม {expenses.length} รายการ · ยอดรวม <strong className="text-slate-900">฿{formatMoney(totalSum)}</strong>
        </span>
      </div>

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">วันที่ / เลขที่</th>
              <th className="px-4 py-3">ผู้รับเงิน / รายละเอียด</th>
              <th className="px-4 py-3">หมวดหมู่</th>
              <th className="px-4 py-3 text-right">ยอดรวม</th>
              <th className="px-4 py-3 text-right">หัก 50 ทวิ</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {expenses.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-4 py-12 text-center text-slate-400">
                  <Receipt className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีรายการค่าใช้จ่าย
                </td>
              </tr>
            ) : (
              expenses.map((exp) => (
                <tr key={exp.id} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3 text-xs whitespace-nowrap">
                    <p className="font-mono font-bold text-slate-800">{exp.expNumber}</p>
                    <p className="text-slate-500">{formatThaiDate(exp.expenseDate)}</p>
                  </td>
                  <td className="px-4 py-3">
                    <p className="font-semibold text-slate-900">{exp.vendorName}</p>
                    <p className="text-xs text-slate-500">{exp.description}</p>
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-600">{exp.category}</td>
                  <td className="px-4 py-3 text-right font-mono font-bold">฿{formatMoney(exp.totalAmount)}</td>
                  <td className="px-4 py-3 text-right font-mono text-amber-700">
                    {exp.whtAmount > 0 ? `฿${formatMoney(exp.whtAmount)}` : "-"}
                  </td>
                  <td className="px-4 py-3 text-right whitespace-nowrap space-x-1.5">
                    {exp.whtCerts.length > 0 ? (
                      <Link
                        href={`/erp/print/wht/${exp.whtCerts[0].id}`}
                        target="_blank"
                        className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-emerald-50 text-emerald-800 border border-emerald-200 text-xs font-semibold"
                      >
                        <FileCheck2 className="w-3.5 h-3.5" />
                        {exp.whtCerts[0].certNumber}
                      </Link>
                    ) : (
                      <button
                        type="button"
                        disabled={issuingId === exp.id}
                        onClick={() => issue50Tawi(exp)}
                        className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-amber-50 hover:bg-amber-100 disabled:opacity-60 text-amber-900 border border-amber-200 text-xs font-semibold"
                      >
                        <FileCheck2 className="w-3.5 h-3.5" />
                        {issuingId === exp.id ? "กำลังออก..." : "ออก 50 ทวิ"}
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => openEdit(exp)}
                      title="แก้ไข"
                      className="p-1.5 rounded-lg text-blue-700 hover:bg-blue-50"
                    >
                      <Edit3 className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      disabled={deletingId === exp.id}
                      onClick={() => handleDelete(exp)}
                      title="ลบ"
                      className="p-1.5 rounded-lg text-slate-400 hover:text-red-600 disabled:opacity-40"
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
