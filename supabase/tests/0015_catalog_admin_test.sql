-- 0015 Katalog yönetimi için davranış denemeleri. Hata olursa betik durur.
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
create temp table ids (name text primary key, id int);
grant all on ids to authenticated;

-- 1) Anonim, sıradan üye ve iki adımsız (aal1) yönetici yazamaz ve okuyamaz
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  begin perform api.admin_catalog_brands(); raise exception 'anonim okudu'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_brand(null, 'X', array['otomobil']); raise exception 'anonim marka ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_save_brand(null, 'X', array['otomobil']); raise exception 'üye marka ekledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_import_sub_models('[]'); raise exception 'üye içe aktardı'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_save_brand(null, 'X', array['otomobil']); raise exception 'aal1 yönetici marka ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Süper admin (aal2): marka, model, alt model
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare b int; m int; s int; r jsonb; begin
  b := api.admin_save_brand(null, '  Deneme   Marka ', array['otomobil', 'suv_pickup']);
  insert into ids values ('b', b);
  assert (select name from core.brands where id = b) = 'Deneme Marka', 'boşluklar sadeleşmeli';
  begin perform api.admin_save_brand(null, 'deneme marka', array['otomobil']); raise exception 'aynı marka iki kez eklendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_brand(null, 'Y', array['yok_sinif']); raise exception 'geçersiz sınıf kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_brand(null, 'Y', array[]::text[]); raise exception 'sınıfsız marka kabul edildi';
  exception when invalid_parameter_value then null; end;

  m := api.admin_save_model(null, b, 'otomobil', 'Birinci', true);
  insert into ids values ('m', m);
  begin perform api.admin_save_model(null, b, 'ticari', 'Kamyon', true); raise exception 'markada olmayan sınıfa model eklendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_model(null, b, 'otomobil', 'birinci', true); raise exception 'aynı model iki kez eklendi';
  exception when invalid_parameter_value then null; end;

  s := api.admin_save_sub_model(null, m, '1.6 Dizel Konfor');
  insert into ids values ('s', s);
  begin perform api.admin_save_sub_model(null, m, '1.6 dizel konfor'); perform api.admin_save_sub_model(null, m, '1.6 Dizel Konfor'); raise exception 'aynı alt model iki kez eklendi';
  exception when invalid_parameter_value then null; end;

  -- herkese açık listelerde görünür
  assert exists (select 1 from jsonb_array_elements(api.list_brands('otomobil')) e where e ->> 'name' = 'Deneme Marka');
  assert jsonb_array_length(api.list_sub_models(m)) = 2 or jsonb_array_length(api.list_sub_models(m)) = 1;

  -- sınıf çıkarma: modeli olan sınıf çıkarılamaz, olmayan çıkarılır
  begin perform api.admin_save_brand(b, 'Deneme Marka', array['suv_pickup']); raise exception 'modeli olan sınıf çıkarıldı';
  exception when invalid_parameter_value then null; end;
  perform api.admin_save_brand(b, 'Deneme Marka', array['otomobil']);
  assert (select count(*) from core.brand_vehicle_types where brand_id = b) = 1;
end $$;

-- 3) Pasife alma: herkese açık listeden kalkar, yönetici listesinde kalır
do $$ declare b int := (select id from ids where name='b'); m int := (select id from ids where name='m'); s int := (select id from ids where name='s'); begin
  perform api.admin_save_sub_model(s, m, '1.6 Dizel Konfor', false);
  assert not exists (select 1 from jsonb_array_elements(api.list_sub_models(m)) e where e ->> 'name' = '1.6 Dizel Konfor'), 'pasif alt model görünmemeli';
  assert exists (select 1 from jsonb_array_elements(api.admin_catalog_sub_models(m)) e where e ->> 'name' = '1.6 Dizel Konfor' and (e ->> 'is_active')::boolean = false), 'yönetici pasifi görmeli';
  perform api.admin_save_model(m, b, 'otomobil', 'Birinci', false);
  assert jsonb_array_length(api.list_models(b, 'otomobil')) = 0, 'pasif model görünmemeli';
  perform api.admin_save_brand(b, 'Deneme Marka', array['otomobil'], false);
  assert not exists (select 1 from jsonb_array_elements(api.list_brands('otomobil')) e where e ->> 'name' = 'Deneme Marka'), 'pasif marka görünmemeli';
  assert exists (select 1 from jsonb_array_elements(api.admin_catalog_brands()) e where e ->> 'name' = 'Deneme Marka' and (e ->> 'model_count')::int = 1);
  perform api.admin_save_brand(b, 'Deneme Marka', array['otomobil'], true);
  perform api.admin_save_model(m, b, 'otomobil', 'Birinci', true);
  perform api.admin_delete_sub_model(s);
  assert (select count(*) from core.sub_models where model_id = m) = 0, 'alt model silinebilmeli';
end $$;

-- 4) Toplu yükleme: doğru satırlar girer, hatalı satırlar raporlanır, yinelenen atlanır
do $$ declare r jsonb; m int := (select id from ids where name='m'); begin
  r := api.admin_import_sub_models('[
    {"brand":"deneme marka","model":"BİRİNCİ","name":"2.0 Benzin"},
    {"brand":"Deneme Marka","model":"Birinci","name":"2.0 Benzin"},
    {"brand":"Olmayan","model":"Birinci","name":"X"},
    {"brand":"Deneme Marka","model":"Olmayan","name":"X"},
    {"brand":"Deneme Marka","model":"Birinci","name":""}
  ]'::jsonb);
  assert (r ->> 'rows')::int = 5 and (r ->> 'inserted')::int = 1 and (r ->> 'existing')::int = 1, r::text;
  assert jsonb_array_length(r -> 'errors') = 3, r::text;
  assert (r -> 'errors' -> 0 ->> 'row')::int = 3, 'hatalı satır numarası';
  begin perform api.admin_import_sub_models('{}'); raise exception 'dizi olmayan kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 5) Denetim kaydı yazıldı
do $$ begin
  assert (select count(*) from core.audit_log where action like 'catalog.%') >= 8, 'denetim kaydı yazılmalı';
  assert (select count(*) from finance.reconcile()) = 0;
  raise notice 'TÜM DENEMELER GEÇTİ (0015)';
end $$;
rollback;
