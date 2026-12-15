"use client";

import { useEffect, useRef, useState } from "react";
import { Eraser, PenTool } from "lucide-react";

interface SignaturePadProps {
  label: string;
  sublabel?: string;
  value: string;
  onChange: (dataUrl: string) => void;
  height?: number;
  disabled?: boolean;
}

const EXPORT_W = 360;
const EXPORT_H = 130;

export default function SignaturePad({
  label,
  sublabel,
  value,
  onChange,
  height = 112,
  disabled = false,
}: SignaturePadProps) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const drawingRef = useRef(false);
  const hasStrokeRef = useRef(false);
  const [hasContent, setHasContent] = useState(Boolean(value));

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    ctx.clearRect(0, 0, EXPORT_W, EXPORT_H);
    if (!value) {
      hasStrokeRef.current = false;
      setHasContent(false);
      return;
    }

    let cancelled = false;
    const img = new window.Image();
    img.onload = () => {
      if (cancelled) return;
      ctx.clearRect(0, 0, EXPORT_W, EXPORT_H);
      ctx.drawImage(img, 0, 0, EXPORT_W, EXPORT_H);
      hasStrokeRef.current = true;
      setHasContent(true);
    };
    img.src = value;
    return () => {
      cancelled = true;
    };
  }, [value]);

  function getCoords(e: React.PointerEvent<HTMLCanvasElement>) {
    const canvas = canvasRef.current!;
    const rect = canvas.getBoundingClientRect();
    const scaleX = EXPORT_W / Math.max(1, rect.width);
    const scaleY = EXPORT_H / Math.max(1, rect.height);
    return {
      x: (e.clientX - rect.left) * scaleX,
      y: (e.clientY - rect.top) * scaleY,
    };
  }

  function handlePointerDown(e: React.PointerEvent<HTMLCanvasElement>) {
    if (disabled) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    canvas.setPointerCapture(e.pointerId);
    drawingRef.current = true;
    const { x, y } = getCoords(e);
    ctx.strokeStyle = "#0F172A";
    ctx.lineWidth = 2.4;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.beginPath();
    ctx.moveTo(x, y);
    // Draw a subtle dot so quick taps also register
    ctx.lineTo(x + 0.1, y + 0.1);
    ctx.stroke();
    hasStrokeRef.current = true;
    setHasContent(true);
  }

  function handlePointerMove(e: React.PointerEvent<HTMLCanvasElement>) {
    if (!drawingRef.current || disabled) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    const { x, y } = getCoords(e);
    ctx.lineTo(x, y);
    ctx.stroke();
  }

  function finishStroke(e: React.PointerEvent<HTMLCanvasElement>) {
    if (!drawingRef.current) return;
    drawingRef.current = false;
    const canvas = canvasRef.current;
    if (!canvas) return;
    try {
      if (canvas.hasPointerCapture(e.pointerId)) {
        canvas.releasePointerCapture(e.pointerId);
      }
    } catch {
      // ignore release failure
    }
    if (hasStrokeRef.current) {
      onChange(canvas.toDataURL("image/png"));
    }
  }

  function handleClear() {
    if (disabled) return;
    const canvas = canvasRef.current;
    if (canvas) {
      const ctx = canvas.getContext("2d");
      ctx?.clearRect(0, 0, EXPORT_W, EXPORT_H);
    }
    hasStrokeRef.current = false;
    setHasContent(false);
    onChange("");
  }

  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between gap-2">
        <label className="text-xs font-bold text-slate-700 flex items-center gap-1.5">
          <PenTool className="w-3.5 h-3.5 text-amber-600" />
          <span>{label}</span>
          {sublabel && (
            <span className="font-normal text-slate-500">({sublabel})</span>
          )}
        </label>
        {hasContent && !disabled && (
          <button
            type="button"
            onClick={handleClear}
            className="inline-flex items-center gap-1 text-[11px] font-semibold text-red-600 hover:text-red-700 px-2 py-0.5 rounded hover:bg-red-50 cursor-pointer"
          >
            <Eraser className="w-3 h-3" />
            ล้างลายเซ็น
          </button>
        )}
      </div>
      <div
        className="relative rounded-xl border border-dashed border-slate-300 bg-slate-50/70 overflow-hidden select-none"
        style={{ height }}
      >
        {!hasContent && (
          <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center text-slate-400 text-xs gap-0.5">
            <span>เซ็นลายเซ็นที่นี่ด้วยนิ้ว ปากกา หรือเมาส์</span>
            <span className="text-[10px]">(ไม่บังคับ — เว้นว่างเพื่อเซ็นปากกาบนกระดาษได้)</span>
          </div>
        )}
        <canvas
          ref={canvasRef}
          width={EXPORT_W}
          height={EXPORT_H}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={finishStroke}
          onPointerCancel={finishStroke}
          className="w-full h-full block touch-none cursor-crosshair"
        />
      </div>
    </div>
  );
}
