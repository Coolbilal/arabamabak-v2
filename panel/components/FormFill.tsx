"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc, type Job } from "@/lib/api";

type Item = { id: string; name: string; state: "none" | "has" | null; note: string | null };
type Group = { id: string; name: string; items: Item[] };
type Form = { signed_path: string | null; signed_at: string | null; groups: Group[] };

// Araç Durum Formu: araç sahibinin beyanı maddeler halinde işaretlenir; ıslak imzalı kâğıdın fotoğrafı yüklenir.
export default function FormFill({ job, onChanged }: { job: Job; onChanged: () => Promise<void> }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [form, setForm] = useState<Form | null>(null);
  const [ans, setAns] = useState<Record<string, { state: "none" | "has" | null; note: string }>>({});
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);

  const load = useCallback(async () => {
    const r = await rpc<Form>(sb, "get_request_form", { p_request: job.id });
    if (r.error || !r.data) return setMsg({ kind: "err", text: r.error ?? "Form açılamadı." });
    setForm(r.data);
    const a: Record<string, { state: "none" | "has" | null; note: string }> = {};
    r.data.groups.forEach((g) => g.items.forEach((i) => { a[i.id] = { state: i.state, note: i.note ?? "" }; }));
    setAns(a);
  }, [sb, job.id]);
  useEffect(() => { void load(); }, [load]);

  const all = form?.groups.flatMap((g) => g.items) ?? [];
  const done = all.length > 0 && all.every((i) => ans[i.id]?.state);
  const payload = () => all.filter((i) => ans[i.id]?.state).map((i) => ({ item_id: i.id, state: ans[i.id].state, note: ans[i.id].note.trim() || null }));

  async function save(path?: string) {
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "save_request_form", { p_request: job.id, p_answers: payload(), p_signed_path: path ?? null });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: path ? "İmzalı form yüklendi." : "Cevaplar kaydedildi." });
    await load(); await onChanged();
  }
  async function upload(files: FileList | null) {
    const f = files?.[0]; if (!f) return;
    if (!done) return setMsg({ kind: "err", text: "Önce tüm maddeleri işaretle." });
    setBusy(true); setMsg(null);
    const ext = f.type === "application/pdf" ? "pdf" : f.type === "image/png" ? "png" : "jpg";
    const path = `${job.id}/imza-${Date.now()}.${ext}`;
    const up = await sb.storage.from("expertise-forms").upload(path, f, { contentType: f.type, upsert: false });
    if (up.error) { setBusy(false); return setMsg({ kind: "err", text: "Dosya yüklenemedi: " + up.error.message }); }
    setBusy(false);
    await save(path);
    if (fileRef.current) fileRef.current.value = "";
  }

  if (!form) return <section className="card"><h3>Araç Durum Formu</h3><p className="mute">Yükleniyor…</p></section>;
  return (
    <section className="card">
      <h3>Araç Durum Formu {job.form_signed && <span className="badge badge-g">İmzalı form yüklendi</span>}</h3>
      <p className="mute">Her maddeyi araç sahibine sor; <b>var</b> dediklerinin açıklamasını yaz. Sonra formu çıktı alıp araç sahibine <b>ıslak imza</b> ile imzalat ve imzalı kâğıdın fotoğrafını yükle. Boş form: <a href="/ekspertiz-formu" target="_blank" rel="noopener noreferrer">yazdırılabilir form ↗</a> (arabamabak.com).</p>
      {form.groups.map((g) => (
        <div key={g.id}>
          <b>{g.name}</b>
          {g.items.map((i) => (
            <div key={i.id} className="item">
              <span>{i.name}</span>
              <div className="row">
                <label><input type="radio" name={i.id} checked={ans[i.id]?.state === "none"} onChange={() => setAns((o) => ({ ...o, [i.id]: { state: "none", note: o[i.id]?.note ?? "" } }))} /> Yok</label>
                <label><input type="radio" name={i.id} checked={ans[i.id]?.state === "has"} onChange={() => setAns((o) => ({ ...o, [i.id]: { state: "has", note: o[i.id]?.note ?? "" } }))} /> Var</label>
              </div>
              {ans[i.id]?.state === "has" && (
                <input placeholder="Açıklama (örn. ön tampon boyalı)" maxLength={300} value={ans[i.id]?.note ?? ""} onChange={(e) => setAns((o) => ({ ...o, [i.id]: { state: "has", note: e.target.value } }))}
                  style={{ font: "inherit", padding: 8, border: "1px solid #b9bdca", borderRadius: 8 }} />
              )}
            </div>
          ))}
        </div>
      ))}
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      <div className="row">
        <button type="button" className="btn" disabled={busy || payload().length === 0} onClick={() => save()}>Cevapları kaydet</button>
      </div>
      <label className="fld"><span>İmzalı formun fotoğrafı ya da PDF'i {done ? "" : "(önce tüm maddeleri işaretle)"}</span>
        <input ref={fileRef} type="file" accept="image/*,application/pdf" capture="environment" disabled={busy || !done} onChange={(e) => upload(e.target.files)} /></label>
    </section>
  );
}
