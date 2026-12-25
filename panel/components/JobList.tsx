"use client";
import { dt, STATUS, type Job } from "@/lib/api";

const ACTIVE = ["assigned", "accepted", "picked_up", "inspecting", "report_uploaded", "approved"];

export default function JobList({ jobs, onOpen }: { jobs: Job[] | null; onOpen: (id: string) => void }) {
  if (!jobs) return <p>Yükleniyor…</p>;
  const act = jobs.filter((j) => ACTIVE.includes(j.status));
  const past = jobs.filter((j) => !ACTIVE.includes(j.status));
  const card = (j: Job) => (
    <button key={j.id} type="button" className="card" style={{ textAlign: "left", cursor: "pointer" }} onClick={() => onOpen(j.id)}>
      <div className="row" style={{ justifyContent: "space-between" }}>
        <b>{j.code}</b><span className={`badge ${j.status === "assigned" ? "badge-y" : ""}`}>{STATUS[j.status] ?? j.status}</span>
      </div>
      <div>{j.car_name ?? "-"} · {j.year} · {j.km.toLocaleString("tr-TR")} km</div>
      <div className="mute">{j.city ?? ""} · {j.delivery_mode === "self" ? `Araç sahibi getirecek${j.appointment_at ? " · " + dt.format(new Date(j.appointment_at)) : ""}` : "Vale ile alım"}</div>
      {!j.form_signed && ["approved", "assigned", "accepted"].includes(j.status) && <span className="badge badge-r">İmzalı form bekleniyor</span>}
    </button>
  );
  return (
    <>
      <h2 style={{ margin: 0 }}>İşlerim</h2>
      {act.length === 0 && <p className="mute">Şu an aktif iş yok. Yeni iş atandığında burada görünür (liste kendiliğinden yenilenir).</p>}
      {act.map(card)}
      {past.length > 0 && <><h3 style={{ margin: "8px 0 0" }}>Tamamlananlar</h3>{past.map(card)}</>}
    </>
  );
}
