-- 0035 Vale/bayi paneli denemeleri: profil, fotoğraf yetkisi, geçmiş, şehir yöneticisi, genel sohbet, bayi randevu saatleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1','req@test'),
  ('00000000-0000-0000-0000-0000000000f2','other@test'),
  ('00000000-0000-0000-0000-0000000000f3','super@test'),
  ('00000000-0000-0000-0000-0000000000f4','vale1@test'),
  ('00000000-0000-0000-0000-0000000000f5','vale2@test'),
  ('00000000-0000-0000-0000-0000000000f6','bayi1@test'),
  ('00000000-0000-0000-0000-0000000000f7','nostaff@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000f1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000f2','Boş rol', false);
insert into core.admin_staff (profile_id, username, role_id, title) values
  ('00000000-0000-0000-0000-0000000000f3','superf','10000000-0000-0000-0000-0000000000f1','İstanbul bölge yöneticisi'),
  ('00000000-0000-0000-0000-0000000000f7','bosf','10000000-0000-0000-0000-0000000000f2','Boş yetkili');
update core.profiles set full_name = 'Yönetici Yıldız' where id = '00000000-0000-0000-0000-0000000000f3';

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Vale (İstanbul) ve franchise bayi (İstanbul); ikinci vale (Ankara)
insert into expertise.valets (user_id, full_name, phone, city_id, license_class) values
  ('00000000-0000-0000-0000-0000000000f4', 'Ali Vale', '+905321112233', 34, 'B'),
  ('00000000-0000-0000-0000-0000000000f5', 'Ayşe Ankaralı', '+905324445566', 6, 'B');
insert into expertise.dealers (kind, name, city_id, address, phone, contact_name, user_id)
values ('franchise', 'Test Bayi Ltd', 34, 'Moda Cad. 5', '+902161234567', 'Mehmet Bayi', '00000000-0000-0000-0000-0000000000f6');
create temp table ids (name text primary key, id uuid);
create temp table kv (k text primary key, v text);
grant all on kv to authenticated;
grant all on ids to authenticated;
insert into ids select 'dealer', id from expertise.dealers where user_id = '00000000-0000-0000-0000-0000000000f6';
grant select on ids to anon;

-- Talep ekleme yardımcısı (kurulum için doğrudan; tetikleyiciler atlanır)
create or replace function pg_temp.mk(p_status text, p_valet uuid, p_mode text default 'valet', p_appt timestamptz default null,
                                      p_dealer_kind text default 'franchise') returns uuid language plpgsql as $f$
declare v_id uuid;
begin
  perform set_config('session_replication_role', 'replica', true);
  insert into expertise.requests (requester_id, status, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
      fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone, valet_id, delivery_mode, appointment_at, model_year, km)
  values ('00000000-0000-0000-0000-0000000000f1', p_status::expertise.request_status, (select id from expertise.packages where is_default), 'Standart',
      (select id from ids where name = 'dealer'), p_dealer_kind, 'flat', 100, 100, gen_random_uuid(), 34, 'Adres', '34ABC123', 'Sahip', '05320000000',
      p_valet, p_mode, p_appt, 2018, 85000) returning id into v_id;
  perform set_config('session_replication_role', 'origin', true);
  return v_id;
end $f$;
grant execute on function pg_temp.mk(text, uuid, text, timestamptz, text) to authenticated;

-- 1) Profil
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare p jsonb; d int; begin
  p := api.partner_get_profile();
  assert p ->> 'role' = 'valet' and p ->> 'name' = 'Ali Vale' and p ->> 'city' is not null;
  begin perform api.partner_update_profile('123', null, null, null); raise exception 'geçersiz telefon kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.partner_update_profile('05321112233', 'bozuk-eposta', null, null); raise exception 'geçersiz e-posta kabul edildi';
  exception when invalid_parameter_value then null; end;
  select id into d from core.districts where city_id <> 34 limit 1;
  begin perform api.partner_update_profile('05321112233', null, d, null); raise exception 'başka ilin ilçesi kabul edildi';
  exception when invalid_parameter_value then null; end;
  select id into d from core.districts where city_id = 34 limit 1;
  perform api.partner_update_profile('0532 111 22 44', 'ali@test.com', d, 'Moda mah. 3');
  p := api.partner_get_profile();
  assert p ->> 'phone' = '+905321112244' and p ->> 'email' = 'ali@test.com' and (p ->> 'district_id')::int = d;
  assert p ->> 'name' = 'Ali Vale', 'ad vale tarafından değişmez';
  begin perform api.partner_set_photo('baska/avatar.jpg'); raise exception 'başkasının klasörüne foto yolu kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.partner_set_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg');
  assert api.partner_get_profile() ->> 'photo_path' = '00000000-0000-0000-0000-0000000000f4/avatar.jpg';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6');
do $$ declare p jsonb; begin
  p := api.partner_get_profile();
  assert p ->> 'role' = 'dealer' and p ->> 'contact_name' = 'Mehmet Bayi';
  begin perform api.partner_update_profile('05321112233', null, null, 'Yeni adres', ' '); raise exception 'yetkili kişi adı boş kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.partner_update_profile('02161234567', 'bayi@test.com', null, 'Yeni adres 7', 'Fatma Yetkili');
  assert api.partner_get_profile() ->> 'contact_name' = 'Fatma Yetkili';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform api.partner_get_profile(); raise exception 'üye vale profili okudu';
  exception when insufficient_privilege then null; end;
  begin perform api.partner_update_profile('05321112233', null, null, null); raise exception 'üye vale profilini güncelledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Fotoğraf kovası ve okuma yetkisi
do $$ begin
  assert (select public from storage.buckets where id = 'partner-photos') = false;
  assert (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'partner_photos_%') = 3;
end $$;
insert into ids values ('r_assigned', pg_temp.mk('assigned', '00000000-0000-0000-0000-0000000000f4'));
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  assert expertise._can_write_partner_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg');
  assert not expertise._can_write_partner_photo('00000000-0000-0000-0000-0000000000f5/avatar.jpg'), 'başkasının fotoğrafına yazılamaz';
  assert not expertise._can_write_partner_photo('00000000-0000-0000-0000-0000000000f4/baska.jpg');
  assert expertise._can_read_partner_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');   -- talep eden
do $$ begin
  assert expertise._can_read_partner_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg'), 'talep eden atanan valenin fotoğrafını görür';
  assert not expertise._can_read_partner_photo('00000000-0000-0000-0000-0000000000f5/avatar.jpg'), 'atanmamış valenin fotoğrafını göremez';
  assert not expertise._can_read_partner_photo('kotu/yol'), 'biçimsiz yol okunamaz';
  assert (api.my_request_partner_photos((select id from ids where name = 'r_assigned')) ->> 'valet_photo') like '%/avatar.jpg';
  assert (api.my_request_partner_photos(gen_random_uuid())) = '{}'::jsonb;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');   -- ilgisiz üye
do $$ begin
  assert not expertise._can_read_partner_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg');
  assert (api.my_request_partner_photos((select id from ids where name = 'r_assigned'))) = '{}'::jsonb;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');   -- süper yönetici
do $$ begin assert expertise._can_read_partner_photo('00000000-0000-0000-0000-0000000000f4/avatar.jpg'); end $$;
reset role;

-- 3) İş geçmişi
insert into ids values ('r_done', pg_temp.mk('completed', '00000000-0000-0000-0000-0000000000f4'));
insert into kv select 'code_done', code from expertise.requests where id = (select id from ids where name = 'r_done');
insert into ids values ('r_cancel', pg_temp.mk('cancelled', '00000000-0000-0000-0000-0000000000f4'));
insert into ids values ('r_other', pg_temp.mk('assigned', '00000000-0000-0000-0000-0000000000f5'));
insert into ids values ('r_self', pg_temp.mk('approved', null, 'self', now() + interval '3 days'));
insert into ids values ('r_pick', pg_temp.mk('picked_up', '00000000-0000-0000-0000-0000000000f4'));
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare h jsonb; begin
  h := api.partner_job_history('all');
  assert (h ->> 'total')::int = 4, 'vale kendi 4 işini görür (başkasınınki yok): ' || (h ->> 'total');
  assert (h #>> '{summary,completed}')::int = 1 and (h #>> '{summary,cancelled}')::int = 1 and (h #>> '{summary,open}')::int = 2;
  assert (api.partner_job_history('open') ->> 'total')::int = 2;
  assert (api.partner_job_history('closed') ->> 'total')::int = 2;
  assert (api.partner_job_history('all', null, null, 'completed') ->> 'total')::int = 1;
  assert (api.partner_job_history('all', null, null, null, (select v from kv where k = 'code_done')) ->> 'total')::int = 1;
  assert (api.partner_job_history('all', current_date + 1, null) ->> 'total')::int = 0, 'gelecek tarih süzgeci';
  assert jsonb_array_length(api.partner_job_history('all') -> 'months') = 1;
  assert not (api.partner_job_history('all') -> 'items' -> 0) ? 'plate', 'listede plaka yok';
  assert jsonb_array_length(api.partner_job_history('all', null, null, null, null, 2, 0) -> 'items') = 2, 'sayfa boyutu';
  begin perform api.partner_job_history('hepsi'); raise exception 'geçersiz kapsam kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.partner_job_history('all', null, null, 'uydurma'); raise exception 'geçersiz durum kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6');   -- bayi
do $$ declare h jsonb; begin
  h := api.partner_job_history('all');
  -- bayi: kendi getirme (r_self) + teslim alınmış/tamamlanmış işler; vale ile 'assigned' henüz bayinin değil
  assert (h ->> 'total')::int = 3, 'bayi 3 iş görür: ' || (h ->> 'total');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform api.partner_job_history('all'); raise exception 'üye iş geçmişini okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) Şehir yöneticisi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f7');   -- yetkisiz personel
do $$ begin
  begin perform api.admin_set_city_manager(34::smallint, '00000000-0000-0000-0000-0000000000f3', null, true); raise exception 'yetkisiz personel yönetici atadı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_city_managers(); raise exception 'yetkisiz personel yöneticileri okudu';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_partner_threads(); raise exception 'yetkisiz personel sohbetleri okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ begin
  assert jsonb_array_length(api.admin_manager_candidates()) = 2;
  begin perform api.admin_set_city_manager(34::smallint, '00000000-0000-0000-0000-0000000000f1', null, true); raise exception 'personel olmayan yönetici yapıldı';
  exception when no_data_found then null; end;
  begin perform api.admin_set_city_manager(34::smallint, '00000000-0000-0000-0000-0000000000f3', '123', true); raise exception 'geçersiz telefon';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_city_manager(34::smallint, '00000000-0000-0000-0000-0000000000f3', '0532 999 88 77', true);
  assert jsonb_array_length(api.admin_city_managers()) = 1;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare m jsonb; begin
  m := api.partner_managers();
  assert jsonb_array_length(m) = 1 and m -> 0 ->> 'name' = 'Yönetici Yıldız' and m -> 0 ->> 'phone' = '+905329998877' and m -> 0 ->> 'title' = 'İstanbul bölge yöneticisi';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f5');   -- Ankara valesi İstanbul yöneticisini görmez
do $$ begin assert jsonb_array_length(api.partner_managers()) = 0; end $$;
reset role;

-- 5) Genel sohbet
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  begin perform api.partner_send_message('   '); raise exception 'boş mesaj gitti';
  exception when invalid_parameter_value then null; end;
  perform api.partner_send_message('Merhaba, bir sorunum var');
  assert api.partner_unread_count() = 0, 'kendi mesajı okunmamış sayılmaz';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare t jsonb; v uuid := '00000000-0000-0000-0000-0000000000f4'; m jsonb; begin
  assert api.admin_partner_unread() = 1;
  t := api.admin_partner_threads('unread');
  assert jsonb_array_length(t) = 1 and (t -> 0 ->> 'unread')::int = 1 and (t -> 0 ->> 'mine')::boolean, 'İstanbul valesi, benim ilim, okunmamış 1';
  assert jsonb_array_length(api.admin_partner_threads('mine')) = 2, 'İstanbul vale + İstanbul bayi';
  assert jsonb_array_length(api.admin_partner_threads('all', 'dealer')) = 1;
  assert jsonb_array_length(api.admin_partner_threads('all', null, 'ali')) = 1;
  m := api.admin_partner_messages(v);
  assert jsonb_array_length(m -> 'messages') = 1 and m #>> '{partner,name}' = 'Ali Vale';
  perform api.admin_partner_mark_read(v);
  assert api.admin_partner_unread() = 0;
  perform api.admin_partner_send(v, 'Tamam, anlat bakalım');
  begin perform api.admin_partner_send(gen_random_uuid(), 'x'); raise exception 'olmayan partnere mesaj gitti';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare l jsonb; begin
  assert api.partner_unread_count() = 1;
  l := api.partner_list_messages();
  assert jsonb_array_length(l) = 2 and (l -> 0 ->> 'mine')::boolean and not (l -> 1 ->> 'mine')::boolean and l -> 1 ->> 'name' = 'Yönetici Yıldız';
  assert jsonb_array_length(api.partner_list_messages((l -> 0 ->> 'id')::bigint)) = 1, 'p_after';
  perform api.partner_mark_messages_read();
  assert api.partner_unread_count() = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f5');   -- başka vale bu sohbeti görmez
do $$ begin assert jsonb_array_length(api.partner_list_messages()) = 0; end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform api.partner_send_message('merhaba'); raise exception 'üye partner sohbetine yazdı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_partner_send('00000000-0000-0000-0000-0000000000f4', 'merhaba'); raise exception 'üye partnere yönetici gibi yazdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- İş bazlı sohbet listesi
insert into expertise.request_messages (request_id, sender_id, sender_role, channel, body)
values ((select id from ids where name = 'r_assigned'), '00000000-0000-0000-0000-0000000000f1', 'requester', 'valet', 'Araç hazır');
insert into expertise.request_messages (request_id, sender_id, sender_role, channel, body)
values ((select id from ids where name = 'r_assigned'), '00000000-0000-0000-0000-0000000000f1', 'requester', 'dealer', 'Vale görmemeli');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare t jsonb; begin
  t := api.partner_job_threads();
  assert jsonb_array_length(t) = 1 and (t -> 0 ->> 'unread')::int = 1 and t -> 0 ->> 'last_body' = 'Araç hazır', 'vale yalnızca vale kanalını görür';
  assert api.partner_unread_count() = 1;
end $$;
reset role;

-- 6) Bayi randevu saatleri
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  begin perform api.dealer_get_schedule(); raise exception 'vale bayi ayarını okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6');
do $$ declare
  s jsonb; v_sat date := current_date + 3 + ((6 - extract(isodow from current_date + 3)::int + 7) % 7); v_sun date; l jsonb;
  t text := '[{"weekday":1,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":2,"is_open":true,"open":"09:00","close":"17:00"},
              {"weekday":3,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":4,"is_open":true,"open":"09:00","close":"17:00"},
              {"weekday":5,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":6,"is_open":true,"open":"10:00","close":"14:00"},
              {"weekday":7,"is_open":false}]';
begin
  s := api.dealer_get_schedule();
  assert not (s ->> 'custom')::boolean and jsonb_array_length(s -> 'hours') = 7 and (s #>> '{hours,0,open}') = '09:00' and (s #>> '{hours,0,close}') = '18:00';
  begin perform api.dealer_save_schedule('[]'::jsonb); raise exception '7 günden az kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_save_schedule(replace(t, '"close":"14:00"', '"close":"09:30"')::jsonb); raise exception 'kapanış açılıştan önce kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_save_schedule(replace(t, '"open":"10:00"', '"open":"10:15"')::jsonb); raise exception '15 dakika kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_save_schedule(replace(t, '"open":"10:00"', '"open":"07:00"')::jsonb); raise exception 'genel sınırın dışı kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_save_schedule(replace(t, 'true', 'false')::jsonb); raise exception 'hiç açık gün olmadan kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_save_schedule(t::jsonb, 25); raise exception 'kapasite 25 kabul edildi';
  exception when invalid_parameter_value then null; end;
  assert not (api.dealer_get_schedule() ->> 'custom')::boolean, 'hatalı kayıtlar hiçbir şey bırakmadı';
  assert (api.dealer_save_schedule(t::jsonb, 2) ->> 'conflicts')::int >= 0;  -- kurulumdaki r_self randevusu rastgele saatte olabilir
  s := api.dealer_get_schedule();
  assert (s ->> 'custom')::boolean and (s ->> 'capacity')::int = 2 and (s #>> '{hours,5,open}') = '10:00' and not (s #>> '{hours,6,is_open}')::boolean;
  v_sun := v_sat + 1;
  l := api.list_dealer_slots((select id from ids where name = 'dealer'), v_sat);
  assert jsonb_array_length(l) = 8, 'Cumartesi 10:00-14:00 arası 8 yarım saat: ' || jsonb_array_length(l);
  assert jsonb_array_length(api.list_dealer_slots((select id from ids where name = 'dealer'), v_sun)) = 0, 'Pazar kapalı';
end $$;
reset role;

-- Randevu denetimi (iç işlev; sunucu tarafında çağrılır)
do $$ declare v_sat date := current_date + 3 + ((6 - extract(isodow from current_date + 3)::int + 7) % 7); v_sun date := v_sat + 1;
                d uuid := (select id from ids where name = 'dealer'); begin
  perform expertise._check_slot(d, (v_sat + time '10:00') at time zone 'Europe/Istanbul');
  perform expertise._check_slot(d, (v_sat + time '13:30') at time zone 'Europe/Istanbul');
  begin perform expertise._check_slot(d, (v_sat + time '14:00') at time zone 'Europe/Istanbul'); raise exception 'kapanıştan sonra randevu';
  exception when invalid_parameter_value then null; end;
  begin perform expertise._check_slot(d, (v_sat + time '09:30') at time zone 'Europe/Istanbul'); raise exception 'açılıştan önce randevu';
  exception when invalid_parameter_value then null; end;
  begin perform expertise._check_slot(d, (v_sun + time '11:00') at time zone 'Europe/Istanbul'); raise exception 'kapalı günde randevu';
  exception when invalid_parameter_value then null; end;
  -- kapasite 2: iki randevudan sonra üçüncüsü dolu
  perform pg_temp.mk('approved', null, 'self', (v_sat + time '11:00') at time zone 'Europe/Istanbul');
  perform expertise._check_slot(d, (v_sat + time '11:00') at time zone 'Europe/Istanbul');
  perform pg_temp.mk('approved', null, 'self', (v_sat + time '11:00') at time zone 'Europe/Istanbul');
  begin perform expertise._check_slot(d, (v_sat + time '11:00') at time zone 'Europe/Istanbul'); raise exception 'dolu saate randevu';
  exception when invalid_parameter_value then null; end;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6');
do $$ declare v_sat date := current_date + 3 + ((6 - extract(isodow from current_date + 3)::int + 7) % 7); l jsonb; h jsonb; begin
  l := api.list_dealer_slots((select id from ids where name = 'dealer'), v_sat);
  assert (select count(*) from jsonb_array_elements(l) e where (e ->> 'free')::boolean = false
           and (e ->> 'at')::timestamptz = (v_sat + time '11:00') at time zone 'Europe/Istanbul') = 1, 'dolu saat free=false';
  -- Cumartesiyi kapatınca önceden alınmış 2 randevu çakışma olarak sayılır ama silinmez
  h := '[{"weekday":1,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":2,"is_open":true,"open":"09:00","close":"17:00"},
         {"weekday":3,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":4,"is_open":true,"open":"09:00","close":"17:00"},
         {"weekday":5,"is_open":true,"open":"09:00","close":"17:00"},{"weekday":6,"is_open":false},{"weekday":7,"is_open":false}]'::jsonb;
  assert (api.dealer_save_schedule(h, null) ->> 'conflicts')::int >= 2, 'çakışan randevular sayılır';
end $$;
reset role;
do $$ begin
  assert (select count(*) from expertise.requests where delivery_mode = 'self' and status::text = 'approved' and appointment_at > now()) >= 3, 'randevular silinmedi';
end $$;

-- Hiç ayarı olmayan bayide eski davranış (genel ayar, her gün açık)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare d2 uuid; v date := current_date + 4; begin
  d2 := api.admin_save_dealer(null, 'contracted', 'Anlaşmalı', 34::smallint, null, null, null, null, true);
  assert jsonb_array_length(api.list_dealer_slots(d2, v)) = 0, 'anlaşmalı firma için randevu yok (franchise değil)';
end $$;
reset role;

-- 7) Yetkiler
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'api' and p.proname in ('partner_get_profile', 'partner_update_profile', 'partner_set_photo', 'my_request_partner_photos',
              'partner_job_history', 'partner_managers', 'partner_send_message', 'partner_list_messages', 'partner_mark_messages_read',
              'partner_job_threads', 'partner_unread_count', 'admin_manager_candidates', 'admin_city_managers', 'admin_set_city_manager',
              'admin_partner_threads', 'admin_partner_messages', 'admin_partner_send', 'admin_partner_mark_read', 'admin_partner_unread',
              'dealer_get_schedule', 'dealer_save_schedule') loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon erişebiliyor: ' || f;
    assert has_function_privilege('authenticated', f, 'execute'), 'authenticated erişemiyor: ' || f;
  end loop;
  assert has_function_privilege('anon', 'api.list_dealer_slots(uuid, date)', 'execute'), 'randevu saatleri anon''a açık kalmalı';
  assert not has_function_privilege('authenticated', 'expertise._check_slot(uuid, timestamptz, uuid)', 'execute');
  assert not has_function_privilege('authenticated', 'expertise._dealer_day(uuid, date)', 'execute');
  assert (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'expertise' and c.relname in ('city_managers', 'partner_messages', 'partner_message_reads', 'dealer_hours') and c.relrowsecurity) = 4, 'RLS açık';
  assert not has_table_privilege('authenticated', 'expertise.partner_messages', 'select'), 'istemci tabloyu okuyamaz';
end $$;

-- 8) Sohbet silinmez / değiştirilmez
do $$ declare ok boolean := false; begin
  begin update expertise.partner_messages set body = 'x'; exception when others then ok := true; end;
  assert ok, 'mesaj değiştirildi';
  ok := false;
  begin delete from expertise.partner_messages; exception when others then ok := true; end;
  assert ok, 'mesaj silindi';
end $$;

do $$ begin raise notice '0035 testleri tamam'; end $$;
rollback;
