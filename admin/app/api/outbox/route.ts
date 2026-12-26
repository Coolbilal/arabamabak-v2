import { createHash, timingSafeEqual } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { runOutbox } from "@/lib/outbox/send";

// Vercel Cron her dakika bu adresi çağırır (vercel.json). Çağrı CRON_SECRET ile doğrulanır; ortam değişkeni yoksa kimse giremez.
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const digest = (s: string) => createHash("sha256").update(s).digest();

export async function GET(request: NextRequest) {
  const secret = process.env.CRON_SECRET;
  if (!secret) return NextResponse.json({ ok: false, error: "CRON_SECRET tanımlı değil" }, { status: 500 });
  const given = request.headers.get("authorization") ?? "";
  if (!timingSafeEqual(digest(given), digest(`Bearer ${secret}`))) {
    return NextResponse.json({ ok: false }, { status: 401 });
  }
  try {
    const summary = await runOutbox();
    return NextResponse.json({ ok: summary.errors.length === 0, ...summary });
  } catch (e) {
    return NextResponse.json({ ok: false, error: e instanceof Error ? e.message.slice(0, 200) : "Hata" }, { status: 500 });
  }
}
