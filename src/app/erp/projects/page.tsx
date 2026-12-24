"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { FolderKanban, Plus, Search, Calculator, FileText, Trash2, Copy } from "lucide-react";
import { formatMoney } from "@/lib/erp-calc";
import { useErpUser } from "@/components/erp/ErpShell";

interface ProjectRow {
  id: string;
  name: string;
  note: string;
  customerName: string;
  customerPhone: string;
  status: string;
  itemsJson: string;
  itemCount?: number;
  materialCost: number;
  glassCost: number;
  hardwareCost: number;
  laborCost: number;
  profitPercent: number;
  sellingSubtotal: number;
  grandTotal: number;
  updatedAt: string;
  documents: { id: string; docType: string; docNumber: string; status: string }[];
}

export default function ErpProjectsPage() {
  const erpUser = useErpUser();
  const canOffice = erpUser?.role === "OWNER" || erpUser?.role === "OFFICE";

  const [projects, setProjects] = useState<ProjectRow[]>([]);
  const [q, setQ] = useState("");
  const [loading, setLoading] = useState(true);
  const [creating, setCreating] = useState(false);
  const [duplicatingId, setDuplicatingId] = useState<string | null>(null);
  const [deletingId, setDeletingId] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [showNew, setShowNew] = useState(false);
  const [newName, setNewName] = useState("");
  const [newCustomer, setNewCustomer] = useState("");
  const [newNote, setNewNote] = useState("");

  const abortRef = useRef<AbortController | null>(null);
  const reqSeqRef = useRef(0);
  const searchTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  async function load(search = q) {
    if (abortRef.current) abortRef.current.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    setLoading(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects?q=${encodeURIComponent(search)}`, {
        signal: ac.signal,
      });
      if (seq !== reqSeqRef.current) return;
      if (res.ok) {
        const data = await res.json();
        if (seq !== reqSeqRef.current) return;
        setProjects(data.projects || []);
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== reqSeqRef.current) return;
        setError(d.error || "ไม่สามารถโหลดรายการโปรเจกต์ได้");
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== reqSeqRef.current) return;
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      if (seq === reqSeqRef.current) setLoading(false);
    }
  }

  useEffect(() => {
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    void (async () => {
      try {
        const res = await fetch("/api/erp/projects?q=", { signal: ac.signal });
        if (seq !== reqSeqRef.current) return;
        if (res.ok) {
          const data = await res.json();
          if (seq !== reqSeqRef.current) return;
          setProjects(data.projects || []);
          setError("");
        } else {
          const d = await res.json().catch(() => ({}));
          if (seq !== reqSeqRef.current) return;
          setError(d.error || "ไม่สามารถโหลดรายการโปรเจกต์ได้");
        }
      } catch (err) {
        if ((err as { name?: string })?.name === "AbortError") return;
        if (seq !== reqSeqRef.current) return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      } finally {
        if (seq === reqSeqRef.current) setLoading(false);
      }
    })();

    return () => {
      ac.abort();
      if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
    };
  }, []);

  async function handleCreate(e: React.FormEvent) {
    e.preventDefault();
    if (creating) return;
    setCreating(true);
    setError("");
    try {
      const res = await fetch("/api/erp/projects", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ name: newName, customerName: newCustomer, note: newNote }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "สร้างโปรเจกต์ไม่สำเร็จ");
        return;
      }
      setShowNew(false);
      setNewName("");
      setNewCustomer("");
      setNewNote("");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setCreating(false);
    }
  }

  async function handleDuplicate(p: ProjectRow) {
    if (!canOffice || duplicatingId || deletingId) return;
    const suggested = `${p.name} (สำเนา)`;
    const chosen = prompt(
      "ตั้งชื่อโปรเจกต์ที่สร้างซ้ำ (คัดลอกรายการช่องเปิด ขนาด และสเปกทั้งหมด):",
      suggested
    );
    if (chosen === null) return;
    setDuplicatingId(p.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects/${p.id}/duplicate`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ name: chosen.trim() || suggested }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "สร้างซ้ำโปรเจกต์ไม่สำเร็จ");
        return;
      }
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDuplicatingId(null);
    }
  }

  async function handleDelete(p: ProjectRow) {
    if (!canOffice || deletingId || duplicatingId) return;
    if (!confirm(`ลบโปรเจกต์ "${p.name}" ?`)) return;
    setDeletingId(p.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/projects/${p.id}`, { method: "DELETE" });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "ลบโปรเจกต์ไม่สำเร็จ");
        return;
      }
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingId(null);
    }
  }

  function countItems(itemsJson: string): number {
    try {
      const arr = JSON.parse(itemsJson);
      return Array.isArray(arr) ? arr.length : 0;
    } catch {
      return 0;
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">
            {canOffice ? "โปรเจกต์ถอดแบบ & ทำราคา (APK ↔ PC)" : "โปรเจกต์ถอดแบบหน้างาน (APK ↔ PC)"}
          </h1>
          <p className="text-sm text-slate-500">
            {canOffice
              ? "ดูต้นทุนวัสดุจากแอปหน้างาน ปรับกำไร/ค่าแรง และกดแปลงเป็นใบเสนอราคา (QT) ได้ทันที"
              : "ดูรายการช่องเปิดที่ซิงค์จากแอปหน้างาน และเบิก/ตัดสต็อกอุปกรณ์เข้าโปรเจกต์"}
          </p>
        </div>
        <button
          type="button"
          onClick={() => setShowNew((v) => !v)}
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
        >
          <Plus className="w-4 h-4" />
          สร้างโปรเจกต์ใหม่บนคอม
        </button>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {showNew && (
        <form onSubmit={handleCreate} className="bg-white rounded-2xl border border-blue-200 p-5 space-y-3 shadow-xs">
          <p className="text-sm font-bold text-slate-900">สร้างโปรเจกต์ใหม่ (จะซิงค์ลงแอป Android ให้ช่างวัดหน้างานต่อได้)</p>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            <input
              required
              placeholder="ชื่อโปรเจกต์ / ชื่อหน้างาน *"
              value={newName}
              onChange={(e) => setNewName(e.target.value)}
              className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
            />
            <input
              placeholder="ชื่อลูกค้า"
              value={newCustomer}
              onChange={(e) => setNewCustomer(e.target.value)}
              className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
            />
            <input
              placeholder="หมายเหตุ / สถานที่ติดตั้ง"
              value={newNote}
              onChange={(e) => setNewNote(e.target.value)}
              className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
            />
          </div>
          <div className="flex justify-end gap-2">
            <button
              type="button"
              onClick={() => setShowNew(false)}
              className="px-4 py-2 rounded-xl text-sm text-slate-600 hover:bg-slate-100"
            >
              ยกเลิก
            </button>
            <button
              type="submit"
              disabled={creating}
              className="px-4 py-2 rounded-xl bg-blue-700 text-white text-sm font-semibold hover:bg-blue-800 disabled:opacity-50"
            >
              {creating ? "กำลังบันทึก..." : "บันทึกโปรเจกต์"}
            </button>
          </div>
        </form>
      )}

      <div className="flex items-center gap-2">
        <div className="relative flex-1 max-w-md">
          <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
          <input
            value={q}
            onChange={(e) => {
              const nextQ = e.target.value;
              setQ(nextQ);
              if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
              searchTimerRef.current = setTimeout(() => {
                void load(nextQ);
              }, 200);
            }}
            placeholder="ค้นหาชื่อโปรเจกต์, ชื่อลูกค้า..."
            className="w-full pl-10 pr-4 py-2.5 rounded-xl bg-white border border-slate-300 text-sm"
          />
        </div>
      </div>

      {loading ? (
        <div className="p-12 text-center text-sm text-slate-500">กำลังโหลดรายการโปรเจกต์...</div>
      ) : projects.length === 0 ? (
        <div className="bg-white rounded-2xl border border-slate-200 p-12 text-center space-y-2">
          <FolderKanban className="w-10 h-10 text-slate-300 mx-auto" />
          <p className="font-semibold text-slate-700">ยังไม่มีโปรเจกต์ในระบบคลาวด์</p>
          <p className="text-xs text-slate-500">
            บันทึกโปรเจกต์ในแอป Akkaraphon Toolkit แล้วกดซิงค์ หรือกดปุ่มสร้างโปรเจกต์ใหม่ด้านบน
          </p>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {projects.map((p) => {
            const totalCost = p.materialCost + p.glassCost + p.hardwareCost;
            return (
              <div
                key={p.id}
                className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs flex flex-col justify-between gap-4 hover:border-blue-300 transition-colors"
              >
                <div className="space-y-2">
                  <div className="flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <h3 className="font-bold text-slate-900 truncate">{p.name}</h3>
                      <p className="text-xs text-slate-500 truncate">
                        ลูกค้า: {p.customerName || "-"} ·{" "}
                        {typeof p.itemCount === "number" ? p.itemCount : countItems(p.itemsJson)} ช่องเปิด
                      </p>
                    </div>
                    <span className="shrink-0 text-[11px] font-bold px-2.5 py-0.5 rounded-full bg-blue-50 text-blue-800 border border-blue-200">
                      {p.status}
                    </span>
                  </div>

                  {canOffice && (
                    <div className="grid grid-cols-2 gap-2 pt-2 text-xs">
                      <div className="rounded-xl bg-slate-50 p-2.5">
                        <p className="text-slate-500">ต้นทุนวัสดุรวม</p>
                        <p className="font-bold text-slate-800 mt-0.5">฿{formatMoney(totalCost)}</p>
                      </div>
                      <div className="rounded-xl bg-blue-50/70 p-2.5">
                        <p className="text-blue-700">ราคาขายสุทธิ (กำไร {p.profitPercent}%)</p>
                        <p className="font-bold text-blue-900 mt-0.5">฿{formatMoney(p.grandTotal)}</p>
                      </div>
                    </div>
                  )}

                  {canOffice && p.documents.length > 0 && (
                    <div className="flex flex-wrap gap-1.5 pt-1">
                      {p.documents.slice(0, 3).map((d) => (
                        <Link
                          key={d.id}
                          href={`/erp/sales/${d.id}`}
                          className="inline-flex items-center gap-1 text-[11px] font-semibold px-2 py-0.5 rounded bg-emerald-50 text-emerald-800 border border-emerald-200 hover:bg-emerald-100"
                        >
                          <FileText className="w-3 h-3" />
                          {d.docNumber}
                        </Link>
                      ))}
                    </div>
                  )}
                </div>

                <div className="flex items-center justify-between gap-2 pt-3 border-t border-slate-100">
                  <Link
                    href={`/erp/projects/${p.id}`}
                    className="flex-1 inline-flex items-center justify-center gap-1.5 px-3 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-semibold"
                  >
                    <Calculator className="w-3.5 h-3.5" />
                    {canOffice ? "ทำราคา / ออกใบเสนอราคา" : "ดูแบบถอด / เบิกสต็อก"}
                  </Link>
                  {canOffice && (
                    <>
                      <button
                        type="button"
                        disabled={duplicatingId === p.id || deletingId === p.id}
                        onClick={() => handleDuplicate(p)}
                        className="p-2 rounded-xl text-cyan-700 hover:text-cyan-900 hover:bg-cyan-50 disabled:opacity-40 cursor-pointer"
                        title="สร้างซ้ำ / คัดลอกโปรเจกต์"
                      >
                        <Copy className="w-4 h-4" />
                      </button>
                      <button
                        type="button"
                        disabled={deletingId === p.id || duplicatingId === p.id}
                        onClick={() => handleDelete(p)}
                        className="p-2 rounded-xl text-slate-400 hover:text-red-600 hover:bg-red-50 disabled:opacity-40 cursor-pointer"
                        title="ลบโปรเจกต์"
                      >
                        <Trash2 className="w-4 h-4" />
                      </button>
                    </>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
