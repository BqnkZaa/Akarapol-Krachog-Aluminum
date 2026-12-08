"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { Plus, Printer, FileCheck2, Trash2, Edit3, Copy, CheckCircle2 } from "lucide-react";
import { formatMoney, formatThaiDate, round2 } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { WHT_FORM_TYPES, WHT_INCOME_TYPES } from "@/components/erp/erp-labels";

interface WhtRow {
  id: string;
  certNumber: string;
  formType: string;
  payeeContactId?: string | null;
  payeeName: string;
  payeeTaxId: string;
  payeeAddress: string;
  paymentDate: string;
  incomeTypeCode: string;
  incomeDescription: string;
  amountPaid: number;
  whtRate: number;
  whtAmount: number;
  payerCondition: string;
}

function computeAutoWht(amountPaid: number, whtRate: number, payerCondition: string): number {
  if (amountPaid <= 0 || whtRate <= 0) return 0;
  if (payerCondition === "PAY_ALWAYS" && whtRate < 100) {
    return round2((amountPaid * whtRate) / (100 - whtRate));
  }
  return round2(amountPaid * (whtRate / 100));
}

interface ContactOption {
  id: string;
  name: string;
  taxId: string;
  address: string;
}

export default function ErpWhtPage() {
  const [certs, setCerts] = useState<WhtRow[]>([]);
  const [contacts, setContacts] = useState<ContactOption[]>([]);
  const [formFilter, setFormFilter] = useState("ALL");
  const [showForm, setShowForm] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [deletingId, setDeletingId] = useState<string | null>(null);

  const [formType, setFormType] = useState("PND3");
  const [paymentDate, setPaymentDate] = useState(() => todayBangkokIso());
  const [payeeContactId, setPayeeContactId] = useState("");
  const [payeeName, setPayeeName] = useState("");
  const [payeeTaxId, setPayeeTaxId] = useState("");
  const [payeeAddress, setPayeeAddress] = useState("");
  const [incomeTypeCode, setIncomeTypeCode] = useState("40_8_SERVICE");
  const [incomeDescription, setIncomeDescription] = useState("ค่าจ้างทำของ / ค่าบริการติดตั้ง");
  const [amountPaid, setAmountPaid] = useState(0);
  const [whtRate, setWhtRate] = useState(3);
  const [payerCondition, setPayerCondition] = useState("WITHHOLD");
  const [originalEdit, setOriginalEdit] = useState<{
    amountPaid: number;
    whtRate: number;
    payerCondition: string;
    whtAmount: number;
  } | null>(null);
  const [whtAmountOverride, setWhtAmountOverride] = useState<number | null>(null);
  const [preserveOriginalWht, setPreserveOriginalWht] = useState(false);

  const abortRef = useRef<AbortController | null>(null);
  const reqSeqRef = useRef(0);

  async function loadCerts(ft = formFilter) {
    if (abortRef.current) abortRef.current.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    try {
      const wRes = await fetch(`/api/erp/wht?formType=${encodeURIComponent(ft)}`, {
        signal: ac.signal,
      });
      if (seq !== reqSeqRef.current) return;
      if (wRes.ok) {
        const d = await wRes.json();
        if (seq !== reqSeqRef.current) return;
        setError("");
        setCerts(d.certs || []);
      } else {
        const d = await wRes.json().catch(() => ({}));
        if (seq !== reqSeqRef.current) return;
        setError(d.error || "ไม่สามารถโหลดรายการ 50 ทวิได้");
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== reqSeqRef.current) return;
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  useEffect(() => {
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    void (async () => {
      try {
        const [wRes, cRes] = await Promise.all([
          fetch("/api/erp/wht?formType=ALL", { signal: ac.signal }),
          fetch("/api/erp/contacts", { signal: ac.signal }),
        ]);
        if (seq !== reqSeqRef.current) return;
        let loadErr = "";
        if (wRes.ok) {
          const wData = await wRes.json();
          if (seq === reqSeqRef.current) setCerts(wData.certs || []);
        } else {
          const d = await wRes.json().catch(() => ({}));
          if (seq === reqSeqRef.current) {
            loadErr = d.error || "ไม่สามารถโหลดรายการหนังสือรับรอง 50 ทวิได้";
          }
        }
        if (cRes.ok) {
          const cData = await cRes.json();
          if (seq === reqSeqRef.current) setContacts(cData.contacts || []);
        } else if (!loadErr) {
          const d = await cRes.json().catch(() => ({}));
          if (seq === reqSeqRef.current) {
            loadErr = d.error || "ไม่สามารถโหลดรายชื่อคู่ค้าได้";
          }
        }
        if (seq === reqSeqRef.current) setError(loadErr);
      } catch (err) {
        if ((err as { name?: string })?.name === "AbortError") return;
        if (seq !== reqSeqRef.current) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      }
    })();

    return () => {
      ac.abort();
    };
  }, []);

  const autoWht = computeAutoWht(amountPaid, whtRate, payerCondition);
  const baseFieldsUnchanged = Boolean(
    editingId &&
      originalEdit &&
      Math.abs(amountPaid - originalEdit.amountPaid) < 0.0001 &&
      Math.abs(whtRate - originalEdit.whtRate) < 0.0001 &&
      payerCondition === originalEdit.payerCondition
  );
  const computedWht =
    whtAmountOverride !== null
      ? round2(Math.max(0, whtAmountOverride))
      : preserveOriginalWht && baseFieldsUnchanged && originalEdit
      ? originalEdit.whtAmount
      : autoWht;

  function openNew() {
    setEditingId(null);
    setOriginalEdit(null);
    setWhtAmountOverride(null);
    setPreserveOriginalWht(false);
    setFormType("PND3");
    setPaymentDate(todayBangkokIso());
    setPayeeContactId("");
    setPayeeName("");
    setPayeeTaxId("");
    setPayeeAddress("");
    setIncomeTypeCode("40_8_SERVICE");
    setIncomeDescription("ค่าจ้างทำของ / ค่าบริการติดตั้ง");
    setAmountPaid(0);
    setWhtRate(3);
    setPayerCondition("WITHHOLD");
    setShowForm(true);
  }

  function populateFrom(c: WhtRow, asEdit: boolean) {
    const cond = c.payerCondition || "WITHHOLD";
    setEditingId(asEdit ? c.id : null);
    setOriginalEdit(
      asEdit
        ? {
            amountPaid: c.amountPaid,
            whtRate: c.whtRate,
            payerCondition: cond,
            whtAmount: c.whtAmount,
          }
        : null
    );
    if (!asEdit) {
      const expectedAuto = computeAutoWht(c.amountPaid, c.whtRate, cond);
      setWhtAmountOverride(
        Math.abs(c.whtAmount - expectedAuto) > 0.005 ? c.whtAmount : null
      );
      setPreserveOriginalWht(false);
    } else {
      setWhtAmountOverride(null);
      setPreserveOriginalWht(true);
    }
    setFormType(c.formType);
    setPaymentDate(asEdit ? c.paymentDate : todayBangkokIso());
    setPayeeContactId(c.payeeContactId ?? "");
    setPayeeName(c.payeeName);
    setPayeeTaxId(c.payeeTaxId);
    setPayeeAddress(c.payeeAddress);
    setIncomeTypeCode(c.incomeTypeCode || "40_8_SERVICE");
    setIncomeDescription(c.incomeDescription);
    setAmountPaid(c.amountPaid);
    setWhtRate(c.whtRate);
    setPayerCondition(cond);
    setShowForm(true);
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      const url = editingId ? `/api/erp/wht/${editingId}` : "/api/erp/wht";
      const method = editingId ? "PATCH" : "POST";
      const isMetadataOnlyEdit = Boolean(
        editingId && preserveOriginalWht && baseFieldsUnchanged && whtAmountOverride === null
      );
      const payload: Record<string, unknown> = {
        formType,
        paymentDate,
        payeeContactId: payeeContactId || null,
        payeeName,
        payeeTaxId,
        payeeAddress,
        incomeTypeCode,
        incomeDescription,
        amountPaid,
        whtRate,
        payerCondition,
      };
      if (!isMetadataOnlyEdit) {
        payload.whtAmount = computedWht;
      }
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      if (res.ok) {
        setShowForm(false);
        setEditingId(null);
        setOriginalEdit(null);
        setWhtAmountOverride(null);
        setPreserveOriginalWht(false);
        setToast(editingId ? "แก้ไขหนังสือรับรอง 50 ทวิ เรียบร้อยแล้ว" : "ออกหนังสือรับรอง 50 ทวิ เรียบร้อยแล้ว");
        setTimeout(() => setToast(""), 3500);
        await loadCerts();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "บันทึกหนังสือรับรอง 50 ทวิไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function handleDelete(c: WhtRow) {
    if (deletingId) return;
    if (!confirm(`ยกเลิกหนังสือรับรอง 50 ทวิ เลขที่ ${c.certNumber} ?`)) return;
    setDeletingId(c.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/wht/${c.id}`, { method: "DELETE" });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ยกเลิกหนังสือรับรอง 50 ทวิไม่สำเร็จ");
        return;
      }
      await loadCerts();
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
          <h1 className="text-2xl font-bold text-slate-900">หนังสือรับรองหักภาษี ณ ที่จ่าย (50 ทวิ)</h1>
          <p className="text-sm text-slate-500">
            ออก / แก้ไข / คัดลอก หนังสือรับรองตามมาตรา 50 ทวิ (ภ.ง.ด.3 / ภ.ง.ด.53 / ภ.ง.ด.1ก) พิมพ์ A4 PDF มาตรฐานกรมสรรพากร
          </p>
        </div>
        <button
          type="button"
          onClick={openNew}
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
        >
          <Plus className="w-4 h-4" />
          ออกหนังสือรับรอง 50 ทวิ ใหม่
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
            {editingId ? "แก้ไขหนังสือรับรอง 50 ทวิ" : "ออกหนังสือรับรองหัก ณ ที่จ่าย (50 ทวิ)"}
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทแบบยื่นภาษี</label>
              <select
                value={formType}
                onChange={(e) => setFormType(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white font-semibold"
              >
                {WHT_FORM_TYPES.map((f) => (
                  <option key={f.code} value={f.code}>
                    {f.label}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">วัน เดือน ปี ที่จ่ายเงิน</label>
              <input
                type="date"
                required
                value={paymentDate}
                onChange={(e) => setPaymentDate(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลือกจากฐานข้อมูลคู่ค้า</label>
              <select
                value={payeeContactId}
                onChange={(e) => {
                  setPayeeContactId(e.target.value);
                  const c = contacts.find((x) => x.id === e.target.value);
                  if (c) {
                    setPayeeName(c.name);
                    setPayeeTaxId(c.taxId);
                    setPayeeAddress(c.address);
                  }
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="">-- พิมพ์ชื่อผู้ถูกหักภาษีเอง --</option>
                {payeeContactId && !contacts.some((c) => c.id === payeeContactId) && (
                  <option value={payeeContactId}>{payeeName || "คู่ค้าเดิม"} (คู่ค้าเดิม)</option>
                )}
                {contacts.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </div>

            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อผู้ถูกหักภาษี ณ ที่จ่าย *</label>
              <input
                required
                value={payeeName}
                onChange={(e) => setPayeeName(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลขบัตร ปชช. / เลขผู้เสียภาษี (13 หลัก)</label>
              <input
                value={payeeTaxId}
                onChange={(e) => setPayeeTaxId(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div className="md:col-span-3">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่ผู้ถูกหักภาษี</label>
              <input
                value={payeeAddress}
                onChange={(e) => setPayeeAddress(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทเงินได้พึงประเมิน</label>
              <select
                value={incomeTypeCode}
                onChange={(e) => {
                  const found = WHT_INCOME_TYPES.find((x) => x.code === e.target.value);
                  setIncomeTypeCode(e.target.value);
                  if (found) {
                    setIncomeDescription(found.label.replace(/^\d+\.\s*/, ""));
                    if (found.defaultRate > 0) {
                      setWhtRate(found.defaultRate);
                      setWhtAmountOverride(null);
                    }
                  }
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                {WHT_INCOME_TYPES.map((t) => (
                  <option key={t.code} value={t.code}>
                    {t.label}
                  </option>
                ))}
              </select>
            </div>
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">รายละเอียดเงินได้ที่จ่าย</label>
              <input
                value={incomeDescription}
                onChange={(e) => setIncomeDescription(e.target.value)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">จำนวนเงินที่จ่าย (ก่อน VAT)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={amountPaid}
                onChange={(e) => {
                  setAmountPaid(Math.max(0, Number(e.target.value) || 0));
                  setWhtAmountOverride(null);
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono font-bold"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">อัตราหัก ณ ที่จ่าย (%)</label>
              <input
                type="number"
                min="0"
                max="100"
                step="0.5"
                value={whtRate}
                onChange={(e) => {
                  setWhtRate(Math.max(0, Math.min(100, Number(e.target.value) || 0)));
                  setWhtAmountOverride(null);
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ผู้จ่ายเงิน</label>
              <select
                value={payerCondition}
                onChange={(e) => {
                  setPayerCondition(e.target.value);
                  setWhtAmountOverride(null);
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="WITHHOLD">(1) หัก ณ ที่จ่าย</option>
                <option value="PAY_ALWAYS">(2) ออกให้ตลอดไป</option>
                <option value="PAY_ONCE">(3) ออกให้ครั้งเดียว</option>
              </select>
            </div>
            <div className="md:col-span-3 flex flex-wrap items-end justify-between gap-3 rounded-xl bg-slate-50 border border-slate-200 px-4 py-3">
              <div className="space-y-0.5">
                <label className="block text-xs font-semibold text-slate-700">
                  ภาษีที่หักและนำส่งไว้ (บาท) — แก้ไขยอดเองได้
                </label>
                <p className="text-[11px] text-slate-500">
                  {payerCondition === "PAY_ALWAYS"
                    ? "คำนวณแบบออกให้ตลอดไป: ยอดจ่าย × อัตรา ÷ (100 - อัตรา)"
                    : "คำนวณอัตโนมัติ: ยอดจ่าย × อัตรา %"}
                  {editingId && preserveOriginalWht && baseFieldsUnchanged && whtAmountOverride === null
                    ? " · คงยอดภาษีเดิมจากใบรับรอง"
                    : ""}
                </p>
              </div>
              <div className="flex items-center gap-2">
                {(whtAmountOverride !== null ||
                  (editingId && preserveOriginalWht && Math.abs(computedWht - autoWht) > 0.005)) && (
                  <button
                    type="button"
                    onClick={() => {
                      setWhtAmountOverride(null);
                      setPreserveOriginalWht(false);
                    }}
                    className="text-xs font-semibold text-blue-700 hover:underline px-2 py-1"
                  >
                    ใช้ยอดคำนวณอัตโนมัติ (฿{formatMoney(autoWht)})
                  </button>
                )}
                <input
                  type="number"
                  min="0"
                  step="0.01"
                  value={computedWht}
                  onChange={(e) =>
                    setWhtAmountOverride(Math.max(0, Number(e.target.value) || 0))
                  }
                  className="w-40 px-3 py-1.5 rounded-xl border border-blue-300 bg-white text-sm text-right font-mono font-bold text-blue-900"
                />
              </div>
            </div>
          </div>

          <div className="flex items-center justify-between pt-3 border-t border-slate-100">
            <p className="text-sm font-bold text-blue-800">
              ภาษีที่หักและนำส่งไว้: <span className="font-mono">฿{formatMoney(computedWht)}</span>
            </p>
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => {
                  setShowForm(false);
                  setEditingId(null);
                  setOriginalEdit(null);
                  setWhtAmountOverride(null);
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
                {saving ? "กำลังบันทึก..." : editingId ? "บันทึกการแก้ไข" : "บันทึกและออก 50 ทวิ"}
              </button>
            </div>
          </div>
        </form>
      )}

      <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1 text-xs font-semibold">
        {[
          { k: "ALL", label: "ทั้งหมด" },
          { k: "PND3", label: "ภ.ง.ด.3" },
          { k: "PND53", label: "ภ.ง.ด.53" },
          { k: "PND1A", label: "ภ.ง.ด.1ก" },
        ].map((t) => (
          <button
            key={t.k}
            type="button"
            onClick={() => {
              setFormFilter(t.k);
              void loadCerts(t.k);
            }}
            className={`px-3.5 py-1.5 rounded-lg ${
              formFilter === t.k ? "bg-blue-700 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            {t.label}
          </button>
        ))}
      </div>

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">วันจ่าย / เลขที่</th>
              <th className="px-4 py-3">แบบภาษี</th>
              <th className="px-4 py-3">ผู้ถูกหักภาษี / ประเภทเงินได้</th>
              <th className="px-4 py-3 text-right">จำนวนเงินที่จ่าย</th>
              <th className="px-4 py-3 text-right">ภาษีที่หักไว้</th>
              <th className="px-4 py-3 text-right">จัดการ / พิมพ์ 50 ทวิ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {certs.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-4 py-12 text-center text-slate-400">
                  <FileCheck2 className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีหนังสือรับรอง 50 ทวิ
                </td>
              </tr>
            ) : (
              certs.map((c) => (
                <tr key={c.id} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3 text-xs whitespace-nowrap">
                    <p className="font-mono font-bold text-slate-900">{c.certNumber}</p>
                    <p className="text-slate-500">{formatThaiDate(c.paymentDate)}</p>
                  </td>
                  <td className="px-4 py-3">
                    <span className="text-xs font-bold px-2.5 py-0.5 rounded-full bg-indigo-50 text-indigo-800 border border-indigo-200">
                      {c.formType === "PND3" ? "ภ.ง.ด.3" : c.formType === "PND53" ? "ภ.ง.ด.53" : "ภ.ง.ด.1ก"}
                    </span>
                  </td>
                  <td className="px-4 py-3">
                    <p className="font-semibold text-slate-900">{c.payeeName}</p>
                    <p className="text-xs text-slate-500">
                      {c.incomeDescription} {c.payeeTaxId ? `· Tax ID: ${c.payeeTaxId}` : ""}
                    </p>
                  </td>
                  <td className="px-4 py-3 text-right font-mono">฿{formatMoney(c.amountPaid)}</td>
                  <td className="px-4 py-3 text-right font-mono font-bold text-amber-800">
                    ฿{formatMoney(c.whtAmount)} ({c.whtRate}%)
                  </td>
                  <td className="px-4 py-3 text-right whitespace-nowrap space-x-1">
                    <Link
                      href={`/erp/print/wht/${c.id}`}
                      target="_blank"
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-slate-900 hover:bg-slate-800 text-white text-xs font-semibold"
                    >
                      <Printer className="w-3.5 h-3.5" />
                      50 ทวิ PDF
                    </Link>
                    <button
                      type="button"
                      onClick={() => populateFrom(c, true)}
                      title="แก้ไข"
                      className="p-1.5 rounded-lg text-blue-700 hover:bg-blue-50"
                    >
                      <Edit3 className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      onClick={() => populateFrom(c, false)}
                      title="คัดลอกออกใบใหม่ให้คนเดิม"
                      className="p-1.5 rounded-lg text-slate-600 hover:bg-slate-100"
                    >
                      <Copy className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      disabled={deletingId === c.id}
                      onClick={() => handleDelete(c)}
                      title="ยกเลิก"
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
