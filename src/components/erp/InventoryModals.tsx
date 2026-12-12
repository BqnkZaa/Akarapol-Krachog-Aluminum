"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import {
  X,
  Search,
  Package,
  PackagePlus,
  PackageMinus,
  RotateCcw,
  AlertTriangle,
  CheckCircle2,
  Plus,
  Check,
} from "lucide-react";
import { formatMoney, round2 } from "@/lib/erp-calc";
import { todayBangkokIso } from "@/lib/bangkok-date";

export interface InventoryItemDto {
  id: string;
  skuCode: string;
  rateKey: string;
  name: string;
  brand: string;
  subCategory: string;
  colorNote: string;
  unit: string;
  unitCost: number;
  qtyOnHand: number;
  minStock: number;
  location: string;
  imageUrl: string;
  defaultImageUrl?: string;
  isCustom: boolean;
  isActive: boolean;
  note: string;
  isLowStock?: boolean;
  suggestedReorderQty?: number;
  stockValue?: number;
}

interface PoOption {
  id: string;
  docNumber: string;
  customerName: string;
  issueDate: string;
  grandTotal: number;
  status: string;
}

interface ProjectOption {
  id: string;
  name: string;
  customerName: string;
  status: string;
}

interface PoReceiveLineState {
  key: string;
  itemCode: string;
  description: string;
  orderedQty: number;
  unit: string;
  unitPrice: number;
  alreadyReceivedQty: number;
  matchType: "CODE" | "NAME" | "NONE";
  selected: boolean;
  itemId: string;
  createNew: boolean;
  newSkuCode: string;
  receiveQty: number;
  unitCost: number;
}

interface ProjectIssueLineState {
  key: string;
  code: string;
  name: string;
  requiredQty: number;
  unit: string;
  hasNumericQty: boolean;
  refCodes: string[];
  matchType: "CODE" | "NAME" | "NONE";
  alreadyIssuedQty: number;
  selected: boolean;
  itemId: string;
  createNew: boolean;
  newSkuCode: string;
  issueQty: number;
}

// =============================================================================
// 1. PO Receive Stock Modal (รับอุปกรณ์เข้าสต็อกจากใบสั่งซื้อ PO)
// =============================================================================
export function PoReceiveStockModal({
  initialPoId,
  onClose,
  onSuccess,
}: {
  initialPoId?: string;
  onClose: () => void;
  onSuccess: (msg: string) => void;
}) {
  const [poList, setPoList] = useState<PoOption[]>([]);
  const [selectedPoId, setSelectedPoId] = useState(initialPoId || "");
  const [inventory, setInventory] = useState<InventoryItemDto[]>([]);
  const [poInfo, setPoInfo] = useState<{
    id: string;
    docNumber: string;
    customerName: string;
    issueDate: string;
    projectName: string;
  } | null>(null);
  const [priorCount, setPriorCount] = useState(0);
  const [lines, setLines] = useState<PoReceiveLineState[]>([]);
  const [transactedAt, setTransactedAt] = useState(todayBangkokIso);
  const [updateUnitCost, setUpdateUnitCost] = useState(true);
  const [note, setNote] = useState("");
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    async function init() {
      try {
        const [invRes, poRes] = await Promise.all([
          fetch("/api/erp/inventory"),
          initialPoId ? Promise.resolve(null) : fetch("/api/erp/documents?group=PO"),
        ]);
        if (!active) return;
        if (invRes.ok) {
          const d = await invRes.json();
          if (!active) return;
          setInventory(d.items || []);
        } else {
          const d = await invRes.json().catch(() => ({}));
          if (!active) return;
          setError(d.error || "ไม่สามารถโหลดรายการคลังอุปกรณ์ได้");
        }
        if (poRes) {
          if (poRes.ok) {
            const d = await poRes.json();
            if (!active) return;
            const docs = ((d.documents || []) as PoOption[]).filter(
              (x) => x.status !== "CANCELLED"
            );
            setPoList(docs);
            if (!initialPoId && docs.length > 0) {
              setSelectedPoId(docs[0].id);
            } else if (!initialPoId) {
              setLoading(false);
            }
          } else {
            const d = await poRes.json().catch(() => ({}));
            if (!active) return;
            setError(d.error || "ไม่สามารถโหลดรายการใบสั่งซื้อ (PO) ได้");
            setLoading(false);
          }
        }
      } catch {
        if (!active) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      }
    }
    void init();
    return () => {
      active = false;
    };
  }, [initialPoId]);

  useEffect(() => {
    if (!selectedPoId) return;
    let active = true;
    fetch(`/api/erp/inventory/receive-po?poId=${encodeURIComponent(selectedPoId)}`)
      .then((r) => r.json().then((data) => ({ ok: r.ok, data })))
      .then(({ ok, data }) => {
        if (!active) return;
        if (!ok) {
          setError(data.error || "ไม่สามารถโหลดรายการในใบ PO ได้");
          setLines([]);
          setPoInfo(null);
          setLoading(false);
          return;
        }
        setError("");
        setPoInfo(data.po);
        setPriorCount(Array.isArray(data.priorTransactions) ? data.priorTransactions.length : 0);
        const mapped: PoReceiveLineState[] = (data.lines || []).map(
          (l: Record<string, unknown>, idx: number) => {
            const matchedId = String(l.matchedItemId || "");
            const ordered = Number(l.quantity) || 0;
            const prevRec = Number(l.priorReceivedQty ?? l.alreadyReceivedQty) || 0;
            const remain = Math.max(0, round2(ordered - prevRec));
            const rawCode = String(l.itemCode || "").trim();
            const isAutoSelectable = Boolean(matchedId);
            return {
              key: String(l.poItemId ?? l.lineId ?? idx),
              itemCode: rawCode,
              description: String(l.description || ""),
              orderedQty: ordered,
              unit: String(l.unit || "ชิ้น"),
              unitPrice: Number(l.unitPrice) || 0,
              alreadyReceivedQty: prevRec,
              matchType: (l.matchType as "CODE" | "NAME" | "NONE") || "NONE",
              selected: isAutoSelectable && remain > 0,
              itemId: matchedId,
              createNew: !matchedId,
              newSkuCode: rawCode && !["ALU", "GLS", "HW", "01", "02", "03"].includes(rawCode) ? rawCode : "",
              receiveQty: remain,
              unitCost: Number(l.unitPrice) || 0,
            };
          }
        );
        setLines(mapped);
        setLoading(false);
      })
      .catch(() => {
        if (active) {
          setError("เชื่อมต่อเซิร์ฟเวอร์ไม่สำเร็จ");
          setLoading(false);
        }
      });
    return () => {
      active = false;
    };
  }, [selectedPoId]);

  const inventoryById = useMemo(() => {
    const m = new Map<string, InventoryItemDto>();
    for (const it of inventory) m.set(it.id, it);
    return m;
  }, [inventory]);

  function updateLine(idx: number, patch: Partial<PoReceiveLineState>) {
    setLines((prev) => prev.map((l, i) => (i === idx ? { ...l, ...patch } : l)));
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!selectedPoId || submitting) return;
    const activeLines = lines.filter((l) => l.selected && l.receiveQty > 0);
    if (activeLines.length === 0) {
      setError("กรุณาเลือกอย่างน้อย 1 รายการที่มีจำนวนรับเข้ามากกว่า 0");
      return;
    }
    setSubmitting(true);
    setError("");
    try {
      const res = await fetch("/api/erp/inventory/receive-po", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          poId: selectedPoId,
          transactedAt,
          note: note.trim(),
          updateUnitCost,
          lines: activeLines.map((l) => ({
            itemId: l.itemId || undefined,
            createNew: !l.itemId && l.createNew,
            skuCode: l.newSkuCode.trim() || undefined,
            name: l.description,
            unit: l.unit,
            qty: l.receiveQty,
            unitCost: l.unitCost,
          })),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกรับของเข้าสต็อกไม่สำเร็จ");
        return;
      }
      onSuccess(`รับอุปกรณ์เข้าสต็อกจาก ${d.poNumber || poInfo?.docNumber || "PO"} สำเร็จ ${d.count} รายการ`);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSubmitting(false);
    }
  }

  const selectedCount = lines.filter((l) => l.selected && l.receiveQty > 0).length;

  return (
    <div className="fixed inset-0 z-50 bg-slate-900/60 backdrop-blur-[1px] flex items-center justify-center p-3 sm:p-5 overflow-y-auto">
      <div className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-4xl max-h-[92vh] flex flex-col overflow-hidden">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between gap-3 bg-emerald-50/70">
          <div className="flex items-center gap-2.5">
            <div className="w-9 h-9 rounded-xl bg-emerald-600 text-white flex items-center justify-center shrink-0">
              <PackagePlus className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-base font-bold text-slate-900">
                รับอุปกรณ์เข้าสต็อกจากใบสั่งซื้อ (PO)
              </h2>
              <p className="text-xs text-slate-600">
                {poInfo
                  ? `${poInfo.docNumber} · ${poInfo.customerName}`
                  : "เลือกใบสั่งซื้อ PO ที่ต้องการรับของเข้าคลัง"}
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg text-slate-500 hover:bg-white hover:text-slate-900"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="flex-1 flex flex-col min-h-0">
          <div className="flex-1 overflow-y-auto p-5 space-y-4">
            {!initialPoId && (
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  เลือกใบสั่งซื้อ (PO)
                </label>
                {poList.length === 0 && !loading ? (
                  <p className="text-sm text-slate-500 bg-slate-50 rounded-xl p-3 border border-slate-200">
                    ยังไม่มีใบสั่งซื้อ (PO) ในระบบ — สามารถสร้างใบ PO จากหน้าใบสั่งซื้อหรือปุ่มออก PO ของใกล้หมดได้ครับ
                  </p>
                ) : (
                  <select
                    value={selectedPoId}
                    onChange={(e) => {
                      setLoading(true);
                      setError("");
                      setSelectedPoId(e.target.value);
                    }}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white font-semibold"
                  >
                    {poList.map((po) => (
                      <option key={po.id} value={po.id}>
                        {po.docNumber} — {po.customerName} ({po.issueDate}) · ฿{formatMoney(po.grandTotal)}
                      </option>
                    ))}
                  </select>
                )}
              </div>
            )}

            {priorCount > 0 && (
              <div className="flex items-start gap-2.5 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-900">
                <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                <div>
                  <p className="font-bold">
                    ใบ PO นี้เคยรับของเข้าสต็อกแล้ว ({priorCount} รายการเคลื่อนไหว)
                  </p>
                  <p className="text-amber-800 mt-0.5">
                    ระบบหักยอดที่เคยรับไปแล้วให้อัตโนมัติ (สามารถติ๊กรับเพิ่มได้หากเป็นการทยอยส่งของ)
                  </p>
                </div>
              </div>
            )}

            {error && (
              <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-2.5 text-xs font-semibold text-red-700">
                {error}
              </div>
            )}

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  วันที่รับเข้าสต็อก
                </label>
                <input
                  type="date"
                  value={transactedAt}
                  onChange={(e) => setTransactedAt(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
              <div className="sm:col-span-2">
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  หมายเหตุ / เลขที่ใบส่งของร้านค้า
                </label>
                <input
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                  placeholder="เช่น รับครบตามบิลส่งของเลขที่ INV-001"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            </div>

            <label className="inline-flex items-center gap-2 text-xs font-semibold text-slate-700 cursor-pointer">
              <input
                type="checkbox"
                checked={updateUnitCost}
                onChange={(e) => setUpdateUnitCost(e.target.checked)}
                className="rounded border-slate-300"
              />
              อัปเดตราคาต้นทุน/หน่วยล่าสุดในคลังตามราคาในใบ PO
            </label>

            {loading ? (
              <div className="py-10 text-center text-sm text-slate-400">
                กำลังโหลดรายการจากใบ PO...
              </div>
            ) : lines.length === 0 ? (
              <div className="py-8 text-center text-sm text-slate-400">
                ไม่พบรายการสินค้าในใบ PO นี้
              </div>
            ) : (
              <div className="border border-slate-200 rounded-xl overflow-x-auto">
                <table className="w-full text-xs">
                  <thead className="bg-slate-50 border-b border-slate-200 font-bold text-slate-600">
                    <tr>
                      <th className="p-2.5 text-center w-10">รับ</th>
                      <th className="p-2.5 text-left">รายการใน PO</th>
                      <th className="p-2.5 text-left min-w-[210px]">ผูกกับรหัสคลังอุปกรณ์</th>
                      <th className="p-2.5 text-right w-24">จำนวนรับ</th>
                      <th className="p-2.5 text-right w-28">ต้นทุน/หน่วย</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {lines.map((line, idx) => {
                      const matchedItem = line.itemId ? inventoryById.get(line.itemId) : null;
                      return (
                        <tr key={line.key} className={line.selected ? "bg-emerald-50/20" : "opacity-60"}>
                          <td className="p-2.5 text-center align-top">
                            <input
                              type="checkbox"
                              checked={line.selected}
                              onChange={(e) => updateLine(idx, { selected: e.target.checked })}
                              className="mt-1 rounded border-slate-300"
                            />
                          </td>
                          <td className="p-2.5 align-top">
                            <p className="font-semibold text-slate-900">
                              {line.itemCode && (
                                <span className="font-mono text-blue-700 mr-1.5">[{line.itemCode}]</span>
                              )}
                              {line.description}
                            </p>
                            <p className="text-[11px] text-slate-500 mt-0.5 font-sans tabular-nums">
                              สั่งซื้อ: {line.orderedQty} {line.unit}
                              {line.alreadyReceivedQty > 0 && (
                                <span className="text-emerald-700 font-semibold ml-2">
                                  · รับแล้ว {line.alreadyReceivedQty} {line.unit}
                                </span>
                              )}
                            </p>
                          </td>
                          <td className="p-2.5 align-top space-y-1.5">
                            <select
                              value={line.itemId || "__CREATE_NEW__"}
                              onChange={(e) => {
                                const val = e.target.value;
                                if (val === "__CREATE_NEW__") {
                                  updateLine(idx, { itemId: "", createNew: true });
                                } else {
                                  updateLine(idx, {
                                    itemId: val,
                                    createNew: false,
                                    selected: line.receiveQty > 0,
                                  });
                                }
                              }}
                              className="w-full px-2.5 py-1.5 rounded-lg border border-slate-300 bg-white text-xs"
                            >
                              <option value="__CREATE_NEW__">
                                + สร้างเป็นรหัสอุปกรณ์ใหม่ในคลังอัตโนมัติ
                              </option>
                              {inventory.map((inv) => (
                                <option key={inv.id} value={inv.id}>
                                  {inv.skuCode} · {inv.name} (คงเหลือ {inv.qtyOnHand})
                                </option>
                              ))}
                            </select>
                            {matchedItem ? (
                              <p className="text-[11px] text-emerald-700 font-sans tabular-nums">
                                คงเหลือปัจจุบัน {matchedItem.qtyOnHand} → หลังรับ{" "}
                                <strong>{round2(matchedItem.qtyOnHand + (line.selected ? line.receiveQty : 0))}</strong>{" "}
                                {matchedItem.unit}
                              </p>
                            ) : (
                              <input
                                value={line.newSkuCode}
                                onChange={(e) => updateLine(idx, { newSkuCode: e.target.value })}
                                placeholder="รหัส SKU ใหม่ (เว้นว่าง = รันอัตโนมัติ)"
                                className="w-full px-2 py-1 rounded-lg border border-amber-300 bg-amber-50/50 text-[11px] font-mono"
                              />
                            )}
                          </td>
                          <td className="p-2.5 align-top">
                            <input
                              type="number"
                              step="any"
                              min="0"
                              value={line.receiveQty}
                              onChange={(e) =>
                                updateLine(idx, {
                                  receiveQty: Math.max(0, Number(e.target.value) || 0),
                                })
                              }
                              className="w-full px-2 py-1.5 rounded-lg border border-slate-300 text-right font-sans tabular-nums font-bold"
                            />
                            <p className="text-[10px] text-slate-400 text-right mt-0.5">{line.unit}</p>
                          </td>
                          <td className="p-2.5 align-top">
                            <input
                              type="number"
                              step="0.01"
                              min="0"
                              value={line.unitCost}
                              onChange={(e) =>
                                updateLine(idx, {
                                  unitCost: Math.max(0, Number(e.target.value) || 0),
                                })
                              }
                              className="w-full px-2 py-1.5 rounded-lg border border-slate-300 text-right font-sans tabular-nums"
                            />
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50 flex items-center justify-between gap-3">
            <p className="text-xs font-semibold text-slate-600">
              เลือกแล้ว <span className="text-emerald-700 font-bold">{selectedCount}</span> รายการ
            </p>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-slate-200"
              >
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={submitting || selectedCount === 0}
                className="inline-flex items-center gap-1.5 px-5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white text-xs font-bold shadow-xs"
              >
                <CheckCircle2 className="w-4 h-4" />
                {submitting ? "กำลังบันทึก..." : `ยืนยันรับเข้าสต็อก (${selectedCount} รายการ)`}
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
}

// =============================================================================
// 2. Project Issue / Return Stock Modal (เบิกตัดสต็อก / คืนคลังตามโปรเจกต์ 1 คลิก)
// =============================================================================
export function ProjectIssueStockModal({
  initialProjectId,
  onClose,
  onSuccess,
}: {
  initialProjectId?: string;
  onClose: () => void;
  onSuccess: (msg: string) => void;
}) {
  const [projects, setProjects] = useState<ProjectOption[]>([]);
  const [selectedProjectId, setSelectedProjectId] = useState(initialProjectId || "");
  const [inventory, setInventory] = useState<InventoryItemDto[]>([]);
  const [projectInfo, setProjectInfo] = useState<{
    id: string;
    name: string;
    customerName: string;
  } | null>(null);
  const [priorTxns, setPriorTxns] = useState<
    Array<{ id: string; txnNumber: string; txnType: string; transactedAt: string }>
  >([]);
  const [canOffice, setCanOffice] = useState(false);
  const [mode, setMode] = useState<"OUT" | "RETURN">("OUT");
  const modeRef = useRef<"OUT" | "RETURN">("OUT");
  const [lines, setLines] = useState<ProjectIssueLineState[]>([]);
  const [transactedAt, setTransactedAt] = useState(todayBangkokIso);
  const [note, setNote] = useState("");
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    async function init() {
      try {
        const [invRes, projRes] = await Promise.all([
          fetch("/api/erp/inventory"),
          initialProjectId ? Promise.resolve(null) : fetch("/api/erp/projects"),
        ]);
        if (!active) return;
        if (invRes.ok) {
          const d = await invRes.json();
          if (!active) return;
          setInventory(d.items || []);
        } else {
          const d = await invRes.json().catch(() => ({}));
          if (!active) return;
          setError(d.error || "ไม่สามารถโหลดรายการคลังอุปกรณ์ได้");
        }
        if (projRes) {
          if (projRes.ok) {
            const d = await projRes.json();
            if (!active) return;
            const list = (d.projects || []) as ProjectOption[];
            setProjects(list);
            if (!initialProjectId && list.length > 0) {
              setSelectedProjectId(list[0].id);
            } else if (!initialProjectId) {
              setLoading(false);
            }
          } else {
            const d = await projRes.json().catch(() => ({}));
            if (!active) return;
            setError(d.error || "ไม่สามารถโหลดรายการโปรเจกต์ได้");
            setLoading(false);
          }
        }
      } catch {
        if (!active) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      }
    }
    void init();
    return () => {
      active = false;
    };
  }, [initialProjectId]);

  useEffect(() => {
    if (!selectedProjectId) return;
    let active = true;
    fetch(`/api/erp/inventory/issue-project?projectId=${encodeURIComponent(selectedProjectId)}`)
      .then((r) => r.json().then((data) => ({ ok: r.ok, data })))
      .then(({ ok, data }) => {
        if (!active) return;
        if (!ok) {
          setError(data.error || "ไม่สามารถโหลดรายการอุปกรณ์ของโปรเจกต์ได้");
          setLines([]);
          setProjectInfo(null);
          setLoading(false);
          return;
        }
        setError("");
        setProjectInfo(data.project);
        setPriorTxns(data.priorTransactions || []);
        const allowCreateNew = Boolean(data.canSeeCost);
        setCanOffice(allowCreateNew);
        const currentMode = modeRef.current;
        const mapped: ProjectIssueLineState[] = (data.lines || []).map(
          (l: Record<string, unknown>) => {
            const matchedId = String(l.matchedItemId || "");
            const reqQty = Number(l.qty ?? l.requiredQty) || 0;
            const prevIssued = Math.max(0, round2(Number(l.priorIssuedQty ?? l.alreadyIssuedQty) || 0));
            const remain = Math.max(0, round2(reqQty - prevIssued));
            const initialQty = currentMode === "RETURN" ? prevIssued : remain;
            const rawCode = String(l.code || "").trim();
            return {
              key: String(l.key || `${rawCode}-${l.name}`),
              code: rawCode,
              name: String(l.name || ""),
              requiredQty: reqQty,
              unit: String(l.unit || "ชิ้น"),
              hasNumericQty: Boolean(l.hasNumericQty),
              refCodes: Array.isArray(l.refCodes) ? (l.refCodes as string[]) : [],
              matchType: (l.matchType as "CODE" | "NAME" | "NONE") || "NONE",
              alreadyIssuedQty: prevIssued,
              selected: Boolean(matchedId) && initialQty > 0,
              itemId: matchedId,
              createNew: allowCreateNew && !matchedId,
              newSkuCode: rawCode,
              issueQty: initialQty,
            };
          }
        );
        setLines(mapped);
        setLoading(false);
      })
      .catch(() => {
        if (active) {
          setError("เชื่อมต่อเซิร์ฟเวอร์ไม่สำเร็จ");
          setLoading(false);
        }
      });
    return () => {
      active = false;
    };
  }, [selectedProjectId]);

  const inventoryById = useMemo(() => {
    const m = new Map<string, InventoryItemDto>();
    for (const it of inventory) m.set(it.id, it);
    return m;
  }, [inventory]);

  function computeLineForMode(
    line: ProjectIssueLineState,
    targetMode: "OUT" | "RETURN"
  ): ProjectIssueLineState {
    if (targetMode === "RETURN") {
      const returnQty = Math.max(0, round2(line.alreadyIssuedQty));
      return {
        ...line,
        issueQty: returnQty,
        selected: Boolean(line.itemId) && returnQty > 0,
      };
    }
    const remain = Math.max(0, round2(line.requiredQty - line.alreadyIssuedQty));
    return {
      ...line,
      issueQty: remain,
      selected: Boolean(line.itemId) && remain > 0,
    };
  }

  function handleModeChange(nextMode: "OUT" | "RETURN") {
    if (nextMode === mode) return;
    modeRef.current = nextMode;
    setMode(nextMode);
    setError("");
    setLines((prev) => prev.map((l) => computeLineForMode(l, nextMode)));
  }

  function updateLine(idx: number, patch: Partial<ProjectIssueLineState>) {
    setLines((prev) => prev.map((l, i) => (i === idx ? { ...l, ...patch } : l)));
  }

  function selectAllMatched() {
    setLines((prev) =>
      prev.map((l) => {
        const defaultQty =
          mode === "RETURN"
            ? Math.max(0, round2(l.alreadyIssuedQty))
            : Math.max(0, round2(l.requiredQty - l.alreadyIssuedQty));
        const effectiveQty = l.issueQty > 0 ? l.issueQty : defaultQty;
        const canSelect = Boolean(l.itemId) && effectiveQty > 0;
        return {
          ...l,
          issueQty: canSelect ? effectiveQty : l.issueQty,
          selected: canSelect,
        };
      })
    );
  }

  function selectAllWithAutoCreate() {
    setLines((prev) =>
      prev.map((l) => (l.issueQty > 0 ? { ...l, selected: true } : l))
    );
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!selectedProjectId || submitting) return;
    const activeLines = lines.filter((l) => l.selected && l.issueQty > 0);
    if (activeLines.length === 0) {
      setError("กรุณาเลือกอย่างน้อย 1 รายการที่มีจำนวนมากกว่า 0");
      return;
    }
    setSubmitting(true);
    setError("");
    try {
      const res = await fetch("/api/erp/inventory/issue-project", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          projectId: selectedProjectId,
          mode,
          transactedAt,
          note: note.trim(),
          lines: activeLines.map((l) => ({
            itemId: l.itemId || undefined,
            createNew: !l.itemId && l.createNew,
            skuCode: l.newSkuCode.trim() || undefined,
            name: l.name,
            unit: l.unit,
            qty: l.issueQty,
          })),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกเบิก/ตัดสต็อกไม่สำเร็จ");
        return;
      }
      onSuccess(
        mode === "RETURN"
          ? `รับคืนอุปกรณ์จากโปรเจกต์ "${d.projectName}" เข้าคลังแล้ว ${d.count} รายการ`
          : `เบิกตัดสต็อกสำหรับโปรเจกต์ "${d.projectName}" เรียบร้อยแล้ว ${d.count} รายการ`
      );
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSubmitting(false);
    }
  }

  const matchedCount = lines.filter((l) => Boolean(l.itemId)).length;
  const selectableMatchedCount = lines.filter((l) => {
    if (!l.itemId) return false;
    const defaultQty =
      mode === "RETURN"
        ? Math.max(0, round2(l.alreadyIssuedQty))
        : Math.max(0, round2(l.requiredQty - l.alreadyIssuedQty));
    return (l.issueQty > 0 ? l.issueQty : defaultQty) > 0;
  }).length;
  const unmatchedCount = lines.length - matchedCount;
  const selectedCount = lines.filter((l) => l.selected && l.issueQty > 0).length;

  return (
    <div className="fixed inset-0 z-50 bg-slate-900/60 backdrop-blur-[1px] flex items-center justify-center p-3 sm:p-5 overflow-y-auto">
      <div className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-5xl max-h-[92vh] flex flex-col overflow-hidden">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between gap-3 bg-blue-50/70">
          <div className="flex items-center gap-2.5">
            <div
              className={`w-9 h-9 rounded-xl text-white flex items-center justify-center shrink-0 ${
                mode === "RETURN" ? "bg-teal-600" : "bg-blue-700"
              }`}
            >
              {mode === "RETURN" ? (
                <RotateCcw className="w-5 h-5" />
              ) : (
                <PackageMinus className="w-5 h-5" />
              )}
            </div>
            <div>
              <h2 className="text-base font-bold text-slate-900">
                {mode === "RETURN"
                  ? "คืนอุปกรณ์เหลือเข้าคลังจากหน้างานโปรเจกต์"
                  : "เบิก / ตัดสต็อกอุปกรณ์ตามรายการถอดแบบโปรเจกต์ (1 คลิก)"}
              </h2>
              <p className="text-xs text-slate-600">
                {projectInfo
                  ? `${projectInfo.name}${projectInfo.customerName ? ` · ${projectInfo.customerName}` : ""}`
                  : "เลือกโปรเจกต์เพื่อดึงรายการอุปกรณ์ทั้งหมดมาตัดสต็อกอัตโนมัติ"}
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg text-slate-500 hover:bg-white hover:text-slate-900"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="flex-1 flex flex-col min-h-0">
          <div className="flex-1 overflow-y-auto p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="inline-flex rounded-xl bg-slate-100 p-1 text-xs font-semibold">
                <button
                  type="button"
                  onClick={() => handleModeChange("OUT")}
                  className={`px-3.5 py-1.5 rounded-lg transition-colors ${
                    mode === "OUT" ? "bg-blue-700 text-white shadow-xs" : "text-slate-600"
                  }`}
                >
                  เบิกตัดสต็อกหน้างาน (OUT)
                </button>
                <button
                  type="button"
                  onClick={() => handleModeChange("RETURN")}
                  className={`px-3.5 py-1.5 rounded-lg transition-colors ${
                    mode === "RETURN" ? "bg-teal-600 text-white shadow-xs" : "text-slate-600"
                  }`}
                >
                  คืนของเหลือเข้าคลัง (RETURN)
                </button>
              </div>
              {lines.length > 0 && (
                <div className="flex flex-wrap items-center gap-2 text-xs">
                  <button
                    type="button"
                    onClick={selectAllMatched}
                    className="px-2.5 py-1 rounded-lg bg-emerald-50 border border-emerald-200 text-emerald-800 font-semibold hover:bg-emerald-100"
                  >
                    เลือกเฉพาะที่ตรงคลัง ({selectableMatchedCount})
                  </button>
                  {canOffice && unmatchedCount > 0 && (
                    <button
                      type="button"
                      onClick={selectAllWithAutoCreate}
                      className="px-2.5 py-1 rounded-lg bg-amber-50 border border-amber-200 text-amber-900 font-semibold hover:bg-amber-100"
                    >
                      เลือกทั้งหมด + สร้างรหัสใหม่ ({lines.length})
                    </button>
                  )}
                </div>
              )}
            </div>

            {!initialProjectId && (
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  เลือกโปรเจกต์หน้างาน
                </label>
                <select
                  value={selectedProjectId}
                  onChange={(e) => {
                    setLoading(true);
                    setError("");
                    setSelectedProjectId(e.target.value);
                  }}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white font-semibold"
                >
                  {projects.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name} {p.customerName ? `— ${p.customerName}` : ""}
                    </option>
                  ))}
                </select>
              </div>
            )}

            {priorTxns.length > 0 && (
              <div className="flex items-start gap-2.5 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-900">
                <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                <div>
                  <p className="font-bold">
                    โปรเจกต์นี้เคยทำรายการสต็อกแล้ว {priorTxns.length} รายการ (ล่าสุดวันที่{" "}
                    {priorTxns[0]?.transactedAt})
                  </p>
                  <p className="text-amber-800 mt-0.5">
                    โปรดตรวจสอบก่อนกดยืนยันเพื่อป้องกันการตัดสต็อกซ้ำ (ระบบหักยอดที่เคยเบิกออกให้แล้ว หรือสลับเป็นโหมด &quot;คืนของเหลือเข้าคลัง&quot; ด้านบน)
                  </p>
                </div>
              </div>
            )}

            {error && (
              <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-2.5 text-xs font-semibold text-red-700">
                {error}
              </div>
            )}

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  วันที่เบิก / คืน
                </label>
                <input
                  type="date"
                  value={transactedAt}
                  onChange={(e) => setTransactedAt(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
              <div className="sm:col-span-2">
                <label className="block text-xs font-semibold text-slate-600 mb-1">
                  หมายเหตุ (ช่างผู้เบิก / รอบส่งงาน)
                </label>
                <input
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                  placeholder="เช่น เบิกอุปกรณ์ประกอบชุดชั้น 1 ช่างเอก"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            </div>

            {loading ? (
              <div className="py-10 text-center text-sm text-slate-400">
                กำลังดึงรายการอุปกรณ์จากแบบถอดโปรเจกต์...
              </div>
            ) : lines.length === 0 ? (
              <div className="py-10 text-center text-sm text-slate-400">
                โปรเจกต์นี้ยังไม่มีรายการอุปกรณ์ที่ถอดแบบไว้ในไฟล์งาน
              </div>
            ) : (
              <div className="border border-slate-200 rounded-xl overflow-x-auto">
                <table className="w-full text-xs">
                  <thead className="bg-slate-50 border-b border-slate-200 font-bold text-slate-600">
                    <tr>
                      <th className="p-2.5 text-center w-10">เลือก</th>
                      <th className="p-2.5 text-left">อุปกรณ์จากแบบถอด</th>
                      <th className="p-2.5 text-left min-w-[230px]">เชื่อมกับคลังสต็อก</th>
                      <th className="p-2.5 text-right w-24">
                        {mode === "RETURN" ? "จำนวนคืน" : "จำนวนเบิก"}
                      </th>
                      <th className="p-2.5 text-right w-28">คงเหลือ → หลังทำ</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {lines.map((line, idx) => {
                      const matchedItem = line.itemId ? inventoryById.get(line.itemId) : null;
                      const currentQty = matchedItem ? matchedItem.qtyOnHand : 0;
                      const delta = mode === "RETURN" ? line.issueQty : -line.issueQty;
                      const projected = round2(currentQty + (line.selected ? delta : 0));
                      const goesNegative = line.selected && mode === "OUT" && projected < 0;

                      return (
                        <tr
                          key={line.key}
                          className={
                            line.selected
                              ? goesNegative
                                ? "bg-amber-50/40"
                                : "bg-blue-50/20"
                              : "opacity-60"
                          }
                        >
                          <td className="p-2.5 text-center align-top">
                            <input
                              type="checkbox"
                              checked={line.selected}
                              disabled={!canOffice && !line.itemId}
                              onChange={(e) => updateLine(idx, { selected: e.target.checked })}
                              className="mt-1 rounded border-slate-300 disabled:opacity-40"
                            />
                          </td>
                          <td className="p-2.5 align-top">
                            <div className="flex items-start gap-2">
                              {matchedItem?.imageUrl ? (
                                // eslint-disable-next-line @next/next/no-img-element
                                <img
                                  src={matchedItem.imageUrl}
                                  alt={line.name}
                                  data-zoomable="true"
                                  data-zoom-title={`${matchedItem.skuCode} · ${matchedItem.name}`}
                                  data-zoom-subtitle={`${matchedItem.brand === "MARKET" ? "ชุดท้องตลาด" : matchedItem.brand} · ${matchedItem.subCategory}`}
                                  title="คลิกเพื่อขยายดูรูปใหญ่"
                                  className="w-9 h-9 rounded-lg border border-slate-200 hover:border-blue-500 object-contain bg-white p-0.5 shrink-0 cursor-zoom-in"
                                />
                              ) : (
                                <div className="w-9 h-9 rounded-lg border border-slate-200 bg-slate-50 flex items-center justify-center shrink-0">
                                  <Package className="w-4 h-4 text-slate-400" />
                                </div>
                              )}
                              <div className="min-w-0">
                                <p className="font-semibold text-slate-900">
                                  {line.code && (
                                    <span className="font-mono text-blue-700 mr-1.5">
                                      {line.code}
                                    </span>
                                  )}
                                  {line.name}
                                </p>
                                <div className="flex flex-wrap items-center gap-1.5 mt-0.5 text-[11px] text-slate-500">
                                  <span className="font-sans tabular-nums">
                                    ต้องใช้: {line.hasNumericQty ? `${line.requiredQty} ${line.unit}` : line.unit}
                                  </span>
                                  {line.refCodes.length > 0 && (
                                    <span className="px-1.5 py-0.2 rounded bg-slate-100 text-slate-600">
                                      บาน: {line.refCodes.join(", ")}
                                    </span>
                                  )}
                                  {line.alreadyIssuedQty > 0 && (
                                    <span className="px-1.5 py-0.2 rounded bg-amber-100 text-amber-800 font-semibold font-sans tabular-nums">
                                      เบิกแล้ว {line.alreadyIssuedQty}
                                    </span>
                                  )}
                                </div>
                              </div>
                            </div>
                          </td>
                          <td className="p-2.5 align-top space-y-1">
                            <select
                              value={line.itemId || (canOffice ? "__CREATE_NEW__" : "")}
                              onChange={(e) => {
                                const val = e.target.value;
                                if (val === "__CREATE_NEW__" && canOffice) {
                                  updateLine(idx, { itemId: "", createNew: true });
                                } else if (!val) {
                                  updateLine(idx, { itemId: "", createNew: false, selected: false });
                                } else {
                                  updateLine(idx, {
                                    itemId: val,
                                    createNew: false,
                                    selected: line.issueQty > 0,
                                  });
                                }
                              }}
                              className="w-full px-2.5 py-1.5 rounded-lg border border-slate-300 bg-white text-xs"
                            >
                              {canOffice ? (
                                <option value="__CREATE_NEW__">
                                  + สร้างเป็นรหัสอุปกรณ์ใหม่ในคลังอัตโนมัติ
                                </option>
                              ) : (
                                <option value="">
                                  — ยังไม่พบในคลัง (เลือกจับคู่รหัสก่อนเบิก) —
                                </option>
                              )}
                              {inventory.map((inv) => (
                                <option key={inv.id} value={inv.id}>
                                  {inv.skuCode} · {inv.name} (เหลือ {inv.qtyOnHand})
                                </option>
                              ))}
                            </select>
                            {matchedItem ? (
                              <span className="inline-block text-[10px] font-semibold px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-700 border border-emerald-200">
                                ตรงคลัง: {matchedItem.skuCode} ({matchedItem.brand})
                              </span>
                            ) : (
                              <span className="inline-block text-[10px] font-semibold px-1.5 py-0.5 rounded bg-amber-50 text-amber-800 border border-amber-200">
                                {canOffice
                                  ? "ยังไม่มีในคลัง 258 รายการ (ติ๊กเลือกเพื่อสร้างใหม่ หรือข้ามได้)"
                                  : "ยังไม่พบในคลัง — เลือกจับคู่รหัสจากรายการด้านบนก่อนเบิก"}
                              </span>
                            )}
                          </td>
                          <td className="p-2.5 align-top">
                            <input
                              type="number"
                              step="any"
                              min="0"
                              value={line.issueQty}
                              onChange={(e) =>
                                updateLine(idx, {
                                  issueQty: Math.max(0, Number(e.target.value) || 0),
                                })
                              }
                              className="w-full px-2 py-1.5 rounded-lg border border-slate-300 text-right font-sans tabular-nums font-bold"
                            />
                            <p className="text-[10px] text-slate-400 text-right mt-0.5">{line.unit}</p>
                          </td>
                          <td className="p-2.5 align-top text-right font-sans tabular-nums whitespace-nowrap">
                            <span className="text-slate-500">{currentQty}</span>
                            <span className="mx-1 text-slate-400">→</span>
                            <span
                              className={`font-bold ${
                                goesNegative
                                  ? "text-red-600"
                                  : mode === "RETURN"
                                  ? "text-teal-700"
                                  : "text-slate-900"
                              }`}
                            >
                              {projected}
                            </span>
                            {goesNegative && (
                              <p className="text-[10px] text-red-600 font-semibold mt-0.5">
                                ของไม่พอ (ติดลบ)
                              </p>
                            )}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50 flex items-center justify-between gap-3">
            <p className="text-xs font-semibold text-slate-600">
              เลือกทำรายการ <span className="text-blue-700 font-bold">{selectedCount}</span> จาก{" "}
              {lines.length} รายการ
            </p>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-slate-200"
              >
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={submitting || selectedCount === 0}
                className={`inline-flex items-center gap-1.5 px-5 py-2 rounded-xl disabled:opacity-50 text-white text-xs font-bold shadow-xs ${
                  mode === "RETURN"
                    ? "bg-teal-600 hover:bg-teal-700"
                    : "bg-blue-700 hover:bg-blue-800"
                }`}
              >
                <CheckCircle2 className="w-4 h-4" />
                {submitting
                  ? "กำลังบันทึก..."
                  : mode === "RETURN"
                  ? `ยืนยันรับคืนเข้าคลัง (${selectedCount} รายการ)`
                  : `ยืนยันตัดสต็อก (${selectedCount} รายการ)`}
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
}

// =============================================================================
// 3. Hardware Catalog Picker Modal (เลือกอุปกรณ์จากคลัง 258+ ลงใบสั่งซื้อ PO)
// =============================================================================
export function HardwareCatalogPickerModal({
  onClose,
  onAddItems,
}: {
  onClose: () => void;
  onAddItems: (items: Array<{ item: InventoryItemDto; qty: number }>) => void;
}) {
  const [items, setItems] = useState<InventoryItemDto[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [q, setQ] = useState("");
  const [brand, setBrand] = useState("ALL");
  const [onlyLow, setOnlyLow] = useState(false);
  const [selectedMap, setSelectedMap] = useState<Record<string, number>>({});

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch("/api/erp/inventory", { signal: ac.signal })
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setLoadError(d.error || "ไม่สามารถโหลดรายการอุปกรณ์จากคลังได้");
          setLoading(false);
          return;
        }
        const d = await r.json();
        if (!active) return;
        setLoadError("");
        if (d?.items) setItems(d.items);
        setLoading(false);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  const brands = useMemo(() => {
    const s = new Set<string>();
    for (const it of items) s.add(it.brand || "OTHER");
    return ["ALL", ...Array.from(s).sort()];
  }, [items]);

  const filtered = useMemo(() => {
    const ql = q.trim().toLowerCase();
    return items.filter((it) => {
      if (brand !== "ALL" && it.brand !== brand) return false;
      if (onlyLow && !it.isLowStock) return false;
      if (!ql) return true;
      return (
        it.skuCode.toLowerCase().includes(ql) ||
        it.name.toLowerCase().includes(ql) ||
        it.subCategory.toLowerCase().includes(ql) ||
        it.brand.toLowerCase().includes(ql)
      );
    });
  }, [items, q, brand, onlyLow]);

  function toggleItem(it: InventoryItemDto) {
    setSelectedMap((prev) => {
      const next = { ...prev };
      if (next[it.id] !== undefined) {
        delete next[it.id];
      } else {
        next[it.id] = it.suggestedReorderQty || 10;
      }
      return next;
    });
  }

  function handleConfirm() {
    const chosen: Array<{ item: InventoryItemDto; qty: number }> = [];
    for (const it of items) {
      const qty = selectedMap[it.id];
      if (qty !== undefined && qty > 0) {
        chosen.push({ item: it, qty });
      }
    }
    if (chosen.length > 0) onAddItems(chosen);
    onClose();
  }

  const chosenCount = Object.keys(selectedMap).length;

  return (
    <div className="fixed inset-0 z-50 bg-slate-900/60 backdrop-blur-[1px] flex items-center justify-center p-3 sm:p-5">
      <div className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-3xl max-h-[88vh] flex flex-col overflow-hidden">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between">
          <div>
            <h2 className="text-base font-bold text-slate-900">
              เลือกอุปกรณ์จากคลังสต็อก (258+ รายการ)
            </h2>
            <p className="text-xs text-slate-500">
              ดึงรหัส SKU ชื่อรายการ หน่วย และราคาต้นทุนลงใบสั่งซื้อ PO อัตโนมัติ
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg text-slate-500 hover:bg-slate-100"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <div className="p-4 border-b border-slate-100 space-y-2.5">
          <div className="relative">
            <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              value={q}
              onChange={(e) => setQ(e.target.value)}
              placeholder="ค้นหารหัส SKU, ชื่ออุปกรณ์, หมวดหมู่..."
              className="w-full pl-9 pr-3 py-2 rounded-xl border border-slate-300 text-sm"
            />
          </div>
          <div className="flex flex-wrap items-center gap-1.5">
            {brands.map((b) => (
              <button
                key={b}
                type="button"
                onClick={() => setBrand(b)}
                className={`px-2.5 py-1 rounded-lg text-xs font-semibold ${
                  brand === b
                    ? "bg-blue-700 text-white"
                    : "bg-slate-100 text-slate-600 hover:bg-slate-200"
                }`}
              >
                {b === "ALL" ? "ทุกยี่ห้อ" : b}
              </button>
            ))}
            <button
              type="button"
              onClick={() => setOnlyLow((v) => !v)}
              className={`ml-auto px-2.5 py-1 rounded-lg text-xs font-semibold border ${
                onlyLow
                  ? "bg-red-50 border-red-300 text-red-700"
                  : "bg-white border-slate-200 text-slate-600"
              }`}
            >
              เฉพาะใกล้หมด (Low Stock)
            </button>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto divide-y divide-slate-100">
          {loading ? (
            <div className="p-10 text-center text-sm text-slate-400">กำลังโหลดคลังอุปกรณ์...</div>
          ) : loadError ? (
            <div className="p-10 text-center text-sm font-semibold text-red-600">{loadError}</div>
          ) : filtered.length === 0 ? (
            <div className="p-10 text-center text-sm text-slate-400">ไม่พบอุปกรณ์ที่ค้นหา</div>
          ) : (
            filtered.map((it) => {
              const isSelected = selectedMap[it.id] !== undefined;
              return (
                <div
                  key={it.id}
                  onClick={() => toggleItem(it)}
                  className={`px-4 py-2.5 flex items-center gap-3 cursor-pointer transition-colors ${
                    isSelected ? "bg-blue-50/70" : "hover:bg-slate-50"
                  }`}
                >
                  <div
                    className={`w-5 h-5 rounded-md border flex items-center justify-center shrink-0 ${
                      isSelected
                        ? "bg-blue-700 border-blue-700 text-white"
                        : "border-slate-300 bg-white"
                    }`}
                  >
                    {isSelected && <Check className="w-3.5 h-3.5" />}
                  </div>
                  {it.imageUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img
                      src={it.imageUrl}
                      alt={it.name}
                      data-zoomable="true"
                      data-zoom-title={`${it.skuCode} · ${it.name}`}
                      data-zoom-subtitle={`${it.brand === "MARKET" ? "ชุดท้องตลาด" : it.brand} · ${it.subCategory}`}
                      title="คลิกเพื่อขยายดูรูปใหญ่"
                      className="w-10 h-10 rounded-lg border border-slate-200 hover:border-blue-500 bg-white object-contain p-0.5 shrink-0 cursor-zoom-in"
                    />
                  ) : (
                    <div className="w-10 h-10 rounded-lg border border-slate-200 bg-slate-50 flex items-center justify-center shrink-0">
                      <Package className="w-4 h-4 text-slate-400" />
                    </div>
                  )}
                  <div className="flex-1 min-w-0">
                    <p className="text-xs font-bold text-slate-900 truncate">
                      <span className="font-mono text-blue-700 mr-1.5">{it.skuCode}</span>
                      {it.name}
                    </p>
                    <p className="text-[11px] text-slate-500 truncate">
                      {it.brand} · {it.subCategory}
                      {it.colorNote ? ` · ${it.colorNote}` : ""}
                      {" · "}คงเหลือ{" "}
                      <span className={it.isLowStock ? "text-red-600 font-bold" : "font-semibold"}>
                        {it.qtyOnHand} {it.unit}
                      </span>
                    </p>
                  </div>
                  <div className="text-right shrink-0 space-y-1">
                    <p className="text-xs font-bold text-slate-900 font-sans tabular-nums">
                      ฿{formatMoney(it.unitCost)}/{it.unit}
                    </p>
                    {isSelected && (
                      <div
                        className="flex items-center justify-end gap-1"
                        onClick={(e) => e.stopPropagation()}
                      >
                        <span className="text-[10px] text-slate-500">สั่ง:</span>
                        <input
                          type="number"
                          min="1"
                          step="1"
                          value={selectedMap[it.id]}
                          onChange={(e) =>
                            setSelectedMap((prev) => ({
                              ...prev,
                              [it.id]: Math.max(1, Number(e.target.value) || 1),
                            }))
                          }
                          className="w-16 px-1.5 py-0.5 rounded border border-blue-300 bg-white text-xs text-right font-sans tabular-nums font-bold"
                        />
                      </div>
                    )}
                  </div>
                </div>
              );
            })
          )}
        </div>

        <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50 flex items-center justify-between">
          <span className="text-xs font-semibold text-slate-600">
            เลือกแล้ว <strong className="text-blue-700">{chosenCount}</strong> รายการ
          </span>
          <div className="flex gap-2">
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-slate-200"
            >
              ยกเลิก
            </button>
            <button
              type="button"
              disabled={chosenCount === 0}
              onClick={handleConfirm}
              className="inline-flex items-center gap-1.5 px-5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-50 text-white text-xs font-bold"
            >
              <Plus className="w-4 h-4" />
              เพิ่มลงใบสั่งซื้อ ({chosenCount})
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
