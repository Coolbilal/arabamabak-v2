-- =====================================================================
-- 0024 Yönetim paneli çekirdeği
--
-- Giriş: kullanıcı adı + şifre + 2 adımlı doğrulama (TOTP). Supabase Auth e-posta ister,
-- bu yüzden yönetici hesabının e-postası sabit kuraldan türetilir: <kullanıcı adı>@yonetim.arabamabak.invalid
-- (gerçek e-posta değildir, hiçbir yere posta gitmez). Panel bu kuralı kullanır.
--
-- İçerik: yönetici kimliği (admin_me), şifre değişti işareti, personel ve rol yönetimi,
-- panel özeti, ayarlar (genel düzenleyici), modül anahtarları, denetim ve iş günlüğü.
-- Tüm yetki denetimi veritabanındadır (core.has_permission, aal2 şart).
-- =====================================================================

-- ---------- Yardımcı: yönetici girişi için auth kullanıcısı aç ----------
-- Yalnızca bu dosyadaki yönetim işlevleri ve tohum dosyası çağırır; istemciye kapalı.
create or replace function core._create_login_user(p_email text, p_password text, p_full_name text) returns uuid
language plpgsql security definer set search_path = core, auth, extensions, pg_temp as $$
declare v_id uuid := gen_random_uuid();
begin
  if length(coalesce(p_password, '')) < 12 then
    raise exception 'Şifre en az 12 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', p_email,
          extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb,
          jsonb_build_object('full_name', p_full_name, 'is_staff', true), now(), now(), '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_id, v_id::text, 'email',
          jsonb_build_object('sub', v_id::text, 'email', p_email, 'email_verified', true, 'phone_verified', false),
          now(), now(), now());
  return v_id;
end $$;
revoke all on function core._create_login_user(text, text, text) from public, anon, authenticated;

create or replace function core._staff_email(p_username text) returns text
language sql immutable set search_path = pg_temp as $$
  select lower(p_username) || '@yonetim.arabamabak.invalid'
$$;
revoke all on function core._staff_email(text) from public, anon, authenticated;

-- ---------- Ben kimim ----------
-- aal1 (yalnızca şifre) oturumda da çalışır: panel buna bakarak "2FA kur / doğrula" ya da
-- "şifreni değiştir" ekranını seçer. Yetki listesi YALNIZCA aal2 oturumda dolu gelir.
create or replace function api.admin_me() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare s core.admin_staff; r core.admin_roles; v_aal text := coalesce(auth.jwt() ->> 'aal', 'aal1'); v_perms jsonb := '{}'::jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('is_staff', false); end if;
  select * into s from core.admin_staff where profile_id = auth.uid() and status = 'active';
  if not found then return jsonb_build_object('is_staff', false); end if;
  select * into r from core.admin_roles where id = s.role_id;
  if v_aal = 'aal2' and not r.is_super then
    select coalesce(jsonb_object_agg(rp.area::text, rp.level::text), '{}'::jsonb) into v_perms
      from core.admin_role_permissions rp where rp.role_id = s.role_id;
  end if;
  return jsonb_build_object(
    'is_staff', true, 'aal', v_aal, 'username', s.username, 'title', s.title,
    'full_name', (select full_name from core.profiles where id = s.profile_id),
    'role_name', r.name, 'is_super', r.is_super and v_aal = 'aal2',
    'must_change_password', s.must_change_password, 'permissions', v_perms);
end $$;
revoke execute on function api.admin_me() from public, anon;
grant execute on function api.admin_me() to authenticated;

-- Şifre değiştirildi: zorunlu değiştirme işaretini kaldırır (Auth tarafında şifreyi panel değiştirir)
create or replace function api.admin_password_changed() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.is_aal2() then
    raise exception 'İki adımlı doğrulama gerekli' using errcode = 'insufficient_privilege';
  end if;
  update core.admin_staff set must_change_password = false where profile_id = auth.uid() and status = 'active';
  if not found then raise exception 'Yönetici değilsin' using errcode = 'insufficient_privilege'; end if;
  perform core.write_audit('admin.password_changed', 'admin_staff', auth.uid()::text);
end $$;
revoke execute on function api.admin_password_changed() from public, anon;
grant execute on function api.admin_password_changed() to authenticated;

-- Giriş kaydı (aal2 oturum açılınca panel çağırır)
create or replace function api.admin_touch_login() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.is_aal2() then return; end if;
  update core.admin_staff set last_login_at = now() where profile_id = auth.uid() and status = 'active';
  perform core.write_audit('admin.login', 'admin_staff', auth.uid()::text);
end $$;
revoke execute on function api.admin_touch_login() from public, anon;
grant execute on function api.admin_touch_login() to authenticated;

-- 2FA kaldırma/ekleme denetim kaydı
create or replace function api.admin_log_event(p_action text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.is_aal2() then return; end if;
  if p_action not in ('mfa.enrolled', 'mfa.removed', 'password.changed_by_self') then
    raise exception 'Geçersiz olay' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('admin.' || p_action, 'admin_staff', auth.uid()::text);
end $$;
revoke execute on function api.admin_log_event(text) from public, anon;
grant execute on function api.admin_log_event(text) to authenticated;

-- ---------- Roller ----------
create or replace function api.admin_list_roles() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'name', r.name, 'description', r.description, 'is_super', r.is_super,
      'staff_count', (select count(*) from core.admin_staff s where s.role_id = r.id),
      'permissions', coalesce((select jsonb_object_agg(rp.area::text, rp.level::text) from core.admin_role_permissions rp where rp.role_id = r.id), '{}'::jsonb))
      order by r.is_super desc, r.name) from core.admin_roles r), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_roles() from public, anon;
grant execute on function api.admin_list_roles() to authenticated;

-- p_perms: {"auction":"edit","finance":"view"}  (alan boşsa yetki yok)
create or replace function api.admin_save_role(p_id uuid, p_name text, p_description text, p_perms jsonb) returns uuid
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id uuid := p_id; r core.admin_roles; k text; v text;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 then
    raise exception 'Rol adı 2 ile 60 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(coalesce(p_perms, '{}'::jsonb)) <> 'object' then
    raise exception 'Yetki listesi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    insert into core.admin_roles (name, description, is_super) values (trim(p_name), nullif(trim(coalesce(p_description, '')), ''), false)
      returning id into v_id;
  else
    select * into r from core.admin_roles where id = v_id for update;
    if not found then raise exception 'Rol bulunamadı' using errcode = 'no_data_found'; end if;
    if r.is_super then raise exception 'Süper yönetici rolü değiştirilemez' using errcode = 'insufficient_privilege'; end if;
    update core.admin_roles set name = trim(p_name), description = nullif(trim(coalesce(p_description, '')), '') where id = v_id;
  end if;
  delete from core.admin_role_permissions where role_id = v_id;
  for k, v in select * from jsonb_each_text(coalesce(p_perms, '{}'::jsonb)) loop
    if v is null or v = '' or v = 'none' then continue; end if;
    if k not in (select unnest(enum_range(null::core.permission_area))::text) then
      raise exception 'Geçersiz alan: %', k using errcode = 'invalid_parameter_value';
    end if;
    if v not in ('view', 'edit', 'approve') then
      raise exception 'Geçersiz seviye: %', v using errcode = 'invalid_parameter_value';
    end if;
    insert into core.admin_role_permissions (role_id, area, level) values (v_id, k::core.permission_area, v::core.permission_level);
  end loop;
  perform core.write_audit('role.save', 'admin_roles', v_id::text, null, jsonb_build_object('name', trim(p_name), 'permissions', p_perms));
  return v_id;
exception when unique_violation then
  raise exception 'Bu adla başka bir rol var' using errcode = 'invalid_parameter_value';
end $$;
revoke execute on function api.admin_save_role(uuid, text, text, jsonb) from public, anon;
grant execute on function api.admin_save_role(uuid, text, text, jsonb) to authenticated;

create or replace function api.admin_delete_role(p_id uuid) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare r core.admin_roles;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into r from core.admin_roles where id = p_id;
  if not found then raise exception 'Rol bulunamadı' using errcode = 'no_data_found'; end if;
  if r.is_super then raise exception 'Süper yönetici rolü silinemez' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from core.admin_staff where role_id = p_id) then
    raise exception 'Bu role atanmış personel var, önce onları başka role taşı' using errcode = 'invalid_parameter_value';
  end if;
  delete from core.admin_roles where id = p_id;
  perform core.write_audit('role.delete', 'admin_roles', p_id::text, jsonb_build_object('name', r.name), null);
end $$;
revoke execute on function api.admin_delete_role(uuid) from public, anon;
grant execute on function api.admin_delete_role(uuid) to authenticated;

-- ---------- Personel ----------
create or replace function api.admin_list_staff() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'profile_id', s.profile_id, 'username', s.username, 'title', s.title, 'full_name', p.full_name,
      'role_id', s.role_id, 'role_name', r.name, 'is_super', r.is_super, 'status', s.status,
      'must_change_password', s.must_change_password, 'last_login_at', s.last_login_at, 'created_at', s.created_at)
      order by r.is_super desc, s.username)
    from core.admin_staff s join core.profiles p on p.id = s.profile_id join core.admin_roles r on r.id = s.role_id), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_staff() from public, anon;
grant execute on function api.admin_list_staff() to authenticated;

create or replace function api.admin_create_staff(p_username text, p_full_name text, p_title text, p_role uuid, p_temp_password text)
returns uuid
language plpgsql security definer set search_path = core, auth, pg_temp as $$
declare v_user text := lower(trim(coalesce(p_username, ''))); v_id uuid;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  if v_user !~ '^[a-z0-9._-]{3,32}$' then
    raise exception 'Kullanıcı adı 3-32 karakter; küçük harf, rakam, nokta, tire, alt çizgi' using errcode = 'invalid_parameter_value';
  end if;
  if length(trim(coalesce(p_full_name, ''))) < 3 then
    raise exception 'Ad soyad yaz' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from core.admin_roles where id = p_role) then
    raise exception 'Rol bulunamadı' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from core.admin_staff where username = v_user) then
    raise exception 'Bu kullanıcı adı kullanılıyor' using errcode = 'invalid_parameter_value';
  end if;
  v_id := core._create_login_user(core._staff_email(v_user), p_temp_password, trim(p_full_name));
  -- profil, yeni kullanıcı tetikleyicisiyle açılır; ad ve e-posta düzeltilir
  insert into core.profiles (id, full_name) values (v_id, trim(p_full_name)) on conflict (id) do nothing;
  update core.profiles set full_name = trim(p_full_name), email = null where id = v_id;
  insert into core.admin_staff (profile_id, username, title, role_id, must_change_password, created_by)
    values (v_id, v_user, nullif(trim(coalesce(p_title, '')), ''), p_role, true, auth.uid());
  perform core.write_audit('staff.create', 'admin_staff', v_id::text, null, jsonb_build_object('username', v_user, 'role_id', p_role));
  return v_id;
end $$;
revoke execute on function api.admin_create_staff(text, text, text, uuid, text) from public, anon;
grant execute on function api.admin_create_staff(text, text, text, uuid, text) to authenticated;

-- Son süper yönetici silinmesin / pasife alınmasın
create or replace function core._active_super_count(p_exclude uuid) returns int
language sql stable security definer set search_path = core, pg_temp as $$
  select count(*)::int from core.admin_staff s join core.admin_roles r on r.id = s.role_id
   where r.is_super and s.status = 'active' and s.profile_id <> coalesce(p_exclude, '00000000-0000-0000-0000-000000000000')
$$;
revoke all on function core._active_super_count(uuid) from public, anon, authenticated;

create or replace function api.admin_update_staff(p_profile uuid, p_title text, p_role uuid, p_status text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare s core.admin_staff; r_old core.admin_roles; r_new core.admin_roles;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into s from core.admin_staff where profile_id = p_profile for update;
  if not found then raise exception 'Personel bulunamadı' using errcode = 'no_data_found'; end if;
  if p_status not in ('active', 'suspended') then
    raise exception 'Durum geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select * into r_old from core.admin_roles where id = s.role_id;
  select * into r_new from core.admin_roles where id = p_role;
  if not found then raise exception 'Rol bulunamadı' using errcode = 'no_data_found'; end if;
  if p_profile = auth.uid() and (p_status <> 'active' or p_role <> s.role_id) then
    raise exception 'Kendi rolünü ya da durumunu değiştiremezsin' using errcode = 'insufficient_privilege';
  end if;
  if r_old.is_super and (p_status <> 'active' or not r_new.is_super) and core._active_super_count(p_profile) = 0 then
    raise exception 'Son süper yöneticiyi pasife alamaz ya da rolünü değiştiremezsin' using errcode = 'insufficient_privilege';
  end if;
  update core.admin_staff set title = nullif(trim(coalesce(p_title, '')), ''), role_id = p_role, status = p_status::core.staff_status
   where profile_id = p_profile;
  perform core.write_audit('staff.update', 'admin_staff', p_profile::text,
    jsonb_build_object('role_id', s.role_id, 'status', s.status), jsonb_build_object('role_id', p_role, 'status', p_status));
end $$;
revoke execute on function api.admin_update_staff(uuid, text, uuid, text) from public, anon;
grant execute on function api.admin_update_staff(uuid, text, uuid, text) to authenticated;

-- Süper yönetici başka personelin şifresini geçici bir şifreyle sıfırlar; ilk girişte değiştirmek zorunda kalır.
create or replace function api.admin_reset_staff_password(p_profile uuid, p_temp_password text) returns void
language plpgsql security definer set search_path = core, auth, extensions, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_profile = auth.uid() then
    raise exception 'Kendi şifreni Hesabım sayfasından değiştir' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from core.admin_staff where profile_id = p_profile) then
    raise exception 'Personel bulunamadı' using errcode = 'no_data_found';
  end if;
  if length(coalesce(p_temp_password, '')) < 12 then
    raise exception 'Şifre en az 12 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_temp_password, extensions.gen_salt('bf')), updated_at = now()
   where id = p_profile;
  update core.admin_staff set must_change_password = true where profile_id = p_profile;
  -- açık oturumlar kapatılır
  delete from auth.refresh_tokens where user_id = p_profile::text;
  perform core.write_audit('staff.reset_password', 'admin_staff', p_profile::text);
end $$;
revoke execute on function api.admin_reset_staff_password(uuid, text) from public, anon;
grant execute on function api.admin_reset_staff_password(uuid, text) to authenticated;

-- Süper yönetici başka personelin 2FA cihazını sıfırlar (telefon kaybı). Kişi bir sonraki girişte yeniden kurar.
create or replace function api.admin_reset_staff_mfa(p_profile uuid) returns void
language plpgsql security definer set search_path = core, auth, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_profile = auth.uid() then
    raise exception 'Kendi 2FA cihazını Hesabım sayfasından yönet' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from core.admin_staff where profile_id = p_profile) then
    raise exception 'Personel bulunamadı' using errcode = 'no_data_found';
  end if;
  delete from auth.mfa_factors where user_id = p_profile;
  delete from auth.refresh_tokens where user_id = p_profile::text;
  perform core.write_audit('staff.reset_mfa', 'admin_staff', p_profile::text);
end $$;
revoke execute on function api.admin_reset_staff_mfa(uuid) from public, anon;
grant execute on function api.admin_reset_staff_mfa(uuid) to authenticated;

-- ---------- Panel özeti ----------
create or replace function api.admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path = core, auction, expertise, finance, pg_temp as $$
declare j jsonb := '{}'::jsonb;
begin
  if not core.is_aal2() or core.current_staff_role() is null then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if core.has_permission('auction', 'view') then
    j := j || jsonb_build_object(
      'listings_pending', (select count(*) from auction.listings where status = 'pending_approval'),
      'listings_live', (select count(*) from auction.listings where status = 'live'),
      'auctions_live', (select count(*) from auction.auctions where status = 'live'),
      'auctions_scheduled', (select count(*) from auction.auctions where status = 'scheduled'),
      'auctions_awaiting_owner', (select count(*) from auction.auctions where status = 'awaiting_owner'));
  end if;
  if core.has_permission('expertise', 'view') then
    j := j || jsonb_build_object(
      'expertise_pending', (select count(*) from expertise.requests where status = 'pending_approval'),
      'expertise_active', (select count(*) from expertise.requests where status not in ('pending_approval', 'completed', 'cancelled')),
      'complaints_open', (select count(*) from expertise.complaints where status = 'open'));
  end if;
  if core.has_permission('dealer', 'view') then
    j := j || jsonb_build_object(
      'valet_applications', (select count(*) from expertise.valet_applications where status = 'pending'),
      'dealer_applications', (select count(*) from expertise.dealer_applications where status = 'pending'));
  end if;
  if core.has_permission('users', 'view') then
    j := j || jsonb_build_object(
      'users_total', (select count(*) from core.profiles p where not exists (select 1 from core.admin_staff s where s.profile_id = p.id)),
      'corporate_pending', (select count(*) from core.corporate_profiles where status = 'pending'));
  end if;
  if core.has_permission('general', 'view') then
    j := j || jsonb_build_object(
      'job_failures_24h', (select count(*) from core.job_log where not ok and at > now() - interval '24 hours'));
  end if;
  return j;
end $$;
revoke execute on function api.admin_dashboard() from public, anon;
grant execute on function api.admin_dashboard() to authenticated;

-- ---------- Ayarlar (genel düzenleyici) ----------
-- Yetki: ayarın kendi alanında en az 'view' görür, 'edit' değiştirir. Tema ayarları kendi ekranından
-- (okunabilirlik denetimi için) değişir.
create or replace function api.admin_list_settings() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_aal2() or core.current_staff_role() is null then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'key', s.key, 'value', s.value, 'value_type', s.value_type, 'area', s.area, 'is_public', s.is_public,
      'description', s.description, 'updated_at', s.updated_at,
      'editable', core.has_permission(s.area, 'edit') and s.key not like 'theme.%') order by s.key)
    from core.settings s where core.has_permission(s.area, 'view')), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_settings() from public, anon;
grant execute on function api.admin_list_settings() to authenticated;

create or replace function api.admin_set_setting(p_key text, p_value jsonb) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if p_key like 'theme.%' then
    raise exception 'Görünüm ayarları Görünüm ekranından değişir' using errcode = 'invalid_parameter_value';
  end if;
  perform core.set_setting(p_key, p_value);
end $$;
revoke execute on function api.admin_set_setting(text, jsonb) from public, anon;
grant execute on function api.admin_set_setting(text, jsonb) to authenticated;

create or replace function api.admin_setting_history(p_key text, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_area core.permission_area;
begin
  select area into v_area from core.settings where key = p_key;
  if not found then raise exception 'Ayar bulunamadı' using errcode = 'no_data_found'; end if;
  if not core.has_permission(v_area, 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('old', h.old_value, 'new', h.new_value, 'at', h.changed_at,
           'by', (select coalesce(p.full_name, 'Sistem') from core.profiles p where p.id = h.changed_by)) order by h.id desc)
    from (select * from core.settings_history where key = p_key order by id desc limit least(greatest(coalesce(p_limit, 20), 1), 100)) h), '[]'::jsonb);
end $$;
revoke execute on function api.admin_setting_history(text, int) from public, anon;
grant execute on function api.admin_setting_history(text, int) to authenticated;

-- ---------- Modül anahtarları ----------
create or replace function api.admin_list_modules() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('settings', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('module', module, 'enabled', enabled, 'description', description, 'updated_at', updated_at)
    order by module) from core.module_flags), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_modules() from public, anon;
grant execute on function api.admin_list_modules() to authenticated;

create or replace function api.admin_set_module(p_module text, p_enabled boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  perform core.set_module_flag(p_module, p_enabled);
end $$;
revoke execute on function api.admin_set_module(text, boolean) from public, anon;
grant execute on function api.admin_set_module(text, boolean) to authenticated;

-- ---------- Denetim kaydı ve iş günlüğü ----------
create or replace function api.admin_audit_list(p_limit int default 50, p_before bigint default null, p_action text default null, p_actor uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'action', a.action, 'entity', a.entity,
           'entity_id', a.entity_id, 'old', a.old_value, 'new', a.new_value,
           'actor', coalesce((select p.full_name from core.profiles p where p.id = a.actor_id), 'Sistem')) order by a.id desc)
    from (select * from core.audit_log
           where (p_before is null or id < p_before)
             and (p_action is null or action like p_action || '%')
             and (p_actor is null or actor_id = p_actor)
           order by id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) a), '[]'::jsonb);
end $$;
revoke execute on function api.admin_audit_list(int, bigint, text, uuid) from public, anon;
grant execute on function api.admin_audit_list(int, bigint, text, uuid) to authenticated;

create or replace function api.admin_job_log(p_limit int default 50, p_only_failed boolean default false) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'job', j.job, 'at', j.at, 'ok', j.ok, 'detail', j.detail) order by j.id desc)
    from (select * from core.job_log where (not coalesce(p_only_failed, false) or not ok)
           order by id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) j), '[]'::jsonb);
end $$;
revoke execute on function api.admin_job_log(int, boolean) from public, anon;
grant execute on function api.admin_job_log(int, boolean) to authenticated;
