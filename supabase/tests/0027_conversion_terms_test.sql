-- 0027 dönüşümde bireysel/kurumsal fark denemeleri (0026 kurulumunu da içerir). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','sahip1@test'),
  ('00000000-0000-0000-0000-0000000000e2','sahip2@test'),
  ('00000000-0000-0000-0000-0000000000e3','sahip3@test'),
  ('00000000-0000-0000-0000-0000000000f1','oy1@test'),
  ('00000000-0000-0000-0000-0000000000f2','oy2@test'),
  ('00000000-0000-0000-0000-0000000000f3','oy3@test'),
  ('00000000-0000-0000-0000-0000000000f4','oy4@test'),
  ('00000000-0000-0000-0000-0000000000a1','super@test'),
  ('00000000-0000-0000-0000-0000000000a2','acik@test'),
  ('00000000-0000-0000-0000-0000000000a3','ucretsiz@test'),
  ('00000000-0000-0000-0000-0000000000a4','yetkisiz@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper', true),
  ('10000000-0000-0000-0000-0000000000e2','Açık artırma', false),
  ('10000000-0000-0000-0000-0000000000e3','Ücretsiz ilan', false),
  ('10000000-0000-0000-0000-0000000000e4','Yetkisiz', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000e2','auction','approve'),
  ('10000000-0000-0000-0000-0000000000e3','free_listing','approve');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a1','supere','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000a2','acike','10000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-0000000000a3','ucretsize','10000000-0000-0000-0000-0000000000e3'),
  ('00000000-0000-0000-0000-0000000000a4','yetkisize','10000000-0000-0000-0000-0000000000e4');
update core.profiles set full_name = 'Sahip Bir' where id = '00000000-0000-0000-0000-0000000000e1';
update core.profiles set full_name = 'Sahip İki' where id = '00000000-0000-0000-0000-0000000000e2';
update core.profiles set full_name = 'Sahip Üç' where id = '00000000-0000-0000-0000-0000000000e3';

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
grant all on ids to authenticated, anon;
update core.settings set value = '1'::jsonb where key = 'vote.threshold';

-- Ayarlar var ve yeni alanda
do $$ begin
  assert (select count(*) from core.settings where key like 'vote.convert_%' and area::text = 'free_listing') = 3, '3 dönüşüm ayarı';
end $$;

-- Sahip e1 (bireysel) ve e2 (kurumsal) birer ücretsiz ilan verir, süper yönetici onaylar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin insert into ids values ('L1', public.t_make('free', '06DNS001')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin insert into ids values ('L2', public.t_make('free', '06DNS002')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  perform api.admin_approve_listing((select id from ids where name = 'L1'));
  perform api.admin_approve_listing((select id from ids where name = 'L2'));
end $$;
reset role;

-- İki ilan da oy alır (eşik 1) ve sahiplerine teklif gider
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  perform api.vote_for_auction((select id from ids where name = 'L1'));
  perform api.vote_for_auction((select id from ids where name = 'L2'));
end $$;
reset role;

-- e2 kurumsal olur; aktif paketi var, 1 açık artırma ilan hakkı
update core.profiles set account_type = 'corporate' where id = '00000000-0000-0000-0000-0000000000e2';
do $$ declare pk uuid; begin
  select id into pk from auction.packages order by slot_no limit 1;
  insert into auction.package_subscriptions (id, user_id, package_id, package_name, price_paid, monthly_free_listings, monthly_auction_listings, monthly_premium, ends_at)
  values ('20000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000e2', pk, 'Test', 0, 0, 1, 0, now() + interval '30 days');
end $$;

-- Bireysel: ücret ayarı 50 TL, bakiye yok -> kabul edilemez; teklifte ücret görünür
update core.settings set value = '50'::jsonb where key = 'vote.convert_fee_individual';
update core.settings set value = '75'::jsonb where key = 'vote.convert_fee_corporate';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare j jsonb; begin
  j := api.my_auction_offer((select id from ids where name = 'L1'));
  assert (j -> 'fees' ->> 'listing_fee')::numeric = 50 and j -> 'fees' ->> 'account_type' = 'individual' and not (j -> 'fees' ->> 'use_package_right')::boolean, 'bireysel ücret 50';
  begin perform api.accept_auction_offer((select id from ids where name = 'L1')); raise exception 'bakiyesiz kabul';
  exception when check_violation then null; end;
end $$;
reset role;
do $$ begin assert (select kind::text from auction.listings where id = (select id from ids where name = 'L1')) = 'free', 'başarısız kabul ilanı değiştirmedi'; end $$;

-- Ücret 0 yapılırsa kabul olur; ücretsiz hak yerinde kalır
update core.settings set value = '0'::jsonb where key = 'vote.convert_fee_individual';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare q record; begin
  perform api.accept_auction_offer((select id from ids where name = 'L1'));
  select * into q from api.my_listing_quota();
  assert q.year_used = 1, 'bireysel: ücretsiz hak kullanılmış sayılır';
end $$;
reset role;
do $$ declare l auction.listings; begin
  select * into l from auction.listings where id = (select id from ids where name = 'L1');
  assert l.kind = 'auction' and l.conv_source = 'fee' and l.free_submitted_at is not null and l.conv_package_sub_id is null, 'bireysel dönüşüm kaydı';
end $$;

-- Kurumsal: paket hakkı kullanılır, ücret 0
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ declare j jsonb; begin
  j := api.my_auction_offer((select id from ids where name = 'L2'));
  assert (j -> 'fees' ->> 'listing_fee')::numeric = 0 and (j -> 'fees' ->> 'use_package_right')::boolean, 'kurumsal paket hakkı';
  perform api.accept_auction_offer((select id from ids where name = 'L2'));
end $$;
reset role;
do $$ declare l auction.listings; begin
  select * into l from auction.listings where id = (select id from ids where name = 'L2');
  assert l.conv_source = 'package' and l.conv_package_sub_id = '20000000-0000-0000-0000-0000000000e2' and l.fee_journal_id is null, 'kurumsal paket kaydı';
  assert auction._pkg_used('00000000-0000-0000-0000-0000000000e2', 'auction') = 1, 'paket açık artırma hakkı sayılır';
end $$;

-- Paket hakkı bitti: ikinci ilan için kurumsal ücret (75) geçerli; ayar kapalıysa da ücret
do $$ begin
  assert (auction._conversion_terms('00000000-0000-0000-0000-0000000000e2') ->> 'source') = 'fee', 'hak bitti, ücret';
  assert (auction._conversion_terms('00000000-0000-0000-0000-0000000000e2') ->> 'fee')::numeric = 75, 'kurumsal ücret 75';
end $$;

-- Ret: dönüşüm geri alınır, ücretsiz ilan aynen döner, paket hakkı geri gelir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin perform api.admin_reject_listing((select id from ids where name = 'L2'), 'Fotoğraflar yetersiz'); end $$;
reset role;
do $$ declare l auction.listings; begin
  select * into l from auction.listings where id = (select id from ids where name = 'L2');
  assert l.kind = 'free' and l.conv_source is null and l.free_submitted_at is null and l.converted_from_free_at is null, 'ret sonrası ücretsiz ilan';
  assert auction._pkg_used('00000000-0000-0000-0000-0000000000e2', 'auction') = 0, 'paket hakkı geri geldi';
  assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı';
end $$;
rollback;
select 'TAMAM' as sonuc;
