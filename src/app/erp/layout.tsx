import { redirect } from "next/navigation";
import prisma from "@/lib/prisma";
import { getCurrentUser } from "@/lib/auth";
import ErpShell from "@/components/erp/ErpShell";

export const dynamic = "force-dynamic";

export default async function ErpLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const user = await getCurrentUser();
  if (!user) {
    redirect("/login?next=/erp");
  }

  const company = await prisma.erpCompanyProfile.findUnique({
    where: { id: "default" },
    select: { nameTh: true },
  });

  return (
    <ErpShell
      user={user}
      companyName={company?.nameTh || "บริษัท อัครพลกระจกอลูมิเนียม จำกัด"}
    >
      {children}
    </ErpShell>
  );
}
