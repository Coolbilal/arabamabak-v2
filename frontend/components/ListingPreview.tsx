"use client";
import { useState, type ReactNode } from "react";
import PaintSchema from "@/components/PaintSchema";
import { Lightbox, SafeImg } from "@/components/PhotoGallery";
import { PlaceMap } from "@/components/PlacePicker";
import { formatPrice, photoUrl } from "@/lib/format";
import { PART_IDS, PART_LABEL, STATUS_LABEL, type PartId, type PartStatus } from "@/lib/paint/schema";

export type PreviewData = {
  kind: "auction" | "free";
  title: string;
  price: number | null;
  city: string | null;
  district: string | null;
  location?: { lat: number; lng: number } | null;   // harita pini (herkese görünür)
  photos: string[];                       // Storage yolları
  facts: { label: string; value: string | null; edit?: number }[];  // araç bilgileri
  paint: Record<PartId, PartStatus>;
  paintSet: boolean;
  tramer: string | null;
  description: string;
  features: { group: string; items: string[] }[];
  flags: string[];                        // İlk sahibi, Garantili, Takas olur
};

type Props = { data: PreviewData; onEdit?: (step: number) => void; publicView?: boolean; extra?: ReactNode };

const MissMark = ({ children }: { children: ReactNode }) => <span className="pv-miss">{children}</span>;

// İlanın sitede göründüğü gibi önizleme. Eksik alanlar kırmızı gösterilir, "Düzenle" ile ilgili adıma gidilir.
// Plaka hiçbir yerde yazı olarak gösterilmez.
export default function ListingPreview({ data, onEdit, publicView, extra }: Props) {
  // Herkese açık görünümde eksik alanlar kırmızı uyarı yerine "-" gösterir.
  const Miss = ({ children }: { children: ReactNode }) => (publicView ? <span className="muted">-</span> : <MissMark>{children}</MissMark>);
  const [cur, setCur] = useState(0);
  const [lb, setLb] = useState(false);
  const edit = (step: number, text = "Düzenle") =>
    onEdit ? <button type="button" className="pv-edit" onClick={(e) => { e.preventDefault(); e.stopPropagation(); onEdit(step); }}>{text}</button> : null;
  const auction = data.kind === "auction";
  const where = [data.city, data.district].filter(Boolean).join(" / ");
  const marked = PART_IDS.filter((p) => data.paint[p] !== "original");
  const main = data.photos[cur] ? photoUrl(data.photos[cur]) : null;

  return (
    <article className="pv">
      <header className="pv-head">
        <div>
          <span className={"pv-badge " + (auction ? "au" : "fr")}>{auction ? "AÇIK ARTIRMA" : "ÜCRETSİZ İLAN"}</span>
          <h1 className="pv-title">{data.title.trim() ? data.title : <Miss>Başlık eksik</Miss>} {edit(7)}</h1>
          <p className="pv-where">{where ? where : <Miss>Konum eksik</Miss>} {edit(3)}</p>
        </div>
        <div className="pv-price">
          <small>{auction ? "Açılış fiyatı" : "Fiyat"}</small>
          <strong>{data.price ? formatPrice(data.price) : <Miss>Fiyat eksik</Miss>}</strong>
          {edit(7)}
        </div>
      </header>

      <div className="pv-grid">
        <section className="pv-media" aria-label="Fotoğraflar">
          <div className="pv-main">
            {main ? (
              <button type="button" className="pv-zoom" onClick={() => setLb(true)} aria-label="Fotoğrafı büyüt">
                <SafeImg src={main} alt={`Fotoğraf ${cur + 1}`} eager />
                <span className="pv-zoom-hint">🔍 Büyüt · {data.photos.length} fotoğraf</span>
              </button>
            ) : <div className="pv-nophoto"><Miss>Fotoğraf eksik</Miss></div>}
          </div>
          <div className="pv-thumbs">
            {data.photos.map((p, i) => (
              <button key={p} type="button" className={i === cur ? "on" : ""} onClick={() => setCur(i)} aria-label={`Fotoğraf ${i + 1}`}>
                <SafeImg src={photoUrl(p)} alt="" />
              </button>
            ))}
          </div>
          {lb && <Lightbox photos={data.photos} start={cur} onClose={() => setLb(false)} />}
          <p className="pv-count">{data.photos.length} fotoğraf {edit(6, "Fotoğrafları düzenle")}</p>
        </section>

        <section className="pv-facts" aria-label="Araç bilgileri">
          <h2>Araç bilgileri {edit(2)}</h2>
          <dl>
            {data.facts.map((f) => (
              <div key={f.label}>
                <dt>{f.label}</dt>
                <dd>{f.value ? f.value : <>{<Miss>Eksik</Miss>} {f.edit ? edit(f.edit, "Tamamla") : null}</>}</dd>
              </div>
            ))}
            <div><dt>Tramer kaydı</dt><dd>{data.tramer ? data.tramer : <><Miss>Eksik</Miss> {edit(4, "Tamamla")}</>}</dd></div>
          </dl>
          {data.flags.length > 0 && <p className="pv-flags">{data.flags.map((x) => <span key={x}>{x}</span>)}</p>}
          {extra && <div className="pv-act">{extra}</div>}
        </section>
      </div>

      <details className="pv-sec pv-fold" open>
        <summary><h2>Boya ve değişen durumu {edit(4)}</h2></summary>
        {!data.paintSet && <p><Miss>Boya ve değişen durumu henüz kaydedilmedi.</Miss> {edit(4, "Tamamla")}</p>}
        <div className="pv-paint">
          <PaintSchema value={data.paint} />
          <div>
            {marked.length === 0
              ? <p>Tüm parçalar orijinal.</p>
              : <ul className="pv-parts">{marked.map((p) => <li key={p}><strong>{PART_LABEL[p]}</strong>: {STATUS_LABEL[data.paint[p]]}</li>)}</ul>}
          </div>
        </div>
      </details>

      <details className="pv-sec pv-fold" open>
        <summary><h2>Donanım ve özellikler {edit(5)}</h2></summary>
        {data.features.length === 0
          ? <p className="pv-none">{publicView ? "Donanım bilgisi girilmemiş." : "Donanım işaretlenmedi. İstersen aracındaki donanımları ekleyebilirsin."}</p>
          : <div className="pv-feats">{data.features.map((g) => (
              <details key={g.group} className="pv-grp">
                <summary><h3>{g.group} <span className="pv-n">({g.items.length})</span></h3></summary>
                <ul>{g.items.map((x) => <li key={x}>{x}</li>)}</ul>
              </details>
            ))}</div>}
      </details>

      <details className="pv-sec pv-fold" open>
        <summary><h2>Açıklama {edit(7)}</h2></summary>
        {data.description.trim().length >= 20
          ? <p className="pv-desc">{data.description}</p>
          : <p><Miss>Açıklama eksik ya da çok kısa (en az 20 karakter).</Miss></p>}
      </details>
      {(data.location || !publicView) && (
        <details className="pv-sec pv-fold" open>
          <summary><h2>Konum {edit(3)}</h2></summary>
          {data.location
            ? <><p className="pv-where">{where}</p><PlaceMap lat={data.location.lat} lng={data.location.lng} /></>
            : <p><Miss>Açık adres ve harita konumu eksik.</Miss> {edit(3, "Tamamla")}</p>}
        </details>
      )}
      <p className="pv-note">Plaka güvenliğiniz için ilan sayfasında yazı olarak gösterilmez.</p>
    </article>
  );
}

