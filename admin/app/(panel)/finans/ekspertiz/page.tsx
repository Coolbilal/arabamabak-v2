"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Msg, PageHead, Pager } from "@/components/ui";
import { addDaysStr, fmtDay, fmtDateTime, fmtMoney, istDate, type Tone } from "@/lib/admin/format";
import { downloadCsv, toCsv } from "@/lib/admin/csv";
import { ReceiptBadge, openReceipt, type Receipt } from "@/components/ReceiptTools";
import { ReceiptRequestDialog } from "@/components/ReceiptRequest";

type Day = { day: string; fee: number; fee_n: number; refund: number; fee_net: number; g_received: number; g_received_n: number; g_refunded: number; g_refunded_n: number; g_retained: number; g_retained_n: number };
type Item = {
  request_id: string; code: string; created_at: string; request_status: string; city: string; fee: number; refunded: number;
  g_amount: number | null; g_status: string | null; received_at: string | null; refund_done_at: string | null; settled_at: string | null; outcome: string | null;
  receipt_in: Receipt | null; receipt_refund: Receipt | null; can_request: boolean; can_download: boolean;
};
type Rep = { from: string; to: string; days: Day[]; totals: Omit<Day, "day">; total: number; items: Item[] };

const G: Record<string, { label: string; tone: Tone }> = {
  awaiting: { label: "Yatırım bekliyor", tone: "yellow" }, received: { label: "Yatırıldı", tone: "green" }, refund_due: { label: "İade bekliyor", tone: "orange" },
  refunded: { label: "İade edildi", tone: "navy" }, retained: { label: "Ücrete sayıldı", tone: "blue" }, closed: { label: "Kapandı", tone: "gray" },
};
const LIMIT = 25;
const PRESETS: { label: string; get: () => [string, string] }[] = [
  { label: "Bugün", get: () => [istDate(), istDate()] },
  { label: "Dün", get: () => [addDaysStr(istDate(), -1), addDaysStr(istDate(), -1)] },
  { label: "Son 7 gün", get: () => [addDaysStr(istDate(), -6), istDate()] },
  { label: "Son 30 gün", get: () => [addDaysStr(istDate(), -29), istDate()] },
  { label: "Bu ay", get: () => [istDate().slice(0, 8) + "01", istDate()] },
];

// CEO / il yöneticisi: yalnızca kendi sorumluluk illerindeki ekspertiz ücretleri ve güvence bedelleri. İller sunucuda süzülür.
export default function ExpertiseFinance() {
  const { sb, hasAct } = useAdmin();
  const [from, setFrom] = useState(istDate());
  const [to, setTo] = useState(istDate());
  const [offset, setOffset] = useState(0);
  const [rep, setRep] = useState<Rep | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [ask, setAsk] = useState<Item | null>(null);

  const load = useCallback(async (f: string, t: string, off: number) => {
    setBusy(true); setErr(null);
    const r = await rpc<Rep>(sb, "expertise_finance_report", { p_from: f, p_to: t, p_limit: LIMIT, p_offset: off });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setRep(r.data);
  }, [sb]);
  useEffect(() => { void load(from, to, 0); /* ilk açılış */ // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function exportCsv() {
    if (!rep) return;
    const head = ["Gün", "Ekspertiz ücreti", "Adet", "İade", "Net ücret", "Güvence alınan", "Güvence iade edilen", "Ücrete sayılan güvence"];
    const rows = [...rep.days].reverse().map((d) => [d.day, d.fee, d.fee_n, d.refund, d.fee_net, d.g_received, d.g_refunded, d.g_retained]);
    await rpc(sb, "finance_log_export", { p_what: "expertise_report", p_from: rep.from, p_to: rep.to, p_rows: rows.length });
    downloadCsv(`ekspertiz-ucret-${rep.from}-${rep.to}.csv`, toCsv(head, rows));
  }
  async function dl(it: Item, kind: string) { const e = await openReceipt(sb, it.request_id, kind); if (e) setErr(e); }
  const t = rep?.totals;

  return (
    <>
      <PageHead title="Ekspertiz ücret ve güvence bedelleri" sub="Yalnızca sorumlu olduğun illerdeki talepler. Güvence bedeli şirket geliri değildir; ekspertiz ücretine sayılan kısım hariç araç sahibine iade edilir."
        right={hasAct("expertise.finance.view") && rep ? <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button> : null} />
      {err && <Msg kind="err">{err}</Msg>}
      <form className="card" onSubmit={(e) => { e.preventDefault(); setOffset(0); void load(from, to, 0); }}>
        <div className="row" style={{ flexWrap: "wrap", gap: 8, alignItems: "end" }}>
          <label className="fld"><span>Başlangıç</span><input type="date" value={from} max={to} onChange={(e) => setFrom(e.target.value)} /></label>
          <label className="fld"><span>Bitiş</span><input type="date" value={to} min={from} onChange={(e) => setTo(e.target.value)} /></label>
          <button type="submit" className="btn btn-p" disabled={busy}>Göster</button>
          {PRESETS.map((p) => (
            <button key={p.label} type="button" className="btn btn-o" onClick={() => { const [a, b] = p.get(); setFrom(a); setTo(b); setOffset(0); void load(a, b, 0); }}>{p.label}</button>))}
        </div>
        <small className="mute">En çok 93 günlük aralık. Günler İstanbul saatine göredir.</small>
      </form>

      {!rep ? (busy ? <Loading /> : null) : (
        <>
          <section className="cards" aria-label="Toplamlar">
            <div className="card stat"><span>Net ekspertiz ücreti</span><b className="num">{fmtMoney(t?.fee_net)}</b><small className="mute">{t?.fee_n} talep · iade {fmtMoney(t?.refund)}</small></div>
            <div className="card stat"><span>Alınan güvence bedeli</span><b className="num">{fmtMoney(t?.g_received)}</b><small className="mute">{t?.g_received_n} adet</small></div>
            <div className="card stat"><span>İade edilen güvence</span><b className="num">{fmtMoney(t?.g_refunded)}</b><small className="mute">{t?.g_refunded_n} adet</small></div>
            <div className="card stat"><span>Ücrete sayılan güvence</span><b className="num">{fmtMoney(t?.g_retained)}</b><small className="mute">{t?.g_retained_n} adet</small></div>
          </section>

          <section className="card" aria-label="Günlük tablo">
            <h2>Gün gün</h2>
            <div style={{ overflowX: "auto" }}><table><thead><tr><th>Gün</th><th>Ekspertiz ücreti</th><th>İade</th><th>Net</th><th>Güvence alınan</th><th>Güvence iade</th><th>Ücrete sayılan</th></tr></thead><tbody>
              {rep.days.map((d) => (
                <tr key={d.day}><td><b>{fmtDay(d.day + "T12:00:00+03:00")}</b></td><td>{fmtMoney(d.fee)} <small className="mute">({d.fee_n})</small></td><td>{fmtMoney(d.refund)}</td>
                  <td><b>{fmtMoney(d.fee_net)}</b></td><td>{fmtMoney(d.g_received)} <small className="mute">({d.g_received_n})</small></td>
                  <td>{fmtMoney(d.g_refunded)}</td><td>{fmtMoney(d.g_retained)}</td></tr>))}
            </tbody></table></div>
          </section>

          <section className="card" aria-label="Talepler">
            <h2>Bu aralıkta hareketi olan talepler</h2>
            {rep.items.length === 0 ? <Empty>Bu aralıkta talep yok.</Empty> : (
              <div style={{ overflowX: "auto" }}><table><thead><tr><th>Talep</th><th>Ücret</th><th>Güvence</th><th>Dekont</th><th /></tr></thead><tbody>
                {rep.items.map((it) => {
                  const g = it.g_status ? G[it.g_status] : null;
                  return (
                    <tr key={it.request_id}>
                      <td><b>{it.code}</b><br /><small className="mute">{it.city} · {fmtDateTime(it.created_at)}</small></td>
                      <td>{fmtMoney(it.fee)}{it.refunded > 0 && <><br /><small className="mute">iade {fmtMoney(it.refunded)}</small></>}</td>
                      <td>{it.g_amount != null ? <>{fmtMoney(it.g_amount)}<br />{g && <Badge tone={g.tone}>{g.label}</Badge>}</> : <span className="mute">Yok</span>}</td>
                      <td><ReceiptBadge r={it.receipt_in} label="Yatırma" />{it.receipt_refund && <><br /><ReceiptBadge r={it.receipt_refund} label="İade" /></>}</td>
                      <td><div className="row" style={{ flexWrap: "wrap", gap: 4 }}>
                        {it.receipt_in?.status === "uploaded" && it.can_download && <button type="button" className="btn btn-o" onClick={() => void dl(it, "guarantee_in")}>Dekontu indir</button>}
                        {it.receipt_refund?.status === "uploaded" && it.can_download && <button type="button" className="btn btn-o" onClick={() => void dl(it, "guarantee_refund")}>İade dekontunu indir</button>}
                        {it.g_amount != null && it.can_request && <button type="button" className="btn btn-o" onClick={() => setAsk(it)}>Dekont iste</button>}
                      </div></td>
                    </tr>);
                })}
              </tbody></table></div>)}
            <Pager total={rep.total} limit={LIMIT} offset={offset} onChange={(o) => { setOffset(o); void load(from, to, o); }} />
          </section>
        </>
      )}
      {ask && <ReceiptRequestDialog id={ask.request_id} code={ask.code} onClose={() => { setAsk(null); void load(from, to, offset); }} />}
    </>
  );
}
