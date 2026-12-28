"use client";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";

export type ShowcaseItem = {
  id: string;
  href: string;
  src: string | null;
  name: string;
  meta: string;
  price: string;
};

const ANIM_MS = 600;

function Card({ it }: { it: ShowcaseItem }) {
  return (
    <Link href={it.href} className="pc">
      <div className="pc-img">
        <span className="pc-badge">PREMİUM</span>
        {/* eslint-disable-next-line @next/next/no-img-element */}
        {it.src && <img src={it.src} alt="" loading="lazy" />}
      </div>
      <div className="pc-body">
        <strong>{it.name}</strong>
        <span className="muted">{it.meta}</span>
        <span className="pc-price num">{it.price}</span>
      </div>
    </Link>
  );
}

// Premium vitrin: masaüstünde yan yana 2, telefonda 1 ilan görünür.
// İlan sayısı bundan fazlaysa vitrin kendiliğinden bir adım kayar; en sona gelince başa döner.
// Vitrinin ebadı ilan sayısına göre DEĞİŞMEZ.
export default function PremiumShowcase({ items, seconds = 4 }: { items: ShowcaseItem[]; seconds?: number }) {
  const stepMs = Math.min(30, Math.max(2, seconds)) * 1000; // adminden: premium.showcase_seconds
  const [pv, setPv] = useState(2);
  const [index, setIndex] = useState(0);
  const [anim, setAnim] = useState(true);
  const paused = useRef(false);
  const n = items.length;

  useEffect(() => {
    const mq = window.matchMedia("(max-width:900px)");
    const set = () => setPv(mq.matches ? 1 : 2);
    set();
    mq.addEventListener("change", set);
    return () => mq.removeEventListener("change", set);
  }, []);

  const rotate = n > pv;

  useEffect(() => {
    if (!rotate) { setIndex(0); return; }
    const id = setInterval(() => {
      if (paused.current || document.visibilityState !== "visible") return;
      setAnim(true);
      setIndex((i) => i + 1);
    }, stepMs);
    return () => clearInterval(id);
  }, [rotate, n, stepMs]);

  // Sona (kopya kartlara) ulaşınca animasyonsuz başa dön.
  useEffect(() => {
    if (!rotate || index < n) return;
    const t = setTimeout(() => { setAnim(false); setIndex(0); }, ANIM_MS + 50);
    return () => clearTimeout(t);
  }, [index, n, rotate]);

  if (!rotate) {
    return (
      <div className="hero-grid">
        {items.map((it) => <Card key={it.id} it={it} />)}
      </div>
    );
  }

  const list = [...items, ...items.slice(0, pv)]; // başa dönüş için kopya
  return (
    <div
      className="vt"
      style={{ ["--pv" as string]: pv }}
      onMouseEnter={() => { paused.current = true; }}
      onMouseLeave={() => { paused.current = false; }}
      onTouchStart={() => { paused.current = true; }}
      onTouchEnd={() => { paused.current = false; }}
    >
      <div
        className="vt-track"
        style={{
          transform: `translateX(calc(${index} * -100% / ${pv}))`,
          transition: anim ? `transform ${ANIM_MS}ms ease` : "none",
        }}
      >
        {list.map((it, i) => (
          <div className="vt-item" key={`${it.id}-${i}`}><Card it={it} /></div>
        ))}
      </div>
    </div>
  );
}
