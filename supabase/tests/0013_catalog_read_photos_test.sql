-- 0013 Katalog okuma ve fotoğraf kovası için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'u1@test'),
  ('00000000-0000-0000-0000-0000000000a2', 'u2@test');
update core.module_flags set enabled = true where module = 'auction';

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Katalog okuma: giriş yapmadan çalışır
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare v_brand int; v_model int; v_sub jsonb; begin
  assert jsonb_array_length(api.list_cities()) = 81, '81 il olmalı';
  assert (api.list_cities() -> 0 ->> 'name') = 'Adana', 'iller sıralı gelmeli';
  assert jsonb_array_length(api.list_districts(34::smallint)) > 10, 'İstanbul ilçeleri gelmeli';
  assert jsonb_array_length(api.list_districts(0::smallint)) = 0, 'olmayan ilde boş liste';
  assert jsonb_array_length(api.list_vehicle_types()) = 6;
  assert exists (select 1 from jsonb_array_elements(api.list_vehicle_types()) e where e ->> 'code' = 'ticari' and not (e ->> 'allow_auction')::boolean),
         'ticari sınıf kapalı görünmeli';
  assert jsonb_array_length(api.list_brands('otomobil')) > 20, 'otomobil markaları';
  assert jsonb_array_length(api.list_brands()) >= jsonb_array_length(api.list_brands('otomobil')), 'sınıfsız liste daha geniş olmalı';
  select (api.list_brands('otomobil') -> 0 ->> 'id')::int into v_brand;
  assert jsonb_array_length(api.list_models(v_brand, 'otomobil')) > 0, 'markanın modelleri';
  select (api.list_models(v_brand, 'otomobil') -> 0 ->> 'id')::int into v_model;
  v_sub := api.list_sub_models(v_model);
  assert jsonb_typeof(v_sub) = 'array';
  assert jsonb_array_length(api.list_options('fuel')) = 6, 'yakıt seçenekleri';
  assert jsonb_array_length(api.list_options('gear')) = 3;
  assert jsonb_array_length(api.list_options('color')) = 19;
  assert jsonb_array_length(api.list_options('engine_moto')) = 22;
  assert jsonb_array_length(api.list_options('settings')) = 0, 'izin verilmeyen grup boş döner';
  -- yazma ve sahip işlevleri anonim için kapalı
  begin perform api.list_listing_photos(gen_random_uuid()); raise exception 'anonim foto listesi okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Fotoğraf kovası ve kaydı
do $$ begin
  assert (select public and file_size_limit = 8388608 from storage.buckets where id = 'listing-photos'), 'kova herkese açık ve 8 MB sınırlı';
  assert (select allowed_mime_types from storage.buckets where id = 'listing-photos') @> array['image/jpeg', 'image/webp'];
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated;
do $$ declare v_id uuid; v_photo uuid; v_path text; v_other text; begin
  v_id := api.create_listing_draft('free', 'otomobil');
  insert into ids values ('l1', v_id);
  v_path := '00000000-0000-0000-0000-0000000000a1/' || v_id || '/on.jpg';
  v_photo := api.add_listing_photo(v_id, v_path, 1::smallint);
  assert v_photo is not null;
  -- başka kullanıcının klasörü, başka ilanın klasörü, yolsuz ve üst klasöre çıkış reddedilir
  begin perform api.add_listing_photo(v_id, '00000000-0000-0000-0000-0000000000a2/' || v_id || '/x.jpg'); raise exception 'başkasının klasörü kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.add_listing_photo(v_id, '00000000-0000-0000-0000-0000000000a1/' || gen_random_uuid() || '/x.jpg'); raise exception 'başka ilanın klasörü kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.add_listing_photo(v_id, 'x.jpg'); raise exception 'klasörsüz yol kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.add_listing_photo(v_id, '00000000-0000-0000-0000-0000000000a1/' || v_id || '/../x.jpg'); raise exception 'üst klasöre çıkış kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.add_listing_photo(v_id, '00000000-0000-0000-0000-0000000000a1/' || v_id || '/arka.jpg', 2::smallint);
  assert jsonb_array_length(api.list_listing_photos(v_id)) = 2, 'iki fotoğraf listelenmeli';
  assert (api.list_listing_photos(v_id) -> 0 ->> 'file_path') = v_path, 'sıraya göre gelmeli';
  perform api.remove_listing_photo((api.list_listing_photos(v_id) -> 1 ->> 'id')::uuid);
  assert jsonb_array_length(api.list_listing_photos(v_id)) = 1, 'silme çalışmalı';
end $$;
reset role;

-- 3) Başkası fotoğraf listesini okuyamaz, başkasının ilanına fotoğraf ekleyemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare v_id uuid := (select id from ids where name = 'l1'); begin
  begin perform api.list_listing_photos(v_id); raise exception 'başkası fotoğraf listesini okudu';
  exception when no_data_found then null; end;
  begin perform api.add_listing_photo(v_id, '00000000-0000-0000-0000-0000000000a2/' || v_id || '/x.jpg'); raise exception 'başkası fotoğraf ekledi';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 4) Kova politikası: yalnızca kendi klasörüne yükler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
insert into storage.objects (bucket_id, name) values ('listing-photos', '00000000-0000-0000-0000-0000000000a1/x/on.jpg');
do $$ begin
  begin insert into storage.objects (bucket_id, name) values ('listing-photos', '00000000-0000-0000-0000-0000000000a2/x/on.jpg');
    raise exception 'başkasının klasörüne yükledi';
  exception when insufficient_privilege then null; end;
  begin insert into storage.objects (bucket_id, name) values ('listing-photos', 'kok.jpg');
    raise exception 'klasörsüz yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin
  assert (select count(*) from finance.reconcile()) = 0;
  raise notice 'TÜM DENEMELER GEÇTİ (0013)';
end $$;
rollback;
