"use client";

import { useEffect, useState } from "react";
import { useParams } from "next/navigation";
import Link from "next/link";
import { ArrowLeft, Printer } from "lucide-react";
import { formatMoney, formatThaiDate } from "@/lib/erp-calc";

interface WhtDetail {
  id: string;
  certNumber: string;
  bookNo: string;
  seqNo: string;
  formType: string;
  payeeName: string;
  payeeTaxId: string;
  payeeAddress: string;
  paymentDate: string;
  incomeTypeCode: string;
  incomeDescription: string;
  amountPaid: number;
  whtRate: number;
  whtAmount: number;
  bahtText: string;
  payerCondition: string;
}

interface CompanyInfo {
  nameTh: string;
  taxId: string;
  addressTh: string;
  stampUrl?: string | null;
}

const DEFAULT_COMPANY_FALLBACK: CompanyInfo = {
  nameTh: "บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
  taxId: "0135565024403",
  addressTh: "43/19 หมู่ 3 ตำบลบึงกาสาม อำเภอหนองเสือ จังหวัดปทุมธานี 12170",
  stampUrl: null,
};

function CheckBox({ checked, label }: { checked: boolean; label: string }) {
  return (
    <span className="inline-flex items-center gap-1 mr-3">
      <span className="inline-flex items-center justify-center w-3.5 h-3.5 border border-slate-800 text-[10px] font-bold">
        {checked ? "✓" : ""}
      </span>
      <span>{label}</span>
    </span>
  );
}

function TaxIdBoxes({ taxId }: { taxId: string }) {
  const digits = String(taxId || "").replace(/\D/g, "").padEnd(13, " ").slice(0, 13);
  const groups = [
    digits.slice(0, 1),
    digits.slice(1, 5),
    digits.slice(5, 10),
    digits.slice(10, 12),
    digits.slice(12, 13),
  ];
  return (
    <span className="inline-flex items-center gap-0.5 font-mono text-[11px] font-bold">
      {groups.map((grp, gi) => (
        <span key={gi} className="inline-flex items-center">
          {grp.split("").map((ch, ci) => (
            <span
              key={ci}
              className="inline-flex items-center justify-center w-4 h-5 border border-slate-800 -ml-px first:ml-0 bg-white"
            >
              {ch.trim()}
            </span>
          ))}
          {gi < groups.length - 1 && <span className="mx-0.5">-</span>}
        </span>
      ))}
    </span>
  );
}

function Wht50TawiSheet({
  cert,
  company,
  copyNo,
}: {
  cert: WhtDetail;
  company: CompanyInfo;
  copyNo: 1 | 2;
}) {
  const incomeRows = [
    { code: "40_1_SALARY", label: "1. เงินเดือน ค่าจ้าง เบี้ยเลี้ยง โบนัส ฯลฯ ตามมาตรา 40(1)" },
    { code: "40_2_COMMISSION", label: "2. ค่าธรรมเนียม ค่านายหน้า ฯลฯ ตามมาตรา 40(2)" },
    { code: "40_3_ROYALTY", label: "3. ค่าแห่งลิขสิทธิ์ ฯลฯ ตามมาตรา 40(3)" },
    { code: "40_6_PROFESSION", label: "4. ค่าวิชาชีพอิสระ ตามมาตรา 40(6)" },
    {
      code: "40_8_SERVICE",
      label: "5. เงินได้อื่น ๆ (ระบุ: ค่าจ้างทำของ / ค่าบริการ / ค่าเช่า / ค่าขนส่ง)",
      matches: ["40_8_SERVICE", "40_8_RENT", "40_8_TRANSPORT", "40_8_OTHER"],
    },
  ];

  return (
    <div className="wht-sheet bg-white text-slate-900 w-[210mm] min-h-[297mm] print:w-auto print:min-h-[256mm] mx-auto p-[12mm] print:p-0 shadow-lg print:shadow-none print:m-0 text-[11.5px] leading-snug space-y-3">
      <div className="flex items-start justify-between border-b-2 border-slate-900 pb-2">
        <div className="text-[10.5px]">
          <p className="font-bold text-slate-900">
            {copyNo === 1
              ? "ฉบับที่ 1 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย ใช้แนบพร้อมกับแบบแสดงรายการภาษี)"
              : "ฉบับที่ 2 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย เก็บไว้เป็นหลักฐาน)"}
          </p>
          <p className="text-slate-500 text-[9.5px]">
            {copyNo === 1 ? "COPY 1 — For Payee (Attach to Tax Return)" : "COPY 2 — For Payee (Keep as Reference)"}
          </p>
        </div>
        <div className="text-right text-[11px]">
          <p>
            เล่มที่ {cert.bookNo || "..........."} เลขที่ <strong className="font-mono">{cert.certNumber}</strong>
          </p>
        </div>
      </div>

      <div className="text-center py-1">
        <h1 className="text-[16px] font-bold">หนังสือรับรองการหักภาษี ณ ที่จ่าย</h1>
        <p className="text-[11px] font-semibold">ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร</p>
      </div>

      {/* Box 1: Payer */}
      <div className="border border-slate-800 rounded p-3 space-y-1.5">
        <div className="flex flex-wrap justify-between items-center gap-2">
          <p className="font-bold">ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :</p>
          <div className="flex items-center gap-1.5">
            <span className="text-[10.5px] font-semibold">เลขประจำตัวผู้เสียภาษีอากร</span>
            <TaxIdBoxes taxId={company.taxId} />
          </div>
        </div>
        <p>
          <span className="font-semibold">ชื่อ: </span>
          {company.nameTh}
        </p>
        <p>
          <span className="font-semibold">ที่อยู่: </span>
          {company.addressTh}
        </p>
      </div>

      {/* Box 2: Payee */}
      <div className="border border-slate-800 rounded p-3 space-y-1.5">
        <div className="flex flex-wrap justify-between items-center gap-2">
          <p className="font-bold">ผู้ถูกหักภาษี ณ ที่จ่าย :</p>
          <div className="flex items-center gap-1.5">
            <span className="text-[10.5px] font-semibold">เลขประจำตัวผู้เสียภาษีอากร / บัตร ปชช.</span>
            <TaxIdBoxes taxId={cert.payeeTaxId} />
          </div>
        </div>
        <p>
          <span className="font-semibold">ชื่อ: </span>
          {cert.payeeName}
        </p>
        <p>
          <span className="font-semibold">ที่อยู่: </span>
          {cert.payeeAddress || "-"}
        </p>
        <div className="pt-1.5 border-t border-slate-300 flex flex-wrap items-center">
          <span className="font-semibold mr-3">ลำดับที่ {cert.seqNo || "1"} ในแบบ:</span>
          <CheckBox checked={cert.formType === "PND1A"} label="(1) ภ.ง.ด.1ก" />
          <CheckBox checked={false} label="(2) ภ.ง.ด.1ก พิเศษ" />
          <CheckBox checked={false} label="(3) ภ.ง.ด.2" />
          <CheckBox checked={cert.formType === "PND3"} label="(4) ภ.ง.ด.3" />
          <CheckBox checked={false} label="(5) ภ.ง.ด.2ก" />
          <CheckBox checked={false} label="(6) ภ.ง.ด.3ก" />
          <CheckBox checked={cert.formType === "PND53"} label="(7) ภ.ง.ด.53" />
        </div>
      </div>

      {/* Box 3: Income Table */}
      <table className="w-full border-collapse border border-slate-800">
        <thead>
          <tr className="bg-slate-100 text-[11px]">
            <th className="border border-slate-800 p-2 text-left">ประเภทเงินได้พึงประเมินที่จ่าย</th>
            <th className="border border-slate-800 p-2 text-center w-28">วัน เดือน หรือปีภาษี ที่จ่าย</th>
            <th className="border border-slate-800 p-2 text-right w-32">จำนวนเงินที่จ่าย (บาท)</th>
            <th className="border border-slate-800 p-2 text-right w-32">ภาษีที่หักและนำส่งไว้ (บาท)</th>
          </tr>
        </thead>
        <tbody>
          {incomeRows.map((row) => {
            const matched =
              row.code === cert.incomeTypeCode ||
              (row.matches && row.matches.includes(cert.incomeTypeCode));
            return (
              <tr key={row.code}>
                <td className="border border-slate-800 p-2">
                  <p>{row.label}</p>
                  {matched && (
                    <p className="text-[10.5px] font-semibold text-blue-900 mt-0.5 pl-3">
                      → {cert.incomeDescription} (อัตรา {cert.whtRate}%)
                    </p>
                  )}
                </td>
                <td className="border border-slate-800 p-2 text-center">
                  {matched ? formatThaiDate(cert.paymentDate) : ""}
                </td>
                <td className="border border-slate-800 p-2 text-right font-mono">
                  {matched ? formatMoney(cert.amountPaid) : ""}
                </td>
                <td className="border border-slate-800 p-2 text-right font-mono font-bold">
                  {matched ? formatMoney(cert.whtAmount) : ""}
                </td>
              </tr>
            );
          })}
          <tr className="bg-slate-100 font-bold">
            <td colSpan={2} className="border border-slate-800 p-2 text-right">
              รวมเงินที่จ่ายและภาษีที่หักนำส่ง
            </td>
            <td className="border border-slate-800 p-2 text-right font-mono">
              {formatMoney(cert.amountPaid)}
            </td>
            <td className="border border-slate-800 p-2 text-right font-mono">
              {formatMoney(cert.whtAmount)}
            </td>
          </tr>
          <tr>
            <td colSpan={4} className="border border-slate-800 p-2">
              <span className="font-bold">รวมเงินภาษีที่หักนำส่ง (ตัวอักษร): </span>
              <span className="font-semibold bg-slate-100 px-3 py-0.5 rounded">
                ( {cert.bahtText} )
              </span>
            </td>
          </tr>
        </tbody>
      </table>

      {/* Box 4: Payer condition */}
      <div className="border border-slate-800 rounded p-2.5 flex flex-wrap items-center">
        <span className="font-bold mr-3">ผู้จ่ายเงิน:</span>
        <CheckBox checked={cert.payerCondition === "WITHHOLD"} label="(1) หัก ณ ที่จ่าย" />
        <CheckBox checked={cert.payerCondition === "PAY_ALWAYS"} label="(2) ออกให้ตลอดไป" />
        <CheckBox checked={cert.payerCondition === "PAY_ONCE"} label="(3) ออกให้ครั้งเดียว" />
        <CheckBox checked={false} label="(4) อื่น ๆ" />
      </div>

      {/* Box 5: Certification & Signature */}
      <div className="border border-slate-800 rounded p-4 grid grid-cols-12 gap-4 items-end break-inside-avoid">
        <div className="col-span-6 text-[10px] text-slate-600 space-y-1">
          <p className="font-bold text-slate-800">คำเตือน:</p>
          <p>
            ผู้มีหน้าที่ออกหนังสือรับรองการหักภาษี ณ ที่จ่าย ฝ่าฝืนไม่ปฏิบัติตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร ต้องรับโทษทางอาญาตามมาตรา 35 แห่งประมวลรัษฎากร
          </p>
        </div>
        <div className="col-span-6 text-center space-y-2">
          <p className="text-[11px]">ขอรับรองว่าข้อความและตัวเลขดังกล่าวข้างต้นถูกต้องตรงกับความจริงทุกประการ</p>
          {company.stampUrl && (
            /* eslint-disable-next-line @next/next/no-img-element */
            <img
              src={company.stampUrl}
              alt="ตราประทับบริษัท"
              data-no-zoom="true"
              className="w-20 h-20 object-contain mx-auto opacity-90"
            />
          )}
          <div className="pt-4 space-y-1">
            <p>ลงชื่อ ........................................................................... ผู้จ่ายเงิน</p>
            <p>( {company.nameTh} )</p>
            <p>วันที่ออกหนังสือรับรอง: {formatThaiDate(cert.paymentDate)}</p>
          </div>
        </div>
      </div>
    </div>
  );
}

export default function PrintWht50TawiPage() {
  const params = useParams();
  const id = String(params.id);

  const [cert, setCert] = useState<WhtDetail | null>(null);
  const [company, setCompany] = useState<CompanyInfo | null>(null);
  const [loadError, setLoadError] = useState("");
  const [printMode, setPrintMode] = useState<"BOTH" | "ONE">("BOTH");

  useEffect(() => {
    let active = true;
    const ac = new AbortController();
    fetch(`/api/erp/wht/${id}`, { signal: ac.signal })
      .then(async (r) => {
        if (!active) return;
        if (!r.ok) {
          const d = await r.json().catch(() => ({}));
          if (!active) return;
          setLoadError(
            d.error ||
              (r.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงหนังสือรับรอง 50 ทวิ"
                : "ไม่พบหนังสือรับรอง 50 ทวิ")
          );
          return;
        }
        const d = await r.json();
        if (!active) return;
        if (!d?.cert) {
          setLoadError("ไม่พบหนังสือรับรอง 50 ทวิ");
          return;
        }
        setLoadError("");
        setCert(d.cert);
        setCompany(
          d.company
            ? {
                nameTh: d.company.nameTh || DEFAULT_COMPANY_FALLBACK.nameTh,
                taxId: d.company.taxId ?? "",
                addressTh: d.company.addressTh ?? "",
                stampUrl: d.company.stampUrl ?? null,
              }
            : DEFAULT_COMPANY_FALLBACK
        );
      })
      .catch((err) => {
        if (!active || err?.name === "AbortError") return;
        setLoadError("ไม่สามารถโหลดแบบฟอร์ม 50 ทวิได้ กรุณาลองใหม่");
      });
    return () => {
      active = false;
      ac.abort();
    };
  }, [id]);

  if (loadError) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-slate-200 p-8 max-w-md w-full text-center space-y-4">
          <p className="text-sm font-bold text-red-700">{loadError}</p>
          <Link
            href="/erp/wht"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            กลับรายการ 50 ทวิ
          </Link>
        </div>
      </div>
    );
  }

  if (!cert || !company) {
    return <div className="p-12 text-center text-sm text-slate-500">กำลังเตรียมแบบฟอร์ม 50 ทวิ...</div>;
  }

  return (
    <div className="min-h-screen bg-slate-200 py-6 print:min-h-0 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4 portrait; margin: 8mm 10mm; }
          ${
            printMode === "BOTH"
              ? `.wht-sheet { break-after: page; page-break-after: always; }
                 .wht-sheet:last-of-type { break-after: auto; page-break-after: auto; }`
              : `.wht-sheet { break-after: auto; page-break-after: auto; }`
          }
        }
      `}</style>

      <div className="max-w-[210mm] mx-auto mb-4 px-4 py-3 bg-slate-900 text-white rounded-xl flex flex-wrap items-center justify-between gap-2 print:hidden">
        <div className="flex items-center gap-3">
          <Link href="/erp/wht" className="text-slate-300 hover:text-white inline-flex items-center gap-1 text-xs font-semibold">
            <ArrowLeft className="w-4 h-4" />
            กลับรายการ 50 ทวิ
          </Link>
          <span className="text-sm font-bold">{cert.certNumber}</span>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => setPrintMode("ONE")}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold ${
              printMode === "ONE" ? "bg-blue-600 text-white" : "bg-slate-800 text-slate-300"
            }`}
          >
            ฉบับที่ 1 (1 หน้า)
          </button>
          <button
            type="button"
            onClick={() => setPrintMode("BOTH")}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold ${
              printMode === "BOTH" ? "bg-blue-600 text-white" : "bg-slate-800 text-slate-300"
            }`}
          >
            ฉบับที่ 1 + ฉบับที่ 2 (2 หน้า)
          </button>
          <button
            type="button"
            onClick={() => window.print()}
            className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold"
          >
            <Printer className="w-4 h-4" />
            พิมพ์ / บันทึก PDF 50 ทวิ
          </button>
        </div>
      </div>

      <div className="space-y-6 print:space-y-0">
        <Wht50TawiSheet cert={cert} company={company} copyNo={1} />
        {printMode === "BOTH" && <Wht50TawiSheet cert={cert} company={company} copyNo={2} />}
      </div>
    </div>
  );
}
