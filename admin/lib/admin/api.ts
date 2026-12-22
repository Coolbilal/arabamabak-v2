import type { Sb } from "@/lib/supabase/client";

// Sunucunun Türkçe hata iletileri olduğu gibi gösterilir; beklenmeyen hatalar genel mesaja döner.
const SHOWN = new Set(["42501", "22023", "P0002", "23505", "23514", "22P02"]);
export function apiMessage(error: { message?: string; code?: string } | null | undefined): string {
  if (error?.code && SHOWN.has(error.code) && error.message) return error.message;
  return "İşlem tamamlanamadı. Biraz sonra tekrar dene.";
}

export async function rpc<T>(sb: Sb, name: string, args?: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  const { data, error } = await sb.rpc(name, args);
  return error ? { data: null, error: apiMessage(error) } : { data: (data ?? null) as T | null, error: null };
}

// Yönetici hesabının e-postası kullanıcı adından türetilir (gerçek e-posta değildir). Veritabanıyla aynı kural: core._staff_email
export const staffEmail = (username: string) => `${username.trim().toLowerCase()}@yonetim.arabamabak.invalid`;

export type Me = {
  is_staff: boolean; aal?: "aal1" | "aal2"; username?: string; title?: string | null; full_name?: string | null;
  role_name?: string; is_super?: boolean; must_change_password?: boolean; permissions?: Record<string, "view" | "edit" | "approve">;
};

export const AREAS: { key: string; label: string }[] = [
  { key: "auction", label: "Açık artırma ilanları ve slotlar" },
  { key: "free_listing", label: "Ücretsiz ilanlar ve oylar" },
  { key: "expertise", label: "Ekspertiz" },
  { key: "dealer", label: "Bayi ve vale" },
  { key: "finance", label: "Finans" },
  { key: "content", label: "İçerik ve duyurular" },
  { key: "users", label: "Üyeler" },
  { key: "settings", label: "Ayarlar" },
  { key: "general", label: "Genel (kayıtlar, işler)" },
];
export const LEVELS: { key: string; label: string }[] = [
  { key: "none", label: "Yok" },
  { key: "view", label: "Görür" },
  { key: "edit", label: "Düzenler" },
  { key: "approve", label: "Onaylar" },
];
const RANK: Record<string, number> = { none: 0, view: 1, edit: 2, approve: 3 };
export function can(me: Me | null, area: string, level: "view" | "edit" | "approve" = "view"): boolean {
  if (!me?.is_staff || me.aal !== "aal2") return false;
  if (me.is_super) return true;
  return (RANK[me.permissions?.[area] ?? "none"] ?? 0) >= RANK[level];
}
