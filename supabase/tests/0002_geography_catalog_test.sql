\set ON_ERROR_STOP on
begin;

-- Sayılar
do $$ begin
  assert (select count(*) from core.cities) = 81, 'il sayısı 81 olmalı';
  assert (select count(*) from core.districts) = 973, 'ilçe sayısı 973 olmalı';
  assert (select count(*) from core.city_service_flags where enabled) = 0, 'tüm iller kapalı başlamalı';
  assert (select count(*) from core.city_service_flags) = 81, 'her ile bir anahtar';
  assert (select count(*) from core.vehicle_types) = 6;
  assert (select count(*) from core.brands) >= 80;
  assert (select count(*) from core.models) >= 600;
end $$;

-- Ek biçimleri (örnekler)
do $$ begin
  assert (select name_from from core.cities where id = 6)  = 'Ankara''dan';
  assert (select name_from from core.cities where id = 35) = 'İzmir''den';
  assert (select name_from from core.cities where id = 58) = 'Sivas''tan';
  assert (select name_from from core.cities where id = 11) = 'Bilecik''ten';
  assert (select name_from from core.cities where id = 34) = 'İstanbul''dan';
  assert (select name_from from core.cities where id = 78) = 'Karabük''ten';
  assert (select count(*) from core.cities where name_from not like name || '''%') = 0, 'ek, il adının hemen ardından gelmeli';
end $$;

-- Düzeltilen ilçeler
do $$ begin
  assert exists (select 1 from core.districts d join core.cities c on c.id=d.city_id where c.name='Zonguldak' and d.name='Kozlu');
  assert exists (select 1 from core.districts d join core.cities c on c.id=d.city_id where c.name='Niğde' and d.name='Merkez');
  assert not exists (select 1 from core.districts d join core.cities c on c.id=d.city_id where c.name='Ankara' and d.name='Kazan');
  assert (select count(*) from core.districts d join core.cities c on c.id=d.city_id where c.name='İstanbul') = 39;
end $$;

-- Her model markasının o türde listelendiği doğrulanır (yabancı anahtar zaten zorlar)
do $$ begin
  assert not exists (select 1 from core.models m left join core.brand_vehicle_types b
      on b.brand_id=m.brand_id and b.vehicle_type=m.vehicle_type where b.brand_id is null);
  assert (select count(*) from core.models m join core.brands b on b.id=m.brand_id where b.name='BMW' and m.vehicle_type='otomobil') >= 10;
end $$;

-- Araç sınıfı izinleri: ticari başlangıçta kapalı, diğerleri açık
do $$ begin
  assert not core.vehicle_type_allowed('ticari','auction'), 'ticari açık artırmada kapalı olmalı';
  assert not core.vehicle_type_allowed('ticari','free'), 'ticari ücretsiz ilanda kapalı olmalı';
  assert core.vehicle_type_allowed('otomobil','auction'), 'otomobil açık artırmada açık olmalı';
  assert core.vehicle_type_allowed('suv_pickup','free'), 'suv ücretsiz ilanda açık olmalı';
  assert not core.vehicle_type_allowed('yok','auction'), 'bilinmeyen sınıf reddedilmeli';
end $$;

-- Kullanıcılar ve roller
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001','uye@test'),
  ('00000000-0000-0000-0000-000000000003','icerik@test'),
  ('00000000-0000-0000-0000-000000000005','ekspertiz@test');
insert into core.admin_roles (id, name) values
  ('10000000-0000-0000-0000-000000000002','Ayar yöneticisi'),
  ('10000000-0000-0000-0000-000000000003','Ekspertiz yöneticisi');
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-000000000002','settings','edit'),
  ('10000000-0000-0000-0000-000000000003','expertise','edit');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-000000000003','ayar','10000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000005','eksp','10000000-0000-0000-0000-000000000003');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Normal üye okur, yazamaz
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
do $$ begin
  assert (select count(*) from core.cities) = 81, 'üye illeri okuyabilmeli';
  begin insert into core.brands(name) values ('Sahte'); raise exception 'üye marka ekledi';
  exception when insufficient_privilege or others then
    if sqlerrm like 'üye marka ekledi' then raise; end if; end;
  begin perform core.set_city_service(34::smallint,'expertise',true); raise exception 'üye ilçe hizmeti açtı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Ayar yöneticisi: marka ekler, denetim kaydı düşer; ekspertiz anahtarını açamaz
select pg_temp.as_user('00000000-0000-0000-0000-000000000003');
do $$ begin
  insert into core.brands(name) values ('Deneme Marka');
  update core.brands set name='Deneme Marka 2' where name='Deneme Marka';
  assert (select count(*) from core.brands where name='Deneme Marka 2') = 1;
  begin perform core.set_city_service(34::smallint,'expertise',true); raise exception 'ayar yöneticisi hizmeti açtı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where entity='brands') = 2, 'marka değişiklikleri denetime yazılmalı';
end $$;

-- iki adımlı doğrulama olmadan yazamaz
select pg_temp.as_user('00000000-0000-0000-0000-000000000003','aal1');
do $$ begin
  begin insert into core.brands(name) values ('Aal1 Marka'); raise exception 'aal1 yazdı';
  exception when others then if sqlerrm like 'aal1 yazdı' then raise; end if; end;
end $$;
reset role;

-- Ekspertiz yöneticisi ili açar ve kapatır
select pg_temp.as_user('00000000-0000-0000-0000-000000000005');
do $$ begin
  perform core.set_city_service(34::smallint,'expertise',true);
  assert core.city_service_enabled(34::smallint,'expertise'), 'İstanbul açılmalı';
  assert not core.city_service_enabled(6::smallint,'expertise'), 'Ankara kapalı kalmalı';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action='city_service.toggle') = 1;
end $$;

-- Araç sınıfı izni: yalnızca açık artırma yetkisi olan yönetici değiştirir
insert into core.admin_roles (id, name) values ('10000000-0000-0000-0000-000000000004','Açık artırma yöneticisi');
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-000000000004','auction','edit');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000006','aa@test');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-000000000006','acikart','10000000-0000-0000-0000-000000000004');
select pg_temp.as_user('00000000-0000-0000-0000-000000000003');
do $$ begin
  begin perform core.set_vehicle_type_flags('ticari', true, true); raise exception 'ayar yöneticisi sınıfı açtı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000000006');
do $$ begin
  perform core.set_vehicle_type_flags('ticari', true, false);
  assert core.vehicle_type_allowed('ticari','auction') and not core.vehicle_type_allowed('ticari','free'), 'ticari yalnızca açık artırmada açılmalı';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action='vehicle_type.flags' and entity_id='ticari') = 1;
end $$;

-- 0002b: motosiklet, UTV, ATV de ticari gibi kapalı başlar
do $$ begin
  assert not core.vehicle_type_allowed('motorsiklet_utv_atv','auction') and not core.vehicle_type_allowed('motorsiklet_utv_atv','free'), 'motosiklet sınıfı kapalı başlamalı';
  assert core.vehicle_type_allowed('otomobil','auction') and core.vehicle_type_allowed('otomobil','free'), 'otomobil açık olmalı';
end $$;

-- Anonim ziyaretçi okur
select set_config('request.jwt.claims', '', true);
set local role anon;
do $$ begin
  assert (select count(*) from core.models) >= 600, 'ziyaretçi katalogu görebilmeli';
  assert core.city_service_enabled(34::smallint,'expertise'), 'ziyaretçi il anahtarını görebilmeli';
end $$;
reset role;

rollback;
\echo 'TÜM DENEMELER GEÇTİ (0002)'
