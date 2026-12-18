"use client";

import { useCallback, useEffect, useState } from "react";
import {
  Check,
  Copy,
  ExternalLink,
  Link2,
  MessageCircle,
  Share2,
  X,
} from "lucide-react";

interface ShareLinkPayload {
  shareUrl: string;
  shareText: string;
}

export async function copyTextReliable(text: string): Promise<boolean> {
  if (!text) return false;
  try {
    if (typeof navigator !== "undefined" && navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Fall through to execCommand fallback
  }
  try {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "true");
    ta.style.position = "fixed";
    ta.style.left = "-9999px";
    ta.style.top = "0";
    document.body.appendChild(ta);
    ta.focus();
    ta.select();
    const ok = document.execCommand("copy");
    document.body.removeChild(ta);
    return ok;
  } catch {
    return false;
  }
}

export default function ShareToLineButtons({
  kind,
  docId,
  compact = false,
  darkToolbar = false,
  refreshKey,
  hasPendingSave,
  onBeforeShare,
  onCopiedToast,
}: {
  kind: "doc" | "inventory" | "project";
  docId?: string;
  compact?: boolean;
  darkToolbar?: boolean;
  refreshKey?: string | number;
  hasPendingSave?: () => boolean;
  onBeforeShare?: () => Promise<boolean | void> | boolean | void;
  onCopiedToast?: (msg: string) => void;
}) {
  const [payload, setPayload] = useState<ShareLinkPayload | null>(null);
  const [loading, setLoading] = useState(false);
  const [copiedUrl, setCopiedUrl] = useState(false);
  const [copiedFullText, setCopiedFullText] = useState(false);
  const [modalOpen, setModalOpen] = useState(false);
  const [errorMsg, setErrorMsg] = useState("");

  const fetchSharePayload = useCallback(async (): Promise<ShareLinkPayload | null> => {
    if ((kind === "doc" || kind === "project") && !docId) return null;
    const qs =
      kind === "inventory"
        ? "kind=inventory"
        : kind === "project"
        ? `kind=project&id=${encodeURIComponent(docId!)}&photos=1`
        : `kind=doc&id=${encodeURIComponent(docId!)}`;
    const res = await fetch(`/api/erp/share-link?${qs}`);
    if (!res.ok) {
      const d = await res.json().catch(() => ({}));
      throw new Error(d?.error || "สร้างลิงก์แชร์ไม่สำเร็จ");
    }
    const data = await res.json();
    const next: ShareLinkPayload = {
      shareUrl: String(data.shareUrl || ""),
      shareText: String(data.shareText || data.shareUrl || ""),
    };
    setPayload(next);
    return next;
  }, [kind, docId]);

  useEffect(() => {
    if (compact) return;
    let active = true;
    fetchSharePayload().catch(() => {
      if (active) {
        // Silent prefetch failure; retried on user click
      }
    });
    return () => {
      active = false;
    };
  }, [compact, fetchSharePayload, refreshKey]);

  async function ensureReady(): Promise<ShareLinkPayload | null> {
    setErrorMsg("");
    let didFlush = false;
    if (onBeforeShare && (!hasPendingSave || hasPendingSave())) {
      const res = await onBeforeShare();
      didFlush = res === true;
    }
    if (!didFlush && payload?.shareUrl) {
      return payload;
    }
    setLoading(true);
    try {
      return await fetchSharePayload();
    } catch (err) {
      const msg = err instanceof Error ? err.message : "สร้างลิงก์แชร์ไม่สำเร็จ";
      setErrorMsg(msg);
      onCopiedToast?.(msg);
      return null;
    } finally {
      setLoading(false);
    }
  }

  async function handleQuickCopyUrl() {
    // Fast synchronous user-gesture copy when payload is pre-fetched and no pending save exists
    const pendingNow = hasPendingSave ? hasPendingSave() : Boolean(onBeforeShare);
    if (payload?.shareUrl && !pendingNow) {
      const ok = await copyTextReliable(payload.shareUrl);
      if (ok) {
        setCopiedUrl(true);
        setTimeout(() => setCopiedUrl(false), 2500);
        onCopiedToast?.(
          kind === "inventory"
            ? "คัดลอกลิงก์ใบตรวจนับสต็อกแล้ว! นำไปวาง (Ctrl+V) ใน LINE หรือ LINE@ ได้เลย"
            : kind === "project"
            ? "คัดลอกลิงก์เอกสารโครงการแล้ว! นำไปวาง (Ctrl+V) ใน LINE หรือ LINE@ ได้เลย"
            : "คัดลอกลิงก์เอกสารแล้ว! นำไปวาง (Ctrl+V) ส่งใน LINE หรือ LINE@ ได้เลย"
        );
        return;
      }
    }

    const ready = await ensureReady();
    if (!ready?.shareUrl) return;
    const ok = await copyTextReliable(ready.shareUrl);
    if (ok) {
      setCopiedUrl(true);
      setTimeout(() => setCopiedUrl(false), 2500);
      onCopiedToast?.(
        kind === "inventory"
          ? "คัดลอกลิงก์ใบตรวจนับสต็อกแล้ว! นำไปวาง (Ctrl+V) ใน LINE หรือ LINE@ ได้เลย"
          : kind === "project"
          ? "คัดลอกลิงก์เอกสารโครงการแล้ว! นำไปวาง (Ctrl+V) ใน LINE หรือ LINE@ ได้เลย"
          : "คัดลอกลิงก์เอกสารแล้ว! นำไปวาง (Ctrl+V) ส่งใน LINE หรือ LINE@ ได้เลย"
      );
    } else {
      setModalOpen(true);
    }
  }

  async function handleOpenShareModal() {
    const ready = await ensureReady();
    if (!ready?.shareUrl) return;
    setModalOpen(true);
  }

  async function handleCopySummaryWithLink() {
    if (!payload?.shareText) return;
    const ok = await copyTextReliable(payload.shareText);
    if (ok) {
      setCopiedFullText(true);
      setTimeout(() => setCopiedFullText(false), 2500);
      onCopiedToast?.("คัดลอกข้อความสรุปพร้อมลิงก์แล้ว! นำไปวางใน LINE หรือ LINE@ ได้ทันที");
    }
  }

  function handleSendToLineApp() {
    if (!payload?.shareUrl) return;
    const summaryOnly = payload.shareText
      .split("\n")
      .filter((line) => !line.includes(payload.shareUrl))
      .join("\n");
    const lineShareUrl = `https://social-plugins.line.me/lineit/share?url=${encodeURIComponent(
      payload.shareUrl
    )}&text=${encodeURIComponent(summaryOnly)}`;
    window.open(
      lineShareUrl,
      "_blank",
      "noopener,noreferrer,width=660,height=660"
    );
  }

  const copyBtnClass = compact
    ? "inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-emerald-50 hover:bg-emerald-100 text-emerald-800 border border-emerald-200 text-xs font-semibold cursor-pointer"
    : darkToolbar
    ? "inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 border border-slate-700 text-white text-xs font-semibold cursor-pointer"
    : "inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-white border border-emerald-400 hover:bg-emerald-50 text-emerald-800 text-xs font-bold shadow-2xs cursor-pointer";

  const shareBtnClass = compact
    ? "inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
    : darkToolbar
    ? "inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
    : "inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold shadow-xs cursor-pointer";

  return (
    <>
      <button
        type="button"
        disabled={loading}
        onClick={() => void handleQuickCopyUrl()}
        title="คัดลอกลิงก์สำหรับวางส่งใน LINE หรือ LINE@ (ผู้รับเปิดดูได้ทันทีโดยไม่ต้องล็อกอิน)"
        className={copyBtnClass}
      >
        {copiedUrl ? (
          <>
            <Check className="w-3.5 h-3.5 text-emerald-600 shrink-0" />
            <span>{compact ? "คัดลอกแล้ว" : "คัดลอกลิงก์แล้ว!"}</span>
          </>
        ) : (
          <>
            <Link2 className="w-3.5 h-3.5 shrink-0" />
            <span>{compact ? "คัดลอกลิงก์" : "คัดลอกลิงก์ (LINE / LINE@)"}</span>
          </>
        )}
      </button>

      <button
        type="button"
        disabled={loading}
        onClick={() => void handleOpenShareModal()}
        title="แชร์เอกสารเข้าแชท LINE หรือคัดลอกข้อความพร้อมลิงก์ส่ง LINE@"
        className={shareBtnClass}
      >
        <Share2 className="w-3.5 h-3.5 shrink-0" />
        <span>{compact ? "LINE" : "แชร์ LINE"}</span>
      </button>

      {modalOpen && payload && (
        <div
          onClick={() => setModalOpen(false)}
          className="fixed inset-0 z-[130] bg-slate-950/60 backdrop-blur-xs flex items-center justify-center p-4 print:hidden text-left whitespace-normal"
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="bg-white text-slate-900 rounded-2xl border border-slate-200 shadow-2xl max-w-lg w-full overflow-hidden"
          >
            <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between bg-slate-50">
              <div className="flex items-center gap-2">
                <span className="w-7 h-7 rounded-lg bg-[#06C755] text-white inline-flex items-center justify-center">
                  <MessageCircle className="w-4 h-4" />
                </span>
                <div>
                  <h3 className="text-sm font-bold text-slate-900">
                    {kind === "inventory"
                      ? "แชร์ใบตรวจนับสต็อกอุปกรณ์ไปที่ LINE / LINE@"
                      : kind === "project"
                      ? "แชร์เอกสารโครงการ (พร้อมรูปเส้นและอุปกรณ์) ไปที่ LINE / LINE@"
                      : "แชร์ใบเสนอราคา / เอกสารไปที่ LINE / LINE@"}
                  </h3>
                  <p className="text-[11px] text-slate-500">
                    ลูกค้ากดลิงก์เปิดดูเอกสาร A4 และบันทึก PDF ได้ทันทีโดยไม่ต้องล็อกอิน (รองรับวางใน LINE@)
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setModalOpen(false)}
                className="p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-5 space-y-4">
              {errorMsg && (
                <div className="rounded-xl bg-red-50 border border-red-200 px-3 py-2 text-xs font-semibold text-red-700">
                  {errorMsg}
                </div>
              )}

              {/* Direct Link Box */}
              <div className="space-y-1.5">
                <label className="block text-xs font-bold text-slate-700">
                  1. คัดลอกเฉพาะลิงก์ (นำไปวางในแชท LINE หรือ LINE@ ได้เลย)
                </label>
                <div className="flex items-center gap-2">
                  <input
                    readOnly
                    value={payload.shareUrl}
                    onFocus={(e) => e.currentTarget.select()}
                    className="flex-1 px-3 py-2 rounded-xl border border-slate-300 bg-slate-50 text-xs font-mono text-slate-700"
                  />
                  <button
                    type="button"
                    onClick={() => void handleQuickCopyUrl()}
                    className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-bold shrink-0 cursor-pointer"
                  >
                    {copiedUrl ? (
                      <>
                        <Check className="w-3.5 h-3.5 text-emerald-400" />
                        คัดลอกแล้ว
                      </>
                    ) : (
                      <>
                        <Copy className="w-3.5 h-3.5" />
                        คัดลอกลิงก์
                      </>
                    )}
                  </button>
                </div>
              </div>

              {/* Formatted Message + Link Box */}
              <div className="space-y-1.5">
                <label className="block text-xs font-bold text-slate-700">
                  2. คัดลอกข้อความสรุปพร้อมลิงก์ (วางส่งลูกค้าใน LINE หรือ LINE@ ได้ทันที)
                </label>
                <textarea
                  readOnly
                  rows={4}
                  value={payload.shareText}
                  onFocus={(e) => e.currentTarget.select()}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 bg-slate-50 text-xs text-slate-700 leading-relaxed resize-none"
                />
                <div className="flex flex-wrap items-center gap-2 pt-1">
                  <button
                    type="button"
                    onClick={() => void handleCopySummaryWithLink()}
                    className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-bold cursor-pointer"
                  >
                    {copiedFullText ? (
                      <>
                        <Check className="w-3.5 h-3.5 text-emerald-300" />
                        คัดลอกข้อความแล้ว!
                      </>
                    ) : (
                      <>
                        <Copy className="w-3.5 h-3.5" />
                        คัดลอกข้อความ + ลิงก์
                      </>
                    )}
                  </button>

                  <button
                    type="button"
                    onClick={handleSendToLineApp}
                    className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold cursor-pointer"
                  >
                    <Share2 className="w-3.5 h-3.5" />
                    ส่งผ่านหน้าแชร์ LINE
                  </button>

                  <a
                    href={payload.shareUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1 px-3 py-2 rounded-xl border border-slate-300 bg-white hover:bg-slate-50 text-slate-700 text-xs font-semibold ml-auto"
                  >
                    <ExternalLink className="w-3.5 h-3.5" />
                    เปิดดูหน้าตัวอย่าง
                  </a>
                </div>
              </div>
            </div>
          </div>
        </div>
      )}
    </>
  );
}

export function InlineShareLinkBar({
  docId,
  docLabel = "เอกสาร",
  refreshKey,
  hasPendingSave,
  onBeforeShare,
  onCopiedToast,
}: {
  docId: string;
  docLabel?: string;
  refreshKey?: string | number;
  hasPendingSave?: () => boolean;
  onBeforeShare?: () => Promise<boolean | void> | boolean | void;
  onCopiedToast?: (msg: string) => void;
}) {
  const [payload, setPayload] = useState<ShareLinkPayload | null>(null);
  const [loading, setLoading] = useState(false);
  const [copiedUrl, setCopiedUrl] = useState(false);
  const [copiedSummary, setCopiedSummary] = useState(false);

  const fetchSharePayload = useCallback(async (): Promise<ShareLinkPayload | null> => {
    if (!docId) return null;
    const res = await fetch(
      `/api/erp/share-link?kind=doc&id=${encodeURIComponent(docId)}`
    );
    if (!res.ok) return null;
    const data = await res.json();
    const next: ShareLinkPayload = {
      shareUrl: String(data.shareUrl || ""),
      shareText: String(data.shareText || data.shareUrl || ""),
    };
    setPayload(next);
    return next;
  }, [docId]);

  useEffect(() => {
    let active = true;
    fetchSharePayload().catch(() => {
      if (active) {
        // Retried on user click
      }
    });
    return () => {
      active = false;
    };
  }, [fetchSharePayload, refreshKey]);

  async function resolveLatestPayload(): Promise<ShareLinkPayload | null> {
    let didFlush = false;
    if (onBeforeShare && (!hasPendingSave || hasPendingSave())) {
      const res = await onBeforeShare();
      didFlush = res === true;
    }
    if (!didFlush && payload?.shareUrl) return payload;
    setLoading(true);
    try {
      return await fetchSharePayload();
    } finally {
      setLoading(false);
    }
  }

  async function handleCopyUrl() {
    const pendingNow = hasPendingSave ? hasPendingSave() : Boolean(onBeforeShare);
    const target =
      payload?.shareUrl && !pendingNow ? payload : await resolveLatestPayload();
    if (!target?.shareUrl) {
      onCopiedToast?.("ไม่สามารถสร้างลิงก์แชร์ได้ กรุณาลองใหม่อีกครั้ง");
      return;
    }
    const ok = await copyTextReliable(target.shareUrl);
    if (ok) {
      setCopiedUrl(true);
      setTimeout(() => setCopiedUrl(false), 2600);
      onCopiedToast?.(
        `คัดลอกลิงก์${docLabel}แล้ว! นำไปกดวาง (Paste / Ctrl+V) ในแชท LINE หรือ LINE@ ได้ทันที`
      );
    }
  }

  async function handleCopySummary() {
    const pendingNow = hasPendingSave ? hasPendingSave() : Boolean(onBeforeShare);
    const target =
      payload?.shareText && !pendingNow ? payload : await resolveLatestPayload();
    if (!target?.shareText) {
      onCopiedToast?.("ไม่สามารถสร้างลิงก์แชร์ได้ กรุณาลองใหม่อีกครั้ง");
      return;
    }
    const ok = await copyTextReliable(target.shareText);
    if (ok) {
      setCopiedSummary(true);
      setTimeout(() => setCopiedSummary(false), 2600);
      onCopiedToast?.(
        `คัดลอกข้อความสรุปพร้อมลิงก์${docLabel}แล้ว! นำไปกดวางในแชท LINE หรือ LINE@ ได้ทันที`
      );
    }
  }

  return (
    <div className="rounded-2xl border border-emerald-200 bg-emerald-50/70 px-4 py-3.5 flex flex-col lg:flex-row lg:items-center gap-3 print:hidden">
      <div className="flex items-start sm:items-center gap-2.5 min-w-0">
        <span className="w-8 h-8 rounded-xl bg-[#06C755] text-white inline-flex items-center justify-center shrink-0 shadow-2xs">
          <Link2 className="w-4 h-4" />
        </span>
        <div className="min-w-0">
          <p className="text-xs font-bold text-slate-900">
            ลิงก์แชร์{docLabel}ส่งลูกค้า (คัดลอกไปวางใน LINE หรือ LINE@ ได้ทันที)
          </p>
          <p className="text-[11px] text-slate-600">
            ลูกค้ากดลิงก์เปิดดูใบเสนอราคา A4 และดาวน์โหลด PDF ได้เลยโดยไม่ต้องล็อกอิน
          </p>
        </div>
      </div>

      <div className="flex-1 flex flex-col sm:flex-row items-stretch sm:items-center gap-2 min-w-0">
        <input
          readOnly
          value={payload?.shareUrl ?? "กำลังเตรียมลิงก์สำหรับแชร์..."}
          onFocus={(e) => e.currentTarget.select()}
          aria-label="ลิงก์แชร์เอกสารสำหรับส่งลูกค้า"
          className="flex-1 min-w-0 px-3 py-2 rounded-xl border border-emerald-300 bg-white text-xs font-mono text-slate-700"
        />
        <div className="flex flex-wrap items-center gap-1.5 shrink-0">
          <button
            type="button"
            disabled={loading}
            onClick={() => void handleCopyUrl()}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-[#06C755] hover:bg-[#05b34c] text-white text-xs font-bold shadow-2xs cursor-pointer"
          >
            {copiedUrl ? (
              <>
                <Check className="w-3.5 h-3.5" />
                คัดลอกลิงก์แล้ว!
              </>
            ) : (
              <>
                <Copy className="w-3.5 h-3.5" />
                คัดลอกลิงก์
              </>
            )}
          </button>

          <button
            type="button"
            disabled={loading}
            onClick={() => void handleCopySummary()}
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white hover:bg-emerald-100/60 border border-emerald-300 text-emerald-900 text-xs font-bold cursor-pointer"
          >
            {copiedSummary ? (
              <>
                <Check className="w-3.5 h-3.5 text-emerald-700" />
                คัดลอกข้อความแล้ว
              </>
            ) : (
              <>
                <Copy className="w-3.5 h-3.5" />
                ข้อความ + ลิงก์
              </>
            )}
          </button>

          {payload?.shareUrl && (
            <a
              href={payload.shareUrl}
              target="_blank"
              rel="noopener noreferrer"
              title="เปิดดูหน้าเอกสาร A4 แบบเดียวกับที่ลูกค้าจะเห็น"
              className="inline-flex items-center gap-1 px-2.5 py-2 rounded-xl bg-white hover:bg-slate-50 border border-slate-300 text-slate-700 text-xs font-semibold"
            >
              <ExternalLink className="w-3.5 h-3.5" />
              ดูตัวอย่าง
            </a>
          )}
        </div>
      </div>
    </div>
  );
}
