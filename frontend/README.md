# frontend (arabamabak.com ana site)

Next.js 16 (App Router) + TypeScript. Vercel projesi: `arabamabak-web` (Root Directory: `frontend`).

- Veri yalnızca Supabase `api` şemasındaki işlevlerden gelir (`lib/api`). Mobil uygulamalar (iOS/Android) aynı işlevleri çağıracak.
- Renkler `api.get_theme()` ile gelir, CSS değişkeni olarak uygulanır (`lib/theme.ts`).
- Ortam değişkenleri: `.env.example` dosyasına bakın. Gizli anahtar kullanılmaz.
