-- 0031 ekspertiz ayarları işlevleri denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','uye@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test'),
  ('00000000-0000-0000-0000-0000000000a4','izleyici@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000a2','Ekspertiz izleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000a2','expertise','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a4','izleyicia','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- paketler (0007'de Standart paket var)
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare v jsonb; begin
  perform api.admin_save_expertise_package(null, 'Kapalı Paket', 'x', 50, false, 200);
  v := api.admin_expertise_packages();
  assert jsonb_array_length(v) >= 2, 'kapalı paket de listelenmeli';
  assert exists (select 1 from jsonb_array_elements(v) e where e ->> 'name' = 'Kapalı Paket' and (e ->> 'is_active')::boolean = false);
  assert exists (select 1 from jsonb_array_elements(v) e where (e ->> 'is_default')::boolean);
end $$;

-- mesafe listesi ve toplu yükleme
do $$ declare v jsonb; r jsonb; begin
  v := api.admin_expertise_distances(34::smallint, 10, 0);
  assert (v ->> 'total')::int = 80, 'İstanbul 80 çiftte geçmeli';
  assert jsonb_array_length(v -> 'items') = 10;
  r := api.admin_import_distances('[{"a":"İstanbul","b":"Ankara","km":451},{"a":"34","b":"35","km":480},{"a":"Yok","b":"Ankara","km":1},{"a":"Ankara","b":"Ankara","km":1},{"a":"Ankara","b":"İzmir","km":-5}]'::jsonb);
  assert (r ->> 'ok')::int = 2 and (r ->> 'rows')::int = 5 and jsonb_array_length(r -> 'errors') = 3, r::text;
  assert (select km from expertise.city_distances where city_a = 6 and city_b = 34) = 451;
  assert (select km from expertise.city_distances where city_a = 34 and city_b = 35) = 480;
end $$;

-- il anahtarları
do $$ declare v jsonb; begin
  v := api.admin_city_services();
  assert jsonb_array_length(v) = 81;
  begin
    perform api.admin_set_city_service(34::smallint, true);
    raise exception 'vale ve bayi olmadan açılmamalıydı';
  exception when invalid_parameter_value then null; end;
end $$;

-- yetki: izleyici görür, yazamaz; üye hiçbirini göremez
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  perform api.admin_expertise_packages();
  perform api.admin_city_services();
  begin perform api.admin_import_distances('[]'::jsonb); raise exception 'izleyici yükleyememeli';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_city_service(34::smallint, false); raise exception 'izleyici değiştirememeli';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_expertise_packages(); raise exception 'üye görmemeli';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_city_services(); raise exception 'aal1 yönetici sayılmamalı';
  exception when insufficient_privilege then null; end;
end $$;

reset role;
do $$ declare f text; begin
  foreach f in array array['api.admin_expertise_packages()','api.admin_expertise_distances(smallint,int,int)','api.admin_import_distances(jsonb)','api.admin_city_services()','api.admin_set_city_service(smallint,boolean)'] loop
    assert not has_function_privilege('anon', f, 'execute'), f;
    assert has_function_privilege('authenticated', f, 'execute'), f;
  end loop;
end $$;

rollback;
\echo '0031 testleri tamam'
