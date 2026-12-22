import { createBrowserClient } from "@supabase/ssr";

// Tarayıcı istemcisi: yalnızca herkese açık anahtar. Yetki denetimi veritabanındadır (aal2 + rol yetkisi).
export function createBrowserSupabase() {
  return createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    { db: { schema: "api" } },
  );
}
export type Sb = ReturnType<typeof createBrowserSupabase>;
