-- 0033 ekspertiz güvence bedeli, Araç Durum Formu, sonuç ve para akışı denemeleri (0007-0021 kurulumunu da içerir). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','req1@test'),
  ('00000000-0000-0000-0000-0000000000e2','req2@test'),
  ('00000000-0000-0000-0000-0000000000e3','super@test'),
  ('00000000-0000-0000-0000-0000000000e4','vale1@test'),
  ('00000000-0000-0000-0000-0000000000e5','vale2@test'),
  ('00000000-0000-0000-0000-0000000000e6','bayi1@test'),
  ('00000000-0000-0000-0000-0000000000e7','vale3@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000e1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000e3','supere','10000000-0000-0000-0000-0000000000e1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create or replace function public.t_fd() returns bigint language sql security definer as $f$ select count(*) from expertise.file_deletions $f$;
grant execute on function public.t_fd() to authenticated;

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;
create or replace function public.t_status(p uuid) returns text language sql security definer as $f$ select status::text from expertise.requests where id = p $f$;
create or replace function public.t_req(p uuid) returns expertise.requests language sql security definer as $f$ select * from expertise.requests where id = p $f$;
grant execute on function public.t_status(uuid), public.t_req(uuid) to authenticated;

-- 1) Rastgele kod ve ilan numarası
do $$ declare c text; begin
  c := core.random_code('EKS', 6);
  assert c ~ '^EKS-[A-HJ-KM-NP-Z2-9]{6}$', 'kod biçimi: ' || c;
  assert core.random_code('EKS', 6) <> core.random_code('EKS', 6);
end $$;

-- 2) Mesafe tablosu
do $$ declare km int; begin
  assert (select count(*) from expertise.city_distances) = 3240, '81 ilin tüm çiftleri olmalı';
  km := expertise._distance_km(34::smallint, 44::smallint);
  assert km between 900 and 1300, 'İstanbul-Malatya makul olmalı: ' || km;
  assert expertise._distance_km(44::smallint, 34::smallint) = km, 'simetrik olmalı';
  assert expertise._distance_km(34::smallint, 34::smallint) = 0;
end $$;

-- 3) Başvurular: modül kapalıyken alınmaz
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  begin perform api.submit_valet_application('Ali Vale Test', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', null, 'a/foto.jpg', 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
    raise exception 'kapalı modülde vale başvurusu alındı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.module_flags set enabled = true where module in ('expertise', 'valet_application', 'dealer_application');

set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare a uuid; begin
  begin perform api.submit_valet_application('Ali', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', null, 'a/foto.jpg', 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
    raise exception 'kısa ad kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_valet_application('Ali Vale Test', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', null, null, 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
    raise exception 'belgesiz başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  a := api.submit_valet_application('Ali Vale Test', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', 'Son işler', 'a/foto.jpg', 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
  insert into ids values ('va1', a);
  begin perform api.submit_valet_application('Ali Vale Test', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', null, 'a/foto.jpg', 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
    raise exception 'aynı telefonla ikinci başvuru kabul edildi';
  exception when invalid_parameter_value then null; end;
  insert into ids values ('va2', api.submit_valet_application('Veli Reddedilecek', '05329998877', null, 34::smallint, null, 'B', 'Üç yıl deneyim', 'x', 'r/foto.jpg', 'r/sicil.pdf', 'r/ikamet.pdf', 'r/cv.pdf', 'Test Mah. Test Sok. No:1'));
  insert into ids values ('va3', api.submit_valet_application('Ayşe Ankara Vale', '05324445566', null, 6::smallint, null, 'B', 'İki yıl deneyim', null, 'k/foto.jpg', 'k/sicil.pdf', 'k/ikamet.pdf', 'k/cv.pdf', 'Test Mah. Test Sok. No:1'));
  insert into ids values ('da1', api.submit_dealer_application('Test Oto Ekspertiz Ltd', 'Kadıköy', '1112223334', 'Mehmet Bayi', '02161234567', null, 34::smallint, null, 'Moda Cad. No:5 Kadıköy', 'On yıl ekspertiz', array['b/vergi.pdf']));
  begin perform api.submit_dealer_application('Test Oto Ekspertiz Ltd', 'Kadıköy', '1112223334', 'Mehmet Bayi', '02161234567', null, 34::smallint, null, 'Moda Cad. No:5 Kadıköy', 'On yıl ekspertiz', array['b/vergi.pdf']);
    raise exception 'aynı vergi numarası ikinci kez alındı';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_dealer_application('Belgesiz Ltd', 'Kadıköy', '5556667778', 'Mehmet Bayi', '02161234567', null, 34::smallint, null, 'Moda Cad. No:5 Kadıköy', 'On yıl ekspertiz', '{}');
    raise exception 'belgesiz bayi başvurusu alındı';
  exception when invalid_parameter_value then null; end;
  insert into ids values ('da2', api.submit_dealer_application('Ankara Ekspertiz Ltd', 'Çankaya', '2223334445', 'Hasan Bayi', '03121234567', null, 6::smallint, null, 'Kızılay Cad. No:9 Çankaya', 'Beş yıl', array['c/vergi.pdf']));
end $$;
reset role;

-- Başvuru kararı: yetkisiz üye karar veremez; ret nedeni zorunlu, ret belgeleri silme kuyruğuna girer
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.admin_decide_valet_application((select id from ids where name='va1'), true, null); raise exception 'üye başvuru onayladı';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from expertise.valet_applications) = 0, 'üye başvuruları okudu';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  begin perform api.admin_decide_valet_application((select id from ids where name='va2'), false, 'x'); raise exception 'nedensiz ret';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_valet_application((select id from ids where name='va2'), false, 'Sicil kaydı uygun değil');
  perform api.admin_decide_valet_application((select id from ids where name='va1'), true, null);
  perform api.admin_decide_valet_application((select id from ids where name='va3'), true, null);
  perform api.admin_decide_dealer_application((select id from ids where name='da1'), true, null);
  perform api.admin_decide_dealer_application((select id from ids where name='da2'), true, null);
  begin perform api.admin_decide_valet_application((select id from ids where name='va1'), true, null); raise exception 'karar verilmiş başvuru tekrar işlendi';
  exception when no_data_found then null; end;
  assert public.t_fd() = 4, 'reddedilen belgeler silme kuyruğunda olmalı';
  assert (select photo_path from expertise.valet_applications where id = (select id from ids where name='va2')) is null;
end $$;
reset role;

-- Hesap açılışı sunucuda yapılır; ardından başvuru bilgileri hesaba dönüşür
do $$ begin
  perform expertise.activate_valet((select id from ids where name='va1'), '00000000-0000-0000-0000-0000000000e4');
  perform expertise.activate_valet((select id from ids where name='va3'), '00000000-0000-0000-0000-0000000000e5');
  perform expertise.activate_dealer((select id from ids where name='da1'), '00000000-0000-0000-0000-0000000000e6');
  perform expertise.activate_dealer((select id from ids where name='da2'), '00000000-0000-0000-0000-0000000000e7');
  assert (select full_name from expertise.valets where user_id='00000000-0000-0000-0000-0000000000e4') = 'Ali Vale Test';
  assert (select kind from expertise.dealers where user_id='00000000-0000-0000-0000-0000000000e6') = 'franchise';
  assert (select status from expertise.valet_applications where id = (select id from ids where name='va1')) = 'activated';
  begin perform expertise.activate_valet((select id from ids where name='va1'), '00000000-0000-0000-0000-0000000000e4'); raise exception 'ikinci aktivasyon';
  exception when no_data_found then null; end;
end $$;
-- e5 valesi aslında Ankara'da; e7 hesabı Ankara bayisi olarak kullanıldı

-- 4) İl anahtarı: vale ve bayi olmadan il açılamaz; anlaşmalı firma elle eklenir, franchise eklenemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare c uuid; begin
  begin perform core.set_city_service(35::smallint, 'expertise', true); raise exception 'vale ve bayisiz il açıldı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_dealer(null, 'franchise', 'Sahte Franchise', 34::smallint, null, null, null, null, true); raise exception 'franchise elle eklendi';
  exception when invalid_parameter_value then null; end;
  c := api.admin_save_dealer(null, 'contracted', 'Anlaşmalı Oto Ekspertiz', 34::smallint, null, 'Beşiktaş', '02121112233', 'Kemal', true);
  insert into ids values ('dc1', c);
  perform core.set_city_service(34::smallint, 'expertise', true);
  perform core.set_city_service(6::smallint, 'expertise', true);
  assert core.city_service_enabled(34::smallint, 'expertise');
end $$;
reset role;

insert into ids select 'dcon', id from expertise.dealers where kind = 'contracted';
insert into ids select 'dfr34', id from expertise.dealers where kind = 'franchise' and city_id = 34;
insert into ids select 'dfr06', id from expertise.dealers where kind = 'franchise' and city_id = 6;

-- 5) Paketler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert jsonb_array_length(api.list_expertise_packages()) = 1, 'yalnızca standart paket olmalı';
  begin perform api.admin_save_expertise_package(null, 'Hile', 'x', 1, true, 1, false); raise exception 'üye paket tanımladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare p uuid; std uuid; begin
  select id into std from expertise.packages where is_default;
  insert into ids values ('std', std);
  begin perform api.admin_save_expertise_package(std, 'Standart', 'x', 1000, false, 10, false); raise exception 'standart paket kapatıldı';
  exception when invalid_parameter_value then null; end;
  perform api.admin_save_expertise_package(std, 'Standart', 'Temel kontroller: kaporta, motor, alt takım.', 1000, true, 10, false);
  p := api.admin_save_expertise_package(null, 'Detaylı', 'Standart + kapsamlı elektronik tarama.', 1500, true, 20, false);
  insert into ids values ('pkg2', p);
  assert (select price from expertise.packages where id = std) = 1000;
  assert jsonb_array_length(api.list_expertise_packages()) = 2;
  assert (select count(*) from expertise.packages where is_default) = 1;
end $$;
reset role;

-- Anonim listeler
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare l jsonb; begin
  l := api.list_expertise_dealers();
  assert jsonb_array_length(l) = 3, 'açık illerde 3 bayi görünmeli (iki franchise, bir anlaşmalı)';
  assert (select count(*) from jsonb_array_elements(api.list_expertise_dealers(34::smallint, 'franchise'))) = 1;
  assert (select bool_and(e ->> 'address' is null) from jsonb_array_elements(api.list_expertise_dealers(34::smallint, 'contracted')) e), 'anlaşmalı firmanın adresi gizli';
  assert jsonb_array_length(api.list_expertise_packages()) = 2;
end $$;
reset role;

-- 6) Talep oluşturma
create or replace function public.t_new_req(p_pkg uuid, p_dealer uuid, p_city smallint, p_plate text default '34ABC123') returns uuid
language plpgsql as $f$
declare b int; m int;
begin
  select m2.brand_id, m2.id into b, m from core.models m2 join core.brands br on br.id = m2.brand_id where br.name = 'Toyota' and m2.name = 'Corolla' limit 1;
  return api.create_expertise_request(p_pkg, p_dealer, p_city, null, 'Atatürk Mah. Gül Sk. No:3 Kadıköy', b, m, 2018::smallint, 85000, p_plate,
                                       'Ahmet Sahip', '0532 111 22 33', 'Test Üye', '0533 444 55 66', 'Test notu', p_ack => true);
end $f$;

-- 6) Kurulum: talep ücreti, cüzdan, form maddeleri
grant execute on function public.t_new_req(uuid, uuid, smallint, text) to authenticated;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e1', 5000, 'test:topup:e1:0033');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare g uuid; begin
  g := api.admin_save_form_group(null, 'Kaza ve hasar', 10, true);
  insert into ids values ('fg1', g);
  insert into ids values ('fi1', api.admin_save_form_item(null, g, 'Ağır hasar kaydı', 10, true));
  insert into ids values ('fi2', api.admin_save_form_item(null, g, 'Boyalı ya da değişen parça', 20, true));
  begin perform api.admin_save_form_group(null, 'kaza ve hasar', 10, true); raise exception 'aynı ad iki kez';
  exception when unique_violation then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.admin_save_form_group(null, 'Üye grubu', 1, true); raise exception 'üye form maddesi ekledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert jsonb_array_length(api.list_form_items()) = 1 and jsonb_array_length(api.list_form_items() -> 0 -> 'items') = 2, 'boş form anonim okunur';
end $$;
reset role;

create or replace function public.t_g(p uuid) returns expertise.guarantees language sql security definer as $f$ select * from expertise.guarantees where request_id = p $f$;
grant execute on function public.t_g(uuid) to authenticated, anon;

-- Ayarlar: şirket IBAN'ı
update core.settings set value = '"TR330006100519786457841326"' where key = 'expertise.guarantee_iban';
update core.settings set value = '"arabamabak.com Ltd"' where key = 'expertise.guarantee_account_name';

-- 7) Talep -> güvence kaydı, bağlantı sayfası
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  insert into ids values ('q1', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC123'));
  insert into ids values ('q2', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC124'));
  insert into ids values ('q3', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC125'));
  assert (select available from api.wallet_summary()) = 2000, '3 talep x 1000';
  assert (api.get_my_guarantee_link((select id from ids where name='q1')) ->> 'amount')::numeric = 1000;
  assert (api.get_my_guarantee_link((select id from ids where name='q1')) ->> 'status') = 'awaiting';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert api.get_my_guarantee_link((select id from ids where name='q1')) is null, 'başkasının bağlantısı görünmez';
end $$;
reset role;
create temp table toks (name text primary key, t text);
grant all on toks to anon, authenticated;
insert into toks select 'q1', token from expertise.guarantees g where g.request_id = (select id from ids where name='q1');
insert into toks select 'q2', token from expertise.guarantees g where g.request_id = (select id from ids where name='q2');
insert into toks select 'q3', token from expertise.guarantees g where g.request_id = (select id from ids where name='q3');

set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare p jsonb; t text := (select t from toks where name='q1'); begin
  p := api.get_guarantee_page(t);
  assert (p ->> 'masked_plate') = '34 *** 23', 'plaka maskeli: ' || (p ->> 'masked_plate');
  assert (p ->> 'description') like 'EKS-%, 34 *** 23 plakalı araç ekspertiz güvence bedeli', (p ->> 'description');
  assert (p ->> 'iban') = 'TR330006100519786457841326' and (p ->> 'amount')::numeric = 1000 and (p ->> 'status') = 'awaiting';
  assert position('34ABC123' in p::text) = 0, 'sayfada açık plaka yok';
  assert not (p ? 'requester_name'), 'talep eden bilgisi yok';
  begin perform api.get_guarantee_page('yanlis'); raise exception 'geçersiz bağlantı açıldı';
  exception when no_data_found then null; end;
  begin perform api.guarantee_set_refund_iban(t, 'TR12', 'Ahmet Sahip'); raise exception 'kısa IBAN';
  exception when invalid_parameter_value then null; end;
  perform api.guarantee_set_refund_iban(t, 'tr 33 0006 1005 1978 6457 8413 26', 'Ahmet Sahip');
  assert (api.get_guarantee_page(t) ->> 'refund_iban_set')::boolean;
  begin perform api.admin_expertise_result((select id from ids where name='q1')); raise exception 'anonim admin ayrıntısı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select refund_iban_enc from expertise.guarantees where request_id = (select id from ids where name='q1')) is not null;
  assert position('\x5452333330'::bytea in (select refund_iban_enc from expertise.guarantees where request_id = (select id from ids where name='q1'))) = 0, 'IBAN düz metin tutulmaz';
end $$;

-- 8) Güvence gelmeden onay ve vale ataması olmaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r1 uuid := (select id from ids where name='q1'); begin
  begin perform api.admin_approve_expertise_request(r1); raise exception 'güvencesiz talep onaylandı';
  exception when invalid_parameter_value then null; end;
  assert public.t_status(r1) = 'pending_approval';
  assert (api.admin_guarantees(array[r1]) -> r1::text ->> 'status') = 'awaiting';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.admin_set_guarantee_received((select id from ids where name='q1'), true, null); raise exception 'üye güvence işaretledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r1 uuid := (select id from ids where name='q1'); begin
  perform api.admin_set_guarantee_received(r1, true, 'Dekont kontrol edildi');
  begin perform api.admin_set_guarantee_received(r1, true, null); raise exception 'ikinci işaret';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_guarantee_received(r1, false, 'yanlış işaret');
  assert (select status from public.t_g(r1)) = 'awaiting';
  perform api.admin_set_guarantee_received(r1, true, 'tamam');
  perform api.admin_approve_expertise_request(r1);
  perform api.admin_assign_valet(r1, '00000000-0000-0000-0000-0000000000e4');
  begin perform api.admin_set_guarantee_received(r1, false, 'geri'); raise exception 'onaydan sonra işaret geri alındı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
-- q2 ve q3: güvence + onay + atama
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare x text; r uuid; begin
  foreach x in array array['q2', 'q3'] loop
    r := (select id from ids where name = x);
    begin perform api.admin_assign_valet(r, '00000000-0000-0000-0000-0000000000e4'); raise exception 'güvencesiz vale atandı';
    exception when invalid_parameter_value or no_data_found then null; end;
    perform api.admin_set_guarantee_received(r, true, null);
    perform api.admin_approve_expertise_request(r);
    perform api.admin_assign_valet(r, '00000000-0000-0000-0000-0000000000e4');
  end loop;
end $$;
reset role;

-- 8b) Panel desteği
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare j jsonb; begin
  assert (api.partner_me() ->> 'role') = 'valet';
  j := api.partner_jobs();
  assert jsonb_array_length(j) = 3, 'vale 3 işini görür';
  assert (j -> 0 ->> 'plate') is null and (j -> 0 ->> 'address') is null, 'kabulden önce plaka ve adres kapalı';
  assert (j -> 0 ->> 'car_name') like 'Toyota%';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  assert (api.partner_me() ->> 'role') = 'dealer';
  assert jsonb_array_length(api.partner_jobs()) = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.partner_me() ->> 'role') = 'none';
  begin perform api.partner_jobs(); raise exception 'üye iş listesini gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 9) q1: beyandan FARKLI + talep eden 'almak istemiyorum'

-- Akış: q1
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare r uuid := (select id from ids where name='q1'); begin
  perform api.valet_decide_job(r, true, null);
  perform api.valet_add_photo(r, 'pickup', r::text || '/a1.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a2.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a3.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a4.jpg');
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imzasız form ile araç alındı';
  exception when invalid_parameter_value then null; end;
  begin perform api.save_request_form(r, '[]'::jsonb, '00000000-0000-0000-0000-000000000000/x.jpg'); raise exception 'başka talebin yolu kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, jsonb_build_array(
      jsonb_build_object('item_id', (select id from ids where name='fi1'), 'state', 'none'),
      jsonb_build_object('item_id', (select id from ids where name='fi2'), 'state', 'has', 'note', 'Ön tampon boyalı')));
  assert (select count(*) from jsonb_array_elements(api.get_request_form(r) -> 'groups' -> 0 -> 'items') e where e ->> 'state' is not null) = 2;
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imza yolu yokken araç alındı';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, '[]'::jsonb, r::text || '/imza.jpg');
  perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null);
  perform api.valet_mark_status(r, 'inspecting', 41.0, 29.0, null);
  begin perform api.upload_expertise_report(r, r::text || '/rapor.pdf'); raise exception 'sonuçsuz rapor yüklendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, '[]'::jsonb, 'Uzman görüşü uzun yeterli'); raise exception 'maddesiz fark kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, jsonb_build_array(jsonb_build_object('text', 'Tavan değişmiş')), 'kısa'); raise exception 'kısa görüş kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.submit_expertise_result(r, true, jsonb_build_array(
      jsonb_build_object('item_id', (select id from ids where name='fi2'), 'text', 'Tavan değişmiş, ön tampon boyalı')), 'Tavan sacı değişmiş, beyan edilmemiş.');
  perform api.upload_expertise_report(r, r::text || '/rapor.pdf');
  perform api.valet_add_photo(r, 'return', r::text || '/b1.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b2.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b3.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b4.jpg');
  perform api.valet_submit_form(r, 'Test sürüşü sorunsuz', 'Vale görüşü sorunsuz');
  perform api.valet_complete_job(r, 41.0, 29.0);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r uuid := (select id from ids where name='q1'); begin
  begin perform api.admin_complete_expertise_request(r); raise exception 'kararsız talep tamamlandı';
  exception when invalid_parameter_value then null; end;
  assert (api.admin_expertise_result(r) ->> 'has_differences')::boolean;
  assert jsonb_array_length(api.admin_expertise_result(r) -> 'differences') = 1 and jsonb_array_length(api.admin_expertise_result(r) -> 'declaration') = 2;
  assert (api.admin_guarantees(array[r]) -> r::text ->> 'form_signed')::boolean;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform api.decide_expertise_result((select id from ids where name='q1'), 'not_buying'); raise exception 'başkası karar verdi';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r uuid := (select id from ids where name='q1'); j jsonb; begin
  j := api.my_expertise_result(r);
  assert (j ->> 'has_differences')::boolean and (j ->> 'can_decide')::boolean and j ->> 'deadline' is not null;
  assert j ->> 'opinion' like 'Tavan%';
  begin perform api.decide_expertise_result(r, 'belki'); raise exception 'geçersiz karar';
  exception when invalid_parameter_value then null; end;
  perform api.decide_expertise_result(r, 'not_buying');
  assert (select available from api.wallet_summary()) = 3000, 'ücret iade edilmeli (2000 + 1000)';
  begin perform api.decide_expertise_result(r, 'agreed'); raise exception 'ikinci karar';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ declare r uuid := (select id from ids where name='q1'); begin
  assert (select status from public.t_g(r)) = 'retained' and (select settled_outcome from public.t_g(r)) = 'not_buying';
  assert (select refunded_amount from public.t_req(r)) = 1000;
  assert (select count(*) from finance.reconcile()) = 0, 'defter tutarlı';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r uuid := (select id from ids where name='q1'); begin
  perform api.admin_complete_expertise_request(r);
  begin perform api.admin_guarantee_refund_done(r, null); raise exception 'tutulan güvence iade edildi';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 10) q2: beyanla UYUMLU -> araç teslimde otomatik karar, güvence iadeye düşer

-- Akış: q2
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare r uuid := (select id from ids where name='q2'); begin
  perform api.valet_decide_job(r, true, null);
  perform api.valet_add_photo(r, 'pickup', r::text || '/a1.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a2.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a3.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a4.jpg');
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imzasız form ile araç alındı';
  exception when invalid_parameter_value then null; end;
  begin perform api.save_request_form(r, '[]'::jsonb, '00000000-0000-0000-0000-000000000000/x.jpg'); raise exception 'başka talebin yolu kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, jsonb_build_array(
      jsonb_build_object('item_id', (select id from ids where name='fi1'), 'state', 'none'),
      jsonb_build_object('item_id', (select id from ids where name='fi2'), 'state', 'has', 'note', 'Ön tampon boyalı')));
  assert (select count(*) from jsonb_array_elements(api.get_request_form(r) -> 'groups' -> 0 -> 'items') e where e ->> 'state' is not null) = 2;
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imza yolu yokken araç alındı';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, '[]'::jsonb, r::text || '/imza.jpg');
  perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null);
  perform api.valet_mark_status(r, 'inspecting', 41.0, 29.0, null);
  begin perform api.upload_expertise_report(r, r::text || '/rapor.pdf'); raise exception 'sonuçsuz rapor yüklendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, '[]'::jsonb, 'Uzman görüşü uzun yeterli'); raise exception 'maddesiz fark kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, jsonb_build_array(jsonb_build_object('text', 'Tavan değişmiş')), 'kısa'); raise exception 'kısa görüş kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.submit_expertise_result(r, false, '[]'::jsonb, null);
  perform api.upload_expertise_report(r, r::text || '/rapor.pdf');
  perform api.valet_add_photo(r, 'return', r::text || '/b1.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b2.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b3.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b4.jpg');
  perform api.valet_submit_form(r, 'Test sürüşü sorunsuz', 'Vale görüşü sorunsuz');
  perform api.valet_complete_job(r, 41.0, 29.0);
end $$;
reset role;
do $$ declare r uuid := (select id from ids where name='q2'); begin
  assert public.t_status(r) = 'valet_done';
  assert (select status from public.t_g(r)) = 'refund_due' and (select settled_outcome from public.t_g(r)) = 'match', 'uyumlu: güvence iadeye düştü';
  assert (select refunded_amount from public.t_req(r)) = 0, 'uyumlu: ücret talep edende kalır';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r uuid := (select id from ids where name='q2'); v jsonb; begin
  begin perform api.admin_reveal_guarantee_iban(r, 'x'); raise exception 'gerekçesiz IBAN görüntülendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_reveal_guarantee_iban(r, 'İade için gerekli'); raise exception 'IBAN yokken görüntülendi';
  exception when no_data_found then null; end;
  perform api.admin_guarantee_refund_done(r, 'Havale yapıldı');
  assert (select status from public.t_g(r)) = 'refunded';
  begin perform api.admin_guarantee_refund_done(r, null); raise exception 'ikinci iade işareti';
  exception when no_data_found then null; end;
  perform api.admin_complete_expertise_request(r);
end $$;
reset role;

-- 11) q3: FARKLI + araç sahibi itirazı + admin kararı (anlaştım) -> ücret kalır, güvence iadeye düşer

-- Akış: q3
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare r uuid := (select id from ids where name='q3'); begin
  perform api.valet_decide_job(r, true, null);
  perform api.valet_add_photo(r, 'pickup', r::text || '/a1.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a2.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a3.jpg');
  perform api.valet_add_photo(r, 'pickup', r::text || '/a4.jpg');
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imzasız form ile araç alındı';
  exception when invalid_parameter_value then null; end;
  begin perform api.save_request_form(r, '[]'::jsonb, '00000000-0000-0000-0000-000000000000/x.jpg'); raise exception 'başka talebin yolu kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, jsonb_build_array(
      jsonb_build_object('item_id', (select id from ids where name='fi1'), 'state', 'none'),
      jsonb_build_object('item_id', (select id from ids where name='fi2'), 'state', 'has', 'note', 'Ön tampon boyalı')));
  assert (select count(*) from jsonb_array_elements(api.get_request_form(r) -> 'groups' -> 0 -> 'items') e where e ->> 'state' is not null) = 2;
  begin perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null); raise exception 'imza yolu yokken araç alındı';
  exception when invalid_parameter_value then null; end;
  perform api.save_request_form(r, '[]'::jsonb, r::text || '/imza.jpg');
  perform api.valet_mark_status(r, 'picked_up', 41.0, 29.0, null);
  perform api.valet_mark_status(r, 'inspecting', 41.0, 29.0, null);
  begin perform api.upload_expertise_report(r, r::text || '/rapor.pdf'); raise exception 'sonuçsuz rapor yüklendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, '[]'::jsonb, 'Uzman görüşü uzun yeterli'); raise exception 'maddesiz fark kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.submit_expertise_result(r, true, jsonb_build_array(jsonb_build_object('text', 'Tavan değişmiş')), 'kısa'); raise exception 'kısa görüş kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.submit_expertise_result(r, true, jsonb_build_array(
      jsonb_build_object('item_id', (select id from ids where name='fi2'), 'text', 'Tavan değişmiş, ön tampon boyalı')), 'Tavan sacı değişmiş, beyan edilmemiş.');
  perform api.upload_expertise_report(r, r::text || '/rapor.pdf');
  perform api.valet_add_photo(r, 'return', r::text || '/b1.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b2.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b3.jpg');
  perform api.valet_add_photo(r, 'return', r::text || '/b4.jpg');
  perform api.valet_submit_form(r, 'Test sürüşü sorunsuz', 'Vale görüşü sorunsuz');
  perform api.valet_complete_job(r, 41.0, 29.0);
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare t text := (select t from toks where name='q3'); begin
  begin perform api.guarantee_dispute(t, 'kısa'); raise exception 'kısa itiraz';
  exception when invalid_parameter_value then null; end;
  perform api.guarantee_dispute(t, 'Bu hasar benim beyanımda vardı, itiraz ediyorum.');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.decide_expertise_result((select id from ids where name='q3'), 'not_buying'); raise exception 'itirazlı talepte karar verildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare r uuid := (select id from ids where name='q3'); begin
  begin perform api.admin_settle_expertise(r, 'match', 'uyumlu denmez'); raise exception 'farklı sonuca uyumlu kararı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_settle_expertise(r, 'agreed', 'x'); raise exception 'gerekçesiz karar';
  exception when invalid_parameter_value then null; end;
  perform api.admin_settle_expertise(r, 'agreed', 'İtiraz incelendi, talep eden ile anlaşıldı');
  assert (select status from public.t_g(r)) = 'refund_due' and not (select disputed from public.t_g(r));
  assert (select requester_decision from public.t_req(r)) = 'agreed' and (select decision_by_admin from public.t_req(r));
  assert (select refunded_amount from public.t_req(r)) = 0;
  perform api.admin_complete_expertise_request(r);
end $$;
reset role;
do $$ begin assert (select count(*) from finance.reconcile()) = 0; end $$;

-- 12) İptal: güvence kapanır ya da iadeye düşer
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  insert into ids values ('q4', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC126'));
  insert into ids values ('q5', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC127'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare a uuid := (select id from ids where name='q4'); b uuid := (select id from ids where name='q5'); begin
  perform api.admin_set_guarantee_received(b, true, null);
  perform api.admin_cancel_expertise_request(a, 'Araç sahibi ödemedi', false);
  perform api.admin_cancel_expertise_request(b, 'Talep eden vazgeçti', false);
  assert (select status from public.t_g(a)) = 'closed', 'ödenmemiş güvence kapanır';
  assert (select status from public.t_g(b)) = 'refund_due', 'alınmış güvence iadeye düşer';
  begin perform api.admin_set_guarantee_received(a, true, null); raise exception 'iptal talepte güvence işaretlendi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 13) Güvence kapalıyken yeni talepte kayıt açılmaz
update core.settings set value = 'false' where key = 'expertise.guarantee_enabled';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare q uuid; begin
  q := public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34ABC128');
  assert (select id from public.t_g(q)) is null, 'kapalıyken güvence yok';
end $$;
reset role;
update core.settings set value = 'true' where key = 'expertise.guarantee_enabled';

-- 14) Yetkiler
do $$ declare o oid; begin
  for o in select p.oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace
            where s.nspname = 'api' and p.proname in ('get_my_guarantee_link','my_expertise_result','decide_expertise_result','get_request_form','save_request_form',
              'submit_expertise_result','admin_guarantees','admin_expertise_result','admin_set_guarantee_received','admin_guarantee_refund_done',
              'admin_reveal_guarantee_iban','admin_settle_expertise','admin_form_items','admin_save_form_group','admin_save_form_item') loop
    assert not has_function_privilege('anon', o, 'execute'), o::regprocedure::text || ' anon a açık';
    assert has_function_privilege('authenticated', o, 'execute');
  end loop;
  assert has_function_privilege('anon', 'api.get_guarantee_page(text)', 'execute');
  assert not has_function_privilege('authenticated', 'expertise._settle(uuid, text, boolean)', 'execute');
end $$;

rollback;
select '0033 testleri tamam' as sonuc;
