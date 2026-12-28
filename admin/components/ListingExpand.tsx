"use client";
// İlan satırı açılınca görünen özet panel: fotoğraflar, araç bilgileri, boya, satıcı, kontrol listesi, kısa kayıt.
// Tam ayrıntı için "Aç" bağlantısı (ilan sayfası). Plaka yalnızca yönetimde görünür; her açılış denetim kaydına yazılır.
import { useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { ACCOUNT_TYPE, AUCTION_STATUS, PAINT_PARTS, PAINT_STATUS, TRAMER, fmtDateTime, fmtMoney, fmtNum, photoUrl, yesNo, mapLink } from "@/lib/admin/format";
import { Badge, Loading, Msg } from "@/components/ui";
import { Checklist, RowActions, buildChecks, type ActItem, type Detail, type DlgKind } from "@/components/listing-shared";

export default function ListingExpand({ id, ver, item, onAct }: { id: string; ver: number; item: ActItem; onAct: (k: DlgKind) => void }) {
  const { sb, hasAct } = useAdmin();
  const [d, setD] = useState<Detail | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [sel, setSel] = useState(0);

  useEffect(() => {
    let on = true;
    rpc<Detail>(sb, "admin_get_listing", { p_id: id }).then((r) => {
      if (!on) return;
      if (r.error) setErr(r.error); else { setErr(null); setD(r.data); }
    });
    return () => { on = false; };
  }, [sb, id, ver]);

  if (err && !d) return <div className="lx"><Msg kind="err">{err}</Msg></div>;
  if (!d) return <div className="lx"><Loading /></div>;

  const v = d.vehicle ?? {};
  const photos = d.photos ?? [];
  const main = photoUrl(photos[sel] ?? null);
  const parts = d.paint_parts ?? {};
  const marked = PAINT_PARTS.filter((p) => parts[p.key] && parts[p.key] !== "original");
  const known = Object.keys(parts).length;
  const au = d.auctions?.[0];
  const checks = buildChecks(d);

  return (
    <div className="lx">
      <div className="lx-photos">
        {main ? <a href={main} target="_blank" rel="noreferrer"><img className="lx-main" src={main} alt={`Fotoğraf ${sel + 1}`} /></a> : <div className="lx-main none">Fotoğraf yok</div>}
        {photos.length > 1 && (
          <div className="lx-thumbs">
            {photos.slice(0, 10).map((p, i) => (
              <button key={p} type="button" className={i === sel ? "on" : ""} onClick={() => setSel(i)} aria-label={`Fotoğraf ${i + 1}`}>
                <img src={photoUrl(p) ?? ""} alt="" loading="lazy" />
              </button>
            ))}
            {photos.length > 10 && <span className="mute lx-more">+{photos.length - 10}</span>}
          </div>
        )}
      </div>

      <div className="lx-mid">
        <h3>Araç</h3>
        <dl className="lx-kv">
          <div><dt>Marka / model</dt><dd>{[v.brand, v.model].filter(Boolean).join(" ") || "-"}</dd></div>
          <div><dt>Alt model</dt><dd>{(v.sub_model_name as string) || "-"}</dd></div>
          <div><dt>Yıl · Km</dt><dd>{v.model_year ?? "-"} · {v.km != null ? `${fmtNum(v.km as number)} km` : "-"}</dd></div>
          <div><dt>Konum</dt><dd>{[d.city, d.district].filter(Boolean).join(" / ") || "-"}</dd></div>
          <div><dt>Açık adres</dt><dd>{d.address || "-"}{(() => { const u = mapLink(d.location?.lat, d.location?.lng, d.address); return u ? <> · <a href={u} target="_blank" rel="noopener noreferrer">Haritada aç</a></> : null; })()}</dd></div>
          <div><dt>Yakıt · Vites</dt><dd>{(v.fuel as string) || "-"} · {(v.gear as string) || "-"}</dd></div>
          <div><dt>Kasa · Çekiş</dt><dd>{(v.body as string) || "-"} · {(v.drive as string) || "-"}</dd></div>
          <div><dt>Renk · Motor</dt><dd>{(v.color as string) || "-"} · {(v.engine as string) || "-"}</dd></div>
          <div><dt>Tramer</dt><dd>{TRAMER[v.tramer_status as string] ?? "-"}{v.tramer_amount ? ` · ${fmtMoney(v.tramer_amount as number)}` : ""}</dd></div>
          <div><dt>Garanti · Takas</dt><dd>{yesNo(v.warranty as boolean | null)} · {yesNo(v.swap_ok as boolean | null)}</dd></div>
          <div><dt>Plaka (yönetim)</dt><dd>{d.plate ? <code>{d.plate}</code> : hasAct(`${d.kind === "auction" ? "auction" : "free_listing"}.listing.view_plate`) ? "-" : <span className="mute">Yetkin yok</span>}{v.plate_verified ? " ✔" : ""}</dd></div>
        </dl>
        <h3>Boya durumu</h3>
        {known === 0 ? <small className="mute">Girilmemiş</small> : marked.length === 0 ? <Badge tone="green">Tamamı orijinal</Badge> : (
          <div className="chips">
            {marked.map((p) => { const s = PAINT_STATUS[parts[p.key]]; return <Badge key={p.key} tone={s?.tone ?? "gray"}>{p.label}: {s?.label ?? "-"}</Badge>; })}
          </div>
        )}
        {d.description && <><h3>Açıklama</h3><p className="lx-desc">{d.description}</p></>}
      </div>

      <div className="lx-side">
        <h3>Satıcı</h3>
        <dl className="lx-kv one">
          <div><dt>Ad</dt><dd>{d.owner.full_name ?? "-"} <Badge tone="gray">{ACCOUNT_TYPE[d.owner.account_type] ?? d.owner.account_type}</Badge></dd></div>
          {d.owner.corporate_name && <div><dt>Firma</dt><dd>{d.owner.corporate_name}</dd></div>}
          <div><dt>Telefon</dt><dd>{d.owner.phone ?? "-"} {d.owner.phone_verified ? <Badge tone="green">doğrulandı</Badge> : <Badge tone="gray">doğrulanmadı</Badge>}</dd></div>
          <div><dt>E-posta</dt><dd>{d.owner.email ?? "-"}</dd></div>
          <div><dt>İlanları</dt><dd>{d.owner.listings_total} toplam · {d.owner.listings_sold} satıldı · {d.owner.listings_rejected} reddedildi</dd></div>
        </dl>

        {d.status === "pending_approval" ? (
          <><h3>Kontrol listesi</h3><Checklist checks={checks} /></>
        ) : (
          <>
            <h3>Kayıt</h3>
            <dl className="lx-kv one">
              <div><dt>Onaya gönderildi</dt><dd>{fmtDateTime(d.submitted_at)}</dd></div>
              <div><dt>Yayına girdi</dt><dd>{fmtDateTime(d.published_at)}</dd></div>
              {au && <div><dt>Son açık artırma</dt><dd>{(AUCTION_STATUS[au.status]?.label ?? au.status)} · {au.bid_count} teklif · {fmtMoney(au.current_price)}</dd></div>}
              {d.decision_note && <div><dt>Karar notu{d.decided_by_name ? ` (${d.decided_by_name})` : ""}</dt><dd>{d.decision_note}</dd></div>}
            </dl>
          </>
        )}
      </div>

      <div className="lx-foot">
        <small className="mute">Gönderilme: {fmtDateTime(d.submitted_at ?? d.created_at)} · {d.photo_count} fotoğraf · {d.features?.length ?? 0} donanım maddesi</small>
        <RowActions it={item} onAct={onAct} />
      </div>
    </div>
  );
}
