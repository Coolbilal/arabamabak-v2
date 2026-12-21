"use client";
import { useSyncExternalStore } from "react";

// Tüm sayaçlar için TEK ortak zamanlayıcı (salise gösterilir).
// Saat kaynağı: sunucunun verdiği an ile tarayıcı saati arasındaki fark düzeltilir.
// Gösterim içindir; açık artırmanın gerçek bitişi ve teklif kabulü veritabanı saatiyle belirlenir.
let offset = 0;                 // sunucu saati - tarayıcı saati (ms)
let now = 0;
let timer: ReturnType<typeof setInterval> | null = null;
const listeners = new Set<() => void>();

export function setServerTime(serverNowMs: number) {
  offset = serverNowMs - Date.now();
}

function tick() {
  now = Date.now() + offset;
  listeners.forEach((l) => l());
}

function subscribe(cb: () => void) {
  listeners.add(cb);
  if (!timer) {
    tick();
    timer = setInterval(tick, 47);
  }
  return () => {
    listeners.delete(cb);
    if (listeners.size === 0 && timer) {
      clearInterval(timer);
      timer = null;
    }
  };
}

export function useNow(): number {
  return useSyncExternalStore(subscribe, () => now, () => 0);
}
