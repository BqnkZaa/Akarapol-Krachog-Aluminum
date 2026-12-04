/**
 * prisma/seed-erp.ts
 * Idempotent seed for Akkaraphon Online ERP (Phase 2 v0.2.0).
 * - Creates default company profile for บริษัท อัครพลกระจกอลูมิเนียม จำกัด
 * - Creates default OWNER account (admin@akkaraphon.local) only if no OWNER exists yet
 */

import "dotenv/config";
import prisma from "../src/lib/prisma";
import { hashPassword } from "../src/lib/auth";

async function main() {
  const company = await prisma.erpCompanyProfile.upsert({
    where: { id: "default" },
    create: {
      id: "default",
      nameTh: "บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
      nameEn: "AKARAPOL KRACHOG ALUMINUM CO., LTD.",
      branchName: "สำนักงานใหญ่",
      taxId: "0135565024403",
      addressTh: "43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170",
      addressEn: "43/19 Moo 3, Bueng Ka Sam, Nong Suea, Pathum Thani 12170, Thailand",
      phone: "",
      email: "",
      logoUrl: "/downloads/app-logo-3d.png",
      defaultVatMode: "EXCLUDE_VAT",
      defaultVatRate: 7,
      defaultWhtRate: 3,
      ssoRatePercent: 5,
      ssoMonthlyCap: 750,
      defaultDocNote: "ยืนราคา 30 วัน นับจากวันที่เสนอราคา",
      defaultPayTerms: "มัดจำ 50% ก่อนผลิต ส่วนที่เหลือชำระวันส่งมอบงาน",
      endTrimMm: 40,
    },
    update: {},
  });

  const existingOwner = await prisma.erpUser.findFirst({
    where: { role: "OWNER" },
  });

  if (!existingOwner) {
    const email = (process.env.ERP_SEED_EMAIL || "admin@akkaraphon.local").toLowerCase().trim();
    const password = process.env.ERP_SEED_PASSWORD || "Akkaraphon2026!";
    const created = await prisma.erpUser.create({
      data: {
        email,
        displayName: "ผู้ดูแลระบบ (เจ้าของกิจการ)",
        passwordHash: hashPassword(password),
        role: "OWNER",
        canViewPayroll: true,
        isActive: true,
      },
    });
    console.log(`[seed-erp] Created initial OWNER account: ${created.email}`);
  } else {
    console.log(`[seed-erp] Existing OWNER found (${existingOwner.email}); skipping default owner creation.`);
  }

  console.log(`[seed-erp] Company profile ready: ${company.nameTh} (Tax ID: ${company.taxId})`);
}

main()
  .catch((err) => {
    console.error("[seed-erp] Error:", err);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
