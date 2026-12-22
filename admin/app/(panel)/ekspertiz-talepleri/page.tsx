"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtDateTime, fmtMoney, type Tone } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Row = {
  id: string; code: string; status: string; package_name: string; total_price: number; created_at: string; updated_at: string;
  car_city_id: number; car_city: string; car_district: string | null;
  dealer_id: string; dealer: string; dealer_kind: "franchise" | "contracted"; dealer_city: string;
  delivery_mode: "valet" | "self"; appointment_at: string | null; valet_id: string | null; valet_name: string | null;
  requester_name: string | null; requester_phone: string | null; brand: string | null; model: string | null; model_year: number | null;
};
type Res = { total: number; counts: Record<string, number>; items: Row[] };
type Valet = { user_id: string; full_name: string; phone: string; same_district: boolean; open_jobs: number; rejects_this_month: number };
type Dealer = { id: string; name: string; kind: string; city: string; phone: string | null; same_city: boolean; current: boolean; open_jobs: number };
type Ev = { at: string; status: string; note: string | null; actor: string; actor_role: string; lat: number | null; lng: number | null };
type Timeline = { events: Ev[]; photo_count: number; report_count: number; message_count: number; complaints: { id: string; target: string; body: string; status: string; created_at: string }[] };
type Detail = { owner: { name: string | null; phone: string | null }; contact: { name: string | null; phone: string | null; email: string | null }; car: { address: string | null; km: number | null; plate: string | null }; note: string | null };

const ST: Record<string, { label: string; tone: Tone }> = {
  pending_approval: { label: "Onay bekliyor", tone: "orange" }, approved: { label: "Atama bekliyor", tone: "yellow" },
  assigned: { label: "Vale atandı", tone: "blue" }, accepted: { label: "Vale kabul etti", tone: "blue" },
  picked_up: { label: "Araç teslim alındı", tone: "navy" }, inspecting: { label: "Ekspertizde", tone: "navy" },
  report_uploaded: { label: "Rapor yüklendi", tone: "navy" }, valet_done: { label: "Araç teslim edildi", tone: "orange" },
  completed: { label: "Tamamlandı", tone: "green" }, cancelled: { label: "İptal", tone: "red" },
};
const ROLE: Record<string, string> = { system: "Sistem", admin: "Yönetici", valet: "Vale", dealer: "Bayi", member: "Üye" };
const LIMIT = 25;
const closed = (s: string) => s === "completed" || s === "cancelled";

type Dlg =
  | { t: "approve"; r: Row } | { t: "complete"; r: Row } | { t: "cancel"; r: Row }
  | { t: "valet"; r: Row } | { t: "dealer"; r: Row };

export default function ExpertiseRequests() {
  const { sb, can } = useAdmin();
  const canApprove = can("expertise", "approve");
  const [tab, setTab] = useState("pending_approval");
  const [qInput, setQInput] = useState(""); const [q, setQ] = useState("");
  const [city, setCity] = useState<number | "">("");
  const [cities, setCities] = useState<{ id: number; name: string }[]>([]);
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [ok, setOk] = useState<string | null>(null);
  const [open, setOpen] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Dlg | null>(null);
  const seq = useRef(0);

  useEffect(() => { void rpc<{ id: number; name: string }[]>(sb, "list_cities").then((r) => setCities(r.data ?? [])); }, [sb]);

  const load = useCallback(async () => {
    const my = ++seq.current;
    setBusy(true);
    const r = await rpc<Res>(sb, "admin_expertise_board", { p_status: tab === "all" ? null : tab, p_city: city === "" ? null : city, p_q: q || null, p_limit: LIMIT, p_offset: offset });
    if (my !== seq.current) return;
    setBusy(false);
    if (r.error) return setErr(r.error);
    setErr(null); setRes(r.data);
  }, [sb, tab, city, q, offset]);
  useEffect(() => {
    void load();
    const t = setInterval(load, 15000);   // yeni talepler kendiliğinden görünür
    return () => clearInterval(t);
  }, [load]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "pending_approval", label: "Onay bekleyen", count: c.pending_approval ?? 0, warn: true },
    { key: "approved", label: "Atama bekleyen", count: c.approved ?? 0, warn: true },
    { key: "assigned", label: "Vale atandı", count: c.assigned ?? 0 },
    { key: "accepted", label: "Vale kabul etti", count: c.accepted ?? 0 },
    { key: "picked_up", label: "Teslim alındı", count: c.picked_up ?? 0 },
    { key: "inspecting", label: "Ekspertizde", count: c.inspecting ?? 0 },
    { key: "report_uploaded", label: "Rapor yüklendi", count: c.report_uploaded ?? 0 },
    { key: "valet_done", label: "Teslim edildi", count: c.valet_done ?? 0, warn: true },
    { key: "completed", label: "Tamamlandı", count: c.completed ?? 0 },
    { key: "cancelled", label: "İptal", count: c.cancelled ?? 0 },
    { key: "all", label: "Tümü" },
  ];

  const done = async (text: string) => { setOk(text); await load(); };

  return (
    <>
      <PageHead title="Ekspertiz talepleri" sub="Talepleri onayla, vale ve bayi ata, süreci izle. Liste 15 saniyede bir tazelenir." />
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); setOpen(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="Talep kodu (EKS-…), ad ya da plaka" aria-label="Talep ara" />
        <select value={city} onChange={(e) => { setCity(e.target.value === "" ? "" : Number(e.target.value)); setOffset(0); }} aria-label="İl">
          <option value="">Tüm iller</option>{cities.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>Bu durumda talep yok.</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable ltable-auto" style={{ opacity: busy ? 0.7 : 1 }}>
          <table>
            <thead><tr><th>Talep</th><th>Durum</th><th>Araç ve yer</th><th>Bayi</th><th>Vale</th><th>Talep eden</th><th className="num">Tutar</th><th></th></tr></thead>
            <tbody>{res.items.map((r) => {
              const s = ST[r.status] ?? { label: r.status, tone: "gray" as Tone };
              const isOpen = open === r.id;
              return (
                <Fragment key={r.id}>
                  <tr className={"lmain" + (r.status === "pending_approval" ? " st-pend" : "")} onClick={() => setOpen(isOpen ? null : r.id)}>
                    <td><b>{r.code}</b><br /><small className="mute">{fmtDateTime(r.created_at)}</small></td>
                    <td><Badge tone={s.tone}>{s.label}</Badge></td>
                    <td>{[r.brand, r.model, r.model_year].filter(Boolean).join(" ") || "-"}<br /><small className="mute">{r.car_city}{r.car_district ? ` / ${r.car_district}` : ""}</small></td>
                    <td>{r.dealer}<br /><small className="mute">{r.dealer_kind === "franchise" ? "Kendi bayimiz" : "Anlaşmalı"} · {r.dealer_city}
                      {r.delivery_mode === "self" ? ` · kendi getirir ${fmtDateTime(r.appointment_at)}` : " · vale"}</small></td>
                    <td>{r.delivery_mode === "self" ? <span className="mute">Gerekmez</span> : (r.valet_name ?? <span className="mute">Atanmadı</span>)}</td>
                    <td>{r.requester_name ?? "-"}<br /><small className="mute">{r.requester_phone ?? ""}</small></td>
                    <td className="num">{fmtMoney(r.total_price)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {canApprove && r.status === "pending_approval" && <button type="button" className="qb qb-g" onClick={() => setDlg({ t: "approve", r })}>Onayla</button>}
                        {canApprove && r.delivery_mode === "valet" && (r.status === "approved" || r.status === "assigned") &&
                          <button type="button" className="qb qb-n" onClick={() => setDlg({ t: "valet", r })}>{r.valet_id ? "Vale değiştir" : "Vale ata"}</button>}
                        {canApprove && r.delivery_mode === "valet" && r.status === "pending_approval" &&
                          <button type="button" className="qb qb-n" disabled title="Önce talebi onayla; ondan sonra vale atanır">Vale ata</button>}
                        {canApprove && r.delivery_mode === "valet" && ["pending_approval", "approved", "assigned", "accepted"].includes(r.status) &&
                          <button type="button" className="qb qb-o" onClick={() => setDlg({ t: "dealer", r })}>Bayi ata</button>}
                        {canApprove && r.status === "valet_done" && <button type="button" className="qb qb-g" onClick={() => setDlg({ t: "complete", r })}>Tamamla</button>}
                        {canApprove && !closed(r.status) && <button type="button" className="qb qb-r" onClick={() => setDlg({ t: "cancel", r })}>İptal</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : r.id)}>{isOpen ? "▴" : "▾ Geçmiş"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={8} style={{ background: "#F7F9FF" }}><RequestDetail id={r.id} /></td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {dlg?.t === "approve" && (
        <ConfirmDialog title={`${dlg.r.code} talebini onayla`} confirmLabel="Onayla" onClose={() => setDlg(null)}
          text={<p>Talep onaylanır ve vale/bayi atamaya hazır hale gelir. Ücret zaten cüzdandan alınmıştır.</p>}
          onConfirm={async () => { const r = await rpc(sb, "admin_approve_expertise_request", { p_id: dlg.r.id }); if (r.error) return r.error; await done(`${dlg.r.code} onaylandı.`); return null; }} />
      )}
      {dlg?.t === "complete" && (
        <ConfirmDialog title={`${dlg.r.code} talebini tamamla`} confirmLabel="Tamamla" onClose={() => setDlg(null)}
          text={<p>Araç sahibine teslim edildi ve rapor tamam. Talep tamamlandı olarak kapanır.</p>}
          onConfirm={async () => { const r = await rpc(sb, "admin_complete_expertise_request", { p_id: dlg.r.id }); if (r.error) return r.error; await done(`${dlg.r.code} tamamlandı.`); return null; }} />
      )}
      {dlg?.t === "cancel" && <CancelDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
      {dlg?.t === "valet" && <ValetDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
      {dlg?.t === "dealer" && <DealerDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
    </>
  );
}

// ---------- Hareket geçmişi ----------
function RequestDetail({ id }: { id: string }) {
  const { sb } = useAdmin();
  const [t, setT] = useState<Timeline | null>(null);
  const [d, setD] = useState<Detail | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    void rpc<Timeline>(sb, "admin_expertise_timeline", { p_id: id }).then((r) => r.error ? setErr(r.error) : setT(r.data));
    void rpc<Detail>(sb, "admin_get_expertise_request", { p_id: id }).then((r) => { if (!r.error) setD(r.data); });
  }, [sb, id]);
  if (err) return <Msg kind="err">{err}</Msg>;
  if (!t) return <Loading />;
  return (
    <div className="grid2" style={{ margin: "8px 0" }}>
      <div>
        <h3 style={{ margin: "0 0 6px" }}>Süreç</h3>
        <ol style={{ margin: 0, paddingLeft: 18 }}>
          {t.events.map((e, i) => {
            const s = ST[e.status] ?? { label: e.status, tone: "gray" as Tone };
            return (
              <li key={i} style={{ marginBottom: 6 }}>
                <Badge tone={s.tone}>{s.label}</Badge> <small className="mute">{fmtDateTime(e.at)} · {e.actor} ({ROLE[e.actor_role] ?? e.actor_role})</small>
                {e.note && <div>{e.note}</div>}
                {e.lat != null && e.lng != null && <small><a href={`https://www.google.com/maps?q=${e.lat},${e.lng}`} target="_blank" rel="noopener noreferrer">Konum ↗</a></small>}
              </li>
            );
          })}
        </ol>
      </div>
      <div className="stack">
        <h3 style={{ margin: "0 0 6px" }}>Talep bilgileri</h3>
        {d && (
          <p style={{ margin: 0 }}>
            <b>Araç sahibi:</b> {d.owner.name ?? "-"} · {d.owner.phone ?? "-"}<br />
            <b>Talep eden:</b> {d.contact.name ?? "-"} · {d.contact.phone ?? "-"}{d.contact.email ? ` · ${d.contact.email}` : ""}<br />
            <b>Adres:</b> {d.car.address ?? "-"}<br />
            <b>Plaka:</b> {d.car.plate ?? "-"} · <b>Km:</b> {d.car.km ?? "-"}<br />
            {d.note && <><b>Not:</b> {d.note}<br /></>}
          </p>
        )}
        <p style={{ margin: 0 }}><b>Fotoğraf:</b> {t.photo_count} · <b>Rapor:</b> {t.report_count} · <b>Mesaj:</b> {t.message_count}</p>
        {t.complaints.length > 0 && (
          <div>
            <b>Şikayetler</b>
            {t.complaints.map((c) => <p key={c.id} style={{ margin: "4px 0" }}><Badge tone={c.status === "open" ? "red" : "gray"}>{c.status === "open" ? "Açık" : "Kapalı"}</Badge> {c.target}: {c.body}</p>)}
          </div>
        )}
      </div>
    </div>
  );
}

// ---------- İptal ----------
function CancelDialog({ r, onClose, onDone }: { r: Row; onClose: () => void; onDone: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [deduct, setDeduct] = useState(false);
  const started = ["picked_up", "inspecting", "report_uploaded", "valet_done"].includes(r.status);
  return (
    <ConfirmDialog title={`${r.code} talebini iptal et`} confirmLabel="İptal et" danger reasonLabel="İptal gerekçesi" minReason={5} onClose={onClose}
      text={<>
        <p>Talep iptal edilir ve ücret ({fmtMoney(r.total_price)}) talep edenin cüzdanına iade edilir.</p>
        {started && <label className="chk"><input type="checkbox" checked={deduct} onChange={(e) => setDeduct(e.target.checked)} /> Araç teslim alındığı için iptal kesintisi uygula (ayardaki yüzde)</label>}
      </>}
      onConfirm={async (reason) => {
        const x = await rpc<number>(sb, "admin_cancel_expertise_request", { p_id: r.id, p_reason: reason, p_deduct: deduct });
        if (x.error) return x.error;
        await onDone(`${r.code} iptal edildi, ${fmtMoney(x.data)} iade edildi.`);
        return null;
      }} />
  );
}

// ---------- Vale ata (aracın iline göre) ----------
function ValetDialog({ r, onClose, onDone }: { r: Row; onClose: () => void; onDone: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [list, setList] = useState<Valet[] | null>(null);
  const [pick, setPick] = useState<string>("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => { void rpc<Valet[]>(sb, "admin_suggest_valets", { p_id: r.id }).then((x) => x.error ? setErr(x.error) : setList(x.data ?? [])); }, [sb, r.id]);
  async function go() {
    setBusy(true); setErr(null);
    const x = await rpc(sb, "admin_assign_valet", { p_id: r.id, p_valet: pick });
    setBusy(false);
    if (x.error) return setErr(x.error);
    onClose(); await onDone(`${r.code}: vale atandı.`);
  }
  return (
    <Modal title={`${r.code} için vale seç`} onClose={onClose} footer={<>
      <button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={!pick || busy} onClick={go}>{busy ? "Atanıyor…" : "Vale ata"}</button></>}>
      <p className="mute">Araç {r.car_city}{r.car_district ? ` / ${r.car_district}` : ""} bölgesinde. Listede yalnızca bu ildeki aktif valeler var; aynı ilçedekiler ve az işi olanlar önde.</p>
      {err && <Msg kind="err">{err}</Msg>}
      {!list && !err && <Loading />}
      {list && list.length === 0 && <Empty>{r.car_city} ilinde aktif vale yok. Valeler ekranından başvuruları onaylayıp hesap açabilirsin.</Empty>}
      {list && list.map((v) => (
        <label key={v.user_id} className="chk" style={{ padding: "6px 0", borderBottom: "1px solid var(--line)" }}>
          <input type="radio" name="valet" checked={pick === v.user_id} onChange={() => setPick(v.user_id)} />
          <span><b>{v.full_name}</b> · {v.phone}
            {v.same_district && <> <Badge tone="green">Aynı ilçe</Badge></>}
            <br /><small className="mute">Açık iş: {v.open_jobs} · Bu ay ret: {v.rejects_this_month}{v.user_id === r.valet_id ? " · şu an atanmış" : ""}</small></span>
        </label>
      ))}
    </Modal>
  );
}

// ---------- Bayi ata ----------
function DealerDialog({ r, onClose, onDone }: { r: Row; onClose: () => void; onDone: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [list, setList] = useState<Dealer[] | null>(null);
  const [pick, setPick] = useState<string>("");
  const [reason, setReason] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => { void rpc<Dealer[]>(sb, "admin_suggest_dealers", { p_id: r.id }).then((x) => x.error ? setErr(x.error) : setList(x.data ?? [])); }, [sb, r.id]);
  async function go() {
    setBusy(true); setErr(null);
    const x = await rpc(sb, "admin_assign_dealer", { p_id: r.id, p_dealer: pick, p_reason: reason.trim() });
    setBusy(false);
    if (x.error) return setErr(x.error);
    onClose(); await onDone(`${r.code}: bayi değiştirildi.`);
  }
  return (
    <Modal title={`${r.code} için bayi seç`} onClose={onClose} footer={<>
      <button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={!pick || reason.trim().length < 5 || busy} onClick={go}>{busy ? "Kaydediliyor…" : "Bayiyi değiştir"}</button></>}>
      <p className="mute">Araç {r.car_city} ilinde; o ildeki bayiler önde. Talep ücreti ve randevu bilgisi değişmez, değişiklik geçmişe yazılır. Araç teslim alındıktan sonra bayi değiştirilemez.</p>
      {err && <Msg kind="err">{err}</Msg>}
      {!list && !err && <Loading />}
      {list && list.map((d) => (
        <label key={d.id} className="chk" style={{ padding: "6px 0", borderBottom: "1px solid var(--line)", opacity: d.current ? 0.6 : 1 }}>
          <input type="radio" name="dealer" disabled={d.current} checked={pick === d.id} onChange={() => setPick(d.id)} />
          <span><b>{d.name}</b> · {d.city} <Badge tone={d.kind === "franchise" ? "navy" : "gray"}>{d.kind === "franchise" ? "Kendi bayimiz" : "Anlaşmalı"}</Badge>
            {d.same_city && <> <Badge tone="green">Aracın ilinde</Badge></>}{d.current && <> <Badge tone="yellow">Şu anki bayi</Badge></>}
            <br /><small className="mute">{d.phone ?? "telefon yok"} · Açık iş: {d.open_jobs}</small></span>
        </label>
      ))}
      <label className="fld" style={{ marginTop: 10 }}><span>Değişiklik gerekçesi (en az 5 karakter)</span>
        <textarea rows={2} value={reason} onChange={(e) => setReason(e.target.value)} /></label>
    </Modal>
  );
}
