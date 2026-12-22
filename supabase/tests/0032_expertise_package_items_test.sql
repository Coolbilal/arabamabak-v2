-- 0032 ekspertiz paket içerikleri denemeleri. Hata olursa betik durur.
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

reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare g1 uuid; g2 uuid; i1 uuid; i2 uuid; i3 uuid; pk uuid; v jsonb; begin
  g1 := api.admin_save_expertise_item_group(null, 'Motor', 10, true);
  g2 := api.admin_save_expertise_item_group(null, 'Fren', 20, true);
  i1 := api.admin_save_expertise_item(null, g1, 'Motor sesi', 10, true);
  i2 := api.admin_save_expertise_item(null, g1, 'Yağ kaçağı', 20, true);
  i3 := api.admin_save_expertise_item(null, g2, 'Fren diski', 10, true);
  -- aynı ad (harf duyarsız) reddedilir
  begin perform api.admin_save_expertise_item(null, g1, 'motor SESİ'::text, 1, true); raise exception 'tekrar reddedilmeliydi';
  exception when unique_violation then null; end;
  begin perform api.admin_save_expertise_item_group(null, 'MOTOR', 1, true); raise exception 'grup tekrarı reddedilmeliydi';
  exception when unique_violation then null; end;

  pk := api.admin_save_expertise_package(null, 'Detaylı', 'x', 500, true, 50);
  perform api.admin_set_package_items(pk, array[i1, i3, i1]);          -- tekrar eden id tek sayılır
  v := api.admin_expertise_packages();
  assert jsonb_array_length((select e -> 'item_ids' from jsonb_array_elements(v) e where e ->> 'name' = 'Detaylı')) = 2;
  -- olmayan madde reddedilir, hiçbir şey değişmez
  begin perform api.admin_set_package_items(pk, array[i1, gen_random_uuid()]); raise exception 'olmayan madde reddedilmeliydi';
  exception when invalid_parameter_value then null; end;
  v := api.admin_expertise_packages();
  assert jsonb_array_length((select e -> 'item_ids' from jsonb_array_elements(v) e where e ->> 'name' = 'Detaylı')) = 2, 'hata sonrası değişmemeli';
  -- admin listesi
  v := api.admin_expertise_items();
  assert jsonb_array_length(v) = 2 and (v -> 0 ->> 'name') = 'Motor' and jsonb_array_length(v -> 0 -> 'items') = 2;

  -- pasif madde kullanıcıya görünmez
  perform api.admin_save_expertise_item(i3, g2, 'Fren diski', 10, false);
  perform set_config('t.pk', pk::text, true);
end $$;

-- herkese açık liste (anon)
reset role;
set local role anon;
do $$ declare v jsonb; p jsonb; begin
  v := api.list_expertise_packages();
  select e into p from jsonb_array_elements(v) e where e ->> 'name' = 'Detaylı';
  assert jsonb_array_length(p -> 'items') = 1, 'yalnızca aktif madde görünmeli';
  assert (p -> 'items' -> 0 ->> 'name') = 'Motor sesi' and (p -> 'items' -> 0 ->> 'group') = 'Motor';
  assert exists (select 1 from jsonb_array_elements(v) e where (e ->> 'is_default')::boolean and jsonb_array_length(e -> 'items') = 0);
end $$;

-- yetki: izleyici görür, yazamaz; üye hiçbirini yapamaz; anon admin işlevini çağıramaz
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  perform api.admin_expertise_items();
  begin perform api.admin_save_expertise_item_group(null, 'Yeni', 1, true); raise exception 'yazmamalıydı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_package_items(current_setting('t.pk')::uuid, '{}'); raise exception 'yazmamalıydı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_expertise_items(); raise exception 'üye görmemeliydi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_expertise_items(); raise exception 'aal1 görmemeliydi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_expertise_items()', 'execute');
  assert not has_function_privilege('anon', 'api.admin_set_package_items(uuid, uuid[])', 'execute');
  assert has_function_privilege('anon', 'api.list_expertise_packages()', 'execute');
  assert not has_table_privilege('authenticated', 'expertise.items', 'select');
end $$;

rollback;
\echo '0032 testleri tamam'
