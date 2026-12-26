-- 0057 giriş ekranı logosu (0001-0057 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1','super@t'),
  ('00000000-0000-0000-0000-0000000000c2','temaci@t'),
  ('00000000-0000-0000-0000-0000000000c3','bos@t'),
  ('00000000-0000-0000-0000-0000000000c4','uye@t');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000c1','Süper', true),
  ('10000000-0000-0000-0000-0000000000c2','Temacı', false),
  ('10000000-0000-0000-0000-0000000000c3','Boş', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000c2','settings','view'),
  ('10000000-0000-0000-0000-0000000000c3','settings','view');
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000c2','settings.theme.edit');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000c1','superc','10000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000c2','temaci','10000000-0000-0000-0000-0000000000c2'),
  ('00000000-0000-0000-0000-0000000000c3','bosc','10000000-0000-0000-0000-0000000000c3');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) 17 anahtar, panel logosu boş başlar, ziyaretçi (anon) okur, anon yazamaz
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t jsonb; begin
  t := api.get_theme();
  assert (select count(*) from jsonb_object_keys(t)) = 17, 'on yedi görünüm ayarı olmalı';
  assert t ->> 'panel_logo_url' = '', 'panel logosu boş başlamalı';
  assert api.get_public_settings() ? 'theme.panel_logo_url', 'herkese açık ayarda olmalı';
  begin perform api.admin_set_theme('{"panel_logo_url":"https://x.test/p.png"}'); raise exception 'anonim değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Tema kutucuğu olan kaydeder; diğer logolar etkilenmez; geçersiz adresler reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare t jsonb; begin
  t := api.admin_set_theme('{"panel_logo_url":"https://x.test/storage/v1/object/public/site-assets/panel-1766700000-abc123.png","logo_url":"https://x.test/l.png"}');
  assert t ->> 'panel_logo_url' like '%panel-1766700000%' and t ->> 'logo_url' = 'https://x.test/l.png', 'ikisi ayrı kaydedilmeli';
  t := api.admin_set_theme('{"panel_logo_url":""}');
  assert t ->> 'panel_logo_url' = '' and t ->> 'logo_url' = 'https://x.test/l.png', 'panel logosu kaldırılınca site logosu etkilenmemeli';
  begin perform api.admin_set_theme('{"panel_logo_url":"javascript:alert(1)"}'); raise exception 'javascript kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"panel_logo_url":"http://x.test/a.png"}'); raise exception 'http kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"panel_logo_url":"//x.test/a.png"}'); raise exception 'protokolsüz kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_theme('{"panel_logo_url":5}'); raise exception 'sayı kabul edildi';
  exception when invalid_parameter_value then null; end;
  t := api.admin_set_theme('{"panel_logo_url":"https://x.test/p2.png"}');
  t := api.admin_reset_theme();
  assert t ->> 'panel_logo_url' = '' and t ->> 'logo_url' = '', 'sıfırlama ikisini de boşaltmalı';
  assert api.admin_theme_defaults() ? 'panel_logo_url', 'varsayılanlarda olmalı';
end $$;
reset role;

-- 3) Kutucuğu olmayan yönetici ve üye değiştiremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  begin perform api.admin_set_theme('{"panel_logo_url":"https://x.test/p.png"}'); raise exception 'kutucuksuz değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin
  begin perform api.admin_set_theme('{"panel_logo_url":"https://x.test/p.png"}'); raise exception 'üye değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) Kova politikası: panel- adı yeni; bozuk ad ve yetkisiz kişi reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'panel-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c2');
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c2');
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'evil-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c2');
        raise exception 'geçersiz ad yüklendi';
  exception when insufficient_privilege then null; end;
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'panel-1766700000-abc123.svg', '00000000-0000-0000-0000-0000000000c2');
        raise exception 'svg yüklendi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'panel-1766700001-abc123.png', '00000000-0000-0000-0000-0000000000c3');
        raise exception 'kutucuksuz yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'panel-1766700002-abc123.png', '00000000-0000-0000-0000-0000000000c4');
        raise exception 'üye yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin
  assert (select count(*) from pg_policies where schemaname='storage' and tablename='objects' and policyname='site_assets_insert')=1;
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık sorunu';
  raise notice 'TÜM DENEMELER GEÇTİ (0057)';
end $$;
rollback;
