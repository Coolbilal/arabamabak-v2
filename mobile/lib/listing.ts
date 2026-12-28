import { supabase } from "./supabase";

// İlan verme formunun ortak parçaları (web: frontend/lib/listing/api.ts ile aynı kurallar). Tüm denetim sunucuda.
export type Opt = { code: string; label: string };
export type Named = { id: number; name: string };
export type Kind = "free" | "auction";

// Sunucunun Türkçe hata iletileri olduğu gibi gösterilir; beklenmeyen hatalar genel mesaja döner.
const SHOWN = new Set(["42501", "22023", "P0002", "23505", "23514", "22P02"]);
function message(error: { message?: string; code?: string }): string {
  return error.code && SHOWN.has(error.code) && error.message ? error.message : "İşlem tamamlanamadı. Biraz sonra tekrar dene.";
}

export async function call<T>(fn: string, args?: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  try {
    const { data, error } = await supabase.rpc(fn, args);
    return error ? { data: null, error: message(error) } : { data: (data ?? null) as T | null, error: null };
  } catch {
    return { data: null, error: "Bağlantı hatası, tekrar dene." };
  }
}

export const num = (s: Record<string, unknown>, key: string, fallback: number) => {
  const v = Number(s[key]);
  return Number.isFinite(v) ? v : fallback;
};

export const PHOTO_MAX_BYTES = 8 * 1024 * 1024;

export type Draft = {
  id: string; kind: Kind; vehicleType: string; title: string; description: string; price: string;
  cityId: number | null; districtId: number | null; brandId: number | null; modelId: number | null;
  brand: string | null; model: string | null; modelYear: number | null; plateVerified: boolean;
  subModelName: string; engine: string; fuel: string; gear: string; body: string; drive: string; color: string; km: string;
  tramerStatus: "" | "none" | "yes" | "unknown"; tramerAmount: string;
  warranty: boolean; swapOk: boolean; firstOwner: boolean; paintSaved: boolean;
  featureIds: number[]; photos: { id?: string; path: string }[];
};

export const newDraft = (id: string, kind: Kind, vehicleType: string): Draft => ({
  id, kind, vehicleType, title: "", description: "", price: "", cityId: null, districtId: null,
  brandId: null, modelId: null, brand: null, model: null, modelYear: null, plateVerified: false,
  subModelName: "", engine: "", fuel: "", gear: "", body: "", drive: "", color: "", km: "",
  tramerStatus: "", tramerAmount: "", warranty: false, swapOk: false, firstOwner: false, paintSaved: false, featureIds: [], photos: [],
});

type Raw = {
  id: string; kind: Kind; status: string; is_owner?: boolean; title: string | null; description: string | null; price: number | null;
  city: string | null; district: string | null;
  vehicle: Record<string, unknown> & { brand?: string | null; model?: string | null };
  paint_parts: Record<string, string>; photos: string[]; features?: { id: number }[];
};

// Kayıtlı taslağı sunucudan okuyup forma çevirir (kaldığı yerden devam için)
export async function loadDraft(id: string): Promise<{ draft: Draft | null; error: string | null }> {
  const { data: l } = await call<Raw>("get_listing", { p_id: id });
  if (!l || !l.is_owner) return { draft: null, error: "İlan bulunamadı." };
  if (l.status !== "draft") return { draft: null, error: "Bu ilan gönderilmiş, artık bu formdan düzenlenemez." };
  const { data: cities } = await call<Named[]>("list_cities");
  const city = (cities ?? []).find((c) => c.name === l.city) ?? null;
  let districtId: number | null = null;
  if (city && l.district) {
    const { data: ds } = await call<Named[]>("list_districts", { p_city: city.id });
    districtId = (ds ?? []).find((x) => x.name === l.district)?.id ?? null;
  }
  const v = l.vehicle;
  const s = (x: unknown) => (x == null ? "" : String(x));
  const { data: ph } = await call<{ id: string; file_path: string }[]>("list_listing_photos", { p_id: id });
  const draft: Draft = {
    id: l.id, kind: l.kind, vehicleType: s(v.vehicle_type), title: s(l.title), description: s(l.description),
    price: l.price == null ? "" : String(l.price), cityId: city?.id ?? null, districtId,
    brandId: (v.brand_id as number) ?? null, modelId: (v.model_id as number) ?? null,
    brand: v.brand ?? null, model: v.model ?? null, modelYear: (v.model_year as number) ?? null,
    plateVerified: v.plate_verified === true, subModelName: s(v.sub_model_name), engine: s(v.engine), fuel: s(v.fuel),
    gear: s(v.gear), body: s(v.body), drive: s(v.drive), color: s(v.color), km: s(v.km),
    tramerStatus: s(v.tramer_status) as Draft["tramerStatus"], tramerAmount: s(v.tramer_amount),
    warranty: v.warranty === true, swapOk: v.swap_ok === true, firstOwner: v.first_owner === true,
    paintSaved: Object.keys(l.paint_parts ?? {}).length >= 13,
    featureIds: (l.features ?? []).map((f) => f.id),
    photos: (ph ?? []).map((p) => ({ id: p.id, path: p.file_path })),
  };
  return { draft, error: null };
}

export type StepProps = {
  d: Draft; settings: Record<string, unknown>;
  patch: (p: Partial<Draft>) => void; reload: () => Promise<void>;
  next: () => void; back: () => void; goto: (n: number) => void;
};
