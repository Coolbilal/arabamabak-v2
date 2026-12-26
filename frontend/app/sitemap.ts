import type { MetadataRoute } from "next";
import { createAnonClient } from "@/lib/supabase/anon";
import { getSeo, siteBase } from "@/lib/seo";

export const revalidate = 3600;

type Row = { id: string; kind: "free" | "auction"; published_at?: string | null };

// Sitemap: sabit sayfalar + içeriği olan bilgi sayfaları (alt bilgi menüsünden) + yayındaki ilanlar (en yeni 2000).
// İndeksleme kapalıyken boş döner.
export default async function sitemap(): Promise<MetadataRoute.Sitemap> {
  const seo = await getSeo();
  if (!seo.indexEnabled) return [];
  const base = siteBase(seo);
  const sb = createAnonClient();
  const out: MetadataRoute.Sitemap = [
    { url: `${base}/`, changeFrequency: "hourly", priority: 1 },
    { url: `${base}/ilanlar`, changeFrequency: "hourly", priority: 0.9 },
    { url: `${base}/kategoriler`, changeFrequency: "daily", priority: 0.6 },
    { url: `${base}/ekspertiz`, changeFrequency: "weekly", priority: 0.6 },
  ];
  try {
    const { data } = await sb.rpc("get_footer");
    const seen = new Set<string>();
    for (const g of Array.isArray(data) ? data : []) {
      for (const l of (g as { links?: { kind: string; href: string }[] }).links ?? []) {
        if ((l.kind === "page" || l.kind === "legal") && l.href?.startsWith("/") && !seen.has(l.href)) {
          seen.add(l.href);
          out.push({ url: `${base}${l.href}`, changeFrequency: "monthly", priority: 0.4 });
        }
      }
    }
  } catch { /* alt bilgi okunamazsa sabit sayfalarla devam */ }
  try {
    for (let offset = 0; offset < 2000; offset += 100) {
      const { data, error } = await sb.rpc("list_public_listings", { p_sort: "newest", p_limit: 100, p_offset: offset });
      if (error || !Array.isArray(data) || data.length === 0) break;
      for (const r of data as Row[]) {
        out.push({
          url: `${base}${r.kind === "auction" ? "/acik-artirma" : "/ilan"}/${r.id}`,
          ...(r.published_at ? { lastModified: new Date(r.published_at) } : {}),
          changeFrequency: "daily", priority: 0.7,
        });
      }
      if (data.length < 100) break;
    }
  } catch { /* ilanlar okunamazsa sabit sayfalarla devam */ }
  return out;
}
