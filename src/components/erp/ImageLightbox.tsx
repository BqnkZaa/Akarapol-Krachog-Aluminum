"use client";

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
} from "react";
import { RotateCcw, X, ZoomIn, ZoomOut } from "lucide-react";

export interface LightboxPayload {
  src: string;
  title?: string;
  subtitle?: string;
}

interface ImageLightboxContextValue {
  openLightbox: (payload: LightboxPayload) => void;
  closeLightbox: () => void;
}

const ImageLightboxContext = createContext<ImageLightboxContextValue>({
  openLightbox: () => {},
  closeLightbox: () => {},
});

export function useImageLightbox() {
  return useContext(ImageLightboxContext);
}

function isAutoZoomableImage(img: HTMLImageElement): boolean {
  if (img.dataset.noZoom === "true" || img.closest("[data-no-zoom='true']")) {
    return false;
  }
  if (img.closest("[data-lightbox-modal='true']")) {
    return false;
  }
  if (img.dataset.zoomable === "true") {
    return true;
  }
  if (img.closest("a[href]")) {
    return false;
  }
  const rawSrc = (img.getAttribute("src") || img.currentSrc || "").trim();
  if (!rawSrc) return false;
  if (
    rawSrc.includes("/assets/brands/") ||
    rawSrc.includes("app-logo") ||
    rawSrc.includes("favicon")
  ) {
    return false;
  }
  return (
    rawSrc.includes("/assets/hardware/") ||
    rawSrc.includes("/assets/profiles/") ||
    rawSrc.includes("/assets/alupro/") ||
    rawSrc.includes("/assets/colors/") ||
    rawSrc.includes("/uploads/") ||
    rawSrc.startsWith("data:image/")
  );
}

export function ImageLightboxProvider({
  children,
}: {
  children: React.ReactNode;
}) {
  const [active, setActive] = useState<LightboxPayload | null>(null);
  const [scale, setScale] = useState(1);
  const [offset, setOffset] = useState({ x: 0, y: 0 });
  const [dragging, setDragging] = useState(false);
  const dragStartRef = useRef<{ x: number; y: number; ox: number; oy: number } | null>(
    null
  );

  const openLightbox = useCallback((payload: LightboxPayload) => {
    const cleanSrc = payload.src?.trim();
    if (!cleanSrc) return;
    setActive({
      src: cleanSrc,
      title: payload.title?.trim() || "รายละเอียดรูปภาพ",
      subtitle: payload.subtitle?.trim() || "",
    });
    setScale(1);
    setOffset({ x: 0, y: 0 });
  }, []);

  const closeLightbox = useCallback(() => {
    setActive(null);
    setScale(1);
    setOffset({ x: 0, y: 0 });
    setDragging(false);
    dragStartRef.current = null;
  }, []);

  const adjustZoom = useCallback((delta: number) => {
    setScale((prev) => {
      const next = Math.min(4.5, Math.max(0.75, Math.round((prev + delta) * 100) / 100));
      if (next <= 1) {
        setOffset({ x: 0, y: 0 });
      }
      return next;
    });
  }, []);

  const resetZoom = useCallback(() => {
    setScale(1);
    setOffset({ x: 0, y: 0 });
  }, []);

  useEffect(() => {
    function handleCaptureClick(e: MouseEvent) {
      const target = e.target;
      if (!(target instanceof Element)) return;
      const img =
        target instanceof HTMLImageElement
          ? target
          : target.closest("[data-zoomable-wrap='true']")?.querySelector("img") ?? null;
      if (!(img instanceof HTMLImageElement)) return;
      if (!isAutoZoomableImage(img)) return;

      const src = (img.currentSrc || img.getAttribute("src") || "").trim();
      if (!src) return;

      e.preventDefault();
      e.stopPropagation();

      const title =
        img.dataset.zoomTitle?.trim() ||
        img.getAttribute("alt")?.trim() ||
        "รายละเอียดรูปภาพ";
      const subtitle = img.dataset.zoomSubtitle?.trim() || "";
      openLightbox({ src, title, subtitle });
    }

    document.addEventListener("click", handleCaptureClick, true);
    return () => {
      document.removeEventListener("click", handleCaptureClick, true);
    };
  }, [openLightbox]);

  useEffect(() => {
    if (!active) return;
    function onKeyDown(e: KeyboardEvent) {
      if (e.key === "Escape") {
        e.preventDefault();
        closeLightbox();
      } else if (e.key === "+" || e.key === "=") {
        e.preventDefault();
        adjustZoom(0.25);
      } else if (e.key === "-") {
        e.preventDefault();
        adjustZoom(-0.25);
      } else if (e.key === "0") {
        e.preventDefault();
        resetZoom();
      }
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [active, adjustZoom, closeLightbox, resetZoom]);

  return (
    <ImageLightboxContext.Provider value={{ openLightbox, closeLightbox }}>
      {children}

      {active && (
        <div
          data-lightbox-modal="true"
          onClick={closeLightbox}
          className="fixed inset-0 z-[140] bg-slate-950/80 backdrop-blur-xs flex items-center justify-center p-3 sm:p-6 print:hidden select-none"
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-3xl max-h-[90vh] flex flex-col overflow-hidden"
          >
            {/* Top Bar */}
            <div className="px-4 py-3 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2 bg-slate-50/80">
              <div className="min-w-0 flex-1">
                <h3 className="text-sm sm:text-base font-bold text-slate-900 truncate">
                  {active.title}
                </h3>
                {active.subtitle && (
                  <p className="text-xs text-slate-500 truncate mt-0.5">
                    {active.subtitle}
                  </p>
                )}
              </div>

              <div className="flex items-center gap-1.5 shrink-0">
                <button
                  type="button"
                  onClick={() => adjustZoom(-0.25)}
                  title="ซูมออก (-)"
                  className="p-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-slate-700 cursor-pointer"
                >
                  <ZoomOut className="w-4 h-4" />
                </button>
                <span className="px-2 py-1 rounded-lg bg-slate-100 text-xs font-bold text-slate-700 font-sans tabular-nums min-w-[52px] text-center">
                  {Math.round(scale * 100)}%
                </span>
                <button
                  type="button"
                  onClick={() => adjustZoom(0.25)}
                  title="ซูมเข้า (+)"
                  className="p-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-slate-700 cursor-pointer"
                >
                  <ZoomIn className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={resetZoom}
                  title="รีเซ็ตขนาด 100%"
                  className="px-2 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-xs font-semibold text-slate-700 inline-flex items-center gap-1 cursor-pointer"
                >
                  <RotateCcw className="w-3.5 h-3.5" />
                  <span className="hidden sm:inline">ขนาดเดิม</span>
                </button>
                <button
                  type="button"
                  onClick={closeLightbox}
                  title="ปิดหน้าต่าง (Esc)"
                  className="p-1.5 rounded-lg bg-slate-900 hover:bg-slate-800 text-white cursor-pointer ml-1"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            </div>

            {/* Interactive Zoom & Pan Canvas */}
            <div
              onWheel={(e) => {
                e.preventDefault();
                adjustZoom(e.deltaY < 0 ? 0.2 : -0.2);
              }}
              onDoubleClick={() => {
                if (scale > 1.05) {
                  resetZoom();
                } else {
                  setScale(2.25);
                }
              }}
              onMouseDown={(e) => {
                if (scale <= 1.02) return;
                e.preventDefault();
                setDragging(true);
                dragStartRef.current = {
                  x: e.clientX,
                  y: e.clientY,
                  ox: offset.x,
                  oy: offset.y,
                };
              }}
              onMouseMove={(e) => {
                if (!dragging || !dragStartRef.current) return;
                setOffset({
                  x: dragStartRef.current.ox + (e.clientX - dragStartRef.current.x),
                  y: dragStartRef.current.oy + (e.clientY - dragStartRef.current.y),
                });
              }}
              onMouseUp={() => {
                setDragging(false);
                dragStartRef.current = null;
              }}
              onMouseLeave={() => {
                setDragging(false);
                dragStartRef.current = null;
              }}
              className={`relative flex-1 min-h-[320px] sm:min-h-[460px] max-h-[72vh] bg-white flex items-center justify-center overflow-hidden p-4 ${
                scale > 1.02
                  ? dragging
                    ? "cursor-grabbing"
                    : "cursor-grab"
                  : "cursor-zoom-in"
              }`}
            >
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={active.src}
                alt={active.title || "รูปขยาย"}
                draggable={false}
                style={{
                  transform: `translate(${offset.x}px, ${offset.y}px) scale(${scale})`,
                  transition: dragging ? "none" : "transform 120ms ease-out",
                }}
                className="max-w-full max-h-[64vh] object-contain pointer-events-none"
              />
            </div>

            {/* Footer Hint */}
            <div className="px-4 py-2 border-t border-slate-100 bg-slate-50 text-center text-[11px] text-slate-500">
              หมุนลูกกลิ้งเมาส์ หรือดับเบิลคลิกที่รูปเพื่อซูมขยาย · ลากเมาส์เพื่อเลื่อนดูรายละเอียด · กด Esc เพื่อปิด
            </div>
          </div>
        </div>
      )}
    </ImageLightboxContext.Provider>
  );
}
