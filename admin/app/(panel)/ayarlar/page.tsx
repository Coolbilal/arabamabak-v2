"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type S = { key: string; value: unknown; value_type: "number" | "text" | "boolean" | "json"; area: string; is_public: boolean; description: string | null; updated_at: string; editable: boolean };
type H = { old: unknown; new: unknown; at: string; by: string };

// Anahtar öneki -> ekranda grup adı. Listede olmayan önek "Diğer" altına düşer.
const GROUPS: Record<string, string> = {
  auction: "Açık artırma (ücret, bloke, artış tutarı, süreler)", listing: "İlan (fotoğraf, iletişim görünürlüğü)", premium: "Premium vitrin",
  expertise: "Ekspertiz (fiyat yöntemi, randevu, vale/kendi getirme)", favorites: "Favoriler", notify: "Bildirimler", eids: "EİDS",
  legal: "Yasal metin sürümleri", social: "Sosyal medya hesapları", package: "Paketler", corporate: "Kurumsal üyelik", finance: "Finans",
};
// Sınırlı seçenekli ayarlar (yazım hatası olmasın diye liste)
const ENUMS: Record<string, { v: string; l: string }[]> = {
  "expertise.pricing_mode": [{ v: "flat", l: "Sabit (yalnızca paket fiyatı)" }, { v: "distance", l: "Mesafeye göre" }],
  "auction.seller_contact_visibility": [{ v: "buyer", l: "Yalnızca kazanan alıcı" }, { v: "members", l: "Giriş yapmış tüm üyeler" }],
  "listing.free_contact_visibility": [{ v: "all", l: "Herkes (ziyaretçi dahil)" }, { v: "members", l: "Yalnızca giriş yapmış üyeler" }],
};
const prefix = (k: string) => k.split(".")[0];

export default function Settings() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<S[] | null>(null);
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [q, setQ] = useState("");
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [hist, setHist] = useState<{ key: string; rows: H[] } | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<S[]>(sb, "admin_list_settings");
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setRows((r.data ?? []).filter((s) => !s.key.startsWith("theme.")));
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const shown = useMemo(() => {
    const t = q.trim().toLowerCase();
    return (rows ?? []).filter((s) => !t || s.key.toLowerCase().includes(t) || (s.description ?? "").toLowerCase().includes(t));
  }, [rows, q]);
  const grouped = useMemo(() => {
    const m = new Map<string, S[]>();
    shown.forEach((s) => { const g = GROUPS[prefix(s.key)] ?? "Diğer"; m.set(g, [...(m.get(g) ?? []), s]); });
    return [...m.entries()].sort((a, b) => (a[0] === "Diğer" ? 1 : b[0] === "Diğer" ? -1 : a[0].localeCompare(b[0], "tr")));
  }, [shown]);

  const cur = (s: S) => (s.key in draft ? draft[s.key] : s.value_type === "json" ? JSON.stringify(s.value, null, 2) : String(s.value ?? ""));

  async function save(s: S) {
    setMsg(null);
    const raw = cur(s);
    let value: unknown;
    if (s.value_type === "number") {
      if (raw.trim() === "" || !Number.isFinite(Number(raw))) return setMsg({ kind: "err", text: `${s.key}: geçerli bir sayı yaz.` });
      value = Number(raw);
    } else if (s.value_type === "boolean") value = raw === "true";
    else if (s.value_type === "json") {
      try { value = JSON.parse(raw); } catch { return setMsg({ kind: "err", text: `${s.key}: geçerli JSON değil.` }); }
    } else value = raw;
    const r = await rpc(sb, "admin_set_setting", { p_key: s.key, p_value: value });
    if (r.error) return setMsg({ kind: "err", text: `${s.key}: ${r.error}` });
    setMsg({ kind: "ok", text: `${s.key} kaydedildi.` });
    setDraft((d) => { const n = { ...d }; delete n[s.key]; return n; });
    await load();
  }
  async function showHist(key: string) {
    const r = await rpc<H[]>(sb, "admin_setting_history", { p_key: key, p_limit: 20 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setHist({ key, rows: r.data ?? [] });
  }

  const input = (s: S) => {
    const v = cur(s);
    const dis = !s.editable;
    const set = (x: string) => setDraft((d) => ({ ...d, [s.key]: x }));
    if (ENUMS[s.key]) return <select value={v} disabled={dis} onChange={(e) => set(e.target.value)}>{ENUMS[s.key].map((o) => <option key={o.v} value={o.v}>{o.l}</option>)}{!ENUMS[s.key].some((o) => o.v === v) && <option value={v}>{v}</option>}</select>;
    if (s.value_type === "boolean") return <select value={v} disabled={dis} onChange={(e) => set(e.target.value)}><option value="true">Açık</option><option value="false">Kapalı</option></select>;
    if (s.value_type === "number") return <input type="number" step="any" value={v} disabled={dis} onChange={(e) => set(e.target.value)} />;
    if (s.value_type === "json") return <textarea rows={4} value={v} disabled={dis} onChange={(e) => set(e.target.value)} />;
    return <input value={v} disabled={dis} onChange={(e) => set(e.target.value)} placeholder={s.key.startsWith("social.") ? "https://…" : ""} />;
  };

  return (
    <>
      <PageHead title="Ayarlar" sub="Ücret, süre, eşik ve görünürlük ayarları. Her değişiklik geçmişe ve denetim kaydına yazılır." />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <div className="toolbar"><input type="search" placeholder="Ayar ara (ad ya da açıklama)" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ayar ara" /></div>
      {!rows && <p className="sub">Yükleniyor…</p>}
      {grouped.map(([g, list]) => (
        <section key={g} className="card">
          <h2>{g}</h2>
          <div className="table">
            {list.map((s) => (
              <div key={s.key} className="setrow">
                <div className="setinfo">
                  <code>{s.key}</code>{s.is_public && <span className="tag">herkese açık</span>}
                  <small>{s.description ?? ""}</small>
                  <small className="mute">Son değişiklik: {fmtDate(s.updated_at)}</small>
                </div>
                <div className="setedit">
                  {input(s)}
                  <div className="row">
                    <button type="button" className="btn btn-p" disabled={!s.editable || !(s.key in draft)} onClick={() => save(s)}>Kaydet</button>
                    <button type="button" className="btn btn-o" onClick={() => showHist(s.key)}>Geçmiş</button>
                  </div>
                  {!s.editable && <small className="mute">Bu ayarı değiştirme yetkin yok.</small>}
                </div>
              </div>
            ))}
          </div>
        </section>
      ))}
      {rows && grouped.length === 0 && <p className="sub">Eşleşen ayar yok.</p>}
      {hist && (
        <div className="modal" role="dialog" aria-modal="true" aria-label="Ayar geçmişi" onClick={() => setHist(null)}>
          <div className="modalbox" onClick={(e) => e.stopPropagation()}>
            <h2>{hist.key}</h2>
            {hist.rows.length === 0 ? <p className="sub">Henüz değişiklik yok.</p> : (
              <table><thead><tr><th>Tarih</th><th>Kim</th><th>Eski</th><th>Yeni</th></tr></thead><tbody>
                {hist.rows.map((h, i) => <tr key={i}><td>{fmtDate(h.at)}</td><td>{h.by}</td><td><code>{JSON.stringify(h.old)}</code></td><td><code>{JSON.stringify(h.new)}</code></td></tr>)}
              </tbody></table>
            )}
            <button type="button" className="btn btn-o" onClick={() => setHist(null)}>Kapat</button>
          </div>
        </div>
      )}
    </>
  );
}
