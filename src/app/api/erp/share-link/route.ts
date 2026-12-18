import crypto from "crypto";
import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { requireApiAuth } from "@/lib/auth";
import {
  DOC_TYPE_META,
  isNonFinancialDocType,
} from "@/components/erp/erp-labels";
import { todayBangkokIso } from "@/lib/bangkok-date";
import {
  calculateDocumentTotals,
  formatMoney,
  parseFiniteNumber,
  round2,
} from "@/lib/erp-calc";
import {
  mapPrismaErrorResponse,
  parseJsonBody,
  parseOptionalNonNegativeFloat,
  parseOptionalPositiveInt,
} from "@/lib/erp-api-helpers";
import {
  normalizeWebImageUrl,
  resolveWebPatternImage,
} from "@/lib/pattern-image-map";
import {
  createDocShareToken,
  createInventoryShareToken,
  createProjectShareToken,
  createToolSlipShareToken,
} from "@/lib/erp-share-token";
import { sanitizeShareSnapshotForStorage } from "@/lib/project-share-builder";

export const dynamic = "force-dynamic";

const ALLOWED_DOC_TYPES = new Set(["QT", "BL", "TIV", "RC", "CN", "DN", "PO", "HO", "WR"]);
const ALLOWED_DOC_STATUSES = new Set([
  "DRAFT",
  "PENDING",
  "APPROVED",
  "PARTIAL",
  "COMPLETED",
  "CANCELLED",
]);
const SHARE_QT_ID_RE = /^qts_[A-Za-z0-9_-]{6,64}$/;
const SAFE_DOC_ID_RE = /^[A-Za-z0-9_-]{4,80}$/;

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return Boolean(v) && typeof v === "object" && !Array.isArray(v);
}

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

function normalizeDocDateIso(raw: unknown, fallback = ""): string {
  if (typeof raw !== "string") return fallback;
  const cleaned = raw.trim();
  if (!cleaned) return fallback;

  const isoMatch = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(cleaned);
  if (isoMatch) {
    let year = Number(isoMatch[1]);
    if (year >= 2400) year -= 543;
    const month = Math.min(12, Math.max(1, Number(isoMatch[2])));
    const day = Math.min(31, Math.max(1, Number(isoMatch[3])));
    return `${String(year).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
  }

  const dmyMatch = /^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/.exec(cleaned);
  if (dmyMatch) {
    const day = Math.min(31, Math.max(1, Number(dmyMatch[1])));
    const month = Math.min(12, Math.max(1, Number(dmyMatch[2])));
    let year = Number(dmyMatch[3]);
    if (year >= 2400) year -= 543;
    return `${String(year).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
  }

  return fallback || cleaned;
}

function buildDocShareResponse(
  request: Request,
  doc: {
    id: string;
    docType: string;
    docNumber: string;
    customerName: string;
    projectName: string;
    grandTotal: number;
  },
  companyName: string
) {
  const meta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
  const token = createDocShareToken(doc.id);
  const origin = resolveOrigin(request);
  const shareUrl = `${origin}/share/doc/${encodeURIComponent(doc.id)}?t=${token}`;

  const nonFinancial = isNonFinancialDocType(doc.docType);
  const lines = [
    `${meta.th} ${doc.docNumber} — ${doc.customerName}`,
    ...(doc.projectName ? [`โครงการ: ${doc.projectName}`] : []),
    ...(!nonFinancial ? [`ยอดรวมสุทธิ: ฿${formatMoney(doc.grandTotal)}`] : []),
    `จาก: ${companyName}`,
    `เปิดดูเอกสาร A4 / ดาวน์โหลด PDF: ${shareUrl}`,
  ];

  return {
    kind: "doc" as const,
    docId: doc.id,
    docNumber: doc.docNumber,
    token,
    shareUrl,
    shareText: lines.join("\n"),
  };
}

function buildProjectShareResponse(
  request: Request,
  project: {
    id: string;
    name: string;
    customerName: string;
  },
  companyName: string,
  opts: {
    includePrices: boolean;
    includeMaterialImages: boolean;
    sectionsParam?: string;
    summaryStats?: {
      openings?: number;
      units?: number;
      bars?: number;
      hardwareTypes?: number;
    };
  }
) {
  const token = createProjectShareToken(project.id, opts.includePrices);
  const origin = resolveOrigin(request);
  const qs = new URLSearchParams();
  qs.set("t", token);
  if (!opts.includeMaterialImages) {
    qs.set("photos", "0");
  }
  if (opts.sectionsParam && opts.sectionsParam !== "1,2,3,4") {
    qs.set("sec", opts.sectionsParam);
  }
  const shareUrl = `${origin}/share/project/${encodeURIComponent(project.id)}?${qs.toString()}`;

  const statParts: string[] = [];
  if (opts.summaryStats?.openings && opts.summaryStats.openings > 0) {
    statParts.push(
      `${opts.summaryStats.openings} รายการ${
        opts.summaryStats.units ? ` (${opts.summaryStats.units} ชุด)` : ""
      }`
    );
  }
  if (opts.summaryStats?.bars && opts.summaryStats.bars > 0) {
    statParts.push(`อลูมิเนียม ${opts.summaryStats.bars} เส้น`);
  }
  if (opts.summaryStats?.hardwareTypes && opts.summaryStats.hardwareTypes > 0) {
    statParts.push(`อุปกรณ์ ${opts.summaryStats.hardwareTypes} รายการ`);
  }

  const lines = [
    `เอกสารโครงการ — ${project.name || "โครงการกระจกอลูมิเนียม"}`,
    ...(project.customerName ? [`ลูกค้า: ${project.customerName}`] : []),
    ...(statParts.length > 0 ? [`สรุป: ${statParts.join(" · ")}`] : []),
    `จาก: ${companyName}`,
    opts.includeMaterialImages
      ? `เปิดดูเอกสารโครงการ A4 (พร้อมรูปเส้นและอุปกรณ์) / บันทึก PDF: ${shareUrl}`
      : `เปิดดูเอกสารโครงการ A4 / บันทึก PDF: ${shareUrl}`,
  ];

  return {
    kind: "project" as const,
    docId: project.id,
    docNumber: project.name,
    projectId: project.id,
    token,
    shareUrl,
    shareText: lines.join("\n"),
  };
}

function mergeShareSnapshotIntoCostSummary(
  existingCostSummaryJson: string,
  sanitizedSnapshot: Record<string, unknown> | null
): string {
  if (!sanitizedSnapshot) return existingCostSummaryJson || "{}";
  let base: Record<string, unknown> = {};
  if (existingCostSummaryJson && existingCostSummaryJson.trim()) {
    try {
      const parsed: unknown = JSON.parse(existingCostSummaryJson);
      if (isPlainObject(parsed)) base = { ...parsed };
    } catch {
      base = {};
    }
  }
  base.shareSnapshot = sanitizedSnapshot;
  return JSON.stringify(base);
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

  if (kind === "tool_slip") {
    const auth = await requireApiAuth(request);
    if (auth.error) return auth.error;

    const slipNo = (url.searchParams.get("slipNo") || url.searchParams.get("id") || "").trim();
    if (!slipNo) {
      return NextResponse.json({ error: "กรุณาระบุเลขที่ใบเบิกเครื่องมือ" }, { status: 400 });
    }
    const rows = await prisma.erpToolCheckout.findMany({
      where: {
        deletedAt: null,
        OR: [{ slipNo }, { checkoutNo: slipNo }],
      },
      include: { tool: { select: { name: true, unit: true } } },
      orderBy: [{ checkoutNo: "asc" }],
    });
    if (rows.length === 0) {
      return NextResponse.json({ error: "ไม่พบใบเบิกเครื่องมือนี้" }, { status: 404 });
    }
    const canonicalSlip = (rows[0].slipNo || rows[0].checkoutNo).trim();
    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    });
    const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
    const token = createToolSlipShareToken(canonicalSlip);
    const origin = resolveOrigin(request);
    const shareUrl = `${origin}/share/tool-slip/${encodeURIComponent(canonicalSlip)}?t=${token}`;
    const totalOut = rows.reduce((s, r) => s + r.qtyOut, 0);
    const shareText = [
      `ใบเบิก-คืนเครื่องมือช่าง ${canonicalSlip} — ผู้เบิก: ${rows[0].borrowerName}`,
      ...(rows[0].projectName ? [`หน้างาน: ${rows[0].projectName}`] : []),
      `จำนวน: ${rows.length} รายการ (รวม ${totalOut} ชิ้น)`,
      `จาก: ${companyName}`,
      `เปิดดูใบเบิก A4 / บันทึก PDF: ${shareUrl}`,
    ].join("\n");

    return NextResponse.json({
      kind: "tool_slip",
      slipNo: canonicalSlip,
      token,
      shareUrl,
      shareText,
    });
  }

  if (kind === "project") {
    const auth = await requireApiAuth(request);
    if (auth.error) return auth.error;

    const projectId = (url.searchParams.get("id") || url.searchParams.get("projectId") || "").trim();
    if (!projectId) {
      return NextResponse.json({ error: "กรุณาระบุรหัสโปรเจกต์" }, { status: 400 });
    }

    const project = await prisma.erpSyncProject.findFirst({
      where: { id: projectId, deletedAt: null },
      select: { id: true, name: true, customerName: true, itemsJson: true },
    });
    if (!project) {
      return NextResponse.json({ error: "ไม่พบโปรเจกต์นี้" }, { status: 404 });
    }

    const canSeePrices =
      auth.user.role === "OWNER" || auth.user.role === "OFFICE";
    const includePrices = canSeePrices && url.searchParams.get("prices") === "1";
    const includeMaterialImages = url.searchParams.get("photos") !== "0";
    const rawSec = (url.searchParams.get("sec") || "").trim();
    const sectionsParam = /^[1-4](,[1-4])*$/.test(rawSec) ? rawSec : "";

    let openings = 0;
    try {
      const arr: unknown = JSON.parse(project.itemsJson);
      if (Array.isArray(arr)) openings = arr.length;
    } catch {
      openings = 0;
    }

    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    });
    const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";

    return NextResponse.json(
      buildProjectShareResponse(request, project, companyName, {
        includePrices,
        includeMaterialImages,
        sectionsParam,
        summaryStats: { openings },
      })
    );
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

  return NextResponse.json(buildDocShareResponse(request, doc, companyName));
}

export async function POST(request: Request) {
  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;
  const kind = String(body.kind ?? "saved_quotation").trim();

  if (kind === "tool_slip") {
    const auth = await requireApiAuth(request);
    if (auth.error) return auth.error;

    const slipNo = String(body.slipNo ?? body.id ?? "").trim();
    if (!slipNo) {
      return NextResponse.json({ error: "กรุณาระบุเลขที่ใบเบิกเครื่องมือ" }, { status: 400 });
    }
    const rows = await prisma.erpToolCheckout.findMany({
      where: {
        deletedAt: null,
        OR: [{ slipNo }, { checkoutNo: slipNo }],
      },
      include: { tool: { select: { name: true, unit: true } } },
      orderBy: [{ checkoutNo: "asc" }],
    });
    if (rows.length === 0) {
      return NextResponse.json({ error: "ไม่พบใบเบิกเครื่องมือนี้บนระบบกลาง กรุณากดซิงค์คลาวด์ก่อนแชร์" }, { status: 404 });
    }
    const canonicalSlip = (rows[0].slipNo || rows[0].checkoutNo).trim();
    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    });
    const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";
    const token = createToolSlipShareToken(canonicalSlip);
    const origin = resolveOrigin(request);
    const shareUrl = `${origin}/share/tool-slip/${encodeURIComponent(canonicalSlip)}?t=${token}`;
    const totalOut = rows.reduce((s, r) => s + r.qtyOut, 0);
    const shareText = [
      `ใบเบิก-คืนเครื่องมือช่าง ${canonicalSlip} — ผู้เบิก: ${rows[0].borrowerName}`,
      ...(rows[0].projectName ? [`หน้างาน: ${rows[0].projectName}`] : []),
      `จำนวน: ${rows.length} รายการ (รวม ${totalOut} ชิ้น)`,
      `จาก: ${companyName}`,
      `เปิดดูใบเบิก A4 / บันทึก PDF: ${shareUrl}`,
    ].join("\n");

    return NextResponse.json({
      kind: "tool_slip",
      slipNo: canonicalSlip,
      token,
      shareUrl,
      shareText,
    });
  }

  if (kind === "project") {
    const auth = await requireApiAuth(request);
    if (auth.error) return auth.error;

    try {
      const canSeePrices =
        auth.user.role === "OWNER" || auth.user.role === "OFFICE";
      const rawProj = isPlainObject(body.project) ? body.project : null;
      const rawOpts = isPlainObject(body.options) ? body.options : {};
      const includePrices = canSeePrices && Boolean(rawOpts.includePrices);
      const includeMaterialImages = rawOpts.includeMaterialImages !== false;
      const sectionsList: string[] = [];
      if (rawOpts.includeSummary !== false) sectionsList.push("1");
      if (rawOpts.includeCutList !== false) sectionsList.push("2");
      if (rawOpts.includeBarOpt !== false) sectionsList.push("3");
      if (rawOpts.includeBom !== false) sectionsList.push("4");
      const sectionsParam =
        sectionsList.length > 0 && sectionsList.length < 4
          ? sectionsList.join(",")
          : "";

      const rawProjectId = String(
        body.projectId ?? rawProj?.id ?? ""
      ).trim();
      const projectId =
        rawProjectId && SAFE_DOC_ID_RE.test(rawProjectId)
          ? rawProjectId
          : `prj_${crypto.randomUUID().replace(/-/g, "").slice(0, 20)}`;

      const existing = await prisma.erpSyncProject.findUnique({
        where: { id: projectId },
        select: {
          id: true,
          name: true,
          note: true,
          customerName: true,
          customerPhone: true,
          customerAddress: true,
          itemsJson: true,
          costSummaryJson: true,
          deletedAt: true,
        },
      });

      const sanitizedSnapshot = sanitizeShareSnapshotForStorage(
        body.shareSnapshot,
        includePrices
      );

      let savedProject: { id: string; name: string; customerName: string };

      if (!rawProj && !sanitizedSnapshot) {
        if (!existing || existing.deletedAt) {
          return NextResponse.json(
            { error: "ไม่พบโปรเจกต์นี้บนระบบกลาง กรุณากดซิงค์คลาวด์ก่อนแชร์" },
            { status: 404 }
          );
        }
        savedProject = existing;
      } else {
        const nextName =
          String(rawProj?.name ?? existing?.name ?? "").trim() ||
          "โครงการกระจกอลูมิเนียม";
        const nextNote = String(rawProj?.note ?? existing?.note ?? "").trim();
        const nextCustomerName = String(
          rawProj?.customerName ?? existing?.customerName ?? ""
        ).trim();
        const nextCustomerPhone = String(
          rawProj?.customerPhone ?? existing?.customerPhone ?? ""
        ).trim();
        const nextCustomerAddress = String(
          rawProj?.customerAddress ?? existing?.customerAddress ?? ""
        ).trim();

        let nextItemsJson = existing?.itemsJson ?? "[]";
        if (rawProj && rawProj.itemsJson !== undefined) {
          if (typeof rawProj.itemsJson === "string") {
            nextItemsJson = rawProj.itemsJson;
          } else if (Array.isArray(rawProj.itemsJson)) {
            nextItemsJson = JSON.stringify(rawProj.itemsJson);
          }
        }

        const nextCostSummaryJson = mergeShareSnapshotIntoCostSummary(
          existing?.costSummaryJson ?? "{}",
          sanitizedSnapshot
        );

        if (existing) {
          // Never overwrite financial columns here; preserve existing pricing data & protect against STAFF mutation
          savedProject = await prisma.erpSyncProject.update({
            where: { id: projectId },
            data: {
              name: nextName,
              note: nextNote,
              customerName: nextCustomerName,
              customerPhone: nextCustomerPhone,
              customerAddress: nextCustomerAddress,
              itemsJson: nextItemsJson,
              costSummaryJson: nextCostSummaryJson,
              deletedAt: null,
            },
            select: { id: true, name: true, customerName: true },
          });
        } else {
          savedProject = await prisma.erpSyncProject.create({
            data: {
              id: projectId,
              name: nextName,
              note: nextNote,
              customerName: nextCustomerName,
              customerPhone: nextCustomerPhone,
              customerAddress: nextCustomerAddress,
              itemsJson: nextItemsJson,
              costSummaryJson: nextCostSummaryJson,
              createdById: auth.user.id,
            },
            select: { id: true, name: true, customerName: true },
          });
        }
      }

      const company = await prisma.erpCompanyProfile.findUnique({
        where: { id: "default" },
        select: { nameTh: true },
      });
      const companyName =
        company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";

      const snapAlu = Array.isArray(sanitizedSnapshot?.aluminumGroups)
        ? sanitizedSnapshot!.aluminumGroups
        : [];
      const snapHw = Array.isArray(sanitizedSnapshot?.hardwareRows)
        ? sanitizedSnapshot!.hardwareRows
        : [];
      const totalBars = snapAlu.reduce(
        (s, g) =>
          s + (isPlainObject(g) ? Math.round(parseFiniteNumber(g.totalBars, 0)) : 0),
        0
      );
      const rawItemCount = Array.isArray(rawProj?.itemsJson)
        ? rawProj!.itemsJson.length
        : undefined;
      const totalUnits =
        typeof body.totalUnits === "number" && Number.isFinite(body.totalUnits)
          ? Math.round(body.totalUnits)
          : undefined;

      return NextResponse.json(
        buildProjectShareResponse(request, savedProject, companyName, {
          includePrices,
          includeMaterialImages,
          sectionsParam,
          summaryStats: {
            openings: rawItemCount,
            units: totalUnits,
            bars: totalBars > 0 ? totalBars : undefined,
            hardwareTypes: snapHw.length > 0 ? snapHw.length : undefined,
          },
        })
      );
    } catch (error) {
      const mapped = mapPrismaErrorResponse(error);
      if (mapped) return mapped;
      return NextResponse.json(
        { error: "สร้างลิงก์แชร์เอกสารโครงการไม่สำเร็จ" },
        { status: 500 }
      );
    }
  }

  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  try {
    const company = await prisma.erpCompanyProfile.findUnique({
      where: { id: "default" },
      select: { nameTh: true },
    });
    const companyName = company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด";

    // Mode B: APK ERP document (instant share link even before background sync completes)
    if (kind === "erp_doc") {
      const rawDoc = isPlainObject(body.doc) ? body.doc : null;
      const docId = String(body.docId ?? rawDoc?.id ?? "").trim();
      if (!docId || !SAFE_DOC_ID_RE.test(docId)) {
        return NextResponse.json(
          { error: "รหัสเอกสารไม่ถูกต้อง" },
          { status: 400 }
        );
      }

      const existing = await prisma.erpDocument.findFirst({
        where: { id: docId, deletedAt: null },
        select: {
          id: true,
          docType: true,
          docNumber: true,
          customerName: true,
          projectName: true,
          grandTotal: true,
          updatedAt: true,
        },
      });

      const incomingUpdatedMs =
        rawDoc && typeof rawDoc.updatedAt === "string"
          ? Date.parse(rawDoc.updatedAt)
          : NaN;
      const shouldUpsert =
        rawDoc !== null &&
        (!existing ||
          (Number.isFinite(incomingUpdatedMs) &&
            incomingUpdatedMs > existing.updatedAt.getTime() + 500));

      if (!shouldUpsert) {
        if (!existing) {
          return NextResponse.json({ error: "ไม่พบเอกสารนี้" }, { status: 404 });
        }
        return NextResponse.json(
          buildDocShareResponse(request, existing, companyName)
        );
      }

      const d = rawDoc!;
      const rawDocType = String(d.docType ?? existing?.docType ?? "QT")
        .trim()
        .toUpperCase();
      const docType = ALLOWED_DOC_TYPES.has(rawDocType) ? rawDocType : "QT";
      const issueDate = normalizeDocDateIso(d.issueDate, todayBangkokIso());
      const dueDate = normalizeDocDateIso(d.dueDate, "");
      const customerName =
        String(d.customerName ?? existing?.customerName ?? "").trim() ||
        "ลูกค้าทั่วไป";

      const rawItems = Array.isArray(d.items)
        ? d.items.filter(isPlainObject)
        : [];
      const docItems =
        rawItems.length > 0
          ? rawItems.map((it) => ({
              itemCode: String(it.itemCode ?? ""),
              description: String(it.description ?? "รายการสินค้า/บริการ"),
              subText: String(it.subText ?? ""),
              imageUrl: normalizeWebImageUrl(
                typeof it.imageUrl === "string" ? it.imageUrl : ""
              ),
              quantity: Math.max(0, parseFiniteNumber(it.quantity, 1)),
              unit: String(it.unit ?? "ชุด"),
              unitPrice: Math.max(0, parseFiniteNumber(it.unitPrice, 0)),
              discount: Math.max(0, parseFiniteNumber(it.discount, 0)),
            }))
          : [
              {
                itemCode: "JOB-01",
                description: String(d.projectName ?? "งานกระจกอลูมิเนียม"),
                subText: "",
                imageUrl: "",
                quantity: 1,
                unit: "งาน",
                unitPrice: Math.max(0, parseFiniteNumber(d.subtotal, 0)),
                discount: 0,
              },
            ];

      const vatMode = String(d.vatMode ?? "EXCLUDE_VAT");
      const vatRate = Math.max(0, parseFiniteNumber(d.vatRate, 7));
      const discountType = d.discountType === "PERCENT" ? "PERCENT" : "AMOUNT";
      const discountValue = Math.max(0, parseFiniteNumber(d.discountValue, 0));
      const whtEnabled = Boolean(d.whtEnabled);
      const whtRate = Math.max(0, parseFiniteNumber(d.whtRate, 3));

      const calc = calculateDocumentTotals({
        items: docItems,
        vatMode,
        vatRate,
        discountType,
        discountValue,
        whtEnabled,
        whtRate,
      });

      const candidateProjId =
        typeof d.projectId === "string" ? d.projectId.trim() : "";
      const candidateContactId =
        typeof d.contactId === "string" ? d.contactId.trim() : "";
      const candidateParentId =
        typeof d.parentDocId === "string" ? d.parentDocId.trim() : "";
      const candidateRootQtId =
        typeof d.rootQtId === "string" ? d.rootQtId.trim() : "";

      const [projRow, contactRow, parentRow, rootRow] = await Promise.all([
        candidateProjId
          ? prisma.erpSyncProject.findUnique({
              where: { id: candidateProjId },
              select: { id: true },
            })
          : Promise.resolve(null),
        candidateContactId
          ? prisma.erpContact.findUnique({
              where: { id: candidateContactId },
              select: { id: true },
            })
          : Promise.resolve(null),
        candidateParentId
          ? prisma.erpDocument.findUnique({
              where: { id: candidateParentId },
              select: { id: true },
            })
          : Promise.resolve(null),
        candidateRootQtId
          ? prisma.erpDocument.findUnique({
              where: { id: candidateRootQtId },
              select: { id: true },
            })
          : Promise.resolve(null),
      ]);

      const rawStatus = String(d.status ?? "PENDING").trim().toUpperCase();
      const status = ALLOWED_DOC_STATUSES.has(rawStatus)
        ? rawStatus
        : "PENDING";
      const baseCandidateNum =
        String(d.docNumber ?? existing?.docNumber ?? "").trim() ||
        `${docType}-${Date.now().toString(36).toUpperCase()}`;

      const saved = await prisma.$transaction(async (tx) => {
        let finalDocNumber = baseCandidateNum;
        for (let attempt = 0; attempt < 10; attempt++) {
          const conflict = await tx.erpDocument.findUnique({
            where: { docNumber: finalDocNumber },
            select: { id: true },
          });
          if (!conflict || conflict.id === docId) break;
          finalDocNumber =
            attempt === 0
              ? `${baseCandidateNum}-${docId.slice(-4).toUpperCase()}`
              : `${baseCandidateNum}-${docId.slice(-4).toUpperCase()}-${attempt}`;
        }

        const docData = {
          docType,
          docNumber: finalDocNumber,
          status,
          issueDate,
          dueDate,
          referenceNo: String(d.referenceNo ?? ""),
          parentDocId: parentRow?.id ?? null,
          rootQtId: rootRow?.id ?? null,
          projectId: projRow?.id ?? null,
          contactId: contactRow?.id ?? null,
          customerName,
          customerTaxId: String(d.customerTaxId ?? ""),
          customerBranch: String(d.customerBranch ?? "สำนักงานใหญ่"),
          customerAddress: String(d.customerAddress ?? ""),
          customerPhone: String(d.customerPhone ?? ""),
          projectName: String(d.projectName ?? ""),
          installmentNo: parseOptionalPositiveInt(d.installmentNo),
          installmentTotal: parseOptionalPositiveInt(d.installmentTotal),
          installmentLabel: String(d.installmentLabel ?? ""),
          installmentPercent: parseOptionalNonNegativeFloat(
            d.installmentPercent
          ),
          vatMode,
          vatRate,
          discountType,
          discountValue,
          discountAmount: calc.discountAmount,
          subtotal: calc.subtotal,
          afterDiscount: calc.afterDiscount,
          priceBeforeVat: calc.priceBeforeVat,
          vatAmount: calc.vatAmount,
          grandTotal: calc.grandTotal,
          whtEnabled,
          whtRate,
          whtAmount: calc.whtAmount,
          netPayable: calc.netPayable,
          paidAmount: Math.max(0, parseFiniteNumber(d.paidAmount, 0)),
          bahtText: calc.bahtText,
          showStamp: d.showStamp !== false,
          notes: String(d.notes ?? ""),
          paymentTerms: String(d.paymentTerms ?? ""),
          internalRemark: String(d.internalRemark ?? ""),
          deletedAt: null,
        };

        const upserted = await tx.erpDocument.upsert({
          where: { id: docId },
          create: { id: docId, ...docData, createdById: auth.user.id },
          update: docData,
          select: {
            id: true,
            docType: true,
            docNumber: true,
            customerName: true,
            projectName: true,
            grandTotal: true,
          },
        });

        await tx.erpDocumentItem.deleteMany({ where: { documentId: docId } });
        await tx.erpDocumentItem.createMany({
          data: docItems.map((it, idx) => ({
            documentId: docId,
            sortOrder: idx,
            itemCode: it.itemCode,
            description: it.description,
            subText: it.subText,
            imageUrl: it.imageUrl,
            quantity: it.quantity,
            unit: it.unit,
            unitPrice: it.unitPrice,
            discount: it.discount,
            lineTotal: calc.itemTotals[idx] ?? 0,
          })),
        });

        return upserted;
      });

      return NextResponse.json(
        buildDocShareResponse(request, saved, companyName)
      );
    }

    // Mode A (Default): APK Calculator / Project SavedQuotation -> Public A4 ErpDocument
    if (kind !== "saved_quotation") {
      return NextResponse.json(
        { error: `ไม่รองรับประเภทคำขอ (${kind})` },
        { status: 400 }
      );
    }

    const rawShareId = String(body.shareDocId ?? "").trim();
    const shareDocId = SHARE_QT_ID_RE.test(rawShareId)
      ? rawShareId
      : `qts_${crypto.randomUUID().replace(/-/g, "").slice(0, 20)}`;

    const customerName =
      String(body.customerName ?? "").trim() || "ลูกค้าทั่วไป";
    const customerEntityType = String(body.customerEntityType ?? "")
      .trim()
      .toUpperCase();
    const customerTaxId = String(body.customerTaxId ?? "").trim();
    const rawCustomerBranch = String(body.customerBranch ?? "").trim();
    const customerBranch =
      customerEntityType === "INDIVIDUAL" && !rawCustomerBranch
        ? ""
        : rawCustomerBranch ||
          (customerTaxId ? "สำนักงานใหญ่" : "");
    const rawAddr = String(body.customerAddress ?? "").trim();
    const postalCode = String(body.customerPostalCode ?? "").trim();
    const customerAddress =
      postalCode && rawAddr && !rawAddr.endsWith(postalCode)
        ? `${rawAddr} ${postalCode}`
        : rawAddr || postalCode;
    const contactPerson = String(body.customerContactPerson ?? "").trim();
    const contactPhone = String(
      body.customerContact ?? body.customerPhone ?? ""
    ).trim();
    const contactEmail = String(body.customerEmail ?? "").trim();
    const customerPhone = [
      contactPerson ? `ผู้ติดต่อ: ${contactPerson}` : "",
      contactPhone,
      contactEmail ? `อีเมล: ${contactEmail}` : "",
    ]
      .filter(Boolean)
      .join(" · ");
    const projectNameRaw = String(body.projectName ?? "").trim();
    const projectLocation = String(body.projectLocation ?? "").trim();
    const projectName =
      projectLocation && !projectNameRaw.includes(projectLocation)
        ? [projectNameRaw, `(${projectLocation})`].filter(Boolean).join(" ")
        : projectNameRaw;

    const issueDate = normalizeDocDateIso(body.issueDate, todayBangkokIso());
    const dueDate = normalizeDocDateIso(
      body.validUntil ?? body.dueDate,
      ""
    );
    const revisionTag = String(body.revisionTag ?? "").trim();
    const mode = body.mode === "LUMP_SUM" ? "LUMP_SUM" : "ITEMIZED";
    const rawLines = Array.isArray(body.lines)
      ? body.lines.filter(isPlainObject)
      : [];

    const vatEnabled = Boolean(body.vatEnabled);
    const vatMode = vatEnabled ? "EXCLUDE_VAT" : "NO_VAT";
    const vatRate = 7;
    const discountValue = round2(
      Math.max(0, parseFiniteNumber(body.discount, 0))
    );
    const lumpSumPrice = round2(
      Math.max(
        0,
        parseFiniteNumber(body.lumpSumPrice ?? body.subtotal, 0)
      )
    );

    const docItems: Array<{
      itemCode: string;
      description: string;
      subText: string;
      imageUrl: string;
      quantity: number;
      unit: string;
      unitPrice: number;
      discount: number;
    }> = [];

    if (mode === "LUMP_SUM") {
      docItems.push({
        itemCode: "JOB-01",
        description: projectNameRaw
          ? `เหมางานผลิตและติดตั้งชุดกระจกอลูมิเนียม — ${projectNameRaw}`
          : "เหมางานผลิตและติดตั้งชุดกระจกอลูมิเนียมทั้งโครงการ",
        subText:
          rawLines.length > 0
            ? `ราคารวมทั้งโครงการตามรายละเอียดชุดบาน ${rawLines.length} รายการด้านล่าง`
            : "",
        imageUrl: "",
        quantity: 1,
        unit: "งาน",
        unitPrice: lumpSumPrice,
        discount: 0,
      });

      rawLines.forEach((line, idx) => {
        const label =
          String(line.label ?? "").trim() || `รายการบานที่ ${idx + 1}`;
        const subtitle = String(line.subtitle ?? "").trim();
        const sizeText = String(line.sizeText ?? "").trim();
        const patternId =
          typeof line.patternId === "string" ? line.patternId.trim() : "";
        const rawImg =
          typeof line.imageAssetPath === "string"
            ? line.imageAssetPath.trim()
            : "";
        const imageUrl =
          normalizeWebImageUrl(rawImg) || resolveWebPatternImage(patternId);
        const qty = Math.max(1, Math.round(parseFiniteNumber(line.qty, 1)));
        const subParts = [
          sizeText
            ? sizeText.startsWith("ขนาด")
              ? sizeText
              : `ขนาด: ${sizeText}`
            : "",
          subtitle,
          "(รวมในราคาเหมาโครงการ)",
        ].filter(Boolean);

        docItems.push({
          itemCode: `W${String(idx + 1).padStart(2, "0")}`,
          description: label,
          subText: subParts.join(" · "),
          imageUrl,
          quantity: qty,
          unit: "ชุด",
          unitPrice: 0,
          discount: 0,
        });
      });
    } else if (rawLines.length > 0) {
      rawLines.forEach((line, idx) => {
        const label =
          String(line.label ?? "").trim() || `รายการบานที่ ${idx + 1}`;
        const subtitle = String(line.subtitle ?? "").trim();
        const sizeText = String(line.sizeText ?? "").trim();
        const patternId =
          typeof line.patternId === "string" ? line.patternId.trim() : "";
        const rawImg =
          typeof line.imageAssetPath === "string"
            ? line.imageAssetPath.trim()
            : "";
        const imageUrl =
          normalizeWebImageUrl(rawImg) || resolveWebPatternImage(patternId);
        const qty = Math.max(1, Math.round(parseFiniteNumber(line.qty, 1)));
        const unitPrice = round2(
          Math.max(0, parseFiniteNumber(line.unitPrice, 0))
        );
        const subParts = [
          sizeText
            ? sizeText.startsWith("ขนาด")
              ? sizeText
              : `ขนาด: ${sizeText}`
            : "",
          subtitle,
        ].filter(Boolean);

        docItems.push({
          itemCode: `W${String(idx + 1).padStart(2, "0")}`,
          description: label,
          subText: subParts.join(" · "),
          imageUrl,
          quantity: qty,
          unit: "ชุด",
          unitPrice,
          discount: 0,
        });
      });
    } else {
      docItems.push({
        itemCode: "JOB-01",
        description: projectNameRaw
          ? `งานผลิตและติดตั้งชุดกระจกอลูมิเนียม — ${projectNameRaw}`
          : "งานผลิตและติดตั้งชุดกระจกอลูมิเนียม",
        subText: "",
        imageUrl: "",
        quantity: 1,
        unit: "งาน",
        unitPrice: round2(Math.max(0, parseFiniteNumber(body.subtotal, 0))),
        discount: 0,
      });
    }

    const calc = calculateDocumentTotals({
      items: docItems,
      vatMode,
      vatRate,
      discountType: "AMOUNT",
      discountValue,
      whtEnabled: false,
      whtRate: 3,
    });

    const paymentTermsRaw = String(body.paymentTerms ?? "").trim();
    const leadTime = String(body.leadTime ?? "").trim();
    const warranty = String(body.warranty ?? "").trim();
    const remarks = String(body.remarks ?? "").trim();

    const paymentTermsLines = [
      paymentTermsRaw,
      leadTime ? `ระยะเวลาดำเนินการ/ติดตั้ง: ${leadTime}` : "",
      warranty ? `การรับประกันผลงาน: ${warranty}` : "",
    ].filter(Boolean);
    const paymentTerms = paymentTermsLines.join("\n");

    const projectCloudId =
      typeof body.projectCloudId === "string"
        ? body.projectCloudId.trim()
        : "";
    const existingProject = projectCloudId
      ? await prisma.erpSyncProject.findUnique({
          where: { id: projectCloudId },
          select: { id: true },
        })
      : null;

    const requestedQtNumber =
      String(body.qtNumber ?? "").trim() ||
      `QT-${shareDocId.slice(-6).toUpperCase()}`;

    const saved = await prisma.$transaction(async (tx) => {
      const existingDoc = await tx.erpDocument.findUnique({
        where: { id: shareDocId },
        select: { id: true, status: true, paidAmount: true },
      });

      let finalDocNumber = requestedQtNumber;
      for (let attempt = 0; attempt < 10; attempt++) {
        const conflict = await tx.erpDocument.findUnique({
          where: { docNumber: finalDocNumber },
          select: { id: true },
        });
        if (!conflict || conflict.id === shareDocId) break;
        finalDocNumber =
          attempt === 0
            ? `${requestedQtNumber}-${shareDocId.slice(-4).toUpperCase()}`
            : `${requestedQtNumber}-${shareDocId.slice(-4).toUpperCase()}-${attempt}`;
      }

      const preservedStatus =
        existingDoc &&
        existingDoc.status !== "CANCELLED" &&
        ALLOWED_DOC_STATUSES.has(existingDoc.status)
          ? existingDoc.status
          : "PENDING";

      const docData = {
        docType: "QT",
        docNumber: finalDocNumber,
        status: preservedStatus,
        issueDate,
        dueDate,
        referenceNo: revisionTag,
        projectId: existingProject?.id ?? null,
        customerName,
        customerTaxId,
        customerBranch,
        customerAddress,
        customerPhone,
        projectName,
        vatMode,
        vatRate,
        discountType: "AMOUNT",
        discountValue,
        discountAmount: calc.discountAmount,
        subtotal: calc.subtotal,
        afterDiscount: calc.afterDiscount,
        priceBeforeVat: calc.priceBeforeVat,
        vatAmount: calc.vatAmount,
        grandTotal: calc.grandTotal,
        whtEnabled: false,
        whtRate: 3,
        whtAmount: 0,
        netPayable: calc.netPayable,
        paidAmount: existingDoc?.paidAmount ?? 0,
        bahtText: calc.bahtText,
        showStamp: true,
        notes: remarks,
        paymentTerms,
        internalRemark: "แชร์ลิงก์ใบเสนอราคาจากแอป Akkaraphon Toolkit",
        deletedAt: null,
      };

      const upserted = await tx.erpDocument.upsert({
        where: { id: shareDocId },
        create: { id: shareDocId, ...docData, createdById: auth.user.id },
        update: docData,
        select: {
          id: true,
          docType: true,
          docNumber: true,
          customerName: true,
          projectName: true,
          grandTotal: true,
        },
      });

      await tx.erpDocumentItem.deleteMany({
        where: { documentId: shareDocId },
      });
      await tx.erpDocumentItem.createMany({
        data: docItems.map((it, idx) => ({
          documentId: shareDocId,
          sortOrder: idx,
          itemCode: it.itemCode,
          description: it.description,
          subText: it.subText,
          imageUrl: it.imageUrl,
          quantity: it.quantity,
          unit: it.unit,
          unitPrice: it.unitPrice,
          discount: it.discount,
          lineTotal: calc.itemTotals[idx] ?? 0,
        })),
      });

      return upserted;
    });

    return NextResponse.json(
      buildDocShareResponse(request, saved, companyName)
    );
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err);
    if (mapped) return mapped;
    return NextResponse.json(
      { error: "เกิดข้อผิดพลาดในการสร้างลิงก์แชร์ใบเสนอราคา" },
      { status: 500 }
    );
  }
}
