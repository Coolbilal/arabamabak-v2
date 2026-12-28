-- 0064 adres ve konum denemeleri (0001-0064 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','super@test'),
  ('00000000-0000-0000-0000-0000000000b1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000b2','uye2@test'),
  ('00000000-0000-0000-0000-0000000000b3','uye3@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper', true);
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a1','supera','10000000-0000-0000-0000-0000000000a1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $f$
begin perform set_config('request.jwt.claims', '', true); set local role anon; end $f$;

create or replace function public.t_draft(p_plate text) returns uuid
language plpgsql as $f$
declare v_id uuid; v_brand int; v_model int; i int;
begin
  select m.brand_id, m.id into v_brand, v_model from core.models m join core.brands b on b.id=m.brand_id
   where b.name='Toyota' and m.vehicle_type='otomobil' and m.name='Corolla' limit 1;
  v_id := api.create_listing_draft('free', 'otomobil');
  perform api.update_listing_draft(v_id, jsonb_build_object(
    'title','Temiz aile aracı ' || p_plate,'description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
    'city_id',6,'district_id',(select id from core.districts where city_id=6 order by id limit 1),
    'km',85000,'fuel','benzin','gear','manuel','body','sedan','color','beyaz','tramer_status','none'));
  perform api.verify_plate_test(v_id, p_plate, v_brand, v_model, 2018::smallint);
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"painted"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, auth.uid()::text||'/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  return v_id;
end $f$;
grant execute on function public.t_draft(text) to authenticated;
create or replace function public.t_cnt(p_sql text) returns bigint language plpgsql security definer set search_path = pg_temp as $f$
declare n bigint; begin execute p_sql into n; return n; end $f$;
grant execute on function public.t_cnt(text) to authenticated, anon;
update core.module_flags set enabled = true where module in ('auction', 'corporate', 'valet_application');
update core.settings set value = to_jsonb('auto'::text) where key = 'listing.approval_mode';
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated, anon;

-- 1) Yapı: ayar var, tablo RLS açık ve istemci erişimi yok
do $$ begin
  assert (select count(*) from core.settings where key = 'listing.location_required' and is_public = false) = 1, 'konum ayarı';
  assert (select relrowsecurity from pg_class where oid = 'auction.listing_places'::regclass), 'RLS açık';
  assert not has_table_privilege('anon', 'auction.listing_places', 'select')
     and not has_table_privilege('authenticated', 'auction.listing_places', 'select'), 'tablo erişimi yok';
  assert not has_function_privilege('anon', 'api.set_listing_place(uuid,text,numeric,numeric)', 'execute'), 'anon konum yazamaz';
  assert has_function_privilege('authenticated', 'api.set_listing_place(uuid,text,numeric,numeric)', 'execute');
  assert not has_function_privilege('anon', 'api.set_expertise_place(uuid,numeric,numeric)', 'execute');
  assert not has_function_privilege('authenticated', 'core._valid_point(numeric,numeric)', 'execute'), 'iç işlev kapalı';
  assert core._valid_point(41.0, 29.0) and core._valid_point(37.7, 38.3), 'Türkiye içi nokta geçerli';
  assert not core._valid_point(48.8, 2.3) and not core._valid_point(0, 0) and not core._valid_point(null, 30), 'dışı geçersiz';
end $$;

-- 2) Üye profili: eski 4 parametreli çağrı adresi silmez, yeni çağrı yazar, boş metin siler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'aal1');
do $$ declare j jsonb; begin
  perform api.update_my_profile('Ayşe Üye', '05321234567', 6::smallint, (select id from core.districts where city_id=6 order by id limit 1), 'Atatürk Mah. Gül Sok. No:5 D:3');
  j := api.my_profile();
  assert j ->> 'address' = 'Atatürk Mah. Gül Sok. No:5 D:3', 'adres kaydedildi';
  perform api.update_my_profile('Ayşe Üye', '05321234567', 6::smallint, (select id from core.districts where city_id=6 order by id limit 1));
  assert api.my_profile() ->> 'address' = 'Atatürk Mah. Gül Sok. No:5 D:3', 'eski çağrı adresi silmez';
  begin perform api.update_my_profile('Ayşe Üye', '05321234567', 6::smallint, null, 'kısa'); raise exception 'kısa adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.update_my_profile('Ayşe Üye', '05321234567', 6::smallint, null, '');
  assert api.my_profile() ->> 'address' is null, 'boş metin adresi siler';
  perform api.update_my_profile('Ayşe Üye', '05321234567', 6::smallint, null, 'Atatürk Mah. Gül Sok. No:5 D:3');
end $$;
reset role;

-- 3) Kurumsal başvuru: il, ilçe ve adres zorunlu
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'aal1');
do $$ declare v_d int := (select id from core.districts where city_id = 34 order by id limit 1); j jsonb;
  v_uid text := '00000000-0000-0000-0000-0000000000b2';
begin
  begin
    perform api.apply_corporate('Örnek Otomotiv Ltd', 'Örnek Oto', 'Kadıköy', '1234567890', 'Veli Yetkili', '10000000146',
      v_uid || '/vergi.pdf', v_uid || '/eids.pdf', null, null, 'Moda Cad. No:10 Kadıköy');
    raise exception 'ilsiz başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin
    perform api.apply_corporate('Örnek Otomotiv Ltd', 'Örnek Oto', 'Kadıköy', '1234567890', 'Veli Yetkili', '10000000146',
      v_uid || '/vergi.pdf', v_uid || '/eids.pdf', 34::smallint, v_d, 'kısa');
    raise exception 'kısa adresli başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin
    perform api.apply_corporate('Örnek Otomotiv Ltd', 'Örnek Oto', 'Kadıköy', '1234567890', 'Veli Yetkili', '10000000146',
      v_uid || '/vergi.pdf', v_uid || '/eids.pdf', 6::smallint, v_d, 'Moda Cad. No:10 Kadıköy');
    raise exception 'ile ait olmayan ilçe kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.apply_corporate('Örnek Otomotiv Ltd', 'Örnek Oto', 'Kadıköy', '1234567890', 'Veli Yetkili', '10000000146',
    v_uid || '/vergi.pdf', v_uid || '/eids.pdf', 34::smallint, v_d, 'Moda Cad. No:10 Kadıköy');
  j := api.my_corporate();
  assert j ->> 'address' = 'Moda Cad. No:10 Kadıköy' and (j ->> 'city_id')::int = 34 and (j ->> 'district_id')::int = v_d, 'kurumsal adres döner';
end $$;
reset role;

-- 4) Yönetici ekranları adresi gösterir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare j jsonb; begin
  j := api.admin_list_corporate('pending', null, 25, 0);
  assert j -> 'items' -> 0 ->> 'address' = 'Moda Cad. No:10 Kadıköy' and j -> 'items' -> 0 ->> 'city' is not null, 'admin kurumsal listesi adresli';
  j := api.admin_get_member('00000000-0000-0000-0000-0000000000b1');
  assert j -> 'profile' ->> 'address' = 'Atatürk Mah. Gül Sok. No:5 D:3', 'admin üye adresi';
  j := api.admin_get_member('00000000-0000-0000-0000-0000000000b2');
  assert j -> 'corporate' ->> 'address' = 'Moda Cad. No:10 Kadıköy', 'admin kurumsal adresi';
end $$;
reset role;

-- 5) Vale başvurusu: adres zorunlu, hesap açılınca vale kaydına ve profile geçer
select pg_temp.as_anon();
do $$ declare v_id uuid; begin
  begin
    perform api.submit_valet_application('Mehmet Vale Aday', '05331112233', null, 34::smallint, null, 'B', 'Beş yıl vale deneyimim var', null,
      'aaaaaaaa-0000-0000-0000-000000000064/foto.jpg', 'aaaaaaaa-0000-0000-0000-000000000064/sicil.pdf', 'aaaaaaaa-0000-0000-0000-000000000064/ikamet.pdf', 'aaaaaaaa-0000-0000-0000-000000000064/cv.pdf', 'kısa');
    raise exception 'adressiz vale başvurusu kabul edildi';
  exception when invalid_parameter_value then null; end;
  v_id := api.submit_valet_application('Mehmet Vale Aday', '05331112233', null, 34::smallint, null, 'B', 'Beş yıl vale deneyimim var', null,
      'aaaaaaaa-0000-0000-0000-000000000064/foto.jpg', 'aaaaaaaa-0000-0000-0000-000000000064/sicil.pdf', 'aaaaaaaa-0000-0000-0000-000000000064/ikamet.pdf', 'aaaaaaaa-0000-0000-0000-000000000064/cv.pdf', 'Bağdat Cad. No:20 Kadıköy');
  insert into ids values ('valet_app', v_id);
end $$;
reset role;
do $$ declare v_app uuid := (select id from ids where name = 'valet_app'); begin
  assert (select address from expertise.valet_applications where id = v_app) = 'Bağdat Cad. No:20 Kadıköy', 'başvuru adresi kayıtlı';
  update expertise.valet_applications set status = 'approved' where id = v_app;
  perform expertise.activate_valet(v_app, '00000000-0000-0000-0000-0000000000b3');
  assert (select address from expertise.valets where user_id = '00000000-0000-0000-0000-0000000000b3') = 'Bağdat Cad. No:20 Kadıköy', 'vale kaydına geçti';
  assert (select address from core.profiles where id = '00000000-0000-0000-0000-0000000000b3') = 'Bağdat Cad. No:20 Kadıköy', 'profile geçti';
end $$;

-- 6) İlan: konum olmadan gönderilemez; başkası konum yazamaz; sınır dışı nokta reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'aal1');
do $$ declare v_id uuid; begin
  v_id := public.t_draft('34 ABC 101');
  insert into ids values ('listing', v_id);
  perform api.accept_listing_contact(v_id);
  begin perform api.submit_listing(v_id); raise exception 'konumsuz ilan gönderildi';
  exception when check_violation then null; end;
  begin perform api.set_listing_place(v_id, 'kısa', 41.0, 29.0); raise exception 'kısa adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.set_listing_place(v_id, 'Paris Rue de Rivoli No:1', 48.85, 2.35); raise exception 'yurt dışı nokta kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.set_listing_place(v_id, 'Kadıköy Moda Cad. No:12', 40.987654321, 29.025);
  assert (api.get_listing(v_id) -> 'location' ->> 'lat')::numeric = 40.987654, 'enlem 6 haneye yuvarlandı';
  perform api.set_listing_place(v_id, 'Kadıköy Moda Cad. No:15', 40.99, 29.03);
  assert public.t_cnt('select count(*) from auction.listing_places where listing_id = ''' || v_id || '''') = 1, 'ilan başına tek konum (güncelleme)';
  assert (api.get_listing(v_id) -> 'location' ->> 'lat')::numeric = 40.99, 'sahip taslakta konumu görür';
  assert api.get_listing(v_id) ->> 'address' = 'Kadıköy Moda Cad. No:15', 'sahip taslakta adresi görür';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'aal1');
do $$ begin
  begin perform api.set_listing_place((select id from ids where name = 'listing'), 'Başkasının ilanı No:1', 41.0, 29.0);
    raise exception 'başkasının ilanına konum yazıldı';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 7) Gönder: yayına girer; herkes haritayı görür, açık adres yazısını yalnızca sahip ve yönetici görür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'aal1');
do $$ declare v_id uuid := (select id from ids where name = 'listing'); j jsonb; begin
  perform api.submit_listing(v_id);
  assert public.t_cnt('select count(*) from auction.listings where status = ''live'' and id = ''' || v_id || '''') = 1, 'yayında';
  j := api.get_listing(v_id);
  assert j -> 'location' ->> 'lng' is not null and j ->> 'address' = 'Kadıköy Moda Cad. No:15', 'sahip: konum ve adres';
  begin perform api.set_listing_place(v_id, 'Yayında değişmez No:1', 41.0, 29.0); raise exception 'yayındaki ilanın konumu değişti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_anon();
do $$ declare j jsonb := api.get_listing((select id from ids where name = 'listing')); begin
  assert j -> 'location' ->> 'lat' is not null, 'ziyaretçi haritayı görür';
  assert not (j ? 'address') and not (j -> 'location' ? 'address'), 'ziyaretçi açık adres yazısını görmez';
  assert j::text not like '%Moda Cad%', 'adres metni hiçbir yerde yok';
  -- liste işlevleri adres ve konum döndürmez
  assert (select count(*) from api.list_public_listings() x where x::text like '%Moda Cad%' or x::text like '%lat%' or x::text like '%location%') = 0, 'liste adres ve konum vermez';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'aal1');
do $$ declare j jsonb := api.get_listing((select id from ids where name = 'listing')); begin
  assert j -> 'location' ->> 'lat' is not null and not (j ? 'address') and not (j -> 'location' ? 'address'), 'başka üye haritayı görür, adres yazısını görmez';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare j jsonb := api.admin_get_listing((select id from ids where name = 'listing')); begin
  assert j::text like '%Moda Cad. No:15%', 'yönetici açık adresi görür';
end $$;
reset role;

-- 8) Teklif listesinde yalnızca ad ve il görünür
do $$ declare j jsonb := auction._bidder_view('00000000-0000-0000-0000-0000000000b1'); begin
  assert j ? 'first_name' and j ? 'from_city' and not (j ? 'address') and j::text not like '%Atatürk Mah%', 'teklif veren: yalnızca ad ve il';
end $$;

-- 9) Konum zorunluluğu ayardan kapatılabilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'aal1');
do $$ declare v_id uuid; begin
  v_id := public.t_draft('34 ABC 202');
  perform api.accept_listing_contact(v_id);
  reset role;
  update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'aal1');
  perform api.submit_listing(v_id);
  assert public.t_cnt('select count(*) from auction.listings where status in (''live'', ''pending_approval'') and id = ''' || v_id || '''') = 1, 'ayar kapalıyken konumsuz gider';
  insert into ids values ('listing2', v_id);
end $$;
reset role;
update core.settings set value = 'true'::jsonb where key = 'listing.location_required';

-- 10) Ekspertiz konumu: olmayan/başkasının talebi bulunamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'aal1');
do $$ begin
  begin perform api.set_expertise_place(gen_random_uuid(), 41.0, 29.0); raise exception 'olmayan talebe konum yazıldı';
  exception when no_data_found then null; end;
end $$;
reset role;
do $$ begin
  assert pg_get_functiondef('expertise._get_my_request_base(uuid)'::regprocedure) like '%car_lat%', 'talep eden ayrıntısı konumu taşır';
  assert pg_get_functiondef('expertise._admin_get_request_base(uuid)'::regprocedure) like '%car_lat%', 'admin ayrıntısı konumu taşır';
end $$;

-- 11) Hesap silme: adres ve konum bilgileri de silinir (ilan kaydı kalır)
do $$ declare v_l uuid := (select id from ids where name = 'listing'); begin
  perform core._anonymize_member('00000000-0000-0000-0000-0000000000b1');
  assert (select address from core.profiles where id = '00000000-0000-0000-0000-0000000000b1') is null, 'profil adresi silindi';
  assert not exists (select 1 from auction.listing_places where listing_id = v_l), 'ilan konumu silindi';
  assert exists (select 1 from auction.listings where id = v_l), 'ilan kaydı kaldı';
  perform core._anonymize_member('00000000-0000-0000-0000-0000000000b2');
  assert (select address from core.corporate_profiles where user_id = '00000000-0000-0000-0000-0000000000b2') is null
     and (select city_id from core.corporate_profiles where user_id = '00000000-0000-0000-0000-0000000000b2') is null, 'kurumsal adres silindi';
end $$;

rollback;
select '0064 testleri tamam' as sonuc;
