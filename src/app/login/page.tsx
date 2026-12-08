"use client";

import { useState, Suspense } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import Image from "next/image";
import Link from "next/link";
import { Lock, Mail, ArrowRight, Smartphone, ShieldCheck, Loader2 } from "lucide-react";

function LoginForm() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const nextPath = searchParams.get("next") || "/erp";

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (loading) return;
    setError("");
    setLoading(true);
    try {
      const res = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          password,
          channel: "WEB",
          deviceName: typeof navigator !== "undefined" ? navigator.userAgent.slice(0, 80) : "PC Web",
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(data.error || "เข้าสู่ระบบไม่สำเร็จ");
        setLoading(false);
        return;
      }
      let safeNext = "/erp";
      if (
        nextPath.startsWith("/") &&
        !nextPath.startsWith("//") &&
        !nextPath.startsWith("/\\") &&
        !/[\u0000-\u001f\u007f\\]/.test(nextPath)
      ) {
        try {
          const parsed = new URL(nextPath, window.location.origin);
          if (
            parsed.origin === window.location.origin &&
            parsed.pathname.startsWith("/") &&
            !parsed.pathname.startsWith("//")
          ) {
            const candidate = `${parsed.pathname}${parsed.search}${parsed.hash}`;
            const verified = new URL(candidate, window.location.origin);
            if (verified.origin === window.location.origin) {
              safeNext = candidate;
            }
          }
        } catch {
          safeNext = "/erp";
        }
      }
      router.push(safeNext);
      router.refresh();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen w-full bg-gradient-to-br from-slate-950 via-blue-950 to-slate-900 flex items-center justify-center p-4">
      <div className="w-full max-w-md bg-white rounded-2xl shadow-2xl border border-slate-200/80 overflow-hidden">
        <div className="bg-gradient-to-r from-blue-700 to-blue-900 px-8 py-7 text-white">
          <div className="flex items-center gap-3.5">
            <div className="w-12 h-12 rounded-xl overflow-hidden bg-white p-1 shadow-md shrink-0">
              <Image
                src="/downloads/app-logo-3d.png"
                alt="Akkaraphon Logo"
                width={44}
                height={44}
                className="w-full h-full object-contain rounded-lg"
              />
            </div>
            <div>
              <p className="text-xs font-semibold uppercase tracking-wider text-blue-200">
                Akkaraphon Online ERP
              </p>
              <h1 className="text-lg font-bold leading-snug">
                บริษัท อัครพลกระจกอลูมิเนียม จำกัด
              </h1>
            </div>
          </div>
          <p className="mt-3 text-xs text-blue-100/90 leading-relaxed">
            ระบบบริหารงานขาย • ทำราคาโปรเจกต์ • ค่าแรงช่าง • ใบสั่งซื้อ • 50 ทวิ • ซิงค์แอป Android แบบเรียลไทม์
          </p>
        </div>

        <form onSubmit={handleSubmit} className="p-8 space-y-5">
          {error && (
            <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm text-red-700 font-medium">
              {error}
            </div>
          )}

          <div>
            <label className="block text-sm font-semibold text-slate-700 mb-1.5">
              อีเมลบัญชีผู้ใช้
            </label>
            <div className="relative">
              <Mail className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
              <input
                type="email"
                required
                autoComplete="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="admin@akkaraphon.local"
                className="w-full pl-10 pr-4 py-2.5 rounded-xl border border-slate-300 text-sm text-slate-900 focus:outline-none focus:ring-2 focus:ring-blue-600 focus:border-blue-600"
              />
            </div>
          </div>

          <div>
            <label className="block text-sm font-semibold text-slate-700 mb-1.5">
              รหัสผ่าน
            </label>
            <div className="relative">
              <Lock className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
              <input
                type="password"
                required
                autoComplete="current-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="กรอกรหัสผ่าน"
                className="w-full pl-10 pr-4 py-2.5 rounded-xl border border-slate-300 text-sm text-slate-900 focus:outline-none focus:ring-2 focus:ring-blue-600 focus:border-blue-600"
              />
            </div>
          </div>

          <button
            type="submit"
            disabled={loading}
            className="w-full flex items-center justify-center gap-2 py-3 px-4 rounded-xl bg-blue-700 hover:bg-blue-800 disabled:opacity-60 text-white font-semibold text-sm transition-colors shadow-lg shadow-blue-700/20"
          >
            {loading ? (
              <>
                <Loader2 className="w-4 h-4 animate-spin" />
                กำลังตรวจสอบสิทธิ์...
              </>
            ) : (
              <>
                เข้าสู่ระบบ ERP
                <ArrowRight className="w-4 h-4" />
              </>
            )}
          </button>

          <div className="pt-4 border-t border-slate-100 flex items-center justify-between text-xs text-slate-500">
            <span className="inline-flex items-center gap-1.5">
              <ShieldCheck className="w-4 h-4 text-emerald-600" />
              แยกสิทธิ์ Owner / Office / Staff
            </span>
            <Link
              href="/download"
              className="inline-flex items-center gap-1 text-blue-700 hover:underline font-semibold"
            >
              <Smartphone className="w-3.5 h-3.5" />
              โหลดแอป APK
            </Link>
          </div>
        </form>
      </div>
    </div>
  );
}

export default function LoginPage() {
  return (
    <Suspense fallback={<div className="min-h-screen bg-slate-950" />}>
      <LoginForm />
    </Suspense>
  );
}
