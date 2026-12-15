import type { Metadata } from "next";
import prisma from "@/lib/prisma";
import { verifyToolSlipShareToken } from "@/lib/erp-share-token";
import type { PrintCompany } from "@/components/erp/DocumentA4Sheet";
import type { ToolSlipLineDto } from "@/components/erp/ToolSlipA4Sheet";
import SharedToolSlipClient from "./SharedToolSlipClient";

export const dynamic = "force-dynamic";

type PageProps = {
  params: Promise<{ slipNo: string }>;
  searchParams: Promise<{ t?: string }>;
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

export async function generateMetadata({
  params,
  searchParams,
}: PageProps): Promise<Metadata> {
  const { slipNo: rawSlip } = await params;
  const slipNo = decodeURIComponent(rawSlip || "").trim();
  const { t } = await searchParams;

  if (!verifyToolSlipShareToken(slipNo, t)) {
    return {
      title: "ลิงก์ใบเบิกเครื่องมือไม่ถูกต้อง | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const rows = await prisma.erpToolCheckout.findMany({
    where: {
      deletedAt: null,
      OR: [{ slipNo }, { checkoutNo: slipNo }],
    },
    select: { borrowerName: true, projectName: true, qtyOut: true },
  });

  if (rows.length === 0) {
    return {
      title: "ไม่พบใบเบิกเครื่องมือ | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const totalOut = rows.reduce((s, r) => s + r.qtyOut, 0);
  const title = `ใบเบิก-คืนเครื่องมือช่าง ${slipNo} — ${rows[0].borrowerName}`;
  const description = [
    rows[0].projectName ? `หน้างาน: ${rows[0].projectName}` : null,
    `${rows.length} รายการ (รวม ${totalOut} ชิ้น)`,
    "คลิกเพื่อเปิดดูเอกสาร A4 และบันทึก PDF",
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

export default async function SharedToolSlipPage({
  params,
  searchParams,
}: PageProps) {
  const { slipNo: rawSlip } = await params;
  const slipNo = decodeURIComponent(rawSlip || "").trim();
  const { t } = await searchParams;

  if (!verifyToolSlipShareToken(slipNo, t)) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full bg-white rounded-2xl border border-slate-200 shadow-sm p-6 text-center space-y-2">
          <h1 className="text-lg font-extrabold text-slate-900">
            ลิงก์ใบเบิกเครื่องมือไม่ถูกต้องหรือหมดอายุ
          </h1>
          <p className="text-sm text-slate-600">
            กรุณาขอรับลิงก์แชร์ใบเบิกเครื่องมือฉบับล่าสุดจากทางร้านอีกครั้ง
          </p>
        </div>
      </div>
    );
  }

  const [rows, companyRow] = await Promise.all([
    prisma.erpToolCheckout.findMany({
      where: {
        deletedAt: null,
        OR: [{ slipNo }, { checkoutNo: slipNo }],
      },
      include: {
        tool: {
          select: {
            id: true,
            toolCode: true,
            name: true,
            category: true,
            brandModel: true,
            unit: true,
            location: true,
            imageUrl: true,
          },
        },
      },
      orderBy: [{ checkoutNo: "asc" }],
    }),
    prisma.erpCompanyProfile.findUnique({ where: { id: "default" } }),
  ]);

  if (rows.length === 0) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full bg-white rounded-2xl border border-slate-200 shadow-sm p-6 text-center space-y-2">
          <h1 className="text-lg font-extrabold text-slate-900">ไม่พบใบเบิกเครื่องมือนี้</h1>
          <p className="text-sm text-slate-600">
            ใบเบิกอาจถูกลบหรือยังไม่ได้ซิงค์ขึ้นระบบกลาง
          </p>
        </div>
      </div>
    );
  }

  const company: PrintCompany = {
    nameTh: companyRow?.nameTh || DEFAULT_COMPANY.nameTh,
    nameEn: companyRow?.nameEn || DEFAULT_COMPANY.nameEn,
    branchName: companyRow?.branchName || DEFAULT_COMPANY.branchName,
    taxId: companyRow?.taxId || DEFAULT_COMPANY.taxId,
    addressTh: companyRow?.addressTh || DEFAULT_COMPANY.addressTh,
    addressEn: companyRow?.addressEn || DEFAULT_COMPANY.addressEn,
    phone: companyRow?.phone || "",
    email: companyRow?.email || "",
    logoUrl: companyRow?.logoUrl || DEFAULT_COMPANY.logoUrl,
    stampUrl: companyRow?.stampUrl || null,
    signatureUrl: companyRow?.signatureUrl || null,
    bankInfo: companyRow?.bankInfo || "",
  };

  const lines: ToolSlipLineDto[] = rows.map((r) => ({
    id: r.id,
    checkoutNo: r.checkoutNo,
    slipNo: r.slipNo || r.checkoutNo,
    toolId: r.toolId,
    status: r.status,
    qtyOut: r.qtyOut,
    qtyReturned: r.qtyReturned,
    damagedQty: r.damagedQty,
    borrowerName: r.borrowerName,
    returnerName: r.returnerName,
    projectName: r.projectName,
    checkoutDate: r.checkoutDate,
    dueDate: r.dueDate,
    returnedDate: r.returnedDate,
    returnCondition: r.returnCondition,
    checkedOutBy: r.checkedOutBy,
    returnedBy: r.returnedBy,
    receiverSignature: r.receiverSignature,
    issuerSignature: r.issuerSignature,
    returnerSignature: r.returnerSignature,
    returnReceiverSignature: r.returnReceiverSignature,
    note: r.note,
    returnNote: r.returnNote,
    tool: r.tool
      ? {
          id: r.tool.id,
          toolCode: r.tool.toolCode,
          name: r.tool.name,
          category: r.tool.category,
          brandModel: r.tool.brandModel,
          unit: r.tool.unit,
          location: r.tool.location,
          imageUrl: r.tool.imageUrl,
        }
      : undefined,
  }));

  const canonicalSlip = lines[0]?.slipNo || slipNo;
  return (
    <SharedToolSlipClient
      slipNo={canonicalSlip}
      lines={lines}
      company={company}
    />
  );
}
