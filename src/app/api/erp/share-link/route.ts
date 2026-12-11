import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import { DOC_TYPE_META } from "@/components/erp/erp-labels";
import { formatMoney } from "@/lib/erp-calc";
import {
  createDocShareToken,
  createInventoryShareToken,
} from "@/lib/erp-share-token";

export const dynamic = "force-dynamic";

function resolveOrigin(request: Request): string {
  const url = new URL(request.url);
  const proto =
    request.headers.get("x-forwarded-proto")?.split(",")[0]?.trim() ||
    url.protocol.replace(":", "") ||
    "https";
  const host =
    request.headers.get("x-forwarded-host")?.split(",")[0]?.trim() ||
    request.headers.get("host")?.trim() ||
    url.host;
  return `${proto}://${host}`;
}

export async function GET(request: Request) {
  const url = new URL(request.url);
  const kind = (url.searchParams.get("kind") || "doc").trim();

  if (kind === "inventory") {
    const auth = await requireApiAuth(request);
    if (auth.error) return auth.error;

    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    });
    const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
    const token = createInventoryShareToken();
    const origin = resolveOrigin(request);
    const shareUrl = `${origin}/share/inventory?t=${token}`;
    const shareText = [
      `ใบตรวจนับสต็อกอุปกรณ์ฮาร์ดแวร์ — ${companyName}`,
      `เปิดดูรายการพร้อมรูปภาพและสั่งพิมพ์ A4: ${shareUrl}`,
    ].join("\n");

    return NextResponse.json({
      kind: "inventory",
      token,
      shareUrl,
      shareText,
    });
  }

  // Default: sales / PO document share link (OWNER / OFFICE)
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const docId = (url.searchParams.get("id") || "").trim();
  if (!docId) {
    return NextResponse.json({ error: "กรุณาระบุรหัสเอกสาร" }, { status: 400 });
  }

  const doc = await prisma.erpDocument.findFirst({
    where: { id: docId, deletedAt: null },
    select: {
      id: true,
      docType: true,
      docNumber: true,
      customerName: true,
      projectName: true,
      grandTotal: true,
    },
  });
  if (!doc) {
    return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
  }

  const company = await prisma.erpCompanyProfile.findUnique({
    where: { id: "default" },
    select: { nameTh: true },
  });
  const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
  const token = createDocShareToken(doc.id);
  const origin = resolveOrigin(request);
  const shareUrl = `${origin}/share/doc/${encodeURIComponent(doc.id)}?t=${token}`;

  const lines = [
    `${meta.th} ${doc.docNumber} — ${doc.customerName}`,
    ...(doc.projectName ? [`โครงการ: ${doc.projectName}`] : []),
    `ยอดรวมสุทธิ: ฿${formatMoney(doc.grandTotal)}`,
    `จาก: ${companyName}`,
    `เปิดดูเอกสาร A4 / ดาวน์โหลด PDF: ${shareUrl}`,
  ];

  return NextResponse.json({
    kind: "doc",
    docId: doc.id,
    docNumber: doc.docNumber,
    token,
    shareUrl,
    shareText: lines.join("\n"),
  });
}
