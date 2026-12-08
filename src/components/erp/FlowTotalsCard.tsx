"use client";

import { useEffect, useRef, useState } from "react";
import { Check, Loader2, AlertCircle } from "lucide-react";
import { DiscountType, formatMoney, VatMode } from "@/lib/erp-calc";

export type FlowTotalsSaveStatus = "idle" | "saving" | "saved" | "error";

export interface FlowTotalsCardProps {
  subtotal: number;
  discountType: DiscountType | string;
  discountValue: number;
  discountAmount: number;
  afterDiscount: number;
  priceBeforeVat: number;
  vatMode: VatMode | string;
  vatRate: number;
  vatAmount: number;
  grandTotal: number;
  whtEnabled: boolean;
  whtRate: number;
  whtAmount: number;
  netPayable: number;
  bahtText: string;
  showStamp: boolean;

  onChangeDiscountType: (next: DiscountType) => void;
  onChangeDiscountValue: (next: number) => void;
  onChangeVatMode: (next: VatMode) => void;
  onToggleWht: (enabled: boolean) => void;
  onChangeWhtRate: (rate: number) => void;
  onChangeWht?: (enabled: boolean, rate: number) => void;
  onToggleShowStamp: (show: boolean) => void;

  readOnly?: boolean;
  readOnlyMessage?: string;
  disabled?: boolean;
  saveStatus?: FlowTotalsSaveStatus;
  saveError?: string;
  className?: string;
}

const STANDARD_WHT_RATES = [1, 1.5, 2, 3, 5] as const;

function PillSwitch({
  checked,
  disabled,
  ariaLabel,
  onChange,
}: {
  checked: boolean;
  disabled?: boolean;
  ariaLabel: string;
  onChange: (next: boolean) => void;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={ariaLabel}
      disabled={disabled}
      onClick={() => {
        if (!disabled) onChange(!checked);
      }}
      className={`relative inline-flex h-[22px] w-10 shrink-0 items-center rounded-full transition-colors duration-200 focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500/60 focus-visible:ring-offset-1 ${
        checked ? "bg-sky-500" : "bg-slate-200"
      } ${disabled ? "opacity-50 cursor-not-allowed" : "cursor-pointer"}`}
    >
      <span
        className={`inline-block h-[18px] w-[18px] rounded-full bg-white shadow-xs transition-transform duration-200 ${
          checked ? "translate-x-[20px]" : "translate-x-[2px]"
        }`}
      />
    </button>
  );
}

export default function FlowTotalsCard({
  subtotal,
  discountType,
  discountValue,
  discountAmount,
  afterDiscount,
  priceBeforeVat,
  vatMode,
  vatRate,
  vatAmount,
  grandTotal,
  whtEnabled,
  whtRate,
  whtAmount,
  netPayable,
  bahtText,
  showStamp,
  onChangeDiscountType,
  onChangeDiscountValue,
  onChangeVatMode,
  onToggleWht,
  onChangeWhtRate,
  onChangeWht,
  onToggleShowStamp,
  readOnly = false,
  readOnlyMessage,
  disabled = false,
  saveStatus = "idle",
  saveError,
  className = "",
}: FlowTotalsCardProps) {
  const isLocked = readOnly || disabled;
  const normalizedDiscountType: DiscountType =
    discountType === "PERCENT" ? "PERCENT" : "AMOUNT";
  const vatEnabled = vatMode !== "NO_VAT";

  // Remember last active VAT mode (EXCLUDE_VAT vs INCLUDE_VAT) across ON/OFF toggles
  const lastActiveVatModeRef = useRef<"EXCLUDE_VAT" | "INCLUDE_VAT">(
    vatMode === "INCLUDE_VAT" ? "INCLUDE_VAT" : "EXCLUDE_VAT"
  );
  useEffect(() => {
    if (vatMode === "EXCLUDE_VAT" || vatMode === "INCLUDE_VAT") {
      lastActiveVatModeRef.current = vatMode;
    }
  }, [vatMode]);

  // Smooth local text buffer for the inline discount number input so typing never fights cursor
  const isEditingDiscountRef = useRef(false);
  const [discountText, setDiscountText] = useState<string>(() =>
    discountValue > 0 ? String(discountValue) : ""
  );

  useEffect(() => {
    if (!isEditingDiscountRef.current) {
      setDiscountText(discountValue > 0 ? String(discountValue) : "");
    }
  }, [discountValue]);

  const displayWhtRate = whtEnabled ? whtRate : whtRate > 0 ? whtRate : 3;
  const whtRateOptions: number[] = STANDARD_WHT_RATES.includes(
    displayWhtRate as (typeof STANDARD_WHT_RATES)[number]
  )
    ? [...STANDARD_WHT_RATES]
    : [...STANDARD_WHT_RATES, displayWhtRate].sort((a, b) => a - b);

  function handleDiscountInputChange(raw: string) {
    setDiscountText(raw);
    const trimmed = raw.trim();
    if (trimmed === "") {
      onChangeDiscountValue(0);
      return;
    }
    const parsed = Number(trimmed);
    if (Number.isFinite(parsed)) {
      const clamped =
        normalizedDiscountType === "PERCENT"
          ? Math.min(100, Math.max(0, parsed))
          : Math.max(0, parsed);
      onChangeDiscountValue(clamped);
    }
  }

  function handleVatSwitch(nextOn: boolean) {
    if (nextOn) {
      onChangeVatMode(lastActiveVatModeRef.current || "EXCLUDE_VAT");
    } else {
      onChangeVatMode("NO_VAT");
    }
  }

  return (
    <div
      className={`bg-white rounded-2xl border border-slate-200/90 shadow-xs p-5 text-sm ${className}`}
    >
      {/* Top Totals Block: Subtotal, Discount, After Discount */}
      <div className="space-y-2.5">
        {/* Row 1: รวมเป็นเงิน */}
        <div className="flex items-center justify-between gap-3">
          <span className="text-slate-600 font-medium">รวมเป็นเงิน</span>
          <span className="font-sans tabular-nums font-medium text-slate-900">
            ฿{formatMoney(subtotal)}
          </span>
        </div>

        {/* Row 2: ส่วนลด + compact input + % / บาท toggle */}
        <div className="flex items-center justify-between gap-2 flex-wrap sm:flex-nowrap">
          <div className="flex items-center gap-1.5 flex-wrap">
            <span className="text-slate-600 font-medium">ส่วนลด</span>
            <input
              type="number"
              inputMode="decimal"
              min={0}
              max={normalizedDiscountType === "PERCENT" ? 100 : undefined}
              step="0.01"
              disabled={isLocked}
              placeholder="0.00"
              aria-label="จำนวนส่วนลด"
              value={discountText}
              onFocus={() => {
                isEditingDiscountRef.current = true;
              }}
              onBlur={() => {
                isEditingDiscountRef.current = false;
                setDiscountText(discountValue > 0 ? String(discountValue) : "");
              }}
              onChange={(e) => handleDiscountInputChange(e.target.value)}
              className="w-[76px] px-2 py-1 rounded-md border border-slate-300 bg-white text-right text-xs font-sans tabular-nums text-slate-800 placeholder:text-slate-400 focus:border-sky-500 focus:outline-none focus:ring-1 focus:ring-sky-500/30 disabled:bg-slate-100 disabled:text-slate-400"
            />
            <div
              className="inline-flex rounded-md border border-slate-200 bg-slate-100 p-0.5 text-[11px] font-semibold"
              role="group"
              aria-label="หน่วยส่วนลด"
            >
              <button
                type="button"
                disabled={isLocked}
                onClick={() => onChangeDiscountType("PERCENT")}
                className={`px-1.5 py-0.5 rounded transition-colors ${
                  normalizedDiscountType === "PERCENT"
                    ? "bg-white text-sky-600 shadow-2xs"
                    : "text-slate-500 hover:text-slate-800"
                } ${isLocked ? "cursor-not-allowed opacity-60" : "cursor-pointer"}`}
              >
                %
              </button>
              <button
                type="button"
                disabled={isLocked}
                onClick={() => onChangeDiscountType("AMOUNT")}
                className={`px-1.5 py-0.5 rounded transition-colors ${
                  normalizedDiscountType === "AMOUNT"
                    ? "bg-white text-sky-600 shadow-2xs"
                    : "text-slate-500 hover:text-slate-800"
                } ${isLocked ? "cursor-not-allowed opacity-60" : "cursor-pointer"}`}
              >
                บาท
              </button>
            </div>
          </div>
          <span
            className={`font-sans tabular-nums font-medium ${
              discountAmount > 0 ? "text-rose-600" : "text-sky-600"
            }`}
          >
            {discountAmount > 0
              ? `-฿${formatMoney(discountAmount)}`
              : `฿${formatMoney(0)}`}
          </span>
        </div>

        {/* Row 3: จำนวนเงินหลังหักส่วนลด */}
        <div className="flex items-center justify-between gap-3">
          <span className="text-slate-600 font-medium">จำนวนเงินหลังหักส่วนลด</span>
          <span className="font-sans tabular-nums font-medium text-slate-900">
            ฿{formatMoney(afterDiscount)}
          </span>
        </div>
      </div>

      {/* Divider */}
      <div className="my-3 border-t border-slate-100" />

      {/* Middle Tax Block: VAT 7% + Grand Total */}
      <div className="space-y-2.5">
        {vatMode === "INCLUDE_VAT" && (
          <div className="flex items-center justify-between gap-3 text-xs text-slate-500">
            <span>มูลค่าก่อนภาษีมูลค่าเพิ่ม</span>
            <span className="font-sans tabular-nums">
              ฿{formatMoney(priceBeforeVat)}
            </span>
          </div>
        )}

        {/* Row 4: ภาษีมูลค่าเพิ่ม 7% + Toggle Switch + Mode Selector */}
        <div className="flex items-center justify-between gap-2 flex-wrap sm:flex-nowrap">
          <div className="flex items-center gap-2 flex-wrap">
            <span className="text-slate-700 font-medium">
              ภาษีมูลค่าเพิ่ม {vatRate}%
            </span>
            <PillSwitch
              checked={vatEnabled}
              disabled={isLocked}
              ariaLabel="เปิดหรือปิดภาษีมูลค่าเพิ่ม 7%"
              onChange={handleVatSwitch}
            />
            {vatEnabled && (
              <select
                value={vatMode === "INCLUDE_VAT" ? "INCLUDE_VAT" : "EXCLUDE_VAT"}
                disabled={isLocked}
                aria-label="รูปแบบการคำนวณภาษีมูลค่าเพิ่ม"
                onChange={(e) => onChangeVatMode(e.target.value as VatMode)}
                className="px-2 py-0.5 rounded-md border border-slate-200 bg-slate-50 text-[11px] font-semibold text-slate-700 focus:border-sky-500 focus:outline-none disabled:opacity-60"
              >
                <option value="EXCLUDE_VAT">ไม่รวมภาษี</option>
                <option value="INCLUDE_VAT">รวมภาษีแล้ว</option>
              </select>
            )}
          </div>
          <span className="font-sans tabular-nums font-medium text-slate-800">
            ฿{formatMoney(vatAmount)}
          </span>
        </div>

        {/* Row 5: รวมทั้งสิ้น (bold blue) */}
        <div className="flex items-center justify-between gap-3 pt-1">
          <span className="font-bold text-base text-slate-900">รวมทั้งสิ้น</span>
          <span className="font-sans tabular-nums font-bold text-base text-sky-600">
            ฿{formatMoney(grandTotal)}
          </span>
        </div>
      </div>

      {/* Divider */}
      <div className="my-3 border-t border-slate-100" />

      {/* WHT Block */}
      <div className="space-y-2.5">
        {/* Row 6: หัก ณ ที่จ่าย + Toggle Switch + Rate Dropdown */}
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <span className="text-slate-700 font-medium">หัก ณ ที่จ่าย</span>
            <PillSwitch
              checked={whtEnabled}
              disabled={isLocked}
              ariaLabel="เปิดหรือปิดหักภาษี ณ ที่จ่าย"
              onChange={(nextEnabled) => {
                const effectiveRate = nextEnabled && whtRate <= 0 ? 3 : whtRate;
                if (onChangeWht) {
                  onChangeWht(nextEnabled, effectiveRate);
                } else {
                  if (nextEnabled && whtRate <= 0) {
                    onChangeWhtRate(3);
                  }
                  onToggleWht(nextEnabled);
                }
              }}
            />
          </div>
          <select
            value={displayWhtRate}
            disabled={isLocked}
            aria-label="อัตราภาษีหัก ณ ที่จ่าย"
            onChange={(e) => {
              const nextRate = Number(e.target.value);
              if (Number.isFinite(nextRate)) {
                if (onChangeWht) {
                  onChangeWht(true, nextRate);
                } else {
                  onChangeWhtRate(nextRate);
                  if (!whtEnabled) onToggleWht(true);
                }
              }
            }}
            className={`min-w-[88px] px-2.5 py-1 rounded-md border text-xs font-sans tabular-nums font-semibold transition-colors focus:border-sky-500 focus:outline-none ${
              whtEnabled
                ? "border-slate-300 bg-white text-slate-800"
                : "border-slate-200 bg-slate-50 text-slate-400"
            } disabled:cursor-not-allowed disabled:opacity-60`}
          >
            {whtRateOptions.map((r) => (
              <option key={r} value={r}>
                {r}%
              </option>
            ))}
          </select>
        </div>

        {whtEnabled && (
          <div className="space-y-1.5 pt-0.5">
            <div className="flex items-center justify-between gap-3 text-amber-700">
              <span className="font-medium">ภาษีหัก ณ ที่จ่าย {whtRate}%</span>
              <span className="font-sans tabular-nums font-semibold">
                ฿{formatMoney(whtAmount)}
              </span>
            </div>
            <div className="flex items-center justify-between gap-3 pt-0.5">
              <span className="font-bold text-emerald-700">ยอดชำระ</span>
              <span className="font-sans tabular-nums font-bold text-base text-emerald-700">
                ฿{formatMoney(netPayable)}
              </span>
            </div>
          </div>
        )}
      </div>

      {/* Divider */}
      <div className="my-3 border-t border-slate-100" />

      {/* Row 7: ลายเซ็นอิเล็กทรอนิกส์และตรายาง + Toggle Switch */}
      <div className="flex items-center justify-between gap-3">
        <span className="text-slate-700 font-medium">
          ลายเซ็นอิเล็กทรอนิกส์และตรายาง
        </span>
        <PillSwitch
          checked={showStamp}
          disabled={isLocked}
          ariaLabel="เปิดหรือปิดลายเซ็นอิเล็กทรอนิกส์และตรายาง"
          onChange={onToggleShowStamp}
        />
      </div>

      {/* Footer: Save Status Pill + Thai Baht Text */}
      <div className="mt-3 pt-2.5 border-t border-slate-100 flex flex-wrap items-center justify-between gap-2">
        <div className="min-h-[20px] flex items-center">
          {saveStatus === "saving" && (
            <span className="inline-flex items-center gap-1 rounded-full bg-sky-50 border border-sky-200 px-2.5 py-0.5 text-[11px] font-semibold text-sky-700">
              <Loader2 className="w-3 h-3 animate-spin" />
              กำลังบันทึก...
            </span>
          )}
          {saveStatus === "saved" && (
            <span className="inline-flex items-center gap-1 rounded-full bg-emerald-50 border border-emerald-200 px-2.5 py-0.5 text-[11px] font-semibold text-emerald-700">
              <Check className="w-3 h-3" />
              บันทึกแล้ว
            </span>
          )}
          {saveStatus === "error" && (
            <span className="inline-flex items-center gap-1 rounded-full bg-red-50 border border-red-200 px-2.5 py-0.5 text-[11px] font-semibold text-red-700">
              <AlertCircle className="w-3 h-3" />
              {saveError || "บันทึกไม่สำเร็จ"}
            </span>
          )}
          {readOnly && saveStatus === "idle" && (
            <span className="text-[11px] text-slate-400">
              {readOnlyMessage || "เอกสารถูกยกเลิกแล้ว (ดูได้อย่างเดียว)"}
            </span>
          )}
        </div>
        <p className="text-xs text-slate-500 text-right ml-auto">({bahtText})</p>
      </div>
    </div>
  );
}
