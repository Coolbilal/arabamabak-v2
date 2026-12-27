"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { hasAct, rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import type { Sb } from "@/lib/supabase/client";
import { fmtDateTime, type Tone } from "@/lib/admin/format";

type Item = {
  id: string; code: string; kind: string; credit_note: boolean; description: string; total: number; net: number; vat: number;
  status: string; member: string | null; buyer_name: string | null; buyer_kind: string | null; tc_last4: string | null; tax_no: string | null;
  invoice_no: string | null; attempts: number; last_error: string | null; provider: string | null;
  created_at: string; issued_at: string | null; cancel_note: string | null;
};
type Data = { counts: Record<string, number>; total: number; items: Item[]; enabled: boolean; provider: string };
type Settings = Record<string, unknown>;

const ST: Record<string, { label: string; tone: Tone }> = {
  pending: { label: "Bekliyor", tone: "yellow" }, info_needed: { label: "Bilgi bekliyor", tone: "gray" },
  sent: { label: "Gönderildi", tone: "blue" }, issued: { label: "Kesildi", tone: "green" },
  failed: { label: "Hata", tone: "red" }, cancelled: { label: "İptal", tone: "gray" },
};
const KIND: Record<string, string> = { listing: "İlan ücreti", premium: "Premium", package: "Kurumsal paket", expertise: "Ekspertiz hizmet bedeli", module: "Modül ücreti (aracılık)" };
const money = (n: number) => `${new Intl.NumberFormat("tr-TR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(Number(n))} ₺`;
const LIMIT = 25;

type Dlg = { kind: "cancel"; it: Item } | { kind: "settings" } | null;

export default function InvoicesPage() {
  const { sb, me } = useAdmin();
  const [tab, setTab] = useState("all");
  const [q, setQ] = useState(""); const [qNow, setQNow] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Data | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Dlg>(null);

  const load = useCallback(async (t: string, qq: string, off: number) => {
    const r = await rpc<Data>(sb, "admin_invoices", { p_tab: t, p_q: qq || null, p_limit: LIMIT, p_offset: off });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb]);
  useEffect(() => { void load(tab, qNow, offset); const i = setInterval(() => void load(tab, qNow, offset), 30000); return () => clearInterval(i); }, [load, tab, qNow, offset]);
  const reload = () => load(tab, qNow, offset);
  const c = data?.counts ?? {};
  const allow = (k: string) => hasAct(me, k);   // asıl denetim sunucuda

  async function retry(it: Item) {
    const r = await rpc(sb, "admin_invoice_retry", { p_id: it.id });
    if (r.error) return setErr(r.error);
    setOk(`${it.code}: yeniden gönderime alındı.`); await reload();
  }

  return (
    <>
      <PageHead title="Faturalar"
        sub="Ücret cüzdandan alındığında ya da hizmet verildiğinde fatura kalemi açılır. Üyenin fatura bilgisi yoksa 'Bilgi bekliyor' olur; üye bilgiyi girince kuyruğa girer. Kalemler entegratör bağlanınca gönderilir." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      {data && (
        <div className="card" style={{ padding: 12, marginBottom: 10 }}>
          <b>Durum:</b> {data.enabled ? <Badge tone="green">Açık</Badge> : <Badge tone="gray">Kapalı (kalem açılmıyor)</Badge>}{" "}
          <b>Entegratör:</b> {data.provider === "none" ? <Badge tone="gray">Bağlı değil</Badge> : <Badge tone="blue">{data.provider}</Badge>}{" "}
          <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "settings" })}>Fatura ayarları</button>
        </div>)}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOffset(0); setOk(null); }} items={[
        { key: "all", label: "Tümü", count: c.all },
        { key: "info_needed", label: "Bilgi bekliyor", count: c.info_needed },
        { key: "pending", label: "Bekliyor", count: c.pending },
        { key: "sent", label: "Gönderildi", count: c.sent },
        { key: "issued", label: "Kesildi", count: c.issued },
        { key: "failed", label: "Hata", count: c.failed, warn: (c.failed ?? 0) > 0 },
        { key: "cancelled", label: "İptal", count: c.cancelled },
      ]} />
      <form className="toolbar" onSubmit={(e) => { e.preventDefault(); setOffset(0); setQNow(q.trim()); }}>
        <input type="search" placeholder="Kalem kodu (FTR-…), fatura no, üye ya da alıcı adı" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {qNow && <button type="button" className="btn btn-o" onClick={() => { setQ(""); setQNow(""); }}>Temizle</button>}
      </form>
      {!data ? <Loading /> : data.items.length === 0 ? <Empty>Bu sekmede kayıt yok.</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table className="ltable ltable-auto"><thead><tr><th>Kalem</th><th>Üye / alıcı</th><th>Tutar</th><th>Durum</th><th>İşlemler</th></tr></thead><tbody>
            {data.items.map((it) => {
              const st = ST[it.status] ?? { label: it.status, tone: "gray" as Tone };
              return (
                <tr key={it.id}>
                  <td><b>{it.code}</b> {it.credit_note && <Badge tone="red">İade faturası</Badge>}<br />
                    <small>{KIND[it.kind] ?? it.kind}</small><br /><small className="mute">{fmtDateTime(it.created_at)}</small></td>
                  <td>{it.member ?? "-"}<br />
                    <small className="mute">{it.buyer_name ? `${it.buyer_name} · ${it.buyer_kind === "corporate" ? `VN ${it.tax_no}` : `T.C. …${it.tc_last4}`}` : "Alıcı bilgisi yok"}</small></td>
                  <td><b>{money(it.total)}</b><br /><small className="mute">{money(it.net)} + KDV {money(it.vat)}</small></td>
                  <td><Badge tone={st.tone}>{st.label}</Badge>
                    {it.invoice_no && <><br /><small>No: {it.invoice_no}</small></>}
                    {it.last_error && <><br /><small className="mute">{it.last_error} ({it.attempts}. deneme)</small></>}
                    {it.cancel_note && <><br /><small className="mute">{it.cancel_note}</small></>}</td>
                  <td><div className="row" style={{ flexWrap: "wrap", gap: 4 }}>
                    {(it.status === "failed" || it.status === "pending") && it.buyer_name && allow("finance.invoice.retry") &&
                      <button type="button" className="btn btn-o" onClick={() => void retry(it)}>Yeniden gönder</button>}
                    {["pending", "info_needed", "failed"].includes(it.status) && allow("finance.invoice.cancel") &&
                      <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "cancel", it })}>İptal et</button>}
                  </div></td>
                </tr>);
            })}
          </tbody></table>
          <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
        </div>)}

      {dlg?.kind === "cancel" && (
        <ConfirmDialog title={`Fatura kalemini iptal et · ${dlg.it.code}`} danger confirmLabel="İptal et" reasonLabel="Gerekçe" minReason={5}
          text={<p>Kalem fatura olarak kesilmez. Kesilmiş ya da gönderilmiş fatura iptal edilemez; iade faturası gerekir. Defter kaydı değişmez.</p>}
          onConfirm={async (reason) => { const r = await rpc(sb, "admin_invoice_cancel", { p_id: dlg.it.id, p_note: reason }); if (!r.error) { setOk(`${dlg.it.code}: iptal edildi.`); await reload(); } return r.error; }}
          onClose={() => setDlg(null)} />)}
      {dlg?.kind === "settings" && <SettingsDialog sb={sb} onClose={() => setDlg(null)} onSaved={async () => { setOk("Fatura ayarları kaydedildi."); await reload(); }} />}
    </>
  );
}

function SettingsDialog({ sb, onClose, onSaved }: { sb: Sb; onClose: () => void; onSaved: () => Promise<void> }) {
  const [s, setS] = useState<Settings | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => { void (async () => { const r = await rpc<Settings>(sb, "admin_invoice_settings", {}); if (r.error) setErr(r.error); else setS(r.data); })(); }, [sb]);
  const set = (k: string, v: unknown) => setS((o) => ({ ...(o ?? {}), [k]: v }));
  async function save() {
    if (!s) return;
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_invoice_set_settings", { p: {
      "invoice.enabled": !!s["invoice.enabled"], "invoice.prices_include_vat": !!s["invoice.prices_include_vat"],
      "invoice.vat_rate": Number(s["invoice.vat_rate"]), "invoice.max_attempts": Number(s["invoice.max_attempts"]),
      "invoice.provider": String(s["invoice.provider"] ?? "none") } });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved(); onClose();
  }
  return (
    <Modal title="Fatura ayarları" onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Kapat</button>
        <button type="button" className="btn btn-p" disabled={busy || !s} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      {!s ? (err ? <Msg kind="err">{err}</Msg> : <Loading />) : (
        <>
          <label className="row" style={{ gap: 8 }}><input type="checkbox" checked={!!s["invoice.enabled"]} onChange={(e) => set("invoice.enabled", e.target.checked)} />
            <span><b>Fatura kalemleri açılsın</b> (kapalıyken hiçbir kalem açılmaz; açıldıktan sonraki ücretler için kalem doğar)</span></label>
          <label className="fld"><span>KDV oranı (%) — muhasebeciyle doğrula</span>
            <input type="number" min={0} max={100} step="0.5" value={String(s["invoice.vat_rate"] ?? 20)} onChange={(e) => set("invoice.vat_rate", e.target.value)} /></label>
          <label className="row" style={{ gap: 8 }}><input type="checkbox" checked={!!s["invoice.prices_include_vat"]} onChange={(e) => set("invoice.prices_include_vat", e.target.checked)} />
            <span>Sitedeki ücretler KDV dahil</span></label>
          <label className="fld"><span>Entegratör (bağlı değilse "none")</span>
            <input value={String(s["invoice.provider"] ?? "none")} onChange={(e) => set("invoice.provider", e.target.value.trim())} /></label>
          <label className="fld"><span>En çok kaç kez gönderilmeye çalışılsın</span>
            <input type="number" min={1} max={20} value={String(s["invoice.max_attempts"] ?? 5)} onChange={(e) => set("invoice.max_attempts", e.target.value)} /></label>
          {err && <Msg kind="err">{err}</Msg>}
        </>)}
    </Modal>
  );
}
