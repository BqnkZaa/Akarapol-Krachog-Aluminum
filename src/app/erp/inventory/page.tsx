"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Package,
  Plus,
  Search,
  AlertTriangle,
  ArrowDownToLine,
  SlidersHorizontal,
  History,
  Download,
  Printer,
  ShoppingCart,
  FolderKanban,
  Edit3,
  Trash2,
  CheckCircle2,
  X,
  RotateCcw,
  Boxes,
  MapPin,
  ImagePlus,
  Hammer,
  Palette,
} from "lucide-react";
import { formatMoney, formatThaiDate, getLastDayOfMonth, round2 } from "@/lib/erp-calc";
import { currentBangkokYearMonth, todayBangkokIso } from "@/lib/bangkok-date";
import {
  InventoryItemDto,
  PoReceiveStockModal,
  ProjectIssueStockModal,
} from "@/components/erp/InventoryModals";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";

interface InventoryStats {
  totalItems: number;
  inStockCount: number;
  lowStockCount: number;
  outOfStockCount: number;
  negativeCount: number;
  totalValuation: number;
  monthTxnCount: number;
}

interface StockTxnDto {
  id: string;
  txnNumber: string;
  itemId: string;
  txnType: "IN" | "OUT" | "ADJUST" | "RETURN";
  qtyDelta: number;
  qtyBefore: number;
  qtyAfter: number;
  unitCost: number;
  refType: "MANUAL" | "PO" | "PROJECT" | "COUNT";
  refId: string | null;
  refNumber: string;
  note: string;
  actorName: string;
  transactedAt: string;
  createdAt: string;
  item?: {
    id: string;
    skuCode: string;
    name: string;
    brand: string;
    unit: string;
    imageUrl: string;
  };
}

const TXN_TYPE_BADGE: Record<
  string,
  { label: string; cls: string }
> = {
  IN: { label: "รับเข้า", cls: "bg-emerald-50 text-emerald-800 border-emerald-200" },
  OUT: { label: "เบิกออก", cls: "bg-rose-50 text-rose-800 border-rose-200" },
  RETURN: { label: "คืนคลัง", cls: "bg-teal-50 text-teal-800 border-teal-200" },
  ADJUST: { label: "ปรับยอดนับ", cls: "bg-amber-50 text-amber-900 border-amber-200" },
};

const REF_TYPE_LABEL: Record<string, string> = {
  MANUAL: "ทำรายการเอง",
  PO: "ใบสั่งซื้อ PO",
  PROJECT: "โปรเจกต์หน้างาน",
  COUNT: "ตรวจนับสต็อก",
};

async function compressHardwareImageFile(file: File): Promise<string> {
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
    const maxSide = 360;
    const srcW = Math.max(1, img.naturalWidth || img.width || 1);
    const srcH = Math.max(1, img.naturalHeight || img.height || 1);
    const scale = Math.min(1, maxSide / Math.max(srcW, srcH));
    const dstW = Math.max(1, Math.round(srcW * scale));
    const dstH = Math.max(1, Math.round(srcH * scale));

    const canvas = document.createElement("canvas");
    canvas.width = dstW;
    canvas.height = dstH;
    const ctx = canvas.getContext("2d");
    if (!ctx) {
      throw new Error("เบราว์เซอร์ไม่รองรับการย่อรูปภาพ");
    }
    ctx.fillStyle = "#FFFFFF";
    ctx.fillRect(0, 0, dstW, dstH);
    ctx.drawImage(img, 0, 0, dstW, dstH);
    const dataUrl = canvas.toDataURL("image/jpeg", 0.82);
    if (!dataUrl.startsWith("data:image/jpeg;base64,") || dataUrl.length > 450_000) {
      throw new Error("ไฟล์รูปมีขนาดใหญ่เกินไป กรุณาเลือกรูปอื่น");
    }
    return dataUrl;
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

export default function ErpInventoryPage() {
  const router = useRouter();
  const { year, month, ym } = currentBangkokYearMonth();
  const lastDay = String(getLastDayOfMonth(year, month)).padStart(2, "0");

  const [tab, setTab] = useState<"STOCK" | "LOW" | "LEDGER">("STOCK");
  const [items, setItems] = useState<InventoryItemDto[]>([]);
  const [stats, setStats] = useState<InventoryStats>({
    totalItems: 0,
    inStockCount: 0,
    lowStockCount: 0,
    outOfStockCount: 0,
    negativeCount: 0,
    totalValuation: 0,
    monthTxnCount: 0,
  });
  const [brands, setBrands] = useState<string[]>([]);
  const [subCategories, setSubCategories] = useState<string[]>([]);
  const [canSeeCost, setCanSeeCost] = useState(false);
  const [loading, setLoading] = useState(true);

  // Stock list filters
  const [search, setSearch] = useState("");
  const [brandFilter, setBrandFilter] = useState("ALL");
  const [subCatFilter, setSubCatFilter] = useState("ALL");
  const [colorFilter, setColorFilter] = useState("ALL");
  const [statusFilter, setStatusFilter] = useState<
    "ALL" | "LOW" | "IN_STOCK" | "ZERO" | "NEGATIVE"
  >("ALL");
  const [selectedIds, setSelectedIds] = useState<Set<string>>(new Set());

  // Ledger state
  const [txns, setTxns] = useState<StockTxnDto[]>([]);
  const [ledgerLoading, setLedgerLoading] = useState(false);
  const [ledgerFrom, setLedgerFrom] = useState(`${ym}-01`);
  const [ledgerTo, setLedgerTo] = useState(`${ym}-${lastDay}`);
  const [ledgerType, setLedgerType] = useState("ALL");
  const [ledgerQ, setLedgerQ] = useState("");

  // Modals & Drawers
  const [showPoModal, setShowPoModal] = useState(false);
  const [showProjModal, setShowProjModal] = useState(false);
  const [moveModal, setMoveModal] = useState<{
    item: InventoryItemDto;
    txnType: "IN" | "OUT" | "ADJUST" | "RETURN";
  } | null>(null);
  const [moveQty, setMoveQty] = useState(1);
  const [moveTargetQty, setMoveTargetQty] = useState(0);
  const [moveUnitCost, setMoveUnitCost] = useState(0);
  const [moveUpdateCost, setMoveUpdateCost] = useState(false);
  const [moveDate, setMoveDate] = useState(todayBangkokIso);
  const [moveNote, setMoveNote] = useState("");
  const [moveBusy, setMoveBusy] = useState(false);

  const [skuModal, setSkuModal] = useState<{
    mode: "CREATE" | "EDIT";
    item?: InventoryItemDto;
  } | null>(null);
  const [skuCode, setSkuCode] = useState("");
  const [skuName, setSkuName] = useState("");
  const [skuBrand, setSkuBrand] = useState("ALUMET");
  const [skuSubCat, setSkuSubCat] = useState("ทั่วไป");
  const [skuColor, setSkuColor] = useState("");
  const [skuUnit, setSkuUnit] = useState("ชิ้น");
  const [skuCost, setSkuCost] = useState(0);
  const [skuMinStock, setSkuMinStock] = useState(0);
  const [skuLocation, setSkuLocation] = useState("");
  const [skuInitialQty, setSkuInitialQty] = useState(0);
  const [skuNote, setSkuNote] = useState("");
  const [skuImageUrl, setSkuImageUrl] = useState("");
  const [skuImageBusy, setSkuImageBusy] = useState(false);
  const [skuBusy, setSkuBusy] = useState(false);
  const skuFileInputRef = useRef<HTMLInputElement | null>(null);

  const [cardDrawer, setCardDrawer] = useState<{
    item: InventoryItemDto;
    txns: StockTxnDto[];
    loading: boolean;
    error?: string;
  } | null>(null);

  const [toast, setToast] = useState("");
  const [error, setError] = useState("");
  const ledgerSeqRef = useRef(0);
  const ledgerAbortRef = useRef<AbortController | null>(null);

  function notify(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 4000);
  }

  async function loadInventory() {
    try {
      const res = await fetch("/api/erp/inventory");
      if (res.ok) {
        const d = await res.json();
        setItems(d.items || []);
        if (d.stats) setStats(d.stats);
        setBrands(d.brands || []);
        setSubCategories(d.subCategories || []);
        setCanSeeCost(Boolean(d.canSeeCost));
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "โหลดข้อมูลคลังสต็อกไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setLoading(false);
    }
  }

  async function loadLedger(f = ledgerFrom, t = ledgerTo, tp = ledgerType, q = ledgerQ) {
    if (ledgerAbortRef.current) ledgerAbortRef.current.abort();
    const ac = new AbortController();
    ledgerAbortRef.current = ac;
    const seq = ++ledgerSeqRef.current;

    setLedgerLoading(true);
    const params = new URLSearchParams();
    if (f) params.set("from", f);
    if (t) params.set("to", t);
    if (tp && tp !== "ALL") params.set("txnType", tp);
    if (q.trim()) params.set("q", q.trim());
    params.set("limit", "300");

    try {
      const res = await fetch(`/api/erp/inventory/transactions?${params.toString()}`, {
        signal: ac.signal,
      });
      if (seq !== ledgerSeqRef.current) return;
      if (res.ok) {
        const d = await res.json();
        if (seq !== ledgerSeqRef.current) return;
        setTxns(d.transactions || []);
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== ledgerSeqRef.current) return;
        setError(d.error || "โหลดประวัติ Stock Card ไม่สำเร็จ");
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== ledgerSeqRef.current) return;
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์เพื่อโหลดประวัติ Stock Card ได้");
    } finally {
      if (seq === ledgerSeqRef.current) setLedgerLoading(false);
    }
  }

  function openLedgerTab() {
    setTab("LEDGER");
    void loadLedger();
  }

  useEffect(() => {
    let active = true;
    fetch("/api/erp/inventory")
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setError(d.error || "โหลดข้อมูลคลังสต็อกไม่สำเร็จ");
          setLoading(false);
          return;
        }
        const d = await r.json();
        if (!active) return;
        if (d) {
          setItems(d.items || []);
          if (d.stats) setStats(d.stats);
          setBrands(d.brands || []);
          setSubCategories(d.subCategories || []);
          setCanSeeCost(Boolean(d.canSeeCost));
        }
        setLoading(false);
      })
      .catch(() => {
        if (active) {
          setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
          setLoading(false);
        }
      });
    return () => {
      active = false;
      if (ledgerAbortRef.current) ledgerAbortRef.current.abort();
    };
  }, []);

  const filteredItems = useMemo(() => {
    const q = search.trim().toLowerCase();
    return items.filter((it) => {
      if (tab === "LOW" && !it.isLowStock) return false;
      if (brandFilter !== "ALL" && it.brand !== brandFilter) return false;
      if (subCatFilter !== "ALL" && it.subCategory !== subCatFilter) return false;
      if (colorFilter !== "ALL") {
        const cn = (it.colorNote || "").trim().toLowerCase();
        if (colorFilter === "STAINLESS") {
          if (!cn.includes("สเตนเลส") && !cn.includes("สแตนเลส")) return false;
        } else if (!cn.startsWith(colorFilter) && !cn.includes(colorFilter)) {
          return false;
        }
      }
      if (tab === "STOCK") {
        if (statusFilter === "LOW" && !it.isLowStock) return false;
        if (statusFilter === "IN_STOCK" && it.qtyOnHand <= 0) return false;
        if (statusFilter === "ZERO" && it.qtyOnHand !== 0) return false;
        if (statusFilter === "NEGATIVE" && it.qtyOnHand >= 0) return false;
      }
      if (!q) return true;
      const mktAlias = it.brand === "MARKET" ? "ชุดท้องตลาด ชุดตลาด" : "";
      return (
        it.skuCode.toLowerCase().includes(q) ||
        it.name.toLowerCase().includes(q) ||
        it.brand.toLowerCase().includes(q) ||
        mktAlias.includes(q) ||
        it.subCategory.toLowerCase().includes(q) ||
        it.colorNote.toLowerCase().includes(q) ||
        it.location.toLowerCase().includes(q)
      );
    });
  }, [items, tab, search, brandFilter, subCatFilter, colorFilter, statusFilter]);

  const lowStockItems = useMemo(() => items.filter((it) => it.isLowStock), [items]);

  function openMoveModal(item: InventoryItemDto, txnType: "IN" | "OUT" | "ADJUST" | "RETURN") {
    setError("");
    setMoveModal({ item, txnType });
    setMoveQty(1);
    setMoveTargetQty(item.qtyOnHand);
    setMoveUnitCost(item.unitCost);
    setMoveUpdateCost(false);
    setMoveDate(todayBangkokIso());
    setMoveNote("");
  }

  async function handleMoveSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!moveModal || moveBusy) return;
    setMoveBusy(true);
    setError("");
    try {
      const body =
        moveModal.txnType === "ADJUST"
          ? {
              itemId: moveModal.item.id,
              txnType: "ADJUST",
              targetQty: moveTargetQty,
              refType: "COUNT",
              transactedAt: moveDate,
              note: moveNote.trim() || "ตรวจนับปรับยอดสต็อก",
            }
          : {
              itemId: moveModal.item.id,
              txnType: moveModal.txnType,
              qty: Math.abs(moveQty),
              unitCost: moveUnitCost,
              updateUnitCost: moveModal.txnType === "IN" && moveUpdateCost,
              refType: "MANUAL",
              transactedAt: moveDate,
              note: moveNote.trim(),
            };
      const res = await fetch("/api/erp/inventory/transactions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกความเคลื่อนไหวสต็อกไม่สำเร็จ");
        return;
      }
      const label = TXN_TYPE_BADGE[moveModal.txnType]?.label || moveModal.txnType;
      setMoveModal(null);
      notify(`${label} "${moveModal.item.skuCode} ${moveModal.item.name}" เรียบร้อยแล้ว`);
      await loadInventory();
      if (tab === "LEDGER") await loadLedger();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setMoveBusy(false);
    }
  }

  function openCreateSku() {
    setError("");
    setSkuModal({ mode: "CREATE" });
    setSkuCode("");
    setSkuName("");
    setSkuBrand("ALUMET");
    setSkuSubCat("ทั่วไป");
    setSkuColor("");
    setSkuUnit("ชิ้น");
    setSkuCost(0);
    setSkuMinStock(0);
    setSkuLocation("");
    setSkuInitialQty(0);
    setSkuNote("");
    setSkuImageUrl("");
  }

  function openEditSku(item: InventoryItemDto) {
    setError("");
    setSkuModal({ mode: "EDIT", item });
    setSkuCode(item.skuCode);
    setSkuName(item.name);
    setSkuBrand(item.brand);
    setSkuSubCat(item.subCategory);
    setSkuColor(item.colorNote);
    setSkuUnit(item.unit);
    setSkuCost(item.unitCost);
    setSkuMinStock(item.minStock);
    setSkuLocation(item.location);
    setSkuInitialQty(item.qtyOnHand);
    setSkuNote(item.note);
    setSkuImageUrl(item.imageUrl || "");
  }

  function openCloneColorSku(item: InventoryItemDto) {
    const baseSku = item.skuCode.replace(/-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$/i, "");
    setError("");
    setSkuModal({ mode: "CREATE" });
    setSkuCode(`${baseSku}-`);
    setSkuName(item.name);
    setSkuBrand(item.brand);
    setSkuSubCat(item.subCategory);
    setSkuColor("");
    setSkuUnit(item.unit);
    setSkuCost(item.unitCost);
    setSkuMinStock(item.minStock);
    setSkuLocation(item.location);
    setSkuInitialQty(0);
    setSkuNote(item.note);
    setSkuImageUrl(item.imageUrl || "");
  }

  async function handleSkuPhotoPick(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    setSkuImageBusy(true);
    setError("");
    try {
      const dataUri = await compressHardwareImageFile(file);
      setSkuImageUrl(dataUri);
    } catch (err) {
      setError(err instanceof Error ? err.message : "อัปโหลดรูปภาพไม่สำเร็จ");
    } finally {
      setSkuImageBusy(false);
    }
  }

  async function handleSkuSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!skuModal || skuBusy || skuImageBusy) return;
    setSkuBusy(true);
    setError("");
    try {
      const isEdit = skuModal.mode === "EDIT" && skuModal.item;
      const url = isEdit ? `/api/erp/inventory/${skuModal.item!.id}` : "/api/erp/inventory";
      const method = isEdit ? "PATCH" : "POST";
      const res = await fetch(url, {
        method,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          skuCode: skuCode.trim(),
          name: skuName.trim(),
          brand: skuBrand.trim() || "OTHER",
          subCategory: skuSubCat.trim() || "ทั่วไป",
          colorNote: skuColor.trim(),
          unit: skuUnit.trim() || "ชิ้น",
          unitCost: skuCost,
          minStock: skuMinStock,
          location: skuLocation.trim(),
          note: skuNote.trim(),
          imageUrl: skuImageUrl,
          ...(!isEdit && skuInitialQty !== 0 ? { initialQty: skuInitialQty } : {}),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกข้อมูลอุปกรณ์ไม่สำเร็จ");
        return;
      }
      setSkuModal(null);
      notify(isEdit ? "บันทึกการแก้ไขข้อมูลอุปกรณ์แล้ว" : "เพิ่มรายการอุปกรณ์ใหม่เข้าคลังเรียบร้อยแล้ว");
      await loadInventory();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSkuBusy(false);
    }
  }

  async function handleDeleteSku(item: InventoryItemDto) {
    if (skuBusy) return;
    if (!confirm(`ยืนยันลบอุปกรณ์ ${item.skuCode} — ${item.name} ออกจากคลัง?`)) return;
    setSkuBusy(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/inventory/${item.id}`, { method: "DELETE" });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        setSkuModal(null);
        notify(`ลบอุปกรณ์ ${item.skuCode} แล้ว`);
        await loadInventory();
      } else {
        setError(d.error || "ลบรายการอุปกรณ์ไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSkuBusy(false);
    }
  }

  async function openStockCard(item: InventoryItemDto) {
    setCardDrawer({ item, txns: [], loading: true });
    try {
      const res = await fetch(`/api/erp/inventory/${item.id}`);
      if (res.ok) {
        const d = await res.json();
        setCardDrawer((prev) =>
          prev && prev.item.id === item.id
            ? { item: d.item || item, txns: d.transactions || [], loading: false }
            : prev
        );
      } else {
        const d = await res.json().catch(() => ({}));
        setCardDrawer((prev) =>
          prev && prev.item.id === item.id
            ? { ...prev, loading: false, error: d.error || "โหลดประวัติ Stock Card ไม่สำเร็จ" }
            : prev
        );
      }
    } catch {
      setCardDrawer((prev) =>
        prev && prev.item.id === item.id
          ? { ...prev, loading: false, error: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่" }
          : prev
      );
    }
  }

  function toggleRowSelect(id: string) {
    setSelectedIds((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  }

  function createPoFromIds(ids: string[]) {
    if (ids.length === 0) return;
    router.push(`/erp/sales/new?type=PO&stockIds=${encodeURIComponent(ids.join(","))}`);
  }

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900 flex items-center gap-2.5">
            <Boxes className="w-6 h-6 text-blue-700" />
            คลังสต็อกอุปกรณ์ฮาร์ดแวร์ (แยกนับสต๊อกตามสี)
          </h1>
          <p className="text-sm text-slate-500">
            {canSeeCost
              ? "รับของเข้าจากใบสั่งซื้อ PO · ตัดสต็อกตามโปรเจกต์ใน 1 คลิก · แจ้งเตือนของใกล้หมด · ประวัติ Stock Card ซิงค์ 2 ทางกับแอปแท็บเล็ต"
              : "เบิกตัดสต็อกตามโปรเจกต์ใน 1 คลิก · แจ้งเตือนของใกล้หมด · ประวัติ Stock Card ซิงค์ 2 ทางกับแอปแท็บเล็ต"}
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Link
            href="/erp/tools"
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-bold shadow-xs"
          >
            <Hammer className="w-4 h-4" />
            สต๊อกเครื่องมือช่าง & เบิกใช้
          </Link>
          {canSeeCost && (
            <button
              type="button"
              onClick={() => setShowPoModal(true)}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold shadow-xs"
            >
              <ArrowDownToLine className="w-4 h-4" />
              รับเข้าจากใบ PO
            </button>
          )}
          <button
            type="button"
            onClick={() => setShowProjModal(true)}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold shadow-xs"
          >
            <FolderKanban className="w-4 h-4" />
            เบิกตัดสต็อกตามโปรเจกต์
          </button>
          {canSeeCost && (
            <button
              type="button"
              onClick={openCreateSku}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-bold shadow-xs"
            >
              <Plus className="w-4 h-4" />
              เพิ่มอุปกรณ์ใหม่
            </button>
          )}
          <Link
            href="/erp/print/inventory"
            target="_blank"
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-xs font-semibold"
          >
            <Printer className="w-4 h-4" />
            ใบตรวจนับ A4
          </Link>
          <ShareToLineButtons kind="inventory" onCopiedToast={notify} />
          {canSeeCost && (
            <a
              href="/api/erp/inventory/export?type=stock"
              download
              className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-700 text-xs font-semibold"
            >
              <Download className="w-4 h-4" />
              Excel CSV
            </a>
          )}
        </div>
      </div>

      {toast && (
        <div className="flex items-center gap-2 rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          <CheckCircle2 className="w-4 h-4 shrink-0" />
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {/* KPI Strip */}
      <div className={`grid grid-cols-1 sm:grid-cols-2 ${canSeeCost ? "xl:grid-cols-4" : "xl:grid-cols-3"} gap-4`}>
        <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs">
          <p className="text-xs font-semibold text-slate-500">รายการอุปกรณ์ทั้งหมด</p>
          <p className="mt-1.5 text-2xl font-bold text-slate-900 font-sans tabular-nums">
            {stats.totalItems.toLocaleString()} รายการ
          </p>
          <p className="mt-1 text-xs text-slate-500 font-sans tabular-nums">
            มีของในคลัง {stats.inStockCount} · ยอดเป็น 0 จำนวน {stats.outOfStockCount}
          </p>
        </div>

        {canSeeCost && (
          <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs">
            <p className="text-xs font-semibold text-slate-500">มูลค่าสต็อกคงเหลือรวม</p>
            <p className="mt-1.5 text-2xl font-bold text-emerald-700 font-sans tabular-nums">
              ฿{formatMoney(stats.totalValuation)}
            </p>
            <p className="mt-1 text-xs text-slate-500">
              คำนวณจากยอดคงเหลือ × ต้นทุน/หน่วยล่าสุด
            </p>
          </div>
        )}

        <button
          type="button"
          onClick={() => setTab("LOW")}
          className={`text-left rounded-2xl border p-4 shadow-xs transition-colors ${
            stats.lowStockCount > 0
              ? "bg-amber-50/70 border-amber-300 hover:bg-amber-50"
              : "bg-white border-slate-200 hover:bg-slate-50"
          }`}
        >
          <div className="flex items-center justify-between">
            <p className="text-xs font-semibold text-slate-600">แจ้งเตือนใกล้หมด / ติดลบ</p>
            <AlertTriangle
              className={`w-4 h-4 ${
                stats.lowStockCount > 0 ? "text-amber-600" : "text-slate-400"
              }`}
            />
          </div>
          <p
            className={`mt-1.5 text-2xl font-bold font-sans tabular-nums ${
              stats.lowStockCount > 0 ? "text-amber-800" : "text-slate-900"
            }`}
          >
            {stats.lowStockCount} รายการ
          </p>
          <p className="mt-1 text-xs text-slate-600">
            {stats.lowStockCount > 0
              ? canSeeCost
                ? "คลิกเพื่อรวมรายการออกใบสั่งซื้อ PO ทันที"
                : "คลิกเพื่อดูรายการอุปกรณ์ใกล้หมด / ติดลบ"
              : "ยังไม่มีรายการต่ำกว่าจุดสั่งซื้อ (Min Stock)"}
          </p>
        </button>

        <button
          type="button"
          onClick={openLedgerTab}
          className="text-left bg-white rounded-2xl border border-slate-200 hover:bg-slate-50 p-4 shadow-xs transition-colors"
        >
          <div className="flex items-center justify-between">
            <p className="text-xs font-semibold text-slate-500">เคลื่อนไหวเดือนนี้ (Stock Card)</p>
            <History className="w-4 h-4 text-blue-600" />
          </div>
          <p className="mt-1.5 text-2xl font-bold text-blue-800 font-sans tabular-nums">
            {stats.monthTxnCount} รายการ
          </p>
          <p className="mt-1 text-xs text-slate-500">
            {canSeeCost
              ? "ดูประวัติรับเข้า–เบิกออกย้อนหลัง & ส่งออก Excel"
              : "ดูประวัติรับเข้า–เบิกออกย้อนหลัง"}
          </p>
        </button>
      </div>

      {/* Tabs & Bulk Bar */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1 text-xs font-semibold">
          <button
            type="button"
            onClick={() => setTab("STOCK")}
            className={`px-4 py-2 rounded-lg transition-colors ${
              tab === "STOCK" ? "bg-blue-700 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            ยอดคงเหลือทั้งหมด ({stats.totalItems})
          </button>
          <button
            type="button"
            onClick={() => setTab("LOW")}
            className={`px-4 py-2 rounded-lg transition-colors flex items-center gap-1.5 ${
              tab === "LOW" ? "bg-amber-600 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            ใกล้หมด / ต้องสั่งซื้อ
            {stats.lowStockCount > 0 && (
              <span
                className={`px-1.5 py-0.2 rounded-full text-[10px] font-bold ${
                  tab === "LOW" ? "bg-white text-amber-700" : "bg-red-100 text-red-700"
                }`}
              >
                {stats.lowStockCount}
              </span>
            )}
          </button>
          <button
            type="button"
            onClick={openLedgerTab}
            className={`px-4 py-2 rounded-lg transition-colors ${
              tab === "LEDGER" ? "bg-slate-900 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            ประวัติ Stock Card
          </button>
        </div>

        {canSeeCost && (tab === "STOCK" || tab === "LOW") && selectedIds.size > 0 && (
          <div className="flex items-center gap-2 bg-blue-50 border border-blue-200 px-3 py-1.5 rounded-xl">
            <span className="text-xs font-semibold text-blue-900">
              เลือก {selectedIds.size} รายการ
            </span>
            <button
              type="button"
              onClick={() => createPoFromIds(Array.from(selectedIds))}
              className="inline-flex items-center gap-1 px-3 py-1 rounded-lg bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold"
            >
              <ShoppingCart className="w-3.5 h-3.5" />
              สร้างใบสั่งซื้อ (PO)
            </button>
            <button
              type="button"
              onClick={() => setSelectedIds(new Set())}
              className="text-xs text-slate-500 hover:text-slate-800 px-1"
            >
              ล้าง
            </button>
          </div>
        )}

        {canSeeCost && tab === "LOW" && lowStockItems.length > 0 && (
          <button
            type="button"
            onClick={() => router.push("/erp/sales/new?type=PO&fromLowStock=1")}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold shadow-xs"
          >
            <ShoppingCart className="w-4 h-4" />
            ออกใบสั่งซื้อ (PO) ของใกล้หมดทั้งหมด ({lowStockItems.length} รายการ)
          </button>
        )}
      </div>

      {/* TAB 1 & TAB 2: STOCK / LOW STOCK TABLE */}
      {(tab === "STOCK" || tab === "LOW") && (
        <div className="space-y-4">
          <div className="bg-white rounded-2xl border border-slate-200 p-4 space-y-3">
            <div className="grid grid-cols-1 md:grid-cols-12 gap-3">
              <div className="md:col-span-5 relative">
                <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder="ค้นหารหัสอุปกรณ์ (เช่น AKL-...), ชื่อ, ยี่ห้อ, ชั้นเก็บ..."
                  className="w-full pl-9 pr-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
              <div className="md:col-span-3">
                <select
                  value={subCatFilter}
                  onChange={(e) => setSubCatFilter(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white"
                >
                  <option value="ALL">ทุกหมวดหมู่อุปกรณ์ ({subCategories.length})</option>
                  {subCategories.map((sc) => (
                    <option key={sc} value={sc}>
                      {sc}
                    </option>
                  ))}
                </select>
              </div>
              {tab === "STOCK" && (
                <div className="md:col-span-4 flex flex-wrap items-center gap-1.5">
                  {(
                    [
                      { k: "ALL", label: "ทั้งหมด" },
                      { k: "IN_STOCK", label: "มีของ" },
                      { k: "LOW", label: "ใกล้หมด" },
                      { k: "ZERO", label: "ยอด 0" },
                      { k: "NEGATIVE", label: "ติดลบ" },
                    ] as const
                  ).map((st) => (
                    <button
                      key={st.k}
                      type="button"
                      onClick={() => setStatusFilter(st.k)}
                      className={`px-2.5 py-1.5 rounded-lg text-xs font-semibold ${
                        statusFilter === st.k
                          ? "bg-slate-900 text-white"
                          : "bg-slate-100 text-slate-600 hover:bg-slate-200"
                      }`}
                    >
                      {st.label}
                    </button>
                  ))}
                </div>
              )}
            </div>

            <div className="flex flex-wrap items-center gap-1.5">
              <span className="text-[11px] font-bold text-slate-400 mr-1">ยี่ห้อ:</span>
              {["ALL", ...brands].map((b) => (
                <button
                  key={b}
                  type="button"
                  onClick={() => setBrandFilter(b)}
                  className={`px-2.5 py-1 rounded-lg text-xs font-semibold ${
                    brandFilter === b
                      ? "bg-blue-700 text-white"
                      : "bg-slate-100 text-slate-600 hover:bg-slate-200"
                  }`}
                >
                  {b === "ALL" ? "ทุกยี่ห้อ" : b === "MARKET" ? "ชุดท้องตลาด" : b}
                </button>
              ))}
              <span className="ml-auto text-xs text-slate-400 font-sans tabular-nums">
                แสดง {filteredItems.length} รายการ
              </span>
            </div>

            <div className="flex flex-wrap items-center gap-1.5 pt-1 border-t border-slate-100">
              <span className="text-[11px] font-bold text-slate-400 mr-1 inline-flex items-center gap-1">
                <Palette className="w-3 h-3" />
                สี:
              </span>
              {[
                { k: "ALL", label: "ทุกสี" },
                { k: "ขาว", label: "สีขาว" },
                { k: "ดำ", label: "สีดำ" },
                { k: "เงิน", label: "สีเงิน" },
                { k: "ชา", label: "สีชา" },
                { k: "บรอนซ์", label: "สีบรอนซ์" },
                { k: "เทา", label: "สีเทา" },
                { k: "STAINLESS", label: "สเตนเลส" },
              ].map((cf) => (
                <button
                  key={cf.k}
                  type="button"
                  onClick={() => setColorFilter(cf.k)}
                  className={`px-2.5 py-1 rounded-lg text-xs font-semibold ${
                    colorFilter === cf.k
                      ? "bg-slate-900 text-white"
                      : "bg-slate-100 text-slate-600 hover:bg-slate-200"
                  }`}
                >
                  {cf.label}
                </button>
              ))}
            </div>
          </div>

          <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
                <tr>
                  {canSeeCost && <th className="px-3 py-3 w-9 text-center">✓</th>}
                  <th className="px-3 py-3 w-14 text-center">รูป</th>
                  <th className="px-3 py-3">รหัส / รายการอุปกรณ์</th>
                  <th className="px-3 py-3">หมวด / ชั้นเก็บ</th>
                  <th className="px-3 py-3 text-right">คงเหลือ</th>
                  <th className="px-3 py-3 text-right">จุดเตือน (Min)</th>
                  {canSeeCost && <th className="px-3 py-3 text-right">ต้นทุน/หน่วย</th>}
                  <th className="px-3 py-3 text-right">ทำรายการด่วน</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {loading ? (
                  <tr>
                    <td colSpan={canSeeCost ? 8 : 6} className="px-4 py-12 text-center text-slate-400">
                      กำลังโหลดคลังอุปกรณ์ 284+ รายการ...
                    </td>
                  </tr>
                ) : filteredItems.length === 0 ? (
                  <tr>
                    <td colSpan={canSeeCost ? 8 : 6} className="px-4 py-12 text-center text-slate-400">
                      <Package className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                      {tab === "LOW"
                        ? canSeeCost
                          ? "ยังไม่มีรายการใกล้หมด — กดปุ่มแก้ไข (รูปดินสอ) บนรายการที่ต้องการเพื่อกำหนดจุดสั่งซื้อ (Min Stock) ได้เลยครับ"
                          : "ยังไม่มีรายการใกล้หมดในขณะนี้"
                        : "ไม่พบรายการอุปกรณ์ตามเงื่อนไขที่ค้นหา"}
                    </td>
                  </tr>
                ) : (
                  filteredItems.map((it) => {
                    const isLow = Boolean(it.isLowStock);
                    const isNeg = it.qtyOnHand < 0;
                    return (
                      <tr
                        key={it.id}
                        className={`hover:bg-slate-50/80 ${
                          isNeg ? "bg-red-50/30" : isLow ? "bg-amber-50/30" : ""
                        }`}
                      >
                        {canSeeCost && (
                          <td className="px-3 py-2.5 text-center">
                            <input
                              type="checkbox"
                              checked={selectedIds.has(it.id)}
                              onChange={() => toggleRowSelect(it.id)}
                              className="rounded border-slate-300"
                            />
                          </td>
                        )}
                        <td className="px-3 py-2.5 text-center">
                          {it.imageUrl ? (
                            <div
                              data-zoomable-wrap="true"
                              title="คลิกเพื่อขยายดูรูปใหญ่"
                              className="group relative w-11 h-11 mx-auto cursor-zoom-in"
                            >
                              {/* eslint-disable-next-line @next/next/no-img-element */}
                              <img
                                src={it.imageUrl}
                                alt={it.name}
                                data-zoomable="true"
                                data-zoom-title={`${it.skuCode} · ${it.name}`}
                                data-zoom-subtitle={`${it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand} · ${it.subCategory}${it.colorNote ? ` · สี: ${it.colorNote}` : ""}`}
                                className="w-11 h-11 rounded-lg border border-slate-200 group-hover:border-blue-500 bg-white object-contain p-0.5 shadow-2xs"
                              />
                            </div>
                          ) : (
                            <div className="w-11 h-11 mx-auto rounded-lg border border-slate-200 bg-slate-50 flex items-center justify-center">
                              <Package className="w-5 h-5 text-slate-400" />
                            </div>
                          )}
                        </td>
                        <td className="px-3 py-2.5">
                          <div className="flex flex-wrap items-center gap-1.5">
                            <span className="font-mono text-xs font-bold text-blue-700 bg-blue-50 px-1.5 py-0.5 rounded">
                              {it.skuCode}
                            </span>
                            <span className="text-[10px] font-bold px-1.5 py-0.5 rounded bg-slate-100 text-slate-600">
                              {it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand}
                            </span>
                            {it.colorNote && (
                              <span
                                className={`text-[10px] font-bold px-2 py-0.5 rounded-full border ${
                                  it.colorNote.startsWith("ดำ")
                                    ? "bg-slate-800 text-white border-slate-800"
                                    : it.colorNote.startsWith("ขาว")
                                    ? "bg-white text-slate-800 border-slate-300"
                                    : it.colorNote.startsWith("ชา") || it.colorNote.startsWith("บรอนซ์")
                                    ? "bg-amber-50 text-amber-900 border-amber-300"
                                    : "bg-sky-50 text-sky-800 border-sky-200"
                                }`}
                              >
                                {["ขาว", "ดำ", "เงิน", "ชา", "บรอนซ์", "เทา"].includes(it.colorNote.trim())
                                  ? `สี${it.colorNote.trim()}`
                                  : it.colorNote}
                              </span>
                            )}
                            {it.isCustom && (
                              <span className="text-[10px] font-bold px-1.5 py-0.5 rounded bg-purple-50 text-purple-700">
                                กำหนดเอง
                              </span>
                            )}
                          </div>
                          <p className="font-semibold text-slate-900 mt-0.5">{it.name}</p>
                          {it.colorNote && (
                            <p className="text-[11px] text-slate-500">สี: {it.colorNote}</p>
                          )}
                        </td>
                        <td className="px-3 py-2.5 text-xs text-slate-600">
                          <p>{it.subCategory}</p>
                          {it.location && (
                            <p className="inline-flex items-center gap-1 text-[11px] text-blue-700 mt-0.5">
                              <MapPin className="w-3 h-3" />
                              {it.location}
                            </p>
                          )}
                        </td>
                        <td className="px-3 py-2.5 text-right whitespace-nowrap">
                          <span
                            className={`text-base font-bold font-sans tabular-nums ${
                              isNeg
                                ? "text-red-600"
                                : isLow
                                ? "text-amber-700"
                                : it.qtyOnHand > 0
                                ? "text-emerald-700"
                                : "text-slate-400"
                            }`}
                          >
                            {it.qtyOnHand}
                          </span>
                          <span className="text-xs text-slate-500 ml-1">{it.unit}</span>
                          {isLow && (
                            <p className="text-[10px] font-bold text-red-600">
                              {isNeg ? "สต็อกติดลบ!" : `แนะนำสั่ง +${it.suggestedReorderQty}`}
                            </p>
                          )}
                        </td>
                        <td className="px-3 py-2.5 text-right font-sans tabular-nums text-xs text-slate-600 whitespace-nowrap">
                          {it.minStock > 0 ? (
                            <span className="px-2 py-0.5 rounded-full bg-slate-100 font-semibold">
                              ≤ {it.minStock} {it.unit}
                            </span>
                          ) : (
                            <span className="text-slate-300">—</span>
                          )}
                        </td>
                        {canSeeCost && (
                          <td className="px-3 py-2.5 text-right font-sans tabular-nums whitespace-nowrap">
                            <p className="text-xs font-bold text-slate-800">
                              ฿{formatMoney(it.unitCost)}
                            </p>
                            {it.qtyOnHand > 0 && (
                              <p className="text-[10px] text-slate-400">
                                รวม ฿{formatMoney(round2(it.qtyOnHand * it.unitCost))}
                              </p>
                            )}
                          </td>
                        )}
                        <td className="px-3 py-2.5 text-right whitespace-nowrap">
                          <div className="inline-flex items-center gap-1">
                            {canSeeCost && (
                              <button
                                type="button"
                                onClick={() => openMoveModal(it, "IN")}
                                title="รับของเข้าสต็อก"
                                className="px-2 py-1 rounded-lg bg-emerald-50 hover:bg-emerald-100 text-emerald-800 text-xs font-bold"
                              >
                                +รับ
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => openMoveModal(it, "OUT")}
                              title="เบิกของออก"
                              className="px-2 py-1 rounded-lg bg-rose-50 hover:bg-rose-100 text-rose-700 text-xs font-bold"
                            >
                              -เบิก
                            </button>
                            {canSeeCost && (
                              <button
                                type="button"
                                onClick={() => openMoveModal(it, "ADJUST")}
                                title="ตรวจนับ / ปรับยอด"
                                className="p-1.5 rounded-lg bg-amber-50 hover:bg-amber-100 text-amber-800"
                              >
                                <SlidersHorizontal className="w-3.5 h-3.5" />
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() => void openStockCard(it)}
                              title="ดูประวัติ Stock Card"
                              className="p-1.5 rounded-lg bg-slate-100 hover:bg-slate-200 text-slate-700"
                            >
                              <History className="w-3.5 h-3.5" />
                            </button>
                            {canSeeCost && (
                              <button
                                type="button"
                                onClick={() => openCloneColorSku(it)}
                                title="เพิ่มสีอื่นของรหัสอุปกรณ์นี้"
                                className="px-1.5 py-1 rounded-lg bg-indigo-50 hover:bg-indigo-100 text-indigo-700 text-[11px] font-bold"
                              >
                                +สี
                              </button>
                            )}
                            {canSeeCost && (
                              <button
                                type="button"
                                onClick={() => openEditSku(it)}
                                title="แก้ไขข้อมูล / เปลี่ยนรูปอุปกรณ์ / จุดสั่งซื้อ Min Stock"
                                className="p-1.5 rounded-lg bg-slate-100 hover:bg-blue-100 text-slate-600 hover:text-blue-700"
                              >
                                <Edit3 className="w-3.5 h-3.5" />
                              </button>
                            )}
                          </div>
                        </td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* TAB 3: FULL STOCK CARD LEDGER */}
      {tab === "LEDGER" && (
        <div className="space-y-4">
          <div className="bg-white rounded-2xl border border-slate-200 p-4 flex flex-wrap items-end gap-3">
            <div>
              <label className="block text-[11px] font-bold text-slate-500 mb-1">ตั้งแต่วันที่</label>
              <input
                type="date"
                value={ledgerFrom}
                onChange={(e) => setLedgerFrom(e.target.value)}
                className="px-3 py-1.5 rounded-xl border border-slate-300 text-xs"
              />
            </div>
            <div>
              <label className="block text-[11px] font-bold text-slate-500 mb-1">ถึงวันที่</label>
              <input
                type="date"
                value={ledgerTo}
                onChange={(e) => setLedgerTo(e.target.value)}
                className="px-3 py-1.5 rounded-xl border border-slate-300 text-xs"
              />
            </div>
            <div>
              <label className="block text-[11px] font-bold text-slate-500 mb-1">ประเภท</label>
              <select
                value={ledgerType}
                onChange={(e) => setLedgerType(e.target.value)}
                className="px-3 py-1.5 rounded-xl border border-slate-300 text-xs bg-white font-semibold"
              >
                <option value="ALL">ทุกประเภท</option>
                <option value="IN">รับเข้า (IN)</option>
                <option value="OUT">เบิกออก (OUT)</option>
                <option value="RETURN">คืนคลัง (RETURN)</option>
                <option value="ADJUST">ปรับยอดนับ (ADJUST)</option>
              </select>
            </div>
            <div className="flex-1 min-w-[200px]">
              <label className="block text-[11px] font-bold text-slate-500 mb-1">ค้นหา</label>
              <input
                value={ledgerQ}
                onChange={(e) => setLedgerQ(e.target.value)}
                placeholder="เลขที่ STK, รหัสอุปกรณ์, เลข PO, ชื่อโปรเจกต์..."
                className="w-full px-3 py-1.5 rounded-xl border border-slate-300 text-xs"
              />
            </div>
            <button
              type="button"
              onClick={() => void loadLedger()}
              className="px-4 py-1.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold"
            >
              ค้นหา
            </button>
            {canSeeCost && (
              <a
                href={`/api/erp/inventory/export?type=ledger&from=${ledgerFrom}&to=${ledgerTo}`}
                download
                className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-xl bg-emerald-50 hover:bg-emerald-100 border border-emerald-200 text-emerald-800 text-xs font-bold"
              >
                <Download className="w-3.5 h-3.5" />
                ส่งออก Stock Card (CSV)
              </a>
            )}
          </div>

          <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
            <table className="w-full text-xs">
              <thead className="bg-slate-50 border-b border-slate-200 text-left font-bold text-slate-600">
                <tr>
                  <th className="px-3 py-3">วันที่ / เลขที่</th>
                  <th className="px-3 py-3">ประเภท</th>
                  <th className="px-3 py-3">อุปกรณ์</th>
                  <th className="px-3 py-3 text-right">เปลี่ยนแปลง</th>
                  <th className="px-3 py-3 text-right">ก่อน → คงเหลือ</th>
                  <th className="px-3 py-3">อ้างอิง (PO / โปรเจกต์)</th>
                  <th className="px-3 py-3">ผู้ทำรายการ / หมายเหตุ</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {ledgerLoading ? (
                  <tr>
                    <td colSpan={7} className="px-4 py-10 text-center text-slate-400">
                      กำลังโหลดประวัติ Stock Card...
                    </td>
                  </tr>
                ) : txns.length === 0 ? (
                  <tr>
                    <td colSpan={7} className="px-4 py-12 text-center text-slate-400">
                      ยังไม่มีประวัติเคลื่อนไหวสต็อกในช่วงวันที่เลือก
                    </td>
                  </tr>
                ) : (
                  txns.map((tx) => {
                    const badge = TXN_TYPE_BADGE[tx.txnType] || TXN_TYPE_BADGE.IN;
                    return (
                      <tr key={tx.id} className="hover:bg-slate-50/70">
                        <td className="px-3 py-2.5 whitespace-nowrap">
                          <p className="font-semibold text-slate-900">
                            {formatThaiDate(tx.transactedAt)}
                          </p>
                          <p className="font-mono text-[11px] text-slate-500">{tx.txnNumber}</p>
                        </td>
                        <td className="px-3 py-2.5">
                          <span className={`px-2 py-0.5 rounded-full border font-bold text-[10px] ${badge.cls}`}>
                            {badge.label}
                          </span>
                        </td>
                        <td className="px-3 py-2.5">
                          <p className="font-semibold text-slate-900">
                            <span className="font-mono text-blue-700 mr-1.5">
                              {tx.item?.skuCode}
                            </span>
                            {tx.item?.name}
                          </p>
                        </td>
                        <td
                          className={`px-3 py-2.5 text-right font-sans tabular-nums font-bold whitespace-nowrap ${
                            tx.qtyDelta > 0 ? "text-emerald-700" : "text-rose-600"
                          }`}
                        >
                          {tx.qtyDelta > 0 ? `+${tx.qtyDelta}` : tx.qtyDelta} {tx.item?.unit || ""}
                        </td>
                        <td className="px-3 py-2.5 text-right font-sans tabular-nums whitespace-nowrap text-slate-600">
                          {tx.qtyBefore} → <strong className="text-slate-900">{tx.qtyAfter}</strong>
                        </td>
                        <td className="px-3 py-2.5">
                          <p className="text-[11px] text-slate-500">
                            {REF_TYPE_LABEL[tx.refType] || tx.refType}
                          </p>
                          {tx.refType === "PO" && tx.refId ? (
                            canSeeCost ? (
                              <Link
                                href={`/erp/sales/${tx.refId}`}
                                className="font-semibold text-blue-700 hover:underline"
                              >
                                {tx.refNumber || "เปิดใบ PO"}
                              </Link>
                            ) : (
                              <span className="font-semibold text-slate-700">
                                {tx.refNumber || "ใบสั่งซื้อ PO"}
                              </span>
                            )
                          ) : tx.refType === "PROJECT" && tx.refId ? (
                            <Link
                              href={`/erp/projects/${tx.refId}`}
                              className="font-semibold text-blue-700 hover:underline"
                            >
                              {tx.refNumber || "เปิดโปรเจกต์"}
                            </Link>
                          ) : (
                            <span className="text-slate-700">{tx.refNumber || "—"}</span>
                          )}
                        </td>
                        <td className="px-3 py-2.5 text-slate-600">
                          <p className="font-medium text-slate-800">{tx.actorName || "-"}</p>
                          {tx.note && <p className="text-[11px] text-slate-500">{tx.note}</p>}
                        </td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* QUICK MOVEMENT MODAL */}
      {moveModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/60 flex items-center justify-center p-4">
          <form
            onSubmit={handleMoveSubmit}
            className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-md overflow-hidden"
          >
            <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between bg-slate-50">
              <div>
                <h3 className="text-sm font-bold text-slate-900">
                  {moveModal.txnType === "IN"
                    ? "รับอุปกรณ์เข้าสต็อก (+IN)"
                    : moveModal.txnType === "OUT"
                    ? "เบิกอุปกรณ์ออกจากสต็อก (-OUT)"
                    : moveModal.txnType === "RETURN"
                    ? "รับคืนอุปกรณ์เข้าคลัง (+RETURN)"
                    : "ตรวจนับ / ปรับยอดสต็อก (ADJUST)"}
                </h3>
                <p className="text-xs text-slate-500 mt-0.5">
                  {moveModal.item.skuCode} · {moveModal.item.name}
                </p>
              </div>
              <button
                type="button"
                onClick={() => {
                  setMoveModal(null);
                  setError("");
                }}
                className="p-1 rounded-lg text-slate-400 hover:text-slate-700"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="p-5 space-y-4">
              {error && (
                <div className="rounded-xl bg-red-50 border border-red-200 px-3 py-2 text-xs font-semibold text-red-700">
                  {error}
                </div>
              )}
              <div className="rounded-xl bg-slate-50 border border-slate-200 p-3 flex items-center justify-between text-xs">
                <span className="text-slate-600">ยอดคงเหลือปัจจุบัน</span>
                <span className="text-base font-bold text-slate-900 font-sans tabular-nums">
                  {moveModal.item.qtyOnHand} {moveModal.item.unit}
                </span>
              </div>

              {moveModal.txnType === "ADJUST" ? (
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    ยอดนับจริงใหม่ ({moveModal.item.unit}) *
                  </label>
                  <input
                    type="number"
                    step="any"
                    required
                    value={moveTargetQty}
                    onChange={(e) => setMoveTargetQty(Number(e.target.value) || 0)}
                    className="w-full px-3 py-2.5 rounded-xl border border-amber-300 bg-amber-50/40 text-right text-lg font-bold font-sans tabular-nums"
                  />
                  <p className="text-xs text-slate-500 mt-1 font-sans tabular-nums">
                    ส่วนต่างที่จะบันทึก:{" "}
                    <strong>
                      {round2(moveTargetQty - moveModal.item.qtyOnHand) >= 0 ? "+" : ""}
                      {round2(moveTargetQty - moveModal.item.qtyOnHand)} {moveModal.item.unit}
                    </strong>
                  </p>
                </div>
              ) : (
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    จำนวน ({moveModal.item.unit}) *
                  </label>
                  <input
                    type="number"
                    step="any"
                    min="0.01"
                    required
                    value={moveQty}
                    onChange={(e) => setMoveQty(Math.max(0, Number(e.target.value) || 0))}
                    className="w-full px-3 py-2.5 rounded-xl border border-slate-300 text-right text-lg font-bold font-sans tabular-nums"
                  />
                  <p className="text-xs text-slate-500 mt-1 font-sans tabular-nums">
                    ยอดคงเหลือหลังทำรายการ:{" "}
                    <strong>
                      {round2(
                        moveModal.item.qtyOnHand +
                          (moveModal.txnType === "OUT" ? -moveQty : moveQty)
                      )}{" "}
                      {moveModal.item.unit}
                    </strong>
                  </p>
                </div>
              )}

              {canSeeCost && moveModal.txnType === "IN" && (
                <div className="space-y-2">
                  <div>
                    <label className="block text-xs font-semibold text-slate-600 mb-1">
                      ราคาต้นทุนรับเข้า (บาท/{moveModal.item.unit})
                    </label>
                    <input
                      type="number"
                      step="0.01"
                      min="0"
                      value={moveUnitCost}
                      onChange={(e) => setMoveUnitCost(Math.max(0, Number(e.target.value) || 0))}
                      className="w-full px-3 py-2 rounded-xl border border-slate-300 text-right text-sm font-sans tabular-nums"
                    />
                  </div>
                  <label className="inline-flex items-center gap-2 text-xs text-slate-700 cursor-pointer">
                    <input
                      type="checkbox"
                      checked={moveUpdateCost}
                      onChange={(e) => setMoveUpdateCost(e.target.checked)}
                      className="rounded border-slate-300"
                    />
                    อัปเดตราคาต้นทุนประจำรายการนี้ด้วย
                  </label>
                </div>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">วันที่</label>
                  <input
                    type="date"
                    value={moveDate}
                    onChange={(e) => setMoveDate(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">หมายเหตุ</label>
                  <input
                    value={moveNote}
                    onChange={(e) => setMoveNote(e.target.value)}
                    placeholder="เช่น ซื้อหน้าร้าน / ช่างเบิกซ่อม"
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
              </div>
            </div>
            <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => {
                  setMoveModal(null);
                  setError("");
                }}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-slate-200"
              >
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={moveBusy}
                className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold"
              >
                {moveBusy ? "กำลังบันทึก..." : "ยืนยันบันทึกสต็อก"}
              </button>
            </div>
          </form>
        </div>
      )}

      {/* ADD / EDIT SKU MODAL */}
      {skuModal && (
        <div className="fixed inset-0 z-50 bg-slate-900/60 flex items-center justify-center p-4 overflow-y-auto">
          <form
            onSubmit={handleSkuSubmit}
            className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-lg overflow-hidden"
          >
            <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between bg-slate-50">
              <h3 className="text-sm font-bold text-slate-900">
                {skuModal.mode === "EDIT"
                  ? `แก้ไขอุปกรณ์ — ${skuModal.item?.skuCode}`
                  : "เพิ่มอุปกรณ์ใหม่เข้าคลังสต็อก"}
              </h3>
              <button
                type="button"
                onClick={() => {
                  setSkuModal(null);
                  setError("");
                }}
                className="p-1 rounded-lg text-slate-400 hover:text-slate-700"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="p-5 space-y-3 text-sm">
              {error && (
                <div className="rounded-xl bg-red-50 border border-red-200 px-3 py-2 text-xs font-semibold text-red-700">
                  {error}
                </div>
              )}

              {/* Photo Upload & Reset Box */}
              <div className="rounded-xl border border-slate-200 bg-slate-50/80 p-3 flex items-center gap-3.5">
                <div className="w-16 h-16 rounded-xl border border-slate-200 bg-white flex items-center justify-center shrink-0 overflow-hidden p-1 shadow-2xs">
                  {skuImageUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img
                      src={skuImageUrl}
                      alt={skuName || skuCode || "รูปอุปกรณ์"}
                      data-zoomable="true"
                      data-zoom-title={`${skuCode || "SKU"} · ${skuName || "รูปอุปกรณ์"}`}
                      className="w-full h-full object-contain cursor-zoom-in"
                    />
                  ) : (
                    <Package className="w-6 h-6 text-slate-300" />
                  )}
                </div>
                <div className="min-w-0 flex-1 space-y-1.5">
                  <div className="flex items-center gap-2 flex-wrap">
                    <span className="text-xs font-bold text-slate-700">รูปภาพอุปกรณ์</span>
                    {skuImageUrl.startsWith("data:image/") && (
                      <span className="px-1.5 py-0.5 rounded bg-blue-100 text-blue-800 text-[10px] font-bold">
                        รูปที่เปลี่ยนเอง (ซิงค์เข้าแอปอัตโนมัติ)
                      </span>
                    )}
                  </div>
                  <input
                    ref={skuFileInputRef}
                    type="file"
                    accept="image/jpeg,image/png,image/webp"
                    onChange={handleSkuPhotoPick}
                    className="hidden"
                  />
                  <div className="flex flex-wrap items-center gap-1.5">
                    <button
                      type="button"
                      disabled={skuImageBusy}
                      onClick={() => skuFileInputRef.current?.click()}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold shadow-2xs disabled:opacity-60"
                    >
                      <ImagePlus className="w-3.5 h-3.5" />
                      {skuImageBusy ? "กำลังย่อรูป..." : "เลือกรูปใหม่จากเครื่อง"}
                    </button>
                    {skuModal.mode === "EDIT" &&
                      skuModal.item?.defaultImageUrl &&
                      skuImageUrl !== skuModal.item.defaultImageUrl && (
                        <button
                          type="button"
                          onClick={() => setSkuImageUrl(skuModal.item?.defaultImageUrl || "")}
                          className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-white border border-slate-300 hover:bg-slate-100 text-slate-700 text-xs font-semibold"
                        >
                          <RotateCcw className="w-3 h-3" />
                          คืนค่ารูปมาตรฐาน
                        </button>
                      )}
                    {skuImageUrl && !skuModal.item?.defaultImageUrl && (
                      <button
                        type="button"
                        onClick={() => setSkuImageUrl("")}
                        className="px-2.5 py-1.5 rounded-lg bg-white border border-slate-300 hover:bg-red-50 text-red-600 text-xs font-semibold"
                      >
                        นำรูปออก
                      </button>
                    )}
                  </div>
                </div>
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    รหัสอุปกรณ์ (SKU) {skuModal.mode === "CREATE" ? "(เว้นว่าง = รันอัตโนมัติ)" : "*"}
                  </label>
                  <input
                    value={skuCode}
                    required={skuModal.mode === "EDIT"}
                    disabled={skuModal.mode === "EDIT" && !skuModal.item?.isCustom}
                    onChange={(e) => setSkuCode(e.target.value)}
                    placeholder="เช่น HW-001"
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 font-mono text-sm disabled:bg-slate-100 disabled:text-slate-500"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">ยี่ห้อ</label>
                  <input
                    value={skuBrand}
                    onChange={(e) => setSkuBrand(e.target.value)}
                    placeholder="ชุดท้องตลาด / ALUMET / VVP / RP / ทั่วไป"
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  ชื่อรายการอุปกรณ์ *
                </label>
                <input
                  required
                  value={skuName}
                  onChange={(e) => setSkuName(e.target.value)}
                  placeholder="เช่น มือจับล็อกบานเลื่อน สีดำ"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">หมวดหมู่</label>
                  <input
                    value={skuSubCat}
                    onChange={(e) => setSkuSubCat(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">สี / สเปก</label>
                  <input
                    value={skuColor}
                    onChange={(e) => setSkuColor(e.target.value)}
                    placeholder="ขาว, ดำ"
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">หน่วยนับ</label>
                  <input
                    value={skuUnit}
                    onChange={(e) => setSkuUnit(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    ราคาต้นทุน (บาท)
                  </label>
                  <input
                    type="number"
                    step="0.01"
                    min="0"
                    value={skuCost}
                    onChange={(e) => setSkuCost(Math.max(0, Number(e.target.value) || 0))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-right font-sans tabular-nums"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    จุดแจ้งเตือนใกล้หมด (Min)
                  </label>
                  <input
                    type="number"
                    step="1"
                    min="0"
                    value={skuMinStock}
                    onChange={(e) => setSkuMinStock(Math.max(0, Number(e.target.value) || 0))}
                    className="w-full px-3 py-2 rounded-xl border border-amber-300 bg-amber-50/40 text-right font-sans tabular-nums font-bold"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    ตำแหน่งชั้นเก็บ
                  </label>
                  <input
                    value={skuLocation}
                    onChange={(e) => setSkuLocation(e.target.value)}
                    placeholder="เช่น ชั้น A-2"
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
              </div>

              {skuModal.mode === "CREATE" && (
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">
                    ยอดคงเหลือยกมาเริ่มต้น (ถ้ามีของอยู่แล้วในร้าน)
                  </label>
                  <input
                    type="number"
                    step="any"
                    value={skuInitialQty}
                    onChange={(e) => setSkuInitialQty(Number(e.target.value) || 0)}
                    className="w-full px-3 py-2 rounded-xl border border-emerald-300 bg-emerald-50/40 text-right font-sans tabular-nums font-bold"
                  />
                </div>
              )}

              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">หมายเหตุ</label>
                <input
                  value={skuNote}
                  onChange={(e) => setSkuNote(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            </div>
            <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50 flex items-center justify-between gap-2">
              {skuModal.mode === "EDIT" && skuModal.item?.isCustom ? (
                <button
                  type="button"
                  onClick={() => void handleDeleteSku(skuModal.item!)}
                  className="inline-flex items-center gap-1 text-xs font-semibold text-red-600 hover:bg-red-50 px-2.5 py-1.5 rounded-lg"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                  ลบรายการนี้
                </button>
              ) : (
                <span />
              )}
              <div className="flex gap-2">
                <button
                  type="button"
                  onClick={() => {
                    setSkuModal(null);
                    setError("");
                  }}
                  className="px-4 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-slate-200"
                >
                  ยกเลิก
                </button>
                <button
                  type="submit"
                  disabled={skuBusy}
                  className="px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold"
                >
                  {skuBusy ? "กำลังบันทึก..." : "บันทึก"}
                </button>
              </div>
            </div>
          </form>
        </div>
      )}

      {/* SINGLE-ITEM STOCK CARD DRAWER */}
      {cardDrawer && (
        <div className="fixed inset-0 z-50 bg-slate-900/50 flex justify-end">
          <div className="bg-white w-full max-w-xl h-full flex flex-col shadow-2xl">
            <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between gap-3">
              <div className="flex items-center gap-3 min-w-0">
                {cardDrawer.item.imageUrl ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={cardDrawer.item.imageUrl}
                    alt={cardDrawer.item.name}
                    data-zoomable="true"
                    data-zoom-title={`${cardDrawer.item.skuCode} · ${cardDrawer.item.name}`}
                    data-zoom-subtitle={`${cardDrawer.item.brand === "MARKET" ? "ชุดท้องตลาด" : cardDrawer.item.brand} · ${cardDrawer.item.subCategory}`}
                    title="คลิกเพื่อขยายดูรูปใหญ่"
                    className="w-11 h-11 rounded-lg border border-slate-200 hover:border-blue-500 bg-white object-contain p-0.5 shrink-0 cursor-zoom-in"
                  />
                ) : (
                  <div className="w-11 h-11 rounded-lg border border-slate-200 bg-slate-50 flex items-center justify-center shrink-0">
                    <Package className="w-5 h-5 text-slate-400" />
                  </div>
                )}
                <div className="min-w-0">
                  <p className="font-mono text-xs font-bold text-blue-700">
                    {cardDrawer.item.skuCode} · {cardDrawer.item.brand === "MARKET" ? "ชุดท้องตลาด" : cardDrawer.item.brand}
                  </p>
                  <h3 className="text-sm font-bold text-slate-900 truncate">
                    {cardDrawer.item.name}
                  </h3>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setCardDrawer(null)}
                className="p-1.5 rounded-lg text-slate-400 hover:bg-slate-100"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="p-4 border-b border-slate-100 bg-slate-50 flex flex-wrap items-center justify-between gap-3">
              <div>
                <p className="text-[11px] text-slate-500">คงเหลือปัจจุบัน</p>
                <p className="text-xl font-bold text-slate-900 font-sans tabular-nums">
                  {cardDrawer.item.qtyOnHand} {cardDrawer.item.unit}
                  {cardDrawer.item.minStock > 0 && (
                    <span className="ml-2 text-xs font-normal text-slate-500">
                      (จุดเตือน ≤ {cardDrawer.item.minStock})
                    </span>
                  )}
                </p>
              </div>
              <div className="flex items-center gap-1.5">
                {canSeeCost && (
                  <button
                    type="button"
                    onClick={() => {
                      const it = cardDrawer.item;
                      setCardDrawer(null);
                      openMoveModal(it, "IN");
                    }}
                    className="px-3 py-1.5 rounded-lg bg-emerald-600 text-white text-xs font-bold"
                  >
                    + รับเข้า
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => {
                    const it = cardDrawer.item;
                    setCardDrawer(null);
                    openMoveModal(it, "OUT");
                  }}
                  className="px-3 py-1.5 rounded-lg bg-rose-600 text-white text-xs font-bold"
                >
                  - เบิกออก
                </button>
                <button
                  type="button"
                  onClick={() => {
                    const it = cardDrawer.item;
                    setCardDrawer(null);
                    openMoveModal(it, "RETURN");
                  }}
                  className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-teal-600 text-white text-xs font-bold"
                >
                  <RotateCcw className="w-3 h-3" />
                  คืน
                </button>
                {canSeeCost && (
                  <button
                    type="button"
                    onClick={() => {
                      const it = cardDrawer.item;
                      setCardDrawer(null);
                      openEditSku(it);
                    }}
                    className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-white border border-slate-300 hover:bg-blue-50 text-slate-700 hover:text-blue-700 text-xs font-bold"
                    title="แก้ไขข้อมูล / เปลี่ยนรูปอุปกรณ์"
                  >
                    <Edit3 className="w-3.5 h-3.5" />
                    แก้ไข/รูป
                  </button>
                )}
                {canSeeCost && (
                  <a
                    href={`/api/erp/inventory/export?type=ledger&itemId=${encodeURIComponent(
                      cardDrawer.item.id
                    )}`}
                    download
                    className="p-1.5 rounded-lg bg-white border border-slate-300 text-slate-700"
                    title="ส่งออก Stock Card รายการนี้ (CSV)"
                  >
                    <Download className="w-4 h-4" />
                  </a>
                )}
              </div>
            </div>

            <div className="flex-1 overflow-y-auto p-4 space-y-2">
              <p className="text-xs font-bold text-slate-500 uppercase tracking-wider">
                ประวัติ Stock Card ({cardDrawer.txns.length} รายการล่าสุด)
              </p>
              {cardDrawer.loading ? (
                <p className="py-10 text-center text-xs text-slate-400">กำลังโหลด...</p>
              ) : cardDrawer.error ? (
                <p className="py-10 text-center text-xs font-semibold text-red-600">{cardDrawer.error}</p>
              ) : cardDrawer.txns.length === 0 ? (
                <p className="py-10 text-center text-xs text-slate-400">
                  ยังไม่มีประวัติการรับเข้า–เบิกออกสำหรับรายการนี้
                </p>
              ) : (
                cardDrawer.txns.map((tx) => {
                  const badge = TXN_TYPE_BADGE[tx.txnType] || TXN_TYPE_BADGE.IN;
                  return (
                    <div
                      key={tx.id}
                      className="rounded-xl border border-slate-200 p-3 flex items-start justify-between gap-3 text-xs"
                    >
                      <div className="space-y-0.5 min-w-0">
                        <div className="flex items-center gap-1.5">
                          <span className={`px-2 py-0.5 rounded-full border font-bold text-[10px] ${badge.cls}`}>
                            {badge.label}
                          </span>
                          <span className="font-mono text-[11px] text-slate-500">
                            {tx.txnNumber}
                          </span>
                          <span className="text-slate-400">· {formatThaiDate(tx.transactedAt)}</span>
                        </div>
                        <p className="text-slate-700 font-medium">
                          {REF_TYPE_LABEL[tx.refType] || tx.refType}
                          {tx.refNumber ? `: ${tx.refNumber}` : ""}
                        </p>
                        {(tx.note || tx.actorName) && (
                          <p className="text-[11px] text-slate-500">
                            {tx.actorName ? `โดย ${tx.actorName}` : ""}
                            {tx.note ? ` · ${tx.note}` : ""}
                          </p>
                        )}
                      </div>
                      <div className="text-right font-sans tabular-nums shrink-0">
                        <p
                          className={`text-sm font-bold ${
                            tx.qtyDelta > 0 ? "text-emerald-700" : "text-rose-600"
                          }`}
                        >
                          {tx.qtyDelta > 0 ? `+${tx.qtyDelta}` : tx.qtyDelta}
                        </p>
                        <p className="text-[11px] text-slate-500">
                          {tx.qtyBefore} → <strong>{tx.qtyAfter}</strong>
                        </p>
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          </div>
        </div>
      )}

      {/* PO RECEIVE & PROJECT ISSUE MODALS */}
      {showPoModal && (
        <PoReceiveStockModal
          onClose={() => setShowPoModal(false)}
          onSuccess={(msg) => {
            setShowPoModal(false);
            notify(msg);
            void loadInventory();
            if (tab === "LEDGER") void loadLedger();
          }}
        />
      )}

      {showProjModal && (
        <ProjectIssueStockModal
          onClose={() => setShowProjModal(false)}
          onSuccess={(msg) => {
            setShowProjModal(false);
            notify(msg);
            void loadInventory();
            if (tab === "LEDGER") void loadLedger();
          }}
        />
      )}
    </div>
  );
}
