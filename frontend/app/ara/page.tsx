import type { Metadata } from "next";
import Link from "next/link";
import { Fragment } from "react";
import PageShell from "@/components/PageShell";
import ViewSection from "@/components/ViewSection";
import Thumb from "@/components/Thumb";
import { LIST_PER_PAGE, searchByText } from "@/lib/api/public";
import type { ListingRow } from "@/lib/api/types";
import { carName, formatPrice, yearKm } from "@/lib/format";

// Arama sonuçları arama motorlarına açılmaz (sonsuz adres çoğalır)
export const metadata: Metadata = { title: "Arama", robots: { index: false, follow: true } };

type SP = Promise<Record<string, string | string[] | undefined>>;
const one = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v) ?? "";
const dash = "-";
const href = (r: ListingRow) => (r.kind === "auction" ? `/acik-artirma/${r.id}` : `/ilan/${r.id}`);
const code = (r: ListingRow) => r.public_code ?? `#${r.listing_no}`;

export default async function Page({ searchParams }: { searchParams: SP }) {
  const sp = await searchParams;
  const q = one(sp.q).trim().slice(0, 100);
  const pn = Number(one(sp.sayfa));
  const page = Number.isFinite(pn) && pn >= 1 ? Math.floor(pn) : 1;
  const tooShort = q.length < 2;
  const { rows, hasNext } = tooShort ? { rows: [] as ListingRow[], hasNext: false } : await searchByText(q, page);

  const pageHref = (n: number) => {
    const p = new URLSearchParams({ q });
    if (n > 1) p.set("sayfa", String(n));
    return `/ara?${p.toString()}`;
  };

  const table = (
    <table className="t">
      <thead><tr><th>Araç</th><th>Yıl · Km</th><th>Şehir</th><th>Fiyat</th><th>İlan no</th><th /></tr></thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.id}>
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
        ))}
      </tbody>
    </table>
  );
  const list = rows.map((r) => (
    <Fragment key={r.id}>
      <Link href={href(r)} className="rw rw-free">
        <div className="rh">
          <Thumb path={r.cover_photo} />
          <div className="inf">
            <strong>{carName(r.title, r.brand, r.model)}</strong>
            <span className="code">
              {r.kind === "auction" && <span className="tag tag-au">AÇIK ARTIRMA</span>}
              {r.is_premium && <span className="tag tag-pr">PREMİUM</span>}
              {code(r)}
            </span>
          </div>
        </div>
        <div className="cl"><span className="lb">YIL · KM</span><span>{yearKm(r.model_year, r.km)}</span></div>
        <div className="cl"><span className="lb">ŞEHİR</span><span>{r.city ?? dash}</span></div>
        <div className="cl"><span className="lb">{r.kind === "auction" ? "AÇILIŞ FİYATI" : "FİYAT"}</span><span className="num" style={{ fontWeight: 700 }}>{formatPrice(r.price)}</span></div>
        <span className="btn btn-o">İncele</span>
      </Link>
    </Fragment>
  ));

  return (
    <PageShell full topAd>
      <h1>Arama{q && !tooShort ? `: “${q}”` : ""}</h1>
      <form action="/ara" role="search" style={{ display: "flex", gap: 8, margin: "12px 0 18px", maxWidth: 560 }}>
        <input name="q" defaultValue={q} placeholder="Marka, model, il ya da ilan numarası" aria-label="Araç ara"
          style={{ flex: 1, padding: "10px 12px", border: "1px solid #C9CDD4", borderRadius: 8, font: "inherit" }} />
        <button type="submit" className="btn btn-n">Ara</button>
      </form>
      {tooShort ? (
        <p className="muted">{q ? "En az 2 harf yazmalısın." : "Aramak için marka, model, il ya da ilan numarası yaz."}</p>
      ) : (
        <>
          <ViewSection title={page > 1 ? `Sayfa ${page}` : "Sonuçlar"} table={table} list={list} empty={rows.length === 0} />
          {rows.length === 0 && (
            <p className="muted">
              “{q}” için ilan bulunamadı. Yazımı değiştirmeyi dene ya da <Link href="/ilanlar">tüm ilanlara</Link> göz at.
            </p>
          )}
          {(page > 1 || hasNext) && (
            <nav className="pager" aria-label="Sayfalar">
              {page > 1 ? <Link href={pageHref(page - 1)} className="btn btn-o" rel="prev">‹ Önceki</Link> : <span />}
              <span className="muted">Sayfa {page} · sayfa başına {LIST_PER_PAGE} ilan</span>
              {hasNext ? <Link href={pageHref(page + 1)} className="btn btn-o" rel="next">Sonraki ›</Link> : <span />}
            </nav>
          )}
        </>
      )}
    </PageShell>
  );
}
