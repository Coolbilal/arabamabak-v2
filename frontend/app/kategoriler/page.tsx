import type { Metadata } from "next";
import Link from "next/link";
import PageShell from "@/components/PageShell";
import { getFilterOptions } from "@/lib/api/public";
import { getSeo, pageMeta } from "@/lib/seo";

export async function generateMetadata(): Promise<Metadata> {
  const seo = await getSeo();
  return pageMeta(seo, seo.categories.title, seo.categories.description, "/kategoriler");
}
export const revalidate = 300;

// Kategoriler: araç sınıfları ve her sınıftaki markalar. Yalnızca admin'in açtığı sınıflar görünür.
export default async function Page() {
  const base = await getFilterOptions();
  const types = base.types.filter((t) => t.allow_auction || t.allow_free);
  const perType = await Promise.all(types.map(async (t) => ({ t, brands: (await getFilterOptions(t.code)).brands })));
  return (
    <PageShell full topAd>
      <h1>Kategoriler</h1>
      <div className="kat-grid">
        {perType.map(({ t, brands }) => (
          <section key={t.code} className="kat-card">
            <h2><Link href={`/ilanlar?sinif=${encodeURIComponent(t.code)}`} className="plain">{t.label}</Link></h2>
            <Link href={`/ilanlar?sinif=${encodeURIComponent(t.code)}`} className="lnk">Tüm {t.label.toLowerCase()} ilanları →</Link>
            <ul className="kat-brands">
              {brands.slice(0, 40).map((b) => (
                <li key={b.id}><Link href={`/ilanlar?sinif=${encodeURIComponent(t.code)}&marka=${b.id}`}>{b.name}</Link></li>
              ))}
            </ul>
          </section>
        ))}
      </div>
    </PageShell>
  );
}
