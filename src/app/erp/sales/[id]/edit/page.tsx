import { Suspense } from "react";
import DocumentForm from "@/components/erp/DocumentForm";

export default async function EditSalesDocPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <Suspense fallback={<div className="p-8 text-center text-sm text-slate-500">กำลังโหลด...</div>}>
      <DocumentForm editDocId={id} />
    </Suspense>
  );
}
