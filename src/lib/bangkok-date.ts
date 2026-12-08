/**
 * Shared Asia/Bangkok (UTC+7) date helpers.
 * Produces identical YYYY-MM-DD strings on both UTC Vercel servers and Thai client browsers,
 * preventing yesterday-date shifts during 00:00–06:59 Thailand time and SSR hydration mismatches.
 */

const BANGKOK_ISO_FMT = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Bangkok",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});

export function todayBangkokIso(date: Date = new Date()): string {
  return BANGKOK_ISO_FMT.format(date);
}

export function currentBangkokYearMonth(date: Date = new Date()): {
  year: number;
  month: number;
  ym: string;
} {
  const iso = todayBangkokIso(date);
  const year = Number(iso.slice(0, 4));
  const month = Number(iso.slice(5, 7));
  return { year, month, ym: iso.slice(0, 7) };
}
