import type { Metadata } from "next";
import prisma from "@/lib/prisma";
import { verifyInventoryShareToken } from "@/lib/erp-share-token";
import {
  ensureHardwareInventorySeeded,
  isLowStockItem,
  todayIsoDate,
} from "@/lib/erp-inventory";
import SharedInventoryClient, {
  SharedInventoryItem,
} from "./SharedInventoryClient";

export const dynamic = "force-dynamic";

type PageProps = {
  searchParams: Promise<{ t?: string }>;
};

export async function generateMetadata({
  searchParams,
}: PageProps): Promise<Metadata> {
  const { t } = await searchParams;
  if (!verifyInventoryShareToken(t)) {
    return {
      title: "ลิงก์คลังสต็อกไม่ถูกต้อง | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }
  const company = await prisma.erpCompanyProfile.findUnique({
    where: { id: "default" },
    select: { nameTh: true },
  });
  const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
  const title = `ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ | ${companyName}`;
  const description =
    "ตารางตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์พร้อมรูปภาพ กดขยายดูรูปใหญ่ และสั่งพิมพ์ A4 / PDF ได้ทันที";

  return {
    title,
    description,
    robots: { index: false, follow: false },
    openGraph: {
      title,
      description,
      type: "article",
      images: ["/downloads/app-logo-3d.png"],
    },
  };
}

export default async function SharedInventoryPage({ searchParams }: PageProps) {
  const { t } = await searchParams;

  if (!verifyInventoryShareToken(t)) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 shadow-sm p-8 max-w-md w-full text-center space-y-3">
          <h1 className="text-base font-bold text-slate-900">
            ลิงก์ใบตรวจนับสต็อกไม่ถูกต้องหรือหมดอายุ
          </h1>
          <p className="text-xs text-slate-600 leading-relaxed">
            กรุณาติดต่อฝ่ายออฟฟิศเพื่อขอลิงก์ใบตรวจนับสต็อกอุปกรณ์ฉบับล่าสุด
          </p>
        </div>
      </div>
    );
  }

  await ensureHardwareInventorySeeded();

  const [rawItems, company] = await Promise.all([
    prisma.erpInventoryItem.findMany({
      where: { deletedAt: null },
      orderBy: [{ brand: "asc" }, { skuCode: "asc" }],
    }),
    prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    }),
  ]);

  const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
  const safeItems: SharedInventoryItem[] = rawItems.map((it) => ({
    id: it.id,
    skuCode: it.skuCode,
    name: it.name,
    brand: it.brand,
    subCategory: it.subCategory,
    colorNote: it.colorNote,
    unit: it.unit,
    qtyOnHand: it.qtyOnHand,
    minStock: it.minStock,
    isLowStock: isLowStockItem(it),
    location: it.location,
    imageUrl: it.imageUrl,
  }));

  return (
    <SharedInventoryClient
      items={safeItems}
      companyName={companyName}
      todayIso={todayIsoDate()}
    />
  );
}
