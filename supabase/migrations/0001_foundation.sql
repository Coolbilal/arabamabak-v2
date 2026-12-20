-- =====================================================================
-- 0001 TEMEL YAPI
-- Şemalar, yardımcı işlevler, üyeler, roller ve yetkiler, denetim kaydı,
-- ayarlar ve modül anahtarları.
-- Tasarım belgesi: "Veritabanı tasarımı (onay için)", bölüm 1-3 ve 8.
-- =====================================================================

-- ---------- Uzantılar ve şemalar ----------
create extension if not exists pgcrypto with schema extensions;

create schema if not exists core;       -- üyeler, roller, ayarlar, denetim
create schema if not exists finance;    -- cüzdan ve defter (0002)
create schema if not exists auction;    -- ilan ve açık artırma (sonraki)
create schema if not exists expertise;  -- ekspertiz, vale, bayi (sonraki)
create schema if not exists eids;       -- Bakanlık entegrasyonu (sonraki)
create schema if not exists api;        -- istemcinin çağırdığı tek yüz

-- Fonksiyonlar varsayılan olarak herkese açık gelir; kapatıp tek tek açıyoruz.
alter default privileges in schema core, finance, auction, expertise, eids, api
  revoke execute on functions from public;

grant usage on schema core, api to anon, authenticated;

-- ---------- Tipler ----------
create type core.account_type      as enum ('individual', 'corporate');
create type core.profile_status    as enum ('active', 'suspended', 'closed');
create type core.consent_type      as enum ('terms', 'kvkk', 'module_fee', 'marketing');
create type core.permission_area   as enum
  ('auction', 'expertise', 'dealer', 'finance', 'content', 'users', 'settings', 'general');
create type core.permission_level  as enum ('view', 'edit', 'approve');
create type core.staff_status      as enum ('active', 'suspended');
create type core.phone_method      as enum ('link', 'code');

-- ---------- Silinemez kayıtlar için koruma ----------
create or replace function core.prevent_mutation() returns trigger
language plpgsql as $$
begin
  raise exception '% tablosundaki kayıtlar değiştirilemez ve silinemez', tg_table_name
    using errcode = 'insufficient_privilege';
end $$;

create or replace function core.touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------- Üyeler ----------
create table core.profiles (
  id                  uuid primary key references auth.users(id) on delete cascade,
  account_type        core.account_type   not null default 'individual',
  status              core.profile_status not null default 'active',
  full_name           text,
  email               text,
  phone               text,
  phone_verified_at   timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create unique index profiles_phone_unique on core.profiles (phone) where phone is not null and phone_verified_at is not null;
create trigger profiles_touch before update on core.profiles
  for each row execute function core.touch_updated_at();

-- Yeni giriş kaydı açılınca profil oluşur. Hesap türü ve yetki istemciden alınmaz.
create or replace function core.handle_new_user() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  insert into core.profiles (id, email) values (new.id, new.email)
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function core.handle_new_user();

-- Onay kayıtları (sözleşme, KVKK, modül ücreti, ticari ileti)
create table core.consents (
  id           bigint generated always as identity primary key,
  user_id      uuid not null references core.profiles(id) on delete cascade,
  type         core.consent_type not null,
  version      text not null,
  accepted     boolean not null default true,
  accepted_at  timestamptz not null default now(),
  ip           inet,
  user_agent   text
);
create index consents_user_idx on core.consents (user_id, type, accepted_at desc);
create trigger consents_no_change before update or delete on core.consents
  for each row execute function core.prevent_mutation();

-- Telefon doğrulaması (bağlantı ya da kod). İstemci doğrudan okuyamaz.
create table core.phone_verifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references core.profiles(id) on delete cascade,
  phone       text not null,
  method      core.phone_method not null,
  secret_hash text not null,
  attempts    int not null default 0,
  expires_at  timestamptz not null,
  verified_at timestamptz,
  created_at  timestamptz not null default now()
);
create index phone_verifications_user_idx on core.phone_verifications (user_id, created_at desc);

-- ---------- Yönetim: roller ve yetkiler ----------
create table core.admin_roles (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique,
  is_super    boolean not null default false,
  description text,
  created_at  timestamptz not null default now()
);

create table core.admin_role_permissions (
  role_id uuid not null references core.admin_roles(id) on delete cascade,
  area    core.permission_area  not null,
  level   core.permission_level not null,
  primary key (role_id, area)
);

create table core.admin_staff (
  profile_id  uuid primary key references core.profiles(id) on delete cascade,
  username    text not null unique check (username ~ '^[a-z0-9._-]{3,32}$'),
  title       text,
  role_id     uuid not null references core.admin_roles(id),
  status      core.staff_status not null default 'active',
  must_change_password boolean not null default true,
  last_login_at timestamptz,
  created_by  uuid references core.profiles(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create trigger admin_staff_touch before update on core.admin_staff
  for each row execute function core.touch_updated_at();

-- ---------- Yetki kontrol işlevleri ----------
-- İki adımlı doğrulama (aal2) yapılmamış oturum yönetici sayılmaz.
create or replace function core.is_aal2() returns boolean
language sql stable as $$
  select coalesce(auth.jwt() ->> 'aal', '') = 'aal2'
$$;

create or replace function core.current_staff_role() returns uuid
language sql stable security definer set search_path = core, pg_temp as $$
  select s.role_id
  from core.admin_staff s
  where s.profile_id = auth.uid() and s.status = 'active' and core.is_aal2()
$$;

create or replace function core.is_super_admin() returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select exists (
    select 1 from core.admin_roles r
    where r.id = core.current_staff_role() and r.is_super
  )
$$;

-- "Bu kişi şu alanda en az şu seviyede yetkili mi?"  (view < edit < approve)
create or replace function core.has_permission(p_area core.permission_area, p_level core.permission_level)
returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.is_super_admin() or exists (
    select 1 from core.admin_role_permissions rp
    where rp.role_id = core.current_staff_role()
      and rp.area = p_area
      and rp.level >= p_level
  )
$$;

-- ---------- Denetim kayıtları ----------
create table core.audit_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  actor_id    uuid,
  action      text not null,
  entity      text,
  entity_id   text,
  old_value   jsonb,
  new_value   jsonb,
  ip          inet
);
create index audit_log_actor_idx  on core.audit_log (actor_id, at desc);
create index audit_log_entity_idx on core.audit_log (entity, entity_id, at desc);
create trigger audit_log_no_change before update or delete on core.audit_log
  for each row execute function core.prevent_mutation();

create table core.sensitive_access_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  actor_id    uuid not null,
  subject_id  uuid,
  field       text not null,
  reason      text
);
create index sensitive_access_actor_idx on core.sensitive_access_log (actor_id, at desc);
create trigger sensitive_access_no_change before update or delete on core.sensitive_access_log
  for each row execute function core.prevent_mutation();

create or replace function core.write_audit(
  p_action text, p_entity text default null, p_entity_id text default null,
  p_old jsonb default null, p_new jsonb default null
) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  insert into core.audit_log (actor_id, action, entity, entity_id, old_value, new_value)
  values (auth.uid(), p_action, p_entity, p_entity_id, p_old, p_new);
end $$;

-- ---------- Ayarlar ----------
create table core.settings (
  key         text primary key,
  value       jsonb not null,
  value_type  text not null check (value_type in ('number', 'text', 'boolean', 'json')),
  area        core.permission_area not null default 'settings',
  is_public   boolean not null default false,
  description text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references core.profiles(id)
);

create table core.settings_history (
  id         bigint generated always as identity primary key,
  key        text not null,
  old_value  jsonb,
  new_value  jsonb not null,
  changed_by uuid,
  changed_at timestamptz not null default now()
);
create trigger settings_history_no_change before update or delete on core.settings_history
  for each row execute function core.prevent_mutation();

-- Ayar değiştirme: yalnızca yetkili yönetici; geçmişe ve denetime yazılır.
create or replace function core.set_setting(p_key text, p_value jsonb) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  v_row core.settings;
begin
  select * into v_row from core.settings where key = p_key for update;
  if not found then
    raise exception 'Ayar bulunamadı: %', p_key using errcode = 'no_data_found';
  end if;
  if not core.has_permission(v_row.area, 'edit') then
    raise exception 'Bu ayarı değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if (v_row.value_type = 'number'  and jsonb_typeof(p_value) <> 'number')
  or (v_row.value_type = 'text'    and jsonb_typeof(p_value) <> 'string')
  or (v_row.value_type = 'boolean' and jsonb_typeof(p_value) <> 'boolean') then
    raise exception 'Ayar değeri beklenen türde değil (%)', v_row.value_type using errcode = 'invalid_parameter_value';
  end if;

  update core.settings set value = p_value, updated_at = now(), updated_by = auth.uid() where key = p_key;
  insert into core.settings_history (key, old_value, new_value, changed_by)
    values (p_key, v_row.value, p_value, auth.uid());
  perform core.write_audit('setting.update', 'settings', p_key, v_row.value, p_value);
end $$;

-- Sunucu içi okuma (diğer işlevler kullanır)
create or replace function core.get_setting(p_key text) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select value from core.settings where key = p_key
$$;

-- ---------- Modül anahtarları ----------
create table core.module_flags (
  module      text primary key,
  enabled     boolean not null default false,
  description text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references core.profiles(id)
);

create or replace function core.module_enabled(p_module text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select enabled from core.module_flags where module = p_module), false)
$$;

create or replace function core.set_module_flag(p_module text, p_enabled boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_old boolean;
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Modül anahtarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select enabled into v_old from core.module_flags where module = p_module for update;
  if not found then
    raise exception 'Modül bulunamadı: %', p_module using errcode = 'no_data_found';
  end if;
  update core.module_flags set enabled = p_enabled, updated_at = now(), updated_by = auth.uid()
    where module = p_module;
  perform core.write_audit('module.toggle', 'module_flags', p_module, to_jsonb(v_old), to_jsonb(p_enabled));
end $$;

-- Başlangıçta tüm modüller kapalı
insert into core.module_flags (module, description) values
  ('auction',            'Açık artırma ve ilanlar'),
  ('expertise',          'Ekspertiz hizmeti'),
  ('valet_application',  'Vale başvurusu'),
  ('dealer_application', 'Bayi başvurusu'),
  ('corporate',          'Kurumsal üyelik');

-- ---------- Satır düzeyinde erişim (RLS) ----------
alter table core.profiles                enable row level security;
alter table core.consents                enable row level security;
alter table core.phone_verifications     enable row level security;
alter table core.admin_roles             enable row level security;
alter table core.admin_role_permissions  enable row level security;
alter table core.admin_staff             enable row level security;
alter table core.audit_log               enable row level security;
alter table core.sensitive_access_log    enable row level security;
alter table core.settings                enable row level security;
alter table core.settings_history        enable row level security;
alter table core.module_flags            enable row level security;

-- Üye kendi kaydını, yetkili yönetici hepsini görür. Yazma yalnızca işlevlerle.
create policy profiles_select on core.profiles for select to authenticated
  using (id = auth.uid() or core.has_permission('users', 'view'));

create policy consents_select on core.consents for select to authenticated
  using (user_id = auth.uid() or core.has_permission('users', 'view'));

-- phone_verifications: politika yok, yalnızca sunucu işlevleri erişir.

create policy admin_roles_select on core.admin_roles for select to authenticated
  using (core.is_super_admin() or id = core.current_staff_role());
create policy admin_role_permissions_select on core.admin_role_permissions for select to authenticated
  using (core.is_super_admin() or role_id = core.current_staff_role());
create policy admin_staff_select on core.admin_staff for select to authenticated
  using (profile_id = auth.uid() or core.is_super_admin());

create policy audit_log_select on core.audit_log for select to authenticated
  using (core.is_super_admin());
create policy sensitive_access_select on core.sensitive_access_log for select to authenticated
  using (core.is_super_admin());

-- Ayarlar: herkes yalnızca herkese açık olanları, yetkili yönetici alanındakileri görür.
create policy settings_select on core.settings for select to anon, authenticated
  using (is_public or core.has_permission(area, 'view'));
create policy settings_history_select on core.settings_history for select to authenticated
  using (core.has_permission('settings', 'view'));

create policy module_flags_select on core.module_flags for select to anon, authenticated
  using (true);

-- ---------- Yetkiler ----------
-- Okuma yetkisi tablo bazında verilir; satırları RLS süzer. Yazma yetkisi verilmez.
grant select on core.profiles, core.consents, core.admin_roles, core.admin_role_permissions,
                core.admin_staff, core.audit_log, core.sensitive_access_log,
                core.settings_history to authenticated;
grant select on core.settings, core.module_flags to anon, authenticated;

-- Politikalarda kullanılan işlevler
grant execute on function core.is_aal2(), core.current_staff_role(), core.is_super_admin(),
                          core.has_permission(core.permission_area, core.permission_level),
                          core.module_enabled(text)
  to anon, authenticated;

-- Yönetici işlevleri (içeride yetki kontrolü yapar)
grant execute on function core.set_setting(text, jsonb), core.set_module_flag(text, boolean)
  to authenticated;
