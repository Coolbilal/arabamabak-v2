"use client";
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtDateTime, fmtMoney, photoUrl } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Item = {
  id: string; listing_no: number; public_code: string; title: string | null; price: number | null; votes: number; threshold: number;
  tab: string; offer_status: string | null; reached_at: string | null; notified_at: string | null; expires_at: string | null;
  reminder_count: number | null; last_reminder_at: string | null; responded_at: string | null; sent_by: string | null; cancel_reason: string | null;
  owner_name: string | null; brand: string | null; model: string | null; model_year: number | null; city: string | null; thumb: string | null;
  listing_status: string;
};
type Res = { total: number; counts: Record<string, number>; threshold: number; items: Item[] };
type Voter = { name: string | null; email: string | null; voted_at: string; member_since: string; member_days: number; votes_last_day: number };
const LIMIT = 25;
type Act = { kind: "cancel" | "voters"; item: Item };

export default function VotesPage() {
  const { sb, hasAct } = useAdmin();
  const canOffer = hasAct("free_listing.vote.send_offer"); const canRemind = hasAct("free_listing.vote.remind"); const canCancel = hasAct("free_listing.vote.cancel"); const canVoters = hasAct("free_listing.vote.voters");
  const [tab, setTab] = useState("notified");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [ver, setVer] = useState(0);
  const [act, setAct] = useState<Act | null>(null);
  const [voters, setVoters] = useState<Voter[] | null>(null);
  const [vErr, setVErr] = useState<string | null>(null);
  const [rowBusy, setRowBusy] = useState<string | null>(null);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    rpc<Res>(sb, "admin_list_votes", { p_tab: tab, p_q: q || null, p_limit: LIMIT, p_offset: offset }).then((r) => {
      if (my !== seq.current) return;
      setBusy(false);
      if (r.error) { setErr(r.error); return; }
      setErr(null); setRes(r.data);
    });
  }, [sb, tab, q, offset, ver]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "notified", label: "Yanıt bekleyen", count: c.notified ?? 0, warn: true },
    { key: "ready", label: "Eşiği geçti, teklif gitmedi", count: c.ready ?? 0, warn: true },
    { key: "collecting", label: "Oy toplayan", count: c.collecting ?? 0 },
    { key: "accepted", label: "Kabul edilen", count: c.accepted ?? 0 },
    { key: "declined", label: "Reddedilen", count: c.declined ?? 0 },
    { key: "expired", label: "Süresi dolan", count: c.expired ?? 0 },
    { key: "cancelled", label: "İptal edilen", count: c.cancelled ?? 0 },
  ];
  const change = (fn: () => void) => { fn(); setOffset(0); setOk(null); };

  async function run(it: Item, fn: string, okMsg: string) {
    setRowBusy(it.id); setErr(null); setOk(null);
    const r = await rpc(sb, fn, { p_listing: it.id });
    setRowBusy(null);
    if (r.error) { setErr(r.error); return; }
    setOk(okMsg); setVer((v) => v + 1);
  }
  async function showVoters(it: Item) {
    setAct({ kind: "voters", item: it }); setVoters(null); setVErr(null);
    const r = await rpc<Voter[]>(sb, "admin_vote_voters", { p_listing: it.id });
    if (r.error) setVErr(r.error); else setVoters(r.data ?? []);
  }

  return (
    <>
      <PageHead title="Açık artırmaya çıkar oyları"
        sub={`Ücretsiz ilanlar ${res?.threshold ?? "…"} oya ulaşınca sahibine "açık artırmaya çıkarmak ister misiniz?" teklifi kendiliğinden gider. Buradan izleyebilir, hatırlatabilir ya da teklifi iptal edebilirsiniz.`} />
      <Tabs items={tabs} value={tab} onChange={(k) => change(() => setTab(k))} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); change(() => setQ(qInput.trim())); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="İlan no, ILN kodu, başlık, ilan sahibi adı ya da e-postası" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); change(() => setQ("")); }}>Aramayı temizle</button>}
      </form>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>{q ? "Aramaya uyan kayıt yok." : "Bu sekmede kayıt yok."}</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <colgroup><col style={{ width: 56 }} /><col style={{ width: 122 }} /><col /><col className="c-city" style={{ width: 78 }} /><col className="c-own" style={{ width: 130 }} /><col style={{ width: 150 }} /><col style={{ width: 210 }} /><col style={{ width: 270 }} /></colgroup>
            <thead><tr><th></th><th>İlan</th><th>Araç</th><th className="c-city">İl</th><th className="c-own">İlan sahibi</th><th>Oy</th><th>Teklif</th><th>İşlemler</th></tr></thead>
            <tbody>
              {res.items.map((i) => {
                const url = photoUrl(i.thumb);
                const pct = Math.min(100, Math.round((i.votes / Math.max(i.threshold, 1)) * 100));
                const car = [i.brand, i.model].filter(Boolean).join(" ");
                const waiting = i.tab === "notified";
                return (
                  <tr key={i.id} className="lmain">
                    <td>{url ? <img className="lthumb" src={url} alt="" loading="lazy" /> : <span className="lthumb none">—</span>}</td>
                    <td title={`${i.title || "(başlıksız)"} · İlan no ${i.listing_no}`}><span className="kchip k-free">Ü</span><b>{i.public_code}</b></td>
                    <td title={i.title ?? ""}><b>{car || i.title || "(başlıksız)"}</b>{i.model_year && <span className="mute"> {i.model_year}</span>} <span className="mute">{fmtMoney(i.price)}</span></td>
                    <td className="c-city">{i.city ?? "-"}</td>
                    <td className="c-own" title={i.owner_name ?? ""}>{i.owner_name ?? "-"}</td>
                    <td>
                      <div className="votebar" role="progressbar" aria-valuenow={i.votes} aria-valuemax={i.threshold} aria-label="Oy durumu"><span style={{ width: pct + "%" }} /></div>
                      <small><b>{i.votes}</b> / {i.threshold} oy</small>
                    </td>
                    <td className="c-st">
                      {i.offer_status == null && (i.tab === "ready" ? <Badge tone="orange">Teklif gitmedi</Badge> : <small className="mute">Eşik bekleniyor</small>)}
                      {i.offer_status != null && (
                        <small>
                          {i.sent_by === "Sistem" ? "Sistem gönderdi" : `${i.sent_by} gönderdi`}<br />
                          {fmtDateTime(i.notified_at)}
                          {waiting && <><br /><span className="mute">Son gün: {fmtDateTime(i.expires_at)}</span></>}
                          {(i.reminder_count ?? 0) > 0 && <><br /><span className="mute">{i.reminder_count} hatırlatma</span></>}
                          {i.tab === "cancelled" && i.cancel_reason && <><br /><span className="mute" title={i.cancel_reason}>{i.cancel_reason.slice(0, 40)}</span></>}
                          {(i.tab === "accepted" || i.tab === "declined") && <><br /><span className="mute">Yanıt: {fmtDateTime(i.responded_at)}</span></>}
                        </small>
                      )}
                    </td>
                    <td className="c-act">
                      <div className="qacts">
                        {canOffer && i.tab === "ready" && (
                          <button type="button" className="qb qb-g" disabled={rowBusy === i.id} onClick={() => run(i, "admin_vote_send_offer", "Teklif ilan sahibine gönderildi.")}>📨 Teklif gönder</button>
                        )}
                        {canRemind && waiting && (
                          <button type="button" className="qb qb-n" disabled={rowBusy === i.id} onClick={() => run(i, "admin_vote_remind", "Hatırlatma gönderildi.")}>🔔 Hatırlat</button>
                        )}
                        {canCancel && waiting && (
                          <button type="button" className="qb qb-r" onClick={() => setAct({ kind: "cancel", item: i })}>İptal</button>
                        )}
                        {canVoters && <button type="button" className="qb qb-o" onClick={() => showVoters(i)}>Oy verenler</button>}
                        <Link className="qb qb-o qb-open" href={`/ilanlar/${i.id}`} aria-label="İlanı aç">Aç ↗</Link>
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {act?.kind === "cancel" && (
        <ConfirmDialog title="Teklifi iptal et" danger confirmLabel="Teklifi iptal et" reasonLabel="İptal gerekçesi" minReason={5}
          text={<p>İlan sahibi bu teklifi artık kabul edemez. İlanın kendisi ücretsiz olarak yayında kalır. Gerekçe kayda geçer.</p>}
          onClose={() => setAct(null)}
          onConfirm={async (reason) => {
            const r = await rpc(sb, "admin_vote_cancel", { p_listing: act.item.id, p_reason: reason });
            if (r.error) return r.error;
            setOk("Teklif iptal edildi."); setVer((v) => v + 1); return null;
          }} />
      )}
      {act?.kind === "voters" && (
        <Modal title={`Oy verenler · ${act.item.public_code}`} wide onClose={() => setAct(null)}
          footer={<button type="button" className="btn btn-o" onClick={() => setAct(null)}>Kapat</button>}>
          <p className="mute">Bu pencerenin her açılışı denetim kaydına yazılır. Kısa sürede açılmış, çok oy veren hesaplar şüpheli olabilir.</p>
          {vErr && <Msg kind="err">{vErr}</Msg>}
          {!voters && !vErr && <Loading />}
          {voters && (
            <table>
              <thead><tr><th>Üye</th><th>E-posta</th><th>Oy zamanı</th><th>Üyelik süresi</th><th>O saatte 24 sa. oy</th></tr></thead>
              <tbody>
                {voters.map((v, n) => (
                  <tr key={n}>
                    <td>{v.name ?? "-"}</td><td>{v.email ?? "-"}</td><td>{fmtDateTime(v.voted_at)}</td>
                    <td>{v.member_days < 1 ? <Badge tone="orange">Oy günü açıldı</Badge> : `${v.member_days} gün önce`}</td>
                    <td>{v.votes_last_day >= 10 ? <Badge tone="orange">{v.votes_last_day}</Badge> : v.votes_last_day}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Modal>
      )}
    </>
  );
}
