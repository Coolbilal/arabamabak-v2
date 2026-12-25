# panel/ — İş ortakları paneli (vale ve bayi)

Next.js (Vercel projesi: `arabamabak-panel`, Root Directory `panel`). Aynı Supabase projesi; yalnızca `api` işlevleri çağrılır.

- Giriş: kullanıcı adı + şifre (e-posta `<kullanıcı adı>@panel.arabamabak.invalid`); ilk girişte şifre değişimi (`api.partner_password_changed`). 2FA zorunlu değil.
- Hesabı yönetim açar (Valeler / Bayiler ekranı: kullanıcı adı + geçici şifre).
- Vale: iş kabul/ret, Araç Durum Formu + ıslak imzalı form fotoğrafı, teslim alma fotoğrafları, ekspertiz başladı, (anlaşmalı firmada) sonuç + rapor, geri teslim fotoğrafları, iş tamamlama.
- Franchise bayi: kendi getirilen araçlar (form, teslim alma), ekspertiz, sonuç + rapor PDF, aracı teslim.
- Ortam değişkenleri: `.env.example` (yalnızca herkese açık değerler).
- Eksik: bayi müsaitliği (gün/saat) ayarı, vale başvuru sayfası.
