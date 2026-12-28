-- 0005 açık artırma motoru için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1','sahip@test'),
  ('00000000-0000-0000-0000-0000000000c2','alici1@test'),
  ('00000000-0000-0000-0000-0000000000c3','super@test'),
  ('00000000-0000-0000-0000-0000000000c4','alici2@test'),
  ('00000000-0000-0000-0000-0000000000c5','fakir@test'),
  ('00000000-0000-0000-0000-0000000000c6','izleyici@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000c1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000c2','İzleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000c2','auction','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000c3','superc','10000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000c6','izleyicic','10000000-0000-0000-0000-0000000000c2');
update core.profiles set full_name = 'Ahmet Yılmaz', city_id = 6, phone = '5551112233' where id = '00000000-0000-0000-0000-0000000000c1';
update core.profiles set full_name = 'Mehmet Kaya',  city_id = 6 where id = '00000000-0000-0000-0000-0000000000c2';
update core.profiles set full_name = 'Ayşe Demir',   city_id = 34 where id = '00000000-0000-0000-0000-0000000000c4';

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
    'title','Temiz aile aracı','description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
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
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c2', 10000, 'test:topup:c2');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c4', 10000, 'test:topup:c4');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c5', 100,   'test:topup:c5');

create temp table ids (name text primary key, id uuid);
create or replace function public.t_au(p_name text) returns uuid language sql security definer as $f$
  select a.id from auction.auctions a join pg_temp.ids i on i.id = a.listing_id where i.name = p_name order by a.created_at desc limit 1
$f$;
grant execute on function public.t_au(text) to anon, authenticated;
grant all on ids to anon, authenticated;


-- ===== 0018 denemeleri =====
-- Sahip bir ücretsiz ilan ve bir açık artırma ilanı verir, admin onaylar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  insert into ids values ('f1', public.t_make('free', '06FAV001'));
  insert into ids values ('f2', public.t_make('auction', '06FAV002'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  perform api.admin_approve_listing((select id from ids where name = 'f1'));
  perform api.admin_approve_listing((select id from ids where name = 'f2'));
end $$;
reset role;

-- üye favoriye ekler; ziyaretçi ve sahibi ekleyemez; tekrar eklemek zarar vermez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare f1 uuid := (select id from ids where name='f1'); f2 uuid := (select id from ids where name='f2'); begin
  perform api.add_favorite(f1); perform api.add_favorite(f1); perform api.add_favorite(f2);
  assert jsonb_array_length(api.my_favorite_ids()) = 2, 'iki favori olmalı';
  assert (select count(*) from api.my_favorites()) = 2;
  assert (select count(*) from api.my_favorites() where public_code is not null and brand = 'Toyota') = 2;
  begin perform api.add_favorite(gen_random_uuid()); raise exception 'olmayan ilan eklendi';
  exception when no_data_found then null; end;
  perform api.remove_favorite(f2);
  assert jsonb_array_length(api.my_favorite_ids()) = 1;
  perform api.add_favorite(f2);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  begin perform api.add_favorite((select id from ids where name='f1')); raise exception 'sahip kendi ilanını ekledi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
-- tablolara doğrudan erişim yok
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin
  begin perform count(*) from core.favorites; raise exception 'tabloya erişti';
  exception when insufficient_privilege then null; end;
  begin insert into core.notifications (user_id, kind, title, dedupe_key) values (auth.uid(), 'x', 'sahte', 'x'); raise exception 'bildirim yazdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
-- ziyaretçi çağıramaz
select set_config('request.jwt.claims', '', true);
set local role anon;
do $$ begin
  begin perform api.add_favorite(gen_random_uuid()); raise exception 'ziyaretçi ekledi';
  exception when insufficient_privilege then null; end;
  begin perform api.my_notifications(); raise exception 'ziyaretçi bildirim okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- fiyat düşünce favorileyen bildirim alır, sahip ve başka üye almaz; aynı fiyat için ikinci bildirim yok
do $$ declare f1 uuid := (select id from ids where name='f1'); begin
  update auction.listings set price = price - 10000 where id = f1;
  update auction.listings set price = price + 5000 where id = f1;       -- artış: bildirim yok
  assert (select count(*) from core.notifications where kind = 'price_drop') = 1, 'tek fiyat düşüşü bildirimi';
  assert (select count(*) from core.notifications where kind = 'price_drop' and user_id = '00000000-0000-0000-0000-0000000000c2') = 1;
  update auction.listings set kind = 'auction' where id = f1;           -- ücretsiz → açık artırma
  assert (select count(*) from core.notifications where kind = 'went_auction') = 1;
end $$;

-- açık artırma 10 dakika içinde başlayacaksa haber ver; ikinci çalıştırma tekrar etmez
do $$ declare f2 uuid := (select id from ids where name='f2'); begin
  insert into auction.slots (starts_at, ends_at, capacity) values (now() + interval '5 minutes', now() + interval '65 minutes', 1000);
  insert into auction.auctions (listing_id, slot_id, status, opening_price, min_increment, block_amount, module_fee, starts_at, ends_at, current_price, bid_count)
    values (f2, (select id from auction.slots order by id desc limit 1), 'scheduled', 850000, 500, 5000, 5000,
            now() + interval '5 minutes', now() + interval '65 minutes', 850000, 0);
  perform core.cron_notify_soon(); perform core.cron_notify_soon();
  assert (select count(*) from core.notifications where kind = 'auction_soon') = 1, 'yakında başlıyor bildirimi tek olmalı';
end $$;

-- bildirimleri okuma
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare n int; begin
  n := api.unread_notification_count();
  assert n >= 2, 'okunmamış bildirim olmalı';
  assert (select count(*) from api.my_notifications(50)) = n;
  perform api.mark_notifications_read(array[(select id from api.my_notifications(1))]);
  assert api.unread_notification_count() = n - 1, 'bir bildirim okundu olmalı';
  perform api.mark_notifications_read();
  assert api.unread_notification_count() = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin assert api.unread_notification_count() = 0, 'başkasının bildirimi görünmemeli'; end $$;
reset role;

-- favori arama
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare i int; begin
  perform api.save_search('Ankara Corolla', '{"il":"6","marka":"1","fiyat_max":"900000"}'::jsonb);
  assert (select count(*) from api.my_saved_searches()) = 1;
  begin perform api.save_search('x', '{"drop":"1"}'::jsonb); raise exception 'geçersiz anahtar kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.save_search('x', '{}'::jsonb); raise exception 'boş süzgeç kabul edildi';
  exception when invalid_parameter_value then null; end;
  for i in 2..10 loop perform api.save_search('Arama ' || i, jsonb_build_object('il', i::text)); end loop;
  begin perform api.save_search('Fazla', '{"il":"1"}'::jsonb); raise exception 'limit aşıldı';
  exception when check_violation then null; end;
  perform api.delete_saved_search((select id from api.my_saved_searches() limit 1));
  assert (select count(*) from api.my_saved_searches()) = 9;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin assert (select count(*) from api.my_saved_searches()) = 0, 'başkasının araması görünmemeli'; end $$;
reset role;

-- favori sınırı
do $$ begin update core.settings set value = '1' where key = 'favorites.max_listings'; end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin
  perform api.add_favorite((select id from ids where name='f1'));
  begin perform api.add_favorite((select id from ids where name='f2')); raise exception 'favori limiti aşıldı';
  exception when check_violation then null; end;
end $$;
reset role;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0018)'; end $$;
rollback;
