const tl = new Intl.NumberFormat("tr-TR", { maximumFractionDigits: 0 });
export const formatPrice = (n: number) => `${tl.format(n)} ₺`;
export const formatKm = (n: number | null) => (n == null ? "-" : tl.format(n));
export const yearKm = (y: number | null, km: number | null) => `${y ?? "-"} · ${formatKm(km)}`;
export const carName = (title: string, brand: string | null, model: string | null) => title || [brand, model].filter(Boolean).join(" ");

// Başlangıç saati etiketi (İstanbul saatiyle): BUGÜN / YARIN / tarih
export function startLabel(startsAt: string, now: Date) {
  const tz = "Europe/Istanbul";
  const day = (d: Date) => new Intl.DateTimeFormat("sv-SE", { timeZone: tz }).format(d);
  const s = new Date(startsAt);
  const dayS = day(s), dayN = day(now);
  const tomorrow = day(new Date(now.getTime() + 86400000));
  const time = new Intl.DateTimeFormat("tr-TR", { timeZone: tz, hour: "2-digit", minute: "2-digit" }).format(s);
  const label = dayS === dayN ? "BUGÜN" : dayS === tomorrow ? "YARIN"
    : new Intl.DateTimeFormat("tr-TR", { timeZone: tz, day: "numeric", month: "short" }).format(s).toUpperCase();
  return { label, time };
}

// Fotoğraf adresi. Plaka görünen alanlara yazılmaz; fotoğraf dosyası Storage'dan gelir.
export function photoUrl(path: string | null) {
  if (!path) return null;
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const bucket = process.env.NEXT_PUBLIC_PHOTO_BUCKET || "listing-photos";
  return base ? `${base}/storage/v1/object/public/${bucket}/${path}` : null;
}
