import { createAnonClient } from "@/lib/supabase/anon";
import type { AuctionRow, ListingRow, Theme } from "./types";

// Varsayılan renkler (veritabanı ulaşılamazsa site yine açılır). Kaynak gerçek: core._theme_defaults()
export const DEFAULT_THEME: Theme = {
  header_bg: "#FFFFFF", header_text: "#111111", navy: "#14295A", live_btn: "#2F4B8F", accent: "#FFE600",
  hero_bg: "#FFF7CF", table_head: "#DCE3F1", table_head_text: "#14295A", page_bg: "#F7F7F5",
  footer_bg: "#111111", timer_glow: "#FFE600", live_color: "#16A34A", start_color: "#2F5D9B", logo_url: "",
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
