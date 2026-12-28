import { createBrowserSupabase } from "@/lib/supabase/client";

export type Sb = ReturnType<typeof createBrowserSupabase>;
export type Opt = { code: string; label: string };
export type Named = { id: number; name: string };
export type VehicleTypeOpt = { code: string; label: string; allow_auction: boolean; allow_free: boolean };
export type Kind = "free" | "auction";

// Sunucunun Türkçe hata iletileri kullanıcıya olduğu gibi gösterilir; beklenmeyen hatalar genel mesaja döner.
const SHOWN = new Set(["42501", "22023", "P0002", "23505", "23514", "22P02"]);
export function apiMessage(error: { message?: string; code?: string } | null | undefined): string {
  if (error?.code && SHOWN.has(error.code) && error.message) return error.message;
  return "İşlem tamamlanamadı. Biraz sonra tekrar dene.";
}

export async function rpc<T>(sb: Sb, name: string, args?: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  const { data, error } = await sb.rpc(name, args);
  return error ? { data: null, error: apiMessage(error) } : { data: (data ?? null) as T | null, error: null };
}

export type PublicSettings = Record<string, unknown>;
export const num = (s: PublicSettings, key: string, fallback: number) => {
  const v = Number(s[key]);
  return Number.isFinite(v) ? v : fallback;
};

export const PHOTO_MAX_BYTES = 8 * 1024 * 1024;
export const PHOTO_EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };

// Sunucudan gelen ilan (api.get_listing) içinden formun kullandığı kısım
export type Draft = {
  id: string;
  kind: Kind;
  vehicleType: string;
  title: string;
  description: string;
  price: string;
  cityId: number | null;
  districtId: number | null;
  address: string;                       // açık adres (yalnızca ilan sahibi ve yetkili görür)
  lat: number | null; lng: number | null; // harita pini
  brandId: number | null;
  modelId: number | null;
  brand: string | null;
  model: string | null;
  modelYear: number | null;
  plateVerified: boolean;
  subModelName: string;
  engine: string; fuel: string; gear: string; body: string; drive: string; color: string;
  km: string;
  tramerStatus: "" | "none" | "yes" | "unknown";
  tramerAmount: string;
  warranty: boolean; swapOk: boolean; firstOwner: boolean;
  paintSaved: boolean;
  featureIds: number[];
  photos: { id?: string; path: string }[];
};

type RawListing = {
  id: string; kind: Kind; title: string | null; description: string | null; price: number | null;
  city_id?: number | null; district_id?: number | null;
  address?: string | null; location?: { lat: number; lng: number } | null;
  vehicle: Record<string, unknown> & { brand?: string | null; model?: string | null };
  paint_parts: Record<string, string>; photos: string[]; features?: { id: number }[];
};

export function draftFromListing(l: RawListing, cityId: number | null, districtId: number | null): Draft {
  const v = l.vehicle;
  const s = (x: unknown) => (x == null ? "" : String(x));
  return {
    id: l.id, kind: l.kind, vehicleType: s(v.vehicle_type),
    title: s(l.title), description: s(l.description), price: l.price == null ? "" : String(l.price),
    cityId, districtId,
    address: s(l.address), lat: l.location?.lat ?? null, lng: l.location?.lng ?? null,
    brandId: (v.brand_id as number) ?? null, modelId: (v.model_id as number) ?? null,
    brand: v.brand ?? null, model: v.model ?? null, modelYear: (v.model_year as number) ?? null,
    plateVerified: v.plate_verified === true,
    subModelName: s(v.sub_model_name), engine: s(v.engine), fuel: s(v.fuel), gear: s(v.gear),
    body: s(v.body), drive: s(v.drive), color: s(v.color), km: s(v.km),
    tramerStatus: (s(v.tramer_status) as Draft["tramerStatus"]), tramerAmount: s(v.tramer_amount),
    warranty: v.warranty === true, swapOk: v.swap_ok === true, firstOwner: v.first_owner === true,
    paintSaved: Object.keys(l.paint_parts ?? {}).length >= 13,
    featureIds: (l.features ?? []).map((f) => f.id),
    photos: (l.photos ?? []).map((path) => ({ path })),
  };
}
