"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { fmtDateTime, type Tone } from "@/lib/admin/format";
import type { Sb } from "@/lib/supabase/client";

type Item = {
  id: string; code: string; status: "open" | "refunded_card" | "lost" | "won"; payment_id: string; purpose: string; provider: string;
  user_id: string | null; user_name: string | null; disputed: number; held: number; spent: number; reason: string; provider_ref: string | null;
  due_at: string | null; opened_at: string; decided_at: string | null; decision_note: string | null;
  card_brand: string | null; card_last4: string | null; payment_ref: string | null; paid_at: string | null; payment_amount: number; can_decide: boolean;
};
type Data = { counts: Record<string, number>; total: number; items: Item[] };

const ST: Record<Item["status"], { label: string; tone: Tone }> = {
  open: { label: "Açık", tone: "red" }, refunded_card: { label: "Karta iade edildi", tone: "navy" },
  lost: { label: "Kaybedildi (kapatıldı)", tone: "gray" }, won: { label: "Kazanıldı (cüzdana döndü)", tone: "green" },
};
const money = (n: number) => `${new Intl.NumberFormat("tr-TR", { minimumFractionDigits: 0, maximumFractionDigits: 2 }).format(Number(n))} ₺`;
const LIMIT = 25;
type Dlg = { it: Item; outcome: "refund_card" | "lost" | "won" } | null;

export default function ChargebacksPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("open");
  const [q, setQ] = useState(""); const [qNow, setQNow] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Data | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Dlg>(null);

  const load = useCallback(async (t: string, qq: string, off: number) => {
    const r = await rpc<Data>(sb, "admin_chargebacks", { p_tab: t, p_q: qq || null, p_limit: LIMIT, p_offset: off });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb]);
  useEffect(() => { void load(tab, qNow, offset); const i = setInterval(() => void load(tab, qNow, offset), 30000); return () => clearInterval(i); }, [load, tab, qNow, offset]);
  const c = data?.counts ?? {};
  const late = (it: Item) => it.status === "open" && it.due_at && new Date(it.due_at).getTime() < Date.now();

  return (
    <>
      <PageHead title="Kart itirazları (chargeback)"
        sub="Kart sahibi bankasına itiraz ettiğinde kayıt, Ödeme ayarları > Ödemeler listesinden açılır. Üyenin cüzdanında o ödemeden duran kısım donar; harcanan kısım ücret olarak gelirde kalır (borç kaydı yok). Sonuç: karta iade, kaybedildi (kapat) ya da kazanıldı (cüzdana dön)." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOffset(0); setOk(null); }} items={[
        { key: "open", label: "Açık", count: c.open, warn: (c.open ?? 0) > 0 },
        { key: "refunded_card", label: "Karta iade", count: c.refunded_card },
        { key: "lost", label: "Kaybedildi", count: c.lost },
        { key: "won", label: "Kazanıldı", count: c.won },
        { key: "all", label: "Tümü", count: c.all },
      ]} />
      <form className="toolbar" onSubmit={(e) => { e.preventDefault(); setOffset(0); setQNow(q.trim()); }}>
        <input type="search" placeholder="İtiraz kodu (CHB-…), üye adı, kart son 4 hane ya da sağlayıcı no" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {qNow && <button type="button" className="btn btn-o" onClick={() => { setQ(""); setQNow(""); }}>Temizle</button>}
      </form>
      {!data ? <Loading /> : data.items.length === 0 ? <Empty>{tab === "open" ? "Açık itiraz yok." : "Bu sekmede kayıt yok."}</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table className="ltable ltable-auto"><thead><tr><th>İtiraz</th><th>Üye / ödeme</th><th>Tutar</th><th>Neden</th><th>Durum</th><th>İşlemler</th></tr></thead><tbody>
            {data.items.map((it) => {
              const st = ST[it.status];
              return (
                <tr key={it.id}>
                  <td><b>{it.code}</b><br /><small className="mute">{fmtDateTime(it.opened_at)}</small>
                    {it.due_at && <><br /><small style={late(it) ? { color: "#B3261E", fontWeight: 700 } : undefined} className={late(it) ? undefined : "mute"}>Son cevap: {fmtDateTime(it.due_at)}{late(it) ? " (GEÇTİ)" : ""}</small></>}</td>
                  <td>{it.user_name ?? (it.purpose === "guarantee" ? "Araç sahibi (güvence)" : "-")}<br />
                    <small className="mute">{it.card_brand ?? "Kart"} ****{it.card_last4 ?? "????"} · {money(it.payment_amount)}{it.provider === "test" ? " · TEST" : ""}</small></td>
                  <td><b>{money(it.disputed)}</b><br /><small className="mute">dondurulan {money(it.held)} · harcanan {money(it.spent)}</small></td>
                  <td style={{ whiteSpace: "normal", maxWidth: 260 }}><small>{it.reason}</small>{it.provider_ref && <><br /><small className="mute">Dosya no: {it.provider_ref}</small></>}</td>
                  <td><Badge tone={st.tone}>{st.label}</Badge>
                    {it.decided_at && <><br /><small className="mute">{fmtDateTime(it.decided_at)}</small></>}
                    {it.decision_note && <><br /><small>{it.decision_note}</small></>}</td>
                  <td><div className="row" style={{ flexWrap: "wrap", gap: 4 }}>
                    {it.can_decide && it.held > 0 && <button type="button" className="btn btn-p" onClick={() => setDlg({ it, outcome: "refund_card" })}>Karta iade et</button>}
                    {it.can_decide && <button type="button" className="btn btn-o" onClick={() => setDlg({ it, outcome: "lost" })}>Kaybedildi, kapat</button>}
                    {it.can_decide && it.held > 0 && <button type="button" className="btn btn-o" onClick={() => setDlg({ it, outcome: "won" })}>Kazanıldı, cüzdana dön</button>}
                  </div></td>
                </tr>);
            })}
          </tbody></table>
        </div>)}
      {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
      {dlg && <DecideDialog d={dlg} sb={sb} onClose={() => setDlg(null)} onDone={async (m) => { setOk(m); await load(tab, qNow, offset); }} />}
    </>
  );
}

function DecideDialog({ d, sb, onClose, onDone }: { d: NonNullable<Dlg>; sb: Sb; onClose: () => void; onDone: (m: string) => Promise<void> }) {
  const { it, outcome } = d;
  const [ref, setRef] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const title = outcome === "refund_card" ? "Karta iade et" : outcome === "lost" ? "İtiraz kaybedildi" : "İtiraz kazanıldı";
  async function go() {
    if (outcome === "refund_card" && ref.trim().length < 3) return setErr("Sağlayıcı iade numarasını (en az 3 karakter) gir.");
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_decide_chargeback", { p_id: it.id, p_outcome: outcome, p_ref: ref.trim() || null, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onDone(`${it.code}: ${title.toLowerCase()} olarak kaydedildi.`); onClose();
  }
  return (
    <Modal title={`${title} · ${it.code}`} onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy} onClick={go}>{busy ? "İşleniyor…" : "Kaydet"}</button></>}>
      {outcome === "refund_card" && <p>Dondurulan <b>{money(it.held)}</b> ödemenin yapıldığı karta ({it.card_brand ?? "Kart"} ****{it.card_last4 ?? "????"}) iade edilir. Sağlayıcı panelinde iadeyi yaptıktan sonra iade numarasını yaz. Geri alınamaz.</p>}
      {outcome === "lost" && <p>Banka itirazı kabul etti ve tutar sağlayıcıdan geri alındı: dondurulan <b>{money(it.held)}</b> kapatılır (üyeye dönmez). Geri alınamaz.</p>}
      {outcome === "won" && <p>İtiraz lehimize sonuçlandı: dondurulan <b>{money(it.held)}</b> üyenin cüzdanına geri döner. Geri alınamaz.</p>}
      {outcome === "refund_card" && <label className="fld"><span>Sağlayıcı iade numarası — zorunlu</span><input value={ref} maxLength={80} onChange={(e) => setRef(e.target.value)} /></label>}
      <label className="fld"><span>Not (isteğe bağlı)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}
