"use client";

import { useEffect, useRef, useState } from "react";
import { useParams, useRouter } from "next/navigation";
import Link from "next/link";
import {
  ArrowLeft,
  Printer,
  ArrowRightCircle,
  Split,
  Banknote,
  CheckCircle2,
  XCircle,
  Plus,
  Trash2,
  Edit3,
  Copy,
  PackagePlus,
  PenTool,
} from "lucide-react";
import { PoReceiveStockModal } from "@/components/erp/InventoryModals";
import SignaturePad from "@/components/erp/SignaturePad";
import ShareToLineButtons, {
  InlineShareLinkBar,
} from "@/components/erp/ShareToLineButtons";
import {
  calculateDocumentTotals,
  DiscountType,
  formatMoney,
  formatThaiDate,
  round2,
  VatMode,
} from "@/lib/erp-calc";
import { normalizeWebImageUrl } from "@/lib/pattern-image-map";
import {
  DOC_STATUS_META,
  DOC_TYPE_META,
  isNonFinancialDocType,
} from "@/components/erp/erp-labels";
import FlowTotalsCard, { FlowTotalsSaveStatus } from "@/components/erp/FlowTotalsCard";
import { todayBangkokIso } from "@/lib/bangkok-date";

interface DocDetail {
  id: string;
  docType: string;
  docNumber: string;
  status: string;
  issueDate: string;
  dueDate: string;
  referenceNo: string;
  customerName: string;
  customerTaxId: string;
  customerBranch: string;
  customerAddress: string;
  customerPhone: string;
  projectName: string;
  installmentLabel: string;
  vatMode: string;
  vatRate: number;
  discountType: string;
  discountValue: number;
  subtotal: number;
  discountAmount: number;
  afterDiscount: number;
  priceBeforeVat: number;
  vatAmount: number;
  grandTotal: number;
  whtEnabled: boolean;
  whtRate: number;
  whtAmount: number;
  netPayable: number;
  paidAmount: number;
  bahtText: string;
  showStamp: boolean;
  notes: string;
  paymentTerms: string;
  customerSignature?: string;
  customerSignedName?: string;
  customerSignedAt?: string;
  delivererSignature?: string;
  delivererSignedName?: string;
  delivererSignedAt?: string;
  items: {
    id: string;
    itemCode: string;
    description: string;
    subText: string;
    imageUrl?: string;
    quantity: number;
    unit: string;
    unitPrice: number;
    discount: number;
    lineTotal: number;
  }[];
  payments: {
    id: string;
    paymentDate: string;
    amount: number;
    whtDeducted: number;
    netReceived: number;
    paymentMethod: string;
    referenceNo: string;
    note: string;
  }[];
}

interface RelatedDoc {
  id: string;
  parentDocId?: string | null;
  docType: string;
  docNumber: string;
  status: string;
  issueDate: string;
  installmentLabel: string;
  grandTotal: number;
  paidAmount: number;
}

export default function SalesDocDetailPage() {
  const params = useParams();
  const router = useRouter();
  const id = String(params.id);

  const [doc, setDoc] = useState<DocDetail | null>(null);
  const [related, setRelated] = useState<RelatedDoc[]>([]);
  const [busy, setBusy] = useState(false);
  const [toastState, setToastState] = useState<{ docId: string; message: string }>({
    docId: "",
    message: "",
  });
  const [errorState, setErrorState] = useState<{ docId: string; message: string }>({
    docId: "",
    message: "",
  });
  const [loadErrorState, setLoadErrorState] = useState<{ docId: string; message: string }>({
    docId: "",
    message: "",
  });
  const [totalsSaveState, setTotalsSaveState] = useState<{
    docId: string;
    status: FlowTotalsSaveStatus;
    error: string;
  }>({ docId: "", status: "idle", error: "" });

  const currentIdRef = useRef(id);
  const latestDocRef = useRef<DocDetail | null>(null);
  const saveSeqRef = useRef(0);
  const loadSeqRef = useRef(0);
  const loadAbortRef = useRef<AbortController | null>(null);
  const discountTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const savedBadgeTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const toastTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pendingTotalsSaveRef = useRef<{ doc: DocDetail; seq: number } | null>(null);
  const inFlightTotalsSaveRef = useRef<Promise<boolean> | null>(null);

  const toast = toastState.docId === id ? toastState.message : "";
  const error = errorState.docId === id ? errorState.message : "";
  const loadError = loadErrorState.docId === id ? loadErrorState.message : "";
  const totalsSaveStatus: FlowTotalsSaveStatus =
    totalsSaveState.docId === id ? totalsSaveState.status : "idle";
  const totalsSaveError = totalsSaveState.docId === id ? totalsSaveState.error : "";

  // Split installment modal (keyed by doc id so switching linked docs immediately closes it)
  const [splitDrawerDocId, setSplitDrawerDocId] = useState<string | null>(null);
  const [splitTarget, setSplitTarget] = useState<"BL" | "TIV">("BL");
  const [installments, setInstallments] = useState([
    { label: "งวดที่ 1 — มัดจำก่อนผลิต", percent: 50 },
    { label: "งวดที่ 2 — ชำระวันส่งมอบและติดตั้งเสร็จ", percent: 50 },
  ]);

  // Payment, PO Receive & Handover Signature modals (keyed by doc id)
  const [payDrawerDocId, setPayDrawerDocId] = useState<string | null>(null);
  const [poReceiveDrawerDocId, setPoReceiveDrawerDocId] = useState<string | null>(null);
  const [signDrawerDocId, setSignDrawerDocId] = useState<string | null>(null);
  const [sigCustomer, setSigCustomer] = useState("");
  const [sigCustomerName, setSigCustomerName] = useState("");
  const [sigCustomerAt, setSigCustomerAt] = useState(() => todayBangkokIso());
  const [sigDeliverer, setSigDeliverer] = useState("");
  const [sigDelivererName, setSigDelivererName] = useState("");
  const [sigDelivererAt, setSigDelivererAt] = useState(() => todayBangkokIso());
  const [payDate, setPayDate] = useState(() => todayBangkokIso());
  const [payAmount, setPayAmount] = useState(0);
  const [payWht, setPayWht] = useState(0);
  const [payMethod, setPayMethod] = useState("TRANSFER");
  const [payRef, setPayRef] = useState("");

  const showSplit = splitDrawerDocId === id;
  const showPay = payDrawerDocId === id;
  const showPoReceive = poReceiveDrawerDocId === id;
  const showSignDrawer = signDrawerDocId === id;
  const showPayRef = useRef(false);

  useEffect(() => {
    showPayRef.current = showPay;
  }, [showPay]);

  function setError(message: string) {
    setErrorState({ docId: currentIdRef.current, message });
  }

  function setShowSplit(next: boolean | ((prev: boolean) => boolean)) {
    const activeId = currentIdRef.current;
    setSplitDrawerDocId((prev) => {
      const curr = prev === activeId;
      const resolved = typeof next === "function" ? next(curr) : next;
      return resolved ? activeId : null;
    });
  }

  function setShowPay(next: boolean | ((prev: boolean) => boolean)) {
    const activeId = currentIdRef.current;
    const curr = showPayRef.current;
    const resolved = typeof next === "function" ? next(curr) : next;
    showPayRef.current = resolved;
    setPayDrawerDocId(resolved ? activeId : null);
    if (resolved && !curr && latestDocRef.current && latestDocRef.current.id === activeId) {
      syncPaymentDefaults(latestDocRef.current);
    }
  }

  function setShowPoReceive(next: boolean) {
    setPoReceiveDrawerDocId(next ? currentIdRef.current : null);
  }

  function openHandoverSignDrawer() {
    const current = latestDocRef.current;
    if (!current || current.id !== currentIdRef.current) return;
    const today = todayBangkokIso();
    setSigCustomer(current.customerSignature || "");
    setSigCustomerName(current.customerSignedName || current.customerName || "");
    setSigCustomerAt(current.customerSignedAt || today);
    setSigDeliverer(current.delivererSignature || "");
    setSigDelivererName(current.delivererSignedName || "");
    setSigDelivererAt(current.delivererSignedAt || today);
    setSignDrawerDocId(current.id);
  }

  async function handleHandoverSignSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (busy) return;
    const current = latestDocRef.current;
    if (!current || current.id !== id || current.status === "CANCELLED") return;
    setBusy(true);
    setError("");
    try {
      const res = await fetch(`/api/erp/documents/${id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          customerSignature: sigCustomer,
          customerSignedName: sigCustomer ? sigCustomerName.trim() : "",
          customerSignedAt: sigCustomer ? sigCustomerAt.trim() || todayBangkokIso() : "",
          delivererSignature: sigDeliverer,
          delivererSignedName: sigDeliverer ? sigDelivererName.trim() : "",
          delivererSignedAt: sigDeliverer ? sigDelivererAt.trim() || todayBangkokIso() : "",
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกลายเซ็นไม่สำเร็จ");
        return;
      }
      setSignDrawerDocId(null);
      notify("บันทึกลายเซ็นใบส่งมอบงานเรียบร้อยแล้ว");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  function syncPaymentDefaults(targetDoc: DocDetail) {
    const remain = round2(Math.max(0, targetDoc.grandTotal - targetDoc.paidAmount));
    const alreadyWht = round2(
      (targetDoc.payments || []).reduce(
        (acc, p) => acc + (Number(p.whtDeducted) || 0),
        0
      )
    );
    const remainWht = targetDoc.whtEnabled
      ? round2(Math.max(0, targetDoc.whtAmount - alreadyWht))
      : 0;
    setPayAmount(remain);
    setPayWht(remainWht);
  }

  async function load(targetId = currentIdRef.current) {
    if (loadAbortRef.current) {
      loadAbortRef.current.abort();
    }
    const ac = new AbortController();
    loadAbortRef.current = ac;
    const seq = ++loadSeqRef.current;

    try {
      const res = await fetch(`/api/erp/documents/${targetId}`, { signal: ac.signal });
      if (seq !== loadSeqRef.current || targetId !== currentIdRef.current) return;
      if (res.ok) {
        const d = await res.json();
        if (seq !== loadSeqRef.current || targetId !== currentIdRef.current) return;
        latestDocRef.current = d.document;
        setLoadErrorState({ docId: targetId, message: "" });
        setDoc(d.document);
        setRelated(d.relatedDocs || []);
        syncPaymentDefaults(d.document);
      } else {
        const d = await res.json().catch(() => ({}));
        if (seq !== loadSeqRef.current || targetId !== currentIdRef.current) return;
        setLoadErrorState({
          docId: targetId,
          message:
            d.error ||
            (res.status === 403
              ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงเอกสารนี้"
              : "ไม่พบเอกสารนี้ในระบบ"),
        });
      }
    } catch (err) {
      if ((err as { name?: string })?.name === "AbortError") return;
      if (seq !== loadSeqRef.current || targetId !== currentIdRef.current) return;
      setLoadErrorState({
        docId: targetId,
        message: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่",
      });
    }
  }

  useEffect(() => {
    currentIdRef.current = id;
    if (discountTimerRef.current) {
      clearTimeout(discountTimerRef.current);
      discountTimerRef.current = null;
    }
    if (savedBadgeTimerRef.current) {
      clearTimeout(savedBadgeTimerRef.current);
      savedBadgeTimerRef.current = null;
    }
    if (toastTimerRef.current) {
      clearTimeout(toastTimerRef.current);
      toastTimerRef.current = null;
    }
    pendingTotalsSaveRef.current = null;
    inFlightTotalsSaveRef.current = null;
    saveSeqRef.current += 1;
    if (loadAbortRef.current) {
      loadAbortRef.current.abort();
    }

    const ac = new AbortController();
    loadAbortRef.current = ac;
    const seq = ++loadSeqRef.current;

    void (async () => {
      try {
        const res = await fetch(`/api/erp/documents/${id}`, { signal: ac.signal });
        if (seq !== loadSeqRef.current || id !== currentIdRef.current) return;
        setSplitDrawerDocId(null);
        setPayDrawerDocId(null);
        setPoReceiveDrawerDocId(null);
        setSignDrawerDocId(null);
        setErrorState({ docId: id, message: "" });
        setToastState({ docId: id, message: "" });
        if (res.ok) {
          const d = await res.json();
          if (seq !== loadSeqRef.current || id !== currentIdRef.current) return;
          latestDocRef.current = d.document;
          setLoadErrorState({ docId: id, message: "" });
          setTotalsSaveState({ docId: id, status: "idle", error: "" });
          setDoc(d.document);
          setRelated(d.relatedDocs || []);
          syncPaymentDefaults(d.document);
        } else {
          const d = await res.json().catch(() => ({}));
          if (seq !== loadSeqRef.current || id !== currentIdRef.current) return;
          setLoadErrorState({
            docId: id,
            message:
              d.error ||
              (res.status === 403
                ? "บัญชีนี้ไม่มีสิทธิ์เข้าถึงเอกสารนี้"
                : "ไม่พบเอกสารนี้ในระบบ"),
          });
        }
      } catch (err) {
        if ((err as { name?: string })?.name === "AbortError") return;
        if (seq !== loadSeqRef.current || id !== currentIdRef.current) return;
        setLoadErrorState({
          docId: id,
          message: "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่",
        });
      }
    })();

    return () => {
      ac.abort();
      const pending = pendingTotalsSaveRef.current;
      pendingTotalsSaveRef.current = null;
      inFlightTotalsSaveRef.current = null;
      if (discountTimerRef.current) {
        clearTimeout(discountTimerRef.current);
        discountTimerRef.current = null;
      }
      if (pending) {
        void fetch(`/api/erp/documents/${pending.doc.id}`, {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          keepalive: true,
          body: JSON.stringify({
            vatMode: pending.doc.vatMode,
            vatRate: pending.doc.vatRate,
            discountType: pending.doc.discountType,
            discountValue: pending.doc.discountValue,
            whtEnabled: pending.doc.whtEnabled,
            whtRate: pending.doc.whtRate,
            showStamp: pending.doc.showStamp,
          }),
        }).catch(() => {});
      }
      if (savedBadgeTimerRef.current) {
        clearTimeout(savedBadgeTimerRef.current);
        savedBadgeTimerRef.current = null;
      }
      if (toastTimerRef.current) {
        clearTimeout(toastTimerRef.current);
        toastTimerRef.current = null;
      }
    };
  }, [id]);

  function persistTotalsToServer(targetDoc: DocDetail, seq: number): Promise<boolean> {
    if (seq !== saveSeqRef.current || targetDoc.id !== currentIdRef.current) {
      return Promise.resolve(true);
    }
    const prevInFlight = inFlightTotalsSaveRef.current;
    const task = (async (): Promise<boolean> => {
      if (prevInFlight) {
        await prevInFlight.catch(() => false);
      }
      if (seq !== saveSeqRef.current || targetDoc.id !== currentIdRef.current) {
        return true;
      }
      try {
        const res = await fetch(`/api/erp/documents/${targetDoc.id}`, {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            vatMode: targetDoc.vatMode,
            vatRate: targetDoc.vatRate,
            discountType: targetDoc.discountType,
            discountValue: targetDoc.discountValue,
            whtEnabled: targetDoc.whtEnabled,
            whtRate: targetDoc.whtRate,
            showStamp: targetDoc.showStamp,
          }),
        });
        if (seq !== saveSeqRef.current || targetDoc.id !== currentIdRef.current) return true;
        const d = await res.json().catch(() => ({}));
        if (seq !== saveSeqRef.current || targetDoc.id !== currentIdRef.current) return true;
        if (!res.ok) {
          setTotalsSaveState({
            docId: targetDoc.id,
            status: "error",
            error: d.error || "บันทึกไม่สำเร็จ",
          });
          await load(targetDoc.id);
          return false;
        }
        if (d.document) {
          latestDocRef.current = d.document;
          setDoc(d.document);
          if (!showPayRef.current) {
            syncPaymentDefaults(d.document);
          }
          setRelated((prev) =>
            prev.map((r) =>
              r.id === d.document.id
                ? { ...r, grandTotal: d.document.grandTotal, status: d.document.status }
                : r
            )
          );
        }
        setTotalsSaveState({ docId: targetDoc.id, status: "saved", error: "" });
        if (savedBadgeTimerRef.current) clearTimeout(savedBadgeTimerRef.current);
        savedBadgeTimerRef.current = setTimeout(() => {
          if (targetDoc.id !== currentIdRef.current) return;
          setTotalsSaveState((curr) =>
            curr.docId === targetDoc.id && curr.status === "saved"
              ? { docId: targetDoc.id, status: "idle", error: "" }
              : curr
          );
        }, 2400);
        return true;
      } catch {
        if (seq !== saveSeqRef.current || targetDoc.id !== currentIdRef.current) return true;
        setTotalsSaveState({
          docId: targetDoc.id,
          status: "error",
          error: "เชื่อมต่อเซิร์ฟเวอร์ไม่สำเร็จ",
        });
        await load(targetDoc.id);
        return false;
      }
    })();

    inFlightTotalsSaveRef.current = task;
    void task.finally(() => {
      if (inFlightTotalsSaveRef.current === task) {
        inFlightTotalsSaveRef.current = null;
      }
    });
    return task;
  }

  async function flushPendingTotalsSave(): Promise<boolean> {
    if (discountTimerRef.current) {
      clearTimeout(discountTimerRef.current);
      discountTimerRef.current = null;
    }
    if (inFlightTotalsSaveRef.current) {
      const ok = await inFlightTotalsSaveRef.current;
      if (!ok) return false;
    }
    const pending = pendingTotalsSaveRef.current;
    if (pending) {
      pendingTotalsSaveRef.current = null;
      const ok = await persistTotalsToServer(pending.doc, pending.seq);
      if (!ok) return false;
    }
    if (pendingTotalsSaveRef.current || inFlightTotalsSaveRef.current) {
      return flushPendingTotalsSave();
    }
    return true;
  }

  function hasPendingTotalsSave(): boolean {
    return Boolean(
      discountTimerRef.current ||
        pendingTotalsSaveRef.current ||
        inFlightTotalsSaveRef.current
    );
  }

  function applyTotalsChange(
    patch: Partial<{
      vatMode: VatMode;
      vatRate: number;
      discountType: DiscountType;
      discountValue: number;
      whtEnabled: boolean;
      whtRate: number;
      showStamp: boolean;
    }>,
    debounceMs = 0
  ) {
    const current = latestDocRef.current;
    if (busy || !current || current.id !== currentIdRef.current || current.status === "CANCELLED") return;

    const nextVatMode = patch.vatMode ?? current.vatMode;
    const nextVatRate = patch.vatRate ?? current.vatRate;
    const nextDiscountType: DiscountType =
      (patch.discountType ?? current.discountType) === "PERCENT" ? "PERCENT" : "AMOUNT";
    let nextDiscountValue =
      patch.discountValue !== undefined ? patch.discountValue : current.discountValue;
    if (patch.discountType === "PERCENT" && nextDiscountValue > 100) {
      nextDiscountValue = 100;
    }
    const nextWhtEnabled =
      patch.whtEnabled !== undefined ? patch.whtEnabled : current.whtEnabled;
    const nextWhtRate = patch.whtRate !== undefined ? patch.whtRate : current.whtRate;
    const nextShowStamp =
      patch.showStamp !== undefined ? patch.showStamp : current.showStamp !== false;

    const calc = calculateDocumentTotals({
      items: current.items.map((it) => ({
        quantity: it.quantity,
        unitPrice: it.unitPrice,
        discount: it.discount,
      })),
      vatMode: nextVatMode,
      vatRate: nextVatRate,
      discountType: nextDiscountType,
      discountValue: nextDiscountValue,
      whtEnabled: nextWhtEnabled,
      whtRate: nextWhtRate,
    });

    const optimisticDoc: DocDetail = {
      ...current,
      vatMode: nextVatMode,
      vatRate: nextVatRate,
      discountType: nextDiscountType,
      discountValue: nextDiscountValue,
      discountAmount: calc.discountAmount,
      subtotal: calc.subtotal,
      afterDiscount: calc.afterDiscount,
      priceBeforeVat: calc.priceBeforeVat,
      vatAmount: calc.vatAmount,
      grandTotal: calc.grandTotal,
      whtEnabled: nextWhtEnabled,
      whtRate: nextWhtRate,
      whtAmount: calc.whtAmount,
      netPayable: calc.netPayable,
      bahtText: calc.bahtText,
      showStamp: nextShowStamp,
    };

    latestDocRef.current = optimisticDoc;
    setDoc(optimisticDoc);
    if (!showPayRef.current) {
      syncPaymentDefaults(optimisticDoc);
    }
    setRelated((prev) =>
      prev.map((r) =>
        r.id === optimisticDoc.id ? { ...r, grandTotal: optimisticDoc.grandTotal } : r
      )
    );

    if (discountTimerRef.current) {
      clearTimeout(discountTimerRef.current);
      discountTimerRef.current = null;
    }
    if (savedBadgeTimerRef.current) {
      clearTimeout(savedBadgeTimerRef.current);
      savedBadgeTimerRef.current = null;
    }

    const seq = ++saveSeqRef.current;
    setTotalsSaveState({ docId: optimisticDoc.id, status: "saving", error: "" });

    if (debounceMs > 0) {
      pendingTotalsSaveRef.current = { doc: optimisticDoc, seq };
      discountTimerRef.current = setTimeout(() => {
        discountTimerRef.current = null;
        const pending = pendingTotalsSaveRef.current;
        if (pending && pending.seq === seq) {
          pendingTotalsSaveRef.current = null;
          void persistTotalsToServer(pending.doc, pending.seq);
        }
      }, debounceMs);
    } else {
      pendingTotalsSaveRef.current = null;
      void persistTotalsToServer(optimisticDoc, seq);
    }
  }

  function notify(msg: string) {
    const targetId = currentIdRef.current;
    setToastState({ docId: targetId, message: msg });
    if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
    toastTimerRef.current = setTimeout(() => {
      setToastState((curr) =>
        curr.docId === targetId && curr.message === msg ? { docId: "", message: "" } : curr
      );
    }, 3500);
  }

  async function handlePrintClick(e: React.MouseEvent<HTMLAnchorElement>, printUrl: string) {
    if (!hasPendingTotalsSave()) return;
    e.preventDefault();
    const printTab = window.open("", "_blank");
    const flushed = await flushPendingTotalsSave();
    if (!flushed) {
      if (printTab) printTab.close();
      setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดก่อนพิมพ์ได้ กรุณาลองใหม่");
      return;
    }
    if (printTab) {
      printTab.location.href = printUrl;
    } else {
      router.push(printUrl);
    }
  }

  async function handleFlushBeforeNavigate(e: React.MouseEvent<HTMLAnchorElement>, targetUrl: string) {
    if (!hasPendingTotalsSave()) return;
    e.preventDefault();
    const flushed = await flushPendingTotalsSave();
    if (!flushed) {
      setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดได้ กรุณาลองใหม่");
      return;
    }
    router.push(targetUrl);
  }

  async function updateStatus(status: string) {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      const flushed = await flushPendingTotalsSave();
      if (!flushed) {
        setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดได้ กรุณาลองใหม่");
        return;
      }
      const res = await fetch(`/api/erp/documents/${id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ status }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "อัปเดตสถานะเอกสารไม่สำเร็จ");
        return;
      }
      notify("อัปเดตสถานะเอกสารแล้ว");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  async function convertSingle(targetType: string) {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      const flushed = await flushPendingTotalsSave();
      if (!flushed) {
        setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดก่อนแปลงเอกสารได้ กรุณาลองใหม่");
        return;
      }
      const res = await fetch(`/api/erp/documents/${id}/convert`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ targetType }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "แปลงเอกสารไม่สำเร็จ");
        return;
      }
      router.push(`/erp/sales/${d.document.id}`);
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  async function handleSplitSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (busy) return;
    const current = latestDocRef.current;
    if (
      !current ||
      current.id !== id ||
      current.docType !== "QT" ||
      current.status === "CANCELLED" ||
      current.status === "COMPLETED"
    ) {
      return;
    }
    setBusy(true);
    setError("");
    try {
      const flushed = await flushPendingTotalsSave();
      if (!flushed) {
        setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดก่อนแบ่งงวดได้ กรุณาลองใหม่");
        return;
      }
      const res = await fetch(`/api/erp/documents/${id}/convert`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ targetType: splitTarget, installments }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "แบ่งงวดเอกสารไม่สำเร็จ");
        return;
      }
      setShowSplit(false);
      notify(`แบ่งจ่ายออกเป็น ${d.documents.length} งวดเรียบร้อยแล้ว`);
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  async function handlePaymentSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (busy) return;
    const current = latestDocRef.current;
    if (
      !current ||
      current.id !== id ||
      !["BL", "TIV", "INV"].includes(current.docType) ||
      current.status === "CANCELLED" ||
      current.status === "COMPLETED"
    ) {
      return;
    }
    setBusy(true);
    setError("");
    try {
      const flushed = await flushPendingTotalsSave();
      if (!flushed) {
        setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดก่อนรับชำระได้ กรุณาลองใหม่");
        return;
      }
      const res = await fetch(`/api/erp/documents/${id}/payments`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          paymentDate: payDate,
          amount: payAmount,
          whtDeducted: payWht,
          netReceived: round2(Math.max(0, payAmount - payWht)),
          paymentMethod: payMethod,
          referenceNo: payRef,
        }),
      });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "บันทึกรับชำระไม่สำเร็จ");
        return;
      }
      setShowPay(false);
      notify("บันทึกการรับชำระเงินแล้ว");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  async function handleDeletePayment(paymentId: string) {
    if (busy) return;
    if (!confirm("ยืนยันลบรายการรับชำระเงินนี้?")) return;
    setBusy(true);
    setError("");
    try {
      if (!(await flushPendingTotalsSave())) {
        setError("ไม่สามารถบันทึกส่วนลดหรือยอดรวมล่าสุดก่อนลบการรับชำระได้ กรุณาลองใหม่");
        return;
      }
      const res = await fetch(
        `/api/erp/documents/${id}/payments?paymentId=${encodeURIComponent(paymentId)}`,
        { method: "DELETE" }
      );
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "ลบรายการรับชำระไม่สำเร็จ");
        return;
      }
      notify("ลบรายการรับชำระเงินและคำนวณยอดใหม่แล้ว");
      await load();
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  async function handleDeleteDocument() {
    if (busy) return;
    const current = latestDocRef.current;
    if (!current || current.id !== id) return;
    if (
      !confirm(
        `ยืนยันลบเอกสาร ${current.docNumber} (${current.customerName}) ออกจากระบบ?\n\nเอกสารจะถูกซ่อนออกจากรายการทั้งบนเว็บและแอปมือถือ`
      )
    ) {
      return;
    }
    setBusy(true);
    setError("");
    try {
      if (discountTimerRef.current) {
        clearTimeout(discountTimerRef.current);
        discountTimerRef.current = null;
      }
      pendingTotalsSaveRef.current = null;
      const res = await fetch(`/api/erp/documents/${id}`, { method: "DELETE" });
      const d = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(d.error || "ลบเอกสารไม่สำเร็จ");
        return;
      }
      router.push(current.docType === "PO" ? "/erp/po" : "/erp/sales");
    } catch {
      setError("ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ กรุณาลองใหม่");
    } finally {
      setBusy(false);
    }
  }

  if (loadError) {
    return (
      <div className="p-10 text-center space-y-3">
        <p className="text-sm font-semibold text-red-700">{loadError}</p>
        <Link
          href="/erp/sales"
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 text-white text-xs font-semibold"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          กลับไปหน้ารายการเอกสาร
        </Link>
      </div>
    );
  }

  if (!doc || doc.id !== id) {
    return <div className="p-10 text-center text-sm text-slate-500">กำลังโหลดเอกสาร...</div>;
  }

  const tMeta = DOC_TYPE_META[doc.docType] ?? DOC_TYPE_META.QT;
  const sMeta = DOC_STATUS_META[doc.status] ?? DOC_STATUS_META.PENDING;
  const isHo = doc.docType === "HO";
  const isWr = doc.docType === "WR";
  const isNonFinancial = isNonFinancialDocType(doc.docType);
  const canIssueHandover =
    ["QT", "BL", "INV", "TIV", "RC"].includes(doc.docType) && doc.status !== "CANCELLED";
  const canIssueWarranty =
    ["QT", "BL", "INV", "TIV", "RC", "HO"].includes(doc.docType) && doc.status !== "CANCELLED";
  const sumSplitPct = round2(installments.reduce((acc, x) => acc + (Number(x.percent) || 0), 0));
  const hasLineDiscount = !isNonFinancial && doc.items.some((it) => it.discount > 0);
  const hasItemImages = doc.items.some((it) => Boolean(normalizeWebImageUrl(it.imageUrl)));
  const supersededByDoc =
    doc.docType === "BL" || doc.docType === "INV"
      ? related.find(
          (r) =>
            r.parentDocId === doc.id &&
            r.status !== "CANCELLED" &&
            (r.docType === "TIV" || r.docType === "RC")
        )
      : undefined;
  const activeChildRc =
    doc.docType === "TIV"
      ? related.find(
          (r) =>
            r.parentDocId === doc.id &&
            r.status !== "CANCELLED" &&
            r.docType === "RC"
        )
      : undefined;
  const hasActiveQtChild =
    doc.docType === "QT" &&
    related.some(
      (r) =>
        r.id !== doc.id &&
        r.status !== "CANCELLED" &&
        (r.docType === "BL" || r.docType === "TIV" || r.docType === "RC")
    );
  const hasRecordedPayments = doc.paidAmount > 0.01 || doc.payments.length > 0;
  const canConvertQt =
    doc.docType === "QT" &&
    doc.status !== "CANCELLED" &&
    doc.status !== "COMPLETED" &&
    !hasActiveQtChild &&
    !hasRecordedPayments;
  const activeChildQt =
    doc.docType === "QT"
      ? related.find(
          (r) =>
            r.id !== doc.id &&
            r.status !== "CANCELLED" &&
            (r.docType === "BL" || r.docType === "TIV" || r.docType === "RC")
        )
      : undefined;
  const paymentLockedByChild = supersededByDoc ?? activeChildRc ?? activeChildQt;
  const canSplit = canConvertQt;
  const canPay =
    ["BL", "TIV", "INV"].includes(doc.docType) &&
    doc.status !== "CANCELLED" &&
    doc.status !== "COMPLETED" &&
    doc.grandTotal > 0.01 &&
    round2(doc.grandTotal - doc.paidAmount) > 0.01 &&
    !paymentLockedByChild;
  const hasInvalidInstallmentPct = installments.some((x) => !(Number(x.percent) > 0));
  const canPoReceive = doc.docType === "PO" && doc.status !== "CANCELLED";
  const printUrl = `/erp/print/document/${doc.id}`;
  const editUrl = `/erp/sales/${doc.id}/edit`;
  const duplicateUrl = `/erp/sales/new?duplicateFrom=${doc.id}`;

  return (
    <div className="space-y-6">
      {/* Top Action Bar */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            href={doc.docType === "PO" ? "/erp/po" : "/erp/sales"}
            onClick={(e) =>
              void handleFlushBeforeNavigate(
                e,
                doc.docType === "PO" ? "/erp/po" : "/erp/sales"
              )
            }
            className="p-2 rounded-xl bg-white border border-slate-200 text-slate-600 hover:bg-slate-50"
          >
            <ArrowLeft className="w-4 h-4" />
          </Link>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <span className={`text-xs font-bold px-2.5 py-0.5 rounded-lg border ${tMeta.badgeClass}`}>
                {doc.docNumber}
              </span>
              <span className={`text-xs font-semibold px-2.5 py-0.5 rounded-full ${sMeta.badgeClass}`}>
                {sMeta.label}
              </span>
              {doc.installmentLabel && (
                <span className="text-xs font-semibold px-2.5 py-0.5 rounded-full bg-indigo-50 text-indigo-800 border border-indigo-200">
                  {doc.installmentLabel}
                </span>
              )}
            </div>
            <h1 className="text-lg font-bold text-slate-900 mt-1">
              {tMeta.th} — {doc.customerName}
            </h1>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <a
            href={printUrl}
            target="_blank"
            rel="noopener noreferrer"
            onClick={(e) => void handlePrintClick(e, printUrl)}
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-semibold"
          >
            <Printer className="w-4 h-4" />
            พิมพ์ A4 PDF (ต้นฉบับ / สำเนา)
          </a>

          <ShareToLineButtons
            kind="doc"
            docId={doc.id}
            refreshKey={doc.grandTotal}
            hasPendingSave={hasPendingTotalsSave}
            onBeforeShare={async () => {
              if (hasPendingTotalsSave()) {
                await flushPendingTotalsSave();
                return true;
              }
              return false;
            }}
            onCopiedToast={notify}
          />

          {canPoReceive && (
            <button
              type="button"
              disabled={busy}
              onClick={() => setShowPoReceive(true)}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-semibold shadow-xs"
            >
              <PackagePlus className="w-4 h-4" />
              รับอุปกรณ์เข้าสต็อก (จาก PO นี้)
            </button>
          )}

          {doc.status !== "CANCELLED" && (
            <Link
              href={editUrl}
              onClick={(e) => void handleFlushBeforeNavigate(e, editUrl)}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-white border border-slate-300 hover:bg-slate-50 text-slate-800 text-xs font-semibold"
            >
              <Edit3 className="w-3.5 h-3.5" />
              แก้ไขเอกสาร
            </Link>
          )}

          <Link
            href={duplicateUrl}
            onClick={(e) => void handleFlushBeforeNavigate(e, duplicateUrl)}
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white border border-slate-200 hover:bg-slate-50 text-slate-700 text-xs font-semibold"
          >
            <Copy className="w-3.5 h-3.5" />
            คัดลอก
          </Link>

          {doc.docType === "QT" && doc.status !== "CANCELLED" && (
            <>
              {doc.status === "PENDING" && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => updateStatus("APPROVED")}
                  className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-semibold"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  อนุมัติ QT
                </button>
              )}
              {canSplit && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => setShowSplit((v) => !v)}
                  className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-indigo-600 hover:bg-indigo-700 text-white text-xs font-semibold"
                >
                  <Split className="w-4 h-4" />
                  แบ่งจ่าย / มัดจำหลายงวด
                </button>
              )}
              {canConvertQt && (
                <>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => convertSingle("BL")}
                    className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-blue-700 hover:bg-blue-800 text-white text-xs font-semibold"
                  >
                    <ArrowRightCircle className="w-4 h-4" />
                    ออกใบวางบิล (BL)
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => convertSingle("TIV")}
                    className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-teal-700 hover:bg-teal-800 text-white text-xs font-semibold"
                  >
                    <ArrowRightCircle className="w-4 h-4" />
                    ออกใบกำกับภาษี (TIV)
                  </button>
                </>
              )}
            </>
          )}

          {(doc.docType === "BL" || doc.docType === "INV") && doc.status !== "CANCELLED" && !supersededByDoc && (
            <>
              {!hasRecordedPayments && doc.status !== "COMPLETED" && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => convertSingle("TIV")}
                  className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-teal-700 hover:bg-teal-800 text-white text-xs font-semibold"
                >
                  <ArrowRightCircle className="w-4 h-4" />
                  ออกใบกำกับภาษี (TIV)
                </button>
              )}
              <button
                type="button"
                disabled={busy}
                onClick={() => convertSingle("RC")}
                className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-800 text-white text-xs font-semibold"
              >
                <ArrowRightCircle className="w-4 h-4" />
                ออกใบเสร็จรับเงิน (RC)
              </button>
            </>
          )}

          {doc.docType === "TIV" && doc.status !== "CANCELLED" && (
            <>
              {!activeChildRc && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => convertSingle("RC")}
                  className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-800 text-white text-xs font-semibold"
                >
                  <ArrowRightCircle className="w-4 h-4" />
                  ออกใบเสร็จรับเงิน (RC)
                </button>
              )}
              <button
                type="button"
                disabled={busy}
                onClick={() => convertSingle("CN")}
                className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-amber-100 hover:bg-amber-200 text-amber-900 text-xs font-semibold"
              >
                ออกใบลดหนี้ (CN)
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={() => convertSingle("DN")}
                className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-purple-100 hover:bg-purple-200 text-purple-900 text-xs font-semibold"
              >
                ออกใบเพิ่มหนี้ (DN)
              </button>
            </>
          )}

          {canPay && (
            <button
              type="button"
              onClick={() => setShowPay((v) => !v)}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-white border border-emerald-400 text-emerald-800 hover:bg-emerald-50 text-xs font-semibold"
            >
              <Banknote className="w-4 h-4" />
              บันทึกรับเงิน
            </button>
          )}

          {isHo && doc.status !== "CANCELLED" && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                showSignDrawer ? setSignDrawerDocId(null) : openHandoverSignDrawer()
              }
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white text-xs font-semibold shadow-xs cursor-pointer"
            >
              <PenTool className="w-4 h-4" />
              {doc.customerSignature || doc.delivererSignature
                ? "ดู/แก้ไขลายเซ็นใบส่งมอบ"
                : "เซ็นรับมอบงาน"}
            </button>
          )}

          {isHo && doc.status === "PENDING" && (
            <button
              type="button"
              disabled={busy}
              onClick={() => updateStatus("COMPLETED")}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-semibold"
            >
              <CheckCircle2 className="w-4 h-4" />
              ยืนยันส่งมอบเรียบร้อย
            </button>
          )}

          {canIssueHandover && (
            <button
              type="button"
              disabled={busy}
              onClick={() => convertSingle("HO")}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-cyan-700 hover:bg-cyan-800 text-white text-xs font-semibold"
            >
              <ArrowRightCircle className="w-4 h-4" />
              ออกใบส่งมอบงาน (HO)
            </button>
          )}

          {canIssueWarranty && (
            <button
              type="button"
              disabled={busy}
              onClick={() => convertSingle("WR")}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-indigo-700 hover:bg-indigo-800 text-white text-xs font-semibold"
            >
              <ArrowRightCircle className="w-4 h-4" />
              ออกใบรับประกัน (WR)
            </button>
          )}

          {doc.status !== "CANCELLED" && (
            <button
              type="button"
              disabled={busy}
              onClick={() => {
                if (confirm(`ยืนยันการยกเลิกเอกสาร ${doc.docNumber} ?`)) void updateStatus("CANCELLED");
              }}
              className="inline-flex items-center gap-1 px-3 py-2 rounded-xl text-xs font-semibold text-red-600 hover:bg-red-50"
            >
              <XCircle className="w-4 h-4" />
              ยกเลิก
            </button>
          )}

          <button
            type="button"
            disabled={busy}
            onClick={() => void handleDeleteDocument()}
            className="inline-flex items-center gap-1 px-3 py-2 rounded-xl border border-red-200 bg-white text-xs font-semibold text-red-600 hover:bg-red-50 disabled:opacity-40 cursor-pointer"
          >
            <Trash2 className="w-3.5 h-3.5" />
            ลบเอกสาร
          </button>
        </div>
      </div>

      {doc.status !== "CANCELLED" && (
        <InlineShareLinkBar
          docId={doc.id}
          docLabel={tMeta.th}
          refreshKey={doc.grandTotal}
          hasPendingSave={hasPendingTotalsSave}
          onBeforeShare={async () => {
            if (hasPendingTotalsSave()) {
              await flushPendingTotalsSave();
              return true;
            }
            return false;
          }}
          onCopiedToast={notify}
        />
      )}

      {toast && (
        <div className="rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm font-semibold text-emerald-800">
          {toast}
        </div>
      )}
      {error && (
        <div className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm font-semibold text-red-700">
          {error}
        </div>
      )}

      {/* Multi-Installment Split Drawer */}
      {showSplit && canSplit && (
        <form onSubmit={handleSplitSubmit} className="bg-indigo-50/70 rounded-2xl border border-indigo-200 p-5 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h2 className="text-sm font-bold text-indigo-950">
                แบ่งจ่าย / มัดจำหลายงวด จาก {doc.docNumber} (ยอดรวม ฿{formatMoney(doc.grandTotal)})
              </h2>
              <p className="text-xs text-indigo-700">กำหนดสัดส่วน % แต่ละงวดให้รวมกันเท่ากับ 100%</p>
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() =>
                  setInstallments([
                    { label: "งวดที่ 1 — มัดจำ 50%", percent: 50 },
                    { label: "งวดที่ 2 — งวดส่งมอบ 50%", percent: 50 },
                  ])
                }
                className="text-xs px-2.5 py-1 rounded-lg bg-white border border-indigo-200 font-semibold text-indigo-800"
              >
                50 / 50
              </button>
              <button
                type="button"
                onClick={() =>
                  setInstallments([
                    { label: "งวดที่ 1 — มัดจำก่อนผลิต 50%", percent: 50 },
                    { label: "งวดที่ 2 — ส่งของหน้างาน 30%", percent: 30 },
                    { label: "งวดที่ 3 — ติดตั้งเสร็จส่งมอบ 20%", percent: 20 },
                  ])
                }
                className="text-xs px-2.5 py-1 rounded-lg bg-white border border-indigo-200 font-semibold text-indigo-800"
              >
                50 / 30 / 20
              </button>
              <select
                value={splitTarget}
                onChange={(e) => setSplitTarget(e.target.value as "BL" | "TIV")}
                className="text-xs px-2.5 py-1 rounded-lg bg-white border border-indigo-300 font-semibold"
              >
                <option value="BL">ออกเป็นใบวางบิล (BL)</option>
                <option value="TIV">ออกเป็นใบกำกับภาษี (TIV)</option>
              </select>
            </div>
          </div>

          <div className="space-y-2">
            {installments.map((inst, idx) => (
              <div key={idx} className="flex items-center gap-2">
                <input
                  value={inst.label}
                  onChange={(e) =>
                    setInstallments((prev) =>
                      prev.map((x, i) => (i === idx ? { ...x, label: e.target.value } : x))
                    )
                  }
                  className="flex-1 px-3 py-2 rounded-xl bg-white border border-indigo-200 text-sm"
                  placeholder="ชื่อรายการงวด"
                />
                <div className="relative w-28">
                  <input
                    type="number"
                    min="0"
                    max="100"
                    step="0.5"
                    value={inst.percent}
                    onChange={(e) =>
                      setInstallments((prev) =>
                        prev.map((x, i) =>
                          i === idx
                            ? { ...x, percent: Math.max(0, Math.min(100, Number(e.target.value) || 0)) }
                            : x
                        )
                      )
                    }
                    className="w-full px-3 py-2 rounded-xl bg-white border border-indigo-200 text-sm text-right font-mono pr-7"
                  />
                  <span className="absolute right-2.5 top-1/2 -translate-y-1/2 text-xs text-slate-500">%</span>
                </div>
                <span className="w-28 text-right text-xs font-sans tabular-nums font-bold text-indigo-900">
                  ฿{formatMoney(round2(doc.grandTotal * (inst.percent / 100)))}
                </span>
                <button
                  type="button"
                  onClick={() =>
                    setInstallments((prev) => (prev.length <= 2 ? prev : prev.filter((_, i) => i !== idx)))
                  }
                  className="p-1.5 text-slate-400 hover:text-red-600"
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
            ))}
          </div>

          <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-indigo-200">
            <button
              type="button"
              onClick={() =>
                setInstallments((prev) => [
                  ...prev,
                  { label: `งวดที่ ${prev.length + 1}`, percent: Math.max(0, round2(100 - sumSplitPct)) },
                ])
              }
              className="inline-flex items-center gap-1 text-xs font-semibold text-indigo-700 hover:underline"
            >
              <Plus className="w-3.5 h-3.5" />
              เพิ่มงวด
            </button>
            <div className="flex items-center gap-3">
              <span
                className={`text-xs font-bold ${
                  Math.abs(sumSplitPct - 100) <= 0.05 && !hasInvalidInstallmentPct
                    ? "text-emerald-700"
                    : "text-red-600"
                }`}
              >
                รวม {sumSplitPct}% / 100%
                {hasInvalidInstallmentPct ? " (ทุกงวดต้อง > 0%)" : ""}
              </span>
              <button
                type="button"
                onClick={() => setShowSplit(false)}
                className="px-3 py-1.5 rounded-xl text-xs text-slate-600"
              >
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={busy || Math.abs(sumSplitPct - 100) > 0.05 || hasInvalidInstallmentPct}
                className="px-4 py-2 rounded-xl bg-indigo-700 hover:bg-indigo-800 disabled:opacity-50 text-white text-xs font-semibold"
              >
                ยืนยันสร้างเอกสารแบ่งงวด
              </button>
            </div>
          </div>
        </form>
      )}

      {/* Payment Recording Drawer */}
      {showPay && canPay && (
        <form onSubmit={handlePaymentSubmit} className="bg-emerald-50/70 rounded-2xl border border-emerald-200 p-5 space-y-4">
          <h2 className="text-sm font-bold text-emerald-950">บันทึกการรับชำระเงิน — {doc.docNumber}</h2>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-3">
            <div>
              <label className="block text-xs font-semibold text-emerald-900 mb-1">วันที่รับเงิน</label>
              <input
                type="date"
                value={payDate}
                onChange={(e) => setPayDate(e.target.value)}
                className="w-full px-3 py-2 rounded-xl bg-white border border-emerald-200 text-sm"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-emerald-900 mb-1">ยอดตัดบิล (บาท)</label>
              <input
                type="number"
                min="0.01"
                step="0.01"
                value={payAmount}
                onChange={(e) => setPayAmount(Math.max(0, Number(e.target.value) || 0))}
                className="w-full px-3 py-2 rounded-xl bg-white border border-emerald-200 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-emerald-900 mb-1">ถูกหัก ณ ที่จ่าย (บาท)</label>
              <input
                type="number"
                min="0"
                step="0.01"
                value={payWht}
                onChange={(e) => setPayWht(Math.max(0, Number(e.target.value) || 0))}
                className="w-full px-3 py-2 rounded-xl bg-white border border-emerald-200 text-sm text-right font-mono"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-emerald-900 mb-1">ช่องทางรับเงิน</label>
              <select
                value={payMethod}
                onChange={(e) => setPayMethod(e.target.value)}
                className="w-full px-3 py-2 rounded-xl bg-white border border-emerald-200 text-sm"
              >
                <option value="TRANSFER">เงินโอนธนาคาร</option>
                <option value="CASH">เงินสด</option>
                <option value="CHEQUE">เช็คธนาคาร</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-emerald-900 mb-1">เลขอ้างอิงสลิป</label>
              <input
                value={payRef}
                onChange={(e) => setPayRef(e.target.value)}
                className="w-full px-3 py-2 rounded-xl bg-white border border-emerald-200 text-sm"
              />
            </div>
          </div>
          <div className="flex items-center justify-between pt-2">
            <p className="text-xs font-bold text-emerald-900">
              ยอดเงินเข้าบัญชีสุทธิ: ฿{formatMoney(round2(Math.max(0, payAmount - payWht)))}
            </p>
            <div className="flex gap-2">
              <button type="button" onClick={() => setShowPay(false)} className="px-3 py-1.5 text-xs text-slate-600">
                ยกเลิก
              </button>
              <button
                type="submit"
                disabled={busy}
                className="px-4 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-800 text-white text-xs font-semibold"
              >
                ยืนยันบันทึกรับเงิน
              </button>
            </div>
          </div>
        </form>
      )}

      {/* Handover Signature Signing Drawer */}
      {showSignDrawer && isHo && doc.status !== "CANCELLED" && (
        <form
          onSubmit={handleHandoverSignSubmit}
          className="bg-amber-50/70 rounded-2xl border border-amber-200 p-5 space-y-4"
        >
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h2 className="text-sm font-bold text-amber-950">
                ลงนามลายเซ็นดิจิทัลใบส่งมอบงาน — {doc.docNumber}
              </h2>
              <p className="text-xs text-amber-800">
                ลายเซ็นจะแสดงลงบนเอกสาร A4 PDF และลิงก์แชร์ LINE ให้ลูกค้าโดยอัตโนมัติ
              </p>
            </div>
            <button
              type="button"
              onClick={() => setSignDrawerDocId(null)}
              className="text-xs font-semibold text-slate-600 hover:text-slate-900"
            >
              ปิดหน้าต่าง
            </button>
          </div>
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
            <div className="bg-white rounded-xl border border-amber-200/80 p-4 space-y-3">
              <SignaturePad
                label="1. ลายเซ็นผู้รับมอบงาน / ลูกค้าตรวจรับ"
                sublabel={sigCustomerName || doc.customerName}
                value={sigCustomer}
                onChange={setSigCustomer}
                height={130}
              />
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้รับมอบงาน (ลูกค้า)
                  </label>
                  <input
                    value={sigCustomerName}
                    onChange={(e) => setSigCustomerName(e.target.value)}
                    placeholder={doc.customerName}
                    className="w-full px-3 py-1.5 rounded-lg border border-slate-300 text-xs"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    วันที่ลูกค้าเซ็นรับมอบ
                  </label>
                  <input
                    type="date"
                    value={sigCustomerAt}
                    onChange={(e) => setSigCustomerAt(e.target.value)}
                    className="w-full px-3 py-1.5 rounded-lg border border-slate-300 text-xs"
                  />
                </div>
              </div>
            </div>
            <div className="bg-white rounded-xl border border-amber-200/80 p-4 space-y-3">
              <SignaturePad
                label="2. ลายเซ็นผู้ส่งมอบงาน / หัวหน้าช่างติดตั้ง"
                sublabel={sigDelivererName}
                value={sigDeliverer}
                onChange={setSigDeliverer}
                height={130}
              />
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    ชื่อผู้ส่งมอบงาน (ช่าง/บริษัท)
                  </label>
                  <input
                    value={sigDelivererName}
                    onChange={(e) => setSigDelivererName(e.target.value)}
                    placeholder="เช่น ช่างสมชาย / หัวหน้าช่างติดตั้ง"
                    className="w-full px-3 py-1.5 rounded-lg border border-slate-300 text-xs"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-700 mb-1">
                    วันที่ช่างเซ็นส่งมอบ
                  </label>
                  <input
                    type="date"
                    value={sigDelivererAt}
                    onChange={(e) => setSigDelivererAt(e.target.value)}
                    className="w-full px-3 py-1.5 rounded-lg border border-slate-300 text-xs"
                  />
                </div>
              </div>
            </div>
          </div>
          <div className="flex items-center justify-end gap-2 pt-1">
            <button
              type="button"
              onClick={() => setSignDrawerDocId(null)}
              className="px-3.5 py-2 rounded-xl text-xs font-semibold text-slate-600 hover:bg-white"
            >
              ยกเลิก
            </button>
            <button
              type="submit"
              disabled={busy}
              className="px-4 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 disabled:opacity-50 text-white text-xs font-bold cursor-pointer"
            >
              {busy ? "กำลังบันทึก..." : "บันทึกลายเซ็นใบส่งมอบงาน"}
            </button>
          </div>
        </form>
      )}

      {/* Sales Document Chain Timeline */}
      {related.length > 1 && (
        <div className="bg-white rounded-2xl border border-slate-200 p-4">
          <p className="text-xs font-bold text-slate-500 uppercase tracking-wider mb-2.5">
            สายงานเอกสารที่เชื่อมโยง ({related.length} ฉบับ)
          </p>
          <div className="flex flex-wrap gap-2">
            {related.map((r) => {
              const rm = DOC_TYPE_META[r.docType] ?? DOC_TYPE_META.QT;
              const active = r.id === doc.id;
              return (
                <Link
                  key={r.id}
                  href={`/erp/sales/${r.id}`}
                  onClick={(e) => {
                    if (!active) void handleFlushBeforeNavigate(e, `/erp/sales/${r.id}`);
                  }}
                  className={`px-3 py-2 rounded-xl border text-xs transition-all ${
                    active
                      ? "bg-blue-50 border-blue-600 ring-1 ring-blue-600 font-bold text-blue-900"
                      : "bg-slate-50 border-slate-200 hover:border-blue-300 text-slate-700"
                  }`}
                >
                  <span className={`px-1.5 py-0.5 rounded text-[10px] font-bold mr-1.5 ${rm.badgeClass}`}>
                    {r.docNumber}
                  </span>
                  {isNonFinancialDocType(r.docType) ? rm.th : `฿${formatMoney(r.grandTotal)}`}
                  {r.installmentLabel ? ` · ${r.installmentLabel}` : ""}
                </Link>
              );
            })}
          </div>
        </div>
      )}

      {/* Document Preview Body */}
      <div className="bg-white rounded-2xl border border-slate-200 p-6 space-y-6">
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4 pb-4 border-b border-slate-100 text-sm">
          <div className="space-y-1">
            <p className="text-xs font-bold text-slate-400">ลูกค้า / คู่ค้า</p>
            <p className="font-bold text-slate-900">{doc.customerName}</p>
            {doc.customerTaxId && (
              <p className="text-xs text-slate-600">
                เลขผู้เสียภาษี: {doc.customerTaxId} ({doc.customerBranch})
              </p>
            )}
            <p className="text-xs text-slate-600">{doc.customerAddress || "-"}</p>
            {doc.customerPhone && <p className="text-xs text-slate-600">โทร: {doc.customerPhone}</p>}
          </div>
          <div className="md:text-right space-y-1 text-xs text-slate-600">
            <p>
              {isHo ? "วันที่ส่งมอบงาน: " : isWr ? "วันที่เริ่มรับประกัน: " : "วันที่เอกสาร: "}
              <span className="font-semibold text-slate-900">{formatThaiDate(doc.issueDate)}</span>
            </p>
            {doc.dueDate && (
              <p>
                {isHo ? "วันที่ตรวจรับ: " : isWr ? "วันสิ้นสุดการรับประกัน: " : "ครบกำหนด: "}
                <span className="font-semibold text-slate-900">{formatThaiDate(doc.dueDate)}</span>
              </p>
            )}
            {doc.projectName && (
              <p>
                โปรเจกต์: <span className="font-semibold text-slate-900">{doc.projectName}</span>
              </p>
            )}
            {doc.referenceNo && (
              <p>
                อ้างอิง: <span className="font-semibold text-slate-900">{doc.referenceNo}</span>
              </p>
            )}
          </div>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-slate-50 border-y border-slate-200 text-xs font-bold text-slate-600">
              <tr>
                <th className="px-3 py-2.5 text-left w-12">#</th>
                {hasItemImages && <th className="px-2 py-2.5 text-center w-[68px]">รูปแบบ</th>}
                <th className="px-3 py-2.5 text-left">
                  {isHo ? "รายการงานที่ส่งมอบ" : isWr ? "รายการผลงานที่รับประกัน" : "รายการ"}
                </th>
                <th className="px-3 py-2.5 text-right w-24">จำนวน</th>
                {isNonFinancial ? (
                  <th className="px-3 py-2.5 text-center w-36">
                    {isHo ? "ผลการตรวจรับ" : "ความคุ้มครอง"}
                  </th>
                ) : (
                  <>
                    <th className="px-3 py-2.5 text-right w-32">ราคา/หน่วย</th>
                    {hasLineDiscount && <th className="px-3 py-2.5 text-right w-28">ส่วนลด</th>}
                    <th className="px-3 py-2.5 text-right w-32">รวมเงิน</th>
                  </>
                )}
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100">
              {doc.items.map((it, idx) => {
                const imgSrc = normalizeWebImageUrl(it.imageUrl);
                return (
                  <tr key={it.id}>
                    <td className="px-3 py-3 text-slate-500 align-top">{idx + 1}</td>
                    {hasItemImages && (
                      <td className="px-2 py-2.5 align-top text-center">
                        {imgSrc ? (
                          <div className="w-[52px] h-[52px] mx-auto rounded-lg border border-slate-200 bg-white p-1 flex items-center justify-center overflow-hidden">
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={imgSrc}
                              alt={it.description}
                              data-zoomable="true"
                              data-zoom-title={it.description}
                              data-zoom-subtitle={it.subText || ""}
                              title="คลิกเพื่อขยายดูรูปใหญ่"
                              className="max-w-full max-h-full object-contain cursor-zoom-in"
                            />
                          </div>
                        ) : (
                          <span className="text-xs text-slate-300">—</span>
                        )}
                      </td>
                    )}
                    <td className="px-3 py-3 align-top">
                      <p className="font-medium text-slate-900">{it.description}</p>
                      {it.subText && (
                        <p className="text-xs text-slate-500 mt-0.5 whitespace-pre-line leading-relaxed">
                          {it.subText}
                        </p>
                      )}
                    </td>
                    <td className="px-3 py-3 text-right align-top whitespace-nowrap font-sans tabular-nums">
                      {it.quantity} {it.unit}
                    </td>
                    {isNonFinancial ? (
                      <td className="px-3 py-3 text-center align-top text-xs">
                        {isHo ? (
                          doc.customerSignature || doc.status === "COMPLETED" ? (
                            <span className="inline-block px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 font-semibold border border-emerald-200">
                              ☑ ผ่าน (ตรวจรับแล้ว)
                            </span>
                          ) : (
                            <span className="text-slate-600">☐ ผ่าน &nbsp; ☐ แก้ไข</span>
                          )
                        ) : (
                          <span className="inline-block px-2 py-0.5 rounded-full bg-indigo-50 text-indigo-800 font-semibold border border-indigo-200">
                            คุ้มครองตามเงื่อนไข
                          </span>
                        )}
                      </td>
                    ) : (
                      <>
                        <td className="px-3 py-3 text-right align-top font-sans tabular-nums">
                          {formatMoney(it.unitPrice)}
                        </td>
                        {hasLineDiscount && (
                          <td className="px-3 py-3 text-right align-top font-sans tabular-nums text-red-600">
                            {it.discount > 0 ? `-${formatMoney(it.discount)}` : "-"}
                          </td>
                        )}
                        <td className="px-3 py-3 text-right align-top font-sans tabular-nums font-semibold">
                          {formatMoney(it.lineTotal)}
                        </td>
                      </>
                    )}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-6 pt-4 border-t border-slate-100">
          <div className="space-y-2 text-xs text-slate-600">
            {doc.paymentTerms && (
              <div>
                <p className="font-bold text-slate-700">
                  {isHo
                    ? "คำรับรองการตรวจรับและส่งมอบงาน"
                    : isWr
                    ? "ขอบเขตและเงื่อนไขการรับประกันผลงาน"
                    : "เงื่อนไขการชำระเงิน"}
                </p>
                <p className="whitespace-pre-line leading-relaxed">{doc.paymentTerms}</p>
              </div>
            )}
            {doc.notes && (
              <div>
                <p className="font-bold text-slate-700">
                  {isHo ? "หมายเหตุ / รายการแก้ไขเพิ่มเติม" : isWr ? "ช่องทางแจ้งเคลม / หมายเหตุ" : "หมายเหตุ"}
                </p>
                <p className="whitespace-pre-line leading-relaxed">{doc.notes}</p>
              </div>
            )}
            {doc.payments.length > 0 && (
              <div className="pt-2">
                <p className="font-bold text-emerald-800 mb-1">ประวัติการรับชำระเงิน</p>
                <div className="space-y-1">
                  {doc.payments.map((p) => (
                    <div key={p.id} className="flex items-center justify-between gap-2 bg-emerald-50 px-3 py-1.5 rounded-lg text-emerald-900">
                      <span>
                        {formatThaiDate(p.paymentDate)} ({p.paymentMethod}) {p.referenceNo}
                      </span>
                      <span className="inline-flex items-center gap-2">
                        <span className="font-sans tabular-nums font-bold">฿{formatMoney(p.amount)}</span>
                        {doc.status !== "CANCELLED" && !paymentLockedByChild && (
                          <button
                            type="button"
                            disabled={busy}
                            onClick={() => handleDeletePayment(p.id)}
                            title="ลบรายการรับชำระนี้"
                            className="text-red-500 hover:text-red-700 disabled:opacity-40"
                          >
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </span>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>

          {isNonFinancial ? (
            <div className="rounded-xl border border-slate-200 bg-slate-50/70 p-4 space-y-3 h-fit text-xs">
              <div className="flex items-center justify-between">
                <span className="text-slate-600 font-semibold">ประเภทเอกสาร</span>
                <span className={`px-2 py-0.5 rounded font-bold border ${tMeta.badgeClass}`}>
                  {tMeta.th}
                </span>
              </div>
              {doc.installmentLabel && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-slate-600 font-semibold">
                    {isHo ? "สถานะการส่งมอบ" : "ระยะเวลารับประกัน"}
                  </span>
                  <span className="font-bold text-slate-900 text-right">{doc.installmentLabel}</span>
                </div>
              )}
              <div className="flex items-center justify-between">
                <span className="text-slate-600 font-semibold">จำนวนรายการทั้งหมด</span>
                <span className="font-bold text-slate-900 font-sans tabular-nums">
                  {doc.items.length} รายการ
                </span>
              </div>
              <label className="flex items-center gap-2 pt-2 border-t border-slate-200 font-semibold text-slate-700 cursor-pointer">
                <input
                  type="checkbox"
                  disabled={busy || doc.status === "CANCELLED"}
                  checked={doc.showStamp !== false}
                  onChange={(e) => applyTotalsChange({ showStamp: e.target.checked })}
                  className="rounded border-slate-300"
                />
                แสดงตราประทับและลายเซ็นอิเล็กทรอนิกส์บนใบ A4
              </label>
            </div>
          ) : (
          <FlowTotalsCard
            subtotal={doc.subtotal}
            discountType={doc.discountType || "AMOUNT"}
            discountValue={doc.discountValue ?? 0}
            discountAmount={doc.discountAmount}
            afterDiscount={
              doc.afterDiscount ?? round2(Math.max(0, doc.subtotal - doc.discountAmount))
            }
            priceBeforeVat={doc.priceBeforeVat}
            vatMode={doc.vatMode}
            vatRate={doc.vatRate}
            vatAmount={doc.vatAmount}
            grandTotal={doc.grandTotal}
            whtEnabled={doc.whtEnabled}
            whtRate={doc.whtRate}
            whtAmount={doc.whtAmount}
            netPayable={doc.netPayable}
            bahtText={doc.bahtText}
            showStamp={doc.showStamp !== false}
            readOnly={doc.status === "CANCELLED"}
            disabled={busy}
            saveStatus={totalsSaveStatus}
            saveError={totalsSaveError}
            onChangeDiscountType={(nextType) =>
              applyTotalsChange({ discountType: nextType })
            }
            onChangeDiscountValue={(nextVal) =>
              applyTotalsChange({ discountValue: nextVal }, 350)
            }
            onChangeVatMode={(nextMode) => applyTotalsChange({ vatMode: nextMode })}
            onToggleWht={(enabled) => applyTotalsChange({ whtEnabled: enabled })}
            onChangeWhtRate={(rate) => applyTotalsChange({ whtRate: rate })}
            onChangeWht={(enabled, rate) =>
              applyTotalsChange({ whtEnabled: enabled, whtRate: rate })
            }
            onToggleShowStamp={(show) => applyTotalsChange({ showStamp: show })}
            className="bg-slate-50/40"
          />
          )}
        </div>
        {/* Digital Handover Signatures Summary Panel */}
        {isHo && (
          <div className="pt-4 border-t border-slate-100 space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <PenTool className="w-4 h-4 text-cyan-700" />
                <h3 className="text-xs font-bold text-slate-800">
                  หลักฐานลายเซ็นใบส่งมอบงาน (ซิงค์อัตโนมัติจากมือถือช่าง)
                </h3>
                {doc.customerSignature && doc.delivererSignature ? (
                  <span className="text-[11px] font-bold px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 border border-emerald-200">
                    ✓ เซ็นครบทั้ง 2 ฝ่ายแล้ว
                  </span>
                ) : doc.customerSignature || doc.delivererSignature ? (
                  <span className="text-[11px] font-bold px-2 py-0.5 rounded-full bg-amber-50 text-amber-800 border border-amber-200">
                    เซ็นแล้ว 1/2 ฝ่าย
                  </span>
                ) : (
                  <span className="text-[11px] font-semibold px-2 py-0.5 rounded-full bg-slate-100 text-slate-600 border border-slate-200">
                    รอเซ็นรับมอบหน้างาน
                  </span>
                )}
              </div>
              {doc.status !== "CANCELLED" && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={openHandoverSignDrawer}
                  className="text-xs font-semibold text-amber-700 hover:text-amber-800 underline cursor-pointer"
                >
                  เซ็น / แก้ไขลายเซ็น
                </button>
              )}
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div className="rounded-xl border border-slate-200 bg-slate-50/60 p-3.5 space-y-2">
                <div className="flex items-center justify-between text-xs">
                  <span className="font-bold text-slate-700">ผู้รับมอบงาน / ลูกค้าตรวจรับ</span>
                  <span
                    className={`text-[11px] font-bold ${
                      doc.customerSignature ? "text-emerald-700" : "text-slate-400"
                    }`}
                  >
                    {doc.customerSignature ? "✓ เซ็นแล้ว" : "ยังไม่เซ็น"}
                  </span>
                </div>
                <div className="h-24 rounded-lg bg-white border border-slate-200 flex items-center justify-center p-2">
                  {doc.customerSignature ? (
                    /* eslint-disable-next-line @next/next/no-img-element */
                    <img
                      src={doc.customerSignature}
                      alt="ลายเซ็นผู้รับมอบงาน"
                      className="max-h-20 max-w-full object-contain"
                    />
                  ) : (
                    <span className="text-xs text-slate-400">ยังไม่มีลายเซ็นลูกค้า</span>
                  )}
                </div>
                <p className="text-xs text-slate-700">
                  ชื่อผู้เซ็น:{" "}
                  <span className="font-semibold">
                    {doc.customerSignedName || "-"}
                  </span>
                  {doc.customerSignedAt && (
                    <span className="text-slate-500 ml-2">
                      ({formatThaiDate(doc.customerSignedAt)})
                    </span>
                  )}
                </p>
              </div>
              <div className="rounded-xl border border-slate-200 bg-slate-50/60 p-3.5 space-y-2">
                <div className="flex items-center justify-between text-xs">
                  <span className="font-bold text-slate-700">ผู้ส่งมอบงาน / หัวหน้าช่างติดตั้ง</span>
                  <span
                    className={`text-[11px] font-bold ${
                      doc.delivererSignature ? "text-emerald-700" : "text-slate-400"
                    }`}
                  >
                    {doc.delivererSignature ? "✓ เซ็นแล้ว" : "ยังไม่เซ็น"}
                  </span>
                </div>
                <div className="h-24 rounded-lg bg-white border border-slate-200 flex items-center justify-center p-2">
                  {doc.delivererSignature ? (
                    /* eslint-disable-next-line @next/next/no-img-element */
                    <img
                      src={doc.delivererSignature}
                      alt="ลายเซ็นผู้ส่งมอบงาน"
                      className="max-h-20 max-w-full object-contain"
                    />
                  ) : (
                    <span className="text-xs text-slate-400">ยังไม่มีลายเซ็นผู้ส่งมอบ</span>
                  )}
                </div>
                <p className="text-xs text-slate-700">
                  ชื่อผู้เซ็น:{" "}
                  <span className="font-semibold">
                    {doc.delivererSignedName || "-"}
                  </span>
                  {doc.delivererSignedAt && (
                    <span className="text-slate-500 ml-2">
                      ({formatThaiDate(doc.delivererSignedAt)})
                    </span>
                  )}
                </p>
              </div>
            </div>
          </div>
        )}
      </div>

      {showPoReceive && canPoReceive && (
        <PoReceiveStockModal
          initialPoId={doc.id}
          onClose={() => setShowPoReceive(false)}
          onSuccess={(msg) => {
            setShowPoReceive(false);
            notify(msg);
          }}
        />
      )}
    </div>
  );
}
