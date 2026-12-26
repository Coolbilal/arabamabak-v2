-- =====================================================================
-- 0053 Reklam alanları
--
-- KULLANICI KARARLARI (26 Aralık):
--  * Alanlar sabit 5 tane (admin açıp kapatır, yenisini uyduramaz): top, home_mid, list_inline, detail_side, detail_bottom.
--  * Reklam yönetimi AYRI yetki alanı: 'ads' (pazarlamacıya yalnızca bu verilebilir).
--  * Yalnızca tıklama sayısı (gösterim sayısı YOK: her sayfa açılışında veritabanına yazmamak için).
--  * Reklam yasak yerler (sayfa kodunda): canlı açık artırma kutusunun yakını, hesap/cüzdan/ilan ver/giriş/üye ol/
--    ekspertiz/güvence sayfaları, yönetim ve vale/bayi panelleri.
--  * Boş alan hiç görünmez. "Reklam" etiketi zorunlu (sayfa kodunda sabit).
--  * Reklam adresi yalnızca https://; görsel PNG/JPEG/WebP (SVG yok), en çok 500 KB.
--
-- İki parça: PARÇA 1 yalnızca enum değeridir (ayrı uygulanır), PARÇA 2 geri kalan her şey.
-- =====================================================================

-- ===== PARÇA 1 =====
alter type core.permission_area add value if not exists 'ads';

-- ===== PARÇA 2 =====
create schema if not exists ads;

create table ads.slots (
  code       text primary key check (code ~ '^[a-z][a-z0-9_]{1,29}$'),
  name       text not null,
  location   text not null,
  desktop_w  int  not null,
  desktop_h  int  not null,
  mobile_w   int  not null,
  mobile_h   int  not null,
  is_active  boolean not null default true,
  sort       int  not null default 100
);

create table ads.ads (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (length(btrim(name)) between 2 and 80),
  desktop_path text not null check (desktop_path ~ '^ad-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp)$'),
  mobile_path  text check (mobile_path is null or mobile_path ~ '^ad-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp)$'),
  target_url   text not null check (length(target_url) <= 500 and target_url ~ '^https://[^\s<>"]{4,}$'),
  starts_at    timestamptz,
  ends_at      timestamptz,
  is_active    boolean not null default true,
  weight       int not null default 1 check (weight between 1 and 100),
  clicks_total bigint not null default 0,
  created_by   uuid,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table ads.ad_slots (
  ad_id     uuid not null references ads.ads(id) on delete cascade,
  slot_code text not null references ads.slots(code),
  primary key (ad_id, slot_code)
);
create index ad_slots_slot_idx on ads.ad_slots (slot_code);

create table ads.daily_clicks (
  ad_id  uuid not null references ads.ads(id) on delete cascade,
  day    date not null,
  clicks int  not null default 0,
  primary key (ad_id, day)
);

-- Tıklama şişirmeye karşı dakikalık sayaç (yalnızca sınır için; eski satırlar kendiliğinden silinir)
create table ads.click_minute (
  ad_id  uuid not null references ads.ads(id) on delete cascade,
  minute timestamptz not null,
  n      int not null default 0,
  primary key (ad_id, minute)
);

alter table ads.slots        enable row level security;
alter table ads.ads          enable row level security;
alter table ads.ad_slots     enable row level security;
alter table ads.daily_clicks enable row level security;
alter table ads.click_minute enable row level security;

insert into ads.slots (code, name, location, desktop_w, desktop_h, mobile_w, mobile_h, sort) values
  ('top',           'Menü üstü',                'Anasayfa, ilan listesi, kategoriler ve bilgi sayfalarında üst menünün üstü', 970, 90, 358, 60, 10),
  ('home_mid',      'Anasayfa ortası',          'Anasayfada Premium Vitrin ile ilan tabloları arası',                        970, 90, 358, 60, 20),
  ('list_inline',   'İlan listesi içi',         'İlan listesinde 6. satırdan sonra',                                         970, 90, 358, 60, 30),
  ('detail_side',   'İlan detayı: bilgi kutusu','Yalnızca ücretsiz ilanın detayında, araç bilgilerinin altı',                300, 250, 300, 250, 40),
  ('detail_bottom', 'İlan detayı: alt',         'Ücretsiz ve açık artırma ilanı detayında, sayfanın en altı',                728, 90, 320, 100, 50);

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('ads.max_clicks_per_minute', '120', 'number', 'ads', false,
   'Bir reklam için dakikada en çok sayılan tıklama (şişirmeye karşı; sınırı aşan tıklama yine yönlendirir ama sayılmaz)')
on conflict (key) do nothing;

-- ---------- İç yardımcı ----------
create or replace function ads._need(p_level core.permission_level) returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.has_permission('ads', p_level) then
    raise exception 'Bu işlem için yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;

-- ---------- Herkese açık: bir alanın aktif reklamları (adres YOK; tıklama /r/<id> üzerinden) ----------
create or replace function api.get_ads(p_slot text) returns jsonb
language sql stable security definer set search_path = ads, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'name', a.name, 'desktop', a.desktop_path, 'mobile', a.mobile_path, 'weight', a.weight,
      'dw', s.desktop_w, 'dh', s.desktop_h, 'mw', s.mobile_w, 'mh', s.mobile_h)
    order by a.created_at), '[]'::jsonb)
  from ads.slots s
  join ads.ad_slots x on x.slot_code = s.code
  join ads.ads a on a.id = x.ad_id
  where s.code = p_slot and s.is_active and a.is_active
    and (a.starts_at is null or a.starts_at <= now())
    and (a.ends_at is null or a.ends_at > now())
$$;

-- Herkese açık: tıklama. Adresi döndürür (site yönlendirir); aktif değilse null.
create or replace function api.ad_click(p_id uuid) returns text
language plpgsql security definer set search_path = ads, core, pg_temp as $$
declare
  v_url text; v_limit int; v_n int; v_min timestamptz := date_trunc('minute', now());
begin
  select a.target_url into v_url
  from ads.ads a
  where a.id = p_id and a.is_active
    and (a.starts_at is null or a.starts_at <= now())
    and (a.ends_at is null or a.ends_at > now())
    and exists (select 1 from ads.ad_slots x join ads.slots s on s.code = x.slot_code where x.ad_id = a.id and s.is_active);
  if v_url is null then
    return null;
  end if;
  select coalesce((select (value #>> '{}')::int from core.settings where key = 'ads.max_clicks_per_minute'), 120) into v_limit;
  insert into ads.click_minute (ad_id, minute, n) values (p_id, v_min, 1)
    on conflict (ad_id, minute) do update set n = ads.click_minute.n + 1
    returning n into v_n;
  if v_n <= v_limit then
    update ads.ads set clicks_total = clicks_total + 1 where id = p_id;
    insert into ads.daily_clicks (ad_id, day, clicks) values (p_id, (now() at time zone 'Europe/Istanbul')::date, 1)
      on conflict (ad_id, day) do update set clicks = ads.daily_clicks.clicks + 1;
  end if;
  if random() < 0.02 then
    delete from ads.click_minute where minute < now() - interval '2 hours';
  end if;
  return v_url;
end $$;

-- ---------- Yönetici ----------
create or replace function api.admin_ad_slots() returns jsonb
language plpgsql stable security definer set search_path = ads, core, pg_temp as $$
begin
  perform ads._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'code', s.code, 'name', s.name, 'location', s.location,
      'desktop_w', s.desktop_w, 'desktop_h', s.desktop_h, 'mobile_w', s.mobile_w, 'mobile_h', s.mobile_h,
      'is_active', s.is_active,
      'total_ads', (select count(*) from ads.ad_slots x where x.slot_code = s.code),
      'running_ads', (select count(*) from ads.ad_slots x join ads.ads a on a.id = x.ad_id
                       where x.slot_code = s.code and a.is_active
                         and (a.starts_at is null or a.starts_at <= now()) and (a.ends_at is null or a.ends_at > now()))
    ) order by s.sort) from ads.slots s), '[]'::jsonb);
end $$;

create or replace function api.admin_set_ad_slot(p_code text, p_active boolean) returns void
language plpgsql security definer set search_path = ads, core, pg_temp as $$
declare v_old boolean;
begin
  perform ads._need('edit');
  select is_active into v_old from ads.slots where code = p_code for update;
  if not found then
    raise exception 'Reklam alanı bulunamadı' using errcode = 'no_data_found';
  end if;
  update ads.slots set is_active = coalesce(p_active, true) where code = p_code;
  perform core.write_audit('ads.slot', 'ad_slot', p_code, jsonb_build_object('is_active', v_old), jsonb_build_object('is_active', coalesce(p_active, true)));
end $$;

create or replace function api.admin_ads() returns jsonb
language plpgsql stable security definer set search_path = ads, core, pg_temp as $$
declare v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  perform ads._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', a.id, 'name', a.name, 'desktop_path', a.desktop_path, 'mobile_path', a.mobile_path,
      'target_url', a.target_url, 'starts_at', a.starts_at, 'ends_at', a.ends_at, 'is_active', a.is_active,
      'weight', a.weight, 'clicks_total', a.clicks_total,
      'clicks_today', coalesce((select c.clicks from ads.daily_clicks c where c.ad_id = a.id and c.day = v_today), 0),
      'clicks_7d', coalesce((select sum(c.clicks) from ads.daily_clicks c where c.ad_id = a.id and c.day > v_today - 7), 0),
      'slots', coalesce((select jsonb_agg(x.slot_code order by x.slot_code) from ads.ad_slots x where x.ad_id = a.id), '[]'::jsonb),
      'status', case
          when not a.is_active then 'off'
          when a.starts_at is not null and a.starts_at > now() then 'scheduled'
          when a.ends_at is not null and a.ends_at <= now() then 'ended'
          else 'running' end,
      'created_at', a.created_at
    ) order by a.created_at desc) from ads.ads a), '[]'::jsonb);
end $$;

create or replace function api.admin_save_ad(
  p_id uuid, p_name text, p_desktop text, p_mobile text, p_url text,
  p_starts timestamptz, p_ends timestamptz, p_active boolean, p_weight int, p_slots text[]
) returns uuid
language plpgsql security definer set search_path = ads, core, pg_temp as $$
declare v_id uuid; v_old jsonb; v_bad text; v_mobile text := nullif(btrim(coalesce(p_mobile, '')), '');
begin
  perform ads._need('edit');
  if p_slots is null or cardinality(p_slots) = 0 then
    raise exception 'En az bir reklam alanı seçilmeli' using errcode = 'invalid_parameter_value';
  end if;
  select string_agg(x, ', ') into v_bad from unnest(p_slots) x where x not in (select code from ads.slots);
  if v_bad is not null then
    raise exception 'Bilinmeyen reklam alanı: %', v_bad using errcode = 'invalid_parameter_value';
  end if;
  if p_ends is not null and p_starts is not null and p_ends <= p_starts then
    raise exception 'Bitiş zamanı başlangıçtan sonra olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_id is null then
    insert into ads.ads (name, desktop_path, mobile_path, target_url, starts_at, ends_at, is_active, weight, created_by)
    values (btrim(p_name), btrim(p_desktop), v_mobile, btrim(p_url), p_starts, p_ends, coalesce(p_active, true), coalesce(p_weight, 1), auth.uid())
    returning id into v_id;
    perform core.write_audit('ads.create', 'ad', v_id::text, null,
      jsonb_build_object('name', btrim(p_name), 'slots', to_jsonb(p_slots), 'url', btrim(p_url)));
  else
    select jsonb_build_object('name', name, 'url', target_url, 'active', is_active, 'starts_at', starts_at, 'ends_at', ends_at)
      into v_old from ads.ads where id = p_id for update;
    if v_old is null then
      raise exception 'Reklam bulunamadı' using errcode = 'no_data_found';
    end if;
    update ads.ads set name = btrim(p_name), desktop_path = btrim(p_desktop), mobile_path = v_mobile, target_url = btrim(p_url),
           starts_at = p_starts, ends_at = p_ends, is_active = coalesce(p_active, true), weight = coalesce(p_weight, 1), updated_at = now()
     where id = p_id;
    v_id := p_id;
    perform core.write_audit('ads.update', 'ad', v_id::text, v_old,
      jsonb_build_object('name', btrim(p_name), 'url', btrim(p_url), 'active', coalesce(p_active, true), 'starts_at', p_starts, 'ends_at', p_ends, 'slots', to_jsonb(p_slots)));
  end if;
  delete from ads.ad_slots where ad_id = v_id and slot_code <> all (p_slots);
  insert into ads.ad_slots (ad_id, slot_code) select v_id, x from unnest(p_slots) x group by x on conflict do nothing;
  return v_id;
end $$;

create or replace function api.admin_set_ad_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = ads, core, pg_temp as $$
declare v_old boolean;
begin
  perform ads._need('edit');
  select is_active into v_old from ads.ads where id = p_id for update;
  if not found then
    raise exception 'Reklam bulunamadı' using errcode = 'no_data_found';
  end if;
  update ads.ads set is_active = coalesce(p_active, true), updated_at = now() where id = p_id;
  perform core.write_audit('ads.active', 'ad', p_id::text, jsonb_build_object('is_active', v_old), jsonb_build_object('is_active', coalesce(p_active, true)));
end $$;

create or replace function api.admin_ad_clicks(p_id uuid, p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = ads, core, pg_temp as $$
declare v_days int := least(greatest(coalesce(p_days, 30), 1), 365); v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  perform ads._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object('day', d::date, 'clicks',
            coalesce((select c.clicks from ads.daily_clicks c where c.ad_id = p_id and c.day = d::date), 0)) order by d)
          from generate_series(v_today - (v_days - 1), v_today, interval '1 day') d), '[]'::jsonb);
end $$;

-- ---------- Reklam görselleri (herkese açık okunur; yalnızca reklam yetkilisi yükler) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ad-images', 'ad-images', true, 512000, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create policy ad_images_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'ad-images'
              and core.has_permission('ads', 'edit')
              and name ~ '^ad-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp)$');

-- ---------- Erişim ----------
revoke all on function ads._need(core.permission_level) from public, anon, authenticated;
revoke all on function
  api.get_ads(text), api.ad_click(uuid), api.admin_ad_slots(), api.admin_set_ad_slot(text, boolean), api.admin_ads(),
  api.admin_save_ad(uuid, text, text, text, text, timestamptz, timestamptz, boolean, int, text[]),
  api.admin_set_ad_active(uuid, boolean), api.admin_ad_clicks(uuid, int)
  from public, anon, authenticated;
grant execute on function api.get_ads(text), api.ad_click(uuid) to anon, authenticated;
grant execute on function
  api.admin_ad_slots(), api.admin_set_ad_slot(text, boolean), api.admin_ads(),
  api.admin_save_ad(uuid, text, text, text, text, timestamptz, timestamptz, boolean, int, text[]),
  api.admin_set_ad_active(uuid, boolean), api.admin_ad_clicks(uuid, int)
  to authenticated;
