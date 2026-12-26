import { createAnonClient } from "@/lib/supabase/anon";

// Reklam alanları sabittir (yönetim panelinde açılıp kapanır, yenisi eklenemez).
export type AdSlotCode = "top" | "home_mid" | "list_inline" | "detail_side" | "detail_bottom";

export type AdItem = {
  id: string; name: string; desktop: string; mobile: string | null; weight: number;
  dw: number; dh: number; mw: number; mh: number;
};

export function adImageUrl(path: string | null) {
  if (!path) return null;
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  return base ? `${base}/storage/v1/object/public/ad-images/${path}` : null;
}

// Alanın aktif reklamlarından ağırlığa göre birini seçer. Reklam yoksa (ya da 0053 uygulanmadıysa) null: alan hiç görünmez.
export async function getAd(slot: AdSlotCode): Promise<AdItem | null> {
  try {
    const { data, error } = await createAnonClient().rpc("get_ads", { p_slot: slot });
    if (error || !Array.isArray(data) || data.length === 0) return null;
    const ads = data as AdItem[];
    const total = ads.reduce((s, a) => s + Math.max(1, a.weight || 1), 0);
    let r = Math.random() * total;
    for (const a of ads) {
      r -= Math.max(1, a.weight || 1);
      if (r < 0) return a;
    }
    return ads[0];
  } catch {
    return null;
  }
}
