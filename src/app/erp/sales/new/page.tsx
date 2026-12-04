import { Suspense } from "react";
import DocumentForm from "@/components/erp/DocumentForm";

export default function NewSalesDocPage() {
  return (
    <Suspense fallback={<div className="p-8 text-center text-sm text-slate-500">กำลังโหลด...</div>}>
      <DocumentForm />
    </Suspense>
  );
}
