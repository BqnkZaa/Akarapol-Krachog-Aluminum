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
};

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
