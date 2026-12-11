import type { Metadata } from "next";
import { Geist, Geist_Mono, Sarabun } from "next/font/google";
import "./globals.css";
import Sidebar from "@/components/Sidebar";
import { ImageLightboxProvider } from "@/components/erp/ImageLightbox";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

const sarabun = Sarabun({
  variable: "--font-sarabun",
  subsets: ["thai", "latin"],
  weight: ["400", "500", "600", "700"],
});

export const metadata: Metadata = {
  title: "อัครพลกระจกอลูมิเนียม — Online ERP & SmartQuote",
  description: "ระบบบริหารงานขาย ทำราคา ถอดแบบ ค่าแรง ใบสั่งซื้อ และ 50 ทวิ สำหรับ บริษัท อัครพลกระจกอลูมิเนียม จำกัด",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="th"
      className={`${sarabun.variable} ${geistSans.variable} ${geistMono.variable} h-full antialiased`}
    >
      <body className="min-h-full flex flex-col md:flex-row print:block bg-gray-50 font-sans">
        <ImageLightboxProvider>
          {/* Sidebar — hidden when printing */}
          <Sidebar />

          {/* Page content — takes remaining width */}
          <div className="flex-1 min-w-0 overflow-x-hidden print:overflow-visible">
            {children}
          </div>
        </ImageLightboxProvider>
      </body>
    </html>
  );
}
