"use client";
import { useEffect } from "react";
import { setServerTime } from "./ticker";

// Sunucu saatini alır, gidiş-dönüş süresinin yarısını düşer; dakikada bir yeniler.
export default function ServerClock() {
  useEffect(() => {
    let stop = false;
    async function sync() {
      try {
        const t0 = Date.now();
        const res = await fetch("/api/time", { cache: "no-store" });
        const { now } = (await res.json()) as { now: number };
        const t1 = Date.now();
        if (!stop && typeof now === "number") setServerTime(now + (t1 - t0) / 2);
      } catch {
        /* ağ yoksa tarayıcı saati kullanılır */
      }
    }
    sync();
    const id = setInterval(sync, 60000);
    return () => { stop = true; clearInterval(id); };
  }, []);
  return null;
}
