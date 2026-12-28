-- 0067 bilgi balonu yazıları denemeleri
\set ON_ERROR_STOP on
begin;
do $$ begin
  assert (select is_public from core.settings where key = 'text.module_fee_hint'), 'module_fee_hint herkese açık olmalı';
  assert (select area from core.settings where key = 'text.module_fee_hint') = 'general', 'alan general olmalı';
  assert api.get_public_settings() ->> 'text.module_fee_hint' like 'Açık artırmada son teklifi veren%', 'herkese açık okunmalı';
  assert api.get_public_settings() ->> 'text.vote_hint' like 'Fiyatı piyasaya göre yüksek%', 'oy metni yeni anlamda olmalı';
  assert api.get_public_settings() ->> 'text.vote_hint' like '%{esik}%', 'oy metninde {esik} olmalı';
end $$;
-- admin değiştirdiyse güncelleme ezmemeli
update core.settings set value = to_jsonb('Özel metin'::text) where key = 'text.vote_hint';
do $$ begin
  assert (select value #>> '{}' from core.settings where key='text.vote_hint') = 'Özel metin', 'özel metin korunmalı';
end $$;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0067)'; end $$;
rollback;
