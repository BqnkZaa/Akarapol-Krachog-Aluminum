"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import {
  Hammer,
  Plus,
  Search,
  ArrowUpRight,
  RotateCcw,
  Wrench,
  CheckCircle2,
  AlertTriangle,
  Download,
  Edit3,
  Trash2,
  ImagePlus,
  X,
  User,
  FolderKanban,
  MapPin,
  Boxes,
  Clock,
} from "lucide-react";
import { formatThaiDate } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";

interface OpenCheckoutSummary {
  id: string;
  checkoutNo: string;
  borrowerName: string;
  projectName: string;
  remainingQty: number;
  checkoutDate: string;
}

interface ToolItemDto {
  id: string;
  toolCode: string;
  name: string;
  category: string;
  brandModel: string;
  unit: string;
  totalQty: number;
  checkedOutQty: number;
  maintenanceQty: number;
  availableQty: number;
  location: string;
  imageUrl: string;
  note: string;
  openCheckouts: OpenCheckoutSummary[];
}

interface ToolCheckoutDto {
  id: string;
  checkoutNo: string;
  toolId: string;
  status: "OPEN" | "RETURNED";
  qtyOut: number;
  qtyReturned: number;
  remainingQty: number;
  damagedQty: number;
  borrowerId: string | null;
  borrowerName: string;
  projectId: string | null;
  projectName: string;
  checkoutDate: string;
  dueDate: string;
  returnedDate: string;
  returnCondition: "GOOD" | "DAMAGED" | "LOST";
  checkedOutBy: string;
  returnedBy: string;
  note: string;
  returnNote: string;
  tool?: {
    id: string;
    toolCode: string;
    name: string;
    category: string;
    unit: string;
    imageUrl: string;
  };
}

interface EmployeeOption {
  id: string;
  empCode: string;
  fullName: string;
  nickname: string;
  position: string;
}

interface ProjectOption {
  id: string;
  name: string;
  customerName: string;
}

interface ToolSummary {
  totalTools: number;
  totalUnits: number;
  availableUnits: number;
  checkedOutUnits: number;
  maintenanceUnits: number;
  openCheckoutCount: number;
}

const DEFAULT_CATEGORIES = [
  "เครื่องมือไฟฟ้า",
  "เครื่องมือไร้สาย/แบตเตอรี่",
  "เครื่องมือตัด/เจาะ",
  "เครื่องมือวัด/ระดับ",
  "เครื่องมือมือ (Hand Tools)",
  "บันได/นั่งร้าน/เซฟตี้",
  "อื่นๆ",
];

async function compressToolImageFile(file: File): Promise<string> {
  if (!file.type.startsWith("image/")) {
    throw new Error("กรุณาเลือกไฟล์รูปภาพ (JPG, PNG หรือ WebP)");
  }
  const objectUrl = URL.createObjectURL(file);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new window.Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error("ไม่สามารถอ่านไฟล์รูปภาพนี้ได้"));
      el.src = objectUrl;
    });
    const maxSide = 420;
    const srcW = Math.max(1, img.naturalWidth || img.width || 1);
    const srcH = Math.max(1, img.naturalHeight || img.height || 1);
    const scale = Math.min(1, maxSide / Math.max(srcW, srcH));
    const dstW = Math.max(1, Math.round(srcW * scale));
    const dstH = Math.max(1, Math.round(srcH * scale));

    const canvas = document.createElement("canvas");
    canvas.width = dstW;
    canvas.height = dstH;
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("เบราว์เซอร์ไม่รองรับการย่อรูปภาพ");
    ctx.fillStyle = "#FFFFFF";
    ctx.fillRect(0, 0, dstW, dstH);
    ctx.drawImage(img, 0, 0, dstW, dstH);
    const dataUrl = canvas.toDataURL("image/jpeg", 0.82);
    if (!dataUrl.startsWith("data:image/jpeg;base64,") || dataUrl.length > 480_000) {
      throw new Error("ไฟล์รูปมีขนาดใหญ่เกินไป กรุณาเลือกรูปอื่น");
    }
    return dataUrl;
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

function fmtQty(v: number): string {
  if (!Number.isFinite(v)) return "0";
  if (Math.abs(v - Math.round(v)) < 1e-6) return Math.round(v).toLocaleString("en-US");
  return v.toFixed(2).replace(/\.?0+$/, "");
}

export default function ErpToolsPage() {
  const [tab, setTab] = useState<"TOOLS" | "ACTIVE" | "HISTORY">("TOOLS");
  const [items, setItems] = useState<ToolItemDto[]>([]);
  const [checkouts, setCheckouts] = useState<ToolCheckoutDto[]>([]);
  const [employees, setEmployees] = useState<EmployeeOption[]>([]);
  const [projects, setProjects] = useState<ProjectOption[]>([]);
  const [categories, setCategories] = useState<string[]>(DEFAULT_CATEGORIES);
  const [summary, setSummary] = useState<ToolSummary>({
    totalTools: 0,
    totalUnits: 0,
    availableUnits: 0,
    checkedOutUnits: 0,
    maintenanceUnits: 0,
    openCheckoutCount: 0,
  });
  const [canEditMaster, setCanEditMaster] = useState(false);
  const [loading, setLoading] = useState(true);

  const [search, setSearch] = useState("");
  const [catFilter, setCatFilter] = useState("ALL");
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");

  // Create / Edit Tool Master Modal
  const [toolModal, setToolModal] = useState<{
    mode: "CREATE" | "EDIT";
    item?: ToolItemDto;
  } | null>(null);
  const [fCode, setFCode] = useState("");
  const [fName, setFName] = useState("");
  const [fCategory, setFCategory] = useState("เครื่องมือไฟฟ้า");
  const [fBrandModel, setFBrandModel] = useState("");
  const [fUnit, setFUnit] = useState("เครื่อง");
  const [fTotalQty, setFTotalQty] = useState(1);
  const [fMaintQty, setFMaintQty] = useState(0);
  const [fLocation, setFLocation] = useState("");
  const [fImageUrl, setFImageUrl] = useState("");
  const [fNote, setFNote] = useState("");
  const [fBusy, setFBusy] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  // Checkout Modal
  const [checkoutModal, setCheckoutModal] = useState<ToolItemDto | null>(null);
  const [cBorrowerId, setCBorrowerId] = useState("");
  const [cBorrowerName, setCBorrowerName] = useState("");
  const [cProjectId, setCProjectId] = useState("");
  const [cProjectName, setCProjectName] = useState("");
  const [cQty, setCQty] = useState(1);
  const [cDate, setCDate] = useState(todayBangkokIso);
  const [cDueDate, setCDueDate] = useState("");
  const [cNote, setCNote] = useState("");
  const [cBusy, setCBusy] = useState(false);

  // Return Modal
  const [returnModal, setReturnModal] = useState<ToolCheckoutDto | null>(null);
  const [rQty, setRQty] = useState(1);
  const [rCondition, setRCondition] = useState<"GOOD" | "DAMAGED" | "LOST">("GOOD");
  const [rDate, setRDate] = useState(todayBangkokIso);
  const [rNote, setRNote] = useState("");
  const [rBusy, setRBusy] = useState(false);

  function notify(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 4000);
  }

  async function loadAll() {
    try {
      const res = await fetch("/api/erp/tools");
      if (res.ok) {
        const d = await res.json();
        setItems(d.items || []);
        setCheckouts(d.checkouts || []);
        setEmployees(d.employees || []);
        setProjects(d.projects || []);
        if (Array.isArray(d.categories) && d.categories.length > 0) {
          setCategories(d.categories);
        }
        if (d.summary) setSummary(d.summary);
        setCanEditMaster(Boolean(d.canEditMaster));
        setError("");
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "โหลดข้อมูลสต๊อกเครื่องมือไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadAll();
  }, []);

  const filteredTools = useMemo(() => {
    const q = search.trim().toLowerCase();
    return items.filter((t) => {
      if (catFilter !== "ALL" && t.category !== catFilter) return false;
      if (q) {
        const borrowerText = t.openCheckouts
          .map((c) => `${c.borrowerName} ${c.projectName}`)
          .join(" ");
        const hay = `${t.toolCode} ${t.name} ${t.brandModel} ${t.category} ${t.location} ${t.note} ${borrowerText}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [items, catFilter, search]);

  const activeCheckouts = useMemo(() => {
    const q = search.trim().toLowerCase();
    return checkouts.filter((c) => {
      if (c.status !== "OPEN" || c.remainingQty <= 0) return false;
      if (!q) return true;
      const hay = `${c.checkoutNo} ${c.borrowerName} ${c.projectName} ${c.tool?.toolCode ?? ""} ${c.tool?.name ?? ""} ${c.note}`.toLowerCase();
      return hay.includes(q);
    });
  }, [checkouts, search]);

  const historyCheckouts = useMemo(() => {
    const q = search.trim().toLowerCase();
    return checkouts.filter((c) => {
      if (!q) return true;
      const hay = `${c.checkoutNo} ${c.borrowerName} ${c.projectName} ${c.tool?.toolCode ?? ""} ${c.tool?.name ?? ""} ${c.note} ${c.returnNote}`.toLowerCase();
      return hay.includes(q);
    });
  }, [checkouts, search]);

  function openCreateTool() {
    setFCode("");
    setFName("");
    setFCategory("เครื่องมือไฟฟ้า");
    setFBrandModel("");
    setFUnit("เครื่อง");
    setFTotalQty(1);
    setFMaintQty(0);
    setFLocation("");
    setFImageUrl("");
    setFNote("");
    setToolModal({ mode: "CREATE" });
  }

  function openEditTool(t: ToolItemDto) {
    setFCode(t.toolCode);
    setFName(t.name);
    setFCategory(t.category || "เครื่องมือไฟฟ้า");
    setFBrandModel(t.brandModel || "");
    setFUnit(t.unit || "เครื่อง");
    setFTotalQty(t.totalQty);
    setFMaintQty(t.maintenanceQty);
    setFLocation(t.location || "");
    setFImageUrl(t.imageUrl || "");
    setFNote(t.note || "");
    setToolModal({ mode: "EDIT", item: t });
  }

  function openCheckout(t: ToolItemDto) {
    setCBorrowerId("");
    setCBorrowerName("");
    setCProjectId("");
    setCProjectName("");
    setCQty(1);
    setCDate(todayBangkokIso());
    setCDueDate("");
    setCNote("");
    setCheckoutModal(t);
  }

  function openReturn(c: ToolCheckoutDto) {
    setRQty(c.remainingQty > 0 ? c.remainingQty : c.qtyOut);
    setRCondition("GOOD");
    setRDate(todayBangkokIso());
    setRNote("");
    setReturnModal(c);
  }

  async function handleSaveTool() {
    if (!fName.trim()) {
      alert("กรุณาระบุชื่อเครื่องมือ");
      return;
    }
    setFBusy(true);
    try {
      const url =
        toolModal?.mode === "EDIT" && toolModal.item
          ? `/api/erp/tools/${toolModal.item.id}`
          : "/api/erp/tools";
      const method = toolModal?.mode === "EDIT" ? "PUT" : "POST";
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          toolCode: fCode.trim(),
          name: fName.trim(),
          category: fCategory.trim() || "เครื่องมือไฟฟ้า",
          brandModel: fBrandModel.trim(),
          unit: fUnit.trim() || "เครื่อง",
          totalQty: Number(fTotalQty) || 0,
          maintenanceQty: Number(fMaintQty) || 0,
          location: fLocation.trim(),
          imageUrl: fImageUrl,
          note: fNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกข้อมูลเครื่องมือไม่สำเร็จ");
        return;
      }
      setToolModal(null);
      await loadAll();
      notify(
        toolModal?.mode === "EDIT"
          ? "อัปเดตรายละเอียดเครื่องมือเรียบร้อยแล้ว"
          : "เพิ่มเครื่องมือใหม่เข้าคลังเรียบร้อยแล้ว"
      );
    } finally {
      setFBusy(false);
    }
  }

  async function handleDeleteTool(t: ToolItemDto) {
    if (
      !window.confirm(
        `ยืนยันลบรายการเครื่องมือ "${t.toolCode} · ${t.name}" ออกจากระบบ?`
      )
    ) {
      return;
    }
    const res = await fetch(`/api/erp/tools/${t.id}`, { method: "DELETE" });
    if (res.ok) {
      await loadAll();
      notify(`ลบเครื่องมือ ${t.name} เรียบร้อยแล้ว`);
    } else {
      const d = await res.json().catch(() => ({}));
      alert(d.error || "ลบรายการเครื่องมือไม่สำเร็จ");
    }
  }

  async function handleRepairComplete(t: ToolItemDto) {
    const res = await fetch(`/api/erp/tools/${t.id}`, {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "REPAIR_COMPLETE" }),
    });
    if (res.ok) {
      await loadAll();
      notify(`ย้าย "${t.name}" กลับเป็นสถานะพร้อมเบิกใช้งานเรียบร้อยแล้ว`);
    }
  }

  async function handleConfirmCheckout() {
    if (!checkoutModal) return;
    if (!cBorrowerName.trim()) {
      alert("กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ");
      return;
    }
    if (!(Number(cQty) > 0)) {
      alert("กรุณาระบุจำนวนที่ต้องการเบิกมากกว่า 0");
      return;
    }
    setCBusy(true);
    try {
      const res = await fetch("/api/erp/tools/checkouts", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "CHECKOUT",
          toolId: checkoutModal.id,
          qtyOut: Number(cQty),
          borrowerId: cBorrowerId || null,
          borrowerName: cBorrowerName.trim(),
          projectId: cProjectId || null,
          projectName: cProjectName.trim(),
          checkoutDate: cDate,
          dueDate: cDueDate,
          note: cNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกการเบิกเครื่องมือไม่สำเร็จ");
        return;
      }
      setCheckoutModal(null);
      await loadAll();
      notify(`บันทึกเบิก "${checkoutModal.name}" ให้ ${cBorrowerName.trim()} เรียบร้อยแล้ว`);
    } finally {
      setCBusy(false);
    }
  }

  async function handleConfirmReturn() {
    if (!returnModal) return;
    if (!(Number(rQty) > 0)) {
      alert("กรุณาระบุจำนวนที่คืนมากกว่า 0");
      return;
    }
    setRBusy(true);
    try {
      const res = await fetch("/api/erp/tools/checkouts", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "RETURN",
          checkoutId: returnModal.id,
          returnQty: Number(rQty),
          returnCondition: rCondition,
          returnedDate: rDate,
          returnNote: rNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกรับคืนเครื่องมือไม่สำเร็จ");
        return;
      }
      setReturnModal(null);
      await loadAll();
      notify("บันทึกรับคืนเครื่องมือเรียบร้อยแล้ว");
    } finally {
      setRBusy(false);
    }
  }

  return (
    <div className="p-4 sm:p-6 lg:p-8 max-w-7xl mx-auto space-y-6">
      {/* Header */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2.5">
            <div className="w-10 h-10 rounded-xl bg-indigo-600 text-white flex items-center justify-center shadow-sm">
              <Hammer className="w-5 h-5" />
            </div>
            <div>
              <h1 className="text-xl sm:text-2xl font-bold text-slate-900">
                คลังสต๊อกเครื่องมือช่าง & การเบิก-คืนเครื่องมือใช้
              </h1>
              <p className="text-xs sm:text-sm text-slate-500">
                ลงทะเบียนเครื่องมือประจำร้าน ตรวจเช็คยอดพร้อมเบิก ดูว่าเครื่องมืออยู่ที่ช่างคนไหน/หน้างานใด และบันทึกเบิก-รับคืน (ซิงค์กับแอปอัตโนมัติ)
              </p>
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Link
            href="/erp/inventory"
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl border border-slate-200 bg-white text-slate-700 text-xs sm:text-sm font-medium hover:bg-slate-50"
          >
            <Boxes className="w-4 h-4 text-emerald-600" />
            <span>สต็อกวัสดุ/อุปกรณ์</span>
          </Link>
          <a
            href={`/api/erp/tools/export?mode=${tab === "TOOLS" ? "tools" : "checkouts"}`}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl border border-slate-200 bg-white text-slate-700 text-xs sm:text-sm font-medium hover:bg-slate-50"
          >
            <Download className="w-4 h-4" />
            <span>ส่งออก CSV</span>
          </a>
          {canEditMaster && (
            <button
              type="button"
              onClick={openCreateTool}
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-indigo-600 text-white text-xs sm:text-sm font-semibold hover:bg-indigo-700 shadow-sm cursor-pointer"
            >
              <Plus className="w-4 h-4" />
              <span>เพิ่มเครื่องมือใหม่</span>
            </button>
          )}
        </div>
      </div>

      {toast && (
        <div className="bg-emerald-50 border border-emerald-200 text-emerald-800 px-4 py-3 rounded-xl text-sm font-medium flex items-center gap-2">
          <CheckCircle2 className="w-4 h-4 shrink-0 text-emerald-600" />
          <span>{toast}</span>
        </div>
      )}

      {error && (
        <div className="bg-rose-50 border border-rose-200 text-rose-800 px-4 py-3 rounded-xl text-sm font-medium">
          {error}
        </div>
      )}

      {/* 4 Summary Cards */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4">
        <div className="bg-white border border-slate-200 rounded-2xl p-4">
          <p className="text-xs font-medium text-slate-500">รายการเครื่องมือหลัก</p>
          <p className="text-2xl font-bold text-slate-900 mt-1 tabular-nums">
            {summary.totalTools}{" "}
            <span className="text-xs font-normal text-slate-500">
              รายการ (รวม {fmtQty(summary.totalUnits)} ชิ้น)
            </span>
          </p>
        </div>
        <div className="bg-white border border-emerald-200 rounded-2xl p-4">
          <p className="text-xs font-medium text-emerald-700">พร้อมเบิกใช้งาน</p>
          <p className="text-2xl font-bold text-emerald-700 mt-1 tabular-nums">
            {fmtQty(summary.availableUnits)}{" "}
            <span className="text-xs font-normal text-emerald-600">ชิ้น/เครื่อง</span>
          </p>
        </div>
        <div className="bg-white border border-blue-200 rounded-2xl p-4">
          <p className="text-xs font-medium text-blue-700">กำลังเบิกใช้งาน (ค้างคืน)</p>
          <p className="text-2xl font-bold text-blue-700 mt-1 tabular-nums">
            {fmtQty(summary.checkedOutUnits)}{" "}
            <span className="text-xs font-normal text-blue-600">
              ({summary.openCheckoutCount} ใบเบิก)
            </span>
          </p>
        </div>
        <div className="bg-white border border-amber-200 rounded-2xl p-4">
          <p className="text-xs font-medium text-amber-700">ชำรุด / ส่งซ่อม</p>
          <p className="text-2xl font-bold text-amber-700 mt-1 tabular-nums">
            {fmtQty(summary.maintenanceUnits)}{" "}
            <span className="text-xs font-normal text-amber-600">ชิ้น/เครื่อง</span>
          </p>
        </div>
      </div>

      {/* Tabs + Search */}
      <div className="bg-white border border-slate-200 rounded-2xl p-4 space-y-4">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="inline-flex rounded-xl bg-slate-100 p-1 gap-1">
            <button
              type="button"
              onClick={() => setTab("TOOLS")}
              className={`px-3.5 py-1.5 rounded-lg text-xs sm:text-sm font-semibold transition-colors cursor-pointer ${
                tab === "TOOLS"
                  ? "bg-white text-slate-900 shadow-xs"
                  : "text-slate-600 hover:text-slate-900"
              }`}
            >
              เครื่องมือทั้งหมด ({items.length})
            </button>
            <button
              type="button"
              onClick={() => setTab("ACTIVE")}
              className={`px-3.5 py-1.5 rounded-lg text-xs sm:text-sm font-semibold transition-colors cursor-pointer ${
                tab === "ACTIVE"
                  ? "bg-white text-blue-700 shadow-xs"
                  : "text-slate-600 hover:text-slate-900"
              }`}
            >
              กำลังเบิกใช้ ({summary.openCheckoutCount})
            </button>
            <button
              type="button"
              onClick={() => setTab("HISTORY")}
              className={`px-3.5 py-1.5 rounded-lg text-xs sm:text-sm font-semibold transition-colors cursor-pointer ${
                tab === "HISTORY"
                  ? "bg-white text-slate-900 shadow-xs"
                  : "text-slate-600 hover:text-slate-900"
              }`}
            >
              ประวัติเบิก-คืน ({checkouts.length})
            </button>
          </div>

          <div className="relative w-full sm:w-80">
            <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="ค้นหาชื่อเครื่องมือ, รหัส, ชื่อช่าง, หน้างาน..."
              className="w-full pl-9 pr-3 py-2 rounded-xl border border-slate-200 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
            />
          </div>
        </div>

        {tab === "TOOLS" && (
          <div className="flex flex-wrap gap-1.5">
            <button
              type="button"
              onClick={() => setCatFilter("ALL")}
              className={`px-3 py-1 rounded-full text-xs font-medium border cursor-pointer ${
                catFilter === "ALL"
                  ? "bg-slate-900 text-white border-slate-900"
                  : "bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100"
              }`}
            >
              ทุกหมวดหมู่
            </button>
            {categories.map((cat) => (
              <button
                key={cat}
                type="button"
                onClick={() => setCatFilter(cat)}
                className={`px-3 py-1 rounded-full text-xs font-medium border cursor-pointer ${
                  catFilter === cat
                    ? "bg-indigo-600 text-white border-indigo-600"
                    : "bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100"
                }`}
              >
                {cat}
              </button>
            ))}
          </div>
        )}
      </div>

      {/* Tab 1: Tool List */}
      {tab === "TOOLS" && (
        <div className="space-y-3">
          {loading ? (
            <div className="bg-white border border-slate-200 rounded-2xl p-12 text-center text-sm text-slate-500">
              กำลังโหลดข้อมูลสต๊อกเครื่องมือ...
            </div>
          ) : filteredTools.length === 0 ? (
            <div className="bg-white border border-dashed border-slate-300 rounded-2xl p-12 text-center space-y-3">
              <div className="w-12 h-12 rounded-2xl bg-indigo-50 text-indigo-600 flex items-center justify-center mx-auto">
                <Hammer className="w-6 h-6" />
              </div>
              <h3 className="text-base font-bold text-slate-900">
                {items.length === 0
                  ? "ยังไม่มีรายการเครื่องมือในระบบ — เริ่มเพิ่มเครื่องมือประจำร้านได้เลย"
                  : "ไม่พบเครื่องมือที่ตรงกับคำค้นหา"}
              </h3>
              <p className="text-sm text-slate-500 max-w-md mx-auto">
                {items.length === 0
                  ? "กดปุ่ม “เพิ่มเครื่องมือใหม่” เพื่อลงรายละเอียดเครื่องมือของทางร้าน (เช่น สว่าน, หินเจียร, แท่นตัด, ระดับน้ำเลเซอร์, ปืนยิงซิลิโคน) พร้อมจำนวนและจุดเก็บ จากนั้นช่างสามารถกดเบิกไปใช้และกดรับคืนได้ทันที"
                  : "ลองเปลี่ยนคำค้นหาหรือเลือกหมวดหมู่ “ทุกหมวดหมู่”"}
              </p>
              {canEditMaster && items.length === 0 && (
                <button
                  type="button"
                  onClick={openCreateTool}
                  className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl bg-indigo-600 text-white text-sm font-semibold hover:bg-indigo-700 cursor-pointer"
                >
                  <Plus className="w-4 h-4" />
                  <span>เพิ่มเครื่องมือชิ้นแรก</span>
                </button>
              )}
            </div>
          ) : (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {filteredTools.map((t) => (
                <div
                  key={t.id}
                  className="bg-white border border-slate-200 rounded-2xl p-4 flex flex-col justify-between gap-3 shadow-2xs hover:border-slate-300 transition-colors"
                >
                  <div className="flex items-start gap-3.5">
                    <div className="w-16 h-16 rounded-xl border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                      {t.imageUrl ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img
                          src={t.imageUrl}
                          alt={t.name}
                          className="w-full h-full object-cover"
                        />
                      ) : (
                        <Wrench className="w-6 h-6 text-slate-400" />
                      )}
                    </div>

                    <div className="flex-1 min-w-0">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <span className="px-2 py-0.5 rounded-md bg-indigo-50 text-indigo-700 text-[11px] font-bold font-mono">
                          {t.toolCode}
                        </span>
                        <span className="px-2 py-0.5 rounded-md bg-slate-100 text-slate-700 text-[11px] font-medium">
                          {t.category}
                        </span>
                        {t.location && (
                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-amber-50 text-amber-800 text-[11px]">
                            <MapPin className="w-3 h-3" />
                            {t.location}
                          </span>
                        )}
                      </div>
                      <h3 className="text-base font-bold text-slate-900 mt-1 leading-snug">
                        {t.name}
                      </h3>
                      {(t.brandModel || t.note) && (
                        <p className="text-xs text-slate-500 mt-0.5 line-clamp-2">
                          {[t.brandModel, t.note].filter(Boolean).join(" · ")}
                        </p>
                      )}
                    </div>

                    <div className="text-right shrink-0">
                      <p className="text-lg font-bold text-emerald-700 tabular-nums">
                        {fmtQty(t.availableQty)}{" "}
                        <span className="text-xs font-normal text-slate-500">
                          / {fmtQty(t.totalQty)} {t.unit}
                        </span>
                      </p>
                      <p className="text-[11px] text-slate-500">พร้อมเบิก</p>
                    </div>
                  </div>

                  {/* Active borrower badges */}
                  {t.openCheckouts.length > 0 && (
                    <div className="bg-blue-50/70 border border-blue-100 rounded-xl p-2.5 space-y-1.5">
                      <p className="text-[11px] font-semibold text-blue-800 flex items-center gap-1">
                        <Clock className="w-3.5 h-3.5" />
                        <span>กำลังเบิกใช้งาน ({fmtQty(t.checkedOutQty)} {t.unit}):</span>
                      </p>
                      {t.openCheckouts.map((oc) => {
                        const fullChk = checkouts.find((x) => x.id === oc.id);
                        return (
                          <div
                            key={oc.id}
                            className="flex items-center justify-between gap-2 text-xs bg-white rounded-lg px-2.5 py-1.5 border border-blue-100"
                          >
                            <span className="text-slate-700 truncate">
                              <strong className="text-slate-900">{oc.borrowerName}</strong>
                              {oc.projectName ? ` · ${oc.projectName}` : ""} ({fmtQty(oc.remainingQty)}{" "}
                              {t.unit})
                            </span>
                            {fullChk && (
                              <button
                                type="button"
                                onClick={() => openReturn(fullChk)}
                                className="px-2 py-0.5 rounded-md bg-emerald-600 text-white text-[11px] font-semibold hover:bg-emerald-700 shrink-0 cursor-pointer"
                              >
                                รับคืน
                              </button>
                            )}
                          </div>
                        );
                      })}
                    </div>
                  )}

                  {t.maintenanceQty > 0 && (
                    <div className="flex items-center justify-between bg-amber-50 border border-amber-200 rounded-xl px-3 py-2 text-xs text-amber-900">
                      <span className="inline-flex items-center gap-1.5 font-medium">
                        <AlertTriangle className="w-3.5 h-3.5 text-amber-600" />
                        ชำรุด / ส่งซ่อม {fmtQty(t.maintenanceQty)} {t.unit}
                      </span>
                      {canEditMaster && (
                        <button
                          type="button"
                          onClick={() => handleRepairComplete(t)}
                          className="px-2.5 py-1 rounded-lg bg-amber-600 text-white font-semibold hover:bg-amber-700 cursor-pointer"
                        >
                          ซ่อมเสร็จ (คืนพร้อมใช้)
                        </button>
                      )}
                    </div>
                  )}

                  {/* Card Actions */}
                  <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-slate-100">
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        disabled={t.availableQty <= 0}
                        onClick={() => openCheckout(t)}
                        className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-xl text-xs font-semibold cursor-pointer ${
                          t.availableQty > 0
                            ? "bg-indigo-600 text-white hover:bg-indigo-700"
                            : "bg-slate-100 text-slate-400 cursor-not-allowed"
                        }`}
                      >
                        <ArrowUpRight className="w-3.5 h-3.5" />
                        <span>เบิกเครื่องมือใช้</span>
                      </button>
                    </div>

                    {canEditMaster && (
                      <div className="flex items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => openEditTool(t)}
                          className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg border border-slate-200 text-xs font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
                        >
                          <Edit3 className="w-3.5 h-3.5" />
                          <span>แก้ไข</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => handleDeleteTool(t)}
                          className="inline-flex items-center gap-1 px-2 py-1.5 rounded-lg border border-rose-200 text-xs font-medium text-rose-600 hover:bg-rose-50 cursor-pointer"
                          title="ลบรายการ"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Tab 2: Active Checkouts */}
      {tab === "ACTIVE" && (
        <div className="bg-white border border-slate-200 rounded-2xl overflow-hidden">
          {activeCheckouts.length === 0 ? (
            <div className="p-12 text-center text-sm text-slate-500">
              ไม่มีเครื่องมือที่ค้างเบิกอยู่ในขณะนี้
            </div>
          ) : (
            <div className="divide-y divide-slate-100">
              {activeCheckouts.map((c) => (
                <div
                  key={c.id}
                  className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3 hover:bg-slate-50/70"
                >
                  <div className="space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="px-2 py-0.5 rounded bg-blue-50 text-blue-700 text-xs font-bold font-mono">
                        {c.checkoutNo}
                      </span>
                      <span className="text-sm font-bold text-slate-900">
                        {c.tool?.toolCode} · {c.tool?.name ?? "เครื่องมือ"}
                      </span>
                      <span className="px-2 py-0.5 rounded-full bg-amber-100 text-amber-800 text-xs font-semibold">
                        ค้างคืน {fmtQty(c.remainingQty)} {c.tool?.unit ?? "เครื่อง"}
                      </span>
                    </div>
                    <p className="text-xs text-slate-600">
                      ผู้เบิก: <strong className="text-slate-900">{c.borrowerName}</strong>
                      {c.projectName ? ` · หน้างาน: ${c.projectName}` : ""} · วันที่เบิก:{" "}
                      {formatThaiDate(c.checkoutDate)}
                      {c.dueDate ? ` · กำหนดคืน: ${formatThaiDate(c.dueDate)}` : ""}
                    </p>
                    {c.note && <p className="text-xs text-slate-500">หมายเหตุ: {c.note}</p>}
                  </div>

                  <button
                    type="button"
                    onClick={() => openReturn(c)}
                    className="inline-flex items-center justify-center gap-1.5 px-4 py-2 rounded-xl bg-emerald-600 text-white text-xs sm:text-sm font-semibold hover:bg-emerald-700 shrink-0 cursor-pointer"
                  >
                    <RotateCcw className="w-4 h-4" />
                    <span>รับคืนเครื่องมือ</span>
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Tab 3: History */}
      {tab === "HISTORY" && (
        <div className="bg-white border border-slate-200 rounded-2xl overflow-hidden">
          {historyCheckouts.length === 0 ? (
            <div className="p-12 text-center text-sm text-slate-500">
              ยังไม่มีประวัติการเบิก-คืนเครื่องมือ
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead className="bg-slate-50 border-b border-slate-200 text-xs text-slate-600">
                  <tr>
                    <th className="text-left px-4 py-3">เลขที่ / วันที่เบิก</th>
                    <th className="text-left px-4 py-3">เครื่องมือ</th>
                    <th className="text-left px-4 py-3">ผู้เบิก / หน้างาน</th>
                    <th className="text-right px-4 py-3">เบิก / คืน</th>
                    <th className="text-left px-4 py-3">สถานะ</th>
                    <th className="text-right px-4 py-3">จัดการ</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {historyCheckouts.map((c) => (
                    <tr key={c.id} className="hover:bg-slate-50/70">
                      <td className="px-4 py-3 whitespace-nowrap">
                        <p className="font-mono text-xs font-bold text-slate-900">
                          {c.checkoutNo}
                        </p>
                        <p className="text-xs text-slate-500">
                          {formatThaiDate(c.checkoutDate)}
                        </p>
                      </td>
                      <td className="px-4 py-3">
                        <p className="font-semibold text-slate-900">
                          {c.tool?.name ?? "-"}
                        </p>
                        <p className="text-xs text-slate-500 font-mono">
                          {c.tool?.toolCode ?? ""}
                        </p>
                      </td>
                      <td className="px-4 py-3">
                        <p className="font-medium text-slate-900">{c.borrowerName}</p>
                        {c.projectName && (
                          <p className="text-xs text-slate-500">{c.projectName}</p>
                        )}
                      </td>
                      <td className="px-4 py-3 text-right tabular-nums whitespace-nowrap">
                        <span className="font-semibold text-slate-900">
                          {fmtQty(c.qtyOut)}
                        </span>{" "}
                        / <span className="text-emerald-700">{fmtQty(c.qtyReturned)}</span>{" "}
                        <span className="text-xs text-slate-500">
                          {c.tool?.unit ?? ""}
                        </span>
                      </td>
                      <td className="px-4 py-3 whitespace-nowrap">
                        {c.status === "RETURNED" ? (
                          <span className="px-2.5 py-1 rounded-full bg-emerald-50 text-emerald-700 border border-emerald-200 text-xs font-semibold">
                            คืนครบแล้ว ({formatThaiDate(c.returnedDate)})
                          </span>
                        ) : (
                          <span className="px-2.5 py-1 rounded-full bg-blue-50 text-blue-700 border border-blue-200 text-xs font-semibold">
                            กำลังเบิกใช้ (ค้าง {fmtQty(c.remainingQty)})
                          </span>
                        )}
                      </td>
                      <td className="px-4 py-3 text-right whitespace-nowrap">
                        {c.status === "OPEN" && c.remainingQty > 0 && (
                          <button
                            type="button"
                            onClick={() => openReturn(c)}
                            className="px-3 py-1.5 rounded-lg bg-emerald-600 text-white text-xs font-semibold hover:bg-emerald-700 cursor-pointer"
                          >
                            รับคืน
                          </button>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {/* Create / Edit Tool Modal */}
      {toolModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-lg w-full max-h-[90vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <h2 className="text-lg font-bold text-slate-900">
                {toolModal.mode === "EDIT"
                  ? "แก้ไขรายละเอียดเครื่องมือ"
                  : "เพิ่มเครื่องมือใหม่เข้าคลัง"}
              </h2>
              <button
                type="button"
                onClick={() => setToolModal(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="space-y-3">
              {/* Photo upload */}
              <div className="flex items-center gap-4">
                <div className="w-20 h-20 rounded-xl border border-slate-200 bg-slate-50 overflow-hidden flex items-center justify-center shrink-0">
                  {fImageUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={fImageUrl} alt="Tool" className="w-full h-full object-cover" />
                  ) : (
                    <Wrench className="w-7 h-7 text-slate-400" />
                  )}
                </div>
                <div className="space-y-1.5">
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept="image/*"
                    className="hidden"
                    onChange={async (e) => {
                      const f = e.target.files?.[0];
                      e.target.value = "";
                      if (!f) return;
                      try {
                        const uri = await compressToolImageFile(f);
                        setFImageUrl(uri);
                      } catch (err) {
                        alert(err instanceof Error ? err.message : "อัปโหลดรูปไม่สำเร็จ");
                      }
                    }}
                  />
                  <div className="flex flex-wrap gap-2">
                    <button
                      type="button"
                      onClick={() => fileInputRef.current?.click()}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-slate-200 text-xs font-semibold text-slate-700 hover:bg-slate-50 cursor-pointer"
                    >
                      <ImagePlus className="w-4 h-4" />
                      <span>{fImageUrl ? "เปลี่ยนรูปเครื่องมือ" : "อัปโหลดรูปเครื่องมือ"}</span>
                    </button>
                    {fImageUrl && (
                      <button
                        type="button"
                        onClick={() => setFImageUrl("")}
                        className="px-2.5 py-1.5 rounded-lg border border-rose-200 text-xs font-medium text-rose-600 hover:bg-rose-50 cursor-pointer"
                      >
                        ลบรูป
                      </button>
                    )}
                  </div>
                  <p className="text-[11px] text-slate-500">
                    ซิงค์รูปถ่ายเครื่องมืออัตโนมัติทั้งบนคอมและแอปมือถือ
                  </p>
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    รหัสเครื่องมือ
                  </label>
                  <input
                    type="text"
                    value={fCode}
                    onChange={(e) => setFCode(e.target.value)}
                    placeholder="เว้นว่าง = สร้างอัตโนมัติ"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm font-mono"
                  />
                </div>
                <div className="sm:col-span-2">
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อเครื่องมือ *
                  </label>
                  <input
                    type="text"
                    value={fName}
                    onChange={(e) => setFName(e.target.value)}
                    placeholder="เช่น สว่านโรตารี่ไร้สาย, หินเจียร 4 นิ้ว, ระดับน้ำเลเซอร์"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  หมวดหมู่เครื่องมือ
                </label>
                <div className="flex flex-wrap gap-1.5 mb-2">
                  {DEFAULT_CATEGORIES.map((cat) => (
                    <button
                      key={cat}
                      type="button"
                      onClick={() => setFCategory(cat)}
                      className={`px-2.5 py-1 rounded-full text-xs font-medium border cursor-pointer ${
                        fCategory === cat
                          ? "bg-indigo-600 text-white border-indigo-600"
                          : "bg-slate-50 text-slate-600 border-slate-200"
                      }`}
                    >
                      {cat}
                    </button>
                  ))}
                </div>
                <input
                  type="text"
                  value={fCategory}
                  onChange={(e) => setFCategory(e.target.value)}
                  placeholder="หรือพิมพ์หมวดหมู่เอง..."
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ยี่ห้อ / รุ่น / หมายเลขเครื่อง
                  </label>
                  <input
                    type="text"
                    value={fBrandModel}
                    onChange={(e) => setFBrandModel(e.target.value)}
                    placeholder="เช่น Makita DHR242 / SN-01"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    จุดเก็บเครื่องมือ
                  </label>
                  <input
                    type="text"
                    value={fLocation}
                    onChange={(e) => setFLocation(e.target.value)}
                    placeholder="เช่น ตู้เครื่องมือ A / รถช่างคันที่ 1"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div className="grid grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    จำนวนทั้งหมด
                  </label>
                  <input
                    type="number"
                    min={0}
                    step="1"
                    value={fTotalQty}
                    onChange={(e) => setFTotalQty(Number(e.target.value))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    หน่วยนับ
                  </label>
                  <input
                    type="text"
                    value={fUnit}
                    onChange={(e) => setFUnit(e.target.value)}
                    placeholder="เครื่อง / อัน / ชุด"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชำรุด/ส่งซ่อม
                  </label>
                  <input
                    type="number"
                    min={0}
                    step="1"
                    value={fMaintQty}
                    onChange={(e) => setFMaintQty(Number(e.target.value))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  รายละเอียดเพิ่มเติม / หมายเหตุ
                </label>
                <textarea
                  rows={2}
                  value={fNote}
                  onChange={(e) => setFNote(e.target.value)}
                  placeholder="เช่น อุปกรณ์ในกล่อง แบตเตอรี่ 2 ก้อน + แท่นชาร์จ"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setToolModal(null)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={fBusy}
                onClick={handleSaveTool}
                className="px-5 py-2 rounded-xl bg-indigo-600 text-white text-sm font-semibold hover:bg-indigo-700 disabled:opacity-50 cursor-pointer"
              >
                {fBusy ? "กำลังบันทึก..." : "บันทึกเครื่องมือ"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Checkout Modal */}
      {checkoutModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-md w-full max-h-[90vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-lg font-bold text-slate-900">เบิกเครื่องมือไปใช้งาน</h2>
                <p className="text-xs text-slate-500">
                  {checkoutModal.toolCode} · {checkoutModal.name} (พร้อมเบิก{" "}
                  {fmtQty(checkoutModal.availableQty)} {checkoutModal.unit})
                </p>
              </div>
              <button
                type="button"
                onClick={() => setCheckoutModal(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="space-y-3">
              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1 flex items-center gap-1">
                  <User className="w-3.5 h-3.5" />
                  <span>ชื่อช่าง / ผู้เบิกเครื่องมือ *</span>
                </label>
                {employees.length > 0 && (
                  <div className="flex flex-wrap gap-1.5 mb-2">
                    {employees.slice(0, 10).map((emp) => {
                      const label = emp.nickname
                        ? `${emp.fullName} (${emp.nickname})`
                        : emp.fullName;
                      return (
                        <button
                          key={emp.id}
                          type="button"
                          onClick={() => {
                            setCBorrowerId(emp.id);
                            setCBorrowerName(label);
                          }}
                          className={`px-2.5 py-1 rounded-full text-xs border cursor-pointer ${
                            cBorrowerName === label
                              ? "bg-indigo-600 text-white border-indigo-600"
                              : "bg-slate-50 text-slate-700 border-slate-200 hover:bg-slate-100"
                          }`}
                        >
                          {emp.nickname || emp.fullName}
                        </button>
                      );
                    })}
                  </div>
                )}
                <input
                  type="text"
                  value={cBorrowerName}
                  onChange={(e) => setCBorrowerName(e.target.value)}
                  placeholder="พิมพ์ชื่อช่างผู้เบิก เช่น ช่างเอก"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1 flex items-center gap-1">
                  <FolderKanban className="w-3.5 h-3.5" />
                  <span>หน้างาน / โปรเจกต์ที่นำไปใช้</span>
                </label>
                {projects.length > 0 && (
                  <select
                    value={cProjectId}
                    onChange={(e) => {
                      const pid = e.target.value;
                      setCProjectId(pid);
                      const found = projects.find((p) => p.id === pid);
                      if (found) setCProjectName(found.name);
                    }}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-xs text-slate-700 mb-2 bg-slate-50"
                  >
                    <option value="">-- เลือกจากโปรเจกต์ในระบบ หรือพิมพ์ด้านล่าง --</option>
                    {projects.map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.name}
                        {p.customerName ? ` (${p.customerName})` : ""}
                      </option>
                    ))}
                  </select>
                )}
                <input
                  type="text"
                  value={cProjectName}
                  onChange={(e) => setCProjectName(e.target.value)}
                  placeholder="เช่น บ้านคุณสมชาย / งานติดตั้งคลอง 3"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    จำนวนที่เบิก ({checkoutModal.unit})
                  </label>
                  <input
                    type="number"
                    min={1}
                    max={checkoutModal.availableQty}
                    step="1"
                    value={cQty}
                    onChange={(e) => setCQty(Number(e.target.value))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    วันที่เบิก
                  </label>
                  <input
                    type="date"
                    value={cDate}
                    onChange={(e) => setCDate(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  หมายเหตุ
                </label>
                <input
                  type="text"
                  value={cNote}
                  onChange={(e) => setCNote(e.target.value)}
                  placeholder="เช่น เบิกพร้อมแบต 2 ก้อน"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setCheckoutModal(null)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={cBusy}
                onClick={handleConfirmCheckout}
                className="px-5 py-2 rounded-xl bg-indigo-600 text-white text-sm font-semibold hover:bg-indigo-700 disabled:opacity-50 cursor-pointer"
              >
                {cBusy ? "กำลังบันทึก..." : "ยืนยันเบิกเครื่องมือ"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Return Modal */}
      {returnModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-md w-full p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-lg font-bold text-slate-900">รับคืนเครื่องมือเข้าคลัง</h2>
                <p className="text-xs text-slate-500">
                  {returnModal.checkoutNo} · {returnModal.tool?.name} (ผู้เบิก:{" "}
                  {returnModal.borrowerName})
                </p>
              </div>
              <button
                type="button"
                onClick={() => setReturnModal(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="space-y-3">
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    จำนวนที่คืน (ค้าง {fmtQty(returnModal.remainingQty)})
                  </label>
                  <input
                    type="number"
                    min={1}
                    max={returnModal.remainingQty}
                    step="1"
                    value={rQty}
                    onChange={(e) => setRQty(Number(e.target.value))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    วันที่คืน
                  </label>
                  <input
                    type="date"
                    value={rDate}
                    onChange={(e) => setRDate(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  สภาพเครื่องมือตอนคืน
                </label>
                <div className="grid grid-cols-3 gap-2">
                  {(
                    [
                      { id: "GOOD", label: "ปกติ (พร้อมใช้)" },
                      { id: "DAMAGED", label: "ชำรุด/ส่งซ่อม" },
                      { id: "LOST", label: "สูญหาย (ตัดยอด)" },
                    ] as const
                  ).map((opt) => (
                    <button
                      key={opt.id}
                      type="button"
                      onClick={() => setRCondition(opt.id)}
                      className={`px-2.5 py-2 rounded-xl border text-xs font-semibold cursor-pointer ${
                        rCondition === opt.id
                          ? opt.id === "GOOD"
                            ? "bg-emerald-600 text-white border-emerald-600"
                            : opt.id === "DAMAGED"
                            ? "bg-amber-600 text-white border-amber-600"
                            : "bg-rose-600 text-white border-rose-600"
                          : "bg-slate-50 text-slate-700 border-slate-200"
                      }`}
                    >
                      {opt.label}
                    </button>
                  ))}
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  หมายเหตุตอนคืน
                </label>
                <input
                  type="text"
                  value={rNote}
                  onChange={(e) => setRNote(e.target.value)}
                  placeholder="เช่น คืนครบสภาพดี / ใบตัดบิ่นส่งเปลี่ยน"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setReturnModal(null)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={rBusy}
                onClick={handleConfirmReturn}
                className="px-5 py-2 rounded-xl bg-emerald-600 text-white text-sm font-semibold hover:bg-emerald-700 disabled:opacity-50 cursor-pointer"
              >
                {rBusy ? "กำลังบันทึก..." : "ยืนยันรับคืน"}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
