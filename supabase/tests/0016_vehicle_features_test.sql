-- 0016 Araç donanım listesi için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','u1@test'),
  ('00000000-0000-0000-0000-0000000000a2','u2@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1');
update core.module_flags set enabled = true where module = 'auction';
create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
create temp table ids (name text primary key, id text);
grant all on ids to authenticated;

-- 1) Herkese açık liste: 5 grup, maddeler dolu; yazma ve yönetici işlevleri kapalı
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare l jsonb; begin
  l := api.list_features('otomobil');
  assert jsonb_array_length(l) = 5, 'beş grup olmalı';
  assert l -> 0 ->> 'name' = 'Güvenlik', 'ilk grup Güvenlik olmalı';
  assert jsonb_array_length(l -> 0 -> 'items') >= 15, 'güvenlik maddeleri dolu olmalı';
  begin perform api.admin_features(); raise exception 'anonim yönetici listesini okudu'; exception when insufficient_privilege then null; end;
  begin perform api.set_listing_features(gen_random_uuid(), array[1]); raise exception 'anonim donanım kaydetti'; exception when insufficient_privilege or no_data_found then null; end;
end $$;
reset role;

-- 2) İlan sahibi işaretler; başkası yapamaz; geçersiz madde reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare v_id uuid; a int; b int; r jsonb; begin
  v_id := api.create_listing_draft('free', 'otomobil');
  insert into ids values ('l', v_id::text);
  select (i ->> 'id')::int into a from jsonb_array_elements(api.list_features('otomobil') -> 0 -> 'items') i limit 1;
  select (i ->> 'id')::int into b from jsonb_array_elements(api.list_features('otomobil') -> 1 -> 'items') i limit 1;
  perform api.set_listing_features(v_id, array[a, b, a]);   -- yinelenen tek sayılır
  r := api.get_listing(v_id);
  assert jsonb_array_length(r -> 'features') = 2, 'iki donanım kayıtlı olmalı';
  assert r -> 'features' -> 0 ->> 'group' = 'Güvenlik' and r -> 'features' -> 1 ->> 'group' = 'İç donanım', 'gruplara göre sıralı gelmeli';
  perform api.set_listing_features(v_id, array[b]);          -- yerine geçer
  assert jsonb_array_length(api.get_listing(v_id) -> 'features') = 1, 'önceki seçim silinmeli';
  perform api.set_listing_features(v_id, null);
  assert jsonb_array_length(api.get_listing(v_id) -> 'features') = 0, 'boş liste hepsini temizler';
  begin perform api.set_listing_features(v_id, array[999999]); raise exception 'olmayan donanım kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare v_id uuid := (select id::uuid from ids where name = 'l'); begin
  begin perform api.set_listing_features(v_id, array[1]); raise exception 'başkası donanım kaydetti'; exception when no_data_found then null; end;
end $$;
reset role;

-- 3) Yönetici: grup ve madde ekle, sınıfa bağla, pasife al
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_save_feature(null, 1, 'X'); raise exception 'üye madde ekledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_feature_group(null, 'X'); raise exception 'üye grup ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_save_feature(null, 1, 'X'); raise exception 'aal1 yönetici madde ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare g int; f int; f2 int; begin
  g := api.admin_save_feature_group(null, 'Özel Grup', 99);
  begin perform api.admin_save_feature_group(null, 'özel grup'); raise exception 'aynı grup iki kez eklendi'; exception when invalid_parameter_value then null; end;
  f := api.admin_save_feature(null, g, 'Sadece SUV maddesi', 10, true, array['suv_pickup']);
  f2 := api.admin_save_feature(null, g, 'Her sınıf maddesi', 20);
  begin perform api.admin_save_feature(null, g, 'her sınıf maddesi'); raise exception 'aynı madde iki kez eklendi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_feature(null, g, 'Y', 0, true, array['yok_sinif']); raise exception 'geçersiz sınıf kabul edildi'; exception when invalid_parameter_value then null; end;
  insert into ids values ('f', f::text), ('f2', f2::text), ('g', g::text);
  -- sınıfa göre görünürlük
  assert exists (select 1 from jsonb_array_elements(api.list_features('suv_pickup')) e, jsonb_array_elements(e -> 'items') i where i ->> 'name' = 'Sadece SUV maddesi');
  assert not exists (select 1 from jsonb_array_elements(api.list_features('otomobil')) e, jsonb_array_elements(e -> 'items') i where i ->> 'name' = 'Sadece SUV maddesi'), 'SUV maddesi otomobilde görünmemeli';
  assert exists (select 1 from jsonb_array_elements(api.list_features('otomobil')) e, jsonb_array_elements(e -> 'items') i where i ->> 'name' = 'Her sınıf maddesi');
  -- pasife alma: herkese açık listeden kalkar, yönetici listesinde kalır
  perform api.admin_save_feature(f2, g, 'Her sınıf maddesi', 20, false);
  assert not exists (select 1 from jsonb_array_elements(api.list_features('otomobil')) e, jsonb_array_elements(e -> 'items') i where i ->> 'name' = 'Her sınıf maddesi');
  assert exists (select 1 from jsonb_array_elements(api.admin_features()) e, jsonb_array_elements(e -> 'items') i where i ->> 'name' = 'Her sınıf maddesi' and (i ->> 'is_active')::boolean = false);
  -- tüm maddeleri pasif olan grup listede görünmez
  perform api.admin_save_feature(f, g, 'Sadece SUV maddesi', 10, false, array['suv_pickup']);
  assert not exists (select 1 from jsonb_array_elements(api.list_features('suv_pickup')) e where e ->> 'name' = 'Özel Grup'), 'boş grup görünmemeli';
end $$;
reset role;

-- 4) SUV'a özel madde otomobil ilanında seçilemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare v_id uuid := (select id::uuid from ids where name = 'l'); f int := (select id::int from ids where name = 'f'); begin
  begin perform api.set_listing_features(v_id, array[f]); raise exception 'pasif madde seçildi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;

do $$ begin
  assert (select count(*) from core.audit_log where action like 'catalog.feature%') >= 5, 'denetim kaydı yazılmalı';
  assert (select count(*) from finance.reconcile()) = 0;
  raise notice 'TÜM DENEMELER GEÇTİ (0016)';
end $$;
rollback;
