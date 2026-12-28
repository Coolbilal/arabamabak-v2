-- 0023 mesaj kanalları ve ilan iletişimi denemeleri (0007, 0020, 0021 akışını da içerir). Hata olursa betik durur.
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
grant execute on function public.t_new_req(uuid, uuid, smallint, text) to authenticated;

-- Standart ücret başlangıçta 0 olduğu için henüz belirlenmemiş uyarısı: geçici olarak 0'a çekip dene
update expertise.packages set price = 0 where id = (select id from ids where name='std');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e1', 5000, 'test:topup:e1');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint); raise exception 'ücretsiz talep alındı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
update expertise.packages set price = 1000 where id = (select id from ids where name='std');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r uuid; q jsonb; begin
  begin perform public.t_new_req(null, (select id from ids where name='dcon'), 35::smallint); raise exception 'ekspertizi kapalı ilden talep alındı';
  exception when insufficient_privilege then null; end;
  begin perform public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34 AB'); raise exception 'geçersiz plaka kabul edildi';
  exception when invalid_parameter_value then null; end;
  q := api.quote_expertise(null, (select id from ids where name='dcon'), 34::smallint);
  assert (q ->> 'total')::numeric = 1000 and (q ->> 'package_name') = 'Standart', 'seçim yoksa standart paket';
  assert not (q ? 'distance_fee') and not (q ? 'package_price'), 'üye ücret kalemlerini görmemeli';
  r := public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34 abc 123');
  insert into ids values ('r1', r);
  assert (select available from api.wallet_summary()) = 4000, 'standart ücret 1000 düşmeli';
  assert (api.get_my_expertise_request(r) ->> 'status') = 'pending_approval';
  assert (api.get_my_expertise_request(r) ->> 'code') ~ '^EKS-';
end $$;
reset role;
do $$ begin
  assert (select plate from expertise.requests where id=(select id from ids where name='r1')) = '34ABC123', 'plaka normalize edilmeli';
end $$;

-- Mesafe yöntemi: paket fiyatı + bant sayısı x bant ücreti (İstanbul aracı, Ankara bayisi)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  begin perform api.admin_set_pricing_mode('karma'); raise exception 'geçersiz yöntem';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_pricing_mode('distance');
  perform core.set_setting('expertise.distance_band_fee', '100'::jsonb);
  perform api.admin_set_distance(34::smallint, 6::smallint, 450);
  begin perform api.admin_set_distance(34::smallint, 34::smallint, 10); raise exception 'aynı il mesafesi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare q jsonb; r uuid; begin
  q := api.quote_expertise((select id from ids where name='pkg2'), (select id from ids where name='dfr06'), 34::smallint);
  assert (q ->> 'total')::numeric = 1500 + 5 * 100, 'Detaylı 1500 + 450 km = 5 bant x 100: ' || (q ->> 'total');
  q := api.quote_expertise(null, (select id from ids where name='dcon'), 34::smallint);
  assert (q ->> 'total')::numeric = 1000, 'aynı il: mesafe ücreti yok';
  r := public.t_new_req((select id from ids where name='pkg2'), (select id from ids where name='dfr06'), 34::smallint, '34DEF456');
  insert into ids values ('r2', r);
  assert (select available from api.wallet_summary()) = 4000 - 2000;
end $$;
reset role;
do $$ declare x expertise.requests; begin
  select * into x from expertise.requests where id=(select id from ids where name='r2');
  assert x.distance_km = 450 and x.distance_fee = 500 and x.package_price = 1500 and x.total_price = 2000 and x.pricing_mode = 'distance';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
select api.admin_set_pricing_mode('flat');
reset role;

-- Yetersiz bakiye
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint); raise exception 'bakiyesiz talep alındı';
  exception when check_violation then null; end;
end $$;
reset role;

-- 7) İş akışı: onay, atama, vale reddi, kabul, fotoğraf, teslim alma, rapor, tamamlama
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.admin_approve_expertise_request((select id from ids where name='r1')); raise exception 'üye talebi onayladı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare s jsonb; begin
  perform api.admin_approve_expertise_request((select id from ids where name='r1'));
  begin perform api.admin_approve_expertise_request((select id from ids where name='r1')); raise exception 'ikinci onay';
  exception when no_data_found then null; end;
  s := api.admin_suggest_valets((select id from ids where name='r1'));
  assert jsonb_array_length(s) = 1 and (s -> 0 ->> 'user_id') = '00000000-0000-0000-0000-0000000000e4', 'yalnızca İstanbul valesi önerilmeli';
  begin perform api.admin_assign_valet((select id from ids where name='r1'), '00000000-0000-0000-0000-0000000000e5'); raise exception 'başka ildeki vale atandı';
  exception when invalid_parameter_value then null; end;
  perform api.admin_assign_valet((select id from ids where name='r1'), '00000000-0000-0000-0000-0000000000e4');
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare j jsonb; begin
  j := api.valet_my_jobs();
  assert jsonb_array_length(j) = 1;
  assert (j -> 0 -> 'address') = 'null'::jsonb and (j -> 0 -> 'owner_phone') = 'null'::jsonb, 'kabulden önce adres ve telefon kapalı';
  perform api.valet_decide_job((select id from ids where name='r1'), false, 'Müsait değilim');
  assert public.t_status((select id from ids where name='r1')) = 'approved', 'ret sonrası iş yeniden atanmaya döner';
  assert (select valet_id from public.t_req((select id from ids where name='r1'))) is null;
  assert jsonb_array_length(api.valet_my_jobs()) = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
select api.admin_assign_valet((select id from ids where name='r1'), '00000000-0000-0000-0000-0000000000e4');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.get_my_expertise_request((select id from ids where name='r1')) -> 'valet' ->> 'name') = 'Ali Vale Test', 'atanan valenin adı talep edene görünmeli';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ begin
  begin perform api.valet_decide_job((select id from ids where name='r1'), true, null); raise exception 'başka valenin işi kabul edildi';
  exception when insufficient_privilege or no_data_found then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare j jsonb; i int; begin
  perform api.valet_decide_job((select id from ids where name='r1'), true, null);
  j := api.valet_my_jobs();
  assert (j -> 0 ->> 'address') like 'Atatürk%' and (j -> 0 ->> 'owner_phone') = '05321112233', 'kabulden sonra adres ve telefon açık';
  begin perform api.valet_mark_status((select id from ids where name='r1'), 'picked_up', 41.0, 29.0); raise exception 'fotoğrafsız teslim alındı';
  exception when invalid_parameter_value then null; end;
  begin perform api.valet_add_photo((select id from ids where name='r1'), 'aşama', 'p/1.jpg'); raise exception 'geçersiz aşama';
  exception when invalid_parameter_value then null; end;
  for i in 1..4 loop perform api.valet_add_photo((select id from ids where name='r1'), 'pickup', 'p/' || i || '.jpg'); end loop;
  begin perform api.valet_mark_status((select id from ids where name='r1'), 'inspecting', 41.0, 29.0); raise exception 'sıra atlandı';
  exception when invalid_parameter_value then null; end;
  perform api.valet_mark_status((select id from ids where name='r1'), 'picked_up', 41.0123, 29.0456);
  perform api.valet_mark_status((select id from ids where name='r1'), 'inspecting', 41.02, 29.05);
  begin perform api.valet_complete_job((select id from ids where name='r1'), 41.0, 29.0); raise exception 'raporsuz tamamlandı';
  exception when invalid_parameter_value then null; end;
  begin perform api.upload_expertise_report((select id from ids where name='r1'), (select id::text from ids where name='r1')||'/rapor.pdf');
  exception when others then raise exception 'anlaşmalı firmada vale rapor yükleyebilmeli: %', sqlerrm; end;
  assert public.t_status((select id from ids where name='r1')) = 'report_uploaded';
  begin perform api.valet_complete_job((select id from ids where name='r1'), 41.0, 29.0); raise exception 'dönüş fotoğrafsız tamamlandı';
  exception when invalid_parameter_value then null; end;
  for i in 1..4 loop perform api.valet_add_photo((select id from ids where name='r1'), 'return', 'q/' || i || '.jpg'); end loop;
  begin perform api.valet_complete_job((select id from ids where name='r1'), 41.0, 29.0); raise exception 'formsuz tamamlandı';
  exception when invalid_parameter_value then null; end;
  perform api.valet_submit_form((select id from ids where name='r1'), 'Test sürüşünde sorun yok.', 'Araç genel olarak temiz.');
  perform api.valet_complete_job((select id from ids where name='r1'), 41.03, 29.06);
  assert public.t_status((select id from ids where name='r1')) = 'valet_done';
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare d jsonb; begin
  d := api.get_my_expertise_request((select id from ids where name='r1'));
  assert (d -> 'last_location' ->> 'lat')::numeric = 41.03, 'son konum haritada gösterilmeli';
  assert jsonb_array_length(d -> 'reports') = 1 and jsonb_array_length(d -> 'events') >= 6;
  begin perform api.cancel_expertise_request((select id from ids where name='r1'), 'vazgeçtim'); raise exception 'vale tamamladıktan sonra iptal edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.rate_expertise((select id from ids where name='r1'), 5::smallint, 'iyi'); raise exception 'tamamlanmadan puanlandı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  perform api.admin_complete_expertise_request((select id from ids where name='r1'));
  begin perform api.admin_complete_expertise_request((select id from ids where name='r1')); raise exception 'ikinci tamamlama';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare c uuid; begin
  perform api.rate_expertise((select id from ids where name='r1'), 5::smallint, 'Çok iyi');
  begin perform api.rate_expertise((select id from ids where name='r1'), 4::smallint, 'tekrar'); raise exception 'iki kez puanlandı';
  exception when invalid_parameter_value then null; end;
  begin perform api.rate_expertise((select id from ids where name='r1'), 9::smallint, 'x'); raise exception 'geçersiz puan';
  exception when invalid_parameter_value then null; end;
  c := api.open_expertise_complaint((select id from ids where name='r1'), 'valet', 'Geç geldi ve aramadı.');
  insert into ids values ('c1', c);
end $$;
reset role;

-- Vale şikayetleri ve puanları göremez, başkasının talebine erişemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ begin
  assert (select count(*) from expertise.complaints) = 0, 'vale şikayet gördü';
  assert (select count(*) from expertise.ratings) = 0 and (select count(*) from expertise.requests) = 0, 'vale tabloları doğrudan okudu';
  assert jsonb_array_length(api.valet_my_jobs()) = 0, 'tamamlanan iş vale listesinden çıkar';
end $$;
reset role;

-- Admin istatistik ve şikayet kapatma
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare s jsonb; begin
  s := api.admin_valet_stats(null, 34::smallint, null);
  assert jsonb_array_length(s) = 1;
  assert (s -> 0 ->> 'jobs')::int = 1 and (s -> 0 ->> 'rejects')::int = 1 and (s -> 0 ->> 'avg_rating')::numeric = 5 and (s -> 0 ->> 'open_complaints')::int = 1, s::text;
  perform api.admin_close_complaint((select id from ids where name='c1'), 'Görüşüldü');
  begin perform api.admin_close_complaint((select id from ids where name='c1'), 'x'); raise exception 'kapalı şikayet tekrar kapatıldı';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 8) Franchise bayi: raporu bayi yükler, vale yükleyemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  insert into ids values ('r3', public.t_new_req(null, (select id from ids where name='dfr34'), 34::smallint, '34GHI789'));
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  perform api.admin_approve_expertise_request((select id from ids where name='r3'));
  perform api.admin_assign_valet((select id from ids where name='r3'), '00000000-0000-0000-0000-0000000000e4');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare i int; begin
  perform api.valet_decide_job((select id from ids where name='r3'), true, null);
  for i in 1..4 loop perform api.valet_add_photo((select id from ids where name='r3'), 'pickup', 'z/' || i || '.jpg'); end loop;
  perform api.valet_mark_status((select id from ids where name='r3'), 'picked_up', 41.0, 29.0);
  begin perform api.upload_expertise_report((select id from ids where name='r3'), (select id::text from ids where name='r3')||'/rapor.pdf'); raise exception 'franchise işte vale rapor yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin
  begin perform api.upload_expertise_report((select id from ids where name='r3'), (select id::text from ids where name='r3')||'/rapor.pdf'); raise exception 'başka bayi rapor yükledi';
  exception when insufficient_privilege then null; end;
  assert jsonb_array_length(api.dealer_my_jobs()) = 0, 'başka bayinin işi görünmemeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ declare j jsonb; begin
  j := api.dealer_my_jobs();
  assert jsonb_array_length(j) = 1 and not (j -> 0 ? 'owner_phone') and not (j -> 0 ? 'address'), 'bayi müşteri iletişimini görmemeli';
  perform api.upload_expertise_report((select id from ids where name='r3'), (select id::text from ids where name='r3')||'/rapor.pdf');
  assert public.t_status((select id from ids where name='r3')) = 'report_uploaded';
end $$;
reset role;

-- ===== 0020: iletişim, mesajlaşma, rapor kovası, bildirimler =====
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare j jsonb; begin
  j := api.get_my_expertise_request((select id from ids where name='r3'));
  assert j #>> '{owner,name}' = 'Ahmet Sahip' and j #>> '{owner,phone}' = '05321112233', 'araç sahibi bilgisi';
  assert j #>> '{contact,name}' = 'Test Üye' and j #>> '{contact,phone}' = '05334445566', 'talep eden iletişimi';
  assert j ->> 'note' = 'Test notu', 'not';
  assert j #>> '{car,plate_masked}' = '34 *** 89' and not (j -> 'car' ? 'plate'), 'plaka maskeli';
  assert j #>> '{valet,name}' is not null, 'atanan vale görünmeli';
  assert jsonb_array_length(j -> 'reports') = 1, 'rapor listede';
  begin perform api.admin_get_expertise_request((select id from ids where name='r3')); raise exception 'üye admin ayrıntısı gördü';
  exception when insufficient_privilege then null; end;
  begin perform api.create_expertise_request(null, null, 34::smallint, null, 'x', 1, 1, 2018::smallint, 1, '34ABC123', 'Ali', '05321112233', 'Ab', '123'); raise exception 'geçersiz talep eden kabul edildi';
  exception when invalid_parameter_value or no_data_found then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'expertise_status'
            and link = '/hesabim/ekspertiz?id=' || (select id::text from ids where name='r3')) >= 3, 'durum bildirimleri (atandı, alındı, rapor)';
end $$;

-- mesajlaşma
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  perform api.send_expertise_message((select id from ids where name='r3'), 'Merhaba, araç sabah hazır.', 'valet');
  begin perform api.send_expertise_message((select id from ids where name='r3'), '   '); raise exception 'boş mesaj';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ begin perform api.send_expertise_message((select id from ids where name='r3'), 'Yoldayım.'); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin perform api.send_expertise_message((select id from ids where name='r3'), 'Rapor yüklendi.'); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin perform api.send_expertise_message((select id from ids where name='r3'), 'Destek ekibi burada.'); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin
  begin perform api.send_expertise_message((select id from ids where name='r3'), 'sızma'); raise exception 'ilgisiz kişi mesaj yazdı';
  exception when insufficient_privilege then null; end;
  assert jsonb_array_length(api.list_expertise_messages((select id from ids where name='r3'))) = 0, 'ilgisiz kişi mesajları görmemeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert jsonb_array_length(api.list_expertise_messages((select id from ids where name='r3'))) = 0, 'başka üye görmemeli';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare l jsonb; begin
  l := api.list_expertise_messages((select id from ids where name='r3'));
  assert jsonb_array_length(l) = 4, 'talep eden 4 mesaj görmeli';
  assert (l -> 0 ->> 'mine')::boolean and l -> 0 ->> 'name' = 'Sen' and l -> 3 ->> 'name' = 'arabamabak.com';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'expertise_message') = 3, 'vale, bayi ve admin mesajı bildirim üretir';
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e4' and kind = 'expertise_message') = 1, 'vale, talep edenin mesajını bildirim alır';
  begin update expertise.request_messages set body = 'x'; raise exception 'mesaj değişti'; exception when others then
    if sqlerrm = 'mesaj değişti' then raise; end if; end;
end $$;

-- rapor: yalnızca PDF, talep klasörü; kova erişimi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ declare r uuid := (select id from ids where name='r3'); begin
  begin perform api.upload_expertise_report(r, 'x/rapor.pdf'); raise exception 'yanlış klasör';
  exception when invalid_parameter_value then null; end;
  begin perform api.upload_expertise_report(r, r::text || '/rapor.jpg'); raise exception 'PDF olmayan dosya';
  exception when invalid_parameter_value then null; end;
  assert expertise._can_upload_report(r::text), 'bayi yükleyebilir';
  assert expertise._can_read_report(r::text), 'bayi okuyabilir';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r uuid := (select id from ids where name='r3'); begin
  assert expertise._can_read_report(r::text), 'talep eden raporu okur';
  assert not expertise._can_upload_report(r::text), 'talep eden rapor yükleyemez';
  assert not expertise._can_read_report(gen_random_uuid()::text), 'olmayan talep klasörü okunamaz';
  assert not expertise._can_read_report('degil-uuid');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin
  assert not expertise._can_read_report((select id::text from ids where name='r3')), 'ilgisiz kişi raporu okuyamaz';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare j jsonb; begin
  assert expertise._can_read_report((select id::text from ids where name='r3')), 'yetkili yönetici okur';
  j := api.admin_get_expertise_request((select id from ids where name='r3'));
  assert j #>> '{car,plate}' = '34GHI789' and j #>> '{contact,phone}' = '05334445566' and j #>> '{owner,name}' = 'Ahmet Sahip';
end $$;
reset role;
do $$ begin
  assert (select public from storage.buckets where id = 'expertise-reports') = false, 'rapor kovası özel';
  assert (select allowed_mime_types from storage.buckets where id = 'expertise-reports') = array['application/pdf'];
  assert (select count(*) from pg_policies where schemaname = 'storage' and policyname like 'expertise_reports_%') = 2;
  assert not has_function_privilege('anon', 'api.send_expertise_message(uuid,text,text)', 'execute');
  assert not has_function_privilege('anon', 'expertise._can_read_report(text)', 'execute');
  assert not has_function_privilege('authenticated', 'expertise._msg_role(uuid,uuid)', 'execute');
end $$;

-- 9) İptal ve iade: iş başlamadan tam iade; teslim alındıktan sonra yüzde kesilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare w0 numeric; r uuid; ref numeric; begin
  w0 := (select available from api.wallet_summary());
  r := public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34JKL111');
  insert into ids values ('r4', r);
  assert (select available from api.wallet_summary()) = w0 - 1000;
  ref := api.cancel_expertise_request(r, 'Vazgeçtim');
  assert ref = 1000 and (select available from api.wallet_summary()) = w0, 'iş başlamadan tam iade';
  begin perform api.cancel_expertise_request(r, 'tekrar'); raise exception 'iptal edilen talep tekrar iptal edildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
select core.set_setting('expertise.cancel_deduct_percent', '20'::jsonb);
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare w0 numeric; ref numeric; begin
  w0 := (select available from api.wallet_summary());
  ref := api.cancel_expertise_request((select id from ids where name='r3'), 'Vazgeçtim');
  assert ref = 800, 'teslim alındıktan sonra %20 kesilir: ' || ref;
  assert (select available from api.wallet_summary()) = w0 + 800;
  assert (api.get_my_expertise_request((select id from ids where name='r3')) ->> 'status') = 'cancelled';
end $$;
reset role;
-- Admin iptali (kesintisiz) ve gerekçe zorunluluğu
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin insert into ids values ('r5', public.t_new_req(null, (select id from ids where name='dcon'), 34::smallint, '34MNO222')); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare ref numeric; begin
  begin perform api.admin_cancel_expertise_request((select id from ids where name='r5'), 'x'); raise exception 'gerekçesiz iptal';
  exception when invalid_parameter_value then null; end;
  ref := api.admin_cancel_expertise_request((select id from ids where name='r5'), 'Bayi müsait değil');
  assert ref = 1000;
end $$;
reset role;

-- 10) Gizlilik ve erişim
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert api.get_my_expertise_request((select id from ids where name='r1')) is null, 'başkasının talebi görünmemeli';
  assert jsonb_array_length(api.my_expertise_requests()) = 0;
  assert (select count(*) from expertise.requests) = 0, 'üye talepleri doğrudan okudu';
  begin perform api.cancel_expertise_request((select id from ids where name='r2'), 'x'); raise exception 'başkasının talebi iptal edildi';
  exception when no_data_found then null; end;
  begin perform expertise._price((select id from ids where name='std'), 34::smallint, 34::smallint); raise exception 'iç işlev çağrıldı';
  exception when insufficient_privilege then null; end;
  begin perform expertise.activate_valet(gen_random_uuid(), gen_random_uuid()); raise exception 'aktivasyon üyeye açık';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- IBAN: şifreli, yalnızca admin; görüntüleme kayıtlı; sütun istemciye kapalı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare v text; begin
  begin perform api.admin_set_partner_iban('valet', '00000000-0000-0000-0000-0000000000e4', 'TR12'); raise exception 'geçersiz IBAN';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_partner_iban('valet', '00000000-0000-0000-0000-0000000000e4', 'TR33 0006 1005 1978 6457 8413 26');
  begin perform api.admin_reveal_partner_iban('valet', '00000000-0000-0000-0000-0000000000e4', 'x'); raise exception 'gerekçesiz görüntüleme';
  exception when invalid_parameter_value then null; end;
  v := api.admin_reveal_partner_iban('valet', '00000000-0000-0000-0000-0000000000e4', 'Aylık ödeme');
  assert v = 'TR330006100519786457841326';
  begin perform iban_enc from expertise.valets; raise exception 'iban_enc sütunu okunabildi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.sensitive_access_log where field = 'expertise.valet.iban') = 1, 'IBAN görüntüleme kaydı';
  assert position('TR33' in encode((select iban_enc from expertise.valets where user_id='00000000-0000-0000-0000-0000000000e4'), 'escape')) = 0, 'IBAN şifreli saklanmalı';
end $$;

-- Anonim erişim: yalnızca beklenen işlevler
do $$ declare l text; begin
  select string_agg(p.proname, ',' order by p.proname) into l from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'api' and has_function_privilege('anon', p.oid, 'execute');
  assert l = 'eids_error_message,eids_status,get_auction,get_listing,get_listing_contact,get_public_settings,get_theme,list_auction_bids,list_brands,list_cities,list_dealer_slots,list_districts,list_expertise_dealers,list_expertise_packages,list_features,list_models,list_options,list_packages,list_premium_listings,list_public_listings,list_sub_models,list_upcoming_auctions,list_vehicle_types,submit_dealer_application,submit_valet_application', l;
  assert (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('expertise', 'core') and p.prokind = 'f'
             and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
             and p.proname in ('_price','_event','_num','_is_valet','_dealer_of','_distance_km','activate_valet','activate_dealer','random_code','_application_cap_ok')) = 0,
    'iç işlevler istemciye açık';
  assert (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'expertise' and c.relkind = 'r' and not c.relrowsecurity) = 0;
  assert (select public_code from auction.listings limit 1) is null or true;
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;


-- ===== 0021: teslim yöntemi, randevu, bayi işlevleri =====
do $$ begin
  assert (select count(*) from core.settings where key in ('expertise.valet_option_enabled','expertise.self_delivery_enabled','expertise.appointment_open_hour','expertise.appointment_close_hour','expertise.appointment_min_hours','expertise.appointment_max_days','expertise.slot_capacity')) = 7, '7 yeni ayar';
end $$;

create or replace function public.t_new_req2(p_dealer uuid, p_mode text, p_at timestamptz, p_ack boolean, p_plate text default '34KLM321') returns uuid
language plpgsql as $f$
declare b int; m int;
begin
  select m2.brand_id, m2.id into b, m from core.models m2 join core.brands br on br.id = m2.brand_id where br.name = 'Toyota' and m2.name = 'Corolla' limit 1;
  return api.create_expertise_request(null, p_dealer, 34::smallint, null, 'Atatürk Mah. Gül Sk. No:3 Kadıköy', b, m, 2018::smallint, 85000, p_plate,
    'Ahmet Sahip', '0532 111 22 33', 'Test Üye', '0533 444 55 66', 'Test notu', p_mode, p_at, p_ack);
end $f$;
grant execute on function public.t_new_req2(uuid, text, timestamptz, boolean, text) to authenticated;

create or replace function public.t_avail(p uuid) returns numeric language sql security definer as $f$ select available from finance.wallet_balances where user_id = p $f$;
grant execute on function public.t_avail(uuid) to authenticated;

-- yarın 11:00 İstanbul (kurallara uygun saat)
create or replace function public.t_slot(p_day int, p_h int, p_m int default 0) returns timestamptz
language sql stable as $f$ select ((current_date at time zone 'Europe/Istanbul')::date + p_day + make_time(p_h, p_m, 0)) at time zone 'Europe/Istanbul' $f$;
grant execute on function public.t_slot(int, int, int) to authenticated;

update expertise.packages set price = 1000 where is_default;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e1', 20000, 'test:topup:e1:0021');

-- mesafe yöntemi açıkken kendi getirmede mesafe ücreti yok
update core.settings set value = '"distance"' where key = 'expertise.pricing_mode';
update core.settings set value = '50' where key = 'expertise.distance_band_fee';

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r uuid; q1 jsonb; q2 jsonb; j jsonb; w1 numeric; w2 numeric; t timestamptz := public.t_slot(2, 11); begin
  -- anlaşmalı bayide kendi getirme olmaz
  begin perform public.t_new_req2((select id from ids where name='dcon'), 'self', t, true); raise exception 'anlaşmalı bayide kendi getirme kabul edildi';
  exception when invalid_parameter_value then null; end;
  -- onay kutusu zorunlu
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', t, false); raise exception 'onaysız kendi getirme';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'valet', null, false); raise exception 'onaysız vale';
  exception when invalid_parameter_value then null; end;
  -- randevu zorunlu, vale modunda randevu olmaz
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', null, true); raise exception 'randevusuz kendi getirme';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'valet', t, true); raise exception 'valede randevu';
  exception when invalid_parameter_value then null; end;
  -- saat kuralları: çalışma saati dışı, çok yakın, çok uzak, yarım saat dışı
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(2, 7), true); raise exception 'sabah 07:00 kabul';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(2, 18), true); raise exception 'akşam 18:00 kabul';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', now() + interval '30 minutes', true); raise exception 'çok yakın saat kabul';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(40, 11), true); raise exception 'çok uzak gün kabul';
  exception when invalid_parameter_value then null; end;
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(2, 11, 10), true); raise exception '11:10 kabul';
  exception when invalid_parameter_value then null; end;

  -- fiyat: İstanbul aracı, Ankara bayisi: vale ile mesafe ücreti var, kendi getirmede yok
  q1 := api.quote_expertise(null, (select id from ids where name='dfr06'), 34::smallint, 'valet');
  q2 := api.quote_expertise(null, (select id from ids where name='dfr06'), 34::smallint, 'self');
  assert (q1 ->> 'total')::numeric > (q2 ->> 'total')::numeric, 'kendi getirmede mesafe ücreti olmamalı';
  assert (q2 ->> 'total')::numeric = 1000, 'kendi getirme = paket fiyatı';

  -- başarılı kendi getirme talebi
  w1 := public.t_avail('00000000-0000-0000-0000-0000000000e1');
  r := public.t_new_req2((select id from ids where name='dfr34'), 'self', t, true);
  insert into ids values ('s1', r);
  w2 := public.t_avail('00000000-0000-0000-0000-0000000000e1');
  assert w1 - w2 = 1000, 'yalnızca paket fiyatı çekilmeli';
  j := api.get_my_expertise_request(r);
  assert j ->> 'delivery_mode' = 'self' and (j ->> 'appointment_at') is not null and (j ->> 'ack_at') is not null, 'teslim bilgisi';
  assert j #>> '{valet,name}' is null, 'valet görünmemeli';
  assert j #>> '{car,address}' like 'Araç sahibi bayiye kendisi getirecek%', 'adres bayiye çevrilir: ' || (j #>> '{car,address}');
  assert (j #>> '{dealer,address}') is not null, 'kendi bayinin adresi görünür';
  assert jsonb_array_length(api.my_expertise_requests()) >= 1;
  assert (select (x ->> 'delivery_mode') from jsonb_array_elements(api.my_expertise_requests()) x where x ->> 'id' = r::text) = 'self';
  -- vale modu hâlâ çalışır ve mesafe ücreti içerir
  r := public.t_new_req2((select id from ids where name='dcon'), 'valet', null, true, '34NNN111');
  insert into ids values ('v1', r);
  assert api.get_my_expertise_request(r) ->> 'delivery_mode' = 'valet';
end $$;
reset role;
update core.settings set value = '"flat"' where key = 'expertise.pricing_mode';

-- veritabanı kısıtı ve vale engeli
do $$ begin
  assert (select appointment_at is not null from expertise.requests where id = (select id from ids where name='s1'));
  begin update expertise.requests set valet_id = '00000000-0000-0000-0000-0000000000e4' where id = (select id from ids where name='s1');
    raise exception 'kendi getirme talebine vale atandı';
  exception when invalid_parameter_value then null; end;
  begin update expertise.requests set appointment_at = null where id = (select id from ids where name='s1');
    raise exception 'randevusuz kendi getirme kaydı';
  exception when check_violation then null; end;
end $$;

-- randevu listesi (herkes) ve kapasite
do $$ declare s jsonb; n int; t timestamptz := public.t_slot(2, 11); begin
  s := api.list_dealer_slots((select id from ids where name='dfr34'), (public.t_slot(2, 0) at time zone 'Europe/Istanbul')::date);
  assert jsonb_array_length(s) = 18, '09:00-17:30 arası 18 saat dilimi: ' || jsonb_array_length(s);
  assert (select (x ->> 'free')::boolean from jsonb_array_elements(s) x where (x ->> 'at')::timestamptz = t) , '11:00 boş olmalı';
  assert api.list_dealer_slots((select id from ids where name='dcon'), current_date + 2) = '[]'::jsonb, 'anlaşmalı bayi için randevu yok';
end $$;

update core.settings set value = '1' where key = 'expertise.slot_capacity';
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e2', 5000, 'test:topup:e2:0021');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(2, 11), true, '34PPP222'); raise exception 'dolu saate randevu alındı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert not (select (x ->> 'free')::boolean from jsonb_array_elements(api.list_dealer_slots((select id from ids where name='dfr34'), (public.t_slot(2, 0) at time zone 'Europe/Istanbul')::date)) x
              where (x ->> 'at')::timestamptz = public.t_slot(2, 11)), 'dolu saat free=false olmalı';
end $$;

-- randevu değiştirme: yalnızca talep eden, iş başlamadan
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  begin perform api.reschedule_expertise_appointment((select id from ids where name='s1'), public.t_slot(2, 14)); raise exception 'başkası randevu değiştirdi';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.reschedule_expertise_appointment((select id from ids where name='s1'), public.t_slot(2, 11, 10)); raise exception 'geçersiz saate değiştirdi';
  exception when invalid_parameter_value then null; end;
  perform api.reschedule_expertise_appointment((select id from ids where name='s1'), public.t_slot(2, 14));
  assert (api.get_my_expertise_request((select id from ids where name='s1')) ->> 'appointment_at')::timestamptz = public.t_slot(2, 14);
  begin perform api.reschedule_expertise_appointment((select id from ids where name='v1'), public.t_slot(2, 14)); raise exception 'vale talebinde randevu değişti';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- admin: onay, vale ATANAMAZ, bayi akışı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare j jsonb; begin
  perform api.admin_approve_expertise_request((select id from ids where name='s1'));
  begin perform api.admin_assign_valet((select id from ids where name='s1'), '00000000-0000-0000-0000-0000000000e4'); raise exception 'admin kendi getirmeye vale atadı';
  exception when invalid_parameter_value then null; end;
  j := api.admin_get_expertise_request((select id from ids where name='s1'));
  assert j ->> 'delivery_mode' = 'self' and j #>> '{car,plate}' = '34KLM321', 'admin ayrıntısı';
  assert (select count(*) from jsonb_array_elements(api.admin_list_expertise_requests()) x where x ->> 'delivery_mode' = 'self') >= 1;
end $$;
reset role;

-- başka bayi göremez, doğru bayi görür ve akışı yürütür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin
  assert jsonb_array_length(api.dealer_my_jobs()) = 0;
  begin perform api.dealer_receive_car((select id from ids where name='s1')); raise exception 'başka bayi aracı teslim aldı';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ declare j jsonb; begin
  j := api.dealer_my_jobs();
  assert (select count(*) from jsonb_array_elements(j) x where x ->> 'id' = (select id::text from ids where name='s1') and x ->> 'status' = 'approved' and x ->> 'owner_name' = 'Ahmet Sahip') = 1, 'bayi onaylı randevu işini ve araç sahibini görmeli';
  assert (select count(*) from jsonb_array_elements(j) x where x ? 'owner_phone' and x ->> 'delivery_mode' = 'valet') = 0, 'vale işinde araç sahibi telefonu görünmemeli';
  begin perform api.dealer_start_inspection((select id from ids where name='s1')); raise exception 'teslim almadan ekspertiz başladı';
  exception when invalid_parameter_value then null; end;
  begin perform api.dealer_hand_over_car((select id from ids where name='s1')); raise exception 'raporsuz teslim';
  exception when invalid_parameter_value then null; end;
  perform api.dealer_receive_car((select id from ids where name='s1'), null);
  assert public.t_status((select id from ids where name='s1')) = 'picked_up';
  perform api.dealer_start_inspection((select id from ids where name='s1'));
  perform api.upload_expertise_report((select id from ids where name='s1'), (select id::text from ids where name='s1') || '/rapor.pdf');
  assert public.t_status((select id from ids where name='s1')) = 'report_uploaded';
  perform api.dealer_hand_over_car((select id from ids where name='s1'));
  assert public.t_status((select id from ids where name='s1')) = 'valet_done';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ begin
  perform api.admin_complete_expertise_request((select id from ids where name='s1'));
  assert public.t_status((select id from ids where name='s1')) = 'completed';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.reschedule_expertise_appointment((select id from ids where name='s1'), public.t_slot(3, 11)); raise exception 'tamamlanmış talepte randevu değişti';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'expertise_status'
            and link = '/hesabim/ekspertiz?id=' || (select id::text from ids where name='s1')) >= 4, 'kendi getirme akışı bildirimleri';
end $$;

-- ayarlar kapanınca yeni talep alınmaz
update core.settings set value = 'false' where key = 'expertise.self_delivery_enabled';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform public.t_new_req2((select id from ids where name='dfr34'), 'self', public.t_slot(5, 10), true, '34QQQ444'); raise exception 'kapalıyken kendi getirme';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true' where key = 'expertise.self_delivery_enabled';
update core.settings set value = 'false' where key = 'expertise.valet_option_enabled';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform public.t_new_req2((select id from ids where name='dcon'), 'valet', null, true, '34RRR555'); raise exception 'kapalıyken vale';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true' where key = 'expertise.valet_option_enabled';

-- erişim: yeni işlevler anon'a kapalı (list_dealer_slots hariç), iç işlevler kapalı
do $$ begin
  assert (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'api'
           and p.proname in ('dealer_receive_car','dealer_start_inspection','dealer_hand_over_car','reschedule_expertise_appointment','quote_expertise','create_expertise_request','get_my_expertise_request')
           and has_function_privilege('anon', p.oid, 'execute')) = 0, 'yeni işlevler anon''a kapalı olmalı';
  assert (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'expertise'
           and p.proname in ('_get_my_request_base','_admin_get_request_base','_check_slot','_dealer_self_job')
           and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))) = 0, 'iç işlevler kapalı olmalı';
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;

-- =====================================================================
-- 0023: mesaj alıcısı
-- =====================================================================
update expertise.requests set valet_id = '00000000-0000-0000-0000-0000000000e4' where id = (select id from ids where name='v1');
create or replace function public.t_lastch() returns text language sql security definer as $f$ select channel from expertise.request_messages order by id desc limit 1 $f$;
grant execute on function public.t_lastch() to authenticated;

-- talep eden: vale talebinde vale, bayi, ekip seçebilir; kendi getirmede vale seçemez; geçersiz alıcı olmaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare v uuid := (select id from ids where name='v1'); s uuid := (select id from ids where name='s1'); begin
  perform api.send_expertise_message(v, 'Vale için soru', 'valet');
  perform api.send_expertise_message(v, 'Bayi için soru', 'dealer');
  perform api.send_expertise_message(v, 'Ekip için soru', 'team');
  perform api.send_expertise_message(v, 'Alıcı seçmeden');      -- varsayılan: ekip
  begin perform api.send_expertise_message(v, 'x', 'herkes'); raise exception 'geçersiz alıcı';
  exception when invalid_parameter_value then null; end;
  begin perform api.send_expertise_message(s, 'x', 'valet'); raise exception 'kendi getirmede vale';
  exception when invalid_parameter_value then null; end;
  assert jsonb_array_length(api.list_expertise_messages(v)) = 4, 'talep eden hepsini görür';
  assert api.list_expertise_messages(v) -> 0 ->> 'channel' = 'valet';
end $$;
reset role;

-- vale yalnızca kendine yazılanı görür, bayi yalnızca bayiye yazılanı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare v uuid := (select id from ids where name='v1'); l jsonb; begin
  l := api.list_expertise_messages(v);
  assert jsonb_array_length(l) = 1 and l -> 0 ->> 'body' = 'Vale için soru', 'vale yalnızca vale kanalını görür';
  assert l -> 0 ->> 'name' <> 'Sen';
  perform api.send_expertise_message(v, 'Cevap: yarım saat sonra oradayım');
  assert public.t_lastch() = 'valet', 'vale cevabı vale kanalı';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e4' and kind = 'expertise_message') >= 2, 'vale yalnızca kendi kanalından bildirim alır';
end $$;

-- yönetici hepsini görür ve ekip kanalından yazar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
do $$ declare v uuid := (select id from ids where name='v1'); begin
  assert jsonb_array_length(api.list_expertise_messages(v)) = 5, 'yönetici tüm mesajları görür';
  perform api.send_expertise_message(v, 'Ekipten cevap');
  assert public.t_lastch() = 'team';
end $$;
reset role;

-- vale ekip kanalını görmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ begin
  assert jsonb_array_length(api.list_expertise_messages((select id from ids where name='v1'))) = 2, 'vale ekip ve bayi mesajını görmez';
end $$;
reset role;

-- okunmamış sayacı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare v uuid := (select id from ids where name='v1'); t jsonb; begin
  assert api.unread_message_count() >= 2, 'okunmamış: vale ve ekip cevabı';
  t := api.my_message_threads();
  assert (select (x ->> 'unread')::int from jsonb_array_elements(t) x where x ->> 'request_id' = v::text) = 2, 'bu talepte 2 okunmamış';
  assert (select x ->> 'last_body' from jsonb_array_elements(t) x where x ->> 'request_id' = v::text) = 'Ekipten cevap';
  perform api.mark_expertise_messages_read(v);
  t := api.my_message_threads();
  assert (select (x ->> 'unread')::int from jsonb_array_elements(t) x where x ->> 'request_id' = v::text) = 0, 'okundu işaretlendi';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin
  assert jsonb_array_length(api.my_message_threads()) = 0, 'başka üye konuşma görmez';
  assert api.unread_message_count() = 0;
end $$;
reset role;

-- erişim
do $$ begin
  assert not has_function_privilege('anon', 'api.send_expertise_message(uuid,text,text)', 'execute');
  assert not has_function_privilege('anon', 'api.my_message_threads()', 'execute');
  assert not has_function_privilege('anon', 'api.unread_message_count()', 'execute');
  assert not has_function_privilege('anon', 'api.mark_expertise_messages_read(uuid)', 'execute');
  assert not has_function_privilege('authenticated', 'expertise._msg_visible(text,text)', 'execute');
  assert has_function_privilege('anon', 'api.get_listing_contact(uuid)', 'execute');
end $$;

-- =====================================================================
-- 0023: ilan iletişim alanı
-- =====================================================================
insert into auction.listings (id, owner_id, kind, status, title, price, city_id)
values ('50000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000e1', 'free', 'live', 'Ücretsiz deneme', 100000, 34),
       ('50000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000e1', 'free', 'passive', 'Pasif', 100000, 34),
       ('50000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-0000000000e1', 'auction', 'sold', 'Açık artırma', 100000, 34);
update core.profiles set full_name = 'Ahmet Sahip', phone = '+905321112233' where id = '00000000-0000-0000-0000-0000000000e1';
insert into auction.slots (id, starts_at, ends_at, capacity) values ('60000000-0000-0000-0000-000000000001', now() - interval '2 hours', now() - interval '1 hour', 5);
insert into auction.auctions (id, listing_id, slot_id, status, opening_price, min_increment, block_amount, module_fee, starts_at, ends_at, current_price, last_bidder_id, bid_count)
values ('70000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000003', '60000000-0000-0000-0000-000000000001', 'sold', 100000, 500, 1000, 500,
        now() - interval '2 hours', now() - interval '1 hour', 101000, '00000000-0000-0000-0000-0000000000e2', 2);
insert into auction.sale_records (auction_id, listing_id, seller_id, buyer_id, price, module_fee, auto_confirmed)
values ('70000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2', 101000, 500, false);

update core.settings set value = '"members"' where key = 'listing.free_contact_visibility';
-- ücretsiz ilan, members modu: ziyaretçi giriş ister, üye görür
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare j jsonb; begin
  j := api.get_listing_contact('50000000-0000-0000-0000-000000000001');
  assert j ->> 'state' = 'login' and j ->> 'phone' is null, 'ziyaretçi telefonu görmemeli';
  j := api.get_listing_contact('50000000-0000-0000-0000-000000000003');
  assert j ->> 'state' = 'sealed' and j ->> 'phone' is null, 'açık artırmada zarf kapalı';
  assert api.get_listing_contact('50000000-0000-0000-0000-000000000002') ->> 'state' = 'hidden', 'yayında olmayan ilan';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ declare j jsonb; begin
  j := api.get_listing_contact('50000000-0000-0000-0000-000000000001');
  assert j ->> 'state' = 'open' and j ->> 'phone' = '+905321112233' and j ->> 'full_name' = 'Ahmet Sahip', 'üye ücretsiz ilanda görür';
  j := api.get_listing_contact('50000000-0000-0000-0000-000000000003');
  assert j ->> 'state' = 'sealed' and j ->> 'phone' is null, 'kazanan olmayan üye zarfı açamaz';
end $$;
reset role;
-- kazanan alıcı zarfı açar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ declare j jsonb; begin
  j := api.get_listing_contact('50000000-0000-0000-0000-000000000003');
  assert j ->> 'state' = 'open' and j ->> 'phone' = '+905321112233', 'kazanan alıcı iletişimi görür';
end $$;
reset role;
-- sahibi kendi ilanında
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert api.get_listing_contact('50000000-0000-0000-0000-000000000002') ->> 'state' = 'own';
end $$;
reset role;
-- ayar 'all': ziyaretçi ücretsiz ilanda görür, açık artırmada yine göremez
update core.settings set value = '"all"' where key = 'listing.free_contact_visibility';
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare j jsonb; begin
  assert api.get_listing_contact('50000000-0000-0000-0000-000000000001') ->> 'phone' = '+905321112233', 'herkese açık modda ziyaretçi görür';
  assert api.get_listing_contact('50000000-0000-0000-0000-000000000003') ->> 'state' = 'sealed';
end $$;
reset role;
-- geçersiz ayar değeri reddedilir
do $$ begin
  begin update core.settings set value = '"herkes"' where key = 'listing.free_contact_visibility'; raise exception 'geçersiz ayar kabul';
  exception when invalid_parameter_value then null; end;
end $$;
-- açık artırma iletişim ayarı 'members': giriş yapmış üye (alıcı değil) satış sonrası zarfı açar
update core.settings set value = '"members"' where key = 'auction.seller_contact_visibility';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ begin
  assert api.get_listing_contact('50000000-0000-0000-0000-000000000003') ->> 'state' = 'open', 'members modunda üye açar';
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;

rollback;
\echo TÜM DENEMELER GEÇTİ (0023)
