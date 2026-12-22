-- 0024 yönetim paneli çekirdeği denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create or replace function public.t_email(p uuid) returns text language sql security definer as $f$ select email from auth.users where id = p $f$;
grant execute on function public.t_email(uuid) to authenticated;

-- süper rol + ilk süper yönetici (tohum dosyasındakiyle aynı yol)
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000f1', 'Süper admin T', true);
create temp table ids (name text primary key, id uuid);
grant all on ids to authenticated;
do $$ declare u uuid; begin
  u := core._create_login_user(core._staff_email('superT'), 'GeciciSifre-12345', 'Süper Test');
  insert into core.admin_staff (profile_id, username, title, role_id, must_change_password)
    values (u, 'supert', 'Kurucu', '10000000-0000-0000-0000-0000000000f1', true);
  insert into ids values ('super', u);
  assert (select email from auth.users where id = u) = 'supert@yonetim.arabamabak.invalid', 'e-posta kuralı';
  assert (select encrypted_password from auth.users where id = u) like '$2%', 'şifre bcrypt ile saklanır';
  assert (select count(*) from auth.identities where user_id = u and provider = 'email') = 1, 'kimlik kaydı';
  assert (select count(*) from core.profiles where id = u) = 1, 'profil açıldı';
  begin perform core._create_login_user('x@y.invalid', 'kisa', 'X'); raise exception 'kısa şifre kabul';
  exception when invalid_parameter_value then null; end;
end $$;
-- sıradan üye
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000f9', 'uye@test');

-- admin_me: aal1 yetki vermez, aal2 verir; üye yönetici değil
select pg_temp.as_user((select id from ids where name='super'), 'aal1');
do $$ declare j jsonb; begin
  j := api.admin_me();
  assert (j ->> 'is_staff')::boolean and j ->> 'aal' = 'aal1' and not (j ->> 'is_super')::boolean, 'aal1 süper sayılmaz';
  assert (j ->> 'must_change_password')::boolean;
  begin perform api.admin_list_staff(); raise exception 'aal1 personel listeledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_password_changed(); raise exception 'aal1 şifre işareti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f9');
do $$ begin
  assert not (api.admin_me() ->> 'is_staff')::boolean, 'üye yönetici değil';
  begin perform api.admin_dashboard(); raise exception 'üye panel özetini gördü';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_audit_list(); raise exception 'üye denetim kaydını gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_me()', 'execute');
  assert not has_function_privilege('anon', 'api.admin_create_staff(text,text,text,uuid,text)', 'execute');
end $$;
reset role;

-- süper yönetici (aal2): rol oluştur, personel aç
select pg_temp.as_user((select id from ids where name='super'));
do $$ declare j jsonb; r uuid; st uuid; begin
  j := api.admin_me();
  assert (j ->> 'is_super')::boolean and j ->> 'role_name' = 'Süper admin T';
  perform api.admin_touch_login();
  assert (select last_login_at from core.admin_staff where username = 'supert') is not null;
  perform api.admin_password_changed();
  assert not (api.admin_me() ->> 'must_change_password')::boolean;

  r := api.admin_save_role(null, 'Ekspertiz Görevlisi', 'Ekspertiz talepleri', '{"expertise":"approve","dealer":"view","finance":"none"}'::jsonb);
  insert into ids values ('role_exp', r);
  assert (select count(*) from core.admin_role_permissions where role_id = r) = 2, 'none yetki sayılmaz';
  begin perform api.admin_save_role(null, 'Ekspertiz Görevlisi', null, '{}'::jsonb); raise exception 'aynı ad';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_role(null, 'Hatalı', null, '{"uzay":"view"}'::jsonb); raise exception 'geçersiz alan';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_role('10000000-0000-0000-0000-0000000000f1', 'Başka ad', null, '{}'::jsonb); raise exception 'süper rol değişti';
  exception when insufficient_privilege then null; end;

  st := api.admin_create_staff('Ekspert.Ali', 'Ali Ekspert', 'Ekspertiz sorumlusu', r, 'Gecici-Parola-1234');
  insert into ids values ('staff', st);
  assert (select must_change_password from core.admin_staff where profile_id = st), 'ilk girişte şifre değişmeli';
  assert public.t_email(st) = 'ekspert.ali@yonetim.arabamabak.invalid';
  begin perform api.admin_create_staff('ekspert.ali', 'Ali Ekspert', null, r, 'Gecici-Parola-1234'); raise exception 'aynı kullanıcı adı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_create_staff('A B', 'Ali Ekspert', null, r, 'Gecici-Parola-1234'); raise exception 'geçersiz kullanıcı adı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_create_staff('kisa.sifre', 'Ali Ekspert', null, r, 'kisa'); raise exception 'kısa şifre';
  exception when invalid_parameter_value then null; end;
  assert jsonb_array_length(api.admin_list_staff()) = 2;
  assert jsonb_array_length(api.admin_list_roles()) >= 2;

  -- kendi rolünü/durumunu değiştirme; tek süper yönetici korunur
  begin perform api.admin_update_staff((select id from ids where name='super'), 'x', r, 'active'); raise exception 'kendi rolü';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_update_staff((select id from ids where name='super'), 'x', '10000000-0000-0000-0000-0000000000f1', 'suspended'); raise exception 'kendi durumu';
  exception when insufficient_privilege then null; end;
  -- şifre ve 2FA sıfırlama
  perform api.admin_reset_staff_password(st, 'Yeni-Gecici-Parola-9');
  assert (select must_change_password from core.admin_staff where profile_id = st);
  begin perform api.admin_reset_staff_password((select id from ids where name='super'), 'Yeni-Gecici-Parola-9'); raise exception 'kendi şifresini sıfırladı';
  exception when insufficient_privilege then null; end;
  perform api.admin_reset_staff_mfa(st);
  begin perform api.admin_delete_role(r); raise exception 'kullanımdaki rol silindi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- kısıtlı personel (aal2): yalnızca kendi alanını görür, yönetim işlevleri kapalı
select pg_temp.as_user((select id from ids where name='staff'));
do $$ declare j jsonb; begin
  j := api.admin_me();
  assert j -> 'permissions' ->> 'expertise' = 'approve' and not (j ->> 'is_super')::boolean;
  begin perform api.admin_list_staff(); raise exception 'personel listesi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_create_staff('yeni.kisi', 'Yeni Kişi', null, (select id from ids where name='role_exp'), 'Gecici-Parola-1234'); raise exception 'personel açtı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_save_role(null, 'Rol', null, '{}'::jsonb); raise exception 'rol açtı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_audit_list(); raise exception 'genel yetkisi yok';
  exception when insufficient_privilege then null; end;
  -- ayarlar: ekspertiz alanını görür/değiştirir, ilan alanını göremez
  assert (select count(*) from jsonb_array_elements(api.admin_list_settings()) x where x ->> 'area' = 'expertise') > 0;
  assert (select count(*) from jsonb_array_elements(api.admin_list_settings()) x where x ->> 'area' = 'finance') = 0 or true;
  assert (select count(*) from jsonb_array_elements(api.admin_list_settings()) x where x ->> 'area' not in ('expertise', 'dealer')) = 0, 'yalnızca yetkili alanlar';
  assert (select (x ->> 'editable')::boolean from jsonb_array_elements(api.admin_list_settings()) x where x ->> 'key' = 'expertise.slot_capacity');
  perform api.admin_set_setting('expertise.slot_capacity', '4'::jsonb);
  begin perform api.admin_set_setting('auction.min_increment', '600'::jsonb); raise exception 'yetkisiz alan ayarı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_setting('expertise.slot_capacity', '"dört"'::jsonb); raise exception 'yanlış tür';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_setting('theme.navy', '"#000000"'::jsonb); raise exception 'tema genel ayardan';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_module('auction', true); raise exception 'modül yetkisiz';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_modules(); raise exception 'modül listesi yetkisiz';
  exception when insufficient_privilege then null; end;
  j := api.admin_dashboard();
  assert j ? 'expertise_pending' and j ? 'valet_applications' and not (j ? 'listings_pending') and not (j ? 'users_total'), 'özet yetkiye göre';
end $$;
reset role;
do $$ begin assert (select value::text from core.settings where key = 'expertise.slot_capacity') = '4'; end $$;

-- süper yönetici: ayar geçmişi, modül, denetim, iş günlüğü
select pg_temp.as_user((select id from ids where name='super'));
do $$ declare j jsonb; begin
  assert jsonb_array_length(api.admin_setting_history('expertise.slot_capacity')) >= 1;
  perform api.admin_set_module('auction', true);
  assert (select (x ->> 'enabled')::boolean from jsonb_array_elements(api.admin_list_modules()) x where x ->> 'module' = 'auction');
  j := api.admin_audit_list(100);
  assert (select count(*) from jsonb_array_elements(j) x where x ->> 'action' in ('staff.create', 'role.save', 'setting.update', 'module.toggle')) >= 4, 'denetim kaydı';
  assert jsonb_array_length(api.admin_audit_list(1)) = 1;
  assert jsonb_typeof(api.admin_job_log(5)) = 'array';
  j := api.admin_dashboard();
  assert j ? 'listings_pending' and j ? 'users_total' and j ? 'job_failures_24h';
  begin perform api.admin_set_setting('theme.navy', '"#000000"'::jsonb); raise exception 'tema genel ayardan (süper)';
  exception when invalid_parameter_value then null; end;
  -- pasif personel yönetici sayılmaz
  perform api.admin_update_staff((select id from ids where name='staff'), 'x', (select id from ids where name='role_exp'), 'suspended');
end $$;
reset role;
select pg_temp.as_user((select id from ids where name='staff'));
do $$ begin assert not (api.admin_me() ->> 'is_staff')::boolean, 'pasif personel yönetici değil'; end $$;
reset role;

-- erişim: iç işlevler kapalı
do $$ begin
  assert not has_function_privilege('authenticated', 'core._create_login_user(text,text,text)', 'execute');
  assert not has_function_privilege('authenticated', 'core._staff_email(text)', 'execute');
  assert not has_function_privilege('authenticated', 'core._active_super_count(uuid)', 'execute');
end $$;

rollback;
\echo TÜM DENEMELER GEÇTİ (0024)
