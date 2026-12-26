import { NextResponse } from "next/server";
import { createAnonClient } from "@/lib/supabase/anon";

export const dynamic = "force-dynamic";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Reklam tıklaması: sunucu sayar (api.ad_click), sonra reklamverenin adresine yönlendirir.
// Reklam kapalı ya da süresi dolmuşsa anasayfaya döner.
export async function GET(req: Request, ctx: { params: Promise<{ id: string }> }) {
  const { id } = await ctx.params;
  let url: string | null = null;
  if (UUID.test(id)) {
    try {
      const { data, error } = await createAnonClient().rpc("ad_click", { p_id: id });
      if (!error && typeof data === "string" && data.startsWith("https://")) url = data;
    } catch {
      url = null;
    }
  }
  const res = NextResponse.redirect(url ?? new URL("/", req.url), 302);
  res.headers.set("X-Robots-Tag", "noindex, nofollow");
  res.headers.set("Cache-Control", "no-store");
  return res;
}
