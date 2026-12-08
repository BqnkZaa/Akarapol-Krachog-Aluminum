/**
 * src/lib/erp-api-helpers.ts
 * Shared API validation, RBAC sanitization, CSV filename safety, and Prisma error mapping helpers.
 */

import { NextResponse } from "next/server";
import { parseFiniteNumber, round2 } from "@/lib/erp-calc";

export class ApiHttpError extends Error {
  constructor(
    public status: number,
    message: string
  ) {
    super(message);
    this.name = "ApiHttpError";
  }
}

export async function parseJsonBody(
  request: Request
): Promise<
  { body: Record<string, unknown>; error?: never } | { body?: never; error: NextResponse }
> {
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return {
        error: NextResponse.json(
          { error: "รูปแบบข้อมูล (JSON) ไม่ถูกต้อง" },
          { status: 400 }
        ),
      };
    }
    return { body: parsed as Record<string, unknown> };
  } catch {
    return {
      error: NextResponse.json(
        { error: "รูปแบบ JSON ไม่ถูกต้อง" },
        { status: 400 }
      ),
    };
  }
}

export async function parseJsonBodyOptional(
  request: Request
): Promise<
  { body: Record<string, unknown>; error?: never } | { body?: never; error: NextResponse }
> {
  try {
    const text = await request.text();
    if (!text.trim()) {
      return { body: {} };
    }
    const parsed: unknown = JSON.parse(text);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return {
        error: NextResponse.json(
          { error: "รูปแบบข้อมูล (JSON) ไม่ถูกต้อง" },
          { status: 400 }
        ),
      };
    }
    return { body: parsed as Record<string, unknown> };
  } catch {
    return {
      error: NextResponse.json(
        { error: "รูปแบบ JSON ไม่ถูกต้อง" },
        { status: 400 }
      ),
    };
  }
}

export function getPrismaErrorCode(err: unknown): string | null {
  if (typeof err === "object" && err !== null && "code" in err) {
    const code = (err as { code?: unknown }).code;
    return typeof code === "string" ? code : null;
  }
  return null;
}

export function mapPrismaErrorResponse(
  err: unknown,
  messages?: {
    p2002?: string;
    p2025?: string;
    p2003?: string;
  }
): NextResponse | null {
  const code = getPrismaErrorCode(err);
  if (code === "P2002") {
    return NextResponse.json(
      { error: messages?.p2002 ?? "ข้อมูลซ้ำกับที่มีอยู่ในระบบแล้ว" },
      { status: 409 }
    );
  }
  if (code === "P2025") {
    return NextResponse.json(
      { error: messages?.p2025 ?? "ไม่พบข้อมูลที่ต้องการแก้ไขหรือลบ" },
      { status: 404 }
    );
  }
  if (code === "P2003") {
    return NextResponse.json(
      { error: messages?.p2003 ?? "ข้อมูลอ้างอิงไม่ถูกต้องหรือไม่พบในระบบ" },
      { status: 400 }
    );
  }
  return null;
}

const STAFF_REDACTED_ITEM_KEYS = [
  "allocatedMaterialCost",
  "laborCost",
  "unitSellingPrice",
  "sellingPrice",
  "suggestedTotalPrice",
  "materialCost",
  "glassCost",
  "hardwareCost",
] as const;

/**
 * Strips per-opening cost and selling price fields from ErpSyncProject.itemsJson for STAFF role
 * while preserving geometry, sizing, specs, and fullItem fields required by field technicians.
 */
export function sanitizeItemsJsonForStaff(itemsJson: string): string {
  try {
    const parsed: unknown = JSON.parse(itemsJson);
    if (!Array.isArray(parsed)) return "[]";
    const sanitized = parsed.map((item) => {
      if (item && typeof item === "object" && !Array.isArray(item)) {
        const record = { ...(item as Record<string, unknown>) };
        for (const key of STAFF_REDACTED_ITEM_KEYS) {
          delete record[key];
        }
        return record;
      }
      return item;
    });
    return JSON.stringify(sanitized);
  } catch {
    return "[]";
  }
}

/**
 * Redacts confidential company profile fields (dealer discounts, signatures, stamp,
 * bank account info, and payroll SSF parameters) when returning company info to STAFF.
 */
export function sanitizeCompanyForRole<
  T extends {
    profileDiscountsJson?: string;
    signatureUrl?: string | null;
    stampUrl?: string | null;
    bankInfo?: string;
    ssoRatePercent?: number;
    ssoMonthlyCap?: number;
  },
>(company: T | null, role: string): T | null {
  if (!company) return null;
  if (role === "OWNER" || role === "OFFICE") return company;
  return {
    ...company,
    profileDiscountsJson: "{}",
    signatureUrl: null,
    stampUrl: null,
    bankInfo: "",
    ssoRatePercent: 0,
    ssoMonthlyCap: 0,
  };
}

export function sanitizeCsvFilenameToken(raw: string, fallback = "export"): string {
  const cleaned = String(raw ?? "").replace(/[^A-Za-z0-9_-]/g, "");
  return cleaned || fallback;
}

export function parseOptionalPositiveInt(val: unknown): number | null {
  const n = parseFiniteNumber(val, Number.NaN);
  if (!Number.isFinite(n) || !Number.isInteger(n) || n < 1) return null;
  return n;
}

export function parseOptionalNonNegativeFloat(val: unknown): number | null {
  const n = parseFiniteNumber(val, Number.NaN);
  if (!Number.isFinite(n) || n < 0) return null;
  return round2(n);
}

export function isNonEmptyInput(val: unknown): boolean {
  if (val === undefined || val === null) return false;
  if (typeof val === "string" && val.trim() === "") return false;
  return true;
}
