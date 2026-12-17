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
  Printer,
  Share2,
  ClipboardList,
  PenTool,
  Check,
  Minus,
} from "lucide-react";
import { formatThaiDate } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";
import SignaturePad from "@/components/erp/SignaturePad";
import { copyTextReliable } from "@/components/erp/ShareToLineButtons";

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
  slipNo?: string;
  toolId: string;
  status: "OPEN" | "RETURNED";
  qtyOut: number;
  qtyReturned: number;
  remainingQty: number;
  damagedQty: number;
  borrowerId: string | null;
  borrowerName: string;
  returnerName?: string;
  projectId: string | null;
  projectName: string;
  checkoutDate: string;
  dueDate: string;
  returnedDate: string;
  returnCondition: "GOOD" | "DAMAGED" | "LOST";
  checkedOutBy: string;
  returnedBy: string;
  receiverSignature?: string;
  issuerSignature?: string;
  returnerSignature?: string;
  returnReceiverSignature?: string;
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

interface ToolSlipGroup {
  slipNo: string;
  lines: ToolCheckoutDto[];
  borrowerName: string;
  returnerName: string;
  projectName: string;
  checkoutDate: string;
  dueDate: string;
  returnedDate: string;
  checkedOutBy: string;
  returnedBy: string;
  hasReceiverSig: boolean;
  hasIssuerSig: boolean;
  hasReturnerSig: boolean;
  hasReturnReceiverSig: boolean;
  receiverSignature: string;
  issuerSignature: string;
  returnerSignature: string;
  returnReceiverSignature: string;
  totalOut: number;
  totalReturned: number;
  totalRemaining: number;
  openCount: number;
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
  const [lastSlipNo, setLastSlipNo] = useState("");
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

  // Multi-Item Checkout Slip Modal
  const [checkoutOpen, setCheckoutOpen] = useState(false);
  const [cToolSearch, setCToolSearch] = useState("");
  const [cSelected, setCSelected] = useState<Record<string, number>>({});
  const [cBorrowerId, setCBorrowerId] = useState("");
  const [cBorrowerName, setCBorrowerName] = useState("");
  const [cProjectId, setCProjectId] = useState("");
  const [cProjectName, setCProjectName] = useState("");
  const [cDate, setCDate] = useState(todayBangkokIso);
  const [cDueDate, setCDueDate] = useState("");
  const [cCheckedOutBy, setCCheckedOutBy] = useState("");
  const [cNote, setCNote] = useState("");
  const [cReceiverSig, setCReceiverSig] = useState("");
  const [cIssuerSig, setCIssuerSig] = useState("");
  const [cBusy, setCBusy] = useState(false);

  // Single-Item Return Modal
  const [returnModal, setReturnModal] = useState<ToolCheckoutDto | null>(null);
  const [rQty, setRQty] = useState(1);
  const [rCondition, setRCondition] = useState<"GOOD" | "DAMAGED" | "LOST">("GOOD");
  const [rDate, setRDate] = useState(todayBangkokIso);
  const [rReturnerName, setRReturnerName] = useState("");
  const [rReturnedBy, setRReturnedBy] = useState("");
  const [rReturnerSig, setRReturnerSig] = useState("");
  const [rReturnReceiverSig, setRReturnReceiverSig] = useState("");
  const [rNote, setRNote] = useState("");
  const [rBusy, setRBusy] = useState(false);

  // Whole-Slip Return Modal
  const [returnSlipModal, setReturnSlipModal] = useState<ToolSlipGroup | null>(null);
  const [rsLines, setRsLines] = useState<
    Record<string, { qty: number; condition: "GOOD" | "DAMAGED" | "LOST" }>
  >({});
  const [rsDate, setRsDate] = useState(todayBangkokIso);
  const [rsReturnerName, setRsReturnerName] = useState("");
  const [rsReturnedBy, setRsReturnedBy] = useState("");
  const [rsReturnerSig, setRsReturnerSig] = useState("");
  const [rsReturnReceiverSig, setRsReturnReceiverSig] = useState("");
  const [rsNote, setRsNote] = useState("");
  const [rsBusy, setRsBusy] = useState(false);

  // Sign / Update Signatures Modal
  const [signModal, setSignModal] = useState<ToolSlipGroup | null>(null);
  const [sReceiverSig, setSReceiverSig] = useState("");
  const [sIssuerSig, setSIssuerSig] = useState("");
  const [sReturnerSig, setSReturnerSig] = useState("");
  const [sReturnReceiverSig, setSReturnReceiverSig] = useState("");
  const [sReturnerName, setSReturnerName] = useState("");
  const [sReturnedBy, setSReturnedBy] = useState("");
  const [sBusy, setSBusy] = useState(false);

  function notify(msg: string, slip?: string) {
    setToast(msg);
    setLastSlipNo(slip || "");
    setTimeout(() => {
      setToast("");
      setLastSlipNo("");
    }, 6500);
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

  function groupSlips(rows: ToolCheckoutDto[]): ToolSlipGroup[] {
    const map = new Map<string, ToolCheckoutDto[]>();
    for (const r of rows) {
      const key = (r.slipNo || "").trim() || r.checkoutNo;
      const arr = map.get(key) ?? [];
      arr.push(r);
      map.set(key, arr);
    }
    const groups: ToolSlipGroup[] = [];
    for (const [slipNo, lines] of map.entries()) {
      const sorted = [...lines].sort((a, b) =>
        a.checkoutNo.localeCompare(b.checkoutNo)
      );
      const firstNonEmpty = (vals: Array<string | undefined>) =>
        vals.find((v) => (v ?? "").trim().length > 0)?.trim() ?? "";
      const receiverSignature = firstNonEmpty(sorted.map((l) => l.receiverSignature));
      const issuerSignature = firstNonEmpty(sorted.map((l) => l.issuerSignature));
      const returnerSignature = firstNonEmpty(sorted.map((l) => l.returnerSignature));
      const returnReceiverSignature = firstNonEmpty(
        sorted.map((l) => l.returnReceiverSignature)
      );
      const totalOut = sorted.reduce((s, l) => s + l.qtyOut, 0);
      const totalReturned = sorted.reduce((s, l) => s + l.qtyReturned, 0);
      const totalRemaining = sorted.reduce(
        (s, l) => s + (l.status === "OPEN" ? l.remainingQty : 0),
        0
      );
      const openCount = sorted.filter(
        (l) => l.status === "OPEN" && l.remainingQty > 0
      ).length;
      groups.push({
        slipNo,
        lines: sorted,
        borrowerName: firstNonEmpty(sorted.map((l) => l.borrowerName)),
        returnerName: firstNonEmpty(sorted.map((l) => l.returnerName)),
        projectName: firstNonEmpty(sorted.map((l) => l.projectName)),
        checkoutDate: firstNonEmpty(sorted.map((l) => l.checkoutDate)),
        dueDate: firstNonEmpty(sorted.map((l) => l.dueDate)),
        returnedDate: firstNonEmpty([...sorted].reverse().map((l) => l.returnedDate)),
        checkedOutBy: firstNonEmpty(sorted.map((l) => l.checkedOutBy)),
        returnedBy: firstNonEmpty(sorted.map((l) => l.returnedBy)),
        hasReceiverSig: Boolean(receiverSignature),
        hasIssuerSig: Boolean(issuerSignature),
        hasReturnerSig: Boolean(returnerSignature),
        hasReturnReceiverSig: Boolean(returnReceiverSignature),
        receiverSignature,
        issuerSignature,
        returnerSignature,
        returnReceiverSignature,
        totalOut,
        totalReturned,
        totalRemaining,
        openCount,
      });
    }
    return groups;
  }

  const allSlipGroups = useMemo(() => groupSlips(checkouts), [checkouts]);

  const activeSlipGroups = useMemo(() => {
    const q = search.trim().toLowerCase();
    return allSlipGroups.filter((g) => {
      if (g.openCount <= 0) return false;
      if (!q) return true;
      const toolsText = g.lines
        .map((c) => `${c.checkoutNo} ${c.tool?.toolCode ?? ""} ${c.tool?.name ?? ""} ${c.note}`)
        .join(" ");
      const hay = `${g.slipNo} ${g.borrowerName} ${g.projectName} ${toolsText}`.toLowerCase();
      return hay.includes(q);
    });
  }, [allSlipGroups, search]);

  const historySlipGroups = useMemo(() => {
    const q = search.trim().toLowerCase();
    return allSlipGroups.filter((g) => {
      if (!q) return true;
      const toolsText = g.lines
        .map(
          (c) =>
            `${c.checkoutNo} ${c.tool?.toolCode ?? ""} ${c.tool?.name ?? ""} ${c.note} ${c.returnNote}`
        )
        .join(" ");
      const hay = `${g.slipNo} ${g.borrowerName} ${g.projectName} ${toolsText}`.toLowerCase();
      return hay.includes(q);
    });
  }, [allSlipGroups, search]);

  const availableToolsForCheckout = useMemo(() => {
    const q = cToolSearch.trim().toLowerCase();
    return items.filter((t) => {
      if (t.availableQty <= 0) return false;
      if (!q) return true;
      return `${t.toolCode} ${t.name} ${t.category} ${t.brandModel}`
        .toLowerCase()
        .includes(q);
    });
  }, [items, cToolSearch]);

  const selectedCheckoutItems = useMemo(() => {
    return Object.entries(cSelected)
      .filter(([, qty]) => qty > 0)
      .map(([toolId, qtyOut]) => ({
        toolId,
        qtyOut,
        tool: items.find((t) => t.id === toolId),
      }))
      .filter((x) => Boolean(x.tool));
  }, [cSelected, items]);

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

  function openCheckout(preselectTool?: ToolItemDto) {
    setCToolSearch("");
    setCSelected(preselectTool ? { [preselectTool.id]: 1 } : {});
    setCBorrowerId("");
    setCBorrowerName("");
    setCProjectId("");
    setCProjectName("");
    setCDate(todayBangkokIso());
    setCDueDate("");
    setCCheckedOutBy("");
    setCNote("");
    setCReceiverSig("");
    setCIssuerSig("");
    setCheckoutOpen(true);
  }

  function toggleCheckoutTool(t: ToolItemDto) {
    setCSelected((prev) => {
      const next = { ...prev };
      if (next[t.id] && next[t.id] > 0) {
        delete next[t.id];
      } else {
        next[t.id] = 1;
      }
      return next;
    });
  }

  function setCheckoutToolQty(t: ToolItemDto, qty: number) {
    const clamped = Math.max(0, Math.min(t.availableQty, qty));
    setCSelected((prev) => {
      const next = { ...prev };
      if (clamped <= 0) {
        delete next[t.id];
      } else {
        next[t.id] = clamped;
      }
      return next;
    });
  }

  function openReturn(c: ToolCheckoutDto) {
    setRQty(c.remainingQty > 0 ? c.remainingQty : c.qtyOut);
    setRCondition("GOOD");
    setRDate(todayBangkokIso());
    setRReturnerName(c.returnerName || c.borrowerName || "");
    setRReturnedBy(c.returnedBy || "");
    setRReturnerSig(c.returnerSignature || "");
    setRReturnReceiverSig(c.returnReceiverSignature || "");
    setRNote("");
    setReturnModal(c);
  }

  function openReturnSlip(g: ToolSlipGroup) {
    const init: Record<string, { qty: number; condition: "GOOD" | "DAMAGED" | "LOST" }> = {};
    for (const l of g.lines) {
      if (l.status === "OPEN" && l.remainingQty > 0) {
        init[l.id] = { qty: l.remainingQty, condition: "GOOD" };
      }
    }
    setRsLines(init);
    setRsDate(todayBangkokIso());
    setRsReturnerName(g.returnerName || g.borrowerName || "");
    setRsReturnedBy(g.returnedBy || "");
    setRsReturnerSig(g.returnerSignature || "");
    setRsReturnReceiverSig(g.returnReceiverSignature || "");
    setRsNote("");
    setReturnSlipModal(g);
  }

  function openSignSlip(g: ToolSlipGroup) {
    setSReceiverSig(g.receiverSignature || "");
    setSIssuerSig(g.issuerSignature || "");
    setSReturnerSig(g.returnerSignature || "");
    setSReturnReceiverSig(g.returnReceiverSignature || "");
    setSReturnerName(g.returnerName || g.borrowerName || "");
    setSReturnedBy(g.returnedBy || "");
    setSignModal(g);
  }

  async function handleShareSlipLink(slipNo: string) {
    try {
      const res = await fetch(
        `/api/erp/share-link?kind=tool_slip&slipNo=${encodeURIComponent(slipNo)}`
      );
      const d = await res.json().catch(() => ({}));
      if (!res.ok || !d.shareUrl) {
        alert(d.error || "สร้างลิงก์แชร์ใบเบิกไม่สำเร็จ");
        return;
      }
      const ok = await copyTextReliable(d.shareUrl);
      if (ok) {
        notify(`คัดลอกลิงก์ใบเบิก ${slipNo} เรียบร้อย (วางส่งใน LINE ได้เลย)`, slipNo);
      } else {
        window.prompt("คัดลอกลิงก์ใบเบิกเครื่องมือ:", d.shareUrl);
      }
    } catch {
      alert("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์เพื่อสร้างลิงก์ได้");
    }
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
    if (selectedCheckoutItems.length === 0) {
      alert("กรุณาเลือกเครื่องมืออย่างน้อย 1 รายการ");
      return;
    }
    if (!cBorrowerName.trim()) {
      alert("กรุณาระบุชื่อช่างหรือผู้เบิกเครื่องมือ");
      return;
    }
    setCBusy(true);
    try {
      const res = await fetch("/api/erp/tools/checkouts", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "CHECKOUT",
          items: selectedCheckoutItems.map((x) => ({
            toolId: x.toolId,
            qtyOut: x.qtyOut,
          })),
          borrowerId: cBorrowerId || null,
          borrowerName: cBorrowerName.trim(),
          projectId: cProjectId || null,
          projectName: cProjectName.trim(),
          checkoutDate: cDate,
          dueDate: cDueDate,
          checkedOutBy: cCheckedOutBy.trim(),
          receiverSignature: cReceiverSig,
          issuerSignature: cIssuerSig,
          note: cNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกการเบิกเครื่องมือไม่สำเร็จ");
        return;
      }
      const createdSlip = String(d.slipNo || d.checkout?.slipNo || d.checkout?.checkoutNo || "");
      setCheckoutOpen(false);
      await loadAll();
      notify(
        `ออกใบเบิก ${createdSlip} (${selectedCheckoutItems.length} รายการ) ให้ ${cBorrowerName.trim()} เรียบร้อยแล้ว`,
        createdSlip
      );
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
          returnerName: rReturnerName.trim(),
          returnedBy: rReturnedBy.trim(),
          returnerSignature: rReturnerSig,
          returnReceiverSignature: rReturnReceiverSig,
          returnNote: rNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกรับคืนเครื่องมือไม่สำเร็จ");
        return;
      }
      const slipNo = returnModal.slipNo || returnModal.checkoutNo;
      setReturnModal(null);
      await loadAll();
      notify("บันทึกรับคืนเครื่องมือพร้อมลายเซ็นเรียบร้อยแล้ว", slipNo);
    } finally {
      setRBusy(false);
    }
  }

  async function handleConfirmReturnSlip() {
    if (!returnSlipModal) return;
    const itemEntries = Object.entries(rsLines)
      .filter(([, cfg]) => cfg.qty > 0)
      .map(([checkoutId, cfg]) => ({
        checkoutId,
        returnQty: cfg.qty,
        returnCondition: cfg.condition,
      }));
    if (itemEntries.length === 0) {
      alert("กรุณาระบุจำนวนที่รับคืนอย่างน้อย 1 รายการ");
      return;
    }
    setRsBusy(true);
    try {
      const res = await fetch("/api/erp/tools/checkouts", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "RETURN_SLIP",
          slipNo: returnSlipModal.slipNo,
          items: itemEntries,
          returnedDate: rsDate,
          returnerName: rsReturnerName.trim(),
          returnedBy: rsReturnedBy.trim(),
          returnerSignature: rsReturnerSig,
          returnReceiverSignature: rsReturnReceiverSig,
          returnNote: rsNote.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกรับคืนใบเบิกเครื่องมือไม่สำเร็จ");
        return;
      }
      const slipNo = returnSlipModal.slipNo;
      setReturnSlipModal(null);
      await loadAll();
      notify(`บันทึกรับคืนใบเบิก ${slipNo} (${itemEntries.length} รายการ) เรียบร้อยแล้ว`, slipNo);
    } finally {
      setRsBusy(false);
    }
  }

  async function handleConfirmSignSlip() {
    if (!signModal) return;
    setSBusy(true);
    try {
      const res = await fetch("/api/erp/tools/checkouts", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: "SIGN_SLIP",
          slipNo: signModal.slipNo,
          receiverSignature: sReceiverSig,
          issuerSignature: sIssuerSig,
          returnerSignature: sReturnerSig,
          returnReceiverSignature: sReturnReceiverSig,
          returnerName: sReturnerName.trim(),
          returnedBy: sReturnedBy.trim(),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        alert(d.error || "บันทึกลายเซ็นไม่สำเร็จ");
        return;
      }
      const slipNo = signModal.slipNo;
      setSignModal(null);
      await loadAll();
      notify(`อัปเดตลายเซ็นใบเบิก ${slipNo} เรียบร้อยแล้ว`, slipNo);
    } finally {
      setSBusy(false);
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
          <button
            type="button"
            disabled={summary.availableUnits <= 0}
            onClick={() => openCheckout()}
            className={`inline-flex items-center gap-1.5 px-4 py-2 rounded-xl text-xs sm:text-sm font-semibold shadow-sm cursor-pointer ${
              summary.availableUnits > 0
                ? "bg-amber-600 text-white hover:bg-amber-700"
                : "bg-slate-200 text-slate-400 cursor-not-allowed"
            }`}
          >
            <ClipboardList className="w-4 h-4" />
            <span>ออกใบเบิกหลายรายการ</span>
          </button>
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
        <div className="bg-emerald-50 border border-emerald-200 text-emerald-800 px-4 py-3 rounded-xl text-sm font-medium flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="w-4 h-4 shrink-0 text-emerald-600" />
            <span>{toast}</span>
          </div>
          {lastSlipNo && (
            <Link
              href={`/erp/tools/slips/${encodeURIComponent(lastSlipNo)}/print`}
              className="inline-flex items-center gap-1.5 px-3 py-1 rounded-lg bg-emerald-700 text-white text-xs font-bold hover:bg-emerald-800"
            >
              <Printer className="w-3.5 h-3.5" />
              <span>พิมพ์ / บันทึก PDF ใบเบิก {lastSlipNo}</span>
            </Link>
          )}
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
              ใบเบิกค้างคืน ({activeSlipGroups.length})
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
              ประวัติใบเบิก-คืน ({allSlipGroups.length})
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
                          data-zoomable="true"
                          data-zoom-title={`${t.toolCode} · ${t.name}`}
                          data-zoom-subtitle={[t.category, t.brandModel, t.location ? `เก็บที่: ${t.location}` : ""].filter(Boolean).join(" · ")}
                          title="คลิกเพื่อซูมดูรูปเครื่องมือ"
                          className="w-full h-full object-cover cursor-zoom-in hover:scale-105 transition-transform"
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

      {/* Tab 2: Active Checkouts Grouped by Slip */}
      {tab === "ACTIVE" && (
        <div className="space-y-4">
          {activeSlipGroups.length === 0 ? (
            <div className="bg-white border border-slate-200 rounded-2xl p-12 text-center text-sm text-slate-500">
              ไม่มีใบเบิกเครื่องมือที่ค้างคืนอยู่ในขณะนี้
            </div>
          ) : (
            activeSlipGroups.map((g) => (
              <div
                key={g.slipNo}
                className="bg-white border border-slate-200 rounded-2xl overflow-hidden shadow-xs"
              >
                <div className="px-4 py-3.5 bg-slate-50/80 border-b border-slate-200 flex flex-col lg:flex-row lg:items-center justify-between gap-3">
                  <div className="space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="px-2.5 py-0.5 rounded-md bg-amber-100 text-amber-900 text-xs font-extrabold font-mono">
                        {g.slipNo}
                      </span>
                      <span className="px-2 py-0.5 rounded-full bg-blue-100 text-blue-800 text-xs font-bold">
                        {g.lines.length} รายการ · ค้างคืน {fmtQty(g.totalRemaining)} ชิ้น
                      </span>
                      {g.hasReceiverSig && (
                        <span className="px-2 py-0.5 rounded-full bg-emerald-100 text-emerald-800 text-[11px] font-semibold">
                          ✓ เซ็นรับของแล้ว
                        </span>
                      )}
                      {g.hasReturnerSig && (
                        <span className="px-2 py-0.5 rounded-full bg-teal-100 text-teal-800 text-[11px] font-semibold">
                          ✓ เซ็นคืนของแล้ว
                        </span>
                      )}
                    </div>
                    <p className="text-xs text-slate-600">
                      ผู้เบิก: <strong className="text-slate-900">{g.borrowerName}</strong>
                      {g.projectName ? ` · หน้างาน: ${g.projectName}` : ""} · วันที่เบิก:{" "}
                      {formatThaiDate(g.checkoutDate)}
                      {g.dueDate ? ` · กำหนดคืน: ${formatThaiDate(g.dueDate)}` : ""}
                    </p>
                  </div>

                  <div className="flex flex-wrap items-center gap-1.5">
                    <Link
                      href={`/erp/tools/slips/${encodeURIComponent(g.slipNo)}/print`}
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-semibold hover:bg-slate-50"
                    >
                      <Printer className="w-3.5 h-3.5" />
                      <span>พิมพ์ / PDF</span>
                    </Link>
                    <button
                      type="button"
                      onClick={() => handleShareSlipLink(g.slipNo)}
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-[#06C755] text-white text-xs font-bold hover:bg-[#05b34c] cursor-pointer"
                    >
                      <Share2 className="w-3.5 h-3.5" />
                      <span>แชร์ LINE</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => openSignSlip(g)}
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-amber-300 bg-amber-50 text-amber-900 text-xs font-semibold hover:bg-amber-100 cursor-pointer"
                    >
                      <PenTool className="w-3.5 h-3.5" />
                      <span>เซ็นลายเซ็น</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => openReturnSlip(g)}
                      className="inline-flex items-center gap-1 px-3.5 py-1.5 rounded-lg bg-emerald-600 text-white text-xs font-bold hover:bg-emerald-700 cursor-pointer"
                    >
                      <RotateCcw className="w-3.5 h-3.5" />
                      <span>รับคืนทั้งใบ ({g.openCount})</span>
                    </button>
                  </div>
                </div>

                <div className="divide-y divide-slate-100">
                  {g.lines.map((c, idx) => (
                    <div
                      key={c.id}
                      className="px-4 py-2.5 flex flex-col sm:flex-row sm:items-center justify-between gap-2 text-xs hover:bg-slate-50/60"
                    >
                      <div className="flex items-center gap-2.5 min-w-0">
                        <span className="text-slate-400 font-mono w-5 shrink-0">{idx + 1}.</span>
                        <div className="w-9 h-9 rounded-lg border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                          {c.tool?.imageUrl ? (
                            // eslint-disable-next-line @next/next/no-img-element
                            <img
                              src={c.tool.imageUrl}
                              alt={c.tool.name || "เครื่องมือ"}
                              className="w-full h-full object-cover"
                            />
                          ) : (
                            <Wrench className="w-4 h-4 text-slate-400" />
                          )}
                        </div>
                        <div className="min-w-0">
                          <span className="font-bold text-slate-900">
                            {c.tool?.toolCode} · {c.tool?.name ?? "เครื่องมือ"}
                          </span>
                          <span className="ml-2 text-slate-600">
                            เบิก {fmtQty(c.qtyOut)} · คืนแล้ว {fmtQty(c.qtyReturned)}{" "}
                            {c.tool?.unit ?? "เครื่อง"}
                          </span>
                        </div>
                      </div>
                      <div className="flex items-center gap-2 shrink-0">
                        {c.status === "RETURNED" || c.remainingQty <= 0 ? (
                          <span className="px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 font-semibold">
                            ✓ คืนครบแล้ว
                          </span>
                        ) : (
                          <>
                            <span className="px-2 py-0.5 rounded-full bg-amber-100 text-amber-800 font-semibold">
                              ค้าง {fmtQty(c.remainingQty)} {c.tool?.unit ?? "เครื่อง"}
                            </span>
                            <button
                              type="button"
                              onClick={() => openReturn(c)}
                              className="px-2.5 py-1 rounded-lg bg-emerald-600 text-white font-semibold hover:bg-emerald-700 cursor-pointer"
                            >
                              รับคืนชิ้นนี้
                            </button>
                          </>
                        )}
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            ))
          )}
        </div>
      )}

      {/* Tab 3: History Grouped by Slip */}
      {tab === "HISTORY" && (
        <div className="space-y-4">
          {historySlipGroups.length === 0 ? (
            <div className="bg-white border border-slate-200 rounded-2xl p-12 text-center text-sm text-slate-500">
              ยังไม่มีประวัติใบเบิก-คืนเครื่องมือ
            </div>
          ) : (
            historySlipGroups.map((g) => {
              const allDone = g.openCount === 0;
              return (
                <div
                  key={g.slipNo}
                  className="bg-white border border-slate-200 rounded-2xl overflow-hidden shadow-xs"
                >
                  <div className="px-4 py-3 bg-slate-50/70 border-b border-slate-200 flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
                    <div className="space-y-1">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="px-2.5 py-0.5 rounded-md bg-slate-900 text-white text-xs font-extrabold font-mono">
                          {g.slipNo}
                        </span>
                        <span
                          className={`px-2.5 py-0.5 rounded-full text-xs font-bold ${
                            allDone
                              ? "bg-emerald-100 text-emerald-800"
                              : "bg-blue-100 text-blue-800"
                          }`}
                        >
                          {allDone
                            ? `คืนครบแล้ว${g.returnedDate ? ` (${formatThaiDate(g.returnedDate)})` : ""}`
                            : `กำลังเบิกใช้ (ค้าง ${fmtQty(g.totalRemaining)} ชิ้น)`}
                        </span>
                        <span className="text-xs text-slate-600 font-semibold">
                          {g.lines.length} รายการ (รวม {fmtQty(g.totalOut)} ชิ้น)
                        </span>
                        {g.hasReceiverSig && (
                          <span className="px-2 py-0.5 rounded-full bg-emerald-50 border border-emerald-200 text-emerald-700 text-[11px] font-semibold">
                            ✓ เซ็นรับ
                          </span>
                        )}
                        {g.hasReturnerSig && (
                          <span className="px-2 py-0.5 rounded-full bg-teal-50 border border-teal-200 text-teal-700 text-[11px] font-semibold">
                            ✓ เซ็นคืน
                          </span>
                        )}
                        {g.hasReturnReceiverSig && (
                          <span className="px-2 py-0.5 rounded-full bg-indigo-50 border border-indigo-200 text-indigo-700 text-[11px] font-semibold">
                            ✓ เซ็นผู้รับคืน
                          </span>
                        )}
                      </div>
                      <p className="text-xs text-slate-600">
                        ผู้เบิก: <strong className="text-slate-900">{g.borrowerName}</strong>
                        {g.projectName ? ` · หน้างาน: ${g.projectName}` : ""} · วันที่เบิก:{" "}
                        {formatThaiDate(g.checkoutDate)}
                        {g.returnedBy ? ` · ผู้รับคืน: ${g.returnedBy}` : ""}
                      </p>
                    </div>

                    <div className="flex flex-wrap items-center gap-1.5">
                      <Link
                        href={`/erp/tools/slips/${encodeURIComponent(g.slipNo)}/print`}
                        className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-semibold hover:bg-slate-50"
                      >
                        <Printer className="w-3.5 h-3.5" />
                        <span>พิมพ์ / PDF</span>
                      </Link>
                      <button
                        type="button"
                        onClick={() => handleShareSlipLink(g.slipNo)}
                        className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-[#06C755] text-white text-xs font-bold hover:bg-[#05b34c] cursor-pointer"
                      >
                        <Share2 className="w-3.5 h-3.5" />
                        <span>แชร์ LINE</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => openSignSlip(g)}
                        className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-amber-300 bg-amber-50 text-amber-900 text-xs font-semibold hover:bg-amber-100 cursor-pointer"
                      >
                        <PenTool className="w-3.5 h-3.5" />
                        <span>ลายเซ็น</span>
                      </button>
                      {!allDone && (
                        <button
                          type="button"
                          onClick={() => openReturnSlip(g)}
                          className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-emerald-600 text-white text-xs font-bold hover:bg-emerald-700 cursor-pointer"
                        >
                          <RotateCcw className="w-3.5 h-3.5" />
                          <span>รับคืนทั้งใบ</span>
                        </button>
                      )}
                    </div>
                  </div>

                  <div className="divide-y divide-slate-100">
                    {g.lines.map((c, idx) => (
                      <div
                        key={c.id}
                        className="px-4 py-2 flex flex-wrap items-center justify-between gap-2 text-xs"
                      >
                        <div className="flex items-center gap-2 min-w-0">
                          <span className="text-slate-400 font-mono w-5 shrink-0">{idx + 1}.</span>
                          <div className="w-8 h-8 rounded-lg border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                            {c.tool?.imageUrl ? (
                              // eslint-disable-next-line @next/next/no-img-element
                              <img
                                src={c.tool.imageUrl}
                                alt={c.tool.name || "เครื่องมือ"}
                                className="w-full h-full object-cover"
                              />
                            ) : (
                              <Wrench className="w-3.5 h-3.5 text-slate-400" />
                            )}
                          </div>
                          <span className="font-semibold text-slate-900 truncate">
                            {c.tool?.toolCode} · {c.tool?.name ?? "-"}
                          </span>
                        </div>
                        <div className="flex items-center gap-3">
                          <span className="text-slate-600 tabular-nums">
                            เบิก {fmtQty(c.qtyOut)} / คืน {fmtQty(c.qtyReturned)}{" "}
                            {c.tool?.unit ?? ""}
                          </span>
                          {c.status === "OPEN" && c.remainingQty > 0 ? (
                            <button
                              type="button"
                              onClick={() => openReturn(c)}
                              className="px-2.5 py-1 rounded-lg bg-emerald-600 text-white font-semibold hover:bg-emerald-700 cursor-pointer"
                            >
                              รับคืน
                            </button>
                          ) : (
                            <span className="text-emerald-700 font-semibold">
                              {c.returnCondition === "DAMAGED"
                                ? "ชำรุด/ส่งซ่อม"
                                : c.returnCondition === "LOST"
                                ? "สูญหาย"
                                : "คืนปกติ"}
                            </span>
                          )}
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              );
            })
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

      {/* Multi-Item Checkout Slip Modal */}
      {checkoutOpen && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-2xl w-full max-h-[92vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-lg font-bold text-slate-900">
                  ออกใบเบิกเครื่องมือช่าง (เลือกได้หลายรายการในใบเดียว)
                </h2>
                <p className="text-xs text-slate-500">
                  ติ๊กเลือกเครื่องมือและจำนวนที่ต้องการเบิก พร้อมเซ็นรับของบนหน้าจอเพื่อออกใบเบิก A4 / PDF
                </p>
              </div>
              <button
                type="button"
                onClick={() => setCheckoutOpen(false)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="space-y-4">
              {/* Step 1: Select multiple tools */}
              <div className="rounded-xl border border-slate-200 p-3.5 space-y-2.5 bg-slate-50/50">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="text-xs font-bold text-slate-800">
                    1. เลือกเครื่องมือที่ต้องการเบิก *
                  </span>
                  <span className="px-2.5 py-0.5 rounded-full bg-amber-100 text-amber-900 text-xs font-bold">
                    เลือกแล้ว {selectedCheckoutItems.length} รายการ (รวม{" "}
                    {fmtQty(selectedCheckoutItems.reduce((s, x) => s + x.qtyOut, 0))} ชิ้น)
                  </span>
                </div>
                <div className="relative">
                  <Search className="w-3.5 h-3.5 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    value={cToolSearch}
                    onChange={(e) => setCToolSearch(e.target.value)}
                    placeholder="ค้นหาชื่อเครื่องมือ รหัส หรือหมวดหมู่..."
                    className="w-full pl-8 pr-3 py-1.5 rounded-lg border border-slate-200 bg-white text-xs"
                  />
                </div>
                <div className="max-h-64 overflow-y-auto divide-y divide-slate-100 rounded-lg border border-slate-200 bg-white">
                  {availableToolsForCheckout.length === 0 ? (
                    <p className="p-4 text-center text-xs text-slate-400">
                      ไม่พบเครื่องมือที่พร้อมเบิกใช้งาน
                    </p>
                  ) : (
                    availableToolsForCheckout.map((t) => {
                      const pickedQty = cSelected[t.id] || 0;
                      const isPicked = pickedQty > 0;
                      return (
                        <div
                          key={t.id}
                          className={`px-3 py-2 flex items-center justify-between gap-2 text-xs ${
                            isPicked ? "bg-amber-50/70" : "hover:bg-slate-50"
                          }`}
                        >
                          <button
                            type="button"
                            onClick={() => toggleCheckoutTool(t)}
                            className="flex items-center gap-2.5 text-left min-w-0 flex-1 cursor-pointer"
                          >
                            <span
                              className={`w-4 h-4 rounded flex items-center justify-center border shrink-0 ${
                                isPicked
                                  ? "bg-amber-600 border-amber-600 text-white"
                                  : "border-slate-300 bg-white"
                              }`}
                            >
                              {isPicked && <Check className="w-3 h-3" />}
                            </span>
                            <div className="w-10 h-10 rounded-lg border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                              {t.imageUrl ? (
                                // eslint-disable-next-line @next/next/no-img-element
                                <img
                                  src={t.imageUrl}
                                  alt={t.name}
                                  data-zoomable="true"
                                  data-zoom-title={`${t.toolCode} · ${t.name}`}
                                  data-zoom-subtitle={[t.category, t.brandModel, t.location ? `เก็บที่: ${t.location}` : ""].filter(Boolean).join(" · ")}
                                  title="คลิกเพื่อซูมดูรูปเครื่องมือ"
                                  className="w-full h-full object-cover cursor-zoom-in hover:scale-105 transition-transform"
                                />
                              ) : (
                                <Wrench className="w-4 h-4 text-slate-400" />
                              )}
                            </div>
                            <div className="min-w-0">
                              <p className="font-bold text-slate-900 truncate">
                                {t.toolCode} · {t.name}
                              </p>
                              <p className="text-[11px] text-slate-500 truncate">
                                {t.category} · พร้อมเบิก {fmtQty(t.availableQty)} {t.unit}
                                {t.brandModel ? ` · ${t.brandModel}` : ""}
                              </p>
                            </div>
                          </button>

                          {isPicked && (
                            <div className="flex items-center gap-1 shrink-0">
                              <button
                                type="button"
                                onClick={() => setCheckoutToolQty(t, pickedQty - 1)}
                                className="w-6 h-6 rounded-md border border-slate-300 bg-white flex items-center justify-center hover:bg-slate-100 cursor-pointer"
                              >
                                <Minus className="w-3 h-3" />
                              </button>
                              <input
                                type="number"
                                min={1}
                                max={t.availableQty}
                                value={pickedQty}
                                onChange={(e) =>
                                  setCheckoutToolQty(t, Number(e.target.value))
                                }
                                className="w-12 text-center py-0.5 rounded-md border border-slate-300 bg-white text-xs font-bold"
                              />
                              <button
                                type="button"
                                onClick={() => setCheckoutToolQty(t, pickedQty + 1)}
                                className="w-6 h-6 rounded-md border border-slate-300 bg-white flex items-center justify-center hover:bg-slate-100 cursor-pointer"
                              >
                                <Plus className="w-3 h-3" />
                              </button>
                              <span className="text-[11px] text-slate-500 ml-0.5">
                                {t.unit}
                              </span>
                            </div>
                          )}
                        </div>
                      );
                    })
                  )}
                </div>
              </div>

              {/* Step 2: Borrower & Project */}
              <div className="space-y-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1 flex items-center gap-1">
                    <User className="w-3.5 h-3.5" />
                    <span>2. ชื่อช่าง / ผู้เบิกเครื่องมือ *</span>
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

                <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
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
                  <div>
                    <label className="block text-xs font-semibold text-slate-700 mb-1">
                      กำหนดคืน (ถ้ามี)
                    </label>
                    <input
                      type="date"
                      value={cDueDate}
                      onChange={(e) => setCDueDate(e.target.value)}
                      className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-slate-700 mb-1">
                      ผู้จ่ายเครื่องมือ
                    </label>
                    <input
                      type="text"
                      value={cCheckedOutBy}
                      onChange={(e) => setCCheckedOutBy(e.target.value)}
                      placeholder="เว้นว่าง = ผู้ล็อกอิน"
                      className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                    />
                  </div>
                </div>

                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    หมายเหตุการเบิก
                  </label>
                  <input
                    type="text"
                    value={cNote}
                    onChange={(e) => setCNote(e.target.value)}
                    placeholder="เช่น เบิกพร้อมแบต 2 ก้อน + แท่นชาร์จ"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              {/* Step 3: Digital Signatures at Checkout */}
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-2 border-t border-slate-100">
                <SignaturePad
                  label="ลายเซ็นผู้เบิก / ผู้รับของ"
                  sublabel={cBorrowerName || "ช่างผู้รับ"}
                  value={cReceiverSig}
                  onChange={setCReceiverSig}
                />
                <SignaturePad
                  label="ลายเซ็นผู้จ่ายเครื่องมือ"
                  sublabel={cCheckedOutBy || "คลัง/ออฟฟิศ"}
                  value={cIssuerSig}
                  onChange={setCIssuerSig}
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setCheckoutOpen(false)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={cBusy || selectedCheckoutItems.length === 0}
                onClick={handleConfirmCheckout}
                className="px-5 py-2 rounded-xl bg-amber-600 text-white text-sm font-bold hover:bg-amber-700 disabled:opacity-50 cursor-pointer"
              >
                {cBusy
                  ? "กำลังออกใบเบิก..."
                  : `ยืนยันออกใบเบิก (${selectedCheckoutItems.length} รายการ)`}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Single-Item Return Modal (with Returner & Receiver Signatures) */}
      {returnModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-xl w-full max-h-[92vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between gap-3">
              <div className="flex items-center gap-3 min-w-0">
                <div className="w-11 h-11 rounded-xl border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                  {returnModal.tool?.imageUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img
                      src={returnModal.tool.imageUrl}
                      alt={returnModal.tool.name || "เครื่องมือ"}
                      className="w-full h-full object-cover"
                    />
                  ) : (
                    <Wrench className="w-5 h-5 text-slate-400" />
                  )}
                </div>
                <div className="min-w-0">
                  <h2 className="text-lg font-bold text-slate-900">รับคืนเครื่องมือเข้าคลัง</h2>
                  <p className="text-xs text-slate-500 truncate">
                    {returnModal.slipNo || returnModal.checkoutNo} · {returnModal.tool?.name} (ผู้เบิก:{" "}
                    {returnModal.borrowerName})
                  </p>
                </div>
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

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้คืนของ
                  </label>
                  <input
                    type="text"
                    value={rReturnerName}
                    onChange={(e) => setRReturnerName(e.target.value)}
                    placeholder="ชื่อช่างที่นำมาคืน"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้รับคืน / ผู้ตรวจรับ
                  </label>
                  <input
                    type="text"
                    value={rReturnedBy}
                    onChange={(e) => setRReturnedBy(e.target.value)}
                    placeholder="เว้นว่าง = ผู้ล็อกอิน"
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

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-2 border-t border-slate-100">
                <SignaturePad
                  label="ลายเซ็นผู้คืนของ"
                  sublabel={rReturnerName || "ผู้ส่งคืน"}
                  value={rReturnerSig}
                  onChange={setRReturnerSig}
                />
                <SignaturePad
                  label="ลายเซ็นผู้รับคืน / ผู้ตรวจรับ"
                  sublabel={rReturnedBy || "คลัง/ผู้ตรวจ"}
                  value={rReturnReceiverSig}
                  onChange={setRReturnReceiverSig}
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

      {/* Whole-Slip Return Modal (Multi-Item Return + Signatures) */}
      {returnSlipModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-2xl w-full max-h-[92vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-lg font-bold text-slate-900">
                  รับคืนเครื่องมือทั้งใบ · {returnSlipModal.slipNo}
                </h2>
                <p className="text-xs text-slate-500">
                  ผู้เบิก: {returnSlipModal.borrowerName}
                  {returnSlipModal.projectName ? ` · หน้างาน: ${returnSlipModal.projectName}` : ""}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setReturnSlipModal(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="space-y-3">
              <div className="rounded-xl border border-slate-200 divide-y divide-slate-100 overflow-hidden">
                {returnSlipModal.lines
                  .filter((l) => l.status === "OPEN" && l.remainingQty > 0)
                  .map((l) => {
                    const cfg = rsLines[l.id] ?? {
                      qty: l.remainingQty,
                      condition: "GOOD" as const,
                    };
                    return (
                      <div
                        key={l.id}
                        className="p-3 flex flex-col sm:flex-row sm:items-center justify-between gap-2 text-xs bg-white"
                      >
                        <div className="flex items-center gap-2.5 min-w-0">
                          <div className="w-10 h-10 rounded-lg border border-slate-200 bg-slate-50 shrink-0 overflow-hidden flex items-center justify-center">
                            {l.tool?.imageUrl ? (
                              // eslint-disable-next-line @next/next/no-img-element
                              <img
                                src={l.tool.imageUrl}
                                alt={l.tool.name || "เครื่องมือ"}
                                data-zoomable="true"
                                data-zoom-title={l.tool.toolCode ? `${l.tool.toolCode} · ${l.tool.name}` : l.tool.name || "รูปเครื่องมือ"}
                                data-zoom-subtitle={l.tool.category || ""}
                                title="คลิกเพื่อซูมดูรูปเครื่องมือ"
                                className="w-full h-full object-cover cursor-zoom-in hover:scale-105 transition-transform"
                              />
                            ) : (
                              <Wrench className="w-4 h-4 text-slate-400" />
                            )}
                          </div>
                          <div className="min-w-0">
                            <p className="font-bold text-slate-900 truncate">
                              {l.tool?.toolCode} · {l.tool?.name}
                            </p>
                            <p className="text-slate-500">
                              ค้างคืน {fmtQty(l.remainingQty)} {l.tool?.unit ?? "เครื่อง"}
                            </p>
                          </div>
                        </div>
                        <div className="flex items-center gap-2 shrink-0">
                          <input
                            type="number"
                            min={0}
                            max={l.remainingQty}
                            step="1"
                            value={cfg.qty}
                            onChange={(e) =>
                              setRsLines((prev) => ({
                                ...prev,
                                [l.id]: {
                                  ...cfg,
                                  qty: Math.max(
                                    0,
                                    Math.min(l.remainingQty, Number(e.target.value))
                                  ),
                                },
                              }))
                            }
                            className="w-16 px-2 py-1 rounded-lg border border-slate-200 text-center font-bold"
                          />
                          <select
                            value={cfg.condition}
                            onChange={(e) =>
                              setRsLines((prev) => ({
                                ...prev,
                                [l.id]: {
                                  ...cfg,
                                  condition: e.target.value as
                                    | "GOOD"
                                    | "DAMAGED"
                                    | "LOST",
                                },
                              }))
                            }
                            className="px-2 py-1 rounded-lg border border-slate-200 bg-slate-50 text-xs font-semibold"
                          >
                            <option value="GOOD">สภาพปกติ</option>
                            <option value="DAMAGED">ชำรุด/ส่งซ่อม</option>
                            <option value="LOST">สูญหาย</option>
                          </select>
                        </div>
                      </div>
                    );
                  })}
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    วันที่คืน
                  </label>
                  <input
                    type="date"
                    value={rsDate}
                    onChange={(e) => setRsDate(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้คืนของ
                  </label>
                  <input
                    type="text"
                    value={rsReturnerName}
                    onChange={(e) => setRsReturnerName(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้รับคืน / ผู้ตรวจรับ
                  </label>
                  <input
                    type="text"
                    value={rsReturnedBy}
                    onChange={(e) => setRsReturnedBy(e.target.value)}
                    placeholder="เว้นว่าง = ผู้ล็อกอิน"
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  หมายเหตุตอนคืน
                </label>
                <input
                  type="text"
                  value={rsNote}
                  onChange={(e) => setRsNote(e.target.value)}
                  placeholder="เช่น คืนครบทุกรายการ สภาพพร้อมใช้งาน"
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-2 border-t border-slate-100">
                <SignaturePad
                  label="ลายเซ็นผู้คืนของ"
                  sublabel={rsReturnerName || "ผู้ส่งคืน"}
                  value={rsReturnerSig}
                  onChange={setRsReturnerSig}
                />
                <SignaturePad
                  label="ลายเซ็นผู้รับคืน / ผู้ตรวจรับ"
                  sublabel={rsReturnedBy || "คลัง/ผู้ตรวจ"}
                  value={rsReturnReceiverSig}
                  onChange={setRsReturnReceiverSig}
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setReturnSlipModal(null)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={rsBusy}
                onClick={handleConfirmReturnSlip}
                className="px-5 py-2 rounded-xl bg-emerald-600 text-white text-sm font-bold hover:bg-emerald-700 disabled:opacity-50 cursor-pointer"
              >
                {rsBusy ? "กำลังบันทึก..." : "ยืนยันรับคืนทั้งใบ"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Sign / Update All 4 Signatures on Slip Modal */}
      {signModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-2xl w-full max-h-[92vh] overflow-y-auto p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-lg font-bold text-slate-900">
                  ลงนามลายเซ็นบนใบเบิก · {signModal.slipNo}
                </h2>
                <p className="text-xs text-slate-500">
                  ลายเซ็นจะแสดงบนใบเบิก-คืนเครื่องมือ A4 / PDF และซิงค์กับแอปอัตโนมัติ
                </p>
              </div>
              <button
                type="button"
                onClick={() => setSignModal(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <SignaturePad
                label="1. ลายเซ็นผู้เบิก / ผู้รับของ"
                sublabel={signModal.borrowerName}
                value={sReceiverSig}
                onChange={setSReceiverSig}
              />
              <SignaturePad
                label="2. ลายเซ็นผู้จ่ายเครื่องมือ"
                sublabel={signModal.checkedOutBy || "ผู้จ่าย"}
                value={sIssuerSig}
                onChange={setSIssuerSig}
              />
              <SignaturePad
                label="3. ลายเซ็นผู้คืนของ"
                sublabel={sReturnerName || "ผู้คืน"}
                value={sReturnerSig}
                onChange={setSReturnerSig}
              />
              <SignaturePad
                label="4. ลายเซ็นผู้รับคืน / ผู้ตรวจรับ"
                sublabel={sReturnedBy || "ผู้รับคืน"}
                value={sReturnReceiverSig}
                onChange={setSReturnReceiverSig}
              />
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  ชื่อผู้คืนของ (แสดงใต้ลายเซ็น)
                </label>
                <input
                  type="text"
                  value={sReturnerName}
                  onChange={(e) => setSReturnerName(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>
              <div>
                <label className="block text-xs font-semibold text-slate-700 mb-1">
                  ชื่อผู้รับคืน (แสดงใต้ลายเซ็น)
                </label>
                <input
                  type="text"
                  value={sReturnedBy}
                  onChange={(e) => setSReturnedBy(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-200 text-sm"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                type="button"
                onClick={() => setSignModal(null)}
                className="px-4 py-2 rounded-xl border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                disabled={sBusy}
                onClick={handleConfirmSignSlip}
                className="px-5 py-2 rounded-xl bg-amber-600 text-white text-sm font-bold hover:bg-amber-700 disabled:opacity-50 cursor-pointer"
              >
                {sBusy ? "กำลังบันทึก..." : "บันทึกลายเซ็น"}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
