"use client";

import { useEffect, useState } from "react";
import { Plus, Trash2, Tag, CheckCircle2, CloudUpload } from "lucide-react";
import { formatMoney } from "@/lib/erp-calc";

interface PriceRow {
  key: string;
  kind: "PROFILE" | "GLASS" | "HARDWARE";
  brand: string;
  code: string;
  name: string;
  thickness: string;
  color: string;
  unit: string;
  stockM: number;
  price: number;
  updatedAt: string;
}

export default function ErpCloudPricesPage() {
  const [rows, setRows] = useState<PriceRow[]>([]);
  const [tab, setTab] = useState<"ALL" | "PROFILE" | "GLASS" | "HARDWARE">("ALL");
  const [showNew, setShowNew] = useState(false);
  const [kind, setKind] = useState<"PROFILE" | "GLASS" | "HARDWARE">("PROFILE");
  const [brand, setBrand] = useState("ICONIQ");
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [thickness, setThickness] = useState("1.2 มม.");
  const [color, setColor] = useState("อบดำ (8816)");
  const [unit, setUnit] = useState("เส้น");
  const [stockM, setStockM] = useState(6.4);
  const [price, setPrice] = useState(0);
  const [saving, setSaving] = useState(false);
  const [deletingKey, setDeletingKey] = useState<string | null>(null);
  const [toast, setToast] = useState("");
  const [error, setError] = useState("");

  function parsePriceRows(
    overrides: Array<{ key: string; kind: string; payloadJson: string; updatedAt: string }>
  ): PriceRow[] {
    const parsed: PriceRow[] = [];
    for (const p of overrides) {
      try {
        const obj = JSON.parse(p.payloadJson) as Record<string, unknown>;
        parsed.push({
          key: p.key,
          kind: (p.kind as PriceRow["kind"]) || "PROFILE",
          brand: String(obj.brand ?? ""),
          code: String(obj.code ?? ""),
          name: String(obj.name ?? ""),
          thickness: String(obj.thickness ?? ""),
          color: String(obj.color ?? ""),
          unit: String(obj.unit ?? (p.kind === "PROFILE" ? "เส้น" : p.kind === "GLASS" ? "ตร.ม." : "ชิ้น")),
          stockM: Number(obj.stockM) || 6.4,
          price: Number(obj.pricePerBar ?? obj.price) || 0,
          updatedAt: p.updatedAt,
        });
      } catch {
        // ignore malformed row
      }
    }
    return parsed;
  }

  async function load() {
    try {
      const res = await fetch("/api/erp/formulas");
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ไม่สามารถโหลดรายการราคาคลาวด์ได้");
        return;
      }
      const d = await res.json();
      setRows(parsePriceRows(d.priceOverrides || []));
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    }
  }

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch("/api/erp/formulas", { signal: ac.signal })
      .then(async (res) => {
        if (!active) return;
        if (!res.ok) {
          const d = await res.json().catch(() => ({}));
          if (!active) return;
          setError(d.error || "ไม่สามารถโหลดรายการราคาคลาวด์ได้");
          return;
        }
        const d = await res.json();
        if (!active) return;
        setRows(parsePriceRows(d.priceOverrides || []));
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, []);

  function notify(msg: string) {
    setToast(msg);
    setTimeout(() => setToast(""), 3500);
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!code.trim() && !name.trim()) return;
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      let key = "";
      let payload: Record<string, unknown> = {};
      if (kind === "PROFILE") {
        const skuKey = `${brand.trim()}|${code.trim()}|${thickness.trim()}|${color.trim()}`;
        key = `PROFILE::${skuKey}`;
        payload = {
          skuKey,
          brand: brand.trim(),
          code: code.trim(),
          name: name.trim() || code.trim(),
          thickness: thickness.trim(),
          color: color.trim(),
          stockM,
          pricePerBar: price,
          inStock: true,
        };
      } else {
        const rateKey = `${kind}|${code.trim() || name.trim()}`;
        key = `${kind}::${rateKey}`;
        payload = {
          rateKey,
          category: kind,
          code: code.trim(),
          name: name.trim() || code.trim(),
          unit: unit.trim() || (kind === "GLASS" ? "ตร.ม." : "ชิ้น"),
          price,
        };
      }

      const res = await fetch("/api/erp/formulas", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          priceOverrides: [{ key, kind, payloadJson: JSON.stringify(payload) }],
        }),
      });
      if (res.ok) {
        setShowNew(false);
        setCode("");
        setName("");
        setPrice(0);
        notify("บันทึกราคาขึ้นคลาวด์แล้ว — แอป Android ทุกเครื่องจะอัปเดตราคาอัตโนมัติเมื่อซิงค์");
        await load();
      } else {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "บันทึกราคาไม่สำเร็จ");
      }
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setSaving(false);
    }
  }

  async function handleDelete(r: PriceRow) {
    if (deletingKey) return;
    if (!confirm(`ลบรายการราคาคลาวด์ ${r.code || r.name} (กลับไปใช้ราคามาตรฐานในแอป)?`)) return;
    setDeletingKey(r.key);
    setError("");
    try {
      const res = await fetch(`/api/erp/formulas?kind=price&id=${encodeURIComponent(r.key)}`, {
        method: "DELETE",
      });
      if (!res.ok) {
        const d = await res.json().catch(() => ({}));
        setError(d.error || "ลบรายการราคาไม่สำเร็จ");
        return;
      }
      notify("ลบราคากำหนดเองแล้ว (แอปทุกเครื่องจะกลับใช้ราคามาตรฐานเมื่อซิงค์)");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setDeletingKey(null);
    }
  }

  const filtered = tab === "ALL" ? rows : rows.filter((r) => r.kind === tab);

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">ราคาวัสดุคลาวด์ (อลูมิเนียม • กระจก • อุปกรณ์)</h1>
          <p className="text-sm text-slate-500">
            แก้ไขหรือตั้งราคาร้านบนคอมพิวเตอร์ครั้งเดียว ซิงค์ลงแอป Android APK ทุกเครื่องอัตโนมัติ (2 ทาง)
          </p>
        </div>
        <button
          type="button"
          onClick={() => setShowNew((v) => !v)}
          className="inline-flex items-center gap-1.5 px-4 py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-sm font-semibold shadow-sm"
        >
          <Plus className="w-4 h-4" />
          ตั้งราคาวัสดุใหม่ (ซิงค์คลาวด์)
        </button>
      </div>

      {toast && (
        <div className="flex items-center gap-2 rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          <CheckCircle2 className="w-4 h-4" />
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {showNew && (
        <form onSubmit={handleSave} className="bg-white rounded-2xl border border-emerald-200 p-6 space-y-4 shadow-sm">
          <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
            <CloudUpload className="w-4 h-4 text-emerald-600" />
            ตั้งราคาวัสดุกำหนดเอง (Override)
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-4 gap-3">
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">หมวดวัสดุ</label>
              <select
                value={kind}
                onChange={(e) => {
                  const k = e.target.value as PriceRow["kind"];
                  setKind(k);
                  setUnit(k === "PROFILE" ? "เส้น" : k === "GLASS" ? "ตร.ม." : "ชิ้น");
                }}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm bg-white font-semibold"
              >
                <option value="PROFILE">เส้นอลูมิเนียม (บาท/เส้น)</option>
                <option value="GLASS">กระจก (บาท/ตร.ม.)</option>
                <option value="HARDWARE">อุปกรณ์ฮาร์ดแวร์ (บาท/ชิ้น-ชุด)</option>
              </select>
            </div>
            {kind === "PROFILE" && (
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">ยี่ห้อ / ซีรีส์</label>
                <input
                  value={brand}
                  onChange={(e) => setBrand(e.target.value)}
                  placeholder="ICONIQ / ALUMET / ALUFRAME / ORM"
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            )}
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">รหัสสินค้า / รหัสเส้น *</label>
              <input
                required={kind === "PROFILE"}
                value={code}
                onChange={(e) => setCode(e.target.value)}
                placeholder={kind === "PROFILE" ? "เช่น iS-0101" : "รหัส (ถ้ามี)"}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ชื่อรายการ *</label>
              <input
                required
                value={name}
                onChange={(e) => setName(e.target.value)}
                placeholder={kind === "GLASS" ? "เช่น กระจกเขียวใส 6 มม." : "ชื่อวัสดุ"}
                className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
              />
            </div>

            {kind === "PROFILE" ? (
              <>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">ความหนา</label>
                  <input
                    value={thickness}
                    onChange={(e) => setThickness(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">สีอลูมิเนียม</label>
                  <input
                    value={color}
                    onChange={(e) => setColor(e.target.value)}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-600 mb-1">ความยาวเส้น (เมตร)</label>
                  <input
                    type="number"
                    min="0.1"
                    step="0.1"
                    value={stockM}
                    onChange={(e) => setStockM(Math.max(0.1, Number(e.target.value) || 6.4))}
                    className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm text-right font-mono"
                  />
                </div>
              </>
            ) : (
              <div>
                <label className="block text-xs font-semibold text-slate-600 mb-1">หน่วย</label>
                <input
                  value={unit}
                  onChange={(e) => setUnit(e.target.value)}
                  className="w-full px-3 py-2 rounded-xl border border-slate-300 text-sm"
                />
              </div>
            )}

            <div>
              <label className="block text-xs font-semibold text-slate-600 mb-1">ราคาใหม่ (บาท) *</label>
              <input
                type="number"
                min="0"
                step="0.01"
                required
                value={price}
                onChange={(e) => setPrice(Math.max(0, Number(e.target.value) || 0))}
                className="w-full px-3 py-2 rounded-xl border border-emerald-400 bg-emerald-50/40 text-sm text-right font-mono font-bold"
              />
            </div>
          </div>

          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setShowNew(false)} className="px-4 py-2 text-sm text-slate-600">
              ยกเลิก
            </button>
            <button
              type="submit"
              disabled={saving}
              className="px-5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-sm font-semibold"
            >
              {saving ? "กำลังบันทึก..." : "บันทึกขึ้นคลาวด์"}
            </button>
          </div>
        </form>
      )}

      <div className="inline-flex rounded-xl bg-white border border-slate-200 p-1 text-xs font-semibold">
        {(["ALL", "PROFILE", "GLASS", "HARDWARE"] as const).map((t) => (
          <button
            key={t}
            type="button"
            onClick={() => setTab(t)}
            className={`px-3.5 py-1.5 rounded-lg ${
              tab === t ? "bg-blue-700 text-white" : "text-slate-600 hover:bg-slate-100"
            }`}
          >
            {t === "ALL"
              ? `ทั้งหมด (${rows.length})`
              : t === "PROFILE"
              ? "เส้นอลูมิเนียม"
              : t === "GLASS"
              ? "กระจก"
              : "อุปกรณ์ฮาร์ดแวร์"}
          </button>
        ))}
      </div>

      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 border-b border-slate-200 text-left text-xs font-bold text-slate-600">
            <tr>
              <th className="px-4 py-3">หมวด</th>
              <th className="px-4 py-3">รหัส / รายการ</th>
              <th className="px-4 py-3">สเปก (ยี่ห้อ / หนา / สี)</th>
              <th className="px-4 py-3 text-right">ราคาคลาวด์ (บาท)</th>
              <th className="px-4 py-3 text-right">จัดการ</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {filtered.length === 0 ? (
              <tr>
                <td colSpan={5} className="px-4 py-12 text-center text-slate-400">
                  <Tag className="w-8 h-8 mx-auto mb-2 text-slate-300" />
                  ยังไม่มีรายการปรับราคาคลาวด์ — ราคาที่แก้ในแอป Android หรือกดเพิ่มด้านบนจะซิงค์มาแสดงที่นี่อัตโนมัติ
                </td>
              </tr>
            ) : (
              filtered.map((r) => (
                <tr key={r.key} className="hover:bg-slate-50/70">
                  <td className="px-4 py-3">
                    <span className="text-[11px] font-bold px-2 py-0.5 rounded-full bg-blue-50 text-blue-800">
                      {r.kind === "PROFILE" ? "อลูมิเนียม" : r.kind === "GLASS" ? "กระจก" : "อุปกรณ์"}
                    </span>
                  </td>
                  <td className="px-4 py-3">
                    <p className="font-semibold text-slate-900">
                      {r.code ? <span className="font-mono text-blue-700 mr-1.5">{r.code}</span> : ""}
                      {r.name}
                    </p>
                  </td>
                  <td className="px-4 py-3 text-xs text-slate-600">
                    {r.kind === "PROFILE"
                      ? `${r.brand} · ${r.thickness} · ${r.color} (${r.stockM} ม.)`
                      : `หน่วย: ${r.unit}`}
                  </td>
                  <td className="px-4 py-3 text-right font-mono font-bold text-emerald-700">
                    ฿{formatMoney(r.price)}/{r.unit}
                  </td>
                  <td className="px-4 py-3 text-right">
                    <button
                      type="button"
                      disabled={deletingKey === r.key}
                      onClick={() => handleDelete(r)}
                      className="p-1.5 rounded-lg text-slate-400 hover:text-red-600 disabled:opacity-40"
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
