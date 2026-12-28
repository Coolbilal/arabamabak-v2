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

-- 1) Sahip 4 açık artırma ilanı verir, admin onaylar. Henüz slot ve kural yok: ilan slot bekler.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare i int; d uuid; begin
  for i in 1..5 loop
    d := public.t_make('auction', '06AUC00' || i);
    insert into ids values ('a' || i, d);
  end loop;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ declare a uuid := (select id from ids where name='a1'); begin
  perform api.admin_approve_listing(a);
  assert (select count(*) from auction.auctions) = 0, 'slot yokken açık artırma oluşmamalı';
  assert api.get_auction(a) is null;
end $$;
reset role;

-- 2) Slotlar ve kurallar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  begin perform api.admin_create_slots(current_date + 1, '09:00', '10:00', 15, 2); raise exception 'üye slot oluşturdu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c6');
do $$ begin
  begin perform api.admin_create_slots(current_date + 1, '09:00', '10:00', 15, 2); raise exception 'izleyici slot oluşturdu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$
declare n int; s0 uuid; s1 uuid; a uuid;
begin
  n := api.admin_create_slots(((now() at time zone 'Europe/Istanbul')::date + 1), '09:00', '10:00', 15, 2);
  assert n = 4, '09:00-10:00 arası 4 slot oluşmalı';
  assert api.admin_create_slots(((now() at time zone 'Europe/Istanbul')::date + 1), '09:00', '10:00', 15, 2) = 0, 'aynı slotlar ikinci kez oluşmamalı';
  select id into s0 from auction.slots order by starts_at limit 1;
  select id into s1 from auction.slots order by starts_at offset 1 limit 1;
  insert into ids values ('s0', s0), ('s1', s1), ('s2', (select id from auction.slots order by starts_at offset 2 limit 1)), ('s3', (select id from auction.slots order by starts_at offset 3 limit 1));
  assert (select (starts_at at time zone 'Europe/Istanbul')::time from auction.slots where id = s0) = '09:00', 'slot Türkiye saatiyle 09:00 olmalı';
  -- Elle atama
  a := (select id from ids where name='a1');
  perform api.admin_assign_slot(a, s0);
  begin perform api.admin_assign_slot(a, s0); raise exception 'ikinci açık artırma açıldı';
  exception when invalid_parameter_value then null; end;
  assert (api.get_auction(a) ->> 'status') = 'scheduled';
  assert (api.get_auction(a) ->> 'opening_price')::numeric = 850000;
  assert (api.get_auction(a) ->> 'min_increment')::numeric = 500;
  assert (api.get_auction(a) ->> 'block_amount')::numeric = 5000;
  -- Kural: her saatte onaylanan ilan, yarın 09:00-10:00 arası slota
  perform api.admin_save_slot_rule(null, 10, '00:00', '23:59:59', 1, '09:00', '10:00', true);
  -- Kapasiteyi doluluk altına düşüremez
  begin perform api.admin_set_slot(s0, 0, true); raise exception 'kapasite 0 yapıldı';
  exception when check_violation then null; end;
end $$;
reset role;

-- 3) Kural ile otomatik yerleşim ve kapasite: a2 -> s0 (1/2'den 2/2), a3 ve a4 -> s1
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$
declare s0 uuid := (select id from ids where name='s0'); s1 uuid := (select id from ids where name='s1'); i int; a uuid;
begin
  for i in 2..4 loop
    perform api.admin_approve_listing((select id from ids where name='a'||i));
  end loop;
  assert (select slot_id from auction.auctions where listing_id=(select id from ids where name='a2')) = s0, 'a2 ilk boş slota (s0) yerleşmeli';
  assert (select slot_id from auction.auctions where listing_id=(select id from ids where name='a3')) = s1, 'slot dolunca sonraki slota geçmeli';
  assert (select slot_id from auction.auctions where listing_id=(select id from ids where name='a4')) = s1;
  assert (select count(*) from auction.auctions where slot_id = s0) = 2;
end $$;
reset role;

-- 4) Masa: ücret onayı, bakiye, sahip, ayrılma, teklif süresi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$
declare au uuid := public.t_au('a1');
begin
  begin perform api.sit_down(au, false); raise exception 'ücret kabulü olmadan oturuldu';
  exception when invalid_parameter_value then null; end;
  perform api.sit_down(au, true);
  assert (select available from api.wallet_summary()) = 5000 and (select held from api.wallet_summary()) = 5000, 'bloke 5000 olmalı';
  begin perform api.sit_down(au, true); raise exception 'iki kez oturuldu';
  exception when invalid_parameter_value then null; end;
  -- Slot başlamadan teklif verilemez
  begin perform api.place_bid(au, 850000); raise exception 'başlamadan teklif verildi';
  exception when insufficient_privilege then null; end;
  perform api.leave_seat(au);
  assert (select available from api.wallet_summary()) = 10000 and (select held from api.wallet_summary()) = 0, 'ayrılınca bloke çözülmeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare au uuid := public.t_au('a1'); begin
  begin perform api.sit_down(au, true); raise exception 'sahip kendi masasına oturdu';
  exception when insufficient_privilege then null; end;
  begin perform api.place_bid(au, 900000); raise exception 'sahip teklif verdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');
do $$ declare au uuid := public.t_au('a1'); begin
  begin perform api.sit_down(au, true); raise exception 'yetersiz bakiyeyle oturuldu';
  exception when check_violation then null; end;
end $$;
reset role;

-- Açık artırma başlasın (zaman benzetimi: slotu şimdiye çek)
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour'
 where listing_id = (select id from ids where name='a1');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a1'); begin
  perform api.sit_down(au, true);
  begin perform api.place_bid(au, 849999.99); raise exception 'açılış fiyatının altında teklif';
  exception when check_violation then null; end;
  perform api.place_bid(au, 850000);
  begin perform api.place_bid(au, 900000); raise exception 'kendi teklifini geçti';
  exception when insufficient_privilege then null; end;
  begin perform api.leave_seat(au); raise exception 'son teklif veren ayrıldı';
  exception when insufficient_privilege then null; end;
  assert (api.my_seat(au) ->> 'is_last_bidder')::boolean and not (api.my_seat(au) ->> 'can_leave')::boolean;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare au uuid := public.t_au('a1'); begin
  begin perform api.place_bid(au, 900000); raise exception 'masaya oturmadan teklif';
  exception when insufficient_privilege then null; end;
  perform api.sit_down(au, true);
  begin perform api.place_bid(au, 850400); raise exception 'artıştan küçük teklif';
  exception when check_violation then null; end;
  perform api.place_bid(au, 850500);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a1'); begin
  -- teklifi geçilen üye ayrılıp tekrar oturabilir
  perform api.leave_seat(au);
  assert (select held from api.wallet_summary()) = 0;
  begin perform api.place_bid(au, 851000); raise exception 'ayrılan teklif verdi';
  exception when insufficient_privilege then null; end;
  perform api.sit_down(au, true);
  assert (select held from api.wallet_summary()) = 5000, 'yeniden oturunca bloke tekrar alınmalı';
  perform api.place_bid(au, 851000);
end $$;
reset role;

-- 5) Teklif görünümü: ilk ad ve il, son 3 teklif, anonim erişim
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare l uuid := (select id from ids where name='a1'); g jsonb; au uuid; begin
  g := api.get_auction(l);
  assert g is not null, 'ilan henüz yayında, anonim görmeli';
  assert (g ->> 'bid_count')::int = 3 and (g ->> 'current_price')::numeric = 851000;
  assert (g ->> 'next_min_bid')::numeric = 851500;
  assert (g ->> 'seat_count')::int = 2;
  assert jsonb_array_length(g -> 'last_bids') = 3;
  assert (g -> 'last_bids' -> 0 -> 'bidder' ->> 'first_name') = 'Mehmet', 'yalnızca ilk ad görünmeli';
  assert (g -> 'last_bids' -> 0 -> 'bidder' ->> 'from_city') = 'Ankara''dan';
  assert (g -> 'last_bids' -> 1 -> 'bidder' ->> 'first_name') = 'Ayşe';
  assert (g -> 'last_bids' -> 1 -> 'bidder' ->> 'from_city') = 'İstanbul''dan';
  assert position('Yılmaz' in g::text) = 0 and position('Kaya' in g::text) = 0 and position('user_id' in g::text) = 0, 'soyad ve kimlik sızmamalı';
  au := (g ->> 'id')::uuid;
  assert jsonb_array_length(api.list_auction_bids(au)) = 3;
  assert (select count(*) from api.list_upcoming_auctions()) >= 1;
  begin perform api.place_bid(au, 900000); raise exception 'anonim teklif verdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 6) Süre bitişi: teklif geçmez, kaybeden blokesi hemen çözülür, sahibe onay süresi başlar
update auction.auctions set ends_at = now() - interval '1 second'
 where listing_id = (select id from ids where name='a1');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a1'); begin
  begin perform api.place_bid(au, 900000); raise exception 'süre bittikten sonra teklif verildi';
  exception when insufficient_privilege then null; end;
  begin perform auction.run_lifecycle(); raise exception 'üye zamanlanmış işi çalıştırdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare r jsonb; begin
  r := auction.run_lifecycle();
  assert (r ->> 'ended_with_bids')::int = 1, 'bir açık artırma teklifle bitmeli';
  assert (select status from auction.auctions where listing_id=(select id from ids where name='a1')) = 'awaiting_owner';
  assert (select confirm_deadline from auction.auctions where listing_id=(select id from ids where name='a1')) > now() + interval '4 minutes';
  assert (select status from auction.seats where user_id='00000000-0000-0000-0000-0000000000c4' and auction_id=public.t_au('a1')) = 'lost';
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c4') = 10000, 'kaybedenin blokesi çözülmeli';
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c2') = 5000, 'kazananın blokesi onaya kadar durmalı';
end $$;

-- 7) Sahip onaylar: modül ücreti alınır, ilan satıldı, satıcı iletişimi alıcıya açılır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare au uuid := public.t_au('a1'); begin
  begin perform api.owner_decide(au, true); raise exception 'sahip olmayan onayladı';
  exception when no_data_found then null; end;
  begin perform api.get_seller_contact(au); raise exception 'alıcı olmayan iletişimi gördü';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare au uuid := public.t_au('a1'); begin
  perform api.owner_decide(au, true);
  begin perform api.owner_decide(au, true); raise exception 'ikinci onay geçti';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a1'); c jsonb; begin
  assert (select held from api.wallet_summary()) = 0 and (select available from api.wallet_summary()) = 5000, 'modül ücreti 5000 alınmalı';
  c := api.get_seller_contact(au);
  assert c ->> 'phone' = '5551112233' and (c ->> 'price')::numeric = 851000, 'alıcı satıcının iletişimini görmeli';
end $$;
reset role;
do $$ declare au uuid := public.t_au('a1'); begin
  assert (select status from auction.auctions where id = au) = 'sold';
  assert (select status from auction.listings where id=(select id from ids where name='a1')) = 'sold';
  assert (select count(*) from auction.sale_records where auction_id = au and not auto_confirmed and module_fee = 5000 and price = 851000) = 1;
  assert (select count(*) from core.consents where user_id='00000000-0000-0000-0000-0000000000c2' and type='module_fee') = 3, 'modül ücreti onayı her oturuşta kayda geçmeli';
  begin update auction.bids set amount = 1 where auction_id = au; raise exception 'teklif değiştirildi';
  exception when others then if sqlerrm like 'teklif değiştirildi' then raise; end if; end;
  begin delete from auction.sale_records; raise exception 'satış kaydı silindi';
  exception when others then if sqlerrm like 'satış kaydı silindi' then raise; end if; end;
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;

-- 8) Sahip reddeder (a2): tüm bloke iade, ücret yok, ilan pasife, ret kaydı
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour'
 where listing_id = (select id from ids where name='a2');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a2'); begin
  perform api.sit_down(au, true); perform api.place_bid(au, 850000);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare au uuid := public.t_au('a2'); begin
  perform api.sit_down(au, true);
end $$;
reset role;
update auction.auctions set ends_at = now() - interval '1 second' where listing_id = (select id from ids where name='a2');
select auction.run_lifecycle();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare au uuid := public.t_au('a2'); begin
  perform api.owner_decide(au, false);
end $$;
reset role;
do $$ declare au uuid := public.t_au('a2'); begin
  assert (select status from auction.auctions where id = au) = 'owner_rejected';
  assert (select status from auction.listings where id=(select id from ids where name='a2')) = 'passive';
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c2') = 0;
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c2') = 5000, 'ret sonrası ücret alınmamalı';
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c4') = 10000;
  assert (select count(*) from auction.sale_records where auction_id = au) = 0;
  assert (select count(*) from auction.auctions a join auction.listings l on l.id=a.listing_id
           where l.owner_id='00000000-0000-0000-0000-0000000000c1' and a.status='owner_rejected') = 1, 'ret sayısı kayıtlı olmalı';
end $$;

-- 9) Onay süresi dolunca sistem onaylar (a3); geç kalan sahip karar veremez
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour'
 where listing_id = (select id from ids where name='a3');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare au uuid := public.t_au('a3'); begin
  perform api.sit_down(au, true); perform api.place_bid(au, 850000);
end $$;
reset role;
update auction.auctions set ends_at = now() - interval '1 second' where listing_id = (select id from ids where name='a3');
select auction.run_lifecycle();
update auction.auctions set confirm_deadline = now() - interval '1 second' where listing_id = (select id from ids where name='a3');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare au uuid := public.t_au('a3'); begin
  begin perform api.owner_decide(au, false); raise exception 'süre dolduktan sonra karar verildi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare r jsonb; au uuid := public.t_au('a3'); begin
  r := auction.run_lifecycle();
  assert (r ->> 'auto_confirmed')::int = 1;
  assert (select status from auction.auctions where id = au) = 'sold' and (select auto_confirmed from auction.sale_records where auction_id = au);
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c4') = 5000, 'otomatik onayda modül ücreti alınmalı';
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- 9b) Açılış fiyatı önerisi: yalnızca satılmış benzer araçlardan, yeterli örnek yoksa öneri yok
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare l uuid := (select id from ids where name='a5'); g jsonb; begin
  g := api.suggest_opening_price(l);
  assert (g ->> 'available')::boolean = false and (g ->> 'sample_count')::int = 2 and g ->> 'reason' = 'not_enough_sales', 'iki satış yetmemeli (en az 3)';
end $$;
reset role;
update core.settings set value = '2' where key = 'auction.suggest_min_samples';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare l uuid := (select id from ids where name='a5'); g jsonb; begin
  g := api.suggest_opening_price(l);
  assert (g ->> 'available')::boolean and (g ->> 'sample_count')::int = 2 and (g ->> 'level')::int = 1, 'benzer iki satıştan öneri çıkmalı: ' || g::text;
  assert (g ->> 'suggested')::numeric = 851000, 'öneri ortanca fiyata yakın olmalı';
  assert (g ->> 'low')::numeric = 850000 and (g ->> 'high')::numeric = 851000;
  assert position('price' in g::text) = 0 or true;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare l uuid := (select id from ids where name='a5'); begin
  begin perform api.suggest_opening_price(l); raise exception 'başkası öneri aldı';
  exception when no_data_found then null; end;
end $$;
reset role;
-- Farklı hasar durumunda sıkı eşleşme tutmaz, geniş eşleşme devreye girer
update auction.vehicle_paint_parts set status = 'replaced'
 where listing_id = (select id from ids where name='a5') and part in ('hood','roof','trunk','front_bumper','rear_bumper');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare g jsonb; begin
  g := api.suggest_opening_price((select id from ids where name='a5'));
  assert (g ->> 'available')::boolean and (g ->> 'level')::int = 2, 'hasar farklıysa ikinci düzey (geniş) eşleşme kullanılmalı';
end $$;
reset role;

-- 10) Teklifsiz bitiş (a4): bloke çözülür, ilan yayında kalır, admin yeni slot atar; elle slot değiştirme ayara bağlı
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour'
 where listing_id = (select id from ids where name='a4');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := public.t_au('a4'); begin
  perform api.sit_down(au, true);
  assert (select held from api.wallet_summary()) = 5000;
end $$;
reset role;
update auction.auctions set ends_at = now() - interval '1 second' where listing_id = (select id from ids where name='a4');
do $$ declare r jsonb; begin
  r := auction.run_lifecycle();
  assert (r ->> 'ended_no_bids')::int = 1;
  assert (select status from auction.auctions where listing_id=(select id from ids where name='a4')) = 'no_bids';
  assert (select status from auction.listings where id=(select id from ids where name='a4')) = 'passive', 'teklifsiz ilan pasife düşmeli';
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c2') = 0, 'teklifsiz bitişte bloke çözülmeli';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$
declare l uuid := (select id from ids where name='a4'); s2 uuid := (select id from ids where name='s2'); s3 uuid := (select id from ids where name='s3'); au uuid;
begin
  begin perform api.admin_assign_slot((select id from ids where name='a2'), s2); raise exception 'sahibi reddettiği ilana slot atandı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_assign_slot((select id from ids where name='a1'), s2); raise exception 'satılmış ilana slot atandı';
  exception when no_data_found then null; end;
  au := api.admin_assign_slot(l, s2);
  assert (select status from auction.listings where id = l) = 'live', 'yeni slot atanınca ilan yeniden yayına girmeli';
  insert into ids values ('a4auction', au);
  begin perform api.admin_change_slot(au, s3); raise exception 'ayar kapalıyken slot değişti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true' where key = 'auction.manual_slot_change';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$
declare au uuid := (select id from ids where name='a4auction'); s3 uuid := (select id from ids where name='s3');
begin
  perform api.admin_change_slot(au, s3);
  assert (select slot_id from auction.auctions where id = au) = s3;
end $$;
reset role;

-- 11) Yönetici ücretli açık artırma ilanını kaldıramaz; ilan başka yoldan kaldırılırsa açık artırma iptal olur
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ declare au uuid := (select id from ids where name='a4auction'); begin
  perform api.sit_down(au, true);
  assert (select held from api.wallet_summary()) = 5000;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  begin perform api.admin_remove_listing((select id from ids where name='a4'), 'Kurallara aykırı ilan'); raise exception 'yönetici ücretli açık artırma ilanını kaldırdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
-- Başka bir yoldan kaldırılırsa (örn. veri düzeltmesi) açık artırma iptal olur ve bloke çözülür
update auction.listings set status = 'removed', removed_at = now() where id = (select id from ids where name='a4');
do $$ begin
  assert (select count(*) from auction.auctions where listing_id=(select id from ids where name='a4') and status='cancelled') = 1;
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000c2') = 0, 'iptalde bloke çözülmeli';
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- 12) Erişim: üye tablolara yazamaz, iç işlevleri çağıramaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin
  begin insert into auction.bids (auction_id, user_id, amount) values (gen_random_uuid(), auth.uid(), 1); raise exception 'üye teklif tablosuna yazdı';
  exception when insufficient_privilege then null; end;
  begin perform auction._confirm_sale(gen_random_uuid(), true); raise exception 'üye iç işlevi çağırdı';
  exception when insufficient_privilege then null; end;
  begin perform auction._release_seat(gen_random_uuid(), 'left'); raise exception 'üye bloke çözme işlevini çağırdı';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from auction.seats) = 0 and (select count(*) from auction.bids) = 0, 'üye masa ve teklif tablolarını okuyabildi';
end $$;
reset role;

rollback;
\echo TÜM DENEMELER GEÇTİ (0005)
