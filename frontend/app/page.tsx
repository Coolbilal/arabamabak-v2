import Link from "next/link";
import { getAuctions, getFreeListings, getPremium, getTheme } from "@/lib/api/public";
import type { AuctionRow, ListingRow } from "@/lib/api/types";
import { carName, formatPrice, startLabel, yearKm } from "@/lib/format";
import SiteHeader from "@/components/SiteHeader";
import SiteFooter from "@/components/SiteFooter";
import AdSlot from "@/components/AdBanner";
import ViewSection from "@/components/ViewSection";
import Thumb from "@/components/Thumb";
import Countdown from "@/components/Countdown";
import LiveBid from "@/components/LiveBid";
import AutoRefresh from "@/components/AutoRefresh";
import ServerClock from "@/components/ServerClock";
import { photoUrl } from "@/lib/format";

// Herkese açık sayfa: 1 saniyede bir yeniden üretilir; tarayıcı da 1 saniyede bir veriyi tazeler.
export const revalidate = 1;

const dash = "-";
const price = (n?: number) => (n == null ? dash : formatPrice(n));

function CarCell({ title, brand, model, code }: { title: string; brand: string | null; model: string | null; code?: string }) {
  return (
    <div className="inf">
      <strong>{carName(title, brand, model)}</strong>
      {code && <span className="code">{code}</span>}
    </div>
  );
}

function LiveSection({ rows }: { rows: AuctionRow[] }) {
  const href = (r: AuctionRow) => `/acik-artirma/${r.listing_id}`;
  const table = (
    <table className="t">
      <thead><tr><th>Araç</th><th>Yıl · Km</th><th>Şehir</th><th>Açılış</th><th>Güncel teklif</th><th>Kalan süre</th><th><span className="sr-only" style={{ position: "absolute", left: -9999 }}>İşlem</span></th></tr></thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.auction_id}>
            <th scope="row">{carName(r.title, r.brand, r.model)}</th>
            <td>{yearKm(r.model_year, r.km)}</td>
            <td>{r.city ?? dash}</td>
            <td><span className="num">{price(r.opening_price)}</span></td>
            <td><LiveBid price={r.current_price} /></td>
            <td><Countdown endsAt={r.ends_at} /></td>
            <td><Link href={href(r)} className="btn btn-l">Masaya otur</Link></td>
          </tr>
        ))}
      </tbody>
    </table>
  );
  const list = rows.map((r) => (
    <Link key={r.auction_id} href={href(r)} className="rw rw-live">
      <div className="rh"><Thumb path={r.cover_photo} /><CarCell title={r.title} brand={r.brand} model={r.model} code={r.public_code} /></div>
      <div className="cl"><span className="lb">YIL · KM</span><span>{yearKm(r.model_year, r.km)}</span></div>
      <div className="cl"><span className="lb">ŞEHİR</span><span>{r.city ?? dash}</span></div>
      <div className="cl"><span className="lb">AÇILIŞ</span><span className="num">{price(r.opening_price)}</span></div>
      <div className="cl"><span className="lb">GÜNCEL TEKLİF</span><LiveBid price={r.current_price} /></div>
      <div className="cl"><span className="lb">KALAN SÜRE</span><Countdown endsAt={r.ends_at} /></div>
      <span className="btn btn-l">Masaya otur</span>
    </Link>
  ));
  return <ViewSection title="Açık artırması devam eden araçlar" dot table={table} list={list} empty={rows.length === 0} />;
}

function UpcomingSection({ rows, now }: { rows: AuctionRow[]; now: Date }) {
  const href = (r: AuctionRow) => `/acik-artirma/${r.listing_id}`;
  const chip = (r: AuctionRow) => {
    const s = startLabel(r.starts_at, now);
    return <span className="st"><span className="std">{s.label}</span><span className="stt">{s.time}</span></span>;
  };
  const table = (
    <table className="t">
      <thead><tr><th>Araç</th><th>Yıl · Km</th><th>Şehir</th><th>Açılış fiyatı</th><th>Başlangıç</th><th /></tr></thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.auction_id}>
            <th scope="row">{carName(r.title, r.brand, r.model)}</th>
            <td>{yearKm(r.model_year, r.km)}</td>
            <td>{r.city ?? dash}</td>
            <td><span className="num" style={{ fontWeight: 700 }}>{price(r.opening_price ?? r.current_price)}</span></td>
            <td>{chip(r)}</td>
            <td><Link href={href(r)} className="btn btn-o">İncele</Link></td>
          </tr>
        ))}
      </tbody>
    </table>
  );
  const list = rows.map((r) => (
    <Link key={r.auction_id} href={href(r)} className="rw rw-up">
      <div className="rh"><Thumb path={r.cover_photo} /><CarCell title={r.title} brand={r.brand} model={r.model} code={r.public_code} /></div>
      <div className="cl"><span className="lb">YIL · KM</span><span>{yearKm(r.model_year, r.km)}</span></div>
      <div className="cl"><span className="lb">ŞEHİR</span><span>{r.city ?? dash}</span></div>
      <div className="cl"><span className="lb">AÇILIŞ FİYATI</span><span className="num" style={{ fontWeight: 700 }}>{price(r.opening_price ?? r.current_price)}</span></div>
      <div className="cl"><span className="lb">BAŞLANGIÇ</span>{chip(r)}</div>
      <span className="btn btn-o">İncele</span>
    </Link>
  ));
  return <ViewSection title="Açık artırmaya çıkacak araçlar" table={table} list={list} empty={rows.length === 0} />;
}

function FreeSection({ rows }: { rows: ListingRow[] }) {
  const href = (r: ListingRow) => `/ilan/${r.id}`;
  const code = (r: ListingRow) => r.public_code ?? `#${r.listing_no}`;
  const table = (
    <table className="t">
      <thead><tr><th>Araç</th><th>Yıl · Km</th><th>Şehir</th><th>Fiyat</th><th>İlan no</th><th /></tr></thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.id}>
            <th scope="row">{carName(r.title, r.brand, r.model)}</th>
            <td>{yearKm(r.model_year, r.km)}</td>
            <td>{r.city ?? dash}</td>
            <td><span className="num" style={{ fontWeight: 700 }}>{formatPrice(r.price)}</span></td>
            <td><span className="num" style={{ fontSize: 12, color: "#5B5F66" }}>{code(r)}</span></td>
            <td><Link href={href(r)} className="btn btn-o">İncele</Link></td>
          </tr>
        ))}
      </tbody>
    </table>
  );
  const list = rows.map((r) => (
    <Link key={r.id} href={href(r)} className="rw rw-free">
      <div className="rh"><Thumb path={r.cover_photo} /><CarCell title={r.title} brand={r.brand} model={r.model} code={code(r)} /></div>
      <div className="cl"><span className="lb">YIL · KM</span><span>{yearKm(r.model_year, r.km)}</span></div>
      <div className="cl"><span className="lb">ŞEHİR</span><span>{r.city ?? dash}</span></div>
      <div className="cl"><span className="lb">FİYAT</span><span className="num" style={{ fontWeight: 700 }}>{formatPrice(r.price)}</span></div>
      <span className="btn btn-o">İncele</span>
    </Link>
  ));
  return <ViewSection title="Ücretsiz ilanlar" table={table} list={list} empty={rows.length === 0} />;
}

function Premium({ rows }: { rows: ListingRow[] }) {
  if (rows.length === 0) return null;
  return (
    <section className="hero">
      <div className="wrap">
        <div className="hero-h">
          <h2>Premium Vitrin</h2>
          <span className="muted" style={{ fontSize: 13 }}>İlanlar birkaç saniyede bir değişir</span>
        </div>
        <div className="hero-grid">
          {rows.map((r) => {
            const src = photoUrl(r.cover_photo);
            return (
              <Link key={r.id} href={`/ilan/${r.id}`} className="pc">
                <div className="pc-img">
                  <span className="pc-badge">PREMİUM</span>
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  {src && <img src={src} alt="" loading="lazy" />}
                </div>
                <div className="pc-body">
                  <strong>{carName(r.title, r.brand, r.model)}</strong>
                  <span className="muted">{yearKm(r.model_year, r.km)} · {r.city ?? dash}</span>
                  <span className="pc-price num">{formatPrice(r.price)}</span>
                </div>
              </Link>
            );
          })}
        </div>
      </div>
    </section>
  );
}

export default async function HomePage() {
  const [theme, { live, upcoming }, premium, free] = await Promise.all([
    getTheme(), getAuctions(), getPremium(4), getFreeListings(12),
  ]);
  const now = new Date();
  return (
    <>
      <ServerClock />
      <AutoRefresh seconds={1} />
      <SiteHeader theme={theme} topAd />
      <Premium rows={premium} />
      <main className="wrap">
        <AdSlot code="home_mid" />
        <LiveSection rows={live} />
        <UpcomingSection rows={upcoming} now={now} />
        <FreeSection rows={free} />
      </main>
      <SiteFooter />
    </>
  );
}
