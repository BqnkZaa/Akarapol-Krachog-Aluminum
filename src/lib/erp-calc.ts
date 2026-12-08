/**
 * src/lib/erp-calc.ts
 * Pure financial, Thai tax (VAT 7%, WHT), installment splitting,
 * bi-weekly payroll/SSF, Thai Baht text, and UTF-8 BOM CSV utilities.
 * Shared as single source of truth for Web ERP + APIs (parity-tested with Flutter erp_calc.dart).
 */

export type VatMode = "EXCLUDE_VAT" | "INCLUDE_VAT" | "NO_VAT";
export type DiscountType = "AMOUNT" | "PERCENT";
export type WageType = "DAILY" | "MONTHLY";

export function round2(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.round((value + Number.EPSILON) * 100) / 100;
}

/**
 * Safely parses a finite number without swallowing `0` (`0 || fallback`)
 * and without coercing `null`, `""`, or booleans to `0`.
 */
export function parseFiniteNumber(val: unknown, fallback: number): number {
  if (val === null || val === undefined || typeof val === "boolean") return fallback;
  if (typeof val === "string" && val.trim() === "") return fallback;
  const n = Number(val);
  return Number.isFinite(n) ? n : fallback;
}

/**
 * Returns the real last calendar day (28, 29, 30, or 31) for a 1-based month.
 */
export function getLastDayOfMonth(year: number, month1Based: number): number {
  return new Date(year, month1Based, 0).getDate();
}

const THAI_NUMS = ["ศูนย์", "หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า"];
const THAI_POS = ["", "สิบ", "ร้อย", "พัน", "หมื่น", "แสน", "ล้าน"];

function readThaiIntegerGroup(numStr: string): string {
  const digits = numStr.replace(/^0+/, "");
  if (!digits) return "";
  if (digits.length > 6) {
    const high = digits.slice(0, digits.length - 6);
    const low = digits.slice(digits.length - 6);
    return `${readThaiIntegerGroup(high)}ล้าน${readThaiIntegerGroup(low)}`;
  }

  let out = "";
  const len = digits.length;
  for (let i = 0; i < len; i++) {
    const d = Number(digits[i]);
    const pos = len - 1 - i;
    if (d === 0) continue;
    if (pos === 0 && d === 1 && len > 1) {
      out += "เอ็ด";
    } else if (pos === 1 && d === 2) {
      out += "ยี่สิบ";
    } else if (pos === 1 && d === 1) {
      out += "สิบ";
    } else {
      out += THAI_NUMS[d] + THAI_POS[pos];
    }
  }
  return out;
}

export function thaiBahtText(amount: number): string {
  if (!Number.isFinite(amount)) return "ศูนย์บาทถ้วน";
  const rounded = round2(amount);
  const isNegative = rounded < 0;
  const absVal = Math.abs(rounded);
  const [intPartStr, decPartStr] = absVal.toFixed(2).split(".");
  const intVal = Number(intPartStr);
  const satangVal = Number(decPartStr);

  if (intVal === 0 && satangVal === 0) return "ศูนย์บาทถ้วน";

  let text = "";
  if (intVal > 0) {
    text += `${readThaiIntegerGroup(intPartStr)}บาท`;
  }
  if (satangVal === 0) {
    text += "ถ้วน";
  } else {
    text += `${readThaiIntegerGroup(String(satangVal))}สตางค์`;
  }
  return isNegative ? `ลบ${text}` : text;
}

export interface CalcDocItemInput {
  quantity: number;
  unitPrice: number;
  discount?: number;
}

export interface CalcDocInput {
  items: CalcDocItemInput[];
  vatMode?: VatMode | string;
  vatRate?: number;
  discountType?: DiscountType | string;
  discountValue?: number;
  whtEnabled?: boolean;
  whtRate?: number;
}

export interface CalcDocResult {
  itemTotals: number[];
  subtotal: number;
  discountAmount: number;
  afterDiscount: number;
  priceBeforeVat: number;
  vatAmount: number;
  grandTotal: number;
  whtAmount: number;
  netPayable: number;
  bahtText: string;
}

export function calculateDocumentTotals(input: CalcDocInput): CalcDocResult {
  const vatMode = (input.vatMode ?? "EXCLUDE_VAT") as VatMode;
  const vatRate = Number.isFinite(input.vatRate) ? Math.max(0, Number(input.vatRate)) : 7;
  const discountType = (input.discountType ?? "AMOUNT") as DiscountType;
  const discountValue = Number.isFinite(input.discountValue) ? Math.max(0, Number(input.discountValue)) : 0;
  const whtEnabled = Boolean(input.whtEnabled);
  const whtRate = Number.isFinite(input.whtRate) ? Math.max(0, Number(input.whtRate)) : 3;

  const itemTotals = input.items.map((item) => {
    const qty = Number.isFinite(item.quantity) ? Math.max(0, item.quantity) : 0;
    const price = Number.isFinite(item.unitPrice) ? Math.max(0, item.unitPrice) : 0;
    const lineDisc = Number.isFinite(item.discount) ? Math.max(0, Number(item.discount)) : 0;
    return round2(Math.max(0, qty * price - lineDisc));
  });

  const subtotal = round2(itemTotals.reduce((acc, v) => acc + v, 0));
  const rawDiscount =
    discountType === "PERCENT"
      ? round2(subtotal * (Math.min(100, discountValue) / 100))
      : round2(Math.min(subtotal, discountValue));
  const discountAmount = round2(Math.max(0, Math.min(subtotal, rawDiscount)));
  const afterDiscount = round2(Math.max(0, subtotal - discountAmount));

  let priceBeforeVat = afterDiscount;
  let vatAmount = 0;
  let grandTotal = afterDiscount;

  if (vatMode === "EXCLUDE_VAT") {
    priceBeforeVat = afterDiscount;
    vatAmount = round2(priceBeforeVat * (vatRate / 100));
    grandTotal = round2(priceBeforeVat + vatAmount);
  } else if (vatMode === "INCLUDE_VAT") {
    grandTotal = afterDiscount;
    priceBeforeVat = vatRate > 0 ? round2(grandTotal / (1 + vatRate / 100)) : grandTotal;
    vatAmount = round2(grandTotal - priceBeforeVat);
  } else {
    priceBeforeVat = afterDiscount;
    vatAmount = 0;
    grandTotal = afterDiscount;
  }

  const whtAmount = whtEnabled ? round2(priceBeforeVat * (whtRate / 100)) : 0;
  const netPayable = round2(Math.max(0, grandTotal - whtAmount));
  const bahtText = thaiBahtText(grandTotal);

  return {
    itemTotals,
    subtotal,
    discountAmount,
    afterDiscount,
    priceBeforeVat,
    vatAmount,
    grandTotal,
    whtAmount,
    netPayable,
    bahtText,
  };
}

export interface InstallmentPlanItem {
  label: string;
  percent: number;
}

export interface ComputedInstallment {
  installmentNo: number;
  installmentTotal: number;
  label: string;
  percent: number;
  baseAmount: number;
}

export function calculateInstallmentSplit(
  totalBaseAmount: number,
  plans: InstallmentPlanItem[]
): ComputedInstallment[] {
  if (plans.length === 0) {
    throw new Error("ต้องกำหนดอย่างน้อย 1 งวด");
  }
  for (const p of plans) {
    const pct = Number(p.percent);
    if (!Number.isFinite(pct) || pct <= 0) {
      throw new Error("เปอร์เซ็นต์ของแต่ละงวดต้องมากกว่า 0%");
    }
  }
  const sumPct = round2(plans.reduce((acc, p) => acc + (Number(p.percent) || 0), 0));
  if (Math.abs(sumPct - 100) > 0.05) {
    throw new Error(`ผลรวมเปอร์เซ็นต์ทุกงวดต้องเท่ากับ 100% (ปัจจุบัน ${sumPct}%)`);
  }
  const totalRounded = round2(totalBaseAmount);
  let allocated = 0;

  return plans.map((p, idx) => {
    const isLast = idx === plans.length - 1;
    const baseAmount = isLast
      ? round2(Math.max(0, totalRounded - allocated))
      : round2(totalRounded * (p.percent / 100));
    allocated = round2(allocated + baseAmount);
    return {
      installmentNo: idx + 1,
      installmentTotal: plans.length,
      label: p.label?.trim() || `งวดที่ ${idx + 1}/${plans.length} (${p.percent}%)`,
      percent: round2(p.percent),
      baseAmount,
    };
  });
}

export interface CalcPayrollItemInput {
  wageType: WageType | string;
  workDays: number;
  wageRate: number;
  otAmount?: number;
  allowanceAmount?: number;
  otherAddAmount?: number;
  advanceDeduct?: number;
  absenceDeduct?: number;
  otherDeduct?: number;
  ssoEnabled: boolean;
  ssoRatePercent?: number;
  ssoCapForRun?: number; // e.g., 375 for half-month or 750 for full month
  ssoManualOverride?: boolean;
  ssoManualAmount?: number;
}

export interface CalcPayrollItemResult {
  basePay: number;
  totalAdditions: number;
  grossPay: number;
  totalDeductions: number;
  ssoEmployee: number;
  ssoEmployer: number;
  netPay: number;
}

export function calculatePayrollItem(input: CalcPayrollItemInput): CalcPayrollItemResult {
  const workDays = Math.max(0, Number(input.workDays) || 0);
  const wageRate = Math.max(0, Number(input.wageRate) || 0);
  const basePay = round2(workDays * wageRate);

  const ot = Math.max(0, Number(input.otAmount) || 0);
  const allowance = Math.max(0, Number(input.allowanceAmount) || 0);
  const otherAdd = Math.max(0, Number(input.otherAddAmount) || 0);
  const totalAdditions = round2(ot + allowance + otherAdd);

  const grossPay = round2(basePay + totalAdditions);

  const advance = Math.max(0, Number(input.advanceDeduct) || 0);
  const absence = Math.max(0, Number(input.absenceDeduct) || 0);
  const otherDeduct = Math.max(0, Number(input.otherDeduct) || 0);
  const totalDeductions = round2(advance + absence + otherDeduct);

  const ssoRate = Number.isFinite(input.ssoRatePercent) ? Math.max(0, Number(input.ssoRatePercent)) : 5;
  const ssoCap = Number.isFinite(input.ssoCapForRun) ? Math.max(0, Number(input.ssoCapForRun)) : 375;

  let ssoEmployee = 0;
  if (input.ssoManualOverride) {
    ssoEmployee = round2(Math.max(0, Number(input.ssoManualAmount) || 0));
  } else if (input.ssoEnabled && basePay > 0) {
    ssoEmployee = round2(Math.min(ssoCap, basePay * (ssoRate / 100)));
  }
  const ssoEmployer = ssoEmployee;

  const netPay = round2(Math.max(0, grossPay - totalDeductions - ssoEmployee));

  return {
    basePay,
    totalAdditions,
    grossPay,
    totalDeductions,
    ssoEmployee,
    ssoEmployer,
    netPay,
  };
}

export interface CalcExpenseInput {
  amount: number;
  vatMode?: VatMode | string;
  vatRate?: number;
  whtRate?: number;
}

export interface CalcExpenseResult {
  amountBeforeVat: number;
  vatAmount: number;
  totalAmount: number;
  whtAmount: number;
  netPaid: number;
}

export function calculateExpenseTotals(input: CalcExpenseInput): CalcExpenseResult {
  const amount = Math.max(0, Number(input.amount) || 0);
  const vatMode = (input.vatMode ?? "NO_VAT") as VatMode;
  const vatRate = Number.isFinite(input.vatRate) ? Math.max(0, Number(input.vatRate)) : 7;
  const whtRate = Number.isFinite(input.whtRate) ? Math.max(0, Number(input.whtRate)) : 0;

  let amountBeforeVat = amount;
  let vatAmount = 0;
  let totalAmount = amount;

  if (vatMode === "EXCLUDE_VAT") {
    amountBeforeVat = round2(amount);
    vatAmount = round2(amountBeforeVat * (vatRate / 100));
    totalAmount = round2(amountBeforeVat + vatAmount);
  } else if (vatMode === "INCLUDE_VAT") {
    totalAmount = round2(amount);
    amountBeforeVat = vatRate > 0 ? round2(totalAmount / (1 + vatRate / 100)) : totalAmount;
    vatAmount = round2(totalAmount - amountBeforeVat);
  } else {
    amountBeforeVat = round2(amount);
    vatAmount = 0;
    totalAmount = round2(amount);
  }

  const whtAmount = whtRate > 0 ? round2(amountBeforeVat * (whtRate / 100)) : 0;
  const netPaid = round2(Math.max(0, totalAmount - whtAmount));

  return { amountBeforeVat, vatAmount, totalAmount, whtAmount, netPaid };
}

export function csvEscape(value: unknown): string {
  if (typeof value === "number") {
    return Number.isFinite(value) ? String(value) : "";
  }
  const raw = value === null || value === undefined ? "" : String(value);
  const trimmedStart = raw.trimStart();
  const isFormulaTrigger =
    /^[=+\-@\t\r]/.test(raw) || /^[=+\-@]/.test(trimmedStart);
  const str = isFormulaTrigger ? `'${raw}` : raw;
  if (/[",\r\n]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

export function buildUtf8BomCsv(headers: string[], rows: unknown[][]): string {
  const lines = [headers.map(csvEscape).join(",")];
  for (const row of rows) {
    lines.push(row.map(csvEscape).join(","));
  }
  return `\uFEFF${lines.join("\r\n")}\r\n`;
}

export function formatThaiDate(isoDate: string): string {
  if (!isoDate) return "-";
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(isoDate);
  if (!match) return isoDate;
  const y = Number(match[1]) + 543;
  const m = Number(match[2]);
  const d = Number(match[3]);
  const months = [
    "",
    "ม.ค.",
    "ก.พ.",
    "มี.ค.",
    "เม.ย.",
    "พ.ค.",
    "มิ.ย.",
    "ก.ค.",
    "ส.ค.",
    "ก.ย.",
    "ต.ค.",
    "พ.ย.",
    "ธ.ค.",
  ];
  return `${d} ${months[m] ?? m} ${y}`;
}

export function formatMoney(amount: number): string {
  return round2(amount).toLocaleString("th-TH", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

/**
 * Formats a 13-digit Thai Tax ID / National ID into standard Revenue Dept grouping:
 * 0135565024403 -> "0-1355-65024-40-3"
 */
export function formatThaiTaxId(raw: string): string {
  const digits = String(raw || "").replace(/\D/g, "");
  if (digits.length !== 13) return raw || "-";
  return `${digits[0]}-${digits.slice(1, 5)}-${digits.slice(5, 10)}-${digits.slice(10, 12)}-${digits[12]}`;
}

export interface SalesChainDocLike {
  id: string;
  docType: string;
  status: string;
  parentDocId: string | null;
  priceBeforeVat: number;
  vatAmount: number;
  grandTotal: number;
  paidAmount: number;
}

/**
 * Thai Accounting Revenue & VAT Output Deduplication (P0-1):
 * Prevents double/triple counting across the sales chain (QT -> BL -> TIV -> RC).
 * Rules:
 * - Tax Invoice (TIV), Debit Note (+DN), and Credit Note (-CN) are always authoritative tax/revenue documents.
 * - Receipt (RC) is included ONLY when it was NOT converted from a TIV (standalone cash/service receipt or RC from BL/QT).
 * - Billing Note (BL) is never double-counted with TIV/RC for VAT/revenue; for open receivables,
 *   a BL is included ONLY if no active child TIV or RC references it.
 */
export function deduplicateSalesRevenueDocs<T extends SalesChainDocLike>(
  docs: T[]
): T[] {
  const active = docs.filter((d) => d.status !== "CANCELLED");
  const tivIds = new Set(active.filter((d) => d.docType === "TIV").map((d) => d.id));

  return active.filter((d) => {
    if (d.docType === "TIV" || d.docType === "CN" || d.docType === "DN") return true;
    if (d.docType === "RC") {
      return !d.parentDocId || !tivIds.has(d.parentDocId);
    }
    return false;
  });
}

export function calculateOpenReceivables<T extends SalesChainDocLike>(docs: T[]): number {
  const active = docs.filter((d) => d.status !== "CANCELLED");
  const blIdsSuperseded = new Set(
    active
      .filter((d) => (d.docType === "TIV" || d.docType === "RC") && d.parentDocId)
      .map((d) => d.parentDocId as string)
  );

  let total = 0;
  for (const d of active) {
    if (d.status === "COMPLETED" || d.status === "PAID") continue;
    if (d.docType === "TIV") {
      total = round2(total + Math.max(0, d.grandTotal - d.paidAmount));
    } else if (d.docType === "BL" && !blIdsSuperseded.has(d.id)) {
      total = round2(total + Math.max(0, d.grandTotal - d.paidAmount));
    }
  }
  return total;
}

export type ProfitBaseMode = "materialOnly" | "materialPlusLabor";

export function parseProfitBaseMode(raw: unknown): ProfitBaseMode {
  return raw === "materialPlusLabor" ? "materialPlusLabor" : "materialOnly";
}

export function computeProjectSellingSubtotal(params: {
  baseCost: number;
  laborCost: number;
  profitPercent: number;
  profitBaseMode: ProfitBaseMode;
}): number {
  const baseCost = Math.max(0, Number.isFinite(params.baseCost) ? params.baseCost : 0);
  const laborCost = Math.max(0, Number.isFinite(params.laborCost) ? params.laborCost : 0);
  const profitPercent = Math.max(
    0,
    Number.isFinite(params.profitPercent) ? params.profitPercent : 0
  );
  const raw =
    params.profitBaseMode === "materialPlusLabor"
      ? (baseCost + laborCost) * (1 + profitPercent / 100)
      : baseCost * (1 + profitPercent / 100) + laborCost;
  return round2(Math.max(0, raw));
}

export const DEFAULT_PROFILE_DISCOUNTS: Record<string, number> = {};

export const KNOWN_PROFILE_DISCOUNT_BRANDS = [
  "ALUMET",
  "ORM",
  "MARKET",
  "ALUFRAME",
  "SCHIMMER",
  "SMART_PLUS",
  "FUJI",
  "UAI",
] as const;

/**
 * Validates and sanitizes a brand -> discount% map (object or JSON string).
 * Uppercases brand keys and clamps each numeric discount cleanly into [0, 90].
 * Returns null if the input is not a valid object or valid JSON object.
 */
export function sanitizeProfileDiscounts(raw: unknown): Record<string, number> | null {
  let obj: unknown = raw;
  if (typeof raw === "string") {
    const trimmed = raw.trim();
    if (!trimmed) return {};
    try {
      obj = JSON.parse(trimmed);
    } catch {
      return null;
    }
  }
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) {
    return null;
  }
  const out: Record<string, number> = {};
  for (const [key, val] of Object.entries(obj as Record<string, unknown>)) {
    const brand = key.trim().toUpperCase();
    if (!/^[A-Z0-9_-]{1,40}$/.test(brand)) continue;
    const num = parseFiniteNumber(val, Number.NaN);
    if (!Number.isFinite(num)) continue;
    out[brand] = round2(Math.min(90, Math.max(0, num)));
  }
  return out;
}

export function parseProfileDiscountsJson(raw: unknown): Record<string, number> {
  const sanitized = sanitizeProfileDiscounts(raw);
  return sanitized ?? { ...DEFAULT_PROFILE_DISCOUNTS };
}
