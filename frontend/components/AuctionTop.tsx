"use client";
import Countdown from "./Countdown";
import LiveBid from "./LiveBid";
import { useNow } from "./ticker";
import { formatPrice } from "@/lib/format";

type Props = {
  status: string; startsAt: string; endsAt: string;
  openingPrice: number; currentPrice: number; bidCount: number;
  startDay: string; startTime: string; lastBidder: string | null;
};

// Canlı kutunun üst satırı. Aşama SAATE göre belirlenir (sunucudaki durum en çok 1 dk geç değişse de
// ekran başlangıç anında sayaca geçer): başlamadan önce "Başlamasına kalan", sonra "Kalan süre".
export default function AuctionTop(p: Props) {
  const now = useNow();
  const t = now === 0 ? null : now;
  let phase: "pre" | "live" | "ended" = p.status === "live" ? "live" : "pre";
  if (t !== null) phase = t < new Date(p.startsAt).getTime() ? "pre" : t < new Date(p.endsAt).getTime() ? "live" : "ended";

  if (phase === "pre") {
    return (
      <div className="ab-top">
        <div className="abt-price"><small>Açılış fiyatı</small><strong className="num">{formatPrice(p.openingPrice)}</strong></div>
        <div className="abt-time"><small>Başlamasına kalan</small><Countdown endsAt={p.startsAt} /></div>
        <div className="abt-last"><small>Başlangıç</small><span className="st"><span className="std">{p.startDay}</span><span className="stt">{p.startTime}</span></span></div>
      </div>
    );
  }
  if (phase === "ended") {
    return (
      <div className="ab-top">
        <div className="abt-price"><small>{p.bidCount > 0 ? "Son teklif" : "Açılış fiyatı"}</small><strong className="num">{formatPrice(p.bidCount > 0 ? p.currentPrice : p.openingPrice)}</strong></div>
        <div className="abt-time"><small>Durum</small><strong>Süre doldu, sonuçlanıyor…</strong></div>
        <div className="abt-last" />
      </div>
    );
  }
  return (
    <div className="ab-top">
      <div className="abt-price"><small>Güncel teklif</small><LiveBid price={p.currentPrice} /></div>
      <div className="abt-time"><small>Kalan süre</small><Countdown endsAt={p.endsAt} /></div>
      <div className="abt-last">
        <small>Son teklif</small>
        <strong>{p.lastBidder ?? "Henüz teklif yok"}</strong>
      </div>
    </div>
  );
}
