import { redirect } from "next/navigation";

export default async function NewPoRedirectPage({
  searchParams,
}: {
  searchParams: Promise<{ projectId?: string }>;
}) {
  const sp = await searchParams;
  const q = sp.projectId ? `&projectId=${encodeURIComponent(sp.projectId)}` : "";
  redirect(`/erp/sales/new?type=PO${q}`);
}
