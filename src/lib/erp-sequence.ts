/**
 * src/lib/erp-sequence.ts
 * Atomic monthly running document number generator matching FlowAccount format:
 * QT2026120001, BL2026120001, TIV2026120001, RC2026120001, CN2026120001,
 * DN2026120001, PO2026120001, EXP2026120001, WT2026120001, PR2026120001
 */

import crypto from "node:crypto";
import prisma from "@/lib/prisma";
import { todayBangkokIso } from "@/lib/bangkok-date";

export type SequenceDbClient =
  | typeof prisma
  | Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

async function docNumberExists(
  db: SequenceDbClient,
  cleanType: string,
  candidate: string
): Promise<boolean> {
  if (cleanType === "EXP") {
    const row = await db.erpExpense.findUnique({
      where: { expNumber: candidate },
      select: { id: true },
    });
    return Boolean(row);
  }
  if (cleanType === "WT") {
    const row = await db.erpWhtCertificate.findUnique({
      where: { certNumber: candidate },
      select: { id: true },
    });
    return Boolean(row);
  }
  if (cleanType === "PR") {
    const row = await db.erpPayrollRun.findUnique({
      where: { runCode: candidate },
      select: { id: true },
    });
    return Boolean(row);
  }
  if (cleanType === "STK") {
    const row = await db.erpStockTransaction.findUnique({
      where: { txnNumber: candidate },
      select: { id: true },
    });
    return Boolean(row);
  }
  const row = await db.erpDocument.findUnique({
    where: { docNumber: candidate },
    select: { id: true },
  });
  return Boolean(row);
}

/**
 * Advances ErpDocSequence forward when an offline-synced or manually supplied
 * document number matches `<TYPE><YYYYMM><SEQ>` so subsequent auto-numbered docs
 * never collide with P2002. Uses atomic PostgreSQL GREATEST upsert.
 */
export async function syncDocSequenceForward(
  docType: string,
  docNumber: string,
  db: SequenceDbClient = prisma
): Promise<void> {
  const cleanType = docType.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (!cleanType) return;
  const escaped = cleanType.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const m = new RegExp(`^${escaped}(\\d{6})(\\d{4,})$`).exec(
    docNumber.trim().toUpperCase()
  );
  if (!m) return;

  const yearMonth = m[1];
  const monthNum = Number.parseInt(yearMonth.slice(4, 6), 10);
  if (!Number.isInteger(monthNum) || monthNum < 1 || monthNum > 12) return;

  const seqNum = Number.parseInt(m[2], 10);
  if (!Number.isSafeInteger(seqNum) || seqNum <= 0 || seqNum > 9_999_999) return;

  const seqId = `${cleanType}-${yearMonth}`;
  await db.$executeRaw`
    INSERT INTO "erp_doc_sequences" ("id", "docType", "yearMonth", "lastSeq", "updatedAt")
    VALUES (${seqId}, ${cleanType}, ${yearMonth}, ${seqNum}, NOW())
    ON CONFLICT ("id") DO UPDATE
    SET "lastSeq" = GREATEST("erp_doc_sequences"."lastSeq", EXCLUDED."lastSeq"),
        "updatedAt" = NOW()
  `;
}

export async function nextDocNumber(
  docType: string,
  isoDate?: string,
  db: SequenceDbClient = prisma
): Promise<string> {
  const cleanType = docType.toUpperCase().replace(/[^A-Z0-9]/g, "") || "DOC";
  let yearMonth: string;
  const match = isoDate ? /^(\d{4})-(\d{2})/.exec(isoDate.trim()) : null;
  if (match) {
    yearMonth = `${match[1]}${match[2]}`;
  } else {
    const d = todayBangkokIso();
    yearMonth = `${d.slice(0, 4)}${d.slice(5, 7)}`;
  }

  const seqId = `${cleanType}-${yearMonth}`;
  for (let attempt = 0; attempt < 50; attempt++) {
    const rows = await db.$queryRaw<Array<{ lastSeq: number }>>`
      INSERT INTO "erp_doc_sequences" ("id", "docType", "yearMonth", "lastSeq", "updatedAt")
      VALUES (${seqId}, ${cleanType}, ${yearMonth}, 1, NOW())
      ON CONFLICT ("id") DO UPDATE
      SET "lastSeq" = "erp_doc_sequences"."lastSeq" + 1,
          "updatedAt" = NOW()
      RETURNING "lastSeq"
    `;
    const lastSeq = Number(rows[0]?.lastSeq ?? 1);
    const padded = String(lastSeq).padStart(4, "0");
    const candidate = `${cleanType}${yearMonth}${padded}`;
    const exists = await docNumberExists(db, cleanType, candidate);
    if (!exists) {
      return candidate;
    }
  }

  for (let attempt = 0; attempt < 10; attempt++) {
    const suffix = crypto.randomBytes(3).toString("hex").toUpperCase();
    const fallback = `${cleanType}${yearMonth}${suffix}`;
    const exists = await docNumberExists(db, cleanType, fallback);
    if (!exists) return fallback;
  }

  return `${cleanType}${yearMonth}${Date.now().toString(36).toUpperCase().slice(-6)}`;
}
