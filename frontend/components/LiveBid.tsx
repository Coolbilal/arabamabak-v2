"use client";
import { useEffect, useRef, useState } from "react";
import { formatPrice } from "@/lib/format";

// Güncel teklif: yeni teklif gelince kısa süre koyu yeşil olur ve artış gösterilir.
export default function LiveBid({ price }: { price: number }) {
  const prev = useRef(price);
  const [delta, setDelta] = useState(0);
  useEffect(() => {
    if (price > prev.current) {
      setDelta(price - prev.current);
      const t = setTimeout(() => setDelta(0), 2500);
      prev.current = price;
      return () => clearTimeout(t);
    }
    prev.current = price;
  }, [price]);
  return (
    <span className={`bid num${delta ? " bid-flash" : ""}`}>
      {formatPrice(price)}
      {delta > 0 && <span className="up">▲ +{new Intl.NumberFormat("tr-TR").format(delta)}</span>}
    </span>
  );
}
