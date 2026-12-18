/**
 * src/lib/erp-share-token.ts
 * Cryptographic HMAC-SHA256 share token signing & verification for read-only
 * customer/staff LINE links (`/share/doc/[id]?t=...` and `/share/inventory?t=...`).
 * - Zero database schema migration required.
 * - Prevents enumeration/guessing of document IDs without a valid signed token.
 */

import crypto from "node:crypto";

function getShareSecret(): string {
  const secret =
    process.env.ERP_SHARE_SECRET?.trim() ||
    process.env.DATABASE_URL?.trim() ||
    "akkaraphon-erp-share-fallback-secret-v1";
  return `akkaraphon-line-share::${secret}`;
}

function signPayload(payload: string): string {
  return crypto
    .createHmac("sha256", getShareSecret())
    .update(payload)
    .digest("hex")
    .slice(0, 28);
}

function safeEqualHex(expected: string, actual: string): boolean {
  const cleanActual = String(actual || "").trim().toLowerCase();
  if (cleanActual.length !== expected.length || !/^[0-9a-f]+$/.test(cleanActual)) {
    return false;
  }
  const a = Buffer.from(expected, "hex");
  const b = Buffer.from(cleanActual, "hex");
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

export function createDocShareToken(docId: string): string {
  return signPayload(`erp-doc::${String(docId).trim()}`);
}

export function verifyDocShareToken(docId: string, token: string | null | undefined): boolean {
  const cleanId = String(docId || "").trim();
  if (!cleanId || !token) return false;
  const expected = createDocShareToken(cleanId);
  return safeEqualHex(expected, token);
}

export function createInventoryShareToken(): string {
  return signPayload("erp-inventory::stock-sheet-v1");
}

export function verifyInventoryShareToken(token: string | null | undefined): boolean {
  if (!token) return false;
  const expected = createInventoryShareToken();
  return safeEqualHex(expected, token);
}

export function createToolSlipShareToken(slipNo: string): string {
  return signPayload(`erp-tool-slip::${String(slipNo).trim()}`);
}

export function verifyToolSlipShareToken(
  slipNo: string,
  token: string | null | undefined
): boolean {
  const cleanSlip = String(slipNo || "").trim();
  if (!cleanSlip || !token) return false;
  const expected = createToolSlipShareToken(cleanSlip);
  return safeEqualHex(expected, token);
}

/**
 * Signs a read-only share token for an `ErpSyncProject` (`/share/project/[id]?t=...`).
 * The price-visibility scope (`priced` vs `noprice`) is cryptographically bound into
 * the HMAC payload so a non-price link can NEVER be tampered with to reveal costs.
 */
export function createProjectShareToken(
  projectId: string,
  includePrices = false
): string {
  const scope = includePrices ? "priced" : "noprice";
  return signPayload(`erp-project::${String(projectId).trim()}::${scope}`);
}

export function verifyProjectShareToken(
  projectId: string,
  token: string | null | undefined
): { valid: boolean; includePrices: boolean } {
  const cleanId = String(projectId || "").trim();
  if (!cleanId || !token) {
    return { valid: false, includePrices: false };
  }
  if (safeEqualHex(createProjectShareToken(cleanId, true), token)) {
    return { valid: true, includePrices: true };
  }
  if (safeEqualHex(createProjectShareToken(cleanId, false), token)) {
    return { valid: true, includePrices: false };
  }
  return { valid: false, includePrices: false };
}
