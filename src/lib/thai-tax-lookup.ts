import postalCodesData from "./thai-postal-codes.json";

export interface ThaiTaxCompanyProfile {
  taxId: string;
  entityType: "CORPORATE" | "INDIVIDUAL";
  companyName: string;
  companyNameEn: string;
  juristicType: string;
  status: string;
  branchName: string;
  streetAddress: string;
  postalCode: string;
  fullAddress: string;
  contactName: string;
  phone: string;
  email: string;
  source: "DBD" | "SAVED_CONTACT";
}

const postalMap = postalCodesData as {
  sub: Record<string, string>;
  dist: Record<string, string>;
};

export function sanitizeThaiTaxId(raw: string | null | undefined): string {
  return String(raw ?? "").replace(/\D+/g, "");
}

export function isValid13DigitTaxId(raw: string | null | undefined): boolean {
  return /^\d{13}$/.test(sanitizeThaiTaxId(raw));
}

function cleanSpaces(v: unknown): string {
  if (typeof v !== "string") return "";
  return v.replace(/\s+/g, " ").trim();
}

export function resolveThaiPostalCode(
  subdistrictCodeRaw?: string | null,
  districtCodeRaw?: string | null
): string {
  const subRaw = String(subdistrictCodeRaw ?? "").replace(/\D+/g, "");
  if (subRaw.length >= 6) {
    const sub6 = subRaw.slice(0, 6);
    if (postalMap.sub[sub6]) return postalMap.sub[sub6];
  }
  const distRaw = String(districtCodeRaw ?? "").replace(/\D+/g, "");
  if (distRaw.length >= 4) {
    const dist4 = distRaw.slice(0, 4);
    if (postalMap.dist[dist4]) return postalMap.dist[dist4];
  }
  return "";
}

export function parseDbdJuristicPayload(
  cleanTaxId: string,
  payload: unknown
): ThaiTaxCompanyProfile | null {
  if (!payload || typeof payload !== "object") return null;
  const root = payload as Record<string, unknown>;
  const dataArr = Array.isArray(root.data) ? root.data : [];
  if (dataArr.length === 0) return null;

  const first = dataArr[0];
  if (!first || typeof first !== "object") return null;
  const org = (first as Record<string, unknown>)[
    "cd:OrganizationJuristicPerson"
  ];
  if (!org || typeof org !== "object") return null;

  const o = org as Record<string, unknown>;
  const companyName = cleanSpaces(o["cd:OrganizationJuristicNameTH"]);
  if (!companyName) return null;

  const companyNameEn = cleanSpaces(o["cd:OrganizationJuristicNameEN"]);
  const juristicType = cleanSpaces(o["cd:OrganizationJuristicType"]);
  const status = cleanSpaces(o["cd:OrganizationJuristicStatus"]);
  const branchName =
    cleanSpaces(o["cd:OrganizationJuristicBranchName"]) || "สำนักงานใหญ่";

  const addrWrap = o["cd:OrganizationJuristicAddress"];
  const addrObj =
    addrWrap && typeof addrWrap === "object"
      ? ((addrWrap as Record<string, unknown>)["cr:AddressType"] as
          | Record<string, unknown>
          | undefined)
      : undefined;

  let baseAddr = cleanSpaces(addrObj?.["cd:Address"]);
  const addressNo = cleanSpaces(addrObj?.["cd:AddressNo"]);
  const building = cleanSpaces(addrObj?.["cd:Building"]);
  const roomNo = cleanSpaces(addrObj?.["cd:RoomNo"]);
  const floor = cleanSpaces(addrObj?.["cd:Floor"]);
  const village = cleanSpaces(addrObj?.["cd:Village"]);
  const moo = cleanSpaces(addrObj?.["cd:Moo"]);
  const trok = cleanSpaces(addrObj?.["cd:Trok"]);
  const soi = cleanSpaces(addrObj?.["cd:Soi"]);
  const yaek = cleanSpaces(addrObj?.["cd:Yaek"]);
  const road = cleanSpaces(addrObj?.["cd:Road"]);

  if (!baseAddr) {
    const parts: string[] = [];
    if (addressNo) parts.push(addressNo);
    if (building) parts.push(building.startsWith("อาคาร") ? building : `อาคาร${building}`);
    if (roomNo) parts.push(roomNo.startsWith("ห้อง") ? roomNo : `ห้อง ${roomNo}`);
    if (floor) parts.push(floor.startsWith("ชั้น") ? floor : `ชั้น ${floor}`);
    if (village) parts.push(village.startsWith("หมู่บ้าน") ? village : `หมู่บ้าน${village}`);
    if (moo) parts.push(moo.startsWith("หมู่") ? moo : `หมู่ที่ ${moo}`);
    if (trok) parts.push(trok.startsWith("ตรอก") ? trok : `ตรอก${trok}`);
    if (soi) parts.push(soi.startsWith("ซอย") ? soi : `ซอย${soi}`);
    if (yaek) parts.push(yaek.startsWith("แยก") ? yaek : `แยก ${yaek}`);
    if (road) parts.push(road.startsWith("ถนน") ? road : `ถนน${road}`);
    baseAddr = parts.join(" ");
  } else {
    // Normalize spacing inside cd:Address such as "ซอย รุ่งเรือง" -> "ซอยรุ่งเรือง"
    baseAddr = baseAddr.replace(/ซอย\s+/g, "ซอย").replace(/ถนน\s+/g, "ถนน");
  }

  const subObj = addrObj?.["cd:CitySubDivision"] as
    | Record<string, unknown>
    | undefined;
  const cityObj = addrObj?.["cd:City"] as Record<string, unknown> | undefined;
  const provObj = addrObj?.["cd:CountrySubDivision"] as
    | Record<string, unknown>
    | undefined;

  const subCode = cleanSpaces(subObj?.["cr:CitySubDivisionCode"]);
  const subText = cleanSpaces(subObj?.["cr:CitySubDivisionTextTH"]);
  const cityCode = cleanSpaces(cityObj?.["cr:CityCode"]);
  const cityText = cleanSpaces(cityObj?.["cr:CityTextTH"]);
  const provCode = cleanSpaces(provObj?.["cr:CountrySubDivisionCode"]);
  const provText = cleanSpaces(provObj?.["cr:CountrySubDivisionTextTH"]);

  const isBangkok =
    provCode === "TH-10" || provText.includes("กรุงเทพ");

  const adminParts: string[] = [];
  if (subText) {
    if (isBangkok) {
      adminParts.push(
        subText.startsWith("แขวง") ? subText : `แขวง${subText}`
      );
    } else {
      adminParts.push(
        subText.startsWith("ตำบล") || subText.startsWith("ต.")
          ? subText
          : `ตำบล${subText}`
      );
    }
  }
  if (cityText) {
    if (isBangkok) {
      adminParts.push(
        cityText.startsWith("เขต") ? cityText : `เขต${cityText}`
      );
    } else {
      adminParts.push(
        cityText.startsWith("อำเภอ") || cityText.startsWith("อ.")
          ? cityText
          : `อำเภอ${cityText}`
      );
    }
  }
  if (provText) {
    if (isBangkok) {
      adminParts.push("กรุงเทพมหานคร");
    } else {
      adminParts.push(
        provText.startsWith("จังหวัด") || provText.startsWith("จ.")
          ? provText
          : `จังหวัด${provText}`
      );
    }
  }

  const streetAddress = [baseAddr, ...adminParts]
    .filter(Boolean)
    .join(" ")
    .replace(/\s+/g, " ")
    .trim();

  const postalCode = resolveThaiPostalCode(subCode, cityCode);
  const fullAddress = [streetAddress, postalCode]
    .filter(Boolean)
    .join(" ")
    .trim();

  return {
    taxId: cleanSpaces(o["cd:OrganizationJuristicID"]) || cleanTaxId,
    entityType: "CORPORATE",
    companyName,
    companyNameEn,
    juristicType,
    status,
    branchName,
    streetAddress,
    postalCode,
    fullAddress,
    contactName: "",
    phone: "",
    email: "",
    source: "DBD",
  };
}

/**
 * Browser-side resilient lookup:
 * Queries both `/api/erp/tax-lookup` (for saved ErpContact enrichment + server DBD lookup)
 * and direct browser `https://openapi.dbd.go.th/api/v1/juristic_person/{taxId}` (real Thai user IP + CORS)
 * so it succeeds 100% even if `.go.th` Imperva WAF ever throttles US cloud datacenter IPs.
 */
export async function lookupCompanyByTaxIdClient(rawTaxId: string): Promise<{
  ok: boolean;
  profile?: ThaiTaxCompanyProfile;
  error?: string;
}> {
  const clean = sanitizeThaiTaxId(rawTaxId);
  if (!isValid13DigitTaxId(clean)) {
    return {
      ok: false,
      error: "กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลัก",
    };
  }

  const fetchDirectDbd = async (): Promise<ThaiTaxCompanyProfile | null> => {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), 7000);
    try {
      const res = await fetch(
        `https://openapi.dbd.go.th/api/v1/juristic_person/${clean}`,
        { signal: ac.signal }
      );
      if (!res.ok) return null;
      const json = await res.json();
      return parseDbdJuristicPayload(clean, json);
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  };

  const fetchServerApi = async (): Promise<{
    profile: ThaiTaxCompanyProfile | null;
    savedContact: Partial<ThaiTaxCompanyProfile> | null;
  }> => {
    try {
      const res = await fetch(
        `/api/erp/tax-lookup?taxId=${encodeURIComponent(clean)}`
      );
      const data = await res.json().catch(() => ({}));
      return {
        profile: (data?.profile as ThaiTaxCompanyProfile | undefined) ?? null,
        savedContact:
          (data?.savedContact as Partial<ThaiTaxCompanyProfile> | undefined) ??
          null,
      };
    } catch {
      return { profile: null, savedContact: null };
    }
  };

  const [serverRes, directDbd] = await Promise.all([
    fetchServerApi(),
    fetchDirectDbd(),
  ]);

  const base = directDbd ?? serverRes.profile;
  if (!base) {
    return {
      ok: false,
      error:
        "ไม่พบข้อมูลนิติบุคคลจากเลขผู้เสียภาษี 13 หลักนี้ กรุณาตรวจสอบตัวเลขอีกครั้ง",
    };
  }

  const saved = serverRes.savedContact;
  const merged: ThaiTaxCompanyProfile = {
    ...base,
    contactName: base.contactName || saved?.contactName || "",
    phone: base.phone || saved?.phone || "",
    email: base.email || saved?.email || "",
  };

  return { ok: true, profile: merged };
}

const CORPORATE_NAME_RE =
  /(?:บริษัท|บจก\.?|บมจ\.?|ห้างหุ้นส่วน|หจก\.?|หสม\.?|จำกัด|นิติบุคคล|มูลนิธิ|สมาคม|สหกรณ์|co\.,?\s*ltd|company\s+limited|limited\s+partnership)/i;

const INLINE_TAX_IN_ADDR_RE =
  /(?:[\s,·•-]*)(?:เลขประจำตัวผู้เสียภาษี(?:อากร)?|เลขผู้เสียภาษี|เลขภาษี|Tax\s*ID)\s*[:.]?\s*(\d(?:[\d\s-]{11,16})\d)\s*$/i;

export function isLikelyCorporateCustomerName(name: string): boolean {
  return CORPORATE_NAME_RE.test(name.trim());
}

/**
 * Formats customer header lines in clean FlowAccount-style proportions (no "ชื่อลูกค้า:",
 * no "ที่อยู่:", no "ข้อมูลติดต่อ: -" clutter, and auto-extracts legacy inline tax IDs).
 */
export function formatCleanCustomerHeader(input: {
  customerName?: string | null;
  customerBranch?: string | null;
  customerTaxId?: string | null;
  customerAddress?: string | null;
  customerPhone?: string | null;
}): {
  displayNameWithBranch: string;
  cleanAddress: string;
  cleanTaxId: string;
  cleanPhone: string;
} {
  const rawName = cleanSpaces(input.customerName) || "-";
  let cleanAddr = String(input.customerAddress ?? "").trim();
  let cleanTax = cleanSpaces(input.customerTaxId);

  if (!cleanTax && cleanAddr) {
    const m = INLINE_TAX_IN_ADDR_RE.exec(cleanAddr);
    if (m) {
      const extracted = sanitizeThaiTaxId(m[1]);
      if (extracted.length === 13) {
        cleanTax = extracted;
        cleanAddr = cleanAddr.slice(0, m.index).trim();
      }
    }
  }

  const branch = cleanSpaces(input.customerBranch);
  const shouldShowBranch =
    Boolean(branch) &&
    !rawName.includes(`(${branch})`) &&
    (Boolean(cleanTax) ||
      branch !== "สำนักงานใหญ่" ||
      isLikelyCorporateCustomerName(rawName));

  const displayNameWithBranch = shouldShowBranch
    ? `${rawName} (${branch})`
    : rawName;

  const rawPhone = cleanSpaces(input.customerPhone);
  const cleanPhone = rawPhone === "-" ? "" : rawPhone;

  return {
    displayNameWithBranch,
    cleanAddress: cleanAddr === "-" ? "" : cleanAddr,
    cleanTaxId: cleanTax === "-" ? "" : cleanTax,
    cleanPhone,
  };
}
