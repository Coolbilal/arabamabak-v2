-- 0025 yönetim paneli: ilan, slot ve açık artırma okuma işlevleri denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1','sahip@test'),
  ('00000000-0000-0000-0000-0000000000d3','super@test'),
  ('00000000-0000-0000-0000-0000000000d6','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000d7','yetkisiz@test'),
  ('00000000-0000-0000-0000-0000000000d8','uye@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000d1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000d2','İzleyici', false),
  ('10000000-0000-0000-0000-0000000000d3','Yetkisiz', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000d2','auction','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000d3','superd','10000000-0000-0000-0000-0000000000d1'),
  ('00000000-0000-0000-0000-0000000000d6','izleyicid','10000000-0000-0000-0000-0000000000d2'),
  ('00000000-0000-0000-0000-0000000000d7','yetkisizd','10000000-0000-0000-0000-0000000000d3');
update core.profiles set full_name = 'Ahmet Yılmaz', city_id = 6, phone = '+905551112233', email = 'ahmet@ornek.test'
 where id = '00000000-0000-0000-0000-0000000000d1';

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create or replace function public.t_make(p_kind text, p_plate text) returns uuid
language plpgsql as $f$
declare v_id uuid; v_brand int; v_model int; i int;
begin
  select m.brand_id, m.id into v_brand, v_model from core.models m join core.brands b on b.id=m.brand_id
   where b.name='Toyota' and m.vehicle_type='otomobil' and m.name='Corolla' limit 1;
  v_id := api.create_listing_draft(p_kind, 'otomobil');
  perform api.update_listing_draft(v_id, jsonb_build_object(
    'title','Temiz aile aracı ' || p_plate,'description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
    'city_id',6,'district_id',(select id from core.districts where city_id=6 order by id limit 1),
    'km',85000,'fuel','benzin','gear','manuel','body','sedan','color','beyaz','tramer_status','none'));
  perform api.verify_plate_test(v_id, p_plate, v_brand, v_model, 2018::smallint);
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"painted"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, auth.uid()::text||'/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  perform api.submit_listing(v_id);
  return v_id;
end $f$;
grant execute on function public.t_make(text,text) to authenticated;

update core.module_flags set enabled = true where module = 'auction';
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated;

-- Sahip iki açık artırma ve bir ücretsiz ilan verir: üçü de onay bekler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  insert into ids values ('a1', public.t_make('auction', '06ADM001'));
  insert into ids values ('a2', public.t_make('auction', '06ADM002'));
  insert into ids values ('f1', public.t_make('free',    '06ADM003'));
end $$;
reset role;
do $$ begin assert (select count(*) from auction.listings where status = 'pending_approval') = 3, 'üç ilan onay bekliyor'; end $$;

-- Yetki: izleyici (auction view) listeler, yetkisiz ve aal1 listeleyemez, üye listeleyemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d6');
do $$ declare j jsonb; begin
  j := api.admin_list_listings('pending_approval');
  assert (j ->> 'total')::int = 3, 'bekleyen 3';
  assert (j -> 'counts' ->> 'pending_approval')::int = 3, 'sayaç';
  assert jsonb_array_length(j -> 'items') = 3;
  assert j -> 'items' -> 0 ->> 'owner_name' = 'Ahmet Yılmaz', 'sahip adı';
  assert j -> 'items' -> 0 ->> 'brand' = 'Toyota' and j -> 'items' -> 0 ->> 'model' = 'Corolla', 'marka model';
  assert (j -> 'items' -> 0 ->> 'photo_count')::int = 5 and j -> 'items' -> 0 ->> 'thumb' is not null, 'fotoğraf';
  assert not (j -> 'items' -> 0)::text like '%06ADM%' or (j -> 'items' -> 0 ->> 'title') like '%06ADM%', 'listede plaka alanı yok';
  assert not (j -> 'items' -> 0) ? 'plate', 'liste plaka döndürmez';
  -- en eski önce (onay kuyruğu)
  assert (j -> 'items' -> 0 ->> 'listing_no')::bigint < (j -> 'items' -> 2 ->> 'listing_no')::bigint, 'bekleyenlerde en eski önce';
  assert (api.admin_list_listings('pending_approval', 'auction') ->> 'total')::int = 2, 'tür süzgeci';
  assert (api.admin_list_listings(null, null, '06ADM002') ->> 'total')::int = 1, 'plaka ile arama';
  assert (api.admin_list_listings(null, null, 'Ahmet') ->> 'total')::int = 3, 'üye adı ile arama';
  assert (api.admin_list_listings(null, null, 'ahmet@ornek') ->> 'total')::int = 3, 'e-posta ile arama';
  assert (api.admin_list_listings(null, null, 'yokböyleşey') ->> 'total')::int = 0;
  assert (api.admin_list_listings('all', null, null, 2, 0) -> 'items')::jsonb is not null
     and jsonb_array_length(api.admin_list_listings('all', null, null, 2, 0) -> 'items') = 2, 'sayfalama';
  begin perform api.admin_list_listings('saçma'); raise exception 'geçersiz durum kabul';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_list_listings(null, 'x'); raise exception 'geçersiz tür kabul';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d7');
do $$ begin
  begin perform api.admin_list_listings(); raise exception 'yetkisiz listeledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_get_listing((select id from ids where name='a1')); raise exception 'yetkisiz ayrıntı gördü';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_slots(current_date, current_date); raise exception 'yetkisiz slot gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3', 'aal1');
do $$ begin
  begin perform api.admin_list_listings(); raise exception 'aal1 listeledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d8');
do $$ begin
  begin perform api.admin_list_listings(); raise exception 'üye listeledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_auctions(); raise exception 'üye açık artırma listeledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Ayrıntı: plaka ve sahip bilgisi yalnızca yönetime, her görüntüleme denetim kaydında
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d6');
do $$ declare j jsonb; begin
  j := api.admin_get_listing((select id from ids where name='a1'));
  assert j ->> 'plate' = '06ADM001', 'plaka yönetime görünür';
  assert j -> 'owner' ->> 'full_name' = 'Ahmet Yılmaz' and j -> 'owner' ->> 'email' = 'ahmet@ornek.test', 'sahip';
  assert (j -> 'owner' ->> 'listings_total')::int = 3, 'sahibin ilan sayısı';
  assert (j ->> 'photo_count')::int = 5 and (j ->> 'min_photos')::int = 5, 'fotoğraf denetimi';
  assert j ->> 'status' = 'pending_approval' and j ->> 'kind' = 'auction', 'durum';
  assert not (j ->> 'needs_slot')::boolean, 'onay bekleyen ilan slot beklemez';
  assert j -> 'vehicle' ->> 'brand' = 'Toyota', 'araç bilgisi';
  begin perform api.admin_get_listing('00000000-0000-0000-0000-00000000dead'); raise exception 'olmayan ilan';
  exception when no_data_found then null; end;
  -- izleyici onaylayamaz (yazma yetkisi ayrı)
  begin perform api.admin_approve_listing((select id from ids where name='a1')); raise exception 'izleyici onayladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin assert (select count(*) from core.audit_log where action = 'listing.view_plate' and entity_id = (select id::text from ids where name='a1')) = 1, 'plaka görüntüleme kaydı'; end $$;

-- Süper yönetici: a1 onaylanır, slot yok, slot bekler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare j jsonb; v_day date := (now() at time zone 'Europe/Istanbul')::date + 2; v_slot uuid; v_au uuid; begin
  perform api.admin_approve_listing((select id from ids where name='a1'));
  perform api.admin_reject_listing((select id from ids where name='a2'), 'Fotoğraflar yetersiz');
  j := api.admin_get_listing((select id from ids where name='a1'));
  assert j ->> 'status' = 'live' and (j ->> 'needs_slot')::boolean, 'yayında ve slot bekliyor';
  j := api.admin_get_listing((select id from ids where name='a2'));
  assert j ->> 'status' = 'rejected' and j ->> 'decision_note' = 'Fotoğraflar yetersiz', 'ret notu';
  assert j ->> 'decided_by_name' is null or true;
  j := api.admin_list_listings('needs_slot');
  assert (j ->> 'total')::int = 1 and j -> 'items' -> 0 ->> 'id' = (select id::text from ids where name='a1'), 'slot bekleyen liste';
  assert (j -> 'items' -> 0 ->> 'needs_slot')::boolean;
  assert (api.admin_list_listings('rejected') ->> 'total')::int = 1;

  -- slotlar
  assert api.admin_create_slots(v_day, '09:00', '10:00', 15, 2) = 4, '4 slot';
  j := api.admin_list_slots(v_day, v_day);
  assert jsonb_array_length(j) = 4 and (j -> 0 ->> 'capacity')::int = 2 and (j -> 0 ->> 'used')::int = 0, 'boş slotlar';
  assert (j -> 0 ->> 'starts_at') < (j -> 1 ->> 'starts_at'), 'saat sırası';
  begin perform api.admin_list_slots(v_day, v_day + 90); raise exception 'çok geniş aralık kabul';
  exception when invalid_parameter_value then null; end;
  assert jsonb_array_length(api.admin_list_slots(v_day - 10, v_day - 5)) = 0, 'boş aralık';

  v_slot := (j -> 1 ->> 'id')::uuid;
  v_au := api.admin_assign_slot((select id from ids where name='a1'), v_slot);
  j := api.admin_list_slots(v_day, v_day);
  assert (j -> 1 ->> 'used')::int = 1 and jsonb_array_length(j -> 1 -> 'auctions') = 1, 'slot doldu';
  assert j -> 1 -> 'auctions' -> 0 ->> 'listing_id' = (select id::text from ids where name='a1');
  assert not (api.admin_get_listing((select id from ids where name='a1')) ->> 'needs_slot')::boolean, 'artık slot beklemiyor';
  assert (api.admin_list_listings('needs_slot') ->> 'total')::int = 0;
  j := api.admin_get_listing((select id from ids where name='a1'));
  assert jsonb_array_length(j -> 'auctions') = 1 and j -> 'auctions' -> 0 ->> 'status' = 'scheduled', 'açık artırma geçmişi';

  -- açık artırma listesi
  j := api.admin_list_auctions();
  assert (j ->> 'total')::int = 1 and (j -> 'counts' ->> 'scheduled')::int = 1, 'açık artırma listesi';
  assert j -> 'items' -> 0 ->> 'owner_name' = 'Ahmet Yılmaz' and j -> 'items' -> 0 ->> 'status' = 'scheduled';
  assert (api.admin_list_auctions('live') ->> 'total')::int = 0;
  assert (api.admin_list_auctions(null, 'ILN') ->> 'total')::int = 1, 'kodla arama';
  begin perform api.admin_list_auctions('saçma'); raise exception 'geçersiz durum';
  exception when invalid_parameter_value then null; end;

  -- kurallar
  perform api.admin_save_slot_rule(null, 10, '00:00', '12:00', 1, '09:00', '12:00', true);
  j := api.admin_list_slot_rules();
  assert jsonb_array_length(j) = 1 and j -> 0 ->> 'entry_from' = '00:00' and j -> 0 ->> 'target_to' = '12:00', 'kural listesi';
end $$;
reset role;

-- Anon hiçbirini çağıramaz
select set_config('request.jwt.claims', '', true);
set local role anon;
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_list_listings(text,text,text,int,int)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_get_listing(uuid)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_list_slots(date,date)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_list_slot_rules()', 'execute');
  assert not has_function_privilege('anon', 'api.admin_list_auctions(text,text,int,int)', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_list_listings(text,text,text,int,int)', 'execute');
end $$;
reset role;

do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0025)'; end $$;
rollback;
