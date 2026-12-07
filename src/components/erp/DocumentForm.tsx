"use client";

import { useEffect, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Plus, Trash2, Save, UserPlus, X } from "lucide-react";
import { calculateDocumentTotals, formatMoney, VatMode } from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { DOC_TYPE_META } from "@/components/erp/erp-labels";

interface ContactOption {
  id: string;
  contactType: string;
  name: string;
  branchName: string;
  taxId: string;
  address: string;
  phone: string;
}

interface LineItem {
  itemCode: string;
  description: string;
  subText: string;
  imageUrl?: string;
  quantity: number;
  unit: string;
  unitPrice: number;
  discount: number;
}

export default function DocumentForm({ editDocId }: { editDocId?: string }) {
  const router = useRouter();
  const searchParams = useSearchParams();
  const initialType = searchParams.get("type") || "QT";
  const projectIdParam = searchParams.get("projectId") || "";
  const duplicateFrom = searchParams.get("duplicateFrom") || "";
  const isEdit = Boolean(editDocId);

  const [docType, setDocType] = useState(initialType);
  const [docNumberLabel, setDocNumberLabel] = useState("");
  const [issueDate, setIssueDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [dueDate, setDueDate] = useState("");
  const [referenceNo, setReferenceNo] = useState("");
  const [contactId, setContactId] = useState("");
  const [autoSaveContact, setAutoSaveContact] = useState(true);
  const [customerName, setCustomerName] = useState("");
  const [customerTaxId, setCustomerTaxId] = useState("");
  const [customerBranch, setCustomerBranch] = useState("สำนักงานใหญ่");
  const [customerAddress, setCustomerAddress] = useState("");
  const [customerPhone, setCustomerPhone] = useState("");
  const [projectName, setProjectName] = useState("");
  const [vatMode, setVatMode] = useState<VatMode>("EXCLUDE_VAT");
  const [vatRate, setVatRate] = useState(7);
  const [discountType, setDiscountType] = useState<"AMOUNT" | "PERCENT">("AMOUNT");
  const [discountValue, setDiscountValue] = useState(0);
  const [whtEnabled, setWhtEnabled] = useState(false);
  const [whtRate, setWhtRate] = useState(3);
  const [notes, setNotes] = useState("ยืนราคา 30 วัน นับจากวันที่เสนอราคา");
  const [paymentTerms, setPaymentTerms] = useState("มัดจำ 50% ก่อนผลิต ส่วนที่เหลือชำระวันส่งมอบงาน");
  const [items, setItems] = useState<LineItem[]>([
    { itemCode: "01", description: "", subText: "", imageUrl: "", quantity: 1, unit: "ชุด", unitPrice: 0, discount: 0 },
  ]);

  const [contacts, setContacts] = useState<ContactOption[]>([]);
  const [loadingInit, setLoadingInit] = useState(isEdit || Boolean(duplicateFrom));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    const contactFilter = docType === "PO" ? "VENDOR" : "CUSTOMER";
    fetch(`/api/erp/contacts?type=${contactFilter}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (d?.contacts) setContacts(d.contacts);
      });
  }, [docType]);

  // Load company default tax/note settings once on mount (never overwrite user edits when switching docType)
  useEffect(() => {
    if (isEdit || duplicateFrom) return;
    fetch("/api/erp/company")
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (d?.company) {
          setVatMode((d.company.defaultVatMode as VatMode) || "EXCLUDE_VAT");
          setVatRate(d.company.defaultVatRate ?? 7);
          setNotes(d.company.defaultDocNote ?? "");
          setPaymentTerms(d.company.defaultPayTerms ?? "");
        }
      });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Load existing doc for EDIT or DUPLICATE
  useEffect(() => {
    const sourceId = editDocId || duplicateFrom;
    if (!sourceId) return;
    fetch(`/api/erp/documents/${sourceId}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        const doc = d?.document;
        if (!doc) {
          setLoadingInit(false);
          return;
        }
        setDocType(doc.docType);
        if (editDocId) {
          setDocNumberLabel(doc.docNumber);
          setIssueDate(doc.issueDate);
          setDueDate(doc.dueDate || "");
        }
        setReferenceNo(doc.referenceNo || "");
        setContactId(doc.contactId || "");
        setCustomerName(doc.customerName || "");
        setCustomerTaxId(doc.customerTaxId || "");
        setCustomerBranch(doc.customerBranch || "สำนักงานใหญ่");
        setCustomerAddress(doc.customerAddress || "");
        setCustomerPhone(doc.customerPhone || "");
        setProjectName(doc.projectName || "");
        setVatMode((doc.vatMode as VatMode) || "EXCLUDE_VAT");
        setVatRate(doc.vatRate ?? 7);
        setDiscountType(doc.discountType === "PERCENT" ? "PERCENT" : "AMOUNT");
        setDiscountValue(doc.discountValue ?? 0);
        setWhtEnabled(Boolean(doc.whtEnabled));
        setWhtRate(doc.whtRate ?? 3);
        setNotes(doc.notes || "");
        setPaymentTerms(doc.paymentTerms || "");
        if (Array.isArray(doc.items) && doc.items.length > 0) {
          setItems(
            doc.items.map((it: Record<string, unknown>, idx: number) => ({
              itemCode: String(it.itemCode ?? String(idx + 1).padStart(2, "0")),
              description: String(it.description ?? ""),
              subText: String(it.subText ?? ""),
              imageUrl: normalizeWebImageUrl(typeof it.imageUrl === "string" ? it.imageUrl : ""),
              quantity: Number(it.quantity) || 1,
              unit: String(it.unit ?? "ชุด"),
              unitPrice: Number(it.unitPrice) || 0,
              discount: Number(it.discount) || 0,
            }))
          );
        }
        setLoadingInit(false);
      });
  }, [editDocId, duplicateFrom]);

  // Pre-fill from project if projectId passed (e.g. PO from project)
  useEffect(() => {
    if (!projectIdParam || isEdit) return;
    fetch(`/api/erp/projects/${projectIdParam}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!d?.project) return;
        setProjectName(d.project.name);
        if (docType === "PO") {
          const preLines: LineItem[] = [];
          if (d.project.materialCost > 0) {
            preLines.push({
              itemCode: "ALU",
              description: `สั่งซื้อเส้นอลูมิเนียมตามแบบ — ${d.project.name}`,
              subText: "ตามใบสรุปจัดเส้นโปรเจกต์",
              quantity: 1,
              unit: "ชุด",
              unitPrice: d.project.materialCost,
              discount: 0,
            });
          }
          if (d.project.glassCost > 0) {
            preLines.push({
              itemCode: "GLS",
              description: `สั่งตัดกระจกตามแบบ — ${d.project.name}`,
              subText: "",
              quantity: 1,
              unit: "ชุด",
              unitPrice: d.project.glassCost,
              discount: 0,
            });
          }
          if (d.project.hardwareCost > 0) {
            preLines.push({
              itemCode: "HW",
              description: `สั่งซื้ออุปกรณ์ฮาร์ดแวร์ — ${d.project.name}`,
              subText: "",
              quantity: 1,
              unit: "ชุด",
              unitPrice: d.project.hardwareCost,
              discount: 0,
            });
          }
          if (preLines.length > 0) setItems(preLines);
        }
      });
  }, [projectIdParam, docType, isEdit]);

  const calc = calculateDocumentTotals({
    items,
    vatMode,
    vatRate,
    discountType,
    discountValue,
    whtEnabled,
    whtRate,
  });

  function updateItem(idx: number, patch: Partial<LineItem>) {
    setItems((prev) => prev.map((it, i) => (i === idx ? { ...it, ...patch } : it)));
  }

  function addItem() {
    setItems((prev) => [
      ...prev,
      {
        itemCode: String(prev.length + 1).padStart(2, "0"),
        description: "",
        subText: "",
        imageUrl: "",
        quantity: 1,
        unit: "ชุด",
        unitPrice: 0,
        discount: 0,
      },
    ]);
  }

  function removeItem(idx: number) {
    setItems((prev) => (prev.length <= 1 ? prev : prev.filter((_, i) => i !== idx)));
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    if (!customerName.trim()) {
      setError("กรุณาระบุชื่อลูกค้า / คู่ค้า");
      return;
    }
    const validItems = items.filter((it) => it.description.trim() !== "");
    if (validItems.length === 0) {
      setError("กรุณากรอกรายละเอียดรายการอย่างน้อย 1 แถว");
      return;
    }

    setSaving(true);
    let resolvedContactId = contactId;

    // FlowAccount-style Auto-Save Contact if typing a brand-new customer/vendor
    if (!resolvedContactId && autoSaveContact && !isEdit) {
      const matched = contacts.find(
        (c) => c.name.trim().toLowerCase() === customerName.trim().toLowerCase()
      );
      if (matched) {
        resolvedContactId = matched.id;
      } else {
        try {
          const cRes = await fetch("/api/erp/contacts", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              contactType: docType === "PO" ? "VENDOR" : "CUSTOMER",
              name: customerName.trim(),
              taxId: customerTaxId.trim(),
              branchName: customerBranch.trim() || "สำนักงานใหญ่",
              address: customerAddress.trim(),
              phone: customerPhone.trim(),
            }),
          });
          if (cRes.ok) {
            const cData = await cRes.json();
            resolvedContactId = cData.contact?.id || "";
          }
        } catch {
          // non-blocking
        }
      }
    }

    const url = isEdit ? `/api/erp/documents/${editDocId}` : "/api/erp/documents";
    const method = isEdit ? "PATCH" : "POST";
    const res = await fetch(url, {
      method,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        docType,
        issueDate,
        dueDate,
        referenceNo,
        projectId: projectIdParam || null,
        contactId: resolvedContactId || null,
        customerName,
        customerTaxId,
        customerBranch,
        customerAddress,
        customerPhone,
        projectName,
        vatMode,
        vatRate,
        discountType,
        discountValue,
        whtEnabled,
        whtRate,
        notes,
        paymentTerms,
        items: validItems,
      }),
    });
    setSaving(false);
    const d = await res.json();
    if (!res.ok) {
      setError(d.error || "บันทึกเอกสารไม่สำเร็จ");
      return;
    }
    router.push(`/erp/sales/${d.document.id}`);
  }

  if (loadingInit) {
    return <div className="p-10 text-center text-sm text-slate-500">กำลังโหลดข้อมูลเอกสาร...</div>;
  }

  const meta = DOC_TYPE_META[docType] ?? DOC_TYPE_META.QT;

  return (
    <form onSubmit={handleSubmit} className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            href={isEdit ? `/erp/sales/${editDocId}` : docType === "PO" ? "/erp/po" : "/erp/sales"}
            className="p-2 rounded-xl bg-white border border-slate-200 text-slate-600 hover:bg-slate-50"
          >
            <ArrowLeft className="w-4 h-4" />
          </Link>
          <div>
            <h1 className="text-xl font-bold text-slate-900">
              {isEdit
                ? `แก้ไข${meta.th} (${docNumberLabel})`
                : duplicateFrom
                ? `คัดลอกสร้าง${meta.th}ใหม่`
                : `สร้าง${meta.th} (${meta.code})`}
            </h1>
            <p className="text-xs text-slate-500">
              {isEdit
                ? "แก้ไขรายละเอียดและรายการสินค้า — ระบบจะคำนวณ VAT / WHT / บาทไทยใหม่ให้อัตโนมัติ"
                : `เลขที่เอกสารจะรันอัตโนมัติตามเดือน เช่น ${meta.code}2026120001`}
            </p>
          </div>
        </div>
        <button
          type="submit"
          disabled={saving}
          className="inline-flex items-center justify-center gap-2 px-5 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
        >
          <Save className="w-4 h-4" />
          {saving ? "กำลังบันทึก..." : isEdit ? "บันทึกการแก้ไข" : `บันทึก${meta.th}`}
        </button>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {/* Header Fields */}
      <div className="bg-white rounded-2xl border border-slate-200 p-6 grid grid-cols-1 md:grid-cols-3 gap-4">
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทเอกสาร</label>
          <select
            value={docType}
            disabled={isEdit}
            onChange={(e) => setDocType(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white font-semibold disabled:bg-slate-100"
          >
            <option value="QT">QT — ใบเสนอราคา</option>
            <option value="BL">BL — ใบวางบิล / ใบแจ้งหนี้</option>
            <option value="TIV">TIV — ใบกำกับภาษี / ใบส่งของ</option>
            <option value="RC">RC — ใบเสร็จรับเงิน</option>
            <option value="CN">CN — ใบลดหนี้</option>
            <option value="DN">DN — ใบเพิ่มหนี้</option>
            <option value="PO">PO — ใบสั่งซื้อ</option>
          </select>
        </div>
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">วันที่เอกสาร</label>
          <input
            type="date"
            value={issueDate}
            onChange={(e) => setIssueDate(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">วันครบกำหนด / ยืนราคาถึง</label>
          <input
            type="date"
            value={dueDate}
            onChange={(e) => setDueDate(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">
            เลือก{docType === "PO" ? "ผู้ขาย / คู่ค้า" : "ลูกค้า"}จากฐานข้อมูล
          </label>
          <select
            value={contactId}
            onChange={(e) => {
              const id = e.target.value;
              setContactId(id);
              const c = contacts.find((x) => x.id === id);
              if (c) {
                setCustomerName(c.name);
                setCustomerTaxId(c.taxId);
                setCustomerBranch(c.branchName || "สำนักงานใหญ่");
                setCustomerAddress(c.address);
                setCustomerPhone(c.phone);
              }
            }}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
          >
            <option value="">-- พิมพ์ชื่อใหม่ (จำเข้าฐานข้อมูลอัตโนมัติ) --</option>
            {contacts.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </div>

        <div className="md:col-span-2">
          <div className="flex items-center justify-between mb-1">
            <label className="block text-xs font-semibold text-slate-600">
              ชื่อ{docType === "PO" ? "ผู้ขาย / ผู้รับเหมา" : "ลูกค้า / บริษัท"} *
            </label>
            {!contactId && !isEdit && (
              <label className="inline-flex items-center gap-1.5 text-[11px] font-semibold text-emerald-700 cursor-pointer">
                <input
                  type="checkbox"
                  checked={autoSaveContact}
                  onChange={(e) => setAutoSaveContact(e.target.checked)}
                  className="rounded border-slate-300"
                />
                <UserPlus className="w-3 h-3" />
                จำลูกค้านี้เข้าฐานข้อมูลอัตโนมัติ
              </label>
            )}
          </div>
          <input
            required
            value={customerName}
            onChange={(e) => setCustomerName(e.target.value)}
            placeholder="ชื่อลูกค้าหรือชื่อบริษัท"
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">เลขประจำตัวผู้เสียภาษี</label>
          <input
            value={customerTaxId}
            onChange={(e) => setCustomerTaxId(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
          />
        </div>
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">สาขา / เบอร์โทร</label>
          <div className="grid grid-cols-2 gap-2">
            <input
              value={customerBranch}
              onChange={(e) => setCustomerBranch(e.target.value)}
              placeholder="สำนักงานใหญ่"
              className="px-3 py-2 rounded-xl border border-slate-300 text-sm"
            />
            <input
              value={customerPhone}
              onChange={(e) => setCustomerPhone(e.target.value)}
              placeholder="โทร"
              className="px-3 py-2 rounded-xl border border-slate-300 text-sm"
            />
          </div>
        </div>
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อโปรเจกต์ / อ้างอิง</label>
          <input
            value={projectName}
            onChange={(e) => setProjectName(e.target.value)}
            placeholder="เช่น งานกระจกอลูมิเนียมบ้านคุณ..."
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>
        <div className="md:col-span-2">
          <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่</label>
          <input
            value={customerAddress}
            onChange={(e) => setCustomerAddress(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>
        <div>
          <label className="block text-xs font-semibold text-slate-600 mb-1">เลขที่อ้างอิง (ถ้ามี)</label>
          <input
            value={referenceNo}
            onChange={(e) => setReferenceNo(e.target.value)}
            className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
          />
        </div>
      </div>

      {/* Line Items Table */}
      <div className="bg-white rounded-2xl border border-slate-200 overflow-hidden">
        <div className="px-5 py-3.5 border-b border-slate-100 flex items-center justify-between">
          <h2 className="text-sm font-bold text-slate-900">รายการสินค้า / งานบริการ ({items.length} แถว)</h2>
          <button
            type="button"
            onClick={addItem}
            className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-blue-50 text-blue-700 hover:bg-blue-100 text-xs font-semibold"
          >
            <Plus className="w-3.5 h-3.5" />
            เพิ่มแถวรายการ
          </button>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-slate-50 border-b border-slate-200 text-xs font-bold text-slate-600">
              <tr>
                <th className="px-3 py-2.5 w-20 text-left">รหัส</th>
                <th className="px-3 py-2.5 text-left">รายละเอียด</th>
                <th className="px-3 py-2.5 w-24 text-right">จำนวน</th>
                <th className="px-3 py-2.5 w-24 text-left">หน่วย</th>
                <th className="px-3 py-2.5 w-32 text-right">ราคา/หน่วย</th>
                <th className="px-3 py-2.5 w-28 text-right">ส่วนลด</th>
                <th className="px-3 py-2.5 w-32 text-right">รวมเงิน</th>
                <th className="px-3 py-2.5 w-10"></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100">
              {items.map((it, idx) => (
                <tr key={idx}>
                  <td className="p-2 align-top">
                    <input
                      value={it.itemCode}
                      onChange={(e) => updateItem(idx, { itemCode: e.target.value })}
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-xs font-mono"
                    />
                  </td>
                  <td className="p-2 align-top">
                    <div className="flex items-start gap-2">
                      {normalizeWebImageUrl(it.imageUrl) && (
                        <div className="relative shrink-0 mt-0.5">
                          <div className="w-10 h-10 rounded-lg border border-slate-200 bg-white p-0.5 flex items-center justify-center overflow-hidden">
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={normalizeWebImageUrl(it.imageUrl)}
                              alt={it.description || "รูปผังบาน"}
                              className="max-w-full max-h-full object-contain"
                            />
                          </div>
                          <button
                            type="button"
                            onClick={() => updateItem(idx, { imageUrl: "" })}
                            title="ลบรูปผังบานแถวนี้"
                            className="absolute -top-1.5 -right-1.5 w-4 h-4 rounded-full bg-slate-700 hover:bg-red-600 text-white flex items-center justify-center shadow-xs"
                          >
                            <X className="w-2.5 h-2.5" />
                          </button>
                        </div>
                      )}
                      <div className="flex-1 min-w-0 space-y-1">
                        <input
                          required
                          placeholder="ชื่องาน / รายละเอียด *"
                          value={it.description}
                          onChange={(e) => updateItem(idx, { description: e.target.value })}
                          className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 text-sm"
                        />
                        <textarea
                          rows={it.subText.includes("\n") ? Math.min(4, it.subText.split("\n").length) : 1}
                          placeholder="รายละเอียดเพิ่มเติม (รุ่น / ความหนา / สี / กระจก / ขนาด)"
                          value={it.subText}
                          onChange={(e) => updateItem(idx, { subText: e.target.value })}
                          className="w-full px-2.5 py-1 rounded-lg border border-slate-100 bg-slate-50 text-xs text-slate-600 resize-y leading-snug"
                        />
                      </div>
                    </div>
                  </td>
                  <td className="p-2 align-top">
                    <input
                      type="number"
                      step="0.01"
                      value={it.quantity}
                      onChange={(e) => updateItem(idx, { quantity: Number(e.target.value) || 0 })}
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-right font-mono text-sm"
                    />
                  </td>
                  <td className="p-2 align-top">
                    <input
                      value={it.unit}
                      onChange={(e) => updateItem(idx, { unit: e.target.value })}
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-xs"
                    />
                  </td>
                  <td className="p-2 align-top">
                    <input
                      type="number"
                      step="0.01"
                      value={it.unitPrice}
                      onChange={(e) => updateItem(idx, { unitPrice: Number(e.target.value) || 0 })}
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-right font-mono text-sm"
                    />
                  </td>
                  <td className="p-2 align-top">
                    <input
                      type="number"
                      step="0.01"
                      value={it.discount}
                      onChange={(e) => updateItem(idx, { discount: Number(e.target.value) || 0 })}
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-right font-mono text-sm"
                    />
                  </td>
                  <td className="p-2 align-top text-right font-sans tabular-nums font-semibold text-slate-800 pt-3">
                    {formatMoney(calc.itemTotals[idx] ?? 0)}
                  </td>
                  <td className="p-2 align-top pt-2.5">
                    <button
                      type="button"
                      onClick={() => removeItem(idx)}
                      className="p-1 text-slate-400 hover:text-red-600"
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {/* Bottom Summary & Notes */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-4">
          <div>
            <label className="block text-xs font-semibold text-slate-600 mb-1">เงื่อนไขการชำระเงิน</label>
            <textarea
              rows={2}
              value={paymentTerms}
              onChange={(e) => setPaymentTerms(e.target.value)}
              className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
            />
          </div>
          <div>
            <label className="block text-xs font-semibold text-slate-600 mb-1">หมายเหตุท้ายเอกสาร</label>
            <textarea
              rows={2}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
            />
          </div>
        </div>

        <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-3 text-sm">
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ประเภทภาษี (VAT)</label>
              <select
                value={vatMode}
                onChange={(e) => setVatMode(e.target.value as VatMode)}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-xs bg-white font-semibold"
              >
                <option value="EXCLUDE_VAT">ไม่รวมภาษี (Exclude VAT 7%)</option>
                <option value="INCLUDE_VAT">รวมภาษีแล้ว (Include VAT 7%)</option>
                <option value="NO_VAT">ไม่มี VAT (0%)</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ส่วนลดท้ายเอกสาร</label>
              <div className="flex gap-1">
                <input
                  type="number"
                  step="0.01"
                  value={discountValue}
                  onChange={(e) => setDiscountValue(Number(e.target.value) || 0)}
                  className="w-full px-2.5 py-2 rounded-xl border border-slate-300 text-xs text-right font-mono"
                />
                <select
                  value={discountType}
                  onChange={(e) => setDiscountType(e.target.value as "AMOUNT" | "PERCENT")}
                  className="px-2 py-2 rounded-xl border border-slate-300 text-xs bg-white"
                >
                  <option value="AMOUNT">บาท</option>
                  <option value="PERCENT">%</option>
                </select>
              </div>
            </div>
          </div>

          <div className="flex items-center justify-between pt-1">
            <label className="inline-flex items-center gap-2 text-xs font-semibold text-slate-700">
              <input
                type="checkbox"
                checked={whtEnabled}
                onChange={(e) => setWhtEnabled(e.target.checked)}
                className="rounded border-slate-300"
              />
              หักภาษี ณ ที่จ่าย (WHT)
            </label>
            {whtEnabled && (
              <select
                value={whtRate}
                onChange={(e) => setWhtRate(Number(e.target.value))}
                className="px-2.5 py-1 rounded-lg border border-slate-300 text-xs bg-white"
              >
                <option value={1}>1% (ขนส่ง)</option>
                <option value={2}>2% (โฆษณา)</option>
                <option value={3}>3% (ค่าบริการ/รับเหมา)</option>
                <option value={5}>5% (ค่าเช่า)</option>
              </select>
            )}
          </div>

          <div className="border-t border-slate-100 pt-3 space-y-1.5 text-sm">
            <div className="flex justify-between text-slate-600">
              <span>รวมเป็นเงิน</span>
              <span className="font-sans tabular-nums">฿{formatMoney(calc.subtotal)}</span>
            </div>
            {calc.discountAmount > 0 && (
              <div className="flex justify-between text-red-600">
                <span>ส่วนลดท้ายเอกสาร</span>
                <span className="font-sans tabular-nums">-฿{formatMoney(calc.discountAmount)}</span>
              </div>
            )}
            <div className="flex justify-between text-slate-600">
              <span>มูลค่าก่อนภาษีมูลค่าเพิ่ม</span>
              <span className="font-sans tabular-nums">฿{formatMoney(calc.priceBeforeVat)}</span>
            </div>
            <div className="flex justify-between text-slate-600">
              <span>ภาษีมูลค่าเพิ่ม ({vatMode === "NO_VAT" ? 0 : vatRate}%)</span>
              <span className="font-sans tabular-nums">฿{formatMoney(calc.vatAmount)}</span>
            </div>
            <div className="flex justify-between font-bold text-base text-slate-900 pt-2 border-t border-slate-200">
              <span>จำนวนเงินรวมทั้งสิ้น</span>
              <span className="font-sans tabular-nums text-blue-700">฿{formatMoney(calc.grandTotal)}</span>
            </div>
            {whtEnabled && (
              <>
                <div className="flex justify-between text-amber-700 text-xs font-semibold">
                  <span>หัก ณ ที่จ่าย {whtRate}%</span>
                  <span className="font-sans tabular-nums">-฿{formatMoney(calc.whtAmount)}</span>
                </div>
                <div className="flex justify-between text-emerald-700 font-bold">
                  <span>ยอดชำระสุทธิหลังหัก ณ ที่จ่าย</span>
                  <span className="font-sans tabular-nums">฿{formatMoney(calc.netPayable)}</span>
                </div>
              </>
            )}
            <p className="text-xs text-slate-500 text-right pt-1">({calc.bahtText})</p>
          </div>
        </div>
      </div>
    </form>
  );
}
