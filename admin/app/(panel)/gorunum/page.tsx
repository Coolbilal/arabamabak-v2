"use client";
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Loading, Modal, Msg, PageHead, fmtDate } from "@/components/ui";

type Theme = Record<string, string>;
type H = { setting: string; old_value: unknown; new_value: unknown; changed_by: string; changed_at: string };

// Ekrandaki gruplar. Sunucudaki anahtarlarla birebir aynı (core._theme_defaults).
const GROUPS: { title: string; hint: string; items: { key: string; label: string; hint?: string }[] }[] = [
  { title: "Üst menü", hint: "Sayfanın en üstündeki menü çubuğu.", items: [
    { key: "header_bg", label: "Menü zemini" },
    { key: "header_text", label: "Menü yazısı", hint: "Zeminle okunabilir olmalı." },
  ] },
  { title: "Düğmeler ve vurgu", hint: "Sitedeki ana düğmeler ve vurgu çizgileri.", items: [
    { key: "accent", label: "Ana düğme ve vurgu (sarı)", hint: "Üzerinde koyu yazı durur." },
    { key: "navy", label: "Lacivert (menü çizgisi, menü düğmeleri)", hint: "Üzerinde beyaz yazı durur." },
    { key: "live_btn", label: "\"Masaya otur\" düğmesi", hint: "Üzerinde beyaz yazı durur." },
  ] },
  { title: "Tablolar ve vitrin", hint: "İlan tabloları ve Premium Vitrin.", items: [
    { key: "table_head", label: "Tablo başlık zemini" },
    { key: "table_head_text", label: "Tablo başlık yazısı", hint: "Zeminle okunabilir olmalı." },
    { key: "hero_bg", label: "Premium Vitrin zemini" },
  ] },
  { title: "Sayfa ve alt bilgi", hint: "Genel sayfa ve sayfanın en altı.", items: [
    { key: "page_bg", label: "Sayfa zemini" },
    { key: "footer_bg", label: "Alt bilgi zemini", hint: "Üzerinde beyaz yazı durur." },
  ] },
  { title: "Canlı açık artırma", hint: "Sayaç, canlı teklif ve başlangıç saati renkleri.", items: [
    { key: "timer_glow", label: "Sayaç ışığı" },
    { key: "live_color", label: "Canlı teklif (yeşil)" },
    { key: "start_color", label: "Başlangıç saati etiketi (mavi)" },
  ] },
];
const COLOR_KEYS = GROUPS.flatMap((g) => g.items.map((i) => i.key));
const LABEL: Record<string, string> = { logo_url: "Logo", favicon_url: "Sekme simgesi (favicon)", footer_icon_url: "Menü simgesi", panel_logo_url: "Panel giriş logosu", ...Object.fromEntries(GROUPS.flatMap((g) => g.items.map((i) => [i.key, i.label]))) };

const okHex = (v: string) => /^#[0-9A-Fa-f]{6}$/.test(v);
function lum(hex: string) {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)));
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}
const contrast = (a: string, b: string) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };

// Sunucudaki okunabilirlik kuralının aynısı (ekranda önceden uyarmak için; asıl denetim sunucuda).
function warnings(t: Theme): string[] {
  const w: string[] = [];
  const ok = (...k: string[]) => k.every((x) => okHex(t[x] ?? ""));
  if (ok("header_text", "header_bg") && contrast(t.header_text, t.header_bg) < 4.5) w.push("Üst menü yazısı ile zemini birbirine çok yakın, okunmaz.");
  if (ok("table_head_text", "table_head") && contrast(t.table_head_text, t.table_head) < 4.5) w.push("Tablo başlık yazısı ile zemini birbirine çok yakın, okunmaz.");
  if (ok("navy") && contrast(t.navy, "#FFFFFF") < 4.5) w.push("Lacivert beyaz yazıyla okunmaz: daha koyu bir renk seç.");
  if (ok("live_btn") && contrast(t.live_btn, "#FFFFFF") < 4.5) w.push("\"Masaya otur\" düğmesi beyaz yazıyla okunmaz: daha koyu bir renk seç.");
  if (ok("footer_bg") && contrast(t.footer_bg, "#FFFFFF") < 4.5) w.push("Alt bilgi zemini beyaz yazıyla okunmaz: daha koyu bir renk seç.");
  if (ok("accent") && contrast(t.accent, "#1B1D20") < 4.5) w.push("Vurgu rengi koyu yazıyla okunmaz: daha açık bir renk seç.");
  return w;
}

const MAX = 2 * 1024 * 1024;
const EXT: Record<string, string> = { "image/png": "png", "image/jpeg": "jpg", "image/webp": "webp", "image/x-icon": "ico", "image/vnd.microsoft.icon": "ico" };
const publicUrl = (path: string) => `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/site-assets/${path}`;

export default function Gorunum() {
  const { sb, hasAct } = useAdmin();
  const canEdit = hasAct("settings.theme.edit");
  const [saved, setSaved] = useState<Theme | null>(null);
  const [defs, setDefs] = useState<Theme>({});
  const [draft, setDraft] = useState<Theme>({});
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err" | "info"; text: string } | null>(null);
  const [hist, setHist] = useState<H[] | null>(null);
  const [resetAsk, setResetAsk] = useState(false);
  const [upl, setUpl] = useState<string | null>(null);
  const logoRef = useRef<HTMLInputElement | null>(null);
  const favRef = useRef<HTMLInputElement | null>(null);
  const ftRef = useRef<HTMLInputElement | null>(null);
  const panelRef = useRef<HTMLInputElement | null>(null);

  const load = useCallback(async () => {
    const [t, d] = await Promise.all([rpc<Theme>(sb, "get_theme"), rpc<Theme>(sb, "admin_theme_defaults")]);
    if (t.error) { setMsg({ kind: "err", text: t.error }); return; }
    setSaved(t.data ?? {});
    setDefs(d.data ?? {});
    setDraft({});
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const cur: Theme = useMemo(() => ({ ...(saved ?? {}), ...draft }), [saved, draft]);
  const changedKeys = Object.keys(draft).filter((k) => (draft[k] ?? "") !== (saved?.[k] ?? ""));
  const warn = warnings(cur);
  const badHex = COLOR_KEYS.filter((k) => !okHex(cur[k] ?? ""));
  const set = (k: string, v: string) => setDraft((d) => ({ ...d, [k]: v }));

  async function save() {
    setMsg(null);
    if (badHex.length) return setMsg({ kind: "err", text: `Renk geçersiz: ${badHex.map((k) => LABEL[k]).join(", ")}. Biçim #RRGGBB olmalı (örn. #FFE600).` });
    const body: Theme = {};
    changedKeys.forEach((k) => { body[k] = cur[k]; });
    setBusy(true);
    const r = await rpc(sb, "admin_set_theme", { p_values: body });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    await load();
    setMsg({ kind: "ok", text: `Kaydedildi (${changedKeys.length} ayar). Sitede en geç bir dakika içinde görünür.` });
  }

  async function upload(kind: "logo" | "favicon" | "footer" | "panel", file: File | undefined) {
    if (!file) return;
    setMsg(null);
    const ext = EXT[file.type];
    if (!ext || (ext === "ico" && kind !== "favicon")) return setMsg({ kind: "err", text: kind !== "favicon" ? "PNG, JPEG ya da WebP yükle (SVG kabul edilmez)." : "Favicon için PNG, ICO, JPEG ya da WebP yükle." });
    if (file.size > MAX) return setMsg({ kind: "err", text: "Dosya en çok 2 MB olabilir." });
    if (ext !== "ico") {
      try {
        const bmp = await createImageBitmap(file);
        const { width: w, height: h } = bmp; bmp.close();
        if (kind === "favicon" && (w < 32 || h < 32)) return setMsg({ kind: "err", text: `Favicon en az 32×32 olmalı (yüklenen: ${w}×${h}). Önerilen: 64×64 ya da daha büyük, kare.` });
        if (kind === "favicon" && Math.abs(w - h) > 2) setMsg({ kind: "info", text: `Favicon kare değil (${w}×${h}); sekmede bozuk görünebilir. Kare bir görsel önerilir.` });
        if (kind === "footer" && (w > 600 || h > 600)) return setMsg({ kind: "err", text: `Menü simgesi çok büyük (${w}×${h}). En çok 600 piksel olsun.` });
        if ((kind === "logo" || kind === "panel") && h > 600) return setMsg({ kind: "err", text: `${kind === "panel" ? "Panel logosu" : "Logo"} çok büyük (${w}×${h}). Yüksekliği en çok 600 piksel olsun.` });
      } catch { return setMsg({ kind: "err", text: "Görsel okunamadı. Geçerli bir resim dosyası seç." }); }
    }
    const rand = (Math.random().toString(36) + "000000").slice(2, 8);
    const path = `${kind}-${Math.floor(Date.now() / 1000)}-${rand}.${ext}`;
    setUpl(kind);
    const up = await sb.storage.from("site-assets").upload(path, file, { contentType: file.type, upsert: false });
    setUpl(null);
    if (up.error) return setMsg({ kind: "err", text: "Dosya yüklenemedi. Yetkini ve dosya türünü kontrol et." });
    set(({ logo: "logo_url", footer: "footer_icon_url", panel: "panel_logo_url", favicon: "favicon_url" } as const)[kind], publicUrl(path));
    setMsg({ kind: "ok", text: `${({ logo: "Logo", footer: "Menü simgesi", panel: "Panel giriş logosu", favicon: "Favicon" } as const)[kind]} yüklendi. Sitede görünmesi için Kaydet'e bas.` });
  }

  async function showHist() {
    const r = await rpc<H[]>(sb, "admin_theme_history", { p_limit: 60 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setHist(r.data ?? []);
  }

  if (!saved) return (<><PageHead title="Görünüm ve logo" />{msg && <Msg kind={msg.kind}>{msg.text}</Msg>}<Loading /></>);

  const logo = cur.logo_url || "/logo.png";
  const pv = { ["--header-bg" as string]: cur.header_bg, ["--header-text" as string]: cur.header_text, ["--navy" as string]: cur.navy, ["--accent" as string]: cur.accent } as CSSProperties;

  return (
    <>
      <PageHead title="Görünüm ve logo" sub="Sitenin renkleri, logosu ve sekme simgesi. Sağdaki önizleme anında değişir; Kaydet'e basana kadar sitede hiçbir şey değişmez. Yazı okunmaz hale gelen renkler sunucu tarafından reddedilir."
        right={<>
          <button type="button" className="btn btn-o" onClick={showHist}>Geçmiş</button>
          {canEdit && <button type="button" className="btn btn-o" onClick={() => setResetAsk(true)}>Tümünü varsayılana döndür</button>}
          {canEdit && <button type="button" className="btn btn-p" disabled={busy || changedKeys.length === 0} onClick={save}>{busy ? "Kaydediliyor…" : changedKeys.length ? `Kaydet (${changedKeys.length})` : "Kaydet"}</button>}
        </>} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {warn.map((w) => <Msg key={w} kind="err">{w}</Msg>)}
      {!canEdit && <Msg kind="info">Görünümü değiştirme yetkin yok, yalnızca görüntüleyebilirsin.</Msg>}

      <div style={{ display: "grid", gridTemplateColumns: "minmax(0,1fr) minmax(0,1fr)", gap: 14, alignItems: "start" }}>
        <div>
          <section className="card">
            <h2>Logo ve sekme simgesi</h2>
            <div className="stack">
              <div className="fld">
                <label>Logo</label>
                <div className="row">
                  <div style={{ background: "#fff", border: "1px solid #ddd", borderRadius: 8, padding: 8, minWidth: 120, minHeight: 48, display: "grid", placeItems: "center" }}>
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={cur.logo_url || "/logo.png"} alt="Logo önizleme" style={{ maxHeight: 48, maxWidth: 220 }} onError={(e) => { (e.target as HTMLImageElement).style.display = "none"; }} />
                  </div>
                  {canEdit && <>
                    <input ref={logoRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload("logo", e.target.files?.[0]); e.target.value = ""; }} />
                    <button type="button" className="btn btn-o" disabled={upl === "logo"} onClick={() => logoRef.current?.click()}>{upl === "logo" ? "Yükleniyor…" : "Logo yükle"}</button>
                    {cur.logo_url && <button type="button" className="btn btn-o" onClick={() => set("logo_url", "")}>Logoyu kaldır</button>}
                  </>}
                </div>
                <small className="mute">PNG, JPEG ya da WebP, en çok 2 MB, yükseklik en çok 600 piksel. Şeffaf arka planlı PNG önerilir. Kaldırırsan sitedeki varsayılan logo görünür.</small>
              </div>
              <div className="fld">
                <label>Sekme simgesi (favicon)</label>
                <div className="row">
                  <div style={{ background: "#fff", border: "1px solid #ddd", borderRadius: 8, padding: 8, width: 48, height: 48, display: "grid", placeItems: "center" }}>
                    {cur.favicon_url
                      // eslint-disable-next-line @next/next/no-img-element
                      ? <img src={cur.favicon_url} alt="Favicon önizleme" style={{ width: 32, height: 32, objectFit: "contain" }} />
                      : <span className="mute" style={{ fontSize: 11 }}>yok</span>}
                  </div>
                  {canEdit && <>
                    <input ref={favRef} type="file" accept="image/png,image/jpeg,image/webp,image/x-icon,image/vnd.microsoft.icon,.ico" hidden onChange={(e) => { void upload("favicon", e.target.files?.[0]); e.target.value = ""; }} />
                    <button type="button" className="btn btn-o" disabled={upl === "favicon"} onClick={() => favRef.current?.click()}>{upl === "favicon" ? "Yükleniyor…" : "Favicon yükle"}</button>
                    {cur.favicon_url && <button type="button" className="btn btn-o" onClick={() => set("favicon_url", "")}>Kaldır</button>}
                  </>}
                </div>
                <small className="mute">Kare bir görsel (en az 32×32, önerilen 64×64 ya da daha büyük). PNG, ICO, JPEG ya da WebP, en çok 2 MB. Tarayıcılar simgeyi bir süre önbellekte tutar; değişiklik hemen görünmeyebilir.</small>
              </div>
              <div className="fld">
                <label>Menü simgesi (Ekspertiz Yaptır düğmesinin önünde)</label>
                <div className="row">
                  <div style={{ background: "#fff", border: "1px solid #ddd", borderRadius: 8, padding: 8, minWidth: 72, height: 48, display: "grid", placeItems: "center" }}>
                    {cur.footer_icon_url
                      // eslint-disable-next-line @next/next/no-img-element
                      ? <img src={cur.footer_icon_url} alt="Menü simgesi önizleme" style={{ height: 32, maxWidth: 90, objectFit: "contain" }} />
                      : <span style={{ fontSize: 11, color: "#888" }}>yok</span>}
                  </div>
                  {canEdit && <>
                    <input ref={ftRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload("footer", e.target.files?.[0]); e.target.value = ""; }} />
                    <button type="button" className="btn btn-o" disabled={upl === "footer"} onClick={() => ftRef.current?.click()}>{upl === "footer" ? "Yükleniyor…" : "Simge yükle"}</button>
                    {cur.footer_icon_url && <button type="button" className="btn btn-o" onClick={() => set("footer_icon_url", "")}>Kaldır</button>}
                  </>}
                </div>
                <small className="mute">Sitenin üst menüsünde "Ekspertiz Yaptır" düğmesinin önünde, düğmenin dışında ayrı bir simge olarak görünür (yükseklik 38 piksel; kare ya da yatay, şeffaf zeminli PNG en iyisi). Sekme simgesinden (favicon) bağımsızdır. PNG, JPEG ya da WebP, en çok 2 MB.</small>
              </div>
              <div className="fld">
                <label>Panel giriş logosu (yönetim paneli ve iş ortakları paneli)</label>
                <div className="row">
                  <div style={{ background: "#fff", border: "1px solid #ddd", borderRadius: 8, padding: 8, minWidth: 120, minHeight: 48, display: "grid", placeItems: "center" }}>
                    {cur.panel_logo_url
                      // eslint-disable-next-line @next/next/no-img-element
                      ? <img src={cur.panel_logo_url} alt="Panel logosu önizleme" style={{ maxHeight: 48, maxWidth: 220 }} />
                      : <span style={{ fontSize: 11, color: "#888" }}>yok</span>}
                  </div>
                  {canEdit && <>
                    <input ref={panelRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload("panel", e.target.files?.[0]); e.target.value = ""; }} />
                    <button type="button" className="btn btn-o" disabled={upl === "panel"} onClick={() => panelRef.current?.click()}>{upl === "panel" ? "Yükleniyor…" : "Panel logosu yükle"}</button>
                    {cur.panel_logo_url && <button type="button" className="btn btn-o" onClick={() => set("panel_logo_url", "")}>Kaldır</button>}
                  </>}
                </div>
                <small className="mute">Yönetim paneli ve iş ortakları (vale/bayi) paneli giriş ekranlarının en üstünde, yazıdan önce görünür. Sitenin logosundan bağımsızdır. Boş bırakırsan giriş ekranlarında yalnızca yazı görünür. PNG, JPEG ya da WebP, en çok 2 MB, yükseklik en çok 600 piksel; şeffaf zeminli PNG önerilir. Kaydet'e basınca giriş ekranlarında görünür (0057 uygulanmış olmalı).</small>
              </div>
            </div>
          </section>

          {GROUPS.map((g) => (
            <section className="card" key={g.title}>
              <h2>{g.title}</h2>
              <p className="sub" style={{ marginTop: 0 }}>{g.hint}</p>
              <div className="stack">
                {g.items.map((it) => {
                  const v = cur[it.key] ?? "";
                  const isDef = (defs[it.key] ?? "").toUpperCase() === v.toUpperCase();
                  const bad = !okHex(v);
                  return (
                    <div className="fld" key={it.key}>
                      <label htmlFor={"c-" + it.key}>{it.label}</label>
                      <div className="row">
                        <input type="color" aria-label={it.label + " renk seçici"} value={okHex(v) ? v.toLowerCase() : "#000000"} disabled={!canEdit}
                          onChange={(e) => set(it.key, e.target.value.toUpperCase())} style={{ width: 52, height: 36, padding: 2, cursor: canEdit ? "pointer" : "default" }} />
                        <input id={"c-" + it.key} value={v} disabled={!canEdit} maxLength={7} style={{ width: 110, fontFamily: "monospace" }} aria-invalid={bad}
                          onChange={(e) => set(it.key, e.target.value.startsWith("#") ? e.target.value : "#" + e.target.value)} />
                        {draft[it.key] !== undefined && draft[it.key] !== (saved[it.key] ?? "") && <Badge tone="yellow">değişti</Badge>}
                        {canEdit && !isDef && defs[it.key] && <button type="button" className="btn btn-o btn-s" onClick={() => set(it.key, defs[it.key])}>Varsayılan ({defs[it.key]})</button>}
                      </div>
                      {bad && <small style={{ color: "#b3261e" }}>Biçim #RRGGBB olmalı (örn. #FFE600).</small>}
                      {it.hint && !bad && <small className="mute">{it.hint}</small>}
                    </div>
                  );
                })}
              </div>
            </section>
          ))}
        </div>

        <div style={{ position: "sticky", top: 12 }}>
          <section className="card" style={{ padding: 0 }}>
            <h2 style={{ padding: "12px 16px 0" }}>Canlı önizleme</h2>
            <div style={{ background: cur.page_bg, padding: 0, fontSize: 13, color: "#1b1d20" }}>
              <div style={{ background: cur.header_bg, color: cur.header_text, borderBottom: `3px solid ${cur.navy}`, padding: "8px 12px", display: "flex", gap: 10, alignItems: "center", flexWrap: "wrap", ...pv }}>
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img src={logo} alt="" style={{ height: 28 }} onError={(e) => { (e.target as HTMLImageElement).style.display = "none"; }} />
                <span>İlanlar</span><span>Kategoriler</span>
                <span style={{ marginLeft: "auto", display: "flex", gap: 6 }}>
                  <span style={{ background: cur.accent, color: "#1B1D20", padding: "5px 10px", borderRadius: 6, fontWeight: 700 }}>Ekspertiz Yaptır</span>
                  <span style={{ background: cur.navy, color: "#fff", padding: "5px 10px", borderRadius: 6, fontWeight: 700 }}>İlan Ver</span>
                </span>
              </div>
              <div style={{ padding: 12 }}>
                <div style={{ background: cur.hero_bg, borderRadius: 8, padding: 10, marginBottom: 10 }}>
                  <strong>Premium Vitrin</strong> <span style={{ background: "#c62828", color: "#fff", borderRadius: 4, padding: "1px 6px", fontSize: 11, marginLeft: 6 }}>PREMİUM</span>
                  <div className="mute" style={{ marginTop: 4 }}>2019 · 85.000 km · İstanbul</div>
                </div>
                <div style={{ background: "#fff", border: "1px solid #e3e3e0", borderRadius: 8, padding: 10, marginBottom: 10 }}>
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
                    <div><div className="mute" style={{ fontSize: 11 }}>Güncel teklif</div><strong style={{ color: cur.live_color, fontSize: 18 }}>▲ 412.500 ₺</strong></div>
                    <span style={{ background: cur.accent, color: "#1B1D20", borderRadius: 999, padding: "4px 12px", fontWeight: 700, boxShadow: `0 0 12px ${cur.timer_glow}` }}>00:42.<small>17</small></span>
                    <span style={{ background: cur.start_color, color: "#fff", borderRadius: 4, padding: "2px 8px", fontSize: 11, fontWeight: 700 }}>BUGÜN 18:30</span>
                  </div>
                  <div style={{ marginTop: 8 }}><span style={{ background: cur.live_btn, color: "#fff", padding: "7px 14px", borderRadius: 6, fontWeight: 700, display: "inline-block" }}>Masaya otur</span></div>
                </div>
                <table style={{ width: "100%", borderCollapse: "collapse", background: "#fff", fontSize: 12 }}>
                  <thead><tr>{["İlan no", "Araç", "Fiyat"].map((h) => <th key={h} style={{ background: cur.table_head, color: cur.table_head_text, padding: "6px 8px", textAlign: "left" }}>{h}</th>)}</tr></thead>
                  <tbody><tr><td style={{ padding: "6px 8px" }}>ILN-4F7K2A</td><td style={{ padding: "6px 8px" }}>Renault Clio 1.5 dCi</td><td style={{ padding: "6px 8px" }}>385.000 ₺</td></tr></tbody>
                </table>
              </div>
              <div style={{ background: cur.footer_bg, color: "#fff", padding: "10px 12px", fontSize: 12 }}>Alt bilgi · Hakkımızda · İletişim · © arabamabak.com</div>
            </div>
            <p className="mute" style={{ padding: "8px 16px 12px", margin: 0, fontSize: 12 }}>Önizleme yaklaşık bir görünüm verir. Gerçek site Kaydet'ten sonra aynı renkleri kullanır.</p>
          </section>
        </div>
      </div>

      {resetAsk && (
        <ConfirmDialog title="Tüm görünümü varsayılana döndür" danger confirmLabel="Evet, döndür"
          text="Tüm renkler, logo ve favicon varsayılan değerlere döner. Eski değerler geçmişte kalır."
          onConfirm={async () => { const r = await rpc(sb, "admin_reset_theme"); if (r.error) return r.error; await load(); setMsg({ kind: "ok", text: "Görünüm varsayılana döndürüldü." }); return null; }}
          onClose={() => setResetAsk(false)} />
      )}
      {hist && (
        <Modal title="Görünüm geçmişi" wide onClose={() => setHist(null)}>
          {hist.length === 0 ? <p className="sub">Henüz değişiklik yok.</p> : (
            <table><thead><tr><th>Tarih</th><th>Ayar</th><th>Eski</th><th>Yeni</th></tr></thead><tbody>
              {hist.map((h, i) => (
                <tr key={i}><td>{fmtDate(h.changed_at)}</td><td>{LABEL[h.setting] ?? h.setting}</td>
                  <td><code>{String(h.old_value ?? "") || "(boş)"}</code></td><td><code>{String(h.new_value ?? "") || "(boş)"}</code></td></tr>
              ))}
            </tbody></table>
          )}
        </Modal>
      )}
    </>
  );
}
