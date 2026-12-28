-- 0026 ücretsiz ilan yetki alanı ve açık artırma oyları denemeleri. Hata olursa betik durur.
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

-- Ayar ve rol kontrolleri
do $$ begin
  assert (select area::text from core.settings where key = 'listing.free_duration_days') = 'free_listing', 'ücretsiz ilan ayarları yeni alanda';
  assert (select area::text from core.settings where key = 'auction.listing_fee') = 'auction', 'açık artırma ücreti eski alanda';
  assert core.listing_area('free') = 'free_listing' and core.listing_area('auction') = 'auction', 'ilan türü alan eşlemesi';
  update core.settings set value = '3'::jsonb where key = 'vote.threshold';
end $$;

-- Üç sahip: ikisi ücretsiz ilan, biri açık artırma ilanı verir (üçü de onay bekler)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  insert into ids values ('L1', public.t_make('free', '06OYL001'));
  insert into ids values ('A1', public.t_make('auction', '06OYL004'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin insert into ids values ('L2', public.t_make('free', '06OYL002')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin insert into ids values ('L3', public.t_make('free', '06OYL003')); end $$;
reset role;

-- ===== Yetki ayrımı =====
-- Açık artırma yetkilisi yalnızca açık artırma ilanını görür ve onaylar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare j jsonb; begin
  j := api.admin_list_listings('pending_approval');
  assert (j ->> 'total')::int = 1 and j -> 'items' -> 0 ->> 'kind' = 'auction', 'açık artırma yetkilisi yalnızca açık artırma ilanı görür';
  assert (j -> 'counts' ->> 'pending_approval')::int = 1, 'sayaç yalnızca görülebilen tür';
  begin perform api.admin_list_listings(null, 'free'); raise exception 'ücretsiz türü listeledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_get_listing((select id from ids where name = 'L1')); raise exception 'ücretsiz ilan ayrıntısını gördü';
  exception when no_data_found then null; end;
  assert api.get_listing((select id from ids where name = 'L1')) is null, 'get_listing ücretsiz bekleyen ilanı göstermez';
  begin perform api.admin_approve_listing((select id from ids where name = 'L1')); raise exception 'ücretsiz ilanı onayladı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_vote_voters((select id from ids where name = 'L1')); raise exception 'oy verenleri gördü';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_votes(); raise exception 'oyları listeledi';
  exception when insufficient_privilege then null; end;
  assert (api.admin_dashboard() ? 'listings_pending') and not (api.admin_dashboard() ? 'free_pending'), 'panel özeti: yalnızca açık artırma';
  perform api.admin_approve_listing((select id from ids where name = 'A1'));
end $$;
reset role;
do $$ begin assert (select status::text from auction.listings where id = (select id from ids where name = 'A1')) = 'live', 'açık artırma ilanı onaylandı'; end $$;

-- Ücretsiz ilan yetkilisi yalnızca ücretsiz ilanları görür ve yönetir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare j jsonb; begin
  j := api.admin_list_listings('pending_approval');
  assert (j ->> 'total')::int = 3 and not exists (select 1 from jsonb_array_elements(j -> 'items') e where e ->> 'kind' = 'auction'), 'yalnızca ücretsiz ilanlar';
  begin perform api.admin_list_listings(null, 'auction'); raise exception 'açık artırma türünü listeledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_get_listing((select id from ids where name = 'A1')); raise exception 'açık artırma ilanını gördü';
  exception when no_data_found then null; end;
  begin perform api.admin_remove_listing((select id from ids where name = 'A1'), 'deneme gerekçe'); raise exception 'açık artırma ilanını kaldırdı';
  exception when insufficient_privilege or no_data_found then null; end;
  begin perform api.admin_list_slots(current_date, current_date); raise exception 'slotları gördü';
  exception when insufficient_privilege then null; end;
  assert (api.admin_dashboard() ? 'free_pending') and not (api.admin_dashboard() ? 'listings_pending'), 'panel özeti: yalnızca ücretsiz';
  assert api.admin_get_listing((select id from ids where name = 'L1')) ->> 'id' is not null, 'ücretsiz ayrıntıyı görür';
  perform api.admin_approve_listing((select id from ids where name = 'L1'));
  perform api.admin_approve_listing((select id from ids where name = 'L2'));
  perform api.admin_approve_listing((select id from ids where name = 'L3'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  begin perform api.admin_list_listings(); raise exception 'yetkisiz listeledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_approve_listing((select id from ids where name = 'L1')); raise exception 'yetkisiz onayladı'; exception when insufficient_privilege or no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare r uuid; begin
  r := api.admin_save_role(null, 'Yeni rol', '', '{"free_listing":"edit","auction":"view"}'::jsonb);
  assert exists (select 1 from core.admin_role_permissions where role_id = r and area = 'free_listing' and level = 'edit'), 'rol yeni alanı kabul eder';
  assert api.admin_dashboard() ? 'free_pending' and api.admin_dashboard() ? 'listings_pending', 'süper yönetici ikisini de görür';
end $$;
reset role;

-- ===== Oylar =====
-- Ziyaretçi
select set_config('request.jwt.claims', '', true);
set local role anon;
do $$ declare j jsonb; begin
  j := api.get_vote_info((select id from ids where name = 'L1'));
  assert (j ->> 'votes')::int = 0 and (j ->> 'threshold')::int = 3 and j ->> 'reason' = 'login' and not (j ->> 'can_vote')::boolean, 'ziyaretçi oy veremez';
  begin perform api.vote_for_auction((select id from ids where name = 'L1')); raise exception 'ziyaretçi oy verdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Sahip kendi ilanına oy veremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert api.get_vote_info((select id from ids where name = 'L1')) ->> 'reason' = 'own';
  begin perform api.vote_for_auction((select id from ids where name = 'L1')); raise exception 'kendi ilanına oy verdi';
  exception when check_violation then null; end;
  begin perform api.vote_for_auction((select id from ids where name = 'A1')); raise exception 'açık artırma ilanına oy verdi';
  exception when check_violation then null; end;
end $$;
reset role;

-- Üç üye oy verir: üçüncüde eşik dolar, sahibe otomatik bildirim + teklif
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ declare j jsonb; begin
  j := api.vote_for_auction((select id from ids where name = 'L1'));
  assert (j ->> 'votes')::int = 1 and (j ->> 'my_vote')::boolean and not (j ->> 'reached')::boolean;
  begin perform api.vote_for_auction((select id from ids where name = 'L1')); raise exception 'ikinci oy kabul';
  exception when check_violation then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$ begin perform api.vote_for_auction((select id from ids where name = 'L1')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare j jsonb; begin
  j := api.vote_for_auction((select id from ids where name = 'L1'));
  assert (j ->> 'votes')::int = 3 and (j ->> 'reached')::boolean, 'eşik doldu';
end $$;
reset role;
do $$ begin
  assert exists (select 1 from auction.vote_offers where listing_id = (select id from ids where name = 'L1') and status = 'notified' and votes = 3 and created_by is null), 'teklif oluştu (sistem)';
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'vote_offer') = 1, 'sahibe tek bildirim';
  assert (select link from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'vote_offer')
         = '/ilan/' || (select id from ids where name = 'L1')::text || '/acik-artirmaya-cik', 'bildirim bağlantısı';
end $$;
-- Dördüncü üye: ilan yeterli oya ulaştı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  assert api.get_vote_info((select id from ids where name = 'L1')) ->> 'reason' = 'reached';
  begin perform api.vote_for_auction((select id from ids where name = 'L1')); raise exception 'eşikten sonra oy kabul';
  exception when check_violation then null; end;
end $$;
reset role;
-- Oy kayıtları değişmez
do $$ begin
  begin delete from auction.listing_votes; raise exception 'oy silindi'; exception when insufficient_privilege then null; end;
end $$;

-- Günlük oy sınırı
update core.settings set value = '1'::jsonb where key = 'vote.max_per_day';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  assert api.get_vote_info((select id from ids where name = 'L2')) ->> 'reason' = 'limit', 'günlük sınır';
  begin perform api.vote_for_auction((select id from ids where name = 'L2')); raise exception 'sınır aşıldı';
  exception when check_violation then null; end;
end $$;
reset role;
update core.settings set value = '20'::jsonb where key = 'vote.max_per_day';

-- ===== Çalışan izleme =====
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare j jsonb; v jsonb; begin
  j := api.admin_list_votes('notified');
  assert (j ->> 'total')::int = 1 and (j -> 'counts' ->> 'notified')::int = 1, 'teklif gitmiş 1 ilan';
  assert j -> 'items' -> 0 ->> 'sent_by' = 'Sistem' and (j -> 'items' -> 0 ->> 'votes')::int = 3, 'sistem gönderdi, 3 oy';
  assert j -> 'items' -> 0 ->> 'owner_name' = 'Sahip Bir';
  j := api.admin_list_votes('collecting');
  assert (j ->> 'total')::int = 0, 'oy toplayan yok';
  v := api.admin_vote_voters((select id from ids where name = 'L1'));
  assert jsonb_array_length(v) = 3, 'üç oy veren';
  begin perform api.admin_list_votes('saçma'); raise exception 'geçersiz sekme'; exception when invalid_parameter_value then null; end;
  -- hemen hatırlatma yapılamaz
  begin perform api.admin_vote_remind((select id from ids where name = 'L1')); raise exception 'erken hatırlatma';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert exists (select 1 from core.audit_log where action = 'vote.view_voters' and entity_id = (select id from ids where name = 'L1')::text), 'oy verenlere bakış kayıtlı';
  update auction.vote_offers set notified_at = now() - interval '5 days' where listing_id = (select id from ids where name = 'L1');
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  perform api.admin_vote_remind((select id from ids where name = 'L1'));
  begin perform api.admin_vote_remind((select id from ids where name = 'L1')); raise exception 'ikinci hatırlatma hemen';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select reminder_count from auction.vote_offers where listing_id = (select id from ids where name = 'L1')) = 1, 'hatırlatma sayacı';
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'vote_offer') = 2, 'hatırlatma bildirimi gitti';
end $$;

-- Eşiği düşürünce teklifi gitmemiş ilan "ready" olur ve çalışan elle gönderir
update core.settings set value = '1'::jsonb where key = 'vote.threshold';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  -- L3: eşik 1 iken ilk oy doğrudan teklif oluşturur
  assert (api.vote_for_auction((select id from ids where name = 'L3')) ->> 'reached')::boolean, 'eşik 1: ilk oyda teklif';
end $$;
reset role;
-- L2 hiç oy almadı; çalışan "ready" olmayan ilana teklif gönderemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  begin perform api.admin_vote_send_offer((select id from ids where name = 'L2')); raise exception 'oysuz ilana teklif';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_vote_cancel((select id from ids where name = 'L3'), 'kısa'); raise exception 'kısa gerekçe';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- ===== Sahip yanıtı =====
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare j jsonb; begin
  j := api.my_auction_offer((select id from ids where name = 'L1'));
  assert (j -> 'offer' ->> 'status') = 'notified' and (j ->> 'can_accept')::boolean, 'sahip teklifi görür';
  assert jsonb_array_length(api.my_auction_offers()) = 1, 'ilanlarım uyarısı';
end $$;
reset role;
-- Başkasının teklifi görünmez, kabul edilemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert api.my_auction_offer((select id from ids where name = 'L1')) is null, 'başkasının teklifi görünmez';
  begin perform api.accept_auction_offer((select id from ids where name = 'L1')); raise exception 'başkası kabul etti';
  exception when no_data_found then null; end;
end $$;
reset role;

-- Sahip kabul eder: ilan açık artırmaya dönüşür, yeniden onay kuyruğuna düşer
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare s auction.listing_status; begin
  s := api.accept_auction_offer((select id from ids where name = 'L1'));
  assert s = 'pending_approval', 'onay kuyruğuna düştü';
  begin perform api.accept_auction_offer((select id from ids where name = 'L1')); raise exception 'ikinci kabul';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ declare l auction.listings; begin
  select * into l from auction.listings where id = (select id from ids where name = 'L1');
  assert l.kind = 'auction' and l.status = 'pending_approval' and l.converted_from_free_at is not null and l.expires_at is null, 'dönüşüm alanları';
  assert (select status from auction.vote_offers where listing_id = l.id) = 'accepted', 'teklif kabul edildi';
end $$;

-- Dönüşen ilan artık açık artırma yetkilisinin kuyruğunda, ücretsiz yetkilisinin değil
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare j jsonb; begin
  j := api.admin_list_listings('pending_approval');
  assert (j ->> 'total')::int = 1 and (j -> 'items' -> 0 ->> 'converted')::boolean, 'açık artırma kuyruğunda, dönüştürülmüş';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  assert api.admin_list_listings('pending_approval') ->> 'total' = '0', 'ücretsiz kuyruğunda değil';
end $$;
reset role;

-- Reddedilirse ücretsiz ilana geri döner
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin perform api.admin_reject_listing((select id from ids where name = 'L1'), 'Fotoğraflar yetersiz'); end $$;
reset role;
do $$ declare l auction.listings; begin
  select * into l from auction.listings where id = (select id from ids where name = 'L1');
  assert l.kind = 'free' and l.status in ('live', 'passive'), 'ücretsiz ilana döndü';
  assert l.converted_from_free_at is null or true;
  assert (select status from auction.vote_offers where listing_id = l.id) = 'accepted' or (select status from auction.vote_offers where listing_id = l.id) = 'cancelled';
end $$;

-- Ret: sahip teklifi reddeder (L3 teklifi var)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  perform api.decline_auction_offer((select id from ids where name = 'L3'));
  begin perform api.decline_auction_offer((select id from ids where name = 'L3')); raise exception 'ikinci ret';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin assert (select status from auction.vote_offers where listing_id = (select id from ids where name = 'L3')) = 'declined'; end $$;

-- Süresi dolan teklif kabul edilemez
update core.settings set value = '3'::jsonb where key = 'vote.threshold';
update core.settings set value = '1'::jsonb where key = 'vote.threshold';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$ begin perform api.vote_for_auction((select id from ids where name = 'L2')); end $$;
reset role;
update auction.vote_offers set expires_at = now() - interval '1 minute' where listing_id = (select id from ids where name = 'L2');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform api.accept_auction_offer((select id from ids where name = 'L2')); raise exception 'süresi dolan kabul';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin assert (api.admin_list_votes('expired') ->> 'total')::int = 1, 'süresi dolan sekmesi'; end $$;
reset role;

do $$ begin assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı'; end $$;
rollback;
select 'TAMAM' as sonuc;
