"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { FolderKanban, Plus, Search, Calculator, FileText, Trash2 } from "lucide-react";
import { formatMoney } from "@/lib/erp-calc";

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
  const [projects, setProjects] = useState<ProjectRow[]>([]);
  const [q, setQ] = useState("");
  const [loading, setLoading] = useState(true);
  const [showNew, setShowNew] = useState(false);
  const [newName, setNewName] = useState("");
  const [newCustomer, setNewCustomer] = useState("");
  const [newNote, setNewNote] = useState("");

  async function load(search = q) {
    setLoading(true);
    const res = await fetch(`/api/erp/projects?q=${encodeURIComponent(search)}`);
    if (res.ok) {
      const data = await res.json();
      setProjects(data.projects || []);
    }
    setLoading(false);
  }

  useEffect(() => {
    void load("");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function handleCreate(e: React.FormEvent) {
    e.preventDefault();
    const res = await fetch("/api/erp/projects", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name: newName, customerName: newCustomer, note: newNote }),
    });
    if (res.ok) {
      setShowNew(false);
      setNewName("");
      setNewCustomer("");
      setNewNote("");
      await load();
    }
  }

  async function handleDelete(p: ProjectRow) {
    if (!confirm(`ลบโปรเจกต์ "${p.name}" ?`)) return;
    const res = await fetch(`/api/erp/projects/${p.id}`, { method: "DELETE" });
    if (res.ok) await load();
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
          <h1 className="text-2xl font-bold text-slate-900">โปรเจกต์ถอดแบบ & ทำราคา (APK ↔ PC)</h1>
          <p className="text-sm text-slate-500">
            ดูต้นทุนวัสดุจากแอปหน้างาน ปรับกำไร/ค่าแรง และกดแปลงเป็นใบเสนอราคา (QT) ได้ทันที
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
              className="px-4 py-2 rounded-xl bg-blue-700 text-white text-sm font-semibold hover:bg-blue-800"
            >
              บันทึกโปรเจกต์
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
              setQ(e.target.value);
              void load(e.target.value);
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

                  {p.documents.length > 0 && (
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
                    ทำราคา / ออกใบเสนอราคา
                  </Link>
                  <button
                    type="button"
                    onClick={() => handleDelete(p)}
                    className="p-2 rounded-xl text-slate-400 hover:text-red-600 hover:bg-red-50"
                    title="ลบโปรเจกต์"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
