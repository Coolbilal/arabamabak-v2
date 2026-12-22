-- 0028 Donanım şablonları için davranış denemeleri. Hata olursa betik durur.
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
grant all on ids to anon, authenticated;

-- 1) Anonim, sıradan üye ve iki adımsız (aal1) yönetici yönetim işlevlerine erişemez; herkese açık okuma açık
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  begin perform api.admin_feature_templates(); raise exception 'anonim listeyi okudu'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_feature_template(null, 1, null, null, array[1]); raise exception 'anonim şablon kaydetti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_import_feature_templates('[]'); raise exception 'anonim içe aktardı'; exception when insufficient_privilege then null; end;
  assert (api.get_feature_template(1, 'x', 2020) ->> 'found')::boolean = false, 'şablon yokken found=false olmalı';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_feature_templates(); raise exception 'üye listeyi okudu'; exception when insufficient_privilege then null; end;
  begin perform api.admin_delete_feature_template(1); raise exception 'üye sildi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_feature_templates(); raise exception 'aal1 yönetici okudu'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Hazırlık: alt model ve donanım numaraları (tablo okumaları rol değiştirmeden önce)
do $$ declare m int; f1 int; f2 int; f3 int; begin
  select id into m from core.models where brand_id = (select id from core.brands where name = 'Renault') and name = 'Clio' and vehicle_type = 'otomobil';
  assert m is not null, 'Renault Clio olmalı';
  select id into f1 from core.features where name = 'ABS';
  select id into f2 from core.features where name = 'Klima';
  select id into f3 from core.features where name = 'Bluetooth';
  assert f1 is not null and f2 is not null and f3 is not null, 'donanımlar olmalı';
  insert into ids values ('m', m), ('f1', f1), ('f2', f2), ('f3', f3);
  insert into ids select 'g3', group_id from core.features where id = f3;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare s int; begin
  s := api.admin_save_sub_model(null, (select id from ids where name = 'm'), '1.5 dCi Joy', true);
  insert into ids values ('s', s);
end $$;

-- 3) Kaydet, oku, çakışma, güncelle
do $$ declare s int; f1 int; f2 int; f3 int; t1 int; t2 int; r jsonb; begin
  select id into s from ids where name = 's'; select id into f1 from ids where name = 'f1';
  select id into f2 from ids where name = 'f2'; select id into f3 from ids where name = 'f3';
  t1 := api.admin_save_feature_template(null, s, 2013, 2019, array[f1, f2, f1]);   -- yinelenen tek sayılır
  insert into ids values ('t1', t1);
  r := api.admin_get_feature_template(t1);
  assert jsonb_array_length(r -> 'feature_ids') = 2, 'iki donanım olmalı';
  assert r ->> 'brand' = 'Renault' and r ->> 'sub_model' = '1.5 dCi Joy', 'ad bilgisi dönmeli';
  -- çakışan aralık reddedilir
  begin perform api.admin_save_feature_template(null, s, 2018, 2022, array[f1]); raise exception 'çakışma kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_feature_template(null, s, null, null, array[f1]); raise exception 'açık aralık çakışmayı kaçırdı';
  exception when invalid_parameter_value then null; end;
  -- bitişik aralık serbest
  t2 := api.admin_save_feature_template(null, s, 2020, null, array[f1, f2, f3]);
  insert into ids values ('t2', t2);
  -- geçersiz girdiler
  begin perform api.admin_save_feature_template(null, s, 2010, 2005, array[f1]); raise exception 'ters yıl kabul edildi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_feature_template(null, s, 1990, 1995, array[]::int[]); raise exception 'boş liste kabul edildi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_feature_template(null, s, 1990, 1995, array[999999]); raise exception 'geçersiz donanım kabul edildi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_feature_template(null, 999999, 1990, 1995, array[f1]); raise exception 'olmayan alt model kabul edildi'; exception when no_data_found then null; end;
  -- güncelleme: kendi aralığıyla çakışma sayılmaz
  perform api.admin_save_feature_template(t1, s, 2013, 2019, array[f1]);
  assert jsonb_array_length(api.admin_get_feature_template(t1) -> 'feature_ids') = 1, 'güncelleme maddeleri yenilemeli';
  -- liste ve arama
  r := api.admin_feature_templates('clio', 25, 0);
  assert (r ->> 'total')::int = 2, 'iki şablon listelenmeli';
  assert (select count(*) from jsonb_array_elements(r -> 'items')) = 2, 'iki satır';
  assert (api.admin_feature_templates('olmayan-marka', 25, 0) ->> 'total')::int = 0, 'arama süzmeli';
end $$;
reset role;

-- 4) Herkese açık: model + alt model adı (harf duyarsız) + yıla göre doğru şablon
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare m int; r jsonb; begin
  select id into m from ids where name = 'm';
  r := api.get_feature_template(m, '1.5 DCI joy', 2015);
  assert (r ->> 'found')::boolean and jsonb_array_length(r -> 'feature_ids') = 1, '2015 şablonu: 1 madde';
  r := api.get_feature_template(m, ' 1.5 dCi Joy ', 2022);
  assert (r ->> 'found')::boolean and jsonb_array_length(r -> 'feature_ids') = 3, '2022 şablonu: 3 madde';
  assert (api.get_feature_template(m, '1.5 dCi Joy', 2010) ->> 'found')::boolean = false, 'aralık dışı yıl: yok';
  assert (api.get_feature_template(m, '1.5 dCi Joy', null) ->> 'found')::boolean = false, 'yıl yoksa ve açık şablon yoksa: yok';
  assert (api.get_feature_template(m, 'Başka', 2015) ->> 'found')::boolean = false, 'başka alt model: yok';
  assert (api.get_feature_template(null, '1.5 dCi Joy', 2015) ->> 'found')::boolean = false, 'model yoksa: yok';
end $$;
reset role;

-- 5) Pasif donanım dönmez; pasif alt modelin şablonu uygulanmaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare f3 int; s int; m int; r jsonb; begin
  select id into f3 from ids where name = 'f3'; select id into s from ids where name = 's'; select id into m from ids where name = 'm';
  perform api.admin_save_feature(f3, (select id from ids where name = 'g3'), 'Bluetooth', 0, false, '{}');
  r := api.get_feature_template(m, '1.5 dCi Joy', 2022);
  assert jsonb_array_length(r -> 'feature_ids') = 2, 'pasif donanım dönmemeli';
  perform api.admin_save_sub_model(s, null, '1.5 dCi Joy', false);
  assert (api.get_feature_template(m, '1.5 dCi Joy', 2022) ->> 'found')::boolean = false, 'pasif alt modelde şablon uygulanmamalı';
  perform api.admin_save_sub_model(s, null, '1.5 dCi Joy', true);
end $$;

-- 6) Toplu yükleme: yeni, güncelleme, satır hataları
create temp table res (r jsonb);
grant all on res to authenticated;
do $$ declare r jsonb; begin
  r := api.admin_import_feature_templates(jsonb_build_array(
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from',2013,'year_to',2019,'features','ABS|Klima|Bluetooth'),   -- var: güncellenir
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from',2000,'year_to',2005,'features',jsonb_build_array('ABS')),   -- yeni
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from',2004,'year_to',2008,'features','ABS'),   -- çakışır
    jsonb_build_object('brand','Yok','model','Clio','sub_model','x','features','ABS'),                                                  -- marka yok
    jsonb_build_object('brand','Renault','model','Clio','sub_model','Olmayan','features','ABS'),                                        -- alt model yok
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from',1990,'year_to',1995,'features','ABS|Uydurma madde'), -- donanım yok
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from','abc','features','ABS'),                   -- yıl bozuk
    jsonb_build_object('brand','Renault','model','Clio','sub_model','1.5 dCi Joy','year_from',1980,'year_to',1985,'features','')          -- liste boş
  ));
  insert into res values (r);
  begin perform api.admin_import_feature_templates('{}'); raise exception 'dizi olmayan kabul edildi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ declare r jsonb; s int; n int; begin
  select res.r into r from res; select id into s from ids where name = 's';
  assert (r ->> 'rows')::int = 8, 'sekiz satır';
  assert (r ->> 'inserted')::int = 1, 'bir yeni';
  assert (r ->> 'updated')::int = 1, 'bir güncelleme';
  assert jsonb_array_length(r -> 'errors') = 6, 'altı hata: ' || (r -> 'errors')::text;
  assert (select count(*) from core.feature_templates where sub_model_id = s) = 3, 'toplam üç şablon';
  select count(*) into n from core.feature_template_items where template_id = (select id from ids where name = 't1');
  assert n = 3, 'güncellenen şablonda 3 madde olmalı, bulunan ' || n;
end $$;

-- 7) Sil: şablon ve maddeleri gider; denetim kaydı yazılır; alt model silinince şablon da gider
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare t2 int; s int; begin
  select id into t2 from ids where name = 't2'; select id into s from ids where name = 's';
  perform api.admin_delete_feature_template(t2);
  begin perform api.admin_delete_feature_template(t2); raise exception 'olmayan silindi'; exception when no_data_found then null; end;
  perform api.admin_delete_sub_model(s);
end $$;
reset role;
do $$ declare t2 int; s int; begin
  select id into t2 from ids where name = 't2'; select id into s from ids where name = 's';
  assert not exists (select 1 from core.feature_templates where id = t2), 'şablon silinmeli';
  assert not exists (select 1 from core.feature_template_items where template_id = t2), 'maddeleri de gitmeli';
  assert exists (select 1 from core.audit_log where action = 'catalog.feature_template.delete'), 'silme denetim kaydı';
  assert exists (select 1 from core.audit_log where action = 'catalog.feature_template.save'), 'kaydetme denetim kaydı';
  assert exists (select 1 from core.audit_log where action = 'catalog.feature_template.import'), 'içe aktarma denetim kaydı';
  assert not exists (select 1 from core.feature_templates where sub_model_id = s), 'alt model silinince şablonları da gitmeli';
end $$;

-- 8) İstemci tablolara doğrudan erişemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare n int; begin
  select count(*) into n from core.feature_templates;   -- RLS politikasız: satır görünmez ya da yetki hatası
  assert n = 0, 'üye şablon tablosunu görmemeli';
exception when insufficient_privilege then null;
end $$;
reset role;

rollback;
\echo 0028 testleri tamam
