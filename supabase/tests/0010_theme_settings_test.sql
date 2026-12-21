-- 0010 Görünüm ayarları için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','u1@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Varsayılanlar yerinde ve herkese açık okunur
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t jsonb; begin
  t := api.get_theme();
  assert (select count(*) from jsonb_object_keys(t)) = 14, 'on dört görünüm ayarı olmalı';
  assert t ->> 'accent' = '#FFE600' and t ->> 'navy' = '#14295A' and t ->> 'logo_url' = '', 'varsayılanlar yanlış';
  begin perform api.admin_set_theme('{"accent":"#FFD400"}'); raise exception 'anonim görünüm değiştirdi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_reset_theme(); raise exception 'anonim görünümü sıfırladı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_theme_history(10); raise exception 'anonim geçmişi okudu';
  exception when insufficient_privilege then null; end;
  begin perform core._contrast('#000000', '#FFFFFF'); raise exception 'anonim iç işlevi çağırdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Yönetici olmayan değiştiremez; aal1 (iki adımsız) yönetici de değiştiremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_set_theme('{"accent":"#FFD400"}'); raise exception 'yetkisiz görünüm değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_set_theme('{"accent":"#FFD400"}'); raise exception 'iki adımsız doğrulama olmadan değişti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Yönetici değiştirir; geçmiş ve denetim yazılır; küçük harf büyütülür; değişmeyen yazılmaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare t jsonb; n0 int; begin
  t := api.admin_set_theme('{"accent":"#ffd400","logo_url":"https://example.com/logo.png"}');
  assert t ->> 'accent' = '#FFD400', 'renk büyük harfe çevrilmeli';
  assert t ->> 'logo_url' = 'https://example.com/logo.png';
  assert api.get_theme() ->> 'accent' = '#FFD400';
  assert (select count(*) from core.settings_history where key in ('theme.accent', 'theme.logo_url')) = 2, 'geçmiş yazılmalı';
  assert (select count(*) from core.audit_log where action = 'setting.update' and entity_id = 'theme.accent') = 1, 'denetim yazılmalı';
  select count(*) into n0 from core.settings_history where key like 'theme.%';
  perform api.admin_set_theme('{"accent":"#FFD400"}');   -- aynı değer
  assert (select count(*) from core.settings_history where key like 'theme.%') = n0, 'değişmeyen ayar geçmişe yazılmamalı';
  -- yerel (kendi sitemizdeki) logo adresi de olur, boşaltma da olur
  perform api.admin_set_theme('{"logo_url":"/brand/logo.png"}');
  perform api.admin_set_theme('{"logo_url":""}');
  assert api.get_theme() ->> 'logo_url' = '';
end $$;

-- 4) Geçersiz girişler reddedilir
do $$ begin
  begin perform api.admin_set_theme('{"accent":"sari"}'); raise exception 'geçersiz renk kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"accent":"#FFF"}'); raise exception 'kısa renk kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"baska":"#FFFFFF"}'); raise exception 'bilinmeyen anahtar kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"accent":5}'); raise exception 'sayı kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{}'); raise exception 'boş istek kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('[]'); raise exception 'dizi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"logo_url":"javascript:alert(1)"}'); raise exception 'tehlikeli logo adresi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"logo_url":"http://example.com/a.png"}'); raise exception 'https olmayan adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"logo_url":"https://x.com/a b.png"}'); raise exception 'boşluklu adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"logo_url":"//evil.com/a.png"}'); raise exception 'protokolsüz dış adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"logo_url":"https://x.com/a\"onerror=\"x"}'); raise exception 'tırnaklı adres kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;

-- 5) Okunabilirlik koruması
do $$ begin
  begin perform api.admin_set_theme('{"header_text":"#FFFFFF"}'); raise exception 'beyaz zeminde beyaz yazı kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"table_head":"#14295A"}'); raise exception 'aynı renkli tablo başlığı kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"navy":"#FFFF99"}'); raise exception 'beyaz yazıyla okunmayan lacivert kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"live_btn":"#EEEEEE"}'); raise exception 'okunmayan düğme rengi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"accent":"#222222"}'); raise exception 'koyu yazıyla okunmayan vurgu kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"footer_bg":"#FFFFFF"}'); raise exception 'beyaz alt bilgi kabul edildi';
  exception when invalid_parameter_value then null; end;
  -- ikisi birlikte değişirse eşleşme yeni değerlerle bakılır: koyu zemin + açık yazı olur
  perform api.admin_set_theme('{"header_bg":"#111111","header_text":"#FFFFFF"}');
  assert api.get_theme() ->> 'header_bg' = '#111111';
  -- reddedilen istekte hiçbir şey yarım kalmaz
  begin perform api.admin_set_theme('{"page_bg":"#EEEEEE","navy":"#FFFF99"}'); raise exception 'yarım kayıt';
  exception when invalid_parameter_value then null; end;
  assert api.get_theme() ->> 'page_bg' = '#F7F7F5', 'reddedilen istek ayarı yarım değiştirdi';
end $$;

-- 6) Geçmiş okunur, sıfırlama çalışır
do $$ declare h jsonb; t jsonb; begin
  h := api.admin_theme_history(100);
  assert jsonb_array_length(h) >= 5, 'geçmiş listelenmeli';
  assert (h -> 0 ->> 'setting') is not null and (h -> 0 ->> 'changed_at') is not null;
  assert jsonb_array_length(api.admin_theme_history(2)) = 2, 'sınır uygulanmalı';
  t := api.admin_reset_theme();
  assert t ->> 'header_bg' = '#FFFFFF' and t ->> 'accent' = '#FFE600';
end $$;
reset role;

-- 7) Genel kontroller
do $$ begin
  assert (select count(*) from core.settings where key like 'theme.%' and is_public and value_type = 'text') = 14;
  assert (select count(*) from finance.reconcile()) = 0;
  -- varsayılanlar kendi okunabilirlik denetiminden geçer
  perform core._theme_check(core._theme_defaults());
  assert core._theme() = core._theme_defaults(), 'sıfırlamadan sonra ayarlar varsayılanlara eşit olmalı';
  raise notice 'TÜM DENEMELER GEÇTİ (0010)';
end $$;
rollback;
