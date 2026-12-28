-- 0039 sözleşmeler ve iletişim onayı denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

update core.settings set value = 'false'::jsonb where key = 'listing.location_required';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','super@test'),
  ('00000000-0000-0000-0000-0000000000a2','yetkisiz@test'),
  ('00000000-0000-0000-0000-0000000000b1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000b2','uye2@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper', true),
  ('10000000-0000-0000-0000-0000000000a2','Yetkisiz', false);
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a1','supera','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a2','yetkisiza','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Taslak ilan hazırlama (gönderme dahil değil)
create or replace function public.t_draft(p_plate text) returns uuid
language plpgsql as $f$
declare v_id uuid; v_brand int; v_model int; i int;
begin
  select m.brand_id, m.id into v_brand, v_model from core.models m join core.brands b on b.id=m.brand_id
   where b.name='Toyota' and m.vehicle_type='otomobil' and m.name='Corolla' limit 1;
  v_id := api.create_listing_draft('free', 'otomobil');
  perform api.update_listing_draft(v_id, jsonb_build_object(
    'title','Temiz aile aracı ' || p_plate,'description','Bakımlı, düzenli servis kayıtlı, hasarsız araç.','price',850000,
    'city_id',6,'district_id',(select id from core.districts where city_id=6 order by id limit 1),
    'km',85000,'fuel','benzin','gear','manuel','body','sedan','color','beyaz','tramer_status','none'));
  perform api.verify_plate_test(v_id, p_plate, v_brand, v_model, 2018::smallint);
  perform api.set_listing_paint_parts(v_id, '{"front_bumper":"original","hood":"original","roof":"original","trunk":"original","rear_bumper":"original","front_left_fender":"original","front_right_fender":"original","rear_left_fender":"original","rear_right_fender":"original","front_left_door":"original","front_right_door":"original","rear_left_door":"original","rear_right_door":"painted"}'::jsonb);
  for i in 1..5 loop perform api.add_listing_photo(v_id, auth.uid()::text||'/'||v_id||'/'||i||'.jpg', i::smallint); end loop;
  return v_id;
end $f$;
grant execute on function public.t_draft(text) to authenticated;
create or replace function public.t_cnt(p_sql text) returns bigint language plpgsql security definer set search_path = pg_temp as $f$
declare n bigint; begin execute p_sql into n; return n; end $f$;
grant execute on function public.t_cnt(text) to authenticated, anon;
update core.module_flags set enabled = true where module = 'auction';
update core.settings set value = to_jsonb('auto'::text) where key = 'listing.approval_mode';
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated, anon;

-- 1) Başlangıç kayıtları: 8 sözleşme, hiçbirinin sürümü yok, 5 kısa metin
do $$ begin
  assert (select count(*) from legal.documents) = 8, '8 başlangıç sözleşmesi';
  assert (select count(*) from legal.document_versions) = 0, 'içerik yok';
  assert (select count(*) from core.settings where key like 'text.%') = 5, '5 metin ayarı';
end $$;

-- 2) Sürümü olmayan sözleşme hiçbir yerde istenmez
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert api.list_legal_documents('listing') = '[]'::jsonb, 'içeriksiz sözleşme listelenmez';
  assert api.get_legal_document('terms') is null, 'içeriksiz sözleşme okunmaz';
  begin perform api.my_legal_pending('listing'); raise exception 'anonim bekleyenleri okudu';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_legal_documents(); raise exception 'anonim yönetici listesini okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Yetkisiz yönetici ve aal1 yönetici yazamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  begin perform api.admin_publish_legal_version('listing_rules', 'Metin', null); raise exception 'yetkisiz yayınladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'aal1');
do $$ begin
  begin perform api.admin_legal_documents(); raise exception 'aal1 yönetici okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) Süper yönetici sözleşme yayınlar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare v int; t jsonb; begin
  v := api.admin_publish_legal_version('listing_rules', E'1. Madde\nİlan verenin sorumlulukları.', null, 'ilk sürüm');
  assert v = 1, 'ilk sürüm 1';
  v := api.admin_publish_legal_version('listing_rules', 'Güncel metin', null, null);
  assert v = 2, 'ikinci sürüm 2';
  assert public.t_cnt('select count(*) from legal.document_versions where doc_code = ''listing_rules''') = 2, 'eski sürüm kalır';
  begin perform api.admin_publish_legal_version('listing_rules', '   ', null); raise exception 'boş yayınlandı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_publish_legal_version('listing_rules', null, 'baska/x.pdf'); raise exception 'yanlış klasör';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_publish_legal_version('yok_boyle', 'x', null); raise exception 'olmayan sözleşme';
  exception when no_data_found then null; end;
  begin update legal.document_versions set body = 'oynama' where doc_code = 'listing_rules'; raise exception 'sürüm değişti';
  exception when others then if sqlerrm = 'sürüm değişti' then raise; end if; end;
  v := api.admin_publish_legal_version('auction_rules', null, 'auction_rules/sartlar.pdf', 'PDF');
  assert v = 1;
  t := api.admin_legal_documents();
  assert jsonb_array_length(t) = 8, 'liste 8 satır';
  assert (select (x ->> 'version')::int from jsonb_array_elements(t) x where x ->> 'code' = 'listing_rules') = 2;
  assert jsonb_array_length(api.admin_legal_versions('listing_rules')) = 2;
  -- yeni sözleşme ve geçersiz yer
  perform api.admin_save_legal_document('guvence_ek', 'Güvence ek metni', array['expertise'], true, true, 80);
  begin perform api.admin_save_legal_document('kotu_yer', 'Kötü yer', array['bilinmeyen'], true, true, 90); raise exception 'geçersiz yer kabul edildi';
  exception when check_violation then null; end;
  begin perform api.admin_save_legal_document('Kotu Kod', 'Kötü kod', array[]::text[], true, true, 90); raise exception 'geçersiz kod kabul edildi';
  exception when check_violation then null; end;
end $$;
reset role;

-- 5) Üyelik sözleşmesi yeni sürümü ayarı günceller (yeniden onay)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  perform api.admin_publish_legal_version('terms', 'Üyelik sözleşmesi metni', null);
  assert public.t_cnt('select count(*) from core.settings where key = ''legal.terms_version'' and value = to_jsonb(''1''::text)') = 1, 'ilk sürüm 1';
  perform api.admin_publish_legal_version('terms', 'Üyelik sözleşmesi metni 2', null);
  assert public.t_cnt('select count(*) from core.settings where key = ''legal.terms_version'' and value = to_jsonb(''2''::text)') = 1, 'ayar 2 olmalı';
  assert public.t_cnt('select count(*) from core.settings_history where key = ''legal.terms_version'' and new_value = to_jsonb(''2''::text)') = 1;
end $$;
reset role;

-- 6) Herkese açık okuma
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t jsonb; begin
  t := api.list_legal_documents('listing');
  assert jsonb_array_length(t) = 1 and t -> 0 ->> 'code' = 'listing_rules' and (t -> 0 ->> 'version')::int = 2;
  assert api.get_legal_document('listing_rules') ->> 'body' = 'Güncel metin';
  assert (api.get_legal_document('auction_rules') ->> 'pdf_path') = 'auction_rules/sartlar.pdf';
  assert (api.get_public_settings() ->> 'text.listing_contact_consent') is not null, 'kısa metin herkese açık';
end $$;
reset role;

-- 7) İlan: sözleşme + iletişim onayı olmadan gönderilemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare v_id uuid; p jsonb; begin
  v_id := public.t_draft('34ABC123');
  insert into ids values ('draft', v_id);
  p := api.my_legal_pending('listing');
  assert jsonb_array_length(p) = 1 and p -> 0 ->> 'code' = 'listing_rules', 'ilan kuralları bekliyor';
  begin perform api.submit_listing(v_id); raise exception 'onaysız gönderildi';
  exception when check_violation then assert sqlerrm like 'Önce şu metinleri kabul etmelisin%', sqlerrm; end;
  begin perform api.accept_legal('listing', array['auction_rules']); raise exception 'yanlış yerde kabul';
  exception when invalid_parameter_value then null; end;
  perform api.accept_legal('listing', array['listing_rules']);
  perform api.accept_legal('listing', array['listing_rules']);   -- tekrar kayıt açmaz
  assert public.t_cnt('select count(*) from legal.acceptances where doc_code = ''listing_rules''') = 1, 'tek kabul kaydı';
  assert api.my_legal_pending('listing') = '[]'::jsonb;
  begin perform api.submit_listing(v_id); raise exception 'iletişim onayı olmadan gönderildi';
  exception when check_violation then assert sqlerrm like 'İletişim bilgilerinin%', sqlerrm; end;
  perform api.accept_listing_contact(v_id);
  perform api.submit_listing(v_id);
  assert public.t_cnt(format('select count(*) from auction.listings where id = %L and status = ''live''', v_id)) = 1, 'onaydan sonra yayında (otomatik mod)';
  assert public.t_cnt(format('select count(*) from auction.listings where id = %L and contact_consent_at is not null', v_id)) = 1;
  begin perform api.accept_listing_contact(v_id); raise exception 'gönderilmiş ilana onay';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 8) Başkası bu ilana iletişim onayı veremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare v_id uuid; begin
  select id into v_id from ids where name = 'draft';
  begin perform api.accept_listing_contact(v_id); raise exception 'başkası onay verdi';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 9) Yeni sürüm gelince yeniden istenir; iletişim onayı ayarı kapatılabilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select api.admin_publish_legal_version('listing_rules', 'Üçüncü sürüm', null);
select core.set_setting('listing.contact_consent_required', to_jsonb(false));
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare v_id uuid; begin
  assert jsonb_array_length(api.my_legal_pending('listing')) = 1, 'yeni sürüm yeniden istenir';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare v_id uuid; begin
  v_id := public.t_draft('34ABC124');
  begin perform api.submit_listing(v_id); raise exception 'yeni sürüm kabulsüz gönderildi';
  exception when check_violation then null; end;
  perform api.accept_legal('listing', array['listing_rules']);
  perform api.submit_listing(v_id);   -- iletişim onayı zorunluluğu kapalı
  assert public.t_cnt('select count(*) from legal.acceptances where doc_code = ''listing_rules''') = 2;
end $$;
reset role;

-- 10) Cüzdan yükleme: sözleşme yayınlanınca kabul şart
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select api.admin_publish_legal_version('topup_terms', 'Cüzdan şartları', null);
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.start_topup(100); raise exception 'kabulsüz yükleme açıldı';
  exception when check_violation then null; end;
  perform api.accept_legal('topup', array['topup_terms']);
  perform api.start_topup(100);
end $$;
reset role;

-- 11) Masaya oturma ve ekspertiz kapıları (iç işlev)
do $$ begin
  update legal.documents set active = true where code = 'auction_rules';
  assert (select count(*) from legal._pending('00000000-0000-0000-0000-0000000000b2', 'sit_down')) = 1, 'masa şartı bekliyor';
  begin perform legal.require_accepted('00000000-0000-0000-0000-0000000000b2', 'sit_down'); raise exception 'şart yok sayıldı';
  exception when check_violation then null; end;
  insert into legal.acceptances (user_id, doc_code, version, place)
    select '00000000-0000-0000-0000-0000000000b2', 'auction_rules', legal._current_version('auction_rules'), 'sit_down';
  perform legal.require_accepted('00000000-0000-0000-0000-0000000000b2', 'sit_down');
  -- pasif sözleşme istenmez
  update legal.documents set active = false where code = 'listing_rules';
  assert (select count(*) from legal._pending('00000000-0000-0000-0000-0000000000b2', 'listing')) = 0, 'pasif istenmez';
end $$;

-- 12) Kısa metin değiştirme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  perform api.admin_set_legal_text('text.expertise_result_match', 'Yeni uyumlu yazısı.');
  assert (api.get_public_settings() ->> 'text.expertise_result_match') = 'Yeni uyumlu yazısı.';
  begin perform api.admin_set_legal_text('auction.min_increment', '5'); raise exception 'başka ayar değişti';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_legal_text('text.expertise_result_match', 'ab'); raise exception 'kısa metin';
  exception when invalid_parameter_value then null; end;
  assert jsonb_array_length(api.admin_legal_texts()) = 5;
  assert public.t_cnt('select count(*) from core.audit_log where action = ''legal.version_publish''') >= 1;
end $$;
reset role;

-- 13) İşlev erişimi: iç işlevler kimseye açık değil, yönetici işlevleri anon'a kapalı
do $$ declare f text; begin
  foreach f in array array['legal._need(core.permission_level)', 'legal._pending(uuid,text)', 'legal.require_accepted(uuid,text)',
                           'legal.trg_seat()', 'legal.trg_listing_submit()'] loop
    assert not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute'), f;
  end loop;
  foreach f in array array['api.admin_legal_documents()', 'api.admin_publish_legal_version(text,text,text,text)',
                           'api.admin_set_legal_text(text,text)', 'api.accept_legal(text,text[])', 'api.my_legal_pending(text)'] loop
    assert not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute'), f;
  end loop;
  assert has_function_privilege('anon', 'api.list_legal_documents(text)', 'execute');
  assert has_function_privilege('anon', 'api.get_legal_document(text)', 'execute');
  assert (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'legal' and c.relkind = 'r' and c.relrowsecurity) = 3, '3 tablo RLS açık';
end $$;

rollback;
select '0039 testleri tamam' as sonuc;
