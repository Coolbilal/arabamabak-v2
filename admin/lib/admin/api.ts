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
  actions?: string[]; city_scope?: "all" | "selected"; cities?: number[]; view_all_cities?: boolean;
};

// Her alanın hangi ekranları kapsadığı roller ekranında gösterilir ("desc"), böylece yetki verirken neyi verdiği anlaşılır.
export const AREAS: { key: string; label: string; desc: string }[] = [
  { key: "auction", label: "Açık artırma", desc: "Açık artırma ilan başvuru onay, açık artırma canlı takip, slot ve slot kuralları. Yetki düğme düğme verilir (aşağıdaki kutucuklar): onay, ret, plaka, slotlar, askı ve satış kararları, sınıf izinleri, açık artırma ayarları. İl sınırı yok." },
  { key: "free_listing", label: "Ücretsiz ilanlar ve oylar", desc: "Ücretsiz ilanlar ve açık artırmaya çıkar oyları. Yetki düğme düğme verilir (aşağıdaki kutucuklar): onay, ret, kaldırma, plaka, oy teklifi gönderme, hatırlatma, iptal, oy verenleri görme, ücretsiz ilan ayarları. İl sınırı yok." },
  { key: "expertise", label: "Ekspertiz", desc: "Ekspertiz talepleri, Valeler, ekspertiz ayarları ve mesajlar. Bu alanda yetki düğme düğme verilir (aşağıdaki kutucuklar); il sınırı Personel ekranından kişiye verilir." },
  { key: "dealer", label: "Bayi", desc: "Bayiler ekranı ve anlaşmalı firmalar. Düğme düğme yetki verilir (aşağıdaki kutucuklar); il sınırı Personel ekranından verilir." },
  { key: "finance", label: "Finans", desc: "Günlük gelir ve para trafiği, güvence bedelleri ve dekontlar, finans denetim kaydı, cüzdan düzeltme. Düğme düğme yetki verilir (aşağıdaki kutucuklar)." },
  { key: "content", label: "İçerik ve duyurular", desc: "Sayfalar, duyurular, reklam alanı, şikayet ve öneriler." },
  { key: "users", label: "Üyeler", desc: "Üyeler ve Kurumsal başvurular ekranları. \"Görür\": listeleri ve ayrıntıyı görür. Yetki düğme düğme verilir (aşağıdaki kutucuklar): üyeyi askıya alma ve kaldırma, inceleme notu, kurumsal onay, ret, hesap askısı, yetkili T.C. görme, belge görme. İl sınırı yok." },
  { key: "settings", label: "Ayarlar", desc: "Marka, model, alt model, donanım ve şablonlar; modül anahtarları, paketler, EİDS, görünüm ve logo, bildirim sağlayıcı anahtarları, genel ayarlar. Yetki düğme düğme verilir (aşağıdaki kutucuklar). İl sınırı yok." },
  { key: "ads", label: "Reklamlar", desc: "Reklam alanları ekranı. \"Görür\": reklamları ve tıklama sayılarını görür. Yetki düğme düğme verilir (aşağıdaki kutucuklar): reklam ekleme/düzenleme/görsel yükleme, reklamı açıp kapatma, alanı açıp kapatma. İl sınırı yok." },
  { key: "general", label: "Genel (SEO, çerez, sözleşme, kayıtlar)", desc: "SEO, çerez, sosyal medya, metinler ve sözleşmeler, bilgi sayfaları ve alt bilgi, bildirim kuyruğu, denetim kaydı, zamanlanmış işler ve yayına alma rehberi ekranları. \"Görür\" bu ekranların hepsini (denetim kaydı ve işler dahil) görmeyi sağlar. Değiştirmek düğme düğme verilir (aşağıdaki kutucuklar). İl sınırı yok." },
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

// Düğme düğme yetki: rolde eylem kutucuğu var mı ve (il gerekiyorsa) kişi o ilde yetkili mi? Asıl denetim veritabanındadır; bu yalnızca düğmeyi pasif gösterir.
export function act(me: Me | null, key: string, city?: number | null): boolean {
  if (!me?.is_staff || me.aal !== "aal2") return false;
  if (me.is_super) return true;
  if (!me.actions?.includes(key)) return false;
  if (me.city_scope !== "selected") return true;
  return city != null && (me.cities ?? []).includes(city);
}
// Eylem kutucuğu var mı (il bakmadan)? Menü ve sekme görünürlüğü için.
export const hasAct = (me: Me | null, key: string) => !!me?.is_staff && me.aal === "aal2" && (!!me.is_super || !!me.actions?.includes(key));
export const NO_CITY_MSG = "Bu il için yetkin yok";
