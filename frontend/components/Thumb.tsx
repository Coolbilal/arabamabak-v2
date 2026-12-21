import { photoUrl } from "@/lib/format";

// Küçük araç resmi; fotoğraf yoksa basit araç silüeti. (Plaka metin olarak gösterilmez.)
export default function Thumb({ path }: { path: string | null }) {
  const src = photoUrl(path);
  return (
    <div className="th">
      {src ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={src} alt="" loading="lazy" />
      ) : (
        <svg width="64" height="40" viewBox="0 0 64 40" aria-hidden="true">
          <path d="M6 28 L10 19 Q12 15 17 15 H40 Q45 15 49 20 L56 24 Q60 25 60 29 V31 H6 Z" fill="#26292E" opacity=".78" />
          <circle cx="18" cy="31" r="5" fill="#26292E" /><circle cx="48" cy="31" r="5" fill="#26292E" />
        </svg>
      )}
    </div>
  );
}
