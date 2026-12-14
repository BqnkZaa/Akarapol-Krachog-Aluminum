"use client";

import { createContext, useContext, useState } from "react";
import Link from "next/link";
import Image from "next/image";
import { usePathname, useRouter } from "next/navigation";
import {
  LayoutDashboard,
  FolderKanban,
  FileText,
  Users,
  Wallet,
  ShoppingCart,
  Receipt,
  FileCheck2,
  BarChart3,
  Wrench,
  Settings,
  Smartphone,
  LogOut,
  Menu,
  X,
  Contact,
  Tag,
  ShieldAlert,
  Boxes,
  Hammer,
} from "lucide-react";

export interface ErpShellUser {
  id: string;
  email: string;
  displayName: string;
  role: "OWNER" | "OFFICE" | "STAFF";
  canViewPayroll: boolean;
}

const ErpUserContext = createContext<ErpShellUser | null>(null);

export function useErpUser(): ErpShellUser | null {
  return useContext(ErpUserContext);
}

interface NavGroup {
  title: string;
  items: {
    href: string;
    label: string;
    staffLabel?: string;
    icon: React.ElementType;
    exact?: boolean;
    roles?: ("OWNER" | "OFFICE" | "STAFF")[];
    requirePayroll?: boolean;
  }[];
}

const NAV_GROUPS: NavGroup[] = [
  {
    title: "ภาพรวม & งานหน้างาน",
    items: [
      { href: "/erp", label: "ภาพรวมกิจการ", icon: LayoutDashboard, exact: true },
      { href: "/erp/projects", label: "โปรเจกต์ & ทำราคา", staffLabel: "โปรเจกต์หน้างาน", icon: FolderKanban },
      { href: "/erp/inventory", label: "คลังสต็อกอุปกรณ์ (แยกสี)", icon: Boxes },
      { href: "/erp/tools", label: "สต๊อกเครื่องมือ & เบิกใช้", icon: Hammer },
      { href: "/erp/prices", label: "ราคาวัสดุคลาวด์ (ซิงค์ APK)", icon: Tag, roles: ["OWNER", "OFFICE"] },
      { href: "/formula-studio", label: "ปรับสูตรตัด (Cloud Studio)", icon: Wrench, roles: ["OWNER", "OFFICE"] },
    ],
  },
  {
    title: "งานขาย & เอกสารบัญชี",
    items: [
      { href: "/erp/sales", label: "เอกสารขาย (QT/BL/TIV/RC)", icon: FileText, roles: ["OWNER", "OFFICE"] },
      { href: "/erp/contacts", label: "ฐานข้อมูลลูกค้า / คู่ค้า", icon: Contact, roles: ["OWNER", "OFFICE"] },
      { href: "/erp/po", label: "ใบสั่งซื้อ (PO)", icon: ShoppingCart, roles: ["OWNER", "OFFICE"] },
      { href: "/erp/expenses", label: "บันทึกค่าใช้จ่าย (EXP)", icon: Receipt, roles: ["OWNER", "OFFICE"] },
      { href: "/erp/wht", label: "หนังสือรับรอง 50 ทวิ", icon: FileCheck2, roles: ["OWNER", "OFFICE"] },
    ],
  },
  {
    title: "ค่าแรงลูกน้อง (Payroll)",
    items: [
      { href: "/erp/payroll/runs", label: "รอบจ่ายค่าแรงครึ่งเดือน", icon: Wallet, requirePayroll: true },
      { href: "/erp/payroll/employees", label: "ทะเบียนช่าง / พนักงาน", icon: Users, requirePayroll: true },
    ],
  },
  {
    title: "รายงาน & ตั้งค่า",
    items: [
      { href: "/erp/reports", label: "รายงานส่งสำนักงานบัญชี", icon: BarChart3, roles: ["OWNER", "OFFICE"] },
      { href: "/erp/settings", label: "ตั้งค่าบริษัท & บัญชีผู้ใช้", icon: Settings, roles: ["OWNER"] },
      { href: "/download", label: "ดาวน์โหลดแอป Android (.apk)", icon: Smartphone },
    ],
  },
];

const ROLE_LABELS: Record<string, { label: string; color: string }> = {
  OWNER: { label: "เจ้าของกิจการ", color: "bg-amber-100 text-amber-800 border-amber-200" },
  OFFICE: { label: "ออฟฟิศ / แอดมิน", color: "bg-blue-100 text-blue-800 border-blue-200" },
  STAFF: { label: "ช่างหน้างาน", color: "bg-slate-100 text-slate-700 border-slate-200" },
};

export default function ErpShell({
  user,
  companyName,
  children,
}: {
  user: ErpShellUser;
  companyName: string;
  children: React.ReactNode;
}) {
  const pathname = usePathname();
  const router = useRouter();
  const [mobileOpen, setMobileOpen] = useState(false);
  const [loggingOut, setLoggingOut] = useState(false);

  // Print routes render clean full-page A4 without chrome
  if (pathname?.startsWith("/erp/print/")) {
    return <ErpUserContext.Provider value={user}>{children}</ErpUserContext.Provider>;
  }

  // P0-4 RBAC Route Guard: show clear Thai access-denied view if user navigates directly to a restricted URL
  const isRouteDenied = (() => {
    if (!pathname) return false;
    if (pathname.startsWith("/erp/settings") && user.role !== "OWNER") return true;
    if (
      pathname.startsWith("/erp/payroll") &&
      !(user.role === "OWNER" || (user.role === "OFFICE" && user.canViewPayroll))
    ) {
      return true;
    }
    if (
      user.role === "STAFF" &&
      (pathname.startsWith("/erp/sales") ||
        pathname.startsWith("/erp/contacts") ||
        pathname.startsWith("/erp/po") ||
        pathname.startsWith("/erp/expenses") ||
        pathname.startsWith("/erp/wht") ||
        pathname.startsWith("/erp/reports") ||
        pathname.startsWith("/erp/prices"))
    ) {
      return true;
    }
    return false;
  })();

  async function handleLogout() {
    if (loggingOut) return;
    setLoggingOut(true);
    try {
      await fetch("/api/auth/logout", { method: "POST" });
      router.push("/login");
      router.refresh();
    } catch {
      // Allow retry if network fails
    } finally {
      setLoggingOut(false);
    }
  }

  const canAccess = (item: NavGroup["items"][number]) => {
    if (item.requirePayroll) {
      return user.role === "OWNER" || (user.role === "OFFICE" && user.canViewPayroll);
    }
    if (item.roles && !item.roles.includes(user.role)) return false;
    return true;
  };

  const isActive = (href: string, exact?: boolean) =>
    exact ? pathname === href : pathname === href || pathname?.startsWith(`${href}/`);

  const roleBadge = ROLE_LABELS[user.role] ?? ROLE_LABELS.STAFF;

  const sidebarBody = (
    <div className="flex flex-col h-full bg-slate-900 text-slate-100">
      {/* Brand header */}
      <div className="h-16 px-4 border-b border-slate-800 flex items-center justify-between gap-2 shrink-0">
        <Link href="/erp" className="flex items-center gap-2.5 min-w-0">
          <div className="w-9 h-9 rounded-lg bg-white p-0.5 shrink-0 overflow-hidden">
            <Image
              src="/downloads/app-logo-3d.png"
              alt="AP"
              width={36}
              height={36}
              className="w-full h-full object-contain rounded"
            />
          </div>
          <div className="min-w-0">
            <p className="text-sm font-bold text-white truncate leading-tight">
              อัครพล Online ERP
            </p>
            <p className="text-[11px] text-slate-400 truncate leading-tight">
              {companyName}
            </p>
          </div>
        </Link>
        <button
          type="button"
          onClick={() => setMobileOpen(false)}
          className="lg:hidden text-slate-400 hover:text-white p-1"
        >
          <X className="w-5 h-5" />
        </button>
      </div>

      {/* Nav links */}
      <nav className="flex-1 overflow-y-auto px-3 py-4 space-y-5">
        {NAV_GROUPS.map((group) => {
          const visibleItems = group.items.filter(canAccess);
          if (visibleItems.length === 0) return null;
          return (
            <div key={group.title}>
              <p className="px-3 mb-1.5 text-[10px] font-bold uppercase tracking-wider text-slate-500">
                {group.title}
              </p>
              <div className="space-y-0.5">
                {visibleItems.map((item) => {
                  const Icon = item.icon;
                  const active = isActive(item.href, item.exact);
                  return (
                    <Link
                      key={item.href}
                      href={item.href}
                      onClick={() => setMobileOpen(false)}
                      className={`flex items-center gap-2.5 px-3 py-2 rounded-xl text-sm font-medium transition-colors ${
                        active
                          ? "bg-blue-600 text-white shadow-md shadow-blue-950/50"
                          : "text-slate-300 hover:bg-slate-800 hover:text-white"
                      }`}
                    >
                      <Icon className="w-4 h-4 shrink-0" />
                      <span className="truncate">
                        {user.role === "STAFF" && item.staffLabel ? item.staffLabel : item.label}
                      </span>
                    </Link>
                  );
                })}
              </div>
            </div>
          );
        })}
      </nav>

      {/* User footer */}
      <div className="p-3 border-t border-slate-800 shrink-0 space-y-2">
        <div className="px-2.5 py-2 rounded-xl bg-slate-800/80">
          <p className="text-xs font-semibold text-white truncate">{user.displayName}</p>
          <p className="text-[11px] text-slate-400 truncate">{user.email}</p>
          <span
            className={`inline-block mt-1.5 text-[10px] font-semibold px-2 py-0.5 rounded-full border ${roleBadge.color}`}
          >
            {roleBadge.label}
          </span>
        </div>
        <button
          type="button"
          disabled={loggingOut}
          onClick={handleLogout}
          className="w-full flex items-center justify-center gap-2 px-3 py-2 rounded-xl text-xs font-semibold text-slate-300 hover:bg-red-950/60 hover:text-red-200 border border-slate-800 transition-colors"
        >
          <LogOut className="w-3.5 h-3.5" />
          {loggingOut ? "กำลังออกจากระบบ..." : "ออกจากระบบ"}
        </button>
      </div>
    </div>
  );

  return (
    <ErpUserContext.Provider value={user}>
    <div className="min-h-screen flex flex-col lg:flex-row print:block bg-slate-50 text-slate-900">
      {/* Mobile Header */}
      <div className="lg:hidden h-14 bg-slate-900 text-white px-4 flex items-center justify-between sticky top-0 z-40 print:hidden">
        <div className="flex items-center gap-2.5 min-w-0">
          <Image
            src="/downloads/app-logo-3d.png"
            alt="AP"
            width={28}
            height={28}
            className="w-7 h-7 rounded bg-white p-0.5"
          />
          <span className="font-bold text-sm truncate">อัครพล Online ERP</span>
        </div>
        <button
          type="button"
          onClick={() => setMobileOpen(true)}
          className="p-1.5 rounded-lg hover:bg-slate-800"
        >
          <Menu className="w-5 h-5" />
        </button>
      </div>

      {/* Mobile Drawer */}
      {mobileOpen && (
        <div
          className="fixed inset-0 bg-black/50 z-40 lg:hidden print:hidden"
          onClick={() => setMobileOpen(false)}
        />
      )}
      <aside
        className={`fixed inset-y-0 left-0 z-50 w-64 transform transition-transform duration-200 lg:relative lg:translate-x-0 print:hidden shrink-0 ${
          mobileOpen ? "translate-x-0" : "-translate-x-full"
        }`}
      >
        {sidebarBody}
      </aside>

      {/* Main Content */}
      <main className="flex-1 min-w-0 overflow-x-hidden print:overflow-visible">
        <div className="max-w-7xl mx-auto p-4 md:p-6 lg:p-8">
          {isRouteDenied ? (
            <div className="max-w-lg mx-auto mt-12 bg-white rounded-2xl border border-amber-200 p-8 text-center space-y-3 shadow-xs">
              <ShieldAlert className="w-10 h-10 text-amber-600 mx-auto" />
              <h1 className="text-lg font-bold text-slate-900">บัญชีนี้ไม่มีสิทธิ์เข้าถึงหน้านี้</h1>
              <p className="text-sm text-slate-600">
                สิทธิ์ปัจจุบันของคุณคือ <strong>{roleBadge.label}</strong> — หากต้องการเปิดสิทธิ์เพิ่มเติม กรุณาติดต่อบัญชีเจ้าของกิจการ (OWNER)
              </p>
              <div className="pt-2">
                <Link
                  href="/erp"
                  className="inline-flex items-center px-4 py-2 rounded-xl bg-blue-700 text-white text-sm font-semibold hover:bg-blue-800"
                >
                  กลับหน้าภาพรวมกิจการ
                </Link>
              </div>
            </div>
          ) : (
            children
          )}
        </div>
      </main>
    </div>
    </ErpUserContext.Provider>
  );
}
