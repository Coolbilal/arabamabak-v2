"use client";
import { useEffect, useState } from "react";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";

type Offer = {
  listing: { id: string; title: string | null; price: number | null; public_code: string | null };
  offer: { status: string; votes: number; threshold: number; expires_at: string };
  fees: { listing_fee: number; use_package_right: boolean; account_type: string; block_amount: number; module_fee: number };
  can_accept: boolean; reason: string | null;
};

const REASON: Record<string, string> = {
  expired: "Bu teklifin süresi doldu.", accepted: "Bu teklifi kabul ettin; ilanın açık artırma onayına gönderildi.",
  declined: "Bu teklifi reddettin; ilanın ücretsiz olarak yayında kalır.", cancelled: "Bu teklif iptal edildi.",
  listing_closed: "İlan artık yayında olmadığı için açık artırmaya çıkarılamaz.",
  module_closed: "Açık artırma şu an kapalı. Daha sonra tekrar dene.", class_closed: "Bu araç sınıfı için açık artırma şu an kapalı.",
};

export default function OfferClient({ id }: { id: string }) {
  const [d, setD] = useState<Offer | null | undefined>(undefined);
  const [guest, setGuest] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState("");

  async function load() {
    const sb = createBrowserSupabase();
    const { data: s } = await sb.auth.getSession();
    if (!s.session) { setGuest(true); setD(null); return; }
    const r = await sb.rpc("my_auction_offer", { p_listing: id });
    if (r.error) { setErr(r.error.message); setD(null); return; }
    setD((r.data as Offer) ?? null);
  }
  useEffect(() => { load(); /* eslint-disable-next-line */ }, [id]);

  async function act(fn: "accept_auction_offer" | "decline_auction_offer") {
    setBusy(true); setErr("");
    const r = await createBrowserSupabase().rpc(fn, { p_listing: id });
    setBusy(false);
    if (r.error) { setErr(r.error.message); return; }
    setDone(fn === "accept_auction_offer"
      ? "İlanın açık artırmaya dönüştürüldü ve yönetici onayına gönderildi. Onaylanınca yayına girer."
      : "Teklif reddedildi. İlanın ücretsiz olarak yayında kalır.");
    load();
  }

  if (d === undefined) return <p>Yükleniyor…</p>;
  if (guest) return <div className="offer"><p className="alert alert-info">Bu teklifi görmek için giriş yapmalısın.</p><Link className="btn btn-p" href={`/giris?next=${encodeURIComponent(`/ilan/${id}/acik-artirmaya-cik`)}`}>Giriş yap</Link></div>;
  if (!d) return <div className="offer">{err ? <p className="alert alert-err">{err}</p> : <p className="alert alert-info">Bu ilan için sana ait bir teklif bulunamadı.</p>}<Link href="/hesabim/ilanlarim">İlanlarıma git</Link></div>;

  const f = d.fees;
  const note = d.reason ? REASON[d.reason] ?? "Bu teklif şu an kabul edilemez." : "";
  return (
    <div className="offer">
      <h1>İlanın açık artırmaya çıkmak için oy topladı</h1>
      <p><b>{d.listing.title || "İlanın"}</b>{d.listing.public_code && <span> · {d.listing.public_code}</span>} <b>{d.offer.votes}</b> oy aldı. Dilersen ilanını açık artırmaya çıkarabilirsin; karar senindir.</p>
      <dl>
        <dt>İlan fiyatı (açılış fiyatı)</dt><dd>{d.listing.price ? formatPrice(d.listing.price) : "-"}</dd>
        <dt>Açık artırma ilan ücreti</dt><dd>{f.use_package_right ? "Paket hakkından düşer (ücret yok)" : formatPrice(f.listing_fee)}</dd>
        <dt>Kazanan alıcıdan modül ücreti</dt><dd>{formatPrice(f.module_fee)}</dd>
        <dt>Teklifin son günü</dt><dd>{new Date(d.offer.expires_at).toLocaleString("tr-TR")}</dd>
      </dl>
      <p className="mute"><small>Açık artırmaya çıkarırsan ilanın yeniden yönetici onayına gider; onaylanınca slot atanır. Ücretsiz ilan hakkın kullanılmış sayılmaya devam eder. Yönetici reddederse ilanın ücretsiz olarak geri döner ve ücret iade edilir.</small></p>
      {done && <p className="alert alert-info">{done}</p>}
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {!done && note && <p className="alert alert-info">{note}</p>}
      {!done && d.can_accept && (
        <div className="row">
          <button className="btn btn-l" disabled={busy} onClick={() => act("accept_auction_offer")}>Açık artırmaya çıkar</button>
          <button className="btn btn-o" disabled={busy} onClick={() => act("decline_auction_offer")}>Şimdilik istemiyorum</button>
        </div>
      )}
      <p><Link href="/hesabim/ilanlarim">İlanlarıma git</Link></p>
    </div>
  );
}
