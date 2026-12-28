-- 0056 Düğme düğme yetki: açık artırma, ücretsiz ilan, katalog, ayarlar (0001-0056 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b0','sahip@t'),
  ('00000000-0000-0000-0000-0000000000b1','super@t'),
  ('00000000-0000-0000-0000-0000000000b2','onayci@t'),
  ('00000000-0000-0000-0000-0000000000b3','retci@t'),
  ('00000000-0000-0000-0000-0000000000b4','ucretsizci@t'),
  ('00000000-0000-0000-0000-0000000000b5','bos@t'),
  ('00000000-0000-0000-0000-0000000000b6','katalogcu@t'),
  ('00000000-0000-0000-0000-0000000000b7','ayarci@t'),
  ('00000000-0000-0000-0000-0000000000b8','eski@t'),
  ('00000000-0000-0000-0000-0000000000b9','sahip2@t');

insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000b1','Süper', true),
  ('10000000-0000-0000-0000-0000000000b2','Onaycı', false),
  ('10000000-0000-0000-0000-0000000000b3','Retçi', false),
  ('10000000-0000-0000-0000-0000000000b4','Ücretsizci', false),
  ('10000000-0000-0000-0000-0000000000b5','Boş', false),
  ('10000000-0000-0000-0000-0000000000b6','Katalogcu', false),
  ('10000000-0000-0000-0000-0000000000b7','Ayarcı', false),
  ('10000000-0000-0000-0000-0000000000b8','Eski sistem', false);
-- Seviye: görmek için; yazma yetkisi yalnızca kutucuklardan gelir
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000b2','auction','view'),
  ('10000000-0000-0000-0000-0000000000b3','auction','view'),
  ('10000000-0000-0000-0000-0000000000b4','free_listing','view'),
  ('10000000-0000-0000-0000-0000000000b5','auction','view'),
  ('10000000-0000-0000-0000-0000000000b5','free_listing','view'),
  ('10000000-0000-0000-0000-0000000000b5','settings','view'),
  ('10000000-0000-0000-0000-0000000000b6','settings','view'),
  ('10000000-0000-0000-0000-0000000000b7','settings','view'),
  ('10000000-0000-0000-0000-0000000000b7','auction','view'),
  ('10000000-0000-0000-0000-0000000000b7','free_listing','view'),
  ('10000000-0000-0000-0000-0000000000b8','auction','approve'),
  ('10000000-0000-0000-0000-0000000000b8','free_listing','edit'),
  ('10000000-0000-0000-0000-0000000000b8','settings','edit');
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000b2','auction.listing.approve'),
  ('10000000-0000-0000-0000-0000000000b2','auction.listing.view_plate'),
  ('10000000-0000-0000-0000-0000000000b2','auction.slot.create'),
  ('10000000-0000-0000-0000-0000000000b3','auction.listing.reject'),
  ('10000000-0000-0000-0000-0000000000b4','free_listing.listing.approve'),
  ('10000000-0000-0000-0000-0000000000b4','free_listing.listing.remove'),
  ('10000000-0000-0000-0000-0000000000b4','free_listing.vote.remind'),
  ('10000000-0000-0000-0000-0000000000b6','catalog.brand.save'),
  ('10000000-0000-0000-0000-0000000000b7','auction.settings.edit'),
  ('10000000-0000-0000-0000-0000000000b7','settings.module.set'),
  ('10000000-0000-0000-0000-0000000000b7','settings.theme.edit'),
  ('10000000-0000-0000-0000-0000000000b7','settings.provider.secret'),
  ('10000000-0000-0000-0000-0000000000b7','settings.general.edit');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000b1','superb','10000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000b2','onayci','10000000-0000-0000-0000-0000000000b2'),
  ('00000000-0000-0000-0000-0000000000b3','retci','10000000-0000-0000-0000-0000000000b3'),
  ('00000000-0000-0000-0000-0000000000b4','ucretsizci','10000000-0000-0000-0000-0000000000b4'),
  ('00000000-0000-0000-0000-0000000000b5','bosb','10000000-0000-0000-0000-0000000000b5'),
  ('00000000-0000-0000-0000-0000000000b6','katalogcu','10000000-0000-0000-0000-0000000000b6'),
  ('00000000-0000-0000-0000-0000000000b7','ayarci','10000000-0000-0000-0000-0000000000b7'),
  ('00000000-0000-0000-0000-0000000000b8','eskib','10000000-0000-0000-0000-0000000000b8');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- İlan hazırlama (ilan kuralları sürümü yok; iletişim onayı bu denemede gerekmez)
update core.settings set value = 'false'::jsonb where key = 'listing.contact_consent_required';
update core.module_flags set enabled = true where module = 'auction';
create or replace function public.t_make56(p_kind text, p_plate text) returns uuid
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
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"original"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, auth.uid()::text||'/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  perform api.submit_listing(v_id);
  return v_id;
end $f$;
grant execute on function public.t_make56(text,text) to authenticated;

-- 1) Eylemler katalogta; yeni kutucuk hiçbir role kendiliğinden verilmedi (yalnızca eski seviye kuralıyla)
do $$ begin
  assert (select count(*) from core.permission_actions where key like 'auction.%' or key like 'free_listing.%' or key like 'catalog.%' or key like 'settings.%') = 35, '35 yeni eylem';
  assert not exists (select 1 from core.permission_actions where (key like 'auction.%' or key like 'free_listing.%' or key like 'catalog.%' or key like 'settings.%') and city_aware), 'il bazlı olmamalı';
  assert (select min_level from core.permission_actions where key = 'auction.listing.view_plate') = 'view', 'plaka: görme seviyesi';
end $$;

-- 2) Eski seviye -> kutucuk aktarımı (migration'daki aynı sorgu; "Eski sistem" rolü yetki kaybetmez)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where rp.area in ('auction', 'free_listing', 'settings') and rp.role_id = '10000000-0000-0000-0000-0000000000b8'
on conflict do nothing;
do $$ begin
  assert exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'auction.listing.approve'), 'approve -> onay kutucuğu';
  assert exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'auction.slot.create'), 'approve >= edit -> slot';
  assert exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'free_listing.listing.remove'), 'free edit -> kaldır';
  assert not exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'free_listing.listing.approve'), 'free edit onay kutucuğu almaz';
  assert exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'catalog.template.import'), 'settings edit -> katalog';
  assert exists (select 1 from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8' and action_key = 'settings.eids.secret'), 'settings edit -> EİDS';
end $$;

-- 3) Katalog: yalnızca "marka" kutucuğu olan marka ekler; model, alt model, toplu yükleme, donanım, şablon reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6');
do $$ declare b int; begin
  b := api.admin_save_brand(null, 'Deneme56 Marka', array['otomobil']);
  assert b is not null, 'marka eklendi';
  assert jsonb_array_length(api.admin_catalog_brands()) > 0, 'katalog görülür (settings görür)';
  begin perform api.admin_save_model(null, b, 'otomobil', 'Model56', true); raise exception 'model eklendi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_sub_model(null, 1, 'Alt56', true); raise exception 'alt model eklendi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_delete_sub_model(1); raise exception 'alt model silindi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_import_sub_models('[]'::jsonb); raise exception 'toplu alt model'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_feature_group(null, 'G56', 1, true); raise exception 'donanım grubu'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_feature(null, 1, 'D56', 1, true, null); raise exception 'donanım maddesi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_feature_template(null, 1, null, null, array[1]); raise exception 'şablon'; exception when insufficient_privilege then null; end;
  begin perform api.admin_delete_feature_template(1); raise exception 'şablon silme'; exception when insufficient_privilege then null; end;
  begin perform api.admin_import_feature_templates('[]'::jsonb); raise exception 'toplu şablon'; exception when insufficient_privilege then null; end;
end $$;
reset role;
-- Boş roller de marka ekleyemez; aal1 reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ begin
  begin perform api.admin_save_brand(null, 'Yok56', array['otomobil']); raise exception 'boş rol marka ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6', 'aal1');
do $$ begin
  begin perform api.admin_save_brand(null, 'Aal1_56', array['otomobil']); raise exception 'aal1 marka ekledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) İlanlar: onay, ret, plaka, kaldırma ayrı kutucuk
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b0');
reset role;
insert into core.profiles (id) values ('00000000-0000-0000-0000-0000000000b0') on conflict do nothing;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000b0', 100000, 'w56-top', 'test', 'a');
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b0');
insert into ids select 'a1', public.t_make56('auction', '34 AAA 561');
insert into ids select 'a2', public.t_make56('auction', '34 AAA 562');
insert into ids select 'a3', public.t_make56('auction', '34 AAA 563');
insert into ids select 'f1', public.t_make56('free', '34 FFF 561');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b9');
insert into ids select 'f2', public.t_make56('free', '34 FFF 562');
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');   -- yalnızca "reddeder"
do $$ begin
  begin perform api.admin_approve_listing((select id from ids where name = 'a1')); raise exception 'retçi onayladı'; exception when insufficient_privilege then null; end;
  assert (api.admin_get_listing((select id from ids where name = 'a1'))) ->> 'plate' is null, 'plaka kutucuğu yok: plaka görünmez';
  perform api.admin_reject_listing((select id from ids where name = 'a2'), 'Fotoğraflar yetersiz görünüyor');
  assert (select status from auction.listings where id = (select id from ids where name = 'a2')) = 'rejected', 'reddedildi';
  begin perform api.admin_reject_listing((select id from ids where name = 'f1'), 'Deneme reddi yetkisiz'); raise exception 'açık artırma retçisi ücretsiz ilanı reddetti'; exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');   -- onay + plaka + slot oluşturma
do $$ declare j jsonb; begin
  j := api.admin_get_listing((select id from ids where name = 'a1'));
  assert j ->> 'plate' is not null, 'plaka kutucuğu var: plaka görünür';
  begin perform api.admin_reject_listing((select id from ids where name = 'a1'), 'Onaycının reddi yetkisiz'); raise exception 'onaycı reddetti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_approve_listing((select id from ids where name = 'f1')); raise exception 'açık artırma onaycısı ücretsiz ilanı onayladı'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_slot(gen_random_uuid(), 3, true); raise exception 'slot düzenledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_slot_rule(null, 1, '09:00', '10:00', 1, '12:00', '13:00', true); raise exception 'kural ekledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_assign_slot((select id from ids where name = 'a1'), gen_random_uuid()); raise exception 'slot atadı'; exception when insufficient_privilege then null; end;
  begin perform api.admin_change_slot(gen_random_uuid(), gen_random_uuid()); raise exception 'slot değiştirdi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_decide_held_sale(gen_random_uuid(), true, 'Deneme karar yetkisiz'); raise exception 'satış kararı'; exception when insufficient_privilege then null; end;
  begin perform api.admin_suspension_cancel_auction(gen_random_uuid(), 'Deneme iptal yetkisiz'); raise exception 'açık artırma iptali'; exception when insufficient_privilege then null; end;
  -- slot oluşturma izni var (geçerli parametrelerle çalışır)
  perform api.admin_create_slots(current_date + 30, '10:00', '10:30', 15, 2);
  perform api.admin_approve_listing((select id from ids where name = 'a1'));
end $$;
reset role;
do $$ begin
  assert (select status from auction.listings where id = (select id from ids where name = 'a1')) <> 'pending_approval', 'onaylandı: onay kuyruğundan çıktı';
  assert exists (select 1 from core.audit_log where action = 'listing.view_plate' and entity_id = (select id::text from ids where name = 'a1')), 'plaka görüntüleme kaydı';
end $$;
-- Plakası görünmeyen kişi denetim kaydına "plaka görüntüledi" yazdırmaz
delete from core.audit_log where action = 'listing.view_plate' and false;
do $$ declare n0 int; begin select count(*) into n0 from core.audit_log where action = 'listing.view_plate'; perform set_config('t.n0', n0::text, true); end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ begin
  assert api.admin_get_listing((select id from ids where name = 'f1')) ->> 'plate' is null, 'boş rol plaka görmez';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action = 'listing.view_plate') = current_setting('t.n0')::int, 'plaka görmeyen için kayıt yazılmadı';
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');   -- ücretsiz: onay + kaldırma + hatırlatma
do $$ begin
  assert api.admin_get_listing((select id from ids where name = 'f2')) ->> 'plate' is null, 'ücretsizcide plaka kutucuğu yok';
  begin perform api.admin_reject_listing((select id from ids where name = 'f2'), 'Ücretsizci reddi yetkisiz'); raise exception 'ücretsizci reddetti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_approve_listing((select id from ids where name = 'a3')); raise exception 'ücretsizci açık artırma ilanını onayladı'; exception when insufficient_privilege then null; end;
  perform api.admin_approve_listing((select id from ids where name = 'f1'));
  -- hatırlatma yetkisi geçer (kayıt yok hatası, yetki hatası DEĞİL)
  begin perform api.admin_vote_remind(gen_random_uuid()); exception when insufficient_privilege then raise exception 'hatırlatma yetkisi çalışmadı'; when others then null; end;
  begin perform api.admin_vote_send_offer(gen_random_uuid()); raise exception 'teklif gönderdi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_vote_cancel(gen_random_uuid(), 'Deneme iptal gerekçesi'); raise exception 'teklif iptal etti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_vote_voters(gen_random_uuid()); raise exception 'oy verenleri gördü'; exception when insufficient_privilege then null; end;
  perform api.admin_remove_listing((select id from ids where name = 'f1'), 'Deneme: ilan kaldırıldı gerekçesi');
end $$;
reset role;
do $$ begin
  assert (select status from auction.listings where id = (select id from ids where name = 'f1')) = 'removed', 'ücretsiz ilan kaldırıldı';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');   -- onaycı ücretsiz ilanı kaldıramaz
do $$ begin
  begin perform api.admin_remove_listing((select id from ids where name = 'f2'), 'Onaycı kaldırma yetkisiz'); raise exception 'onaycı ücretsiz ilanı kaldırdı'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 5) Ayarlar, modül, görünüm, sağlayıcı anahtarı: kutucuğa göre
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b7');
do $$ begin
  perform api.admin_set_setting('auction.min_increment', '600'::jsonb);
  begin perform api.admin_set_setting('vote.threshold', '12'::jsonb); raise exception 'ücretsiz ayar değişti'; exception when insufficient_privilege then null; end;
  perform api.admin_set_setting('eids.max_retries', '4'::jsonb);
  perform api.admin_set_module('auction', true);
  perform api.admin_reset_theme();
  perform api.admin_set_provider_secret('resend.api_key', 're_deneme_anahtari_123');
  begin perform api.admin_save_package(1::smallint, 'Altın', 1000, 1, 1, 1, 1, true); raise exception 'paket tanımladı'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_eids_secret('company_code', 'abcdefgh'); raise exception 'EİDS anahtarı'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_eids_error_message('X', 'mesaj'); raise exception 'EİDS mesajı'; exception when insufficient_privilege then null; end;
  begin perform core.set_vehicle_type_flags('otomobil', true, true); raise exception 'sınıf izni'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (core.get_setting('auction.min_increment') #>> '{}')::int = 600, 'artış 600';
  assert (core.get_setting('eids.max_retries') #>> '{}')::int = 4, 'EİDS ayarı 4';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');   -- boş rol hiçbirini yapamaz
do $$ begin
  begin perform api.admin_set_setting('auction.min_increment', '700'::jsonb); raise exception 'boş rol ayar'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_module('auction', false); raise exception 'boş rol modül'; exception when insufficient_privilege then null; end;
  begin perform api.admin_reset_theme(); raise exception 'boş rol tema'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_provider_secret('resend.api_key', 're_deneme_anahtari_999'); raise exception 'boş rol anahtar'; exception when insufficient_privilege then null; end;
  begin perform api.admin_create_slots(current_date + 31, '10:00', '10:30', 15, 2); raise exception 'boş rol slot'; exception when insufficient_privilege then null; end;
  begin perform api.admin_provider_overview(); raise exception 'boş rol sağlayıcı özeti'; exception when insufficient_privilege then null; end;
end $$;
-- Listede "düzenlenebilir" işareti kutucuğa bağlı
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b7');
do $$ declare j jsonb; begin
  j := api.admin_list_settings();
  assert exists (select 1 from jsonb_array_elements(j) e where e ->> 'key' = 'auction.min_increment' and (e ->> 'editable')::boolean), 'açık artırma ayarı düzenlenebilir';
  assert exists (select 1 from jsonb_array_elements(j) e where e ->> 'key' = 'vote.threshold' and not (e ->> 'editable')::boolean), 'oy ayarı düzenlenemez';
end $$;
reset role;

-- 6) Logo yükleme: kutucuk; SEO görseli: genel alan düzenleme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b7');
do $$ begin
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000b7');
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'seo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000b7');
        raise exception 'genel yetkisi olmadan SEO görseli yüklendi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700002-abc123.png', '00000000-0000-0000-0000-0000000000b5');
        raise exception 'boş rol logo yükledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 7) Rol kaydı: bu alanlarda seviye hep "Görür"; kutucuk seçilince görür otomatik; yazma yetkisi kutucuktan
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare r uuid; r2 uuid; begin
  r := api.admin_save_role_v2(null, 'Slotçu56', 'deneme', '{"auction":"approve","settings":"edit"}'::jsonb, array['auction.slot.create']);
  r2 := api.admin_save_role_v2(null, 'Katalog56', 'deneme', '{}'::jsonb, array['catalog.brand.save', 'free_listing.vote.remind']);
  insert into ids values ('r1', r), ('r2', r2);
  begin perform api.admin_save_role_v2(null, 'Hata56', '', '{}'::jsonb, array['yok.boyle.eylem']); raise exception 'geçersiz eylem kabul'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ declare r uuid := (select id from ids where name = 'r1'); r2 uuid := (select id from ids where name = 'r2'); begin
  assert (select level from core.admin_role_permissions where role_id = r and area = 'auction') = 'view', 'açık artırma seviyesi görüre düştü';
  assert (select level from core.admin_role_permissions where role_id = r and area = 'settings') = 'view', 'ayarlar seviyesi görüre düştü';
  assert not exists (select 1 from core.admin_role_permissions where role_id = r and area = 'free_listing'), 'ücretsiz ilan alanı yok';
  assert (select count(*) from core.admin_role_actions where role_id = r) = 1, 'tek kutucuk';
  assert (select level from core.admin_role_permissions where role_id = r2 and area = 'settings') = 'view', 'katalog kutucuğu ayarlar görürü verir';
  assert (select level from core.admin_role_permissions where role_id = r2 and area = 'free_listing') = 'view', 'ücretsiz ilan görür';
  assert not exists (select 1 from core.admin_role_permissions where role_id = r2 and area = 'auction'), 'açık artırma alanı yok';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ begin
  begin perform api.admin_save_role_v2(null, 'Yetkisiz56', '', '{}'::jsonb, array['auction.slot.create']); raise exception 'süper olmayan rol kaydetti'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 8) Eski seviyeyle yazma artık geçmez (yalnızca kutucuk): "Eski sistem" rolünden kutucukları silince yazamaz
delete from core.admin_role_actions where role_id = '10000000-0000-0000-0000-0000000000b8';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b8');
do $$ begin
  begin perform api.admin_save_brand(null, 'EskiSeviye56', array['otomobil']); raise exception 'eski seviye marka ekledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_create_slots(current_date + 32, '10:00', '10:30', 15, 2); raise exception 'eski seviye slot'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_module('auction', false); raise exception 'eski seviye modül'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_setting('auction.min_increment', '800'::jsonb); raise exception 'eski seviye ayar'; exception when insufficient_privilege then null; end;
  begin perform api.admin_vote_remind(gen_random_uuid()); raise exception 'eski seviye hatırlatma'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 9) Süper yönetici hepsini yapar; anon ve üye hiçbirini
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  perform api.admin_save_brand(null, 'SuperMarka56', array['otomobil']);
  perform api.admin_create_slots(current_date + 33, '10:00', '10:30', 15, 2);
  perform api.admin_set_module('auction', true);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b0');
do $$ begin
  begin perform api.admin_save_brand(null, 'Uye56', array['otomobil']); raise exception 'üye marka ekledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_set_module('auction', false); raise exception 'üye modül'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert not has_function_privilege('anon', 'core._need_action(text,text)', 'execute'), 'yardımcı anon';
  assert not has_function_privilege('authenticated', 'core._need_action(text,text)', 'execute'), 'yardımcı authenticated';
  assert not has_function_privilege('anon', 'api.admin_save_role_v2(uuid,text,text,jsonb,text[])', 'execute'), 'rol kaydı anon';
  assert has_function_privilege('authenticated', 'api.admin_save_role_v2(uuid,text,text,jsonb,text[])', 'execute');
end $$;

-- 10) Eski yetki çağrısı kalmadı (auction/free_listing/settings düzenle-onayla seviyesi)
do $$ declare v text; begin
  select string_agg(n.nspname || '.' || p.proname, ', ') into v
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.prokind = 'f' and n.nspname in ('api', 'core', 'auction', 'finance', 'expertise', 'eids', 'legal', 'info', 'ads')
     and p.proname not in ('has_permission', '_catalog_guard', '_vote_guard')
     and pg_get_functiondef(p.oid) ~ 'has_permission\(\s*''?(auction|free_listing|settings)''?(::core\.permission_area)?,\s*''(edit|approve)''|_(catalog|vote)_guard\(''edit''\)|listing_area\(l\.kind\), ''approve''';
  assert v is null, 'eski yetki kalan işlevler: ' || coalesce(v, '');
end $$;

-- 11) Tutarlılık
do $$ begin assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık sorunu'; end $$;

rollback;
\echo TÜM DENEMELER GEÇTİ (0056)
