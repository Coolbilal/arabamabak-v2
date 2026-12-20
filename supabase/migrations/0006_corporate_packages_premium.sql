-- =====================================================================
-- 0006 KURUMSAL ÜYELİK, PAKETLER, PREMİUM İLAN
-- Onaylı kararlar:
--  * Kurumsal hesap TEK kişidir (yetkili). Başvuru: firma adı, kısa ad, vergi dairesi ve no, yetkili T.C. (şifreli),
--    vergi levhası ve EİDS yetki belgesi. Admin belgeleri inceleyip onaylar; onaylanınca hesap "kurumsal" olur.
--  * Teklif listesinde kurumsal üye firma kısa adıyla görünür.
--  * Paket (üç adet, admin tanımlar): fiyat, süre (ay), aylık ücretsiz ilan, aylık ücretsiz açık artırma ilanı,
--    aylık premium hakkı. Aylık sayaçlar takvim ayına göredir (Türkiye saati) ve yıllık ücretsiz ilan hakkından ayrıdır.
--  * Kurumsal üyenin yıllık ücretsiz ilan hakkı (adminden): 3.
--  * Premium ilan: anasayfa vitrininde yer alır, rozet görünür, listede üstte sıralanır. Süre ve ücret adminden.
--    Üye cüzdanından öder; paketi olan kurumsal üye önce paket hakkını kullanır.
--  * Aynı kişinin (aynı T.C.) iki hesabı birbirinin ilanına teklif veremez.
--  * T.C. no şifreli saklanır (Vault anahtarı), görüntüleme kaydı tutulur.
-- =====================================================================

-- ---------- T.C. şifreleme anahtarı (Vault): veritabanı içinde üretilir, kimse görmez ----------
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'pii_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'pii_key', 'Kimlik verisi şifreleme anahtarı');
  end if;
end $$;

create or replace function core._pii_key() returns text
language sql stable security definer set search_path = pg_catalog, pg_temp as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'pii_key'
$$;

-- T.C. kimlik no doğrulama algoritması
create or replace function core.valid_tc(p text) returns boolean
language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare d int[]; i int;
begin
  if p is null or p !~ '^[1-9][0-9]{10}$' then return false; end if;
  for i in 1..11 loop d[i] := substr(p, i, 1)::int; end loop;
  if d[10] <> (((d[1] + d[3] + d[5] + d[7] + d[9]) * 7 - (d[2] + d[4] + d[6] + d[8])) % 10 + 10) % 10 then return false; end if;
  if d[11] <> ((d[1] + d[2] + d[3] + d[4] + d[5] + d[6] + d[7] + d[8] + d[9] + d[10]) % 10) then return false; end if;
  return true;
end $$;

-- ---------- Kurumsal profil ----------
create table core.corporate_profiles (
  user_id        uuid primary key references core.profiles(id) on delete cascade,
  company_name   text not null,
  short_name     text not null,
  tax_office     text not null,
  tax_no         text not null check (tax_no ~ '^[0-9]{10}$'),
  rep_name       text not null,
  rep_tc_enc     bytea not null,
  rep_tc_hash    text not null,
  tax_cert_path  text not null,
  eids_auth_path text not null,
  status         text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'suspended')),
  decision_note  text,
  decided_by     uuid references core.profiles(id),
  decided_at     timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create unique index corporate_tax_no_idx on core.corporate_profiles (tax_no) where status in ('pending', 'approved');
create index corporate_tc_hash_idx on core.corporate_profiles (rep_tc_hash);
create trigger corporate_touch before update on core.corporate_profiles
  for each row execute function core.touch_updated_at();

-- Aynı kişi mi? (iki kurumsal hesabın yetkilisi aynı T.C.)
create or replace function core._same_person(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select p_a is not null and p_b is not null and (p_a = p_b or exists (
    select 1 from core.corporate_profiles a join core.corporate_profiles b on a.rep_tc_hash = b.rep_tc_hash
     where a.user_id = p_a and b.user_id = p_b))
$$;

-- ---------- Paketler ----------
create table auction.packages (
  id                       uuid primary key default gen_random_uuid(),
  slot_no                  smallint not null unique check (slot_no between 1 and 3),
  name                     text not null,
  price                    numeric(14,2) not null default 0 check (price >= 0),
  duration_months          int not null default 1 check (duration_months between 1 and 24),
  monthly_free_listings    int not null default 0 check (monthly_free_listings >= 0),
  monthly_auction_listings int not null default 0 check (monthly_auction_listings >= 0),
  monthly_premium          int not null default 0 check (monthly_premium >= 0),
  is_active                boolean not null default false,
  updated_at               timestamptz not null default now()
);
insert into auction.packages (slot_no, name) values (1, 'Paket 1'), (2, 'Paket 2'), (3, 'Paket 3');
create trigger packages_touch before update on auction.packages
  for each row execute function core.touch_updated_at();

create table auction.package_subscriptions (
  id                       uuid primary key default gen_random_uuid(),
  user_id                  uuid not null references core.profiles(id),
  package_id               uuid not null references auction.packages(id),
  package_name             text not null,
  price_paid               numeric(14,2) not null,
  monthly_free_listings    int not null,
  monthly_auction_listings int not null,
  monthly_premium          int not null,
  starts_at                timestamptz not null default now(),
  ends_at                  timestamptz not null,
  fee_journal_id           uuid references finance.journals(id),
  created_at               timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index package_subs_user_idx on auction.package_subscriptions (user_id, ends_at desc);

-- ---------- İlan tablosuna ek alanlar ----------
alter table auction.listings
  add column quota_source   text check (quota_source in ('yearly', 'package')),
  add column package_sub_id uuid references auction.package_subscriptions(id),
  add column premium_until  timestamptz;

create table auction.premium_purchases (
  id         uuid primary key default gen_random_uuid(),
  listing_id uuid not null references auction.listings(id),
  user_id    uuid not null references core.profiles(id),
  source     text not null check (source in ('package', 'paid')),
  days       int not null,
  fee        numeric(14,2) not null default 0,
  journal_id uuid references finance.journals(id),
  starts_at  timestamptz not null,
  ends_at    timestamptz not null,
  created_at timestamptz not null default now()
);
create index premium_purchases_idx on auction.premium_purchases (user_id, created_at desc);
create trigger premium_purchases_append_only before update or delete on auction.premium_purchases
  for each row execute function core.prevent_mutation();

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('premium.duration_days', '7', 'number', 'auction', true, 'Premium ilan süresi (gün)'),
  ('premium.fee',           '0', 'number', 'auction', true, 'Premium ilan ücreti (TL). 0 ise ücretsiz. HENÜZ BELİRLENMEDİ.');
update core.settings set value = '3'::jsonb where key = 'listing.free_year_limit_corporate';

-- ---------- İç yardımcılar ----------
create or replace function auction._active_sub(p_user uuid) returns auction.package_subscriptions
language sql stable security definer set search_path = auction, pg_temp as $$
  select s from auction.package_subscriptions s
   where s.user_id = p_user and s.starts_at <= now() and s.ends_at > now()
   order by s.ends_at desc limit 1
$$;

-- Bu takvim ayında (Türkiye saati) paket hakkından kullanılan sayı: free | auction | premium
create or replace function auction._pkg_used(p_user uuid, p_kind text) returns int
language plpgsql stable security definer set search_path = auction, pg_temp as $$
declare v_from timestamptz := date_trunc('month', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'; v_n int;
begin
  if p_kind = 'premium' then
    select count(*) into v_n from auction.premium_purchases where user_id = p_user and source = 'package' and created_at >= v_from;
  else
    select count(*) into v_n from auction.listings
     where owner_id = p_user and quota_source = 'package' and status <> 'rejected' and submitted_at >= v_from
       and kind = case when p_kind = 'free' then 'free'::auction.listing_kind else 'auction'::auction.listing_kind end;
  end if;
  return v_n;
end $$;

-- Teklif verenin görünümü: kurumsal üye firma kısa adıyla görünür (0005'teki işlevin yerine geçer)
create or replace function auction._bidder_view(p_user uuid) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select jsonb_build_object(
    'first_name', coalesce(
        (select cp.short_name from core.corporate_profiles cp where cp.user_id = p.id and cp.status = 'approved'),
        nullif(split_part(trim(coalesce(p.full_name, '')), ' ', 1), ''), 'Üye'),
    'from_city', c.name_from)
  from core.profiles p left join core.cities c on c.id = p.city_id where p.id = p_user
$$;

-- Aynı kişinin hesapları kendi ilanının masasına oturamaz
create or replace function auction.seat_same_person_guard() returns trigger
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if new.status = 'seated' and core._same_person(new.user_id,
       (select l.owner_id from auction.auctions a join auction.listings l on l.id = a.listing_id where a.id = new.auction_id)) then
    raise exception 'Kendi ilanının masasına oturamazsın' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger seats_same_person before insert or update on auction.seats
  for each row execute function auction.seat_same_person_guard();

-- ---------- Kurumsal üyelik işlevleri ----------
create or replace function api.apply_corporate(
  p_company text, p_short text, p_tax_office text, p_tax_no text, p_rep_name text, p_rep_tc text,
  p_tax_cert_path text, p_eids_path text
) returns void
language plpgsql security definer set search_path = core, extensions, pg_temp as $$
declare c core.corporate_profiles; v_key text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not core.module_enabled('corporate') then
    raise exception 'Kurumsal üyelik şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_company)), 0) < 3 or coalesce(length(trim(p_short)), 0) < 2 or length(trim(p_short)) > 30
     or coalesce(length(trim(p_tax_office)), 0) < 2 or coalesce(length(trim(p_rep_name)), 0) < 3 then
    raise exception 'Firma bilgileri eksik ya da geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_tax_no !~ '^[0-9]{10}$' then
    raise exception 'Vergi numarası 10 haneli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not core.valid_tc(p_rep_tc) then
    raise exception 'T.C. kimlik numarası geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(p_tax_cert_path), 0) < 3 or coalesce(length(p_eids_path), 0) < 3 then
    raise exception 'Vergi levhası ve EİDS yetki belgesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into c from core.corporate_profiles where user_id = auth.uid() for update;
  if found and c.status <> 'rejected' then
    raise exception 'Zaten bir kurumsal başvurun var' using errcode = 'invalid_parameter_value';
  end if;
  v_key := core._pii_key();
  if found then
    update core.corporate_profiles set company_name = trim(p_company), short_name = trim(p_short), tax_office = trim(p_tax_office),
      tax_no = p_tax_no, rep_name = trim(p_rep_name), rep_tc_enc = pgp_sym_encrypt(p_rep_tc, v_key),
      rep_tc_hash = encode(hmac(p_rep_tc, v_key, 'sha256'), 'hex'), tax_cert_path = p_tax_cert_path, eids_auth_path = p_eids_path,
      status = 'pending', decision_note = null, decided_by = null, decided_at = null
     where user_id = auth.uid();
  else
    insert into core.corporate_profiles (user_id, company_name, short_name, tax_office, tax_no, rep_name, rep_tc_enc, rep_tc_hash,
                                         tax_cert_path, eids_auth_path)
    values (auth.uid(), trim(p_company), trim(p_short), trim(p_tax_office), p_tax_no, trim(p_rep_name),
            pgp_sym_encrypt(p_rep_tc, v_key), encode(hmac(p_rep_tc, v_key, 'sha256'), 'hex'), p_tax_cert_path, p_eids_path);
  end if;
end $$;

-- Kendi kurumsal durumum (T.C. maskeli)
create or replace function api.my_corporate() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select jsonb_build_object('status', status, 'company_name', company_name, 'short_name', short_name,
           'tax_office', tax_office, 'tax_no', tax_no, 'rep_name', rep_name, 'rep_tc_masked', '*********' ||
           right(extensions.pgp_sym_decrypt(rep_tc_enc, core._pii_key()), 2), 'decision_note', decision_note)
         from core.corporate_profiles where user_id = auth.uid()), jsonb_build_object('status', 'none'))
$$;

create or replace function api.admin_decide_corporate(p_user uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare c core.corporate_profiles;
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Kurumsal başvuru onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into c from core.corporate_profiles where user_id = p_user for update;
  if not found or c.status <> 'pending' then
    raise exception 'Onay bekleyen başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_approve is not true and coalesce(length(trim(p_note)), 0) < 5 then
    raise exception 'Ret nedeni zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  update core.corporate_profiles set status = case when p_approve then 'approved' else 'rejected' end,
         decision_note = nullif(trim(p_note), ''), decided_by = auth.uid(), decided_at = now() where user_id = p_user;
  if p_approve then update core.profiles set account_type = 'corporate' where id = p_user; end if;
  perform core.write_audit('corporate.decide', 'corporate_profiles', p_user::text, null,
                           jsonb_build_object('approved', p_approve, 'note', p_note));
end $$;

create or replace function api.admin_suspend_corporate(p_user uuid, p_note text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_note)), 0) < 5 then
    raise exception 'Gerekçe zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  update core.corporate_profiles set status = 'suspended', decision_note = trim(p_note), decided_by = auth.uid(), decided_at = now()
   where user_id = p_user and status = 'approved';
  if not found then raise exception 'Onaylı kurumsal hesap bulunamadı' using errcode = 'no_data_found'; end if;
  update core.profiles set account_type = 'individual' where id = p_user;
  perform core.write_audit('corporate.suspend', 'corporate_profiles', p_user::text, null, to_jsonb(trim(p_note)));
end $$;

-- Yetkili T.C. numarasını görüntüleme: gerekçe zorunlu, kayda geçer
create or replace function api.admin_reveal_rep_tc(p_user uuid, p_reason text) returns text
language plpgsql security definer set search_path = core, extensions, pg_temp as $$
declare v_tc text;
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Görüntüleme gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select pgp_sym_decrypt(rep_tc_enc, core._pii_key()) into v_tc from core.corporate_profiles where user_id = p_user;
  if v_tc is null then raise exception 'Kayıt bulunamadı' using errcode = 'no_data_found'; end if;
  insert into core.sensitive_access_log (actor_id, subject_id, field, reason) values (auth.uid(), p_user, 'corporate.rep_tc', trim(p_reason));
  return v_tc;
end $$;

-- ---------- Paket işlevleri ----------
create or replace function api.list_packages()
returns table (id uuid, slot_no smallint, name text, price numeric, duration_months int, monthly_free_listings int,
               monthly_auction_listings int, monthly_premium int)
language sql stable security definer set search_path = auction, pg_temp as $$
  select id, slot_no, name, price, duration_months, monthly_free_listings, monthly_auction_listings, monthly_premium
    from auction.packages where is_active order by slot_no
$$;

create or replace function api.admin_save_package(
  p_slot_no smallint, p_name text, p_price numeric, p_duration_months int,
  p_free int, p_auction int, p_premium int, p_active boolean
) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Paket düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 then
    raise exception 'Paket adı zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  update auction.packages set name = trim(p_name), price = p_price, duration_months = p_duration_months,
         monthly_free_listings = p_free, monthly_auction_listings = p_auction, monthly_premium = p_premium,
         is_active = coalesce(p_active, false)
   where slot_no = p_slot_no;
  if not found then raise exception 'Paket bulunamadı (1 ile 3 arası)' using errcode = 'no_data_found'; end if;
  perform core.write_audit('package.save', 'packages', p_slot_no::text, null,
    jsonb_build_object('name', p_name, 'price', p_price, 'months', p_duration_months, 'free', p_free, 'auction', p_auction,
                       'premium', p_premium, 'active', p_active));
end $$;

-- Paket satın al (yalnızca onaylı kurumsal üye, aynı anda tek aktif paket). Ücret cüzdandan alınır.
create or replace function api.buy_package(p_package uuid) returns uuid
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare pk auction.packages; p core.profiles; v_id uuid := gen_random_uuid(); v_journal uuid;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not core.module_enabled('corporate') then
    raise exception 'Kurumsal üyelik şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = auth.uid();
  if p.account_type <> 'corporate' or p.status <> 'active'
     or not exists (select 1 from core.corporate_profiles where user_id = auth.uid() and status = 'approved') then
    raise exception 'Paket yalnızca onaylı kurumsal üyeler içindir' using errcode = 'insufficient_privilege';
  end if;
  perform pg_advisory_xact_lock(hashtext('package:' || auth.uid()::text));
  select * into pk from auction.packages where id = p_package and is_active;
  if not found then
    raise exception 'Paket bulunamadı' using errcode = 'no_data_found';
  end if;
  if (auction._active_sub(auth.uid())).id is not null then
    raise exception 'Zaten aktif bir paketin var' using errcode = 'invalid_parameter_value';
  end if;
  if pk.price > 0 then
    begin
      v_journal := finance.charge(auth.uid(), pk.price, 'package_fee', 'package:' || v_id::text, 'package', v_id::text, pk.name || ' paket ücreti');
    exception when check_violation then
      raise exception 'Cüzdan bakiyen paket ücreti için yetersiz (% TL)', pk.price using errcode = 'check_violation';
    end;
  end if;
  insert into auction.package_subscriptions (id, user_id, package_id, package_name, price_paid, monthly_free_listings,
      monthly_auction_listings, monthly_premium, ends_at, fee_journal_id)
  values (v_id, auth.uid(), pk.id, pk.name, pk.price, pk.monthly_free_listings, pk.monthly_auction_listings,
          pk.monthly_premium, now() + make_interval(months => pk.duration_months), v_journal);
  return v_id;
end $$;

-- Aktif paketim ve bu ay kalan haklarım
create or replace function api.my_package_status() returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare s auction.package_subscriptions;
begin
  select * into s from auction._active_sub(auth.uid());
  if s.id is null then return jsonb_build_object('active', false); end if;
  return jsonb_build_object('active', true, 'package_name', s.package_name, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
    'free_listings',    jsonb_build_object('monthly', s.monthly_free_listings,    'used', auction._pkg_used(auth.uid(), 'free'),
                                           'remaining', greatest(s.monthly_free_listings - auction._pkg_used(auth.uid(), 'free'), 0)),
    'auction_listings', jsonb_build_object('monthly', s.monthly_auction_listings, 'used', auction._pkg_used(auth.uid(), 'auction'),
                                           'remaining', greatest(s.monthly_auction_listings - auction._pkg_used(auth.uid(), 'auction'), 0)),
    'premium',          jsonb_build_object('monthly', s.monthly_premium,          'used', auction._pkg_used(auth.uid(), 'premium'),
                                           'remaining', greatest(s.monthly_premium - auction._pkg_used(auth.uid(), 'premium'), 0)));
end $$;

-- ---------- Premium ilan ----------
create or replace function api.make_premium(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; s auction.package_subscriptions; v_days int := auction._num_setting('premium.duration_days')::int;
  v_fee numeric := auction._num_setting('premium.fee'); v_id uuid := gen_random_uuid(); v_src text := 'paid';
  v_journal uuid; v_start timestamptz; v_end timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'İlan işlemleri şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_listing for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'live' then
    raise exception 'Yalnızca yayındaki ilan premium yapılabilir' using errcode = 'invalid_parameter_value';
  end if;
  perform pg_advisory_xact_lock(hashtext('premium:' || auth.uid()::text));
  select * into s from auction._active_sub(auth.uid());
  if s.id is not null and s.monthly_premium > auction._pkg_used(auth.uid(), 'premium') then
    v_src := 'package'; v_fee := 0;
  elsif v_fee > 0 then
    begin
      v_journal := finance.charge(auth.uid(), v_fee, 'premium_fee', 'premium:' || v_id::text, 'listing', p_listing::text, 'Premium ilan ücreti');
    exception when check_violation then
      raise exception 'Cüzdan bakiyen premium ücreti için yetersiz (% TL)', v_fee using errcode = 'check_violation';
    end;
  end if;
  v_start := greatest(coalesce(l.premium_until, now()), now());
  v_end := v_start + make_interval(days => v_days);
  insert into auction.premium_purchases (id, listing_id, user_id, source, days, fee, journal_id, starts_at, ends_at)
  values (v_id, p_listing, auth.uid(), v_src, v_days, v_fee, v_journal, v_start, v_end);
  update auction.listings set premium_until = v_end where id = p_listing;
  return jsonb_build_object('premium_until', v_end, 'source', v_src, 'fee', v_fee);
end $$;

-- ---------- Okuma işlevleri: premium bayrağı ve sıralama ----------

create or replace function api.submit_listing(p_id uuid) returns auction.listing_status
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; v auction.vehicles; p core.profiles;
  v_corp boolean; v_live int; v_year int; v_max_live numeric; v_max_year numeric;
  v_fee numeric; v_mode text; v_status auction.listing_status;
  v_sub auction.package_subscriptions; v_src text := 'yearly';
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Bu ilan zaten gönderilmiş' using errcode = 'invalid_parameter_value';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'İlan verme şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into v from auction.vehicles where listing_id = p_id;
  select * into p from core.profiles where id = l.owner_id;
  if p.status <> 'active' then
    raise exception 'Hesabın ilan vermeye uygun değil' using errcode = 'insufficient_privilege';
  end if;
  if not core.vehicle_type_allowed(v.vehicle_type, l.kind::text) then
    raise exception 'Bu araç sınıfı için bu tür ilan verilemiyor' using errcode = 'insufficient_privilege';
  end if;

  -- Zorunlu alanlar
  if coalesce(length(l.title), 0) < 5 or coalesce(length(l.description), 0) < 20 then
    raise exception 'Başlık (en az 5) ve açıklama (en az 20 karakter) zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if l.price is null or l.city_id is null or l.district_id is null then
    raise exception 'Fiyat, il ve ilçe zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if v.brand_id is null or v.model_id is null or v.model_year is null or v.km is null
     or v.fuel is null or v.gear is null or v.body is null or v.color is null or v.tramer_status is null then
    raise exception 'Araç bilgileri eksik' using errcode = 'invalid_parameter_value';
  end if;
  if v.tramer_status = 'yes' and v.tramer_amount is null then
    raise exception 'Tramer tutarı zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if not v.plate_verified then
    raise exception 'Plaka doğrulanmadı' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.vehicle_paint_parts where listing_id = p_id) < 13 then
    raise exception 'Boya ve değişen durumu tüm parçalar için girilmeli' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.listing_photos where listing_id = p_id) < auction._num_setting('listing.min_photos') then
    raise exception 'En az % fotoğraf gerekli', auction._num_setting('listing.min_photos') using errcode = 'invalid_parameter_value';
  end if;

  -- Aynı plakalı başka aktif ilan olamaz
  if exists (select 1 from auction.vehicle_private vp join auction.listings o on o.id = vp.listing_id
              where vp.plate = (select plate from auction.vehicle_private where listing_id = p_id)
                and o.id <> p_id and o.status in ('pending_approval', 'live')) then
    raise exception 'Bu plakayla yayında ya da onay bekleyen başka bir ilan var' using errcode = 'unique_violation';
  end if;

  -- Aynı üyenin eş zamanlı gönderimleri sıraya girer
  perform pg_advisory_xact_lock(hashtext('listing-limit:' || l.owner_id::text));
  v_corp := p.account_type = 'corporate';

  if v_corp then
    select * into v_sub from auction._active_sub(l.owner_id);
  end if;

  if l.kind = 'free' then
    v_max_live := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end);
    v_max_year := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end);
    select count(*) into v_live from auction.listings
      where owner_id = l.owner_id and kind = 'free' and status in ('pending_approval', 'live') and id <> p_id;
    if v_live >= v_max_live then
      raise exception 'Yayında zaten % ücretsiz ilanın var. Yenisini vermek için mevcut ilanı kaldır ya da açık artırma ilanı ver.', v_live
        using errcode = 'check_violation';
    end if;
    -- Paketin aylık ücretsiz ilan hakkı varsa önce o kullanılır; yıllık hak korunur
    if v_sub.id is not null and v_sub.monthly_free_listings > auction._pkg_used(l.owner_id, 'free') then
      v_src := 'package';
    else
      select count(*) into v_year from auction.listings
        where owner_id = l.owner_id and kind = 'free' and submitted_at >= now() - interval '1 year'
          and status <> 'rejected' and id <> p_id and coalesce(quota_source, 'yearly') = 'yearly';
      if v_year >= v_max_year then
        raise exception 'Son 12 ayda en fazla % ücretsiz ilan verebilirsin. Açık artırma ilanı vermeyi dene.', v_max_year::int
          using errcode = 'check_violation';
      end if;
    end if;
  else
    if v_sub.id is not null and v_sub.monthly_auction_listings > auction._pkg_used(l.owner_id, 'auction') then
      v_src := 'package';   -- paket hakkıyla ilan ücreti alınmaz
    else
      v_fee := auction._num_setting('auction.listing_fee');
      if v_fee > 0 then
        begin
          l.fee_journal_id := finance.charge(l.owner_id, v_fee, 'listing_fee', 'listing_fee:' || p_id::text,
                                             'listing', p_id::text, 'Açık artırma ilan ücreti');
        exception when check_violation then
          raise exception 'Cüzdan bakiyen ilan ücreti için yetersiz (% TL)', v_fee using errcode = 'check_violation';
        end;
      end if;
    end if;
  end if;

  v_mode := core.get_setting('listing.approval_mode') #>> '{}';
  v_status := case when v_mode = 'auto' then 'live' else 'pending_approval' end;

  update auction.listings set
    status = v_status, submitted_at = now(), fee_journal_id = l.fee_journal_id,
    quota_source = v_src, package_sub_id = case when v_src = 'package' then v_sub.id end,
    published_at = case when v_status = 'live' then now() end,
    expires_at   = case when v_status = 'live' and l.kind = 'free'
                        then now() + make_interval(days => auction._num_setting('listing.free_duration_days')::int) end
  where id = p_id;
  return v_status;
end $$;

create or replace function api.my_listing_quota()
returns table (year_limit int, year_used int, year_remaining int, max_live int, live_now int, can_submit_free boolean)
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare v_corp boolean; v_lim int; v_used int; v_max int; v_live int; v_sub auction.package_subscriptions; v_pkg boolean := false;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select account_type = 'corporate' into v_corp from core.profiles where id = auth.uid();
  v_lim := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end)::int;
  v_max := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end)::int;
  select count(*) into v_used from auction.listings
   where owner_id = auth.uid() and kind = 'free' and submitted_at >= now() - interval '1 year' and status <> 'rejected' and coalesce(quota_source, 'yearly') = 'yearly';
  select count(*) into v_live from auction.listings
   where owner_id = auth.uid() and kind = 'free' and status in ('pending_approval', 'live');
  if v_corp then
    select * into v_sub from auction._active_sub(auth.uid());
    v_pkg := v_sub.id is not null and v_sub.monthly_free_listings > auction._pkg_used(auth.uid(), 'free');
  end if;
  return query select v_lim, v_used, greatest(v_lim - v_used, 0), v_max, v_live, ((v_used < v_lim or v_pkg) and v_live < v_max);
end $$;

drop function api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int);
create or replace function api.list_public_listings(
  p_kind text default null, p_vehicle_type text default null, p_city_id smallint default null,
  p_brand_id int default null, p_model_id int default null,
  p_year_min smallint default null, p_year_max smallint default null,
  p_km_max int default null, p_price_min numeric default null, p_price_max numeric default null,
  p_sort text default 'newest', p_limit int default 24, p_offset int default 0
) returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz, is_premium boolean
)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.title, l.price, c.name, d.name, b.name, m.name,
         v.model_year, v.km, v.fuel, v.gear, v.vehicle_type,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select count(*) from auction.listing_photos p where p.listing_id = l.id),
         exists (select 1 from auction.listing_documents x where x.listing_id = l.id),
         l.published_at, coalesce(l.premium_until > now(), false)
    from auction.listings l
    join auction.vehicles v on v.listing_id = l.id
    left join core.cities c on c.id = l.city_id
    left join core.districts d on d.id = l.district_id
    left join core.brands b on b.id = v.brand_id
    left join core.models m on m.id = v.model_id
   where l.status = 'live'
     and (p_kind is null or l.kind::text = p_kind)
     and (p_vehicle_type is null or v.vehicle_type = p_vehicle_type)
     and (p_city_id is null or l.city_id = p_city_id)
     and (p_brand_id is null or v.brand_id = p_brand_id)
     and (p_model_id is null or v.model_id = p_model_id)
     and (p_year_min is null or v.model_year >= p_year_min)
     and (p_year_max is null or v.model_year <= p_year_max)
     and (p_km_max is null or v.km <= p_km_max)
     and (p_price_min is null or l.price >= p_price_min)
     and (p_price_max is null or l.price <= p_price_max)
   order by case when l.premium_until > now() then 0 else 1 end,
            case when p_sort = 'price_asc' then l.price end asc,
            case when p_sort = 'price_desc' then l.price end desc,
            l.published_at desc
   limit least(greatest(coalesce(p_limit, 24), 1), 100)
   offset greatest(coalesce(p_offset, 0), 0)
$$;

create or replace function api.list_premium_listings(p_limit int default 12) returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz, is_premium boolean
)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.title, l.price, c.name, d.name, b.name, m.name,
         v.model_year, v.km, v.fuel, v.gear, v.vehicle_type,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select count(*) from auction.listing_photos p where p.listing_id = l.id),
         exists (select 1 from auction.listing_documents x where x.listing_id = l.id),
         l.published_at, coalesce(l.premium_until > now(), false)
    from auction.listings l
    join auction.vehicles v on v.listing_id = l.id
    left join core.cities c on c.id = l.city_id
    left join core.districts d on d.id = l.district_id
    left join core.brands b on b.id = v.brand_id
    left join core.models m on m.id = v.model_id
   where l.status = 'live' and l.premium_until > now()
   order by l.premium_until desc, l.published_at desc
   limit least(greatest(coalesce(p_limit, 12), 1), 48)
$$;

create or replace function api.get_listing(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v auction.vehicles; r jsonb;
begin
  select * into l from auction.listings where id = p_id;
  if not found then return null; end if;
  if l.status <> 'live' and l.owner_id is distinct from auth.uid() and not core.has_permission('auction', 'view') then
    return null;
  end if;
  select * into v from auction.vehicles where listing_id = p_id;
  r := jsonb_build_object(
    'id', l.id, 'listing_no', l.listing_no, 'kind', l.kind, 'status', l.status,
    'title', l.title, 'description', l.description, 'price', l.price,
    'city', (select name from core.cities where id = l.city_id),
    'district', (select name from core.districts where id = l.district_id),
    'published_at', l.published_at, 'expires_at', l.expires_at,
    'is_premium', coalesce(l.premium_until > now(), false), 'premium_until', l.premium_until,
    'vehicle', to_jsonb(v) - 'listing_id' || jsonb_build_object(
        'brand', (select name from core.brands where id = v.brand_id),
        'model', (select name from core.models where id = v.model_id)),
    'paint_parts', coalesce((select jsonb_object_agg(part, status) from auction.vehicle_paint_parts where listing_id = p_id), '{}'::jsonb),
    'photos', coalesce((select jsonb_agg(file_path order by sort_order, created_at) from auction.listing_photos where listing_id = p_id), '[]'::jsonb),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'source', source, 'file_path', file_path))
                             from auction.listing_documents where listing_id = p_id), '[]'::jsonb)
  );
  if l.owner_id = auth.uid() then
    r := r || jsonb_build_object('is_owner', true);
  end if;
  return r;
end $$;


-- ---------- Erişim kuralları ----------
alter table core.corporate_profiles       enable row level security;
alter table auction.packages              enable row level security;
alter table auction.package_subscriptions enable row level security;
alter table auction.premium_purchases     enable row level security;

create policy corporate_admin_select on core.corporate_profiles       for select to authenticated using (core.has_permission('users', 'view'));
create policy packages_admin_select  on auction.packages              for select to authenticated using (core.has_permission('settings', 'view'));
create policy subs_admin_select      on auction.package_subscriptions for select to authenticated using (core.has_permission('auction', 'view'));
create policy premium_admin_select   on auction.premium_purchases     for select to authenticated using (core.has_permission('auction', 'view'));

grant select on core.corporate_profiles, auction.packages, auction.package_subscriptions, auction.premium_purchases to authenticated;

-- İşlev erişimi: önce kapat, sonra tek tek aç (önceki dosyalardaki izinler de burada yeniden verilir)
revoke execute on all functions in schema auction, api from public, anon, authenticated;
revoke execute on function core._pii_key(), core.valid_tc(text), core._same_person(uuid, uuid) from public, anon, authenticated;
grant execute on function auction.expire_listings(), auction.run_lifecycle() to service_role;

grant execute on function
  api.create_listing_draft(text, text), api.update_listing_draft(uuid, jsonb),
  api.set_listing_paint_parts(uuid, jsonb), api.add_listing_photo(uuid, text, smallint),
  api.remove_listing_photo(uuid), api.add_listing_document(uuid, text, text),
  api.verify_plate_test(uuid, text, int, int, smallint), api.submit_listing(uuid),
  api.remove_my_listing(uuid), api.my_listings(), api.my_listing_quota(),
  api.admin_approve_listing(uuid), api.admin_reject_listing(uuid, text), api.admin_remove_listing(uuid, text),
  api.sit_down(uuid, boolean), api.leave_seat(uuid), api.place_bid(uuid, numeric), api.owner_decide(uuid, boolean),
  api.get_seller_contact(uuid), api.my_seat(uuid),
  api.admin_create_slots(date, time, time, int, int), api.admin_set_slot(uuid, int, boolean),
  api.admin_save_slot_rule(uuid, int, time, time, int, time, time, boolean), api.admin_delete_slot_rule(uuid),
  api.admin_assign_slot(uuid, uuid), api.admin_change_slot(uuid, uuid), api.suggest_opening_price(uuid),
  api.apply_corporate(text, text, text, text, text, text, text, text), api.my_corporate(),
  api.admin_decide_corporate(uuid, boolean, text), api.admin_suspend_corporate(uuid, text),
  api.admin_reveal_rep_tc(uuid, text), api.admin_save_package(smallint, text, numeric, int, int, int, int, boolean),
  api.buy_package(uuid), api.my_package_status(), api.make_premium(uuid)
  to authenticated;
grant execute on function api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int),
                          api.get_listing(uuid), api.get_auction(uuid), api.list_auction_bids(uuid, int, int),
                          api.list_upcoming_auctions(int, int), api.list_premium_listings(int), api.list_packages()
  to anon, authenticated;
grant execute on function api.wallet_summary(), api.wallet_movements(text, timestamptz, timestamptz, int, int),
  api.start_topup(numeric), api.test_complete_topup(uuid, text),
  api.admin_adjust_wallet(uuid, numeric, text, text), api.finance_reconcile()
  to authenticated;
