"use client";
import { useEffect, useState, type FormEvent } from "react";
import { formatPrice } from "@/lib/format";
import { rpc } from "@/lib/listing/api";
import { Nav } from "./Steps";
import type { Ctx } from "./types";

type Suggest = { available: boolean; reason?: string; sample_count?: number; suggested?: number; low?: number; high?: number };

// ---------- 6) Fiyat ve açıklama ----------
export function StepPrice({ sb, d, patch, next, back }: Ctx) {
  const auction = d.kind === "auction";
  const [title, setTitle] = useState(d.title || [d.brand, d.model, d.subModelName, d.modelYear].filter(Boolean).join(" "));
  const [price, setPrice] = useState(d.price ? String(Math.round(Number(d.price))) : "");
  const [desc, setDesc] = useState(d.description);
  const [warranty, setWarranty] = useState(d.warranty);
  const [swap, setSwap] = useState(d.swapOk);
  const [first, setFirst] = useState(d.firstOwner);
  const [sug, setSug] = useState<Suggest | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => { if (auction) rpc<Suggest>(sb, "suggest_opening_price", { p_listing: d.id }).then((r) => setSug(r.data)); }, [sb, d.id, auction]);

  async function save(e: FormEvent) {
    e.preventDefault(); setErr(null);
    const p = Number(price);
    if (title.trim().length < 5) return setErr("Başlık en az 5 karakter olmalı.");
    if (!Number.isFinite(p) || p <= 0) return setErr(auction ? "Açılış fiyatını yaz." : "Fiyatı yaz.");
    if (desc.trim().length < 20) return setErr("Açıklama en az 20 karakter olmalı.");
    setBusy(true);
    const { error } = await rpc(sb, "update_listing_draft", {
      p_id: d.id, p_data: { title: title.trim(), price: p, description: desc.trim(), warranty, swap_ok: swap, first_owner: first },
    });
    setBusy(false);
    if (error) return setErr(error);
    patch({ title: title.trim(), price: String(p), description: desc.trim(), warranty, swapOk: swap, firstOwner: first });
    next();
  }
  return (
    <form onSubmit={save} noValidate>
      <h2>{auction ? "Açılış fiyatı ve açıklama" : "Fiyat ve açıklama"}</h2>
      {err && <div className="alert alert-err" role="alert">{err}</div>}
      <div className="fld"><label htmlFor="t">İlan başlığı</label>
        <input id="t" value={title} maxLength={100} onChange={(e) => setTitle(e.target.value)} /></div>
      <div className="fld"><label htmlFor="p">{auction ? "Açılış fiyatı (₺)" : "Fiyat (₺)"}</label>
        <input id="p" inputMode="numeric" value={price} onChange={(e) => setPrice(e.target.value.replace(/\D/g, "").slice(0, 10))} />
        {auction && <small>Açık artırma bu fiyattan başlar. Teklifler sabit tutarla artar.</small>}</div>
      {auction && sug && (
        <div className="suggest">
          {sug.available && sug.suggested
            ? <><span>Benzer satılmış araçlara göre öneri: <strong>{formatPrice(sug.suggested)}</strong> ({formatPrice(sug.low ?? 0)} – {formatPrice(sug.high ?? 0)})</span>
                <button type="button" className="btn btn-ghost" onClick={() => setPrice(String(sug.suggested))}>Öneriyi kullan</button></>
            : <span style={{ color: "#5B5F66" }}>Bu araç için henüz yeterli satış verisi yok, öneri gösterilemiyor.</span>}
        </div>
      )}
      <div className="fld"><label htmlFor="d">Açıklama</label>
        <textarea id="d" value={desc} onChange={(e) => setDesc(e.target.value)} maxLength={4000} />
        <small>Aracın bakımı, değişen ve boyalı parçalar, ekstra donanım gibi bilgileri yaz. En az 20 karakter.</small></div>
      <label className="chk"><input type="checkbox" checked={first} onChange={(e) => setFirst(e.target.checked)} />İlk sahibiyim</label>
      <label className="chk"><input type="checkbox" checked={warranty} onChange={(e) => setWarranty(e.target.checked)} />Garantisi devam ediyor</label>
      <label className="chk"><input type="checkbox" checked={swap} onChange={(e) => setSwap(e.target.checked)} />Takas olur</label>
      <Nav busy={busy} back={back} />
    </form>
  );
}
