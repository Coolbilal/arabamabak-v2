"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import {
  ACCOUNT_TYPE, AUCTION_STATUS, KIND, LISTING_STATUS, PAINT_PARTS, PAINT_STATUS, TRAMER,
  fmtDateTime, fmtDay, fmtMoney, fmtNum, fmtTime, photoUrl, yesNo, mapLink } from "@/lib/admin/format";
import { Badge, Empty, Loading, Msg, PageHead } from "@/components/ui";
import { Checklist, ListingDialogs, buildChecks, listingAct, type Detail } from "@/components/listing-shared";


export default function ListingDetailPage() {
  const { id } = useParams<{ id: string }>();
  const { sb, hasAct } = useAdmin();
  const [d, setD] = useState<Detail | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [sel, setSel] = useState(0);
  const [dlg, setDlg] = useState<null | "approve" | "reject" | "remove" | "slot">(null);

  const load = useCallback(async () => {
    const r = await rpc<Detail>(sb, "admin_get_listing", { p_id: id });
    if (r.error) setErr(r.error); else { setErr(null); setD(r.data); }
  }, [sb, id]);
  useEffect(() => { void load(); }, [load]);

  if (err && !d) return <><Link className="back" href="/ilanlar">‹ İlanlara dön</Link><Msg kind="err">{err}</Msg></>;
  if (!d) return <Loading />;

  const st = LISTING_STATUS[d.status] ?? { label: d.status, tone: "gray" as const };
  const v = d.vehicle ?? {};
  const photos = d.photos ?? [];
  const mainUrl = photoUrl(photos[sel] ?? null);
  const paintCount = Object.keys(d.paint_parts ?? {}).length;
  const damaged = Object.values(d.paint_parts ?? {}).filter((s) => s !== "original").length;

  const checks = buildChecks(d);

  const groups = Array.from(new Set((d.features ?? []).map((f) => f.group)));

  return (
    <>
      <Link className="back" href={d.kind === "free" ? "/ucretsiz-ilanlar" : "/ilanlar"}>‹ İlanlara dön</Link>
      <PageHead title={d.title || "(başlıksız ilan)"}
        sub={`${d.public_code} · İlan no ${d.listing_no} · ${KIND[d.kind]}${d.converted ? " (oyla açık artırmaya çıkarıldı)" : ""}${d.kind === "free" ? ` · ${d.votes ?? 0} oy` : ""}`}
        right={<><Badge tone={st.tone}>{st.label}</Badge>{d.needs_slot && <Badge tone="orange">Slot bekliyor</Badge>}{d.is_premium && <Badge tone="yellow">Premium</Badge>}</>} />
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}

      <div className="dgrid">
        <div>
          <section className="card">
            <h2>Fotoğraflar <small className="mute">{photos.length} adet</small></h2>
            {photos.length === 0 ? <Empty>Fotoğraf yok</Empty> : (
              <div className="gal">
                {mainUrl && <a href={mainUrl} target="_blank" rel="noreferrer"><img className="galmain" src={mainUrl} alt={`Fotoğraf ${sel + 1}`} /></a>}
                <div className="galthumbs">
                  {photos.map((p, i) => (
                    <button key={p} type="button" className={i === sel ? "on" : ""} onClick={() => setSel(i)} aria-label={`Fotoğraf ${i + 1}`}>
                      <img src={photoUrl(p) ?? ""} alt="" loading="lazy" />
                    </button>
                  ))}
                </div>
              </div>
            )}
          </section>

          <section className="card">
            <h2>Araç bilgileri {v.eids_locked && <Badge tone="blue">EİDS kilitli</Badge>}</h2>
            <dl className="kv">
              <div><dt>Marka / model</dt><dd>{[v.brand, v.model].filter(Boolean).join(" ") || "-"}</dd></div>
              <div><dt>Alt model</dt><dd>{(v.sub_model_name as string) || "-"}</dd></div>
              <div><dt>Model yılı</dt><dd>{v.model_year ?? "-"}</dd></div>
              <div><dt>Kilometre</dt><dd>{v.km != null ? `${fmtNum(v.km as number)} km` : "-"}</dd></div>
              <div><dt>Yakıt</dt><dd>{(v.fuel as string) || "-"}</dd></div>
              <div><dt>Vites</dt><dd>{(v.gear as string) || "-"}</dd></div>
              <div><dt>Kasa tipi</dt><dd>{(v.body as string) || "-"}</dd></div>
              <div><dt>Çekiş</dt><dd>{(v.drive as string) || "-"}</dd></div>
              <div><dt>Renk</dt><dd>{(v.color as string) || "-"}</dd></div>
              <div><dt>Motor</dt><dd>{(v.engine as string) || "-"}</dd></div>
              <div><dt>Tramer</dt><dd>{TRAMER[v.tramer_status as string] ?? "-"}{v.tramer_amount ? ` · ${fmtMoney(v.tramer_amount as number)}` : ""}</dd></div>
              <div><dt>Garanti</dt><dd>{yesNo(v.warranty as boolean | null)}</dd></div>
              <div><dt>Takas</dt><dd>{yesNo(v.swap_ok as boolean | null)}</dd></div>
              <div><dt>İlk sahibinden</dt><dd>{yesNo(v.first_owner as boolean | null)}</dd></div>
              <div><dt>Konum</dt><dd>{[d.city, d.district].filter(Boolean).join(" / ") || "-"}</dd></div>
              <div><dt>Açık adres</dt><dd>{d.address || "-"}{(() => { const u = mapLink(d.location?.lat, d.location?.lng, d.address); return u ? <> · <a href={u} target="_blank" rel="noopener noreferrer">Haritada aç</a></> : null; })()}</dd></div>
              <div><dt>Plaka (yalnızca yönetim)</dt><dd>{d.plate ? <code>{d.plate}</code> : hasAct(listingAct(d.kind, "view_plate")) ? "-" : <span className="mute">Plakayı görme yetkin yok</span>}</dd></div>
            </dl>
          </section>

          <section className="card">
            <h2>Boya ve değişen durumu <small className="mute">{damaged === 0 ? "tamamı orijinal" : `${damaged} parça işlemli`}</small></h2>
            {paintCount === 0 ? <Empty>Boya durumu girilmemiş</Empty> : (
              <div className="paintgrid">
                {PAINT_PARTS.map((p) => {
                  const s = PAINT_STATUS[d.paint_parts[p.key]];
                  return <div key={p.key}><span>{p.label}</span>{s ? <Badge tone={s.tone}>{s.label}</Badge> : <Badge>Girilmedi</Badge>}</div>;
                })}
              </div>
            )}
          </section>

          <section className="card">
            <h2>Açıklama</h2>
            <p className="desc">{d.description || "-"}</p>
          </section>

          {groups.length > 0 && (
            <section className="card">
              <h2>Donanım ve özellikler <small className="mute">{d.features.length} madde</small></h2>
              <div className="stack">
                {groups.map((g) => (
                  <div key={g}><strong>{g}</strong>
                    <div className="chips" style={{ marginTop: 6 }}>{d.features.filter((f) => f.group === g).map((f) => <Badge key={f.id} tone="gray">{f.name}</Badge>)}</div>
                  </div>
                ))}
              </div>
            </section>
          )}

          {d.auctions.length > 0 && (
            <section className="card">
              <h2>Açık artırma geçmişi</h2>
              <ul className="tl">
                {d.auctions.map((a) => {
                  const s = AUCTION_STATUS[a.status] ?? { label: a.status, tone: "gray" as const };
                  return (
                    <li key={a.id}>
                      <div className="statusline"><Badge tone={s.tone}>{s.label}</Badge><strong>{fmtDateTime(a.starts_at)} – {fmtTime(a.ends_at)}</strong></div>
                      <small className="mute">Açılış {fmtMoney(a.opening_price)} · Son teklif {fmtMoney(a.current_price)} · {a.bid_count} teklif{a.last_bidder ? ` · Son teklif veren: ${a.last_bidder}` : ""}
                        {a.decided_at ? ` · Sonuç ${fmtDateTime(a.decided_at)} (${a.decided_by_system ? "sistem" : "satıcı"})` : ""}</small>
                    </li>
                  );
                })}
              </ul>
            </section>
          )}
        </div>

        <aside className="sticky">
          <section className="card">
            <h2>İşlemler</h2>
            <div className="actions">
              {d.status === "pending_approval" && hasAct(listingAct(d.kind, "approve")) && (
                <button type="button" className="btn btn-g" onClick={() => setDlg("approve")}>✔ Onayla ve yayına al</button>
              )}
              {d.status === "pending_approval" && hasAct(listingAct(d.kind, "reject")) && (
                <button type="button" className="btn btn-d" onClick={() => setDlg("reject")}>✖ Reddet</button>
              )}
              {d.status === "pending_approval" && !hasAct(listingAct(d.kind, "approve")) && !hasAct(listingAct(d.kind, "reject")) && <Msg kind="info">Onay ve ret yetkin yok; yalnızca görüntüleyebilirsin.</Msg>}
              {d.needs_slot && hasAct("auction.slot.assign") && <button type="button" className="btn btn-p" onClick={() => setDlg("slot")}>🗓️ Slot ata</button>}
              {d.kind === "free" && !["removed", "sold", "rejected", "draft"].includes(d.status) && hasAct("free_listing.listing.remove") && (
                <button type="button" className="btn btn-o" onClick={() => setDlg("remove")}>Yayından kaldır</button>
              )}
              {d.kind === "auction" && ["live", "passive"].includes(d.status) && (
                <small className="mute">Ücretli açık artırma ilanı yönetici tarafından kaldırılamaz.</small>
              )}
              {d.status === "pending_approval" && d.kind === "auction" && d.fee_paid && <small className="mute">Reddedilirse ödenen ilan ücreti iade edilir.</small>}
            </div>
          </section>

          {d.status === "pending_approval" && (
            <section className="card">
              <h2>Kontrol listesi</h2>
              <Checklist checks={checks} />
            </section>
          )}

          <section className="card">
            <h2>Satıcı</h2>
            <dl className="kv" style={{ gridTemplateColumns: "1fr" }}>
              <div><dt>Ad soyad</dt><dd>{d.owner.full_name ?? "-"} <Badge tone="gray">{ACCOUNT_TYPE[d.owner.account_type] ?? d.owner.account_type}</Badge></dd></div>
              {d.owner.corporate_name && <div><dt>Firma</dt><dd>{d.owner.corporate_name}</dd></div>}
              <div><dt>E-posta</dt><dd>{d.owner.email ?? "-"}</dd></div>
              <div><dt>Telefon</dt><dd>{d.owner.phone ?? "-"} {d.owner.phone_verified ? <Badge tone="green">doğrulandı</Badge> : <Badge tone="gray">doğrulanmadı</Badge>}</dd></div>
              <div><dt>Üyelik</dt><dd>{fmtDay(d.owner.created_at)}{d.owner.status !== "active" ? ` · ${d.owner.status}` : ""}</dd></div>
              <div><dt>İlanları</dt><dd>{d.owner.listings_total} toplam · {d.owner.listings_sold} satıldı · {d.owner.listings_rejected} reddedildi · {d.owner.listings_removed} kaldırıldı</dd></div>
            </dl>
          </section>

          <section className="card">
            <h2>Kayıt</h2>
            <dl className="kv" style={{ gridTemplateColumns: "1fr" }}>
              <div><dt>Fiyat {d.kind === "auction" ? "(açılış)" : ""}</dt><dd>{fmtMoney(d.price)}</dd></div>
              <div><dt>Oluşturuldu</dt><dd>{fmtDateTime(d.created_at)}</dd></div>
              <div><dt>Onaya gönderildi</dt><dd>{fmtDateTime(d.submitted_at)}</dd></div>
              <div><dt>Yayına girdi</dt><dd>{fmtDateTime(d.published_at)}</dd></div>
              {d.expires_at && <div><dt>Yayın bitişi</dt><dd>{fmtDateTime(d.expires_at)}</dd></div>}
              {d.kind === "auction" && <div><dt>İlan ücreti</dt><dd>{d.fee_paid ? "Ödendi" : "Ücret yok"}</dd></div>}
              {d.decision_note && <div><dt>Karar notu{d.decided_by_name ? ` (${d.decided_by_name})` : ""}</dt><dd>{d.decision_note}</dd></div>}
              {d.documents.length > 0 && <div><dt>Belgeler</dt><dd>Ekspertiz raporu eklenmiş ({d.documents[0].source === "platform" ? "arabamabak.com" : "satıcı"})</dd></div>}
            </dl>
          </section>
        </aside>
      </div>


      <ListingDialogs dlg={dlg} id={d.id} kind={d.kind} feePaid={d.fee_paid} detail={d} onClose={() => setDlg(null)}
        onDone={async (m) => { setOk(m); await load(); }} />
    </>
  );
}

