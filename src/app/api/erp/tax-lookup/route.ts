import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import {
  isValid13DigitTaxId,
  parseDbdJuristicPayload,
  sanitizeThaiTaxId,
  ThaiTaxCompanyProfile,
} from "@/lib/thai-tax-lookup";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const url = new URL(request.url);
  const cleanTaxId = sanitizeThaiTaxId(url.searchParams.get("taxId"));
  if (!isValid13DigitTaxId(cleanTaxId)) {
    return NextResponse.json(
      { error: "กรุณากรอกเลขประจำตัวผู้เสียภาษีให้ครบ 13 หลัก" },
      { status: 400 }
    );
  }

  const savedRow = await prisma.erpContact.findFirst({
    where: { taxId: cleanTaxId, deletedAt: null },
    orderBy: { updatedAt: "desc" },
  });

  const savedContact = savedRow
    ? {
        contactName: savedRow.contactName,
        phone: savedRow.phone,
        email: savedRow.email,
        branchName: savedRow.branchName,
        companyName: savedRow.name,
        fullAddress: savedRow.address,
      }
    : null;

  let dbdProfile: ThaiTaxCompanyProfile | null = null;
  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), 6500);
  try {
    const res = await fetch(
      `https://openapi.dbd.go.th/api/v1/juristic_person/${cleanTaxId}`,
      {
        signal: ac.signal,
        headers: {
          Accept: "application/json",
          "User-Agent": "AkkaraphonERP/1.0",
        },
        cache: "no-store",
      }
    );
    if (res.ok) {
      const json = await res.json().catch(() => null);
      dbdProfile = parseDbdJuristicPayload(cleanTaxId, json);
    }
  } catch {
    dbdProfile = null;
  } finally {
    clearTimeout(timer);
  }

  if (dbdProfile) {
    const enriched: ThaiTaxCompanyProfile = {
      ...dbdProfile,
      contactName: savedRow?.contactName || "",
      phone: savedRow?.phone || "",
      email: savedRow?.email || "",
    };
    return NextResponse.json({
      found: true,
      source: "DBD",
      profile: enriched,
      savedContact,
    });
  }

  if (savedRow) {
    const postalMatch = /(\d{5})\s*$/.exec(savedRow.address.trim());
    const postalCode = postalMatch ? postalMatch[1] : "";
    const streetAddress = postalMatch
      ? savedRow.address.trim().slice(0, postalMatch.index).trim()
      : savedRow.address.trim();

    const fallbackProfile: ThaiTaxCompanyProfile = {
      taxId: cleanTaxId,
      entityType: "CORPORATE",
      companyName: savedRow.name,
      companyNameEn: "",
      juristicType: "",
      status: "",
      branchName: savedRow.branchName || "สำนักงานใหญ่",
      streetAddress,
      postalCode,
      fullAddress: savedRow.address,
      contactName: savedRow.contactName,
      phone: savedRow.phone,
      email: savedRow.email,
      source: "SAVED_CONTACT",
    };

    return NextResponse.json({
      found: true,
      source: "SAVED_CONTACT",
      profile: fallbackProfile,
      savedContact,
    });
  }

  return NextResponse.json(
    {
      found: false,
      savedContact: null,
      error:
        "ไม่พบข้อมูลนิติบุคคลจากเลขผู้เสียภาษี 13 หลักนี้ กรุณาตรวจสอบตัวเลขอีกครั้ง",
    },
    { status: 404 }
  );
}
