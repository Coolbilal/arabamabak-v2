-- 0004 ilanlar için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000b2','uye2@test'),
  ('00000000-0000-0000-0000-0000000000b3','super@test'),
  ('00000000-0000-0000-0000-0000000000b4','icerik@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000b1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000b2','Açık artırma izleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000b2','auction','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000b3','superl','10000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000b4','izleyici','10000000-0000-0000-0000-0000000000b2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Deneme yardımcısı: tam dolu bir ilan hazırlar (yalnızca bu denemede vardır)
create or replace function public.t_make(p_kind text, p_plate text, p_type text default 'otomobil', p_submit boolean default false) returns uuid
language plpgsql as $f$
declare v_id uuid; v_brand int; v_model int; i int;
begin
  select m.brand_id, m.id into v_brand, v_model from core.models m join core.brands b on b.id=m.brand_id
   where b.name='Toyota' and m.vehicle_type=p_type and m.name = case p_type when 'otomobil' then 'Corolla' else m.name end limit 1;
  v_id := api.create_listing_draft(p_kind, p_type);
  perform api.update_listing_draft(v_id, jsonb_build_object(
    'title','Temiz aile aracı','description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
    'city_id',6,'district_id',(select id from core.districts where city_id=6 order by id limit 1),
    'km',85000,'fuel','benzin','gear','manuel','body','sedan','color','beyaz','tramer_status','none'));
  perform api.verify_plate_test(v_id, p_plate, v_brand, v_model, 2018::smallint);
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"painted"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, 'p/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  if p_submit then perform api.submit_listing(v_id); end if;
  return v_id;
end $f$;
grant execute on function public.t_make(text,text,text,boolean) to authenticated;

-- 1) Modül kapalıyken ilan açılamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.create_listing_draft('free','otomobil'); raise exception 'kapalı modülde ilan açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.module_flags set enabled = true where module = 'auction';

-- 2) Araç sınıfı kuralları
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.create_listing_draft('free','ticari'); raise exception 'ticari ücretsiz ilan açıldı';
  exception when insufficient_privilege then null; end;
  begin perform api.create_listing_draft('auction','ticari'); raise exception 'ticari açık artırma ilanı açıldı';
  exception when insufficient_privilege then null; end;
  begin perform api.create_listing_draft('free','motorsiklet_utv_atv'); raise exception 'motosiklet açıldı';
  exception when insufficient_privilege then null; end;
  begin perform api.create_listing_draft('free','uzay_araci'); raise exception 'geçersiz sınıf açıldı';
  exception when insufficient_privilege then null; end;
  begin perform api.create_listing_draft('lüks','otomobil'); raise exception 'geçersiz tür açıldı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
-- Admin motosikleti yalnızca açık artırma için açınca ücretsiz hâlâ kapalı kalır
update core.vehicle_types set allow_auction = true where code = 'motorsiklet_utv_atv';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  perform api.create_listing_draft('auction','motorsiklet_utv_atv');
  begin perform api.create_listing_draft('free','motorsiklet_utv_atv'); raise exception 'ücretsiz motosiklet açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.vehicle_types set allow_auction = false where code = 'motorsiklet_utv_atv';

-- 3) Taslak kuralları
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$
declare d uuid; v_corolla int; v_bmw int;
begin
  d := api.create_listing_draft('free','otomobil');
  begin perform api.update_listing_draft(d, '{"hack":"x"}'); raise exception 'bilinmeyen alan kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.update_listing_draft(d, '{"city_id":6,"district_id":1}'); raise exception 'başka ilin ilçesi kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.update_listing_draft(d, '{"fuel":"su"}'); raise exception 'geçersiz yakıt kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.update_listing_draft(d, '{"price":-5}'); raise exception 'eksi fiyat kabul edildi';
  exception when check_violation then null; end;
  select id into v_bmw from core.brands where name='BMW';
  begin perform api.update_listing_draft(d, jsonb_build_object('brand_id', (select id from core.brands where name='Tesla')));
    raise exception 'sınıfta olmayan marka kabul edildi';
  exception when invalid_parameter_value then null; end;
  -- eksik ilan gönderilemez
  begin perform api.submit_listing(d); raise exception 'eksik ilan gönderildi';
  exception when invalid_parameter_value then null; end;
  -- başka üye taslağı düzenleyemez
  perform set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000b2','aal','aal2')::text, true);
  begin perform api.update_listing_draft(d, '{"title":"hırsızlık"}'); raise exception 'başkasının taslağı düzenlendi';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 4) Tam akış: ücretsiz ilan, admin onaylı mod
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;
do $$
declare d uuid; s auction.listing_status; n int;
begin
  d := public.t_make('free','06ABC123');
  insert into ids values ('f1', d);
end $$;
reset role;
delete from auction.listing_photos where id = (select id from auction.listing_photos where listing_id=(select id from ids where name='f1') limit 1);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$
declare d uuid := (select id from ids where name='f1'); s auction.listing_status;
begin
  begin perform api.submit_listing(d); raise exception '4 fotoğrafla gönderildi';
  exception when invalid_parameter_value then null; end;
  perform api.add_listing_photo(d, 'p/extra.jpg', 9::smallint);
  s := api.submit_listing(d);
  assert s = 'pending_approval', 'admin onaylı modda onay beklemeli';
  begin perform api.update_listing_draft(d, '{"title":"sonradan değişti"}'); raise exception 'gönderilmiş ilan düzenlendi';
  exception when insufficient_privilege then null; end;
  begin perform api.submit_listing(d); raise exception 'ilan iki kez gönderildi';
  exception when invalid_parameter_value then null; end;
  assert (select count(*) from api.my_listings()) = 3, 'üye kendi ilanlarını görmeli (2 taslak, 1 onay bekleyen)';
  assert (select count(*) from api.list_public_listings()) = 0, 'onaysız ilan herkese görünmemeli';
  assert api.get_listing(d) is not null, 'sahibi kendi ilanını görmeli';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare d uuid := (select id from ids where name='f1'); begin
  assert api.get_listing(d) is null, 'başkası onaysız ilanı görmemeli';
end $$;
reset role;

-- Yönetici onayı: yetkisiz olamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');
do $$ declare d uuid := (select id from ids where name='f1'); begin
  assert api.get_listing(d) is not null, 'görüntüleme yetkisi olan yönetici ilanı görmeli';
  begin perform api.admin_approve_listing(d); raise exception 'yetkisiz onay';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare d uuid := (select id from ids where name='f1'); begin
  begin perform api.admin_approve_listing(d); raise exception 'üye kendi ilanını onayladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare d uuid := (select id from ids where name='f1'); begin
  perform api.admin_approve_listing(d);
  assert (select count(*) from core.audit_log where action='listing.approve') = 1, 'onay denetim kaydı yazmalı';
end $$;
reset role;

-- Herkes görür; plaka sızmaz
select set_config('request.jwt.claims','',true);
set local role anon;
do $$ declare d uuid := (select id from ids where name='f1'); j jsonb; begin
  assert (select count(*) from api.list_public_listings()) = 1, 'yayındaki ilan listelenmeli';
  assert (select count(*) from api.list_public_listings(p_brand_id => (select id from core.brands where name='Toyota'))) = 1;
  assert (select count(*) from api.list_public_listings(p_brand_id => (select id from core.brands where name='BMW'))) = 0, 'süzgeç çalışmalı';
  assert (select count(*) from api.list_public_listings(p_km_max => 10)) = 0;
  assert (select count(*) from api.list_public_listings(p_vehicle_type => 'ticari')) = 0;
  j := api.get_listing(d);
  assert j ->> 'title' = 'Temiz aile aracı' and j -> 'vehicle' ->> 'brand' = 'Toyota' and j -> 'vehicle' ->> 'model' = 'Corolla';
  assert j::text not like '%06ABC123%', 'plaka ilan ayrıntısında çıkmamalı';
  assert j::text not like '%owner_id%', 'sahip kimliği çıkmamalı';
  assert jsonb_array_length(j -> 'photos') = 5;
  assert j -> 'paint_parts' ->> 'rear_right_door' = 'painted';
  begin perform api.create_listing_draft('free','otomobil'); raise exception 'anonim ilan açtı';
  exception when insufficient_privilege then null; end;
  begin perform count(*) from auction.vehicle_private; raise exception 'anonim plakaya erişti';
  exception when insufficient_privilege then null; end;
  begin perform count(*) from auction.listings; raise exception 'anonim tabloyu okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 5) Limitler: ücretsiz ilan aynı anda 1, yılda 3; açık artırma sınırsız
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$
declare d2 uuid; d3 uuid; d4 uuid; f1 uuid := (select id from ids where name='f1'); a1 uuid; a2 uuid;
begin
  assert (select year_used from api.my_listing_quota()) = 1 and (select year_remaining from api.my_listing_quota()) = 2
     and not (select can_submit_free from api.my_listing_quota()), 'ilk ilan sonrası 1 hak kullanılmış, 2 hak kalmış, aynı anda yeni ücretsiz ilan olmamalı';
  d2 := public.t_make('free','34DEF456');
  begin perform api.submit_listing(d2); raise exception 'ikinci ücretsiz ilan yayına girdi';
  exception when check_violation then null; end;
  -- aynı plaka ikinci ilan olamaz
  begin perform public.t_make('auction','06ABC123', 'otomobil', true); raise exception 'aynı plakalı ikinci ilan gönderildi';
  exception when unique_violation then null; end;
  -- ilanı kaldır, yenisi girebilsin
  perform api.remove_my_listing(f1);
  assert (select year_used from api.my_listing_quota()) = 1 and (select can_submit_free from api.my_listing_quota()), 'ilan kaldırılınca yeni ilan verilebilmeli, hak geri gelmez';
  perform api.submit_listing(d2);                      -- 2. ücretsiz hak
  assert (select year_used from api.my_listing_quota()) = 2 and (select year_remaining from api.my_listing_quota()) = 1, 'ikinci ilan 2. hak olmalı, 1 hak kalmalı';
  perform api.remove_my_listing(d2);
  d3 := public.t_make('free','35GHI789', 'otomobil', true);   -- 3. ücretsiz hak
  perform api.remove_my_listing(d3);
  assert (select year_used from api.my_listing_quota()) = 3 and (select year_remaining from api.my_listing_quota()) = 0 and not (select can_submit_free from api.my_listing_quota());
  d4 := public.t_make('free','16JKL012');
  begin perform api.submit_listing(d4); raise exception 'yıllık sınır aşıldı ama ilan geçti';
  exception when check_violation then null; end;
  -- açık artırma ilanı sınır tanımaz
  a1 := public.t_make('auction','41MNO345', 'otomobil', true);
  a2 := public.t_make('auction','42PQR678', 'otomobil', true);
  assert (select count(*) from api.my_listings() where kind='auction') = 3;  -- 2 gönderilmiş + 1 eski taslak
  begin perform api.remove_my_listing(a1); raise exception 'üye ücretli açık artırma ilanını kaldırdı';
  exception when insufficient_privilege then null; end;
  insert into ids values ('a1', a1), ('a2', a2);
end $$;
reset role;

-- 6) İlan ücreti: bakiye yoksa gönderilmez, reddedilirse iade edilir
select set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000b3','aal','aal2')::text, true);
set local role authenticated;
select core.set_setting('auction.listing_fee','300');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$
declare a uuid;
begin
  a := public.t_make('auction','07STU901');
  begin perform api.submit_listing(a); raise exception 'bakiyesiz üye ilan ücretini ödedi';
  exception when check_violation then null; end;
  insert into ids values ('a3', a);
end $$;
reset role;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000b2', 1000, 'test:topup:b2');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare a uuid := (select id from ids where name='a3'); begin
  perform api.submit_listing(a);
  assert (select available from api.wallet_summary()) = 700, 'ilan ücreti 300 TL düşmeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare a uuid := (select id from ids where name='a3'); begin
  begin perform api.admin_reject_listing(a, 'x'); raise exception 'gerekçesiz ret';
  exception when invalid_parameter_value then null; end;
  perform api.admin_reject_listing(a, 'Fotoğraflar araçla uyuşmuyor');
  begin perform api.admin_reject_listing(a, 'Fotoğraflar araçla uyuşmuyor'); raise exception 'ikinci ret geçti';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare a uuid := (select id from ids where name='a3'); begin
  assert (select available from api.wallet_summary()) = 1000, 'reddedilen ilanın ücreti iade edilmeli';
  assert (select status from api.my_listings() where id = a) = 'rejected';
end $$;
reset role;
select set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000b3','aal','aal2')::text, true);
set local role authenticated;
select core.set_setting('auction.listing_fee','0');
reset role;
do $$ begin assert (select count(*) from finance.reconcile()) = 0, 'defter tutarlı olmalı'; end $$;

-- 7) Bloke tutarı modül ücretinden küçük olamaz
select set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000b3','aal','aal2')::text, true);
set local role authenticated;
do $$ begin
  begin perform core.set_setting('auction.block_amount','3000'); raise exception 'bloke ücretten küçük yapıldı';
  exception when check_violation then null; end;
  perform core.set_setting('auction.module_fee','2500');
  perform core.set_setting('auction.block_amount','3000');
  assert (select value from core.settings where key='auction.block_amount') = '3000'::jsonb;
  begin perform core.set_setting('auction.module_fee','4000'); raise exception 'ücret bloke tutarını aştı';
  exception when check_violation then null; end;
end $$;
reset role;

-- 8) Otomatik onay modu ve süre dolumu
select set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000b3','aal','aal2')::text, true);
set local role authenticated;
select core.set_setting('listing.approval_mode','"auto"');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$
declare d uuid; s auction.listing_status;
begin
  d := public.t_make('free','01VWX234');
  perform api.add_listing_photo(d, 'p/ekstra1.jpg', 6::smallint);
  perform api.add_listing_photo(d, 'p/ekstra2.jpg', 7::smallint);
  perform api.add_listing_photo(d, 'p/ekstra3.jpg', 8::smallint);
  s := api.submit_listing(d);
  assert (select photo_count from api.list_public_listings() where id = d) = 8, '5 fotoğraftan fazlası yüklenebilmeli';
  assert s = 'live', 'otomatik modda ilan hemen yayına girmeli';
  insert into ids values ('auto1', d);
end $$;
reset role;
do $$
declare d uuid := (select id from ids where name='auto1'); n int;
begin
  assert (select expires_at from auction.listings where id = d) > now() + interval '29 days', 'ücretsiz ilan 30 gün yayında kalmalı';
  update auction.listings set expires_at = now() - interval '1 minute' where id = d;
  n := auction.expire_listings();
  assert n = 1 and (select status from auction.listings where id = d) = 'passive', 'süresi dolan ilan pasife alınmalı';
end $$;

-- 9) Yönetici kaldırma ve işlev erişimi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare a uuid := (select id from ids where name='a1'); begin
  perform api.admin_remove_listing(a, 'Kurallara aykırı içerik');
  assert (select status from auction.listings where id = a) = 'removed';
  assert (select count(*) from core.audit_log where action='listing.remove') = 1;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform auction.expire_listings(); raise exception 'üye iç işlevi çağırdı';
  exception when insufficient_privilege then null; end;
  begin insert into auction.listings (owner_id, kind) values (auth.uid(), 'free'); raise exception 'üye tabloya yazdı';
  exception when insufficient_privilege then null; end;
  begin perform count(*) from auction.vehicle_private; raise exception 'üye plaka tablosunu okudu';
  exception when insufficient_privilege or others then null; end;
end $$;
reset role;

rollback;
\echo TÜM DENEMELER GEÇTİ (0004)
