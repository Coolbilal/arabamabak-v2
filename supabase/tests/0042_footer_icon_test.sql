-- 0042 alt bilgi simgesi ayarı denemeleri (0010 kurulumundan sonra)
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

-- 1) 16 anahtar, anonim okur, anonim yazamaz
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t jsonb; begin
  t := api.get_theme();
  assert (select count(*) from jsonb_object_keys(t)) = 16, 'on altı görünüm ayarı olmalı';
  assert t ->> 'footer_icon_url' = '' and t ->> 'favicon_url' = '', 'varsayılanlar boş';
  assert api.get_public_settings() ? 'theme.footer_icon_url', 'herkese açık ayarda olmalı';
  begin perform api.admin_set_theme('{"footer_icon_url":"https://x.test/f.png"}'); raise exception 'anonim değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Yönetici kaydeder; favicon ayrı kalır; geçersiz adresler reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare t jsonb; begin
  t := api.admin_set_theme('{"footer_icon_url":"https://x.test/storage/v1/object/public/site-assets/footer-1766700000-abc123.png","favicon_url":"https://x.test/fav.png"}');
  assert t ->> 'footer_icon_url' like '%footer-1766700000%' and t ->> 'favicon_url' = 'https://x.test/fav.png', 'ikisi ayrı kaydedilmeli';
  t := api.admin_set_theme('{"footer_icon_url":""}');
  assert t ->> 'footer_icon_url' = '' and t ->> 'favicon_url' = 'https://x.test/fav.png', 'alt bilgi simgesi kaldırılınca favicon etkilenmemeli';
  begin perform api.admin_set_theme('{"footer_icon_url":"javascript:alert(1)"}'); raise exception 'javascript kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"footer_icon_url":"http://x.test/a.png"}'); raise exception 'http kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"footer_icon_url":"//x.test/a.png"}'); raise exception 'protokolsüz kabul edildi';
  exception when invalid_parameter_value then null; end;
  t := api.admin_reset_theme();
  assert t ->> 'footer_icon_url' = '' and t ->> 'favicon_url' = '', 'sıfırlama ikisini de boşaltmalı';
  assert api.admin_theme_defaults() ? 'footer_icon_url', 'varsayılanlarda olmalı';
end $$;
reset role;

-- 3) Kova politikası: footer- adı yeni, bozuk ad hâlâ reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'footer-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000a3');
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'evil-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000a3');
        raise exception 'geçersiz ad yüklendi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'footer-1766700001-abc123.png', '00000000-0000-0000-0000-0000000000a1');
        raise exception 'yetkisiz üye yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin assert (select count(*) from pg_policies where schemaname='storage' and tablename='objects' and policyname='site_assets_insert')=1; raise notice 'TÜM DENEMELER GEÇTİ (0042)'; end $$;
rollback;
