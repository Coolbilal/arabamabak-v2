"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { fmtDateTime, fmtMoney, type Tone } from "@/lib/admin/format";
import { downloadCsv, toCsv } from "@/lib/admin/csv";
import { ReceiptBadge, ReceiptUploadDialog, openReceipt, receiptLine, type Receipt } from "@/components/ReceiptTools";

type Item = {
  request_id: string; code: string; request_status: string; city_id: number; city: string; owner_name: string | null; owner_phone: string | null;
  requester_name: string | null; requester_phone: string | null; created_at: string; fee: number; amount: number;
  status: "awaiting" | "received" | "refund_due" | "refunded" | "retained" | "closed"; received_at: string | null; received_note: string | null;
  refund_done_at: string | null; refund_note: string | null; settled_at: string | null; outcome: string | null; disputed: boolean; has_iban: boolean; by_card?: boolean;
  receipt_in: Receipt | null; receipt_refund: Receipt | null; can_mark_received: boolean; can_mark_refund: boolean; can_iban: boolean; can_upload: boolean;
};
type Data = { counts: Record<string, number>; total: number; items: Item[] };

const G_STATUS: Record<string, { label: string; tone: Tone }> = {
  awaiting: { label: "Yatırım bekliyor", tone: "yellow" }, received: { label: "Yatırıldı", tone: "green" }, refund_due: { label: "İade bekliyor", tone: "orange" },
  refunded: { label: "İade edildi", tone: "navy" }, retained: { label: "Ücrete sayıldı", tone: "blue" }, closed: { label: "Kapandı", tone: "gray" },
};
const OUTCOME: Record<string, string> = { match: "Uyumlu", agreed: "Anlaştı", not_buying: "Almaktan vazgeçti", cancelled: "İptal" };
const LIMIT = 25;

type Dlg =
  | { kind: "upload"; it: Item; rk: "guarantee_in" | "guarantee_refund" }
  | { kind: "decline"; it: Item; r: Receipt }
  | { kind: "received"; it: Item }
  | { kind: "refund"; it: Item }
  | { kind: "iban"; it: Item }
  | { kind: "ibanShow"; it: Item; iban: string; holder: string | null }
  | null;

export default function GuaranteePage() {
  const { sb, hasAct } = useAdmin();
  const [tab, setTab] = useState("receipt_requested");
  const [q, setQ] = useState("");
  const [qNow, setQNow] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Data | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Dlg>(null);

  const load = useCallback(async (t: string, qq: string, off: number) => {
    const r = await rpc<Data>(sb, "finance_guarantees", { p_tab: t, p_q: qq || null, p_city: null, p_limit: LIMIT, p_offset: off });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb]);
  useEffect(() => { void load(tab, qNow, offset); const i = setInterval(() => void load(tab, qNow, offset), 20000); return () => clearInterval(i); }, [load, tab, qNow, offset]);

  const reload = () => load(tab, qNow, offset);
  const c = data?.counts ?? {};
  async function download(it: Item, kind: string) {
    const e = await openReceipt(sb, it.request_id, kind);
    if (e) setErr(e);
  }
  function exportCsv() {
    if (!data) return;
    void rpc(sb, "finance_log_export", { p_what: "guarantees", p_from: null, p_to: null, p_rows: data.items.length });
    downloadCsv("guvence-bedelleri.csv", toCsv(["Talep kodu", "İl", "Talep eden", "Araç sahibi", "Güvence tutarı", "Durum", "Yatırıldı", "İade", "Sonuç"],
      data.items.map((i) => [i.code, i.city, i.requester_name, i.owner_name, i.amount, G_STATUS[i.status]?.label ?? i.status, fmtDateTime(i.received_at), fmtDateTime(i.refund_done_at), i.outcome ? OUTCOME[i.outcome] ?? i.outcome : ""])));
  }

  return (
    <>
      <PageHead title="Güvence bedelleri ve dekontlar"
        sub="CEO'nun istediği dekontları talep koduna göre yükle. Güvence yatırıldı ve iade gönderildi işaretleri de buradan yapılır; her işlem denetim kaydına yazılır."
        right={hasAct("finance.report.export") && data ? <button type="button" className="btn btn-o" onClick={exportCsv}>CSV indir (bu liste)</button> : null} />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOffset(0); setOk(null); }} items={[
        { key: "receipt_requested", label: "Bekleyen CEO dekont talepleri", count: c.receipt_requested, warn: (c.receipt_requested ?? 0) > 0 },
        { key: "awaiting", label: "Yatırım bekleyen", count: c.awaiting },
        { key: "received", label: "Yatırılan", count: c.received },
        { key: "refund_due", label: "İade bekleyen", count: c.refund_due, warn: (c.refund_due ?? 0) > 0 },
        { key: "refunded", label: "İade edilen", count: c.refunded },
        { key: "retained", label: "Ücrete sayılan", count: c.retained },
        { key: "all", label: "Tümü", count: c.all },
      ]} />
      <form className="toolbar" onSubmit={(e) => { e.preventDefault(); setOffset(0); setQNow(q.trim()); }}>
        <input type="search" placeholder="Talep kodu (EKS-…), talep eden ya da araç sahibi" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {qNow && <button type="button" className="btn btn-o" onClick={() => { setQ(""); setQNow(""); }}>Temizle</button>}
      </form>

      {!data ? <Loading /> : data.items.length === 0 ? <Empty>{tab === "receipt_requested" ? "Bekleyen dekont talebi yok." : "Bu sekmede kayıt yok."}</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table><thead><tr><th>Talep</th><th>Kişiler</th><th>Güvence</th><th>Dekontlar</th><th>İşlemler</th></tr></thead><tbody>
            {data.items.map((it) => {
              const g = G_STATUS[it.status] ?? { label: it.status, tone: "gray" as Tone };
              const askIn = it.receipt_in?.status === "requested";
              const askRf = it.receipt_refund?.status === "requested";
              return (
                <tr key={it.request_id}>
                  <td><b>{it.code}</b><br /><small className="mute">{it.city} · {fmtDateTime(it.created_at)}</small></td>
                  <td><small>Talep eden: {it.requester_name ?? "-"}<br />Araç sahibi: {it.owner_name ?? "-"}</small></td>
                  <td><b>{fmtMoney(it.amount)}</b><br /><Badge tone={g.tone}>{g.label}</Badge>{it.by_card && <> <Badge tone="blue">Kartla</Badge></>}{it.disputed && <> <Badge tone="red">İtiraz</Badge></>}
                    {it.outcome && <><br /><small className="mute">{OUTCOME[it.outcome] ?? it.outcome}</small></>}
                    {it.received_at && <><br /><small className="mute">Yatırıldı: {fmtDateTime(it.received_at)}</small></>}
                    {it.refund_done_at && <><br /><small className="mute">İade: {fmtDateTime(it.refund_done_at)}</small></>}</td>
                  <td>
                    <div><ReceiptBadge r={it.receipt_in} label="Yatırma" /><br /><small className="mute">{receiptLine(it.receipt_in)}</small></div>
                    {(it.receipt_refund || it.status === "refund_due" || it.status === "refunded") && (
                      <div style={{ marginTop: 4 }}><ReceiptBadge r={it.receipt_refund} label="İade" /><br /><small className="mute">{receiptLine(it.receipt_refund)}</small></div>)}
                  </td>
                  <td><div className="row" style={{ flexWrap: "wrap", gap: 4 }}>
                    {it.can_upload && (askIn || (it.status === "received" && it.receipt_in?.status !== "uploaded")) && (
                      <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "upload", it, rk: "guarantee_in" })}>Dekont yükle</button>)}
                    {it.can_upload && askIn && <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "decline", it, r: it.receipt_in! })}>Reddet</button>}
                    {it.can_upload && (askRf || (it.status === "refunded" && it.receipt_refund?.status !== "uploaded")) && (
                      <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "upload", it, rk: "guarantee_refund" })}>İade dekontu yükle</button>)}
                    {it.can_upload && askRf && <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "decline", it, r: it.receipt_refund! })}>İade talebini reddet</button>}
                    {it.can_mark_received && it.status === "awaiting" && it.request_status !== "cancelled" && (
                      <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "received", it })}>☐ Yatırıldı olarak işaretle</button>)}
                    {it.can_mark_refund && it.status === "refund_due" && (
                      <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "refund", it })}>{it.by_card ? "Karta iade et" : "İade gönderildi"}</button>)}
                    {it.can_iban && it.status === "refund_due" && it.has_iban && (
                      <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "iban", it })}>İade IBAN'ını göster</button>)}
                    {it.receipt_in?.status === "uploaded" && <button type="button" className="btn btn-o" onClick={() => void download(it, "guarantee_in")}>Yatırma dekontunu aç</button>}
                    {it.receipt_refund?.status === "uploaded" && <button type="button" className="btn btn-o" onClick={() => void download(it, "guarantee_refund")}>İade dekontunu aç</button>}
                  </div></td>
                </tr>);
            })}
          </tbody></table>
          <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
        </div>)}

      {dlg?.kind === "upload" && (
        <ReceiptUploadDialog sb={sb} requestId={dlg.it.request_id} code={dlg.it.code} kind={dlg.rk} required
          onDone={async () => { setOk(`${dlg.it.code}: dekont yüklendi.`); await reload(); }} onClose={() => setDlg(null)} />)}
      {dlg?.kind === "decline" && (
        <ConfirmDialog title={`Dekont talebini reddet · ${dlg.it.code}`} danger confirmLabel="Reddet" reasonLabel="Gerekçe (CEO'ya gösterilir)" minReason={5}
          text={<p>Dekont henüz yok ya da hesaba geçmedi ise gerekçeni yaz. CEO talebi yeniden isteyebilir.</p>}
          onConfirm={async (reason) => { const r = await rpc(sb, "finance_decline_receipt", { p_receipt: dlg.r.id, p_reason: reason }); if (!r.error) { setOk("Talep reddedildi."); await reload(); } return r.error; }}
          onClose={() => setDlg(null)} />)}
      {dlg?.kind === "received" && (
        <ReceivedDialog it={dlg.it} sb={sb} onDone={async () => { setOk(`${dlg.it.code}: güvence yatırıldı olarak işaretlendi.`); await reload(); }} onClose={() => setDlg(null)} />)}
      {dlg?.kind === "refund" && (
        <RefundDialog it={dlg.it} sb={sb} onDone={async () => { setOk(`${dlg.it.code}: iade gönderildi olarak işaretlendi.`); await reload(); }} onClose={() => setDlg(null)} />)}
      {dlg?.kind === "iban" && (
        <ConfirmDialog title={`İade IBAN'ını göster · ${dlg.it.code}`} confirmLabel="Göster" reasonLabel="Neden görüntülüyorsun? (kayda geçer)" minReason={5}
          text={<p>IBAN şifreli saklanır. Görüntüleme kim tarafından, hangi talep için, hangi gerekçeyle yapıldığıyla denetim kaydına yazılır.</p>}
          onConfirm={async (reason) => {
            const r = await rpc<{ iban: string; holder: string | null }>(sb, "admin_reveal_guarantee_iban", { p_request: dlg.it.request_id, p_reason: reason });
            if (r.error || !r.data) return r.error ?? "IBAN alınamadı";
            setDlg({ kind: "ibanShow", it: dlg.it, iban: r.data.iban, holder: r.data.holder });
            return null;
          }} onClose={() => setDlg((d) => (d?.kind === "ibanShow" ? d : null))} />)}
      {dlg?.kind === "ibanShow" && (
        <Modal title={`İade IBAN'ı · ${dlg.it.code}`} onClose={() => setDlg(null)} footer={<button type="button" className="btn btn-p" onClick={() => setDlg(null)}>Kapat</button>}>
          <p><b>Hesap sahibi:</b> {dlg.holder ?? "-"}</p><p><b>IBAN:</b> <code>{dlg.iban}</code></p><p><b>Tutar:</b> {fmtMoney(dlg.it.amount)}</p>
          <button type="button" className="btn btn-o" onClick={() => void navigator.clipboard?.writeText(dlg.iban)}>IBAN'ı kopyala</button>
        </Modal>)}
    </>
  );
}

function ReceivedDialog({ it, sb, onDone, onClose }: { it: Item; sb: ReturnType<typeof useAdmin>["sb"]; onDone: () => Promise<void>; onClose: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_set_guarantee_received", { p_request: it.request_id, p_received: true, p_note: note.trim() || null });
    if (r.error) { setBusy(false); return setErr(r.error); }
    if (file) {
      const { uploadReceipt } = await import("@/components/ReceiptTools");
      const e = await uploadReceipt(sb, it.request_id, "guarantee_in", file, "");
      if (e) { setBusy(false); await onDone(); return setErr(`İşaretlendi ama dekont yüklenemedi: ${e} "Dekont yükle" düğmesiyle yeniden dene.`); }
    }
    setBusy(false); await onDone(); onClose();
  }
  return (
    <Modal title={`Güvence yatırıldı · ${it.code}`} onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy} onClick={go}>{busy ? "İşleniyor…" : "Yatırıldı olarak işaretle"}</button></>}>
      <p>Araç sahibinin <b>{fmtMoney(it.amount)}</b> güvence bedelini bankada gördüysen işaretle. İşaretlenince talep onaylanabilir ve vale/bayi atanabilir.</p>
      <label className="fld"><span>Dekont dosyası (isteğe bağlı)</span><input type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></label>
      <label className="fld"><span>Not (isteğe bağlı)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

function RefundDialog({ it, sb, onDone, onClose }: { it: Item; sb: ReturnType<typeof useAdmin>["sb"]; onDone: () => Promise<void>; onClose: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [note, setNote] = useState("");
  const [ref, setRef] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function go() {
    if (it.by_card && ref.trim().length < 3) return setErr("Sağlayıcı iade numarasını (en az 3 karakter) gir.");
    setBusy(true); setErr(null);
    const r = it.by_card
      ? await rpc(sb, "admin_guarantee_card_refund_done", { p_request: it.request_id, p_ref: ref.trim(), p_note: note.trim() || null })
      : await rpc(sb, "admin_guarantee_refund_done", { p_request: it.request_id, p_note: note.trim() || null });
    if (r.error) { setBusy(false); return setErr(r.error); }
    if (file && !it.by_card) {
      const { uploadReceipt } = await import("@/components/ReceiptTools");
      const e = await uploadReceipt(sb, it.request_id, "guarantee_refund", file, "");
      if (e) { setBusy(false); await onDone(); return setErr(`İade işaretlendi ama dekont yüklenemedi: ${e} "İade dekontu yükle" düğmesiyle yeniden dene.`); }
    }
    setBusy(false); await onDone(); onClose();
  }
  return (
    <Modal title={`Güvence iadesi gönderildi · ${it.code}`} onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy} onClick={go}>{busy ? "İşleniyor…" : "İade gönderildi"}</button></>}>
      {it.by_card ? (
        <>
          <p>Bu güvence bedeli <b>kartla</b> ödendi. <b>{fmtMoney(it.amount)}</b> tutarı yalnızca ödemenin yapıldığı karta iade edilir (IBAN'a gönderilemez). Sağlayıcı panelinde ödemeyi bulup iadeyi yaptıktan sonra sağlayıcının verdiği iade numarasını yaz. İşaret geri alınamaz.</p>
          <label className="fld"><span>Sağlayıcı iade numarası — zorunlu</span><input value={ref} maxLength={80} onChange={(e) => setRef(e.target.value)} /></label>
        </>
      ) : (
        <>
          <p>Araç sahibine <b>{fmtMoney(it.amount)}</b> iade gönderdiysen işaretle. İşaret geri alınamaz.</p>
          <label className="fld"><span>İade dekontu (isteğe bağlı)</span><input type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></label>
        </>
      )}
      <label className="fld"><span>Not (isteğe bağlı)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}
