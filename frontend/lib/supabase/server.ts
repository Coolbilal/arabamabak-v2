import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";

// Üye oturumu gerektiren sunucu işleri için (çerezden okur).
export async function createServerSupabase() {
  const cookieStore = await cookies();
  return createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    {
      db: { schema: "api" },
      cookies: {
        getAll: () => cookieStore.getAll(),
        setAll: (list) => {
          try {
            list.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
          } catch {
            // Sunucu bileşeninde çerez yazılamaz; yenileme proxy.ts'te yapılır.
          }
        },
      },
    },
  );
}
