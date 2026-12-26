-- 0046 bildirim kuyruğu (e-posta ve SMS gönderimi için hazırlık)
-- Zile düşen her bildirim, ayar izin veriyorsa gönderilecekler kuyruğuna (core.outbox) da bir satır bırakır.
-- E-posta/SMS sağlayıcısı sonra bağlanır: sunucu işi api.outbox_claim / api.outbox_mark (yalnızca service_role) ile kuyruğu boşaltır.
-- Her şey KAPALI başlar (outbox.enabled = false): uygulanınca hiçbir akış değişmez.
-- İçerik:
--   1) core.outbox, core.notify_prefs, personel bildirim alanları (notify_email, notify_phone, notify_alerts)
--   2) ayarlar: outbox.enabled, sağlayıcı adları, deneme/süre/saklama, olay başına kanal (none/email/sms/both)
--   3) core.notifications üzerinde tetikleyici: bildirim -> kuyruk (hata bildirimi asla engellemez)
--   4) core.notify_admins: yönetici uyarıları; zamanlanmış iş core.cron_alert_scan (hatalı iş, yeni iade talebi)
--   5) sunucu işlevleri api.outbox_claim / api.outbox_mark (yalnızca service_role)
--   6) üye tercihleri, personel adresleri, admin kuyruk ekranı işlevleri
--   7) pg_cron: ab_alert_scan (5 dk), ab_outbox_cleanup (günlük)

-- ============================================================ 1) Tablolar
create table core.outbox (
  id           bigint generated always as identity primary key,
  channel      text not null check (channel in ('email', 'sms')),
  user_id      uuid references core.profiles(id) on delete set null,
  to_address   text not null,
  kind         text not null,
  subject      text not null,
  body         text,
  link         text,
  dedupe_key   text not null unique,
  status       text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed', 'expired', 'cancelled')),
  attempts     integer not null default 0,
  next_try_at  timestamptz not null default now(),
  last_error   text,
  provider_ref text,
  created_at   timestamptz not null default now(),
  sent_at      timestamptz
);
create index outbox_status_idx on core.outbox (status, next_try_at);
create index outbox_created_idx on core.outbox (created_at desc);
create index outbox_user_idx on core.outbox (user_id, created_at desc);

create table core.notify_prefs (
  user_id       uuid primary key references core.profiles(id) on delete cascade,
  email_enabled boolean not null default true,
  sms_enabled   boolean not null default true,
  updated_at    timestamptz not null default now()
);

alter table core.outbox       enable row level security;
alter table core.notify_prefs enable row level security;
revoke all on core.outbox, core.notify_prefs from public, anon, authenticated;

alter table core.admin_staff add column notify_email  text check (notify_email is null or notify_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(notify_email) <= 160);
alter table core.admin_staff add column notify_phone  text;
alter table core.admin_staff add column notify_alerts boolean not null default true;

-- ============================================================ 2) Ayarlar (hepsi KAPALI / boş başlar)
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('outbox.enabled',          'false',  'boolean', 'general', false, 'Bildirimler e-posta/SMS kuyruğuna da yazılsın mı (sağlayıcı bağlanınca açılır)'),
  ('outbox.provider_email',   '"none"', 'text',    'general', false, 'E-posta sağlayıcısı adı (none = bağlı değil; sunucu işi bunu görünce gönderir)'),
  ('outbox.provider_sms',     '"none"', 'text',    'general', false, 'SMS sağlayıcısı adı (none = bağlı değil)'),
  ('outbox.max_attempts',     '5',      'number',  'general', false, 'Bir mesaj için en çok kaç gönderim denemesi'),
  ('outbox.max_age_hours',    '48',     'number',  'general', false, 'Bekleyen mesaj bu süreyi geçerse gönderilmez, süresi doldu sayılır (saat)'),
  ('outbox.retention_days',   '180',    'number',  'general', false, 'Gönderilmiş/süresi dolmuş kuyruk kayıtları kaç gün saklansın'),
  ('outbox.kind.withdraw',             '"none"', 'text', 'general', false, 'Para iadesi bildirimi: none, email, sms, both (zorunlu bildirim: üye tercihine bakılmaz)'),
  ('outbox.kind.vote_offer',           '"none"', 'text', 'general', false, 'Açık artırmaya çıkar teklifi bildirimi: none, email, sms, both'),
  ('outbox.kind.conversion_rejected',  '"none"', 'text', 'general', false, 'Dönüşüm reddi bildirimi: none, email, sms, both'),
  ('outbox.kind.expertise_status',     '"none"', 'text', 'general', false, 'Ekspertiz durum değişikliği bildirimi: none, email, sms, both'),
  ('outbox.kind.expertise_message',    '"none"', 'text', 'general', false, 'Ekspertiz mesajı bildirimi: none, email, sms, both'),
  ('outbox.kind.expertise_result',     '"none"', 'text', 'general', false, 'Ekspertiz sonucu bildirimi: none, email, sms, both'),
  ('outbox.kind.expertise_appointment','"none"', 'text', 'general', false, 'Ekspertiz randevu bildirimi: none, email, sms, both'),
  ('outbox.kind.price_drop',           '"none"', 'text', 'general', false, 'Favori ilan fiyat düşüşü bildirimi: none, email, sms, both'),
  ('outbox.kind.went_auction',         '"none"', 'text', 'general', false, 'Favori ilan açık artırmaya çıktı bildirimi: none, email, sms, both'),
  ('outbox.kind.auction_soon',         '"none"', 'text', 'general', false, 'Favori açık artırma yakında başlıyor bildirimi: none, email, sms, both'),
  ('outbox.kind.admin_alert',          '"none"', 'text', 'general', false, 'Yönetici uyarıları (hatalı iş, yeni iade talebi): none, email, sms, both')
on conflict (key) do nothing;

-- Ayar değeri denetimi: olay kanalı yalnızca none/email/sms/both; sağlayıcı adı kısa ve sade
create or replace function core.check_outbox_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare v text;
begin
  if new.key like 'outbox.kind.%' then
    v := new.value #>> '{}';
    if jsonb_typeof(new.value) <> 'string' or v not in ('none', 'email', 'sms', 'both') then
      raise exception 'Kanal değeri none, email, sms ya da both olmalı' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key in ('outbox.provider_email', 'outbox.provider_sms') then
    v := new.value #>> '{}';
    if jsonb_typeof(new.value) <> 'string' or v !~ '^[a-z0-9_-]{2,40}$' then
      raise exception 'Sağlayıcı adı küçük harf, rakam, - ve _ ile 2-40 karakter olmalı (bağlı değilse none)' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key in ('outbox.max_attempts', 'outbox.max_age_hours', 'outbox.retention_days') then
    if jsonb_typeof(new.value) <> 'number' or (new.value #>> '{}')::numeric < 1 or (new.value #>> '{}')::numeric > 3650 then
      raise exception 'Değer 1 ile 3650 arasında bir sayı olmalı' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;
create trigger settings_check_outbox before insert or update on core.settings
  for each row execute function core.check_outbox_setting();
revoke all on function core.check_outbox_setting() from public, anon, authenticated;

-- ============================================================ 3) Bildirim -> kuyruk
create or replace function core._outbox_mode(p_kind text) returns text
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select value #>> '{}' from core.settings where key = 'outbox.kind.' || p_kind), 'none')
$$;

create or replace function core._outbox_on() returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select (value #>> '{}')::boolean from core.settings where key = 'outbox.enabled'), false)
$$;

create or replace function core.outbox_from_notification() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_mode text; v_pref core.notify_prefs; v_prof core.profiles; v_mand boolean;
begin
  begin
    if not core._outbox_on() then return new; end if;
    v_mode := core._outbox_mode(new.kind);
    if v_mode = 'none' then return new; end if;
    v_mand := new.kind in ('withdraw');   -- zorunlu bildirimler tercihe bakmaz
    select * into v_pref from core.notify_prefs where user_id = new.user_id;
    select * into v_prof from core.profiles where id = new.user_id;
    if not found then return new; end if;

    if v_mode in ('email', 'both') and v_prof.email is not null and v_prof.email <> ''
       and (v_mand or coalesce(v_pref.email_enabled, true)) then
      insert into core.outbox (channel, user_id, to_address, kind, subject, body, link, dedupe_key)
      values ('email', new.user_id, v_prof.email, new.kind, new.title, new.body, new.link,
              'n:' || new.user_id::text || ':email:' || new.dedupe_key)
      on conflict (dedupe_key) do nothing;
    end if;
    if v_mode in ('sms', 'both') and v_prof.phone is not null and v_prof.phone_verified_at is not null
       and (v_mand or coalesce(v_pref.sms_enabled, true)) then
      insert into core.outbox (channel, user_id, to_address, kind, subject, body, link, dedupe_key)
      values ('sms', new.user_id, v_prof.phone, new.kind, new.title, new.body, new.link,
              'n:' || new.user_id::text || ':sms:' || new.dedupe_key)
      on conflict (dedupe_key) do nothing;
    end if;
  exception when others then
    -- kuyruk hatası zil bildirimini asla engellemez
    insert into core.job_log (job, ok, detail) values ('outbox_enqueue', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
  end;
  return new;
end $$;
create trigger notifications_to_outbox after insert on core.notifications
  for each row execute function core.outbox_from_notification();
revoke all on function core._outbox_mode(text), core._outbox_on(), core.outbox_from_notification() from public, anon, authenticated;

-- ============================================================ 4) Yönetici uyarıları
create or replace function core.notify_admins(p_kind text, p_title text, p_body text, p_link text, p_key text) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_mode text; s record; n int := 0; r int;
begin
  if not core._outbox_on() then return 0; end if;
  v_mode := core._outbox_mode(p_kind);
  if v_mode = 'none' then return 0; end if;
  for s in select a.profile_id, a.notify_email, a.notify_phone
             from core.admin_staff a
            where a.status = 'active' and a.notify_alerts loop
    if v_mode in ('email', 'both') and s.notify_email is not null then
      insert into core.outbox (channel, user_id, to_address, kind, subject, body, link, dedupe_key)
      values ('email', s.profile_id, s.notify_email, p_kind, p_title, p_body, p_link, 'a:' || s.profile_id::text || ':email:' || p_key)
      on conflict (dedupe_key) do nothing;
      get diagnostics r = row_count; n := n + r;
    end if;
    if v_mode in ('sms', 'both') and s.notify_phone is not null then
      insert into core.outbox (channel, user_id, to_address, kind, subject, body, link, dedupe_key)
      values ('sms', s.profile_id, s.notify_phone, p_kind, p_title, p_body, p_link, 'a:' || s.profile_id::text || ':sms:' || p_key)
      on conflict (dedupe_key) do nothing;
      get diagnostics r = row_count; n := n + r;
    end if;
  end loop;
  return n;
end $$;
revoke all on function core.notify_admins(text, text, text, text, text) from public, anon, authenticated;

-- Her 5 dakikada: hatalı zamanlanmış iş (saatte en çok bir uyarı) ve yeni iade talepleri
create or replace function core.cron_alert_scan() returns void
language plpgsql security definer set search_path = core, finance, pg_temp as $$
declare x record;
begin
  if not core._outbox_on() or core._outbox_mode('admin_alert') = 'none' then return; end if;
  for x in select j.job, j.detail, j.at
             from (select distinct on (job) job, at, ok, detail from core.job_log order by job, id desc) j
            where not j.ok and j.at > now() - interval '1 hour' loop
    perform core.notify_admins('admin_alert', 'Zamanlanmış iş hata verdi: ' || x.job,
      left(coalesce(x.detail ->> 'error', 'Ayrıntı için İşler ekranına bak'), 300), '/isler',
      'job:' || x.job || ':' || floor(extract(epoch from now()) / 3600)::bigint::text);
  end loop;
  if to_regclass('finance.withdrawals') is not null then
    for x in select w.id, w.code, w.amount from finance.withdrawals w
              where w.status = 'requested' and w.requested_at > now() - interval '1 day' loop
      perform core.notify_admins('admin_alert', 'Yeni para iadesi talebi: ' || x.code,
        to_char(x.amount, 'FM999G999G990D00') || ' TL iade talebi bekliyor.', '/finans/iade', 'wd:' || x.id::text);
    end loop;
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('alert_scan', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

-- Günlük: eski bekleyenleri "süresi doldu" yap, eski kayıtları temizle
create or replace function core.cron_outbox_cleanup() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_age int := coalesce((core.get_setting('outbox.max_age_hours') #>> '{}')::int, 48);
        v_days int := coalesce((core.get_setting('outbox.retention_days') #>> '{}')::int, 180);
begin
  update core.outbox set status = 'expired', last_error = coalesce(last_error, 'Süresi doldu')
   where status = 'pending' and created_at < now() - make_interval(hours => v_age);
  delete from core.outbox where status in ('sent', 'expired', 'cancelled', 'failed')
     and created_at < now() - make_interval(days => v_days);
exception when others then
  insert into core.job_log (job, ok, detail) values ('outbox_cleanup', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;
revoke all on function core.cron_alert_scan(), core.cron_outbox_cleanup() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.unschedule(jobid) from cron.job where jobname in ('ab_alert_scan', 'ab_outbox_cleanup');
    perform cron.schedule('ab_alert_scan',     '*/5 * * * *', 'select core.cron_alert_scan()');
    perform cron.schedule('ab_outbox_cleanup', '50 0 * * *',  'select core.cron_outbox_cleanup()');
  end if;
end $$;

-- ============================================================ 5) Sunucu (service_role) işlevleri
-- Gönderen sunucu işi: önce claim (kilitler, deneme sayısını artırır), sonra mark (sonucu işler).
create or replace function api.outbox_claim(p_channel text, p_limit integer default 20) returns setof core.outbox
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_prov text; v_age int := coalesce((core.get_setting('outbox.max_age_hours') #>> '{}')::int, 48);
begin
  if p_channel not in ('email', 'sms') then
    raise exception 'Kanal geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not core._outbox_on() then return; end if;
  select coalesce(value #>> '{}', 'none') into v_prov from core.settings where key = 'outbox.provider_' || p_channel;
  if coalesce(v_prov, 'none') = 'none' then return; end if;

  update core.outbox set status = 'expired', last_error = coalesce(last_error, 'Süresi doldu')
   where status = 'pending' and channel = p_channel and created_at < now() - make_interval(hours => v_age);
  update core.outbox set status = 'pending'            -- yarıda kalmış gönderimler tekrar sıraya girer
   where status = 'sending' and channel = p_channel and next_try_at < now() - interval '10 minutes';

  return query
    update core.outbox o set status = 'sending', attempts = o.attempts + 1, next_try_at = now()
     where o.id in (select id from core.outbox
                     where status = 'pending' and channel = p_channel and next_try_at <= now()
                     order by id limit least(greatest(coalesce(p_limit, 20), 1), 100)
                       for update skip locked)
    returning o.*;
end $$;

create or replace function api.outbox_mark(p_id bigint, p_ok boolean, p_error text default null, p_ref text default null) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare o core.outbox; v_max int := coalesce((core.get_setting('outbox.max_attempts') #>> '{}')::int, 5);
begin
  select * into o from core.outbox where id = p_id for update;
  if not found then raise exception 'Kuyruk kaydı bulunamadı' using errcode = 'no_data_found'; end if;
  if o.status <> 'sending' then return; end if;
  if p_ok then
    update core.outbox set status = 'sent', sent_at = now(), provider_ref = left(p_ref, 200), last_error = null where id = p_id;
  elsif o.attempts >= v_max then
    update core.outbox set status = 'failed', last_error = left(coalesce(p_error, 'Bilinmeyen hata'), 500) where id = p_id;
  else
    update core.outbox set status = 'pending', last_error = left(coalesce(p_error, 'Bilinmeyen hata'), 500),
           next_try_at = now() + make_interval(mins => o.attempts * 5) where id = p_id;
  end if;
end $$;

-- ============================================================ 6) Üye tercihleri
create or replace function api.my_notify_prefs() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare p core.profiles; f core.notify_prefs;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into p from core.profiles where id = auth.uid();
  select * into f from core.notify_prefs where user_id = auth.uid();
  return jsonb_build_object(
    'email_enabled', coalesce(f.email_enabled, true), 'sms_enabled', coalesce(f.sms_enabled, true),
    'email', p.email, 'phone', p.phone, 'phone_verified', p.phone_verified_at is not null,
    'outbox_on', core._outbox_on());
end $$;

create or replace function api.set_notify_prefs(p_email boolean, p_sms boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if p_email is null or p_sms is null then raise exception 'Tercih boş olamaz' using errcode = 'invalid_parameter_value'; end if;
  insert into core.notify_prefs (user_id, email_enabled, sms_enabled) values (auth.uid(), p_email, p_sms)
  on conflict (user_id) do update set email_enabled = excluded.email_enabled, sms_enabled = excluded.sms_enabled, updated_at = now();
end $$;

-- ============================================================ 7) Yönetici işlevleri
create or replace function core._mask_addr(p_channel text, p_addr text) returns text
language sql immutable set search_path = pg_temp as $$
  select case when p_channel = 'email'
           then regexp_replace(p_addr, '^(.).*(@.*)$', '\1***\2')
           else regexp_replace(p_addr, '^(\+\d{2}).*(\d{2})$', '\1 *** *** **\2') end
$$;
revoke all on function core._mask_addr(text, text) from public, anon, authenticated;

create or replace function api.admin_outbox_status() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'enabled', core._outbox_on(),
    'provider_email', (select value #>> '{}' from core.settings where key = 'outbox.provider_email'),
    'provider_sms',   (select value #>> '{}' from core.settings where key = 'outbox.provider_sms'),
    'pending_email', (select count(*) from core.outbox where status in ('pending', 'sending') and channel = 'email'),
    'pending_sms',   (select count(*) from core.outbox where status in ('pending', 'sending') and channel = 'sms'),
    'failed',        (select count(*) from core.outbox where status = 'failed'),
    'oldest_pending', (select min(created_at) from core.outbox where status in ('pending', 'sending')));
end $$;

create or replace function api.admin_outbox(p_tab text default 'pending', p_q text default null,
                                            p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select jsonb_build_object(
    'pending', count(*) filter (where status in ('pending', 'sending')), 'sent', count(*) filter (where status = 'sent'),
    'failed', count(*) filter (where status = 'failed'), 'other', count(*) filter (where status in ('expired', 'cancelled')),
    'all', count(*)) into v_counts from core.outbox;

  with f as (
    select o.*, p.full_name as user_name
      from core.outbox o left join core.profiles p on p.id = o.user_id
     where (p_tab = 'all'
            or (p_tab = 'pending' and o.status in ('pending', 'sending'))
            or (p_tab = 'other' and o.status in ('expired', 'cancelled'))
            or o.status = p_tab)
       and (v_q is null or o.subject ilike '%' || v_q || '%' or o.kind ilike '%' || v_q || '%'
            or p.full_name ilike '%' || v_q || '%' or o.to_address ilike '%' || v_q || '%'))
  select (select count(*) from f), coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'channel', x.channel, 'kind', x.kind, 'subject', x.subject, 'status', x.status,
      'attempts', x.attempts, 'last_error', x.last_error, 'created_at', x.created_at, 'sent_at', x.sent_at,
      'user_name', x.user_name, 'to', core._mask_addr(x.channel, x.to_address),
      'can_edit', core.has_permission('general', 'edit')) order by x.id desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f order by id desc
           limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_outbox_retry(p_id bigint) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare o core.outbox;
begin
  if not core.has_permission('general', 'edit') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into o from core.outbox where id = p_id for update;
  if not found then raise exception 'Kuyruk kaydı bulunamadı' using errcode = 'no_data_found'; end if;
  if o.status not in ('failed', 'expired') then
    raise exception 'Yalnızca hatalı ya da süresi dolmuş mesaj yeniden denenebilir' using errcode = 'invalid_parameter_value';
  end if;
  update core.outbox set status = 'pending', attempts = 0, next_try_at = now(), created_at = now() where id = p_id;
  perform core.write_audit('outbox.retry', 'outbox', p_id::text, null, jsonb_build_object('kind', o.kind, 'channel', o.channel));
end $$;

create or replace function api.admin_outbox_cancel(p_id bigint) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare o core.outbox;
begin
  if not core.has_permission('general', 'edit') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into o from core.outbox where id = p_id for update;
  if not found then raise exception 'Kuyruk kaydı bulunamadı' using errcode = 'no_data_found'; end if;
  if o.status <> 'pending' then
    raise exception 'Yalnızca bekleyen mesaj iptal edilebilir' using errcode = 'invalid_parameter_value';
  end if;
  update core.outbox set status = 'cancelled' where id = p_id;
  perform core.write_audit('outbox.cancel', 'outbox', p_id::text, null, jsonb_build_object('kind', o.kind, 'channel', o.channel));
end $$;

-- Personel bildirim adresleri (yalnızca süper yönetici)
create or replace function api.admin_staff_notify_list() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Yalnızca süper yönetici' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'profile_id', s.profile_id, 'username', s.username, 'title', s.title, 'full_name', p.full_name, 'status', s.status,
      'notify_email', s.notify_email, 'notify_phone', s.notify_phone, 'notify_alerts', s.notify_alerts) order by s.username)
    from core.admin_staff s join core.profiles p on p.id = s.profile_id), '[]'::jsonb);
end $$;

create or replace function api.admin_staff_notify_set(p_profile uuid, p_email text, p_phone text, p_alerts boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_email text := nullif(trim(p_email), ''); v_phone text := nullif(trim(p_phone), ''); v_norm text;
begin
  if not core.is_super_admin() then
    raise exception 'Yalnızca süper yönetici' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from core.admin_staff where profile_id = p_profile) then
    raise exception 'Personel bulunamadı' using errcode = 'no_data_found';
  end if;
  if v_email is not null and (v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 160) then
    raise exception 'E-posta adresi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_phone is not null then
    v_norm := core.normalize_phone(v_phone);
    if v_norm is null then raise exception 'Telefon numarası geçersiz (05XX XXX XX XX)' using errcode = 'invalid_parameter_value'; end if;
    v_phone := v_norm;
  end if;
  update core.admin_staff set notify_email = lower(v_email), notify_phone = v_phone, notify_alerts = coalesce(p_alerts, true)
   where profile_id = p_profile;
  perform core.write_audit('staff.notify_set', 'admin_staff', p_profile::text, null,
    jsonb_build_object('email_set', v_email is not null, 'phone_set', v_phone is not null, 'alerts', coalesce(p_alerts, true)));
end $$;

-- ============================================================ 8) Yetkiler
revoke all on function api.outbox_claim(text, integer), api.outbox_mark(bigint, boolean, text, text) from public, anon, authenticated;
grant execute on function api.outbox_claim(text, integer), api.outbox_mark(bigint, boolean, text, text) to service_role;

revoke execute on function
  api.my_notify_prefs(), api.set_notify_prefs(boolean, boolean),
  api.admin_outbox_status(), api.admin_outbox(text, text, integer, integer),
  api.admin_outbox_retry(bigint), api.admin_outbox_cancel(bigint),
  api.admin_staff_notify_list(), api.admin_staff_notify_set(uuid, text, text, boolean)
  from public, anon;
grant execute on function
  api.my_notify_prefs(), api.set_notify_prefs(boolean, boolean),
  api.admin_outbox_status(), api.admin_outbox(text, text, integer, integer),
  api.admin_outbox_retry(bigint), api.admin_outbox_cancel(bigint),
  api.admin_staff_notify_list(), api.admin_staff_notify_set(uuid, text, text, boolean)
  to authenticated;
