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
update core.settings set value = to_jsonb(false) where key = 'listing.contact_consent_required';
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c2', 10000, 'test:topup:c2');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c4', 10000, 'test:topup:c4');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000c5', 100,   'test:topup:c5');

create temp table ids (name text primary key, id uuid);
create or replace function public.t_au(p_name text) returns uuid language sql security definer as $f$
  select a.id from auction.auctions a join pg_temp.ids i on i.id = a.listing_id where i.name = p_name order by a.created_at desc limit 1
$f$;
grant execute on function public.t_au(text) to anon, authenticated;
grant all on ids to anon, authenticated;

-- ===== 0044 denemesi: bir açık artırma bozulunca diğerleri işlenmeye devam eder, kayıt ve sağlık özeti
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare i int; d uuid; begin
  for i in 1..2 loop
    d := public.t_make('auction', '06AUD00' || i);
    insert into ids values ('a' || i, d);
  end loop;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$
declare n int; s0 uuid; s1 uuid;
begin
  n := api.admin_create_slots(((now() at time zone 'Europe/Istanbul')::date + 1), '09:00', '10:00', 15, 2);
  select id into s0 from auction.slots order by starts_at limit 1;
  select id into s1 from auction.slots order by starts_at offset 1 limit 1;
  perform api.admin_approve_listing((select id from ids where name='a1'));
  perform api.admin_approve_listing((select id from ids where name='a2'));
  perform api.admin_assign_slot((select id from ids where name='a1'), s0);
  perform api.admin_assign_slot((select id from ids where name='a2'), s1);
end $$;
reset role;
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin perform api.sit_down(public.t_au('a1'), true); perform api.place_bid(public.t_au('a1'), 850000); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin perform api.sit_down(public.t_au('a2'), true); perform api.place_bid(public.t_au('a2'), 850000); end $$;
reset role;
update auction.auctions set ends_at = now() - interval '1 second';

-- a1 bozuk: awaiting_owner'a geçerken hata verir (yalnızca bu deneme için tetikleyici)
create or replace function public.t_break() returns trigger language plpgsql as $f$
begin
  if new.id = public.t_au('a1') and new.status = 'awaiting_owner' then raise exception 'deneme hatası: a1 bozuk'; end if;
  return new;
end $f$;
create trigger t_break_trg before update on auction.auctions for each row execute function public.t_break();

-- 1) Ham işlev: a2 işlenir, a1 'failed' listesinde, a1 durumu değişmez
do $$ declare r jsonb; begin
  r := auction.run_lifecycle();
  assert (r ->> 'ended_with_bids')::int = 1, 'sağlam açık artırma yine de işlenmeli';
  assert jsonb_array_length(r -> 'failed') = 1, 'bozuk olan listede olmalı';
  assert (r -> 'failed' -> 0 ->> 'auction')::uuid = public.t_au('a1');
  assert (select status from auction.auctions where id = public.t_au('a2')) = 'awaiting_owner';
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'live', 'bozuk açık artırma yarım değişmemeli';
  assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı bozulmamalı';
end $$;

-- 2) Kayıt: ilk hata kaydı yazılır, aynı liste saat içinde ikinci kez yazılmaz
select core.cron_lifecycle();
select core.cron_lifecycle();
do $$ begin
  assert (select count(*) from core.job_log where job='lifecycle' and not ok) = 1, 'aynı hata saatte bir kez yazılmalı';
  assert (select jsonb_array_length(detail -> 'failed') from core.job_log where job='lifecycle' and not ok) = 1;
end $$;

-- 3) Sağlık özeti: yetkisiz reddedilir, yönetici sorunu görür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin
  begin perform api.admin_health(); raise exception 'üye sağlık özetini gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ declare h jsonb; begin
  h := api.admin_health();
  assert (h ->> 'problem_count')::int = 1 and h -> 'failed_jobs' -> 0 ->> 'job' = 'lifecycle', 'hatalı iş görünmeli';
end $$;
reset role;

-- 4) Bozukluk giderilince açık artırma işlenir, "düzeldi" ile iş yeşile döner
drop trigger t_break_trg on auction.auctions;
select core.cron_lifecycle();
do $$ begin
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'awaiting_owner', 'düzelince bekleyen açık artırma işlenmeli';
  assert (select ok from core.job_log where job='lifecycle' order by id desc limit 1), 'son kayıt başarılı olmalı';
  assert (select (detail ->> 'recovered')::boolean from core.job_log where job='lifecycle' order by id desc limit 1), 'düzeldi işareti olmalı';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin assert (api.admin_health() ->> 'problem_count')::int = 0, 'sorun kalmamalı'; end $$;
reset role;

-- 5) Yetkiler
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_health()', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_health()', 'execute');
  assert not has_function_privilege('authenticated', 'core.cron_lifecycle()', 'execute');
  assert not has_function_privilege('anon', 'core.cron_expire_listings()', 'execute');
end $$;

select 'TÜM DENEMELER GEÇTİ (0044)' as sonuc;
rollback;
