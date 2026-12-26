"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { SeoGuide } from "@/components/SeoGuide";
import { Badge, Loading, Modal, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";

type S = { key: string; value: unknown; editable: boolean; updated_at: string };
type H = { old: unknown; new: unknown; at: string; by: string };
type InfoPage = { slug: string; title: string; active: boolean; active_sections: number };
type InfoSeo = Record<string, { title?: string; description?: string }>;

const T = (k: string) => `seo.${k}`;
const VARS = ["{marka}", "{model}", "{yıl}", "{il}", "{başlık}", "{fiyat}"];
const SAMPLE: Record<string, string> = { "{marka}": "Renault", "{model}": "Clio", "{yıl}": "2019", "{il}": "İstanbul", "{başlık}": "Temiz Clio, boyasız", "{fiyat}": "485.000 ₺" };
const fill = (t: string) => t.replace(/\{[^}]+\}/g, (m) => SAMPLE[m] ?? m).replace(/\s+/g, " ").trim();
const MAXT = 70, MAXD = 300;
const EXT: Record<string, string> = { "image/png": "png", "image/jpeg": "jpg", "image/webp": "webp" };
const publicUrl = (p: string) => `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/site-assets/${p}`;

const PAGES: { id: string; label: string; hint: string }[] = [
  { id: "home", label: "Anasayfa", hint: "Sitenin ana adresi" },
  { id: "listings", label: "İlanlar", hint: "/ilanlar" },
  { id: "categories", label: "Kategoriler", hint: "/kategoriler" },
  { id: "expertise", label: "Ekspertiz yaptır", hint: "/ekspertiz" },
];

function Count({ v, max }: { v: string; max: number }) {
  return <small className={v.length > max ? "" : "mute"} style={v.length > max ? { color: "#b3261e" } : undefined}>{v.length} / {max}</small>;
}

export default function Seo() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Record<string, S>>({});
  const [draft, setDraft] = useState<Record<string, string | boolean>>({});
  const [infoDraft, setInfoDraft] = useState<InfoSeo | null>(null);
  const [pages, setPages] = useState<InfoPage[]>([]);
  const [tab, setTab] = useState("general");
  const [loaded, setLoaded] = useState(false);
  const [busy, setBusy] = useState(false);
  const [upl, setUpl] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err" | "info"; text: string } | null>(null);
  const [hist, setHist] = useState<{ key: string; rows: H[] } | null>(null);
  const fileRef = useRef<HTMLInputElement | null>(null);

  const load = useCallback(async () => {
    const [r, p] = await Promise.all([rpc<S[]>(sb, "admin_list_settings"), rpc<InfoPage[]>(sb, "admin_info_pages")]);
    if (r.error) { setMsg({ kind: "err", text: r.error }); return; }
    const m: Record<string, S> = {};
    (r.data ?? []).forEach((s) => { if (s.key.startsWith("seo.")) m[s.key] = s; });
    setRows(m);
    setPages(p.data ?? []);
    setLoaded(true);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const missing = loaded && Object.keys(rows).length === 0;
  const saved = (k: string) => rows[T(k)]?.value;
  const cur = (k: string): string => (T(k) in draft ? String(draft[T(k)]) : String(saved(k) ?? ""));
  const curBool = (k: string): boolean => (T(k) in draft ? draft[T(k)] === true : saved(k) === true);
  const set = (k: string, v: string | boolean) => setDraft((d) => ({ ...d, [T(k)]: v }));
  const canEdit = Object.values(rows).some((r) => r.editable);

  const savedInfo: InfoSeo = useMemo(() => {
    const v = saved("info_pages");
    return v && typeof v === "object" && !Array.isArray(v) ? (v as InfoSeo) : {};
  }, [rows]); // eslint-disable-line react-hooks/exhaustive-deps
  const info = infoDraft ?? savedInfo;
  const setInfo = (slug: string, f: "title" | "description", v: string) =>
    setInfoDraft({ ...info, [slug]: { ...(info[slug] ?? {}), [f]: v } });

  const changedKeys = Object.keys(draft).filter((k) => {
    const s = rows[k]?.value;
    return typeof draft[k] === "boolean" ? draft[k] !== s : String(draft[k]).trim() !== String(s ?? "");
  });
  const infoChanged = infoDraft !== null && JSON.stringify(clean(infoDraft)) !== JSON.stringify(clean(savedInfo));
  const total = changedKeys.length + (infoChanged ? 1 : 0);

  function clean(o: InfoSeo): InfoSeo {
    const out: InfoSeo = {};
    Object.keys(o).sort().forEach((k) => {
      const t = (o[k]?.title ?? "").trim(), d = (o[k]?.description ?? "").trim();
      if (t || d) out[k] = { ...(t ? { title: t } : {}), ...(d ? { description: d } : {}) };
    });
    return out;
  }

  function localCheck(): string | null {
    for (const k of changedKeys) {
      const v = draft[k];
      if (typeof v !== "string") continue;
      const t = v.trim();
      if (/[<>]/.test(t)) return "Metinlerde < ve > işaretleri kullanılamaz.";
      if (k === T("title_template") && !t.includes("%s")) return "Başlık şablonu %s içermeli (sayfa başlığı buraya gelir).";
      if (k.endsWith("_description") && t.length > MAXD) return `Açıklama en çok ${MAXD} karakter olmalı.`;
      if ((k.endsWith("_title") || k === T("site_name")) && (t.length > MAXT || t === "")) return `Başlık boş olamaz ve en çok ${MAXT} karakter olmalı.`;
      if (k === T("site_url") && t !== "" && !/^https:\/\/[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{2,5})?$/.test(t)) return "Site adresi https://alanadi.com biçiminde olmalı (sonunda / olmadan).";
      if ((k === T("google_verification") || k === T("bing_verification")) && !/^[A-Za-z0-9_-]{0,120}$/.test(t)) return "Doğrulama kodu yalnızca kodun kendisi olmalı (etiketin tamamını değil).";
      if ((k === T("listing_title_template") || k === T("listing_desc_template")) && t.replace(/\{(marka|model|yıl|il|başlık|fiyat)\}/g, "").match(/[{}]/)) return "Şablonda bilinmeyen değişken var. Kullanılabilir: " + VARS.join(" ");
    }
    if (infoDraft) for (const [slug, v] of Object.entries(infoDraft)) {
      if ((v.title ?? "").length > MAXT || (v.description ?? "").length > MAXD || /[<>]/.test((v.title ?? "") + (v.description ?? ""))) return `Bilgi sayfası "${slug}": başlık en çok ${MAXT}, açıklama en çok ${MAXD} karakter olmalı, < > olamaz.`;
    }
    return null;
  }

  async function saveAll() {
    setMsg(null);
    const bad = localCheck();
    if (bad) return setMsg({ kind: "err", text: bad });
    setBusy(true);
    const done: string[] = [];
    for (const k of changedKeys) {
      const v = typeof draft[k] === "boolean" ? draft[k] : String(draft[k]).trim();
      const r = await rpc(sb, "admin_set_setting", { p_key: k, p_value: v });
      if (r.error) { setBusy(false); await load(); return setMsg({ kind: "err", text: `${k.replace("seo.", "")}: ${r.error}${done.length ? ` (kaydedilenler: ${done.length})` : ""}` }); }
      done.push(k);
      setDraft((d) => { const n = { ...d }; delete n[k]; return n; });
    }
    if (infoChanged) {
      const r = await rpc(sb, "admin_set_setting", { p_key: T("info_pages"), p_value: clean(infoDraft as InfoSeo) });
      if (r.error) { setBusy(false); await load(); return setMsg({ kind: "err", text: `Bilgi sayfaları: ${r.error}` }); }
      setInfoDraft(null);
    }
    setBusy(false);
    await load();
    setMsg({ kind: "ok", text: `Kaydedildi (${total} değişiklik). Sitede en geç birkaç dakika içinde görünür.` });
  }

  async function upload(file: File | undefined) {
    if (!file) return;
    setMsg(null);
    const ext = EXT[file.type];
    if (!ext) return setMsg({ kind: "err", text: "PNG, JPEG ya da WebP yükle." });
    if (file.size > 2 * 1024 * 1024) return setMsg({ kind: "err", text: "Dosya en çok 2 MB olabilir." });
    try {
      const bmp = await createImageBitmap(file);
      const { width: w, height: h } = bmp; bmp.close();
      if (w < 600 || h < 315) return setMsg({ kind: "err", text: `Görsel çok küçük (${w}×${h}). En az 600×315, önerilen 1200×630.` });
      if (Math.abs(w / h - 1.91) > 0.25) setMsg({ kind: "info", text: `Görselin oranı önerilen 1200×630'dan farklı (${w}×${h}); paylaşımda kenarları kırpılabilir.` });
    } catch { return setMsg({ kind: "err", text: "Görsel okunamadı. Geçerli bir resim dosyası seç." }); }
    const rand = (Math.random().toString(36) + "000000").slice(2, 8);
    const path = `seo-${Math.floor(Date.now() / 1000)}-${rand}.${ext}`;
    setUpl(true);
    const up = await sb.storage.from("site-assets").upload(path, file, { contentType: file.type, upsert: false });
    setUpl(false);
    if (up.error) return setMsg({ kind: "err", text: "Dosya yüklenemedi. Yetkini ve dosya türünü kontrol et (0050 uygulanmamış olabilir)." });
    set("og_image", publicUrl(path));
    setMsg((m) => m ?? { kind: "ok", text: "Görsel yüklendi. Sitede görünmesi için Kaydet'e bas." });
  }

  async function showHist(key: string) {
    const r = await rpc<H[]>(sb, "admin_setting_history", { p_key: key, p_limit: 20 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setHist({ key, rows: r.data ?? [] });
  }

  const dis = !canEdit;
  const field = (k: string, label: string, opts: { ph?: string; area?: boolean; max?: number; help?: string } = {}) => {
    const v = cur(k);
    const max = opts.max ?? (opts.area ? MAXD : MAXT);
    return (
      <div className="fld" key={k}>
        <label htmlFor={T(k)}>{label}</label>
        {opts.area
          ? <textarea id={T(k)} rows={2} value={v} placeholder={opts.ph} disabled={dis} onChange={(e) => set(k, e.target.value)} />
          : <input id={T(k)} value={v} placeholder={opts.ph} disabled={dis} onChange={(e) => set(k, e.target.value)} />}
        <div className="row" style={{ justifyContent: "space-between" }}>
          <small className="mute">{opts.help ?? ""}</small>
          <span><Count v={v} max={max} /> <button type="button" className="btn btn-o" style={{ padding: "0 8px" }} onClick={() => showHist(T(k))}>Geçmiş</button></span>
        </div>
      </div>
    );
  };

  const base = cur("site_url") || "https://arabamabak.com";
  const host = base.replace(/^https:\/\//, "");
  const preview = (title: string, url: string, desc: string) => (
    <div style={{ border: "1px solid #dadce0", borderRadius: 8, padding: 12, background: "#fff", maxWidth: 600 }}>
      <div style={{ fontSize: 12, color: "#202124" }}>{host} <span style={{ color: "#5f6368" }}>› {url}</span></div>
      <div style={{ fontSize: 18, color: "#1a0dab", margin: "2px 0" }}>{title.slice(0, 60) || "(başlık yok)"}</div>
      <div style={{ fontSize: 13, color: "#4d5156" }}>{(desc || cur("default_description")).slice(0, 160)}</div>
    </div>
  );

  const tpl = (t: string) => t.replace("%s", "Sayfa başlığı");

  return (
    <>
      <PageHead title="SEO ayarları" sub="Arama motorlarında (Google, Bing) ve paylaşımlarda (WhatsApp, Facebook, X) sitenin nasıl görüneceği. Her değişiklik geçmişe ve denetim kaydına yazılır."
        right={<button type="button" className="btn btn-p" disabled={busy || total === 0 || dis} onClick={saveAll}>{busy ? "Kaydediliyor…" : total ? `Kaydet (${total})` : "Kaydet"}</button>} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {missing && <Msg kind="err">SEO ayarları bulunamadı (0050 uygulanmamış olabilir).</Msg>}
      {!loaded ? <Loading /> : !missing && (<>
        <Tabs value={tab} onChange={setTab} items={[
          { key: "general", label: "Genel ve indeksleme" }, { key: "pages", label: "Sayfa başlıkları" },
          { key: "listing", label: "İlan şablonu" }, { key: "info", label: "Bilgi sayfaları" }, { key: "guide", label: "Rehber ve kontrol listesi" },
        ]} />

        {tab === "general" && (
          <section className="card">
            <div className="fld">
              <label className="row" style={{ gap: 8, cursor: "pointer" }}>
                <input type="checkbox" checked={curBool("index_enabled")} disabled={dis} onChange={(e) => set("index_enabled", e.target.checked)} />
                <b>Arama motorları siteyi indekslesin</b>
                {curBool("index_enabled") ? <Badge tone="green">Açık: site Google'da çıkabilir</Badge> : <Badge tone="yellow">Kapalı: site arama motorlarından gizli</Badge>}
              </label>
              <small className="mute">Yayına çıkmadan önce KAPALI kalsın; böylece deneme ilanları ve test verileri Google'a girmez. Alan adı bağlanıp içerik hazır olunca aç. Açınca sitemap.xml ve robots.txt otomatik devreye girer.</small>
            </div>
            {field("site_url", "Sitenin adresi", { ph: "https://arabamabak.com", max: 200, help: "Alan adını bağladıktan sonra yaz (sonunda / olmadan). Sitemap ve paylaşım bağlantıları buna göre oluşur." })}
            {field("site_name", "Site adı", { ph: "arabamabak.com" })}
            {field("title_template", "Başlık şablonu", { ph: "%s | arabamabak.com", max: 100, help: "%s yerine her sayfanın başlığı gelir. Örnek: " + tpl(cur("title_template")) })}
            {field("default_description", "Varsayılan açıklama", { area: true, help: "Kendi açıklaması olmayan sayfalarda kullanılır." })}
            <div className="fld">
              <label>Paylaşım görseli (1200×630)</label>
              <div className="row" style={{ alignItems: "center", gap: 12 }}>
                {cur("og_image") ? <img src={cur("og_image")} alt="" style={{ height: 80, borderRadius: 6, border: "1px solid #ddd" }} /> : <span className="mute">Görsel yok</span>}
                <input ref={fileRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload(e.target.files?.[0]); e.target.value = ""; }} />
                <button type="button" className="btn btn-o" disabled={dis || upl} onClick={() => fileRef.current?.click()}>{upl ? "Yükleniyor…" : "Görsel yükle"}</button>
                {cur("og_image") && <button type="button" className="btn btn-o" disabled={dis} onClick={() => set("og_image", "")}>Kaldır</button>}
              </div>
              <small className="mute">Bir bağlantı WhatsApp, Facebook ya da X'te paylaşılınca görünen resim. İlanlarda ilanın kendi kapak fotoğrafı kullanılır; bu görsel diğer sayfalar içindir.</small>
            </div>
            <h3>Arama motoru doğrulama kodları</h3>
            <p className="sub">Google Search Console ve Bing Webmaster Tools sitenin sana ait olduğunu bu kodla doğrular. Yalnızca <code>content="..."</code> içindeki kodu yapıştır.</p>
            {field("google_verification", "Google Search Console kodu", { ph: "ör. aBc123_xYz", max: 120 })}
            {field("bing_verification", "Bing Webmaster kodu", { ph: "ör. 1A2B3C4D5E", max: 120 })}
          </section>
        )}

        {tab === "pages" && (
          <section className="card">
            <p className="sub">İpucu: başlık 55 karakteri, açıklama 155 karakteri geçmesin (ayrıntı: <a href="#" onClick={(e) => { e.preventDefault(); setTab("guide"); }}>Rehber</a>). Başlıkta site adını yazma; şablon (<code>{cur("title_template")}</code>) kendiliğinden ekler. Açıklamayı boş bırakırsan varsayılan açıklama kullanılır.</p>
            {PAGES.map((p) => (
              <div key={p.id} style={{ borderTop: "1px solid #eee", paddingTop: 12, marginTop: 12 }}>
                <h3 style={{ margin: "0 0 6px" }}>{p.label} <small className="mute">{p.hint}</small></h3>
                {field(`${p.id}_title`, "Başlık")}
                {field(`${p.id}_description`, "Açıklama", { area: true })}
                {preview(tpl(cur("title_template")).replace("Sayfa başlığı", cur(`${p.id}_title`)), p.hint.replace("/", "") || "", cur(`${p.id}_description`))}
              </div>
            ))}
          </section>
        )}

        {tab === "listing" && (
          <section className="card">
            <p className="sub">Her ilan sayfasının başlığı ve açıklaması bu şablonlardan otomatik üretilir. Plaka hiçbir yerde kullanılmaz. Kullanılabilir değişkenler (tıklayınca panoya kopyalanır):</p>
            <div className="row" style={{ gap: 6, flexWrap: "wrap", marginBottom: 8 }}>
              {VARS.map((v) => <button key={v} type="button" className="btn btn-o" onClick={() => void navigator.clipboard?.writeText(v)}>{v}</button>)}
            </div>
            {field("listing_title_template", "İlan başlığı şablonu", { max: 200, help: "Arama sonuçlarında ilk ~60 karakter görünür." })}
            {field("listing_desc_template", "İlan açıklaması şablonu", { max: 200 })}
            <h3>Örnek görünüm</h3>
            {preview(fill(cur("listing_title_template")), "ilan/…", fill(cur("listing_desc_template")))}
            <small className="mute">Örnek: Renault Clio 2019, İstanbul, 485.000 ₺. Boş kalan değişkenler (ör. alt model yoksa) otomatik atlanır.</small>
          </section>
        )}

        {tab === "info" && (
          <section className="card">
            <p className="sub">Bilgi sayfalarının arama sonucunda görünecek başlığı ve açıklaması. Boş bırakırsan sayfanın kendi başlığı ve varsayılan açıklama kullanılır. İçeriği olmayan sayfalar sitede ve sitemap'te görünmez.</p>
            {pages.length === 0 ? <p className="mute">Bilgi sayfası bulunamadı.</p> : (
              <table className="ltable"><thead><tr><th>Sayfa</th><th>Arama başlığı</th><th>Arama açıklaması</th></tr></thead><tbody>
                {pages.map((p) => {
                  const o = info[p.slug] ?? {};
                  return (
                    <tr key={p.slug}>
                      <td><b>{p.title}</b><br /><code>/bilgi/{p.slug}</code>{p.active_sections === 0 && <><br /><Badge tone="gray">İçerik yok</Badge></>}</td>
                      <td><input style={{ width: "100%" }} value={o.title ?? ""} placeholder={p.title} disabled={dis} onChange={(e) => setInfo(p.slug, "title", e.target.value)} /><Count v={o.title ?? ""} max={MAXT} /></td>
                      <td><textarea style={{ width: "100%" }} rows={2} value={o.description ?? ""} disabled={dis} onChange={(e) => setInfo(p.slug, "description", e.target.value)} /><Count v={o.description ?? ""} max={MAXD} /></td>
                    </tr>
                  );
                })}
              </tbody></table>
            )}
          </section>
        )}
        {tab === "guide" && <SeoGuide cur={cur} curBool={curBool} info={info} pages={pages} go={setTab} />}
        {!canEdit && <p className="mute">Bu ayarları değiştirme yetkin yok, yalnızca görüntüleyebilirsin.</p>}
      </>)}
      {hist && (
        <Modal title={`${hist.key.replace("seo.", "")}: geçmiş`} onClose={() => setHist(null)}>
          {hist.rows.length === 0 ? <p className="sub">Henüz değişiklik yok.</p> : (
            <table><thead><tr><th>Tarih</th><th>Kim</th><th>Eski</th><th>Yeni</th></tr></thead><tbody>
              {hist.rows.map((h, i) => <tr key={i}><td>{fmtDate(h.at)}</td><td>{h.by}</td><td><code>{JSON.stringify(h.old) ?? ""}</code></td><td><code>{JSON.stringify(h.new) ?? ""}</code></td></tr>)}
            </tbody></table>
          )}
        </Modal>
      )}
    </>
  );
}
