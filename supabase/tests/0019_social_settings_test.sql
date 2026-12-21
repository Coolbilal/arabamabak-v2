-- 0019 sosyal medya ayarları denemeleri
\set ON_ERROR_STOP on
begin;
do $$ begin
  assert (select count(*) from core.settings where key like 'social.%' and is_public) = 8, '8 herkese açık sosyal ayar olmalı';
  assert (select value #>> '{}' from core.settings where key = 'social.facebook') = '', 'başlangıçta boş';
  update core.settings set value = '"https://www.facebook.com/arabamabak"' where key = 'social.facebook';
  update core.settings set value = '""' where key = 'social.facebook';
  begin update core.settings set value = '"http://facebook.com/x"' where key = 'social.facebook'; raise exception 'http kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"javascript:alert(1)"' where key = 'social.x'; raise exception 'javascript kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"https://a.com/x y"' where key = 'social.x'; raise exception 'boşluklu adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '123' where key = 'social.x'; raise exception 'sayı kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"https://instagram.com/arabamabak"' where key = 'social.instagram';
  assert api.get_public_settings() ->> 'social.instagram' = 'https://instagram.com/arabamabak', 'herkese açık okunmalı';
end $$;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0019)'; end $$;
rollback;
