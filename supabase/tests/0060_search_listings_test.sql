-- 0060 arama denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1','satici@test'),
  ('00000000-0000-0000-0000-0000000000f2','alici@test'),
  ('00000000-0000-0000-0000-0000000000f3','super@test'),
  ('00000000-0000-0000-0000-0000000000f4','satici2@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000f1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000f3','superf','10000000-0000-0000-0000-0000000000f1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create or replace function public.t_make(p_title text, p_plate text, p_city int, p_brand text, p_model text) returns uuid
language plpgsql as $f$
declare v_id uuid; v_brand int; v_model int; i int;
begin
  select m.brand_id, m.id into v_brand, v_model from core.models m join core.brands b on b.id=m.brand_id
   where b.name=p_brand and m.vehicle_type='otomobil' and m.name=p_model limit 1;
  v_id := api.create_listing_draft('free', 'otomobil');
  perform api.update_listing_draft(v_id, jsonb_build_object(
    'title',p_title,'description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
    'city_id',p_city,'district_id',(select id from core.districts where city_id=p_city order by id limit 1),
    'km',85000,'fuel','benzin','gear','manuel','body','sedan','color','beyaz','tramer_status','none'));
  perform api.verify_plate_test(v_id, p_plate, v_brand, v_model, 2018::smallint);
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"original"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, auth.uid()::text||'/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  perform api.submit_listing(v_id);
  return v_id;
end $f$;
grant execute on function public.t_make(text,text,int,text,text) to authenticated;

update core.module_flags set enabled = true where module = 'auction';
update core.settings set value = to_jsonb(false) where key = 'listing.contact_consent_required';

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  insert into ids values ('a', public.t_make('Şişli''de temiz Corolla hasarsız', '34ARM001', 34, 'Toyota', 'Corolla'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  insert into ids values ('b', public.t_make('Ankara İÇİN Passat hasarsız', '06ARM002', 6, 'Volkswagen', 'Passat'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ begin
  perform api.admin_approve_listing((select id from ids where name = 'a'));
  perform api.admin_approve_listing((select id from ids where name = 'b'));
end $$;
reset role;

-- Yetki: anon çağırabilir, yardımcı işlev kimseye açık değil
do $$ begin
  assert has_function_privilege('anon', 'api.search_listings(text,text,int,int)', 'execute');
  assert has_function_privilege('authenticated', 'api.search_listings(text,text,int,int)', 'execute');
  assert not has_function_privilege('anon', 'core._fold(text)', 'execute');
  assert not has_function_privilege('authenticated', 'core._fold(text)', 'execute');
end $$;

create temp table codes as select public_code, listing_no::text as no from auction.listings where id = (select id from ids where name='a');
grant select on codes to anon;
set local role anon;
do $$
declare n int;
begin
  -- harf farkı: "sisli" Şişli'yi (başlık ve il adı) bulur
  select count(*) into n from api.search_listings('sisli'); assert n = 1, 'sisli: ' || n;
  -- büyük harf ve İ/ı: "ICIN" "İÇİN" yazan başlığı bulur
  select count(*) into n from api.search_listings('ICIN passat'); assert n = 1, 'icin passat: ' || n;
  -- marka, model
  select count(*) into n from api.search_listings('toyota'); assert n = 1, 'toyota: ' || n;
  select count(*) into n from api.search_listings('corolla'); assert n = 1, 'corolla: ' || n;
  -- il: iki ilan da hasarsız yazıyor; Ankara yalnızca b
  select count(*) into n from api.search_listings('ankara'); assert n = 1, 'ankara: ' || n;
  -- hepsi eşleşmeli: Corolla + Ankara = 0
  select count(*) into n from api.search_listings('corolla ankara'); assert n = 0, 'corolla ankara: ' || n;
  -- ilan kodu ve numarası
  select count(*) into n from api.search_listings((select public_code from codes)); assert n = 1, 'kod: ' || n;
  select count(*) into n from api.search_listings((select no from codes)); assert n >= 1, 'no: ' || n;
  -- çok kısa, boş, özel karakter
  select count(*) into n from api.search_listings('a'); assert n = 0, 'kısa';
  select count(*) into n from api.search_listings(''); assert n = 0, 'boş';
  select count(*) into n from api.search_listings(null); assert n = 0, 'null';
  select count(*) into n from api.search_listings('%%'); assert n = 0, 'yüzde';
  select count(*) into n from api.search_listings('___'); assert n = 0, 'alt çizgi';
  -- tür süzgeci: ücretsiz ilanlar var, açık artırma yok
  select count(*) into n from api.search_listings('hasarsiz', 'free'); assert n = 2, 'free: ' || n;
  select count(*) into n from api.search_listings('hasarsiz', 'auction'); assert n = 0, 'auction: ' || n;
  -- sayfalama
  select count(*) into n from api.search_listings('hasarsiz', null, 1, 0); assert n = 1;
  select count(*) into n from api.search_listings('hasarsiz', null, 1, 1); assert n = 1;
  select count(*) into n from api.search_listings('hasarsiz', null, 1, 2); assert n = 0;
end $$;
reset role;

-- Engelleme: alıcı satıcıyı engellerse onun ilanları aramada görünmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$ declare n int; begin
  perform api.block_listing_owner((select id from ids where name='a'));
  select count(*) into n from api.search_listings('corolla'); assert n = 0, 'engelli satıcının ilanı aramada görünmemeli: ' || n;
  select count(*) into n from api.search_listings('hasarsiz'); assert n = 1, 'diğer satıcının ilanı görünmeli: ' || n;
end $$;
reset role;

rollback;
select 'ARAMA TESTİ GEÇTİ' as sonuc;
