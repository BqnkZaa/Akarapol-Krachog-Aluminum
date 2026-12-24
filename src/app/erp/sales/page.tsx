"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { Plus, Search, Printer, FileText, Copy, Trash2 } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";
import {
  DOC_STATUS_META,
  DOC_TYPE_META,
  isNonFinancialDocType,
} from "@/components/erp/erp-labels";
import ShareToLineButtons from "@/components/erp/ShareToLineButtons";

interface DocRow {
  id: string;
  docType: string;
  docNumber: string;
  status: string;
  issueDate: string;
  customerName: string;
  projectName: string;
  installmentLabel: string;
  grandTotal: number;
  paidAmount: number;
  netPayable: number;
}

const TABS = [
  { key: "ALL", label: "ทั้งหมด" },
  { key: "QT", label: "ใบเสนอราคา (QT)" },
  { key: "BL", label: "วางบิล/แจ้งหนี้ (BL)" },
  { key: "TIV", label: "ใบกำกับภาษี (TIV)" },
  { key: "RC", label: "ใบเสร็จรับเงิน (RC)" },
  { key: "HO", label: "ใบส่งมอบงาน (HO)" },
  { key: "WR", label: "ใบรับประกัน (WR)" },
  { key: "CN", label: "ใบลดหนี้ (CN)" },
  { key: "DN", label: "ใบเพิ่มหนี้ (DN)" },
];

export default function ErpSalesPage() {
  const [docs, setDocs] = useState<DocRow[]>([]);
  const [docType, setDocType] = useState("ALL");
  const [status, setStatus] = useState("ALL");
  const [q, setQ] = useState("");
  const [loading, setLoading] = useState(true);
  const [deletingId, setDeletingId] = useState<string | null>(null);
  const [error, setError] = useState("");

  const abortRef = useRef<AbortController | null>(null);
  const reqSeqRef = useRef(0);
  const searchTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  async function load(type = docType, st = status, search = q, showSpinner = true) {
    if (abortRef.current) abortRef.current.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    const seq = ++reqSeqRef.current;

    if (showSpinner) {
      setLoading(true);
      setError("");
    }
    const params = new URLSearchParams();
    if (type === "ALL") params.set("group", "SALES");
    else params.set("docType", type);
    if (st !== "ALL") params.set("status", st);
    if (search.trim()) params.set("q", search.trim());

    try {
      const res = await fetch(`/api/erp/documents?${params.toString()}`, {
        signal: ac.signal,
      });
      if (seq !== reqSeqRef.current) return;
      if (res.ok) {
        const d = await res.json();
        if (seq !== reqSeqRef.current) return;
        setDocs(d.documents || []);
        setError("");
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== reqSeqRef.current) return;
        setError(d.error || "โหลดรายการเอกสารไม่สำเร็จ");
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
        const res = await fetch("/api/erp/documents?group=SALES", { signal: ac.signal });
        if (seq !== reqSeqRef.current) return;
        if (res.ok) {
          const d = await res.json();
          if (seq !== reqSeqRef.current) return;
          setDocs(d.documents || []);
          setError("");
        } else {
          const d = await res.json().catch(() => ({}));
          if (seq !== reqSeqRef.current) return;
          setError(d.error || "โหลดรายการเอกสารไม่สำเร็จ");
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

  async function handleDelete(d: DocRow) {
    if (deletingId) return;
    if (
      !confirm(
        `ยืนยันลบเอกสาร ${d.docNumber} (${d.customerName}) ออกจากระบบ?\n\nเอกสารจะถูกซ่อนออกจากรายการทั้งบนเว็บและแอปมือถือ`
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
        setError(data.error || "ลบเอกสารไม่สำเร็จ");
        return;
      }
      await load(docType, status, q, false);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingId(null);
    }
  }

  const totalSum = docs
    .filter((d) => d.status !== "CANCELLED" && !isNonFinancialDocType(d.docType))
    .reduce((acc, d) => acc + d.grandTotal, 0);

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">เอกสารขายครบสายงาน</h1>
          <p className="text-sm text-slate-500">
            QT → BL/INV → TIV → RC + CN/DN · ใบส่งมอบงาน (HO) · ใบรับประกันผลงาน (WR) พร้อมพิมพ์ A4 และแชร์ลิงก์ LINE
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Link
            href={`/erp/sales/new?type=${docType === "ALL" ? "QT" : docType}`}
            className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
          >
            <Plus className="w-4 h-4" />
            สร้างเอกสารใหม่ ({docType === "ALL" ? "QT" : docType})
          </Link>
        </div>
      </div>

      {/* Type Tabs */}
      <div className="flex flex-wrap gap-1.5 bg-white border border-slate-200 rounded-2xl p-1.5">
        {TABS.map((t) => (
          <button
            key={t.key}
            type="button"
            onClick={() => {
              if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
              setDocType(t.key);
              void load(t.key, status, q);
            }}
            className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-colors ${
              docType === t.key
                ? "bg-blue-700 text-white shadow-xs"
                : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* Filters */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2 flex-1">
          <div className="relative flex-1 min-w-[220px] max-w-md">
            <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
            <input
              value={q}
              onChange={(e) => {
                const nextQ = e.target.value;
                setQ(nextQ);
                if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
                searchTimerRef.current = setTimeout(() => {
                  void load(docType, status, nextQ);
                }, 200);
              }}
              placeholder="ค้นหาเลขที่เอกสาร, ลูกค้า, ชื่อโปรเจกต์..."
              className="w-full pl-10 pr-4 py-2 rounded-xl bg-white border border-slate-300 text-sm"
            />
          </div>
          <select
            value={status}
            onChange={(e) => {
              if (searchTimerRef.current) clearTimeout(searchTimerRef.current);
              setStatus(e.target.value);
              void load(docType, e.target.value, q);
            }}
            className="px-3 py-2 rounded-xl bg-white border border-slate-300 text-sm"
          >
            <option value="ALL">ทุกสถานะ</option>
            <option value="PENDING">รออนุมัติ / รอชำระ</option>
            <option value="APPROVED">อนุมัติแล้ว</option>
            <option value="PARTIAL">แบ่งจ่าย / ชำระบางส่วน</option>
            <option value="COMPLETED">ดำเนินการแล้ว</option>
            <option value="CANCELLED">ยกเลิก</option>
          </select>
        </div>
        <div className="text-xs font-semibold text-slate-600 bg-white border border-slate-200 px-3.5 py-2 rounded-xl">
          รวม {docs.length} ฉบับ · ยอดสุทธิ{" "}
          <span className="text-blue-700 font-bold">฿{formatMoney(totalSum)}</span>
        </div>
      </div>

      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {/* Table */}
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">วันที่</th>
              <th className="px-4 py-3">เลขที่เอกสาร</th>
              <th className="px-4 py-3">ลูกค้า / โปรเจกต์</th>
              <th className="px-4 py-3 text-right">ยอดสุทธิ (บาท)</th>
              <th className="px-4 py-3">สถานะ</th>
              <th className="px-4 py-3 text-right">พิมพ์ / ดู</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {loading ? (
              <tr>
                <td colSpan={6} className="px-4 py-10 text-center text-slate-400">
                  กำลังโหลดเอกสาร...
                </td>
              </tr>
            ) : docs.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-4 py-12 text-center text-slate-400">
                  <FileText className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ไม่พบเอกสารขายในเงื่อนไขที่เลือก
                </td>
              </tr>
            ) : (
              docs.map((d) => {
                const tMeta = DOC_TYPE_META[d.docType] ?? DOC_TYPE_META.QT;
                const sMeta = DOC_STATUS_META[d.status] ?? DOC_STATUS_META.PENDING;
                return (
                  <tr key={d.id} className="hover:bg-slate-50/70">
                    <td className="px-4 py-3 whitespace-nowrap text-xs text-slate-600">
                      {formatThaiDate(d.issueDate)}
                    </td>
                    <td className="px-4 py-3 whitespace-nowrap">
                      <Link
                        href={`/erp/sales/${d.id}`}
                        className={`inline-flex items-center gap-1 text-xs font-bold px-2.5 py-1 rounded-lg border hover:opacity-80 ${tMeta.badgeClass}`}
                      >
                        {d.docNumber}
                      </Link>
                      {d.installmentLabel && (
                        <p className="text-[11px] text-indigo-700 font-semibold mt-0.5">
                          {d.installmentLabel}
                        </p>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      <Link href={`/erp/sales/${d.id}`} className="font-semibold text-slate-900 hover:text-blue-700">
                        {d.customerName}
                      </Link>
                      {d.projectName && (
                        <p className="text-xs text-slate-500 truncate max-w-md">{d.projectName}</p>
                      )}
                    </td>
                    <td className="px-4 py-3 text-right whitespace-nowrap">
                      {isNonFinancialDocType(d.docType) ? (
                        <span className="text-xs font-semibold text-slate-500">
                          {d.docType === "HO" ? "เอกสารส่งมอบงาน" : "ใบรับประกันผลงาน"}
                        </span>
                      ) : (
                        <>
                          <p className="font-bold text-slate-900 font-mono">฿{formatMoney(d.grandTotal)}</p>
                          {d.paidAmount > 0 && (
                            <p className="text-[11px] text-emerald-700">รับแล้ว ฿{formatMoney(d.paidAmount)}</p>
                          )}
                        </>
                      )}
                    </td>
                    <td className="px-4 py-3 whitespace-nowrap">
                      <span className={`text-[11px] font-semibold px-2.5 py-1 rounded-full ${sMeta.badgeClass}`}>
                        {sMeta.label}
                      </span>
                    </td>
                    <td className="px-4 py-3 text-right whitespace-nowrap space-x-1.5">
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
                        title="สร้างซ้ำ / คัดลอกเอกสารนี้"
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
                        title="ลบเอกสาร"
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
