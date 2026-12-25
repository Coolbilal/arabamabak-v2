"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Loading, Modal, Msg } from "@/components/ui";
import { fmtMoney } from "@/lib/admin/format";
import { KIND_LABEL, ReceiptBadge, openReceipt, receiptLine, type Receipt } from "@/components/ReceiptTools";

type State = {
  guarantee: { status: string; amount: number } | null; in: Receipt | null; refund: Receipt | null; can_request: boolean; can_download: boolean;
};

// CEO: bir talebin güvence dekontunu ister, durumunu görür, yüklenmişse indirir. Finans "Güvence bedelleri" sekmesinde talep kodunun satırında görür.
export function ReceiptRequestDialog({ id, code, onClose }: { id: string; code: string; onClose: () => void }) {
  const { sb } = useAdmin();
  const [st, setSt] = useState<State | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<State>(sb, "get_guarantee_receipt_state", { p_request: id });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setSt(r.data);
  }, [sb, id]);
  useEffect(() => { void load(); }, [load]);

  async function ask(kind: "guarantee_in" | "guarantee_refund") {
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "request_guarantee_receipt", { p_request: id, p_kind: kind, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Dekont talebi finansa iletildi. Finans yüklediğinde buradan indirebilirsin." });
    setNote(""); await load();
  }
  async function open(kind: string) {
    const e = await openReceipt(sb, id, kind);
    if (e) setMsg({ kind: "err", text: e });
  }
  const row = (kind: "guarantee_in" | "guarantee_refund", r: Receipt | null) => (
    <div className="card" style={{ marginBottom: 8 }}>
      <b>{KIND_LABEL[kind]}</b> <ReceiptBadge r={r} />
      {r && <p className="mute" style={{ margin: "4px 0" }}>{receiptLine(r)}</p>}
      <div className="row">
        {r?.status === "uploaded" && st?.can_download && <button type="button" className="btn btn-p" onClick={() => void open(kind)}>Dekontu aç / indir</button>}
        {st?.can_request && r?.status !== "uploaded" && r?.status !== "requested" && (
          <button type="button" className="btn btn-o" disabled={busy} onClick={() => void ask(kind)}>{r?.status === "declined" ? "Yeniden iste" : "Dekontu iste"}</button>)}
        {st?.can_request && r?.status === "requested" && <small className="mute">Finans bekleniyor.</small>}
      </div>
    </div>
  );
  const refundPossible = st?.guarantee && ["refund_due", "refunded"].includes(st.guarantee.status);
  return (
    <Modal title={`Güvence dekontu · ${code}`} onClose={busy ? () => {} : onClose} footer={<button type="button" className="btn btn-p" onClick={onClose}>Kapat</button>}>
      {!st ? <Loading /> : (
        <>
          {st.guarantee && <p>Güvence bedeli: <b>{fmtMoney(st.guarantee.amount)}</b></p>}
          <label className="fld"><span>Finansa not (isteğe bağlı)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} placeholder="örn. araç sahibi ödediğini söylüyor" /></label>
          {row("guarantee_in", st.in)}
          {refundPossible && row("guarantee_refund", st.refund)}
        </>)}
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
    </Modal>
  );
}
