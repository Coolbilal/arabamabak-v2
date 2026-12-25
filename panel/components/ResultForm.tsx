"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc, type Job } from "@/lib/api";

type Group = { id: string; name: string; items: { id: string; name: string }[] };
type Diff = { item_id: string; text: string };

// Ekspertiz sonucu: beyanla uyumlu mu, farklıysa hangi maddeler + uzman görüşü
export default function ResultForm({ job, onChanged }: { job: Job; onChanged: () => Promise<void> }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [groups, setGroups] = useState<Group[]>([]);
  const [mode, setMode] = useState<"match" | "diff" | "">(job.has_differences == null ? "" : job.has_differences ? "diff" : "match");
  const [diffs, setDiffs] = useState<Diff[]>([{ item_id: "", text: "" }]);
  const [opinion, setOpinion] = useState("");
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => { void rpc<Group[]>(sb, "list_form_items").then((r) => setGroups(r.data ?? [])); }, [sb]);

  const ok = mode === "match" || (mode === "diff" && opinion.trim().length >= 10 && diffs.some((d) => d.text.trim().length >= 2) && diffs.every((d) => !d.item_id && !d.text.trim() || d.text.trim().length >= 2));
  async function save() {
    setBusy(true); setMsg(null);
    const items = mode === "diff" ? diffs.filter((d) => d.text.trim()).map((d) => ({ item_id: d.item_id || null, text: d.text.trim() })) : [];
    const r = await rpc(sb, "submit_expertise_result", { p_request: job.id, p_has_differences: mode === "diff", p_items: items, p_opinion: opinion.trim() || null });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: mode === "diff" ? "Sonuç 'beyandan farklı' olarak kaydedildi; talep edene bildirildi." : "Sonuç 'beyanla uyumlu' olarak kaydedildi." });
    await onChanged();
  }
  return (
    <section className="card">
      <h3>Ekspertiz sonucu {job.has_differences != null && <span className={`badge ${job.has_differences ? "badge-r" : "badge-g"}`}>{job.has_differences ? "Farklı" : "Uyumlu"}</span>}</h3>
      <p className="mute">Ekspertiz sonucunu, araç sahibinin imzalı formdaki beyanıyla karşılaştırarak işaretle.</p>
      <label className="chk"><input type="radio" name="res" checked={mode === "match"} onChange={() => setMode("match")} /> Beyanla uyumlu</label>
      <label className="chk"><input type="radio" name="res" checked={mode === "diff"} onChange={() => setMode("diff")} /> Beyandan farklı çıktı</label>
      {mode === "diff" && (
        <>
          {diffs.map((d, i) => (
            <div key={i} className="item">
              <select value={d.item_id} onChange={(e) => setDiffs((o) => o.map((x, k) => k === i ? { ...x, item_id: e.target.value } : x))} style={{ font: "inherit", padding: 8 }}>
                <option value="">Form maddesi (isteğe bağlı)</option>
                {groups.map((g) => <optgroup key={g.id} label={g.name}>{g.items.map((it) => <option key={it.id} value={it.id}>{it.name}</option>)}</optgroup>)}
              </select>
              <input placeholder="Farkın açıklaması (örn. tavan sacı değişmiş)" maxLength={300} value={d.text}
                onChange={(e) => setDiffs((o) => o.map((x, k) => k === i ? { ...x, text: e.target.value } : x))} style={{ font: "inherit", padding: 8, border: "1px solid #b9bdca", borderRadius: 8 }} />
            </div>
          ))}
          <button type="button" className="btn" onClick={() => setDiffs((o) => [...o, { item_id: "", text: "" }])}>+ Madde ekle</button>
        </>
      )}
      <label className="fld"><span>Uzman görüşü {mode === "diff" ? "(zorunlu, en az 10 karakter)" : "(isteğe bağlı)"}</span>
        <textarea rows={3} maxLength={2000} value={opinion} onChange={(e) => setOpinion(e.target.value)} /></label>
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      <button type="button" className="btn btn-p" disabled={busy || !mode || !ok} onClick={save}>Sonucu kaydet</button>
    </section>
  );
}
