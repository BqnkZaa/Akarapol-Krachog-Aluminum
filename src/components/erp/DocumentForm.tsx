"use client";

import { useEffect, useRef, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Plus, Trash2, Save, UserPlus, X, Boxes, Search, Loader2 } from "lucide-react";
import { calculateDocumentTotals, formatMoney, VatMode } from "@/lib/erp-calc";
import { lookupCompanyByTaxIdClient } from "@/lib/thai-tax-lookup";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import { DOC_TYPE_META } from "@/components/erp/erp-labels";
import FlowTotalsCard from "@/components/erp/FlowTotalsCard";
import { HardwareCatalogPickerModal, InventoryItemDto } from "@/components/erp/InventoryModals";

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

const DEFAULT_QT_PAY_TERMS =
  "มัดจำ 50% เมื่อสั่งผลิต ชำระ 30% เมื่อติดตั้งโครงเสร็จ ชำระ 20% เมื่อติดตั้งเสร็จ";
const DEFAULT_QT_DOC_NOTE =
  "ยืนราคา 30 วัน นับจากวันที่เสนอราคา · ระยะเวลาดำเนินงาน 30-45 วันทำการ หลังยืนยันแบบและรับมัดจำ · รับประกันงานติดตั้งและอุปกรณ์ 5 ปี · ราคานี้ยังไม่รวมทำความสะอาดกระจกและอลูมิเนียม";
const LEGACY_DEFAULT_PAY_TERMS = "มัดจำ 50% ก่อนผลิต ส่วนที่เหลือชำระวันส่งมอบงาน";
const LEGACY_DEFAULT_DOC_NOTE = "ยืนราคา 30 วัน นับจากวันที่เสนอราคา";

function resolveCompanyPayTerms(raw?: string | null): string {
  const clean = (raw ?? "").trim();
  if (!clean || clean === LEGACY_DEFAULT_PAY_TERMS) return DEFAULT_QT_PAY_TERMS;
  return clean;
}

function resolveCompanyDocNote(raw?: string | null): string {
  const clean = (raw ?? "").trim();
  if (!clean || clean === LEGACY_DEFAULT_DOC_NOTE) return DEFAULT_QT_DOC_NOTE;
  return clean;
}

export default function DocumentForm({ editDocId }: { editDocId?: string }) {
  const router = useRouter();
  const searchParams = useSearchParams();
  const initialType = searchParams.get("type") || "QT";
  const projectIdParam = searchParams.get("projectId") || "";
  const duplicateFrom = searchParams.get("duplicateFrom") || "";
  const fromLowStock = searchParams.get("fromLowStock") === "1";
  const stockIdsParam = searchParams.get("stockIds") || "";
  const isEdit = Boolean(editDocId);
  const [showHwPicker, setShowHwPicker] = useState(false);

  const [docType, setDocType] = useState(initialType);
  const [docNumberLabel, setDocNumberLabel] = useState("");
  const [issueDate, setIssueDate] = useState(() => todayBangkokIso());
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
  const [discountType, setDiscountType] = useState<"AMOUNT" | "PERCENT">("PERCENT");
  const [discountValue, setDiscountValue] = useState(0);
  const [whtEnabled, setWhtEnabled] = useState(false);
  const [whtRate, setWhtRate] = useState(3);
  const [showStamp, setShowStamp] = useState(true);
  const [notes, setNotes] = useState(DEFAULT_QT_DOC_NOTE);
  const [paymentTerms, setPaymentTerms] = useState(DEFAULT_QT_PAY_TERMS);
  const [items, setItems] = useState<LineItem[]>([
    { itemCode: "01", description: "", subText: "", imageUrl: "", quantity: 1, unit: "ชุด", unitPrice: 0, discount: 0 },
  ]);

  const [contacts, setContacts] = useState<ContactOption[]>([]);
  const [loadingInit, setLoadingInit] = useState(isEdit || Boolean(duplicateFrom));
  const [loadError, setLoadError] = useState("");
  const [saving, setSaving] = useState(false);
  const [lookingUpTax, setLookingUpTax] = useState(false);
  const [taxLookupHint, setTaxLookupHint] = useState("");
  const [error, setError] = useState("");

  async function handleLookupTaxId() {
    if (lookingUpTax) return;
    setTaxLookupHint("");
    setError("");
    setLookingUpTax(true);
    try {
      const res = await lookupCompanyByTaxIdClient(customerTaxId);
      if (!res.ok || !res.profile) {
        setError(res.error || "ไม่พบข้อมูลบริษัทจากเลขผู้เสียภาษีนี้");
        return;
      }
      const p = res.profile;
      setContactId("");
      setCustomerTaxId(p.taxId);
      setCustomerName(p.companyName);
      setCustomerBranch(p.branchName || "สำนักงานใหญ่");
      setCustomerAddress(p.fullAddress);
      if (p.phone && !customerPhone.trim()) {
        setCustomerPhone(p.phone);
      }
      setTaxLookupHint(`ดึงข้อมูล "${p.companyName}" เรียบร้อยแล้ว`);
    } finally {
      setLookingUpTax(false);
    }
  }
  const prefilledProjectRef = useRef<string | null>(null);

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    const contactFilter = docType === "PO" ? "VENDOR" : "CUSTOMER";
    fetch(`/api/erp/contacts?type=${contactFilter}`, { signal: ac.signal })
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!active) return;
        if (d?.contacts) setContacts(d.contacts);
      })
      .catch(() => {
        // ignore abort / transient error
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [docType]);

  // Load company default tax/note settings once on mount (never overwrite user edits when switching docType)
  useEffect(() => {
    if (isEdit || duplicateFrom) return;
    let active = true;
    const ac = new AbortController();
    fetch("/api/erp/company", { signal: ac.signal })
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!active) return;
        if (d?.company) {
          setVatMode((d.company.defaultVatMode as VatMode) || "EXCLUDE_VAT");
          setVatRate(d.company.defaultVatRate ?? 7);
          setWhtRate(d.company.defaultWhtRate ?? 3);
          setNotes(resolveCompanyDocNote(d.company.defaultDocNote));
          setPaymentTerms(resolveCompanyPayTerms(d.company.defaultPayTerms));
        }
      })
      .catch(() => {
        // non-blocking defaults
      });
    return () => {
      active = false;
      ac.abort();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Load existing doc for EDIT or DUPLICATE
  useEffect(() => {
    const sourceId = editDocId || duplicateFrom;
    if (!sourceId) return;
    let active = true;
    const ac = new AbortController();
    fetch(`/api/erp/documents/${sourceId}`, { signal: ac.signal })
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setLoadError(
            d.error ||
              (r.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงเอกสารนี้"
                : "ไม่พบเอกสารที่ต้องการโหลด")
          );
          setLoadingInit(false);
          return;
        }
        const d = await r.json();
        if (!active) return;
        const doc = d?.document;
        if (!doc) {
          setLoadError("ไม่พบข้อมูลเอกสาร");
          setLoadingInit(false);
          return;
        }
        setLoadError("");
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
        setShowStamp(doc.showStamp !== false);
        setNotes(doc.notes || "");
        setPaymentTerms(doc.paymentTerms || "");
        if (Array.isArray(doc.items) && doc.items.length > 0) {
          setItems(
            doc.items.map((it: Record<string, unknown>, idx: number) => ({
              itemCode: String(it.itemCode ?? String(idx + 1).padStart(2, "0")),
              description: String(it.description ?? ""),
              subText: String(it.subText ?? ""),
              imageUrl: normalizeWebImageUrl(typeof it.imageUrl === "string" ? it.imageUrl : ""),
              quantity:
                Number.isFinite(Number(it.quantity)) && Number(it.quantity) >= 0
                  ? Number(it.quantity)
                  : 1,
              unit: String(it.unit ?? "ชุด"),
              unitPrice: Number(it.unitPrice) || 0,
              discount: Number(it.discount) || 0,
            }))
          );
        }
        setLoadingInit(false);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์เพื่อโหลดเอกสารได้ กรุณาลองใหม่");
        setLoadingInit(false);
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [editDocId, duplicateFrom]);

  // Pre-fill from project ONCE if projectId passed (never wipe user-edited items on later docType toggle)
  useEffect(() => {
    if (!projectIdParam || isEdit) return;
    if (prefilledProjectRef.current === projectIdParam) return;
    let active = true;
    const ac = new AbortController();
    fetch(`/api/erp/projects/${projectIdParam}`, { signal: ac.signal })
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!active || !d?.project) return;
        prefilledProjectRef.current = projectIdParam;
        setProjectName(d.project.name);
        if (initialType === "PO") {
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
      })
      .catch(() => {
        // non-blocking
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [projectIdParam, initialType, isEdit]);

  // Pre-fill PO lines from Low Stock Alert or selected Hardware Inventory SKUs
  useEffect(() => {
    if (isEdit || duplicateFrom) return;
    if (!fromLowStock && !stockIdsParam) return;
    let active = true;
    const ac = new AbortController();
    const qs = stockIdsParam
      ? `ids=${encodeURIComponent(stockIdsParam)}`
      : "lowStock=1";
    fetch(`/api/erp/inventory?${qs}`, { signal: ac.signal })
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!active) return;
        const list = (d?.items || []) as InventoryItemDto[];
        if (list.length === 0) return;
        setDocType("PO");
        setProjectName((curr) =>
          curr || (fromLowStock ? "สั่งซื้อเติมสต็อกอุปกรณ์ใกล้หมด" : "สั่งซื้ออุปกรณ์เติมคลังสต็อก")
        );
        setItems(
          list.map((it) => ({
            itemCode: it.skuCode,
            description: it.name,
            subText: [it.brand, it.subCategory, it.colorNote].filter(Boolean).join(" · "),
            imageUrl: normalizeWebImageUrl(it.imageUrl),
            quantity: it.suggestedReorderQty || 10,
            unit: it.unit || "ชิ้น",
            unitPrice: it.unitCost || 0,
            discount: 0,
          }))
        );
      })
      .catch(() => {
        // non-blocking
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [fromLowStock, stockIdsParam, isEdit, duplicateFrom]);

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
    if (saving) return;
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
    try {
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
              const cData = await cRes.json().catch(() => ({}));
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
          showStamp,
          notes,
          paymentTerms,
          items: validItems,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกเอกสารไม่สำเร็จ");
        return;
      }
      router.push(`/erp/sales/${d.document.id}`);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  if (loadingInit) {
    return <div className="p-10 text-center text-sm text-slate-500">กำลังโหลดข้อมูลเอกสาร...</div>;
  }

  if (loadError) {
    return (
      <div className="p-10 text-center space-y-3">
        <p className="text-sm font-semibold text-red-700">{loadError}</p>
        <Link
          href={docType === "PO" ? "/erp/po" : "/erp/sales"}
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          กลับไปหน้ารายการเอกสาร
        </Link>
      </div>
    );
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
            onChange={(e) => {
              const nextType = e.target.value;
              if ((docType === "PO") !== (nextType === "PO") && contactId) {
                const selectedContact = contacts.find((c) => c.id === contactId);
                if (!selectedContact || selectedContact.contactType !== "BOTH") {
                  setContactId("");
                }
              }
              setDocType(nextType);
            }}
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
            {contactId && !contacts.some((c) => c.id === contactId) && (
              <option value={contactId}>
                {customerName || contactId} (รายการเดิม)
              </option>
            )}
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
          <label className="block text-xs font-semibold text-slate-600 mb-1">
            เลขประจำตัวผู้เสียภาษี (13 หลัก)
          </label>
          <div className="flex items-center gap-1.5">
            <input
              value={customerTaxId}
              onChange={(e) => {
                setCustomerTaxId(e.target.value);
                if (taxLookupHint) setTaxLookupHint("");
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  void handleLookupTaxId();
                }
              }}
              placeholder="กรอก 13 หลักแล้วกดค้นหา"
              className="flex-1 min-w-0 px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
            />
            <button
              type="button"
              disabled={lookingUpTax}
              onClick={() => void handleLookupTaxId()}
              title="ค้นหาชื่อบริษัท ที่อยู่ รหัสไปรษณีย์ และสาขาจากเลขผู้เสียภาษี 13 หลัก"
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
        <div className="px-5 py-3.5 border-b border-slate-100 flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-sm font-bold text-slate-900">รายการสินค้า / งานบริการ ({items.length} แถว)</h2>
          <div className="flex flex-wrap items-center gap-2">
            {docType === "PO" && (
              <button
                type="button"
                onClick={() => setShowHwPicker(true)}
                className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-emerald-50 border border-emerald-200 text-emerald-800 hover:bg-emerald-100 text-xs font-semibold"
              >
                <Boxes className="w-3.5 h-3.5" />
                เลือกอุปกรณ์จากคลัง (258+)
              </button>
            )}
            <button
              type="button"
              onClick={addItem}
              className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-blue-50 text-blue-700 hover:bg-blue-100 text-xs font-semibold"
            >
              <Plus className="w-3.5 h-3.5" />
              เพิ่มแถวรายการ
            </button>
          </div>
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
                              data-zoomable="true"
                              data-zoom-title={it.description || "รูปผังบาน"}
                              title="คลิกเพื่อขยายดูรูปใหญ่"
                              className="max-w-full max-h-full object-contain cursor-zoom-in"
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
                      min="0"
                      step="0.01"
                      value={it.quantity}
                      onChange={(e) =>
                        updateItem(idx, { quantity: Math.max(0, Number(e.target.value) || 0) })
                      }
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
                      min="0"
                      step="0.01"
                      value={it.unitPrice}
                      onChange={(e) =>
                        updateItem(idx, { unitPrice: Math.max(0, Number(e.target.value) || 0) })
                      }
                      className="w-full px-2 py-1.5 rounded-lg border border-slate-200 text-right font-mono text-sm"
                    />
                  </td>
                  <td className="p-2 align-top">
                    <input
                      type="number"
                      min="0"
                      step="0.01"
                      value={it.discount}
                      onChange={(e) =>
                        updateItem(idx, { discount: Math.max(0, Number(e.target.value) || 0) })
                      }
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

        <FlowTotalsCard
          subtotal={calc.subtotal}
          discountType={discountType}
          discountValue={discountValue}
          discountAmount={calc.discountAmount}
          afterDiscount={calc.afterDiscount}
          priceBeforeVat={calc.priceBeforeVat}
          vatMode={vatMode}
          vatRate={vatRate}
          vatAmount={calc.vatAmount}
          grandTotal={calc.grandTotal}
          whtEnabled={whtEnabled}
          whtRate={whtRate}
          whtAmount={calc.whtAmount}
          netPayable={calc.netPayable}
          bahtText={calc.bahtText}
          showStamp={showStamp}
          onChangeDiscountType={(nextType) => {
            setDiscountType(nextType);
            if (nextType === "PERCENT" && discountValue > 100) {
              setDiscountValue(100);
            }
          }}
          onChangeDiscountValue={setDiscountValue}
          onChangeVatMode={setVatMode}
          onToggleWht={setWhtEnabled}
          onChangeWhtRate={setWhtRate}
          onChangeWht={(enabled, rate) => {
            setWhtEnabled(enabled);
            setWhtRate(rate);
          }}
          onToggleShowStamp={setShowStamp}
        />
      </div>

      {showHwPicker && (
        <HardwareCatalogPickerModal
          onClose={() => setShowHwPicker(false)}
          onAddItems={(chosen) => {
            const newRows: LineItem[] = chosen.map(({ item, qty }) => ({
              itemCode: item.skuCode,
              description: item.name,
              subText: [item.brand, item.subCategory, item.colorNote].filter(Boolean).join(" · "),
              imageUrl: normalizeWebImageUrl(item.imageUrl),
              quantity: qty,
              unit: item.unit || "ชิ้น",
              unitPrice: item.unitCost || 0,
              discount: 0,
            }));
            setItems((prev) => {
              const cleaned = prev.filter((r) => r.description.trim() !== "" || r.unitPrice > 0);
              return [...cleaned, ...newRows];
            });
          }}
        />
      )}
    </form>
  );
}
