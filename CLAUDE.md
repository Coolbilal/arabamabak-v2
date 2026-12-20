# arabamabak.com — proje notları (Claude için)

Kullanıcı Türkçe konuşur. Açıklamalar sade Türkçe, kod değişkenleri İngilizce olabilir. Kodlamaya geçmeden önce kural ve tasarım belgesi onaylanır; veritabanında bir şey çalıştırmadan önce dosyalar kullanıcıya gösterilir ve onayı alınır.

## Ne bu proje
Sıfırdan yazılan araç açık artırma ve ilan sitesi. Üç yüz:
1. `frontend/` Ana site (ziyaretçi ve üye). Vercel projesi `arabamabak-web`.
2. `admin/` Yönetim paneli. Vercel projesi `arabamabak-yonetim`.
3. `panel/` İş ortakları paneli (vale ve bayi, rolüne göre arayüz). Vercel projesi açılacak.
Arka uç: Supabase projesi `arabamabak-v2` (id `mlibtczxqsyqpfyolmyz`, eu-central-1). İleride iOS ve Android.

## Karar belgeleri (kaynak gerçek budur)
Belgeler claude.ai içinde Claude Doc olarak tutulur:
- Açık artırma ve para kuralları, İlan formu ve üyelik kuralları (EİDS dahil), Ekspertiz-vale-bayi ve modül anahtarları, Anasayfa-bildirim-içerik, Son plan, Veritabanı tasarımı.
Özet kurallar `docs/` altındadır.

## Mimari kurallar (bozma)
- Bakiye, teklif, durum gibi hiçbir şeye istemci doğrudan yazamaz. Yazma yalnızca `security definer` işlevlerle. İstemci yalnızca `api` şemasını çağırır.
- Para: defter mantığı, kayıtlar silinmez ve değiştirilmez, her işlemin tekil anahtarı var (çift iade olmasın), bakiye eksiye düşmez.
- Zaman: açık artırma başlangıç, bitiş ve teklif kabulü sunucu saatiyle. Bitiş uzatması YOK.
- Yönetici yetkisi veritabanında uygulanır (`core.has_permission`). İki adımlı doğrulama (aal2) olmadan yönetici sayılmaz.
- `service_role` anahtarı ve diğer gizli anahtarlar (EİDS, ödeme, SMS, e-posta) asla tarayıcıya gitmez; yalnızca sunucuda, admin panelinden girilir.
- Ücret, süre, eşik, sınır kodda değil `core.settings` tablosunda; admin değiştirir; geçmişi tutulur.
- Modüller `core.module_flags` ile kapalı başlar; ekspertiz il il `city_service_flags` ile açılır. Kapalı modül sunucuda da reddeder.
- T.C. no ve IBAN şifreli saklanır, görüntüleme kaydı tutulur. Plaka sitede metin olarak gösterilmez.
- Marka, ticari ad, model yılı EİDS'ten gelir, kullanıcı değiştiremez.
- Salise tüm sayaçlarda gösterilir; tek ortak zamanlayıcı kullanılır.

## Veritabanı çalışma düzeni
- Dosyalar `supabase/migrations/NNNN_ad.sql`, sırayla. Eski dosya değiştirilmez, yenisi eklenir.
- Her migration için `supabase/tests/NNNN_*_test.sql` yazılır.
- Yerel deneme: Postgres 16, önce `supabase/tests/00_supabase_stub.sql`, sonra migration, sonra test. (`su postgres` ile geçici küme açılır.)
- Gerçek projeye uygulama yalnızca kullanıcı onayıyla.
- GitHub'a yükleme kullanıcı tarafından GitHub Desktop ile yapılır (Claude'un yazma izni yok).

## Altyapı
- Eski sistem (referans, dokunma): repo `coolbilal/arabamabak`, Supabase `xfcxrbnnesliflwwejwh` (silme kararı kullanıcıda), Vercel projeleri duraklatıldı.
- Yeni repo: `Coolbilal/arabamabak-v2`.
- Alan adı Natro'da. EİDS için sabit IP gerekecek (Vercel sabit IP hizmeti Pro hesapta var).

## Durum
- 0001 temel yapı: gerçek Supabase projesine UYGULANDI (20 Aralık).
- 0002 coğrafya ve katalog (81 il, 973 ilçe, 82 marka, 659 model, seçenek listeleri, il bazlı ekspertiz anahtarı, araç sınıfı bazında açık artırma/ücretsiz ilan izni; ticari ikisinde de KAPALI): gerçek projeye UYGULANDI (20 Aralık, 3 parça halinde: 0002a, 0002b, 0002c; repodaki tek dosya ile aynı içerik). Güvenlik denetimi: yalnızca phone_verifications için bilinçli INFO.
- 0002b motosiklet/UTV/ATV sınıfı da kapalı (ticari gibi, admin sonradan açar).
- Sıradaki: 0003 finans (defter), 0004 ilan ve açık artırma, 0005 ekspertiz (il mesafe tablosu dahil), 0006 EİDS.
