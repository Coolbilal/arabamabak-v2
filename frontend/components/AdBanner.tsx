import { adImageUrl, getAd, type AdItem, type AdSlotCode } from "@/lib/ads";

// Reklamın kendisi. "Reklam" etiketi sabittir, admin kapatamaz. Tıklama /r/<id> üzerinden sayılır.
export function AdView({ ad }: { ad: AdItem }) {
  const desktop = adImageUrl(ad.desktop);
  const mobile = adImageUrl(ad.mobile);
  if (!desktop) return null;
  return (
    <a href={`/r/${ad.id}`} target="_blank" rel="sponsored noopener noreferrer" className="adv" style={{ maxWidth: ad.dw }} aria-label={`Reklam: ${ad.name}`}>
      <span className="adv-tag">REKLAM</span>
      <picture>
        {mobile && <source media="(max-width: 760px)" srcSet={mobile} width={ad.mw} height={ad.mh} />}
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src={desktop} alt={ad.name} width={ad.dw} height={ad.dh} loading="lazy" decoding="async" />
      </picture>
    </a>
  );
}

// Bir alanın reklamı. Aktif reklam yoksa hiçbir şey çizmez (boş yer bırakmaz).
export default async function AdSlot({ code }: { code: AdSlotCode }) {
  const ad = await getAd(code);
  if (!ad) return null;
  return <div className={`adwrap adwrap-${code}`}><AdView ad={ad} /></div>;
}

// Menü üstü şeridi (zeminli çerçeve). Reklam yoksa görünmez.
export async function TopAd() {
  const ad = await getAd("top");
  if (!ad) return null;
  return (
    <div className="adbar">
      <div className="wrap"><AdView ad={ad} /></div>
    </div>
  );
}
