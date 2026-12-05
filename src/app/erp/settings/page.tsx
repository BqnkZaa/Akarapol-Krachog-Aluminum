"use client";

import { useEffect, useState } from "react";
import { Building2, Users, Plus, Save, Trash2, Shield, CheckCircle2, KeyRound } from "lucide-react";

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
  bankInfo: string;
  defaultVatMode: string;
  defaultVatRate: number;
  defaultWhtRate: number;
  ssoRatePercent: number;
  ssoMonthlyCap: number;
  defaultDocNote: string;
  defaultPayTerms: string;
  endTrimMm: number;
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
  const [tab, setTab] = useState<"company" | "users">("company");
  const [company, setCompany] = useState<CompanyProfile | null>(null);
  const [users, setUsers] = useState<UserRow[]>([]);
  const [saving, setSaving] = useState(false);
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

  async function loadAll() {
    setError("");
    const [cRes, uRes] = await Promise.all([
      fetch("/api/erp/company"),
      fetch("/api/erp/users"),
    ]);
    if (cRes.ok) {
      const cData = await cRes.json();
      setCompany({
        ...cData.company,
        stampUrl: cData.company.stampUrl ?? "",
      });
    }
    if (uRes.ok) {
      const uData = await uRes.json();
      setUsers(uData.users || []);
    } else if (uRes.status === 403) {
      setError("หน้านี้สำหรับบัญชีเจ้าของกิจการ (OWNER) เท่านั้น");
    }
  }

  useEffect(() => {
    void loadAll();
  }, []);

  function showToast(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 3500);
  }

  function handleImageUpload(field: "logoUrl" | "stampUrl", file: File | null) {
    if (!file || !company) return;
    const reader = new FileReader();
    reader.onload = () => {
      const img = new window.Image();
      img.onload = () => {
        const maxDim = 360;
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
            : "อัปโหลดตราประทับบริษัทเรียบร้อย กดปุ่มบันทึกการตั้งค่าด้านล่างเพื่อยืนยัน"
        );
      };
      img.src = String(reader.result || "");
    };
    reader.readAsDataURL(file);
  }

  async function saveCompany(e: React.FormEvent) {
    e.preventDefault();
    if (!company) return;
    setSaving(true);
    setError("");
    const res = await fetch("/api/erp/company", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(company),
    });
    setSaving(false);
    const d = await res.json();
    if (!res.ok) {
      setError(d.error || "บันทึกข้อมูลบริษัทไม่สำเร็จ");
      return;
    }
    if (d.company) {
      setCompany({
        ...d.company,
        stampUrl: d.company.stampUrl ?? "",
      });
    }
    showToast("บันทึกข้อมูลบริษัทเรียบร้อยแล้ว (ซิงค์ไปแอป Android อัตโนมัติ)");
  }

  async function createUser(e: React.FormEvent) {
    e.preventDefault();
    setError("");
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
    const d = await res.json();
    if (!res.ok) {
      setError(d.error || "สร้างผู้ใช้ไม่สำเร็จ");
      return;
    }
    setNewEmail("");
    setNewName("");
    setNewPassword("");
    setNewRole("OFFICE");
    setNewCanPayroll(false);
    showToast(`สร้างบัญชี ${d.user.displayName} เรียบร้อยแล้ว`);
    await loadAll();
  }

  async function toggleUserField(u: UserRow, patch: Record<string, unknown>) {
    const res = await fetch(`/api/erp/users/${u.id}`, {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(patch),
    });
    if (res.ok) {
      showToast("อัปเดตสิทธิ์ผู้ใช้แล้ว");
      await loadAll();
    } else {
      const d = await res.json();
      setError(d.error || "อัปเดตไม่สำเร็จ");
    }
  }

  async function submitResetPassword(userId: string) {
    if (resetPasswordVal.length < 6) {
      setError("รหัสผ่านใหม่ต้องมีอย่างน้อย 6 ตัวอักษร");
      return;
    }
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
  }

  async function deleteUser(u: UserRow) {
    if (!confirm(`ยืนยันการลบบัญชี ${u.displayName} (${u.email}) ?`)) return;
    const res = await fetch(`/api/erp/users/${u.id}`, { method: "DELETE" });
    if (res.ok) {
      showToast("ลบบัญชีผู้ใช้แล้ว");
      await loadAll();
    } else {
      const d = await res.json();
      setError(d.error || "ลบไม่สำเร็จ");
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

            {/* Logo & Official Company Stamp Upload */}
            <div className="rounded-xl border border-slate-200 p-4 space-y-2.5 bg-slate-50/50">
              <label className="block text-xs font-bold text-slate-700">โลโก้บริษัท (แสดงบนหัวเอกสาร A4)</label>
              <div className="flex items-center gap-3">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img
                  src={company.logoUrl || "/downloads/app-logo-3d.png"}
                  alt="Logo preview"
                  className="w-14 h-14 object-contain rounded-lg border border-slate-200 bg-white p-1"
                />
                <div className="space-y-1 flex-1">
                  <input
                    type="file"
                    accept="image/png,image/jpeg,image/webp"
                    onChange={(e) => handleImageUpload("logoUrl", e.target.files?.[0] ?? null)}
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
              <label className="block text-xs font-bold text-slate-700">ตราประทับบริษัท PNG พื้นใส (แสดงบนใบเสนอราคา & 50 ทวิ)</label>
              <div className="flex items-center gap-3">
                {company.stampUrl ? (
                  /* eslint-disable-next-line @next/next/no-img-element */
                  <img
                    src={company.stampUrl}
                    alt="Stamp preview"
                    className="w-14 h-14 object-contain rounded-lg border border-slate-200 bg-white p-1"
                  />
                ) : (
                  <div className="w-14 h-14 rounded-lg border border-dashed border-slate-300 flex items-center justify-center text-[10px] text-slate-400 text-center">
                    ยังไม่มีตรา
                  </div>
                )}
                <div className="space-y-1 flex-1">
                  <input
                    type="file"
                    accept="image/png,image/jpeg,image/webp"
                    onChange={(e) => handleImageUpload("stampUrl", e.target.files?.[0] ?? null)}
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
                step="0.5"
                value={company.ssoRatePercent}
                onChange={(e) => setCompany({ ...company, ssoRatePercent: Number(e.target.value) })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">เพดานประกันสังคม (บาท/เดือน)</label>
              <input
                type="number"
                value={company.ssoMonthlyCap}
                onChange={(e) => setCompany({ ...company, ssoMonthlyCap: Number(e.target.value) })}
                className="w-full px-3.5 py-2 rounded-xl border border-slate-300 text-sm"
              />
              <p className="text-[11px] text-slate-400 mt-1">ครึ่งเดือนจะหักสูงสุด {company.ssoMonthlyCap / 2} บาท/งวด</p>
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
                className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-sm font-semibold"
              >
                <Plus className="w-4 h-4" />
                สร้างบัญชีผู้ใช้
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
                          onClick={() => toggleUserField(u, { canViewPayroll: !u.canViewPayroll })}
                          className={`text-xs px-2.5 py-1 rounded-lg font-semibold ${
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
                      <button
                        type="button"
                        onClick={() => toggleUserField(u, { isActive: !u.isActive })}
                        className={`text-xs px-2.5 py-1 rounded-full font-semibold ${
                          u.isActive ? "bg-emerald-100 text-emerald-800" : "bg-red-100 text-red-700"
                        }`}
                      >
                        {u.isActive ? "ใช้งานอยู่" : "ระงับสิทธิ์"}
                      </button>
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
                            onClick={() => submitResetPassword(u.id)}
                            className="px-2 py-1 text-xs bg-blue-600 text-white rounded-lg font-semibold"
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
                        onClick={() => deleteUser(u)}
                        className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-semibold text-red-700 bg-red-50 hover:bg-red-100"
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
