"use client";
import { useRef, useState, type FormEvent } from "react";
import { photoUrl } from "@/lib/format";
import { num, PHOTO_EXT, PHOTO_MAX_BYTES, rpc } from "@/lib/listing/api";
import type { Ctx } from "./types";

export function StepPhotos({ sb, d, settings, patch, next, back }: Ctx) {
  const min = num(settings, "listing.min_photos", 5);
  const max = num(settings, "listing.max_photos", 40);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const input = useRef<HTMLInputElement | null>(null);

  async function upload(files: FileList | null) {
    if (!files || files.length === 0) return;
    setErr(null);
    const list = Array.from(files);
    if (d.photos.length + list.length > max) return setErr(`En fazla ${max} fotoğraf ekleyebilirsin.`);
    for (const f of list) {
      if (!PHOTO_EXT[f.type]) return setErr(`${f.name}: yalnızca JPG, PNG veya WebP yüklenebilir.`);
      if (f.size > PHOTO_MAX_BYTES) return setErr(`${f.name}: dosya 8 MB'dan büyük olamaz.`);
    }
    setBusy(true);
    const { data: u } = await sb.auth.getUser();
    if (!u.user) { setBusy(false); return setErr("Oturumun kapanmış. Tekrar giriş yap."); }
    let photos = [...d.photos];
    for (const f of list) {
      const path = `${u.user.id}/${d.id}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${PHOTO_EXT[f.type]}`;
      const up = await sb.storage.from("listing-photos").upload(path, f, { contentType: f.type, upsert: false });
      if (up.error) { setErr(`${f.name} yüklenemedi. Tekrar dene.`); break; }
      const { error } = await rpc(sb, "add_listing_photo", { p_id: d.id, p_path: path, p_order: photos.length + 1 });
      if (error) { setErr(error); break; }
      photos = [...photos, { path }];
      patch({ photos });
    }
    // kimlikleri (silme için) sunucudan al
    const { data: ph } = await rpc<{ id: string; file_path: string }[]>(sb, "list_listing_photos", { p_id: d.id });
    if (ph) patch({ photos: ph.map((p) => ({ id: p.id, path: p.file_path })) });
    setBusy(false);
    if (input.current) input.current.value = "";
  }

  async function remove(id?: string) {
    if (!id) return;
    setErr(null);
    const { error } = await rpc(sb, "remove_listing_photo", { p_photo: id });
    if (error) return setErr(error);
    patch({ photos: d.photos.filter((p) => p.id !== id) });
  }

  function go(e: FormEvent) {
    e.preventDefault();
    if (d.photos.length < min) return setErr(`En az ${min} fotoğraf gerekli. Şu an ${d.photos.length} fotoğraf var.`);
    next();
  }
  return (
    <form onSubmit={go} noValidate>
      <h2>Fotoğraflar</h2>
      <p className="sub" style={{ marginTop: 0 }}>En az {min}, en çok {max} fotoğraf. İlk fotoğraf kapak olur. Plaka yalnızca fotoğrafta görünür, bunu bilerek yükle.</p>
      {err && <div className="alert alert-err" role="alert">{err}</div>}
      <input ref={input} type="file" accept="image/jpeg,image/png,image/webp" multiple onChange={(e) => upload(e.target.files)} disabled={busy} />
      {busy && <p className="sub">Yükleniyor…</p>}
      <div className="ph-grid">
        {d.photos.map((p, i) => (
          <div className="ph" key={p.path}>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={photoUrl(p.path) ?? ""} alt={`Fotoğraf ${i + 1}`} />
            {i === 0 && <span className="cov">KAPAK</span>}
            <button type="button" onClick={() => remove(p.id)} aria-label={`Fotoğraf ${i + 1} sil`} disabled={!p.id}>×</button>
          </div>
        ))}
      </div>
      <p className="sub">{d.photos.length} / {min} (en az)</p>
      <div className="wiz-nav">
        <button type="button" className="btn btn-ghost" onClick={back}>Geri</button>
        <button type="submit" className="btn btn-p" disabled={busy}>Devam</button>
      </div>
    </form>
  );
}
