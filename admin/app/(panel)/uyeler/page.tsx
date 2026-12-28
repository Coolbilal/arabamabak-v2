"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { ACCOUNT_TYPE, fmtDateTime, fmtMoney, KIND, LISTING_STATUS, yesNo, type Tone } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Item = {
  id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified: boolean; account_type: string; status: string;
  created_at: string; company_name: string | null; short_name: string | null; corp_status: string | null; city: string | null; listing_count: number;
};
type Res = { counts: Record<string, number>; total: number; items: Item[] };
type Overview = { reminder_days: number; total: number; overdue: number; held_sales: number;
  items: { user_id: string; full_name: string | null; since: string; days: number; reason: string; internal_note: string | null; overdue: boolean }[] };
type Hist = { id: number; reason: string; internal_note: string | null; summary: Record<string, number>; suspended_at: string; suspended_by: string | null;
  released_at: string | null; released_by: string | null; release_note: string | null };
type OpenItems = { listings: { id: string; code: string; title: string | null; kind: string; status: string }[];
  auctions: { id: string; code: string; title: string | null; status: string; starts_at: string; ends_at: string; current_price: number; bid_count: number;
    confirm_deadline: string | null; role: "seller" | "last_bidder" | "seated"; seller_suspended: boolean; buyer_suspended: boolean; held: boolean }[] };
type Dlg =
  | { t: "suspend" | "release" | "note"; m: { id: string; name: string; note?: string | null } }
  | { t: "cancel" | "approve" | "reject"; auction: string; code: string };
type Detail = {
  profile: { id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified_at: string | null; account_type: string; status: string; created_at: string; city: string | null; district: string | null; address?: string | null };
  corporate: { status: string; company_name: string; short_name: string; tax_office: string; tax_no: string; rep_name: string; decision_note: string | null; decided_at: string | null; city?: string | null; district?: string | null; address?: string | null } | null;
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
  const { sb, hasAct } = useAdmin();
  const [tab, setTab] = useState("all");
  const [qInput, setQInput] = useState(""); const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [open, setOpen] = useState<string | null>(null);
  const [ov, setOv] = useState<Overview | null>(null);
  const [dlg, setDlg] = useState<Dlg | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [ver, setVer] = useState(0);
  const canSuspend = hasAct("users.suspend"); const canRelease = hasAct("users.release");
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
  const loadOv = useCallback(async () => {
    const r = await rpc<Overview>(sb, "admin_suspension_overview");
    if (!r.error) setOv(r.data);
  }, [sb]);
  useEffect(() => { void loadOv(); }, [loadOv]);
  async function done(msg: string) { setOk(msg); setVer((v) => v + 1); await Promise.all([load(), loadOv()]); }
  const days = (id: string) => ov?.items.find((x) => x.user_id === id)?.days;

  const c = res?.counts ?? {};
  const tabs = [
    { key: "all", label: "Tümü", count: c.all ?? 0 }, { key: "individual", label: "Bireysel", count: c.individual ?? 0 },
    { key: "corporate", label: "Kurumsal", count: c.corporate ?? 0 }, { key: "suspended", label: "Askıda", count: c.suspended ?? 0, warn: true },
  ];

  return (
    <>
      <PageHead title="Üyeler" sub="Üye hesaplarını ara, incele; sorun ya da yasa dışı iş şüphesinde hesabı askıya al. Kurumsal başvurular Kurumsal başvurular ekranında karara bağlanır." />
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); setOpen(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="Ad, e-posta, telefon, firma adı ya da vergi no" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {ov && (ov.overdue > 0 || ov.held_sales > 0) && (
        <Msg kind="info">
          {ov.overdue > 0 && <>⚠ {ov.overdue} hesap {ov.reminder_days} günden uzun süredir askıda. Sonuçlandırılması gerekiyor (Askıda sekmesi).<br /></>}
          {ov.held_sales > 0 && <>⚠ {ov.held_sales} satış, taraflardan biri askıda olduğu için yönetici kararı bekliyor (üyenin ayrıntısındaki “Açık işler” bölümünden karar verilir).</>}
        </Msg>)}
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
                    <td><Badge tone={st?.tone ?? "gray"}>{st?.label ?? m.status}</Badge>{m.status === "suspended" && days(m.id) != null && <><br /><small className="mute">{days(m.id)} gündür</small></>}</td>
                    <td>{m.city ?? "-"}</td>
                    <td className="num">{m.listing_count}</td>
                    <td>{fmtDateTime(m.created_at)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {canSuspend && m.status === "active" && <button type="button" className="qb qb-r" onClick={() => { setOk(null); setDlg({ t: "suspend", m: { id: m.id, name: m.full_name || m.email || "Üye" } }); }}>Askıya al</button>}
                        {canRelease && m.status === "suspended" && <button type="button" className="qb qb-g" onClick={() => { setOk(null); setDlg({ t: "release", m: { id: m.id, name: m.full_name || m.email || "Üye" } }); }}>Askıyı kaldır</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : m.id)}>{isOpen ? "▴" : "▾ Ayrıntı"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={8} style={{ background: "#F7F9FF" }}><MemberDetail key={m.id + ver} id={m.id} onDialog={(d) => { setOk(null); setDlg(d); }} /></td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      ))}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {dlg?.t === "suspend" && (
        <ConfirmDialog title={`${dlg.m.name}: hesabı askıya al`} confirmLabel="Askıya al" danger reasonLabel="Gerekçe (yalnızca yöneticiler görür)" minReason={5} onClose={() => setDlg(null)}
          text={<>
            <p>Hesap askıya alınınca <b>tüm iş ve işlemler durur</b>: ilan, teklif, masaya oturma, para yükleme ve çekme, ekspertiz talebi, oy ve mesaj. Üye giriş yapabilir ama yalnızca “hesabınız askıya alındı” uyarısını görür.</p>
            <ul style={{ margin: "4px 0 0 18px" }}>
              <li>Yayındaki ilanları hemen kalkar; başlamamış açık artırmaları iptal olur, masadakilerin bloke çözülür.</li>
              <li>Canlı açık artırması varsa açık kalır; sonra “Açık işler” bölümünden iptal edip etmeyeceğine sen karar verirsin.</li>
              <li>Masada oturuyorsa: son teklif onundaysa masada kalır, değilse masadan çıkarılır.</li>
              <li>Satıcı ya da kazanan olduğu satışlar kendiliğinden onaylanmaz, kararı sen verirsin.</li>
              <li>Hesap, sen elle kaldırana kadar askıda kalır.</li>
            </ul>
          </>}
          onConfirm={async (reason) => {
            const r = await rpc<Record<string, number>>(sb, "admin_suspend_member", { p_user: dlg.m.id, p_reason: reason, p_note: null });
            if (r.error) return r.error;
            const x = r.data ?? {};
            await done(`Hesap askıya alındı. Kalkan ilan: ${x.listings_removed ?? 0}, iptal edilen açık artırma: ${x.scheduled_auctions_cancelled ?? 0}, boşalan masa: ${x.seats_released ?? 0}, admin kararı bekleyen canlı ilan: ${x.listings_kept_live ?? 0}.`);
            return null;
          }} />)}
      {dlg?.t === "release" && (
        <ConfirmDialog title={`${dlg.m.name}: askıyı kaldır`} confirmLabel="Askıyı kaldır" reasonLabel="Not (isteğe bağlı)" onClose={() => setDlg(null)}
          text={<p>Üye işlemlerine devam edebilir. <b>Askıda kaldırılan ilanlar kendiliğinden geri gelmez</b>; üye isterse yeniden ilan verir. Bekleyen satış varsa kendiliğinden devam eder.</p>}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_release_member", { p_user: dlg.m.id, p_note: note || null });
            if (r.error) return r.error; await done("Askı kaldırıldı."); return null;
          }} />)}
      {dlg?.t === "note" && (
        <ConfirmDialog title={`${dlg.m.name}: inceleme notu`} confirmLabel="Kaydet" reasonLabel="Not (üye görmez, yalnızca yöneticiler)" onClose={() => setDlg(null)}
          text={dlg.m.note ? <p>Mevcut not: <i>{dlg.m.note}</i></p> : undefined}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_suspension_note", { p_user: dlg.m.id, p_note: note });
            if (r.error) return r.error; await done("Not kaydedildi."); return null;
          }} />)}
      {dlg?.t === "cancel" && (
        <ConfirmDialog title={`${dlg.code}: açık artırmayı iptal et`} confirmLabel="İptal et" danger reasonLabel="Gerekçe" minReason={5} onClose={() => setDlg(null)}
          text={<p>İlan kaldırılır, açık artırma iptal olur, masadakilerin bloke çözülür. Satıcı ilan ücreti iade edilmez (gerekirse finans ayrıca karar verir).</p>}
          onConfirm={async (reason) => {
            const r = await rpc(sb, "admin_suspension_cancel_auction", { p_auction: dlg.auction, p_reason: reason });
            if (r.error) return r.error; await done("Açık artırma iptal edildi."); return null;
          }} />)}
      {(dlg?.t === "approve" || dlg?.t === "reject") && (
        <ConfirmDialog title={`${dlg.code}: bekleyen satış kararı`} confirmLabel={dlg.t === "approve" ? "Satışı onayla" : "Satışı reddet"} danger={dlg.t === "reject"} reasonLabel="Gerekçe" minReason={5} onClose={() => setDlg(null)}
          text={dlg.t === "approve"
            ? <p>Satış onaylanır: kazanandan modül ücreti alınır, ilan satıldı olur. Taraflardan biri askıda olsa da işlem tamamlanır.</p>
            : <p>Satış reddedilir: tüm bloke çözülür, modül ücreti alınmaz, ilan pasife düşer.</p>}
          onConfirm={async (reason) => {
            const r = await rpc(sb, "admin_decide_held_sale", { p_auction: dlg.auction, p_approve: dlg.t === "approve", p_reason: reason });
            if (r.error) return r.error; await done(dlg.t === "approve" ? "Satış onaylandı." : "Satış reddedildi."); return null;
          }} />)}
    </>
  );
}

function MemberDetail({ id, onDialog }: { id: string; onDialog: (d: Dlg) => void }) {
  const { sb, hasAct } = useAdmin();
  const [d, setD] = useState<Detail | null>(null);
  const [hist, setHist] = useState<Hist[]>([]);
  const [items, setItems] = useState<OpenItems | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    void rpc<Detail>(sb, "admin_get_member", { p_id: id }).then((r) => r.error ? setErr(r.error) : setD(r.data));
    void rpc<Hist[]>(sb, "admin_member_suspensions", { p_user: id }).then((r) => { if (!r.error && r.data) setHist(r.data); });
    void rpc<OpenItems>(sb, "admin_member_open_items", { p_user: id }).then((r) => { if (!r.error && r.data) setItems(r.data); });
  }, [sb, id]);
  if (err) return <Msg kind="err">{err}</Msg>;
  if (!d) return <Loading />;
  const p = d.profile;
  const open = hist.find((h) => !h.released_at);
  const canNote = hasAct("users.suspension.note"); const canDecide = hasAct("auction.sale.decide"); const canCancelAuction = hasAct("auction.live.cancel");
  const ROLE: Record<string, string> = { seller: "Satıcı", last_bidder: "Son teklif sahibi", seated: "Masada" };
  const AST: Record<string, string> = { scheduled: "Başlamadı", live: "Canlı", awaiting_owner: "Satış kararı bekliyor" };
  return (
    <div className="grid2" style={{ margin: "8px 0" }}>
      {(hist.length > 0 || (items && (items.listings.length > 0 || items.auctions.length > 0) && p.status === "suspended")) && (
        <div style={{ gridColumn: "1 / -1" }}>
          {open && (
            <Msg kind="err">
              <b>Hesap askıda</b> ({fmtDateTime(open.suspended_at)}{open.suspended_by ? `, ${open.suspended_by}` : ""}). Gerekçe: {open.reason}
              {open.internal_note && <><br /><b>İnceleme notu:</b> {open.internal_note}</>}
              {canNote && <> · <button type="button" className="qb qb-o" onClick={() => onDialog({ t: "note", m: { id, name: p.full_name || "Üye", note: open.internal_note } })}>Notu düzenle</button></>}
            </Msg>)}
          {p.status === "suspended" && items && items.auctions.length > 0 && (
            <>
              <b>Açık işler (askı sürerken karar bekleyenler)</b>
              <table><thead><tr><th>İlan</th><th>Rol</th><th>Durum</th><th className="num">Güncel</th><th>Bitiş</th><th></th></tr></thead>
                <tbody>{items.auctions.map((a) => (
                  <tr key={a.id}><td>{a.code}<br /><small className="mute">{a.title}</small></td><td>{ROLE[a.role]}</td>
                    <td>{AST[a.status] ?? a.status}{a.held && <><br /><Badge tone="orange">Admin kararı bekliyor</Badge></>}</td>
                    <td className="num">{fmtMoney(a.current_price)}</td><td>{fmtDateTime(a.ends_at)}</td>
                    <td><div className="qacts">
                      {canCancelAuction && a.role === "seller" && (a.status === "scheduled" || a.status === "live") && <button type="button" className="qb qb-r" onClick={() => onDialog({ t: "cancel", auction: a.id, code: a.code })}>İptal et</button>}
                      {canDecide && a.held && <button type="button" className="qb qb-g" onClick={() => onDialog({ t: "approve", auction: a.id, code: a.code })}>Satışı onayla</button>}
                      {canDecide && a.held && <button type="button" className="qb qb-r" onClick={() => onDialog({ t: "reject", auction: a.id, code: a.code })}>Satışı reddet</button>}
                    </div></td></tr>))}</tbody></table>
              <p className="mute" style={{ margin: "4px 0 8px" }}>Yeni teklif ve masaya oturma kapalı. Canlı açık artırma, sen iptal etmedikçe bitene kadar sürer; bittikten sonra satış senin kararını bekler.</p>
            </>)}
          {hist.length > 0 && (
            <>
              <b>Askı geçmişi</b>
              <table><thead><tr><th>Askıya alındı</th><th>Kim</th><th>Gerekçe</th><th>Ne kapandı</th><th>Kaldırıldı</th></tr></thead>
                <tbody>{hist.map((h) => (
                  <tr key={h.id}><td>{fmtDateTime(h.suspended_at)}</td><td>{h.suspended_by ?? "-"}</td><td>{h.reason}</td>
                    <td><small>Kalkan ilan {h.summary.listings_removed ?? 0}, iptal açık artırma {h.summary.scheduled_auctions_cancelled ?? 0}, boşalan masa {h.summary.seats_released ?? 0}, canlı kalan {h.summary.listings_kept_live ?? 0}</small></td>
                    <td>{h.released_at ? <>{fmtDateTime(h.released_at)}<br /><small className="mute">{h.released_by ?? ""}{h.release_note ? `: ${h.release_note}` : ""}</small></> : <Badge tone="red">Hâlâ askıda</Badge>}</td></tr>))}</tbody></table>
            </>)}
        </div>)}
      <p style={{ margin: 0 }}>
        <b>Ad soyad:</b> {p.full_name || "-"}<br />
        <b>E-posta:</b> {p.email ?? "-"}<br />
        <b>Telefon:</b> {p.phone ?? "-"} {p.phone && <small className="mute">({p.phone_verified_at ? `doğrulandı ${fmtDateTime(p.phone_verified_at)}` : "doğrulanmadı"})</small>}<br />
        <b>Konum:</b> {p.city ? `${p.city}${p.district ? ` / ${p.district}` : ""}` : "-"}<br />
        <b>Açık adres:</b> {p.address || "-"}<br />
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
          <b>Firma adresi:</b> {[d.corporate.city, d.corporate.district].filter(Boolean).join(" / ") || "-"}{d.corporate.address ? ` · ${d.corporate.address}` : ""}<br />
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
