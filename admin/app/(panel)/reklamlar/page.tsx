"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import type { Tone } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";

type Slot = {
  code: string; name: string; location: string; desktop_w: number; desktop_h: number; mobile_w: number; mobile_h: number;
  is_active: boolean; total_ads: number; running_ads: number;
};
type Ad = {
  id: string; name: string; desktop_path: string; mobile_path: string | null; target_url: string;
  starts_at: string | null; ends_at: string | null; is_active: boolean; weight: number;
  clicks_total: number; clicks_today: number; clicks_7d: number; slots: string[]; status: "off" | "scheduled" | "ended" | "running"; created_at: string;
};
type Draft = {
  id: string | null; name: string; desktop: string; mobile: string; url: string; starts: string; ends: string;
  active: boolean; weight: number; slots: string[];
};

const STATUS: Record<Ad["status"], { label: string; tone: Tone }> = {
  running: { label: "Yayında", tone: "green" },
  scheduled: { label: "Başlamadı", tone: "blue" },
  ended: { label: "Süresi doldu", tone: "gray" },
  off: { label: "Kapalı", tone: "gray" },
};
const EXT: Record<string, string> = { "image/png": "png", "image/jpeg": "jpg", "image/webp": "webp" };
const MAX = 512000;
const imgUrl = (path: string) => `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/ad-images/${path}`;
// Sunucudaki kuralın aynısı: https:// ile başlar, boşluk ve < > " içermez, en çok 500 karakter
const okUrl = (v: string) => /^https:\/\/[^\s<>"]{4,}$/.test(v) && v.length <= 500;
// datetime-local (tarayıcının saati) <-> sunucudaki zaman
const toLocal = (s: string | null) => {
  if (!s) return "";
  const d = new Date(s);
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};
const toIso = (s: string) => (s ? new Date(s).toISOString() : null);
const emptyDraft = (): Draft => ({ id: null, name: "", desktop: "", mobile: "", url: "", starts: "", ends: "", active: true, weight: 1, slots: [] });

export default function Reklamlar() {
  const { sb, hasAct } = useAdmin();
  const canEdit = hasAct("ads.ad.save"); const canToggle = hasAct("ads.ad.toggle"); const canSlot = hasAct("ads.slot.toggle");
  const [tab, setTab] = useState<"ads" | "slots">("ads");
  const [slots, setSlots] = useState<Slot[] | null>(null);
  const [ads, setAds] = useState<Ad[] | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err" | "info"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [dmsg, setDmsg] = useState<{ kind: "ok" | "err" | "info"; text: string } | null>(null);
  const [upl, setUpl] = useState<"desktop" | "mobile" | null>(null);
  const [stats, setStats] = useState<{ ad: Ad; rows: { day: string; clicks: number }[] } | null>(null);
  const [confirmSlot, setConfirmSlot] = useState<Slot | null>(null);
  const dRef = useRef<HTMLInputElement | null>(null);
  const mRef = useRef<HTMLInputElement | null>(null);

  const load = useCallback(async () => {
    const [s, a] = await Promise.all([rpc<Slot[]>(sb, "admin_ad_slots"), rpc<Ad[]>(sb, "admin_ads")]);
    if (s.error || a.error) { setMsg({ kind: "err", text: s.error || a.error || "Yüklenemedi" }); setSlots([]); setAds([]); return; }
    setSlots(s.data ?? []); setAds(a.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const slotMap = useMemo(() => Object.fromEntries((slots ?? []).map((s) => [s.code, s])), [slots]);

  // Seçili alanların önerilen ölçüleri (yüklenen görselin oranı buna göre uyarılır)
  const sizeHint = (d: Draft, mobile: boolean) => {
    const set = new Set(d.slots.map((c) => slotMap[c]).filter(Boolean).map((s) => (mobile ? `${s.mobile_w}×${s.mobile_h}` : `${s.desktop_w}×${s.desktop_h}`)));
    return set.size ? Array.from(set).join(" ya da ") : "";
  };

  async function upload(kind: "desktop" | "mobile", file: File | undefined) {
    if (!file || !draft) return;
    setDmsg(null);
    const ext = EXT[file.type];
    if (!ext) return setDmsg({ kind: "err", text: "PNG, JPEG ya da WebP yükle (SVG kabul edilmez)." });
    if (file.size > MAX) return setDmsg({ kind: "err", text: `Dosya en çok 500 KB olabilir (yüklenen: ${Math.ceil(file.size / 1024)} KB). Görseli küçült.` });
    let note = "";
    try {
      const bmp = await createImageBitmap(file);
      const { width: w, height: h } = bmp; bmp.close();
      const ratios = draft.slots.map((c) => slotMap[c]).filter(Boolean).map((s) => (kind === "mobile" ? s.mobile_w / s.mobile_h : s.desktop_w / s.desktop_h));
      if (ratios.length && !ratios.some((r) => Math.abs(r - w / h) / r < 0.06)) {
        note = ` Dikkat: yüklenen ${w}×${h}, önerilen ${sizeHint(draft, kind === "mobile")}. Oran uymazsa görsel sıkışık ya da uzamış görünür.`;
      }
    } catch { return setDmsg({ kind: "err", text: "Görsel okunamadı. Geçerli bir resim dosyası seç." }); }
    const rand = (Math.random().toString(36) + "000000").slice(2, 8);
    const path = `ad-${Math.floor(Date.now() / 1000)}-${rand}.${ext}`;
    setUpl(kind);
    const up = await sb.storage.from("ad-images").upload(path, file, { contentType: file.type, upsert: false });
    setUpl(null);
    if (up.error) return setDmsg({ kind: "err", text: "Dosya yüklenemedi. Yetkini ve dosya türünü kontrol et." });
    setDraft((d) => (d ? { ...d, [kind]: path } : d));
    setDmsg({ kind: note ? "info" : "ok", text: `Görsel yüklendi.${note}` });
  }

  const problems = (d: Draft) => {
    const p: string[] = [];
    if (d.name.trim().length < 2) p.push("Reklam adı yaz (en az 2 karakter).");
    if (d.slots.length === 0) p.push("En az bir reklam alanı seç.");
    if (!d.desktop) p.push("Masaüstü görseli yükle.");
    if (!okUrl(d.url.trim())) p.push("Tıklayınca gidilecek adres https:// ile başlamalı.");
    if (d.starts && d.ends && new Date(d.ends) <= new Date(d.starts)) p.push("Bitiş zamanı başlangıçtan sonra olmalı.");
    return p;
  };

  async function save() {
    if (!draft) return;
    const p = problems(draft);
    if (p.length) return setDmsg({ kind: "err", text: p[0] });
    setBusy(true);
    const r = await rpc(sb, "admin_save_ad", {
      p_id: draft.id, p_name: draft.name.trim(), p_desktop: draft.desktop, p_mobile: draft.mobile || null, p_url: draft.url.trim(),
      p_starts: toIso(draft.starts), p_ends: toIso(draft.ends), p_active: draft.active, p_weight: draft.weight, p_slots: draft.slots,
    });
    setBusy(false);
    if (r.error) return setDmsg({ kind: "err", text: r.error });
    setDraft(null); setDmsg(null);
    setMsg({ kind: "ok", text: "Reklam kaydedildi." });
    await load();
  }

  async function toggleAd(a: Ad) {
    setBusy(true);
    const r = await rpc(sb, "admin_set_ad_active", { p_id: a.id, p_active: !a.is_active });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: a.is_active ? "Reklam kapatıldı." : "Reklam açıldı." });
    await load();
  }

  async function setSlot(s: Slot, active: boolean): Promise<string | null> {
    setBusy(true);
    const r = await rpc(sb, "admin_set_ad_slot", { p_code: s.code, p_active: active });
    setBusy(false);
    if (r.error) { setMsg({ kind: "err", text: r.error }); return r.error; }
    setMsg({ kind: "ok", text: `"${s.name}" alanı ${active ? "açıldı" : "kapatıldı"}.` });
    await load();
    return null;
  }

  async function showStats(a: Ad) {
    const r = await rpc<{ day: string; clicks: number }[]>(sb, "admin_ad_clicks", { p_id: a.id, p_days: 30 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setStats({ ad: a, rows: r.data ?? [] });
  }

  function edit(a?: Ad) {
    setDmsg(null);
    setDraft(a ? {
      id: a.id, name: a.name, desktop: a.desktop_path, mobile: a.mobile_path ?? "", url: a.target_url,
      starts: toLocal(a.starts_at), ends: toLocal(a.ends_at), active: a.is_active, weight: a.weight, slots: [...a.slots],
    } : emptyDraft());
  }

  if (!slots || !ads) return (<><PageHead title="Reklam alanları" />{msg && <Msg kind={msg.kind}>{msg.text}</Msg>}<Loading /></>);

  const maxClicks = stats ? Math.max(1, ...stats.rows.map((r) => r.clicks)) : 1;

  return (
    <>
      <PageHead
        title="Reklam alanları"
        sub="Sitedeki sabit reklam alanlarına görsel ve bağlantı koyarsın. Aktif reklamı olmayan alan sitede hiç görünmez."
        right={canEdit ? <button type="button" className="btn btn-p" onClick={() => edit()}>＋ Yeni reklam</button> : undefined}
      />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <Tabs
        value={tab} onChange={(k) => setTab(k as "ads" | "slots")}
        items={[{ key: "ads", label: "Reklamlar", count: ads.length }, { key: "slots", label: "Alanlar", count: slots.length }]}
      />

      {tab === "ads" && (
        ads.length === 0 ? <Empty>Henüz reklam yok. “Yeni reklam” ile ilkini ekle.</Empty> : (
          <div className="tcard" style={{ opacity: busy ? 0.6 : 1, overflowX: "auto" }}>
            <table>
              <thead><tr><th>Görsel</th><th>Reklam</th><th>Alanlar</th><th>Tarih</th><th>Durum</th><th className="num">Tıklama (bugün / 7 gün / toplam)</th><th /></tr></thead>
              <tbody>{ads.map((a) => {
                const st = STATUS[a.status];
                return (
                  <tr key={a.id}>
                    <td>{/* eslint-disable-next-line @next/next/no-img-element */}<img src={imgUrl(a.desktop_path)} alt="" style={{ width: 120, maxHeight: 44, objectFit: "contain", background: "#f3f3f1", borderRadius: 4 }} /></td>
                    <td><b>{a.name}</b><br /><small className="mute" title={a.target_url}>{a.target_url.length > 42 ? a.target_url.slice(0, 42) + "…" : a.target_url}</small></td>
                    <td>{a.slots.map((c) => <span key={c} style={{ marginRight: 4 }}><Badge tone="navy">{slotMap[c]?.name ?? c}</Badge></span>)}</td>
                    <td><small>{a.starts_at ? fmtDate(a.starts_at) : "hemen"}<br />→ {a.ends_at ? fmtDate(a.ends_at) : "süresiz"}</small></td>
                    <td><Badge tone={st.tone}>{st.label}</Badge>{a.weight > 1 && <small className="mute"> ağırlık {a.weight}</small>}</td>
                    <td className="num"><b>{a.clicks_today}</b> / {a.clicks_7d} / {a.clicks_total}</td>
                    <td>
                      <div className="row" style={{ gap: 6, flexWrap: "wrap" }}>
                        <button type="button" className="btn btn-o btn-s" onClick={() => void showStats(a)}>Grafik</button>
                        {canEdit && <button type="button" className="btn btn-o btn-s" onClick={() => edit(a)}>Düzenle</button>}
                        {canToggle && <button type="button" className="btn btn-o btn-s" onClick={() => void toggleAd(a)}>{a.is_active ? "Kapat" : "Aç"}</button>}
                      </div>
                    </td>
                  </tr>
                );
              })}</tbody>
            </table>
          </div>
        )
      )}

      {tab === "slots" && (
        <div className="tcard" style={{ opacity: busy ? 0.6 : 1, overflowX: "auto" }}>
          <table>
            <thead><tr><th>Alan</th><th>Nerede görünür</th><th>Ölçü (masaüstü / telefon)</th><th className="num">Reklam (yayında / toplam)</th><th>Durum</th><th /></tr></thead>
            <tbody>{slots.map((s) => (
              <tr key={s.code}>
                <td><b>{s.name}</b></td>
                <td><small>{s.location}</small></td>
                <td>{s.desktop_w}×{s.desktop_h} / {s.mobile_w}×{s.mobile_h}</td>
                <td className="num">{s.running_ads} / {s.total_ads}</td>
                <td><Badge tone={s.is_active ? "green" : "gray"}>{s.is_active ? "Açık" : "Kapalı"}</Badge></td>
                <td>{canSlot && <button type="button" className="btn btn-o btn-s" onClick={() => (s.is_active ? setConfirmSlot(s) : void setSlot(s, true))}>{s.is_active ? "Alanı kapat" : "Alanı aç"}</button>}</td>
              </tr>
            ))}</tbody>
          </table>
          <p className="mute" style={{ padding: "10px 12px", fontSize: 13 }}>
            Reklam hiç gösterilmeyen yerler (değiştirilemez): canlı açık artırma teklif kutusunun yakını, hesap, cüzdan, ilan ver, giriş, üye ol, ekspertiz talebi ve güvence sayfaları, yönetim ve vale/bayi panelleri.
          </p>
        </div>
      )}

      {draft && (
        <Modal
          wide title={draft.id ? "Reklamı düzenle" : "Yeni reklam"} onClose={() => setDraft(null)}
          footer={<>
            <button type="button" className="btn btn-o" onClick={() => setDraft(null)}>Vazgeç</button>
            <button type="button" className="btn btn-p" disabled={busy || upl !== null} onClick={() => void save()}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>
          </>}
        >
          {dmsg && <Msg kind={dmsg.kind}>{dmsg.text}</Msg>}
          <label className="fld"><span>Reklam adı (yalnızca sen görürsün)</span>
            <input value={draft.name} maxLength={80} onChange={(e) => setDraft({ ...draft, name: e.target.value })} placeholder="Örn. Bahar kampanyası" />
          </label>

          <fieldset className="fld" style={{ border: 0, padding: 0, margin: "12px 0" }}>
            <span>Hangi alanlarda görünsün?</span>
            {slots.map((s) => (
              <label key={s.code} style={{ display: "flex", gap: 8, alignItems: "baseline", fontWeight: 500 }}>
                <input type="checkbox" checked={draft.slots.includes(s.code)}
                  onChange={(e) => setDraft({ ...draft, slots: e.target.checked ? [...draft.slots, s.code] : draft.slots.filter((c) => c !== s.code) })} />
                <span><b>{s.name}</b> <small className="mute">{s.desktop_w}×{s.desktop_h} / telefon {s.mobile_w}×{s.mobile_h}{!s.is_active ? " · alan kapalı" : ""}</small></span>
              </label>
            ))}
          </fieldset>

          <div className="fld" style={{ marginBottom: 12 }}>
            <span>Masaüstü görseli {sizeHint(draft, false) && <small className="mute">(önerilen {sizeHint(draft, false)}, PNG/JPEG/WebP, en çok 500 KB)</small>}</span>
            <div className="row" style={{ gap: 10, alignItems: "center" }}>
              {draft.desktop && /* eslint-disable-next-line @next/next/no-img-element */ <img src={imgUrl(draft.desktop)} alt="" style={{ maxWidth: 300, maxHeight: 90, background: "#f3f3f1", borderRadius: 4 }} />}
              <input ref={dRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload("desktop", e.target.files?.[0]); e.target.value = ""; }} />
              <button type="button" className="btn btn-o btn-s" disabled={upl !== null} onClick={() => dRef.current?.click()}>{upl === "desktop" ? "Yükleniyor…" : draft.desktop ? "Görseli değiştir" : "Görsel yükle"}</button>
            </div>
          </div>

          <div className="fld" style={{ marginBottom: 12 }}>
            <span>Telefon görseli (isteğe bağlı) {sizeHint(draft, true) && <small className="mute">(önerilen {sizeHint(draft, true)}); yoksa masaüstü görseli küçültülür</small>}</span>
            <div className="row" style={{ gap: 10, alignItems: "center" }}>
              {draft.mobile && /* eslint-disable-next-line @next/next/no-img-element */ <img src={imgUrl(draft.mobile)} alt="" style={{ maxWidth: 200, maxHeight: 80, background: "#f3f3f1", borderRadius: 4 }} />}
              <input ref={mRef} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => { void upload("mobile", e.target.files?.[0]); e.target.value = ""; }} />
              <button type="button" className="btn btn-o btn-s" disabled={upl !== null} onClick={() => mRef.current?.click()}>{upl === "mobile" ? "Yükleniyor…" : draft.mobile ? "Görseli değiştir" : "Görsel yükle"}</button>
              {draft.mobile && <button type="button" className="btn btn-o btn-s" onClick={() => setDraft({ ...draft, mobile: "" })}>Kaldır</button>}
            </div>
          </div>

          <label className="fld"><span>Tıklayınca gidilecek adres</span>
            <input value={draft.url} maxLength={500} onChange={(e) => setDraft({ ...draft, url: e.target.value })} placeholder="https://..." inputMode="url" />
            {draft.url && !okUrl(draft.url.trim()) && <small style={{ color: "#B3261E" }}>Adres https:// ile başlamalı ve boşluk içermemeli.</small>}
          </label>

          <div className="row" style={{ gap: 12, flexWrap: "wrap", margin: "12px 0" }}>
            <label className="fld"><span>Başlangıç (boş = hemen)</span><input type="datetime-local" value={draft.starts} onChange={(e) => setDraft({ ...draft, starts: e.target.value })} /></label>
            <label className="fld"><span>Bitiş (boş = süresiz)</span><input type="datetime-local" value={draft.ends} onChange={(e) => setDraft({ ...draft, ends: e.target.value })} /></label>
            <label className="fld"><span>Ağırlık (1-100)</span>
              <input type="number" min={1} max={100} value={draft.weight} onChange={(e) => setDraft({ ...draft, weight: Math.min(100, Math.max(1, Math.round(Number(e.target.value) || 1))) })} style={{ width: 90 }} />
            </label>
          </div>
          <p className="mute" style={{ fontSize: 12.5 }}>Aynı alanda birden çok reklam varsa her sayfa açılışında biri rastgele seçilir; ağırlığı yüksek olanın çıkma şansı daha fazladır. Saatler tarayıcının saatine göredir.</p>
          <label style={{ display: "flex", gap: 8, alignItems: "center", marginTop: 8 }}>
            <input type="checkbox" checked={draft.active} onChange={(e) => setDraft({ ...draft, active: e.target.checked })} /> Reklam açık
          </label>
          <p className="mute" style={{ fontSize: 12.5, marginTop: 8 }}>Sitede reklamın köşesinde “REKLAM” etiketi her zaman görünür (kapatılamaz).</p>
        </Modal>
      )}

      {stats && (
        <Modal title={`Tıklamalar: ${stats.ad.name}`} onClose={() => setStats(null)} footer={<button type="button" className="btn btn-o" onClick={() => setStats(null)}>Kapat</button>}>
          <p className="mute">Son 30 gün (İstanbul saatiyle günlük). Toplam: <b>{stats.ad.clicks_total}</b></p>
          <div style={{ maxHeight: 360, overflow: "auto" }}>
            <table>
              <tbody>{[...stats.rows].reverse().map((r) => (
                <tr key={r.day}>
                  <td style={{ width: 110 }}>{new Intl.DateTimeFormat("tr-TR", { day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(r.day + "T12:00:00"))}</td>
                  <td><div style={{ background: "#14295A", height: 10, borderRadius: 3, width: `${(r.clicks / maxClicks) * 100}%`, minWidth: r.clicks ? 3 : 0 }} /></td>
                  <td className="num" style={{ width: 50 }}>{r.clicks}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        </Modal>
      )}

      {confirmSlot && (
        <ConfirmDialog
          title="Alanı kapat" danger confirmLabel="Kapat"
          text={`"${confirmSlot.name}" alanı kapatılırsa içindeki ${confirmSlot.running_ads} yayındaki reklam sitede görünmez olur. Reklamlar silinmez; alanı yeniden açınca devam eder.`}
          onConfirm={() => setSlot(confirmSlot, false)} onClose={() => setConfirmSlot(null)}
        />
      )}
    </>
  );
}
