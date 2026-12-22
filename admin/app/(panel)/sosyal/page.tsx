"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Loading, Modal, Msg, PageHead, fmtDate } from "@/components/ui";

type S = { key: string; value: unknown; area: string; updated_at: string; editable: boolean };
type H = { old: unknown; new: unknown; at: string; by: string };

// Sitenin alt bilgisindeki sıra ile aynı. Adres boşsa sitede simge görünmez.
const PLATFORMS: { key: string; label: string; ph: string }[] = [
  { key: "social.facebook", label: "Facebook", ph: "https://www.facebook.com/sayfaadi" },
  { key: "social.instagram", label: "Instagram", ph: "https://www.instagram.com/hesapadi" },
  { key: "social.x", label: "X (Twitter)", ph: "https://x.com/hesapadi" },
  { key: "social.youtube", label: "YouTube", ph: "https://www.youtube.com/@kanaladi" },
  { key: "social.tiktok", label: "TikTok", ph: "https://www.tiktok.com/@hesapadi" },
  { key: "social.linkedin", label: "LinkedIn", ph: "https://www.linkedin.com/company/sayfaadi" },
  { key: "social.telegram", label: "Telegram", ph: "https://t.me/kanaladi" },
  { key: "social.whatsapp", label: "WhatsApp", ph: "https://wa.me/905XXXXXXXXX" },
];

// Sunucudaki kuralın aynısı: https:// ile başlar, boşluk ve < > " içermez, en çok 200 karakter.
const okUrl = (v: string) => v === "" || (/^https:\/\/[^\s<>"']+$/.test(v) && v.length <= 200);

export default function Sosyal() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Record<string, S>>({});
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [loaded, setLoaded] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [hist, setHist] = useState<{ key: string; label: string; rows: H[] } | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<S[]>(sb, "admin_list_settings");
    if (r.error) { setMsg({ kind: "err", text: r.error }); return; }
    const m: Record<string, S> = {};
    (r.data ?? []).forEach((s) => { if (s.key.startsWith("social.")) m[s.key] = s; });
    setRows(m);
    setLoaded(true);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const saved = (k: string) => String(rows[k]?.value ?? "");
  const cur = (k: string) => (k in draft ? draft[k] : saved(k));
  const changed = PLATFORMS.filter((p) => p.key in draft && draft[p.key].trim() !== saved(p.key));
  const canEdit = PLATFORMS.some((p) => rows[p.key]?.editable);

  async function saveAll() {
    setMsg(null);
    for (const p of changed) {
      if (!okUrl(draft[p.key].trim())) return setMsg({ kind: "err", text: `${p.label}: adres https:// ile başlamalı, boşluk içermemeli, en çok 200 karakter olmalı.` });
    }
    setBusy(true);
    const done: string[] = [];
    for (const p of changed) {
      const r = await rpc(sb, "admin_set_setting", { p_key: p.key, p_value: draft[p.key].trim() });
      if (r.error) { setBusy(false); await load(); return setMsg({ kind: "err", text: `${p.label}: ${r.error}${done.length ? ` (kaydedilenler: ${done.join(", ")})` : ""}` }); }
      done.push(p.label);
      setDraft((d) => { const n = { ...d }; delete n[p.key]; return n; });
    }
    setBusy(false);
    await load();
    setMsg({ kind: "ok", text: `Kaydedildi: ${done.join(", ")}.` });
  }

  async function showHist(p: { key: string; label: string }) {
    const r = await rpc<H[]>(sb, "admin_setting_history", { p_key: p.key, p_limit: 20 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setHist({ key: p.key, label: p.label, rows: r.data ?? [] });
  }

  const filled = PLATFORMS.filter((p) => saved(p.key) !== "").length;

  return (
    <>
      <PageHead title="Sosyal medya hesapları" sub="Sitenin alt bilgisinde görünen simgelerin adresleri. Adresi boş bırakılan hesabın simgesi sitede görünmez. Her değişiklik geçmişe ve denetim kaydına yazılır." />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {!loaded ? <Loading /> : (
        <section className="card">
          <div className="row" style={{ justifyContent: "space-between", marginBottom: 8 }}>
            <span><Badge tone={filled ? "green" : "gray"}>{filled} / {PLATFORMS.length} hesap tanımlı</Badge></span>
            <button type="button" className="btn btn-p" disabled={busy || changed.length === 0} onClick={saveAll}>
              {busy ? "Kaydediliyor…" : changed.length ? `Kaydet (${changed.length})` : "Kaydet"}
            </button>
          </div>
          <div className="stack">
            {PLATFORMS.map((p) => {
              const v = cur(p.key);
              const bad = !okUrl(v.trim());
              const s = rows[p.key];
              return (
                <div key={p.key} className="fld">
                  <label htmlFor={p.key}>{p.label}</label>
                  <div className="row">
                    <input id={p.key} style={{ flex: 1 }} value={v} placeholder={p.ph} disabled={!s?.editable}
                      onChange={(e) => setDraft((d) => ({ ...d, [p.key]: e.target.value }))} aria-invalid={bad} />
                    {saved(p.key) !== "" && <a className="btn btn-o" href={saved(p.key)} target="_blank" rel="noopener noreferrer">Aç</a>}
                    <button type="button" className="btn btn-o" onClick={() => showHist(p)}>Geçmiş</button>
                  </div>
                  {bad && <small style={{ color: "#b3261e" }}>https:// ile başlamalı, boşluk içermemeli.</small>}
                  {s && <small className="mute">Son değişiklik: {fmtDate(s.updated_at)}</small>}
                </div>
              );
            })}
          </div>
          {!canEdit && <p className="mute">Bu adresleri değiştirme yetkin yok, yalnızca görüntüleyebilirsin.</p>}
          {Object.keys(rows).length === 0 && <Msg kind="err">Sosyal medya ayarları bulunamadı (0019 uygulanmamış olabilir).</Msg>}
        </section>
      )}
      {hist && (
        <Modal title={`${hist.label}: geçmiş`} onClose={() => setHist(null)}>
          {hist.rows.length === 0 ? <p className="sub">Henüz değişiklik yok.</p> : (
            <table><thead><tr><th>Tarih</th><th>Kim</th><th>Eski</th><th>Yeni</th></tr></thead><tbody>
              {hist.rows.map((h, i) => <tr key={i}><td>{fmtDate(h.at)}</td><td>{h.by}</td><td><code>{String(h.old ?? "") || "(boş)"}</code></td><td><code>{String(h.new ?? "") || "(boş)"}</code></td></tr>)}
            </tbody></table>
          )}
        </Modal>
      )}
    </>
  );
}
