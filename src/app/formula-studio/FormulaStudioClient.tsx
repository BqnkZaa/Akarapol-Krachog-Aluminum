"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import Image from "next/image";
import {
  Check,
  Copy,
  Download,
  FileJson,
  Layers,
  Plus,
  Search,
  Sparkles,
  Trash2,
  Upload,
  Wrench,
  X,
  CopyPlus,
  RotateCcw,
  BookOpen,
  CheckCircle2,
  Cloud,
  CloudUpload,
  RefreshCw,
  LayoutDashboard,
  Camera,
  Layers2,
} from "lucide-react";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { resolveWebPatternImage } from "@/lib/pattern-image-map";
import {
  resolveWebHardwareImage,
  resolveWebProfileImage,
  sanitizeStudioCustomImageUrl,
} from "@/lib/studio-asset-map";

export type CatalogProfile = {
  brand: string;
  code: string;
  name: string;
  stockMm: number;
};

export type CatalogHardware = {
  brand: string;
  subCategory: string;
  code: string;
  name: string;
  unit: string;
  price: number;
};

export type CatalogBrand = {
  id: string;
  title: string;
  priceBrandKey: string;
  systems: string[];
};

export type CatalogCategory = {
  id: string;
  title: string;
  directSystems: string[];
  brands: CatalogBrand[];
};

export type StudioCatalogData = {
  profiles: CatalogProfile[];
  hardware: CatalogHardware[];
  categories: CatalogCategory[];
};

type CutSpec = {
  section: string;
  code: string;
  name: string;
  stockMm: number;
  qty: number;
  qtyText: string;
  qtyFormula?: string;
  angle: string;
  formula: string;
  imageUrl?: string;
};

type GlassSpec = {
  name: string;
  qty: number;
  qtyText: string;
  qtyFormula?: string;
  siteCut: boolean;
  wFormula: string;
  hFormula: string;
};

type HardwareSpec = {
  code: string;
  name: string;
  qtyText: string;
  imageUrl?: string;
};

type PatternCopyScope = "cuts" | "hardware" | "both";

function StudioThumbImg({
  src,
  alt,
  className,
  fallbackKind = "hw",
}: {
  src: string;
  alt: string;
  className?: string;
  fallbackKind?: "hw" | "profile" | "pattern";
}) {
  const [failedSrc, setFailedSrc] = useState<string | null>(null);
  if (!src || failedSrc === src) {
    if (fallbackKind === "profile") {
      return <Layers className="w-4 h-4 text-slate-300" />;
    }
    if (fallbackKind === "pattern") {
      return <Layers2 className="w-4 h-4 text-slate-300" />;
    }
    return <Wrench className="w-4 h-4 text-slate-300" />;
  }
  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={src}
      alt={alt}
      loading="lazy"
      decoding="async"
      data-zoomable="true"
      data-zoom-title={alt}
      title="คลิกเพื่อขยายดูรูปใหญ่"
      onError={() => setFailedSrc(src)}
      className={`${className ?? "w-full h-full object-contain"} cursor-zoom-in`}
    />
  );
}

type DimMode = "WH" | "WH_H1" | "WH_LIGHTS" | "CORNER_W1W2";

type StudioSystem = {
  id: string;
  categoryId: string;
  brandId: string;
  brandTitle: string;
  priceBrandKey: string;
  brandLogoPath?: string | null;
  systemTitle: string;
  patternTitle: string;
  patternSubtitle: string;
  patternImagePath?: string | null;
  profileImagesJson?: string;
  dimMode: DimMode;
  enabled: boolean;
  cuts: CutSpec[];
  glasses: GlassSpec[];
  hardware: HardwareSpec[];
  createdAt: string;
  updatedAt: string;
  localOnly?: boolean;
  localDirty?: boolean;
};

type BuiltinTablePayload = {
  cuts: CutSpec[];
  glasses: GlassSpec[];
  hardware: HardwareSpec[];
};

type BuiltinPatternEntry = {
  id: string;
  categoryId: string;
  categoryTitle: string;
  brandId: string;
  brandTitle: string;
  priceBrandKey: string;
  systemTitle: string;
  title: string;
  subtitle: string;
  dimMode: DimMode;
  foldingPanels?: number;
  tableRef: string;
  tableKey: string;
  tableHeader: string;
};

type BuiltinCatalogPayload = {
  patternCount: number;
  uniqueTableCount: number;
  patterns: BuiltinPatternEntry[];
  tables: Record<string, BuiltinTablePayload>;
};

type BuiltinOverrideRecord = {
  patternId: string;
  tableKey: string;
  tableHeader: string;
  cuts: CutSpec[];
  glasses: GlassSpec[];
  hardware: HardwareSpec[];
  updatedAt: string;
  localOnly?: boolean;
  localDirty?: boolean;
};

const STORAGE_KEY = "akkaraphon_pc_formula_studio_v1";
const OVERRIDES_STORAGE_KEY = "akkaraphon_pc_formula_overrides_v1";
const STARTER_ID = "cust_pc_starter_swing_double";
const STARTER_TS = "2026-12-02T00:00:00.000Z";

const SECTION_OPTIONS = [
  "วงกบ / เฟรม",
  "กรอบบาน",
  "คิ้วกระจก / ลูกฟัก",
  "ช่องแสงเสริม",
  "มุ้งลวด",
  "อื่นๆ",
];

const ANGLE_OPTIONS = ["90° / 90°", "45° / 45°", "45° / 90°", "ตัดตรงตามแบบ"];

const FORMULA_TOKENS = [
  "W",
  "H",
  "H1",
  "SL",
  "NL",
  "SR",
  "NR",
  "TH",
  "NT",
  "W_ALL",
  "H_ALL",
  "วัดตามจริง",
];

// Safe pure-TS recursive descent evaluator (no eval / no Function)
function evaluateFormula(
  rawExpr: string,
  vars: Record<string, number>,
  allowNonPositive = false
): { ok: boolean; siteMeasured?: boolean; value?: number; error?: string } {
  const trimmed = rawExpr.trim();
  if (!trimmed) return { ok: false, error: "ว่าง" };
  if (trimmed.includes("วัดตามจริง") || trimmed.includes("หน้างาน")) {
    const estMatch = trimmed.match(/ประมาณการรวม\s*(.+)\)\s*$/);
    if (estMatch && estMatch[1]) {
      const estRes = evaluateFormula(estMatch[1], vars);
      if (!estRes.ok) {
        return { ok: false, error: `ประมาณการรวมผิดพลาด: ${estRes.error}` };
      }
    }
    return { ok: true, siteMeasured: true };
  }

  let expr = trimmed
    .replace(/\s*\(ค่าคงที่\)/g, "")
    .replace(/×/g, "*")
    .replace(/÷/g, "/")
    .replace(/–|−/g, "-");

  // Sort variable names longest-first so W_ALL matches before W, H_ALL before H, H1 before H
  const sortedKeys = Object.keys(vars).sort((a, b) => b.length - a.length);
  for (const key of sortedKeys) {
    const re = new RegExp(`\\b${key}\\b`, "g");
    expr = expr.replace(re, String(vars[key]));
  }

  const tokens: string[] = [];
  let i = 0;
  while (i < expr.length) {
    const ch = expr[i];
    if (/\s/.test(ch)) {
      i++;
      continue;
    }
    if (/[0-9.]/.test(ch)) {
      let num = "";
      while (i < expr.length && /[0-9.]/.test(expr[i])) {
        num += expr[i++];
      }
      tokens.push(num);
      continue;
    }
    if ("+-*/()".includes(ch)) {
      tokens.push(ch);
      i++;
      continue;
    }
    return { ok: false, error: `ตัวอักษรไม่รู้จัก "${ch}"` };
  }

  let pos = 0;
  function parseExpr(): number {
    let left = parseTerm();
    while (pos < tokens.length && (tokens[pos] === "+" || tokens[pos] === "-")) {
      const op = tokens[pos++];
      const right = parseTerm();
      left = op === "+" ? left + right : left - right;
    }
    return left;
  }

  function parseTerm(): number {
    let left = parseFactor();
    while (pos < tokens.length && (tokens[pos] === "*" || tokens[pos] === "/")) {
      const op = tokens[pos++];
      const right = parseFactor();
      if (op === "/") {
        if (Math.abs(right) < 1e-9) throw new Error("หารด้วย 0");
        left = left / right;
      } else {
        left = left * right;
      }
    }
    return left;
  }

  function parseFactor(): number {
    if (pos >= tokens.length) throw new Error("สูตรไม่สมบูรณ์");
    const tok = tokens[pos];
    if (tok === "+") {
      pos++;
      return parseFactor();
    }
    if (tok === "-") {
      pos++;
      return -parseFactor();
    }
    if (tok === "(") {
      pos++;
      const val = parseExpr();
      if (tokens[pos] !== ")") throw new Error("วงเล็บไม่ครบ");
      pos++;
      return val;
    }
    const num = Number(tok);
    if (Number.isNaN(num)) throw new Error(`ค่าไม่ถูกต้อง "${tok}"`);
    pos++;
    return num;
  }

  try {
    const val = parseExpr();
    if (pos !== tokens.length) {
      return { ok: false, error: "รูปแบบสูตรไม่ถูกต้อง" };
    }
    if (!Number.isFinite(val)) return { ok: false, error: "ค่าผิดพลาด" };
    const rounded = Math.round(val * 10) / 10;
    if (!allowNonPositive && rounded <= 0) {
      return { ok: false, error: `ค่าติดลบ/ศูนย์ (${rounded} มม.)` };
    }
    return { ok: true, value: rounded };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "สูตรผิดพลาด",
    };
  }
}

function makeStarterSystem(
  preset: "swing_double" | "sliding_2" | "with_lights",
  fixedId?: string
): StudioSystem {
  const now = fixedId ? "2026-12-02T00:00:00.000Z" : new Date().toISOString();
  const id =
    fixedId ?? `cust_pc_${Date.now()}_${Math.floor(Math.random() * 1000)}`;

  if (preset === "swing_double") {
    return {
      id,
      categoryId: "cat1_market",
      brandId: "cat1_market",
      brandTitle: "ชุดตลาด",
      priceBrandKey: "MARKET",
      systemTitle: "ประตูบานสวิง",
      patternTitle: "ประตูบานสวิงคู่ (กำหนดเอง)",
      patternSubtitle: "สร้างจาก PC Formula Studio",
      dimMode: "WH",
      enabled: true,
      cuts: [
        {
          section: "วงกบ / เฟรม",
          code: "เสาวงกบ (กล่องเรียบ)",
          name: "เสาวงกบประตูข้าง (กล่องเรียบ 4 นิ้ว)",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "90° / 90°",
          formula: "H",
        },
        {
          section: "วงกบ / เฟรม",
          code: "ขวางวงกบบน",
          name: "ขวางวงกบบนประตู",
          stockMm: 6400,
          qty: 1,
          qtyText: "1 ชิ้น",
          angle: "90° / 90°",
          formula: "W - 90",
        },
        {
          section: "กรอบบาน",
          code: "เสาบานสวิง (เสาตั้ง)",
          name: "เสาตั้งประตูบานสวิง (ข้าง/กลาง)",
          stockMm: 6400,
          qty: 4,
          qtyText: "4 ชิ้น",
          angle: "90° / 90°",
          formula: "H - 60",
        },
        {
          section: "กรอบบาน",
          code: "ขวางบนบานสวิง",
          name: "ขวางบนบานสวิง",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "90° / 90°",
          formula: "(W - 314) / 2",
        },
        {
          section: "กรอบบาน",
          code: "ขวางล่างบานสวิง",
          name: "ขวางล่างบานสวิง",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "90° / 90°",
          formula: "(W - 314) / 2",
        },
      ],
      glasses: [
        {
          name: "กระจกประตูบานสวิงคู่",
          qty: 2,
          qtyText: "2 แผ่น",
          siteCut: false,
          wFormula: "(W - 340) / 2",
          hFormula: "H - 200",
        },
      ],
      hardware: [
        { code: "MKT-SW-CLS", name: "โช้คบานสวิง + แกนหมุนบน-ล่าง", qtyText: "2 ชุด" },
        { code: "MKT-SW-HDL", name: "มือจับบานสวิง (คู่)", qtyText: "2 คู่" },
        { code: "MKT-SW-LCK", name: "ชุดกุญแจบานสวิง", qtyText: "1 ชุด" },
      ],
      createdAt: now,
      updatedAt: now,
    };
  }

  if (preset === "with_lights") {
    return {
      id,
      categoryId: "cat2_pattana",
      brandId: "c2_aluframe_mp",
      brandTitle: "ALUFRAME (อลูเฟรม)",
      priceBrandKey: "ALUFRAME",
      systemTitle: "ชุดบานกระทุ้ง / บานเปิด / บานตาย โมเดิร์น ไพร์ม (1.2 มม.)",
      patternTitle: "ประตูบานเปิดคู่ + ช่องแสงข้างและบน",
      patternSubtitle: "รองรับตัวแปรช่องแสง SL/SR/TH",
      dimMode: "WH_LIGHTS",
      enabled: true,
      cuts: [
        {
          section: "วงกบ / เฟรม",
          code: "A3-001-12",
          name: "กล่องก้าน Hollo 101.6 mm. (บน-ล่าง)",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "45° / 45°",
          formula: "W",
        },
        {
          section: "วงกบ / เฟรม",
          code: "A3-002-12",
          name: "กล่องก้านบน-ข้าง 101.6 mm. (ซ้าย-ขวา)",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "45° / 45°",
          formula: "H",
        },
        {
          section: "กรอบบาน",
          code: "A3-013-12",
          name: "กรอบบานเปิด โมเดิร์น ไพร์ม (ตั้ง)",
          stockMm: 6400,
          qty: 4,
          qtyText: "4 ชิ้น",
          angle: "45° / 45°",
          formula: "H - 56",
        },
        {
          section: "กรอบบาน",
          code: "A3-013-12",
          name: "กรอบบานเปิด โมเดิร์น ไพร์ม (นอน)",
          stockMm: 6400,
          qty: 4,
          qtyText: "4 ชิ้น",
          angle: "45° / 45°",
          formula: "(W - 64) / 2",
        },
        {
          section: "ช่องแสงเสริม",
          code: "A3-001-12",
          name: "กล่องก้านช่องแสงบน (กว้างรวม)",
          stockMm: 6400,
          qty: 2,
          qtyText: "2 ชิ้น",
          angle: "90° / 90°",
          formula: "W_ALL",
        },
        {
          section: "ช่องแสงเสริม",
          code: "A3-009-12",
          name: "กล่องก้านสองทางคิ้วนอก (เสาแบ่งช่องแสงขวา)",
          stockMm: 6400,
          qty: 5,
          qtyText: "5 ชิ้น",
          angle: "90° / 90°",
          formula: "H_ALL - 60",
        },
      ],
      glasses: [
        {
          name: "กระจกบานเปิดคู่",
          qty: 2,
          qtyText: "2 แผ่น",
          siteCut: false,
          wFormula: "(W - 344) / 2",
          hFormula: "H - 196",
        },
        {
          name: "กระจกช่องแสงบน",
          qty: 1,
          qtyText: "1 แผ่น",
          siteCut: false,
          wFormula: "W - 66",
          hFormula: "TH - 66",
        },
      ],
      hardware: [
        { code: "ACF-EUCA017", name: "มือจับ (Fork)", qtyText: "2 ชุด" },
        { code: "ACF-EUCA001", name: "บานพับ Hinge 80 กก.", qtyText: "6 ตัว" },
      ],
      createdAt: now,
      updatedAt: now,
    };
  }

  return {
    id,
    categoryId: "cat2_pattana",
    brandId: "c2_alumet",
    brandTitle: "ALUMET (Smart X)",
    priceBrandKey: "ALUMET",
    systemTitle: "บานเลื่อน Smart X",
    patternTitle: "บานเลื่อนสลับ 2 บาน (กำหนดเอง)",
    patternSubtitle: "สร้างจาก PC Formula Studio",
    dimMode: "WH",
    enabled: true,
    cuts: [
      {
        section: "วงกบ / เฟรม",
        code: "SF-X110",
        name: "เฟรมบน-ข้างช่องแสง / วงกบ สมาร์ท เอ็กซ์",
        stockMm: 6400,
        qty: 3,
        qtyText: "3 ชิ้น",
        angle: "90° / 90°",
        formula: "W - 50",
      },
      {
        section: "วงกบ / เฟรม",
        code: "SF-X109",
        name: "เฟรมล่างช่องแสง / วงกบ สมาร์ท เอ็กซ์",
        stockMm: 6400,
        qty: 1,
        qtyText: "1 ชิ้น",
        angle: "90° / 90°",
        formula: "W - 50",
      },
      {
        section: "กรอบบาน",
        code: "SS-X201",
        name: "เสากุญแจมัลติพอยท์ ร่อง 16 สมาร์ท เอ็กซ์",
        stockMm: 6400,
        qty: 4,
        qtyText: "4 ชิ้น",
        angle: "90° / 90°",
        formula: "H - 65",
      },
      {
        section: "กรอบบาน",
        code: "SS-X203",
        name: "ขวางบน-ล่าง (ล้อตลับ) ร่อง 16 สมาร์ท เอ็กซ์",
        stockMm: 6400,
        qty: 4,
        qtyText: "4 ชิ้น",
        angle: "90° / 90°",
        formula: "(W / 2) - 8",
      },
    ],
    glasses: [
      {
        name: "กระจกบานเลื่อน",
        qty: 2,
        qtyText: "2 แผ่น",
        siteCut: false,
        wFormula: "(W / 2) - 68",
        hFormula: "H - 140",
      },
    ],
    hardware: [
      { code: "AAL-MTSL040", name: "ล้อ 1622 (30 กก./คู่)", qtyText: "2 คู่" },
      { code: "AAL-MTSL024", name: "ตะขอล็อก", qtyText: "2 ชุด" },
    ],
    createdAt: now,
    updatedAt: now,
  };
}

function toAppCustomSystemJson(sys: StudioSystem) {
  const tableMode =
    sys.dimMode === "CORNER_W1W2" ? "cornerW1W2" : "standardMultiRow";
  const auxType = sys.dimMode === "WH_H1" ? "refHeightH1" : "none";
  const auxLabel = sys.dimMode === "WH_H1" ? "สูงบานหลัก H1 (มม.)" : null;
  const effectiveBrandId =
    sys.categoryId === "cat1_market" ? "cat1_market" : sys.brandId;
  const effectiveBrandTitle =
    sys.categoryId === "cat1_market" ? "ชุดตลาด" : sys.brandTitle.trim();
  const effectivePriceKey =
    sys.categoryId === "cat1_market"
      ? "MARKET"
      : (sys.priceBrandKey.trim().toUpperCase() || "CUSTOM");

  let parsedProfileImagePaths: Record<string, unknown> = {};
  if (typeof sys.profileImagesJson === "string" && sys.profileImagesJson.trim()) {
    try {
      const parsed = JSON.parse(sys.profileImagesJson) as unknown;
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        parsedProfileImagePaths = parsed as Record<string, unknown>;
      }
    } catch {
      parsedProfileImagePaths = {};
    }
  }

  return {
    id: sys.id,
    categoryId: sys.categoryId,
    brandId: effectiveBrandId,
    brandTitle: effectiveBrandTitle || "ชุดโปรไฟล์ใหม่",
    priceBrandKey: effectivePriceKey,
    brandLogoPath: sys.brandLogoPath ?? null,
    systemTitle: sys.systemTitle.trim() || "บานเลื่อน",
    patternTitle: sys.patternTitle.trim() || "รูปแบบบานใหม่",
    patternSubtitle: sys.patternSubtitle.trim(),
    patternImagePath: sys.patternImagePath ?? null,
    tableMode,
    auxType,
    auxLabel,
    formulaTable: {
      key: sys.id,
      header: sys.patternTitle.trim() || "รูปแบบบานใหม่",
      cuts: sys.cuts
        .filter((c) => c.code.trim() !== "" || c.name.trim() !== "")
        .map((c) => {
          const qf = c.qtyFormula?.trim() ?? "";
          const q = Math.max(1, Number(c.qty) || 1);
          const cleanImg = sanitizeStudioCustomImageUrl(c.imageUrl);
          return {
            section: c.section || "กรอบบาน",
            code: c.code.trim(),
            name: c.name.trim() || c.code.trim(),
            stockMm:
              c.stockMm === 0 || String(c.stockMm) === "0"
                ? 0
                : Number(c.stockMm) > 0
                ? Number(c.stockMm)
                : 6400,
            qty: q,
            qtyText: qf ? `${qf} ชิ้น` : `${q} ชิ้น`,
            ...(qf ? { qtyFormula: qf } : {}),
            angle: c.angle || "90° / 90°",
            formula: c.formula.trim() || "วัดตามจริง",
            ...(cleanImg ? { imageUrl: cleanImg } : {}),
          };
        }),
      glasses: sys.glasses
        .filter((g) => g.name.trim() !== "")
        .map((g) => {
          const qf = g.qtyFormula?.trim() ?? "";
          const q = Math.max(1, Number(g.qty) || 1);
          return {
            name: g.name.trim(),
            qty: q,
            qtyText: qf ? `${qf} แผ่น` : `${q} แผ่น`,
            ...(qf ? { qtyFormula: qf } : {}),
            siteCut: Boolean(g.siteCut),
            wFormula: g.siteCut ? "" : g.wFormula.trim(),
            hFormula: g.siteCut ? "" : g.hFormula.trim(),
          };
        }),
      hardware: sys.hardware
        .filter((h) => h.code.trim() !== "" || h.name.trim() !== "")
        .map((h) => {
          const cleanImg = sanitizeStudioCustomImageUrl(h.imageUrl);
          return {
            code: h.code.trim(),
            name: h.name.trim() || h.code.trim(),
            qtyText: h.qtyText.trim() || "1 ชิ้น",
            ...(cleanImg ? { imageUrl: cleanImg } : {}),
          };
        }),
    },
    profileImagePaths: parsedProfileImagePaths,
    enabled: sys.enabled,
    createdAt: sys.createdAt,
    updatedAt: new Date().toISOString(),
  };
}

function fromAppCustomSystemJson(raw: Record<string, unknown>): StudioSystem {
  const now = new Date().toISOString();
  const ft = (raw.formulaTable as Record<string, unknown> | undefined) ?? {};
  const cutsRaw = Array.isArray(ft.cuts) ? ft.cuts : [];
  const glassesRaw = Array.isArray(ft.glasses) ? ft.glasses : [];
  const hwRaw = Array.isArray(ft.hardware) ? ft.hardware : [];

  const cuts: CutSpec[] = normalizeCutSpecs(cutsRaw);
  const glasses: GlassSpec[] = normalizeGlassSpecs(glassesRaw);
  const hardware: HardwareSpec[] = normalizeHwSpecs(hwRaw);

  const hasLightsVars =
    cuts.some((c) =>
      /\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b/.test(
        `${c.formula} ${c.qtyFormula ?? ""}`
      )
    ) ||
    glasses.some((g) =>
      /\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b/.test(
        `${g.wFormula} ${g.hFormula} ${g.qtyFormula ?? ""}`
      )
    );

  let dimMode: DimMode = "WH";
  if (raw.tableMode === "cornerW1W2") dimMode = "CORNER_W1W2";
  else if (hasLightsVars) dimMode = "WH_LIGHTS";
  else if (raw.auxType === "refHeightH1" || raw.auxType === "transomHeightHt")
    dimMode = "WH_H1";

  const brandLogoPath =
    "brandLogoPath" in raw
      ? raw.brandLogoPath === null
        ? null
        : typeof raw.brandLogoPath === "string"
        ? raw.brandLogoPath
        : undefined
      : undefined;
  const patternImagePath =
    "patternImagePath" in raw
      ? raw.patternImagePath === null
        ? null
        : typeof raw.patternImagePath === "string"
        ? raw.patternImagePath
        : undefined
      : undefined;
  let profileImagesJson: string | undefined;
  if (typeof raw.profileImagesJson === "string") {
    profileImagesJson = raw.profileImagesJson;
  } else if (
    raw.profileImagePaths &&
    typeof raw.profileImagePaths === "object" &&
    !Array.isArray(raw.profileImagePaths)
  ) {
    profileImagesJson = JSON.stringify(raw.profileImagePaths);
  }

  return {
    id: String(raw.id ?? `cust_pc_${Date.now()}`),
    categoryId: String(raw.categoryId ?? "cat2_pattana"),
    brandId: String(raw.brandId ?? "cust_brand"),
    brandTitle: String(raw.brandTitle ?? "ชุดโปรไฟล์ใหม่"),
    priceBrandKey: String(raw.priceBrandKey ?? "CUSTOM"),
    ...(brandLogoPath !== undefined ? { brandLogoPath } : {}),
    systemTitle: String(raw.systemTitle ?? "บานเลื่อน"),
    patternTitle: String(raw.patternTitle ?? "รูปแบบบานใหม่"),
    patternSubtitle: String(raw.patternSubtitle ?? ""),
    ...(patternImagePath !== undefined ? { patternImagePath } : {}),
    ...(profileImagesJson !== undefined ? { profileImagesJson } : {}),
    dimMode,
    enabled: raw.enabled === undefined ? true : Boolean(raw.enabled),
    cuts,
    glasses,
    hardware,
    createdAt: String(raw.createdAt ?? now),
    updatedAt: String(raw.updatedAt ?? now),
  };
}

function normalizeCutSpecs(rawList: unknown[]): CutSpec[] {
  return rawList.map((item) => {
    const c = item as Record<string, unknown>;
    const qty = Math.max(1, Number(c.qty ?? 1) || 1);
    const qtyFormula =
      typeof c.qtyFormula === "string" && c.qtyFormula.trim()
        ? c.qtyFormula.trim()
        : undefined;
    const cleanImg = sanitizeStudioCustomImageUrl(
      typeof c.imageUrl === "string" ? c.imageUrl : undefined
    );
    return {
      section: String(c.section ?? "กรอบบาน"),
      code: String(c.code ?? ""),
      name: String(c.name ?? ""),
      stockMm:
        c.stockMm === 0 || c.stockMm === "0"
          ? 0
          : Number(c.stockMm) > 0
          ? Number(c.stockMm)
          : 6400,
      qty,
      qtyText: String(c.qtyText ?? `${qty} ชิ้น`),
      qtyFormula,
      angle: String(c.angle ?? "90° / 90°"),
      formula: String(c.formula ?? "W"),
      ...(cleanImg ? { imageUrl: cleanImg } : {}),
    };
  });
}

function normalizeGlassSpecs(rawList: unknown[]): GlassSpec[] {
  return rawList.map((item) => {
    const g = item as Record<string, unknown>;
    const qty = Math.max(1, Number(g.qty ?? 1) || 1);
    const qtyFormula =
      typeof g.qtyFormula === "string" && g.qtyFormula.trim()
        ? g.qtyFormula.trim()
        : undefined;
    return {
      name: String(g.name ?? "กระจก"),
      qty,
      qtyText: String(g.qtyText ?? `${qty} แผ่น`),
      qtyFormula,
      siteCut: Boolean(g.siteCut),
      wFormula: String(g.wFormula ?? ""),
      hFormula: String(g.hFormula ?? ""),
    };
  });
}

function normalizeHwSpecs(rawList: unknown[]): HardwareSpec[] {
  return rawList.map((item) => {
    const h = item as Record<string, unknown>;
    const cleanImg = sanitizeStudioCustomImageUrl(
      typeof h.imageUrl === "string" ? h.imageUrl : undefined
    );
    return {
      code: String(h.code ?? ""),
      name: String(h.name ?? ""),
      qtyText: String(h.qtyText ?? "1 ชิ้น"),
      ...(cleanImg ? { imageUrl: cleanImg } : {}),
    };
  });
}

function toAppFormulaOverrideJson(ov: BuiltinOverrideRecord) {
  return {
    patternId: ov.patternId,
    formulaTable: {
      key: ov.tableKey || ov.patternId,
      header: ov.tableHeader || ov.patternId,
      cuts: ov.cuts
        .filter((c) => c.code.trim() !== "" || c.name.trim() !== "")
        .map((c) => {
          const qf = c.qtyFormula?.trim() ?? "";
          const q = Math.max(1, Number(c.qty) || 1);
          const cleanImg = sanitizeStudioCustomImageUrl(c.imageUrl);
          return {
            section: c.section || "กรอบบาน",
            code: c.code.trim() || c.name.trim(),
            name: c.name.trim() || c.code.trim(),
            stockMm:
              c.stockMm === 0 || String(c.stockMm) === "0"
                ? 0
                : Number(c.stockMm) > 0
                ? Number(c.stockMm)
                : 6400,
            qty: q,
            qtyText: qf ? `${qf} ชิ้น` : `${q} ชิ้น`,
            ...(qf ? { qtyFormula: qf } : {}),
            angle: c.angle || "90° / 90°",
            formula: c.formula.trim() || "วัดตามจริง",
            ...(cleanImg ? { imageUrl: cleanImg } : {}),
          };
        }),
      glasses: ov.glasses
        .filter((g) => g.name.trim() !== "")
        .map((g) => {
          const qf = g.qtyFormula?.trim() ?? "";
          const q = Math.max(1, Number(g.qty) || 1);
          return {
            name: g.name.trim(),
            qty: q,
            qtyText: qf ? `${qf} แผ่น` : `${q} แผ่น`,
            ...(qf ? { qtyFormula: qf } : {}),
            siteCut: Boolean(g.siteCut),
            wFormula: g.siteCut ? "" : g.wFormula.trim(),
            hFormula: g.siteCut ? "" : g.hFormula.trim(),
          };
        }),
      hardware: ov.hardware
        .filter((h) => h.code.trim() !== "" || h.name.trim() !== "")
        .map((h) => {
          const cleanImg = sanitizeStudioCustomImageUrl(h.imageUrl);
          return {
            code: h.code.trim(),
            name: h.name.trim() || h.code.trim(),
            qtyText: h.qtyText.trim() || "1 ชิ้น",
            ...(cleanImg ? { imageUrl: cleanImg } : {}),
          };
        }),
    },
    updatedAt: ov.updatedAt || new Date().toISOString(),
  };
}

async function compressImageFileToDataUrl(
  file: File,
  maxSide = 260
): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error("อ่านไฟล์รูปภาพไม่สำเร็จ"));
    reader.onload = () => {
      const img = new window.Image();
      img.onerror = () => reject(new Error("ไฟล์รูปภาพไม่ถูกต้อง"));
      img.onload = () => {
        let w = img.naturalWidth || maxSide;
        let h = img.naturalHeight || maxSide;
        if (w > maxSide || h > maxSide) {
          const ratio = Math.min(maxSide / w, maxSide / h);
          w = Math.max(1, Math.round(w * ratio));
          h = Math.max(1, Math.round(h * ratio));
        }
        const canvas = document.createElement("canvas");
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext("2d");
        if (!ctx) {
          reject(new Error("ไม่สามารถประมวลผลรูปภาพได้"));
          return;
        }
        ctx.fillStyle = "#FFFFFF";
        ctx.fillRect(0, 0, w, h);
        ctx.drawImage(img, 0, 0, w, h);
        const dataUrl = canvas.toDataURL("image/jpeg", 0.8);
        const safe = sanitizeStudioCustomImageUrl(dataUrl);
        if (!safe) {
          reject(new Error("ขนาดรูปภาพใหญ่เกินกำหนด กรุณาเลือกรูปอื่น"));
          return;
        }
        resolve(safe);
      };
      img.src = String(reader.result ?? "");
    };
    reader.readAsDataURL(file);
  });
}

function fromAppFormulaOverrideJson(
  raw: Record<string, unknown>
): BuiltinOverrideRecord | null {
  const patternId = String(raw.patternId ?? "").trim();
  if (!patternId || patternId.startsWith("__pat_img__:")) return null;
  const ft = (raw.formulaTable as Record<string, unknown> | undefined) ?? {};
  return {
    patternId,
    tableKey: String(ft.key ?? patternId),
    tableHeader: String(ft.header ?? patternId),
    cuts: normalizeCutSpecs(Array.isArray(ft.cuts) ? ft.cuts : []),
    glasses: normalizeGlassSpecs(Array.isArray(ft.glasses) ? ft.glasses : []),
    hardware: normalizeHwSpecs(Array.isArray(ft.hardware) ? ft.hardware : []),
    updatedAt: String(raw.updatedAt ?? new Date().toISOString()),
  };
}

export default function FormulaStudioClient({
  catalog,
}: {
  catalog: StudioCatalogData;
}) {
  const [workspaceMode, setWorkspaceMode] = useState<"builtins" | "custom">(
    "builtins"
  );
  const [systems, setSystems] = useState<StudioSystem[]>(() => [
    makeStarterSystem("swing_double", STARTER_ID),
  ]);
  const [activeId, setActiveId] = useState<string>(STARTER_ID);
  const [hydrated, setHydrated] = useState(false);

  // Built-in 540 App Patterns & In-Place Overrides State
  const [builtinsData, setBuiltinsData] =
    useState<BuiltinCatalogPayload | null>(null);
  const [builtinsLoading, setBuiltinsLoading] = useState(true);
  const [builtinsError, setBuiltinsError] = useState<string | null>(null);
  const [activeBuiltinId, setActiveBuiltinId] = useState<string>("c3_af_s2_card");
  const [builtinOverrides, setBuiltinOverrides] = useState<
    Record<string, BuiltinOverrideRecord>
  >({});
  const [builtinPatternImages, setBuiltinPatternImages] = useState<
    Record<string, string>
  >({});
  const [deletedBuiltinPatternImages, setDeletedBuiltinPatternImages] =
    useState<Record<string, boolean>>({});
  const patternImageInputRef = useRef<HTMLInputElement | null>(null);
  const [builtinSearch, setBuiltinSearch] = useState("");
  const [builtinCatFilter, setBuiltinCatFilter] = useState("ALL");
  const [builtinBrandFilter, setBuiltinBrandFilter] = useState("ALL");
  const [builtinEditedOnly, setBuiltinEditedOnly] = useState(false);

  // Live Test Bench Inputs
  const [testW, setTestW] = useState("1800");
  const [testH, setTestH] = useState("2400");
  const [testAux, setTestAux] = useState("1800");
  const [testSL, setTestSL] = useState("0");
  const [testNL, setTestNL] = useState("1");
  const [testSR, setTestSR] = useState("6000");
  const [testNR, setTestNR] = useState("6");
  const [testTH, setTestTH] = useState("600");
  const [testNT, setTestNT] = useState("1");

  // Modals & UI feedback
  const [toast, setToast] = useState<string | null>(null);
  const [copiedFlag, setCopiedFlag] = useState(false);
  const [showImportModal, setShowImportModal] = useState(false);
  const [importText, setImportText] = useState("");
  const [importError, setImportError] = useState("");
  const [profilePickerRowIdx, setProfilePickerRowIdx] = useState<number | null>(
    null
  );
  const [profileSearch, setProfileSearch] = useState("");
  const [profileBrandFilter, setProfileBrandFilter] = useState("ALL");
  const [selectedProfileKeys, setSelectedProfileKeys] = useState<string[]>([]);
  const [showHwPicker, setShowHwPicker] = useState(false);
  const [hwSearch, setHwSearch] = useState("");
  const [hwBrandFilter, setHwBrandFilter] = useState("ALL");
  const [hwSubCatFilter, setHwSubCatFilter] = useState("ALL");
  const [selectedHwKeys, setSelectedHwKeys] = useState<string[]>([]);

  // Bulk copy from any other built-in or custom pattern
  const [copyFromPatternOpen, setCopyFromPatternOpen] = useState(false);
  const [copyPatternScope, setCopyPatternScope] =
    useState<PatternCopyScope>("hardware");
  const [copyPatternReplace, setCopyPatternReplace] = useState(true);
  const [copyPatternSearch, setCopyPatternSearch] = useState("");
  const [copyPatternBrand, setCopyPatternBrand] = useState("ALL");

  // Image zoom lightbox & custom photo upload (per row)
  const [zoomLightbox, setZoomLightbox] = useState<{
    src: string;
    title: string;
    subtitle?: string;
    kind: "hw" | "profile";
    rowIdx?: number;
    hasCustomImage?: boolean;
  } | null>(null);
  const [uploadingRowTarget, setUploadingRowTarget] = useState<{
    kind: "hw" | "profile";
    rowIdx: number;
  } | null>(null);
  const rowImageInputRef = useRef<HTMLInputElement | null>(null);

  const [customSubInputOpen, setCustomSubInputOpen] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  // Cloud ERP Sync state
  const [cloudUser, setCloudUser] = useState<{ displayName: string; role: string } | null>(null);
  const [cloudSyncing, setCloudSyncing] = useState(false);
  const [cloudLastSynced, setCloudLastSynced] = useState<string | null>(null);
  const [cloudError, setCloudError] = useState<string | null>(null);
  const [deletingKey, setDeletingKey] = useState<string | null>(null);
  const cloudBootPulledRef = useRef(false);

  const showToast = (msg: string) => {
    setToast(msg);
    setTimeout(() => {
      setToast((cur) => (cur === msg ? null : cur));
    }, 3500);
  };

  const handlePullFromCloud = async (silent = false) => {
    if (cloudSyncing) return;
    if (!silent) {
      const hasDirtyLocal =
        Object.values(builtinOverrides).some((v) => v.localDirty === true) ||
        systems.some(
          (s) =>
            s.localDirty === true &&
            !(s.id === STARTER_ID && s.updatedAt === STARTER_TS)
        );
      if (
        hasDirtyLocal &&
        typeof window !== "undefined" &&
        !window.confirm(
          "มีสูตรที่แก้ไขไว้ในเบราว์เซอร์แต่ยังไม่ได้กด \"บันทึกขึ้นคลาวด์\" หากดึงข้อมูลจากคลาวด์ตอนนี้จะเขียนทับงานที่แก้ไขไว้ ต้องการดำเนินการต่อหรือไม่?"
        )
      ) {
        return;
      }
    }
    setCloudSyncing(true);
    if (!silent) setCloudError(null);
    try {
      const res = await fetch("/api/erp/formulas");
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        if (!silent) {
          const msg =
            d.error ||
            (res.status === 401
              ? "กรุณาเข้าสู่ระบบ ERP ก่อนดึงสูตรจากคลาวด์"
              : "ดึงสูตรจากคลาวด์ไม่สำเร็จ");
          setCloudError(msg);
          showToast(msg);
        }
        return;
      }
      const data = await res.json();
      setCloudError(null);

      if (Array.isArray(data.formulaOverrides)) {
        const pulledOverrides: Record<string, BuiltinOverrideRecord> = {};
        const pulledPatImgs: Record<string, string> = {};
        for (const row of data.formulaOverrides) {
          try {
            const rawPid = String(row.patternId ?? "").trim();
            const parsed = JSON.parse(row.formulaJson) as Record<string, unknown>;
            if (rawPid.startsWith("__pat_img__:")) {
              const innerPid = rawPid.slice("__pat_img__:".length).trim();
              const safeImg = sanitizeStudioCustomImageUrl(
                typeof parsed.imageUrl === "string" ? parsed.imageUrl : ""
              );
              if (innerPid && safeImg) {
                pulledPatImgs[innerPid] = safeImg;
              }
              continue;
            }
            const rec = fromAppFormulaOverrideJson({
              patternId: rawPid,
              formulaTable: parsed.formulaTable ?? parsed,
              updatedAt: row.updatedAt,
            });
            if (rec) pulledOverrides[rec.patternId] = { ...rec, localOnly: false, localDirty: false };
          } catch {
            // skip invalid row
          }
        }
        setBuiltinPatternImages((prev) => (silent ? { ...pulledPatImgs, ...prev } : pulledPatImgs));
        if (!silent) {
          setDeletedBuiltinPatternImages({});
        }
        setBuiltinOverrides((prev) => {
          const next: Record<string, BuiltinOverrideRecord> = { ...pulledOverrides };
          for (const [k, v] of Object.entries(prev)) {
            if (silent && (v.localDirty === true || v.localOnly === true)) {
              next[k] = v;
            } else if (!silent && v.localOnly === true && !next[k]) {
              next[k] = v;
            }
          }
          return next;
        });
      }

      if (Array.isArray(data.customSystems)) {
        const pulledSystems: StudioSystem[] = [];
        for (const s of data.customSystems) {
          try {
            const ft = JSON.parse(s.formulaJson);
            pulledSystems.push({
              ...fromAppCustomSystemJson({
                ...s,
                formulaTable: ft.formulaTable ?? ft,
              }),
              localOnly: false,
              localDirty: false,
            });
          } catch {
            // skip invalid row
          }
        }
        const pulledIds = new Set(pulledSystems.map((c) => c.id));
        setSystems((prev) => {
          if (silent) {
            const localDirtyById = new Map<string, StudioSystem>();
            const localOnlyNew: StudioSystem[] = [];
            for (const p of prev) {
              if (p.id === STARTER_ID && p.updatedAt === STARTER_TS) continue;
              if (p.localDirty === true || p.localOnly === true) {
                if (pulledIds.has(p.id)) {
                  localDirtyById.set(p.id, p);
                } else {
                  localOnlyNew.push(p);
                }
              }
            }
            const mergedPulled = pulledSystems.map((ps) => localDirtyById.get(ps.id) ?? ps);
            return [...mergedPulled, ...localOnlyNew];
          }
          const unsavedLocalDrafts = prev.filter(
            (p) =>
              p.localOnly === true &&
              !(p.id === STARTER_ID && p.updatedAt === STARTER_TS) &&
              !pulledIds.has(p.id)
          );
          return [...pulledSystems, ...unsavedLocalDrafts];
        });
      }

      setCloudLastSynced(new Date().toLocaleTimeString("th-TH"));
      if (!silent) {
        showToast(
          `ดึงสูตรจากคลาวด์แล้ว (แก้สูตรเดิม ${data.formulaOverrides?.length ?? 0} แบบ, สูตรใหม่ ${data.customSystems?.length ?? 0} ชุด)`
        );
      }
    } catch {
      if (!silent) {
        const msg = "เชื่อมต่อคลาวด์ไม่สำเร็จ กรุณาลองใหม่";
        setCloudError(msg);
        showToast(msg);
      }
    } finally {
      setCloudSyncing(false);
    }
  };

  const handleSaveToCloud = async () => {
    if (cloudSyncing) return;
    if (!cloudUser) {
      showToast("กรุณาเข้าสู่ระบบ ERP ก่อนบันทึกขึ้นคลาวด์");
      return;
    }
    setCloudSyncing(true);
    setCloudError(null);
    try {
      const formulaOverrides: Array<{
        patternId: string;
        formulaJson: string;
        deleted?: boolean;
      }> = Object.values(builtinOverrides).map((ov) => ({
        patternId: ov.patternId,
        formulaJson: JSON.stringify(toAppFormulaOverrideJson(ov)),
      }));
      for (const [pid, imgUri] of Object.entries(builtinPatternImages)) {
        const safeImg = sanitizeStudioCustomImageUrl(imgUri);
        if (pid.trim() && safeImg) {
          formulaOverrides.push({
            patternId: `__pat_img__:${pid.trim()}`,
            formulaJson: JSON.stringify({
              patternId: pid.trim(),
              imageUrl: safeImg,
            }),
          });
        }
      }
      for (const pid of Object.keys(deletedBuiltinPatternImages)) {
        if (pid.trim() && !builtinPatternImages[pid]) {
          formulaOverrides.push({
            patternId: `__pat_img__:${pid.trim()}`,
            formulaJson: "{}",
            deleted: true,
          });
        }
      }
      const customSystemsPayload = systems
        .filter((s) => !(s.id === STARTER_ID && s.updatedAt === STARTER_TS))
        .map((sys) => {
          const appObj = toAppCustomSystemJson(sys);
          return {
            id: appObj.id,
            categoryId: appObj.categoryId,
            brandId: appObj.brandId,
            brandTitle: appObj.brandTitle,
            priceBrandKey: appObj.priceBrandKey,
            ...(sys.brandLogoPath !== undefined ? { brandLogoPath: sys.brandLogoPath } : {}),
            systemTitle: appObj.systemTitle,
            patternTitle: appObj.patternTitle,
            patternSubtitle: appObj.patternSubtitle,
            ...(sys.patternImagePath !== undefined ? { patternImagePath: sys.patternImagePath } : {}),
            tableMode: appObj.tableMode,
            auxType: appObj.auxType,
            auxLabel: appObj.auxLabel,
            formulaJson: JSON.stringify(appObj.formulaTable),
            ...(sys.profileImagesJson !== undefined
              ? { profileImagesJson: sys.profileImagesJson }
              : {}),
            enabled: appObj.enabled,
          };
        });

      const res = await fetch("/api/erp/formulas", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          formulaOverrides,
          customSystems: customSystemsPayload,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        const msg = data.error || "บันทึกสูตรขึ้นคลาวด์ไม่สำเร็จ";
        setCloudError(msg);
        showToast(msg);
        return;
      }

      const savedOverrideIds = new Set(formulaOverrides.map((f) => f.patternId));
      const savedSystemIds = new Set(customSystemsPayload.map((s) => s.id));
      setDeletedBuiltinPatternImages({});
      setBuiltinOverrides((prev) => {
        const next: Record<string, BuiltinOverrideRecord> = {};
        for (const [k, v] of Object.entries(prev)) {
          next[k] = savedOverrideIds.has(k) ? { ...v, localOnly: false, localDirty: false } : v;
        }
        return next;
      });
      setSystems((prev) =>
        prev.map((s) =>
          savedSystemIds.has(s.id) ? { ...s, localOnly: false, localDirty: false } : s
        )
      );

      setCloudLastSynced(new Date().toLocaleTimeString("th-TH"));
      showToast(
        `บันทึกขึ้นคลาวด์แล้ว (สูตรเดิม ${data.saved.formulaCount} แบบ, สูตรใหม่ ${data.saved.systemCount} ชุด) — แอปทุกเครื่องจะซิงค์อัตโนมัติ`
      );
    } catch {
      const msg = "เชื่อมต่อคลาวด์ไม่สำเร็จ กรุณาลองใหม่";
      setCloudError(msg);
      showToast(msg);
    } finally {
      setCloudSyncing(false);
    }
  };

  useEffect(() => {
    const timer = window.setTimeout(() => {
      try {
        const saved = window.localStorage.getItem(STORAGE_KEY);
        if (saved) {
          const parsed = JSON.parse(saved) as StudioSystem[];
          if (Array.isArray(parsed)) {
            setSystems(parsed);
            setActiveId(parsed[0]?.id ?? "");
          }
        }
      } catch {
        // ignore invalid storage
      }
      try {
        const savedOv = window.localStorage.getItem(OVERRIDES_STORAGE_KEY);
        if (savedOv) {
          const parsedOv = JSON.parse(savedOv) as Record<
            string,
            BuiltinOverrideRecord
          >;
          if (parsedOv && typeof parsedOv === "object") {
            setBuiltinOverrides(parsedOv);
          }
        }
      } catch {
        // ignore invalid storage
      }
      setHydrated(true);
    }, 0);
    return () => window.clearTimeout(timer);
  }, []);

  useEffect(() => {
    if (!hydrated || cloudBootPulledRef.current) return;
    cloudBootPulledRef.current = true;
    let active = true;
    let settled = false;
    fetch("/api/auth/me")
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!active) return;
        settled = true;
        if (!d?.authenticated || !d.user) return;
        setCloudUser({ displayName: d.user.displayName, role: d.user.role });
        void handlePullFromCloud(true);
      })
      .catch(() => {
        if (active) settled = true;
      });
    return () => {
      active = false;
      if (!settled) {
        cloudBootPulledRef.current = false;
      }
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hydrated]);

  useEffect(() => {
    let cancelled = false;
    fetch("/data/formula-studio-builtins.json")
      .then((res) => {
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.json() as Promise<BuiltinCatalogPayload>;
      })
      .then((data) => {
        if (cancelled) return;
        setBuiltinsData(data);
        setBuiltinsLoading(false);
        if (
          data.patterns.length > 0 &&
          !data.patterns.some((p) => p.id === "c3_af_s2_card")
        ) {
          setActiveBuiltinId(data.patterns[0].id);
        }
      })
      .catch(() => {
        if (cancelled) return;
        setBuiltinsError("โหลดคลังสูตรมาตรฐานไม่สำเร็จ กรุณารีเฟรชหน้าเว็บ");
        setBuiltinsLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!hydrated) return;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(systems));
    } catch {
      // ignore storage quota errors
    }
  }, [systems, hydrated]);

  useEffect(() => {
    if (!hydrated) return;
    try {
      window.localStorage.setItem(
        OVERRIDES_STORAGE_KEY,
        JSON.stringify(builtinOverrides)
      );
    } catch {
      // ignore storage quota errors
    }
  }, [builtinOverrides, hydrated]);

  const builtinOverrideCount = useMemo(
    () => Object.keys(builtinOverrides).length,
    [builtinOverrides]
  );

  const isUntouchedStarter = useMemo(
    () =>
      systems.length === 1 &&
      systems[0].id === STARTER_ID &&
      systems[0].updatedAt === STARTER_TS,
    [systems]
  );

  const builtinBrandOptions = useMemo(() => {
    if (!builtinsData) return ["ALL"];
    const set = new Set<string>();
    for (const p of builtinsData.patterns) {
      if (builtinCatFilter !== "ALL" && p.categoryId !== builtinCatFilter) {
        continue;
      }
      set.add(p.brandTitle);
    }
    return ["ALL", ...Array.from(set).sort()];
  }, [builtinsData, builtinCatFilter]);

  const filteredBuiltins = useMemo(() => {
    if (!builtinsData) return [];
    const q = builtinSearch.trim().toLowerCase();
    const tokens = q.split(/\s+/).filter(Boolean);
    return builtinsData.patterns.filter((p) => {
      if (builtinCatFilter !== "ALL" && p.categoryId !== builtinCatFilter) {
        return false;
      }
      if (builtinBrandFilter !== "ALL" && p.brandTitle !== builtinBrandFilter) {
        return false;
      }
      if (builtinEditedOnly && !builtinOverrides[p.id]) {
        return false;
      }
      if (tokens.length === 0) return true;
      const hay =
        `${p.title} ${p.subtitle} ${p.brandTitle} ${p.priceBrandKey} ${p.systemTitle} ${p.categoryTitle} ${p.id} ${p.tableKey}`.toLowerCase();
      return tokens.every((t) => hay.includes(t));
    });
  }, [
    builtinsData,
    builtinSearch,
    builtinCatFilter,
    builtinBrandFilter,
    builtinEditedOnly,
    builtinOverrides,
  ]);

  const activeBuiltin = useMemo(() => {
    if (!builtinsData || builtinsData.patterns.length === 0) return null;
    return (
      builtinsData.patterns.find((p) => p.id === activeBuiltinId) ??
      builtinsData.patterns[0]
    );
  }, [builtinsData, activeBuiltinId]);

  const activeBuiltinIsEdited = Boolean(
    activeBuiltin && builtinOverrides[activeBuiltin.id]
  );

  const activeCustomSystem = useMemo(
    () => systems.find((s) => s.id === activeId) ?? systems[0],
    [systems, activeId]
  );

  // Unified activeSystem view: drives Live Calculator, Cuts/Glass/Hardware tables & Modals in BOTH modes!
  const activeSystem = useMemo<StudioSystem | null>(() => {
    if (workspaceMode === "builtins") {
      if (!activeBuiltin || !builtinsData) return null;
      const ov = builtinOverrides[activeBuiltin.id];
      const factory = builtinsData.tables[activeBuiltin.tableRef];
      const cuts = ov ? ov.cuts : factory?.cuts ?? [];
      const glasses = ov ? ov.glasses : factory?.glasses ?? [];
      const hardware = ov ? ov.hardware : factory?.hardware ?? [];
      const hasLightsVars =
        cuts.some((c) =>
          /\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b/.test(
            `${c.formula} ${c.qtyFormula ?? ""}`
          )
        ) ||
        glasses.some((g) =>
          /\b(SL|SR|TH|NL|NR|NT|W_ALL|H_ALL)\b/.test(
            `${g.wFormula} ${g.hFormula} ${g.qtyFormula ?? ""}`
          )
        );
      return {
        id: activeBuiltin.id,
        categoryId: activeBuiltin.categoryId,
        brandId: activeBuiltin.brandId,
        brandTitle: activeBuiltin.brandTitle,
        priceBrandKey: activeBuiltin.priceBrandKey,
        systemTitle: activeBuiltin.systemTitle,
        patternTitle: activeBuiltin.title,
        patternSubtitle: activeBuiltin.subtitle,
        dimMode: hasLightsVars ? "WH_LIGHTS" : activeBuiltin.dimMode,
        enabled: true,
        cuts,
        glasses,
        hardware,
        createdAt: STARTER_TS,
        updatedAt: ov?.updatedAt ?? STARTER_TS,
      };
    }
    return activeCustomSystem ?? null;
  }, [
    workspaceMode,
    activeBuiltin,
    builtinsData,
    builtinOverrides,
    activeCustomSystem,
  ]);

  const activeCat = useMemo(
    () =>
      catalog.categories.find((c) => c.id === activeSystem?.categoryId) ??
      catalog.categories[0],
    [catalog.categories, activeSystem?.categoryId]
  );

  const subSystemOptions = useMemo(() => {
    if (!activeSystem) return [];
    if (activeSystem.categoryId === "cat1_market") {
      return activeCat.directSystems;
    }
    const brand = activeCat.brands.find((b) => b.id === activeSystem.brandId);
    return brand ? brand.systems : [];
  }, [activeCat, activeSystem]);

  const testVars = useMemo<Record<string, number>>(() => {
    const W = Number(testW) || 1800;
    const H = Number(testH) || 2400;
    const aux = Number(testAux) || 1800;
    const SL = Math.max(0, Number(testSL) || 0);
    const NL = Math.max(1, Number(testNL) || 1);
    const SR = Math.max(0, Number(testSR) || 0);
    const NR = Math.max(1, Number(testNR) || 1);
    const TH = Math.max(0, Number(testTH) || 0);
    const NT = Math.max(1, Number(testNT) || 1);
    const N =
      workspaceMode === "builtins" && activeBuiltin?.foldingPanels
        ? activeBuiltin.foldingPanels
        : 2;
    return {
      W,
      H,
      W1: W,
      W2: aux,
      H1: aux,
      H_t: Math.max(100, H - aux),
      W_f: Math.round(W * 0.35),
      N,
      SL,
      NL: SL > 0 ? NL : 0,
      SR,
      NR: SR > 0 ? NR : 0,
      TH,
      NT: TH > 0 ? NT : 0,
      W_ALL: W + SL + SR,
      H_ALL: H + TH,
    };
  }, [
    testW,
    testH,
    testAux,
    testSL,
    testNL,
    testSR,
    testNR,
    testTH,
    testNT,
    workspaceMode,
    activeBuiltin,
  ]);

  const updateActive = (updater: (cur: StudioSystem) => StudioSystem) => {
    if (!activeSystem) return;
    if (workspaceMode === "builtins" && activeBuiltin) {
      const next = updater(activeSystem);
      const record: BuiltinOverrideRecord = {
        patternId: activeBuiltin.id,
        tableKey: activeBuiltin.tableKey || activeBuiltin.id,
        tableHeader: activeBuiltin.tableHeader || activeBuiltin.title,
        cuts: next.cuts,
        glasses: next.glasses,
        hardware: next.hardware,
        updatedAt: new Date().toISOString(),
      };
      setBuiltinOverrides((prev) => ({
        ...prev,
        [activeBuiltin.id]: {
          ...record,
          localOnly: prev[activeBuiltin.id] ? prev[activeBuiltin.id].localOnly : true,
          localDirty: true,
        },
      }));
      return;
    }
    setSystems((prev) =>
      prev.map((item) => {
        if (item.id !== activeSystem.id) return item;
        const wasUntouchedStarter =
          item.id === STARTER_ID && item.updatedAt === STARTER_TS;
        return {
          ...updater(item),
          ...(wasUntouchedStarter ? { localOnly: true } : {}),
          localDirty: true,
          updatedAt: new Date().toISOString(),
        };
      })
    );
  };

  const resetActiveBuiltinToFactory = async () => {
    if (!activeBuiltin || deletingKey || cloudSyncing) return;
    const targetPatternId = activeBuiltin.id;
    const targetTitle = activeBuiltin.title;
    const existingOv = builtinOverrides[targetPatternId];
    const shouldCallCloud =
      !existingOv?.localOnly &&
      Boolean(cloudUser && (cloudUser.role === "OWNER" || cloudUser.role === "OFFICE"));

    if (shouldCallCloud) {
      setDeletingKey(`formula:${targetPatternId}`);
      setCloudError(null);
      try {
        const res = await fetch(
          `/api/erp/formulas?kind=formula&id=${encodeURIComponent(targetPatternId)}`,
          { method: "DELETE" }
        );
        if (!res.ok) {
          const d = await res.json().catch(() => ({}));
          const msg = d.error || "คืนค่าสูตรเดิมบนคลาวด์ไม่สำเร็จ กรุณาลองใหม่";
          setCloudError(msg);
          showToast(msg);
          return;
        }
      } catch {
        const msg = "ไม่สามารถเชื่อมต่อคลาวด์เพื่อคืนค่าสูตรได้ กรุณาลองใหม่";
        setCloudError(msg);
        showToast(msg);
        return;
      } finally {
        setDeletingKey(null);
      }
    }

    setBuiltinOverrides((prev) => {
      const next = { ...prev };
      delete next[targetPatternId];
      return next;
    });
    showToast(`คืนค่าสูตรมาตรฐานโรงงานของ "${targetTitle}" แล้ว`);
  };

  const handleDeleteCustomSystem = async (sys: StudioSystem) => {
    if (deletingKey || cloudSyncing) return;
    const targetSysId = sys.id;
    const isStarter = sys.id === STARTER_ID && sys.updatedAt === STARTER_TS;
    const shouldCallCloud =
      !isStarter &&
      !sys.localOnly &&
      Boolean(cloudUser && (cloudUser.role === "OWNER" || cloudUser.role === "OFFICE"));

    if (shouldCallCloud) {
      setDeletingKey(`system:${targetSysId}`);
      setCloudError(null);
      try {
        const res = await fetch(
          `/api/erp/formulas?kind=system&id=${encodeURIComponent(targetSysId)}`,
          { method: "DELETE" }
        );
        if (!res.ok) {
          const d = await res.json().catch(() => ({}));
          const msg = d.error || "ลบชุดสูตรบนคลาวด์ไม่สำเร็จ กรุณาลองใหม่";
          setCloudError(msg);
          showToast(msg);
          return;
        }
      } catch {
        const msg = "ไม่สามารถเชื่อมต่อคลาวด์เพื่อลบชุดสูตรได้ กรุณาลองใหม่";
        setCloudError(msg);
        showToast(msg);
        return;
      } finally {
        setDeletingKey(null);
      }
    }

    let nextFallbackId = "";
    setSystems((prev) => {
      const remaining = prev.filter((x) => x.id !== targetSysId);
      nextFallbackId = remaining[0]?.id ?? "";
      return remaining;
    });
    setActiveId((curr) => (curr === targetSysId ? nextFallbackId : curr));
    showToast(`ลบชุดสูตร "${sys.patternTitle || targetSysId}" แล้ว`);
  };

  const createCustomSystemFromPreset = (
    preset: "swing_double" | "sliding_2" | "with_lights",
    toastMsg?: string
  ) => {
    const next: StudioSystem = {
      ...makeStarterSystem(preset),
      localOnly: true,
    };
    setSystems((prev) => [next, ...prev]);
    setActiveId(next.id);
    setCustomSubInputOpen(false);
    if (toastMsg) showToast(toastMsg);
  };

  const cloneActiveBuiltinToCustom = () => {
    if (!activeSystem || !activeBuiltin) return;
    const now = new Date().toISOString();
    const cloned: StudioSystem = {
      ...structuredClone(activeSystem),
      id: `cust_pc_${Date.now()}_${Math.floor(Math.random() * 1000)}`,
      patternTitle: `${activeBuiltin.title} (คัดลอกใหม่)`,
      createdAt: now,
      updatedAt: now,
      localOnly: true,
    };
    setSystems((prev) =>
      isUntouchedStarter ? [cloned] : [cloned, ...prev]
    );
    setActiveId(cloned.id);
    setWorkspaceMode("custom");
    showToast(`โคลน "${activeBuiltin.title}" เป็นชุดใหม่ในแท็บสร้างสูตรใหม่แล้ว`);
  };

  const buildBackupJsonString = (scope: "all" | "single") => {
    if (scope === "single") {
      if (workspaceMode === "builtins" && activeBuiltin && activeSystem) {
        const ov: BuiltinOverrideRecord = builtinOverrides[activeBuiltin.id] ?? {
          patternId: activeBuiltin.id,
          tableKey: activeBuiltin.tableKey || activeBuiltin.id,
          tableHeader: activeBuiltin.tableHeader || activeBuiltin.title,
          cuts: activeSystem.cuts,
          glasses: activeSystem.glasses,
          hardware: activeSystem.hardware,
          updatedAt: new Date().toISOString(),
        };
        return JSON.stringify(
          {
            type: "akkaraphon_formulas_backup",
            version: 1,
            exportedAt: new Date().toISOString(),
            customSystems: [],
            formulaOverrides: [toAppFormulaOverrideJson(ov)],
          },
          null,
          2
        );
      }
      const list = activeCustomSystem ? [activeCustomSystem] : [];
      return JSON.stringify(
        {
          type: "akkaraphon_formulas_backup",
          version: 1,
          exportedAt: new Date().toISOString(),
          customSystems: list.map(toAppCustomSystemJson),
          formulaOverrides: [],
        },
        null,
        2
      );
    }

    const overridesList = Object.values(builtinOverrides);
    const exportCustomSystems =
      overridesList.length > 0 && isUntouchedStarter ? [] : systems;
    const payload = {
      type: "akkaraphon_formulas_backup",
      version: 1,
      exportedAt: new Date().toISOString(),
      customSystems: exportCustomSystems.map(toAppCustomSystemJson),
      formulaOverrides: overridesList.map(toAppFormulaOverrideJson),
    };
    return JSON.stringify(payload, null, 2);
  };

  const handleCopyJson = async (scope: "all" | "single") => {
    if (scope === "single" && !activeSystem) {
      showToast("ยังไม่มีชุดสูตรที่เปิดอยู่");
      return;
    }
    const jsonStr = buildBackupJsonString(scope);
    const ovCount = Object.keys(builtinOverrides).length;
    const sysCount = ovCount > 0 && isUntouchedStarter ? 0 : systems.length;
    try {
      await navigator.clipboard.writeText(jsonStr);
      setCopiedFlag(true);
      setTimeout(() => setCopiedFlag(false), 2000);
      if (scope === "single") {
        showToast(
          `คัดลอก JSON ของ "${activeSystem?.patternTitle}" แล้ว — วางลงแอปแท็บเล็ตได้เลย`
        );
      } else {
        const parts = [
          ovCount > 0 ? `สูตรแก้ไขของเดิม ${ovCount} แบบ` : null,
          sysCount > 0 ? `ชุดสร้างใหม่ ${sysCount} ชุด` : null,
        ].filter(Boolean);
        showToast(
          `คัดลอก JSON ส่งเข้าแอปแล้ว (${parts.join(" · ") || "พร้อมนำเข้า"})`
        );
      }
    } catch {
      showToast("เบราว์เซอร์บล็อกคลิปบอร์ด กรุณากดปุ่มดาวน์โหลด .json แทน");
    }
  };

  const handleDownloadJson = () => {
    const jsonStr = buildBackupJsonString("all");
    const ovCount = Object.keys(builtinOverrides).length;
    const sysCount = ovCount > 0 && isUntouchedStarter ? 0 : systems.length;
    const blob = new Blob([jsonStr], { type: "application/json;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    const dateTag = todayBangkokIso().replace(/-/g, "");
    a.href = url;
    a.download = `akkaraphon-formulas-${dateTag}.json`;
    a.click();
    URL.revokeObjectURL(url);
    showToast(
      `ดาวน์โหลดไฟล์สูตรแล้ว (แก้ของเดิม ${ovCount} แบบ · ชุดใหม่ ${sysCount} ชุด)`
    );
  };

  const parseAndImportRawJson = (rawText: string) => {
    const parsed = JSON.parse(rawText.trim()) as unknown;
    let incomingSystems: StudioSystem[] = [];
    let incomingOverrides: BuiltinOverrideRecord[] = [];

    if (
      parsed &&
      typeof parsed === "object" &&
      !Array.isArray(parsed) &&
      (parsed as Record<string, unknown>).type === "akkaraphon_formulas_backup"
    ) {
      const obj = parsed as Record<string, unknown>;
      if (Array.isArray(obj.customSystems)) {
        incomingSystems = obj.customSystems.map((e) =>
          fromAppCustomSystemJson(e as Record<string, unknown>)
        );
      }
      if (Array.isArray(obj.formulaOverrides)) {
        incomingOverrides = obj.formulaOverrides
          .map((e) => fromAppFormulaOverrideJson(e as Record<string, unknown>))
          .filter((x): x is BuiltinOverrideRecord => x !== null);
      }
    } else if (Array.isArray(parsed)) {
      incomingSystems = parsed.map((e) =>
        fromAppCustomSystemJson(e as Record<string, unknown>)
      );
    } else if (parsed && typeof parsed === "object") {
      const obj = parsed as Record<string, unknown>;
      if (typeof obj.patternId === "string" && obj.formulaTable) {
        const ov = fromAppFormulaOverrideJson(obj);
        if (ov) incomingOverrides = [ov];
      } else {
        incomingSystems = [fromAppCustomSystemJson(obj)];
      }
    }

    if (incomingSystems.length === 0 && incomingOverrides.length === 0) {
      throw new Error("ไม่พบรายการชุดโปรไฟล์หรือสูตรแก้ไขในไฟล์ JSON นี้");
    }

    if (incomingSystems.length > 0) {
      setSystems((prev) => {
        const base =
          prev.length === 1 &&
          prev[0].id === STARTER_ID &&
          prev[0].updatedAt === STARTER_TS
            ? []
            : prev;
        const byId = new Map(base.map((s) => [s.id, s]));
        for (const item of incomingSystems) {
          const existing = byId.get(item.id);
          byId.set(item.id, {
            ...item,
            localOnly: existing ? existing.localOnly : true,
            localDirty: true,
          });
        }
        return Array.from(byId.values());
      });
      setActiveId(incomingSystems[0].id);
    }

    if (incomingOverrides.length > 0) {
      setBuiltinOverrides((prev) => {
        const next = { ...prev };
        for (const ov of incomingOverrides) {
          const existing = prev[ov.patternId];
          next[ov.patternId] = {
            ...ov,
            localOnly: existing ? existing.localOnly : true,
            localDirty: true,
          };
        }
        return next;
      });
      setActiveBuiltinId(incomingOverrides[0].patternId);
      setWorkspaceMode("builtins");
    } else if (incomingSystems.length > 0) {
      setWorkspaceMode("custom");
    }

    setShowImportModal(false);
    setImportText("");
    setImportError("");
    showToast(
      `นำเข้าสำเร็จ: สูตรแก้ไขของเดิม ${incomingOverrides.length} แบบ · ชุดสร้างใหม่ ${incomingSystems.length} ชุด`
    );
  };

  const handleFileUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setImportError("");
    try {
      const text = await file.text();
      parseAndImportRawJson(text);
    } catch (err) {
      const msg =
        err instanceof Error
          ? err.message
          : "อ่านไฟล์ JSON ไม่สำเร็จ กรุณาตรวจสอบรูปแบบไฟล์";
      setImportError(msg);
      showToast(msg);
    } finally {
      e.target.value = "";
    }
  };

  const allProfileBrands = useMemo(
    () => [
      "ALL",
      ...Array.from(new Set(catalog.profiles.map((p) => p.brand))).sort(),
    ],
    [catalog.profiles]
  );

  const filteredProfiles = useMemo(() => {
    const q = profileSearch.trim().toLowerCase();
    return catalog.profiles
      .filter((p) => {
        if (profileBrandFilter !== "ALL" && p.brand !== profileBrandFilter) {
          return false;
        }
        if (!q) return true;
        return (
          p.code.toLowerCase().includes(q) ||
          p.name.toLowerCase().includes(q) ||
          p.brand.toLowerCase().includes(q)
        );
      })
      .sort((a, b) =>
        a.code.localeCompare(b.code, undefined, {
          numeric: true,
          sensitivity: "base",
        })
      )
      .slice(0, 160);
  }, [catalog.profiles, profileSearch, profileBrandFilter]);

  const allHwBrands = useMemo(
    () => [
      "ALL",
      ...Array.from(
        new Set(catalog.hardware.map((h) => h.brand).filter(Boolean))
      ).sort(),
    ],
    [catalog.hardware]
  );

  const allHwSubCats = useMemo(() => {
    const set = new Set<string>();
    for (const h of catalog.hardware) {
      if (hwBrandFilter !== "ALL" && h.brand !== hwBrandFilter) continue;
      if (h.subCategory?.trim()) set.add(h.subCategory.trim());
    }
    return ["ALL", ...Array.from(set)];
  }, [catalog.hardware, hwBrandFilter]);

  const filteredHardware = useMemo(() => {
    const q = hwSearch.trim().toLowerCase();
    const tokens = q.split(/\s+/).filter(Boolean);
    return catalog.hardware.filter((h) => {
      if (hwBrandFilter !== "ALL" && h.brand !== hwBrandFilter) return false;
      if (hwSubCatFilter !== "ALL" && h.subCategory !== hwSubCatFilter) {
        return false;
      }
      if (tokens.length === 0) return true;
      const hay = `${h.code} ${h.name} ${h.subCategory} ${h.brand}`.toLowerCase();
      return tokens.every((t) => hay.includes(t));
    });
  }, [catalog.hardware, hwSearch, hwBrandFilter, hwSubCatFilter]);

  const copySourceTemplates = useMemo(() => {
    const list: Array<{
      key: string;
      id: string;
      title: string;
      brandTitle: string;
      priceBrandKey: string;
      systemTitle: string;
      categoryTitle: string;
      imageUrl: string;
      isEdited: boolean;
      isCustom: boolean;
      cuts: CutSpec[];
      hardware: HardwareSpec[];
    }> = [];

    for (const s of systems) {
      if (s.id === STARTER_ID && s.updatedAt === STARTER_TS && systems.length === 1) {
        continue;
      }
      list.push({
        key: `custom:${s.id}`,
        id: s.id,
        title: s.patternTitle || s.id,
        brandTitle: s.brandTitle || s.priceBrandKey,
        priceBrandKey: (s.priceBrandKey || "CUSTOM").trim().toUpperCase(),
        systemTitle: s.systemTitle,
        categoryTitle: "สูตรสร้างใหม่ของร้าน",
        imageUrl:
          sanitizeStudioCustomImageUrl(s.patternImagePath) ||
          resolveWebPatternImage(s.id),
        isEdited: false,
        isCustom: true,
        cuts: s.cuts,
        hardware: s.hardware,
      });
    }

    if (builtinsData) {
      for (const p of builtinsData.patterns) {
        const ov = builtinOverrides[p.id];
        const tbl = builtinsData.tables[p.tableRef];
        const cuts = ov ? ov.cuts : tbl?.cuts ?? [];
        const hardware = ov ? ov.hardware : tbl?.hardware ?? [];
        list.push({
          key: `builtin:${p.id}`,
          id: p.id,
          title: p.title,
          brandTitle: p.brandTitle,
          priceBrandKey: (p.priceBrandKey || "").trim().toUpperCase(),
          systemTitle: p.systemTitle,
          categoryTitle: p.categoryTitle,
          imageUrl:
            sanitizeStudioCustomImageUrl(builtinPatternImages[p.id]) ||
            resolveWebPatternImage(p.id),
          isEdited: Boolean(ov),
          isCustom: false,
          cuts,
          hardware,
        });
      }
    }
    return list;
  }, [builtinsData, builtinOverrides, builtinPatternImages, systems]);

  const copyPatternBrandOptions = useMemo(() => {
    const set = new Set<string>();
    for (const t of copySourceTemplates) {
      if (t.priceBrandKey) set.add(t.priceBrandKey);
    }
    return ["ALL", ...Array.from(set).sort()];
  }, [copySourceTemplates]);

  const filteredCopyTemplates = useMemo(() => {
    const q = copyPatternSearch.trim().toLowerCase();
    const tokens = q.split(/\s+/).filter(Boolean);
    return copySourceTemplates
      .filter((t) => {
        if (activeSystem && t.id === activeSystem.id) return false;
        if (copyPatternBrand !== "ALL" && t.priceBrandKey !== copyPatternBrand) {
          return false;
        }
        if (copyPatternScope === "cuts" && t.cuts.length === 0) return false;
        if (copyPatternScope === "hardware" && t.hardware.length === 0) {
          return false;
        }
        if (
          copyPatternScope === "both" &&
          t.cuts.length === 0 &&
          t.hardware.length === 0
        ) {
          return false;
        }
        if (tokens.length === 0) return true;
        const hay =
          `${t.title} ${t.brandTitle} ${t.priceBrandKey} ${t.systemTitle} ${t.categoryTitle} ${t.id}`.toLowerCase();
        return tokens.every((tok) => hay.includes(tok));
      })
      .slice(0, 200);
  }, [
    copySourceTemplates,
    activeSystem,
    copyPatternBrand,
    copyPatternScope,
    copyPatternSearch,
  ]);

  const openCopyFromPatternModal = (scope: PatternCopyScope) => {
    setCopyPatternScope(scope);
    setCopyPatternSearch("");
    const activeBrand = (activeSystem?.priceBrandKey ?? "").trim().toUpperCase();
    const hasActiveBrandMatches =
      activeBrand &&
      copySourceTemplates.some(
        (t) =>
          t.id !== activeSystem?.id &&
          t.priceBrandKey === activeBrand &&
          (scope === "cuts"
            ? t.cuts.length > 0
            : scope === "hardware"
            ? t.hardware.length > 0
            : t.cuts.length > 0 || t.hardware.length > 0)
      );
    setCopyPatternBrand(hasActiveBrandMatches ? activeBrand : "ALL");
    setCopyFromPatternOpen(true);
  };

  const applyCopyFromTemplate = (tpl: (typeof copySourceTemplates)[number]) => {
    const clonedCuts: CutSpec[] = tpl.cuts.map((c) => ({ ...c }));
    const clonedHw: HardwareSpec[] = tpl.hardware.map((h) => ({ ...h }));
    const copyCuts =
      copyPatternScope === "cuts" || copyPatternScope === "both";
    const copyHw =
      copyPatternScope === "hardware" || copyPatternScope === "both";

    updateActive((cur) => ({
      ...cur,
      cuts: copyCuts
        ? copyPatternReplace
          ? clonedCuts
          : [...cur.cuts, ...clonedCuts]
        : cur.cuts,
      hardware: copyHw
        ? copyPatternReplace
          ? clonedHw
          : [...cur.hardware, ...clonedHw]
        : cur.hardware,
    }));

    setCopyFromPatternOpen(false);
    const summary =
      copyPatternScope === "cuts"
        ? `คัดลอกเส้นอลูมิเนียม ${clonedCuts.length} รายการ`
        : copyPatternScope === "hardware"
        ? `คัดลอกอุปกรณ์ ${clonedHw.length} รายการ`
        : `คัดลอกเส้น ${clonedCuts.length} รายการ + อุปกรณ์ ${clonedHw.length} รายการ`;
    showToast(`${summary} จาก "${tpl.title}" เรียบร้อยแล้ว`);
  };

  const triggerRowImageUpload = (kind: "hw" | "profile", rowIdx: number) => {
    setUploadingRowTarget({ kind, rowIdx });
    if (rowImageInputRef.current) {
      rowImageInputRef.current.value = "";
      rowImageInputRef.current.click();
    }
  };

  const handleRowImageFileChange = async (
    e: React.ChangeEvent<HTMLInputElement>
  ) => {
    const file = e.target.files?.[0];
    const target = uploadingRowTarget;
    e.target.value = "";
    if (!file || !target) return;
    try {
      const dataUrl = await compressImageFileToDataUrl(file);
      if (target.kind === "hw") {
        updateActive((cur) => ({
          ...cur,
          hardware: cur.hardware.map((item, i) =>
            i === target.rowIdx ? { ...item, imageUrl: dataUrl } : item
          ),
        }));
        setZoomLightbox((prev) =>
          prev && prev.kind === "hw" && prev.rowIdx === target.rowIdx
            ? { ...prev, src: dataUrl, hasCustomImage: true }
            : prev
        );
        showToast("แนบรูปภาพอุปกรณ์เรียบร้อยแล้ว");
      } else {
        updateActive((cur) => ({
          ...cur,
          cuts: cur.cuts.map((item, i) =>
            i === target.rowIdx ? { ...item, imageUrl: dataUrl } : item
          ),
        }));
        setZoomLightbox((prev) =>
          prev && prev.kind === "profile" && prev.rowIdx === target.rowIdx
            ? { ...prev, src: dataUrl, hasCustomImage: true }
            : prev
        );
        showToast("แนบรูปหน้าตัดเส้นอลูมิเนียมเรียบร้อยแล้ว");
      }
    } catch (err) {
      showToast(
        err instanceof Error ? err.message : "อัปโหลดรูปภาพไม่สำเร็จ"
      );
    } finally {
      setUploadingRowTarget(null);
    }
  };

  const isKnownBrand = activeCat.brands.some(
    (b) => b.id === activeSystem?.brandId
  );
  const isKnownSub =
    activeSystem &&
    subSystemOptions.some(
      (s) =>
        s.trim().toLowerCase() === activeSystem.systemTitle.trim().toLowerCase()
    );

  return (
    <div className="min-h-screen bg-[#F8FAFC] text-slate-900">
      {/* Top Corporate Header */}
      <header className="sticky top-0 z-30 bg-white/95 backdrop-blur border-b border-slate-200">
        <div className="max-w-[1440px] mx-auto px-4 sm:px-6 h-16 flex items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <Image
              src="/downloads/app-logo-3d.png"
              alt="โลโก้อัครพลกระจกอลูมิเนียม"
              width={36}
              height={36}
              className="rounded-lg border border-slate-200 shrink-0"
              priority
            />
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <p className="text-sm font-bold text-slate-900 truncate">
                  PC Formula Studio — สร้างสูตรตัดอลูมิเนียมบนคอมพิวเตอร์
                </p>
                <span className="hidden sm:inline-flex text-[11px] font-semibold px-2 py-0.5 rounded bg-blue-50 text-[#0F2557] border border-blue-200">
                  ซิงก์ตรงเข้าแอป Android (.json)
                </span>
              </div>
              <p className="text-xs text-slate-500 truncate">
                บริษัท อัครพลกระจก อลูมิเนียม จำกัด · สูตรเดิมในแอป{" "}
                {builtinsData?.patternCount ?? 700} แบบ · คลังเส้น{" "}
                {catalog.profiles.length} รหัส · คลังอุปกรณ์{" "}
                {catalog.hardware.length} รายการ
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2 shrink-0 flex-wrap justify-end">
            <Link
              href="/erp"
              className="hidden md:inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-semibold hover:bg-slate-50 transition-colors"
            >
              <LayoutDashboard className="w-3.5 h-3.5 text-blue-700" />
              <span>ระบบ ERP</span>
            </Link>

            {cloudUser ? (
              <>
                <button
                  type="button"
                  disabled={cloudSyncing || Boolean(deletingKey)}
                  onClick={() => handlePullFromCloud(false)}
                  title={cloudLastSynced ? `ซิงค์ล่าสุด ${cloudLastSynced}` : "ดึงสูตรล่าสุดจากคลาวด์"}
                  className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-emerald-300 bg-emerald-50 text-emerald-800 text-xs font-semibold hover:bg-emerald-100 transition-colors cursor-pointer disabled:opacity-60"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${cloudSyncing ? "animate-spin" : ""}`} />
                  <span className="hidden xl:inline">ดึงจากคลาวด์</span>
                </button>
                {(cloudUser.role === "OWNER" || cloudUser.role === "OFFICE") && (
                  <button
                    type="button"
                    disabled={cloudSyncing || Boolean(deletingKey)}
                    onClick={handleSaveToCloud}
                    className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-lg bg-emerald-600 text-white text-xs sm:text-sm font-semibold hover:bg-emerald-700 transition-colors shadow-xs cursor-pointer disabled:opacity-60"
                  >
                    <CloudUpload className="w-4 h-4" />
                    <span>{cloudSyncing ? "กำลังซิงค์..." : "บันทึกขึ้นคลาวด์ (ซิงค์ APK)"}</span>
                  </button>
                )}
              </>
            ) : (
              <Link
                href="/login?next=/formula-studio"
                className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-blue-300 bg-blue-50 text-blue-800 text-xs font-semibold hover:bg-blue-100 transition-colors"
              >
                <Cloud className="w-3.5 h-3.5" />
                <span>เข้าสู่ระบบซิงค์คลาวด์</span>
              </Link>
            )}

            <button
              type="button"
              onClick={() => {
                setImportError("");
                setShowImportModal(true);
              }}
              className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-medium hover:bg-slate-50 transition-colors cursor-pointer"
            >
              <Upload className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">นำเข้า JSON</span>
            </button>

            <button
              type="button"
              onClick={handleDownloadJson}
              className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-medium hover:bg-slate-50 transition-colors cursor-pointer"
            >
              <Download className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">ดาวน์โหลด .json</span>
            </button>

            <button
              type="button"
              onClick={() => handleCopyJson("all")}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-lg bg-[#0F2557] text-white text-xs sm:text-sm font-semibold hover:bg-[#17357A] transition-colors shadow-xs cursor-pointer"
            >
              {copiedFlag ? (
                <Check className="w-4 h-4 text-emerald-300" />
              ) : (
                <Copy className="w-4 h-4" />
              )}
              <span>คัดลอก JSON</span>
              {builtinOverrideCount > 0 && (
                <span className="ml-0.5 px-1.5 py-0.5 rounded-md bg-emerald-500 text-white text-[10px] font-bold">
                  แก้ {builtinOverrideCount}
                </span>
              )}
            </button>
          </div>
        </div>
      </header>

      {/* Toast Banner */}
      {toast && (
        <div className="fixed bottom-5 right-5 z-[60] bg-[#0F2557] text-white text-sm font-medium px-4 py-3 rounded-xl shadow-lg border border-blue-800 flex items-center gap-2 max-w-md">
          <Check className="w-4 h-4 text-emerald-300 shrink-0" />
          <span>{toast}</span>
        </div>
      )}

      {/* Main 2-Pane Workspace */}
      <main className="max-w-[1440px] mx-auto px-4 sm:px-6 py-6 space-y-4">
        {cloudError && (
          <div className="flex items-center justify-between gap-3 rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
            <span>{cloudError}</span>
            <button
              type="button"
              onClick={() => setCloudError(null)}
              className="p-1 rounded-lg text-red-500 hover:bg-red-100 cursor-pointer"
              aria-label="ปิดข้อความแจ้งเตือน"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        )}
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
          {/* LEFT SIDEBAR: Mode Switcher + Built-in 540 Browser / Custom Systems List + Quick Guide */}
          <aside className="lg:col-span-3 space-y-4 lg:sticky lg:top-20">
            {/* 2-Mode Workspace Switcher */}
            <div className="bg-white border border-slate-200 rounded-xl p-1.5 shadow-xs grid grid-cols-2 gap-1.5">
              <button
                type="button"
                onClick={() => setWorkspaceMode("builtins")}
                className={`px-2.5 py-2 rounded-lg text-xs font-bold transition-colors flex flex-col items-center justify-center gap-0.5 cursor-pointer ${
                  workspaceMode === "builtins"
                    ? "bg-[#0F2557] text-white shadow-xs"
                    : "text-slate-600 hover:bg-slate-100"
                }`}
              >
                <span className="inline-flex items-center gap-1">
                  <BookOpen className="w-3.5 h-3.5" />
                  <span>แก้สูตรเดิมในแอป</span>
                </span>
                <span
                  className={`text-[10.5px] font-medium ${
                    workspaceMode === "builtins"
                      ? "text-blue-200"
                      : "text-slate-400"
                  }`}
                >
                  {builtinsData?.patternCount ?? 700} แบบ
                  {builtinOverrideCount > 0
                    ? ` · แก้แล้ว ${builtinOverrideCount}`
                    : ""}
                </span>
              </button>
              <button
                type="button"
                onClick={() => setWorkspaceMode("custom")}
                className={`px-2.5 py-2 rounded-lg text-xs font-bold transition-colors flex flex-col items-center justify-center gap-0.5 cursor-pointer ${
                  workspaceMode === "custom"
                    ? "bg-[#0F2557] text-white shadow-xs"
                    : "text-slate-600 hover:bg-slate-100"
                }`}
              >
                <span className="inline-flex items-center gap-1">
                  <Plus className="w-3.5 h-3.5" />
                  <span>สร้างสูตรใหม่</span>
                </span>
                <span
                  className={`text-[10.5px] font-medium ${
                    workspaceMode === "custom"
                      ? "text-blue-200"
                      : "text-slate-400"
                  }`}
                >
                  {systems.length} ชุดในรายการ
                </span>
              </button>
            </div>

            {workspaceMode === "builtins" ? (
              <div className="bg-white border border-slate-200 rounded-xl p-4 space-y-3 shadow-xs">
                <div className="flex items-center justify-between gap-2">
                  <h2 className="text-sm font-bold text-slate-900">
                    สูตรมาตรฐานในแอป ({filteredBuiltins.length})
                  </h2>
                  {builtinOverrideCount > 0 && (
                    <button
                      type="button"
                      onClick={() => setBuiltinEditedOnly((v) => !v)}
                      className={`text-[11px] px-2 py-0.5 rounded-full font-semibold border transition-colors cursor-pointer ${
                        builtinEditedOnly
                          ? "bg-emerald-600 text-white border-emerald-600"
                          : "bg-emerald-50 text-emerald-700 border-emerald-200 hover:bg-emerald-100"
                      }`}
                    >
                      แก้แล้ว ({builtinOverrideCount})
                    </button>
                  )}
                </div>

                {/* Search + Category + Brand Filters */}
                <div className="space-y-2">
                  <div className="relative">
                    <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
                    <input
                      type="text"
                      value={builtinSearch}
                      onChange={(e) => setBuiltinSearch(e.target.value)}
                      placeholder="ค้นหาชื่อรุ่น / ยี่ห้อ เช่น ยูโร, บานเลื่อน..."
                      className="w-full rounded-lg border border-slate-300 pl-8 pr-2.5 py-1.5 text-xs focus:border-[#0F2557] focus:outline-none"
                    />
                  </div>
                  <div className="grid grid-cols-2 gap-1.5">
                    <select
                      value={builtinCatFilter}
                      onChange={(e) => {
                        setBuiltinCatFilter(e.target.value);
                        setBuiltinBrandFilter("ALL");
                      }}
                      className="w-full rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-[11.5px] font-medium focus:border-[#0F2557] focus:outline-none"
                    >
                      <option value="ALL">ทุกหมวดระบบ</option>
                      {catalog.categories.map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.title}
                        </option>
                      ))}
                    </select>
                    <select
                      value={builtinBrandFilter}
                      onChange={(e) => setBuiltinBrandFilter(e.target.value)}
                      className="w-full rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-[11.5px] font-medium focus:border-[#0F2557] focus:outline-none"
                    >
                      {builtinBrandOptions.map((b) => (
                        <option key={b} value={b}>
                          {b === "ALL" ? "ทุกยี่ห้อ" : b}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                {builtinsLoading ? (
                  <p className="py-8 text-center text-xs text-slate-500">
                    กำลังโหลดสูตรมาตรฐานทั้งหมด 700 แบบ...
                  </p>
                ) : builtinsError ? (
                  <p className="py-6 text-center text-xs text-red-600">
                    {builtinsError}
                  </p>
                ) : (
                  <div className="space-y-1.5 max-h-[380px] overflow-y-auto pr-1">
                    {filteredBuiltins.slice(0, 150).map((pat) => {
                      const isActive = pat.id === activeBuiltin?.id;
                      const isEdited = Boolean(builtinOverrides[pat.id]);
                      const tbl =
                        builtinOverrides[pat.id] ??
                        builtinsData?.tables[pat.tableRef];
                      return (
                        <button
                          key={pat.id}
                          type="button"
                          onClick={() => setActiveBuiltinId(pat.id)}
                          className={`w-full text-left p-2.5 rounded-lg border transition-all cursor-pointer ${
                            isActive
                              ? "bg-blue-50/80 border-[#0F2557] ring-1 ring-[#0F2557]/20"
                              : "bg-white border-slate-200 hover:border-slate-300"
                          }`}
                        >
                          <div className="flex items-start justify-between gap-1.5">
                            <p className="text-xs font-bold text-slate-900 leading-snug line-clamp-2">
                              {pat.title}
                            </p>
                            {isEdited && (
                              <span className="shrink-0 inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded bg-emerald-100 text-emerald-800 text-[10px] font-bold">
                                <CheckCircle2 className="w-2.5 h-2.5" />
                                แก้แล้ว
                              </span>
                            )}
                          </div>
                          <p className="text-[11px] text-[#0F2557] truncate mt-0.5 font-medium">
                            {pat.brandTitle} · {pat.systemTitle}
                          </p>
                          <p className="text-[10.5px] text-slate-500 mt-0.5">
                            เส้น {tbl?.cuts.length ?? 0} · กระจก{" "}
                            {tbl?.glasses.length ?? 0} · อุปกรณ์{" "}
                            {tbl?.hardware.length ?? 0}
                          </p>
                        </button>
                      );
                    })}
                    {filteredBuiltins.length > 150 && (
                      <p className="text-[11px] text-center text-slate-500 py-2">
                        แสดง 150 รายการแรกจาก {filteredBuiltins.length} แบบ —
                        เลือกยี่ห้อหรือพิมพ์ค้นหาเพิ่มเติมเพื่อเจาะจงรุ่น
                      </p>
                    )}
                    {filteredBuiltins.length === 0 && (
                      <p className="py-8 text-center text-xs text-slate-400">
                        ไม่พบรุ่นที่ตรงกับคำค้นหา
                      </p>
                    )}
                  </div>
                )}
              </div>
            ) : (
            <div className="bg-white border border-slate-200 rounded-xl p-4 space-y-3 shadow-xs">
              <div className="flex items-center justify-between">
                <h2 className="text-sm font-bold text-slate-900">
                  ชุดสูตรที่กำลังสร้าง ({systems.length})
                </h2>
                <button
                  type="button"
                  onClick={() =>
                    createCustomSystemFromPreset("sliding_2", "เพิ่มชุดสูตรใหม่แล้ว")
                  }
                  className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-blue-50 text-[#0F2557] text-xs font-semibold hover:bg-blue-100 cursor-pointer"
                >
                  <Plus className="w-3.5 h-3.5" />
                  <span>สร้างใหม่</span>
                </button>
              </div>

              {/* Quick Starter Templates */}
              <div className="flex flex-wrap gap-1.5">
                <button
                  type="button"
                  onClick={() => createCustomSystemFromPreset("swing_double")}
                  className="text-[11px] px-2 py-1 rounded-md bg-slate-100 hover:bg-slate-200 text-slate-700 font-medium cursor-pointer"
                >
                  + ต้นแบบบานเปิดคู่
                </button>
                <button
                  type="button"
                  onClick={() => createCustomSystemFromPreset("with_lights")}
                  className="text-[11px] px-2 py-1 rounded-md bg-slate-100 hover:bg-slate-200 text-slate-700 font-medium cursor-pointer"
                >
                  + ต้นแบบมีช่องแสง
                </button>
              </div>

              <div className="space-y-2 max-h-[340px] overflow-y-auto pr-1">
                {systems.length === 0 ? (
                  <div className="rounded-lg border border-dashed border-slate-200 p-4 text-center text-xs text-slate-500">
                    ยังไม่มีชุดสูตรกำหนดเอง กดปุ่ม &quot;สร้างใหม่&quot; ด้านบนเพื่อเริ่มต้น
                  </div>
                ) : (
                  systems.map((sys) => {
                    const isActive = sys.id === activeSystem?.id;
                    const isDeleting = deletingKey === `system:${sys.id}`;
                    return (
                      <div
                        key={sys.id}
                        onClick={() => {
                          setActiveId(sys.id);
                          setCustomSubInputOpen(false);
                        }}
                        className={`p-3 rounded-lg border transition-all cursor-pointer ${
                          isActive
                            ? "bg-blue-50/70 border-[#0F2557] ring-1 ring-[#0F2557]/20"
                            : "bg-white border-slate-200 hover:border-slate-300"
                        }`}
                      >
                        <div className="flex items-start justify-between gap-2">
                          <div className="min-w-0">
                            <p className="text-xs font-bold text-slate-900 truncate">
                              {sys.patternTitle || "(ยังไม่ตั้งชื่อ)"}
                            </p>
                            <p className="text-[11px] text-[#0F2557] truncate mt-0.5">
                              {sys.brandTitle} · {sys.systemTitle}
                            </p>
                            <p className="text-[11px] text-slate-500 mt-1">
                              เส้น {sys.cuts.length} · กระจก {sys.glasses.length}{" "}
                              · อุปกรณ์ {sys.hardware.length}
                            </p>
                          </div>
                          <div className="flex items-center gap-0.5 shrink-0">
                            <button
                              type="button"
                              title="คัดลอกชุดนี้เพิ่มอีก 1 ชุด"
                              onClick={(e) => {
                                e.stopPropagation();
                                const copy: StudioSystem = {
                                  ...structuredClone(sys),
                                  id: `cust_pc_${Date.now()}_${Math.floor(Math.random() * 1000)}`,
                                  patternTitle: `${sys.patternTitle} (สำเนา)`,
                                  createdAt: new Date().toISOString(),
                                  updatedAt: new Date().toISOString(),
                                  localOnly: true,
                                };
                                setSystems((prev) => [copy, ...prev]);
                                setActiveId(copy.id);
                              }}
                              className="p-1 text-slate-400 hover:text-[#0F2557] rounded cursor-pointer"
                            >
                              <CopyPlus className="w-3.5 h-3.5" />
                            </button>
                            <button
                              type="button"
                              title="ลบชุดสูตรนี้"
                              disabled={isDeleting || cloudSyncing}
                              onClick={(e) => {
                                e.stopPropagation();
                                void handleDeleteCustomSystem(sys);
                              }}
                              className="p-1 text-slate-400 hover:text-red-600 disabled:opacity-40 rounded cursor-pointer"
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
            )}

            {/* 3-Step Transfer Card */}
            <div className="bg-[#0F2557] text-white rounded-xl p-4 space-y-3 shadow-xs">
              <div className="flex items-center gap-2">
                <FileJson className="w-4 h-4 text-blue-200" />
                <h3 className="text-xs font-bold">
                  วิธีย้ายสูตรจากคอมเข้าแอปแท็บเล็ต (30 วินาที)
                </h3>
              </div>
              <ol className="text-xs text-blue-100 space-y-2 leading-relaxed list-decimal list-inside">
                <li>
                  พิมพ์สูตรตัดเส้น กระจก อุปกรณ์ และทดสอบค่าตัวเลขบนหน้านี้ให้เรียบร้อย
                </li>
                <li>
                  กดปุ่ม <strong className="text-white">คัดลอก JSON ส่งเข้าแอป</strong>{" "}
                  แล้ววางส่งเข้าแชท LINE ส่วนตัว (Keep Memo)
                </li>
                <li>
                  เปิดแอปบนแท็บเล็ต ไปที่{" "}
                  <strong className="text-white">
                    จัดการ / เพิ่มชุดโปรไฟล์ใหม่
                  </strong>{" "}
                  → กดไอคอนนำเข้าด้านขวาบน → แตะ{" "}
                  <strong className="text-white">วางจากคลิปบอร์ดทันที</strong>{" "}
                  แล้วกดนำเข้า
                </li>
              </ol>
              <button
                type="button"
                disabled={!activeSystem}
                onClick={() => handleCopyJson("single")}
                className="w-full py-2 px-3 rounded-lg bg-white/15 hover:bg-white/25 disabled:opacity-40 text-white text-xs font-semibold flex items-center justify-center gap-1.5 transition-colors cursor-pointer disabled:cursor-not-allowed"
              >
                <Copy className="w-3.5 h-3.5" />
                <span>คัดลอก JSON เฉพาะชุดที่เปิดอยู่</span>
              </button>
            </div>
          </aside>

          {/* MAIN WORKSPACE */}
          {workspaceMode === "builtins" && builtinsLoading && (
            <section className="lg:col-span-9 bg-white border border-slate-200 rounded-xl p-10 text-center text-sm text-slate-500">
              กำลังโหลดตารางสูตรมาตรฐานทั้ง 700 แบบจากระบบ...
            </section>
          )}
          {workspaceMode === "custom" && !activeSystem && (
            <section className="lg:col-span-9 bg-white border border-slate-200 rounded-xl p-12 text-center space-y-4 shadow-xs">
              <div className="w-12 h-12 rounded-2xl bg-blue-50 text-[#0F2557] flex items-center justify-center mx-auto">
                <Layers className="w-6 h-6" />
              </div>
              <div className="space-y-1 max-w-md mx-auto">
                <h2 className="text-base font-bold text-slate-900">
                  ยังไม่มีชุดสูตรกำหนดเองในรายการ
                </h2>
                <p className="text-xs text-slate-500 leading-relaxed">
                  คุณสามารถสร้างชุดโปรไฟล์หรือรูปแบบบานใหม่ เพื่อทดสอบระยะตัดคำนวณและซิงค์ขึ้นคลาวด์ไปยังแอป Android ได้ทันที
                </p>
              </div>
              <div className="flex flex-wrap items-center justify-center gap-2 pt-1">
                <button
                  type="button"
                  onClick={() =>
                    createCustomSystemFromPreset("sliding_2", "สร้างชุดสูตรใหม่แล้ว")
                  }
                  className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-[#0F2557] hover:bg-[#17357A] text-white text-xs font-semibold shadow-xs cursor-pointer"
                >
                  <Plus className="w-4 h-4" />
                  <span>สร้างชุดสูตรใหม่</span>
                </button>
                <button
                  type="button"
                  onClick={() =>
                    createCustomSystemFromPreset("swing_double", "สร้างจากต้นแบบบานเปิดคู่แล้ว")
                  }
                  className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl border border-slate-300 bg-white hover:bg-slate-50 text-slate-700 text-xs font-semibold cursor-pointer"
                >
                  <span>+ ต้นแบบบานเปิดคู่</span>
                </button>
                <button
                  type="button"
                  onClick={() =>
                    createCustomSystemFromPreset("with_lights", "สร้างจากต้นแบบมีช่องแสงแล้ว")
                  }
                  className="inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl border border-slate-300 bg-white hover:bg-slate-50 text-slate-700 text-xs font-semibold cursor-pointer"
                >
                  <span>+ ต้นแบบมีช่องแสง</span>
                </button>
              </div>
            </section>
          )}
          {activeSystem && (
            <section className="lg:col-span-9 space-y-5">
              {/* 1. Built-in Override Header OR Custom Metadata Card */}
              {workspaceMode === "builtins" && activeBuiltin ? (
                <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-3 shadow-xs">
                  <div className="flex flex-wrap items-start justify-between gap-3 border-b border-slate-100 pb-3">
                    <div className="flex items-start gap-3 min-w-0">
                      <div className="w-20 h-16 rounded-xl border border-slate-200 bg-slate-50/70 p-1.5 flex items-center justify-center shrink-0 overflow-hidden">
                        <StudioThumbImg
                          src={
                            sanitizeStudioCustomImageUrl(
                              builtinPatternImages[activeBuiltin.id]
                            ) || resolveWebPatternImage(activeBuiltin.id)
                          }
                          alt={activeBuiltin.title}
                          fallbackKind="pattern"
                        />
                      </div>
                      <div className="space-y-1 min-w-0">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-blue-50 text-[#0F2557] border border-blue-200 text-[11px] font-bold">
                            <BookOpen className="w-3 h-3" />
                            <span>โหมดแก้ไขสูตรเดิมในแอป</span>
                          </span>
                          {activeBuiltinIsEdited ? (
                            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-emerald-50 text-emerald-800 border border-emerald-200 text-[11px] font-bold">
                              <CheckCircle2 className="w-3 h-3" />
                              <span>แก้ไขแล้ว · พร้อมส่งทับสูตรเดิมในแอป</span>
                            </span>
                          ) : (
                            <span className="inline-flex items-center px-2 py-0.5 rounded-md bg-slate-100 text-slate-600 text-[11px] font-semibold">
                              สูตรมาตรฐานโรงงาน (ยังไม่แก้ไข)
                            </span>
                          )}
                          {builtinPatternImages[activeBuiltin.id] && (
                            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-indigo-50 text-indigo-800 border border-indigo-200 text-[11px] font-bold">
                              <Camera className="w-3 h-3" />
                              <span>รูปที่อัปโหลดเอง</span>
                            </span>
                          )}
                        </div>
                        <h2 className="text-lg font-bold text-slate-900">
                          {activeBuiltin.title}
                        </h2>
                        <p className="text-xs text-[#0F2557] font-semibold">
                          {activeBuiltin.categoryTitle} ›{" "}
                          {activeBuiltin.brandTitle} › {activeBuiltin.systemTitle}
                          {activeBuiltin.subtitle
                            ? ` (${activeBuiltin.subtitle})`
                            : ""}
                        </p>
                      </div>
                    </div>
                    <div className="flex flex-wrap items-center gap-2 shrink-0">
                      <button
                        type="button"
                        data-testid="btn-studio-upload-pattern-photo"
                        onClick={() => patternImageInputRef.current?.click()}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-indigo-200 bg-indigo-50 text-indigo-900 text-xs font-semibold hover:bg-indigo-100 cursor-pointer"
                      >
                        <Camera className="w-3.5 h-3.5" />
                        <span>เปลี่ยนรูปผังบาน</span>
                      </button>
                      {builtinPatternImages[activeBuiltin.id] && (
                        <button
                          type="button"
                          onClick={() => {
                            const pid = activeBuiltin.id;
                            setBuiltinPatternImages((prev) => {
                              const next = { ...prev };
                              delete next[pid];
                              return next;
                            });
                            setDeletedBuiltinPatternImages((prev) => ({
                              ...prev,
                              [pid]: true,
                            }));
                            showToast(
                              "คืนค่ารูปผังบานมาตรฐานแล้ว (กดบันทึกขึ้นคลาวด์เพื่อซิงค์ไปแอป)"
                            );
                          }}
                          className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg border border-amber-300 bg-amber-50 text-amber-800 text-xs font-semibold hover:bg-amber-100 cursor-pointer"
                        >
                          <RotateCcw className="w-3.5 h-3.5" />
                          <span>คืนรูปเดิม</span>
                        </button>
                      )}
                      {activeBuiltinIsEdited && (
                        <button
                          type="button"
                          disabled={deletingKey === `formula:${activeBuiltin.id}` || cloudSyncing}
                          onClick={() => void resetActiveBuiltinToFactory()}
                          className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-amber-300 bg-amber-50 text-amber-800 text-xs font-semibold hover:bg-amber-100 disabled:opacity-50 cursor-pointer"
                        >
                          <RotateCcw className="w-3.5 h-3.5" />
                          <span>
                            {deletingKey === `formula:${activeBuiltin.id}`
                              ? "กำลังคืนค่า..."
                              : "คืนค่าสูตรเดิมโรงงาน"}
                          </span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => handleCopyJson("single")}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-blue-200 bg-blue-50 text-[#0F2557] text-xs font-semibold hover:bg-blue-100 cursor-pointer"
                      >
                        <Copy className="w-3.5 h-3.5" />
                        <span>คัดลอกเฉพาะสูตรนี้</span>
                      </button>
                      <button
                        type="button"
                        onClick={cloneActiveBuiltinToCustom}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-slate-300 bg-white text-slate-700 text-xs font-semibold hover:bg-slate-50 cursor-pointer"
                      >
                        <CopyPlus className="w-3.5 h-3.5" />
                        <span>โคลนสร้างรุ่นใหม่</span>
                      </button>
                    </div>
                  </div>
                  <p className="text-xs text-slate-600 leading-relaxed">
                    พิมพ์แก้รหัสเส้น ชื่อชิ้นส่วน สูตรระยะตัด จำนวน กระจก หรืออุปกรณ์ด้านล่างได้เลย —
                    ระบบบันทึกอัตโนมัติในเบราว์เซอร์ เมื่อไล่แก้ครบทุกตัวที่ต้องการแล้วกด{" "}
                    <strong className="text-[#0F2557]">
                      คัดลอก JSON ส่งเข้าแอป
                    </strong>{" "}
                    ด้านบนเพื่อนำไปวางทับของเดิมในแท็บเล็ตทันที (ไม่ต้องลง APK ใหม่)
                  </p>
                </div>
              ) : (
              <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4 shadow-xs">
                <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 pb-3">
                  <div className="flex items-center gap-3">
                    <div className="w-16 h-13 rounded-xl border border-slate-200 bg-slate-50/70 p-1 flex items-center justify-center shrink-0 overflow-hidden">
                      <StudioThumbImg
                        src={
                          sanitizeStudioCustomImageUrl(
                            activeSystem.patternImagePath
                          ) || resolveWebPatternImage(activeSystem.id)
                        }
                        alt={activeSystem.patternTitle || "pattern"}
                        fallbackKind="pattern"
                      />
                    </div>
                    <div>
                      <h2 className="text-base font-bold text-slate-900">
                        1. หมวดหมู่ แบรนด์ และชื่อรูปแบบบาน
                      </h2>
                      <p className="text-xs text-slate-500">
                        เลือกหมวดหลักและหมวดหมู่ย่อยให้ตรงกับแอป เพื่อให้รูปแบบบานไปแสดงรวมในหมวดที่ต้องการอัตโนมัติ
                      </p>
                    </div>
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      onClick={() => patternImageInputRef.current?.click()}
                      className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-indigo-200 bg-indigo-50 text-indigo-900 text-xs font-semibold hover:bg-indigo-100 cursor-pointer"
                    >
                      <Camera className="w-3.5 h-3.5" />
                      <span>
                        {activeSystem.patternImagePath
                          ? "เปลี่ยนรูปผังบาน"
                          : "เพิ่มรูปผังบาน"}
                      </span>
                    </button>
                    {activeSystem.patternImagePath && (
                      <button
                        type="button"
                        onClick={() =>
                          updateActive((cur) => ({
                            ...cur,
                            patternImagePath: null,
                          }))
                        }
                        className="inline-flex items-center gap-1 px-2 py-1.5 rounded-lg border border-amber-300 bg-amber-50 text-amber-800 text-xs font-semibold hover:bg-amber-100 cursor-pointer"
                      >
                        <RotateCcw className="w-3.5 h-3.5" />
                        <span>ล้างรูป</span>
                      </button>
                    )}
                    <span className="text-[11px] font-mono text-slate-400">
                      ID: {activeSystem.id}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                  {/* Category */}
                  <label className="block space-y-1">
                    <span className="text-xs font-semibold text-slate-700">
                      หมวดระบบหลัก *
                    </span>
                    <select
                      value={activeSystem.categoryId}
                      onChange={(e) => {
                        const nextCatId = e.target.value;
                        const catObj =
                          catalog.categories.find((c) => c.id === nextCatId) ??
                          catalog.categories[0];
                        setCustomSubInputOpen(false);
                        updateActive((cur) => {
                          if (nextCatId === "cat1_market") {
                            return {
                              ...cur,
                              categoryId: nextCatId,
                              brandId: "cat1_market",
                              brandTitle: "ชุดตลาด",
                              priceBrandKey: "MARKET",
                              systemTitle:
                                catObj.directSystems[0] ?? "บานเลื่อน",
                            };
                          }
                          const firstBrand = catObj.brands[0];
                          return {
                            ...cur,
                            categoryId: nextCatId,
                            brandId: firstBrand?.id ?? "cust_brand",
                            brandTitle: firstBrand?.title ?? "แบรนด์ใหม่",
                            priceBrandKey:
                              firstBrand?.priceBrandKey ?? "CUSTOM",
                            systemTitle:
                              firstBrand?.systems[0] ?? "บานเลื่อน",
                          };
                        });
                      }}
                      className="w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                    >
                      {catalog.categories.map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.title}
                        </option>
                      ))}
                    </select>
                  </label>

                  {/* Brand (when not cat1_market) */}
                  {activeSystem.categoryId !== "cat1_market" ? (
                    <label className="block space-y-1">
                      <span className="text-xs font-semibold text-slate-700">
                        แบรนด์ผู้ผลิต *
                      </span>
                      <select
                        value={isKnownBrand ? activeSystem.brandId : "__NEW__"}
                        onChange={(e) => {
                          const v = e.target.value;
                          setCustomSubInputOpen(false);
                          if (v === "__NEW__") {
                            updateActive((cur) => ({
                              ...cur,
                              brandId: `cust_brand_${Date.now()}`,
                              brandTitle: "แบรนด์ใหม่",
                              priceBrandKey: "CUSTOM",
                            }));
                          } else {
                            const b = activeCat.brands.find((x) => x.id === v);
                            if (b) {
                              updateActive((cur) => ({
                                ...cur,
                                brandId: b.id,
                                brandTitle: b.title,
                                priceBrandKey: b.priceBrandKey,
                                systemTitle: b.systems[0] ?? cur.systemTitle,
                              }));
                            }
                          }
                        }}
                        className="w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                      >
                        {activeCat.brands.map((b) => (
                          <option key={b.id} value={b.id}>
                            {b.title}
                          </option>
                        ))}
                        <option value="__NEW__">+ สร้างแบรนด์ใหม่เอง</option>
                      </select>
                    </label>
                  ) : (
                    <div className="space-y-1">
                      <span className="text-xs font-semibold text-slate-700">
                        กลุ่มราคา
                      </span>
                      <div className="rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 text-sm text-slate-600">
                        ชุดตลาด (MARKET · ALUMET)
                      </div>
                    </div>
                  )}

                  {/* Sub-category / Sub-system Dropdown */}
                  <label className="block space-y-1">
                    <span className="text-xs font-semibold text-slate-700">
                      หมวดหมู่ย่อย / กลุ่มบาน *
                    </span>
                    <select
                      value={
                        !customSubInputOpen && isKnownSub
                          ? subSystemOptions.find(
                              (s) =>
                                s.trim().toLowerCase() ===
                                activeSystem.systemTitle.trim().toLowerCase()
                            ) ?? "__CUSTOM__"
                          : "__CUSTOM__"
                      }
                      onChange={(e) => {
                        const v = e.target.value;
                        if (v === "__CUSTOM__") {
                          setCustomSubInputOpen(true);
                        } else {
                          setCustomSubInputOpen(false);
                          updateActive((cur) => ({ ...cur, systemTitle: v }));
                        }
                      }}
                      className="w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                    >
                      {subSystemOptions.map((sub) => (
                        <option key={sub} value={sub}>
                          {sub}
                        </option>
                      ))}
                      <option value="__CUSTOM__">
                        + พิมพ์ชื่อหมวดหมู่ย่อยใหม่...
                      </option>
                    </select>
                  </label>
                </div>

                {/* Custom brand or custom sub-category text inputs when needed */}
                {((!isKnownBrand &&
                  activeSystem.categoryId !== "cat1_market") ||
                  customSubInputOpen ||
                  !isKnownSub) && (
                  <div className="grid grid-cols-1 md:grid-cols-3 gap-4 pt-1">
                    {!isKnownBrand &&
                      activeSystem.categoryId !== "cat1_market" && (
                        <>
                          <label className="block space-y-1">
                            <span className="text-xs font-semibold text-slate-700">
                              ชื่อแบรนด์ใหม่ *
                            </span>
                            <input
                              type="text"
                              value={activeSystem.brandTitle}
                              onChange={(e) =>
                                updateActive((cur) => ({
                                  ...cur,
                                  brandTitle: e.target.value,
                                }))
                              }
                              placeholder="เช่น THAI METAL, GOLDSTAR"
                              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                            />
                          </label>
                          <label className="block space-y-1">
                            <span className="text-xs font-semibold text-slate-700">
                              รหัสกลุ่มราคา (Price Brand Key)
                            </span>
                            <input
                              type="text"
                              value={activeSystem.priceBrandKey}
                              onChange={(e) =>
                                updateActive((cur) => ({
                                  ...cur,
                                  priceBrandKey: e.target.value.toUpperCase(),
                                }))
                              }
                              placeholder="เช่น ALUMET, ALUFRAME, CUSTOM"
                              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm font-mono focus:border-[#0F2557] focus:outline-none"
                            />
                          </label>
                        </>
                      )}
                    {(customSubInputOpen || !isKnownSub) && (
                      <label className="block space-y-1">
                        <span className="text-xs font-semibold text-slate-700">
                          ระบุชื่อหมวดหมู่ย่อยเอง *
                        </span>
                        <input
                          type="text"
                          value={activeSystem.systemTitle}
                          onChange={(e) =>
                            updateActive((cur) => ({
                              ...cur,
                              systemTitle: e.target.value,
                            }))
                          }
                          placeholder="เช่น ประตูบานสวิง, บานเลื่อน"
                          className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                        />
                      </label>
                    )}
                  </div>
                )}

                <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                  <label className="block space-y-1">
                    <span className="text-xs font-semibold text-slate-700">
                      ชื่อรูปแบบบาน *
                    </span>
                    <input
                      type="text"
                      value={activeSystem.patternTitle}
                      onChange={(e) =>
                        updateActive((cur) => ({
                          ...cur,
                          patternTitle: e.target.value,
                        }))
                      }
                      placeholder="เช่น ประตูบานเปิดคู่, หน้าต่างบานเลื่อน 3 บาน"
                      className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm font-medium focus:border-[#0F2557] focus:outline-none"
                    />
                  </label>
                  <label className="block space-y-1">
                    <span className="text-xs font-semibold text-slate-700">
                      คำอธิบายย่อย (ไม่บังคับ)
                    </span>
                    <input
                      type="text"
                      value={activeSystem.patternSubtitle}
                      onChange={(e) =>
                        updateActive((cur) => ({
                          ...cur,
                          patternSubtitle: e.target.value,
                        }))
                      }
                      placeholder="เช่น เฟรม 100 มม. หนา 1.5 มม."
                      className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                    />
                  </label>
                  <label className="block space-y-1">
                    <span className="text-xs font-semibold text-slate-700">
                      โหมดตัวแปรขนาด
                    </span>
                    <select
                      value={activeSystem.dimMode}
                      onChange={(e) =>
                        updateActive((cur) => ({
                          ...cur,
                          dimMode: e.target.value as DimMode,
                        }))
                      }
                      className="w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm focus:border-[#0F2557] focus:outline-none"
                    >
                      <option value="WH">กว้าง W × สูง H (มาตรฐาน)</option>
                      <option value="WH_LIGHTS">
                        กว้างหลัก W × สูงหลัก H + ช่องแสงซ้าย/ขวา/บน (SL/SR/TH)
                      </option>
                      <option value="WH_H1">
                        กว้าง W × สูงรวม H × สูงบานหลัก H1
                      </option>
                      <option value="CORNER_W1W2">
                        เข้ามุม กว้างซ้าย W1 × กว้างขวา W2 × สูง H
                      </option>
                    </select>
                  </label>
                </div>
              </div>
              )}

              {/* 2. Live Formula Test Bench */}
              <div className="bg-blue-50/70 border border-blue-200 rounded-xl p-4 space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <Sparkles className="w-4 h-4 text-[#0F2557]" />
                    <h3 className="text-sm font-bold text-[#0F2557]">
                      2. แผงจำลองทดสอบสูตรสด (Live Calculator — มม.)
                    </h3>
                  </div>
                  <div className="text-xs font-mono text-[#0F2557] bg-white px-2.5 py-1 rounded-md border border-blue-200">
                    {activeSystem.dimMode === "WH_LIGHTS" ? (
                      <>
                        ขนาดรวม: W_ALL = {testVars.W_ALL} × H_ALL ={" "}
                        {testVars.H_ALL} มม.
                      </>
                    ) : (
                      <>
                        ขนาดทดสอบ: W = {testVars.W} × H = {testVars.H} มม.
                      </>
                    )}
                  </div>
                </div>

                <div className="grid grid-cols-2 sm:grid-cols-4 md:grid-cols-6 gap-2.5">
                  <label className="space-y-1">
                    <span className="text-[11px] font-semibold text-slate-700">
                      {activeSystem.dimMode === "CORNER_W1W2"
                        ? "กว้าง W1"
                        : "กว้างหลัก W"}
                    </span>
                    <input
                      type="number"
                      value={testW}
                      onChange={(e) => setTestW(e.target.value)}
                      className="w-full rounded-lg border border-blue-200 bg-white px-2.5 py-1.5 text-sm font-mono"
                    />
                  </label>
                  <label className="space-y-1">
                    <span className="text-[11px] font-semibold text-slate-700">
                      สูงหลัก H
                    </span>
                    <input
                      type="number"
                      value={testH}
                      onChange={(e) => setTestH(e.target.value)}
                      className="w-full rounded-lg border border-blue-200 bg-white px-2.5 py-1.5 text-sm font-mono"
                    />
                  </label>

                  {(activeSystem.dimMode === "WH_H1" ||
                    activeSystem.dimMode === "CORNER_W1W2") && (
                    <label className="space-y-1">
                      <span className="text-[11px] font-semibold text-slate-700">
                        {activeSystem.dimMode === "CORNER_W1W2"
                          ? "กว้าง W2"
                          : "สูงบานหลัก H1"}
                      </span>
                      <input
                        type="number"
                        value={testAux}
                        onChange={(e) => setTestAux(e.target.value)}
                        className="w-full rounded-lg border border-blue-200 bg-white px-2.5 py-1.5 text-sm font-mono"
                      />
                    </label>
                  )}

                  {activeSystem.dimMode === "WH_LIGHTS" && (
                    <>
                      <label className="space-y-1">
                        <span className="text-[11px] font-semibold text-slate-700">
                          ช่องซ้าย SL (NL={testNL})
                        </span>
                        <div className="flex gap-1">
                          <input
                            type="number"
                            value={testSL}
                            onChange={(e) => setTestSL(e.target.value)}
                            className="w-full rounded-lg border border-blue-200 bg-white px-2 py-1.5 text-sm font-mono"
                          />
                          <input
                            type="number"
                            min={1}
                            max={99}
                            value={testNL}
                            onChange={(e) => setTestNL(e.target.value)}
                            title="จำนวนช่องซ้าย (NL — 1 ถึง 99 ช่อง)"
                            className="w-12 rounded-lg border border-blue-200 bg-white px-1.5 py-1.5 text-xs font-mono text-center"
                          />
                        </div>
                      </label>
                      <label className="space-y-1">
                        <span className="text-[11px] font-semibold text-slate-700">
                          ช่องขวา SR (NR={testNR})
                        </span>
                        <div className="flex gap-1">
                          <input
                            type="number"
                            value={testSR}
                            onChange={(e) => setTestSR(e.target.value)}
                            className="w-full rounded-lg border border-blue-200 bg-white px-2 py-1.5 text-sm font-mono"
                          />
                          <input
                            type="number"
                            min={1}
                            max={99}
                            value={testNR}
                            onChange={(e) => setTestNR(e.target.value)}
                            title="จำนวนช่องขวา (NR — 1 ถึง 99 ช่อง)"
                            className="w-12 rounded-lg border border-blue-200 bg-white px-1.5 py-1.5 text-xs font-mono text-center"
                          />
                        </div>
                      </label>
                      <label className="space-y-1">
                        <span className="text-[11px] font-semibold text-slate-700">
                          ช่องบน TH (NT={testNT})
                        </span>
                        <div className="flex gap-1">
                          <input
                            type="number"
                            value={testTH}
                            onChange={(e) => setTestTH(e.target.value)}
                            className="w-full rounded-lg border border-blue-200 bg-white px-2 py-1.5 text-sm font-mono"
                          />
                          <input
                            type="number"
                            min={1}
                            max={99}
                            value={testNT}
                            onChange={(e) => setTestNT(e.target.value)}
                            title="จำนวนช่องบน (NT — 1 ถึง 99 ช่อง)"
                            className="w-12 rounded-lg border border-blue-200 bg-white px-1.5 py-1.5 text-xs font-mono text-center"
                          />
                        </div>
                      </label>
                    </>
                  )}
                </div>

                <div className="flex flex-wrap items-center gap-1.5 text-[11px] text-slate-600">
                  <span className="font-semibold text-slate-700">
                    ตัวแปรที่พิมพ์ในสูตรได้:
                  </span>
                  {FORMULA_TOKENS.map((tok) => (
                    <code
                      key={tok}
                      className="px-1.5 py-0.5 rounded bg-white border border-blue-200 text-[#0F2557] font-mono"
                    >
                      {tok}
                    </code>
                  ))}
                </div>
              </div>

              {/* 3. Aluminum Cuts Table */}
              <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4 shadow-xs">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <Layers className="w-4 h-4 text-[#0F2557]" />
                    <h2 className="text-base font-bold text-slate-900">
                      3. ตารางสูตรตัดเส้นอลูมิเนียม ({activeSystem.cuts.length}{" "}
                      รายการ)
                    </h2>
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      data-testid="btn-copy-cuts-from-pattern"
                      onClick={() => openCopyFromPatternModal("cuts")}
                      className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-indigo-200 bg-indigo-50 text-indigo-900 text-xs font-semibold hover:bg-indigo-100 cursor-pointer"
                    >
                      <CopyPlus className="w-3.5 h-3.5" />
                      <span>คัดลอกเส้นจากรุ่นอื่น</span>
                    </button>
                    <button
                      type="button"
                      data-testid="btn-copy-all-from-pattern"
                      onClick={() => openCopyFromPatternModal("both")}
                      className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-teal-200 bg-teal-50 text-teal-900 text-xs font-semibold hover:bg-teal-100 cursor-pointer"
                    >
                      <Sparkles className="w-3.5 h-3.5" />
                      <span>คัดลอกเส้น+อุปกรณ์ทั้งชุด</span>
                    </button>
                    {activeSystem.cuts.length > 0 && (
                      <button
                        type="button"
                        onClick={() => {
                          updateActive((cur) => ({ ...cur, cuts: [] }));
                          showToast(
                            "ล้างตารางเส้นเป็น 0 เส้นอลูมิเนียมแล้ว (สำหรับบานเปลือย / ชาวเวอร์)"
                          );
                        }}
                        className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg border border-rose-200 bg-rose-50 text-rose-700 text-xs font-semibold hover:bg-rose-100 cursor-pointer"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                        <span>ล้างเป็น 0 เส้น</span>
                      </button>
                    )}
                    <button
                      type="button"
                      data-testid="btn-open-profile-picker"
                      onClick={() => {
                        setProfileBrandFilter(
                          allProfileBrands.includes(activeSystem.priceBrandKey)
                            ? activeSystem.priceBrandKey
                            : "ALL"
                        );
                        setProfileSearch("");
                        setSelectedProfileKeys([]);
                        setProfilePickerRowIdx(-1);
                      }}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-blue-200 bg-blue-50 text-[#0F2557] text-xs font-semibold hover:bg-blue-100 cursor-pointer"
                    >
                      <Search className="w-3.5 h-3.5" />
                      <span>เลือกจากคลัง {catalog.profiles.length} รหัสเส้น</span>
                    </button>
                    <button
                      type="button"
                      onClick={() =>
                        updateActive((cur) => ({
                          ...cur,
                          cuts: [
                            ...cur.cuts,
                            {
                              section: "กรอบบาน",
                              code: "",
                              name: "",
                              stockMm: 6400,
                              qty: 2,
                              qtyText: "2 ชิ้น",
                              angle: "90° / 90°",
                              formula: "H - 50",
                            },
                          ],
                        }))
                      }
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] cursor-pointer"
                    >
                      <Plus className="w-3.5 h-3.5" />
                      <span>เพิ่มแถวเส้น</span>
                    </button>
                  </div>
                </div>

                {activeSystem.cuts.length === 0 && (
                  <div className="rounded-lg border border-teal-200 bg-teal-50/70 px-3.5 py-2.5 text-xs font-semibold text-teal-900 flex items-center gap-2">
                    <CheckCircle2 className="w-4 h-4 text-teal-700 shrink-0" />
                    <span>
                      ไม่ใช้เส้นอลูมิเนียม (0 เส้น) — เหมาะสำหรับชุดชาวเวอร์และบานเปลือย (คำนวณเฉพาะกระจกและอุปกรณ์)
                    </span>
                  </div>
                )}

                <div className="overflow-x-auto">
                  <table className="w-full text-xs border-collapse min-w-[880px]">
                    <thead>
                      <tr className="bg-slate-50 border-y border-slate-200 text-slate-600 text-left">
                        <th className="py-2 px-2 w-[64px] text-center">รูปหน้าตัด</th>
                        <th className="py-2 px-2 w-[125px]">หมวด</th>
                        <th className="py-2 px-2 w-[145px]">รหัสหน้าตัด</th>
                        <th className="py-2 px-2">ชื่อชิ้นส่วน</th>
                        <th className="py-2 px-2 w-[170px]">สูตรตัด (มม.)</th>
                        <th className="py-2 px-2 w-[92px] text-right">
                          ผลลัพธ์สด
                        </th>
                        <th className="py-2 px-2 w-[64px] text-center">จำนวน</th>
                        <th className="py-2 px-2 w-[82px]">ความยาวเส้น</th>
                        <th className="py-2 px-2 w-[108px]">มุมตัด</th>
                        <th className="py-2 px-1 w-[32px]" />
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {activeSystem.cuts.map((cut, idx) => {
                        const evalRes = evaluateFormula(cut.formula, testVars);
                        const profThumb = resolveWebProfileImage(
                          cut.code,
                          activeSystem.priceBrandKey,
                          cut.imageUrl
                        );
                        return (
                          <tr key={idx} className="hover:bg-slate-50/60">
                            <td className="py-1.5 px-1.5">
                              <div className="relative group w-12 h-10 mx-auto">
                                <button
                                  type="button"
                                  title={
                                    profThumb
                                      ? "คลิกเพื่อขยายดูรูปหน้าตัด / เปลี่ยนรูป"
                                      : "คลิกเพื่อแนบรูปหน้าตัดเส้นอลูมิเนียม"
                                  }
                                  onClick={() => {
                                    if (profThumb) {
                                      setZoomLightbox({
                                        src: profThumb,
                                        title: cut.code
                                          ? `${cut.code} — ${cut.name || "หน้าตัดอลูมิเนียม"}`
                                          : cut.name || "หน้าตัดอลูมิเนียม",
                                        subtitle: `${activeSystem.brandTitle} · ยาวมาตรฐาน ${cut.stockMm} มม.`,
                                        kind: "profile",
                                        rowIdx: idx,
                                        hasCustomImage: Boolean(cut.imageUrl),
                                      });
                                    } else {
                                      triggerRowImageUpload("profile", idx);
                                    }
                                  }}
                                  className="w-12 h-10 rounded-lg border border-slate-200 bg-white flex items-center justify-center p-1 hover:border-blue-400 transition-colors cursor-pointer overflow-hidden"
                                >
                                  <StudioThumbImg
                                    src={profThumb}
                                    alt={cut.code || cut.name || "profile"}
                                    fallbackKind="profile"
                                  />
                                </button>
                                <button
                                  type="button"
                                  title="อัปโหลดรูปหน้าตัดกำหนดเอง"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    triggerRowImageUpload("profile", idx);
                                  }}
                                  className="opacity-0 group-hover:opacity-100 focus:opacity-100 transition-opacity absolute -right-1 -bottom-1 w-5 h-5 rounded-full bg-[#0F2557] text-white flex items-center justify-center shadow-xs cursor-pointer"
                                >
                                  <Camera className="w-2.5 h-2.5" />
                                </button>
                              </div>
                            </td>
                            <td className="py-1.5 px-1.5">
                              <select
                                value={cut.section || SECTION_OPTIONS[0]}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? { ...c, section: e.target.value }
                                        : c
                                    ),
                                  }))
                                }
                                className="w-full rounded border border-slate-200 bg-white px-1.5 py-1.5 text-xs"
                              >
                                {cut.section &&
                                  !SECTION_OPTIONS.includes(cut.section) && (
                                    <option value={cut.section}>
                                      {cut.section}
                                    </option>
                                  )}
                                {SECTION_OPTIONS.map((sec) => (
                                  <option key={sec} value={sec}>
                                    {sec}
                                  </option>
                                ))}
                              </select>
                            </td>
                            <td className="py-1.5 px-1.5">
                              <div className="flex gap-1">
                                <input
                                  type="text"
                                  value={cut.code}
                                  onChange={(e) =>
                                    updateActive((cur) => ({
                                      ...cur,
                                      cuts: cur.cuts.map((c, i) =>
                                        i === idx
                                          ? { ...c, code: e.target.value }
                                          : c
                                      ),
                                    }))
                                  }
                                  placeholder="รหัสเส้น"
                                  className="w-full rounded border border-slate-200 px-2 py-1.5 font-mono text-xs"
                                />
                                <button
                                  type="button"
                                  title="ค้นหารหัสจากคลัง"
                                  onClick={() => {
                                    setProfileBrandFilter(
                                      allProfileBrands.includes(
                                        activeSystem.priceBrandKey
                                      )
                                        ? activeSystem.priceBrandKey
                                        : "ALL"
                                    );
                                    setProfileSearch(cut.code);
                                    setProfilePickerRowIdx(idx);
                                  }}
                                  className="px-1.5 rounded border border-slate-200 bg-slate-50 hover:bg-blue-50 text-slate-600 cursor-pointer"
                                >
                                  <Search className="w-3.5 h-3.5" />
                                </button>
                              </div>
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={cut.name}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? { ...c, name: e.target.value }
                                        : c
                                    ),
                                  }))
                                }
                                placeholder="ชื่อชิ้นส่วน"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={cut.formula}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? { ...c, formula: e.target.value }
                                        : c
                                    ),
                                  }))
                                }
                                placeholder="เช่น (W - 102) / 2"
                                className={`w-full rounded border px-2 py-1.5 font-mono text-xs ${
                                  evalRes.ok
                                    ? "border-slate-200"
                                    : "border-red-400 bg-red-50/40"
                                }`}
                              />
                            </td>
                            <td className="py-1.5 px-1.5 text-right font-mono tabular-nums">
                              {evalRes.ok ? (
                                evalRes.siteMeasured ? (
                                  <span className="inline-block px-1.5 py-0.5 rounded bg-amber-50 text-amber-800 text-[11px]">
                                    วัดตามจริง
                                  </span>
                                ) : (
                                  <span className="inline-block px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-800 font-semibold">
                                    {evalRes.value} มม.
                                  </span>
                                )
                              ) : (
                                <span
                                  title={evalRes.error}
                                  className="inline-block px-1.5 py-0.5 rounded bg-red-50 text-red-700 text-[11px]"
                                >
                                  ผิดพลาด
                                </span>
                              )}
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="number"
                                min={1}
                                value={cut.qty}
                                onChange={(e) => {
                                  const q = Math.max(
                                    1,
                                    Number(e.target.value) || 1
                                  );
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? { ...c, qty: q, qtyText: `${q} ชิ้น` }
                                        : c
                                    ),
                                  }));
                                }}
                                className="w-full rounded border border-slate-200 px-1.5 py-1.5 text-center font-mono text-xs"
                              />
                              {(activeSystem.dimMode === "WH_LIGHTS" ||
                                Boolean(cut.qtyFormula?.trim())) && (
                                <input
                                  type="text"
                                  value={cut.qtyFormula ?? ""}
                                  onChange={(e) =>
                                    updateActive((cur) => ({
                                      ...cur,
                                      cuts: cur.cuts.map((c, i) =>
                                        i === idx
                                          ? {
                                              ...c,
                                              qtyFormula: e.target.value,
                                            }
                                          : c
                                      ),
                                    }))
                                  }
                                  placeholder="สูตรจำนวน (เช่น NL-1)"
                                  title="สูตรคำนวณจำนวนชิ้นตามช่องแสง เช่น NL, NL-1, NR-1 (เว้นว่าง = ใช้ตัวเลขคงที่)"
                                  className="mt-1 w-full rounded border border-blue-200 bg-blue-50/40 px-1.5 py-1 text-center font-mono text-[10.5px] text-[#0F2557]"
                                />
                              )}
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="number"
                                step={100}
                                value={cut.stockMm}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? {
                                            ...c,
                                            stockMm:
                                              Number(e.target.value) || 6400,
                                          }
                                        : c
                                    ),
                                  }))
                                }
                                className="w-full rounded border border-slate-200 px-1.5 py-1.5 text-right font-mono text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <select
                                value={cut.angle || ANGLE_OPTIONS[0]}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.map((c, i) =>
                                      i === idx
                                        ? { ...c, angle: e.target.value }
                                        : c
                                    ),
                                  }))
                                }
                                className="w-full rounded border border-slate-200 bg-white px-1.5 py-1.5 text-xs"
                              >
                                {cut.angle &&
                                  !ANGLE_OPTIONS.includes(cut.angle) && (
                                    <option value={cut.angle}>
                                      {cut.angle}
                                    </option>
                                  )}
                                {ANGLE_OPTIONS.map((a) => (
                                  <option key={a} value={a}>
                                    {a}
                                  </option>
                                ))}
                              </select>
                            </td>
                            <td className="py-1.5 px-1 text-center">
                              <button
                                type="button"
                                onClick={() =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    cuts: cur.cuts.filter((_, i) => i !== idx),
                                  }))
                                }
                                className="p-1 text-slate-400 hover:text-red-600 cursor-pointer"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>

              {/* 4. Glass Table */}
              <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4 shadow-xs">
                <div className="flex items-center justify-between gap-2">
                  <h2 className="text-base font-bold text-slate-900">
                    4. ตารางสูตรตัดกระจก ({activeSystem.glasses.length} รายการ)
                  </h2>
                  <button
                    type="button"
                    onClick={() =>
                      updateActive((cur) => ({
                        ...cur,
                        glasses: [
                          ...cur.glasses,
                          {
                            name: "กระจกบานหลัก",
                            qty: 1,
                            qtyText: "1 แผ่น",
                            siteCut: false,
                            wFormula: "W - 120",
                            hFormula: "H - 140",
                          },
                        ],
                      }))
                    }
                    className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] cursor-pointer"
                  >
                    <Plus className="w-3.5 h-3.5" />
                    <span>เพิ่มรายการกระจก</span>
                  </button>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-xs border-collapse min-w-[700px]">
                    <thead>
                      <tr className="bg-slate-50 border-y border-slate-200 text-slate-600 text-left">
                        <th className="py-2 px-2">ชื่อรายการกระจก</th>
                        <th className="py-2 px-2 w-[68px] text-center">จำนวน</th>
                        <th className="py-2 px-2 w-[90px] text-center">
                          วัดหน้างาน
                        </th>
                        <th className="py-2 px-2 w-[160px]">สูตรกว้าง (มม.)</th>
                        <th className="py-2 px-2 w-[160px]">สูตรสูง (มม.)</th>
                        <th className="py-2 px-2 w-[135px] text-right">
                          ขนาดสด (มม.)
                        </th>
                        <th className="py-2 px-1 w-[32px]" />
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {activeSystem.glasses.map((g, idx) => {
                        const wRes = evaluateFormula(g.wFormula, testVars);
                        const hRes = evaluateFormula(g.hFormula, testVars);
                        return (
                          <tr key={idx}>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={g.name}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.map((x, i) =>
                                      i === idx
                                        ? { ...x, name: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                className="w-full rounded border border-slate-200 px-2 py-1.5 text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="number"
                                min={1}
                                value={g.qty}
                                onChange={(e) => {
                                  const q = Math.max(
                                    1,
                                    Number(e.target.value) || 1
                                  );
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.map((x, i) =>
                                      i === idx
                                        ? {
                                            ...x,
                                            qty: q,
                                            qtyText: `${q} แผ่น`,
                                          }
                                        : x
                                    ),
                                  }));
                                }}
                                className="w-full rounded border border-slate-200 px-1.5 py-1.5 text-center font-mono text-xs"
                              />
                              {(activeSystem.dimMode === "WH_LIGHTS" ||
                                Boolean(g.qtyFormula?.trim())) && (
                                <input
                                  type="text"
                                  value={g.qtyFormula ?? ""}
                                  onChange={(e) =>
                                    updateActive((cur) => ({
                                      ...cur,
                                      glasses: cur.glasses.map((x, i) =>
                                        i === idx
                                          ? {
                                              ...x,
                                              qtyFormula: e.target.value,
                                            }
                                          : x
                                      ),
                                    }))
                                  }
                                  placeholder="สูตรแผ่น (เช่น NL)"
                                  title="สูตรคำนวณจำนวนแผ่นตามช่องแสง เช่น NL, NR, NT (เว้นว่าง = ใช้ตัวเลขคงที่)"
                                  className="mt-1 w-full rounded border border-blue-200 bg-blue-50/40 px-1.5 py-1 text-center font-mono text-[10.5px] text-[#0F2557]"
                                />
                              )}
                            </td>
                            <td className="py-1.5 px-1.5 text-center">
                              <input
                                type="checkbox"
                                checked={g.siteCut}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.map((x, i) =>
                                      i === idx
                                        ? { ...x, siteCut: e.target.checked }
                                        : x
                                    ),
                                  }))
                                }
                                className="w-4 h-4 accent-[#0F2557]"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                disabled={g.siteCut}
                                value={g.siteCut ? "" : g.wFormula}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.map((x, i) =>
                                      i === idx
                                        ? { ...x, wFormula: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                placeholder="W - 120"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 font-mono text-xs disabled:bg-slate-100"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                disabled={g.siteCut}
                                value={g.siteCut ? "" : g.hFormula}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.map((x, i) =>
                                      i === idx
                                        ? { ...x, hFormula: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                placeholder="H - 140"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 font-mono text-xs disabled:bg-slate-100"
                              />
                            </td>
                            <td className="py-1.5 px-1.5 text-right font-mono tabular-nums">
                              {g.siteCut ? (
                                <span className="px-1.5 py-0.5 rounded bg-amber-50 text-amber-800 text-[11px]">
                                  วัดตัดหน้างาน
                                </span>
                              ) : wRes.ok && hRes.ok ? (
                                <span className="px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-800 font-semibold">
                                  {wRes.value} × {hRes.value}
                                </span>
                              ) : (
                                <span className="px-1.5 py-0.5 rounded bg-red-50 text-red-700 text-[11px]">
                                  สูตรผิดพลาด
                                </span>
                              )}
                            </td>
                            <td className="py-1.5 px-1 text-center">
                              <button
                                type="button"
                                onClick={() =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    glasses: cur.glasses.filter(
                                      (_, i) => i !== idx
                                    ),
                                  }))
                                }
                                className="p-1 text-slate-400 hover:text-red-600 cursor-pointer"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>

              {/* 5. Hardware Table */}
              <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4 shadow-xs">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <Wrench className="w-4 h-4 text-[#0F2557]" />
                    <h2 className="text-base font-bold text-slate-900">
                      5. ตารางอุปกรณ์ประกอบ ({activeSystem.hardware.length}{" "}
                      รายการ)
                    </h2>
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      data-testid="btn-copy-hw-from-pattern"
                      onClick={() => openCopyFromPatternModal("hardware")}
                      className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-indigo-200 bg-indigo-50 text-indigo-900 text-xs font-semibold hover:bg-indigo-100 cursor-pointer"
                    >
                      <CopyPlus className="w-3.5 h-3.5" />
                      <span>คัดลอกอุปกรณ์จากรุ่นอื่น (ทั้งชุด)</span>
                    </button>
                    <button
                      type="button"
                      data-testid="btn-open-hw-picker"
                      onClick={() => {
                        setHwSearch("");
                        setHwBrandFilter("ALL");
                        setHwSubCatFilter("ALL");
                        setSelectedHwKeys([]);
                        setShowHwPicker(true);
                      }}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-blue-200 bg-blue-50 text-[#0F2557] text-xs font-semibold hover:bg-blue-100 cursor-pointer"
                    >
                      <Search className="w-3.5 h-3.5" />
                      <span>
                        เลือกจากคลัง {catalog.hardware.length} อุปกรณ์
                      </span>
                    </button>
                    <button
                      type="button"
                      onClick={() =>
                        updateActive((cur) => ({
                          ...cur,
                          hardware: [
                            ...cur.hardware,
                            { code: "", name: "", qtyText: "1 ชุด" },
                          ],
                        }))
                      }
                      className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] cursor-pointer"
                    >
                      <Plus className="w-3.5 h-3.5" />
                      <span>เพิ่มอุปกรณ์</span>
                    </button>
                  </div>
                </div>

                <div className="overflow-x-auto">
                  <table
                    data-testid="studio-hardware-table"
                    className="w-full text-xs border-collapse min-w-[600px]"
                  >
                    <thead>
                      <tr className="bg-slate-50 border-y border-slate-200 text-slate-600 text-left">
                        <th className="py-2 px-2 w-[68px] text-center">รูปอุปกรณ์</th>
                        <th className="py-2 px-2 w-[150px]">รหัสอุปกรณ์</th>
                        <th className="py-2 px-2">ชื่อรายการอุปกรณ์</th>
                        <th className="py-2 px-2 w-[120px]">จำนวน / หน่วย</th>
                        <th className="py-2 px-1 w-[32px]" />
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {activeSystem.hardware.map((h, idx) => {
                        const hwThumb = resolveWebHardwareImage(
                          h.code,
                          h.name,
                          h.imageUrl
                        );
                        return (
                          <tr key={idx} className="hover:bg-slate-50/60">
                            <td className="py-1.5 px-1.5">
                              <div className="relative group w-12 h-11 mx-auto">
                                <button
                                  type="button"
                                  data-testid={`hw-thumb-btn-${idx}`}
                                  title={
                                    hwThumb
                                      ? "คลิกเพื่อขยายดูรูปอุปกรณ์ / เปลี่ยนรูป"
                                      : "คลิกเพื่อแนบรูปภาพอุปกรณ์"
                                  }
                                  onClick={() => {
                                    if (hwThumb) {
                                      setZoomLightbox({
                                        src: hwThumb,
                                        title: h.code
                                          ? `${h.code} — ${h.name || "อุปกรณ์ประกอบ"}`
                                          : h.name || "อุปกรณ์ประกอบ",
                                        subtitle: `จำนวนต่อชุด: ${h.qtyText || "1 ชิ้น"}`,
                                        kind: "hw",
                                        rowIdx: idx,
                                        hasCustomImage: Boolean(h.imageUrl),
                                      });
                                    } else {
                                      triggerRowImageUpload("hw", idx);
                                    }
                                  }}
                                  className="w-12 h-11 rounded-lg border border-slate-200 bg-white flex items-center justify-center p-1 hover:border-blue-400 transition-colors cursor-pointer overflow-hidden"
                                >
                                  <StudioThumbImg
                                    src={hwThumb}
                                    alt={h.code || h.name || "hardware"}
                                    fallbackKind="hw"
                                  />
                                </button>
                                <button
                                  type="button"
                                  title="อัปโหลดรูปภาพอุปกรณ์กำหนดเอง"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    triggerRowImageUpload("hw", idx);
                                  }}
                                  className="opacity-0 group-hover:opacity-100 focus:opacity-100 transition-opacity absolute -right-1 -bottom-1 w-5 h-5 rounded-full bg-[#0F2557] text-white flex items-center justify-center shadow-xs cursor-pointer"
                                >
                                  <Camera className="w-2.5 h-2.5" />
                                </button>
                              </div>
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={h.code}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    hardware: cur.hardware.map((x, i) =>
                                      i === idx
                                        ? { ...x, code: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                placeholder="เช่น AKL-SL001"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 font-mono text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={h.name}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    hardware: cur.hardware.map((x, i) =>
                                      i === idx
                                        ? { ...x, name: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                placeholder="ชื่ออุปกรณ์"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1.5">
                              <input
                                type="text"
                                value={h.qtyText}
                                onChange={(e) =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    hardware: cur.hardware.map((x, i) =>
                                      i === idx
                                        ? { ...x, qtyText: e.target.value }
                                        : x
                                    ),
                                  }))
                                }
                                placeholder="เช่น 2 คู่, 1 ชุด"
                                className="w-full rounded border border-slate-200 px-2 py-1.5 text-xs"
                              />
                            </td>
                            <td className="py-1.5 px-1 text-center">
                              <button
                                type="button"
                                onClick={() =>
                                  updateActive((cur) => ({
                                    ...cur,
                                    hardware: cur.hardware.filter(
                                      (_, i) => i !== idx
                                    ),
                                  }))
                                }
                                className="p-1 text-slate-400 hover:text-red-600 cursor-pointer"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>
            </section>
          )}
        </div>
      </main>

      {/* Hidden File Input for Per-Row Custom Hardware / Profile Image Upload */}
      <input
        ref={rowImageInputRef}
        type="file"
        accept="image/png,image/jpeg,image/webp"
        onChange={handleRowImageFileChange}
        className="hidden"
      />
      {/* Hidden File Input for Pattern Diagram Upload */}
      <input
        ref={patternImageInputRef}
        type="file"
        accept="image/png,image/jpeg,image/webp"
        onChange={async (e) => {
          const file = e.target.files?.[0];
          e.target.value = "";
          if (!file) return;
          try {
            const dataUri = await compressImageFileToDataUrl(file, 440);
            if (workspaceMode === "builtins" && activeBuiltin) {
              const pid = activeBuiltin.id;
              setBuiltinPatternImages((prev) => ({ ...prev, [pid]: dataUri }));
              setDeletedBuiltinPatternImages((prev) => {
                const next = { ...prev };
                delete next[pid];
                return next;
              });
              showToast(
                `อัปโหลดรูปผังบาน "${activeBuiltin.title}" แล้ว — กดบันทึกขึ้นคลาวด์เพื่อซิงค์ไปแอปทุกเครื่อง`
              );
            } else if (activeSystem) {
              updateActive((cur) => ({ ...cur, patternImagePath: dataUri }));
              showToast("อัปโหลดรูปผังบานแล้ว");
            }
          } catch (err) {
            showToast(
              err instanceof Error ? err.message : "อัปโหลดรูปไม่สำเร็จ"
            );
          }
        }}
        className="hidden"
      />

      {/* Profile Picker Modal (supports Multi-Select when adding new rows + Single-Pick when replacing an existing row) */}
      {profilePickerRowIdx !== null && (
        <div className="fixed inset-0 z-50 bg-black/45 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl border border-slate-200 shadow-xl w-full max-w-2xl max-h-[85vh] flex flex-col">
            <div className="p-4 border-b border-slate-200 flex items-center justify-between">
              <div>
                <h3 className="text-sm font-bold text-slate-900">
                  เลือกหน้าตัดอลูมิเนียมจากคลัง ({catalog.profiles.length} รหัส)
                </h3>
                <p className="text-xs text-slate-500">
                  {profilePickerRowIdx === -1
                    ? "ติ๊กเลือกหลายรหัสพร้อมกันแล้วกดเพิ่มทีเดียว หรือกดปุ่ม + เพิ่มทันที"
                    : "คลิกเลือกรหัสเพื่อแทนที่รหัส ชื่อชิ้นส่วน และความยาวเส้นของแถวนี้"}
                </p>
              </div>
              <button
                type="button"
                onClick={() => {
                  setSelectedProfileKeys([]);
                  setProfilePickerRowIdx(null);
                }}
                className="p-1.5 text-slate-400 hover:text-slate-700 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="p-3 border-b border-slate-100 space-y-2">
              <div className="flex flex-wrap gap-2">
                <input
                  type="text"
                  autoFocus
                  value={profileSearch}
                  onChange={(e) => setProfileSearch(e.target.value)}
                  placeholder="พิมพ์ค้นหาบางคำ เช่น A5-001, 5070, 801, เฟรมบน, ALUMET..."
                  className="flex-1 min-w-[200px] rounded-lg border border-slate-300 px-3 py-1.5 text-sm focus:border-[#0F2557] focus:outline-none"
                />
                <select
                  value={profileBrandFilter}
                  onChange={(e) => setProfileBrandFilter(e.target.value)}
                  className="rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-xs font-semibold"
                >
                  {allProfileBrands.map((b) => (
                    <option key={b} value={b}>
                      {b === "ALL" ? "ทุกแบรนด์" : b}
                    </option>
                  ))}
                </select>
              </div>
              {profilePickerRowIdx === -1 && filteredProfiles.length > 0 && (
                <div className="flex items-center justify-between text-xs text-slate-500">
                  <span>
                    แสดง {filteredProfiles.length} รายการ · เลือกไว้{" "}
                    <strong className="text-[#0F2557]">
                      {selectedProfileKeys.length}
                    </strong>{" "}
                    รายการ
                  </span>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        const visibleKeys = filteredProfiles.map(
                          (p) => `${p.brand}|${p.code}`
                        );
                        setSelectedProfileKeys((prev) =>
                          Array.from(new Set([...prev, ...visibleKeys]))
                        );
                      }}
                      className="text-blue-700 hover:underline font-semibold cursor-pointer"
                    >
                      เลือกทั้งหมดที่แสดง
                    </button>
                    {selectedProfileKeys.length > 0 && (
                      <button
                        type="button"
                        onClick={() => setSelectedProfileKeys([])}
                        className="text-rose-600 hover:underline font-semibold cursor-pointer"
                      >
                        ล้างที่เลือก
                      </button>
                    )}
                  </div>
                </div>
              )}
            </div>
            <div className="overflow-y-auto divide-y divide-slate-100 flex-1">
              {filteredProfiles.map((p) => {
                const pKey = `${p.brand}|${p.code}`;
                const isChecked = selectedProfileKeys.includes(pKey);
                const profImg = resolveWebProfileImage(p.code, p.brand);
                return (
                  <div
                    key={pKey}
                    onClick={() => {
                      if (profilePickerRowIdx === -1) {
                        setSelectedProfileKeys((prev) =>
                          prev.includes(pKey)
                            ? prev.filter((k) => k !== pKey)
                            : [...prev, pKey]
                        );
                      } else {
                        const target = profilePickerRowIdx;
                        updateActive((cur) => ({
                          ...cur,
                          cuts: cur.cuts.map((c, i) =>
                            i === target
                              ? {
                                  ...c,
                                  code: p.code,
                                  name: p.name,
                                  stockMm: p.stockMm,
                                }
                              : c
                          ),
                        }));
                        setProfilePickerRowIdx(null);
                      }
                    }}
                    className={`w-full text-left px-4 py-2.5 flex items-center justify-between gap-3 cursor-pointer transition-colors ${
                      isChecked ? "bg-blue-50/90" : "hover:bg-blue-50/60"
                    }`}
                  >
                    <div className="flex items-center gap-3 min-w-0">
                      {profilePickerRowIdx === -1 && (
                        <input
                          type="checkbox"
                          checked={isChecked}
                          onChange={() => {}}
                          className="w-4 h-4 accent-[#0F2557] shrink-0 pointer-events-none"
                        />
                      )}
                      <div
                        onClick={(e) => {
                          if (profImg) {
                            e.stopPropagation();
                            setZoomLightbox({
                              src: profImg,
                              title: `${p.code} — ${p.name}`,
                              subtitle: `${p.brand} · ยาวมาตรฐาน ${p.stockMm} มม.`,
                              kind: "profile",
                            });
                          }
                        }}
                        className="w-11 h-9 rounded-lg border border-slate-200 bg-white flex items-center justify-center p-1 shrink-0 overflow-hidden"
                      >
                        <StudioThumbImg
                          src={profImg}
                          alt={p.code}
                          fallbackKind="profile"
                        />
                      </div>
                      <div className="min-w-0">
                        <div className="flex items-center gap-2">
                          <span className="text-[11px] font-bold px-1.5 py-0.5 rounded bg-slate-100 text-[#0F2557]">
                            {p.brand}
                          </span>
                          <span className="font-mono text-xs font-bold text-slate-900">
                            {p.code}
                          </span>
                        </div>
                        <p className="text-xs text-slate-600 truncate mt-0.5">
                          {p.name}
                        </p>
                      </div>
                    </div>
                    <div className="flex items-center gap-2 shrink-0">
                      <span className="text-[11px] font-mono text-slate-500">
                        {p.stockMm} มม.
                      </span>
                      {profilePickerRowIdx === -1 && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            updateActive((cur) => ({
                              ...cur,
                              cuts: [
                                ...cur.cuts,
                                {
                                  section: "กรอบบาน",
                                  code: p.code,
                                  name: p.name,
                                  stockMm: p.stockMm,
                                  qty: 2,
                                  qtyText: "2 ชิ้น",
                                  angle: "90° / 90°",
                                  formula: "H - 50",
                                },
                              ],
                            }));
                            showToast(`เพิ่มรหัสเส้น "${p.code}" แล้ว`);
                          }}
                          className="px-2 py-1 rounded-md border border-blue-200 bg-white text-[#0F2557] text-[11px] font-semibold hover:bg-blue-100 cursor-pointer"
                        >
                          + เพิ่ม
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
              {filteredProfiles.length === 0 && (
                <p className="p-8 text-center text-sm text-slate-400">
                  ไม่พบรหัสหน้าตัดที่ค้นหา
                </p>
              )}
            </div>
            {profilePickerRowIdx === -1 && (
              <div className="p-3 border-t border-slate-200 bg-slate-50 flex items-center justify-between gap-3 rounded-b-2xl">
                <span className="text-xs text-slate-600">
                  เลือกไว้{" "}
                  <strong className="text-[#0F2557]">
                    {selectedProfileKeys.length}
                  </strong>{" "}
                  รหัสเส้น
                </span>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      setSelectedProfileKeys([]);
                      setProfilePickerRowIdx(null);
                    }}
                    className="px-3 py-1.5 rounded-lg border border-slate-300 bg-white text-xs font-semibold text-slate-700 hover:bg-slate-100 cursor-pointer"
                  >
                    ปิด
                  </button>
                  <button
                    type="button"
                    data-testid="btn-batch-add-profiles"
                    disabled={selectedProfileKeys.length === 0}
                    onClick={() => {
                      const pickedMap = new Map(
                        catalog.profiles.map((p) => [`${p.brand}|${p.code}`, p])
                      );
                      const newRows: CutSpec[] = [];
                      for (const k of selectedProfileKeys) {
                        const hit = pickedMap.get(k);
                        if (hit) {
                          newRows.push({
                            section: "กรอบบาน",
                            code: hit.code,
                            name: hit.name,
                            stockMm: hit.stockMm,
                            qty: 2,
                            qtyText: "2 ชิ้น",
                            angle: "90° / 90°",
                            formula: "H - 50",
                          });
                        }
                      }
                      if (newRows.length > 0) {
                        updateActive((cur) => ({
                          ...cur,
                          cuts: [...cur.cuts, ...newRows],
                        }));
                        showToast(
                          `เพิ่มรหัสเส้นที่เลือก ${newRows.length} รายการเข้าตารางแล้ว`
                        );
                      }
                      setSelectedProfileKeys([]);
                      setProfilePickerRowIdx(null);
                    }}
                    className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] disabled:opacity-45 cursor-pointer"
                  >
                    <Check className="w-3.5 h-3.5" />
                    <span>
                      เพิ่มรหัสเส้นที่เลือก ({selectedProfileKeys.length} รายการ)
                    </span>
                  </button>
                </div>
              </div>
            )}
          </div>
        </div>
      )}

      {/* Hardware Picker Modal (with Hardware Photos + Multi-Select Checkboxes) */}
      {showHwPicker && (
        <div className="fixed inset-0 z-50 bg-black/45 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl border border-slate-200 shadow-xl w-full max-w-2xl max-h-[85vh] flex flex-col">
            <div className="p-4 border-b border-slate-200 flex items-center justify-between">
              <div>
                <h3 className="text-sm font-bold text-slate-900">
                  เลือกอุปกรณ์จากคลัง ({catalog.hardware.length} รายการ · พร้อมรูปภาพ)
                </h3>
                <p className="text-xs text-slate-500">
                  ติ๊กเลือกหลายอุปกรณ์พร้อมกันแล้วกดเพิ่มทีเดียว หรือกด + เพิ่มทีละชิ้น (ชุดท้องตลาด · ALUMET · VVP · RP)
                </p>
              </div>
              <button
                type="button"
                onClick={() => {
                  setSelectedHwKeys([]);
                  setShowHwPicker(false);
                }}
                className="p-1.5 text-slate-400 hover:text-slate-700 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="p-3 border-b border-slate-100 space-y-2">
              <div className="flex flex-wrap gap-2">
                <input
                  type="text"
                  autoFocus
                  value={hwSearch}
                  onChange={(e) => setHwSearch(e.target.value)}
                  placeholder="ค้นหา เช่น ล้อ, มือจับ, บานพับ, มัลติพอยท์, VVP..."
                  className="flex-1 min-w-[180px] rounded-lg border border-slate-300 px-3 py-1.5 text-sm focus:border-[#0F2557] focus:outline-none"
                />
                <select
                  value={hwBrandFilter}
                  onChange={(e) => {
                    setHwBrandFilter(e.target.value);
                    setHwSubCatFilter("ALL");
                  }}
                  className="rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-xs font-semibold"
                >
                  {allHwBrands.map((b) => (
                    <option key={b} value={b}>
                      {b === "ALL" ? "ทุกแบรนด์" : b}
                    </option>
                  ))}
                </select>
                <select
                  value={hwSubCatFilter}
                  onChange={(e) => setHwSubCatFilter(e.target.value)}
                  className="rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-xs font-semibold"
                >
                  {allHwSubCats.map((sc) => (
                    <option key={sc} value={sc}>
                      {sc === "ALL" ? "ทุกหมวดอุปกรณ์" : sc}
                    </option>
                  ))}
                </select>
              </div>
              {filteredHardware.length > 0 && (
                <div className="flex items-center justify-between text-xs text-slate-500">
                  <span>
                    พบ {filteredHardware.length} รายการ · เลือกไว้{" "}
                    <strong className="text-[#0F2557]">
                      {selectedHwKeys.length}
                    </strong>{" "}
                    รายการ
                  </span>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        const visibleKeys = filteredHardware.map(
                          (h) => `${h.code}|${h.name}`
                        );
                        setSelectedHwKeys((prev) =>
                          Array.from(new Set([...prev, ...visibleKeys]))
                        );
                      }}
                      className="text-blue-700 hover:underline font-semibold cursor-pointer"
                    >
                      เลือกทั้งหมดที่แสดง
                    </button>
                    {selectedHwKeys.length > 0 && (
                      <button
                        type="button"
                        onClick={() => setSelectedHwKeys([])}
                        className="text-rose-600 hover:underline font-semibold cursor-pointer"
                      >
                        ล้างที่เลือก
                      </button>
                    )}
                  </div>
                </div>
              )}
            </div>
            <div className="overflow-y-auto divide-y divide-slate-100 flex-1">
              {filteredHardware.map((h, i) => {
                const hwKey = `${h.code}|${h.name}`;
                const isChecked = selectedHwKeys.includes(hwKey);
                const hwImg = resolveWebHardwareImage(h.code, h.name);
                return (
                  <div
                    key={`${hwKey}-${i}`}
                    data-testid={`hw-picker-row-${i}`}
                    onClick={() => {
                      setSelectedHwKeys((prev) =>
                        prev.includes(hwKey)
                          ? prev.filter((k) => k !== hwKey)
                          : [...prev, hwKey]
                      );
                    }}
                    className={`w-full text-left px-4 py-2.5 flex items-center justify-between gap-3 cursor-pointer transition-colors ${
                      isChecked ? "bg-blue-50/90" : "hover:bg-blue-50/60"
                    }`}
                  >
                    <div className="flex items-center gap-3 min-w-0">
                      <input
                        type="checkbox"
                        checked={isChecked}
                        onChange={() => {}}
                        className="w-4 h-4 accent-[#0F2557] shrink-0 pointer-events-none"
                      />
                      <div
                        onClick={(e) => {
                          if (hwImg) {
                            e.stopPropagation();
                            setZoomLightbox({
                              src: hwImg,
                              title: `${h.code} — ${h.name}`,
                              subtitle: `${h.brand}${
                                h.subCategory ? ` · ${h.subCategory}` : ""
                              } · ฿${h.price.toLocaleString()} / ${h.unit}`,
                              kind: "hw",
                            });
                          }
                        }}
                        title={hwImg ? "คลิกเพื่อขยายดูรูปอุปกรณ์" : undefined}
                        className="w-11 h-11 rounded-lg border border-slate-200 bg-white flex items-center justify-center p-1 shrink-0 overflow-hidden hover:border-blue-400"
                      >
                        <StudioThumbImg
                          src={hwImg}
                          alt={h.code || h.name}
                          fallbackKind="hw"
                        />
                      </div>
                      <div className="min-w-0">
                        <div className="flex flex-wrap items-center gap-1.5">
                          {h.brand && (
                            <span className="text-[11px] font-bold px-1.5 py-0.5 rounded bg-slate-100 text-[#0F2557]">
                              {h.brand}
                            </span>
                          )}
                          {h.subCategory && (
                            <span className="text-[10.5px] font-medium px-1.5 py-0.5 rounded bg-slate-50 text-slate-600 border border-slate-200">
                              {h.subCategory}
                            </span>
                          )}
                          <span className="font-mono text-xs font-bold text-slate-900">
                            {h.code}
                          </span>
                        </div>
                        <p className="text-xs text-slate-700 truncate mt-0.5">
                          {h.name}
                        </p>
                      </div>
                    </div>
                    <div className="flex items-center gap-2 shrink-0">
                      <span className="text-xs font-mono text-emerald-700">
                        ฿{h.price.toLocaleString()} / {h.unit}
                      </span>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          updateActive((cur) => ({
                            ...cur,
                            hardware: [
                              ...cur.hardware,
                              {
                                code: h.code,
                                name: h.name,
                                qtyText: `1 ${h.unit}`,
                              },
                            ],
                          }));
                          showToast(`เพิ่มอุปกรณ์ "${h.name}" แล้ว`);
                        }}
                        className="px-2 py-1 rounded-md border border-blue-200 bg-white text-[#0F2557] text-[11px] font-semibold hover:bg-blue-100 cursor-pointer"
                      >
                        + เพิ่ม
                      </button>
                    </div>
                  </div>
                );
              })}
              {filteredHardware.length === 0 && (
                <p className="p-8 text-center text-sm text-slate-400">
                  ไม่พบอุปกรณ์ที่ค้นหา
                </p>
              )}
            </div>
            <div className="p-3 border-t border-slate-200 bg-slate-50 flex items-center justify-between gap-3 rounded-b-2xl">
              <span className="text-xs text-slate-600">
                เลือกไว้{" "}
                <strong className="text-[#0F2557]">
                  {selectedHwKeys.length}
                </strong>{" "}
                รายการอุปกรณ์
              </span>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={() => {
                    setSelectedHwKeys([]);
                    setShowHwPicker(false);
                  }}
                  className="px-3 py-1.5 rounded-lg border border-slate-300 bg-white text-xs font-semibold text-slate-700 hover:bg-slate-100 cursor-pointer"
                >
                  ปิด
                </button>
                <button
                  type="button"
                  data-testid="btn-batch-add-hw"
                  disabled={selectedHwKeys.length === 0}
                  onClick={() => {
                    const hwMap = new Map(
                      catalog.hardware.map((h) => [`${h.code}|${h.name}`, h])
                    );
                    const batch: HardwareSpec[] = [];
                    for (const k of selectedHwKeys) {
                      const hit = hwMap.get(k);
                      if (hit) {
                        batch.push({
                          code: hit.code,
                          name: hit.name,
                          qtyText: `1 ${hit.unit}`,
                        });
                      }
                    }
                    if (batch.length > 0) {
                      updateActive((cur) => ({
                        ...cur,
                        hardware: [...cur.hardware, ...batch],
                      }));
                      showToast(
                        `เพิ่มอุปกรณ์ที่เลือก ${batch.length} รายการเข้าตารางแล้ว`
                      );
                    }
                    setSelectedHwKeys([]);
                    setShowHwPicker(false);
                  }}
                  className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] disabled:opacity-45 cursor-pointer"
                >
                  <Check className="w-3.5 h-3.5" />
                  <span>
                    เพิ่มอุปกรณ์ที่เลือก ({selectedHwKeys.length} รายการ)
                  </span>
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Bulk Copy Cuts / Hardware from Any Other Pattern Modal */}
      {copyFromPatternOpen && (
        <div className="fixed inset-0 z-50 bg-black/45 flex items-center justify-center p-4">
          <div
            data-testid="copy-from-pattern-modal"
            className="bg-white rounded-2xl border border-slate-200 shadow-xl w-full max-w-3xl max-h-[86vh] flex flex-col"
          >
            <div className="p-4 border-b border-slate-200 flex items-center justify-between gap-3">
              <div>
                <h3 className="text-base font-bold text-slate-900">
                  คัดลอกเส้นอลูมิเนียม / อุปกรณ์จากรูปแบบอื่น (ไม่ต้องเลือกทีละอัน)
                </h3>
                <p className="text-xs text-slate-500 mt-0.5">
                  เลือกรูปแบบต้นแบบจากคลัง {copySourceTemplates.length} แบบ ระบบจะดึงรายการเส้นหรืออุปกรณ์ทั้งชุดมาวางให้ทันที
                </p>
              </div>
              <button
                type="button"
                onClick={() => setCopyFromPatternOpen(false)}
                className="p-1.5 text-slate-400 hover:text-slate-700 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="p-3.5 border-b border-slate-100 space-y-3 bg-slate-50/70">
              {/* Scope + Replace/Append Toggles */}
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="inline-flex rounded-lg border border-slate-200 bg-white p-0.5 gap-0.5">
                  {(
                    [
                      ["cuts", "เฉพาะเส้นอลูมิเนียม"],
                      ["hardware", "เฉพาะอุปกรณ์ประกอบ"],
                      ["both", "ทั้งเส้น + อุปกรณ์"],
                    ] as const
                  ).map(([sc, label]) => (
                    <button
                      key={sc}
                      type="button"
                      onClick={() => setCopyPatternScope(sc)}
                      className={`px-3 py-1.5 rounded-md text-xs font-semibold transition-colors cursor-pointer ${
                        copyPatternScope === sc
                          ? "bg-[#0F2557] text-white"
                          : "text-slate-600 hover:bg-slate-100"
                      }`}
                    >
                      {label}
                    </button>
                  ))}
                </div>

                <div className="inline-flex rounded-lg border border-slate-200 bg-white p-0.5 gap-0.5">
                  <button
                    type="button"
                    onClick={() => setCopyPatternReplace(true)}
                    className={`px-3 py-1.5 rounded-md text-xs font-semibold transition-colors cursor-pointer ${
                      copyPatternReplace
                        ? "bg-indigo-600 text-white"
                        : "text-slate-600 hover:bg-slate-100"
                    }`}
                  >
                    แทนที่รายการเดิม
                  </button>
                  <button
                    type="button"
                    onClick={() => setCopyPatternReplace(false)}
                    className={`px-3 py-1.5 rounded-md text-xs font-semibold transition-colors cursor-pointer ${
                      !copyPatternReplace
                        ? "bg-emerald-600 text-white"
                        : "text-slate-600 hover:bg-slate-100"
                    }`}
                  >
                    เพิ่มต่อท้ายรายการเดิม
                  </button>
                </div>
              </div>

              {/* Search & Brand Filter */}
              <div className="flex flex-wrap gap-2">
                <input
                  type="text"
                  autoFocus
                  value={copyPatternSearch}
                  onChange={(e) => setCopyPatternSearch(e.target.value)}
                  placeholder="ค้นหาชื่อรุ่น เช่น บานเลื่อน 2 บาน, บานเปิดคู่, บานกระทุ้ง, ICONIQ, Smart X, ALUFRAME..."
                  className="flex-1 min-w-[220px] rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-sm focus:border-[#0F2557] focus:outline-none"
                />
                <select
                  value={copyPatternBrand}
                  onChange={(e) => setCopyPatternBrand(e.target.value)}
                  className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold"
                >
                  {copyPatternBrandOptions.map((b) => (
                    <option key={b} value={b}>
                      {b === "ALL" ? "ทุกแบรนด์" : b}
                    </option>
                  ))}
                </select>
              </div>
              <div className="text-[11.5px] text-slate-500">
                พบ <strong className="text-slate-800">{filteredCopyTemplates.length}</strong> รูปแบบที่พร้อมคัดลอก — คลิกปุ่ม &ldquo;คัดลอกชุดนี้&rdquo; เพื่อวางทันที
              </div>
            </div>

            <div className="overflow-y-auto divide-y divide-slate-100 flex-1">
              {filteredCopyTemplates.map((tpl, idx) => (
                <div
                  key={tpl.key}
                  data-testid={`copy-template-row-${idx}`}
                  className="px-4 py-3 hover:bg-blue-50/50 flex items-center justify-between gap-3"
                >
                  <div className="flex items-center gap-3 min-w-0">
                    <div className="w-14 h-11 rounded-lg border border-slate-200 bg-white flex items-center justify-center p-1 shrink-0 overflow-hidden">
                      <StudioThumbImg
                        src={tpl.imageUrl}
                        alt={tpl.title}
                        fallbackKind="pattern"
                      />
                    </div>
                    <div className="min-w-0">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <span className="text-[11px] font-bold px-1.5 py-0.5 rounded bg-slate-100 text-[#0F2557]">
                          {tpl.priceBrandKey || tpl.brandTitle}
                        </span>
                        {tpl.isCustom && (
                          <span className="text-[10.5px] font-bold px-1.5 py-0.5 rounded bg-purple-50 text-purple-800 border border-purple-200">
                            สูตรสร้างใหม่
                          </span>
                        )}
                        {tpl.isEdited && (
                          <span className="text-[10.5px] font-bold px-1.5 py-0.5 rounded bg-amber-50 text-amber-800 border border-amber-200">
                            สูตรที่ร้านแก้ไขไว้
                          </span>
                        )}
                        <p className="text-xs sm:text-sm font-bold text-slate-900 truncate">
                          {tpl.title}
                        </p>
                      </div>
                      <p className="text-xs text-slate-500 truncate mt-0.5">
                        {tpl.brandTitle} · {tpl.systemTitle}
                      </p>
                      <div className="flex items-center gap-2 mt-1 text-[11px]">
                        <span className="px-1.5 py-0.5 rounded bg-blue-50 text-blue-800 font-semibold">
                          เส้นอลูมิเนียม {tpl.cuts.length} รายการ
                        </span>
                        <span className="px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-800 font-semibold">
                          อุปกรณ์ {tpl.hardware.length} รายการ
                        </span>
                      </div>
                    </div>
                  </div>
                  <button
                    type="button"
                    data-testid={`btn-apply-copy-template-${idx}`}
                    onClick={() => applyCopyFromTemplate(tpl)}
                    className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] shrink-0 cursor-pointer"
                  >
                    <Copy className="w-3.5 h-3.5" />
                    <span>คัดลอกชุดนี้</span>
                  </button>
                </div>
              ))}
              {filteredCopyTemplates.length === 0 && (
                <div className="p-10 text-center space-y-2">
                  <p className="text-sm text-slate-500">
                    ไม่พบรูปแบบที่ตรงกับคำค้นหาในแบรนด์นี้
                  </p>
                  {copyPatternBrand !== "ALL" && (
                    <button
                      type="button"
                      onClick={() => setCopyPatternBrand("ALL")}
                      className="text-xs font-semibold text-blue-700 hover:underline cursor-pointer"
                    >
                      แสดงรูปแบบจากทุกแบรนด์ทั้งหมด
                    </button>
                  )}
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      {/* Image Zoom & Custom Image Upload Lightbox */}
      {zoomLightbox && (
        <div
          onClick={() => setZoomLightbox(null)}
          className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4"
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="bg-white rounded-2xl border border-slate-200 shadow-2xl w-full max-w-md p-5 space-y-4"
          >
            <div className="flex items-start justify-between gap-2">
              <div className="min-w-0">
                <h3 className="text-sm font-bold text-slate-900 break-words">
                  {zoomLightbox.title}
                </h3>
                {zoomLightbox.subtitle && (
                  <p className="text-xs text-slate-500 mt-0.5">
                    {zoomLightbox.subtitle}
                  </p>
                )}
              </div>
              <button
                type="button"
                onClick={() => setZoomLightbox(null)}
                className="p-1 text-slate-400 hover:text-slate-700 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="rounded-xl border border-slate-200 bg-white p-4 flex items-center justify-center min-h-[240px] max-h-[360px]">
              <StudioThumbImg
                src={zoomLightbox.src}
                alt={zoomLightbox.title}
                fallbackKind={zoomLightbox.kind}
                className="max-h-[320px] max-w-full object-contain"
              />
            </div>
            {zoomLightbox.rowIdx !== undefined && (
              <div className="flex items-center justify-between gap-2 pt-1">
                <button
                  type="button"
                  onClick={() =>
                    triggerRowImageUpload(
                      zoomLightbox.kind,
                      zoomLightbox.rowIdx!
                    )
                  }
                  className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-blue-200 bg-blue-50 text-[#0F2557] text-xs font-semibold hover:bg-blue-100 cursor-pointer"
                >
                  <Camera className="w-3.5 h-3.5" />
                  <span>อัปโหลดรูปภาพใหม่จากคอม</span>
                </button>
                {zoomLightbox.hasCustomImage && (
                  <button
                    type="button"
                    onClick={() => {
                      const targetIdx = zoomLightbox.rowIdx!;
                      if (zoomLightbox.kind === "hw") {
                        updateActive((cur) => ({
                          ...cur,
                          hardware: cur.hardware.map((item, i) => {
                            if (i !== targetIdx) return item;
                            const next = { ...item };
                            delete next.imageUrl;
                            return next;
                          }),
                        }));
                      } else {
                        updateActive((cur) => ({
                          ...cur,
                          cuts: cur.cuts.map((item, i) => {
                            if (i !== targetIdx) return item;
                            const next = { ...item };
                            delete next.imageUrl;
                            return next;
                          }),
                        }));
                      }
                      setZoomLightbox(null);
                      showToast("คืนค่ารูปภาพมาตรฐานจากคลังแล้ว");
                    }}
                    className="inline-flex items-center gap-1 px-3 py-2 rounded-lg border border-rose-200 bg-rose-50 text-rose-700 text-xs font-semibold hover:bg-rose-100 cursor-pointer"
                  >
                    <RotateCcw className="w-3.5 h-3.5" />
                    <span>คืนค่ารูปมาตรฐาน</span>
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Import JSON Modal */}
      {showImportModal && (
        <div className="fixed inset-0 z-50 bg-black/45 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl border border-slate-200 shadow-xl w-full max-w-xl p-5 space-y-4">
            <div className="flex items-center justify-between">
              <h3 className="text-base font-bold text-slate-900">
                นำเข้าสูตรจากไฟล์หรือข้อความ JSON
              </h3>
              <button
                type="button"
                onClick={() => {
                  setImportError("");
                  setShowImportModal(false);
                }}
                className="p-1 text-slate-400 hover:text-slate-700 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <p className="text-xs text-slate-600 leading-relaxed">
              รองรับไฟล์ JSON ที่ส่งออกจากแอปบนแท็บเล็ต (
              <code className="font-mono">akkaraphon_formulas_backup</code>)
              หรือชุดโปรไฟล์เดี่ยว เพื่อนำมาแก้ไขเพิ่มเติมบนคอมพิวเตอร์
            </p>
            {importError && (
              <div className="rounded-lg bg-red-50 border border-red-200 px-3 py-2 text-xs font-semibold text-red-700">
                {importError}
              </div>
            )}
            <div className="flex items-center gap-2">
              <input
                ref={fileInputRef}
                type="file"
                accept=".json,application/json"
                onChange={handleFileUpload}
                className="hidden"
              />
              <button
                type="button"
                onClick={() => fileInputRef.current?.click()}
                className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg border border-slate-300 bg-slate-50 text-xs font-semibold hover:bg-slate-100 cursor-pointer"
              >
                <Upload className="w-3.5 h-3.5" />
                <span>เลือกไฟล์ .json จากคอม</span>
              </button>
            </div>
            <textarea
              rows={7}
              value={importText}
              onChange={(e) => {
                setImportText(e.target.value);
                if (importError) setImportError("");
              }}
              placeholder='วางข้อความ JSON ที่นี่... เช่น { "type": "akkaraphon_formulas_backup", ... }'
              className="w-full rounded-lg border border-slate-300 p-3 font-mono text-xs focus:border-[#0F2557] focus:outline-none"
            />
            <div className="flex justify-end gap-2">
              <button
                type="button"
                onClick={() => {
                  setImportError("");
                  setShowImportModal(false);
                }}
                className="px-4 py-2 rounded-lg border border-slate-300 text-xs font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
              >
                ยกเลิก
              </button>
              <button
                type="button"
                onClick={() => {
                  setImportError("");
                  try {
                    parseAndImportRawJson(importText);
                  } catch (err) {
                    const msg =
                      err instanceof Error
                        ? err.message
                        : "รูปแบบ JSON ไม่ถูกต้อง";
                    setImportError(msg);
                    showToast(msg);
                  }
                }}
                className="px-4 py-2 rounded-lg bg-[#0F2557] text-white text-xs font-semibold hover:bg-[#17357A] cursor-pointer"
              >
                นำเข้าสูตรทันที
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
