import { Prisma } from "@/generated/prisma/client";
import { todayBangkokIso } from "@/lib/bangkok-date";
import { sanitizeToolSignatureDataUrl } from "@/lib/erp-tools";

const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function sanitizeHandoverSignatureDataUrl(raw: unknown): string {
  return sanitizeToolSignatureDataUrl(raw);
}

export function sanitizeHandoverSignerName(raw: unknown): string {
  if (typeof raw !== "string") return "";
  return raw.trim().slice(0, 120);
}

export function sanitizeHandoverSignedDate(
  raw: unknown,
  fallback: string = ""
): string {
  if (typeof raw !== "string") return fallback;
  const trimmed = raw.trim();
  if (!trimmed) return fallback;
  return ISO_DATE_RE.test(trimmed) ? trimmed : fallback;
}

export function todayHandoverSignedDate(): string {
  return todayBangkokIso();
}

/**
 * Strictly non-financial Prisma projection for Technician Mode (`โหมดช่างหน้างาน`,
 * unauthenticated). NEVER selects prices, discounts, VAT, totals, paidAmount,
 * customerTaxId, or internalRemark.
 */
export const PUBLIC_HANDOVER_SELECT = {
  id: true,
  docType: true,
  docNumber: true,
  status: true,
  issueDate: true,
  dueDate: true,
  referenceNo: true,
  customerName: true,
  customerBranch: true,
  customerAddress: true,
  customerPhone: true,
  projectName: true,
  installmentLabel: true,
  showStamp: true,
  notes: true,
  paymentTerms: true,
  customerSignature: true,
  customerSignedName: true,
  customerSignedAt: true,
  delivererSignature: true,
  delivererSignedName: true,
  delivererSignedAt: true,
  updatedAt: true,
  deletedAt: true,
  items: {
    orderBy: { sortOrder: "asc" as const },
    select: {
      id: true,
      sortOrder: true,
      itemCode: true,
      description: true,
      subText: true,
      imageUrl: true,
      quantity: true,
      unit: true,
    },
  },
} satisfies Prisma.ErpDocumentSelect;

export type PublicHandoverRow = Prisma.ErpDocumentGetPayload<{
  select: typeof PUBLIC_HANDOVER_SELECT;
}>;

export function serializePublicHandover(row: PublicHandoverRow) {
  return {
    id: row.id,
    docType: row.docType,
    docNumber: row.docNumber,
    status: row.status,
    issueDate: row.issueDate,
    dueDate: row.dueDate,
    referenceNo: row.referenceNo,
    customerName: row.customerName,
    customerBranch: row.customerBranch,
    customerAddress: row.customerAddress,
    customerPhone: row.customerPhone,
    projectName: row.projectName,
    installmentLabel: row.installmentLabel,
    showStamp: row.showStamp,
    notes: row.notes,
    paymentTerms: row.paymentTerms,
    customerSignature: row.customerSignature,
    customerSignedName: row.customerSignedName,
    customerSignedAt: row.customerSignedAt,
    delivererSignature: row.delivererSignature,
    delivererSignedName: row.delivererSignedName,
    delivererSignedAt: row.delivererSignedAt,
    updatedAt: row.updatedAt.toISOString(),
    deletedAt: row.deletedAt ? row.deletedAt.toISOString() : null,
    items: row.items.map((it) => ({
      id: it.id,
      sortOrder: it.sortOrder,
      itemCode: it.itemCode,
      description: it.description,
      subText: it.subText,
      imageUrl: it.imageUrl,
      quantity: it.quantity,
      unit: it.unit,
    })),
  };
}
