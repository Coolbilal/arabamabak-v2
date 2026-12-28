"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { ReceiptRequestDialog } from "@/components/ReceiptRequest";
import { fmtDateTime, fmtMoney, type Tone, mapLink } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Row = {
  id: string; code: string; status: string; package_name: string; total_price: number; created_at: string; updated_at: string;
  car_city_id: number; car_city: string; car_district: string | null;
  dealer_id: string; dealer: string; dealer_kind: "franchise" | "contracted"; dealer_city: string;
  delivery_mode: "valet" | "self"; appointment_at: string | null; valet_id: string | null; valet_name: string | null;
  requester_name: string | null; requester_phone: string | null; brand: string | null; model: string | null; model_year: number | null;
};
type Gua = { status: "awaiting" | "received" | "refund_due" | "refunded" | "retained" | "closed" | null; amount: number | null; disputed: boolean | null;
  has_iban: boolean | null; outcome: string | null; has_differences: boolean | null; decision: string | null; form_signed: boolean; decision_overdue: boolean };
const GUA: Record<string, { label: string; tone: Tone }> = {
  awaiting: { label: "Güvence bekliyor", tone: "orange" }, received: { label: "Güvence alındı", tone: "green" },
  refund_due: { label: "Güvence iadesi bekliyor", tone: "yellow" }, refunded: { label: "Güvence iade edildi", tone: "gray" },
  retained: { label: "Güvence ücrete sayıldı", tone: "navy" }, closed: { label: "Güvence kapandı", tone: "gray" },
};
type Res = { total: number; counts: Record<string, number>; items: Row[] };
type Valet = { user_id: string; full_name: string; phone: string; same_district: boolean; open_jobs: number; rejects_this_month: number };
type Dealer = { id: string; name: string; kind: string; city: string; phone: string | null; same_city: boolean; current: boolean; open_jobs: number };
type Ev = { at: string; status: string; note: string | null; actor: string; actor_role: string; lat: number | null; lng: number | null };
type Timeline = { events: Ev[]; photo_count: number; report_count: number; message_count: number; complaints: { id: string; target: string; body: string; status: string; created_at: string }[] };
type Detail = { owner: { name: string | null; phone: string | null }; contact: { name: string | null; phone: string | null; email: string | null }; car: { address: string | null; lat?: number | null; lng?: number | null; km: number | null; plate: string | null }; note: string | null };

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
  | { t: "valet"; r: Row } | { t: "dealer"; r: Row } | { t: "guarantee"; r: Row } | { t: "receipt"; r: Row };

export default function ExpertiseRequests() {
  const { sb, can, act, hasAct } = useAdmin();
  // Düğme düğme yetki: rolde kutucuk varsa düğme görünür; aracın ili kişinin illerinde değilse pasif olur (asıl denetim sunucuda).
  const show = (k: string) => hasAct(k);
  const off = (k: string, r: Row) => !act(k, r.car_city_id);
  const tip = (k: string, r: Row, other?: string) => (off(k, r) ? "Bu il için yetkin yok" : other);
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
  const [gmap, setGmap] = useState<Record<string, Gua>>({});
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
    const ids = (r.data?.items ?? []).map((x) => x.id);
    if (ids.length) { const g = await rpc<Record<string, Gua>>(sb, "admin_guarantees", { p_ids: ids }); if (!g.error) setGmap(g.data ?? {}); }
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
                    <td><Badge tone={s.tone}>{s.label}</Badge>
                      {gmap[r.id]?.status && <><br /><Badge tone={GUA[gmap[r.id].status!]?.tone ?? "gray"}>{GUA[gmap[r.id].status!]?.label}</Badge></>}
                      {gmap[r.id]?.disputed && <><br /><Badge tone="red">Araç sahibi itirazı</Badge></>}
                      {gmap[r.id]?.has_differences === true && gmap[r.id]?.decision == null && <><br /><Badge tone={gmap[r.id]?.decision_overdue ? "red" : "orange"}>{gmap[r.id]?.decision_overdue ? "Karar süresi doldu" : "Talep eden kararı bekleniyor"}</Badge></>}
                    </td>
                    <td>{[r.brand, r.model, r.model_year].filter(Boolean).join(" ") || "-"}<br /><small className="mute">{r.car_city}{r.car_district ? ` / ${r.car_district}` : ""}</small></td>
                    <td>{r.dealer}<br /><small className="mute">{r.dealer_kind === "franchise" ? "Kendi bayimiz" : "Anlaşmalı"} · {r.dealer_city}
                      {r.delivery_mode === "self" ? ` · kendi getirir ${fmtDateTime(r.appointment_at)}` : " · vale"}</small></td>
                    <td>{r.delivery_mode === "self" ? <span className="mute">Gerekmez</span> : (r.valet_name ?? <span className="mute">Atanmadı</span>)}</td>
                    <td>{r.requester_name ?? "-"}<br /><small className="mute">{r.requester_phone ?? ""}</small></td>
                    <td className="num">{fmtMoney(r.total_price)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {show("finance.guarantee.received") && gmap[r.id]?.status === "awaiting" && !closed(r.status) &&
                          <button type="button" className="qb qb-g" disabled={off("finance.guarantee.received", r)} title={tip("finance.guarantee.received", r)} onClick={() => setDlg({ t: "guarantee", r })}>☐ Güvence yatırıldı</button>}
                        {show("expertise.receipt.request") && gmap[r.id]?.status && gmap[r.id]?.status !== "closed" &&
                          <button type="button" className="qb qb-o" disabled={off("expertise.receipt.request", r)} title={tip("expertise.receipt.request", r)} onClick={() => setDlg({ t: "receipt", r })}>Güvence dekontu iste</button>}
                        {show("expertise.request.approve") && r.status === "pending_approval" &&
                          <button type="button" className="qb qb-g" disabled={gmap[r.id]?.status === "awaiting" || off("expertise.request.approve", r)} title={tip("expertise.request.approve", r, gmap[r.id]?.status === "awaiting" ? "Önce araç sahibinin güvence bedeli yatırıldı olarak işaretlenmeli" : undefined)} onClick={() => setDlg({ t: "approve", r })}>Onayla</button>}
                        {show("expertise.request.assign_valet") && r.delivery_mode === "valet" && (r.status === "approved" || r.status === "assigned") &&
                          <button type="button" className="qb qb-n" disabled={off("expertise.request.assign_valet", r)} title={tip("expertise.request.assign_valet", r)} onClick={() => setDlg({ t: "valet", r })}>{r.valet_id ? "Vale değiştir" : "Vale ata"}</button>}
                        {show("expertise.request.assign_valet") && r.delivery_mode === "valet" && r.status === "pending_approval" &&
                          <button type="button" className="qb qb-n" disabled title="Önce talebi onayla; ondan sonra vale atanır">Vale ata</button>}
                        {show("expertise.request.assign_dealer") && r.delivery_mode === "valet" && ["pending_approval", "approved", "assigned", "accepted"].includes(r.status) &&
                          <button type="button" className="qb qb-o" disabled={off("expertise.request.assign_dealer", r)} title={tip("expertise.request.assign_dealer", r)} onClick={() => setDlg({ t: "dealer", r })}>Bayi ata</button>}
                        {show("expertise.request.complete") && r.status === "valet_done" && <button type="button" className="qb qb-g" disabled={off("expertise.request.complete", r)} title={tip("expertise.request.complete", r)} onClick={() => setDlg({ t: "complete", r })}>Tamamla</button>}
                        {show("expertise.request.cancel") && !closed(r.status) && <button type="button" className="qb qb-r" disabled={off("expertise.request.cancel", r)} title={tip("expertise.request.cancel", r)} onClick={() => setDlg({ t: "cancel", r })}>İptal</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : r.id)}>{isOpen ? "▴" : "▾ Geçmiş"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={8} style={{ background: "#F7F9FF" }}><RequestDetail id={r.id} reload={load} canFin={act("finance.guarantee.refund_done", r.car_city_id)} canIban={act("finance.guarantee.reveal_iban", r.car_city_id)} canApprove={act("expertise.request.settle", r.car_city_id)} /></td></tr>}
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
      {dlg?.t === "guarantee" && (
        <ConfirmDialog title={`${dlg.r.code}: araç sahibi güvence bedelini yatırdı`} confirmLabel="Yatırıldı olarak işaretle" onClose={() => setDlg(null)}
          reasonLabel="Not (dekont, hesap kontrolü vb.; isteğe bağlı)" minReason={0}
          text={<p>Şirket hesabını kontrol ettin ve araç sahibinin <b>{fmtMoney(gmap[dlg.r.id]?.amount ?? 0)}</b> güvence bedeli geldi. İşaretledikten sonra talep onaylanıp vale/bayi atanabilir.</p>}
          onConfirm={async (reason) => { const r = await rpc(sb, "admin_set_guarantee_received", { p_request: dlg.r.id, p_received: true, p_note: reason || null }); if (r.error) return r.error; await done(`${dlg.r.code}: güvence bedeli yatırıldı olarak işaretlendi.`); return null; }} />
      )}
      {dlg?.t === "receipt" && <ReceiptRequestDialog id={dlg.r.id} code={dlg.r.code} onClose={() => setDlg(null)} />}
      {dlg?.t === "cancel" && <CancelDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
      {dlg?.t === "valet" && <ValetDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
      {dlg?.t === "dealer" && <DealerDialog r={dlg.r} onClose={() => setDlg(null)} onDone={done} />}
    </>
  );
}

// ---------- Hareket geçmişi ----------
function RequestDetail({ id, reload, canFin, canIban, canApprove }: { id: string; reload: () => Promise<void>; canFin: boolean; canIban: boolean; canApprove: boolean }) {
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
            <b>Adres:</b> {d.car.address ?? "-"}{(() => { const u = mapLink(d.car.lat, d.car.lng, d.car.address); return u ? <> · <a href={u} target="_blank" rel="noopener noreferrer">Haritada aç</a></> : null; })()}<br />
            <b>Plaka:</b> {d.car.plate ?? "-"} · <b>Km:</b> {d.car.km ?? "-"}<br />
            {d.note && <><b>Not:</b> {d.note}<br /></>}
          </p>
        )}
        <p style={{ margin: 0 }}><b>Fotoğraf:</b> {t.photo_count} · <b>Rapor:</b> {t.report_count} · <b>Mesaj:</b> {t.message_count}</p>
        <ResultPanel id={id} reload={reload} canFin={canFin} canIban={canIban} canApprove={canApprove} />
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

// ---------- Güvence, form ve sonuç ----------
type ResultInfo = {
  requester: { name: string | null; phone: string | null }; owner: { name: string | null; phone: string | null };
  guarantee: null | { token: string; amount: number; status: string; received_at: string | null; received_note: string | null; disputed: boolean; dispute_note: string | null;
    has_iban: boolean; by_card?: boolean; iban_holder: string | null; refund_done_at: string | null; refund_note: string | null; outcome: string | null; settled_at: string | null };
  has_differences: boolean | null; opinion: string | null; reported_at: string | null; decision: string | null; decision_at: string | null; decision_by_admin: boolean;
  decision_deadline: string | null; signed_path: string | null;
  differences: { item: string | null; text: string }[]; declaration: { group: string; item: string; state: string; note: string | null }[];
};
const SITE = process.env.NEXT_PUBLIC_SITE_URL ?? "https://arabamabak.com";

function ResultPanel({ id, reload, canFin, canIban, canApprove }: { id: string; reload: () => Promise<void>; canFin: boolean; canIban: boolean; canApprove: boolean }) {
  const { sb } = useAdmin();
  const [d, setD] = useState<ResultInfo | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [dlg, setDlg] = useState<"refund" | "iban" | "settle" | null>(null);
  const [iban, setIban] = useState<{ iban: string; holder: string; amount: number } | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<ResultInfo>(sb, "admin_expertise_result", { p_request: id });
    if (r.error) return setErr(r.error); setErr(null); setD(r.data);
  }, [sb, id]);
  useEffect(() => { void load(); }, [load]);
  const after = async (t: string) => { setMsg(t); await load(); await reload(); };
  async function openForm() {
    if (!d?.signed_path) return;
    const u = await sb.storage.from("expertise-forms").createSignedUrl(d.signed_path, 120);
    if (u.error || !u.data) return setErr("İmzalı form açılamadı: " + (u.error?.message ?? ""));
    window.open(u.data.signedUrl, "_blank", "noopener,noreferrer");
  }
  if (err) return <Msg kind="err">{err}</Msg>;
  if (!d) return null;
  const g = d.guarantee;
  const link = g ? `${SITE}/guvence/${g.token}` : null;
  const canSettle = canApprove && !!g && !g.settled_at && d.has_differences != null && (d.has_differences === true ? d.decision == null : true);
  return (
    <div className="stack" style={{ borderTop: "1px solid var(--line)", paddingTop: 8 }}>
      <h3 style={{ margin: 0 }}>Güvence, form ve sonuç</h3>
      {msg && <Msg kind="ok">{msg}</Msg>}
      {g ? (
        <p style={{ margin: 0 }}>
          <b>Güvence:</b> {fmtMoney(g.amount)} · <Badge tone={GUA[g.status]?.tone ?? "gray"}>{GUA[g.status]?.label ?? g.status}</Badge>
          {g.received_at && <small className="mute"> · {fmtDateTime(g.received_at)}{g.received_note ? ` · ${g.received_note}` : ""}</small>}<br />
          <small className="mute">Araç sahibi bağlantısı (talep eden paylaşır): </small>
          <input readOnly value={link ?? ""} onFocus={(e) => e.currentTarget.select()} style={{ width: "min(420px,100%)" }} aria-label="Araç sahibi güvence bağlantısı" />
          {g.disputed && <><br /><Badge tone="red">Araç sahibi itirazı</Badge> {g.dispute_note}</>}
        </p>
      ) : <p className="mute" style={{ margin: 0 }}>Bu talepte güvence bedeli aranmıyor.</p>}
      <p style={{ margin: 0 }}>
        <b>Islak imzalı Araç Durum Formu:</b> {d.signed_path ? <button type="button" className="qb qb-o" onClick={openForm}>Aç ↗</button> : <Badge tone="orange">Yüklenmedi</Badge>}
      </p>
      {d.declaration.length > 0 && (
        <div><b>Araç sahibinin beyanı</b>
          <ul style={{ margin: "4px 0 0", paddingLeft: 18 }}>{d.declaration.map((x, i) => <li key={i}>{x.group}: {x.item} — <b>{x.state === "has" ? "VAR" : "yok"}</b>{x.note ? ` (${x.note})` : ""}</li>)}</ul></div>
      )}
      {d.has_differences == null ? <p className="mute" style={{ margin: 0 }}>Ekspertiz sonucu henüz işaretlenmedi.</p> : (
        <div>
          <b>Sonuç:</b> {d.has_differences ? <Badge tone="red">Beyandan FARKLI</Badge> : <Badge tone="green">Beyanla uyumlu</Badge>}
          {d.differences.length > 0 && <ul style={{ margin: "4px 0 0", paddingLeft: 18 }}>{d.differences.map((x, i) => <li key={i}>{x.item ? `${x.item}: ` : ""}{x.text}</li>)}</ul>}
          {d.opinion && <p style={{ margin: "4px 0 0" }}><b>Uzman görüşü:</b> {d.opinion}</p>}
          {d.has_differences && (
            <p style={{ margin: "4px 0 0" }}>
              <b>Talep eden kararı:</b> {d.decision == null ? <>bekleniyor{d.decision_deadline ? ` (son gün ${fmtDateTime(d.decision_deadline)})` : ""}. Müşteri temsilcisi telefonla arayabilir: {d.requester.phone ?? "-"}</>
                : <>{d.decision === "agreed" ? "Farklı bilgilere rağmen anlaştı" : "Aracı almak istemiyor, ücret iade edildi"}{d.decision_by_admin ? " (admin kararı)" : ""}</>}
            </p>
          )}
        </div>
      )}
      <div className="qacts">
        {canFin && g?.status === "refund_due" && <button type="button" className="qb qb-g" onClick={() => setDlg("refund")}>Güvence iadesi yapıldı</button>}
        {canIban && g?.has_iban && g.status !== "closed" && <button type="button" className="qb qb-o" onClick={() => setDlg("iban")}>Araç sahibi IBAN'ını göster</button>}
        {canSettle && <button type="button" className="qb qb-n" onClick={() => setDlg("settle")}>Admin kararı ver</button>}
      </div>
      {iban && <Msg kind="ok">IBAN: <b>{iban.iban}</b> · Hesap sahibi: {iban.holder} · İade tutarı: {fmtMoney(iban.amount)}</Msg>}
      {dlg === "refund" && (
        <ConfirmDialog title={g?.by_card ? "Güvence karta iade edildi" : "Güvence iadesi yapıldı"} confirmLabel="İşaretle" onClose={() => setDlg(null)}
          reasonLabel={g?.by_card ? "Sağlayıcı iade numarası (zorunlu)" : "Not (dekont no vb.; isteğe bağlı)"} minReason={g?.by_card ? 3 : 0}
          text={g?.by_card ? <p>Güvence bedeli kartla ödendi: {fmtMoney(g?.amount ?? 0)} yalnızca ödeme yapılan karta iade edilir. Sağlayıcı panelinde iadeyi yaptıktan sonra iade numarasını yaz.</p> : <p>Araç sahibine {fmtMoney(g?.amount ?? 0)} havale/EFT ile gönderdin ve kayıt tamam.</p>}
          onConfirm={async (reason) => { const r = g?.by_card
              ? await rpc(sb, "admin_guarantee_card_refund_done", { p_request: id, p_ref: reason, p_note: null })
              : await rpc(sb, "admin_guarantee_refund_done", { p_request: id, p_note: reason || null }); if (r.error) return r.error; await after("Güvence iadesi işaretlendi."); return null; }} />
      )}
      {dlg === "iban" && (
        <ConfirmDialog title="Araç sahibi IBAN'ı" confirmLabel="Göster" reasonLabel="Görüntüleme gerekçesi (kayda geçer)" minReason={5} onClose={() => setDlg(null)}
          text={<p>IBAN şifreli saklanır; her görüntüleme kayıt altına alınır.</p>}
          onConfirm={async (reason) => { const r = await rpc<{ iban: string; holder: string; amount: number }>(sb, "admin_reveal_guarantee_iban", { p_request: id, p_reason: reason }); if (r.error) return r.error; setIban(r.data); return null; }} />
      )}
      {dlg === "settle" && <SettleDialog id={id} hasDiff={d.has_differences === true} onClose={() => setDlg(null)} onDone={after} />}
    </div>
  );
}

function SettleDialog({ id, hasDiff, onClose, onDone }: { id: string; hasDiff: boolean; onClose: () => void; onDone: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [o, setO] = useState<string>(hasDiff ? "agreed" : "match");
  return (
    <ConfirmDialog title="Admin kararı" confirmLabel="Kararı uygula" reasonLabel="Karar gerekçesi" minReason={5} onClose={onClose}
      text={<div className="stack">
        <p>Talep eden süresinde karar vermediyse ya da araç sahibi itiraz ettiyse paranın akıbetini sen belirlersin. Karar geri alınamaz.</p>
        {!hasDiff && <label className="chk"><input type="radio" checked={o === "match"} onChange={() => setO("match")} /> Beyanla uyumlu: ücret talep edende kalır, güvence iade edilir</label>}
        {hasDiff && <label className="chk"><input type="radio" checked={o === "agreed"} onChange={() => setO("agreed")} /> Anlaştı: ücret talep edende kalır, güvence iade edilir</label>}
        {hasDiff && <label className="chk"><input type="radio" checked={o === "not_buying"} onChange={() => setO("not_buying")} /> Almak istemiyor: talep edene ücret iade edilir, güvence ekspertiz bedeline sayılır</label>}
      </div>}
      onConfirm={async (reason) => { const r = await rpc(sb, "admin_settle_expertise", { p_request: id, p_outcome: o, p_reason: reason }); if (r.error) return r.error; await onDone("Karar uygulandı."); return null; }} />
  );
}
