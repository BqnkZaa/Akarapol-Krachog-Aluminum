import type { Metadata } from "next";
import catalogData from "@/data/formula-studio-catalog.json";
import FormulaStudioClient, {
  type StudioCatalogData,
} from "./FormulaStudioClient";

export const metadata: Metadata = {
  title:
    "PC Formula Studio — สร้างและจัดการสูตรตัดอลูมิเนียม | อัครพลกระจกอลูมิเนียม",
  description:
    "เครื่องมือสร้าง แก้ไข และทดสอบสูตรตัดเส้นอลูมิเนียม กระจก และอุปกรณ์บนคอมพิวเตอร์ แล้วส่งออกไฟล์ JSON นำเข้าแอปอัครพลกระจกอลูมิเนียมได้ทันที",
};

export default function FormulaStudioPage() {
  return <FormulaStudioClient catalog={catalogData as StudioCatalogData} />;
}
