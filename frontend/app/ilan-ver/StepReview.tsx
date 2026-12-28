"use client";
import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import ListingPreview, { type PreviewData } from "@/components/ListingPreview";
import { formatKm } from "@/lib/format";
import { emptyParts, PART_IDS, type PartId, type PartStatus } from "@/lib/paint/schema";
import { formatPrice } from "@/lib/format";
import { num, rpc, type Opt } from "@/lib/listing/api";
import type { Ctx } from "./types";

type Loaded = {
  city: string | null; district: string | null;
  paint_parts: Record<string, PartStatus>;
  vehicle: Record<string, unknown>;
  features?: { id: number; name: string; group: string; group_id: number }[];
};

function groupFeatures(list: { name: string; group: string }[]) {
  const out: { group: string; items: string[] }[] = [];
  for (const f of list) {
    const g = out.find((x) => x.group === f.group);
    if (g) g.items.push(f.name); else out.push({ group: f.group, items: [f.name] });
  }
  return out;
}

const TRAMER: Record<string, string> = { none: "Yok", unknown: "Bilinmiyor" };

// ---------- 7) Önizleme ve gönder ----------
export function StepReview({ sb, d, settings, goto, back }: Ctx) {
  const auction = d.kind === "auction";
  const fee = num(settings, "auction.listing_fee", 0);
  const minPhotos = num(settings, "listing.min_photos", 5);
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [labels, setLabels] = useState<Record<string, Opt[]>>({});
  const [ok, setOk] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [needContact, setNeedContact] = useState(false);
  const [contactOk, setContactOk] = useState(false);
  const [result, setResult] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const moto = d.vehicleType === "motorsiklet_utv_atv";
      const groups = ["fuel", "gear", "body", "drive", "color", moto ? "engine_moto" : "engine_car"];
      const [l, ...opts] = await Promise.all([
        rpc<Loaded>(sb, "get_listing", { p_id: d.id }),
        ...groups.map((g) => rpc<Opt[]>(sb, "list_options", { p_group: g })),
      ]);
      setLabels(Object.fromEntries(groups.map((g, i) => [g, opts[i].data ?? []])));
      setLoaded(l.data);
    })();
  }, [sb, d.id, d.vehicleType]);

  const data: PreviewData | null = useMemo(() => {
    if (!loaded) return null;
    const lab = (group: string, code: string) => (code ? (labels[group] ?? []).find((o) => o.code === code)?.label ?? code : null);
    const engineGroup = d.vehicleType === "motorsiklet_utv_atv" ? "engine_moto" : "engine_car";
    const paint = emptyParts();
    for (const p of PART_IDS) { const v = loaded.paint_parts?.[p]; if (v) paint[p as PartId] = v; }
    const tramer = d.tramerStatus === "yes" ? (d.tramerAmount ? `Var, ${formatPrice(Number(d.tramerAmount))}` : null) : d.tramerStatus ? TRAMER[d.tramerStatus] : null;
    return {
      kind: d.kind, title: d.title, price: d.price ? Number(d.price) : null,
      city: loaded.city, district: loaded.district,
      location: d.lat != null && d.lng != null ? { lat: d.lat, lng: d.lng } : null,
      photos: d.photos.map((p) => p.path),
      facts: [
        { label: "Marka", value: d.brand, edit: 1 },
        { label: "Model", value: d.model, edit: 1 },
        { label: "Alt model / paket", value: d.subModelName || "-" },
        { label: "Model yılı", value: d.modelYear ? String(d.modelYear) : null, edit: 1 },
        { label: "Kilometre", value: d.km ? formatKm(Number(d.km)) : null, edit: 2 },
        { label: "Yakıt", value: lab("fuel", d.fuel), edit: 2 },
        { label: "Vites", value: lab("gear", d.gear), edit: 2 },
        { label: "Kasa tipi", value: lab("body", d.body), edit: 2 },
        { label: "Renk", value: lab("color", d.color), edit: 2 },
        { label: "Motor", value: lab(engineGroup, d.engine) ?? "-" },
        { label: "Çekiş", value: lab("drive", d.drive) ?? "-" },
      ],
      features: groupFeatures(loaded.features ?? []),
      paint, paintSet: d.paintSaved, tramer, description: d.description,
      flags: [d.firstOwner && "İlk sahibi", d.warranty && "Garantisi devam ediyor", d.swapOk && "Takas olur"].filter(Boolean) as string[],
    };
  }, [loaded, labels, d]);

  // Sunucunun göndermeden önce aradığı alanlar; eksik varsa gönderme düğmesi kapalı
  const missing: string[] = [];
  if (!d.plateVerified) missing.push("Plaka doğrulanmadı");
  if (d.title.trim().length < 5) missing.push("Başlık");
  if (!d.price) missing.push("Fiyat");
  if (d.description.trim().length < 20) missing.push("Açıklama");
  if (!d.cityId || !d.districtId) missing.push("İl ve ilçe");
  if (d.address.trim().length < 10 || d.lat == null || d.lng == null) missing.push("Açık adres ve harita konumu");
  if (!d.km || !d.fuel || !d.gear || !d.body || !d.color) missing.push("Araç bilgileri");
  if (!d.tramerStatus || (d.tramerStatus === "yes" && !d.tramerAmount)) missing.push("Tramer");
  if (!d.paintSaved) missing.push("Boya ve değişen durumu");
  if (d.photos.length < minPhotos) missing.push(`Fotoğraf (en az ${minPhotos})`);

  async function submit() {
    setErr(null);
    if (missing.length) return setErr("Eksik bilgiler var: " + missing.join(", ") + ". Önizlemedeki kırmızı yerleri tamamla.");
    if (!ok) return setErr("Bilgilerin doğru olduğunu onayla.");
    if (needContact && !contactOk) return setErr("İletişim bilgilerinin ilanda yayınlanmasını kabul etmelisin.");
    setBusy(true);
    if (needContact) await rpc(sb, "accept_listing_contact", { p_id: d.id });
    const { data: st, error } = await rpc<string>(sb, "submit_listing", { p_id: d.id });
    setBusy(false);
    if (error) {
      if (error.includes("İletişim bilgilerinin")) setNeedContact(true);   // eski taslak: onay kutusunu burada iste
      return setErr(error);
    }
    setResult(String(st));
  }

  if (result) {
    return (
      <div>
        <h2>{result === "live" ? "İlanın yayında" : "İlanın onaya gönderildi"}</h2>
        <div className="alert alert-ok">
          {result === "live" ? "İlanın yayına alındı." : "İlanın yönetici onayına gönderildi. Onaylanınca yayına girer."}
        </div>
        <div className="wiz-nav"><Link href="/" className="btn btn-ghost">Anasayfa</Link><Link href="/hesabim" className="btn btn-n">Hesabım</Link></div>
      </div>
    );
  }
  return (
    <div>
      <h2>İlan önizlemesi</h2>
      <p className="sub" style={{ marginTop: 0 }}>İlanın sitede böyle görünecek. Kırmızı yazılar eksik bilgidir; yanındaki düğmeyle ilgili adıma gidip tamamlayabilirsin.</p>
      {missing.length > 0 && <div className="alert alert-err">Göndermeden önce tamamlanacaklar: {missing.join(", ")}.</div>}
      {err && <div className="alert alert-err" role="alert">{err}</div>}
      {needContact && (
        <label className="chk" style={{ margin: "8px 0" }}>
          <input type="checkbox" checked={contactOk} onChange={(e) => setContactOk(e.target.checked)} />
          <span>{String(settings["text.listing_contact_consent"] ?? "İletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum.")}</span>
        </label>
      )}
      {data ? <ListingPreview data={data} onEdit={goto} /> : <p>Önizleme hazırlanıyor…</p>}
      <div className="fee-box">
        {auction
          ? (fee > 0 ? <>İlan ücreti <strong>{formatPrice(fee)}</strong> cüzdanından düşülür. Paket hakkın varsa ücret alınmaz.</> : <>Bu ilan için ilan ücreti yok.</>)
          : <>Ücretsiz ilan hakkından 1 hak kullanılır.</>}
        <br />İlan gönderildikten sonra düzenlenemez.
      </div>
      <label className="chk"><input type="checkbox" checked={ok} onChange={(e) => setOk(e.target.checked)} />Girdiğim bilgilerin doğru olduğunu onaylıyorum.</label>
      <div className="wiz-nav">
        <button type="button" className="btn btn-ghost" onClick={back}>Geri</button>
        <button type="button" className="btn btn-p" onClick={submit} disabled={busy || missing.length > 0}>{busy ? "Gönderiliyor…" : "İlanı gönder"}</button>
      </div>
    </div>
  );
}
