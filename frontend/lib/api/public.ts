import { createAnonClient } from "@/lib/supabase/anon";
import type { AuctionRow, ListingRow, Theme } from "./types";

// Varsayılan renkler (veritabanı ulaşılamazsa site yine açılır). Kaynak gerçek: core._theme_defaults()
export const DEFAULT_THEME: Theme = {
  header_bg: "#FFFFFF", header_text: "#111111", navy: "#14295A", live_btn: "#2F4B8F", accent: "#FFE600",
  hero_bg: "#FFF7CF", table_head: "#DCE3F1", table_head_text: "#14295A", page_bg: "#F7F7F5",
  footer_bg: "#111111", timer_glow: "#FFE600", live_color: "#16A34A", start_color: "#2F5D9B", logo_url: "", favicon_url: "", footer_icon_url: "",
};

export async function getTheme(): Promise<Theme> {
  try {
    const { data, error } = await createAnonClient().rpc("get_theme");
    if (error || !data) return DEFAULT_THEME;
    return { ...DEFAULT_THEME, ...(data as Partial<Theme>) };
  } catch {
    return DEFAULT_THEME;
  }
}

async function rpcRows<T>(fn: string, args?: Record<string, unknown>): Promise<T[]> {
  try {
    const { data, error } = await createAnonClient().rpc(fn, args);
    if (error || !Array.isArray(data)) return [];
    return data as T[];
  } catch {
    return [];
  }
}

// Canlı ve yaklaşan açık artırmalar tek işlevden gelir; durumuna göre ayrılır.
export async function getAuctions() {
  const rows = await rpcRows<AuctionRow>("list_upcoming_auctions", { p_limit: 60, p_offset: 0 });
  return {
    live: rows.filter((r) => r.status === "live"),
    upcoming: rows.filter((r) => r.status === "scheduled"),
  };
}

export const getPremium = (limit = 4) => rpcRows<ListingRow>("list_premium_listings", { p_limit: limit });

export const getFreeListings = (limit = 12) =>
  rpcRows<ListingRow>("list_public_listings", { p_kind: "free", p_sort: "newest", p_limit: limit, p_offset: 0 });

// ---------- İlan listesi (/ilanlar) ----------
export type ListFilters = {
  kind?: "free" | "auction";
  vehicleType?: string;
  cityId?: number;
  brandId?: number;
  modelId?: number;
  yearMin?: number;
  yearMax?: number;
  kmMax?: number;
  priceMin?: number;
  priceMax?: number;
  sort?: "newest" | "price_asc" | "price_desc";
};

export const LIST_PER_PAGE = 24;

// Bir fazla satır istenir: fazlası varsa "sonraki sayfa" bağlantısı çıkar.
export async function searchListings(f: ListFilters, page: number) {
  const rows = await rpcRows<ListingRow>("list_public_listings", {
    p_kind: f.kind ?? null,
    p_vehicle_type: f.vehicleType ?? null,
    p_city_id: f.cityId ?? null,
    p_brand_id: f.brandId ?? null,
    p_model_id: f.modelId ?? null,
    p_year_min: f.yearMin ?? null,
    p_year_max: f.yearMax ?? null,
    p_km_max: f.kmMax ?? null,
    p_price_min: f.priceMin ?? null,
    p_price_max: f.priceMax ?? null,
    p_sort: f.sort ?? "newest",
    p_limit: LIST_PER_PAGE + 1,
    p_offset: (Math.max(page, 1) - 1) * LIST_PER_PAGE,
  });
  return { rows: rows.slice(0, LIST_PER_PAGE), hasNext: rows.length > LIST_PER_PAGE };
}

// Metin araması (api.search_listings, 0060): başlık, marka, model, il, ilan kodu... Türkçe harf farkı yok.
export async function searchByText(q: string, page: number) {
  const rows = await rpcRows<ListingRow>("search_listings", {
    p_q: q,
    p_kind: null,
    p_limit: LIST_PER_PAGE + 1,
    p_offset: (Math.max(page, 1) - 1) * LIST_PER_PAGE,
  });
  return { rows: rows.slice(0, LIST_PER_PAGE), hasNext: rows.length > LIST_PER_PAGE };
}

export type IdName = { id: number; name: string };
export type VehicleTypeInfo = { code: string; label: string; allow_auction: boolean; allow_free: boolean };

async function rpcJson<T>(fn: string, args?: Record<string, unknown>): Promise<T | null> {
  try {
    const { data, error } = await createAnonClient().rpc(fn, args);
    return error ? null : ((data ?? null) as T | null);
  } catch {
    return null;
  }
}

export async function getFilterOptions(vehicleType?: string, brandId?: number) {
  const [cities, types, brands, models] = await Promise.all([
    rpcJson<IdName[]>("list_cities"),
    rpcJson<VehicleTypeInfo[]>("list_vehicle_types"),
    rpcJson<IdName[]>("list_brands", { p_vehicle_type: vehicleType ?? null }),
    brandId ? rpcJson<IdName[]>("list_models", { p_brand: brandId, p_vehicle_type: vehicleType ?? null }) : Promise.resolve(null),
  ]);
  return { cities: cities ?? [], types: types ?? [], brands: brands ?? [], models: models ?? [] };
}

// Kod → görünen ad (yakıt, vites, kasa, çekiş, renk, motor)
export type OptionLabels = Record<string, Record<string, string>>;
export async function getOptionLabels(vehicleType: string | null): Promise<OptionLabels> {
  const engine = vehicleType === "motorsiklet_utv_atv" ? "engine_moto" : "engine_car";
  const groups = ["fuel", "gear", "body", "drive", "color", engine];
  const lists = await Promise.all(groups.map((g) => rpcJson<{ code: string; label: string }[]>("list_options", { p_group: g })));
  const out: OptionLabels = {};
  groups.forEach((g, i) => {
    const key = g.startsWith("engine") ? "engine" : g;
    out[key] = Object.fromEntries((lists[i] ?? []).map((o) => [o.code, o.label]));
  });
  return out;
}

// Premium vitrin kayma süresi, saniye (core.settings > premium.showcase_seconds). Ayar yoksa ya da geçersizse 4.
export async function getShowcaseSeconds(): Promise<number> {
  const s = await rpcJson<Record<string, unknown>>("get_public_settings");
  const v = Number(s?.["premium.showcase_seconds"]);
  return Number.isInteger(v) && v >= 2 && v <= 30 ? v : 4;
}

// Sosyal medya hesap adresleri (core.settings > social.*). Boş ya da https olmayanlar atılır.
export type SocialKey = "facebook" | "instagram" | "x" | "youtube" | "tiktok" | "linkedin" | "telegram" | "whatsapp";
export const SOCIAL_ORDER: SocialKey[] = ["facebook", "instagram", "x", "youtube", "tiktok", "linkedin", "telegram", "whatsapp"];
export async function getSocialLinks(): Promise<Partial<Record<SocialKey, string>>> {
  const s = await rpcJson<Record<string, unknown>>("get_public_settings");
  const out: Partial<Record<SocialKey, string>> = {};
  for (const k of SOCIAL_ORDER) {
    const v = s?.[`social.${k}`];
    if (typeof v === "string" && /^https:\/\/\S+$/.test(v)) out[k] = v;
  }
  return out;
}

// Alt bilgi menüsü ve bilgi sayfaları (0040). İşlev yoksa null döner; alt bilgi eski sabit düzene düşer.
export type FooterLinkItem = { label: string; kind: "page" | "legal" | "path"; ref: string; href: string };
export type FooterGroup = { code: string; title: string; links: FooterLinkItem[] };
export async function getFooter(): Promise<FooterGroup[] | null> {
  const f = await rpcJson<FooterGroup[]>("get_footer");
  return Array.isArray(f) ? f : null;
}
export type InfoPage = { slug: string; title: string; sections: { id: number; title: string; body: string }[] };
export async function getInfoPage(slug: string): Promise<InfoPage | null> {
  return rpcJson<InfoPage>("get_info_page", { p_slug: slug });
}
