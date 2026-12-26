import { cache } from "react";
import { createAnonClient } from "@/lib/supabase/anon";
import { COOKIE_DEFAULT, parseCookieCfg, type CookieCfg } from "@/lib/cookies";

// Sunucuda çerez ayarlarını okur. Ayar yoksa (0051 uygulanmamış) ya da hata olursa şerit KAPALI sayılır.
export const getCookieCfg = cache(async (): Promise<CookieCfg> => {
  try {
    const { data, error } = await createAnonClient().rpc("get_public_settings");
    if (error || !data || typeof data !== "object") return COOKIE_DEFAULT;
    return parseCookieCfg(data as Record<string, unknown>);
  } catch {
    return COOKIE_DEFAULT;
  }
});
