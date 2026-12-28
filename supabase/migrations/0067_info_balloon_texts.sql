-- 0067 Bilgi balonu yazıları adminden düzenlenir
-- 1) Oy düğmesi balonu: sabit "Bu ilanı beğeniyorsan oy ver." başı koddan kalkar; balonda yalnızca text.vote_hint görünür.
--    Başlangıç metni (hâlâ 0066'daki ilk metinse) doğru anlama göre güncellenir; admin değiştirdiyse DOKUNULMAZ.
-- 2) Masa balonu: yeni text.module_fee_hint (Masaya otur kutusundaki modül ücreti açıklaması).
-- Yalnızca ayar satırları; tablo yapısına, işlevlere ve diğer veriye dokunmaz.
-- Admin: Metinler ve sözleşmeler > Kısa metinler. Metinde {esik} yazılırsa oy eşiği sayısıyla değişir.
update core.settings
   set value = to_jsonb('Fiyatı piyasaya göre yüksek buluyorsan oy ver. İlan {esik} oya ulaşırsa sahibine "açık artırmaya çıkarmak ister misin?" önerisi gider; açık artırmada fiyat teklifler ile belirlenir. Karar ilan sahibinindir. Her üye bir ilana bir oy verebilir.'::text),
       description = 'Ücretsiz ilanda "Açık artırmaya çıkar, oy ver" düğmesinin (i) balonu. Tüm yazıyı buradan düzenlersin. {esik} yazılırsa oy eşiği sayısıyla değişir.'
 where key = 'text.vote_hint'
   and value #>> '{}' = 'İlan {esik} oya ulaşırsa sahibine "açık artırmaya çıkarmak ister misin?" önerisi gider. Karar ilan sahibinindir. Her üye bir ilana bir oy verebilir.';

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('text.module_fee_hint',
   to_jsonb('Açık artırmada son teklifi veren, yani kazanan kişi, modül ücretini ödemeyi kabul eder. Son teklifi veren siz değilseniz blokeniz çözülür, paranız cüzdanınızda kalır.'::text),
   'text', 'general', true,
   'Açık artırma masasında "Masaya otur" kutusundaki modül ücreti (i) balonu. Tüm yazıyı buradan düzenlersin.')
on conflict (key) do nothing;
