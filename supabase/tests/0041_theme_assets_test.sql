-- 0041 favicon ayarı, kova ve varsayılan okuma denemeleri (0010 kurulumundan sonra)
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

-- 1) Anonim: yeni ayar herkese açık okunur, varsayılan okuma kapalı
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t jsonb; begin
  t := api.get_theme();
  assert (select count(*) from jsonb_object_keys(t)) = 15, 'on beş görünüm ayarı olmalı';
  assert t ->> 'favicon_url' = '', 'favicon varsayılanı boş olmalı';
  assert api.get_public_settings() ? 'theme.favicon_url', 'favicon herkese açık ayarda olmalı';
  begin perform api.admin_theme_defaults(); raise exception 'anonim varsayılanları okudu';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_theme('{"favicon_url":"https://x.test/f.png"}'); raise exception 'anonim favicon değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Yetkisiz üye ve aal1 yönetici varsayılanları okuyamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_theme_defaults(); raise exception 'yetkisiz okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_theme_defaults(); raise exception 'iki adımsız okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Yönetici favicon ve logo adresini kaydeder; geçersiz adres reddedilir ve hiçbir şey yarım değişmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare t jsonb; d jsonb; begin
  d := api.admin_theme_defaults();
  assert d ->> 'accent' = '#FFE600' and d ? 'favicon_url', 'varsayılanlar okunmalı';
  t := api.admin_set_theme('{"favicon_url":"https://x.test/storage/v1/object/public/site-assets/favicon-1766700000-abc123.png","logo_url":"/logo.png"}');
  assert t ->> 'favicon_url' like 'https://x.test/%' and t ->> 'logo_url' = '/logo.png', 'adresler kaydedilmeli';
  begin perform api.admin_set_theme('{"favicon_url":"javascript:alert(1)"}'); raise exception 'javascript adresi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"favicon_url":"http://x.test/f.png"}'); raise exception 'http adresi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"favicon_url":"//evil.test/f.png"}'); raise exception 'protokolsüz adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"accent":"#FFD400","favicon_url":"x y"}'); raise exception 'boşluklu adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  assert api.get_theme() ->> 'accent' = '#FFE600', 'reddedilen istek ayarı yarım değiştirdi';
  assert exists (select 1 from jsonb_array_elements(api.admin_theme_history(10)) h where h ->> 'setting' = 'favicon_url'), 'geçmişe yazılmalı';
  -- sıfırlama favicon ve logoyu da boşaltır
  t := api.admin_reset_theme();
  assert t ->> 'favicon_url' = '' and t ->> 'logo_url' = '', 'sıfırlama favicon ve logoyu da döndürmeli';
end $$;

reset role;
-- 4) Kova: herkese açık, SVG yok, 2 MB; yükleme yalnızca yetkili yöneticiye ve yalnızca düzgün adla
do $$ declare b record; begin
  select * into b from storage.buckets where id = 'site-assets';
  assert b.public and b.file_size_limit = 2097152, 'kova herkese açık ve 2 MB olmalı';
  assert not ('image/svg+xml' = any (b.allowed_mime_types)), 'SVG kabul edilmemeli';
  assert (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'site_assets_insert') = 1;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000a3');
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'evil.html', '00000000-0000-0000-0000-0000000000a3');
        raise exception 'geçersiz ad yüklendi';
  exception when insufficient_privilege then null; end;
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', '../logo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000a3');
        raise exception 'yol kaçışı yüklendi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700001-abc123.png', '00000000-0000-0000-0000-0000000000a1');
        raise exception 'yetkisiz üye logo yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0041)'; end $$;
rollback;
