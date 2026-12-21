import { cache } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { getOptionLabels } from "@/lib/api/public";
import type { AuctionInfo, ListingDetailData } from "@/lib/api/types";
import { formatKm, formatPrice, startLabel } from "@/lib/format";
import { emptyParts, PART_IDS, type PartId, type PartStatus } from "@/lib/paint/schema";
import ListingPreview, { type PreviewData } from "./ListingPreview";
import Countdown from "./Countdown";
import LiveBid from "./LiveBid";
import AutoRefresh from "./AutoRefresh";
import BidPanel from "./BidPanel";
import ViewerCount from "./ViewerCount";
import AuctionResult from "./AuctionResult";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Aynı istekte başlık (metadata) ve sayfa aynı veriyi paylaşır; sunucuya tek istek gider.
export const fetchListing = cache(async (id: string): Promise<ListingDetailData | null> => {
  if (!UUID.test(id)) return null;
  try {
    const sb = await createServerSupabase();
    const { data, error } = await sb.rpc("get_listing", { p_id: id });
    return error || !data ? null : (data as ListingDetailData);
  } catch {
    return null;
  }
});

const fetchAuction = cache(async (id: string): Promise<AuctionInfo | null> => {
  try {
    const sb = await createServerSupabase();
    const { data, error } = await sb.rpc("get_auction", { p_listing: id });
    return error || !data ? null : (data as AuctionInfo);
  } catch {
    return null;
  }
});

const NOT_PUBLIC: Record<string, string> = {
  draft: "Bu ilan taslak durumunda.",
  pending_approval: "Bu ilan yönetici onayını bekliyor.",
  passive: "Bu ilan şu an yayında değil.",
  sold: "Bu araç satıldı.",
  removed: "Bu ilan kaldırıldı.",
  rejected: "Bu ilan onaylanmadı.",
};

function groupFeatures(list: ListingDetailData["features"]) {
  const out: { group: string; items: string[] }[] = [];
  for (const f of list) {
    const g = out.find((x) => x.group === f.group);
    if (g) g.items.push(f.name); else out.push({ group: f.group, items: [f.name] });
  }
  return out;
}

function AuctionBox({ a }: { a: AuctionInfo }) {
  const bidding = a.status === "live" || a.status === "scheduled";
  const last = a.last_bids[0];
  const now = new Date(a.server_now);
  const live = a.status === "live";
  const scheduled = a.status === "scheduled";
  const start = startLabel(a.starts_at, now);
  return (
    <section className="ab" aria-label="Açık artırma bilgisi">
      {(live || scheduled) && <AutoRefresh seconds={2} />}
      <div className="ab-main">
        {live && (
          <>
            <div><small>Güncel teklif</small><LiveBid price={a.current_price} /></div>
            <div><small>Kalan süre</small><Countdown endsAt={a.ends_at} /></div>
            {last && (
              <div className="ab-last"><small>Son teklif</small>
                <strong>{last.bidder ? `${last.bidder.first_name}${last.bidder.from_city ? `, ${last.bidder.from_city}` : ""}` : "Üye"}</strong>
              </div>
            )}
          </>
        )}
        {scheduled && (
          <>
            <div><small>Açılış fiyatı</small><strong className="num">{formatPrice(a.opening_price)}</strong></div>
            <div><small>Başlangıç</small><span className="st"><span className="std">{start.label}</span><span className="stt">{start.time}</span></span></div>
          </>
        )}
        {!live && !scheduled && (
          <>
            <div><small>{a.bid_count > 0 ? "Son teklif" : "Açılış fiyatı"}</small><strong className="num">{formatPrice(a.bid_count > 0 ? a.current_price : a.opening_price)}</strong></div>
            <div><small>Durum</small><strong>Açık artırma sona erdi</strong></div>
          </>
        )}
      </div>
      {!bidding && <AuctionResult auctionId={a.id} />}
      {bidding && (
        <BidPanel
          auctionId={a.id}
          nextMin={a.next_min_bid}
          increment={a.min_increment}
          blockAmount={a.block_amount ?? 0}
          moduleFee={a.module_fee ?? 0}
          startsAt={a.starts_at}
          endsAt={a.ends_at}
        />
      )}
      <dl className="ab-facts">
        <div><dt>Teklif sayısı</dt><dd className="num">{a.bid_count}</dd></div>
        <div><dt>Masadaki kişi</dt><dd className="num">{a.seat_count}</dd></div>
        <div><dt>Artış tutarı</dt><dd className="num">{formatPrice(a.min_increment)}</dd></div>
        {(live || scheduled) && <div><dt>Bir sonraki en düşük teklif</dt><dd className="num">{formatPrice(a.next_min_bid)}</dd></div>}
      </dl>
      {a.last_bids.length > 0 && (
        <div className="ab-bids">
          <h2>Son teklifler</h2>
          <ul>
            {a.last_bids.map((b) => (
              <li key={b.id}>
                <span>{b.bidder ? `${b.bidder.first_name}${b.bidder.from_city ? `, ${b.bidder.from_city}` : ""}` : "Üye"}</span>
                <strong className="num">{formatPrice(b.amount)}</strong>
              </li>
            ))}
          </ul>
        </div>
      )}
    </section>
  );
}

// İlan ayrıntı sayfasının içeriği (ücretsiz ilan ve açık artırma ilanı için ortak)
export default async function ListingDetail({ id }: { id: string }) {
  const l = await fetchListing(id);
  if (!l) notFound();
  const v = l.vehicle;
  const [labels, auction] = await Promise.all([
    getOptionLabels(v.vehicle_type),
    l.kind === "auction" ? fetchAuction(l.id) : Promise.resolve(null),
  ]);
  const lab = (group: string, code: string | null) => (code ? labels[group]?.[code] ?? code : null);

  const paint = emptyParts();
  for (const p of PART_IDS) {
    const s = l.paint_parts?.[p];
    if (s) paint[p as PartId] = s as PartStatus;
  }
  const tramer =
    v.tramer_status === "yes" ? (v.tramer_amount ? `Var, ${formatPrice(Number(v.tramer_amount))}` : "Var")
      : v.tramer_status === "none" ? "Yok"
      : v.tramer_status === "unknown" ? "Bilinmiyor" : null;

  const data: PreviewData = {
    kind: l.kind,
    title: l.title,
    price: l.price,
    city: l.city,
    district: l.district,
    photos: l.photos,
    facts: [
      { label: "Marka", value: v.brand },
      { label: "Model", value: v.model },
      { label: "Alt model / paket", value: v.sub_model_name },
      { label: "Model yılı", value: v.model_year ? String(v.model_year) : null },
      { label: "Kilometre", value: v.km != null ? formatKm(v.km) : null },
      { label: "Yakıt", value: lab("fuel", v.fuel) },
      { label: "Vites", value: lab("gear", v.gear) },
      { label: "Kasa tipi", value: lab("body", v.body) },
      { label: "Renk", value: lab("color", v.color) },
      { label: "Motor", value: lab("engine", v.engine) },
      { label: "Çekiş", value: lab("drive", v.drive) },
    ],
    paint,
    paintSet: true,
    tramer,
    description: l.description ?? "",
    features: groupFeatures(l.features ?? []),
    flags: [v.first_owner && "İlk sahibi", v.warranty && "Garantisi devam ediyor", v.swap_ok && "Takas olur"].filter(Boolean) as string[],
  };

  return (
    <div className="dt">
      <nav className="crumbs" aria-label="Yol">
        <Link href="/">Anasayfa</Link> <span aria-hidden="true">›</span> <Link href="/ilanlar">İlanlar</Link>
        {l.public_code && <span className="code"> · {l.public_code}</span>}
        <ViewerCount id={l.id} />
      </nav>
      {l.status !== "live" && (
        <p className="alert alert-info">{NOT_PUBLIC[l.status] ?? "Bu ilan herkese açık değil."} Yalnızca sen ve yöneticiler görebilirsin.</p>
      )}
      {auction && <AuctionBox a={auction} />}
      <ListingPreview data={data} publicView />
    </div>
  );
}
