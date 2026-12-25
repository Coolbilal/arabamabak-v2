"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { dt, istDay, rpc, STATUS, WEEKDAYS, type Job, type Schedule } from "@/lib/api";

type Day = { is_open: boolean; open: string; close: string };
const timeOptions = (a: string, b: string) => {
  const out: string[] = []; let [h, m] = a.split(":").map(Number); const [eh, em] = b.split(":").map(Number);
  while (h < eh || (h === eh && m <= em)) { out.push(`${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`); m += 30; if (m >= 60) { m = 0; h += 1; } }
  return out;
};

// Bayi: haftalık çalışma saatleri, saat başı araç kapasitesi ve günlük randevu listesi
export default function ScheduleView({ jobs, onOpen }: { jobs: Job[] | null; onOpen: (id: string) => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [s, setS] = useState<Schedule | null>(null);
  const [days, setDays] = useState<Day[]>([]);
  const [cap, setCap] = useState("");
  const [msg, setMsg] = useState<{ ok: boolean; t: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [day, setDay] = useState(istDay(new Date()));

  const load = useCallback(async () => {
    const r = await rpc<Schedule>(sb, "dealer_get_schedule");
    if (r.error || !r.data) return setMsg({ ok: false, t: r.error ?? "Ayarlar okunamadı" });
    setS(r.data);
    setDays(r.data.hours.map((h) => ({ is_open: h.is_open, open: h.open ?? r.data!.limit_open, close: h.close ?? r.data!.limit_close })));
    setCap(r.data.capacity ? String(r.data.capacity) : "");
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const opts = useMemo(() => (s ? timeOptions(s.limit_open, s.limit_close) : []), [s]);
  const upd = (i: number, p: Partial<Day>) => setDays(days.map((d, k) => (k === i ? { ...d, ...p } : d)));

  async function save() {
    setBusy(true); setMsg(null);
    const r = await rpc<{ conflicts: number }>(sb, "dealer_save_schedule", {
      p_hours: days.map((d, i) => ({ weekday: i + 1, is_open: d.is_open, open: d.is_open ? d.open : null, close: d.is_open ? d.close : null })),
      p_capacity: cap ? Number(cap) : null,
    });
    setBusy(false);
    if (r.error) return setMsg({ ok: false, t: r.error });
    const c = r.data?.conflicts ?? 0;
    setMsg({ ok: true, t: c > 0 ? `Kaydedildi. Yeni saatlerin dışında kalan ${c} önceden alınmış randevu var; bunlar iptal edilmedi, talep edenle konuşman gerekebilir.` : "Randevu saatlerin kaydedildi." });
    void load();
  }

  const appts = (jobs ?? []).filter((j) => j.delivery_mode === "self" && j.appointment_at && j.status !== "cancelled" && istDay(j.appointment_at) === day)
    .sort((a, b) => (a.appointment_at! < b.appointment_at! ? -1 : 1));
  const upcoming = (jobs ?? []).filter((j) => j.delivery_mode === "self" && j.appointment_at && j.status !== "cancelled" && new Date(j.appointment_at) > new Date()).length;
  const shift = (n: number) => { const d = new Date(day + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() + n); setDay(d.toISOString().slice(0, 10)); };

  return (
    <>
      <h2 style={{ margin: 0 }}>Randevular</h2>
      <section className="card">
        <h3>Günlük randevu listesi</h3>
        <div className="row" style={{ justifyContent: "space-between" }}>
          <button type="button" className="btn" onClick={() => shift(-1)} aria-label="Önceki gün">‹</button>
          <input type="date" value={day} onChange={(e) => e.target.value && setDay(e.target.value)} style={{ font: "inherit", padding: 8, border: "1px solid #b9bdca", borderRadius: 8 }} />
          <button type="button" className="btn" onClick={() => shift(1)} aria-label="Sonraki gün">›</button>
        </div>
        <button type="button" className="btn" onClick={() => setDay(istDay(new Date()))}>Bugün</button>
        {appts.length === 0 ? <p className="mute" style={{ margin: 0 }}>Bu gün için randevu yok. Önümüzdeki toplam randevu: {upcoming}.</p> : appts.map((j) => (
          <button key={j.id} type="button" className="item" style={{ background: "none", border: 0, borderTop: "1px solid var(--line)", textAlign: "left", cursor: "pointer", font: "inherit" }} onClick={() => onOpen(j.id)}>
            <span className="row" style={{ justifyContent: "space-between" }}><b>{dt.format(new Date(j.appointment_at!)).slice(-5)} · {j.code}</b><span className="badge">{STATUS[j.status] ?? j.status}</span></span>
            <span>{j.car_name ?? "-"} · {j.year}</span>
            <span className="mute">Araç sahibi: {j.owner_name ?? "-"}{j.owner_phone ? " · " + j.owner_phone : ""}</span>
          </button>
        ))}
      </section>

      {s && (
        <section className="card">
          <h3>Çalışma saatlerim</h3>
          <p className="mute" style={{ margin: 0, fontSize: 13 }}>
            Araç sahipleri yalnızca burada açık bıraktığın gün ve saatlerden randevu alabilir. Genel sınır {s.limit_open}–{s.limit_close}; saatler saat başı ya da buçuk olur.
            {!s.custom && " Şu an kendi saatini kaydetmedin: genel saatler geçerli."}
          </p>
          {days.map((d, i) => (
            <div key={i} className="item">
              <label className="row" style={{ gap: 10 }}>
                <input type="checkbox" checked={d.is_open} onChange={(e) => upd(i, { is_open: e.target.checked })} style={{ width: 22, height: 22 }} />
                <b style={{ minWidth: 90 }}>{WEEKDAYS[i]}</b>{!d.is_open && <span className="mute">Kapalı</span>}
              </label>
              {d.is_open && (
                <div className="row">
                  <select aria-label={`${WEEKDAYS[i]} açılış`} value={d.open} onChange={(e) => upd(i, { open: e.target.value })} style={{ font: "inherit", padding: 8, borderRadius: 8 }}>{opts.slice(0, -1).map((t) => <option key={t}>{t}</option>)}</select>
                  <span>–</span>
                  <select aria-label={`${WEEKDAYS[i]} kapanış`} value={d.close} onChange={(e) => upd(i, { close: e.target.value })} style={{ font: "inherit", padding: 8, borderRadius: 8 }}>{opts.slice(1).map((t) => <option key={t}>{t}</option>)}</select>
                </div>
              )}
            </div>
          ))}
          <label className="fld"><span>Saat başı araç kapasitesi (boş = genel ayar: {s.default_capacity})</span>
            <input type="number" min={1} max={20} value={cap} onChange={(e) => setCap(e.target.value)} inputMode="numeric" /></label>
          {msg && <p className={`alert ${msg.ok ? "alert-ok" : "alert-err"}`} role="alert">{msg.t}</p>}
          <button type="button" className="btn btn-p" disabled={busy} onClick={save}>{busy ? "Kaydediliyor…" : "Saatlerimi kaydet"}</button>
        </section>
      )}
    </>
  );
}
