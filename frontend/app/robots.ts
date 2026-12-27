import type { MetadataRoute } from "next";
import { getSeo, siteBase } from "@/lib/seo";

export const revalidate = 300;

// İndeksleme kapalıyken (başlangıç durumu) tüm arama motorlarına "girme" denir.
export default async function robots(): Promise<MetadataRoute.Robots> {
  const seo = await getSeo();
  if (!seo.indexEnabled) return { rules: [{ userAgent: "*", disallow: "/" }] };
  const base = siteBase(seo);
  return {
    rules: [{
      userAgent: "*",
      allow: "/",
      disallow: ["/hesabim", "/cuzdan", "/giris", "/uye-ol", "/sifremi-unuttum", "/sifre-yenile", "/ilan-ver", "/kurumsal-basvuru", "/guvence", "/auth", "/api", "/r", "/ara"],
    }],
    sitemap: `${base}/sitemap.xml`,
    host: base,
  };
}
