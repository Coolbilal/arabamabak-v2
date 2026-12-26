"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { addDaysStr, fmtDateTime, fmtMoney, istDate, type Tone } from "@/lib/admin/format";
import { DateChips, KV, downloadCsv, useDebounced } from "@/components/RecordParts";

type Sum = { wallets: number; with_balance: number; total: number; held: number; available: number; payout_pending: number };
type W = { user_id: string; full_name: string | null; email: string | null; phone: string | null; status: string; account_type: string;
  total: number; held: number; available: number; last_at: string | null };
type WList = { summary: Sum; total: number; items: W[] };
type Mv = { journal_id: string; created_at: string; type: string; description: string | null; ref_kind: string | null; ref_id: string | null; code: string | null;
  delta_available: number; delta_held: number; available_before: number; available_after: number; held_before: number; held_after: number };
type Detail = { member: { id: string; full_name: string | null; email: string | null; phone: string | null; status: string; account_type: string };
  balance: { total: number; held: number; available: number };
  holds: { id: string; amount: number; created_at: string; code: string | null }[];
  pending: { withdraw_count: number; withdraw_amount: number; topup_count: number; topup_amount: number };
  total: number; items: Mv[] };
type J = { journal_id: string; created_at: string; type: string; description: string | null; user_id: string; full_name: string | null; code: string | null;
  delta_available: number; delta_held: number };
type SysItem = { journal_id: string; created_at: string; type: string; description: string | null; code: string | null; delta: number; before: number; after: number };
type Sys = { accounts: { kind: string; total: number }[]; total: number; items: SysItem[] };

const TYPE: Record<string, string> = {
  topup: "Para yükleme", hold: "Masa blokesi", release: "Bloke çözüldü", capture: "Bloke tahsil edildi (modül ücreti)",
  listing_fee: "İlan ücreti", premium_fee: "Premium ücreti", package_fee: "Paket ücreti", expertise_fee: "Ekspertiz ücreti",
  refund: "İade", adjustment: "Düzeltme", withdraw_request: "Para iadesi talebi", withdraw_paid: "Para iadesi ödendi", withdraw_return: "Para iadesi cüzdana döndü",
};
const KINDS: Record<string, string> = { company_revenue: "Şirket geliri", provider_clearing: "Ödeme sağlayıcı (para şirket hesabında)", payout_pending: "İade bekleyen" };
const ST: Record<string, { label: string; tone: Tone }> = { active: { label: "Aktif", tone: "green" }, suspended: { label: "Askıda", tone: "red" }, closed: { label: "Kapalı", tone: "gray" } };
const signed = (n: number) => (n > 0 ? "+" : n < 0 ? "−" : "") + fmtMoney(Math.abs(n));
const tone = (n: number) => (n > 0 ? "var(--green, #1B7F3B)" : n < 0 ? "var(--red, #B3261E)" : undefined);
const LIMIT = 25;
const MV_LIMIT = 50;

export default function WalletsPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("wallets");
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);

  return (
    <>
      <PageHead title="Cüzdan ve hareketler"
        sub="Üyelerin cüzdan bakiyeleri, blokeleri ve defter hareketleri. Yalnızca okunur: bakiye buradan değiştirilemez. Her cüzdan açılışı ve CSV indirme denetim kaydına yazılır." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setErr(null); setOk(null); }} items={[
        { key: "wallets", label: "Üye cüzdanları" }, { key: "journals", label: "Tüm hareketler" }, { key: "system", label: "Sistem hesapları" },
      ]} />
      {tab === "wallets" && <WalletsTab sb={sb} setErr={setErr} setOk={setOk} />}
      {tab === "journals" && <JournalsTab sb={sb} setErr={setErr} setOk={setOk} />}
      {tab === "system" && <SystemTab sb={sb} setErr={setErr} setOk={setOk} />}
    </>
  );
}

type Props = { sb: ReturnType<typeof useAdmin>["sb"]; setErr: (s: string | null) => void; setOk: (s: string | null) => void };

function WalletsTab({ sb, setErr, setOk }: Props) {
  const [q, setQ] = useState("");
  const qd = useDebounced(q.trim());
  const [sort, setSort] = useState("balance");
  const [onlyBal, setOnlyBal] = useState(false);
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<WList | null>(null);
  const [open, setOpen] = useState<string | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<WList>(sb, "admin_wallets", { p_q: qd || null, p_sort: sort, p_only_balance: onlyBal, p_limit: LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, qd, sort, onlyBal, offset, setErr]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => { setOffset(0); }, [qd, sort, onlyBal]);

  async function exportCsv() {
    const r = await rpc<WList>(sb, "admin_wallets", { p_q: qd || null, p_sort: sort, p_only_balance: onlyBal, p_limit: 100, p_offset: 0 });
    if (r.error || !r.data) return setErr(r.error ?? "Liste alınamadı");
    const rows: string[][] = [];
    for (let off = 0; off < r.data.total && off < 5000; off += 100) {
      const p = off === 0 ? r : await rpc<WList>(sb, "admin_wallets", { p_q: qd || null, p_sort: sort, p_only_balance: onlyBal, p_limit: 100, p_offset: off });
      if (p.error || !p.data) return setErr(p.error ?? "Liste alınamadı");
      for (const w of p.data.items) rows.push([w.full_name ?? "", w.email ?? "", w.phone ?? "", String(w.total), String(w.held), String(w.available), w.last_at ?? ""]);
    }
    await rpc(sb, "admin_wallet_log_export", { p_what: "wallets", p_rows: rows.length });
    downloadCsv(`cuzdanlar-${istDate()}.csv`, ["Ad soyad", "E-posta", "Telefon", "Toplam", "Bloke", "Kullanılabilir", "Son hareket"], rows);
    setOk(`${rows.length} cüzdan CSV olarak indirildi (kayda geçti).`);
  }

  const s = data?.summary;
  return (
    <>
      {s && (
        <section className="cards" aria-label="Toplamlar">
          <div className="stat"><span>Üye cüzdanlarında toplam</span><b className="num">{fmtMoney(s.total)}</b><small className="mute">{s.with_balance} üyede bakiye var ({s.wallets} cüzdan)</small></div>
          <div className="stat"><span>Kullanılabilir</span><b className="num">{fmtMoney(s.available)}</b></div>
          <div className="stat"><span>Masalarda bloke</span><b className="num">{fmtMoney(s.held)}</b></div>
          <div className="stat"><span>İade bekleyen</span><b className="num">{fmtMoney(s.payout_pending)}</b><small className="mute">üyeden düşüldü, bankadan ödenmedi</small></div>
        </section>
      )}
      <div className="toolbar">
        <input type="search" placeholder="Ad soyad, e-posta ya da telefon ara" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <select value={sort} onChange={(e) => setSort(e.target.value)} aria-label="Sıralama">
          <option value="balance">Bakiyesi en çok olan</option><option value="recent">Son hareketi yeni olan</option><option value="name">Ada göre</option>
        </select>
        <label className="chk"><input type="checkbox" checked={onlyBal} onChange={(e) => setOnlyBal(e.target.checked)} /> Yalnızca bakiyesi olanlar</label>
        <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button>
      </div>
      {!data ? <Loading /> : data.items.length === 0 ? <Empty>Bu süzgeçle cüzdan yok.</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table className="ltable ltable-auto"><thead><tr><th>Üye</th><th>İletişim</th><th>Toplam</th><th>Bloke</th><th>Kullanılabilir</th><th>Son hareket</th><th></th></tr></thead><tbody>
            {data.items.map((w) => (
              <tr key={w.user_id} onClick={() => setOpen(w.user_id)} style={{ cursor: "pointer" }}>
                <td><b>{w.full_name ?? "-"}</b>{w.status !== "active" && <> <Badge tone={ST[w.status]?.tone ?? "gray"}>{ST[w.status]?.label ?? w.status}</Badge></>}</td>
                <td><small>{w.email ?? "-"}{w.phone && <><br />{w.phone}</>}</small></td>
                <td className="num"><b>{fmtMoney(w.total)}</b></td>
                <td className="num">{fmtMoney(w.held)}</td>
                <td className="num">{fmtMoney(w.available)}</td>
                <td><small>{fmtDateTime(w.last_at)}</small></td>
                <td><button type="button" className="btn btn-o btn-sm" onClick={(e) => { e.stopPropagation(); setOpen(w.user_id); }}>Aç</button></td>
              </tr>
            ))}
          </tbody></table>
        </div>
      )}
      {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
      {open && <WalletDetail sb={sb} userId={open} onClose={() => setOpen(null)} setErr={setErr} setOk={setOk} />}
    </>
  );
}

function WalletDetail({ sb, userId, onClose, setErr, setOk }: Props & { userId: string; onClose: () => void }) {
  const [type, setType] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [offset, setOffset] = useState(0);
  const [d, setD] = useState<Detail | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Detail>(sb, "admin_wallet_detail", { p_user: userId, p_type: type || null, p_from: from || null, p_to: to || null, p_limit: MV_LIMIT, p_offset: offset });
    if (r.error) return setMsg(r.error);
    setMsg(null); setD(r.data);
  }, [sb, userId, type, from, to, offset]);
  useEffect(() => { void load(); }, [load]);

  async function exportCsv() {
    const rows: string[][] = [];
    for (let off = 0; off < 5000; off += 200) {
      const r = await rpc<Detail>(sb, "admin_wallet_detail", { p_user: userId, p_type: type || null, p_from: from || null, p_to: to || null, p_limit: 200, p_offset: off });
      if (r.error || !r.data) { setErr(r.error ?? "Hareketler alınamadı"); return; }
      for (const m of r.data.items) rows.push([m.created_at, TYPE[m.type] ?? m.type, m.code ?? "", m.description ?? "", String(m.delta_available), String(m.delta_held), String(m.available_before), String(m.available_after)]);
      if (r.data.items.length < 200) break;
    }
    await rpc(sb, "admin_wallet_log_export", { p_what: "wallet_movements", p_rows: rows.length });
    downloadCsv(`cuzdan-hareketleri-${istDate()}.csv`, ["Tarih", "Tür", "Kod", "Açıklama", "Kullanılabilir değişim", "Bloke değişim", "Önce", "Sonra"], rows);
    setOk(`${rows.length} hareket CSV olarak indirildi (kayda geçti).`);
  }

  return (
    <Modal title={d?.member.full_name ? `Cüzdan: ${d.member.full_name}` : "Cüzdan"} onClose={onClose} wide>
      {msg && <Msg kind="err">{msg}</Msg>}
      {!d ? <Loading /> : (
        <>
          <KV items={[["E-posta", d.member.email], ["Telefon", d.member.phone], ["Hesap", d.member.account_type === "corporate" ? "Kurumsal" : "Bireysel"],
            ["Durum", <Badge key="s" tone={ST[d.member.status]?.tone ?? "gray"}>{ST[d.member.status]?.label ?? d.member.status}</Badge>]]} />
          <section className="cards">
            <div className="stat"><span>Toplam</span><b className="num">{fmtMoney(d.balance.total)}</b></div>
            <div className="stat"><span>Bloke</span><b className="num">{fmtMoney(d.balance.held)}</b></div>
            <div className="stat"><span>Kullanılabilir</span><b className="num">{fmtMoney(d.balance.available)}</b></div>
          </section>
          {(d.pending.withdraw_count > 0 || d.pending.topup_count > 0) && (
            <Msg kind="info">
              {d.pending.withdraw_count > 0 && <>Bekleyen para iadesi talebi: {d.pending.withdraw_count} adet, {fmtMoney(d.pending.withdraw_amount)} (bakiyeden zaten düşüldü). </>}
              {d.pending.topup_count > 0 && <>Tamamlanmamış yükleme: {d.pending.topup_count} adet, {fmtMoney(d.pending.topup_amount)}.</>}
            </Msg>
          )}
          {d.holds.length > 0 && (
            <>
              <h4>Açık blokeler</h4>
              <table className="ltable ltable-auto"><thead><tr><th>İlan</th><th>Tutar</th><th>Tarih</th></tr></thead><tbody>
                {d.holds.map((h) => <tr key={h.id}><td>{h.code ?? "-"}</td><td className="num">{fmtMoney(h.amount)}</td><td><small>{fmtDateTime(h.created_at)}</small></td></tr>)}
              </tbody></table>
            </>
          )}
          <h4>Hareketler ({d.total})</h4>
          <div className="toolbar">
            <select value={type} onChange={(e) => { setType(e.target.value); setOffset(0); }} aria-label="Tür">
              <option value="">Tüm türler</option>
              {Object.entries(TYPE).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
            <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button>
          </div>
          <DateChips from={from} to={to} onChange={(f, t) => { setFrom(f); setTo(t); setOffset(0); }} />
          {d.items.length === 0 ? <Empty>Hareket yok.</Empty> : (
            <div style={{ overflowX: "auto" }}>
              <table className="ltable ltable-auto"><thead><tr><th>Tarih</th><th>İşlem</th><th>Kod</th><th>Değişim</th><th>Önce</th><th>Sonra</th></tr></thead><tbody>
                {d.items.map((m) => (
                  <tr key={m.journal_id}>
                    <td><small>{fmtDateTime(m.created_at)}</small></td>
                    <td>{TYPE[m.type] ?? m.type}{m.description && <><br /><small className="mute">{m.description}</small></>}</td>
                    <td>{m.code ?? "-"}</td>
                    <td className="num">
                      {m.delta_available !== 0 && <div style={{ color: tone(m.delta_available) }}>{signed(m.delta_available)}</div>}
                      {m.delta_held !== 0 && <small className="mute">bloke {signed(m.delta_held)}</small>}
                    </td>
                    <td className="num"><small>{fmtMoney(m.available_before)}{m.held_before !== m.held_after && <><br />bloke {fmtMoney(m.held_before)}</>}</small></td>
                    <td className="num"><small>{fmtMoney(m.available_after)}{m.held_before !== m.held_after && <><br />bloke {fmtMoney(m.held_after)}</>}</small></td>
                  </tr>
                ))}
              </tbody></table>
            </div>
          )}
          <Pager total={d.total} limit={MV_LIMIT} offset={offset} onChange={setOffset} />
        </>
      )}
    </Modal>
  );
}

function RangeBar({ from, to, setFrom, setTo }: { from: string; to: string; setFrom: (s: string) => void; setTo: (s: string) => void }) {
  return <DateChips from={from} to={to} onChange={(f, t) => {
    // Sunucu en çok 93 günlük aralık ister: "Tümü" seçilirse son 93 gün
    if (!f || !t) { setFrom(addDaysStr(istDate(), -92)); setTo(istDate()); } else { setFrom(f); setTo(t); }
  }} />;
}

function JournalsTab({ sb, setErr, setOk }: Props) {
  const today = istDate();
  const [from, setFrom] = useState(addDaysStr(today, -6));
  const [to, setTo] = useState(today);
  const [type, setType] = useState("");
  const [q, setQ] = useState("");
  const qd = useDebounced(q.trim());
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<{ total: number; items: J[] } | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<{ total: number; items: J[] }>(sb, "admin_wallet_journals", { p_from: from, p_to: to, p_type: type || null, p_q: qd || null, p_limit: LIMIT * 2, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, from, to, type, qd, offset, setErr]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => { setOffset(0); }, [from, to, type, qd]);

  async function exportCsv() {
    const rows: string[][] = [];
    for (let off = 0; off < 5000; off += 200) {
      const r = await rpc<{ total: number; items: J[] }>(sb, "admin_wallet_journals", { p_from: from, p_to: to, p_type: type || null, p_q: qd || null, p_limit: 200, p_offset: off });
      if (r.error || !r.data) return setErr(r.error ?? "Hareketler alınamadı");
      for (const m of r.data.items) rows.push([m.created_at, m.full_name ?? "", TYPE[m.type] ?? m.type, m.code ?? "", m.description ?? "", String(m.delta_available), String(m.delta_held)]);
      if (r.data.items.length < 200) break;
    }
    await rpc(sb, "admin_wallet_log_export", { p_what: "wallet_journals", p_rows: rows.length });
    downloadCsv(`cuzdan-defter-${from}-${to}.csv`, ["Tarih", "Üye", "Tür", "Kod", "Açıklama", "Kullanılabilir değişim", "Bloke değişim"], rows);
    setOk(`${rows.length} hareket CSV olarak indirildi (kayda geçti).`);
  }

  return (
    <>
      <RangeBar from={from} to={to} setFrom={setFrom} setTo={setTo} />
      <div className="toolbar">
        <input type="search" placeholder="Üye adı, e-posta, ilan ya da talep kodu, açıklama" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <select value={type} onChange={(e) => setType(e.target.value)} aria-label="Tür">
          <option value="">Tüm türler</option>
          {Object.entries(TYPE).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
        <button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button>
      </div>
      <small className="mute">En çok 93 günlük aralık seçilebilir. Yalnızca üye cüzdanına dokunan hareketler listelenir.</small>
      {!data ? <Loading /> : data.items.length === 0 ? <Empty>Bu aralıkta hareket yok.</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table className="ltable ltable-auto"><thead><tr><th>Tarih</th><th>Üye</th><th>İşlem</th><th>Kod</th><th>Değişim</th></tr></thead><tbody>
            {data.items.map((m) => (
              <tr key={m.journal_id + m.user_id}>
                <td><small>{fmtDateTime(m.created_at)}</small></td>
                <td>{m.full_name ?? "-"}</td>
                <td>{TYPE[m.type] ?? m.type}{m.description && <><br /><small className="mute">{m.description}</small></>}</td>
                <td>{m.code ?? "-"}</td>
                <td className="num">
                  {m.delta_available !== 0 && <div style={{ color: tone(m.delta_available) }}>{signed(m.delta_available)}</div>}
                  {m.delta_held !== 0 && <small className="mute">bloke {signed(m.delta_held)}</small>}
                </td>
              </tr>
            ))}
          </tbody></table>
        </div>
      )}
      {data && <Pager total={data.total} limit={LIMIT * 2} offset={offset} onChange={setOffset} />}
    </>
  );
}

function SystemTab({ sb, setErr, setOk }: Props) {
  const [kind, setKind] = useState<string>("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Sys | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Sys>(sb, "admin_system_accounts", { p_kind: kind || null, p_from: from || null, p_to: to || null, p_limit: MV_LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, kind, from, to, offset, setErr]);
  useEffect(() => { void load(); }, [load]);

  async function exportCsv() {
    const rows: string[][] = [];
    for (let off = 0; off < 5000; off += 200) {
      const r = await rpc<Sys>(sb, "admin_system_accounts", { p_kind: kind, p_from: from || null, p_to: to || null, p_limit: 200, p_offset: off });
      if (r.error || !r.data) return setErr(r.error ?? "Hareketler alınamadı");
      for (const m of r.data.items) rows.push([m.created_at, TYPE[m.type] ?? m.type, m.code ?? "", m.description ?? "", String(m.delta), String(m.before), String(m.after)]);
      if (r.data.items.length < 200) break;
    }
    await rpc(sb, "admin_wallet_log_export", { p_what: "system_account", p_rows: rows.length });
    downloadCsv(`${kind}-${istDate()}.csv`, ["Tarih", "Tür", "Kod", "Açıklama", "Değişim", "Önce", "Sonra"], rows);
    setOk(`${rows.length} hareket CSV olarak indirildi (kayda geçti).`);
  }

  return (
    <>
      <section className="cards" aria-label="Sistem hesapları">
        {(data?.accounts ?? []).map((a) => (
          <button key={a.kind} type="button" className={"stat" + (kind === a.kind ? " warn" : "")} style={{ textAlign: "left", cursor: "pointer" }}
            onClick={() => { setKind(kind === a.kind ? "" : a.kind); setOffset(0); }}>
            <span>{KINDS[a.kind] ?? a.kind}</span><b className="num">{fmtMoney(a.total)}</b><small className="mute">{kind === a.kind ? "Hareketler aşağıda" : "Hareketleri görmek için tıkla"}</small>
          </button>
        ))}
      </section>
      {!data ? <Loading /> : !kind ? <Empty>Hareketlerini görmek istediğin hesabın kartına tıkla.</Empty> : (
        <>
          <DateChips from={from} to={to} onChange={(f, t) => { setFrom(f); setTo(t); setOffset(0); }} />
          <div className="toolbar"><button type="button" className="btn btn-o" onClick={() => void exportCsv()}>CSV indir</button></div>
          {data.items.length === 0 ? <Empty>Bu hesapta hareket yok.</Empty> : (
            <div className="card" style={{ overflowX: "auto" }}>
              <table className="ltable ltable-auto"><thead><tr><th>Tarih</th><th>İşlem</th><th>Kod</th><th>Değişim</th><th>Önce</th><th>Sonra</th></tr></thead><tbody>
                {data.items.map((m) => (
                  <tr key={m.journal_id}>
                    <td><small>{fmtDateTime(m.created_at)}</small></td>
                    <td>{TYPE[m.type] ?? m.type}{m.description && <><br /><small className="mute">{m.description}</small></>}</td>
                    <td>{m.code ?? "-"}</td>
                    <td className="num" style={{ color: tone(m.delta) }}>{signed(m.delta)}</td>
                    <td className="num"><small>{fmtMoney(m.before)}</small></td>
                    <td className="num"><small>{fmtMoney(m.after)}</small></td>
                  </tr>
                ))}
              </tbody></table>
            </div>
          )}
          <Pager total={data.total} limit={MV_LIMIT} offset={offset} onChange={setOffset} />
        </>
      )}
    </>
  );
}
