"use client";
import { useCallback, useEffect, useRef, useState, type ChangeEvent, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc, type Profile } from "@/lib/api";
import { checkPassword } from "@/lib/password";
import Avatar from "./Avatar";

type Dist = { id: number; name: string };

// JPEG'e çevirip en çok 512 px yapar (kova: yalnızca JPEG, en çok 2 MB)
async function toJpeg(file: File): Promise<Blob> {
  const bmp = await createImageBitmap(file);
  const k = Math.min(1, 512 / Math.max(bmp.width, bmp.height));
  const c = document.createElement("canvas");
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
  c.getContext("2d")!.drawImage(bmp, 0, 0, c.width, c.height);
  return new Promise((res, rej) => c.toBlob((b) => (b ? res(b) : rej(new Error("Resim işlenemedi"))), "image/jpeg", 0.85));
}

export default function ProfileView({ onProfile, onLogout }: { onProfile?: (p: Profile) => void; onLogout: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [p, setP] = useState<Profile | null>(null);
  const [dists, setDists] = useState<Dist[]>([]);
  const [f, setF] = useState({ phone: "", email: "", district: "", address: "", contact: "" });
  const [msg, setMsg] = useState<{ ok: boolean; t: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [bust, setBust] = useState(0);
  const file = useRef<HTMLInputElement | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Profile>(sb, "partner_get_profile");
    if (r.error || !r.data) return setMsg({ ok: false, t: r.error ?? "Profil okunamadı" });
    setP(r.data); onProfile?.(r.data);
    setF({ phone: r.data.phone ?? "", email: r.data.email ?? "", district: r.data.district_id ? String(r.data.district_id) : "", address: r.data.address ?? "", contact: r.data.contact_name ?? "" });
    const d = await rpc<Dist[]>(sb, "list_districts", { p_city: r.data.city_id });
    setDists(d.data ?? []);
  }, [sb, onProfile]);
  useEffect(() => { void load(); }, [load]);

  async function save(e: FormEvent) {
    e.preventDefault(); if (!p) return;
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "partner_update_profile", {
      p_phone: f.phone, p_email: f.email || null, p_district: f.district ? Number(f.district) : null, p_address: f.address || null,
      p_contact_name: p.role === "dealer" ? f.contact : null,
    });
    setBusy(false);
    if (r.error) return setMsg({ ok: false, t: r.error });
    setMsg({ ok: true, t: "Bilgilerin kaydedildi." }); void load();
  }

  async function pick(e: ChangeEvent<HTMLInputElement>) {
    const fl = e.target.files?.[0]; e.target.value = "";
    if (!fl || !p) return;
    setBusy(true); setMsg(null);
    try {
      const { data: u } = await sb.auth.getUser();
      if (!u.user) throw new Error("Oturum bulunamadı");
      const path = `${u.user.id}/avatar.jpg`;
      const blob = await toJpeg(fl);
      const up = await sb.storage.from("partner-photos").upload(path, blob, { upsert: true, contentType: "image/jpeg" });
      if (up.error) throw new Error("Resim yüklenemedi: " + up.error.message);
      const r = await rpc(sb, "partner_set_photo", { p_path: path });
      if (r.error) throw new Error(r.error);
      setBust(Date.now()); setMsg({ ok: true, t: "Profil resmin güncellendi." }); void load();
    } catch (x) { setMsg({ ok: false, t: x instanceof Error ? x.message : "Resim yüklenemedi" }); }
    setBusy(false);
  }

  if (!p) return <p>{msg ? msg.t : "Yükleniyor…"}</p>;
  const set = (k: keyof typeof f) => (e: ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => setF({ ...f, [k]: e.target.value });
  return (
    <>
      <section className="card">
        <div className="row" style={{ gap: 14 }}>
          <Avatar path={p.photo_path} name={p.name} size={84} bust={bust} />
          <div style={{ display: "grid", gap: 4 }}>
            <b style={{ fontSize: 18 }}>{p.name}</b>
            <span className="mute">{p.role === "valet" ? "Vale" : p.dealer_kind === "franchise" ? "Bayi (arabamabak.com)" : "Bayi (anlaşmalı)"} · {p.city}{p.district ? " / " + p.district : ""}</span>
            <span className="mute">Kullanıcı adı: {p.username}</span>
            <div className="row">
              <button type="button" className="btn" disabled={busy} onClick={() => file.current?.click()}>{p.photo_path ? "Resmi değiştir" : "Profil resmi yükle"}</button>
              <input ref={file} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={pick} />
            </div>
          </div>
        </div>
        <p className="mute" style={{ margin: 0, fontSize: 13 }}>Profil resmin yönetim ekibi ve işini talep eden kişi tarafından görülür.</p>
      </section>

      <form className="card" onSubmit={save}>
        <h3>Kişisel ve iletişim bilgilerim</h3>
        <p className="mute" style={{ margin: 0, fontSize: 13 }}>
          {p.role === "valet" ? "Ad soyad" : "Ticari ad"} ve il değişikliği için şehir yöneticine mesaj yaz (Mesajlar sekmesi).
        </p>
        {p.role === "dealer" && <label className="fld"><span>Yetkili kişi (talep üzerinde görünür)</span><input value={f.contact} onChange={set("contact")} maxLength={80} required /></label>}
        <label className="fld"><span>Telefon</span><input value={f.phone} onChange={set("phone")} inputMode="tel" autoComplete="tel" placeholder="05XX XXX XX XX" required /></label>
        <label className="fld"><span>E-posta</span><input type="email" value={f.email} onChange={set("email")} autoComplete="email" /></label>
        <label className="fld"><span>İlçe ({p.city})</span>
          <select value={f.district} onChange={set("district")}><option value="">Seçiniz</option>{dists.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}</select></label>
        <label className="fld"><span>{p.role === "dealer" ? "Bayi adresi" : "Adres"}</span><textarea value={f.address} onChange={set("address")} rows={2} maxLength={300} /></label>
        {msg && <p className={`alert ${msg.ok ? "alert-ok" : "alert-err"}`} role="alert">{msg.t}</p>}
        <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>
      </form>

      <PasswordCard username={p.username} />
      <button type="button" className="btn" onClick={onLogout}>Çıkış yap</button>
    </>
  );
}

function PasswordCard({ username }: { username: string }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [a, setA] = useState(""); const [b, setB] = useState("");
  const [msg, setMsg] = useState<{ ok: boolean; t: string } | null>(null); const [busy, setBusy] = useState(false);
  async function go(e: FormEvent) {
    e.preventDefault(); setMsg(null);
    const bad = checkPassword(a, username);
    if (bad) return setMsg({ ok: false, t: bad });
    if (a !== b) return setMsg({ ok: false, t: "Şifreler aynı değil." });
    setBusy(true);
    const u = await sb.auth.updateUser({ password: a });
    setBusy(false);
    if (u.error) return setMsg({ ok: false, t: "Şifre değiştirilemedi: " + u.error.message });
    setA(""); setB(""); setMsg({ ok: true, t: "Şifren değiştirildi." });
  }
  return (
    <form className="card" onSubmit={go}>
      <h3>Şifre değiştir</h3>
      <label className="fld"><span>Yeni şifre</span><input type="password" value={a} onChange={(e) => setA(e.target.value)} autoComplete="new-password" /></label>
      <label className="fld"><span>Yeni şifre (tekrar)</span><input type="password" value={b} onChange={(e) => setB(e.target.value)} autoComplete="new-password" /></label>
      {msg && <p className={`alert ${msg.ok ? "alert-ok" : "alert-err"}`} role="alert">{msg.t}</p>}
      <button type="submit" className="btn" disabled={busy || !a}>{busy ? "Kaydediliyor…" : "Şifreyi değiştir"}</button>
    </form>
  );
}
