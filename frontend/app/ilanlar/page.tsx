import type { Metadata } from "next";
import Link from "next/link";
import PageShell from "@/components/PageShell";
import { AdView } from "@/components/AdBanner";
import { getAd } from "@/lib/ads";
import ViewSection from "@/components/ViewSection";
import Thumb from "@/components/Thumb";
import { getFilterOptions, LIST_PER_PAGE, searchListings, type ListFilters } from "@/lib/api/public";
import type { ListingRow } from "@/lib/api/types";
import { getSeo, pageMeta } from "@/lib/seo";
import { carName, formatPrice, yearKm } from "@/lib/format";
import { Fragment, Suspense } from "react";
import SaveSearch from "@/components/SaveSearch";
import Filters, { type FilterValues } from "./Filters";

export async function generateMetadata(): Promise<Metadata> {
  const seo = await getSeo();
  // Süzgeçli adresler aynı sayfanın kopyası sayılır: kanonik adres süzgeçsiz /ilanlar
  return pageMeta(seo, seo.listings.title, seo.listings.description, "/ilanlar");
}

type SP = Promise<Record<string, string | string[] | undefined>>;
const one = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v) ?? "";
const int = (v: string) => {
  const n = Number(v.replace(/[.\s]/g, ""));
  return v && Number.isFinite(n) && n >= 0 ? Math.floor(n) : undefined;
};
const dash = "-";

const KIND = { ucretsiz: "free", "acik-artirma": "auction" } as const;
const SORT = { yeni: "newest", ucuz: "price_asc", pahali: "price_desc" } as const;

const href = (r: ListingRow) => (r.kind === "auction" ? `/acik-artirma/${r.id}` : `/ilan/${r.id}`);
const code = (r: ListingRow) => r.public_code ?? `#${r.listing_no}`;

function CarCell({ r }: { r: ListingRow }) {
  return (
    <div className="inf">
      <strong>{carName(r.title, r.brand, r.model)}</strong>
      <span className="code">
        {r.kind === "auction" && <span className="tag tag-au">AÇIK ARTIRMA</span>}
        {r.is_premium && <span className="tag tag-pr">PREMİUM</span>}
        {code(r)}
      </span>
    </div>
  );
}

export default async function Page({ searchParams }: { searchParams: SP }) {
  const sp = await searchParams;
  const values: FilterValues = {
    tur: one(sp.tur), sinif: one(sp.sinif), il: one(sp.il), marka: one(sp.marka), model: one(sp.model),
    yil_min: one(sp.yil_min), yil_max: one(sp.yil_max), km_max: one(sp.km_max),
    fiyat_min: one(sp.fiyat_min), fiyat_max: one(sp.fiyat_max), sirala: one(sp.sirala) || "yeni",
  };
  const page = Math.max(int(one(sp.sayfa)) ?? 1, 1);
  const f: ListFilters = {
    kind: KIND[values.tur as keyof typeof KIND],
    vehicleType: values.sinif || undefined,
    cityId: int(values.il), brandId: int(values.marka), modelId: int(values.model),
    yearMin: int(values.yil_min), yearMax: int(values.yil_max), kmMax: int(values.km_max),
    priceMin: int(values.fiyat_min), priceMax: int(values.fiyat_max),
    sort: SORT[values.sirala as keyof typeof SORT] ?? "newest",
  };

  const [opts, { rows, hasNext }, inlineAd] = await Promise.all([
    getFilterOptions(f.vehicleType, f.brandId),
    searchListings(f, page),
    getAd("list_inline"),
  ]);
  // Liste içi reklam: 6. satırdan sonra (altı satırdan azsa gösterilmez)
  const AD_AFTER = 6;
  const adNode = inlineAd && rows.length > AD_AFTER ? <div className="adwrap adwrap-list_inline"><AdView ad={inlineAd} /></div> : null;

  // Sayfa bağlantıları süzmeyi korur
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(values)) if (v && !(k === "sirala" && v === "yeni")) q.set(k, v);
  const pageHref = (n: number) => {
    const p = new URLSearchParams(q);
    if (n > 1) p.set("sayfa", String(n));
    const s = p.toString();
    return s ? `/ilanlar?${s}` : "/ilanlar";
  };

  const table = (
    <table className="t">
      <thead><tr><th>Araç</th><th>Yıl · Km</th><th>Şehir</th><th>Fiyat</th><th>İlan no</th><th /></tr></thead>
      <tbody>
        {rows.map((r, i) => (
          <Fragment key={r.id}>
          <tr>
            <th scope="row">
              {carName(r.title, r.brand, r.model)}
              {r.kind === "auction" && <span className="tag tag-au">AÇIK ARTIRMA</span>}
              {r.is_premium && <span className="tag tag-pr">PREMİUM</span>}
            </th>
            <td>{yearKm(r.model_year, r.km)}</td>
            <td>{r.city ?? dash}</td>
            <td><span className="num" style={{ fontWeight: 700 }}>{formatPrice(r.price)}</span></td>
            <td><span className="num" style={{ fontSize: 12, color: "#5B5F66" }}>{code(r)}</span></td>
            <td><Link href={href(r)} className="btn btn-o">İncele</Link></td>
          </tr>
          {adNode && i === AD_AFTER - 1 && <tr className="ad-row"><td colSpan={6}>{adNode}</td></tr>}
          </Fragment>
        ))}
      </tbody>
    </table>
  );
  const list = rows.map((r, i) => (
    <Fragment key={r.id}>
    <Link href={href(r)} className="rw rw-free">
      <div className="rh"><Thumb path={r.cover_photo} /><CarCell r={r} /></div>
      <div className="cl"><span className="lb">YIL · KM</span><span>{yearKm(r.model_year, r.km)}</span></div>
      <div className="cl"><span className="lb">ŞEHİR</span><span>{r.city ?? dash}</span></div>
      <div className="cl"><span className="lb">{r.kind === "auction" ? "AÇILIŞ FİYATI" : "FİYAT"}</span><span className="num" style={{ fontWeight: 700 }}>{formatPrice(r.price)}</span></div>
      <span className="btn btn-o">İncele</span>
    </Link>
    {adNode && i === AD_AFTER - 1 && adNode}
    </Fragment>
  ));

  return (
    <PageShell full topAd>
      <h1>İlanlar</h1>
      <Filters values={values} cities={opts.cities} types={opts.types} brands={opts.brands} models={opts.models} />
      <Suspense fallback={null}><SaveSearch /></Suspense>
      <ViewSection title={page > 1 ? `Sayfa ${page}` : "Sonuçlar"} table={table} list={list} empty={rows.length === 0} />
      {rows.length === 0 && page === 1 && <p className="muted">Bu süzmeye uyan ilan bulunamadı. Süzmeyi gevşetip tekrar dene.</p>}
      {(page > 1 || hasNext) && (
        <nav className="pager" aria-label="Sayfalar">
          {page > 1 ? <Link href={pageHref(page - 1)} className="btn btn-o" rel="prev">‹ Önceki</Link> : <span />}
          <span className="muted">Sayfa {page} · sayfa başına {LIST_PER_PAGE} ilan</span>
          {hasNext ? <Link href={pageHref(page + 1)} className="btn btn-o" rel="next">Sonraki ›</Link> : <span />}
        </nav>
      )}
    </PageShell>
  );
}
