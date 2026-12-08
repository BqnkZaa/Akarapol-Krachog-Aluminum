import { NextResponse } from "next/server";
import prisma from "@/lib/prisma";
import { logAudit, requireApiAuth } from "@/lib/auth";
import { mapPrismaErrorResponse, parseJsonBody } from "@/lib/erp-api-helpers";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireApiAuth(request);
  if (auth.error) return auth.error;

  const canOffice = auth.user.role === "OWNER" || auth.user.role === "OFFICE";

  const [formulaOverrides, customSystems, priceOverrides] = await Promise.all([
    prisma.erpFormulaOverride.findMany({ where: { deletedAt: null } }),
    prisma.erpCustomSystem.findMany({ where: { deletedAt: null }, orderBy: { updatedAt: "desc" } }),
    canOffice
      ? prisma.erpPriceOverride.findMany({ where: { deletedAt: null } })
      : Promise.resolve([]),
  ]);

  return NextResponse.json({
    serverTime: new Date().toISOString(),
    formulaOverrides: formulaOverrides.map((f) => ({
      patternId: f.patternId,
      formulaJson: f.formulaJson,
      updatedAt: f.updatedAt.toISOString(),
    })),
    customSystems: customSystems.map((s) => ({
      id: s.id,
      categoryId: s.categoryId,
      brandId: s.brandId,
      brandTitle: s.brandTitle,
      priceBrandKey: s.priceBrandKey,
      brandLogoPath: s.brandLogoPath,
      systemTitle: s.systemTitle,
      patternTitle: s.patternTitle,
      patternSubtitle: s.patternSubtitle,
      patternImagePath: s.patternImagePath,
      tableMode: s.tableMode,
      auxType: s.auxType,
      auxLabel: s.auxLabel,
      formulaJson: s.formulaJson,
      profileImagesJson: s.profileImagesJson,
      enabled: s.enabled,
      createdAt: s.createdAt.toISOString(),
      updatedAt: s.updatedAt.toISOString(),
    })),
    priceOverrides: priceOverrides.map((p) => ({
      key: p.key,
      kind: p.kind,
      payloadJson: p.payloadJson,
      updatedAt: p.updatedAt.toISOString(),
    })),
  });
}

export async function POST(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const parsed = await parseJsonBody(request);
  if (parsed.error) return parsed.error;
  const body = parsed.body;

  try {
    let formulaCount = 0;
    let systemCount = 0;
    let priceCount = 0;

    if (Array.isArray(body.formulaOverrides)) {
      for (const raw of body.formulaOverrides) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const f = raw as Record<string, unknown>;
        const patternId = String(f.patternId ?? "").trim();
        if (!patternId) continue;
        const deletedAt = f.deleted ? new Date() : null;
        await prisma.erpFormulaOverride.upsert({
          where: { patternId },
          create: {
            patternId,
            formulaJson: typeof f.formulaJson === "string" ? f.formulaJson : JSON.stringify(f.formulaJson ?? {}),
            updatedById: auth.user.id,
            deletedAt,
          },
          update: {
            formulaJson: typeof f.formulaJson === "string" ? f.formulaJson : JSON.stringify(f.formulaJson ?? {}),
            updatedById: auth.user.id,
            deletedAt,
          },
        });
        formulaCount++;
      }
    }

    if (Array.isArray(body.customSystems)) {
      for (const raw of body.customSystems) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const s = raw as Record<string, unknown>;
        const sysId = String(s.id ?? "").trim();
        if (!sysId) continue;
        const deletedAt = s.deleted ? new Date() : null;
        const formulaJson = typeof s.formulaJson === "string" ? s.formulaJson : JSON.stringify(s.formulaJson ?? {});
        const profileImagesJsonValue =
          s.profileImagesJson !== undefined
            ? typeof s.profileImagesJson === "string"
              ? s.profileImagesJson
              : JSON.stringify(s.profileImagesJson ?? {})
            : undefined;
        await prisma.erpCustomSystem.upsert({
          where: { id: sysId },
          create: {
            id: sysId,
            categoryId:
              typeof s.categoryId === "string" && s.categoryId.trim() && s.categoryId.trim() !== "custom"
                ? s.categoryId.trim()
                : "cat2_pattana",
            brandId: String(s.brandId ?? "custom"),
            brandTitle: String(s.brandTitle ?? "Custom"),
            priceBrandKey: String(s.priceBrandKey ?? "CUSTOM"),
            brandLogoPath: s.brandLogoPath ? String(s.brandLogoPath) : null,
            systemTitle: String(s.systemTitle ?? "ระบบกำหนดเอง"),
            patternTitle: String(s.patternTitle ?? "รูปแบบกำหนดเอง"),
            patternSubtitle: String(s.patternSubtitle ?? ""),
            patternImagePath: s.patternImagePath ? String(s.patternImagePath) : null,
            tableMode: String(s.tableMode ?? "standardMultiRow"),
            auxType: String(s.auxType ?? "none"),
            auxLabel: s.auxLabel ? String(s.auxLabel) : null,
            formulaJson,
            profileImagesJson: profileImagesJsonValue ?? "{}",
            enabled: s.enabled !== false,
            updatedById: auth.user.id,
            deletedAt,
          },
          update: {
            categoryId:
              typeof s.categoryId === "string" && s.categoryId.trim() && s.categoryId.trim() !== "custom"
                ? s.categoryId.trim()
                : "cat2_pattana",
            brandId: String(s.brandId ?? "custom"),
            brandTitle: String(s.brandTitle ?? "Custom"),
            priceBrandKey: String(s.priceBrandKey ?? "CUSTOM"),
            ...(s.brandLogoPath !== undefined && {
              brandLogoPath: s.brandLogoPath ? String(s.brandLogoPath) : null,
            }),
            systemTitle: String(s.systemTitle ?? "ระบบกำหนดเอง"),
            patternTitle: String(s.patternTitle ?? "รูปแบบกำหนดเอง"),
            patternSubtitle: String(s.patternSubtitle ?? ""),
            ...(s.patternImagePath !== undefined && {
              patternImagePath: s.patternImagePath ? String(s.patternImagePath) : null,
            }),
            tableMode: String(s.tableMode ?? "standardMultiRow"),
            auxType: String(s.auxType ?? "none"),
            auxLabel: s.auxLabel ? String(s.auxLabel) : null,
            formulaJson,
            ...(profileImagesJsonValue !== undefined && {
              profileImagesJson: profileImagesJsonValue,
            }),
            enabled: s.enabled !== false,
            updatedById: auth.user.id,
            deletedAt,
          },
        });
        systemCount++;
      }
    }

    if (Array.isArray(body.priceOverrides)) {
      for (const raw of body.priceOverrides) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
        const p = raw as Record<string, unknown>;
        const priceKey = String(p.key ?? "").trim();
        const priceKind = String(p.kind ?? "").trim();
        if (!priceKey || !priceKind) continue;
        const deletedAt = p.deleted ? new Date() : null;
        await prisma.erpPriceOverride.upsert({
          where: { key: priceKey },
          create: {
            key: priceKey,
            kind: priceKind,
            payloadJson: typeof p.payloadJson === "string" ? p.payloadJson : JSON.stringify(p.payloadJson ?? {}),
            updatedById: auth.user.id,
            deletedAt,
          },
          update: {
            kind: priceKind,
            payloadJson: typeof p.payloadJson === "string" ? p.payloadJson : JSON.stringify(p.payloadJson ?? {}),
            updatedById: auth.user.id,
            deletedAt,
          },
        });
        priceCount++;
      }
    }

    await logAudit(auth.user.id, "CLOUD_FORMULA_SYNC", "FORMULA_STUDIO", "batch", {
      formulaCount,
      systemCount,
      priceCount,
    });

    return NextResponse.json({
      ok: true,
      serverTime: new Date().toISOString(),
      saved: { formulaCount, systemCount, priceCount },
    });
  } catch (err) {
    const mapped = mapPrismaErrorResponse(err);
    if (mapped) return mapped;
    console.error("[api/erp/formulas] POST error:", err);
    return NextResponse.json({ error: "บันทึกสูตรขึ้นคลาวด์ไม่สำเร็จ" }, { status: 500 });
  }
}

export async function DELETE(request: Request) {
  const auth = await requireApiAuth(request, ["OWNER", "OFFICE"]);
  if (auth.error) return auth.error;

  const { searchParams } = new URL(request.url);
  const kind = searchParams.get("kind");
  const id = searchParams.get("id");
  if (!kind || !id) {
    return NextResponse.json({ error: "ระบุ kind และ id ไม่ครบ" }, { status: 400 });
  }

  const now = new Date();
  if (kind === "formula") {
    await prisma.erpFormulaOverride.updateMany({
      where: { patternId: id },
      data: { deletedAt: now, updatedById: auth.user.id },
    });
  } else if (kind === "system") {
    await prisma.erpCustomSystem.updateMany({
      where: { id },
      data: { deletedAt: now, updatedById: auth.user.id },
    });
  } else if (kind === "price") {
    await prisma.erpPriceOverride.updateMany({
      where: { key: id },
      data: { deletedAt: now, updatedById: auth.user.id },
    });
  } else {
    return NextResponse.json({ error: "kind ไม่ถูกต้อง" }, { status: 400 });
  }

  return NextResponse.json({ ok: true, serverTime: now.toISOString() });
}
