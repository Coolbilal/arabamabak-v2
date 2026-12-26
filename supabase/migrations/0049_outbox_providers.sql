-- 0049 e-posta ve SMS sağlayıcı bağlantısı (gönderen sunucu için veritabanı tarafı)
-- 0046'daki kuyruğu boşaltacak sunucu işinin ihtiyaçları: sağlayıcı anahtarları (şifreli), gönderici ayarları,
-- deneme mesajı, sunucunun durum bildirimi. Her şey KAPALI kalır (outbox.enabled = false, sağlayıcılar none):
-- uygulanınca hiçbir akış değişmez; sağlayıcıyı admin panelinden bağlayınca çalışır.
-- İçerik:
--   1) core.provider_secrets (şifreli anahtarlar; istemci erişimi yok)
--   2) gönderici ayarları (outbox.email_from, email_from_name, sms_sender, site_url) ve denetimleri
--   3) yönetici işlevleri: durum, anahtar ekle/sil, deneme mesajı; admin_outbox_status genişler
--   4) sunucu (service_role) işlevleri: api.outbox_config, api.outbox_report

-- ============================================================ 1) Şifreli anahtarlar
create table core.provider_secrets (
  key        text primary key check (key in ('resend.api_key', 'iletimerkezi.key', 'iletimerkezi.hash')),
  value_enc  bytea not null,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table core.provider_secrets enable row level security;     -- politika yok: istemciye kapalı
revoke all on core.provider_secrets from public, anon, authenticated;

-- ============================================================ 2) Gönderici ayarları
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('outbox.email_from',      '""', 'text', 'general', false, 'E-postaların gönderici adresi (örn. bildirim@arabamabak.com; alan adı e-posta sağlayıcısında doğrulanmış olmalı)'),
  ('outbox.email_from_name', '"arabamabak.com"', 'text', 'general', false, 'E-postalarda görünen gönderici adı'),
  ('outbox.sms_sender',      '""', 'text', 'general', false, 'SMS gönderici başlığı (SMS sağlayıcısında onaylı olmalı, en çok 11 karakter, harf ve rakam)'),
  ('outbox.site_url',        '""', 'text', 'general', false, 'Mesajlardaki bağlantıların başına eklenecek site adresi (örn. https://www.arabamabak.com)')
on conflict (key) do nothing;

create or replace function core.check_outbox_sender_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare v text := new.value #>> '{}';
begin
  if new.key in ('outbox.email_from', 'outbox.email_from_name', 'outbox.sms_sender', 'outbox.site_url')
     and jsonb_typeof(new.value) <> 'string' then
    raise exception 'Değer yazı olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if new.key = 'outbox.email_from' and v <> '' and (v !~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' or length(v) > 120) then
    raise exception 'Gönderici e-posta adresi geçersiz' using errcode = 'invalid_parameter_value';
  elsif new.key = 'outbox.email_from_name' and (length(v) > 60 or v ~ '[<>"\r\n]') then
    raise exception 'Gönderici adı en çok 60 karakter olmalı ve < > " içermemeli' using errcode = 'invalid_parameter_value';
  elsif new.key = 'outbox.sms_sender' and v <> '' and v !~ '^[A-Za-z0-9 ]{1,11}$' then
    raise exception 'SMS başlığı en çok 11 karakter olmalı, yalnızca harf (Türkçe karakter olmadan), rakam ve boşluk içermeli' using errcode = 'invalid_parameter_value';
  elsif new.key = 'outbox.site_url' and v <> '' and (v !~ '^https://[A-Za-z0-9.-]+(:[0-9]{2,5})?$' or length(v) > 120) then
    raise exception 'Site adresi https:// ile başlamalı, sonunda / olmamalı (örn. https://www.arabamabak.com)' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
create trigger settings_check_outbox_sender before insert or update on core.settings
  for each row execute function core.check_outbox_sender_setting();
revoke all on function core.check_outbox_sender_setting() from public, anon, authenticated;

-- ============================================================ 3) Yönetici işlevleri
-- Hangi sağlayıcının hangi anahtarlara ihtiyacı var (sunucu ve ekran aynı listeyi kullanır)
create or replace function core._provider_keys(p_provider text) returns text[]
language sql immutable set search_path = pg_temp as $$
  select case p_provider when 'resend' then array['resend.api_key']
                         when 'iletimerkezi' then array['iletimerkezi.key', 'iletimerkezi.hash']
                         else array[]::text[] end
$$;
revoke all on function core._provider_keys(text) from public, anon, authenticated;

create or replace function api.admin_provider_overview() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'can_edit_secrets', core.has_permission('settings', 'edit'),
    'secrets', coalesce((select jsonb_agg(jsonb_build_object(
        'key', k.key, 'provider', k.provider, 'label', k.label,
        'defined', s.key is not null, 'updated_at', s.updated_at) order by k.ord)
      from (values ('resend.api_key', 'resend', 'Resend API anahtarı', 1),
                   ('iletimerkezi.key', 'iletimerkezi', 'İleti Merkezi API anahtarı (key)', 2),
                   ('iletimerkezi.hash', 'iletimerkezi', 'İleti Merkezi gizli anahtarı (hash)', 3)) k(key, provider, label, ord)
      left join core.provider_secrets s on s.key = k.key), '[]'::jsonb),
    'settings', (select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from core.settings
                  where key in ('outbox.enabled', 'outbox.provider_email', 'outbox.provider_sms', 'outbox.email_from',
                                'outbox.email_from_name', 'outbox.sms_sender', 'outbox.site_url')));
end $$;

create or replace function api.admin_set_provider_secret(p_key text, p_value text) returns void
language plpgsql security definer set search_path = core, extensions, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Sağlayıcı anahtarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_key not in ('resend.api_key', 'iletimerkezi.key', 'iletimerkezi.hash')
     or coalesce(length(trim(p_value)), 0) < 8 or length(trim(p_value)) > 300 or p_value ~ '[\r\n]' then
    raise exception 'Anahtar adı ya da değer geçersiz (en az 8 karakter, tek satır)' using errcode = 'invalid_parameter_value';
  end if;
  insert into core.provider_secrets (key, value_enc, updated_by)
  values (p_key, pgp_sym_encrypt(trim(p_value), core._pii_key()), auth.uid())
  on conflict (key) do update set value_enc = excluded.value_enc, updated_at = now(), updated_by = auth.uid();
  perform core.write_audit('outbox.secret_set', 'provider_secrets', p_key);     -- değer kayda yazılmaz
end $$;

create or replace function api.admin_clear_provider_secret(p_key text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Sağlayıcı anahtarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  delete from core.provider_secrets where key = p_key;
  perform core.write_audit('outbox.secret_clear', 'provider_secrets', p_key);
end $$;

-- Deneme mesajı: kuyruğa 'test' türünde bir satır bırakır; sunucu işi gönderince sonucu kuyruk ekranında görünür.
-- Kuyruk açık ve sağlayıcı seçili değilse gönderilmez (sonuçta 'will_send' false döner).
create or replace function api.admin_outbox_test(p_channel text, p_to text) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_to text := nullif(trim(p_to), ''); v_id bigint; v_prov text; v_will boolean;
begin
  if not core.has_permission('general', 'edit') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_channel not in ('email', 'sms') then
    raise exception 'Kanal geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_to is null then raise exception 'Alıcı boş olamaz' using errcode = 'invalid_parameter_value'; end if;
  if p_channel = 'email' then
    v_to := lower(v_to);
    if v_to !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_to) > 160 then
      raise exception 'E-posta adresi geçersiz' using errcode = 'invalid_parameter_value';
    end if;
  else
    v_to := core.normalize_phone(v_to);
    if v_to is null then raise exception 'Telefon numarası geçersiz (05XX XXX XX XX)' using errcode = 'invalid_parameter_value'; end if;
  end if;
  if (select count(*) from core.outbox where kind = 'test' and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'Saatte en çok 10 deneme mesajı gönderilebilir' using errcode = 'invalid_parameter_value';
  end if;
  insert into core.outbox (channel, user_id, to_address, kind, subject, body, link, dedupe_key)
  values (p_channel, null, v_to, 'test', 'arabamabak.com deneme mesajı',
          'Bu bir deneme mesajıdır. Bunu alıyorsan ' || case p_channel when 'email' then 'e-posta' else 'SMS' end ||
          ' bağlantısı çalışıyor. (' || to_char(now() at time zone 'Europe/Istanbul', 'DD.MM.YYYY HH24:MI:SS') || ')',
          null, 'test:' || gen_random_uuid()::text)
  returning id into v_id;
  select coalesce(value #>> '{}', 'none') into v_prov from core.settings where key = 'outbox.provider_' || p_channel;
  v_will := core._outbox_on() and coalesce(v_prov, 'none') <> 'none';
  perform core.write_audit('outbox.test', 'outbox', v_id::text, null, jsonb_build_object('channel', p_channel));
  return jsonb_build_object('id', v_id, 'will_send', v_will, 'provider', coalesce(v_prov, 'none'), 'enabled', core._outbox_on());
end $$;

-- Durum: 0046'daki işlev, sunucunun son çalışması ve anahtarların tanımlı olup olmadığı ile genişler
create or replace function api.admin_outbox_status() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_pe text; v_ps text;
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select value #>> '{}' into v_pe from core.settings where key = 'outbox.provider_email';
  select value #>> '{}' into v_ps from core.settings where key = 'outbox.provider_sms';
  return jsonb_build_object(
    'enabled', core._outbox_on(),
    'provider_email', v_pe,
    'provider_sms',   v_ps,
    'pending_email', (select count(*) from core.outbox where status in ('pending', 'sending') and channel = 'email'),
    'pending_sms',   (select count(*) from core.outbox where status in ('pending', 'sending') and channel = 'sms'),
    'failed',        (select count(*) from core.outbox where status = 'failed'),
    'oldest_pending', (select min(created_at) from core.outbox where status in ('pending', 'sending')),
    'keys_email', (select bool_and(exists (select 1 from core.provider_secrets s where s.key = k)) from unnest(core._provider_keys(v_pe)) k),
    'keys_sms',   (select bool_and(exists (select 1 from core.provider_secrets s where s.key = k)) from unnest(core._provider_keys(v_ps)) k),
    'last_run', (select jsonb_build_object('at', at, 'ok', ok, 'detail', detail) from core.job_log
                  where job = 'outbox_send' order by at desc, id desc limit 1));
end $$;

-- ============================================================ 4) Sunucu (service_role) işlevleri
-- Gönderen sunucu işinin bir kanal için ihtiyacı olan her şey: sağlayıcı adı, çözülmüş anahtarlar, gönderici ayarları.
-- Anahtarlar yalnızca bu işlevle ve yalnızca service_role ile okunur; tarayıcıya ve admin ekranına hiç gitmez.
create or replace function api.outbox_config(p_channel text) returns jsonb
language plpgsql security definer set search_path = core, extensions, pg_temp as $$
declare v_prov text; v_keys text[]; v_secrets jsonb := '{}'::jsonb; k text; v text;
begin
  if p_channel not in ('email', 'sms') then
    raise exception 'Kanal geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not core._outbox_on() then return jsonb_build_object('provider', 'none', 'enabled', false); end if;
  select coalesce(value #>> '{}', 'none') into v_prov from core.settings where key = 'outbox.provider_' || p_channel;
  v_prov := coalesce(v_prov, 'none');
  if v_prov = 'none' then return jsonb_build_object('provider', 'none', 'enabled', true); end if;
  v_keys := core._provider_keys(v_prov);
  foreach k in array v_keys loop
    select pgp_sym_decrypt(value_enc, core._pii_key()) into v from core.provider_secrets where key = k;
    if v is not null then v_secrets := v_secrets || jsonb_build_object(k, v); end if;
  end loop;
  return jsonb_build_object(
    'provider', v_prov, 'enabled', true, 'secrets', v_secrets,
    'email_from',      (select value #>> '{}' from core.settings where key = 'outbox.email_from'),
    'email_from_name', (select value #>> '{}' from core.settings where key = 'outbox.email_from_name'),
    'sms_sender',      (select value #>> '{}' from core.settings where key = 'outbox.sms_sender'),
    'site_url',        (select value #>> '{}' from core.settings where key = 'outbox.site_url'));
end $$;

-- Sunucunun durum bildirimi. Kayıt şişmesin diye: başarıda yalnızca "hata sonrası düzeldi" yazılır,
-- hatada aynı hata saatte bir kez yazılır. Son kaydı hata olan iş panelde kırmızı uyarı verir (api.admin_health).
create or replace function api.outbox_report(p_ok boolean, p_detail jsonb default null) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare l core.job_log;
begin
  select * into l from core.job_log where job = 'outbox_send' order by at desc, id desc limit 1;
  if p_ok then
    if found and not l.ok then
      insert into core.job_log (job, ok, detail) values ('outbox_send', true, jsonb_build_object('recovered', true));
    end if;
  else
    if found and not l.ok and l.at > now() - interval '1 hour'
       and (l.detail #>> '{error}') is not distinct from (p_detail #>> '{error}') then
      return;
    end if;
    insert into core.job_log (job, ok, detail) values ('outbox_send', false,
      case when p_detail is null then '{}'::jsonb
           when length(p_detail::text) > 2000 then jsonb_build_object('error', left(coalesce(p_detail #>> '{error}', p_detail::text), 500))
           else p_detail end);
  end if;
end $$;

-- ============================================================ 5) Yetkiler
revoke all on function api.admin_provider_overview(), api.admin_set_provider_secret(text, text), api.admin_clear_provider_secret(text),
  api.admin_outbox_test(text, text), api.admin_outbox_status() from public, anon, authenticated;
grant execute on function api.admin_provider_overview(), api.admin_set_provider_secret(text, text), api.admin_clear_provider_secret(text),
  api.admin_outbox_test(text, text), api.admin_outbox_status() to authenticated;
revoke all on function api.outbox_config(text), api.outbox_report(boolean, jsonb) from public, anon, authenticated;
grant execute on function api.outbox_config(text), api.outbox_report(boolean, jsonb) to service_role;
