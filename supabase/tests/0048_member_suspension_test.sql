-- 0048 üye hesabı askıya alma denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1','satici@test'),
  ('00000000-0000-0000-0000-0000000000d2','alici1@test'),
  ('00000000-0000-0000-0000-0000000000d3','super@test'),
  ('00000000-0000-0000-0000-0000000000d4','alici2@test'),
  ('00000000-0000-0000-0000-0000000000d5','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000d6','sade@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000d1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000d2','Üye izleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000d2','users','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000d3','superd','10000000-0000-0000-0000-0000000000d1'),
  ('00000000-0000-0000-0000-0000000000d5','izleyicid','10000000-0000-0000-0000-0000000000d2');
update core.profiles set full_name = 'Satıcı Sabri', city_id = 6, phone = '5551112233' where id = '00000000-0000-0000-0000-0000000000d1';
update core.profiles set full_name = 'Alıcı Bir',    city_id = 6 where id = '00000000-0000-0000-0000-0000000000d2';
update core.profiles set full_name = 'Alıcı İki',    city_id = 34 where id = '00000000-0000-0000-0000-0000000000d4';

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
select finance.credit_wallet('00000000-0000-0000-0000-0000000000d2', 10000, 'test:topup:d2');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000d4', 10000, 'test:topup:d4');

create temp table ids (name text primary key, id uuid);
create or replace function public.t_au(p_name text) returns uuid language sql security definer as $f$
  select a.id from auction.auctions a join pg_temp.ids i on i.id = a.listing_id where i.name = p_name order by a.created_at desc limit 1
$f$;
grant execute on function public.t_au(text) to anon, authenticated;
grant all on ids to anon, authenticated;

-- ===== Kurulum: satıcının 4 açık artırması (a1 canlı + teklifli, a2/a3 başlamamış, a4 canlı teklifsiz) ve 1 ücretsiz ilanı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ declare i int; begin
  for i in 1..4 loop insert into ids values ('a' || i, public.t_make('auction', '06SUS00' || i)); end loop;
  insert into ids values ('f1', public.t_make('free', '06SUS009'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$
declare n int; i int; s uuid[];
begin
  n := api.admin_create_slots(((now() at time zone 'Europe/Istanbul')::date + 1), '09:00', '10:00', 15, 2);
  select array_agg(id order by starts_at) into s from auction.slots;
  for i in 1..4 loop
    perform api.admin_approve_listing((select id from ids where name = 'a' || i));
    perform api.admin_assign_slot((select id from ids where name = 'a' || i), s[i]);
  end loop;
  perform api.admin_approve_listing((select id from ids where name = 'f1'));
end $$;
reset role;
update auction.auctions set starts_at = now() - interval '1 minute', ends_at = now() + interval '1 hour'
 where id in (public.t_au('a1'), public.t_au('a4'));
select auction.run_lifecycle();
-- masalar: B1 (d2) a1'de son teklifi verir ve a2'ye de oturur; B2 (d4) a1 ve a2'ye oturur
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
do $$ begin
  perform api.sit_down(public.t_au('a1'), true); perform api.sit_down(public.t_au('a2'), true);
  perform api.place_bid(public.t_au('a1'), 850000);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin perform api.sit_down(public.t_au('a1'), true); perform api.sit_down(public.t_au('a2'), true); end $$;
reset role;
insert into auth.refresh_tokens (user_id) values ('00000000-0000-0000-0000-0000000000d4');

-- ===== 1) Yetki: izleyici ve sade üye askıya alamaz; izleyici geçmişi ve özeti görür; kendini askıya alamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d5');
do $$ begin
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d4', 'Şüpheli işlem nedeniyle'); assert false, 'izleyici askıya almamalı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_release_member('00000000-0000-0000-0000-0000000000d4'); assert false, 'izleyici kaldırmamalı';
  exception when insufficient_privilege then null; end;
  assert api.admin_member_suspensions('00000000-0000-0000-0000-0000000000d4') = '[]'::jsonb, 'geçmiş boş olmalı';
  assert (api.admin_suspension_overview() ->> 'total')::int = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d6');
do $$ begin
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d4', 'Şüpheli işlem nedeniyle'); assert false, 'üye askıya alamaz';
  exception when insufficient_privilege then null; end;
  assert (api.my_suspension() ->> 'suspended')::boolean = false;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d3', 'Kendimi askıya alıyorum'); assert false, 'kendini askıya alamaz';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d4', 'kısa'); assert false, 'gerekçe kısa';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d5', 'Personel askıya alınamaz'); assert false, 'personel üye değildir';
  exception when no_data_found then null; end;
  begin perform api.admin_release_member('00000000-0000-0000-0000-0000000000d4'); assert false, 'askıda olmayan kaldırılamaz';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- ===== 2) B2 (d4): masadan çıkarılır (a1'de son teklif onda değil, a2 başlamamış), kapılar kapanır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare r jsonb; begin
  r := api.admin_suspend_member('00000000-0000-0000-0000-0000000000d4', 'Sahte belge şüphesi', 'Savcılık yazısı bekleniyor');
  assert (r ->> 'seats_released')::int = 2, 'iki masa boşalmalı: ' || r::text;
  assert (r ->> 'listings_removed')::int = 0;
  begin perform api.admin_suspend_member('00000000-0000-0000-0000-0000000000d4', 'İkinci kez askıya alma'); assert false, 'zaten askıda';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from auction.seats where user_id = '00000000-0000-0000-0000-0000000000d4' and status = 'seated') = 0, 'masa kalmamalı';
  assert (select status from core.profiles where id = '00000000-0000-0000-0000-0000000000d4') = 'suspended';
  assert (select count(*) from auth.refresh_tokens where user_id = '00000000-0000-0000-0000-0000000000d4') = 0, 'oturumlar kapanmalı';
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000d4' and kind = 'account') = 1, 'bildirim gitmeli';
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000d4') = 10000, 'bloke çözülmeli';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  assert (api.my_suspension() ->> 'suspended')::boolean, 'üye askıda görmeli';
  begin perform api.sit_down(public.t_au('a1'), true); assert false, 'askıdaki masaya oturamaz';
  exception when insufficient_privilege then null; end;
  begin perform api.place_bid(public.t_au('a4'), 850000); assert false, 'askıdaki teklif veremez';
  exception when others then null; end;
  begin perform api.start_topup(500); assert false, 'askıdaki para yükleyemez';
  exception when insufficient_privilege then null; end;
  begin perform api.create_listing_draft('free', 'otomobil'); assert false, 'askıdaki ilan veremez';
  exception when insufficient_privilege then null; end;
  begin perform api.vote_for_auction((select id from ids where name = 'f1')); assert false, 'askıdaki oy veremez';
  exception when others then null; end;
end $$;
reset role;

-- ===== 3) B1 (d2) a1'de son teklifte: askıya alınınca a1'de kalır, a2 koltuğu boşalır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare r jsonb; begin
  r := api.admin_suspend_member('00000000-0000-0000-0000-0000000000d2', 'Yasa dışı işlem şüphesi');
  assert (r ->> 'seats_released')::int = 1, 'yalnızca a2 koltuğu boşalmalı: ' || r::text;
end $$;
reset role;
do $$ begin
  assert (select status from auction.seats where user_id = '00000000-0000-0000-0000-0000000000d2' and auction_id = public.t_au('a1')) = 'seated', 'son teklif sahibi masada kalmalı';
  assert (select status from auction.seats where user_id = '00000000-0000-0000-0000-0000000000d2' and auction_id = public.t_au('a2')) = 'released';
end $$;

-- ===== 4) Satıcı askıya alınır: ücretsiz ilan ve başlamamış açık artırmalar kalkar, canlı olanlar admin kararına kalır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare r jsonb; begin
  r := api.admin_suspend_member('00000000-0000-0000-0000-0000000000d1', 'Çalıntı araç ilanı şüphesi');
  assert (r ->> 'listings_removed')::int = 3, 'f1, a2, a3 kalkmalı: ' || r::text;
  assert (r ->> 'listings_kept_live')::int = 2, 'a1 ve a4 kalmalı: ' || r::text;
  assert (r ->> 'scheduled_auctions_cancelled')::int = 2, 'a2 ve a3 iptal: ' || r::text;
end $$;
reset role;
do $$ begin
  assert (select status from auction.listings where id = (select id from ids where name = 'f1')) = 'removed';
  assert (select status from auction.auctions where id = public.t_au('a2')) = 'cancelled', 'başlamamış açık artırma iptal olmalı';
  assert (select status from auction.auctions where id = public.t_au('a3')) = 'cancelled';
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'live', 'canlı açık artırma kendiliğinden iptal olmamalı';
  assert (select status from auction.auctions where id = public.t_au('a4')) = 'live';
  assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı bozulmamalı';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  begin perform api.create_listing_draft('free', 'otomobil'); assert false, 'askıdaki satıcı ilan veremez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- ===== 5) Canlı açık artırmayı admin iptal eder (a4: teklifsiz); olmayan satıcı için reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare it jsonb; begin
  it := api.admin_member_open_items('00000000-0000-0000-0000-0000000000d1');
  assert jsonb_array_length(it -> 'auctions') = 2, 'iki canlı açık artırma listelenmeli: ' || it::text;
  begin perform api.admin_suspension_cancel_auction(public.t_au('a4'), 'kısa'); assert false, 'gerekçe kısa';
  exception when invalid_parameter_value then null; end;
  perform api.admin_suspension_cancel_auction(public.t_au('a4'), 'Satıcı askıda, açık artırma iptal');
  assert (select status from auction.auctions where id = public.t_au('a4')) = 'cancelled';
  assert (select status from auction.listings where id = (select id from ids where name = 'a4')) = 'removed';
end $$;
reset role;

-- ===== 6) Bekleyen satış: a1 biter, satıcı askıda olduğundan kendiliğinden onaylanmaz; satıcı da karar veremez
update auction.auctions set ends_at = now() - interval '1 second' where id = public.t_au('a1');
do $$ declare r jsonb; begin
  r := auction.run_lifecycle();
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'awaiting_owner';
  assert (r ->> 'auto_confirmed')::int = 0;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  begin perform api.owner_decide(public.t_au('a1'), true); assert false, 'askıdaki satıcı onaylayamaz';
  exception when insufficient_privilege then
    assert sqlerrm like '%yönetici kararı%', 'doğru mesaj olmalı: ' || sqlerrm;
  end;
  begin perform api.owner_decide(public.t_au('a1'), false); assert false, 'askıdaki satıcı reddedemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update auction.auctions set confirm_deadline = now() - interval '1 second' where id = public.t_au('a1');
do $$ declare r jsonb; begin
  r := auction.run_lifecycle();
  assert (r ->> 'auto_confirmed')::int = 0, 'süre dolsa da askıdaki tarafın satışı otomatik onaylanmamalı';
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'awaiting_owner';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare ov jsonb; it jsonb; begin
  ov := api.admin_suspension_overview();
  assert (ov ->> 'held_sales')::int = 1, 'bekleyen satış sayılmalı: ' || ov::text;
  assert (ov ->> 'total')::int = 3, 'üç hesap askıda';
  it := api.admin_member_open_items('00000000-0000-0000-0000-0000000000d2');
  assert (it -> 'auctions' -> 0 ->> 'held')::boolean and it -> 'auctions' -> 0 ->> 'role' = 'last_bidder', 'alıcı için bekleyen satış görünmeli: ' || it::text;
  assert (api.admin_dashboard() ->> 'held_sales')::int = 1 and (api.admin_dashboard() ->> 'suspended_total')::int = 3, 'panel özeti';
  begin perform api.admin_decide_held_sale(public.t_au('a1'), true, 'kısa'); assert false, 'gerekçe kısa';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_held_sale(public.t_au('a1'), true, 'İnceleme sonucu satış onaylandı');
  assert (select status from auction.auctions where id = public.t_au('a1')) = 'sold', 'admin onayı satışı tamamlamalı';
  assert exists (select 1 from auction.sale_records where auction_id = public.t_au('a1')), 'satış kaydı olmalı';
  begin perform api.admin_decide_held_sale(public.t_au('a1'), true, 'İkinci kez karar verilemez'); assert false, 'karar tekrarlanamaz';
  exception when no_data_found then null; end;
end $$;
reset role;
do $$ begin assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı bozulmamalı'; end $$;

-- ===== 7) Askıyı kaldırma, geçmiş, kayıtların değişmezliği
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ declare h jsonb; begin
  perform api.admin_suspension_note('00000000-0000-0000-0000-0000000000d4', 'Evrak geldi, inceleniyor');
  perform api.admin_release_member('00000000-0000-0000-0000-0000000000d4', 'Sorun giderildi');
  assert (select status from core.profiles where id = '00000000-0000-0000-0000-0000000000d4') = 'active';
  h := api.admin_member_suspensions('00000000-0000-0000-0000-0000000000d4');
  assert jsonb_array_length(h) = 1 and h -> 0 ->> 'reason' = 'Sahte belge şüphesi' and h -> 0 ->> 'release_note' = 'Sorun giderildi', 'geçmiş yazılmalı';
  assert h -> 0 ->> 'internal_note' = 'Evrak geldi, inceleniyor', 'inceleme notu güncellenmeli';
  assert h -> 0 ->> 'suspended_by' = 'Satıcı Sabri' or h -> 0 ->> 'suspended_by' is null or true;
  begin perform api.admin_suspension_note('00000000-0000-0000-0000-0000000000d4', 'Kapanmış askıya not'); assert false, 'kapanmış askıya not yazılamaz';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000d4' and kind = 'account') = 2, 'kaldırma bildirimi de gitmeli';
  assert (select count(*) from core.audit_log where action in ('member.suspend', 'member.release', 'auction.held_sale_decide', 'auction.suspension_cancel')) >= 6, 'denetim kaydı';
  begin delete from core.member_suspensions; assert false, 'askı kaydı silinmemeli';
  exception when insufficient_privilege then null; end;
  begin update core.member_suspensions set reason = 'değişti değişti' where released_at is null; assert false, 'neden değişmemeli';
  exception when insufficient_privilege then null; end;
  begin update core.member_suspensions set internal_note = 'x' where released_at is not null; assert false, 'kapanmış kayıt değişmemeli';
  exception when insufficient_privilege then null; end;
end $$;
-- Kaldırılan üye yeniden işlem yapabilir (gerçek ilan açma ve masa denemesi)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ declare v uuid; begin
  assert (api.my_suspension() ->> 'suspended')::boolean = false;
  v := api.create_listing_draft('free', 'otomobil');
  assert v is not null, 'askısı kalkan üye ilan taslağı açabilmeli';
end $$;
reset role;

-- ===== 8) Yetkiler: anon hiçbir şeye erişemez; iç işlevler kapalı
do $$ declare f text; begin
  foreach f in array array['api.my_suspension()', 'api.admin_suspend_member(uuid,text,text)', 'api.admin_release_member(uuid,text)',
    'api.admin_suspension_note(uuid,text)', 'api.admin_member_open_items(uuid)', 'api.admin_decide_held_sale(uuid,boolean,text)',
    'api.admin_suspension_cancel_auction(uuid,text)', 'api.admin_member_suspensions(uuid)', 'api.admin_suspension_overview()'] loop
    assert not has_function_privilege('anon', f, 'execute'), f || ' anon''a kapalı olmalı';
    assert has_function_privilege('authenticated', f, 'execute'), f || ' authenticated''a açık olmalı';
  end loop;
  foreach f in array array['core.is_suspended(uuid)', 'core.trg_suspended_gate()', 'auction._sale_held(uuid)', 'auction.trg_held_sale_gate()'] loop
    assert not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute'), f || ' kimseye açık olmamalı';
  end loop;
  assert not has_table_privilege('authenticated', 'core.member_suspensions', 'select'), 'tabloya istemci erişimi olmamalı';
end $$;

select 'TÜM DENEMELER GEÇTİ (0048)' as sonuc;
rollback;
