"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import {
  ACCOUNT_TYPE, AUCTION_STATUS, KIND, LISTING_STATUS, PAINT_PARTS, PAINT_STATUS, TRAMER,
  dayKey, fmtDateTime, fmtDay, fmtDayLong, fmtMoney, fmtNum, fmtTime, istDate, addDaysStr, photoUrl, yesNo,
} from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead } from "@/components/ui";

type Auc = {
  id: string; status: string; starts_at: string; ends_at: string; opening_price: number; current_price: number; bid_count: number;
  last_bidder: string | null; confirm_deadline: string | null; decided_at: string | null; decided_by_system: boolean | null;
};
type Detail = {
  id: string; listing_no: number; public_code: string; kind: string; status: string; title: string | null; description: string | null;
  price: number | null; city: string | null; district: string | null; published_at: string | null; expires_at: string | null;
  is_premium: boolean; premium_until: string | null;
  vehicle: Record<string, string | number | boolean | null>;
  paint_parts: Record<string, string>; photos: string[]; documents: { kind: string; source: string; file_path: string }[];
  features: { id: number; name: string; group_id: number; group: string }[];
  owner: {
    id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified: boolean; account_type: string; status: string;
    created_at: string; corporate_name: string | null; listings_total: number; listings_sold: number; listings_rejected: number; listings_removed: number;
  };
  plate: string | null; created_at: string; submitted_at: string | null; removed_at: string | null; decision_note: string | null;
  decided_by_name: string | null; fee_paid: boolean; min_photos: number; photo_count: number; auctions: Auc[]; needs_slot: boolean;
};

export default function ListingDetailPage() {
  const { id } = useParams<{ id: string }>();
  const { sb, can } = useAdmin();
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

  async function act(fn: string, args: Record<string, unknown>, done: string): Promise<string | null> {
    const r = await rpc(sb, fn, args);
    if (r.error) return r.error;
    setOk(done); await load();
    return null;
  }

  if (err && !d) return <><Link className="back" href="/ilanlar">‹ İlanlara dön</Link><Msg kind="err">{err}</Msg></>;
  if (!d) return <Loading />;

  const st = LISTING_STATUS[d.status] ?? { label: d.status, tone: "gray" as const };
  const v = d.vehicle ?? {};
  const photos = d.photos ?? [];
  const mainUrl = photoUrl(photos[sel] ?? null);
  const paintCount = Object.keys(d.paint_parts ?? {}).length;
  const damaged = Object.values(d.paint_parts ?? {}).filter((s) => s !== "original").length;

  type Ck = { ok: boolean; warn?: boolean; text: string };
  const checks: Ck[] = [
    { ok: d.photo_count >= d.min_photos, text: `Fotoğraf: ${d.photo_count} adet (en az ${d.min_photos})` },
    { ok: v.plate_verified === true, text: v.plate_verified ? "Plaka doğrulandı" : "Plaka doğrulanmadı" },
    { ok: !!d.title && (d.description ?? "").trim().length >= 20, text: "Başlık ve açıklama dolu" },
    { ok: d.price != null && d.price > 0, text: d.price ? `Fiyat girildi (${fmtMoney(d.price)})` : "Fiyat girilmemiş" },
    { ok: paintCount === 13, text: `Boya durumu: ${paintCount}/13 parça girildi` },
    { ok: d.owner.phone_verified, warn: true, text: d.owner.phone_verified ? "Satıcı telefonu doğrulanmış" : "Satıcı telefonu doğrulanmamış (SMS henüz yok)" },
    { ok: d.owner.listings_rejected === 0, warn: true, text: d.owner.listings_rejected === 0 ? "Satıcının önceki reddedilen ilanı yok" : `Satıcının ${d.owner.listings_rejected} reddedilen ilanı var` },
  ];
  const hardFail = checks.filter((c) => !c.ok && !c.warn);
  const groups = Array.from(new Set((d.features ?? []).map((f) => f.group)));

  return (
    <>
      <Link className="back" href="/ilanlar">‹ İlanlara dön</Link>
      <PageHead title={d.title || "(başlıksız ilan)"}
        sub={`${d.public_code} · İlan no ${d.listing_no} · ${KIND[d.kind]}`}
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
              <div><dt>Plaka (yalnızca yönetim)</dt><dd>{d.plate ? <code>{d.plate}</code> : "-"}</dd></div>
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
              {d.status === "pending_approval" && can("auction", "approve") && (
                <>
                  <button type="button" className="btn btn-g" onClick={() => setDlg("approve")}>✔ Onayla ve yayına al</button>
                  <button type="button" className="btn btn-d" onClick={() => setDlg("reject")}>✖ Reddet</button>
                </>
              )}
              {d.status === "pending_approval" && !can("auction", "approve") && <Msg kind="info">Onay yetkin yok; yalnızca görüntüleyebilirsin.</Msg>}
              {d.needs_slot && can("auction", "edit") && <button type="button" className="btn btn-p" onClick={() => setDlg("slot")}>🗓️ Slot ata</button>}
              {d.kind === "free" && !["removed", "sold", "rejected", "draft"].includes(d.status) && can("auction", "edit") && (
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
              <ul className="checklist">
                {checks.map((c) => (
                  <li key={c.text}><span className={c.ok ? "ck-ok" : c.warn ? "ck-w" : "ck-no"} aria-hidden="true">{c.ok ? "✔" : c.warn ? "!" : "✖"}</span><span>{c.text}</span></li>
                ))}
              </ul>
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

      {dlg === "approve" && (
        <ConfirmDialog title="İlanı onayla" confirmLabel="Onayla ve yayına al" onClose={() => setDlg(null)}
          text={<>
            <p>Bu ilan yayına alınacak{d.kind === "auction" ? " ve slot kurallarına göre ilk uygun boş slota yerleşecek" : ""}.</p>
            {hardFail.length > 0 && <Msg kind="err">Kontrol listesinde eksik var: {hardFail.map((c) => c.text).join("; ")}. Yine de onaylayabilirsin.</Msg>}
          </>}
          onConfirm={(_r) => act("admin_approve_listing", { p_id: d.id }, "İlan onaylandı ve yayına alındı.")} />
      )}
      {dlg === "reject" && (
        <ConfirmDialog title="İlanı reddet" confirmLabel="Reddet" danger reasonLabel="Ret nedeni (satıcıya gösterilir)" minReason={5} onClose={() => setDlg(null)}
          text={<p>İlan reddedilecek{d.fee_paid ? "; ödenen ilan ücreti iade edilecek" : ""}. Bu işlem geri alınamaz.</p>}
          onConfirm={(r) => act("admin_reject_listing", { p_id: d.id, p_reason: r }, "İlan reddedildi.")} />
      )}
      {dlg === "remove" && (
        <ConfirmDialog title="İlanı yayından kaldır" confirmLabel="Kaldır" danger reasonLabel="Kaldırma gerekçesi" minReason={5} onClose={() => setDlg(null)}
          text={<p>İlan yayından kaldırılacak. Bu işlem geri alınamaz.</p>}
          onConfirm={(r) => act("admin_remove_listing", { p_id: d.id, p_reason: r }, "İlan kaldırıldı.")} />
      )}
      {dlg === "slot" && (
        <SlotPicker listingId={d.id} onClose={() => setDlg(null)}
          onDone={async () => { setOk("Slot atandı, açık artırma yaklaşanlara eklendi."); await load(); setDlg(null); }} />
      )}
    </>
  );
}

type SlotRow = { id: string; starts_at: string; ends_at: string; capacity: number; is_active: boolean; used: number };

function SlotPicker({ listingId, onClose, onDone }: { listingId: string; onClose: () => void; onDone: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [slots, setSlots] = useState<SlotRow[] | null>(null);
  const [pick, setPick] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    const today = istDate();
    rpc<SlotRow[]>(sb, "admin_list_slots", { p_from: today, p_to: addDaysStr(today, 14) }).then((r) => {
      if (r.error) { setErr(r.error); return; }
      const now = Date.now();
      setSlots((r.data ?? []).filter((s) => s.is_active && s.used < s.capacity && new Date(s.starts_at).getTime() > now));
    });
  }, [sb]);
  const days = Array.from(new Set((slots ?? []).map((s) => dayKey(s.starts_at))));
  async function go() {
    if (!pick) return;
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_assign_slot", { p_listing: listingId, p_slot: pick });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    await onDone();
  }
  return (
    <Modal title="Slot ata" onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" onClick={onClose} disabled={busy}>Vazgeç</button>
        <button type="button" className="btn btn-p" onClick={go} disabled={!pick || busy}>{busy ? "Atanıyor…" : "Bu slota ata"}</button>
      </>}>
      <p className="sub">Önümüzdeki 14 günün boş slotları. Açık artırma slotun başında başlar, slotun bitişinde biter.</p>
      {err && <Msg kind="err">{err}</Msg>}
      {!slots && !err && <Loading />}
      {slots && slots.length === 0 && <Empty>Boş slot yok. Önce Slotlar sayfasından slot oluşturun.</Empty>}
      <div className="pick">
        {days.map((day) => (
          <div key={day} className="stack">
            <strong>{fmtDayLong(`${day}T12:00:00+03:00`)}</strong>
            {(slots ?? []).filter((s) => dayKey(s.starts_at) === day).map((s) => (
              <button key={s.id} type="button" className={"pickrow" + (pick === s.id ? " on" : "")} onClick={() => setPick(s.id)}>
                <span><strong>{fmtTime(s.starts_at)}</strong> – {fmtTime(s.ends_at)}</span>
                <span className="mute">{s.used}/{s.capacity} dolu</span>
              </button>
            ))}
          </div>
        ))}
      </div>
    </Modal>
  );
}
