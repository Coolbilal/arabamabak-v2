-- 0052 çerez şeridi renkleri denemeleri (0001-0052 zincirinden sonra)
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

-- 1) Başlangıç değerleri bugünkü görünümle aynı, herkese açık
do $$ declare p jsonb; begin
  assert (select count(*) from core.settings where key in ('cookie.bar_bg','cookie.bar_text','cookie.btn_bg','cookie.btn_text') and is_public) = 4, '4 herkese açık renk ayarı';
  assert (select value from core.settings where key = 'cookie.bar_bg') = '"#FFFFFF"'::jsonb, 'şerit zemini beyaz';
  assert (select value from core.settings where key = 'cookie.bar_text') = '"#1F2328"'::jsonb, 'şerit yazısı koyu';
  assert (select value from core.settings where key = 'cookie.btn_bg') = '"#FFFFFF"'::jsonb, 'düğme zemini beyaz';
  assert (select value from core.settings where key = 'cookie.btn_text') = '"#14295A"'::jsonb, 'düğme yazısı lacivert';
  p := api.get_public_settings();
  assert p ? 'cookie.bar_bg' and p ? 'cookie.btn_text', 'herkese açık okuma';
end $$;

-- 2) Doğrudan ayar tetikleyicisi: biçim ve okunabilirlik
do $$ begin
  begin update core.settings set value = '"kırmızı"' where key = 'cookie.bar_bg'; assert false, 'geçersiz renk reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"#FFF"' where key = 'cookie.bar_bg'; assert false, 'kısa biçim reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '123' where key = 'cookie.bar_bg'; assert false, 'sayı reddedilmeli';
  exception when invalid_parameter_value then null; end;
  -- beyaz yazı beyaz zeminde okunmaz
  begin update core.settings set value = '"#FFFFFF"' where key = 'cookie.bar_text'; assert false, 'okunmayan yazı reddedilmeli';
  exception when invalid_parameter_value then null; end;
  -- düğme yazısı düğme zemininde okunmuyor
  begin update core.settings set value = '"#EEEEEE"' where key = 'cookie.btn_text'; assert false, 'okunmayan düğme yazısı reddedilmeli';
  exception when invalid_parameter_value then null; end;
  -- küçük harf kabul edilir ve büyük harfe çevrilir
  update core.settings set value = '"#ffe600"' where key = 'cookie.btn_bg';
  assert (select value from core.settings where key = 'cookie.btn_bg') = '"#FFE600"'::jsonb, 'büyük harfe çevrilmeli';
  update core.settings set value = '"#FFFFFF"' where key = 'cookie.btn_bg';
end $$;

-- 3) Toplu kaydetme işlevi: yetki
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_set_cookie_colors('{"bar_bg":"#112233"}'::jsonb); assert false, 'yetkisiz kişi değiştiremez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin
  assert has_function_privilege('authenticated', 'api.admin_set_cookie_colors(jsonb)', 'execute'), 'giriş yapmış çağırabilir';
  assert not has_function_privilege('anon', 'api.admin_set_cookie_colors(jsonb)', 'execute'), 'anon çağıramaz';
  assert not has_function_privilege('anon', 'core.check_cookie_color_setting()', 'execute'), 'tetikleyici işlevi kapalı';
  assert not has_function_privilege('authenticated', 'core.check_cookie_color_setting()', 'execute'), 'tetikleyici işlevi kapalı';
end $$;

-- 4) Toplu kaydetme: karşılıklı bağımlı renkler birlikte değişebilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare r jsonb; begin
  -- tek tek yapılsaydı ara durumda reddedilecek takım: koyu zemin + açık yazı + açık düğme + koyu düğme yazısı
  r := api.admin_set_cookie_colors('{"bar_bg":"#14295A","bar_text":"#ffffff","btn_bg":"#FFE600","btn_text":"#14295A"}'::jsonb);
  assert r ->> 'bar_bg' = '#14295A' and r ->> 'bar_text' = '#FFFFFF' and r ->> 'btn_bg' = '#FFE600', 'yeni takım kaydedilmeli (büyük harf)';
  -- düğme zemini yazısıyla aynı renk: reddedilmeli (karşıtlık 1)
  begin perform api.admin_set_cookie_colors('{"btn_bg":"#14295A"}'::jsonb); assert false, 'okunmayan düğme kabul edilmemeli'; exception when invalid_parameter_value then null; end;
  -- düğme hem zemin hem çerçeve olarak şeritten ayrışmıyor: reddedilmeli (şerit beyaz, düğme açık gri + açık gri yazı değil, yazı koyu ama zemin şeritle aynı olamaz)
  begin perform api.admin_set_cookie_colors('{"bar_bg":"#FFFFFF","bar_text":"#1F2328","btn_bg":"#FFFFFF","btn_text":"#F5F5F5"}'::jsonb); assert false, 'ayrışmayan düğme kabul edilmemeli'; exception when invalid_parameter_value then null; end;
end $$;
do $$ begin
  assert (select value from core.settings where key = 'cookie.bar_bg') = '"#14295A"'::jsonb, 'zemin değişmiş olmalı';
  assert exists (select 1 from core.settings_history where key = 'cookie.bar_bg' and new_value = '"#14295A"'::jsonb), 'geçmişe yazılmalı';
  assert exists (select 1 from core.audit_log where action = 'setting.update' and entity_id = 'cookie.bar_text'), 'denetim kaydı yazılmalı';
  -- değişmeyen anahtar için geçmiş satırı yazılmaz
  assert not exists (select 1 from core.settings_history where key = 'cookie.btn_text'), 'değişmeyen ayar için kayıt yazılmamalı';
end $$;

-- 5) Reddedilen istek hiçbir şeyi yarım değiştirmez
do $$ begin
  begin
    perform api.admin_set_cookie_colors('{"bar_bg":"#FF0000","bar_text":"#FF0001"}'::jsonb);
    assert false, 'okunmayan takım reddedilmeli';
  exception when invalid_parameter_value then null; end;
  assert (select value from core.settings where key = 'cookie.bar_bg') = '"#14295A"'::jsonb, 'zemin eski değerinde kalmalı';
  assert (select value from core.settings where key = 'cookie.bar_text') = '"#FFFFFF"'::jsonb, 'yazı eski değerinde kalmalı';
  -- geçersiz alan adı ve biçim
  begin perform api.admin_set_cookie_colors('{"arka":"#000000"}'::jsonb); assert false, 'bilinmeyen alan'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_cookie_colors('{"bar_bg":"mavi"}'::jsonb); assert false, 'geçersiz biçim'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_cookie_colors('{}'::jsonb); assert false, 'boş istek'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_cookie_colors(null); assert false, 'boş girdi'; exception when invalid_parameter_value then null; end;
end $$;

-- 6) Varsayılana dönüş tek istekle yapılabilir
do $$ declare r jsonb; begin
  r := api.admin_set_cookie_colors('{"bar_bg":"#FFFFFF","bar_text":"#1F2328","btn_bg":"#FFFFFF","btn_text":"#14295A"}'::jsonb);
  assert r = '{"bar_bg":"#FFFFFF","bar_text":"#1F2328","btn_bg":"#FFFFFF","btn_text":"#14295A"}'::jsonb, 'varsayılan renkler geri gelmeli';
end $$;
reset role;

-- 7) Atlatma işareti işlev bitince kapanır: doğrudan ayar yine denetlenir (şerit beyaz, beyaz yazı reddedilmeli)
do $$ begin
  assert coalesce(current_setting('ab.cookie_colors_bulk', true), '') <> 'on', 'bulk işareti açık kalmamalı';
  begin update core.settings set value = '"#FFFFFF"' where key = 'cookie.bar_text'; assert false, 'doğrudan değişiklik yine denetlenmeli';
  exception when invalid_parameter_value then null; end;
end $$;

do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0052)'; end $$;
rollback;
