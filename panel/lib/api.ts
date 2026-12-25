import type { Sb } from "@/lib/supabase/client";

const SHOWN = new Set(["42501", "22023", "P0002", "23505", "23514", "22P02"]);
export function apiMessage(error: { message?: string; code?: string } | null | undefined): string {
  if (error?.code && SHOWN.has(error.code) && error.message) return error.message;
  return "İşlem tamamlanamadı. Biraz sonra tekrar dene.";
}
export async function rpc<T>(sb: Sb, name: string, args?: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  const { data, error } = await sb.rpc(name, args);
  return error ? { data: null, error: apiMessage(error) } : { data: (data ?? null) as T | null, error: null };
}

// Vale ve bayi hesabının e-postası kullanıcı adından türetilir (gerçek e-posta değildir). Veritabanıyla aynı kural: core._partner_email
export const partnerEmail = (username: string) => `${username.trim().toLowerCase()}@panel.arabamabak.invalid`;

export type Me = { role: "valet" | "dealer" | "none"; name?: string; username?: string; dealer_kind?: string; must_change_password?: boolean };
export type Job = {
  id: string; code: string; status: string; role: "valet" | "dealer"; delivery_mode: "valet" | "self"; dealer_kind: "franchise" | "contracted";
  dealer: string; dealer_address: string | null; dealer_phone: string | null; appointment_at: string | null; package_name: string; created_at: string;
  car_name: string | null; year: number; km: number; city: string | null; plate: string | null; address: string | null;
  owner_name: string | null; owner_phone: string | null; form_signed: boolean; form_answered: number;
  has_differences: boolean | null; decision: string | null; report_count: number; pickup_photos: number; return_photos: number;
  valet_form_done: boolean; min_photos: number; can_form: boolean; can_result: boolean;
};
export const STATUS: Record<string, string> = {
  pending_approval: "Onay bekliyor", approved: "Onaylandı", assigned: "Sana atandı", accepted: "Kabul edildi",
  picked_up: "Araç teslim alındı", inspecting: "Ekspertizde", report_uploaded: "Rapor yüklendi",
  valet_done: "Araç teslim edildi", completed: "Tamamlandı", cancelled: "İptal",
};
export const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });

// Konum (isteğe bağlı): izin verilmezse boş döner, işlem engellenmez
export function getPosition(): Promise<{ lat: number | null; lng: number | null }> {
  return new Promise((resolve) => {
    if (typeof navigator === "undefined" || !navigator.geolocation) return resolve({ lat: null, lng: null });
    navigator.geolocation.getCurrentPosition((p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }), () => resolve({ lat: null, lng: null }), { timeout: 6000 });
  });
}
