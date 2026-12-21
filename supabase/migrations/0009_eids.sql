-- =====================================================================
-- 0009 EİDS (Ticaret Bakanlığı) — veritabanı tarafı
--  * Gizli anahtarlar (firma kodu, Basic Auth) şifreli saklanır; yalnızca sunucu (service_role) okur,
--    admin ekranında yalnızca "tanımlı / tanımsız" görünür.
--  * Bakanlığa isteği atan sunucu kodu sonraki aşamada yazılır; bu dosya o sunucunun sonuçları yazacağı
--    güvenli işlevleri, kayıtları, kuyruğu ve servis sağlığını kurar.
--  * Bir EİDS kullanıcı kodu = tek bireysel hesap.
--  * Servis "Unhealthy" ise (canlı modda) yalnızca YENİ ilan verme kapanır.
--  * Teklif verenler için genel "kimlik doğrulandı" kapısı: admin ayarıyla açılır, test modunda sahte yanıt.
--  * İlan 1 ay yayında kalır; yetki bitiş tarihi kaydedilir, yenilemede sorgu tekrarlanır.
-- =====================================================================

grant usage on schema eids to service_role;

-- ---------- Ayarlar (gizli olmayanlar; gizliler eids.secrets'ta) ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('eids.enabled',                       'true',  'boolean', 'settings', false, 'EİDS açık/kapalı. Canlı modda kapalıysa yeni ilan verilemez.'),
  ('eids.return_url',                    '""',    'text',    'settings', false, 'Bakanlığın kullanıcıyı geri göndereceği adres (returnUrl). Bakanlığa bildirilen ile aynı olmalı.'),
  ('eids.server_ips',                    '""',    'text',    'settings', false, 'Bakanlığa bildirilen sunucu IP adresleri (virgülle ayrılmış).'),
  ('eids.max_retries',                   '3',     'number',  'settings', false, 'Geçici hatada en fazla kaç kez yeniden denenir.'),
  ('eids.retry_delay_seconds',           '60',    'number',  'settings', false, 'Yeniden denemeler arası bekleme (saniye).'),
  ('eids.rate_limit_per_minute',         '60',    'number',  'settings', false, 'Bakanlığa dakikada en fazla istek sayısı (sunucu uygular).'),
  ('eids.bidder_verification_required',  'false', 'boolean', 'settings', false, 'Açıksa masaya oturmak için kimlik doğrulaması (e-Devlet) gerekir.');

-- ---------- Gizli anahtarlar ----------
create table eids.secrets (
  key        text primary key check (key in ('firma_kodu', 'basic_user', 'basic_pass')),
  value_enc  bytea not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references core.profiles(id)
);
alter table eids.secrets enable row level security;   -- politika yok: istemciye kapalı

-- ---------- Kimlik eşleşmesi (tekil kullanıcı kodu) ----------
create table eids.identities (
  user_id     uuid primary key references core.profiles(id),
  user_code   text not null check (length(user_code) >= 8),
  source      text not null check (source in ('eids', 'test')),
  verified_at timestamptz not null default now()
);
create index identities_code_idx on eids.identities (user_code);
alter table eids.identities enable row level security;

-- ---------- Sorgu kayıtları (plaka açık yazılmaz, özeti tutulur) ----------
create table eids.queries (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  kind        text not null check (kind in ('user_code', 'vehicle', 'health', 'identity')),
  user_id     uuid references core.profiles(id),
  listing_id  uuid references auction.listings(id) on delete set null,
  ok          boolean not null,
  error_code  text,
  http_status int,
  duration_ms int,
  plate_hash  text,
  detail      text
);
create index queries_at_idx on eids.queries (at desc);
create index queries_ok_idx on eids.queries (ok, at desc);
alter table eids.queries enable row level security;
create trigger queries_append_only before update or delete on eids.queries
  for each row execute function core.prevent_mutation();

-- ---------- Hata kodları ve kullanıcıya gösterilecek mesajlar (admin düzenler) ----------
create table eids.error_codes (
  code       text primary key,
  message    text not null,
  updated_at timestamptz not null default now()
);
alter table eids.error_codes enable row level security;
-- Bakanlık belgesindeki kodların kesin anlamları sonradan adminden düzeltilecek; şimdilik genel mesaj.
insert into eids.error_codes (code, message) values
  ('TB-0001', 'EİDS işlemi tamamlanamadı (TB-0001). Lütfen daha sonra tekrar dene.'),
  ('TB-0002', 'EİDS işlemi tamamlanamadı (TB-0002). Lütfen daha sonra tekrar dene.'),
  ('TB-0003', 'EİDS işlemi tamamlanamadı (TB-0003). Lütfen daha sonra tekrar dene.'),
  ('TB-0004', 'EİDS işlemi tamamlanamadı (TB-0004). Lütfen daha sonra tekrar dene.'),
  ('TB-0005', 'EİDS işlemi tamamlanamadı (TB-0005). Lütfen daha sonra tekrar dene.'),
  ('ERR-100', 'Araca ait yetkilendirme bilgisi bulunamadı.'),
  ('ERR-200', 'EİDS işlemi tamamlanamadı (ERR-200). Lütfen daha sonra tekrar dene.'),
  ('ERR-300', 'EİDS işlemi tamamlanamadı (ERR-300). Lütfen daha sonra tekrar dene.'),
  ('ERR-400', 'EİDS işlemi tamamlanamadı (ERR-400). Lütfen daha sonra tekrar dene.'),
  ('DUPLICATE_IDENTITY', 'Bu kimlik başka bir bireysel hesapta kullanılıyor.'),
  ('NO_IDENTITY', 'Önce e-Devlet ile kimlik doğrulaması yapmalısın.'),
  ('CATALOG_UNMATCHED', 'Aracın marka/modeli kataloğumuzda bulunamadı. Destek ekibimiz ilgilenecek.');

-- ---------- Yeniden deneme kuyruğu ----------
create table eids.queue (
  id              bigint generated always as identity primary key,
  kind            text not null check (kind in ('user_code', 'vehicle')),
  user_id         uuid not null references core.profiles(id),
  listing_id      uuid references auction.listings(id) on delete cascade,
  status          text not null default 'pending' check (status in ('pending', 'done', 'failed')),
  attempts        int not null default 0,
  next_attempt_at timestamptz not null default now(),
  last_error      text,
  created_at      timestamptz not null default now()
);
create unique index queue_one_pending on eids.queue (kind, user_id, coalesce(listing_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status = 'pending';
alter table eids.queue enable row level security;

-- ---------- Servis sağlığı (tek satır) ----------
create table eids.service_health (
  id         boolean primary key default true check (id),
  status     text not null default 'unknown' check (status in ('healthy', 'unhealthy', 'unknown')),
  checked_at timestamptz not null default now(),
  detail     text
);
insert into eids.service_health default values;
alter table eids.service_health enable row level security;

-- ---------- Araç tablosuna EİDS alanları ----------
alter table auction.vehicles
  add column eids_authorized_until timestamptz,
  add column eids_brand_raw text,
  add column eids_model_raw text;

-- ---------- İç yardımcılar ----------
create or replace function eids._available() returns boolean
language sql stable security definer set search_path = eids, core, pg_temp as $$
  select case when (core.get_setting('eids.mode') #>> '{}') = 'live'
              then coalesce((core.get_setting('eids.enabled') #>> '{}')::boolean, false)
                   and (select status from eids.service_health) <> 'unhealthy'
              else true end
$$;

-- Yeni ilan taslağı: canlı modda servis kapalı/sağlıksızsa açılamaz
create or replace function eids._guard_new_listing() returns trigger
language plpgsql security definer set search_path = eids, core, pg_temp as $$
begin
  if not eids._available() then
    raise exception 'EİDS şu an yanıt vermiyor, yeni ilan verilemiyor. Lütfen daha sonra tekrar dene.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger listings_eids_guard before insert on auction.listings
  for each row execute function eids._guard_new_listing();

-- Masaya oturma: ayar açıksa kimlik doğrulaması şart
create or replace function eids._guard_seat() returns trigger
language plpgsql security definer set search_path = eids, core, pg_temp as $$
begin
  if coalesce((core.get_setting('eids.bidder_verification_required') #>> '{}')::boolean, false)
     and not exists (select 1 from eids.identities where user_id = new.user_id) then
    raise exception 'Masaya oturmak için e-Devlet kimlik doğrulaması gerekli' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger seats_eids_guard before insert on auction.seats
  for each row execute function eids._guard_seat();

-- ---------- Sunucu (service_role) işlevleri ----------
create or replace function eids.get_secret(p_key text) returns text
language sql stable security definer set search_path = eids, core, extensions, pg_temp as $$
  select pgp_sym_decrypt(value_enc, core._pii_key()) from eids.secrets where key = p_key
$$;

create or replace function eids.log_query(
  p_kind text, p_user uuid, p_listing uuid, p_ok boolean, p_error_code text, p_http int, p_ms int,
  p_plate text default null, p_detail text default null
) returns bigint
language plpgsql security definer set search_path = eids, core, extensions, pg_temp as $$
declare v_id bigint;
begin
  insert into eids.queries (kind, user_id, listing_id, ok, error_code, http_status, duration_ms, plate_hash, detail)
  values (p_kind, p_user, p_listing, p_ok, p_error_code, p_http, p_ms,
          case when p_plate is not null then encode(hmac(upper(p_plate), core._pii_key(), 'sha256'), 'hex') end,
          left(p_detail, 500))
  returning id into v_id;
  return v_id;
end $$;

create or replace function eids.set_health(p_status text, p_detail text default null) returns void
language plpgsql security definer set search_path = eids, pg_temp as $$
begin
  if p_status not in ('healthy', 'unhealthy', 'unknown') then
    raise exception 'Geçersiz sağlık durumu' using errcode = 'invalid_parameter_value';
  end if;
  update eids.service_health set status = p_status, checked_at = now(), detail = left(p_detail, 300);
  insert into eids.queries (kind, ok, detail) values ('health', p_status <> 'unhealthy', p_status || coalesce(': ' || left(p_detail, 200), ''));
end $$;

-- Kullanıcı kodu alındı: bir kod yalnızca bir BİREYSEL hesapta olabilir (kurumsal yetkili kendi şahıs hesabıyla eşleşebilir)
create or replace function eids.record_user_identity(p_user uuid, p_user_code text, p_source text default 'eids') returns jsonb
language plpgsql security definer set search_path = eids, core, pg_temp as $$
declare p core.profiles; cur eids.identities;
begin
  if coalesce(length(trim(p_user_code)), 0) < 8 or p_source not in ('eids', 'test') then
    raise exception 'Kullanıcı kodu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select * into p from core.profiles where id = p_user for update;
  if not found then raise exception 'Kullanıcı bulunamadı' using errcode = 'no_data_found'; end if;
  perform pg_advisory_xact_lock(hashtext('eids:' || trim(p_user_code)));

  select * into cur from eids.identities where user_id = p_user;
  if found and cur.user_code <> trim(p_user_code) then
    insert into eids.queries (kind, user_id, ok, error_code, detail) values ('identity', p_user, false, 'IDENTITY_CHANGED', 'Hesap başka bir kişi koduyla doğrulanmaya çalışıldı');
    return jsonb_build_object('ok', false, 'reason', 'IDENTITY_CHANGED', 'message', 'Bu hesap başka bir kimlikle eşleşmiş.');
  end if;
  if p.account_type = 'individual' and exists (
       select 1 from eids.identities i join core.profiles q on q.id = i.user_id
        where i.user_code = trim(p_user_code) and i.user_id <> p_user and q.account_type = 'individual') then
    insert into eids.queries (kind, user_id, ok, error_code, detail) values ('identity', p_user, false, 'DUPLICATE_IDENTITY', 'Kod başka bir bireysel hesapta kayıtlı');
    return jsonb_build_object('ok', false, 'reason', 'DUPLICATE_IDENTITY',
                              'message', (select message from eids.error_codes where code = 'DUPLICATE_IDENTITY'));
  end if;
  insert into eids.identities (user_id, user_code, source) values (p_user, trim(p_user_code), p_source)
  on conflict (user_id) do update set verified_at = now();
  insert into eids.queries (kind, user_id, ok) values ('identity', p_user, true);
  return jsonb_build_object('ok', true);
end $$;

-- Araç sorgusu başarılı döndü: marka, ticari ad, model yılı kilitlenir; plaka kapalı tabloya yazılır
create or replace function eids.record_vehicle_result(
  p_listing uuid, p_plate text, p_brand_text text, p_model_text text, p_year smallint, p_authorized_until timestamptz,
  p_brand_id int default null, p_model_id int default null
) returns jsonb
language plpgsql security definer set search_path = eids, auction, core, pg_temp as $$
declare l auction.listings; v auction.vehicles; v_plate text := upper(regexp_replace(coalesce(p_plate, ''), '\s', '', 'g'));
        v_brand int := p_brand_id; v_model int := p_model_id;
begin
  select * into l from auction.listings where id = p_listing for update;
  if not found or l.status <> 'draft' then
    raise exception 'İlan bulunamadı ya da düzenlenemez' using errcode = 'no_data_found';
  end if;
  select * into v from auction.vehicles where listing_id = p_listing for update;
  if v_plate !~ '^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$' then
    raise exception 'Plaka biçimi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_year is null or p_year < 1950 or p_year > extract(year from now())::int + 1 then
    raise exception 'Model yılı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from eids.identities where user_id = l.owner_id) then
    insert into eids.queries (kind, user_id, listing_id, ok, error_code, plate_hash)
    values ('vehicle', l.owner_id, p_listing, false, 'NO_IDENTITY', encode(extensions.hmac(v_plate, core._pii_key(), 'sha256'), 'hex'));
    return jsonb_build_object('ok', false, 'reason', 'NO_IDENTITY', 'message', (select message from eids.error_codes where code = 'NO_IDENTITY'));
  end if;

  -- Katalog eşleşmesi: sunucu kimlik verdiyse onu, vermediyse adı birebir (büyük/küçük harf farksız) eşler
  if v_brand is null then
    select id into v_brand from core.brands where lower(name) = lower(trim(p_brand_text));
  end if;
  if v_model is null and v_brand is not null then
    select id into v_model from core.models where brand_id = v_brand and vehicle_type = v.vehicle_type and lower(name) = lower(trim(p_model_text));
  end if;
  update auction.vehicles set eids_brand_raw = left(p_brand_text, 120), eids_model_raw = left(p_model_text, 120) where listing_id = p_listing;
  if v_brand is null or v_model is null
     or not exists (select 1 from core.models where id = v_model and brand_id = v_brand and vehicle_type = v.vehicle_type) then
    insert into eids.queries (kind, user_id, listing_id, ok, error_code, plate_hash, detail)
    values ('vehicle', l.owner_id, p_listing, false, 'CATALOG_UNMATCHED', encode(extensions.hmac(v_plate, core._pii_key(), 'sha256'), 'hex'),
            left(coalesce(p_brand_text, '') || ' / ' || coalesce(p_model_text, ''), 200));
    return jsonb_build_object('ok', false, 'reason', 'CATALOG_UNMATCHED', 'message', (select message from eids.error_codes where code = 'CATALOG_UNMATCHED'));
  end if;

  insert into auction.vehicle_private (listing_id, plate) values (p_listing, v_plate)
    on conflict (listing_id) do update set plate = excluded.plate;
  update auction.vehicles set brand_id = v_brand, model_id = v_model, model_year = p_year,
         plate_verified = true, eids_locked = true, eids_authorized_until = p_authorized_until where listing_id = p_listing;
  insert into eids.queries (kind, user_id, listing_id, ok, plate_hash)
  values ('vehicle', l.owner_id, p_listing, true, encode(extensions.hmac(v_plate, core._pii_key(), 'sha256'), 'hex'));
  return jsonb_build_object('ok', true, 'brand_id', v_brand, 'model_id', v_model);
end $$;

-- Yeniden deneme kuyruğu
create or replace function eids.queue_add(p_kind text, p_user uuid, p_listing uuid) returns bigint
language plpgsql security definer set search_path = eids, pg_temp as $$
declare v_id bigint;
begin
  insert into eids.queue (kind, user_id, listing_id) values (p_kind, p_user, p_listing)
  on conflict do nothing returning id into v_id;
  return v_id;
end $$;

create or replace function eids.queue_claim(p_limit int default 10) returns setof eids.queue
language plpgsql security definer set search_path = eids, core, pg_temp as $$
declare v_delay numeric := coalesce((core.get_setting('eids.retry_delay_seconds') #>> '{}')::numeric, 60);
begin
  return query
  with c as (select id from eids.queue where status = 'pending' and next_attempt_at <= now()
              order by next_attempt_at limit least(greatest(p_limit, 1), 50) for update skip locked)
  update eids.queue q set attempts = q.attempts + 1, next_attempt_at = now() + make_interval(secs => v_delay)
    from c where q.id = c.id returning q.*;
end $$;

create or replace function eids.queue_finish(p_id bigint, p_ok boolean, p_error text default null) returns void
language plpgsql security definer set search_path = eids, core, pg_temp as $$
declare v_max int := coalesce((core.get_setting('eids.max_retries') #>> '{}')::int, 3); q eids.queue;
begin
  select * into q from eids.queue where id = p_id for update;
  if not found then return; end if;
  if p_ok then
    update eids.queue set status = 'done', last_error = null where id = p_id;
  elsif q.attempts >= v_max then
    update eids.queue set status = 'failed', last_error = left(p_error, 300) where id = p_id;
  else
    update eids.queue set last_error = left(p_error, 300) where id = p_id;
  end if;
end $$;

-- ---------- İstemci işlevleri ----------
create or replace function api.eids_status() returns jsonb
language sql stable security definer set search_path = eids, core, pg_temp as $$
  select jsonb_build_object('available', eids._available(), 'mode', core.get_setting('eids.mode') #>> '{}')
$$;

create or replace function api.eids_error_message(p_code text) returns text
language sql stable security definer set search_path = eids, pg_temp as $$
  select coalesce((select message from eids.error_codes where code = p_code), 'EİDS işlemi tamamlanamadı. Lütfen daha sonra tekrar dene.')
$$;

create or replace function api.my_identity_status() returns jsonb
language sql stable security definer set search_path = eids, pg_temp as $$
  select coalesce((select jsonb_build_object('verified', true, 'verified_at', verified_at, 'source', source)
                     from eids.identities where user_id = auth.uid()), jsonb_build_object('verified', false))
$$;

-- Yalnızca TEST modunda: gerçek e-Devlet olmadan kimliği doğrulanmış sayar
create or replace function api.verify_identity_test() returns jsonb
language plpgsql security definer set search_path = eids, core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if (core.get_setting('eids.mode') #>> '{}') <> 'test' then
    raise exception 'Test doğrulaması kapalı' using errcode = 'insufficient_privilege';
  end if;
  return eids.record_user_identity(auth.uid(), 'TEST-' || auth.uid()::text, 'test');
end $$;

-- ---------- Admin işlevleri ----------
create or replace function api.admin_set_eids_secret(p_key text, p_value text) returns void
language plpgsql security definer set search_path = eids, core, extensions, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'EİDS ayarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_key not in ('firma_kodu', 'basic_user', 'basic_pass') or coalesce(length(trim(p_value)), 0) < 1 then
    raise exception 'Anahtar adı ya da değer geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  insert into eids.secrets (key, value_enc, updated_by) values (p_key, pgp_sym_encrypt(trim(p_value), core._pii_key()), auth.uid())
  on conflict (key) do update set value_enc = excluded.value_enc, updated_at = now(), updated_by = auth.uid();
  perform core.write_audit('eids.secret_set', 'eids_secrets', p_key);   -- değer kayda yazılmaz
end $$;

create or replace function api.admin_clear_eids_secret(p_key text) returns void
language plpgsql security definer set search_path = eids, core, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'EİDS ayarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  delete from eids.secrets where key = p_key;
  perform core.write_audit('eids.secret_clear', 'eids_secrets', p_key);
end $$;

create or replace function api.admin_set_eids_error_message(p_code text, p_message text) returns void
language plpgsql security definer set search_path = eids, core, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_code)), 0) < 3 or coalesce(length(trim(p_message)), 0) < 5 then
    raise exception 'Kod ve mesaj gerekli' using errcode = 'invalid_parameter_value';
  end if;
  insert into eids.error_codes (code, message) values (trim(p_code), trim(p_message))
  on conflict (code) do update set message = excluded.message, updated_at = now();
end $$;

-- Ekranda yalnızca "tanımlı / tanımsız" görünür; değerler hiçbir zaman dönmez
create or replace function api.admin_eids_overview() returns jsonb
language plpgsql stable security definer set search_path = eids, core, pg_temp as $$
begin
  if not core.has_permission('settings', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'mode', core.get_setting('eids.mode') #>> '{}',
    'enabled', core.get_setting('eids.enabled') #>> '{}',
    'available', eids._available(),
    'health', (select jsonb_build_object('status', status, 'checked_at', checked_at, 'detail', detail) from eids.service_health),
    'secrets', (select jsonb_agg(jsonb_build_object('key', k, 'defined', exists (select 1 from eids.secrets s where s.key = k),
                                                    'updated_at', (select updated_at from eids.secrets s where s.key = k)))
                  from unnest(array['firma_kodu', 'basic_user', 'basic_pass']) k),
    'last_24h', jsonb_build_object(
      'ok',     (select count(*) from eids.queries where at > now() - interval '24 hours' and ok and kind <> 'health'),
      'failed', (select count(*) from eids.queries where at > now() - interval '24 hours' and not ok and kind <> 'health')),
    'queue', jsonb_build_object(
      'pending', (select count(*) from eids.queue where status = 'pending'),
      'failed',  (select count(*) from eids.queue where status = 'failed')));
end $$;

create or replace function api.admin_list_eids_queries(p_only_failed boolean default false, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = eids, core, pg_temp as $$
begin
  if not core.has_permission('settings', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(t)) from (
    select id, at, kind, user_id, listing_id, ok, error_code, http_status, duration_ms, detail
      from eids.queries where (not coalesce(p_only_failed, false) or not ok)
     order by id desc limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) t), '[]'::jsonb);
end $$;

-- Aynı kullanıcı koduna bağlı birden fazla bireysel hesap (örneğin kurumsal hesabın iptalinden sonra)
create or replace function api.admin_eids_duplicates() returns jsonb
language plpgsql stable security definer set search_path = eids, core, pg_temp as $$
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('accounts', n, 'user_ids', ids)) from (
    select count(*) n, jsonb_agg(i.user_id) ids
      from eids.identities i join core.profiles p on p.id = i.user_id and p.account_type = 'individual'
     group by i.user_code having count(*) > 1) d), '[]'::jsonb);
end $$;

-- ---------- Erişim kuralları ----------
create policy eids_queries_admin on eids.queries        for select to authenticated using (core.has_permission('settings', 'view'));
create policy eids_queue_admin   on eids.queue          for select to authenticated using (core.has_permission('settings', 'view'));
create policy eids_codes_admin   on eids.error_codes    for select to authenticated using (core.has_permission('settings', 'view'));
create policy eids_health_admin  on eids.service_health for select to authenticated using (core.has_permission('settings', 'view'));
grant usage on schema eids to authenticated;
grant select on eids.queries, eids.queue, eids.error_codes, eids.service_health to authenticated;
-- eids.secrets ve eids.identities: istemciye hiçbir yetki yok

grant execute on function api.eids_status(), api.eids_error_message(text) to anon, authenticated;
grant execute on function
  api.my_identity_status(), api.verify_identity_test(),
  api.admin_set_eids_secret(text, text), api.admin_clear_eids_secret(text), api.admin_set_eids_error_message(text, text),
  api.admin_eids_overview(), api.admin_list_eids_queries(boolean, int, int), api.admin_eids_duplicates()
  to authenticated;
grant execute on function
  eids.get_secret(text), eids.log_query(text, uuid, uuid, boolean, text, int, int, text, text), eids.set_health(text, text),
  eids.record_user_identity(uuid, text, text),
  eids.record_vehicle_result(uuid, text, text, text, smallint, timestamptz, int, int),
  eids.queue_add(text, uuid, uuid), eids.queue_claim(int), eids.queue_finish(bigint, boolean, text)
  to service_role;
