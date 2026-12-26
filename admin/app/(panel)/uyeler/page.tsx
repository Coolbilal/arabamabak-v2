"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { ACCOUNT_TYPE, fmtDateTime, fmtMoney, KIND, LISTING_STATUS, yesNo, type Tone } from "@/lib/admin/format";
import { Badge, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Item = {
  id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified: boolean; account_type: string; status: string;
  created_at: string; company_name: string | null; short_name: string | null; corp_status: string | null; city: string | null; listing_count: number;
};
type Res = { counts: Record<string, number>; total: number; items: Item[] };
type Detail = {
  profile: { id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified_at: string | null; account_type: string; status: string; created_at: string; city: string | null; district: string | null };
  corporate: { status: string; company_name: string; short_name: string; tax_office: string; tax_no: string; rep_name: string; decision_note: string | null; decided_at: string | null } | null;
  wallet: { total: number; held: number; available: number } | null; wallet_visible: boolean;
  counts: { free_listings: number; auction_listings: number; expertise: number; seats: number };
  recent_listings: { code: string; title: string | null; kind: string; status: string; created_at: string }[];
  legal: { doc: string; name: string; version: number; place: string; accepted_at: string }[];
  consents: { type: string; version: string; accepted: boolean; accepted_at: string }[];
};

const LIMIT = 25;
const STATUS: Record<string, { label: string; tone: Tone }> = { active: { label: "Aktif", tone: "green" }, suspended: { label: "Askıda", tone: "red" }, closed: { label: "Kapalı", tone: "gray" } };
const CORP: Record<string, { label: string; tone: Tone }> = { pending: { label: "Başvuru bekliyor", tone: "orange" }, approved: { label: "Onaylı", tone: "green" }, rejected: { label: "Reddedildi", tone: "red" }, suspended: { label: "Askıda", tone: "red" } };
const PLACE: Record<string, string> = { signup: "Üye olurken", listing: "İlan verirken", sit_down: "Masaya oturunca", expertise: "Ekspertiz talebinde", topup: "Para yüklerken", partner_apply: "Başvuruda" };
const CONSENT: Record<string, string> = { terms: "Üyelik sözleşmesi", kvkk: "KVKK", module_fee: "Modül ücreti", marketing: "Ticari ileti" };

export default function MembersPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("all");
  const [qInput, setQInput] = useState(""); const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [open, setOpen] = useState<string | null>(null);
  const seq = useRef(0);

  const load = useCallback(async () => {
    const my = ++seq.current;
    setBusy(true);
    const r = await rpc<Res>(sb, "admin_list_members", { p_tab: tab, p_q: q || null, p_limit: LIMIT, p_offset: offset });
    if (my !== seq.current) return;
    setBusy(false);
    if (r.error) return setErr(r.error);
    setErr(null); setRes(r.data);
  }, [sb, tab, q, offset]);
  useEffect(() => { void load(); }, [load]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "all", label: "Tümü", count: c.all ?? 0 }, { key: "individual", label: "Bireysel", count: c.individual ?? 0 },
    { key: "corporate", label: "Kurumsal", count: c.corporate ?? 0 }, { key: "suspended", label: "Askıda", count: c.suspended ?? 0, warn: true },
  ];

  return (
    <>
      <PageHead title="Üyeler" sub="Üye hesaplarını ara ve incele. İlk sürümde yalnızca okuma: askıya alma ve düzenleme yok. Kurumsal başvuruları Kurumsal başvurular ekranında karara bağlanır." />
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); setOpen(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="Ad, e-posta, telefon, firma adı ya da vergi no" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {busy && !res && <Loading />}
      {res && (res.items.length === 0 ? <Empty>Üye bulunamadı.</Empty> : (
        <div className="tcard ltable ltable-auto" style={{ opacity: busy ? 0.7 : 1 }}>
          <table>
            <thead><tr><th>Üye</th><th>İletişim</th><th>Tür</th><th>Durum</th><th>İl</th><th className="num">İlan</th><th>Kayıt</th><th></th></tr></thead>
            <tbody>{res.items.map((m) => {
              const isOpen = open === m.id; const st = STATUS[m.status];
              return (
                <Fragment key={m.id}>
                  <tr className="lmain" onClick={() => setOpen(isOpen ? null : m.id)}>
                    <td><b>{m.full_name || "(adsız)"}</b>{m.company_name && <><br /><small className="mute">{m.company_name}</small></>}</td>
                    <td>{m.email ?? "-"}<br /><small className="mute">{m.phone ?? "-"}{m.phone && (m.phone_verified ? " ✓" : " (doğrulanmadı)")}</small></td>
                    <td>{ACCOUNT_TYPE[m.account_type] ?? m.account_type}{m.corp_status && m.corp_status !== "approved" && <><br /><Badge tone={CORP[m.corp_status]?.tone ?? "gray"}>{CORP[m.corp_status]?.label ?? m.corp_status}</Badge></>}</td>
                    <td><Badge tone={st?.tone ?? "gray"}>{st?.label ?? m.status}</Badge></td>
                    <td>{m.city ?? "-"}</td>
                    <td className="num">{m.listing_count}</td>
                    <td>{fmtDateTime(m.created_at)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts"><button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : m.id)}>{isOpen ? "▴" : "▾ Ayrıntı"}</button></div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={8} style={{ background: "#F7F9FF" }}><MemberDetail id={m.id} /></td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      ))}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
    </>
  );
}

function MemberDetail({ id }: { id: string }) {
  const { sb } = useAdmin();
  const [d, setD] = useState<Detail | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => { void rpc<Detail>(sb, "admin_get_member", { p_id: id }).then((r) => r.error ? setErr(r.error) : setD(r.data)); }, [sb, id]);
  if (err) return <Msg kind="err">{err}</Msg>;
  if (!d) return <Loading />;
  const p = d.profile;
  return (
    <div className="grid2" style={{ margin: "8px 0" }}>
      <p style={{ margin: 0 }}>
        <b>Ad soyad:</b> {p.full_name || "-"}<br />
        <b>E-posta:</b> {p.email ?? "-"}<br />
        <b>Telefon:</b> {p.phone ?? "-"} {p.phone && <small className="mute">({p.phone_verified_at ? `doğrulandı ${fmtDateTime(p.phone_verified_at)}` : "doğrulanmadı"})</small>}<br />
        <b>Konum:</b> {p.city ? `${p.city}${p.district ? ` / ${p.district}` : ""}` : "-"}<br />
        <b>Kayıt:</b> {fmtDateTime(p.created_at)}<br />
        <b>Hesap:</b> {ACCOUNT_TYPE[p.account_type] ?? p.account_type} · {STATUS[p.status]?.label ?? p.status}
      </p>
      <p style={{ margin: 0 }}>
        <b>Ücretsiz ilan:</b> {d.counts.free_listings} · <b>Açık artırma ilanı:</b> {d.counts.auction_listings}<br />
        <b>Ekspertiz talebi:</b> {d.counts.expertise} · <b>Masaya oturma:</b> {d.counts.seats}<br />
        {d.wallet_visible && d.wallet
          ? <><b>Cüzdan:</b> {fmtMoney(d.wallet.total)} <small className="mute">(kullanılabilir {fmtMoney(d.wallet.available)}, bloke {fmtMoney(d.wallet.held)})</small></>
          : <span className="mute">Cüzdan bakiyesi yalnızca finans raporu yetkisi olanlara görünür.</span>}
        {d.corporate && <><br /><br /><b>Kurumsal:</b> {d.corporate.company_name} ({d.corporate.short_name}) · {CORP[d.corporate.status]?.label ?? d.corporate.status}<br />
          <b>Vergi:</b> {d.corporate.tax_office} / {d.corporate.tax_no} · <b>Yetkili:</b> {d.corporate.rep_name}<br />
          {d.corporate.decision_note && <><b>Karar notu:</b> {d.corporate.decision_note}<br /></>}
          <Link href="/kurumsal" className="mute">Kurumsal başvurular ekranına git</Link></>}
      </p>
      <div style={{ gridColumn: "1 / -1" }}>
        <b>Son ilanlar</b>
        {d.recent_listings.length === 0 ? <p className="mute" style={{ margin: "4px 0" }}>İlan yok.</p> : (
          <table><thead><tr><th>Kod</th><th>Başlık</th><th>Tür</th><th>Durum</th><th>Tarih</th></tr></thead>
            <tbody>{d.recent_listings.map((l) => <tr key={l.code}><td>{l.code}</td><td>{l.title || "-"}</td><td>{KIND[l.kind] ?? l.kind}</td>
              <td>{LISTING_STATUS[l.status]?.label ?? l.status}</td><td>{fmtDateTime(l.created_at)}</td></tr>)}</tbody></table>)}
      </div>
      <div style={{ gridColumn: "1 / -1" }}>
        <b>Kabul ettiği sözleşmeler ve onaylar</b>
        {d.legal.length + d.consents.length === 0 ? <p className="mute" style={{ margin: "4px 0" }}>Kayıt yok.</p> : (
          <table><thead><tr><th>Belge</th><th>Sürüm</th><th>Nerede</th><th>Tarih</th></tr></thead>
            <tbody>
              {d.legal.map((x) => <tr key={"l" + x.doc}><td>{x.name}</td><td>{x.version}</td><td>{PLACE[x.place] ?? x.place}</td><td>{fmtDateTime(x.accepted_at)}</td></tr>)}
              {d.consents.map((x) => <tr key={"c" + x.type}><td>{CONSENT[x.type] ?? x.type}{!x.accepted && " (geri alındı)"}</td><td>{x.version}</td><td>Üye olurken / hesap ayarı</td><td>{fmtDateTime(x.accepted_at)}</td></tr>)}
            </tbody></table>)}
        <p className="mute" style={{ margin: "4px 0 0" }}>Ticari ileti onayı: {yesNo(d.consents.find((x) => x.type === "marketing")?.accepted)}</p>
      </div>
    </div>
  );
}
