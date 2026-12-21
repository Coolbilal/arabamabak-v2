"use client";
import { useNow } from "./ticker";

function pad(n: number) { return String(Math.floor(n)).padStart(2, "0"); }

// Kalan süre: SS:DD:SS.salise
export default function Countdown({ endsAt }: { endsAt: string }) {
  const now = useNow();
  if (now === 0) return <span className="tm num" suppressHydrationWarning>--:--:--.--</span>;
  const ms = Math.max(0, new Date(endsAt).getTime() - now);
  const s = ms / 1000;
  const text = `${pad(s / 3600)}:${pad((s % 3600) / 60)}:${pad(s % 60)}.${pad((s % 1) * 100)}`;
  return <span className="tm num" aria-label="Kalan süre" suppressHydrationWarning>{text}</span>;
}
