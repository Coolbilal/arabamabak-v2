import { cache } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { getOptionLabels } from "@/lib/api/public";
import { fillTemplate, getSeo, withTemplate } from "@/lib/seo";
import type { AuctionInfo, ListingDetailData } from "@/lib/api/types";
import { formatKm, formatPrice, photoUrl, startLabel } from "@/lib/format";
import { emptyParts, PART_IDS, type PartId, type PartStatus } from "@/lib/paint/schema";
import ListingPreview, { type PreviewData } from "./ListingPreview";
import AutoRefresh from "./AutoRefresh";
import AuctionTop from "./AuctionTop";
import BidPanel from "./BidPanel";
import ViewerCount from "./ViewerCount";
import FavoriteButton from "./FavoriteButton";
import VoteButton from "./VoteButton";
import ShareBar from "./ShareBar";
import ListingContact from "./ListingContact";
import ListingSafety from "./ListingSafety";
import AdSlot from "./AdBanner";
import BidHistory from "./BidHistory";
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
  const start = startLabel(a.starts_at, now);
  const who = (b: { bidder: { first_name: string; from_city?: string | null } | null }) =>
    b.bidder ? `${b.bidder.first_name}${b.bidder.from_city ? `, ${b.bidder.from_city}` : ""}` : "Üye";
  return (
    <section className="ab" aria-label="Açık artırma bilgisi">
      {bidding && <AutoRefresh seconds={2} />}
      {bidding ? (
        <AuctionTop
          status={a.status} startsAt={a.starts_at} endsAt={a.ends_at}
          openingPrice={a.opening_price} currentPrice={a.current_price} bidCount={a.bid_count}
          startDay={start.label} startTime={start.time} lastBidder={last ? who(last) : null}
        />
      ) : (
        <div className="ab-top">
          <div className="abt-price"><small>{a.bid_count > 0 ? "Son teklif" : "Açılış fiyatı"}</small><strong className="num">{formatPrice(a.bid_count > 0 ? a.current_price : a.opening_price)}</strong></div>
          <div className="abt-time"><small>Durum</small><strong>Açık artırma sona erdi</strong></div>
          <div className="abt-last" />
        </div>
      )}
      <div className="ab-body">
        <div className="ab-act">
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
        </div>
        <aside className="ab-side">
          <dl className="ab-facts">
            <div><dt>Teklif sayısı</dt><dd><BidHistory auctionId={a.id} count={a.bid_count} /></dd></div>
            <div><dt>Masadaki kişi</dt><dd className="num">{a.seat_count}</dd></div>
            {bidding && <div><dt>En düşük sonraki teklif</dt><dd className="num">{formatPrice(a.next_min_bid)}</dd></div>}
          </dl>
          <div className="ab-bids">
            <h2>Son teklifler</h2>
            {a.last_bids.length === 0 ? <p className="ab-none">Henüz teklif yok. İlk teklifi sen ver.</p> : (
              <ul>
                {a.last_bids.map((b) => (
                  <li key={b.id}><span>{who(b)}</span><strong className="num">{formatPrice(b.amount)}</strong></li>
                ))}
              </ul>
            )}
          </div>
        </aside>
      </div>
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
    location: l.location ?? null,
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

  // Arama sonuçlarında araç + fiyat bilgisi için yapılandırılmış veri (yalnızca yayındaki ilan, indeksleme açıksa). Plaka yok.
  const seo = await getSeo();
  const ld = seo.indexEnabled && l.status === "live" && l.price
    ? {
        "@context": "https://schema.org", "@type": "Vehicle", name: l.title,
        ...(v.brand ? { brand: { "@type": "Brand", name: v.brand } } : {}),
        ...(v.model ? { model: v.model } : {}),
        ...(v.model_year ? { vehicleModelDate: String(v.model_year) } : {}),
        ...(v.km != null ? { mileageFromOdometer: { "@type": "QuantitativeValue", value: v.km, unitCode: "KMT" } } : {}),
        ...(photoUrl(l.photos?.[0] ?? null) ? { image: photoUrl(l.photos?.[0] ?? null) } : {}),
        offers: { "@type": "Offer", price: l.price, priceCurrency: "TRY", availability: "https://schema.org/InStock" },
      }
    : null;

  return (
    <div className="dt">
      {ld && <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(ld).replace(/</g, "\\u003c") }} />}
      <nav className="crumbs" aria-label="Yol">
        <Link href="/">Anasayfa</Link> <span aria-hidden="true">›</span> <Link href="/ilanlar">İlanlar</Link>
        {l.public_code && <span className="code"> · {l.public_code}</span>}
        <ViewerCount id={l.id} />
      </nav>
      {l.status !== "live" && (
        <p className="alert alert-info">{NOT_PUBLIC[l.status] ?? "Bu ilan herkese açık değil."} Yalnızca sen ve yöneticiler görebilirsin.</p>
      )}
      {auction && <AuctionBox a={auction} />}
      <ListingPreview
        data={data}
        publicView
        extra={<><ListingContact listingId={l.id} /><FavoriteButton listingId={l.id} />{l.kind === "free" && l.status === "live" && <VoteButton listingId={l.id} />}{l.status === "live" && <ShareBar title={l.title || "arabamabak.com ilanı"} />}{l.status === "live" && <ListingSafety listingId={l.id} />}{l.kind === "free" && l.status === "live" && <AdSlot code="detail_side" />}</>}
      />
      {l.status === "live" && <AdSlot code="detail_bottom" />}
    </div>
  );
}

// Paylaşım önizlemesi (Facebook, WhatsApp, X vb. bağlantıyı açarken gösterir). Plaka içermez.
export async function listingMetadata(id: string): Promise<import("next").Metadata> {
  const [l, seo] = await Promise.all([fetchListing(id), getSeo()]);
  if (!l) return { title: withTemplate(seo, "İlan"), robots: { index: false, follow: false } };
  // Başlık ve açıklama admin panelindeki şablondan gelir ({marka} {model} {yıl} {il} {başlık} {fiyat}); plaka kullanılmaz.
  const vars = { marka: l.vehicle.brand, model: l.vehicle.model, yıl: l.vehicle.model_year, il: l.city, başlık: l.title, fiyat: l.price ? formatPrice(l.price) : "" };
  const title = fillTemplate(seo.listingTitleTemplate, vars) || withTemplate(seo, l.title);
  const img = photoUrl(l.photos?.[0] ?? null) ?? (seo.ogImage || null);
  const desc = fillTemplate(seo.listingDescTemplate, vars) || `${l.kind === "auction" ? "Açık artırma ilanı" : "Satılık araç"} · arabamabak.com`;
  const path = `${l.kind === "auction" ? "/acik-artirma" : "/ilan"}/${l.id}`;
  const indexable = seo.indexEnabled && l.status === "live";
  return {
    title: { absolute: title },
    description: desc,
    alternates: { canonical: path },
    robots: indexable ? undefined : { index: false, follow: false },
    openGraph: { title, description: desc, type: "website", siteName: seo.siteName, locale: "tr_TR", ...(img ? { images: [{ url: img }] } : {}) },
    twitter: { card: img ? "summary_large_image" : "summary", title, description: desc, ...(img ? { images: [img] } : {}) },
  };
}
