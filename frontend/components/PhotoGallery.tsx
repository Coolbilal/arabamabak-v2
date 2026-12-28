"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { photoUrl } from "@/lib/format";

// Resim yüklenemezse kırık simge yerine sade bir yedek kutu gösterir; bir kez yeniden dener.
export function SafeImg({ src, alt, className, eager }: { src: string | null; alt: string; className?: string; eager?: boolean }) {
  const [tries, setTries] = useState(0);
  const [failed, setFailed] = useState(false);
  useEffect(() => { setTries(0); setFailed(false); }, [src]);
  if (!src || failed) return <span className="ph-fallback" role="img" aria-label="Fotoğraf yüklenemedi">Fotoğraf yüklenemedi</span>;
  const url = tries ? `${src}${src.includes("?") ? "&" : "?"}r=${tries}` : src;
  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      className={className} src={url} alt={alt} decoding="async" loading={eager ? "eager" : "lazy"}
      onError={() => { if (tries < 1) setTimeout(() => setTries((t) => t + 1), 800); else setFailed(true); }}
    />
  );
}

// Tam ekran fotoğraf penceresi: oklar, klavye (←, →, Esc), kaydırma, küçük resim şeridi, yakınlaştırma (tıkla).
export function Lightbox({ photos, start, onClose }: { photos: string[]; start: number; onClose: () => void }) {
  const [i, setI] = useState(start);
  const [zoom, setZoom] = useState(false);
  const touch = useRef<number | null>(null);
  const n = photos.length;
  const go = useCallback((d: number) => { setZoom(false); setI((x) => (x + d + n) % n); }, [n]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
      else if (e.key === "ArrowRight") go(1);
      else if (e.key === "ArrowLeft") go(-1);
    };
    window.addEventListener("keydown", onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { window.removeEventListener("keydown", onKey); document.body.style.overflow = prev; };
  }, [go, onClose]);

  // Yan fotoğrafı önceden yükle (geçiş hızlı olsun)
  useEffect(() => {
    for (const d of [1, -1]) { const u = photoUrl(photos[(i + d + n) % n]); if (u) new Image().src = u; }
  }, [i, n, photos]);

  return (
    <div className="lb" role="dialog" aria-modal="true" aria-label="Fotoğraflar" onClick={onClose}>
      <div className="lb-top" onClick={(e) => e.stopPropagation()}>
        <span>{i + 1} / {n}</span>
        <button type="button" className="lb-x" onClick={onClose} aria-label="Kapat">✕</button>
      </div>
      <div
        className="lb-stage"
        onClick={(e) => e.stopPropagation()}
        onTouchStart={(e) => { touch.current = e.touches[0].clientX; }}
        onTouchEnd={(e) => {
          if (touch.current == null || zoom) return;
          const dx = e.changedTouches[0].clientX - touch.current; touch.current = null;
          if (Math.abs(dx) > 50) go(dx < 0 ? 1 : -1);
        }}
      >
        {n > 1 && <button type="button" className="lb-nav l" onClick={() => go(-1)} aria-label="Önceki">‹</button>}
        <div className={"lb-img" + (zoom ? " zoom" : "")} onClick={() => setZoom((z) => !z)}>
          <SafeImg src={photoUrl(photos[i])} alt={`Fotoğraf ${i + 1}`} eager />
        </div>
        {n > 1 && <button type="button" className="lb-nav r" onClick={() => go(1)} aria-label="Sonraki">›</button>}
      </div>
      {n > 1 && (
        <div className="lb-strip" onClick={(e) => e.stopPropagation()}>
          {photos.map((p, k) => (
            <button key={p} type="button" className={k === i ? "on" : ""} onClick={() => { setZoom(false); setI(k); }} aria-label={`Fotoğraf ${k + 1}`}>
              <SafeImg src={photoUrl(p)} alt="" />
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
