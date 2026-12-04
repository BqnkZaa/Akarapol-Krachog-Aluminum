/**
 * src/lib/erp-sequence.ts
 * Atomic monthly running document number generator matching FlowAccount format:
 * QT2026120001, BL2026120001, TIV2026120001, RC2026120001, CN2026120001,
 * DN2026120001, PO2026120001, EXP2026120001, WT2026120001, PR2026120001
 */

import prisma from "@/lib/prisma";

export async function nextDocNumber(
  docType: string,
  isoDate?: string
): Promise<string> {
  const cleanType = docType.toUpperCase().replace(/[^A-Z0-9]/g, "");
  let yearMonth: string;
  const match = isoDate ? /^(\d{4})-(\d{2})/.exec(isoDate) : null;
  if (match) {
    yearMonth = `${match[1]}${match[2]}`;
  } else {
    const now = new Date();
    const y = now.getFullYear();
    const m = String(now.getMonth() + 1).padStart(2, "0");
    yearMonth = `${y}${m}`;
  }

  const seqId = `${cleanType}-${yearMonth}`;
  const row = await prisma.erpDocSequence.upsert({
    where: { id: seqId },
    create: {
      id: seqId,
      docType: cleanType,
      yearMonth,
      lastSeq: 1,
    },
    update: {
      lastSeq: { increment: 1 },
    },
  });

  const padded = String(row.lastSeq).padStart(4, "0");
  return `${cleanType}${yearMonth}${padded}`;
}
