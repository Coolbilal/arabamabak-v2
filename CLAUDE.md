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
- 0003 finans (cüzdan, defter, bloke, ödeme, cüzdan hareketleri, test ödemesi, günlük tutarlılık kontrolü, işlev erişimi sıkılaştırması): gerçek projeye UYGULANDI (21 Aralık, 3 parça: 0003a, 0003b, 0003c; repodaki tek dosya ile aynı içerik). Güvenlik denetimi temiz. Günlük tutarlılık işi (pg_cron) zamanlanmış işler aşamasında bağlanacak.
- 0004 ilanlar (ilan taslağı, araç bilgisi, gizli plaka, boya parçaları, fotoğraf, ekspertiz raporu, ücretsiz ve açık artırma ilanı, onay modu, limitler, ilan listesi ve ayrıntı işlevleri; kapalı araç sınıfı ve kapalı modül reddedilir): gerçek projeye UYGULANDI (21 Aralık, 4 parça: 0004a tablolar, 0004b taslak işlevleri, 0004c gönderme ve admin, 0004d okuma, RLS, yetkiler; repodaki tek dosya ile aynı içerik). Güvenlik denetimi temiz.
  Kararlar: bloke tutarı herkes için sabit (auction.block_amount), modül ücreti bloke kadar (auction.module_fee), ikisi de adminden; bireysel üye son 12 ayda 3 ücretsiz ilan; ilanı kaldırıp yenisini verebilir, yeni ilan sıradaki hakkı kullanır, kaldırılan hak geri gelmez (aynı anda 1 yayında); `api.my_listing_quota()` kalan hakkı gösterir; fotoğraf en az 5 (`listing.min_photos`), en çok `listing.max_photos`=40; açık artırma ilanı sınırsız.
- 0005 açık artırma motoru (slot, slot kuralı, masa, teklif, sahip onayı, satış kaydı, zamanlanmış iş `auction.run_lifecycle()`): gerçek projeye UYGULANDI (21 Aralık, 6 parça: 0005a tablolar, 0005b iç işlevler, 0005c üye işlevleri, 0005d okuma ve slot yönetimi, 0005e atama, öneri, RLS, yetkiler, 0005f yardımcı işlev arama yolu; repodaki tek dosya ile aynı içerik). Güvenlik denetimi temiz. Zamanlanmış iş henüz bağlı değil: açık artırmalar `auction.run_lifecycle()` çalışmadan kendiliğinden bitmez.
  Kararlar: masa kişi sayısı sınırsız; açılış fiyatı = ilan fiyatı, artış tek sabit tutar (`auction.min_increment`=500); teklifsiz biten ilan PASİFE düşer, admin yeni (ileri) slot atayınca yeniden yayına girer; yönetici ücretli açık artırma ilanını KALDIRAMAZ (ücretsiz ilanı kaldırabilir); açılış fiyatı önerisi `api.suggest_opening_price` (satılmış benzer araçlardan, ayarlar `auction.suggest_*`, en az 3 satış); sahip reddi cezasız, sadece kayıt (ret sayısı `auctions.status='owner_rejected'` ile sayılır); onay süresi `auction.owner_confirm_minutes`=5, dolunca sistem onaylar; elle slot değiştirme `auction.manual_slot_change` (kapalı). Zamanlanmış iş (pg_cron) henüz bağlanmadı.
- 0006 kurumsal üye, paketler, premium: gerçek projeye UYGULANDI (21 Aralık, 5 parça: 0006a tablolar, 0006b işlevler, 0006c ilan gönderme ve hak sayacı, 0006d liste/vitrin okuma, 0006e RLS ve yetkiler; repodaki tek dosya ile aynı içerik). Güvenlik denetimi temiz, tutarlılık kontrolü 0 sorun, paketler kapalı (admin açar), modüller kapalı: kurumsal hesap tek kişi (yetkili), admin belgeleri (vergi levhası, EİDS yetki) inceleyip onaylar; yetkili T.C. Vault anahtarıyla şifreli, görüntüleme kaydı; teklif listesinde firma kısa adı; aynı T.C.'li hesaplar birbirinin masasına oturamaz. 3 paket yuvası (admin tanımlar, kapalı başlar): fiyat, süre (ay), aylık ücretsiz ilan, aylık açık artırma ilanı, aylık premium; aylık sayaç takvim ayı (İstanbul), paket hakkı önce kullanılır, yıllık hakkı tüketmez; paket hakkıyla açık artırma ilan ücreti alınmaz. Kurumsal yıllık ücretsiz ilan = 3. Premium: vitrin, rozet, listede üstte; `premium.duration_days`=7, `premium.fee`=0 (belirlenmedi); `api.make_premium`, `api.list_premium_listings`, `api.buy_package`, `api.my_package_status`.
- 0007 ekspertiz, vale, bayi (UYGULANDI, 21 Aralık, 4 parça: 0007a tablolar ve yardımcılar, 0007b üye ve başvuru işlevleri, 0007c vale/bayi/admin akışı, 0007d admin ayarları, RLS, yetkiler; repodaki tek dosya ile aynı içerik. Güvenlik denetimi temiz; expertise.file_deletions için bilinçli INFO: yalnızca sunucu okur. 3240 mesafe, Standart paket fiyatı 0, tutarlılık 0 sorun, modüller kapalı): ekspertiz paketleri (ad, açıklama, fiyat; admin düzenler; Standart paket her zaman var, seçim yoksa o uygulanır; kullanıcı tek "hizmet bedeli" görür, vale/bayi kalemleri görünmez); fiyat yöntemi admin ayarı `expertise.pricing_mode` = flat (yalnızca paket fiyatı) ya da distance (paket fiyatı + ceil(km / `distance_band_km`) x `distance_band_fee`); mesafe = formdaki aracın ili ile bayinin ili (üyenin kayıt adresi değil), 81 il mesafe tablosu `expertise.city_distances` adminden düzenlenir (ilk değerler yaklaşık); franchise bayi işi reddedemez, vale reddedebilir (ret kayıtlı); teslim alındıktan sonra iptalde `expertise.cancel_deduct_percent` kesilir; talep kodu EKS-XXXXXX ve ilan numarası `auction.listings.public_code` ILN-XXXXXX rastgele; vale/bayi başvurusu anonim, admin onaylar, hesap sunucuda açılır ve `expertise.activate_valet/activate_dealer` (service_role) ile bağlanır; reddedilen belgeler `expertise.file_deletions` kuyruğuna girer (sunucu siler); IBAN şifreli, görüntüleme kayıtlı; il ancak aktif vale ve aktif bayi varsa açılır; talep akışı pending_approval, approved, assigned, accepted, picked_up, inspecting, report_uploaded, valet_done, completed, cancelled.
- 0008 zamanlanmış işler (UYGULANDI, 21 Aralık, tek parça; pg_cron kuruldu, 4 iş aktif: ab_lifecycle, ab_expire_listings, ab_reconcile, ab_cleanup; güvenlik denetimi temiz; ilk tutarlılık kontrolü 0 sorun): pg_cron ile her dakika `auction.run_lifecycle()`, 5 dakikada bir `auction.expire_listings()`, her gün 03:00 İstanbul para tutarlılık kontrolü, 03:30 eski kayıt temizliği; sarmalayıcılar `core.cron_*`, sonuçlar `core.job_log` (admin görür; hata olursa ok=false). Yerelde pg_cron yok, zamanlama bloğu orada atlanır. Artık açık artırmalar kendiliğinden başlar ve biter.
- 0009 EİDS veritabanı tarafı (HAZIR, yerelde test geçti, gerçek projeye HENÜZ UYGULANMADI; onay bekliyor): gizli anahtarlar (firma kodu, Basic Auth) `eids.secrets` içinde şifreli, admin yalnızca ekler/siler ve 'tanımlı' görür, değeri yalnızca sunucu (`eids.get_secret`, service_role) okur; ayarlar `eids.enabled/return_url/server_ips/max_retries/retry_delay_seconds/rate_limit_per_minute/bidder_verification_required`; `eids.identities` (kullanıcı kodu; bir kod = tek BİREYSEL hesap, kurumsal yetkili kendi şahıs hesabıyla eşleşebilir, hesap başka kişiye geçemez); `eids.queries` (silinmez, plaka açık değil hmac özeti), `eids.error_codes` (admin düzenler; Bakanlık kodlarının gerçek anlamları sonradan girilecek), `eids.queue` (yeniden deneme), `eids.service_health`; sunucu işlevleri `eids.record_user_identity`, `eids.record_vehicle_result` (katalog eşleşmezse reddeder, ham ad saklanır), `eids.log_query`, `eids.set_health`, `eids.queue_*`; canlı modda servis kapalı/sağlıksızsa YALNIZCA yeni ilan taslağı açılamaz (trigger), mevcut ilan ve açık artırmalar sürer; teklif veren kapısı `eids.bidder_verification_required` (kapalı başlar, masaya oturmada trigger); test modunda `api.verify_identity_test()`; ilan 1 ay yayında kalır, `auction.vehicles.eids_authorized_until` yetki bitişini tutar, yenileme işlevi henüz yok. Bakanlığa istek atan sunucu kodu, e-Devlet yönlendirmesi ve sabit IP çözümü site kodu aşamasında.
- Sıradaki: tasarım örnekleri ve site kodu (EİDS sunucu kodu dahil).
