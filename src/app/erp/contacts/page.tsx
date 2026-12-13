"use client";

import { useEffect, useRef, useState } from "react";
import { Plus, Search, Trash2, Edit3, Building2, Loader2 } from "lucide-react";
import { lookupCompanyByTaxIdClient } from "@/lib/thai-tax-lookup";

interface ContactRow {
  id: string;
  contactType: "CUSTOMER" | "VENDOR" | "BOTH";
  code: string;
  name: string;
  branchName: string;
  taxId: string;
  address: string;
  contactName: string;
  phone: string;
  email: string;
  note: string;
}

const EMPTY_FORM: Omit<ContactRow, "id"> = {
  contactType: "CUSTOMER",
  code: "",
  name: "",
  branchName: "สำนักงานใหญ่",
  taxId: "",
  address: "",
  contactName: "",
  phone: "",
  email: "",
  note: "",
};

export default function ErpContactsPage() {
  const [contacts, setContacts] = useState<ContactRow[]>([]);
  const [filterType, setFilterType] = useState("ALL");
  const [q, setQ] = useState("");
  const [showForm, setShowForm] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [form, setForm] = useState(EMPTY_FORM);
  const [saving, setSaving] = useState(false);
  const [lookingUpTax, setLookingUpTax] = useState(false);
  const [taxLookupHint, setTaxLookupHint] = useState("");
  const [postalCode, setPostalCode] = useState("");
  const [entityKind, setEntityKind] = useState<"CORPORATE" | "INDIVIDUAL">("CORPORATE");
  const [deletingId, setDeletingId] = useState<string | null>(null);
  const [error, setError] = useState("");

  async function handleLookupContactTaxId() {
    if (lookingUpTax) return;
    setError("");
    setTaxLookupHint("");
    setLookingUpTax(true);
    try {
      const res = await lookupCompanyByTaxIdClient(form.taxId);
      if (!res.ok || !res.profile) {
        setError(res.error || "ไม่พบข้อมูลนิติบุคคลจากเลขผู้เสียภาษีนี้");
        return;
      }
      const p = res.profile;
      setEntityKind("CORPORATE");
      setPostalCode(p.postalCode);
      setForm((prev) => ({
        ...prev,
        taxId: p.taxId,
        name: p.companyName,
        branchName: p.branchName || "สำนักงานใหญ่",
        address: p.streetAddress,
        contactName: prev.contactName || p.contactName || "",
        phone: prev.phone || p.phone || "",
        email: prev.email || p.email || "",
      }));
      setTaxLookupHint(`ดึงข้อมูล "${p.companyName}" เรียบร้อยแล้ว`);
    } finally {
      setLookingUpTax(false);
    }
  }
  const abortRef = useRef<AbortController | null>(null);
  const reqSeqRef = useRef(0);
  const searchTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  async function load(type = filterType, search = q) {
    if (abortRef.current) abortRef.current.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    try {
      const res = await fetch(
        `/api/erp/contacts?type=${encodeURIComponent(type)}&q=${encodeURIComponent(search)}`,
        { signal: ac.signal }
      );
      if (seq !== reqSeqRef.current) return;
      if (res.ok) {
        const d = await res.json();
        if (seq !== reqSeqRef.current) return;
        setContacts(d.contacts || []);
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== reqSeqRef.current) return;
        setError(d.error || "ไม่สามารถโหลดข้อมูลลูกค้า/คู่ค้าได้");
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
        const res = await fetch("/api/erp/contacts?type=ALL&q=", { signal: ac.signal });
        if (seq !== reqSeqRef.current) return;
        if (res.ok) {
          const d = await res.json();
          if (seq !== reqSeqRef.current) return;
          setContacts(d.contacts || []);
        } else {
          const d = await res.json().catch(() => ({}));
          if (seq !== reqSeqRef.current) return;
          setError(d.error || "ไม่สามารถโหลดข้อมูลลูกค้า/คู่ค้าได้");
        }
      } catch (err) {
        if ((err as { name?: string })?.name === "AbortError") return;
        if (seq !== reqSeqRef.current) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      }
    })();

    return () => {
      ac.abort();
      if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
    };
  }, []);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      const url = editingId ? `/api/erp/contacts/${editingId}` : "/api/erp/contacts";
      const method = editingId ? "PATCH" : "POST";
      const cleanAddr = form.address.trim();
      const cleanZip = postalCode.trim();
      const fullAddress =
        cleanZip && cleanAddr && !cleanAddr.endsWith(cleanZip)
          ? `${cleanAddr} ${cleanZip}`
          : cleanAddr || cleanZip;
      const payload = {
        ...form,
        branchName: entityKind === "INDIVIDUAL" ? "" : form.branchName.trim() || "สำนักงานใหญ่",
        address: fullAddress,
      };
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      if (res.ok) {
        setShowForm(false);
        setEditingId(null);
        setForm(EMPTY_FORM);
        setPostalCode("");
        setTaxLookupHint("");
        await load();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "บันทึกข้อมูลลูกค้า/คู่ค้าไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  function startEdit(c: ContactRow) {
    const addrTrim = (c.address || "").trim();
    const zipMatch = /(\d{5})\s*$/.exec(addrTrim);
    const extractedZip = zipMatch ? zipMatch[1] : "";
    const streetOnly = zipMatch ? addrTrim.slice(0, zipMatch.index).trim() : addrTrim;
    setEditingId(c.id);
    setPostalCode(extractedZip);
    setEntityKind(c.taxId || c.branchName ? "CORPORATE" : "INDIVIDUAL");
    setTaxLookupHint("");
    setForm({
      contactType: c.contactType,
      code: c.code,
      name: c.name,
      branchName: c.branchName,
      taxId: c.taxId,
      address: streetOnly,
      contactName: c.contactName,
      phone: c.phone,
      email: c.email,
      note: c.note,
    });
    setShowForm(true);
  }

  async function handleDelete(c: ContactRow) {
    if (deletingId) return;
    if (!confirm(`ลบรายชื่อ "${c.name}" ?`)) return;
    setDeletingId(c.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/contacts/${c.id}`, { method: "DELETE" });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบรายชื่อไม่สำเร็จ");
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
          <h1 className="text-2xl font-bold text-slate-900">ฐานข้อมูลลูกค้า / คู่ค้า</h1>
          <p className="text-sm text-slate-500">
            เก็บชื่อ เลขผู้เสียภาษี สาขา ที่อยู่ เพื่อดึงอัตโนมัติในใบเสนอราคา ใบกำกับภาษี ใบสั่งซื้อ และ 50 ทวิ
          </p>
        </div>
        <button
          type="button"
          onClick={() => {
            setEditingId(null);
            setForm(EMPTY_FORM);
            setPostalCode("");
            setEntityKind("CORPORATE");
            setTaxLookupHint("");
            setShowForm(true);
          }}
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold"
        >
          <Plus className="w-4 h-4" />
          เพิ่มลูกค้า / คู่ค้า
        </button>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {showForm && (
        <form onSubmit={handleSubmit} className="bg-white rounded-2xl border border-blue-200 p-6 space-y-4 shadow-sm">
          <h2 className="font-bold text-slate-900 text-sm">
            {editingId ? "แก้ไขข้อมูลลูกค้า / คู่ค้า" : "เพิ่มลูกค้า / คู่ค้าใหม่"}
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">บทบาทผู้ติดต่อ</label>
              <select
                value={form.contactType}
                onChange={(e) => setForm({ ...form, contactType: e.target.value as ContactRow["contactType"] })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="CUSTOMER">ลูกค้า (Customer)</option>
                <option value="VENDOR">คู่ค้า / ร้านวัสดุ / ผู้รับเหมา (Vendor)</option>
                <option value="BOTH">ทั้งลูกค้าและคู่ค้า</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทผู้ติดต่อ</label>
              <div className="inline-flex w-full rounded-xl border border-slate-300 p-1 bg-slate-50 text-xs font-bold">
                <button
                  type="button"
                  onClick={() => {
                    setEntityKind("CORPORATE");
                    if (!form.branchName) setForm({ ...form, branchName: "สำนักงานใหญ่" });
                  }}
                  className={`flex-1 py-1.5 rounded-lg cursor-pointer ${
                    entityKind === "CORPORATE"
                      ? "bg-blue-700 text-white"
                      : "text-slate-600 hover:bg-slate-200/60"
                  }`}
                >
                  นิติบุคคล
                </button>
                <button
                  type="button"
                  onClick={() => setEntityKind("INDIVIDUAL")}
                  className={`flex-1 py-1.5 rounded-lg cursor-pointer ${
                    entityKind === "INDIVIDUAL"
                      ? "bg-blue-700 text-white"
                      : "text-slate-600 hover:bg-slate-200/60"
                  }`}
                >
                  บุคคลธรรมดา
                </button>
              </div>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">
                ค้นหาด้วยเลขผู้เสียภาษี (13 หลัก)
              </label>
              <div className="flex items-center gap-1.5">
                <input
                  value={form.taxId}
                  onChange={(e) => {
                    setForm({ ...form, taxId: e.target.value });
                    if (taxLookupHint) setTaxLookupHint("");
                  }}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.preventDefault();
                      void handleLookupContactTaxId();
                    }
                  }}
                  placeholder="กรอก 13 หลัก"
                  className="flex-1 min-w-0 px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
                />
                <button
                  type="button"
                  disabled={lookingUpTax}
                  onClick={() => void handleLookupContactTaxId()}
                  className="inline-flex items-center gap-1 px-3 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-60 text-white text-xs font-bold shrink-0 cursor-pointer"
                >
                  {lookingUpTax ? (
                    <Loader2 className="w-3.5 h-3.5 animate-spin" />
                  ) : (
                    <Search className="w-3.5 h-3.5" />
                  )}
                  ค้นหาบริษัท
                </button>
              </div>
              {taxLookupHint && (
                <p className="text-[11px] font-semibold text-emerald-700 mt-1">
                  {taxLookupHint}
                </p>
              )}
            </div>

            <div className={entityKind === "CORPORATE" ? "md:col-span-2" : "md:col-span-3"}>
              <label className="block text-xs font-semibold text-slate-600 mb-1">
                {entityKind === "CORPORATE" ? "ชื่อบริษัท / นิติบุคคล *" : "ชื่อ-นามสกุลลูกค้า *"}
              </label>
              <input
                required
                value={form.name}
                onChange={(e) => setForm({ ...form, name: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            {entityKind === "CORPORATE" && (
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อ/รหัสสาขา</label>
                <input
                  value={form.branchName}
                  onChange={(e) => setForm({ ...form, branchName: e.target.value })}
                  placeholder="สำนักงานใหญ่"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            )}

            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่</label>
              <textarea
                rows={2}
                value={form.address}
                onChange={(e) => setForm({ ...form, address: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">รหัสไปรษณีย์</label>
              <input
                value={postalCode}
                onChange={(e) => setPostalCode(e.target.value)}
                placeholder="เช่น 10310"
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อผู้ติดต่อ</label>
              <input
                value={form.contactName}
                onChange={(e) => setForm({ ...form, contactName: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เบอร์มือถือ / โทรศัพท์</label>
              <input
                value={form.phone}
                onChange={(e) => setForm({ ...form, phone: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">อีเมล</label>
              <input
                value={form.email}
                onChange={(e) => setForm({ ...form, email: e.target.value })}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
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
              className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-60 text-white text-sm font-semibold"
            >
              {saving ? "กำลังบันทึก..." : "บันทึก"}
            </button>
          </div>
        </form>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <div className="relative flex-1 min-w-[220px] max-w-md">
          <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
          <input
            value={q}
            onChange={(e) => {
              const nextQ = e.target.value;
              setQ(nextQ);
              if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
              searchTimerRef.current = setTimeout(() => {
                void load(filterType, nextQ);
              }, 200);
            }}
            placeholder="ค้นหาชื่อ, เลขภาษี, เบอร์โทร..."
            className="w-full pl-10 pr-4 py-2 rounded-xl bg-white border border-slate-300 text-sm"
          />
        </div>
        <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1 text-xs font-semibold">
          {[
            { k: "ALL", label: "ทั้งหมด" },
            { k: "CUSTOMER", label: "ลูกค้า" },
            { k: "VENDOR", label: "คู่ค้า/ผู้รับเหมา" },
          ].map((t) => (
            <button
              key={t.k}
              type="button"
              onClick={() => {
                if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
                setFilterType(t.k);
                void load(t.k, q);
              }}
              className={`px-3 py-1.5 rounded-lg ${
                filterType === t.k ? "bg-blue-600 text-white" : "text-slate-600 hover:bg-slate-100"
              }`}
            >
              {t.label}
            </button>
          ))}
        </div>
      </div>

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">ชื่อลูกค้า / คู่ค้า</th>
              <th className="px-4 py-3">ประเภท</th>
              <th className="px-4 py-3">เลขผู้เสียภาษี</th>
              <th className="px-4 py-3">เบอร์โทร</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {contacts.length === 0 ? (
              <tr>
                <td colSpan={5} className="px-4 py-10 text-center text-slate-400">
                  <Building2 className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีรายชื่อลูกค้า/คู่ค้า
                </td>
              </tr>
            ) : (
              contacts.map((c) => (
                <tr key={c.id} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3">
                    <p className="font-semibold text-slate-900">{c.name}</p>
                    <p className="text-xs text-slate-500 truncate max-w-md">{c.address || "-"}</p>
                  </td>
                  <td className="px-4 py-3 text-xs">
                    <span className="px-2 py-0.5 rounded-full bg-slate-100 font-semibold text-slate-700">
                      {c.contactType === "CUSTOMER" ? "ลูกค้า" : c.contactType === "VENDOR" ? "คู่ค้า" : "ลูกค้า/คู่ค้า"}
                    </span>
                  </td>
                  <td className="px-4 py-3 font-mono text-xs text-slate-700">{c.taxId || "-"}</td>
                  <td className="px-4 py-3 text-xs text-slate-700">{c.phone || "-"}</td>
                  <td className="px-4 py-3 text-right space-x-1 whitespace-nowrap">
                    <button
                      type="button"
                      onClick={() => startEdit(c)}
                      className="p-1.5 rounded-lg text-blue-700 hover:bg-blue-50"
                    >
                      <Edit3 className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      disabled={deletingId === c.id}
                      onClick={() => handleDelete(c)}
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
