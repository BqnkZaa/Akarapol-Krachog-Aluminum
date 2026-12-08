"use client";

import { useEffect, useState } from "react";
import { Building2, Users, Plus, Save, Trash2, Shield, CheckCircle2, KeyRound, Percent } from "lucide-react";
import {
  KNOWN_PROFILE_DISCOUNT_BRANDS,
  parseProfileDiscountsJson,
  round2,
} from "@/lib/erp-calc";
import { useErpUser } from "@/components/erp/ErpShell";

const PROFILE_BRAND_LABELS: Record<string, { title: string; subtitle: string }> = {
  ALUMET: { title: "ALUMET (อลูเมท)", subtitle: "Smart X · NEX · ICONIQ · บานเฟี้ยม · ชุดตลาด" },
  ORM: { title: "ORM", subtitle: "Asian Trop · Pano Suit · บานเฟี้ยม" },
  MARKET: { title: "MARKET (ชุดตลาด)", subtitle: "บานเลื่อน · สวิง · รางแขวน · ยูเนี่ยน" },
  ALUFRAME: { title: "ALUFRAME (อลูเฟรม)", subtitle: "Euro · Modern Prime · SEN · บานเฟี้ยม" },
  SCHIMMER: { title: "SCHIMMER (ชิมเมอร์)", subtitle: "HOMELIFE 200 / 240 / 250 / 260" },
  SMART_PLUS: { title: "SMART PLUS", subtitle: "Semi Euro · Euro · บานเฟี้ยม" },
  FUJI: { title: "FUJI (ฟูจิ ยูโรเทค)", subtitle: "Eurotech · บานเฟี้ยม" },
  UAI: { title: "UAI", subtitle: "Super Frame · UAI-0024 / 0025" },
};

interface CompanyProfile {
  nameTh: string;
  nameEn: string;
  branchName: string;
  taxId: string;
  addressTh: string;
  addressEn: string;
  phone: string;
  email: string;
  website: string;
  logoUrl: string;
  stampUrl: string;
  signatureUrl: string;
  bankInfo: string;
  defaultVatMode: string;
  defaultVatRate: number;
  defaultWhtRate: number;
  ssoRatePercent: number;
  ssoMonthlyCap: number;
  defaultDocNote: string;
  defaultPayTerms: string;
  endTrimMm: number;
  profileDiscountsJson?: string;
}

interface UserRow {
  id: string;
  email: string;
  displayName: string;
  role: "OWNER" | "OFFICE" | "STAFF";
  canViewPayroll: boolean;
  isActive: boolean;
  lastLoginAt: string | null;
}

export default function ErpSettingsPage() {
  const currentUser = useErpUser();
  const [tab, setTab] = useState<"company" | "users">("company");
  const [company, setCompany] = useState<CompanyProfile | null>(null);
  const [profileDiscounts, setProfileDiscounts] = useState<Record<string, number>>({});
  const [users, setUsers] = useState<UserRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [userBusy, setUserBusy] = useState(false);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");

  // New user form
  const [newEmail, setNewEmail] = useState("");
  const [newName, setNewName] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [newRole, setNewRole] = useState<"OWNER" | "OFFICE" | "STAFF">("OFFICE");
  const [newCanPayroll, setNewCanPayroll] = useState(false);
  const [resetUserId, setResetUserId] = useState<string | null>(null);
  const [resetPasswordVal, setResetPasswordVal] = useState("");

  async function loadUsers() {
    try {
      const uRes = await fetch("/api/erp/users");
      if (uRes.ok) {
        const uData = await uRes.json();
        setUsers(uData.users || []);
      } else {
        const d = await uRes.json().catch(() => ({}));
        setError(
          uRes.status === 403
            ? "หน้านี้สำหรับบัญชีเจ้าของกิจการ (OWNER) เท่านั้น"
            : d.error || "ไม่สามารถโหลดรายชื่อบัญชีผู้ใช้ได้"
        );
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  async function loadAll() {
    setLoading(true);
    setError("");
    try {
      const [cRes, uRes] = await Promise.all([
        fetch("/api/erp/company"),
        fetch("/api/erp/users"),
      ]);
      const errs: string[] = [];
      if (cRes.ok) {
        const cData = await cRes.json();
        if (cData?.company) {
          setCompany({
            ...cData.company,
            stampUrl: cData.company.stampUrl ?? "",
            signatureUrl: cData.company.signatureUrl ?? "",
          });
          setProfileDiscounts(parseProfileDiscountsJson(cData.company.profileDiscountsJson));
        } else {
          errs.push("ไม่พบข้อมูลบริษัทในระบบ");
        }
      } else {
        const d = await cRes.json().catch(() => ({}));
        errs.push(
          d.error ||
            (cRes.status === 403
              ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงข้อมูลบริษัท"
              : "ไม่สามารถโหลดข้อมูลบริษัทได้")
        );
      }
      if (uRes.ok) {
        const uData = await uRes.json();
        setUsers(uData.users || []);
      } else {
        const d = await uRes.json().catch(() => ({}));
        errs.push(
          uRes.status === 403
            ? "หน้านี้สำหรับบัญชีเจ้าของกิจการ (OWNER) เท่านั้น"
            : d.error || "ไม่สามารถโหลดรายชื่อบัญชีผู้ใช้ได้"
        );
      }
      if (errs.length > 0) {
        setError(errs[0]);
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    Promise.all([
      fetch("/api/erp/company", { signal: ac.signal }),
      fetch("/api/erp/users", { signal: ac.signal }),
    ])
      .then(async ([cRes, uRes]) => {
        if (!active) return;
        const errs: string[] = [];
        if (cRes.ok) {
          const cData = await cRes.json();
          if (!active) return;
          if (cData?.company) {
            setCompany({
              ...cData.company,
              stampUrl: cData.company.stampUrl ?? "",
              signatureUrl: cData.company.signatureUrl ?? "",
            });
            setProfileDiscounts(parseProfileDiscountsJson(cData.company.profileDiscountsJson));
          } else {
            errs.push("ไม่พบข้อมูลบริษัทในระบบ");
          }
        } else {
          const d = await cRes.json().catch(() => ({}));
          if (!active) return;
          errs.push(
            d.error ||
              (cRes.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงข้อมูลบริษัท"
                : "ไม่สามารถโหลดข้อมูลบริษัทได้")
          );
        }
        if (uRes.ok) {
          const uData = await uRes.json();
          if (!active) return;
          setUsers(uData.users || []);
        } else {
          const d = await uRes.json().catch(() => ({}));
          if (!active) return;
          errs.push(
            uRes.status === 403
              ? "หน้านี้สำหรับบัญชีเจ้าของกิจการ (OWNER) เท่านั้น"
              : d.error || "ไม่สามารถโหลดรายชื่อบัญชีผู้ใช้ได้"
          );
        }
        setError(errs.length > 0 ? errs[0] : "");
        setLoading(false);
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
        setLoading(false);
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  function showToast(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 3500);
  }

  function handleImageUpload(
    field: "logoUrl" | "stampUrl" | "signatureUrl",
    file: File | null
  ) {
    if (!file || !company) return;
    setError("");
    const reader = new FileReader();
    reader.onerror = () => {
      setError("ไม่สามารถอ่านไฟล์รูปภาพได้ กรุณาลองใหม่");
    };
    reader.onload = () => {
      const img = new window.Image();
      img.onerror = () => {
        setError("ไฟล์รูปภาพไม่ถูกต้องหรือไม่รองรับ กรุณาเลือกไฟล์ PNG, JPG หรือ WebP");
      };
      img.onload = () => {
        const maxDim = field === "signatureUrl" ? 480 : 360;
        const scale = Math.min(1, maxDim / Math.max(img.width, img.height));
        const canvas = document.createElement("canvas");
        canvas.width = Math.max(1, Math.round(img.width * scale));
        canvas.height = Math.max(1, Math.round(img.height * scale));
        const ctx = canvas.getContext("2d");
        if (!ctx) return;
        ctx.clearRect(0, 0, canvas.width, canvas.height);
        ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
        const dataUrl = canvas.toDataURL("image/png");
        setCompany((prev) => (prev ? { ...prev, [field]: dataUrl } : prev));
        showToast(
          field === "logoUrl"
            ? "อัปโหลดโลโก้เรียบร้อย กดปุ่มบันทึกการตั้งค่าด้านล่างเพื่อยืนยัน"
            : field === "signatureUrl"
            ? "อัปโหลดลายเซ็นอิเล็กทรอนิกส์เรียบร้อย กดปุ่มบันทึกการตั้งค่าด้านล่างเพื่อยืนยัน"
            : "อัปโหลดตราประทับบริษัทเรียบร้อย กดปุ่มบันทึกการตั้งค่าด้านล่างเพื่อยืนยัน"
        );
      };
      img.src = String(reader.result || "");
    };
    reader.readAsDataURL(file);
  }

  async function saveCompany(e: React.FormEvent) {
    e.preventDefault();
    if (!company || saving) return;
    setSaving(true);
    setError("");
    try {
      const res = await fetch("/api/erp/company", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          ...company,
          profileDiscountsJson: JSON.stringify(profileDiscounts),
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกข้อมูลบริษัทไม่สำเร็จ");
        return;
      }
      if (d.company) {
        setCompany({
          ...d.company,
          stampUrl: d.company.stampUrl ?? "",
          signatureUrl: d.company.signatureUrl ?? "",
        });
        setProfileDiscounts(parseProfileDiscountsJson(d.company.profileDiscountsJson));
      }
      showToast("บันทึกข้อมูลบริษัทเรียบร้อยแล้ว (ซิงค์ไปแอป Android อัตโนมัติ)");
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function createUser(e: React.FormEvent) {
    e.preventDefault();
    if (userBusy) return;
    setUserBusy(true);
    setError("");
    try {
      const res = await fetch("/api/erp/users", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: newEmail,
          displayName: newName,
          password: newPassword,
          role: newRole,
          canViewPayroll: newRole === "OWNER" ? true : newCanPayroll,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "สร้างผู้ใช้ไม่สำเร็จ");
        return;
      }
      setNewEmail("");
      setNewName("");
      setNewPassword("");
      setNewRole("OFFICE");
      setNewCanPayroll(false);
      showToast(`สร้างบัญชี ${d.user?.displayName || newName} เรียบร้อยแล้ว`);
      await loadUsers();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setUserBusy(false);
    }
  }

  async function toggleUserField(u: UserRow, patch: Record<string, unknown>) {
    if (userBusy) return;
    setUserBusy(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/users/${u.id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(patch),
      });
      if (res.ok) {
        showToast("อัปเดตสิทธิ์ผู้ใช้แล้ว");
        await loadUsers();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "อัปเดตไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setUserBusy(false);
    }
  }

  async function submitResetPassword(userId: string) {
    if (userBusy) return;
    if (resetPasswordVal.length < 6) {
      setError("รหัสผ่านใหม่ต้องมีอย่างน้อย 6 ตัวอักษร");
      return;
    }
    setUserBusy(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/users/${userId}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ password: resetPasswordVal }),
      });
      if (res.ok) {
        setResetUserId(null);
        setResetPasswordVal("");
        showToast("เปลี่ยนรหัสผ่านเรียบร้อยแล้ว (บังคับเข้าสู่ระบบใหม่ในเครื่องอื่นอัตโนมัติ)");
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "เปลี่ยนรหัสผ่านไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setUserBusy(false);
    }
  }

  async function deleteUser(u: UserRow) {
    if (userBusy) return;
    if (!confirm(`ยืนยันการลบบัญชี ${u.displayName} (${u.email}) ?`)) return;
    setUserBusy(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/users/${u.id}`, { method: "DELETE" });
      if (res.ok) {
        showToast("ลบบัญชีผู้ใช้แล้ว");
        await loadUsers();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setUserBusy(false);
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">ตั้งค่าบริษัท & บัญชีผู้ใช้</h1>
          <p className="text-sm text-slate-500">
            ข้อมูลหัวเอกสารไทย-อังกฤษ, ค่าเริ่มต้นภาษี/ประกันสังคม และจัดการสิทธิ์หลายเครื่อง
          </p>
        </div>
        <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1">
          <button
            type="button"
            onClick={() => setTab("company")}
            className={`inline-flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-semibold transition-colors ${
              tab === "company" ? "bg-blue-600 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            <Building2 className="w-4 h-4" />
            ข้อมูลบริษัท & ภาษี
          </button>
          <button
            type="button"
            onClick={() => setTab("users")}
            className={`inline-flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-semibold transition-colors ${
              tab === "users" ? "bg-blue-600 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            <Users className="w-4 h-4" />
            บัญชีผู้ใช้ ({users.length})
          </button>
        </div>
      </div>

      {toast && (
        <div className="flex items-center gap-2 rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          <CheckCircle2 className="w-4 h-4 shrink-0" />
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {tab === "company" && !company && (
        <div className="bg-white rounded-2xl border border-slate-200 shadow-sm p-10 text-center space-y-3">
          <p className="text-sm text-slate-500">
            {loading ? "กำลังโหลดข้อมูลบริษัท..." : "ไม่สามารถแสดงข้อมูลบริษัทได้"}
          </p>
          {!loading && (
            <button
              type="button"
              onClick={() => void loadAll()}
              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-semibold"
            >
              ลองโหลดใหม่
            </button>
          )}
        </div>
      )}

      {tab === "company" && company && (
        <form onSubmit={saveCompany} className="bg-white rounded-2xl border border-slate-200 shadow-sm p-6 space-y-6">
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อบริษัท (ภาษาไทย)</label>
              <input
                value={company.nameTh}
                onChange={(e) => setCompany({ ...company, nameTh: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
                required
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อบริษัท (ภาษาอังกฤษ)</label>
              <input
                value={company.nameEn}
                onChange={(e) => setCompany({ ...company, nameEn: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เลขประจำตัวผู้เสียภาษี (13 หลัก)</label>
              <input
                value={company.taxId}
                onChange={(e) => setCompany({ ...company, taxId: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">สำนักงาน / สาขา</label>
              <input
                value={company.branchName}
                onChange={(e) => setCompany({ ...company, branchName: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่ (ภาษาไทย)</label>
              <textarea
                rows={2}
                value={company.addressTh}
                onChange={(e) => setCompany({ ...company, addressTh: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ที่อยู่ (ภาษาอังกฤษ)</label>
              <textarea
                rows={2}
                value={company.addressEn}
                onChange={(e) => setCompany({ ...company, addressEn: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เบอร์โทรศัพท์</label>
              <input
                value={company.phone}
                onChange={(e) => setCompany({ ...company, phone: e.target.value })}
                placeholder="08x-xxx-xxxx"
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">อีเมลบริษัท</label>
              <input
                value={company.email}
                onChange={(e) => setCompany({ ...company, email: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div className="md:col-span-2">
              <label className="block text-xs font-semibold text-slate-600 mb-1">ข้อมูลบัญชีธนาคารสำหรับรับโอน (แสดงท้ายใบเสนอราคา/ใบแจ้งหนี้)</label>
              <textarea
                rows={2}
                value={company.bankInfo}
                onChange={(e) => setCompany({ ...company, bankInfo: e.target.value })}
                placeholder="เช่น ธนาคารกสิกรไทย เลขที่บัญชี xxx-x-xxxxx-x ชื่อบัญชี บจก. อัครพลกระจกอลูมิเนียม"
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>

            {/* Logo, Official Company Stamp & Electronic Signature Uploads */}
            <div className="md:col-span-2 grid grid-cols-1 lg:grid-cols-3 gap-4">
              <div className="rounded-xl border border-slate-200 p-4 space-y-2.5 bg-slate-50/50">
                <label className="block text-xs font-bold text-slate-700">
                  โลโก้บริษัท (แสดงบนหัวเอกสาร A4)
                </label>
                <div className="flex items-center gap-3">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={company.logoUrl || "/downloads/app-logo-3d.png"}
                    alt="Logo preview"
                    className="w-14 h-14 object-contain rounded-lg border border-slate-200 bg-white p-1 shrink-0"
                  />
                  <div className="space-y-1 flex-1 min-w-0">
                    <input
                      type="file"
                      accept="image/png,image/jpeg,image/webp"
                      onChange={(e) => {
                        const file = e.target.files?.[0] ?? null;
                        e.target.value = "";
                        handleImageUpload("logoUrl", file);
                      }}
                      className="block w-full text-xs text-slate-600 file:mr-2 file:py-1.5 file:px-3 file:rounded-lg file:border-0 file:text-xs file:font-semibold file:bg-blue-50 file:text-blue-700 hover:file:bg-blue-100"
                    />
                    <button
                      type="button"
                      onClick={() => setCompany({ ...company, logoUrl: "/downloads/app-logo-3d.png" })}
                      className="text-[11px] text-slate-500 hover:underline"
                    >
                      ใช้โลโก้ AP มาตรฐาน
                    </button>
                  </div>
                </div>
              </div>

              <div className="rounded-xl border border-slate-200 p-4 space-y-2.5 bg-slate-50/50">
                <label className="block text-xs font-bold text-slate-700">
                  ตราประทับบริษัท PNG พื้นใส (แสดงบนใบเสนอราคา & 50 ทวิ)
                </label>
                <div className="flex items-center gap-3">
                  {company.stampUrl ? (
                    /* eslint-disable-next-line @next/next/no-img-element */
                    <img
                      src={company.stampUrl}
                      alt="Stamp preview"
                      className="w-14 h-14 object-contain rounded-lg border border-slate-200 bg-white p-1 shrink-0"
                    />
                  ) : (
                    <div className="w-14 h-14 rounded-lg border border-dashed border-slate-300 flex items-center justify-center text-[10px] text-slate-400 text-center shrink-0">
                      ยังไม่มีตรา
                    </div>
                  )}
                  <div className="space-y-1 flex-1 min-w-0">
                    <input
                      type="file"
                      accept="image/png,image/jpeg,image/webp"
                      onChange={(e) => {
                        const file = e.target.files?.[0] ?? null;
                        e.target.value = "";
                        handleImageUpload("stampUrl", file);
                      }}
                      className="block w-full text-xs text-slate-600 file:mr-2 file:py-1.5 file:px-3 file:rounded-lg file:border-0 file:text-xs file:font-semibold file:bg-emerald-50 file:text-emerald-700 hover:file:bg-emerald-100"
                    />
                    {company.stampUrl && (
                      <button
                        type="button"
                        onClick={() => setCompany({ ...company, stampUrl: "" })}
                        className="text-[11px] text-red-600 hover:underline"
                      >
                        ลบตราประทับ
                      </button>
                    )}
                  </div>
                </div>
              </div>

              <div className="rounded-xl border border-slate-200 p-4 space-y-2.5 bg-slate-50/50">
                <label className="block text-xs font-bold text-slate-700">
                  ลายเซ็นอิเล็กทรอนิกส์ PNG พื้นใส (แสดงบนใบเสนอราคา & เอกสารขาย)
                </label>
                <div className="flex items-center gap-3">
                  {company.signatureUrl ? (
                    /* eslint-disable-next-line @next/next/no-img-element */
                    <img
                      src={company.signatureUrl}
                      alt="Signature preview"
                      className="w-20 h-14 object-contain rounded-lg border border-slate-200 bg-white p-1 shrink-0"
                    />
                  ) : (
                    <div className="w-20 h-14 rounded-lg border border-dashed border-slate-300 flex items-center justify-center text-[10px] text-slate-400 text-center px-1 shrink-0">
                      ยังไม่มีลายเซ็น
                    </div>
                  )}
                  <div className="space-y-1 flex-1 min-w-0">
                    <input
                      type="file"
                      accept="image/png,image/jpeg,image/webp"
                      onChange={(e) => {
                        const file = e.target.files?.[0] ?? null;
                        e.target.value = "";
                        handleImageUpload("signatureUrl", file);
                      }}
                      className="block w-full text-xs text-slate-600 file:mr-2 file:py-1.5 file:px-3 file:rounded-lg file:border-0 file:text-xs file:font-semibold file:bg-sky-50 file:text-sky-700 hover:file:bg-sky-100"
                    />
                    {company.signatureUrl && (
                      <button
                        type="button"
                        onClick={() => setCompany({ ...company, signatureUrl: "" })}
                        className="text-[11px] text-red-600 hover:underline"
                      >
                        ลบลายเซ็น
                      </button>
                    )}
                  </div>
                </div>
              </div>
            </div>
          </div>

          <hr className="border-slate-200" />

          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">โหมด VAT เริ่มต้น</label>
              <select
                value={company.defaultVatMode}
                onChange={(e) => setCompany({ ...company, defaultVatMode: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="EXCLUDE_VAT">ไม่รวมภาษี (Exclude VAT 7%)</option>
                <option value="INCLUDE_VAT">รวมภาษีแล้ว (Include VAT 7%)</option>
                <option value="NO_VAT">ไม่มี VAT (0%)</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">อัตราประกันสังคม (%)</label>
              <input
                type="number"
                min="0"
                step="0.5"
                value={company.ssoRatePercent}
                onChange={(e) =>
                  setCompany({
                    ...company,
                    ssoRatePercent: Math.max(0, Number(e.target.value) || 0),
                  })
                }
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เพดานประกันสังคม (บาท/เดือน)</label>
              <input
                type="number"
                min="0"
                value={company.ssoMonthlyCap}
                onChange={(e) =>
                  setCompany({
                    ...company,
                    ssoMonthlyCap: Math.max(0, Number(e.target.value) || 0),
                  })
                }
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
              <p className="text-[11px] text-slate-400 mt-1">
                ระบบคำนวณสะสมทั้งเดือน (หักรวมทุกรอบจ่ายในเดือนเดียวกันไม่เกิน {Math.max(0, company.ssoMonthlyCap)} บาท/เดือน)
              </p>
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เผื่อตัดหัว-ท้ายเส้น (มม.)</label>
              <select
                value={company.endTrimMm}
                onChange={(e) => setCompany({ ...company, endTrimMm: Number(e.target.value) })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value={0}>0 มม. (เต็มเส้น)</option>
                <option value={40}>40 มม. (มาตรฐานประหยัดเส้น)</option>
                <option value={100}>100 มม. (เผื่อมากพิเศษ)</option>
              </select>
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เงื่อนไขชำระเงินเริ่มต้น</label>
              <input
                value={company.defaultPayTerms}
                onChange={(e) => setCompany({ ...company, defaultPayTerms: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">หมายเหตุท้ายเอกสารเริ่มต้น</label>
              <input
                value={company.defaultDocNote}
                onChange={(e) => setCompany({ ...company, defaultDocNote: e.target.value })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
          </div>

          <hr className="border-slate-200" />

          {/* Dealer Aluminum Profile Discounts Card */}
          <div className="rounded-2xl border border-slate-200 bg-slate-50/70 p-5 space-y-4">
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
              <div>
                <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
                  <span className="w-7 h-7 rounded-lg bg-slate-700 text-white flex items-center justify-center shrink-0">
                    <Percent className="w-4 h-4" />
                  </span>
                  ส่วนลดดีลเลอร์เส้นอะลูมิเนียม (%) — ไม่บังคับ (ค่าเริ่มต้น 0%)
                </h2>
                <p className="text-xs text-slate-600 mt-1">
                  ค่าเริ่มต้น 0% (ใช้ราคาตั้งโรงงานเต็ม) · หากระบุส่วนลดจะหักเฉพาะราคาตั้งเส้นอะลูมิเนียมและซิงค์ลงแอป Android ทุกเครื่อง — ไม่หักกับกระจก / อุปกรณ์ฮาร์ดแวร์ และไม่หักซ้ำกับรหัสที่ตั้งราคาซื้อสุทธิเอง
                </p>
              </div>
              <button
                type="button"
                onClick={() => setProfileDiscounts({})}
                className="self-start sm:self-center text-xs font-semibold text-blue-700 hover:underline shrink-0"
              >
                คืนค่า 0% ทั้งหมด
              </button>
            </div>

            {/* All aluminum brands (uniform 0% default) */}
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
              {KNOWN_PROFILE_DISCOUNT_BRANDS.map((brand) => {
                const meta = PROFILE_BRAND_LABELS[brand] ?? { title: brand, subtitle: "" };
                const val = profileDiscounts[brand] ?? 0;
                return (
                  <div
                    key={brand}
                    className="rounded-xl border border-slate-200 bg-white p-3 space-y-2"
                  >
                    <div>
                      <p className="text-xs font-bold text-slate-800">{meta.title}</p>
                      {meta.subtitle && (
                        <p className="text-[11px] text-slate-400 truncate" title={meta.subtitle}>
                          {meta.subtitle}
                        </p>
                      )}
                    </div>
                    <div className="relative">
                      <input
                        type="number"
                        min={0}
                        max={90}
                        step={0.5}
                        value={val}
                        onChange={(e) => {
                          const v = round2(Math.min(90, Math.max(0, Number(e.target.value) || 0)));
                          setProfileDiscounts((prev) => {
                            const next = { ...prev };
                            if (v <= 0) {
                              delete next[brand];
                            } else {
                              next[brand] = v;
                            }
                            return next;
                          });
                        }}
                        className="w-full px-3 py-1.5 pr-7 rounded-lg border border-slate-300 text-right text-sm font-semibold text-slate-900 font-sans tabular-nums"
                      />
                      <span className="absolute right-2.5 top-1/2 -translate-y-1/2 text-xs text-slate-500">
                        %
                      </span>
                    </div>
                  </div>
                );
              })}
            </div>
          </div>

          <div className="flex justify-end">
            <button
              type="submit"
              disabled={saving}
              className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold shadow-sm"
            >
              <Save className="w-4 h-4" />
              {saving ? "กำลังบันทึก..." : "บันทึกการตั้งค่าบริษัท"}
            </button>
          </div>
        </form>
      )}

      {tab === "users" && (
        <div className="space-y-6">
          <form onSubmit={createUser} className="bg-white rounded-2xl border border-slate-200 shadow-sm p-6 space-y-4">
            <h2 className="text-base font-bold text-slate-900 flex items-center gap-2">
              <Plus className="w-4 h-4 text-blue-600" />
              เพิ่มบัญชีผู้ใช้ใหม่ (ใช้ล็อกอินได้ทั้ง PC Web และ Android APK)
            </h2>
            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-3">
              <input
                type="email"
                required
                placeholder="อีเมล (เช่น office@akkaraphon.local)"
                value={newEmail}
                onChange={(e) => setNewEmail(e.target.value)}
                className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
              <input
                required
                placeholder="ชื่อแสดง (เช่น แอดมินออฟฟิศ)"
                value={newName}
                onChange={(e) => setNewName(e.target.value)}
                className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
              <input
                type="password"
                required
                minLength={6}
                placeholder="รหัสผ่าน (อย่างน้อย 6 ตัว)"
                value={newPassword}
                onChange={(e) => setNewPassword(e.target.value)}
                className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
              <select
                value={newRole}
                onChange={(e) => setNewRole(e.target.value as "OWNER" | "OFFICE" | "STAFF")}
                className="px-3.5 py-2 rounded-xl border border-slate-300 text-sm bg-white"
              >
                <option value="OWNER">เจ้าของกิจการ (สิทธิ์เต็ม)</option>
                <option value="OFFICE">ออฟฟิศ / แอดมิน (ขาย/ทำราคา/PO/50ทวิ)</option>
                <option value="STAFF">ช่างหน้างาน (ถอดแบบ/ซิงค์โปรเจกต์เท่านั้น)</option>
              </select>
            </div>
            <div className="flex flex-wrap items-center justify-between gap-3">
              {newRole === "OFFICE" ? (
                <label className="inline-flex items-center gap-2 text-sm text-slate-700">
                  <input
                    type="checkbox"
                    checked={newCanPayroll}
                    onChange={(e) => setNewCanPayroll(e.target.checked)}
                    className="rounded border-slate-300"
                  />
                  เปิดสิทธิ์ให้บัญชีออฟฟิศนี้เข้าดูและทำค่าแรงลูกน้อง (Payroll)
                </label>
              ) : (
                <span className="text-xs text-slate-500">
                  {newRole === "OWNER"
                    ? "บัญชีเจ้าของกิจการเห็นทุกโมดูลรวมถึงค่าแรงและตั้งค่า"
                    : "บัญชีช่างหน้างานจะเห็นเฉพาะหน้าถอดแบบและโปรเจกต์ ไม่เห็นราคาขาย/บัญชี/ค่าแรง"}
                </span>
              )}
              <button
                type="submit"
                disabled={userBusy}
                className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-50 text-white text-sm font-semibold"
              >
                <Plus className="w-4 h-4" />
                {userBusy ? "กำลังดำเนินการ..." : "สร้างบัญชีผู้ใช้"}
              </button>
            </div>
          </form>

          <div className="bg-white rounded-2xl border border-slate-200 shadow-sm overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
                <tr>
                  <th className="px-4 py-3">ชื่อ / อีเมล</th>
                  <th className="px-4 py-3">ระดับสิทธิ์</th>
                  <th className="px-4 py-3">สิทธิ์ค่าแรง</th>
                  <th className="px-4 py-3">สถานะ</th>
                  <th className="px-4 py-3 text-right">จัดการ</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {users.map((u) => (
                  <tr key={u.id} className="hover:bg-slate-50/70">
                    <td className="px-4 py-3">
                      <p className="font-semibold text-slate-900">{u.displayName}</p>
                      <p className="text-xs text-slate-500">{u.email}</p>
                    </td>
                    <td className="px-4 py-3">
                      <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-xs font-semibold bg-slate-100 text-slate-800">
                        <Shield className="w-3 h-3" />
                        {u.role}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      {u.role === "OWNER" ? (
                        <span className="text-xs text-emerald-700 font-semibold">เต็มสิทธิ์</span>
                      ) : u.role === "OFFICE" ? (
                        <button
                          type="button"
                          disabled={userBusy}
                          onClick={() => toggleUserField(u, { canViewPayroll: !u.canViewPayroll })}
                          className={`text-xs px-2.5 py-1 rounded-lg font-semibold disabled:opacity-50 ${
                            u.canViewPayroll
                              ? "bg-emerald-100 text-emerald-800"
                              : "bg-slate-100 text-slate-600"
                          }`}
                        >
                          {u.canViewPayroll ? "เปิดใช้งาน" : "ปิดอยู่"}
                        </button>
                      ) : (
                        <span className="text-xs text-slate-400">ไม่มีสิทธิ์</span>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      {currentUser?.id === u.id ? (
                        <span
                          title="ไม่สามารถระงับสิทธิ์บัญชีที่กำลังใช้งานอยู่ได้"
                          className="inline-block text-xs px-2.5 py-1 rounded-full font-semibold bg-emerald-100 text-emerald-800"
                        >
                          ใช้งานอยู่ (คุณ)
                        </span>
                      ) : (
                        <button
                          type="button"
                          disabled={userBusy}
                          onClick={() => toggleUserField(u, { isActive: !u.isActive })}
                          className={`text-xs px-2.5 py-1 rounded-full font-semibold disabled:opacity-50 ${
                            u.isActive ? "bg-emerald-100 text-emerald-800" : "bg-red-100 text-red-700"
                          }`}
                        >
                          {u.isActive ? "ใช้งานอยู่" : "ระงับสิทธิ์"}
                        </button>
                      )}
                    </td>
                    <td className="px-4 py-3 text-right space-x-2 whitespace-nowrap">
                      {resetUserId === u.id ? (
                        <span className="inline-flex items-center gap-1">
                          <input
                            type="password"
                            placeholder="รหัสใหม่..."
                            value={resetPasswordVal}
                            onChange={(e) => setResetPasswordVal(e.target.value)}
                            className="w-32 px-2 py-1 text-xs border border-slate-300 rounded-lg"
                          />
                          <button
                            type="button"
                            disabled={userBusy}
                            onClick={() => submitResetPassword(u.id)}
                            className="px-2 py-1 text-xs bg-blue-600 text-white rounded-lg font-semibold disabled:opacity-50"
                          >
                            บันทึก
                          </button>
                          <button
                            type="button"
                            onClick={() => setResetUserId(null)}
                            className="px-2 py-1 text-xs text-slate-500"
                          >
                            ยกเลิก
                          </button>
                        </span>
                      ) : (
                        <button
                          type="button"
                          onClick={() => {
                            setResetUserId(u.id);
                            setResetPasswordVal("");
                          }}
                          className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-semibold text-blue-700 bg-blue-50 hover:bg-blue-100"
                        >
                          <KeyRound className="w-3.5 h-3.5" />
                          เปลี่ยนรหัส
                        </button>
                      )}
                      <button
                        type="button"
                        disabled={userBusy || currentUser?.id === u.id}
                        title={
                          currentUser?.id === u.id
                            ? "ไม่สามารถลบบัญชีที่กำลังใช้งานอยู่ได้"
                            : undefined
                        }
                        onClick={() => deleteUser(u)}
                        className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-semibold text-red-700 bg-red-50 hover:bg-red-100 disabled:opacity-50"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                        ลบ
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  );
}
