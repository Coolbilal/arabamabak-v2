# Admin paneli: yapılacaklar kontrol listesi
Kullanıcının "MUTLAKA olacak" dediği her şey burada. Bir ekran bitince [x] yapılır, menüde `built: true` olur.

## Hazır (22 Aralık)
- [x] Giriş: kullanıcı adı + şifre + 2FA (TOTP), ilk girişte şifre değiştirme ve 2FA kurulumu, 30 dk boşta çıkış
- [x] Hesabım: şifre değiştirme, 2FA cihazı ekleme/kaldırma (son cihaz silinemez)
- [x] Panel özeti (yetkiye göre kartlar)
- [x] Personel (süper yönetici): ekle, rol/durum, şifre sıfırla, 2FA sıfırla
- [x] Roller ve yetki matrisi (alan alan: görür/düzenler/onaylar)
- [x] Ayarlar (genel düzenleyici, geçmiş): `auction.min_increment`, bloke/modül ücreti, `auction.seller_contact_visibility`, `listing.free_contact_visibility`, ekspertiz ayarları (randevu saatleri, kapasite, vale/kendi getirme anahtarı, fiyat yöntemi), `social.*` adresleri, premium ücreti ve süresi, favori limitleri, bildirim süreleri
- [x] Modül anahtarları
- [x] Denetim kaydı, zamanlanmış işler günlüğü

- [x] İlan onayı ve yönetimi (`/ilanlar`, `/ilanlar/[id]`): sekmeler ve sayaçlar, arama (ilan no, ILN, başlık, satıcı, e-posta, telefon, plaka), onayla, reddet (gerekçe, ücret iadesi), ücretsiz ilanı kaldır (ücretli açık artırma ilanı kaldırılamaz), slot ata, kontrol listesi, plaka yalnızca yönetimde ve görüntüleme denetim kaydında (0025, 23 Aralık)
- [x] Slotlar (`/slotlar`): takvim, toplu slot oluşturma, kapasite ve açık/kapalı, slot kuralları (ekle, düzenle, sil); Açık artırmalar (`/acik-artirmalar`): durum sekmeleri, 5 sn tazeleme (0025)

## Sırada (kullanıcı notları)
- [ ] İlan onay modu (`listing.approval_mode` admin/auto) ayarı için kolay anahtar; şimdilik Ayarlar ekranından değişir
- [ ] Elle slot değiştirme (`admin_change_slot`, ayar `auction.manual_slot_change` kapalı) ekranı: açık artırma satırına eklenecek
- [ ] İlan ayrıntısında fotoğraf/boya/açıklama düzeltme yok (yönetici ilanı düzenleyemez, yalnızca onay/ret/kaldır); gerekirse sonra sorulacak
- [ ] "Açık artırmaya çıkar" oyları (özellik onaylanınca): eşiğe ulaşan ücretsiz ilanları çalışan kolayca seçer, ilan sahibine "N oy aldı, açık artırmaya çıkarmak ister misiniz?" bildirimi + bağlantı gider (KULLANICI NOTU 22 Aralık)
- [ ] YETKİ AYRIMI (MUTLAKA, 22 Aralık): ücretsiz ilanlar ve açık artırma ilanları ayrı yetki alanı ve ayrı menü; her alan ayrı kişilere verilebilmeli; yeni bölümler kurulurken alan bazlı yetki gözetilecek (roller ekranına yeni alan eklenecek)
- [ ] Ekspertiz talepleri: onayla, vale/bayi ata (aracın konumuna yakın müsait vale önerisi), mesajlar (tüm kanallar), iptal/iade, tamamla, no-show
- [ ] Ekspertiz paketleri ve fiyat, fiyat yöntemi, 81 il mesafe tablosu, il anahtarları (il ancak aktif vale + bayi varsa açılır)
- [ ] TEST bayileri ve "Detaylı (TEST)" paketini gerçekleriyle değiştir/sil
- [ ] Vale ve bayi yönetimi, başvuru onayları (belge inceleme, IBAN görüntüleme kaydı)
- [ ] Bayi müsaitliği (kendi bayimiz: gün/saat/kapasite) ve vale müsaitliği
- [ ] Üyeler (durum, askıya alma), kurumsal başvuru onayı (vergi levhası, EİDS yetki, yetkili T.C. görüntüleme kaydı)
- [ ] Cüzdan ve hareketler, bakiye düzeltme, para tutarlılık raporu, finans raporları
- [ ] Mesajlar (tüm ekspertiz yazışmaları), Şikayetler (kapatma), Öneriler (veritabanı tablosu henüz yok), Sayfalar/duyurular
- [ ] Katalog: marka, model, alt model ekleme-çıkarma + toplu CSV yükleme (0015 işlevleri hazır)
- [ ] Donanım ve özellik listesi (0016 işlevleri hazır)
- [ ] Boya şeması: SVG yükleme, filigran yazısı, köşeli parça/renk göstergesi daire düzeltmesi
- [ ] Görünüm ve logo (renkler, logo dosyası yükleme, okunabilirlik denetimi `admin_set_theme`)
- [x] Sosyal medya hesapları ekranı (`/sosyal`, `social.*`, https:// adresleri; boşken alt bilgide simge yok) yazıldı 23 Aralık; Vercel'de denenecek. Yetki alanı `general` (ayarların gerçek alanı).
- [ ] EİDS: gizli anahtarlar (yalnızca ekle/sil, değer görünmez), mod, hata kodu açıklamaları, sorgu günlüğü, alt model aday kuyruğu
- [ ] Reklam alanı yönetimi (970x90 / 358x60), yasal metinler (/yasal/kosullar, /yasal/kvkk) ve sürümleri
- [ ] Vale taşıma koşulları ve sigorta/sorumluluk metni (avukattan gelecek)
- [x] İlan verme kurallarına "iletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum" onayı (0039, 26 Aralık; uygula onayı bekliyor)
- [ ] Örnek veriyi silme (`supabase/seed/ornek_veri_sil.sql`), eski Supabase projesi kararı
- [ ] Başka personelin şifresini e-postayla sıfırlama yok (e-posta sentetik); şimdilik süper yönetici geçici şifre verir

- [x] Menü ayrımı, /ucretsiz-ilanlar, /oylar, roller 9. alan (22 Aralık).
- [ ] Mevcut rollere `free_listing` yetkisi gerekiyorsa Roller ekranından verilmeli (süper roller otomatik).
- [x] Katalog ekranı (marka, model, alt model, CSV yükleme) yazıldı 23 Aralık; Vercel'de denenecek.
- [x] Donanım ve özellik listesi ekranı yazıldı 23 Aralık; Vercel'de denenecek.
- [x] Donanım şablonları (otomatik işaretle): 0028 + admin ekranı + ilan formu düğmesi yazıldı 23 Aralık; 0028 gerçek projeye UYGULANDI (23 Aralık). Kullanıcı kararı: şablon verisini kullanıcı/admin CSV ile doldurur, başlangıç verisi Claude'dan beklenmez.
- [x] Ekspertiz talepleri, Valeler, Bayiler ekranları yazıldı 23 Aralık (0030 uygulandı). Kalanlar: vale/bayi başvuru sayfası + belge Storage kovası ve belgeleri admin ekranında açma; paketler, fiyat, il anahtarları, mesafe tablosu ekranı (`/ekspertiz-ayarlari`); bayi müsaitliği; vale/bayi paneli (`panel/`); anlaşmalı firma ekleme ekranı (`admin_save_dealer`); IBAN ekleme/görüntüleme; şikayet kapatma; TEST bayi ve test paketlerinin temizlenmesi.
- [x] Ekspertiz ayarları ekranı yazıldı 23 Aralık (0031 uygulama onayı bekliyor). Kalanlar: IBAN ekleme/görüntüleme ekranı (vale/bayi), şikayet kapatma ekranı, vale aylık istatistik (`admin_valet_stats`).

- [ ] KULLANICI NOTU (25 Aralık): ÇEREZ AYARLARI admin panelinden ayarlanıp güncellenebilsin (çerez bildirimi metni, kategoriler, rıza kaydı). Sonra eklenecek (MUTLAKA).
- [ ] KULLANICI NOTU (25 Aralık): SEO AYARLARI admin panelinden ayarlanabilsin (sayfa başlığı/açıklama şablonları, Open Graph, robots, sitemap, ilan sayfası şablonları). Sonra eklenecek (MUTLAKA).
- [ ] KULLANICI NOTU (25 Aralık): Kişiye özel yetki istisnası ("rolün dışında şunu ver/al") SONRA eklenecek (şimdilik rol kopyalama yeterli).
- [ ] KULLANICI KARARI (25 Aralık): il bazlı yetki şimdilik YALNIZCA ekspertiz/vale/bayi tarafında; açık artırma, ücretsiz ilan, katalog, finans için kutucuk/il sistemi ihtiyaç olunca eklenecek.
- [x] Düğme düğme yetki + il bazlı yetki (0036, ekspertiz/vale/bayi) yazıldı 25 Aralık; gerçek projeye uygulama onay bekliyor. Kalan: açık artırma / ücretsiz ilan / katalog / finans için aynı kutucuk sistemi (ihtiyaç olunca), kişiye özel istisna, sekme sayaçlarının il kısıtına göre süzülmesi.
- [x] Finans yönetimi (0037) yazıldı ve gerçek projeye UYGULANDI 25 Aralık.
- [ ] Finans: `/cuzdanlar` (üye cüzdanı arama, hareketler, `admin_adjust_wallet` ekranı; eylem `finance.wallet.adjust` hazır) yazılacak.
- [ ] Finans: dekont dosyasına doğrudan kova erişimi yetkili kişi için açık (indirme kaydı yalnızca arayüzden yazılır); gerekirse yalnızca imzalı bağlantı sunucu işlevinden verilecek şekilde sıkılaştırılır.
- [ ] Finans: kart ödemesi sağlayıcısı seçilince güvence kartla ödemesi ve günlük rapora kart satırı eklenecek.

- [x] YAZILDI (0039 + /sozlesmeler, uygula onayı bekliyor): MUTLAKA (kullanıcı notu 26 Aralık): Metinler ve sözleşmeler ekranı: satış sözleşmesi, üyelik sözleşmesi, KVKK ve ekspertiz sonuç metinleri (örn. "uyumlu" sonucu mesajı) adminden düzenlenebilsin; sürüm takibi ve yeniden onay mevcut `legal.*` yapısıyla uyumlu olsun.

- KULLANICI İSTEKLERİ (26 Aralık, tasarım onayı bekliyor): (1) Metinler ve sözleşmeler (kutucuk + oku bağlantısı, sürüm), (2) ilan iletişim yayın onayı kutucuğu (onaysız ilerlenmez), (3) üye onayı otomatik, bayi onayı admin elle (evrak, EİDS, yetki belgesi), (4) üye para iadesi talebi + finans iade ekranı (bakiye düzeltme gerekmez), (5) Görünüm ve logo: renk seçici + sayfa sayfa ayar, (6) EİDS sonra.

- KULLANICI KARARLARI (26 Aralık, 02:16): (a) Kurumsal hesap: EİDS sorgusuna düşer; EİDS doğrulaması kurumsala da uygulanır, başarılı olursa EİDS yetki belgesi doğrulaması e-posta onayıyla halledilir (EİDS aşamasında kurulacak; admin elle evrak denetimi yine olur mu, EİDS aşamasında teyit edilecek). (b) Sözleşme içeriği hem yazı hem PDF (yapıldı). (c) Para iadesi ilk sürümde YALNIZCA IBAN'a, kart sağlayıcısı seçilince karta; en az tutar ve aylık talep sayısı adminden. (d) Çalışma sırası: 1) sözleşmeler + iletişim onayı (YAZILDI), 2) görünüm ve logo ekranı, 3) para iadesi, 4) kurumsal başvurular ve üyeler ekranı.
- YAPILACAK (sözleşmeler sonrası): üye olma formunda terms/kvkk dışındaki sözleşmeler için kutucuk yok (yalnızca terms ve kvkk eski yoldan işlenir); açık artırma/ekspertiz/cüzdan kapıları sunucuda tetikleyiciyle, vale/bayi başvuru kabulü yalnızca tarayıcıda (anonim).
- [x] Bilgi sayfaları ve alt bilgi menüsü (açılır alt başlıklar, pencerede açılma, yönetilebilir alt bilgi): kod yazıldı, 0040 "uygula" onayı bekliyor (26 Aralık). İçerikleri (Açık artırma nasıl işler, Ücretler, SSS, Premium, Hakkımızda, İletişim, Çerez politikası) kullanıcı admin ekranından girecek.
- [x] ÜYE ASKIYA ALMA: 0048 ile tasarlandı ve yazıldı (uygulanmayı bekliyor); kalanlar: askı bildirimi e-posta/SMS (kuyruk açılınca `account` olayı), iptal edilen ücretli açık artırmada ilan ücreti iadesi kararı (finans), askı kalkınca ilanları geri açma gerekirse.
- [ ] E-POSTA/SMS GÖNDERİMİ: 0049 + gönderen sunucu yazıldı (uygulanmayı bekliyor). Kalanlar: Vercel'e `SUPABASE_SERVICE_ROLE_KEY` ve `CRON_SECRET` girmek, İleti Merkezi ve Resend hesapları (şirket kurulunca), anahtarları Sağlayıcılar sekmesine girmek, deneme mesajı, olayları tek tek açmak; ticari sayılabilecek olaylar için avukata sormak (İYS); SMS ile telefon doğrulama; gerekirse Netgsm bağdaştırıcısı.
- E-POSTA/SMS MESAJ ŞABLONLARI (26 Aralık, kullanıcı kararı: üyelik ekranlarından sonra): olay başına düzenlenebilir konu/metin/SMS metni, değişkenler, önizleme.
- Yayına alma ve alan adı rehberi YAZILDI (26 Aralık). Sıradaki: SEO ayarları, Çerez ayarları, Reklam alanı (970x90 / 358x60), Cüzdanlar ve hareketler.
- SEO ayarları YAZILDI (26 Aralık, 0050 onay bekliyor). Sıradaki: Çerez ayarları (Analytics kodu çerez onayına bağlanacak), Reklam alanı (970x90 / 358x60), Cüzdanlar ve hareketler.
- Çerez ayarları YAZILDI (26 Aralık, 0051 onay bekliyor): şerit, tercih penceresi, Analytics yükleyici, onay kaydı, istatistik, çerez listesi, rehber. Kalanlar: çerez politikası metnini yazmak (Metinler ve sözleşmeler > Çerez politikası), Analytics hesabı açıp ölçüm kimliğini girmek (site açılınca), avukata sorular (Rehber sekmesinin sonunda), reklam/pazarlama çerezi eklenirse yeni kategori. Sıradaki: Reklam alanı (970x90 / 358x60), Cüzdanlar ve hareketler.
- Çerez şeridi renkleri YAZILDI (26 Aralık, 0052 onay bekliyor): admin Çerez ayarları > Renkler sekmesi. Sıradaki: Reklam alanı (970x90 / 358x60), Cüzdanlar ve hareketler.
- Reklam alanları (0053): uygulandıktan sonra ilk reklamı ekleyip sitede görünümü denenecek; gösterim sayısı bilerek YOK (kullanıcı kararı); reklam görsellerinin sahipsiz dosya temizliği yok.
- Düğme düğme yetki (0056, 27 Aralık): açık artırma, ücretsiz ilan, katalog ve ayarlar alanı kutucuklu; canlıya uygulandıktan sonra roller ekranında mevcut rollerin kutucukları gözden geçirilecek. Üyeler, reklamlar ve genel alan 0058 ile kutucuklu oldu (28 Aralık'a kadar canlıya uygulanınca roller ekranında gözden geçir); yalnızca içerik (content) alanı eski seviye sisteminde (ekranı yok). Kişiye özel istisna sonra.
- AÇIK ARTIRMA İLETİŞİMİNE "BAŞTAN GÖRÜNSÜN" SEÇENEĞİ (27 Aralık, KULLANICI KARARI, kodlanmadı): `auction.seller_contact_visibility` ayarına yeni değer eklenecek (satıştan önce de görünür; herkes ya da yalnızca üyeler). VARSAYILAN KAPALI KALIR (şimdiki gibi: satış sonrası kazanana). Amaç: mağaza (Apple/Google) iletişimin gizlenmesine itiraz ederse adminden açabilmek. Dikkat: açılırsa alıcı satıcıyı arayıp açık artırmayı atlayabilir, aracılık hizmet bedeli düşer. Küçük iş (migration + `get_listing_contact`/`my_auction_result` + web ve mobil).
- "MODÜL ÜCRETİ" ADI DEĞİŞİYOR (27 Aralık, KULLANICI KARARI, kodlanmadı): yeni ad "Araç alım satımında online teklif modülü ile aracılık hizmet bedeli kesintisi". Sistem aynı kalır, iç ayar adı `auction.module_fee` kalır. Yeni ad adminden düzenlenebilir metin (`text.*`) olsun. Değişecek yerler: web, mobil, admin, Masaya otur onay kutusu ve balonu, açık artırma kuralları sözleşmesi, bildirim ve cüzdan hareket açıklamaları (migration).
- MAĞAZA HAZIRLIĞI (27 Aralık, araştırıldı): mobilde hesap silme (Apple 5.1.1(v)), ilan şikayet etme ve kullanıcı engelleme (Apple 1.2), gizlilik politikası ve Google Veri Güvenliği formu; KARAR (27 Aralık 22:46): premium ve paket satışı DAHİL webdeki her şey uygulamada da olacak, yapı bozulmaz; ret gelirse hakem notuna göre düzeltilir, gerekirse yalnızca adlar değişir; ödeme ve aracılık metni mağazaya göndermeden önce avukata gösterilecek. "Modül ücreti" kelimesinin yasaklı olduğu kural bulunamadı; Apple 3.1.1 "özellik açma" riski nedeniyle ad değişiyor.
- MAĞAZA ZORUNLU ÖZELLİKLERİ (27 Aralık 22:55, kullanıcı cevapları, kodlanmadı): hesap silme (açık iş varsa silinmez; kişisel bilgi silinir, kayıtlar "Silinmiş üye"; 7 gün vazgeçme), ilan şikayeti (girişli üye, nedenler listesi, admin ayrı sekme, kendiliğinden gizlenmez), kullanıcı engelleme (yalnızca mesajlaşma ve listeler; açık artırma teklifleri etkilenmez), gizlilik politikası bağlantısı. Admin ekranı: şikayetler sekmesi (kutucuklu yetki).

- (27 Aralık) 0059 uygulanınca: admin `/sikayetler` ekranı (İlan şikayetleri + Hesap silme istekleri sekmeleri; kutucuklar `users.report.decide`, `users.deletion.cancel`), `recordlabels.ts` içine iş adı `account_deletion` ve işlem kodları (`member.account_deleted`, `member.deletion_requested`, `member.deletion_cancelled`, `listing_report.decide`), expertise.file_deletions kuyruğunu işleyen sunucu işi (silinen kurumsal belgeler kovadan gerçekten silinsin).
