-- 0006 kurumsal üyelik, paketler, premium için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1','galeri1@test'),
  ('00000000-0000-0000-0000-0000000000d2','galeri2@test'),
  ('00000000-0000-0000-0000-0000000000d3','super@test'),
  ('00000000-0000-0000-0000-0000000000d4','bireysel@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000d1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000d3','superd','10000000-0000-0000-0000-0000000000d1');
update core.profiles set full_name = 'Ayşe Demir', city_id = 34 where id = '00000000-0000-0000-0000-0000000000d4';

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

create or replace function public.t_qs(p uuid) returns text language sql security definer as $f$ select quota_source from auction.listings where id = p $f$;
grant execute on function public.t_qs(uuid) to authenticated;

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

-- 1) Modül kapalıyken kurumsal başvuru yapılamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d1/vergi1.pdf', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'kapalı modülde başvuru alındı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.module_flags set enabled = true where module in ('corporate', 'auction');

-- 2) Başvuru doğrulamaları
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000147', '00000000-0000-0000-0000-0000000000d1/vergi1.pdf', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'geçersiz T.C. kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '12345', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d1/vergi1.pdf', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'geçersiz vergi no kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146', '', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'belgesiz başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d1/vergi1.pdf', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d1/vergi1.pdf', '00000000-0000-0000-0000-0000000000d1/eids1.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'ikinci başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  assert (api.my_corporate() ->> 'status') = 'pending';
  assert (api.my_corporate() ->> 'rep_tc_masked') = '*********46', 'T.C. maskeli görünmeli';
  assert position('10000000146' in (api.my_corporate())::text) = 0, 'T.C. açık görünmemeli';
end $$;
reset role;
do $$ begin
  assert position('10000000146' in encode((select rep_tc_enc from core.corporate_profiles where user_id='00000000-0000-0000-0000-0000000000d1'), 'escape')) = 0, 'T.C. şifreli saklanmalı';
  assert (select account_type from core.profiles where id='00000000-0000-0000-0000-0000000000d1') = 'individual', 'onaydan önce kurumsal olmamalı';
end $$;

-- Aynı vergi no ile ikinci başvuru olmaz; aynı yetkili T.C. ile farklı firma başvurabilir (aynı kişi sayılır)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  begin perform api.apply_corporate('Başka Galeri', 'Başka', 'Çankaya', '1234567890', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d2/v2.pdf', '00000000-0000-0000-0000-0000000000d2/e2.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'aynı vergi numarası kabul edildi';
  exception when unique_violation then null; end;
  perform api.apply_corporate('Galeri B Ticaret Ltd', 'Galeri B', 'Çankaya', '9876543210', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d2/v2.pdf', '00000000-0000-0000-0000-0000000000d2/e2.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
end $$;
reset role;

-- 3) Admin kararı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  begin perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d1', true, null); raise exception 'üye başvuru onayladı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_reveal_rep_tc('00000000-0000-0000-0000-0000000000d1', 'merak ettim'); raise exception 'üye T.C. gördü';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from core.corporate_profiles) = 0, 'üye başkasının başvurusunu okudu';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare tc text; begin
  begin perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d2', false, null); raise exception 'nedensiz ret';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d2', false, 'Vergi levhası okunmuyor');
  begin perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d2', true, null); raise exception 'reddedilen tekrar onaylandı';
  exception when no_data_found then null; end;
  perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d1', true, null);
  assert (select count(*) from core.corporate_profiles) = 2;
  begin perform api.admin_reveal_rep_tc('00000000-0000-0000-0000-0000000000d1', 'x'); raise exception 'gerekçesiz T.C. görüntülendi';
  exception when invalid_parameter_value then null; end;
  tc := api.admin_reveal_rep_tc('00000000-0000-0000-0000-0000000000d1', 'Belge kontrolü');
  assert tc = '10000000146', 'yetkili T.C. çözülebilmeli';
end $$;
reset role;
do $$ begin
  assert (select account_type from core.profiles where id='00000000-0000-0000-0000-0000000000d1') = 'corporate';
  assert (select count(*) from core.sensitive_access_log where field = 'corporate.rep_tc' and actor_id='00000000-0000-0000-0000-0000000000d3') = 1, 'T.C. görüntüleme kaydı tutulmalı';
  assert (select count(*) from core.audit_log where action='corporate.decide') = 2;
end $$;

-- Reddedilen yeniden başvurabilir ve onaylanır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  perform api.apply_corporate('Galeri B Ticaret Ltd', 'Galeri B', 'Çankaya', '9876543210', 'Ali Veli', '10000000146', '00000000-0000-0000-0000-0000000000d2/v2yeni.pdf', '00000000-0000-0000-0000-0000000000d2/e2.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
  assert (api.my_corporate() ->> 'status') = 'pending';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin perform api.admin_decide_corporate('00000000-0000-0000-0000-0000000000d2', true, null); end $$;
reset role;

-- 4) Teklif listesinde görünüm: kurumsal üye firma kısa adıyla, bireysel üye ilk adıyla
do $$ begin
  assert (auction._bidder_view('00000000-0000-0000-0000-0000000000d1') ->> 'first_name') = 'Galeri A';
  assert (auction._bidder_view('00000000-0000-0000-0000-0000000000d4') ->> 'first_name') = 'Ayşe';
  assert (auction._bidder_view('00000000-0000-0000-0000-0000000000d4') ->> 'from_city') = 'İstanbul''dan';
end $$;

-- 5) Paketler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  assert (select count(*) from api.list_packages()) = 0, 'tanımlanmamış paket listelenmemeli';
  begin perform api.admin_save_package(1::smallint, 'Altın', 1000, 1, 1, 1, 1, true); raise exception 'üye paket tanımladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  begin perform api.admin_save_package(4::smallint, 'Yok', 1, 1, 1, 1, 1, true); raise exception '4. paket tanımlandı';
  exception when no_data_found then null; end;
  perform api.admin_save_package(1::smallint, 'Altın', 1000, 1, 1, 1, 1, true);
end $$;
reset role;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000d1', 5000, 'test:topup:d1');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000d4', 10000, 'test:topup:d4');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  begin perform api.buy_package((select id from api.list_packages() limit 1)); raise exception 'bireysel üye paket aldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  begin perform api.buy_package((select id from api.list_packages() limit 1)); raise exception 'bakiyesiz paket alındı';
  exception when check_violation then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ declare s jsonb; begin
  perform api.buy_package((select id from api.list_packages() limit 1));
  assert (select available from api.wallet_summary()) = 4000, 'paket ücreti 1000 düşmeli';
  begin perform api.buy_package((select id from api.list_packages() limit 1)); raise exception 'ikinci paket alındı';
  exception when invalid_parameter_value then null; end;
  s := api.my_package_status();
  assert (s ->> 'active')::boolean and (s -> 'free_listings' ->> 'remaining')::int = 1 and (s -> 'premium' ->> 'remaining')::int = 1;
end $$;
reset role;

-- 6) İlan hakları: paket hakkı önce kullanılır, yıllık hak (kurumsal 3) ayrı sayılır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ declare d uuid; i int; begin
  d := public.t_make('free', '06COR001'); insert into ids values ('f1', d);
  assert public.t_qs(d) = 'package', 'ilk ücretsiz ilan paket hakkından düşmeli';
  assert (select year_used from api.my_listing_quota()) = 0, 'paket hakkı yıllık hakkı tüketmemeli';
  for i in 2..4 loop
    d := public.t_make('free', '06COR00' || i); insert into ids values ('f' || i, d);
    assert public.t_qs(d) = 'yearly';
  end loop;
  assert (select year_used from api.my_listing_quota()) = 3 and (select year_remaining from api.my_listing_quota()) = 0;
  assert not (select can_submit_free from api.my_listing_quota());
  begin perform public.t_make('free', '06COR005'); raise exception 'sınır aşıldı ama ilan verildi';
  exception when check_violation then null; end;
  assert (api.my_package_status() -> 'free_listings' ->> 'remaining')::int = 0;
end $$;
reset role;

-- Açık artırma ilanı: paket hakkıyla ücretsiz, sonrakinden ilan ücreti alınır
update core.settings set value = '300'::jsonb where key = 'auction.listing_fee';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ declare d uuid; begin
  d := public.t_make('auction', '06KUR001'); insert into ids values ('ac1', d);
  assert public.t_qs(d) = 'package' and (select available from api.wallet_summary()) = 4000, 'paket hakkıyla ilan ücreti alınmamalı';
  d := public.t_make('auction', '06KUR002'); insert into ids values ('ac2', d);
  assert public.t_qs(d) = 'yearly' and (select available from api.wallet_summary()) = 3700, 'ikinci açık artırma ilanı 300 TL ücretli olmalı';
end $$;
reset role;

-- 7) Premium ilan
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ declare d uuid; begin
  d := public.t_make('free', '34BIR001'); insert into ids values ('b1', d);
  begin perform api.make_premium(d); raise exception 'yayında olmayan ilan premium yapıldı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  perform api.admin_approve_listing((select id from ids where name='f1'));
  perform api.admin_approve_listing((select id from ids where name='f2'));
  perform api.admin_approve_listing((select id from ids where name='b1'));
  perform api.admin_approve_listing((select id from ids where name='ac1'));
end $$;
reset role;
update core.settings set value = '200'::jsonb where key = 'premium.fee';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  begin perform api.make_premium((select id from ids where name='f1')); raise exception 'başkasının ilanı premium yapıldı';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ declare r jsonb; r2 jsonb; w numeric; begin
  r := api.make_premium((select id from ids where name='f1'));
  assert r ->> 'source' = 'package' and (r ->> 'fee')::numeric = 0, 'önce paket premium hakkı kullanılmalı';
  assert (select available from api.wallet_summary()) = 3700;
  r2 := api.make_premium((select id from ids where name='f2'));
  assert r2 ->> 'source' = 'paid' and (select available from api.wallet_summary()) = 3500, 'paket hakkı bitince 200 TL alınmalı';
  r2 := api.make_premium((select id from ids where name='f2'));
  assert (r2 ->> 'premium_until')::timestamptz > (r ->> 'premium_until')::timestamptz + interval '6 days', 'tekrar alınınca süre uzamalı';
  assert (select available from api.wallet_summary()) = 3300;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  perform api.make_premium((select id from ids where name='b1'));
  assert (select available from api.wallet_summary()) = 9800, 'bireysel üye 200 TL ödemeli';
end $$;
reset role;

-- Premium sıralama, rozet, vitrin (anonim erişimle)
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare n int; begin
  assert (select count(*) from api.list_premium_listings()) = 3, 'vitrinde 3 premium ilan olmalı';
  assert (select count(*) from api.list_public_listings() where is_premium) = 3;
  assert (select is_premium from api.list_public_listings() limit 1), 'premium ilan listede ilk sırada olmalı';
  assert (select count(*) from api.list_public_listings() where not is_premium) >= 1, 'premium olmayan ilan da listelenmeli';
  assert (api.get_listing((select id from ids where name='f1')) ->> 'is_premium')::boolean;
  assert not (api.get_listing((select id from ids where name='ac1')) ->> 'is_premium')::boolean;
  assert (select count(*) from api.list_packages()) = 1;
end $$;
reset role;

-- 8) Aynı kişinin iki hesabı birbirinin açık artırmasına oturamaz
insert into auction.slots (starts_at, ends_at, capacity) values (now() + interval '1 day', now() + interval '1 day 15 minutes', 10);
do $$ declare a uuid; begin
  a := auction._create_auction((select id from ids where name='ac1'), (select id from auction.slots limit 1));
  insert into ids values ('ac1auction', a);
end $$;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000d2', 6000, 'test:topup:d2');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  begin perform api.sit_down((select id from ids where name='ac1auction'), true); raise exception 'aynı kişinin diğer hesabı masaya oturdu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  perform api.sit_down((select id from ids where name='ac1auction'), true);
end $$;
reset role;
do $$ begin
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000d2') = 0, 'reddedilen oturuşta bloke kalmamalı';
end $$;

-- 9) Askıya alma ve erişim kuralları
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  begin perform api.admin_suspend_corporate('00000000-0000-0000-0000-0000000000d2', 'x'); raise exception 'gerekçesiz askı';
  exception when invalid_parameter_value then null; end;
  perform api.admin_suspend_corporate('00000000-0000-0000-0000-0000000000d2', 'Belge sahtecilik şüphesi');
  assert (select account_type from core.profiles where id='00000000-0000-0000-0000-0000000000d2') = 'individual';
  assert (select count(*) from core.corporate_profiles) = 2, 'yönetici başvuruları görmeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  begin perform core._pii_key(); raise exception 'üye şifreleme anahtarını çağırdı';
  exception when insufficient_privilege then null; end;
  begin perform core._same_person(gen_random_uuid(), gen_random_uuid()); raise exception 'üye iç işlevi çağırdı';
  exception when insufficient_privilege then null; end;
  begin perform auction._pkg_used(auth.uid(), 'free'); raise exception 'üye paket sayacını çağırdı';
  exception when insufficient_privilege then null; end;
  begin insert into auction.packages (slot_no, name) values (3, 'x'); raise exception 'üye paket tablosuna yazdı';
  exception when insufficient_privilege or unique_violation then null; end;
  assert (select count(*) from auction.package_subscriptions) = 0 and (select count(*) from auction.premium_purchases) = 0, 'üye başkasının paket ve premium kayıtlarını gördü';
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;

rollback;
\echo TÜM DENEMELER GEÇTİ (0006)
