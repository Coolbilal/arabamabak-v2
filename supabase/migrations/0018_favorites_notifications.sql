-- =====================================================================
-- 0018 FAVORİ İLAN, FAVORİ ARAMA, BİLDİRİMLER
--  * Favori ilan: giriş yapmış üye ekler/çıkarır (limit: favorites.max_listings=100)
--  * Favori arama: ilan listesi süzgeçleri kaydedilir (limit: favorites.max_searches=10)
--  * Bildirim (uygulama içi zil): istemci YAZAMAZ, yalnızca sunucu üretir; üye okur ve okundu işaretler
--    - Favori ilanın fiyatı düştü
--    - Favori ücretsiz ilan açık artırmaya çıktı
--    - Favori ilanın açık artırması başlamadan N dakika önce (notify.auction_soon_minutes=10)
--  * Aynı olay için aynı üyeye ikinci bildirim gitmez (tekil anahtar).
-- E-posta ve SMS bildirimi sağlayıcı seçilince eklenecek.
-- =====================================================================

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('favorites.max_listings',        '100', 'number', 'general', false, 'Bir üyenin en çok kaç favori ilanı olabilir'),
  ('favorites.max_searches',        '10',  'number', 'general', false, 'Bir üyenin en çok kaç favori araması olabilir'),
  ('notify.auction_soon_minutes',   '10',  'number', 'general', false, 'Favori ilanın açık artırması başlamadan kaç dakika önce bildirim gider'),
  ('notify.retention_days',         '90',  'number', 'general', false, 'Okunmuş bildirimler kaç gün sonra silinir')
on conflict (key) do nothing;

create table core.favorites (
  user_id     uuid not null references core.profiles(id) on delete cascade,
  listing_id  uuid not null references auction.listings(id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (user_id, listing_id)
);
create index favorites_listing_idx on core.favorites (listing_id);

create table core.saved_searches (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references core.profiles(id) on delete cascade,
  name        text not null check (length(name) between 1 and 60),
  filters     jsonb not null check (jsonb_typeof(filters) = 'object'),
  created_at  timestamptz not null default now()
);
create index saved_searches_user_idx on core.saved_searches (user_id, created_at desc);

create table core.notifications (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references core.profiles(id) on delete cascade,
  kind        text not null,
  title       text not null,
  body        text,
  link        text,
  dedupe_key  text not null,
  created_at  timestamptz not null default now(),
  read_at     timestamptz,
  unique (user_id, dedupe_key)
);
create index notifications_user_idx on core.notifications (user_id, created_at desc);

-- Tablolara istemci erişimi YOK: yalnızca aşağıdaki api işlevleri (security definer)
alter table core.favorites      enable row level security;
alter table core.saved_searches enable row level security;
alter table core.notifications  enable row level security;
revoke all on core.favorites, core.saved_searches, core.notifications from public, anon, authenticated;

-- Bildirim üretici (yalnızca sunucu içinden)
create or replace function core.notify(p_user uuid, p_kind text, p_title text, p_body text, p_link text, p_key text) returns void
language sql security definer set search_path = core, pg_temp as $$
  insert into core.notifications (user_id, kind, title, body, link, dedupe_key)
  values (p_user, p_kind, p_title, p_body, p_link, p_key)
  on conflict (user_id, dedupe_key) do nothing
$$;
revoke all on function core.notify(uuid, text, text, text, text, text) from public, anon, authenticated;

-- İlan değişince favorileyenlere haber ver: fiyat düşüşü, ücretsiz ilanın açık artırmaya çıkması
create or replace function auction.notify_listing_change() returns trigger
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare f record; v_link text;
begin
  if new.status <> 'live' then return new; end if;
  if new.price is not null and old.price is not null and new.price < old.price then
    for f in select user_id from core.favorites where listing_id = new.id and user_id <> new.owner_id loop
      perform core.notify(f.user_id, 'price_drop', 'Favori ilanının fiyatı düştü',
        coalesce(new.title, 'İlan') || ': ' || to_char(old.price, 'FM999G999G999') || ' TL → ' || to_char(new.price, 'FM999G999G999') || ' TL',
        '/' || case when new.kind = 'auction' then 'acik-artirma/' else 'ilan/' end || new.id::text,
        'price:' || new.id::text || ':' || new.price::text);
    end loop;
  end if;
  if old.kind = 'free' and new.kind = 'auction' then
    for f in select user_id from core.favorites where listing_id = new.id and user_id <> new.owner_id loop
      perform core.notify(f.user_id, 'went_auction', 'Favori ilanın açık artırmaya çıktı', coalesce(new.title, 'İlan'),
        '/acik-artirma/' || new.id::text, 'auction:' || new.id::text);
    end loop;
  end if;
  return new;
end $$;
create trigger listings_notify_change after update of price, kind on auction.listings
  for each row execute function auction.notify_listing_change();

-- Her dakika: başlamasına N dakika kalan açık artırmaları favorileyenlere haber ver
create or replace function core.cron_notify_soon() returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare v_min int := coalesce((core.get_setting('notify.auction_soon_minutes') #>> '{}')::int, 10);
begin
  insert into core.notifications (user_id, kind, title, body, link, dedupe_key)
  select f.user_id, 'auction_soon', 'Favori ilanının açık artırması yakında başlıyor',
         coalesce(l.title, 'İlan') || ' ' || v_min || ' dakika içinde başlıyor.',
         '/acik-artirma/' || l.id::text, 'soon:' || a.id::text
    from auction.auctions a
    join auction.listings l on l.id = a.listing_id
    join core.favorites f on f.listing_id = l.id
   where a.status = 'scheduled' and a.starts_at > now() and a.starts_at <= now() + make_interval(mins => v_min)
     and f.user_id <> l.owner_id
  on conflict (user_id, dedupe_key) do nothing;
exception when others then
  insert into core.job_log (job, ok, detail) values ('notify_soon', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

create or replace function core.cron_notify_cleanup() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_days int := coalesce((core.get_setting('notify.retention_days') #>> '{}')::int, 90);
begin
  delete from core.notifications where read_at is not null and read_at < now() - make_interval(days => v_days);
exception when others then
  insert into core.job_log (job, ok, detail) values ('notify_cleanup', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;
revoke all on function core.cron_notify_soon(), core.cron_notify_cleanup() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.unschedule(jobid) from cron.job where jobname in ('ab_notify_soon', 'ab_notify_cleanup');
    perform cron.schedule('ab_notify_soon',    '* * * * *', 'select core.cron_notify_soon()');
    perform cron.schedule('ab_notify_cleanup', '40 0 * * *', 'select core.cron_notify_cleanup()');
  end if;
end $$;

-- ---------- Üye işlevleri ----------
create or replace function api.add_favorite(p_listing uuid) returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare l auction.listings; v_max int := coalesce((core.get_setting('favorites.max_listings') #>> '{}')::int, 100);
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into l from auction.listings where id = p_listing;
  if not found or l.status <> 'live' then raise exception 'İlan bulunamadı' using errcode = 'no_data_found'; end if;
  if l.owner_id = auth.uid() then raise exception 'Kendi ilanını favoriye ekleyemezsin' using errcode = 'invalid_parameter_value'; end if;
  perform pg_advisory_xact_lock(hashtext('fav:' || auth.uid()::text));
  if exists (select 1 from core.favorites where user_id = auth.uid() and listing_id = p_listing) then return; end if;
  if (select count(*) from core.favorites where user_id = auth.uid()) >= v_max then
    raise exception 'En çok % favori ilanın olabilir', v_max using errcode = 'check_violation';
  end if;
  insert into core.favorites (user_id, listing_id) values (auth.uid(), p_listing);
end $$;

create or replace function api.remove_favorite(p_listing uuid) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  delete from core.favorites where user_id = auth.uid() and listing_id = p_listing;
end $$;

-- Üyenin favori ilan numaraları (kalp simgesini boyamak için)
create or replace function api.my_favorite_ids() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(listing_id), '[]'::jsonb) from core.favorites where user_id = auth.uid()
$$;

create or replace function api.my_favorites()
returns table (id uuid, listing_no bigint, public_code text, kind text, status text, title text, price numeric,
               city text, brand text, model text, model_year smallint, km int, cover_photo text,
               auction_starts_at timestamptz, added_at timestamptz)
language sql stable security definer set search_path = core, auction, pg_temp as $$
  select l.id, l.listing_no, l.public_code, l.kind::text, l.status::text, l.title, l.price, c.name, b.name, m.name, v.model_year, v.km,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select a.starts_at from auction.auctions a where a.listing_id = l.id and a.status = 'scheduled' order by a.starts_at limit 1),
         f.created_at
    from core.favorites f
    join auction.listings l on l.id = f.listing_id
    left join core.cities c on c.id = l.city_id
    left join auction.vehicles v on v.listing_id = l.id
    left join core.brands b on b.id = v.brand_id
    left join core.models m on m.id = v.model_id
   where f.user_id = auth.uid()
   order by f.created_at desc
$$;

-- Favori arama: yalnızca bilinen süzgeç anahtarları, kısa değerler
create or replace function api.save_search(p_name text, p_filters jsonb) returns uuid
language plpgsql security definer set search_path = core, pg_temp as $$
declare k text; v jsonb; v_id uuid; v_max int := coalesce((core.get_setting('favorites.max_searches') #>> '{}')::int, 10);
  v_ok text[] := array['tur','sinif','il','marka','model','yil_min','yil_max','km_max','fiyat_min','fiyat_max','sirala'];
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if coalesce(length(trim(p_name)), 0) not between 1 and 60 then raise exception 'Arama adı 1-60 karakter olmalı' using errcode = 'invalid_parameter_value'; end if;
  if p_filters is null or jsonb_typeof(p_filters) <> 'object' or p_filters = '{}'::jsonb then
    raise exception 'Kaydedilecek süzgeç yok' using errcode = 'invalid_parameter_value';
  end if;
  for k, v in select * from jsonb_each(p_filters) loop
    if not (k = any (v_ok)) or jsonb_typeof(v) <> 'string' or length(v #>> '{}') > 40 then
      raise exception 'Geçersiz süzgeç: %', k using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  perform pg_advisory_xact_lock(hashtext('search:' || auth.uid()::text));
  if (select count(*) from core.saved_searches where user_id = auth.uid()) >= v_max then
    raise exception 'En çok % favori aramanın olabilir', v_max using errcode = 'check_violation';
  end if;
  insert into core.saved_searches (user_id, name, filters) values (auth.uid(), trim(p_name), p_filters) returning id into v_id;
  return v_id;
end $$;

create or replace function api.delete_saved_search(p_id uuid) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  delete from core.saved_searches where id = p_id and user_id = auth.uid();
end $$;

create or replace function api.my_saved_searches() returns table (id uuid, name text, filters jsonb, created_at timestamptz)
language sql stable security definer set search_path = core, pg_temp as $$
  select s.id, s.name, s.filters, s.created_at from core.saved_searches s where s.user_id = auth.uid() order by s.created_at desc
$$;

-- Bildirimler
create or replace function api.my_notifications(p_limit int default 30)
returns table (id bigint, kind text, title text, body text, link text, created_at timestamptz, read_at timestamptz)
language sql stable security definer set search_path = core, pg_temp as $$
  select n.id, n.kind, n.title, n.body, n.link, n.created_at, n.read_at
    from core.notifications n where n.user_id = auth.uid() order by n.created_at desc, n.id desc limit least(greatest(coalesce(p_limit, 30), 1), 100)
$$;

create or replace function api.unread_notification_count() returns int
language sql stable security definer set search_path = core, pg_temp as $$
  select count(*)::int from core.notifications where user_id = auth.uid() and read_at is null
$$;

-- p_ids boşsa hepsi okundu olur; döner: işaretlenen sayı
create or replace function api.mark_notifications_read(p_ids bigint[] default null) returns int
language plpgsql security definer set search_path = core, pg_temp as $$
declare n int;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  update core.notifications set read_at = now()
   where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------- Erişim: yalnızca giriş yapmış üye ----------
revoke all on function api.add_favorite(uuid), api.remove_favorite(uuid), api.my_favorite_ids(), api.my_favorites(),
  api.save_search(text, jsonb), api.delete_saved_search(uuid), api.my_saved_searches(),
  api.my_notifications(int), api.unread_notification_count(), api.mark_notifications_read(bigint[]) from public, anon;
grant execute on function api.add_favorite(uuid), api.remove_favorite(uuid), api.my_favorite_ids(), api.my_favorites(),
  api.save_search(text, jsonb), api.delete_saved_search(uuid), api.my_saved_searches(),
  api.my_notifications(int), api.unread_notification_count(), api.mark_notifications_read(bigint[]) to authenticated;
