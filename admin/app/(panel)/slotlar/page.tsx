"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { AUCTION_STATUS, addDaysStr, dayKey, fmtDayLong, fmtTime, istDate } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Tabs } from "@/components/ui";

type SlotAuction = { id: string; listing_id: string; status: string; bid_count: number; title: string | null; public_code: string };
type Slot = { id: string; starts_at: string; ends_at: string; capacity: number; is_active: boolean; used: number; auctions: SlotAuction[] };
type Rule = { id: string; priority: number; entry_from: string; entry_to: string; day_offset: number; target_from: string; target_to: string; is_active: boolean };

export default function SlotsPage() {
  const { hasAct } = useAdmin();
  const [tab, setTab] = useState("calendar");
  return (
    <>
      <PageHead title="Slot ve slot kuralları" sub="Açık artırmalar slotların başında başlar, bitişinde biter. Her slotun kapasitesi vardır." />
      <Tabs items={[{ key: "calendar", label: "Slot takvimi" }, { key: "rules", label: "Slot kuralları" }]} value={tab} onChange={setTab} />
      {tab === "calendar" ? <Calendar canCreate={hasAct("auction.slot.create")} canEdit={hasAct("auction.slot.edit")} /> : <Rules canEdit={hasAct("auction.slot.rule")} />}
    </>
  );
}

// ---------------- Takvim ----------------
function Calendar({ canEdit, canCreate }: { canEdit: boolean; canCreate: boolean }) {
  const { sb } = useAdmin();
  const [from, setFrom] = useState(istDate());
  const [span, setSpan] = useState(7);
  const [slots, setSlots] = useState<Slot[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [open, setOpen] = useState<Slot | null>(null);
  const [creating, setCreating] = useState(false);

  const load = useCallback(async () => {
    const r = await rpc<Slot[]>(sb, "admin_list_slots", { p_from: from, p_to: addDaysStr(from, span - 1) });
    if (r.error) { setErr(r.error); return; }
    setErr(null); setSlots(r.data ?? []);
  }, [sb, from, span]);
  useEffect(() => { void load(); }, [load]);

  const days = Array.from({ length: span }, (_, i) => addDaysStr(from, i));
  const total = (slots ?? []).reduce((a, s) => a + s.capacity, 0);
  const used = (slots ?? []).reduce((a, s) => a + s.used, 0);

  return (
    <>
      <div className="filters">
        <label className="fld"><span>Başlangıç günü</span><input type="date" value={from} onChange={(e) => e.target.value && setFrom(e.target.value)} /></label>
        <label className="fld"><span>Gün sayısı</span>
          <select value={span} onChange={(e) => setSpan(Number(e.target.value))}><option value={7}>7 gün</option><option value={14}>14 gün</option><option value={30}>30 gün</option></select></label>
        <button type="button" className="btn btn-o" style={{ alignSelf: "flex-end" }} onClick={() => setFrom(istDate())}>Bugün</button>
        {canCreate && <button type="button" className="btn btn-p" style={{ alignSelf: "flex-end" }} onClick={() => setCreating(true)}>+ Slot oluştur</button>}
      </div>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!slots && !err && <Loading />}
      {slots && (
        <>
          <div className="legend">
            <span><i style={{ background: "#fff" }} />Boş</span><span><i style={{ background: "#F4F8FF", borderColor: "#BBD0F3" }} />Kısmen dolu</span>
            <span><i style={{ background: "#FFF1F0", borderColor: "#F1B9B4" }} />Dolu</span><span><i style={{ background: "#F1F2F5", borderStyle: "dashed" }} />Kapalı</span>
            <span style={{ marginLeft: "auto" }}>Toplam kapasite {total} · dolu {used}</span>
          </div>
          {slots.length === 0 && <Empty>Bu aralıkta slot yok. {canCreate ? "“Slot oluştur” ile ekleyebilirsiniz." : ""}</Empty>}
          {days.map((day) => {
            const ds = slots.filter((s) => dayKey(s.starts_at) === day);
            if (ds.length === 0) return null;
            const du = ds.reduce((a, s) => a + s.used, 0), dc = ds.reduce((a, s) => a + s.capacity, 0);
            return (
              <section key={day} className="card slotday">
                <h2>{fmtDayLong(`${day}T12:00:00+03:00`)}<small className="mute">{ds.length} slot · {du}/{dc} dolu</small></h2>
                <div className="slotgrid">
                  {ds.map((s) => {
                    const cls = !s.is_active ? "off" : s.used >= s.capacity ? "full" : s.used > 0 ? "part" : "";
                    return (
                      <button key={s.id} type="button" className={"slotcell " + cls} onClick={() => setOpen(s)}>
                        <strong>{fmtTime(s.starts_at)}</strong>
                        <small>{s.is_active ? `${s.used}/${s.capacity} dolu` : "kapalı"}</small>
                        <div className="bar"><i style={{ width: `${Math.min(100, (s.used / s.capacity) * 100)}%` }} /></div>
                      </button>
                    );
                  })}
                </div>
              </section>
            );
          })}
        </>
      )}
      {open && <SlotModal slot={open} canEdit={canEdit} onClose={() => setOpen(null)} onSaved={async () => { setOpen(null); setOk("Slot güncellendi."); await load(); }} />}
      {creating && <CreateSlots defaultDay={from} onClose={() => setCreating(false)} onDone={async (n) => { setCreating(false); setOk(`${n} yeni slot oluşturuldu.`); await load(); }} />}
    </>
  );
}

function SlotModal({ slot, canEdit, onClose, onSaved }: { slot: Slot; canEdit: boolean; onClose: () => void; onSaved: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [cap, setCap] = useState(String(slot.capacity));
  const [active, setActive] = useState(slot.is_active);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function save() {
    const n = Number(cap);
    if (!Number.isInteger(n) || n < 1) { setErr("Kapasite 1 ya da daha büyük bir tam sayı olmalı."); return; }
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_set_slot", { p_slot: slot.id, p_capacity: n, p_active: active });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    await onSaved();
  }
  return (
    <Modal title={`${fmtDayLong(slot.starts_at)} · ${fmtTime(slot.starts_at)} – ${fmtTime(slot.ends_at)}`} onClose={onClose} footer={
      <>
        <button type="button" className="btn btn-o" onClick={onClose}>Kapat</button>
        {canEdit && <button type="button" className="btn btn-p" onClick={save} disabled={busy}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>}
      </>}>
      {err && <Msg kind="err">{err}</Msg>}
      <p className="sub">Doluluk: <strong>{slot.used}</strong> / {slot.capacity}</p>
      {canEdit && (
        <div className="formgrid">
          <label className="fld"><span>Kapasite (açık artırma sayısı)</span><input type="number" min={1} value={cap} onChange={(e) => setCap(e.target.value)} /></label>
          <label className="chk" style={{ alignSelf: "flex-end" }}><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Slot açık (yeni ilan alır)</label>
        </div>
      )}
      <h2>Bu slottaki açık artırmalar</h2>
      {slot.auctions.length === 0 ? <Empty>Henüz yerleşen ilan yok.</Empty> : (
        <div className="tcard"><table><thead><tr><th>İlan</th><th>Durum</th><th className="num">Teklif</th></tr></thead><tbody>
          {slot.auctions.map((a) => {
            const s = AUCTION_STATUS[a.status] ?? { label: a.status, tone: "gray" as const };
            return <tr key={a.id}><td><Link className="rowlink" href={`/ilanlar/${a.listing_id}`}>{a.title || "(başlıksız)"}</Link><br /><small className="mute">{a.public_code}</small></td>
              <td><Badge tone={s.tone}>{s.label}</Badge></td><td className="num">{a.bid_count}</td></tr>;
          })}
        </tbody></table></div>
      )}
    </Modal>
  );
}

function CreateSlots({ defaultDay, onClose, onDone }: { defaultDay: string; onClose: () => void; onDone: (n: number) => Promise<void> }) {
  const { sb } = useAdmin();
  const [day, setDay] = useState(defaultDay > istDate() ? defaultDay : addDaysStr(istDate(), 1));
  const [days, setDays] = useState("1");
  const [from, setFrom] = useState("09:00");
  const [to, setTo] = useState("19:00");
  const [mins, setMins] = useState("15");
  const [cap, setCap] = useState("100");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function go() {
    const nd = Number(days), nm = Number(mins), nc = Number(cap);
    if (!(nd >= 1 && nd <= 31) || !(nm >= 1) || !(nc >= 1) || to <= from) { setErr("Değerleri kontrol edin: gün sayısı 1-31, süre ve kapasite en az 1, bitiş saati başlangıçtan sonra olmalı."); return; }
    setBusy(true); setErr(null);
    let made = 0;
    for (let i = 0; i < nd; i++) {
      const r = await rpc<number>(sb, "admin_create_slots", { p_date: addDaysStr(day, i), p_from: from, p_to: to, p_minutes: nm, p_capacity: nc });
      if (r.error) { setBusy(false); setErr(`${addDaysStr(day, i)} günü oluşturulamadı: ${r.error}${made ? ` (önceki günlerde ${made} slot oluşturuldu)` : ""}`); return; }
      made += r.data ?? 0;
    }
    setBusy(false);
    await onDone(made);
  }
  return (
    <Modal title="Slot oluştur" onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" onClick={onClose} disabled={busy}>Vazgeç</button>
        <button type="button" className="btn btn-p" onClick={go} disabled={busy}>{busy ? "Oluşturuluyor…" : "Slotları oluştur"}</button>
      </>}>
      <p className="sub">Seçtiğiniz saat aralığını eşit uzunlukta slotlara böler (İstanbul saati). Aynı saatte slot varsa o atlanır.</p>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="formgrid">
        <label className="fld"><span>İlk gün</span><input type="date" value={day} onChange={(e) => setDay(e.target.value)} /></label>
        <label className="fld"><span>Kaç gün (art arda)</span><input type="number" min={1} max={31} value={days} onChange={(e) => setDays(e.target.value)} /></label>
        <label className="fld"><span>Başlangıç saati</span><input type="time" value={from} onChange={(e) => setFrom(e.target.value)} /></label>
        <label className="fld"><span>Bitiş saati</span><input type="time" value={to} onChange={(e) => setTo(e.target.value)} /></label>
        <label className="fld"><span>Slot süresi (dakika)</span><input type="number" min={1} value={mins} onChange={(e) => setMins(e.target.value)} /></label>
        <label className="fld"><span>Slot kapasitesi</span><input type="number" min={1} value={cap} onChange={(e) => setCap(e.target.value)} /></label>
      </div>
    </Modal>
  );
}

// ---------------- Kurallar ----------------
function Rules({ canEdit }: { canEdit: boolean }) {
  const { sb } = useAdmin();
  const [rules, setRules] = useState<Rule[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [edit, setEdit] = useState<Rule | "new" | null>(null);
  const [del, setDel] = useState<Rule | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<Rule[]>(sb, "admin_list_slot_rules");
    if (r.error) { setErr(r.error); return; }
    setErr(null); setRules(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  return (
    <>
      <div className="card">
        <p className="desc">Bir açık artırma ilanı onaylandığında, <strong>onay saatine uyan ilk kural</strong> (öncelik sırasıyla) hedef slotu belirler: kuraldaki gün kadar sonraki günün, hedef saat aralığındaki ilk boş slotu. Uygun slot yoksa ilan “Slot bekliyor” durumunda kalır ve elle atanır.</p>
      </div>
      {canEdit && <div className="filters"><button type="button" className="btn btn-p" onClick={() => setEdit("new")}>+ Kural ekle</button></div>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!rules && !err && <Loading />}
      {rules && rules.length === 0 && <Empty>Henüz kural yok. Kural yoksa onaylanan açık artırma ilanları slot bekler.</Empty>}
      {rules && rules.length > 0 && (
        <div className="tcard"><table>
          <thead><tr><th>Öncelik</th><th>İlan şu saatler arasında onaylanırsa</th><th>Kaç gün sonra</th><th>Hedef slot saatleri</th><th>Durum</th><th></th></tr></thead>
          <tbody>{rules.map((r) => (
            <tr key={r.id}>
              <td>{r.priority}</td><td>{r.entry_from} – {r.entry_to}{r.entry_from > r.entry_to ? " (gece yarısını geçer)" : ""}</td>
              <td>{r.day_offset === 0 ? "Aynı gün" : r.day_offset === 1 ? "Ertesi gün" : `${r.day_offset} gün sonra`}</td>
              <td>{r.target_from} – {r.target_to}</td>
              <td><Badge tone={r.is_active ? "green" : "gray"}>{r.is_active ? "Aktif" : "Kapalı"}</Badge></td>
              <td>{canEdit && <div className="row"><button type="button" className="btn btn-o btn-s" onClick={() => setEdit(r)}>Düzenle</button>
                <button type="button" className="btn btn-o btn-s" onClick={() => setDel(r)}>Sil</button></div>}</td>
            </tr>))}</tbody>
        </table></div>
      )}
      {edit && <RuleForm rule={edit === "new" ? null : edit} onClose={() => setEdit(null)} onSaved={async () => { setEdit(null); setOk("Kural kaydedildi."); await load(); }} />}
      {del && <ConfirmDialog title="Kuralı sil" confirmLabel="Sil" danger onClose={() => setDel(null)}
        text={<p>{del.entry_from}–{del.entry_to} saatleri arası kural silinecek. Mevcut açık artırmalar etkilenmez.</p>}
        onConfirm={async () => { const r = await rpc(sb, "admin_delete_slot_rule", { p_id: del.id }); if (r.error) return r.error; setOk("Kural silindi."); await load(); return null; }} />}
    </>
  );
}

function RuleForm({ rule, onClose, onSaved }: { rule: Rule | null; onClose: () => void; onSaved: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [f, setF] = useState({
    priority: String(rule?.priority ?? 100), entry_from: rule?.entry_from ?? "00:00", entry_to: rule?.entry_to ?? "12:00",
    day_offset: String(rule?.day_offset ?? 1), target_from: rule?.target_from ?? "09:00", target_to: rule?.target_to ?? "12:00", is_active: rule?.is_active ?? true,
  });
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const set = (k: keyof typeof f, v: string | boolean) => setF((p) => ({ ...p, [k]: v }));
  async function save() {
    const pr = Number(f.priority), off = Number(f.day_offset);
    if (!Number.isInteger(pr) || !Number.isInteger(off) || off < 0 || off > 30) { setErr("Öncelik tam sayı, gün farkı 0-30 arası olmalı."); return; }
    if (f.target_to <= f.target_from) { setErr("Hedef bitiş saati başlangıçtan sonra olmalı."); return; }
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_save_slot_rule", {
      p_id: rule?.id ?? null, p_priority: pr, p_entry_from: f.entry_from, p_entry_to: f.entry_to, p_day_offset: off,
      p_target_from: f.target_from, p_target_to: f.target_to, p_active: f.is_active,
    });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    await onSaved();
  }
  return (
    <Modal title={rule ? "Kuralı düzenle" : "Yeni slot kuralı"} onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" onClick={onClose} disabled={busy}>Vazgeç</button>
        <button type="button" className="btn btn-p" onClick={save} disabled={busy}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>
      </>}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="formgrid">
        <label className="fld"><span>Öncelik (küçük olan önce)</span><input type="number" value={f.priority} onChange={(e) => set("priority", e.target.value)} /></label>
        <label className="fld"><span>Onay saati: başlangıç</span><input type="time" value={f.entry_from} onChange={(e) => set("entry_from", e.target.value)} /></label>
        <label className="fld"><span>Onay saati: bitiş</span><input type="time" value={f.entry_to} onChange={(e) => set("entry_to", e.target.value)} /></label>
        <label className="fld"><span>Kaç gün sonrasına (0 = aynı gün)</span><input type="number" min={0} max={30} value={f.day_offset} onChange={(e) => set("day_offset", e.target.value)} /></label>
        <label className="fld"><span>Hedef slot: başlangıç</span><input type="time" value={f.target_from} onChange={(e) => set("target_from", e.target.value)} /></label>
        <label className="fld"><span>Hedef slot: bitiş</span><input type="time" value={f.target_to} onChange={(e) => set("target_to", e.target.value)} /></label>
      </div>
      <label className="chk"><input type="checkbox" checked={f.is_active} onChange={(e) => set("is_active", e.target.checked)} /> Kural aktif</label>
      <p className="sub">Başlangıç saati bitişten büyükse aralık gece yarısını geçer (örnek 22:00 – 06:00).</p>
    </Modal>
  );
}
