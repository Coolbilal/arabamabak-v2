import { cache } from "react";
import type { Metadata } from "next";
import { createAnonClient } from "@/lib/supabase/anon";

// Arama motoru ayarları (admin panelinde "SEO ayarları"). Kaynak: core.settings `seo.*` (herkese açık).
// Ayar yoksa (0050 uygulanmamış) güvenli varsayılanlar kullanılır: indeksleme KAPALI.
export type Seo = {
  indexEnabled: boolean; siteUrl: string; siteName: string; titleTemplate: string; defaultDescription: string;
  ogImage: string; googleVerification: string; bingVerification: string;
  home: { title: string; description: string }; listings: { title: string; description: string };
  categories: { title: string; description: string }; expertise: { title: string; description: string };
  listingTitleTemplate: string; listingDescTemplate: string;
  infoPages: Record<string, { title?: string; description?: string }>;
};

export const SEO_DEFAULT: Seo = {
  indexEnabled: false, siteUrl: "", siteName: "arabamabak.com", titleTemplate: "%s | arabamabak.com",
  defaultDescription: "Araç açık artırma ve ilan sitesi", ogImage: "", googleVerification: "", bingVerification: "",
  home: { title: "Araç açık artırma ve ilan", description: "" }, listings: { title: "Araç ilanları", description: "" },
  categories: { title: "Kategoriler", description: "" }, expertise: { title: "Ekspertiz yaptır", description: "" },
  listingTitleTemplate: "{marka} {model} {yıl} - {il} | arabamabak.com", listingDescTemplate: "{fiyat} · {il} · {yıl} model {marka} {model}",
  infoPages: {},
};

const str = (v: unknown, d: string) => (typeof v === "string" ? v : d);

export const getSeo = cache(async (): Promise<Seo> => {
  try {
    const { data, error } = await createAnonClient().rpc("get_public_settings");
    if (error || !data || typeof data !== "object") return SEO_DEFAULT;
    const s = data as Record<string, unknown>;
    const D = SEO_DEFAULT;
    const info = s["seo.info_pages"];
    return {
      indexEnabled: s["seo.index_enabled"] === true,
      siteUrl: str(s["seo.site_url"], ""),
      siteName: str(s["seo.site_name"], D.siteName) || D.siteName,
      titleTemplate: str(s["seo.title_template"], D.titleTemplate).includes("%s") ? str(s["seo.title_template"], D.titleTemplate) : D.titleTemplate,
      defaultDescription: str(s["seo.default_description"], D.defaultDescription),
      ogImage: str(s["seo.og_image"], ""),
      googleVerification: str(s["seo.google_verification"], ""),
      bingVerification: str(s["seo.bing_verification"], ""),
      home: { title: str(s["seo.home_title"], D.home.title) || D.home.title, description: str(s["seo.home_description"], "") },
      listings: { title: str(s["seo.listings_title"], D.listings.title) || D.listings.title, description: str(s["seo.listings_description"], "") },
      categories: { title: str(s["seo.categories_title"], D.categories.title) || D.categories.title, description: str(s["seo.categories_description"], "") },
      expertise: { title: str(s["seo.expertise_title"], D.expertise.title) || D.expertise.title, description: str(s["seo.expertise_description"], "") },
      listingTitleTemplate: str(s["seo.listing_title_template"], D.listingTitleTemplate) || D.listingTitleTemplate,
      listingDescTemplate: str(s["seo.listing_desc_template"], D.listingDescTemplate),
      infoPages: info && typeof info === "object" && !Array.isArray(info) ? (info as Seo["infoPages"]) : {},
    };
  } catch {
    return SEO_DEFAULT;
  }
});

// Sitenin kalıcı adresi: önce admin ayarı, sonra ortam değişkeni, sonra Vercel üretim adresi.
export function siteBase(seo: Seo): string {
  if (seo.siteUrl) return seo.siteUrl;
  const env = process.env.NEXT_PUBLIC_SITE_URL;
  if (env && /^https:\/\/[^\s/]+$/.test(env)) return env;
  const v = process.env.VERCEL_PROJECT_PRODUCTION_URL;
  return v ? `https://${v}` : "http://localhost:3000";
}

export const withTemplate = (seo: Seo, t: string) => seo.titleTemplate.replace("%s", t);

// Şablondaki {marka} {model} {yıl} {il} {başlık} {fiyat} değişkenlerini doldurur; boş kalan parçaların fazla boşluk ve işaretlerini toplar.
export function fillTemplate(tpl: string, v: Record<string, string | number | null | undefined>): string {
  const out = tpl.replace(/\{(marka|model|yıl|il|başlık|fiyat)\}/g, (_, k: string) => (v[k] == null ? "" : String(v[k])));
  return out
    .replace(/\s+/g, " ")
    .replace(/(\s[-·|]){2,}/g, (m) => m.trim().slice(0, 1) + " ")
    .replace(/^[\s\-·|]+/, "")
    .replace(/\s+([-·|])\s*$/, "")
    .trim();
}

// Herkese açık sayfalar için ortak meta: indeksleme kapalıysa noindex.
export function pageMeta(seo: Seo, title: string, description?: string, path?: string): Metadata {
  const full = withTemplate(seo, title);
  const desc = description || seo.defaultDescription;
  const img = seo.ogImage || undefined;
  return {
    title: { absolute: full },
    description: desc,
    ...(path ? { alternates: { canonical: path } } : {}),
    ...(seo.indexEnabled ? {} : { robots: { index: false, follow: false } }),
    openGraph: { title: full, description: desc, type: "website", siteName: seo.siteName, locale: "tr_TR", ...(img ? { images: [{ url: img }] } : {}) },
    twitter: { card: img ? "summary_large_image" : "summary", title: full, description: desc, ...(img ? { images: [img] } : {}) },
  };
}
