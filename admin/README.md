# admin: yönetim paneli (arabamabak-yonetim)

Next.js 16 + TypeScript. Yalnızca `api` işlevlerini çağırır; gizli anahtar yok.
Giriş: kullanıcı adı + şifre + 2 adımlı doğrulama (doğrulayıcı uygulama). Yetki denetimi veritabanındadır.

## Vercel
- Proje: `arabamabak-yonetim`, Root Directory: `admin`, framework Next.js.
- Ortam değişkenleri: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` (frontend ile aynı değerler).
- Supabase > Authentication > URL Configuration: yönetim adresi Redirect URLs listesine eklenir.

## Menü
`lib/admin/menu.ts` tek yerde. `built: false` kalemler menüde görünmez; ekran yazıldıkça `true` yapılır.
Tamamlanacaklar listesi: `YAPILACAKLAR.md`.
