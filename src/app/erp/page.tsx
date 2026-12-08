import Link from "next/link";
import prisma from "@/lib/prisma";
import { getCurrentUser } from "@/lib/auth";
import {
  calculateOpenReceivables,
  deduplicateSalesRevenueDocs,
  formatMoney,
  formatThaiDate,
  round2,
} from "@/lib/erp-calc";
import { DOC_STATUS_META, DOC_TYPE_META } from "@/components/erp/erp-labels";
import {
  FolderKanban,
  FileText,
  Receipt,
  Wallet,
  Plus,
  Wrench,
  ArrowRight,
  CheckCircle2,
  Clock,
  Boxes,
  AlertTriangle,
} from "lucide-react";
import { ensureHardwareInventorySeeded, isLowStockItem } from "@/lib/erp-inventory";
import { currentBangkokYearMonth } from "@/lib/bangkok-date";

export const dynamic = "force-dynamic";

export default async function ErpDashboardPage() {
  const user = await getCurrentUser();
  const { ym: monthPrefix } = currentBangkokYearMonth();

  const canOffice = user?.role === "OWNER" || user?.role === "OFFICE";
  const canPayroll = user?.role === "OWNER" || (user?.role === "OFFICE" && user?.canViewPayroll);

  await ensureHardwareInventorySeeded();

  const [projects, monthSalesDocs, receivableDocs, activePendingList, monthExpenses, latestPayroll, inventorySnapshot] =
    await Promise.all([
      prisma.erpSyncProject.findMany({
        where: { deletedAt: null },
        orderBy: { updatedAt: "desc" },
        take: 6,
      }),
      canOffice
        ? prisma.erpDocument.findMany({
            where: {
              deletedAt: null,
              status: { not: "CANCELLED" },
              docType: { in: ["TIV", "RC", "CN", "DN"] },
              issueDate: { startsWith: monthPrefix },
            },
            select: {
              id: true,
              docType: true,
              status: true,
              parentDocId: true,
              priceBeforeVat: true,
              vatAmount: true,
              grandTotal: true,
              paidAmount: true,
            },
          })
        : [],
      canOffice
        ? prisma.erpDocument.findMany({
            where: {
              deletedAt: null,
              docType: { in: ["BL", "TIV", "RC"] },
              status: { not: "CANCELLED" },
            },
            select: {
              id: true,
              docType: true,
              status: true,
              parentDocId: true,
              priceBeforeVat: true,
              vatAmount: true,
              grandTotal: true,
              paidAmount: true,
            },
          })
        : [],
      canOffice
        ? prisma.erpDocument.findMany({
            where: {
              deletedAt: null,
              docType: { in: ["QT", "BL", "TIV"] },
              status: { in: ["PENDING", "PARTIAL", "APPROVED"] },
            },
            orderBy: { updatedAt: "desc" },
            take: 6,
          })
        : [],
      canOffice
        ? prisma.erpExpense.findMany({
            where: {
              deletedAt: null,
              status: { not: "CANCELLED" },
              expenseDate: { startsWith: monthPrefix },
            },
            select: { totalAmount: true },
          })
        : [],
      canPayroll
        ? prisma.erpPayrollRun.findFirst({
            where: { deletedAt: null },
            orderBy: { periodStart: "desc" },
            include: { _count: { select: { items: true } } },
          })
        : null,
      prisma.erpInventoryItem.findMany({
        where: { deletedAt: null, isActive: true },
        select: { qtyOnHand: true, minStock: true, unitCost: true },
      }),
    ]);

  const invTotalCount = inventorySnapshot.length;
  const invLowCount = inventorySnapshot.filter((it) => isLowStockItem(it)).length;
  const invValuation = canOffice
    ? round2(
        inventorySnapshot.reduce(
          (acc, it) => acc + (it.qtyOnHand > 0 ? it.qtyOnHand * it.unitCost : 0),
          0
        )
      )
    : 0;

  // Exclude cross-month child RCs whose parent TIV was issued in an earlier month
  const rcParentIds = monthSalesDocs
    .filter((d) => d.docType === "RC" && d.parentDocId)
    .map((d) => d.parentDocId as string);
  const externalTivParents =
    canOffice && rcParentIds.length > 0
      ? await prisma.erpDocument.findMany({
          where: {
            id: { in: rcParentIds },
            docType: "TIV",
            deletedAt: null,
            status: { not: "CANCELLED" },
          },
          select: { id: true },
        })
      : [];
  const externalTivSet = new Set(externalTivParents.map((p) => p.id));

  const dedupMonthSales = deduplicateSalesRevenueDocs(monthSalesDocs).filter(
    (d) => !(d.docType === "RC" && d.parentDocId && externalTivSet.has(d.parentDocId))
  );
  const monthRevenue = round2(
    dedupMonthSales.reduce((acc, d) => acc + (d.docType === "CN" ? -1 : 1) * d.grandTotal, 0)
  );
  const monthExpenseTotal = monthExpenses.reduce((acc, e) => acc + e.totalAmount, 0);
  const openReceivables = calculateOpenReceivables(receivableDocs);

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">
            สวัสดี, {user?.displayName || "ผู้ใช้งาน"}
          </h1>
          <p className="text-sm text-slate-500">
            ศูนย์บริหารงานออนไลน์ บริษัท อัครพลกระจกอลูมิเนียม จำกัด (ซิงค์เรียลไทม์กับแอป Android)
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {canOffice && (
            <Link
              href="/erp/sales/new?type=QT"
              className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
            >
              <Plus className="w-4 h-4" />
              สร้างใบเสนอราคา (QT)
            </Link>
          )}
          {canOffice && (
            <Link
              href="/formula-studio"
              className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-white hover:bg-slate-100 border border-slate-300 text-slate-800 text-sm font-semibold"
            >
              <Wrench className="w-4 h-4 text-blue-700" />
              ปรับสูตรตัด (Cloud)
            </Link>
          )}
        </div>
      </div>

      {/* KPI Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-5 gap-4">
        <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold text-slate-500">โปรเจกต์ซิงค์จากหน้างาน</span>
            <FolderKanban className="w-5 h-5 text-blue-600" />
          </div>
          <p className="mt-2 text-2xl font-bold text-slate-900">{projects.length} งานล่าสุด</p>
          <Link href="/erp/projects" className="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline">
            {canOffice ? "เปิดดูและทำราคา" : "ดูแบบถอด / เบิกสต็อก"} <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        </div>

        {canOffice && (
          <>
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-slate-500">ยอดเอกสารขายเดือนนี้</span>
                <FileText className="w-5 h-5 text-emerald-600" />
              </div>
              <p className="mt-2 text-2xl font-bold text-slate-900">฿{formatMoney(monthRevenue)}</p>
              <p className="mt-1 text-xs text-slate-500">
                ค้างรับวางบิล/ใบกำกับ: ฿{formatMoney(openReceivables)}
              </p>
            </div>

            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-slate-500">ค่าใช้จ่ายเดือนนี้ (EXP)</span>
                <Receipt className="w-5 h-5 text-amber-600" />
              </div>
              <p className="mt-2 text-2xl font-bold text-slate-900">฿{formatMoney(monthExpenseTotal)}</p>
              <Link href="/erp/expenses" className="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline">
                บันทึกค่าใช้จ่าย / 50 ทวิ <ArrowRight className="w-3.5 h-3.5" />
              </Link>
            </div>
          </>
        )}

        {canPayroll && (
          <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-500">รอบค่าแรงลูกน้องล่าสุด</span>
              <Wallet className="w-5 h-5 text-indigo-600" />
            </div>
            <p className="mt-2 text-2xl font-bold text-slate-900">
              {latestPayroll ? `฿${formatMoney(latestPayroll.totalNetPay)}` : "ยังไม่มีรอบจ่าย"}
            </p>
            <p className="mt-1 text-xs text-slate-500 truncate">
              {latestPayroll
                ? `${latestPayroll.title} (${latestPayroll._count.items} คน)`
                : "พร้อมเริ่มรอบจ่าย 11–25 / 26–10"}
            </p>
          </div>
        )}

        <div
          className={`rounded-2xl border p-5 shadow-xs ${
            invLowCount > 0 ? "bg-amber-50/70 border-amber-300" : "bg-white border-slate-200"
          }`}
        >
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold text-slate-600">คลังสต็อกอุปกรณ์</span>
            {invLowCount > 0 ? (
              <AlertTriangle className="w-5 h-5 text-amber-600" />
            ) : (
              <Boxes className="w-5 h-5 text-blue-600" />
            )}
          </div>
          <p className="mt-2 text-2xl font-bold text-slate-900 font-sans tabular-nums">
            {invTotalCount} รายการ
          </p>
          <p className="mt-1 text-xs text-slate-600 font-sans tabular-nums">
            {invLowCount > 0 ? (
              <span className="font-bold text-amber-800">ใกล้หมด/ติดลบ {invLowCount} รายการ</span>
            ) : canOffice ? (
              `มูลค่าสต็อก ฿${formatMoney(invValuation)}`
            ) : (
              "ตรวจสอบยอดคงเหลือ / เบิกหน้างาน"
            )}
          </p>
          <Link
            href="/erp/inventory"
            className="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-blue-700 hover:underline"
          >
            จัดการคลังอุปกรณ์ <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        </div>
      </div>

      {/* 2-Column Activity */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Synced Projects */}
        <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
          <div className="px-5 py-4 border-b border-slate-100 flex items-center justify-between">
            <h2 className="font-bold text-slate-900 text-sm flex items-center gap-2">
              <FolderKanban className="w-4 h-4 text-blue-600" />
              โปรเจกต์ถอดแบบล่าสุด (APK ↔ PC)
            </h2>
            <Link href="/erp/projects" className="text-xs font-semibold text-blue-700 hover:underline">
              ดูทั้งหมด
            </Link>
          </div>
          {projects.length === 0 ? (
            <div className="p-8 text-center text-sm text-slate-500">
              ยังไม่มีโปรเจกต์ที่ซิงค์เข้ามา — เมื่อช่างบันทึกงานในแอป APK แล้วกดซิงค์ งานจะขึ้นที่นี่ทันที
            </div>
          ) : (
            <div className="divide-y divide-slate-100">
              {projects.map((p) => (
                <Link
                  key={p.id}
                  href={`/erp/projects/${p.id}`}
                  className="flex items-center justify-between gap-3 px-5 py-3.5 hover:bg-slate-50 transition-colors"
                >
                  <div className="min-w-0">
                    <p className="font-semibold text-sm text-slate-900 truncate">{p.name}</p>
                    <p className="text-xs text-slate-500 truncate">
                      {p.customerName || "ยังไม่ระบุลูกค้า"} · อัปเดต {p.updatedAt.toLocaleDateString("th-TH", { timeZone: "Asia/Bangkok" })}
                    </p>
                  </div>
                  <div className="text-right shrink-0">
                    {canOffice && (
                      <p className="text-sm font-bold text-blue-700">฿{formatMoney(p.grandTotal)}</p>
                    )}
                    <span className="text-[11px] font-semibold px-2 py-0.5 rounded-full bg-slate-100 text-slate-600">
                      {p.status}
                    </span>
                  </div>
                </Link>
              ))}
            </div>
          )}
        </div>

        {/* Active Sales Docs */}
        {canOffice && (
          <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
            <div className="px-5 py-4 border-b border-slate-100 flex items-center justify-between">
              <h2 className="font-bold text-slate-900 text-sm flex items-center gap-2">
                <Clock className="w-4 h-4 text-amber-600" />
                เอกสารขายรอดำเนินการ / แบ่งจ่าย
              </h2>
              <Link href="/erp/sales" className="text-xs font-semibold text-blue-700 hover:underline">
                จัดการทั้งหมด
              </Link>
            </div>
            {activePendingList.length === 0 ? (
              <div className="p-8 text-center text-sm text-slate-500 flex flex-col items-center gap-2">
                <CheckCircle2 className="w-6 h-6 text-emerald-500" />
                ไม่มีเอกสารค้างดำเนินการ
              </div>
            ) : (
              <div className="divide-y divide-slate-100">
                {activePendingList.map((doc) => {
                  const typeMeta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
                  const statusMeta = DOC_STATUS_META[doc.status] ?? DOC_STATUS_META.PENDING;
                  return (
                    <Link
                      key={doc.id}
                      href={`/erp/sales/${doc.id}`}
                      className="flex items-center justify-between gap-3 px-5 py-3.5 hover:bg-slate-50 transition-colors"
                    >
                      <div className="min-w-0">
                        <div className="flex items-center gap-2">
                          <span className={`text-[10px] font-bold px-2 py-0.5 rounded border ${typeMeta.badgeClass}`}>
                            {doc.docNumber}
                          </span>
                          <span className={`text-[10px] font-semibold px-2 py-0.5 rounded-full ${statusMeta.badgeClass}`}>
                            {statusMeta.label}
                          </span>
                        </div>
                        <p className="mt-1 text-sm font-semibold text-slate-900 truncate">
                          {doc.customerName}
                        </p>
                        <p className="text-xs text-slate-500 truncate">
                          {formatThaiDate(doc.issueDate)} {doc.projectName ? `· ${doc.projectName}` : ""}
                        </p>
                      </div>
                      <div className="text-right shrink-0">
                        <p className="text-sm font-bold text-slate-900">฿{formatMoney(doc.grandTotal)}</p>
                        {doc.paidAmount > 0 && (
                          <p className="text-[11px] text-emerald-700">
                            รับแล้ว ฿{formatMoney(doc.paidAmount)}
                          </p>
                        )}
                      </div>
                    </Link>
                  );
                })}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
