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
}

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

export default function PrintWht50TawiPage() {
  const params = useParams();
  const id = String(params.id);

  const [cert, setCert] = useState<WhtDetail | null>(null);
  const [company, setCompany] = useState<CompanyInfo | null>(null);

  useEffect(() => {
    fetch(`/api/erp/wht/${id}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (d?.cert) setCert(d.cert);
        if (d?.company) setCompany(d.company);
      });
  }, [id]);

  if (!cert || !company) {
    return <div className="p-12 text-center text-sm text-slate-500">กำลังเตรียมแบบฟอร์ม 50 ทวิ...</div>;
  }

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
    <div className="min-h-screen bg-slate-200 py-6 print:bg-white print:py-0">
      <style>{`
        @media print {
          @page { size: A4; margin: 0; }
        }
      `}</style>

      <div className="max-w-[210mm] mx-auto mb-4 px-4 py-3 bg-slate-900 text-white rounded-xl flex items-center justify-between print:hidden">
        <div className="flex items-center gap-3">
          <Link href="/erp/wht" className="text-slate-300 hover:text-white inline-flex items-center gap-1 text-xs font-semibold">
            <ArrowLeft className="w-4 h-4" />
            กลับรายการ 50 ทวิ
          </Link>
          <span className="text-sm font-bold">{cert.certNumber}</span>
        </div>
        <button
          type="button"
          onClick={() => window.print()}
          className="inline-flex items-center gap-1.5 px-4 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold"
        >
          <Printer className="w-4 h-4" />
          พิมพ์ / บันทึก PDF 50 ทวิ
        </button>
      </div>

      {/* Official Thai 50 Tawi A4 Form */}
      <div className="bg-white text-slate-900 w-[210mm] min-h-[297mm] mx-auto p-[12mm] shadow-lg print:shadow-none text-[11.5px] leading-snug space-y-3">
        <div className="flex items-start justify-between border-b-2 border-slate-900 pb-2">
          <div className="text-[10px] text-slate-600">
            <p className="font-bold text-slate-900">ฉบับที่ 1 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย ใช้แนบพร้อมกับแบบแสดงรายการภาษี)</p>
            <p>ฉบับที่ 2 (สำหรับผู้ถูกหักภาษี ณ ที่จ่าย เก็บไว้เป็นหลักฐาน)</p>
          </div>
          <div className="text-right text-[11px]">
            <p>เล่มที่ {cert.bookNo || "..........."} เลขที่ <strong className="font-mono">{cert.certNumber}</strong></p>
          </div>
        </div>

        <div className="text-center py-1">
          <h1 className="text-[16px] font-bold">หนังสือรับรองการหักภาษี ณ ที่จ่าย</h1>
          <p className="text-[11px] font-semibold">ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร</p>
        </div>

        {/* Box 1: Payer */}
        <div className="border border-slate-800 rounded p-3 space-y-1.5">
          <div className="flex justify-between items-center">
            <p className="font-bold">ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :</p>
            <p className="font-mono">
              เลขประจำตัวผู้เสียภาษีอากร: <strong className="tracking-wider">{company.taxId}</strong>
            </p>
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
          <div className="flex justify-between items-center">
            <p className="font-bold">ผู้ถูกหักภาษี ณ ที่จ่าย :</p>
            <p className="font-mono">
              เลขประจำตัวผู้เสียภาษีอากร / บัตรประชาชน:{" "}
              <strong className="tracking-wider">{cert.payeeTaxId || "-"}</strong>
            </p>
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
        <div className="border border-slate-800 rounded p-4 grid grid-cols-12 gap-4 items-end">
          <div className="col-span-6 text-[10px] text-slate-600 space-y-1">
            <p className="font-bold text-slate-800">คำเตือน:</p>
            <p>
              ผู้มีหน้าที่ออกหนังสือรับรองการหักภาษี ณ ที่จ่าย ฝ่าฝืนไม่ปฏิบัติตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร ต้องรับโทษทางอาญาตามมาตรา 35 แห่งประมวลรัษฎากร
            </p>
          </div>
          <div className="col-span-6 text-center space-y-2">
            <p className="text-[11px]">ขอรับรองว่าข้อความและตัวเลขดังกล่าวข้างต้นถูกต้องตรงกับความจริงทุกประการ</p>
            <div className="pt-8 space-y-1">
              <p>ลงชื่อ ........................................................................... ผู้จ่ายเงิน</p>
              <p>( {company.nameTh} )</p>
              <p>วันที่ออกหนังสือรับรอง: {formatThaiDate(cert.paymentDate)}</p>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
