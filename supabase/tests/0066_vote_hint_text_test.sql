-- 0066 oy düğmesi bilgilendirme yazısı denemeleri
\set ON_ERROR_STOP on
begin;
do $$ begin
  assert (select is_public from core.settings where key = 'text.vote_hint'), 'herkese açık olmalı';
  assert (select area from core.settings where key = 'text.vote_hint') = 'general', 'alan general olmalı';
  assert (select value #>> '{}' from core.settings where key = 'text.vote_hint') like '%{esik}%', 'başlangıç metninde {esik} olmalı';
  assert api.get_public_settings() ->> 'text.vote_hint' like 'İlan {esik} oya ulaşırsa%', 'herkese açık okunmalı';
end $$;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0066)'; end $$;
rollback;
