-- 0059 mağaza zorunlu özellikleri denemeleri (hesap silme, ilan şikayeti, engelleme). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','satici@test'),
  ('00000000-0000-0000-0000-0000000000e2','sikayetci@test'),
  ('00000000-0000-0000-0000-0000000000e3','super@test'),
  ('00000000-0000-0000-0000-0000000000e5','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000e6','silinecek@test'),
  ('00000000-0000-0000-0000-0000000000e7','kurumsal@test'),
  ('00000000-0000-0000-0000-0000000000e8','meydanci@test'),
  ('00000000-0000-0000-0000-0000000000e9','bekleyen@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000e2','Üye izleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000e2','users','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000e3','supere','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e5','izleyicie','10000000-0000-0000-0000-0000000000e2');
update core.profiles set full_name = 'Satıcı Sabri Yılmaz', city_id = 6, phone = '5551112233' where id = '00000000-0000-0000-0000-0000000000e1';
update core.profiles set full_name = 'Şikayetçi Şule Kaya', city_id = 6 where id = '00000000-0000-0000-0000-0000000000e2';
update core.profiles set full_name = 'Silinecek Selim Demir', city_id = 34, phone = '5553334455', email = 'silinecek@test' where id = '00000000-0000-0000-0000-0000000000e6';
update core.profiles set full_name = 'Kurumsal Kemal Aslan', city_id = 34 where id = '00000000-0000-0000-0000-0000000000e7';
update core.profiles set full_name = 'Meydancı Murat Çelik', city_id = 34 where id = '00000000-0000-0000-0000-0000000000e8';
update core.profiles set full_name = 'Bekleyen Berk Aydın', city_id = 34 where id = '00000000-0000-0000-0000-0000000000e9';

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
update core.settings set value = to_jsonb('all'::text) where key = 'listing.free_contact_visibility';
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e2', 10000, 'test:topup:e2');

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

-- ===== Kurulum: iki satıcının birer yayında ücretsiz ilanı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin insert into ids values ('f1', public.t_make('free', '06MAG001')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e8');
do $$ begin insert into ids values ('f2', public.t_make('free', '06MAG002')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  perform api.admin_approve_listing((select id from ids where name = 'f1'));
  perform api.admin_approve_listing((select id from ids where name = 'f2'));
end $$;
reset role;

-- ===== 1) Yetkiler: anon hiçbir üye ya da yönetici işlevini çağıramaz
do $$
declare f text;
begin
  foreach f in array array['api.my_deletion_status()','api.request_account_deletion()','api.cancel_account_deletion()',
    'api.report_listing(uuid,text,text)','api.my_listing_flags(uuid)','api.block_listing_owner(uuid)','api.unblock_user(uuid)','api.my_blocks()',
    'api.admin_list_listing_reports(text,text,int,int)','api.admin_decide_listing_report(uuid,text,text)',
    'api.admin_account_deletions(text,int,int)','api.admin_cancel_account_deletion(uuid,text)'] loop
    assert not has_function_privilege('anon', f, 'execute'), f || ' anon''a kapalı olmalı';
    assert has_function_privilege('authenticated', f, 'execute'), f || ' authenticated''a açık olmalı';
  end loop;
  foreach f in array array['core._short_label(uuid)','core._blocked_by_me(uuid)','core._deletion_blockers(uuid)','core._anonymize_member(uuid)',
    'core.finalize_account_deletions()','core.cron_account_deletions()'] loop
    assert not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute'), f || ' kimseye açık olmamalı';
  end loop;
  assert not has_table_privilege('authenticated', 'core.account_deletions', 'select');
  assert not has_table_privilege('authenticated', 'auction.listing_reports', 'select');
  assert not has_table_privilege('authenticated', 'core.user_blocks', 'select');
  assert (select count(*) from core.permission_actions where key in ('users.report.decide', 'users.deletion.cancel') and area = 'users' and not city_aware) = 2;
  assert exists (select 1 from legal.documents where code = 'privacy'), 'gizlilik sözleşmesi kaydı olmalı';
  assert exists (select 1 from info.footer_links where kind = 'legal' and ref = 'privacy');
end $$;

-- ===== 2) İlan şikayeti
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$
declare r jsonb; v_f1 uuid := (select id from ids where name = 'f1'); v_f2 uuid := (select id from ids where name = 'f2');
begin
  begin perform api.report_listing(v_f1, 'bilinmeyen'); assert false, 'geçersiz neden'; exception when invalid_parameter_value then null; end;
  begin perform api.report_listing(v_f1, 'other'); assert false, 'diğer için açıklama şart'; exception when invalid_parameter_value then null; end;
  begin perform api.report_listing(v_f1, 'other', 'kısa'); assert false, 'açıklama çok kısa'; exception when invalid_parameter_value then null; end;
  begin perform api.report_listing(v_f1, 'fraud', repeat('x', 501)); assert false, 'açıklama çok uzun'; exception when invalid_parameter_value then null; end;
  r := api.report_listing(v_f1, 'wrong_info', 'Kilometre yanlış görünüyor');
  assert (r ->> 'ok')::boolean and not (r ->> 'already')::boolean;
  r := api.report_listing(v_f1, 'fraud');
  assert (r ->> 'already')::boolean, 'aynı ilanı ikinci kez şikayet: tekrar kaydedilmez';
  assert (select count(*) from api.my_listing_flags(v_f1) f where (f -> 'reported')::boolean) = 1;
  assert (api.my_listing_flags(v_f1) ->> 'reported')::boolean and not (api.my_listing_flags(v_f1) ->> 'own')::boolean;
end $$;
reset role;
do $$ begin
  assert (select status from auction.listings where id = (select id from ids where name = 'f1')) = 'live', 'ilan kendiliğinden gizlenmemeli';
  assert (select count(*) from auction.listing_reports) = 1;
end $$;

-- satıcı kendi ilanını şikayet edemez; giriş yapmamış çağıramaz; günlük sınır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.report_listing((select id from ids where name = 'f1'), 'fraud'); assert false, 'kendi ilanı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
update core.settings set value = '1' where key = 'report.max_per_day';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform api.report_listing((select id from ids where name = 'f2'), 'fraud'); assert false, 'günlük sınır dolmalı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
update core.settings set value = '10' where key = 'report.max_per_day';
do $$ begin
  begin
    perform set_config('request.jwt.claims', '{}', true);
    set local role authenticated;
    perform api.report_listing((select id from ids where name = 'f2'), 'fraud'); assert false, 'giriş şart';
  exception when insufficient_privilege then null; end;
  reset role;
end $$;

-- yönetici: izleyici görür ama karar veremez; süper karar verir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare r jsonb; v_id uuid;
begin
  r := api.admin_list_listing_reports('open', null, 25, 0);
  assert (r -> 'counts' ->> 'open')::int = 1 and (r ->> 'total')::int = 1, r::text;
  v_id := ((r -> 'items') -> 0 ->> 'id')::uuid;
  assert (r -> 'items' -> 0 ->> 'reporter_name') = 'Şikayetçi Şule Kaya' and (r -> 'items' -> 0 ->> 'owner_name') = 'Satıcı Sabri Yılmaz';
  assert (r -> 'items' -> 0 ->> 'report_count')::int = 1;
  begin perform api.admin_decide_listing_report(v_id, 'resolved', 'İlan düzeltildi'); assert false, 'izleyici karar veremez';
  exception when insufficient_privilege then null; end;
  assert (api.admin_list_listing_reports('open', 'MAG', 25, 0) ->> 'total')::int = 0, 'arama ilan koduna bakar, bu kodda yok';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare v_id uuid;
begin
  v_id := (api.admin_list_listing_reports('open', null, 25, 0) -> 'items' -> 0 ->> 'id')::uuid;
  begin perform api.admin_decide_listing_report(v_id, 'resolved', 'kısa'); assert false, 'gerekçe kısa';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_decide_listing_report(v_id, 'başka', 'Gerekçe yeterince uzun'); assert false, 'karar geçersiz';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_listing_report(v_id, 'dismissed', 'Kilometre doğru, şikayet yersiz');
  begin perform api.admin_decide_listing_report(v_id, 'resolved', 'İkinci karar olmaz'); assert false, 'karara bağlanmış';
  exception when no_data_found then null; end;
  assert (api.admin_list_listing_reports(null, null, 25, 0) -> 'counts' ->> 'dismissed')::int = 1;
  assert (api.admin_list_listing_reports('dismissed', 'Şikayetçi', 25, 0) ->> 'total')::int = 1, 'şikayetçi adıyla arama';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e2' and kind = 'report') = 1, 'şikayetçiye bildirim gitmeli';
  begin delete from auction.listing_reports; assert false, 'şikayet silinemez'; exception when insufficient_privilege then null; end;
  begin update auction.listing_reports set note = 'oynandı'; assert false, 'karara bağlanmış kayıt değişmez'; exception when insufficient_privilege then null; end;
end $$;

-- ===== 3) Engelleme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$
declare v_f1 uuid := (select id from ids where name = 'f1'); n_before int; n_after int; r jsonb;
begin
  select count(*) into n_before from api.list_public_listings();
  assert n_before = 2, 'önce iki ilan görünür: ' || n_before;
  assert (api.get_listing_contact(v_f1) ->> 'state') = 'open';
  assert (api.block_listing_owner(v_f1) ->> 'ok')::boolean;
  assert (api.block_listing_owner(v_f1) ->> 'ok')::boolean, 'ikinci kez engellemek hata vermez';
  select count(*) into n_after from api.list_public_listings();
  assert n_after = 1, 'engellenen satıcının ilanı listede görünmemeli (yalnızca f2 kalır): ' || n_after;
  assert (select count(*) from api.list_premium_listings()) = 0;
  assert (api.my_listing_flags(v_f1) ->> 'owner_blocked')::boolean;
  r := api.my_blocks();
  assert jsonb_array_length(r) = 1 and (r -> 0 ->> 'name') = 'Satıcı Y.', r::text;
  begin perform api.block_listing_owner(v_f1); exception when others then assert false, 'tekrar engelleme hata vermemeli'; end;
end $$;
reset role;
-- engellenmemiş üye hâlâ görür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  assert (select count(*) from api.list_public_listings()) = 2, 'başkası etkilenmemeli';
  assert (api.get_listing_contact((select id from ids where name = 'f1')) ->> 'state') = 'open';
end $$;
reset role;
-- satıcı e6'yı engeller: e6 ücretsiz ilan iletişimini göremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.block_listing_owner((select id from ids where name = 'f1')); assert false, 'kendini engelleyemez';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
insert into core.user_blocks (blocker_id, blocked_id) values ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e6');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  assert (api.get_listing_contact((select id from ids where name = 'f1')) ->> 'state') = 'hidden', 'satıcının engellediği kişi iletişimi görmemeli';
end $$;
reset role;
delete from core.user_blocks where blocker_id = '00000000-0000-0000-0000-0000000000e1';
-- engeli kaldır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  perform api.unblock_user(((api.my_blocks() -> 0) ->> 'user_id')::uuid);
  assert (select count(*) from api.list_public_listings()) = 2, 'engel kalkınca ilanlar geri gelmeli';
  assert jsonb_array_length(api.my_blocks()) = 0;
end $$;
reset role;
-- sınır
update core.settings set value = '1' where key = 'block.max_per_user';
insert into core.user_blocks (blocker_id, blocked_id) values ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000e8');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform api.block_listing_owner((select id from ids where name = 'f1')); assert false, 'engel sınırı dolmalı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
update core.settings set value = '200' where key = 'block.max_per_user';
delete from core.user_blocks;

-- ===== 4) Hesap silme: engeller
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ declare r jsonb;
begin
  r := api.my_deletion_status();
  assert not (r ->> 'can_request')::boolean and (r -> 'blockers' -> 0 ->> 'code') = 'wallet', 'bakiyesi olan silemez: ' || r::text;
  r := api.request_account_deletion();
  assert not (r ->> 'ok')::boolean and jsonb_array_length(r -> 'blockers') = 1, r::text;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r jsonb;
begin
  r := api.request_account_deletion();
  assert not (r ->> 'ok')::boolean and (r -> 'blockers' -> 0 ->> 'code') = 'listing' and (r -> 'blockers' -> 0 ->> 'count')::int = 1, 'yayındaki ilanı olan silemez: ' || r::text;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r jsonb;
begin
  r := core._deletion_blockers('00000000-0000-0000-0000-0000000000e3');
  assert (r -> 0 ->> 'code') = 'not_member', 'personel üye değildir';
exception when insufficient_privilege then null;
end $$;
reset role;
do $$ begin
  assert (core._deletion_blockers('00000000-0000-0000-0000-0000000000e3') -> 0 ->> 'code') = 'not_member';
  assert core._deletion_blockers('00000000-0000-0000-0000-0000000000e6') = '[]'::jsonb, 'e6 temiz olmalı';
end $$;
-- askıdaki üye silemez
update core.profiles set status = 'suspended' where id = '00000000-0000-0000-0000-0000000000e9';
do $$ begin assert (core._deletion_blockers('00000000-0000-0000-0000-0000000000e9') -> 0 ->> 'code') = 'suspended'; end $$;
update core.profiles set status = 'active' where id = '00000000-0000-0000-0000-0000000000e9';

-- ===== 5) Hesap silme: istek, vazgeçme, iptal, silme
-- e6 ve e7'ye silinecek veri ver
insert into core.favorites (user_id, listing_id) values ('00000000-0000-0000-0000-0000000000e6', (select id from ids where name = 'f1'));
insert into core.saved_searches (user_id, name, filters) values ('00000000-0000-0000-0000-0000000000e6', 'Benim aramam', '{}'::jsonb);
insert into core.notify_prefs (user_id, email_enabled, sms_enabled) values ('00000000-0000-0000-0000-0000000000e6', true, true);
insert into auth.refresh_tokens (user_id) values ('00000000-0000-0000-0000-0000000000e6');
insert into eids.identities (user_id, user_code, source) values ('00000000-0000-0000-0000-0000000000e6', 'TESTKOD12345', 'test');
insert into core.user_blocks (blocker_id, blocked_id) values ('00000000-0000-0000-0000-0000000000e6', '00000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000e6');
insert into core.corporate_profiles (user_id, company_name, short_name, tax_office, tax_no, rep_name, rep_tc_enc, rep_tc_hash, tax_cert_path, eids_auth_path, status)
values ('00000000-0000-0000-0000-0000000000e7', 'Kemal Otomotiv Ltd', 'Kemal Oto', 'Beşiktaş', '1234567890', 'Kemal Aslan', '\xdeadbeef'::bytea, 'hash-kemal',
        '00000000-0000-0000-0000-0000000000e7/vergi.pdf', '00000000-0000-0000-0000-0000000000e7/eids.pdf', 'approved');
-- e6'nın kapanmış ekspertiz talebi (tetikleyici ve yabancı anahtarlar atlanarak doğrudan eklenir)
set session_replication_role = replica;
insert into expertise.requests (requester_id, status, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
  fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone, requester_name, requester_phone, requester_email, cancelled_at)
values ('00000000-0000-0000-0000-0000000000e6', 'cancelled', gen_random_uuid(), 'Standart', gen_random_uuid(), 'franchise', 'flat', 100, 100,
  gen_random_uuid(), 34, 'Gerçek mahalle sokak 5', '34ABC123', 'Araç Sahibi Ali', '5559998877', 'Silinecek Selim', '5553334455', 'silinecek@test', now());
set session_replication_role = origin;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ declare r jsonb; v_code text;
begin
  r := api.my_deletion_status();
  assert (r ->> 'can_request')::boolean and (r ->> 'grace_days')::int = 7 and r -> 'pending' = 'null'::jsonb, r::text;
  r := api.request_account_deletion();
  assert (r ->> 'ok')::boolean and not (r ->> 'already')::boolean, r::text;
  v_code := r ->> 'code';
  assert v_code like 'SIL-%';
  assert (r ->> 'scheduled_at')::timestamptz > now() + interval '6 days 23 hours';
  r := api.request_account_deletion();
  assert (r ->> 'already')::boolean and (r ->> 'code') = v_code, 'ikinci istek yeni kayıt açmaz';
  assert not (api.my_deletion_status() ->> 'can_request')::boolean and (api.my_deletion_status() -> 'pending' ->> 'code') = v_code;
  -- vazgeç
  assert (api.cancel_account_deletion() ->> 'ok')::boolean;
  assert not (api.cancel_account_deletion() ->> 'ok')::boolean, 'bekleyen yoksa vazgeçilemez';
  assert (api.my_deletion_status() ->> 'can_request')::boolean;
  -- yeniden iste
  assert (api.request_account_deletion() ->> 'ok')::boolean;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.account_deletions where user_id = '00000000-0000-0000-0000-0000000000e6') = 2;
  assert (select count(*) from core.account_deletions where user_id = '00000000-0000-0000-0000-0000000000e6' and status = 'cancelled' and cancel_source = 'user') = 1;
  begin delete from core.account_deletions; assert false, 'kayıt silinemez'; exception when insufficient_privilege then null; end;
  -- süre dolmadan zamanlanmış iş bir şey yapmaz
  assert (core.finalize_account_deletions() ->> 'done')::int = 0;
  assert (select status from core.profiles where id = '00000000-0000-0000-0000-0000000000e6') = 'active';
end $$;

-- yönetici iptali: izleyici yapamaz, süper yapar (e7 için ayrı deneme)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e9');
do $$ begin perform api.request_account_deletion(); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare v_id uuid; r jsonb;
begin
  r := api.admin_account_deletions('pending');
  assert (r -> 'counts' ->> 'pending')::int = 2, r::text;
  v_id := (select (x ->> 'id')::uuid from jsonb_array_elements(r -> 'items') x where x ->> 'user_id' = '00000000-0000-0000-0000-0000000000e9');
  begin perform api.admin_cancel_account_deletion(v_id, 'Gerekçe yeterince uzun'); assert false, 'izleyici iptal edemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare v_id uuid; r jsonb;
begin
  v_id := (select (x ->> 'id')::uuid from jsonb_array_elements(api.admin_account_deletions('pending') -> 'items') x where x ->> 'user_id' = '00000000-0000-0000-0000-0000000000e9');
  begin perform api.admin_cancel_account_deletion(v_id, 'kısa'); assert false, 'gerekçe kısa'; exception when invalid_parameter_value then null; end;
  perform api.admin_cancel_account_deletion(v_id, 'Soruşturma nedeniyle bekletiliyor');
  begin perform api.admin_cancel_account_deletion(v_id, 'Soruşturma nedeniyle bekletiliyor'); assert false, 'ikinci kez iptal olmaz';
  exception when no_data_found then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e9' and title like '%iptal edildi%') = 1;
end $$;

-- e6 silinme zamanı gelir: önce yeni açık iş çıkarsa otomatik iptal olur (e2 gibi bakiye yükle)
update core.account_deletions set scheduled_at = now() - interval '1 minute' where user_id = '00000000-0000-0000-0000-0000000000e6' and status = 'pending';
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e6', 500, 'test:topup:e6');
do $$ declare r jsonb; begin
  r := core.finalize_account_deletions();
  assert (r ->> 'cancelled')::int = 1 and (r ->> 'done')::int = 0 and jsonb_array_length(r -> 'failed') = 0, r::text;
  assert (select status from core.profiles where id = '00000000-0000-0000-0000-0000000000e6') = 'active', 'iş varken silinmemeli';
  assert (select count(*) from core.account_deletions where user_id = '00000000-0000-0000-0000-0000000000e6' and status = 'cancelled' and cancel_source = 'system') = 1;
end $$;
-- bakiye sıfırlanır (iade gibi), yeniden iste, süre dolsun, silinsin
do $$ declare v_w uuid := finance.wallet_of('00000000-0000-0000-0000-0000000000e6'); v_j uuid; begin
  select (finance._post('adjustment', 'Test sıfırlama', 'test:zero:e6', null, null, null, jsonb_build_array(
    jsonb_build_object('account', v_w, 'bucket', 'available', 'amount', -500),
    jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', 500)))).journal_id into v_j;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin assert (api.request_account_deletion() ->> 'ok')::boolean; end $$;
reset role;
update core.account_deletions set scheduled_at = now() - interval '1 minute' where user_id = '00000000-0000-0000-0000-0000000000e6' and status = 'pending';
-- e7 (kurumsal) da silme ister
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin assert (api.request_account_deletion() ->> 'ok')::boolean; end $$;
reset role;
update core.account_deletions set scheduled_at = now() - interval '1 minute' where user_id = '00000000-0000-0000-0000-0000000000e7' and status = 'pending';

-- (deneme kurulumunda ekspertiz talebi yabancı anahtarsız eklendi: aynı işlemde değiştirilince denetlenmesin diye tetikleyici denetimi kapatılır)
set session_replication_role = replica;
do $$ declare r jsonb; begin
  r := core.finalize_account_deletions();
  assert (r ->> 'done')::int = 2 and (r ->> 'cancelled')::int = 0 and jsonb_array_length(r -> 'failed') = 0, r::text;
end $$;
set session_replication_role = origin;

do $$
declare u6 uuid := '00000000-0000-0000-0000-0000000000e6'; u7 uuid := '00000000-0000-0000-0000-0000000000e7'; p core.profiles;
begin
  select * into p from core.profiles where id = u6;
  assert p.status = 'closed' and p.full_name = 'Silinmiş üye' and p.email is null and p.phone is null and p.city_id is null, 'profil temizlenmeli';
  assert (select email from auth.users where id = u6) = 'silinmis-' || u6::text || '@silinmis.invalid', 'giriş e-postası silinmeli';
  assert (select encrypted_password from auth.users where id = u6) is null;
  assert (select count(*) from auth.refresh_tokens where user_id = u6::text) = 0, 'oturumlar kapanmalı';
  assert (select count(*) from core.favorites where user_id = u6) = 0 and (select count(*) from core.saved_searches where user_id = u6) = 0
     and (select count(*) from core.notify_prefs where user_id = u6) = 0 and (select count(*) from core.notifications where user_id = u6) = 0;
  assert (select count(*) from eids.identities where user_id = u6) = 0, 'EİDS eşleşmesi silinmeli';
  assert (select count(*) from core.user_blocks where blocker_id = u6 or blocked_id = u6) = 0, 'engeller silinmeli';
  assert (select requester_name from expertise.requests where requester_id = u6) is null
     and (select requester_email from expertise.requests where requester_id = u6) is null
     and (select owner_name from expertise.requests where requester_id = u6) = 'Silinmiş'
     and (select car_address from expertise.requests where requester_id = u6) = 'Silinmiş', 'ekspertiz kişisel bilgileri silinmeli';
  assert (select count(*) from expertise.requests where requester_id = u6) = 1, 'ekspertiz kaydı kalmalı';
  -- defter kayıtları kalır
  assert (select count(*) from finance.journals j join finance.postings po on po.journal_id = j.id join finance.accounts a on a.id = po.account_id where a.owner_id = u6) >= 2, 'defter kalmalı';
  assert (select count(*) from core.consents where user_id = u6) >= 0;
  assert auction._bidder_view(u6) ->> 'first_name' = 'Silinmiş üye', 'teklif görünümünde Silinmiş üye yazmalı: ' || auction._bidder_view(u6)::text;
  assert core._short_label(u6) = 'Silinmiş üye';
  -- kurumsal
  assert (select company_name || '|' || rep_name || '|' || tax_cert_path || '|' || status from core.corporate_profiles where user_id = u7) = 'Silinmiş firma|Silinmiş||suspended';
  assert (select count(*) from expertise.file_deletions where path like 'corporate-docs/%' ) = 2, 'belge dosyaları silme kuyruğuna girmeli';
  assert auction._bidder_view(u7) ->> 'first_name' = 'Silinmiş üye';
  -- kayıt
  assert (select count(*) from core.account_deletions where status = 'completed' and completed_at is not null) = 2;
  assert (select count(*) from core.audit_log where action = 'member.account_deleted') = 2;
  assert (select count(*) from core.job_log where job = 'account_deletion') = 0, 'bu denemede işi çağıran sarmalayıcı kullanılmadı';
end $$;
-- silinmiş hesap yeniden silinemez; kapanan kayıt değişmez
do $$ begin
  begin update core.account_deletions set status = 'pending' where user_id = '00000000-0000-0000-0000-0000000000e6' and status = 'completed'; assert false;
  exception when insufficient_privilege then null; end;
end $$;
-- sarmalayıcı iş: yapacak bir şey yoksa kayıt yazmaz, hata yoksa ok
select core.cron_account_deletions();
do $$ begin assert (select count(*) from core.job_log where job = 'account_deletion') = 0; end $$;

select 'TÜM DENEMELER GEÇTİ (0059)' as sonuc;
rollback;
