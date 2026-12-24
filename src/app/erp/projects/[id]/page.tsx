"use client";

import { useEffect, useRef, useState } from "react";
import { useParams, useRouter } from "next/navigation";
import Link from "next/link";
import {
  ArrowLeft,
  Save,
  FileText,
  CheckCircle2,
  Layers,
  Sparkles,
  ShoppingCart,
  PackageMinus,
  Copy,
} from "lucide-react";
import { ProjectIssueStockModal } from "@/components/erp/InventoryModals";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";
import {
  computeProjectSellingSubtotal,
  formatMoney,
  parseProfitBaseMode,
  ProfitBaseMode,
  round2,
} from "@/lib/erp-calc";
import { normalizeWebImageUrl, resolveWebPatternImage } from "@/lib/pattern-image-map";
import { DOC_TYPE_META, isNonFinancialDocType } from "@/components/erp/erp-labels";

interface ProjectDetail {
  id: string;
  name: string;
  note: string;
  customerName: string;
  customerPhone: string;
  customerAddress: string;
  customerContactId: string | null;
  status: string;
  itemsJson: string;
  pricingConfigJson?: string;
  materialCost: number;
  glassCost: number;
  hardwareCost: number;
  laborCost: number;
  profitPercent: number;
  sellingSubtotal: number;
  vatEnabled: boolean;
  grandTotal: number;
  documents: { id: string; docType: string; docNumber: string; status: string; grandTotal: number }[];
}

function extractProfitBaseMode(pricingConfigJson?: string): ProfitBaseMode {
  if (!pricingConfigJson) return "materialOnly";
  try {
    const parsed = JSON.parse(pricingConfigJson) as Record<string, unknown>;
    return parseProfitBaseMode(parsed?.profitBaseMode);
  } catch {
    return "materialOnly";
  }
}

interface ContactOption {
  id: string;
  name: string;
  phone: string;
  address: string;
}

export default function ProjectPricingDetailPage() {
  const params = useParams();
  const router = useRouter();
  const id = String(params.id);

  const [project, setProject] = useState<ProjectDetail | null>(null);
  const [contacts, setContacts] = useState<ContactOption[]>([]);
  const [canOffice, setCanOffice] = useState(false);
  const [saving, setSaving] = useState(false);
  const [duplicating, setDuplicating] = useState(false);
  const [converting, setConverting] = useState(false);
  const [qtMode, setQtMode] = useState<"ITEMIZED" | "LUMP_SUM">("ITEMIZED");
  const [whtEnabled, setWhtEnabled] = useState(false);
  const [whtRate, setWhtRate] = useState(3);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const [loadErrorState, setLoadErrorState] = useState<{ projectId: string; message: string }>({
    projectId: "",
    message: "",
  });
  const [overrideSelling, setOverrideSelling] = useState<string>("");
  const [profitBaseMode, setProfitBaseMode] = useState<ProfitBaseMode>("materialOnly");
  const [showIssueStock, setShowIssueStock] = useState(false);
  const [hardwareBomCount, setHardwareBomCount] = useState(0);
  const [stockIssueSummary, setStockIssueSummary] = useState<{
    totalTxns: number;
    outTxns: number;
    returnTxns: number;
    lastTransactedAt: string | null;
  } | null>(null);

  const loadSeqRef = useRef(0);
  const loadAbortRef = useRef<AbortController | null>(null);
  const loadError = loadErrorState.projectId === id ? loadErrorState.message : "";

  async function load(targetId = id) {
    if (loadAbortRef.current) loadAbortRef.current.abort();
    const ac = new AbortController();
    loadAbortRef.current = ac;
    const seq = ++loadSeqRef.current;

    try {
      const [pRes, meRes] = await Promise.all([
        fetch(`/api/erp/projects/${targetId}`, { signal: ac.signal }),
        fetch("/api/auth/me", { signal: ac.signal }),
      ]);
      if (seq !== loadSeqRef.current) return;

      let officeAllowed = false;
      if (meRes.ok) {
        const me = await meRes.json();
        if (seq !== loadSeqRef.current) return;
        officeAllowed = me?.user?.role === "OWNER" || me?.user?.role === "OFFICE";
        setCanOffice(officeAllowed);
      }

      if (pRes.ok) {
        const d = await pRes.json();
        if (seq !== loadSeqRef.current) return;
        const p = d.project as ProjectDetail;
        setLoadErrorState({ projectId: targetId, message: "" });
        setProject(p);
        setHardwareBomCount(Array.isArray(d.hardwareBom) ? d.hardwareBom.length : 0);
        setStockIssueSummary(d.stockIssueSummary ?? null);
        const loadedMode = extractProfitBaseMode(p.pricingConfigJson);
        setProfitBaseMode(loadedMode);
        // Preserve custom overrideSellingSubtotal across reload & convert-to-qt
        if (officeAllowed) {
          const baseMat = round2(p.materialCost + p.glassCost + p.hardwareCost);
          const autoSub = computeProjectSellingSubtotal({
            baseCost: baseMat,
            laborCost: p.laborCost,
            profitPercent: p.profitPercent,
            profitBaseMode: loadedMode,
          });
          if (p.sellingSubtotal > 0 && Math.abs(p.sellingSubtotal - autoSub) > 0.01) {
            setOverrideSelling(String(p.sellingSubtotal));
          } else {
            setOverrideSelling("");
          }
        }
      } else {
        const d = await pRes.json().catch(() => ({}));
        if (seq !== loadSeqRef.current) return;
        setLoadErrorState({
          projectId: targetId,
          message:
            d.error ||
            (pRes.status === 403
              ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงโปรเจกต์นี้"
              : "ไม่พบข้อมูลโปรเจกต์นี้"),
        });
        return;
      }

      if (officeAllowed) {
        const cRes = await fetch("/api/erp/contacts?type=CUSTOMER", { signal: ac.signal });
        if (seq !== loadSeqRef.current) return;
        if (cRes.ok) {
          const c = await cRes.json();
          if (seq !== loadSeqRef.current) return;
          setContacts(c.contacts || []);
        }
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== loadSeqRef.current) return;
      setLoadErrorState({
        projectId: targetId,
        message: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่",
      });
    }
  }

  useEffect(() => {
    const ac = new AbortController();
    loadAbortRef.current = ac;
    const seq = ++loadSeqRef.current;

    void (async () => {
      try {
        const [pRes, meRes] = await Promise.all([
          fetch(`/api/erp/projects/${id}`, { signal: ac.signal }),
          fetch("/api/auth/me", { signal: ac.signal }),
        ]);
        if (seq !== loadSeqRef.current) return;

        let officeAllowed = false;
        if (meRes.ok) {
          const me = await meRes.json();
          if (seq !== loadSeqRef.current) return;
          officeAllowed = me?.user?.role === "OWNER" || me?.user?.role === "OFFICE";
          setCanOffice(officeAllowed);
        }

        if (pRes.ok) {
          const d = await pRes.json();
          if (seq !== loadSeqRef.current) return;
          const p = d.project as ProjectDetail;
          setLoadErrorState({ projectId: id, message: "" });
          setProject(p);
          setHardwareBomCount(Array.isArray(d.hardwareBom) ? d.hardwareBom.length : 0);
          setStockIssueSummary(d.stockIssueSummary ?? null);
          const loadedMode = extractProfitBaseMode(p.pricingConfigJson);
          setProfitBaseMode(loadedMode);
          if (officeAllowed) {
            const baseMat = round2(p.materialCost + p.glassCost + p.hardwareCost);
            const autoSub = computeProjectSellingSubtotal({
              baseCost: baseMat,
              laborCost: p.laborCost,
              profitPercent: p.profitPercent,
              profitBaseMode: loadedMode,
            });
            if (p.sellingSubtotal > 0 && Math.abs(p.sellingSubtotal - autoSub) > 0.01) {
              setOverrideSelling(String(p.sellingSubtotal));
            } else {
              setOverrideSelling("");
            }
          }
        } else {
          const d = await pRes.json().catch(() => ({}));
          if (seq !== loadSeqRef.current) return;
          setLoadErrorState({
            projectId: id,
            message:
              d.error ||
              (pRes.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงโปรเจกต์นี้"
                : "ไม่พบข้อมูลโปรเจกต์นี้"),
          });
          return;
        }

        if (officeAllowed) {
          const cRes = await fetch("/api/erp/contacts?type=CUSTOMER", { signal: ac.signal });
          if (seq !== loadSeqRef.current) return;
          if (cRes.ok) {
            const c = await cRes.json();
            if (seq !== loadSeqRef.current) return;
            setContacts(c.contacts || []);
          }
        }
      } catch (err) {
        if ((err as { name?: string })?.name === "AbortError") return;
        if (seq !== loadSeqRef.current) return;
        setLoadErrorState({
          projectId: id,
          message: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่",
        });
      }
    })();

    return () => {
      ac.abort();
    };
  }, [id]);

  if (loadError) {
    return (
      <div className="p-10 text-center space-y-3">
        <p className="text-sm font-semibold text-red-700">{loadError}</p>
        <Link
          href="/erp/projects"
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          กลับไปหน้ารายการโปรเจกต์
        </Link>
      </div>
    );
  }

  if (!project) {
    return <div className="p-10 text-center text-sm text-slate-500">กำลังโหลดข้อมูลโปรเจกต์...</div>;
  }

  let items: Array<Record<string, unknown>> = [];
  try {
    const raw = JSON.parse(project.itemsJson);
    if (Array.isArray(raw)) items = raw;
  } catch {
    items = [];
  }

  const baseMaterialTotal = round2(project.materialCost + project.glassCost + project.hardwareCost);
  const profitBaseAmount =
    profitBaseMode === "materialPlusLabor"
      ? round2(baseMaterialTotal + project.laborCost)
      : baseMaterialTotal;
  const profitBaht = round2(profitBaseAmount * (project.profitPercent / 100));
  const autoSellingSubtotal = computeProjectSellingSubtotal({
    baseCost: baseMaterialTotal,
    laborCost: project.laborCost,
    profitPercent: project.profitPercent,
    profitBaseMode,
  });
  const effectiveSelling =
    overrideSelling.trim() !== "" ? round2(Number(overrideSelling) || 0) : autoSellingSubtotal;
  const vatAmount = project.vatEnabled ? round2(effectiveSelling * 0.07) : 0;
  const computedGrandTotal = round2(effectiveSelling + vatAmount);
  const clampedWhtRate = round2(Math.min(15, Math.max(0, Number.isFinite(whtRate) ? whtRate : 0)));
  const whtAmount = whtEnabled ? round2(effectiveSelling * (clampedWhtRate / 100)) : 0;
  const netTransferTotal = round2(Math.max(0, computedGrandTotal - whtAmount));

  async function handleSave(): Promise<boolean> {
    if (!project || !canOffice || saving) return false;
    setSaving(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects/${project.id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: project.name,
          note: project.note,
          customerName: project.customerName,
          customerPhone: project.customerPhone,
          customerAddress: project.customerAddress,
          customerContactId: project.customerContactId,
          status: project.status === "DRAFT" ? "PRICED" : project.status,
          materialCost: project.materialCost,
          glassCost: project.glassCost,
          hardwareCost: project.hardwareCost,
          laborCost: project.laborCost,
          profitPercent: project.profitPercent,
          profitBaseMode,
          vatEnabled: project.vatEnabled,
          overrideSellingSubtotal: overrideSelling.trim() !== "" ? Number(overrideSelling) : null,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        if (d.project) setProject((prev) => (prev ? { ...prev, ...d.project } : prev));
        setToast("บันทึกราคาโปรเจกต์เรียบร้อยแล้ว (ซิงค์กลับแอป Android อัตโนมัติ)");
        setTimeout(() => setToast(""), 3500);
        return true;
      }
      setError(d.error || "บันทึกราคาโปรเจกต์ไม่สำเร็จ");
      return false;
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      return false;
    } finally {
      setSaving(false);
    }
  }

  async function handleDuplicateProject() {
    if (!project || !canOffice || duplicating || saving || converting) return;
    const suggested = `${project.name} (สำเนา)`;
    const chosen = prompt(
      "ตั้งชื่อโปรเจกต์ที่สร้างซ้ำ (คัดลอกรายการช่องเปิด ขนาด และสเปกทั้งหมด):",
      suggested
    );
    if (chosen === null) return;
    setDuplicating(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects/${project.id}/duplicate`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ name: chosen.trim() || suggested }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok && d.project?.id) {
        router.push(`/erp/projects/${d.project.id}`);
      } else {
        setError(d.error || "สร้างซ้ำโปรเจกต์ไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDuplicating(false);
    }
  }

  async function handleConvertProject(targetType: "QT" | "HO" | "WR" = "QT") {
    if (!project || !canOffice || converting || saving) return;
    if (targetType === "QT") {
      const saved = await handleSave();
      if (!saved) return;
    }
    setConverting(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects/${project.id}/convert-to-qt`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          targetType,
          mode: qtMode,
          vatMode: project.vatEnabled ? "EXCLUDE_VAT" : "NO_VAT",
          whtEnabled,
          whtRate: clampedWhtRate,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        router.push(`/erp/sales/${d.document.id}`);
      } else {
        setError(d.error || "สร้างเอกสารจากโปรเจกต์ไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setConverting(false);
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            href="/erp/projects"
            className="p-2 rounded-xl bg-white border border-slate-200 text-slate-600 hover:bg-slate-50"
          >
            <ArrowLeft className="w-4 h-4" />
          </Link>
          <div>
            <h1 className="text-xl font-bold text-slate-900">{project.name}</h1>
            <p className="text-xs text-slate-500">
              {canOffice
                ? "ทำราคาโปรเจกต์บนคอมพิวเตอร์ • ตรวจสอบต้นทุนวัสดุจากแอปหน้างานและออกใบเสนอราคา"
                : "รายละเอียดแบบถอดหน้างานที่ซิงค์จากแอป Android (เฉพาะฝ่ายออฟฟิศ/เจ้าของเห็นราคา)"}
            </p>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <ShareToLineButtons
            kind="project"
            docId={project.id}
            onCopiedToast={(msg) => {
              setToast(msg);
              setTimeout(() => setToast(""), 3500);
            }}
          />
          <button
            type="button"
            onClick={() => setShowIssueStock(true)}
            className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-teal-600 hover:bg-teal-700 text-white text-sm font-semibold shadow-sm"
          >
            <PackageMinus className="w-4 h-4" />
            เบิก/ตัดสต็อกอุปกรณ์
            {hardwareBomCount > 0 && (
              <span className="px-1.5 py-0.5 rounded-full bg-white/20 text-[11px] font-bold font-sans tabular-nums">
                {hardwareBomCount}
              </span>
            )}
          </button>
          {canOffice && (
            <>
              <button
                type="button"
                disabled={duplicating || saving || converting}
                onClick={() => void handleDuplicateProject()}
                className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-cyan-50 border border-cyan-200 hover:bg-cyan-100 text-cyan-900 text-sm font-semibold cursor-pointer"
                title="คัดลอกโปรเจกต์นี้พร้อมช่องเปิดและสเปกทั้งหมดไปทำราคาใหม่"
              >
                <Copy className="w-4 h-4" />
                {duplicating ? "กำลังคัดลอก..." : "สร้างซ้ำโปรเจกต์"}
              </button>
              <button
                type="button"
                disabled={saving}
                onClick={handleSave}
                className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-800 text-sm font-semibold"
              >
                <Save className="w-4 h-4" />
                {saving ? "กำลังบันทึก..." : "บันทึกราคา"}
              </button>
              <button
                type="button"
                disabled={converting || saving}
                onClick={() => void handleConvertProject("QT")}
                className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
              >
                <FileText className="w-4 h-4" />
                {converting ? "กำลังสร้างเอกสาร..." : "แปลงเป็นใบเสนอราคา (QT)"}
              </button>
              <button
                type="button"
                disabled={converting || saving}
                onClick={() => void handleConvertProject("HO")}
                className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-cyan-700 hover:bg-cyan-800 text-white text-sm font-semibold shadow-sm"
              >
                <CheckCircle2 className="w-4 h-4" />
                ใบส่งมอบงาน (HO)
              </button>
              <button
                type="button"
                disabled={converting || saving}
                onClick={() => void handleConvertProject("WR")}
                className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-indigo-700 hover:bg-indigo-800 text-white text-sm font-semibold shadow-sm"
              >
                <FileText className="w-4 h-4" />
                ใบรับประกัน (WR)
              </button>
            </>
          )}
        </div>
      </div>

      {stockIssueSummary && stockIssueSummary.totalTxns > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-teal-50 border border-teal-200 px-4 py-2.5 text-xs text-teal-900">
          <span>
            <strong>สถานะสต็อกโปรเจกต์นี้:</strong> บันทึกเบิก/คืนอุปกรณ์แล้ว{" "}
            <strong className="font-sans tabular-nums">{stockIssueSummary.totalTxns}</strong> รายการ
            {stockIssueSummary.lastTransactedAt ? ` (ล่าสุด ${stockIssueSummary.lastTransactedAt})` : ""}
          </span>
          <button
            type="button"
            onClick={() => setShowIssueStock(true)}
            className="font-bold text-teal-800 underline hover:text-teal-950"
          >
            เบิกเพิ่ม / คืนของเหลือเข้าคลัง
          </button>
        </div>
      )}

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

      <div className={`grid grid-cols-1 ${canOffice ? "lg:grid-cols-3" : ""} gap-6`}>
        {/* Left 2 cols: Customer & Opening Items */}
        <div className={`${canOffice ? "lg:col-span-2" : ""} space-y-6`}>
          <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-4">
            <h2 className="text-sm font-bold text-slate-900">ข้อมูลลูกค้า / หน้างาน</h2>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              {canOffice && (
                <div>
                  <label className="block text-xs font-semibold text-slate-500 mb-1">เลือกจากฐานข้อมูลลูกค้า</label>
                  <select
                    value={project.customerContactId || ""}
                    onChange={(e) => {
                      const nextId = e.target.value;
                      const c = contacts.find((x) => x.id === nextId);
                      setProject({
                        ...project,
                        customerContactId: nextId || null,
                        ...(c
                          ? {
                              customerName: c.name,
                              customerPhone: c.phone,
                              customerAddress: c.address,
                            }
                          : !nextId
                          ? { customerAddress: "" }
                          : {}),
                      });
                    }}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
                  >
                    <option value="">-- กรอกเอง / ไม่ผูกฐานข้อมูล --</option>
                    {project.customerContactId &&
                      !contacts.some((c) => c.id === project.customerContactId) && (
                        <option value={project.customerContactId}>
                          {project.customerName
                            ? `${project.customerName} (ไม่มีในรายชื่อลูกค้า)`
                            : `รหัสลูกค้าเดิม (${project.customerContactId})`}
                        </option>
                      )}
                    {contacts.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name}
                      </option>
                    ))}
                  </select>
                </div>
              )}
              <div>
                <label className="block text-xs font-semibold text-slate-500 mb-1">ชื่อลูกค้า</label>
                <input
                  value={project.customerName}
                  readOnly={!canOffice}
                  onChange={(e) => setProject({ ...project, customerName: e.target.value })}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm read-only:bg-slate-50"
                />
              </div>
              <div>
                <label className="block text-xs font-semibold text-slate-500 mb-1">เบอร์ติดต่อ</label>
                <input
                  value={project.customerPhone}
                  readOnly={!canOffice}
                  onChange={(e) => setProject({ ...project, customerPhone: e.target.value })}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm read-only:bg-slate-50"
                />
              </div>
              <div className="sm:col-span-2">
                <label className="block text-xs font-semibold text-slate-500 mb-1">
                  {canOffice ? "ที่อยู่ลูกค้า (ใช้เมื่อแปลงเป็นใบเสนอราคา)" : "ที่อยู่ลูกค้า"}
                </label>
                <input
                  value={project.customerAddress}
                  readOnly={!canOffice}
                  onChange={(e) => setProject({ ...project, customerAddress: e.target.value })}
                  placeholder="ระบุที่อยู่ลูกค้าหรือสถานที่ติดตั้ง"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm read-only:bg-slate-50"
                />
              </div>
              <div>
                <label className="block text-xs font-semibold text-slate-500 mb-1">สถานที่ / หมายเหตุ</label>
                <input
                  value={project.note}
                  readOnly={!canOffice}
                  onChange={(e) => setProject({ ...project, note: e.target.value })}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm read-only:bg-slate-50"
                />
              </div>
            </div>
          </div>

          <div className="bg-white rounded-2xl border border-slate-200 overflow-hidden">
            <div className="px-5 py-4 border-b border-slate-100 flex items-center justify-between">
              <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                <Layers className="w-4 h-4 text-blue-600" />
                รายการช่องเปิดที่ถอดแบบจากหน้างาน ({items.length} รายการ)
              </h2>
              {canOffice && (
                <Link
                  href={`/erp/po/new?projectId=${project.id}`}
                  className="inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline"
                >
                  <ShoppingCart className="w-3.5 h-3.5" />
                  สร้างใบสั่งซื้อ (PO) จากงานนี้
                </Link>
              )}
            </div>
            {items.length === 0 ? (
              <div className="p-8 text-center text-sm text-slate-500">
                {canOffice
                  ? "ยังไม่มีรายการถอดแบบในโปรเจกต์นี้ (สามารถกรอกต้นทุนด้านขวาหรือถอดแบบจากแอป Android แล้วซิงค์เข้ามา)"
                  : "ยังไม่มีรายการถอดแบบในโปรเจกต์นี้ (ถอดแบบจากแอป Android แล้วซิงค์เข้ามา)"}
              </div>
            ) : (
              <div className="divide-y divide-slate-100">
                {items.map((item, idx) => {
                  const refCode = String(item.refCode ?? item.ref_code ?? `#${idx + 1}`);
                  const brand = String(item.brandTitle ?? item.brand_title ?? "");
                  const system = String(item.systemTitle ?? item.system_title ?? "");
                  const pattern = String(item.patternTitle ?? item.pattern_title ?? "รายการอลูมิเนียม");
                  const patternId = String(item.patternId ?? item.pattern_id ?? "");
                  const loc = String(item.installLocation ?? item.install_location ?? "");
                  const specTitle = String(item.specTitle ?? "").trim();
                  const specSubtitle = String(item.specSubtitle ?? "").trim();
                  const rawSizeSummary = String(item.sizeSummary ?? "").trim();
                  const imgSrc =
                    normalizeWebImageUrl(typeof item.imageUrl === "string" ? item.imageUrl : "") ||
                    resolveWebPatternImage(patternId);
                  const sizeRows = Array.isArray(item.sizeRows)
                    ? (item.sizeRows as Array<Record<string, unknown>>)
                    : [];
                  const totalSets =
                    sizeRows.reduce((s, r) => s + (Number(r.sets ?? r.qty ?? 1) || 1), 0) ||
                    Math.max(1, Number(item.totalUnits) || 1);
                  const itemSellingPrice = Number(item.sellingPrice) || 0;
                  const itemUnitSellingPrice =
                    Number(item.unitSellingPrice) ||
                    (itemSellingPrice > 0 ? round2(itemSellingPrice / totalSets) : 0);
                  const displayLineTotal =
                    itemSellingPrice > 0
                      ? itemSellingPrice
                      : itemUnitSellingPrice > 0
                      ? round2(itemUnitSellingPrice * totalSets)
                      : 0;

                  return (
                    <div
                      key={idx}
                      className="px-5 py-3.5 flex flex-col sm:flex-row sm:items-start justify-between gap-3"
                    >
                      <div className="flex items-start gap-3 min-w-0">
                        {imgSrc && (
                          <div className="w-[52px] h-[52px] rounded-lg border border-slate-200 bg-white p-1 flex items-center justify-center shrink-0 overflow-hidden">
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={imgSrc}
                              alt={specTitle || pattern}
                              data-zoomable="true"
                              data-zoom-title={`${refCode} · ${specTitle || pattern}`}
                              data-zoom-subtitle={specSubtitle || `${brand} · ${system}`}
                              title="คลิกเพื่อขยายดูรูปใหญ่"
                              className="max-w-full max-h-full object-contain cursor-zoom-in"
                            />
                          </div>
                        )}
                        <div className="min-w-0">
                          <div className="flex flex-wrap items-center gap-2">
                            <span className="text-xs font-bold px-2 py-0.5 rounded bg-blue-50 text-blue-800">
                              {refCode}
                            </span>
                            <span className="text-sm font-semibold text-slate-900">
                              {specTitle || pattern}
                            </span>
                            <span className="text-[11px] font-medium px-2 py-0.5 rounded-full bg-slate-100 text-slate-600 font-sans tabular-nums">
                              {totalSets} ชุด
                            </span>
                          </div>
                          {specSubtitle ? (
                            <p className="text-xs text-slate-600 mt-1 whitespace-pre-line leading-relaxed">
                              {specSubtitle}
                            </p>
                          ) : (
                            <p className="text-xs text-slate-500 mt-0.5">
                              {brand} · {system} {loc ? `· ตำแหน่ง: ${loc}` : ""}
                            </p>
                          )}
                        </div>
                      </div>
                      <div className="sm:text-right shrink-0 space-y-1">
                        <div className="text-xs text-slate-600 font-sans tabular-nums whitespace-pre-line">
                          {rawSizeSummary && rawSizeSummary !== "-"
                            ? rawSizeSummary
                            : sizeRows.length > 0
                            ? sizeRows
                                .map(
                                  (r) =>
                                    `${r.widthMm ?? r.w ?? "-"}×${r.heightMm ?? r.h ?? "-"} มม. (${r.sets ?? r.qty ?? 1} ชุด)`
                                )
                                .join(" | ")
                            : "-"}
                        </div>
                        {canOffice && displayLineTotal > 0 && (
                          <div className="inline-flex flex-col sm:items-end">
                            <span className="text-sm font-bold text-blue-700 font-sans tabular-nums">
                              ฿{formatMoney(displayLineTotal)}
                            </span>
                            {totalSets > 1 && itemUnitSellingPrice > 0 && (
                              <span className="text-[11px] text-slate-500 font-sans tabular-nums">
                                (฿{formatMoney(itemUnitSellingPrice)} / ชุด)
                              </span>
                            )}
                          </div>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          {canOffice && project.documents.length > 0 && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 space-y-3">
              <h2 className="text-sm font-bold text-slate-900">เอกสารที่เชื่อมโยงกับโปรเจกต์นี้</h2>
              <div className="flex flex-wrap gap-2">
                {project.documents.map((doc) => (
                  <Link
                    key={doc.id}
                    href={`/erp/sales/${doc.id}`}
                    className="inline-flex items-center gap-2 px-3 py-2 rounded-xl border border-slate-200 hover:border-blue-400 bg-slate-50 text-xs font-semibold text-slate-800"
                  >
                    <FileText className="w-3.5 h-3.5 text-blue-600" />
                    <span className="font-sans tabular-nums">
                      {doc.docNumber} ·{" "}
                      {isNonFinancialDocType(doc.docType)
                        ? (DOC_TYPE_META[doc.docType]?.th ?? doc.docType)
                        : `฿${formatMoney(doc.grandTotal)}`}
                    </span>
                  </Link>
                ))}
              </div>
            </div>
          )}
        </div>

        {/* Right Col: Pricing Workbench (OWNER & OFFICE only) */}
        {canOffice && (
        <div className="bg-white rounded-2xl border border-blue-200 p-5 shadow-sm space-y-4 h-fit">
          <h2 className="text-base font-bold text-slate-900 flex items-center gap-2">
            <Sparkles className="w-4 h-4 text-blue-600" />
            คำนวณต้นทุน & ตั้งราคาขาย
          </h2>

          <div className="space-y-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ต้นทุนอลูมิเนียม (บาท)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={project.materialCost}
                onChange={(e) =>
                  setProject({ ...project, materialCost: Math.max(0, Number(e.target.value) || 0) })
                }
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ต้นทุนกระจก (บาท)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={project.glassCost}
                onChange={(e) =>
                  setProject({ ...project, glassCost: Math.max(0, Number(e.target.value) || 0) })
                }
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ต้นทุนอุปกรณ์ฮาร์ดแวร์ (บาท)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={project.hardwareCost}
                onChange={(e) =>
                  setProject({ ...project, hardwareCost: Math.max(0, Number(e.target.value) || 0) })
                }
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
              />
            </div>

            <div className="p-3 rounded-xl bg-slate-50 flex justify-between text-xs font-bold text-slate-700">
              <span>รวมต้นทุนวัสดุ (อลูมิเนียม+กระจก+อุปกรณ์)</span>
              <span className="font-sans tabular-nums">฿{formatMoney(baseMaterialTotal)}</span>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">บวกกำไร (%)</label>
                <input
                  type="number"
                  min="0"
                  step="1"
                  value={project.profitPercent}
                  onChange={(e) =>
                    setProject({ ...project, profitPercent: Math.max(0, Number(e.target.value) || 0) })
                  }
                  className="w-full px-3 py-2 rounded-xl border border-blue-300 bg-blue-50/40 text-sm text-right font-sans tabular-nums font-bold"
                />
              </div>
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">ค่าแรงติดตั้ง (บาท)</label>
                <input
                  type="number"
                  min="0"
                  step="100"
                  value={project.laborCost}
                  onChange={(e) =>
                    setProject({ ...project, laborCost: Math.max(0, Number(e.target.value) || 0) })
                  }
                  className="w-full px-3 py-2 rounded-xl border border-blue-300 bg-blue-50/40 text-sm text-right font-sans tabular-nums font-bold"
                />
              </div>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ฐานคิดกำไร (ตรงกับแอป Tab 4)</label>
              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => setProfitBaseMode("materialOnly")}
                  className={`py-2 px-3 rounded-xl text-xs font-semibold border transition-colors ${
                    profitBaseMode === "materialOnly"
                      ? "bg-blue-50 border-blue-600 text-blue-800"
                      : "border-slate-200 text-slate-600 hover:bg-slate-50"
                  }`}
                >
                  ค่าของอย่างเดียว
                </button>
                <button
                  type="button"
                  onClick={() => setProfitBaseMode("materialPlusLabor")}
                  className={`py-2 px-3 rounded-xl text-xs font-semibold border transition-colors ${
                    profitBaseMode === "materialPlusLabor"
                      ? "bg-blue-50 border-blue-600 text-blue-800"
                      : "border-slate-200 text-slate-600 hover:bg-slate-50"
                  }`}
                >
                  ค่าของ + ค่าแรง
                </button>
              </div>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">
                กำหนดราคาขายก่อน VAT เอง (เว้นว่าง = คำนวณอัตโนมัติ)
              </label>
              <input
                type="number"
                min="0"
                step="0.01"
                placeholder={`อัตโนมัติ: ${formatMoney(autoSellingSubtotal)}`}
                value={overrideSelling}
                onChange={(e) => {
                  const raw = e.target.value;
                  if (raw === "") {
                    setOverrideSelling("");
                  } else {
                    const num = Number(raw);
                    setOverrideSelling(Number.isFinite(num) && num < 0 ? "0" : raw);
                  }
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-sans tabular-nums"
              />
            </div>

            <label className="flex items-center gap-2 text-sm font-medium text-slate-700 cursor-pointer">
              <input
                type="checkbox"
                checked={project.vatEnabled}
                onChange={(e) => setProject({ ...project, vatEnabled: e.target.checked })}
                className="rounded border-slate-300"
              />
              คิดภาษีมูลค่าเพิ่ม VAT 7% (Exclude VAT)
            </label>

            <div
              className={`rounded-xl border p-3 transition-colors space-y-2 ${
                whtEnabled
                  ? "border-amber-300 bg-amber-50/60"
                  : "border-slate-200 bg-slate-50/60"
              }`}
            >
              <label className="flex items-start gap-2.5 text-sm font-semibold text-slate-800 cursor-pointer">
                <input
                  type="checkbox"
                  checked={whtEnabled}
                  onChange={(e) => setWhtEnabled(e.target.checked)}
                  className="mt-0.5 rounded border-slate-300"
                />
                <span className="leading-snug">
                  หัก ณ ที่จ่าย {clampedWhtRate}% (สำหรับลูกค้านิติบุคคล / บริษัท)
                  <span className="block text-[11px] font-normal text-slate-500 mt-0.5 leading-relaxed">
                    บุคคลธรรมดาไม่ต้องติ๊ก · บริษัท/หจก. ติ๊กเพื่อให้แสดงยอดหัก 3% และยอดโอนสุทธิในใบเสนอราคา
                  </span>
                </span>
              </label>
              {whtEnabled && (
                <div className="pl-6 pt-1.5 border-t border-amber-200/70 flex items-center justify-between gap-2">
                  <span className="text-[11px] font-semibold text-amber-900">อัตราหัก ณ ที่จ่าย</span>
                  <select
                    value={whtRate}
                    onChange={(e) => setWhtRate(Number(e.target.value))}
                    className="px-2.5 py-1 rounded-lg border border-amber-300 bg-white text-xs font-semibold text-amber-950 font-sans tabular-nums"
                  >
                    <option value={1}>1% (ขนส่ง)</option>
                    <option value={2}>2% (โฆษณา)</option>
                    <option value={3}>3% (ค่าบริการ/รับเหมา)</option>
                    <option value={5}>5% (ค่าเช่า)</option>
                  </select>
                </div>
              )}
            </div>
          </div>

          <div className="rounded-xl bg-slate-900 text-white p-4 space-y-1.5 text-sm">
            <div className="flex justify-between text-slate-300 text-xs">
              <span>
                กำไรเบื้องต้น ({project.profitPercent}% ·{" "}
                {profitBaseMode === "materialPlusLabor" ? "ค่าของ+ค่าแรง" : "ค่าของอย่างเดียว"})
              </span>
              <span className="font-sans tabular-nums">+฿{formatMoney(profitBaht)}</span>
            </div>
            <div className="flex justify-between text-slate-300 text-xs">
              <span>ราคาขายก่อน VAT</span>
              <span className="font-sans tabular-nums">฿{formatMoney(effectiveSelling)}</span>
            </div>
            <div className="flex justify-between text-slate-300 text-xs">
              <span>VAT 7%</span>
              <span className="font-sans tabular-nums">฿{formatMoney(vatAmount)}</span>
            </div>
            <div className="pt-2 border-t border-slate-700 flex justify-between font-bold text-base">
              <span>ยอดเสนอราคาสุทธิ</span>
              <span className="text-emerald-400 font-sans tabular-nums">฿{formatMoney(computedGrandTotal)}</span>
            </div>
            {whtEnabled && (
              <div className="pt-2 border-t border-slate-700/80 space-y-1">
                <div className="flex justify-between text-amber-300 text-xs font-semibold">
                  <span>หัก ณ ที่จ่าย ({clampedWhtRate}%)</span>
                  <span className="font-sans tabular-nums">-฿{formatMoney(whtAmount)}</span>
                </div>
                <div className="flex justify-between font-bold text-sm text-sky-300">
                  <span>ยอดรับโอนสุทธิ</span>
                  <span className="font-sans tabular-nums">฿{formatMoney(netTransferTotal)}</span>
                </div>
              </div>
            )}
          </div>

          <div className="pt-2 space-y-2">
            <label className="block text-xs font-semibold text-slate-600">รูปแบบรายการเมื่อแปลงเป็นใบเสนอราคา</label>
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setQtMode("ITEMIZED")}
                className={`py-2 px-3 rounded-xl text-xs font-semibold border ${
                  qtMode === "ITEMIZED"
                    ? "bg-blue-50 border-blue-600 text-blue-800"
                    : "border-slate-200 text-slate-600"
                }`}
              >
                แยกตามช่องเปิด
              </button>
              <button
                type="button"
                onClick={() => setQtMode("LUMP_SUM")}
                className={`py-2 px-3 rounded-xl text-xs font-semibold border ${
                  qtMode === "LUMP_SUM"
                    ? "bg-blue-50 border-blue-600 text-blue-800"
                    : "border-slate-200 text-slate-600"
                }`}
              >
                ราคาเหมารวม 1 รายการ
              </button>
            </div>
          </div>
        </div>
        )}
      </div>

      {showIssueStock && (
        <ProjectIssueStockModal
          initialProjectId={project.id}
          onClose={() => setShowIssueStock(false)}
          onSuccess={(msg) => {
            setShowIssueStock(false);
            setToast(msg);
            setTimeout(() => setToast(""), 4000);
            void load();
          }}
        />
      )}
    </div>
  );
}
