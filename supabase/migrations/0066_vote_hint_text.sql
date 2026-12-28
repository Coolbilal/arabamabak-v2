-- 0066 Oy düğmesi bilgilendirme yazısı (adminden düzenlenir)
-- "Açık artırmaya çıkar, oy ver" düğmesinin yanındaki/altındaki açıklama artık kısa metin ayarıdır.
-- Yalnızca bir ayar satırı ekler; tablo yapısına, işlevlere ve mevcut veriye dokunmaz.
-- Admin: Metinler ve sözleşmeler > Kısa metinler (text.* ayarları o ekranda kendiliğinden listelenir).
-- Metinde {esik} yazılırsa site ve uygulama onu güncel oy eşiğiyle (vote.threshold) değiştirir.
-- Başlangıç değeri bugünkü sabit cümlenin aynısıdır: uygulayınca hiçbir şey değişmez.
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('text.vote_hint',
   to_jsonb('İlan {esik} oya ulaşırsa sahibine "açık artırmaya çıkarmak ister misin?" önerisi gider. Karar ilan sahibinindir. Her üye bir ilana bir oy verebilir.'::text),
   'text', 'general', true,
   'Ücretsiz ilanda "Açık artırmaya çıkar, oy ver" düğmesinin açıklaması. {esik} yazılırsa oy eşiği sayısıyla değişir.')
on conflict (key) do nothing;
