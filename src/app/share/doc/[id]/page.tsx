import type { Metadata } from "next";
import prisma from "@/lib/prisma";
import { verifyDocShareToken } from "@/lib/erp-share-token";
import { DOC_TYPE_META, isNonFinancialDocType } from "@/components/erp/erp-labels";
import { formatMoney } from "@/lib/erp-calc";
import type { PrintCompany, PrintDoc } from "@/components/erp/DocumentA4Sheet";
import SharedDocClient from "./SharedDocClient";

export const dynamic = "force-dynamic";

type PageProps = {
  params: Promise<{ id: string }>;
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
  const { id } = await params;
  const { t } = await searchParams;

  if (!verifyDocShareToken(id, t)) {
    return {
      title: "ลิงก์เอกสารไม่ถูกต้อง | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const [doc, company] = await Promise.all([
    prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      select: {
        docType: true,
        docNumber: true,
        customerName: true,
        projectName: true,
        installmentLabel: true,
        grandTotal: true,
      },
    }),
    prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    }),
  ]);

  if (!doc) {
    return {
      title: "ไม่พบเอกสาร | บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      robots: { index: false, follow: false },
    };
  }

  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
  const nonFinancial = isNonFinancialDocType(doc.docType);
  const companyName = company?.nameTh || DEFAULT_COMPANY.nameTh;
  const title = `${meta.th} ${doc.docNumber} — ${doc.customerName} | ${companyName}`;
  const description = [
    doc.projectName ? `โครงการ: ${doc.projectName}` : null,
    nonFinancial
      ? doc.installmentLabel || meta.th
      : `ยอดสุทธิ ฿${formatMoney(doc.grandTotal)}`,
    "คลิกเพื่อเปิดดูเอกสาร A4 และดาวน์โหลด PDF",
  ]
    .filter(Boolean)
    .join(" · ");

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

export default async function SharedDocumentPage({
  params,
  searchParams,
}: PageProps) {
  const { id } = await params;
  const { t } = await searchParams;

  if (!verifyDocShareToken(id, t)) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 shadow-sm p-8 max-w-md w-full text-center space-y-3">
          <h1 className="text-base font-bold text-slate-900">
            ลิงก์สำหรับเปิดดูเอกสารไม่ถูกต้องหรือหมดอายุ
          </h1>
          <p className="text-xs text-slate-600 leading-relaxed">
            กรุณาติดต่อผู้ส่งเอกสารเพื่อขอลิงก์ใบเสนอราคาหรือเอกสารฉบับล่าสุดอีกครั้ง
          </p>
        </div>
      </div>
    );
  }

  const [rawDoc, rawCompany] = await Promise.all([
    prisma.erpDocument.findFirst({
      where: { id, deletedAt: null },
      include: {
        items: { orderBy: { sortOrder: "asc" } },
      },
    }),
    prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
    }),
  ]);

  if (!rawDoc) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 shadow-sm p-8 max-w-md w-full text-center space-y-3">
          <h1 className="text-base font-bold text-slate-900">ไม่พบเอกสารนี้ในระบบ</h1>
          <p className="text-xs text-slate-600">
            เอกสารอาจถูกลบหรือยกเลิกไปแล้ว กรุณาติดต่อทางร้านเพื่อขอเอกสารฉบับใหม่
          </p>
        </div>
      </div>
    );
  }

  const company: PrintCompany = rawCompany
    ? {
        nameTh: rawCompany.nameTh || DEFAULT_COMPANY.nameTh,
        nameEn: rawCompany.nameEn || DEFAULT_COMPANY.nameEn,
        branchName: rawCompany.branchName || DEFAULT_COMPANY.branchName,
        taxId: rawCompany.taxId || DEFAULT_COMPANY.taxId,
        addressTh: rawCompany.addressTh || DEFAULT_COMPANY.addressTh,
        addressEn: rawCompany.addressEn || "",
        phone: rawCompany.phone || "",
        email: rawCompany.email || "",
        logoUrl: rawCompany.logoUrl || DEFAULT_COMPANY.logoUrl,
        stampUrl: rawCompany.stampUrl ?? null,
        signatureUrl: rawCompany.signatureUrl ?? null,
        bankInfo: rawCompany.bankInfo || "",
      }
    : DEFAULT_COMPANY;

  const safeDoc: PrintDoc = {
    id: rawDoc.id,
    docType: rawDoc.docType,
    docNumber: rawDoc.docNumber,
    status: rawDoc.status,
    issueDate: rawDoc.issueDate,
    dueDate: rawDoc.dueDate,
    referenceNo: rawDoc.referenceNo,
    customerName: rawDoc.customerName,
    customerTaxId: rawDoc.customerTaxId,
    customerBranch: rawDoc.customerBranch,
    customerAddress: rawDoc.customerAddress,
    customerPhone: rawDoc.customerPhone,
    projectName: rawDoc.projectName,
    installmentLabel: rawDoc.installmentLabel,
    vatMode: rawDoc.vatMode,
    vatRate: rawDoc.vatRate,
    discountType: rawDoc.discountType,
    discountValue: rawDoc.discountValue,
    subtotal: rawDoc.subtotal,
    discountAmount: rawDoc.discountAmount,
    afterDiscount: rawDoc.afterDiscount,
    priceBeforeVat: rawDoc.priceBeforeVat,
    vatAmount: rawDoc.vatAmount,
    grandTotal: rawDoc.grandTotal,
    whtEnabled: rawDoc.whtEnabled,
    whtRate: rawDoc.whtRate,
    whtAmount: rawDoc.whtAmount,
    netPayable: rawDoc.netPayable,
    bahtText: rawDoc.bahtText,
    showStamp: rawDoc.showStamp,
    notes: rawDoc.notes,
    paymentTerms: rawDoc.paymentTerms,
    customerSignature: rawDoc.customerSignature,
    customerSignedName: rawDoc.customerSignedName,
    customerSignedAt: rawDoc.customerSignedAt,
    delivererSignature: rawDoc.delivererSignature,
    delivererSignedName: rawDoc.delivererSignedName,
    delivererSignedAt: rawDoc.delivererSignedAt,
    items: rawDoc.items.map((it) => ({
      id: it.id,
      itemCode: it.itemCode,
      description: it.description,
      subText: it.subText,
      imageUrl: it.imageUrl,
      quantity: it.quantity,
      unit: it.unit,
      unitPrice: it.unitPrice,
      discount: it.discount,
      lineTotal: it.lineTotal,
    })),
  };

  return <SharedDocClient doc={safeDoc} company={company} />;
}
