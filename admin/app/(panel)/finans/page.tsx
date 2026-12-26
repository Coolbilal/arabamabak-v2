"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Msg, PageHead, Pager } from "@/components/ui";
import { addDaysStr, fmtDay, fmtDateTime, fmtMoney, istDate } from "@/lib/admin/format";
import { downloadCsv, toCsv } from "@/lib/admin/csv";

type Day = {
  day: string; listing_fee: number; premium_fee: number; package_fee: number; expertise_fee: number; module_fee: number; refunds: number; adjustments: number;
  ledger_net: number; topup_amount: number; topup_count: number; g_received: number; g_received_n: number; g_refunded: number; g_refunded_n: number;
  g_retained: number; g_retained_n: number; total_net: number;
  // 0055 uygulanmadan gelmez; yokken 0 sayılır
  withdraw_fee?: number; withdraw_paid?: number; withdraw_paid_n?: number;
};
type Report = {
  from: string; to: string; days: Day[]; totals: Omit<Day, "day">;
  balances: { wallets_available: number; wallets_held: number; company_revenue: number; provider_clearing: number; guarantee_escrow: number; guarantee_awaiting: number; guarantee_awaiting_n: number; reconcile_problems: number; withdraw_pending?: number; withdraw_pending_n?: number };
  by_city: { city_id: number; city: string; fee: number; g_received: number; g_refunded: number; g_retained: number }[];
};
type J = { id: string; seq: number; created_at: string; type: string; description: string | null; ref_kind: string | null; moved: number; company_effect: number; wallet_name: string | null; code: string | null };

const TYPES: Record<string, string> = {
  listing_fee: "Açık artırma ilan ücreti", premium_fee: "Premium ücreti", package_fee: "Paket ücreti", expertise_fee: "Ekspertiz ücreti",
  capture: "Modül ücreti (satış onayı)", refund: "İade", adjustment: "Elle düzeltme", topup: "Cüzdan yükleme", withdraw_request: "Para iadesi talebi", withdraw_paid: "Para iadesi ödendi", withdraw_return: "Para iadesi geri döndü", hold: "Masa blokesi", release: "Bloke çözüldü",
};

const PRESETS: { label: string; get: () => [string, string] }[] = [
  { label: "Bugün", get: () => [istDate(), istDate()] },
  { label: "Dün", get: () => [addDaysStr(istDate(), -1), addDaysStr(istDate(), -1)] },
  { label: "Son 7 gün", get: () => [addDaysStr(istDate(), -6), istDate()] },
  { label: "Son 30 gün", get: () => [addDaysStr(istDate(), -29), istDate()] },
  { label: "Bu ay", get: () => [istDate().slice(0, 8) + "01", istDate()] },
];

export default function FinanceDaily() {
  const { sb, hasAct } = useAdmin();
  const [from, setFrom] = useState(addDaysStr(istDate(), -6));
  const [to, setTo] = useState(istDate());
  const [rep, setRep] = useState<Report | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [detail, setDetail] = useState<{ from: string; to: string; type: string; label: string } | null>(null);

  const load = useCallback(async (f: string, t: string) => {
    setBusy(true); setErr(null);
    const r = await rpc<Report>(sb, "finance_daily_report", { p_from: f, p_to: t });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setRep(r.data);
  }, [sb]);
  useEffect(() => { void load(from, to); /* ilk açılış */ // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function exportCsv() {
    if (!rep) return;
    const head = ["Gün", "Açık artırma ilan ücreti", "Premium", "Paket", "Ekspertiz ücreti", "Modül ücreti", "Ücret iadeleri", "Düzeltmeler", "İade işlem ücreti geliri", "Üye para iadesi ödenen (net)", "Para iadesi adedi", "Defter net gelir",
      "Güvence ücrete sayılan", "TOPLAM NET GELİR", "Cüzdan yükleme", "Yükleme adedi", "Güvence alınan", "Güvence iade edilen"];
    const rows = [...rep.days].reverse().map((d) => [d.day, d.listing_fee, d.premium_fee, d.package_fee, d.expertise_fee, d.module_fee, d.refunds, d.adjustments, d.withdraw_fee ?? 0, d.withdraw_paid ?? 0, d.withdraw_paid_n ?? 0,
      d.ledger_net, d.g_retained, d.total_net, d.topup_amount, d.topup_count, d.g_received, d.g_refunded]);
    await rpc(sb, "finance_log_export", { p_what: "daily", p_from: rep.from, p_to: rep.to, p_rows: rows.length });
    downloadCsv(`gunluk-gelir-${rep.from}-${rep.to}.csv`, toCsv(head, rows));
  }

  const t = rep?.totals;
  return (
    <>
      <PageHead title="Günlük gelir ve para trafiği" sub="Defter gelirleri türüne göre. Güvence bedeli gelire karışmaz: emanet olarak ayrı izlenir; yalnızca ekspertiz ücretine sayılan kısım gelire geçer. Günler İstanbul saatine göredir."
        right={hasAct("finance.report.export") && rep ? <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button> : null} />
      {err && <Msg kind="err">{err}</Msg>}
      <form className="card" onSubmit={(e) => { e.preventDefault(); void load(from, to); }}>
        <div className="row" style={{ flexWrap: "wrap", gap: 8, alignItems: "end" }}>
          <label className="fld"><span>Başlangıç</span><input type="date" value={from} max={to} onChange={(e) => setFrom(e.target.value)} /></label>
          <label className="fld"><span>Bitiş</span><input type="date" value={to} min={from} onChange={(e) => setTo(e.target.value)} /></label>
          <button type="submit" className="btn btn-p" disabled={busy}>Göster</button>
          {PRESETS.map((p) => (
            <button key={p.label} type="button" className="btn btn-o" onClick={() => { const [a, b] = p.get(); setFrom(a); setTo(b); void load(a, b); }}>{p.label}</button>))}
        </div>
        <small className="mute">En çok 93 günlük aralık seçilebilir.</small>
      </form>

      {!rep ? (busy ? <Loading /> : null) : (
        <>
          <section className="cards" aria-label="Toplamlar">
            <div className="card stat"><span>TOPLAM NET GELİR</span><b className="num">{fmtMoney(t?.total_net)}</b><small className="mute">defter geliri + ücrete sayılan güvence</small></div>
            <div className="card stat"><span>Ekspertiz ücreti</span><b className="num">{fmtMoney(t?.expertise_fee)}</b></div>
            <div className="card stat"><span>Açık artırma ilan ücreti</span><b className="num">{fmtMoney(t?.listing_fee)}</b></div>
            <div className="card stat"><span>Modül ücreti</span><b className="num">{fmtMoney(t?.module_fee)}</b></div>
            <div className="card stat"><span>Premium + paket</span><b className="num">{fmtMoney((t?.premium_fee ?? 0) + (t?.package_fee ?? 0))}</b></div>
            <div className="card stat"><span>Ücret iadeleri</span><b className="num">{fmtMoney(t?.refunds)}</b><small className="mute">şirket gelirinden yapılan (ekspertiz vb.)</small></div>
            <div className="card stat"><span>Üye para iadesi (ödenen)</span><b className="num">{fmtMoney(t?.withdraw_paid ?? 0)}</b><small className="mute">{t?.withdraw_paid_n ?? 0} işlem · cüzdandan bankaya, gider değil</small></div>
            <div className="card stat"><span>İade işlem ücreti</span><b className="num">{fmtMoney(t?.withdraw_fee ?? 0)}</b><small className="mute">gelire dahil</small></div>
            <div className="card stat"><span>Cüzdan yükleme (para girişi)</span><b className="num">{fmtMoney(t?.topup_amount)}</b><small className="mute">{t?.topup_count} işlem</small></div>
            <div className="card stat"><span>Güvence alınan</span><b className="num">{fmtMoney(t?.g_received)}</b><small className="mute">{t?.g_received_n} adet · gelir değil</small></div>
          </section>

          <section className="card" aria-label="Anlık bakiyeler">
            <h2>Şu anki bakiyeler (seçilen aralıktan bağımsız)</h2>
            <div className="cards">
              <div className="stat"><span>Emanet güvence bedeli</span><b className="num">{fmtMoney(rep.balances.guarantee_escrow)}</b><small className="mute">şirkette duran, araç sahibine ait ya da karar bekleyen</small></div>
              <div className="stat"><span>Henüz yatırılmamış güvence</span><b className="num">{fmtMoney(rep.balances.guarantee_awaiting)}</b><small className="mute">{rep.balances.guarantee_awaiting_n} talep bekliyor</small></div>
              <div className="stat"><span>Üye cüzdanları (kullanılabilir)</span><b className="num">{fmtMoney(rep.balances.wallets_available)}</b></div>
              <div className="stat"><span>Bekleyen para iadeleri</span><b className="num">{fmtMoney(rep.balances.withdraw_pending ?? 0)}</b><small className="mute">{rep.balances.withdraw_pending_n ?? 0} talep · cüzdandan ayrıldı, ödenmedi</small></div>
              <div className="stat"><span>Bloke edilen</span><b className="num">{fmtMoney(rep.balances.wallets_held)}</b></div>
              <div className="stat"><span>Toplam şirket geliri (defter)</span><b className="num">{fmtMoney(rep.balances.company_revenue)}</b></div>
              <div className={"stat" + (rep.balances.reconcile_problems > 0 ? " warn" : "")}><span>Tutarlılık kontrolü</span>
                <b className="num">{rep.balances.reconcile_problems === 0 ? "Sorun yok" : `${rep.balances.reconcile_problems} sorun`}</b></div>
            </div>
          </section>

          <section className="card" aria-label="Günlük tablo">
            <h2>Gün gün</h2>
            <div style={{ overflowX: "auto" }}>
              <table><thead><tr><th>Gün</th><th>Ekspertiz</th><th>Açık art. ilan</th><th>Modül</th><th>Premium+paket</th><th>Ücret iadesi</th><th>Düzeltme</th><th>Üye para iadesi (net) / ücret</th><th>Güvence (ücrete sayılan)</th><th>TOPLAM NET</th><th>Cüzdan yükleme</th><th>Güvence alınan / iade</th><th /></tr></thead>
                <tbody>
                  {rep.days.map((d) => (
                    <tr key={d.day}>
                      <td><b>{fmtDay(d.day + "T12:00:00+03:00")}</b></td>
                      <td>{fmtMoney(d.expertise_fee)}</td><td>{fmtMoney(d.listing_fee)}</td><td>{fmtMoney(d.module_fee)}</td>
                      <td>{fmtMoney(d.premium_fee + d.package_fee)}</td><td>{fmtMoney(d.refunds)}</td><td>{fmtMoney(d.adjustments)}</td>
                      <td>{fmtMoney(d.withdraw_paid ?? 0)} / {fmtMoney(d.withdraw_fee ?? 0)}<br /><small className="mute">{d.withdraw_paid_n ?? 0} işlem</small></td>
                      <td>{fmtMoney(d.g_retained)}</td><td><b>{fmtMoney(d.total_net)}</b></td>
                      <td>{fmtMoney(d.topup_amount)}<br /><small className="mute">{d.topup_count} işlem</small></td>
                      <td>{fmtMoney(d.g_received)} / {fmtMoney(d.g_refunded)}</td>
                      <td><button type="button" className="btn btn-o" onClick={() => setDetail({ from: d.day, to: d.day, type: "", label: fmtDay(d.day + "T12:00:00+03:00") })}>İşlemler</button></td>
                    </tr>))}
                </tbody></table>
            </div>
            <div className="row" style={{ marginTop: 8, flexWrap: "wrap" }}>
              <small className="mute">Tüm aralığın işlemleri:</small>
              <button type="button" className="btn btn-o" onClick={() => setDetail({ from: rep.from, to: rep.to, type: "", label: "Seçilen aralık" })}>Hepsini listele</button>
              {Object.entries(TYPES).filter(([k]) => !["hold", "release"].includes(k)).map(([k, v]) => (
                <button key={k} type="button" className="qb qb-o" onClick={() => setDetail({ from: rep.from, to: rep.to, type: k, label: v })}>{v}</button>))}
            </div>
          </section>

          <section className="card" aria-label="İllere göre ekspertiz">
            <h2>Ekspertiz: illere göre</h2>
            {rep.by_city.length === 0 ? <Empty>Bu aralıkta ekspertiz hareketi yok.</Empty> : (
              <table><thead><tr><th>İl</th><th>Net ekspertiz ücreti</th><th>Güvence alınan</th><th>Güvence iade edilen</th><th>Ücrete sayılan güvence</th></tr></thead>
                <tbody>{rep.by_city.map((c) => (
                  <tr key={c.city_id}><td>{c.city}</td><td>{fmtMoney(c.fee)}</td><td>{fmtMoney(c.g_received)}</td><td>{fmtMoney(c.g_refunded)}</td><td>{fmtMoney(c.g_retained)}</td></tr>))}</tbody></table>)}
          </section>
        </>
      )}
      {detail && <JournalDialog {...detail} onClose={() => setDetail(null)} />}
    </>
  );
}

function JournalDialog({ from, to, type, label, onClose }: { from: string; to: string; type: string; label: string; onClose: () => void }) {
  const { sb, hasAct } = useAdmin();
  const LIMIT = 50;
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<{ total: number; items: J[] } | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const load = useCallback(async (off: number, qq: string) => {
    const r = await rpc<{ total: number; items: J[] }>(sb, "finance_journals", { p_from: from, p_to: to, p_type: type || null, p_q: qq.trim() || null, p_limit: LIMIT, p_offset: off });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, from, to, type]);
  useEffect(() => { void load(0, ""); }, [load]);

  async function exportCsv() {
    const r = await rpc<{ total: number; items: J[] }>(sb, "finance_journals", { p_from: from, p_to: to, p_type: type || null, p_q: q.trim() || null, p_limit: 200, p_offset: 0 });
    if (r.error || !r.data) return setErr(r.error);
    const rows = r.data.items.map((j) => [j.seq, fmtDateTime(j.created_at), TYPES[j.type] ?? j.type, j.code ?? "", j.wallet_name ?? "", j.description ?? "", j.moved, j.company_effect]);
    await rpc(sb, "finance_log_export", { p_what: "journals", p_from: from, p_to: to, p_rows: rows.length });
    downloadCsv(`islemler-${from}-${to}.csv`, toCsv(["No", "Zaman", "Tür", "Kod", "Üye", "Açıklama", "Hareket eden tutar", "Şirkete etkisi"], rows));
  }

  return (
    <div className="modal" role="dialog" aria-modal="true" aria-label="Defter işlemleri" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose(); }}>
      <div className="modalbox wide">
        <div className="modalhead"><h2>İşlemler: {label}{type ? ` · ${TYPES[type] ?? type}` : ""}</h2><button type="button" className="x" aria-label="Kapat" onClick={onClose}>✕</button></div>
        <div className="modalbody">
          {err && <Msg kind="err">{err}</Msg>}
          <form className="toolbar" onSubmit={(e) => { e.preventDefault(); setOffset(0); void load(0, q); }}>
            <input placeholder="Talep kodu, ilan kodu, üye adı ya da açıklama" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
            <button type="submit" className="btn btn-o">Ara</button>
            {hasAct("finance.report.export") && <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV (ilk 200)</button>}
          </form>
          {!data ? <Loading /> : data.items.length === 0 ? <Empty>İşlem yok.</Empty> : (
            <div style={{ overflowX: "auto" }}><table><thead><tr><th>No</th><th>Zaman</th><th>Tür</th><th>Kod</th><th>Üye</th><th>Tutar</th><th>Şirkete etkisi</th></tr></thead><tbody>
              {data.items.map((j) => (
                <tr key={j.id}><td>{j.seq}</td><td>{fmtDateTime(j.created_at)}</td><td><Badge tone={j.type === "refund" ? "red" : "navy"}>{TYPES[j.type] ?? j.type}</Badge></td>
                  <td>{j.code ?? "-"}</td><td>{j.wallet_name ?? "-"}</td><td>{fmtMoney(j.moved)}</td><td>{fmtMoney(j.company_effect)}</td></tr>))}
            </tbody></table></div>)}
          {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={(o) => { setOffset(o); void load(o, q); }} />}
        </div>
      </div>
    </div>
  );
}
