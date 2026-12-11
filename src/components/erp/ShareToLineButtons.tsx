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
  kind: "doc" | "inventory";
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
    if (kind === "doc" && !docId) return null;
    const qs =
      kind === "inventory"
        ? "kind=inventory"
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
            ? "คัดลอกลิงก์ใบตรวจนับสต็อกแล้ว! นำไปวาง (Ctrl+V) ใน LINE ได้เลย"
            : "คัดลอกลิงก์เอกสารแล้ว! นำไปวาง (Ctrl+V) ส่งใน LINE ได้เลย"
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
          ? "คัดลอกลิงก์ใบตรวจนับสต็อกแล้ว! นำไปวาง (Ctrl+V) ใน LINE ได้เลย"
          : "คัดลอกลิงก์เอกสารแล้ว! นำไปวาง (Ctrl+V) ส่งใน LINE ได้เลย"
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
      onCopiedToast?.("คัดลอกข้อความสรุปพร้อมลิงก์แล้ว! วางส่งใน LINE ได้ทันที");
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
        title="คัดลอกลิงก์สำหรับวางส่งใน LINE (ผู้รับเปิดดูได้ทันทีโดยไม่ต้องล็อกอิน)"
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
            <span>{compact ? "คัดลอกลิงก์" : "คัดลอกลิงก์ส่ง LINE"}</span>
          </>
        )}
      </button>

      <button
        type="button"
        disabled={loading}
        onClick={() => void handleOpenShareModal()}
        title="แชร์เอกสารเข้าแชท LINE หรือคัดลอกข้อความพร้อมลิงก์"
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
                      ? "แชร์ใบตรวจนับสต็อกอุปกรณ์ไปที่ LINE"
                      : "แชร์ใบเสนอราคา / เอกสารไปที่ LINE"}
                  </h3>
                  <p className="text-[11px] text-slate-500">
                    ลูกค้าหรือทีมงานกดลิงก์เปิดดูเอกสาร A4 และบันทึก PDF ได้ทันทีโดยไม่ต้องล็อกอิน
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
                  1. คัดลอกเฉพาะลิงก์ (วาง Ctrl+V ในแชท LINE บนคอมได้เลย)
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
                  2. คัดลอกข้อความสรุปพร้อมลิงก์ (พร้อมส่งให้ลูกค้าทันที)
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
