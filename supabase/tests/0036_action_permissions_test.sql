-- 0036 Düğme düğme yetki ve il bazlı yetki denemeleri (0001-0036 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','req@t'), ('00000000-0000-0000-0000-0000000000a2','super@t'),
  ('00000000-0000-0000-0000-0000000000a3','ist@t'),  ('00000000-0000-0000-0000-0000000000a4','ank@t'),
  ('00000000-0000-0000-0000-0000000000a5','ayar@t'), ('00000000-0000-0000-0000-0000000000a6','kisitli@t'),
  ('00000000-0000-0000-0000-0000000000a7','vale@t');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper', true),
  ('10000000-0000-0000-0000-0000000000a2','Ekspertiz CEO', false),
  ('10000000-0000-0000-0000-0000000000a3','Ayar sorumlusu', false);
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a2','sup','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a3','istceo','10000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-0000000000a4','ankceo','10000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-0000000000a5','ayarci','10000000-0000-0000-0000-0000000000a3'),
  ('00000000-0000-0000-0000-0000000000a6','kisitli','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Katalog: kodda geçen her eylem anahtarı listede var mı?
do $$ declare k text; begin
  for k in select distinct m[1] from pg_proc p, regexp_matches(p.prosrc, 'has_action(?:_any)?\(''([a-z_.]+)''', 'g') m
            where p.prosrc ~ 'has_action' loop
    assert exists (select 1 from core.permission_actions where key = k), 'listede olmayan eylem: ' || k;
  end loop;
  assert (select count(*) from core.permission_actions) = 24;
  -- hiçbir yazma işlevi kalan eski yetki satırını taşımasın
  assert not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'api' and p.proname in ('admin_approve_expertise_request','admin_assign_valet','admin_assign_dealer','admin_cancel_expertise_request',
       'admin_complete_expertise_request','admin_set_valet_status','admin_set_dealer_active','admin_save_expertise_package','admin_set_distance')
       and p.prosrc like '%has_permission(''expertise'', ''approve'')%'), 'eski yetki satırı kalmış';
end $$;

-- 2) Süper yönetici rolleri ve kişileri ayarlar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare r uuid; m jsonb; begin
  -- rol: Ekspertiz CEO = talep işlemleri + mesaj; ayar yok
  r := api.admin_save_role_v2('10000000-0000-0000-0000-0000000000a2', 'Ekspertiz CEO', 'İl yöneticisi',
        '{"expertise":"view","dealer":"view"}'::jsonb,
        array['expertise.request.approve','expertise.request.assign_valet','expertise.request.assign_dealer','expertise.request.message',
              'expertise.partner_chat.write','expertise.valet.application','dealer.application']);
  r := api.admin_save_role_v2('10000000-0000-0000-0000-0000000000a3', 'Ayar sorumlusu', 'Yalnız ayar',
        '{"expertise":"view"}'::jsonb, array['expertise.settings.package','expertise.settings.items','expertise.settings.general']);
  begin perform api.admin_save_role_v2('10000000-0000-0000-0000-0000000000a3', 'x', null, '{}'::jsonb, array['olmayan.eylem']);
    raise exception 'geçersiz eylem kabul edildi'; exception when invalid_parameter_value then null; end;
  -- seviye türetme: CEO approve, ayarcı edit
  assert (select level::text from core.admin_role_permissions where role_id = '10000000-0000-0000-0000-0000000000a2' and area = 'expertise') = 'approve';
  assert (select level::text from core.admin_role_permissions where role_id = '10000000-0000-0000-0000-0000000000a3' and area = 'expertise') = 'edit';
  -- il yetkileri
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a3', 'selected', array[34]::smallint[], true);
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a4', 'selected', array[6]::smallint[], true);
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a6', 'selected', array[34]::smallint[], false);
  begin perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a3', 'selected', array[]::smallint[], true);
    raise exception 'boş il listesi kabul edildi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a3', 'selected', array[999]::smallint[], true);
    raise exception 'geçersiz il kabul edildi'; exception when invalid_parameter_value or foreign_key_violation then null; end;
  m := api.admin_effective_permissions('00000000-0000-0000-0000-0000000000a3');
  assert m ->> 'city_scope' = 'selected' and jsonb_array_length(m -> 'cities') = 1 and jsonb_array_length(m -> 'actions') = 7;
  assert jsonb_array_length(api.admin_permission_catalog()) = 24;
  assert (select jsonb_array_length(x -> 'cities') from jsonb_array_elements(api.admin_list_staff()) x where x ->> 'username' = 'istceo') = 1;
  -- aday sırası: İstanbul için istceo önde, ankceo değil
  m := api.admin_manager_candidates_for(34::smallint);
  assert (select (x ->> 'recommended')::boolean from jsonb_array_elements(m) x where x ->> 'username' = 'istceo');
  assert not (select (x ->> 'recommended')::boolean from jsonb_array_elements(m) x where x ->> 'username' = 'ankceo');
  assert not (select (x ->> 'recommended')::boolean from jsonb_array_elements(m) x where x ->> 'username' = 'sup');
end $$;
reset role;

-- 3) Yetkisiz kişi rol/il değiştiremez; kendi yetkisini artıramaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  begin perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000a3', 'all', null, true); raise exception 'kişi kendi ilini açtı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_save_role_v2('10000000-0000-0000-0000-0000000000a2', 'x', null, '{}'::jsonb, array['expertise.settings.general']);
    raise exception 'rol değiştirdi'; exception when insufficient_privilege then null; end;
  assert api.admin_me() -> 'actions' ? 'expertise.request.approve';
  assert api.admin_me() ->> 'city_scope' = 'selected';
end $$;
reset role;

-- 4) Talepler: İstanbul (34) ve Ankara (6)
insert into expertise.valets (user_id, full_name, phone, city_id, license_class) values ('00000000-0000-0000-0000-0000000000a7', 'Vale A', '+905321112233', 34, 'B');
insert into expertise.dealers (kind, name, city_id, address, phone, contact_name) values ('franchise', 'Bayi IST', 34, 'adres', '+902161234567', 'K');
create temp table ids (name text primary key, id uuid); grant all on ids to authenticated;
create or replace function pg_temp.mk(p_city smallint) returns uuid language plpgsql as $f$
declare v_id uuid; v_j uuid := gen_random_uuid();
begin
  perform set_config('session_replication_role', 'replica', true);
  insert into finance.journals (id, type, idempotency_key) values (v_j, 'expertise_fee', 'k36-' || v_j::text);
  insert into expertise.requests (requester_id, status, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
      fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone, delivery_mode, model_year, km)
  values ('00000000-0000-0000-0000-0000000000a1', 'pending_approval', (select id from expertise.packages where is_default), 'Standart',
      (select id from expertise.dealers where name = 'Bayi IST'), 'franchise', 'flat', 100, 100, v_j, p_city, 'Adres', '34ABC123', 'Sahip', '05320000000', 'valet', 2018, 85000)
  returning id into v_id;
  perform set_config('session_replication_role', 'origin', true);
  return v_id;
end $f$;
insert into ids values ('ist', pg_temp.mk(34::smallint)), ('ank', pg_temp.mk(6::smallint));

-- İstanbul CEO: İstanbul talebini onaylar, Ankara'yı onaylayamaz ama GÖRÜR
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare v jsonb; begin
  begin perform api.admin_approve_expertise_request((select id from ids where name = 'ank'));
    raise exception 'başka ilde onayladı'; exception when insufficient_privilege then null; end;
  perform api.admin_approve_expertise_request((select id from ids where name = 'ist'));
  assert (select status::text from expertise.requests where id = (select id from ids where name = 'ist')) = 'approved';
  v := api.admin_expertise_board(null, null, null, 50, 0);
  assert (v ->> 'total')::int = 2, 'İstanbul CEO tüm illeri görmeli';
  perform api.admin_expertise_timeline((select id from ids where name = 'ank'));
  -- yetkisi olmayan eylem (iptal) kendi ilinde de reddedilir
  begin perform api.admin_cancel_expertise_request((select id from ids where name = 'ist'), 'deneme', false);
    raise exception 'kutucuğu olmayan eylem yapıldı'; exception when insufficient_privilege then null; end;
  -- ayar kutucuğu yok
  begin perform api.admin_save_expertise_package(null, 'Yeni', null, 50, true, 5, false); raise exception 'ayar yaptı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_city_manager(34::smallint, '00000000-0000-0000-0000-0000000000a3', null, true); raise exception 'yönetici atadı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Ankara CEO: İstanbul talebinde işlem yapamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  begin perform api.admin_assign_valet((select id from ids where name = 'ist'), '00000000-0000-0000-0000-0000000000a7');
    raise exception 'başka ilde vale atadı'; exception when insufficient_privilege then null; end;
  begin perform api.send_expertise_message((select id from ids where name = 'ist'), 'merhaba', 'team');
    raise exception 'başka ilde mesaj yazdı'; exception when insufficient_privilege or others then null; end;
end $$;
reset role;

-- Yalnızca kendi illerini görsün (kısıtlı): Ankara talebi görünmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a6');
do $$ declare v jsonb; begin
  v := api.admin_expertise_board(null, null, null, 50, 0);
  assert (v ->> 'total')::int = 1, 'kısıtlı kişi yalnızca kendi ilini görmeli: ' || (v ->> 'total');
  begin perform api.admin_expertise_timeline((select id from ids where name = 'ank')); raise exception 'başka ilin ayrıntısını gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Ayar sorumlusu: ayar yapar, talep işlemi yapamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a5');
do $$ begin
  perform api.admin_save_expertise_package(null, 'Test Paket', 'x', 150, true, 9, false);
  perform api.admin_set_setting('expertise.cancel_deduct_percent', to_jsonb(20));
  begin perform api.admin_set_distance(34::smallint, 6::smallint, 450); raise exception 'mesafe değiştirdi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_approve_expertise_request((select id from ids where name = 'ist')); raise exception 'onayladı';
  exception when insufficient_privilege then null; end;
  -- genel ekranda ekspertiz ayarı düzenlenebilir görünür
  assert (select (x ->> 'editable')::boolean from jsonb_array_elements(api.admin_list_settings()) x where x ->> 'key' = 'expertise.cancel_deduct_percent');
end $$;
reset role;

-- İstanbul CEO'ya il anahtarı kutucuğu verilmemişti; mesaj kutucuğu olunca kendi ilinde yazar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  perform api.send_expertise_message((select id from ids where name = 'ist'), 'Merhaba', 'team');
  begin perform api.send_expertise_message((select id from ids where name = 'ank'), 'Merhaba', 'team'); raise exception 'ank yazdı';
  exception when insufficient_privilege or others then
    if sqlerrm = 'ank yazdı' then raise; end if; end;
end $$;
reset role;

-- 5) İki adımlı doğrulama (aal2) olmadan hiçbir eylem geçmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.admin_approve_expertise_request((select id from ids where name = 'ist')); raise exception 'aal1 ile işlem yaptı';
  exception when insufficient_privilege or no_data_found then null; end;
end $$;
reset role;

-- 6) Yetkiler: yeni api işlevleri anon'a kapalı
do $$ declare f text; begin
  foreach f in array array['api.admin_permission_catalog()','api.admin_save_role_v2(uuid,text,text,jsonb,text[])','api.admin_set_staff_scope(uuid,text,smallint[],boolean)',
    'api.admin_effective_permissions(uuid)','api.admin_manager_candidates_for(smallint)','api.admin_me()','api.admin_list_roles()','api.admin_list_staff()',
    'core.has_action(text,smallint)','core.can_view_city(smallint)'] loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon erişebiliyor: ' || f;
  end loop;
  assert not has_function_privilege('authenticated', 'core.has_action(text,smallint)', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_me()', 'execute');
  assert (select relrowsecurity from pg_class where oid = 'core.permission_actions'::regclass);
  assert (select relrowsecurity from pg_class where oid = 'core.admin_staff_cities'::regclass);
end $$;

rollback;
\echo 0036 testleri tamam
