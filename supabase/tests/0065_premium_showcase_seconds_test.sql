-- 0065 premium vitrin kayma süresi denemeleri
\set ON_ERROR_STOP on
begin;
do $$ begin
  assert (select value #>> '{}' from core.settings where key = 'premium.showcase_seconds') = '4', 'başlangıç 4';
  assert (select is_public from core.settings where key = 'premium.showcase_seconds'), 'herkese açık olmalı';
  assert api.get_public_settings() ->> 'premium.showcase_seconds' = '4', 'herkese açık okunmalı';
  update core.settings set value = '8' where key = 'premium.showcase_seconds';
  update core.settings set value = '2' where key = 'premium.showcase_seconds';
  update core.settings set value = '30' where key = 'premium.showcase_seconds';
  begin update core.settings set value = '1' where key = 'premium.showcase_seconds'; raise exception 'az kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '31' where key = 'premium.showcase_seconds'; raise exception 'çok kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '4.5' where key = 'premium.showcase_seconds'; raise exception 'ondalık kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"5"' where key = 'premium.showcase_seconds'; raise exception 'metin kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '4' where key = 'premium.showcase_seconds';
  -- başka ayarlar etkilenmez
  update core.settings set value = '7' where key = 'premium.duration_days';
end $$;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0065)'; end $$;
rollback;
