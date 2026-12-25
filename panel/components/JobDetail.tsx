"use client";
import { useRef, useState, type RefObject } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { dt, getPosition, rpc, STATUS, type Job } from "@/lib/api";
import FormFill from "./FormFill";
import ResultForm from "./ResultForm";

export default function JobDetail({ job: j, onBack, onChanged }: { job: Job; onBack: () => void; onChanged: () => Promise<void> }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [reason, setReason] = useState("");
  const [td, setTd] = useState(""); const [op, setOp] = useState("");
  const photoRef = useRef<HTMLInputElement>(null);
  const pdfRef = useRef<HTMLInputElement>(null);

  const isValet = j.role === "valet";
  const isDealer = j.role === "dealer";
  // Raporu franchise bayide bayi, anlaşmalı firmada vale yükler; sonucu da aynı kişi işaretler
  const reportActor = (j.dealer_kind === "franchise") === isDealer;

  async function act(fn: string, args: Record<string, unknown>, ok: string) {
    setBusy(true); setMsg(null);
    const r = await rpc(sb, fn, args);
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: ok }); await onChanged();
  }

  async function markStatus(s: "picked_up" | "inspecting", ok: string) {
    setBusy(true); setMsg(null);
    const pos = await getPosition();
    const r = await rpc(sb, "valet_mark_status", { p_id: j.id, p_status: s, p_lat: pos.lat, p_lng: pos.lng, p_note: null });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: ok }); await onChanged();
  }
  async function uploadPhotos(files: FileList | null, phase: "pickup" | "return") {
    if (!files || files.length === 0) return;
    setBusy(true); setMsg(null);
    let n = 0;
    for (const f of Array.from(files)) {
      const ext = f.type === "image/png" ? "png" : f.type === "image/webp" ? "webp" : "jpg";
      const path = `${j.id}/${phase}-${Date.now()}-${n}.${ext}`;
      const up = await sb.storage.from("expertise-photos").upload(path, f, { contentType: f.type, upsert: false });
      if (up.error) { setBusy(false); return setMsg({ kind: "err", text: "Fotoğraf yüklenemedi: " + up.error.message }); }
      const r = await rpc(sb, "valet_add_photo", { p_id: j.id, p_phase: phase, p_path: path });
      if (r.error) { setBusy(false); return setMsg({ kind: "err", text: r.error }); }
      n++;
    }
    setBusy(false); if (photoRef.current) photoRef.current.value = "";
    setMsg({ kind: "ok", text: `${n} fotoğraf eklendi.` }); await onChanged();
  }
  async function uploadReport(files: FileList | null) {
    const f = files?.[0]; if (!f) return;
    if (f.type !== "application/pdf") return setMsg({ kind: "err", text: "Rapor PDF olmalı." });
    setBusy(true); setMsg(null);
    const path = `${j.id}/rapor-${Date.now()}.pdf`;
    const up = await sb.storage.from("expertise-reports").upload(path, f, { contentType: "application/pdf", upsert: false });
    if (up.error) { setBusy(false); return setMsg({ kind: "err", text: "Rapor yüklenemedi: " + up.error.message }); }
    const r = await rpc(sb, "upload_expertise_report", { p_id: j.id, p_path: path });
    setBusy(false); if (pdfRef.current) pdfRef.current.value = "";
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Rapor yüklendi." }); await onChanged();
  }
  async function complete() {
    setBusy(true); setMsg(null);
    const pos = await getPosition();
    const r = await rpc(sb, "valet_complete_job", { p_id: j.id, p_lat: pos.lat, p_lng: pos.lng });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "İş tamamlandı; yönetici onayına gitti." }); await onChanged();
  }

  const s = j.status;
  const formOpen = j.can_form;
  return (
    <>
      <button type="button" className="btn" style={{ justifySelf: "start" }} onClick={onBack}>← İşlerime dön</button>
      <section className="card">
        <div className="row" style={{ justifyContent: "space-between" }}><h2>{j.code}</h2><span className="badge">{STATUS[s] ?? s}</span></div>
        <dl className="kv">
          <div><dt>Araç</dt><dd>{j.car_name ?? "-"} · {j.year} · {j.km.toLocaleString("tr-TR")} km</dd></div>
          <div><dt>Plaka</dt><dd>{j.plate ?? <span className="mute">İşi kabul edince görünür</span>}</dd></div>
          <div><dt>Paket</dt><dd>{j.package_name}</dd></div>
          <div><dt>Bayi</dt><dd>{j.dealer}{j.dealer_address ? <><br /><span className="mute" style={{ fontWeight: 400 }}>{j.dealer_address}{j.dealer_phone ? ` · ${j.dealer_phone}` : ""}</span></> : null}</dd></div>
          {j.delivery_mode === "self"
            ? <div><dt>Teslim</dt><dd>Araç sahibi getirecek{j.appointment_at ? ` · ${dt.format(new Date(j.appointment_at))}` : ""}</dd></div>
            : <div><dt>Adres</dt><dd>{j.address ?? <span className="mute">İşi kabul edince görünür</span>}{j.city ? ` (${j.city})` : ""}</dd></div>}
          {j.owner_name && <div><dt>Araç sahibi</dt><dd>{j.owner_name}{j.owner_phone ? <> · <a href={`tel:${j.owner_phone}`}>{j.owner_phone}</a></> : null}</dd></div>}
        </dl>
        {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      </section>

      {isValet && s === "assigned" && (
        <section className="card">
          <h3>İşi kabul et</h3>
          <div className="row"><button type="button" className="btn btn-p" disabled={busy} onClick={() => act("valet_decide_job", { p_id: j.id, p_accept: true, p_reason: null }, "İşi kabul ettin.")}>Kabul et</button></div>
          <label className="fld"><span>Reddedersen nedeni</span><input value={reason} onChange={(e) => setReason(e.target.value)} /></label>
          <button type="button" className="btn btn-r" disabled={busy || reason.trim().length < 3} onClick={() => act("valet_decide_job", { p_id: j.id, p_accept: false, p_reason: reason }, "İşi reddettin; yeniden atanacak.")}>Reddet</button>
        </section>
      )}

      {formOpen && <FormFill job={j} onChanged={onChanged} />}

      {isValet && s === "accepted" && (
        <section className="card">
          <h3>Araç teslim alma</h3>
          <p className="mute">Önce Araç Durum Formunu doldurtup <b>ıslak imza</b> ile imzalat, imzalı formun fotoğrafını yükle; sonra aracın teslim alma fotoğraflarını çek (en az {j.min_photos}).</p>
          <PhotoBox phase="pickup" count={j.pickup_photos} min={j.min_photos} busy={busy} inputRef={photoRef} onFiles={uploadPhotos} />
          <button type="button" className="btn btn-p" disabled={busy || !j.form_signed || j.pickup_photos < j.min_photos} onClick={() => markStatus("picked_up", "Araç teslim alındı olarak işaretlendi.")}>Aracı teslim aldım</button>
          {!j.form_signed && <p className="alert alert-err">İmzalı form yüklenmeden araç teslim alınamaz.</p>}
        </section>
      )}
      {isDealer && j.delivery_mode === "self" && s === "approved" && (
        <section className="card">
          <h3>Araç sahibi aracı getirdi</h3>
          <p className="mute">Araç sahibine Araç Durum Formunu doldurtup <b>ıslak imza</b> ile imzalat, fotoğrafını yükle; ardından aracı teslim al.</p>
          <button type="button" className="btn btn-p" disabled={busy || !j.form_signed} onClick={() => act("dealer_receive_car", { p_id: j.id, p_note: null }, "Araç teslim alındı.")}>Aracı teslim aldım</button>
          {!j.form_signed && <p className="alert alert-err">İmzalı form yüklenmeden araç teslim alınamaz.</p>}
        </section>
      )}

      {s === "picked_up" && (
        <section className="card">
          <h3>Ekspertiz</h3>
          <button type="button" className="btn btn-p" disabled={busy || !(isDealer ? true : reportActor || isValet)}
            onClick={() => isDealer ? act("dealer_start_inspection", { p_id: j.id }, "Ekspertiz başladı.") : markStatus("inspecting", "Ekspertiz başladı.")}>Ekspertiz başladı</button>
        </section>
      )}

      {j.can_result && <ResultForm job={j} onChanged={onChanged} />}

      {reportActor && ["inspecting", "report_uploaded", "picked_up"].includes(s) && (
        <section className="card">
          <h3>Ekspertiz raporu (PDF)</h3>
          <p className="mute">Önce yukarıdan <b>sonucu</b> (beyanla uyumlu / farklı) ve uzman görüşünü işaretle; sonra raporu yükle. Yüklenen rapor: {j.report_count}</p>
          <input ref={pdfRef} type="file" accept="application/pdf" disabled={busy || j.has_differences == null} onChange={(e) => uploadReport(e.target.files)} />
          {j.has_differences == null && <p className="alert alert-err">Sonuç işaretlenmeden rapor yüklenemez.</p>}
        </section>
      )}

      {isDealer && s === "report_uploaded" && (
        <section className="card"><h3>Aracı teslim et</h3>
          <button type="button" className="btn btn-p" disabled={busy} onClick={() => act("dealer_hand_over_car", { p_id: j.id }, "Araç teslim edildi olarak işaretlendi.")}>Aracı teslim ettim</button></section>
      )}

      {isValet && s === "report_uploaded" && (
        <section className="card">
          <h3>Aracı geri teslim</h3>
          <p className="mute">Aracı geri verirken fotoğraf çek (en az {j.min_photos}) ve formu doldur.</p>
          <PhotoBox phase="return" count={j.return_photos} min={j.min_photos} busy={busy} inputRef={photoRef} onFiles={uploadPhotos} />
          <label className="fld"><span>Test sürüşü notu</span><textarea value={td} onChange={(e) => setTd(e.target.value)} rows={2} /></label>
          <label className="fld"><span>Vale görüşü</span><textarea value={op} onChange={(e) => setOp(e.target.value)} rows={2} /></label>
          <button type="button" className="btn" disabled={busy || td.trim().length < 5 || op.trim().length < 5} onClick={() => act("valet_submit_form", { p_id: j.id, p_test_drive: td, p_opinion: op }, "Form kaydedildi.")}>Formu kaydet {j.valet_form_done ? "✓" : ""}</button>
          <button type="button" className="btn btn-p" disabled={busy || !j.valet_form_done || j.return_photos < j.min_photos} onClick={complete}>İşi tamamladım</button>
        </section>
      )}
    </>
  );
}

function PhotoBox({ phase, count, min, busy, inputRef, onFiles }: {
  phase: "pickup" | "return"; count: number; min: number; busy: boolean;
  inputRef: RefObject<HTMLInputElement | null>; onFiles: (f: FileList | null, phase: "pickup" | "return") => void;
}) {
  return (
    <div className="fld">
      <span>{phase === "pickup" ? "Teslim alma" : "Geri verme"} fotoğrafları: <b>{count}</b> / en az {min}</span>
      <input ref={inputRef} type="file" accept="image/*" capture="environment" multiple disabled={busy} onChange={(e) => onFiles(e.target.files, phase)} />
    </div>
  );
}
