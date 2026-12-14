export const DOC_TYPE_META: Record<
  string,
  {
    code: string;
    th: string;
    en: string;
    accentHex: string;
    badgeClass: string;
  }
> = {
  QT: {
    code: "QT",
    th: "ใบเสนอราคา",
    en: "QUOTATION",
    accentHex: "#1D4ED8",
    badgeClass: "bg-blue-100 text-blue-800 border-blue-200",
  },
  BL: {
    code: "BL",
    th: "ใบวางบิล / ใบแจ้งหนี้",
    en: "BILLING NOTE / INVOICE",
    accentHex: "#0369A1",
    badgeClass: "bg-sky-100 text-sky-800 border-sky-200",
  },
  TIV: {
    code: "TIV",
    th: "ใบกำกับภาษี / ใบส่งของ",
    en: "TAX INVOICE / DELIVERY ORDER",
    accentHex: "#0F766E",
    badgeClass: "bg-teal-100 text-teal-800 border-teal-200",
  },
  RC: {
    code: "RC",
    th: "ใบเสร็จรับเงิน",
    en: "RECEIPT",
    accentHex: "#15803D",
    badgeClass: "bg-emerald-100 text-emerald-800 border-emerald-200",
  },
  CN: {
    code: "CN",
    th: "ใบลดหนี้",
    en: "CREDIT NOTE",
    accentHex: "#B45309",
    badgeClass: "bg-amber-100 text-amber-800 border-amber-200",
  },
  DN: {
    code: "DN",
    th: "ใบเพิ่มหนี้",
    en: "DEBIT NOTE",
    accentHex: "#7C3AED",
    badgeClass: "bg-purple-100 text-purple-800 border-purple-200",
  },
  PO: {
    code: "PO",
    th: "ใบสั่งซื้อ",
    en: "PURCHASE ORDER",
    accentHex: "#334155",
    badgeClass: "bg-slate-200 text-slate-800 border-slate-300",
  },
  HO: {
    code: "HO",
    th: "ใบส่งมอบงาน",
    en: "WORK HANDOVER CERTIFICATE",
    accentHex: "#0E7490",
    badgeClass: "bg-cyan-100 text-cyan-800 border-cyan-200",
  },
  WR: {
    code: "WR",
    th: "ใบรับประกันผลงาน",
    en: "WORKMANSHIP WARRANTY CERTIFICATE",
    accentHex: "#4338CA",
    badgeClass: "bg-indigo-100 text-indigo-800 border-indigo-200",
  },
};

export function isNonFinancialDocType(docType: string | null | undefined): boolean {
  const code = String(docType ?? "").trim().toUpperCase();
  return code === "HO" || code === "WR";
}

export const DEFAULT_HO_LABEL = "ส่งมอบงานครบถ้วนสมบูรณ์ (ผ่านการตรวจรับ)";
export const DEFAULT_HO_TERMS =
  "ผู้ว่าจ้างได้ตรวจสอบงานผลิตและติดตั้งกระจกอลูมิเนียมตามรายการข้างต้นเรียบร้อยแล้ว อยู่ในสภาพสมบูรณ์ ใช้งานได้ปกติทุกจุด (การเปิด-ปิด ล็อก ระบบกันน้ำซิลิโคน และความเรียบร้อยของงาน) และตกลงรับมอบงานไว้เรียบร้อยแล้ว";
export const DEFAULT_HO_NOTES =
  "กรุณาตรวจสอบความเรียบร้อยของกระจก อลูมิเนียม และอุปกรณ์ล็อกทุกบานก่อนลงนามรับมอบงาน";

export const DEFAULT_WR_YEARS = 5;
export const DEFAULT_WR_LABEL = "รับประกันผลงาน 5 ปี";
export const DEFAULT_WR_TERMS =
  "1. รับประกันงานติดตั้ง โครงสร้างอลูมิเนียม และอุปกรณ์ฮาร์ดแวร์มาตรฐาน ตามระยะเวลาที่ระบุในเอกสารฉบับนี้\n" +
  "2. รับประกันการรั่วซึมของรอยต่อซิลิโคนและขอบวงกบจากการติดตั้งปกติ\n" +
  "3. การรับประกันไม่ครอบคลุมความเสียหายจากอุบัติเหตุ การใช้งานผิดวิธี ภัยธรรมชาติ การดัดแปลงแก้ไขโดยบุคคลภายนอก หรือกระจกแตกหลังการส่งมอบงาน\n" +
  "4. หากพบปัญหาจากการใช้งานปกติ บริษัทฯ ยินดีเข้าตรวจสอบและแก้ไขให้โดยไม่คิดค่าใช้จ่ายตามเงื่อนไขการรับประกัน";
export const DEFAULT_WR_NOTES =
  "กรณีต้องการแจ้งเคลมหรือสอบถามบริการหลังการขาย กรุณาแสดงใบรับประกันฉบับนี้หรือแจ้งเลขที่เอกสารพร้อมชื่อโครงการต่อทางบริษัทฯ";

export function addYearsIsoDate(isoDate: string, years: number): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((isoDate || "").trim());
  if (!m) return "";
  const y = Number(m[1]) + years;
  const month = Number(m[2]);
  const day = Number(m[3]);
  const maxDay = new Date(Date.UTC(y, month, 0)).getUTCDate();
  const clampedDay = Math.min(day, maxDay);
  return `${String(y).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(clampedDay).padStart(2, "0")}`;
}

export const DOC_STATUS_META: Record<string, { label: string; badgeClass: string }> = {
  DRAFT: { label: "ร่างเอกสาร", badgeClass: "bg-slate-100 text-slate-700" },
  PENDING: { label: "รออนุมัติ / รอชำระ", badgeClass: "bg-amber-100 text-amber-800" },
  APPROVED: { label: "อนุมัติแล้ว", badgeClass: "bg-blue-100 text-blue-800" },
  PARTIAL: { label: "แบ่งจ่าย / ชำระบางส่วน", badgeClass: "bg-indigo-100 text-indigo-800" },
  COMPLETED: { label: "ดำเนินการแล้ว", badgeClass: "bg-emerald-100 text-emerald-800" },
  CANCELLED: { label: "ยกเลิก", badgeClass: "bg-red-100 text-red-700" },
};

export const EXPENSE_CATEGORIES = [
  "ค่าวัสดุอุปกรณ์ (อลูมิเนียม/กระจก/ฮาร์ดแวร์)",
  "ค่าจ้างช่างรับเหมา / ค่าแรงติดตั้ง",
  "ค่าขนส่ง / ค่าน้ำมัน",
  "เงินเดือนผู้บริหาร / พนักงาน",
  "ค่าเช่า / ค่าน้ำ / ค่าไฟ / สาธารณูปโภค",
  "ค่าใช้จ่ายสำนักงาน / โฆษณา",
  "ค่าซ่อมบำรุงเครื่องมือ",
  "ค่าใช้จ่ายอื่นๆ",
];

export const WHT_FORM_TYPES = [
  { code: "PND3", label: "ภ.ง.ด.3 (บุคคลธรรมดา)" },
  { code: "PND53", label: "ภ.ง.ด.53 (นิติบุคคล / บริษัท)" },
  { code: "PND1A", label: "ภ.ง.ด.1ก (เงินเดือน / ค่าจ้าง 40(1))" },
];

export const WHT_INCOME_TYPES = [
  { code: "40_1_SALARY", label: "1. เงินเดือน ค่าจ้าง เบี้ยเลี้ยง โบนัส ฯลฯ ตามมาตรา 40(1)", defaultRate: 0 },
  { code: "40_2_COMMISSION", label: "2. ค่าธรรมเนียม ค่านายหน้า ฯลฯ ตามมาตรา 40(2)", defaultRate: 3 },
  { code: "40_6_PROFESSION", label: "4. ค่าวิชาชีพอิสระ ตามมาตรา 40(6)", defaultRate: 3 },
  { code: "40_8_SERVICE", label: "6. ค่าจ้างทำของ / ค่าบริการติดตั้ง / รับเหมา", defaultRate: 3 },
  { code: "40_8_RENT", label: "6. ค่าเช่าทรัพย์สิน / ค่าเช่าสถานที่", defaultRate: 5 },
  { code: "40_8_TRANSPORT", label: "6. ค่าขนส่ง", defaultRate: 1 },
  { code: "40_8_OTHER", label: "6. เงินได้อื่นๆ ตามมาตรา 40(8)", defaultRate: 3 },
];
