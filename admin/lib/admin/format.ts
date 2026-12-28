// Yönetim panelinde ortak biçimleme ve etiketler. Metinler Türkçe, kodlar veritabanındaki değerlerdir.
export type Tone = "gray" | "green" | "red" | "yellow" | "blue" | "orange" | "navy";

const tl = new Intl.NumberFormat("tr-TR", { maximumFractionDigits: 0 });
export const fmtMoney = (n: number | null | undefined) => (n == null ? "-" : `${tl.format(n)} ₺`);
export const fmtNum = (n: number | null | undefined) => (n == null ? "-" : tl.format(n));

const TZ = "Europe/Istanbul";
export const fmtDay = (s: string | null | undefined) =>
  s ? new Intl.DateTimeFormat("tr-TR", { timeZone: TZ, day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(s)) : "-";
export const fmtTime = (s: string | null | undefined) =>
  s ? new Intl.DateTimeFormat("tr-TR", { timeZone: TZ, hour: "2-digit", minute: "2-digit" }).format(new Date(s)) : "-";
export const fmtDayLong = (s: string) =>
  new Intl.DateTimeFormat("tr-TR", { timeZone: TZ, weekday: "long", day: "numeric", month: "long", year: "numeric" }).format(new Date(s));
export const fmtDateTime = (s: string | null | undefined) => (s ? `${fmtDay(s)} ${fmtTime(s)}` : "-");

// İstanbul gününü "YYYY-MM-DD" verir (sunucudaki ve slottaki gün hesabıyla aynı saat dilimi)
export const istDate = (d: Date = new Date()) => new Intl.DateTimeFormat("sv-SE", { timeZone: TZ }).format(d);
export const addDaysStr = (day: string, n: number) => {
  const d = new Date(`${day}T12:00:00+03:00`);
  d.setUTCDate(d.getUTCDate() + n);
  return istDate(d);
};
export const dayKey = (s: string) => istDate(new Date(s));

// Fotoğraf adresi (herkese açık kova). Yönetim panelinin iki ortam değişkeni yeter.
export function photoUrl(path: string | null | undefined): string | null {
  if (!path) return null;
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  return base ? `${base}/storage/v1/object/public/listing-photos/${path}` : null;
}

export const LISTING_STATUS: Record<string, { label: string; tone: Tone }> = {
  draft: { label: "Taslak", tone: "gray" },
  pending_approval: { label: "Onay bekliyor", tone: "yellow" },
  live: { label: "Yayında", tone: "green" },
  passive: { label: "Pasif", tone: "gray" },
  sold: { label: "Satıldı", tone: "navy" },
  removed: { label: "Kaldırıldı", tone: "red" },
  rejected: { label: "Reddedildi", tone: "red" },
};
export const KIND: Record<string, string> = { free: "Ücretsiz ilan", auction: "Açık artırma" };
export const AUCTION_STATUS: Record<string, { label: string; tone: Tone }> = {
  scheduled: { label: "Yaklaşan", tone: "blue" },
  live: { label: "Canlı", tone: "green" },
  awaiting_owner: { label: "Satıcı onayı bekliyor", tone: "orange" },
  sold: { label: "Satıldı", tone: "navy" },
  owner_rejected: { label: "Satıcı reddetti", tone: "red" },
  no_bids: { label: "Teklifsiz bitti", tone: "gray" },
  cancelled: { label: "İptal", tone: "red" },
};
export const ACCOUNT_TYPE: Record<string, string> = { individual: "Bireysel", corporate: "Kurumsal" };

export const PAINT_PARTS: { key: string; label: string }[] = [
  { key: "front_bumper", label: "Ön tampon" }, { key: "hood", label: "Kaput" }, { key: "roof", label: "Tavan" },
  { key: "trunk", label: "Bagaj" }, { key: "rear_bumper", label: "Arka tampon" },
  { key: "front_left_fender", label: "Sol ön çamurluk" }, { key: "front_right_fender", label: "Sağ ön çamurluk" },
  { key: "rear_left_fender", label: "Sol arka çamurluk" }, { key: "rear_right_fender", label: "Sağ arka çamurluk" },
  { key: "front_left_door", label: "Sol ön kapı" }, { key: "front_right_door", label: "Sağ ön kapı" },
  { key: "rear_left_door", label: "Sol arka kapı" }, { key: "rear_right_door", label: "Sağ arka kapı" },
];
export const PAINT_STATUS: Record<string, { label: string; tone: Tone }> = {
  original: { label: "Orijinal", tone: "green" },
  local_paint: { label: "Lokal boyalı", tone: "yellow" },
  painted: { label: "Boyalı", tone: "orange" },
  replaced: { label: "Değişen", tone: "red" },
};
export const TRAMER: Record<string, string> = { none: "Yok", yes: "Var", unknown: "Bilinmiyor" };
export const yesNo = (b: boolean | null | undefined) => (b == null ? "-" : b ? "Evet" : "Hayır");

// OpenStreetMap bağlantısı (pin varsa pin, yoksa adres araması)
export const mapLink = (lat?: number | null, lng?: number | null, q?: string | null) =>
  lat != null && lng != null
    ? `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=17/${lat}/${lng}`
    : q ? `https://www.openstreetmap.org/search?query=${encodeURIComponent(q)}` : null;
