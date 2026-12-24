"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { Plus, Printer, ShoppingCart, Copy, Trash2 } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";
import { DOC_STATUS_META } from "@/components/erp/erp-labels";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";

interface PoRow {
  id: string;
  docNumber: string;
  status: string;
  issueDate: string;
  customerName: string;
  projectName: string;
  grandTotal: number;
}

export default function ErpPoPage() {
  const [docs, setDocs] = useState<PoRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [deletingId, setDeletingId] = useState<string | null>(null);
  const [error, setError] = useState("");

  async function reload() {
    try {
      const r = await fetch("/api/erp/documents?group=PO");
      if (!r.ok) {
        const d = await r.json().catch(() => ({}));
        setError(d.error || "ไม่สามารถโหลดรายการใบสั่งซื้อได้");
        return;
      }
      const d = await r.json();
      setError("");
      if (d?.documents) setDocs(d.documents);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  async function handleDelete(d: PoRow) {
    if (deletingId) return;
    if (
      !confirm(
        `ยืนยันลบใบสั่งซื้อ ${d.docNumber} (${d.customerName}) ออกจากระบบ?\n\nเอกสารจะถูกซ่อนออกจากรายการทั้งบนเว็บและแอปมือถือ`
      )
    ) {
      return;
    }
    setDeletingId(d.id);
    setError("");
    try {
      const res = await fetch(`/api/erp/documents/${d.id}`, { method: "DELETE" });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(data.error || "ลบใบสั่งซื้อไม่สำเร็จ");
        return;
      }
      await reload();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingId(null);
    }
  }

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch("/api/erp/documents?group=PO", { signal: ac.signal })
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setError(d.error || "ไม่สามารถโหลดรายการใบสั่งซื้อได้");
          setLoading(false);
          return;
        }
        const d = await r.json();
        if (!active) return;
        setError("");
        if (d?.documents) setDocs(d.documents);
        setLoading(false);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">ใบสั่งซื้อ (Purchase Order — PO)</h1>
          <p className="text-sm text-slate-500">
            ออกใบสั่งซื้อเส้นอลูมิเนียม กระจก อุปกรณ์ หรือจ้างผู้รับเหมา พร้อมพิมพ์ PDF A4
          </p>
        </div>
        <Link
          href="/erp/sales/new?type=PO"
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
        >
          <Plus className="w-4 h-4" />
          สร้างใบสั่งซื้อ (PO)
        </Link>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">วันที่</th>
              <th className="px-4 py-3">เลขที่ PO</th>
              <th className="px-4 py-3">ผู้ขาย / ผู้รับเหมา</th>
              <th className="px-4 py-3 text-right">ยอดรวมสุทธิ</th>
              <th className="px-4 py-3">สถานะ</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {loading ? (
              <tr>
                <td colSpan={6} className="px-4 py-10 text-center text-slate-400">
                  กำลังโหลด...
                </td>
              </tr>
            ) : docs.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-4 py-12 text-center text-slate-400">
                  <ShoppingCart className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีใบสั่งซื้อ (PO)
                </td>
              </tr>
            ) : (
              docs.map((d) => {
                const sMeta = DOC_STATUS_META[d.status] ?? DOC_STATUS_META.PENDING;
                return (
                  <tr key={d.id} className="hover:bg-slate-50/70">
                    <td className="px-4 py-3 text-xs text-slate-600 whitespace-nowrap">
                      {formatThaiDate(d.issueDate)}
                    </td>
                    <td className="px-4 py-3 font-mono font-bold text-slate-800">
                      <Link href={`/erp/sales/${d.id}`} className="hover:text-blue-700">
                        {d.docNumber}
                      </Link>
                    </td>
                    <td className="px-4 py-3">
                      <p className="font-semibold text-slate-900">{d.customerName}</p>
                      {d.projectName && <p className="text-xs text-slate-500">{d.projectName}</p>}
                    </td>
                    <td className="px-4 py-3 text-right font-mono font-bold">฿{formatMoney(d.grandTotal)}</td>
                    <td className="px-4 py-3">
                      <span className={`text-[11px] font-semibold px-2.5 py-0.5 rounded-full ${sMeta.badgeClass}`}>
                        {sMeta.label}
                      </span>
                    </td>
                    <td className="px-4 py-3 text-right space-x-1.5 whitespace-nowrap">
                      <ShareToLineButtons kind="doc" docId={d.id} compact />
                      <Link
                        href={`/erp/print/document/${d.id}`}
                        target="_blank"
                        className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-semibold"
                      >
                        <Printer className="w-3.5 h-3.5" />
                        PDF
                      </Link>
                      <Link
                        href={`/erp/sales/new?duplicateFrom=${d.id}`}
                        className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-cyan-50 hover:bg-cyan-100 text-cyan-800 text-xs font-semibold"
                        title="สร้างซ้ำ / คัดลอกใบสั่งซื้อนี้"
                      >
                        <Copy className="w-3.5 h-3.5" />
                        คัดลอก
                      </Link>
                      <Link
                        href={`/erp/sales/${d.id}`}
                        className="inline-flex items-center px-2.5 py-1.5 rounded-lg bg-blue-50 hover:bg-blue-100 text-blue-700 text-xs font-semibold"
                      >
                        เปิดดู
                      </Link>
                      <button
                        type="button"
                        disabled={deletingId === d.id}
                        onClick={() => void handleDelete(d)}
                        className="inline-flex items-center p-1.5 rounded-lg text-slate-400 hover:text-red-600 hover:bg-red-50 disabled:opacity-40 cursor-pointer align-middle"
                        title="ลบใบสั่งซื้อ"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </td>
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
