import { createBrowserClient } from "@supabase/ssr";

// Tarayıcı istemcisi: yalnızca herkese açık anahtar. Yazma işlemleri yalnızca api işlevleriyle yapılır.
export function createBrowserSupabase() {
  return createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    { db: { schema: "api" } },
  );
}
