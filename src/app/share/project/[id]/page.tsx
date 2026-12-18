import type { Metadata } from "next";
import prisma from "@/lib/prisma";
import { verifyProjectShareToken } from "@/lib/erp-share-token";
import {
  buildProjectShareDocumentData,
  type InventoryImageLookup,
} from "@/lib/project-share-builder";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";
import SharedProjectClient from "./SharedProjectClient";

export const dynamic = "force-dynamic";

type PageProps = {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ t?: string; photos?: string; sec?: string }>;
};

const DEFAULT_COMPANY: PrintCompany = {
  nameTh: "บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
  nameEn: "AKARAPOL KRACHOG ALUMINUM CO., LTD.",
  branchName: "สำนักงานใหญ่",
  taxId: "0135565024403",
  addressTh: "43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170",
  addressEn: "43/19 Moo 3, Bueng Ka Sam, Nong Suea, Pathum Thani 12170, Thailand",
  phone: "",
  email: "",
  logoUrl: "/downloads/app-logo-3d.png",
  stampUrl: null,
  signatureUrl: null,
  bankInfo: "",
};

function normalizeHwNameKey(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ")
    .replace(/[()[\]{}.,/\\\-–—]/g, "")
    .replace(/\s+/g, "");
}

export async function generateMetadata({
  params,
  searchParams,
}: PageProps): Promise<Metadata> {
  const { id: rawId } = await params;
  const projectId = decodeURIComponent(rawId || "").trim();
  const { t } = await searchParams;
  const check = verifyProjectShareToken(projectId, t);

  if (!check.valid) {
    return {
      title: "ลิงก์เอกสารโครงการไม่ถูกต้อง | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const project = await prisma.erpSyncProject.findFirst({
    where: { id: projectId, deletedAt: null },
    select: { name: true, customerName: true },
  });

  if (!project) {
    return {
      title: "ไม่พบเอกสารโครงการ | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const title = `เอกสารโครงการ — ${project.name}`;
  const description = [
    project.customerName ? `ลูกค้า: ${project.customerName}` : null,
    "รายการเส้นอลูมิเนียม กระจก และอุปกรณ์ประกอบ พร้อมรูปภาพ A4",
    "คลิกเพื่อเปิดดูและบันทึก PDF",
  ]
    .filter(Boolean)
    .join(" · ");

  return {
    title,
    description,
    robots: { index: false, follow: false },
    openGraph: { title, description, type: "article" },
  };
}

export default async function SharedProjectPage({
  params,
  searchParams,
}: PageProps) {
  const { id: rawId } = await params;
  const projectId = decodeURIComponent(rawId || "").trim();
  const { t, photos, sec } = await searchParams;
  const check = verifyProjectShareToken(projectId, t);

  if (!check.valid) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full bg-white rounded-2xl border border-slate-200 shadow-sm p-6 text-center space-y-2">
          <h1 className="text-lg font-extrabold text-slate-900">
            ลิงก์เอกสารโครงการไม่ถูกต้องหรือหมดอายุ
          </h1>
          <p className="text-sm text-slate-600">
            กรุณาขอรับลิงก์แชร์เอกสารโครงการฉบับล่าสุดจากทางร้านอีกครั้ง
          </p>
        </div>
      </div>
    );
  }

  const [project, companyRow, invRows] = await Promise.all([
    prisma.erpSyncProject.findFirst({
      where: { id: projectId, deletedAt: null },
      select: {
        id: true,
        name: true,
        note: true,
        customerName: true,
        customerPhone: true,
        customerAddress: true,
        itemsJson: true,
        costSummaryJson: true,
        materialCost: true,
        glassCost: true,
        hardwareCost: true,
        updatedAt: true,
      },
    }),
    prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
    prisma.erpInventoryItem.findMany({
      where: { isActive: true, imageUrl: { not: "" } },
      select: { skuCode: true, name: true, imageUrl: true },
    }),
  ]);

  if (!project) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full bg-white rounded-2xl border border-slate-200 shadow-sm p-6 text-center space-y-2">
          <h1 className="text-lg font-extrabold text-slate-900">
            ไม่พบเอกสารโครงการนี้
          </h1>
          <p className="text-sm text-slate-600">
            โปรเจกต์อาจถูกลบหรือยังไม่ได้ซิงค์ขึ้นระบบกลาง
          </p>
        </div>
      </div>
    );
  }

  const inventoryLookup: InventoryImageLookup = {
    bySkuUpper: new Map<string, string>(),
    byNameNorm: new Map<string, string>(),
  };
  for (const row of invRows) {
    const img = (row.imageUrl || "").trim();
    if (!img) continue;
    const sku = (row.skuCode || "").trim().toUpperCase();
    if (sku && !inventoryLookup.bySkuUpper.has(sku)) {
      inventoryLookup.bySkuUpper.set(sku, img);
    }
    const stripped = sku.replace(/-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$/i, "");
    if (stripped && !inventoryLookup.bySkuUpper.has(stripped)) {
      inventoryLookup.bySkuUpper.set(stripped, img);
    }
    const normName = normalizeHwNameKey(row.name || "");
    if (normName && !inventoryLookup.byNameNorm.has(normName)) {
      inventoryLookup.byNameNorm.set(normName, img);
    }
  }

  const company: PrintCompany = companyRow
    ? {
        nameTh: companyRow.nameTh || DEFAULT_COMPANY.nameTh,
        nameEn: companyRow.nameEn || DEFAULT_COMPANY.nameEn,
        branchName: companyRow.branchName || DEFAULT_COMPANY.branchName,
        taxId: companyRow.taxId || DEFAULT_COMPANY.taxId,
        addressTh: companyRow.addressTh || DEFAULT_COMPANY.addressTh,
        addressEn: companyRow.addressEn || DEFAULT_COMPANY.addressEn,
        phone: companyRow.phone || "",
        email: companyRow.email || "",
        logoUrl: companyRow.logoUrl || DEFAULT_COMPANY.logoUrl,
        stampUrl: companyRow.stampUrl || null,
        signatureUrl: companyRow.signatureUrl || null,
        bankInfo: companyRow.bankInfo || "",
      }
    : DEFAULT_COMPANY;

  const docData = buildProjectShareDocumentData({
    project,
    allowPrices: check.includePrices,
    queryPhotos: photos,
    querySections: sec,
    inventoryLookup,
  });

  return <SharedProjectClient data={docData} company={company} />;
}
