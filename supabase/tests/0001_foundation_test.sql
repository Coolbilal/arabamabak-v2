-- 0001 için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

-- Kullanıcılar: biri normal üye, biri süper admin, biri kısıtlı yönetici
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001','uye@test'),
  ('00000000-0000-0000-0000-000000000002','super@test'),
  ('00000000-0000-0000-0000-000000000003','icerik@test'),
  ('00000000-0000-0000-0000-000000000004','baska@test');

do $$ begin
  assert (select count(*) from core.profiles) = 4, 'profiller otomatik oluşmalı';
end $$;

insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-000000000001','Süper admin', true),
  ('10000000-0000-0000-0000-000000000002','İçerik yöneticisi', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-000000000002','content','edit'),
  ('10000000-0000-0000-0000-000000000002','auction','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-000000000002','super','10000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000003','icerik','10000000-0000-0000-0000-000000000002');

insert into core.settings (key, value, value_type, area, is_public) values
  ('auction.min_bid_step', '100', 'number', 'settings', false),
  ('site.name', '"arabamabak"', 'text', 'settings', true);

-- Rol ve istemci taklidi
create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Normal üye yalnızca kendi profilini görür
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
do $$ begin
  assert (select count(*) from core.profiles) = 1, 'üye yalnızca kendi profilini görmeli';
  assert not core.has_permission('users','view'), 'üyenin yönetici yetkisi olmamalı';
end $$;
-- Üye hiçbir tabloya doğrudan yazamaz
do $$ begin
  begin update core.profiles set full_name='hack' where id = auth.uid();
    raise exception 'güncelleme izinsiz geçti';
  exception when insufficient_privilege then null; end;
  begin insert into core.audit_log(action) values ('x'); raise exception 'denetime yazdı';
  exception when insufficient_privilege then null; end;
end $$;
-- Üye ayar değiştiremez
do $$ begin
  begin perform core.set_setting('auction.min_bid_step','500'); raise exception 'ayar değişti';
  exception when insufficient_privilege then null; end;
end $$;
-- Üye gizli ayarı göremez, açık olanı görür
do $$ begin
  assert (select count(*) from core.settings) = 1, 'üye yalnızca herkese açık ayarı görmeli';
end $$;
reset role;

-- 2) İçerik yöneticisi: kendi alanında yetkili, ayar ve para alanında değil
select pg_temp.as_user('00000000-0000-0000-0000-000000000003');
do $$ begin
  assert core.has_permission('content','edit'), 'içerik düzenleyebilmeli';
  assert core.has_permission('auction','view'), 'açık artırmayı görebilmeli';
  assert not core.has_permission('auction','edit'), 'açık artırmayı düzenleyememeli';
  assert not core.has_permission('finance','view'), 'finansı görememeli';
  begin perform core.set_setting('auction.min_bid_step','500'); raise exception 'ayar değişti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) İki adımlı doğrulama olmadan yönetici sayılmaz
select pg_temp.as_user('00000000-0000-0000-0000-000000000002','aal1');
do $$ begin
  assert not core.is_super_admin(), 'aal1 oturum süper admin olmamalı';
  assert (select count(*) from core.audit_log) = 0, 'denetim kaydı görünmemeli';
end $$;
reset role;

-- 4) Süper admin ayar değiştirir; geçmiş ve denetim yazılır
select pg_temp.as_user('00000000-0000-0000-0000-000000000002','aal2');
do $$ begin
  assert core.is_super_admin(), 'süper admin olmalı';
  perform core.set_setting('auction.min_bid_step','250');
  assert (select value from core.settings where key='auction.min_bid_step') = '250'::jsonb, 'ayar güncellenmeli';
  assert (select count(*) from core.settings_history) = 1, 'geçmiş yazılmalı';
  assert (select count(*) from core.audit_log where action='setting.update') = 1, 'denetim yazılmalı';
  begin perform core.set_setting('auction.min_bid_step','"abc"'); raise exception 'yanlış tür kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform core.set_module_flag('auction', true);
  assert core.module_enabled('auction'), 'modül açılmalı';
  assert (select count(*) from core.profiles) = 4, 'süper admin tüm üyeleri görmeli';
end $$;
-- Denetim kaydı değiştirilemez
do $$ begin
  begin delete from core.audit_log; raise exception 'denetim silindi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 5) Anonim ziyaretçi (oturum bilgisi yok)
select set_config('request.jwt.claims', '', true);
set local role anon;
do $$ begin
  assert (select count(*) from core.settings) = 1, 'anonim yalnızca açık ayarı görmeli';
  assert not core.module_enabled('expertise'), 'ekspertiz kapalı olmalı';
  begin perform count(*) from core.profiles; raise exception 'anonim profile erişti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

rollback;
\echo 'TÜM DENEMELER GEÇTİ'
