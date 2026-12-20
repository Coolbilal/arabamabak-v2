-- =====================================================================
-- 0005 AÇIK ARTIRMA MOTORU (slot, masa, teklif, sahip onayı, satış kaydı)
-- Kurallar (onaylı kararlar):
--  * Slotlar admin tarafından tek tek tanımlanır, her slotun kapasitesi vardır.
--    Slot kuralları (slot_rules) ilanın onaylandığı saat aralığını hedef slota bağlar.
--  * Açık artırma slotun başında başlar, slotun bitişinde biter. Bitiş uzatması YOK.
--  * Masaya oturmak: bakiyede bloke tutarı + modül ücreti onayı. Oturan sayısı sınırsız.
--  * Son teklif veren masadan ayrılamaz; diğerleri ayrılabilir (bloke iade). Kendi teklifini kendisi geçemez.
--  * Açılış fiyatı = ilan fiyatı. İlk teklif en az açılış fiyatı, sonrakiler son teklif + sabit artış.
--  * Süre bitince: teklif yoksa ilan PASİFE düşer; admin yeni (daha ileri) slot atayınca ilan yeniden yayına girer.
--    Teklif varsa sahibe onay süresi (admin dakika) başlar; kaybedenlerin blokesi hemen çözülür.
--  * Sahip onaylar ya da süre dolunca sistem onaylar: modül ücreti son teklif verenden alınır (iade yok),
--    ilan "satıldı", satıcı iletişimi alıcıya açılır.
--  * Sahip reddederse: tüm bloke iade, modül ücreti yok, ilan pasife düşer, ret kaydı tutulur (ceza yok).
--  * Sahip kendi ilanına teklif veremez. Zaman sunucu saatiyle.
--  * Yönetici ücretli açık artırma ilanını KALDIRAMAZ (yalnızca onay beklerken reddedebilir, ücret iade olur).
--  * Açılış fiyatı önerisi: aynı marka-model, yakın yıl ve km, benzer hasar durumundaki SATILMIŞ araçların fiyatından.
-- =====================================================================

-- Teklif listesinde "Ahmet, Ankara'dan" gösterimi için üyenin ili (core.profiles.city_id, 0002'de eklendi)

create type auction.auction_status as enum
  ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected', 'no_bids', 'cancelled');

-- ---------- Slotlar ve slot kuralları ----------
create table auction.slots (
  id         uuid primary key default gen_random_uuid(),
  starts_at  timestamptz not null unique,
  ends_at    timestamptz not null,
  capacity   int not null check (capacity > 0),
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

create table auction.slot_rules (
  id          uuid primary key default gen_random_uuid(),
  priority    int not null default 100,
  entry_from  time not null,                 -- ilanın onaylandığı saat aralığı (Türkiye saati)
  entry_to    time not null,                 -- from > to ise gece yarısını geçer
  day_offset  int not null default 0 check (day_offset between 0 and 30),
  target_from time not null,                 -- hedef slotun başlangıç saat aralığı
  target_to   time not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  check (target_to > target_from)
);

-- ---------- Açık artırma, masa, teklif, satış ----------
create table auction.auctions (
  id               uuid primary key default gen_random_uuid(),
  listing_id       uuid not null references auction.listings(id),
  slot_id          uuid not null references auction.slots(id),
  status           auction.auction_status not null default 'scheduled',
  opening_price    numeric(14,2) not null check (opening_price > 0),
  min_increment    numeric(14,2) not null check (min_increment > 0),
  block_amount     numeric(14,2) not null check (block_amount > 0),
  module_fee       numeric(14,2) not null check (module_fee > 0),
  starts_at        timestamptz not null,
  ends_at          timestamptz not null,
  current_price    numeric(14,2) not null,
  last_bidder_id   uuid references core.profiles(id),
  bid_count        int not null default 0,
  confirm_deadline timestamptz,
  decided_at       timestamptz,
  decided_by_system boolean,
  created_at       timestamptz not null default now(),
  check (module_fee <= block_amount),
  check (ends_at > starts_at)
);
create unique index auctions_one_active_idx on auction.auctions (listing_id)
  where status in ('scheduled', 'live', 'awaiting_owner');
create index auctions_slot_idx   on auction.auctions (slot_id);
create index auctions_status_idx on auction.auctions (status, ends_at);

create table auction.seats (
  id        uuid primary key default gen_random_uuid(),
  auction_id uuid not null references auction.auctions(id),
  user_id   uuid not null references core.profiles(id),
  status    text not null default 'seated' check (status in ('seated', 'left', 'lost', 'won', 'released')),
  sit_no    int not null default 1,
  hold_id   uuid references finance.holds(id),
  seated_at timestamptz not null default now(),
  left_at   timestamptz,
  unique (auction_id, user_id)
);
create index seats_user_idx on auction.seats (user_id);

create table auction.bids (
  id         bigint generated always as identity primary key,
  auction_id uuid not null references auction.auctions(id),
  user_id    uuid not null references core.profiles(id),
  amount     numeric(14,2) not null check (amount > 0),
  created_at timestamptz not null default clock_timestamp()
);
create index bids_auction_idx on auction.bids (auction_id, id desc);
create trigger bids_append_only before update or delete on auction.bids
  for each row execute function core.prevent_mutation();

create table auction.sale_records (
  auction_id     uuid primary key references auction.auctions(id),
  listing_id     uuid not null references auction.listings(id),
  seller_id      uuid not null references core.profiles(id),
  buyer_id       uuid not null references core.profiles(id),
  price          numeric(14,2) not null,
  module_fee     numeric(14,2) not null,
  fee_journal_id uuid references finance.journals(id),
  auto_confirmed boolean not null,
  sold_at        timestamptz not null default now()
);
create trigger sale_records_append_only before update or delete on auction.sale_records
  for each row execute function core.prevent_mutation();

-- ---------- Ayarlar (adminden değişir) ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('auction.min_increment',        '500',   'number',  'auction', true,  'Minimum teklif artışı (TL). Tek sabit tutar. Her açık artırma oluşurken kopyalanır.'),
  ('auction.owner_confirm_minutes','5',     'number',  'auction', true,  'Açık artırma bitince sahibin kazananı onaylama süresi (dakika). Dolunca sistem onaylar.'),
  ('auction.manual_slot_change',   'false', 'boolean', 'auction', false, 'Admin hazır bir ilanın slotunu elle değiştirebilsin mi'),
  ('auction.suggest_year_range',   '2',     'number',  'auction', false, 'Açılış fiyatı önerisinde model yılı farkı (±). İkinci denemede iki katı alınır.'),
  ('auction.suggest_km_percent',   '30',    'number',  'auction', false, 'Açılış fiyatı önerisinde km farkı (±yüzde). İkinci denemede iki katı alınır.'),
  ('auction.suggest_min_samples',  '3',     'number',  'auction', false, 'Öneri için gereken en az satılmış benzer araç sayısı'),
  ('auction.suggest_months',       '24',    'number',  'auction', false, 'Öneride kaç aylık satışlara bakılır');

-- ---------- İç yardımcılar ----------
create or replace function auction._local_now() returns timestamp
language sql stable set search_path = pg_catalog, pg_temp as $$ select now() at time zone 'Europe/Istanbul' $$;

create or replace function auction._next_min(p_a auction.auctions) returns numeric
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when p_a.bid_count = 0 then p_a.opening_price else p_a.current_price + p_a.min_increment end
$$;

-- Kuralların gösterdiği ilk boş slota açık artırma kaydı açar. Slot bulunamazsa null döner (ilan admin atamasını bekler).
create or replace function auction._schedule_listing(p_listing uuid) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; r auction.slot_rules; sl auction.slots;
  v_local timestamp := auction._local_now(); v_t time;
  d int; v_id uuid; v_found boolean := false;
begin
  select * into l from auction.listings where id = p_listing;
  if not found or l.kind <> 'auction' or l.status <> 'live' then return null; end if;
  if exists (select 1 from auction.auctions where listing_id = p_listing and status in ('scheduled','live','awaiting_owner')) then
    return null;
  end if;
  perform pg_advisory_xact_lock(hashtext('auction-slot-assign'));
  v_t := v_local::time;
  for r in select * from auction.slot_rules
            where is_active and case when entry_from <= entry_to then v_t >= entry_from and v_t < entry_to
                                     else v_t >= entry_from or v_t < entry_to end
            order by priority, created_at loop
    for d in r.day_offset .. r.day_offset + 14 loop
      select s.* into sl from auction.slots s
       where s.is_active and s.starts_at > now()
         and (s.starts_at at time zone 'Europe/Istanbul')::date = v_local::date + d
         and (s.starts_at at time zone 'Europe/Istanbul')::time >= r.target_from
         and (s.starts_at at time zone 'Europe/Istanbul')::time <  r.target_to
         and (select count(*) from auction.auctions a where a.slot_id = s.id and a.status <> 'cancelled') < s.capacity
       order by s.starts_at limit 1;
      if found then v_found := true; exit; end if;
    end loop;
    exit when v_found;
  end loop;
  if not v_found then return null; end if;
  return auction._create_auction(p_listing, sl.id);
end $$;

create or replace function auction._create_auction(p_listing uuid, p_slot uuid) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; sl auction.slots; v_id uuid; v_block numeric; v_fee numeric;
begin
  select * into l from auction.listings where id = p_listing;
  select * into sl from auction.slots where id = p_slot;
  v_block := auction._num_setting('auction.block_amount');
  v_fee := auction._num_setting('auction.module_fee');
  insert into auction.auctions (listing_id, slot_id, opening_price, min_increment, block_amount, module_fee,
                                starts_at, ends_at, current_price)
  values (p_listing, p_slot, l.price, auction._num_setting('auction.min_increment'), v_block, v_fee,
          sl.starts_at, sl.ends_at, l.price)
  returning id into v_id;
  return v_id;
end $$;

-- Bir masa koltuğunun blokesini çözer
create or replace function auction._release_seat(p_seat uuid, p_new_status text) returns void
language plpgsql security definer set search_path = auction, finance, pg_temp as $$
declare s auction.seats;
begin
  select * into s from auction.seats where id = p_seat for update;
  if not found or s.status <> 'seated' then return; end if;
  perform finance.release_hold(s.hold_id, 'release:seat:' || s.id::text || ':' || s.sit_no::text);
  update auction.seats set status = p_new_status, left_at = now() where id = p_seat;
end $$;

-- Satışı onaylar: modül ücreti son teklif verenden alınır, ilan satıldı olur
create or replace function auction._confirm_sale(p_auction uuid, p_auto boolean) returns void
language plpgsql security definer set search_path = auction, finance, pg_temp as $$
declare a auction.auctions; s auction.seats; v_journal uuid;
begin
  select * into a from auction.auctions where id = p_auction for update;
  if not found or a.status <> 'awaiting_owner' then
    raise exception 'Onay bekleyen açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into s from auction.seats where auction_id = p_auction and user_id = a.last_bidder_id;
  v_journal := finance.capture_hold(s.hold_id, a.module_fee, 'capture:auction:' || p_auction::text);
  update auction.seats set status = 'won', left_at = now() where id = s.id;
  update auction.auctions set status = 'sold', decided_at = now(), decided_by_system = p_auto where id = p_auction;
  insert into auction.sale_records (auction_id, listing_id, seller_id, buyer_id, price, module_fee, fee_journal_id, auto_confirmed)
  select p_auction, a.listing_id, l.owner_id, a.last_bidder_id, a.current_price, a.module_fee, v_journal, p_auto
    from auction.listings l where l.id = a.listing_id;
  update auction.listings set status = 'sold' where id = a.listing_id;
end $$;

-- Satışı reddeder: tüm bloke iade, ücret yok, ilan pasife düşer
create or replace function auction._reject_sale(p_auction uuid) returns void
language plpgsql security definer set search_path = auction, finance, pg_temp as $$
declare a auction.auctions; s record;
begin
  select * into a from auction.auctions where id = p_auction for update;
  if not found or a.status <> 'awaiting_owner' then
    raise exception 'Onay bekleyen açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  for s in select id from auction.seats where auction_id = p_auction and status = 'seated' loop
    perform auction._release_seat(s.id, 'released');
  end loop;
  update auction.auctions set status = 'owner_rejected', decided_at = now(), decided_by_system = false where id = p_auction;
  update auction.listings set status = 'passive' where id = a.listing_id;
end $$;

-- İlan yayına girince (admin onayı ya da otomatik mod) açık artırma ilanı slota yerleşir
create or replace function auction.on_listing_status() returns trigger
language plpgsql security definer set search_path = auction, finance, pg_temp as $$
declare a record; s record;
begin
  if new.kind = 'auction' and new.status = 'live' and old.status is distinct from 'live' then
    perform auction._schedule_listing(new.id);
  end if;
  -- Yönetici ilanı kaldırdıysa açık artırma iptal olur, bloke çözülür
  if new.status = 'removed' and old.status is distinct from 'removed' then
    for a in select id from auction.auctions where listing_id = new.id and status in ('scheduled', 'live', 'awaiting_owner') loop
      for s in select id from auction.seats where auction_id = a.id and status = 'seated' loop
        perform auction._release_seat(s.id, 'released');
      end loop;
      update auction.auctions set status = 'cancelled', decided_at = now(), decided_by_system = true where id = a.id;
    end loop;
  end if;
  return new;
end $$;
create trigger listings_auction_hook after update of status on auction.listings
  for each row execute function auction.on_listing_status();

-- ---------- Zamanlanmış iş (service_role): başlat, bitir, süresi dolan onayı tamamla ----------
create or replace function auction.run_lifecycle() returns jsonb
language plpgsql security definer set search_path = auction, finance, core, pg_temp as $$
declare a record; s record; n_start int := 0; n_end int := 0; n_nobid int := 0; n_auto int := 0;
begin
  update auction.auctions set status = 'live'
   where status = 'scheduled' and starts_at <= now() and ends_at > now();
  get diagnostics n_start = row_count;

  for a in select * from auction.auctions where status in ('scheduled', 'live') and ends_at <= now()
           order by ends_at for update skip locked loop
    if a.bid_count = 0 then
      for s in select id from auction.seats where auction_id = a.id and status = 'seated' loop
        perform auction._release_seat(s.id, 'released');
      end loop;
      update auction.auctions set status = 'no_bids', decided_at = now(), decided_by_system = true where id = a.id;
      update auction.listings set status = 'passive' where id = a.listing_id and status = 'live';
      n_nobid := n_nobid + 1;
    else
      for s in select id from auction.seats where auction_id = a.id and status = 'seated' and user_id <> a.last_bidder_id loop
        perform auction._release_seat(s.id, 'lost');
      end loop;
      update auction.auctions set status = 'awaiting_owner',
        confirm_deadline = now() + make_interval(mins => auction._num_setting('auction.owner_confirm_minutes')::int)
       where id = a.id;
      n_end := n_end + 1;
    end if;
  end loop;

  for a in select id from auction.auctions where status = 'awaiting_owner' and confirm_deadline <= now()
           order by confirm_deadline for update skip locked loop
    perform auction._confirm_sale(a.id, true);
    n_auto := n_auto + 1;
  end loop;
  return jsonb_build_object('started', n_start, 'ended_with_bids', n_end, 'ended_no_bids', n_nobid, 'auto_confirmed', n_auto);
end $$;

-- ---------- Üye işlevleri ----------

-- Masaya otur: bloke tutarı bakiyeden ayrılır, modül ücreti onayı kaydedilir
create or replace function api.sit_down(p_auction uuid, p_accept_fee boolean) returns jsonb
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare a auction.auctions; l auction.listings; s auction.seats; p core.profiles; v_hold uuid; v_sit int;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_accept_fee is not true then
    raise exception 'Masaya oturmak için modül ücretini kabul etmelisin' using errcode = 'invalid_parameter_value';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'Açık artırma şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = auth.uid();
  if p.status <> 'active' then
    raise exception 'Hesabın masaya oturmaya uygun değil' using errcode = 'insufficient_privilege';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  if a.status not in ('scheduled', 'live') or a.ends_at <= now() then
    raise exception 'Bu açık artırmada masaya oturulamaz' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = a.listing_id;
  if l.owner_id = auth.uid() then
    raise exception 'Kendi ilanının masasına oturamazsın' using errcode = 'insufficient_privilege';
  end if;

  select * into s from auction.seats where auction_id = p_auction and user_id = auth.uid() for update;
  if found and s.status = 'seated' then
    raise exception 'Zaten masadasın' using errcode = 'invalid_parameter_value';
  end if;
  v_sit := coalesce(s.sit_no, 0) + 1;
  begin
    v_hold := finance.place_hold(auth.uid(), a.block_amount, 'auction', p_auction::text,
                                 'hold:seat:' || p_auction::text || ':' || auth.uid()::text || ':' || v_sit::text);
  exception when check_violation then
    raise exception 'Cüzdan bakiyen bloke tutarı için yetersiz (% TL)', a.block_amount using errcode = 'check_violation';
  end;
  insert into core.consents (user_id, type, version) values (auth.uid(), 'module_fee', 'v1');
  if s.id is null then
    insert into auction.seats (auction_id, user_id, sit_no, hold_id) values (p_auction, auth.uid(), v_sit, v_hold);
  else
    update auction.seats set status = 'seated', sit_no = v_sit, hold_id = v_hold, seated_at = now(), left_at = null where id = s.id;
  end if;
  return jsonb_build_object('block_amount', a.block_amount, 'module_fee', a.module_fee);
end $$;

-- Masadan ayrıl: son teklif veren ayrılamaz
create or replace function api.leave_seat(p_auction uuid) returns void
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare a auction.auctions; s auction.seats;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into s from auction.seats where auction_id = p_auction and user_id = auth.uid() for update;
  if not found or s.status <> 'seated' then
    raise exception 'Masada değilsin' using errcode = 'no_data_found';
  end if;
  if a.status not in ('scheduled', 'live') or a.ends_at <= now() then
    raise exception 'Açık artırma sona erdi, blokeyi sistem çözer' using errcode = 'insufficient_privilege';
  end if;
  if a.last_bidder_id = auth.uid() then
    raise exception 'Son teklif sende, teklifin geçilmeden masadan ayrılamazsın' using errcode = 'insufficient_privilege';
  end if;
  perform auction._release_seat(s.id, 'left');
end $$;

-- Teklif ver. Süre ve geçerlilik sunucu saatine göre denetlenir. Bitiş uzatması yok.
create or replace function api.place_bid(p_auction uuid, p_amount numeric) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; s auction.seats; v_amount numeric := round(p_amount, 2); v_min numeric; v_at timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if v_amount is null or v_amount <= 0 then
    raise exception 'Geçersiz teklif tutarı' using errcode = 'invalid_parameter_value';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  if a.status not in ('scheduled', 'live') or now() < a.starts_at or now() >= a.ends_at then
    raise exception 'Şu an teklif verilemez' using errcode = 'insufficient_privilege';
  end if;
  select * into s from auction.seats where auction_id = p_auction and user_id = auth.uid();
  if not found or s.status <> 'seated' then
    raise exception 'Teklif için önce masaya oturmalısın' using errcode = 'insufficient_privilege';
  end if;
  if a.last_bidder_id = auth.uid() then
    raise exception 'Son teklif zaten sende' using errcode = 'insufficient_privilege';
  end if;
  v_min := auction._next_min(a);
  if v_amount < v_min then
    raise exception 'Teklif en az % TL olmalı', v_min using errcode = 'check_violation';
  end if;
  v_at := clock_timestamp();
  insert into auction.bids (auction_id, user_id, amount, created_at) values (p_auction, auth.uid(), v_amount, v_at);
  update auction.auctions set status = 'live', current_price = v_amount, last_bidder_id = auth.uid(), bid_count = bid_count + 1
   where id = p_auction returning * into a;
  return jsonb_build_object('current_price', a.current_price, 'bid_count', a.bid_count,
                            'next_min_bid', auction._next_min(a), 'at', v_at);
end $$;

-- Sahip kazananı onaylar ya da reddeder (süre içinde)
create or replace function api.owner_decide(p_auction uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare a auction.auctions; l auction.listings;
begin
  select * into a from auction.auctions where id = p_auction for update;
  if not found then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into l from auction.listings where id = a.listing_id;
  if l.owner_id is distinct from auth.uid() then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  if a.status <> 'awaiting_owner' then
    raise exception 'Onay bekleyen açık artırma yok' using errcode = 'invalid_parameter_value';
  end if;
  if now() > a.confirm_deadline then
    raise exception 'Onay süresi doldu, sistem otomatik onaylar' using errcode = 'insufficient_privilege';
  end if;
  if p_accept is null then
    raise exception 'Karar belirtilmeli' using errcode = 'invalid_parameter_value';
  end if;
  if p_accept then perform auction._confirm_sale(p_auction, false);
  else perform auction._reject_sale(p_auction);
  end if;
end $$;

-- Alıcı satıcının iletişim bilgisini görür (yalnızca satış onaylandıktan sonra)
create or replace function api.get_seller_contact(p_auction uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare sr auction.sale_records; pr core.profiles;
begin
  select * into sr from auction.sale_records where auction_id = p_auction;
  if not found or sr.buyer_id is distinct from auth.uid() then
    raise exception 'Satış bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into pr from core.profiles where id = sr.seller_id;
  return jsonb_build_object('full_name', pr.full_name, 'phone', pr.phone, 'price', sr.price);
end $$;

-- Masadaki durumum
create or replace function api.my_seat(p_auction uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; s auction.seats;
begin
  select * into a from auction.auctions where id = p_auction;
  select * into s from auction.seats where auction_id = p_auction and user_id = auth.uid();
  if not found then return jsonb_build_object('seated', false); end if;
  return jsonb_build_object('seated', s.status = 'seated', 'status', s.status,
    'is_last_bidder', a.last_bidder_id = auth.uid(),
    'can_leave', s.status = 'seated' and a.status in ('scheduled', 'live') and a.ends_at > now() and a.last_bidder_id is distinct from auth.uid());
end $$;

-- ---------- Herkese açık okuma ----------

-- Teklif verenin görünümü: yalnızca ilk ad ve il ("Ahmet", "Ankara'dan")
create or replace function auction._bidder_view(p_user uuid) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select jsonb_build_object(
    'first_name', coalesce(nullif(split_part(trim(coalesce(p.full_name, '')), ' ', 1), ''), 'Üye'),
    'from_city', c.name_from)
  from core.profiles p left join core.cities c on c.id = p.city_id where p.id = p_user
$$;

create or replace function api.get_auction(p_listing uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; l auction.listings;
begin
  select * into l from auction.listings where id = p_listing;
  if not found then return null; end if;
  if l.status not in ('live', 'sold') and l.owner_id is distinct from auth.uid() and not core.has_permission('auction', 'view') then
    return null;
  end if;
  select * into a from auction.auctions where listing_id = p_listing order by created_at desc limit 1;
  if not found then return null; end if;
  return jsonb_build_object(
    'id', a.id, 'status', a.status, 'opening_price', a.opening_price, 'min_increment', a.min_increment,
    'current_price', a.current_price, 'bid_count', a.bid_count, 'next_min_bid', auction._next_min(a),
    'block_amount', a.block_amount, 'module_fee', a.module_fee,
    'starts_at', a.starts_at, 'ends_at', a.ends_at, 'server_now', clock_timestamp(),
    'confirm_deadline', a.confirm_deadline,
    'seat_count', (select count(*) from auction.seats where auction_id = a.id and status = 'seated'),
    'last_bids', coalesce((select jsonb_agg(x order by x.id desc) from (
        select b.id, b.amount, b.created_at, auction._bidder_view(b.user_id) as bidder
          from auction.bids b where b.auction_id = a.id order by b.id desc limit 3) x), '[]'::jsonb));
end $$;

create or replace function api.list_auction_bids(p_auction uuid, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; l auction.listings;
begin
  select * into a from auction.auctions where id = p_auction;
  if not found then return null; end if;
  select * into l from auction.listings where id = a.listing_id;
  if l.status not in ('live', 'sold') and l.owner_id is distinct from auth.uid() and not core.has_permission('auction', 'view') then
    return null;
  end if;
  return coalesce((select jsonb_agg(x order by x.id desc) from (
      select b.id, b.amount, b.created_at, auction._bidder_view(b.user_id) as bidder
        from auction.bids b where b.auction_id = p_auction order by b.id desc
        limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb);
end $$;

-- Anasayfa: açık artırmaya çıkacak ve devam eden araçlar
create or replace function api.list_upcoming_auctions(p_limit int default 24, p_offset int default 0)
returns table (listing_id uuid, auction_id uuid, listing_no bigint, title text, status text, current_price numeric,
               bid_count int, starts_at timestamptz, ends_at timestamptz, city text, brand text, model text,
               model_year smallint, km int, cover_photo text)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, a.id, l.listing_no, l.title, a.status::text, a.current_price, a.bid_count, a.starts_at, a.ends_at,
         c.name, b.name, m.name, v.model_year, v.km,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1)
    from auction.auctions a
    join auction.listings l on l.id = a.listing_id and l.status = 'live'
    join auction.vehicles v on v.listing_id = l.id
    left join core.cities c on c.id = l.city_id
    left join core.brands b on b.id = v.brand_id
    left join core.models m on m.id = v.model_id
   where a.status in ('scheduled', 'live')
   order by a.starts_at, a.created_at
   limit least(greatest(coalesce(p_limit, 24), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
$$;

-- ---------- Yönetici işlevleri ----------

-- Bir günün slotlarını toplu oluşturur (Türkiye saati). Örnek: 09:00-19:00 arası 15 dakikalık, kapasite 1000.
create or replace function api.admin_create_slots(p_date date, p_from time, p_to time, p_minutes int, p_capacity int) returns int
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare t time := p_from; v_n int := 0; v_start timestamptz; v_end timestamptz;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot oluşturma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_minutes is null or p_minutes < 1 or p_capacity is null or p_capacity < 1 or p_to <= p_from then
    raise exception 'Geçersiz slot ayarı' using errcode = 'invalid_parameter_value';
  end if;
  while t + make_interval(mins => p_minutes) <= p_to and t + make_interval(mins => p_minutes) > t loop
    v_start := (p_date + t) at time zone 'Europe/Istanbul';
    v_end   := (p_date + t + make_interval(mins => p_minutes)) at time zone 'Europe/Istanbul';
    insert into auction.slots (starts_at, ends_at, capacity) values (v_start, v_end, p_capacity)
      on conflict (starts_at) do nothing;
    if found then v_n := v_n + 1; end if;
    t := t + make_interval(mins => p_minutes);
  end loop;
  perform core.write_audit('slot.create', 'slots', p_date::text, null, jsonb_build_object('count', v_n, 'capacity', p_capacity));
  return v_n;
end $$;

create or replace function api.admin_set_slot(p_slot uuid, p_capacity int, p_active boolean) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare v_used int;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select count(*) into v_used from auction.auctions where slot_id = p_slot and status <> 'cancelled';
  if p_capacity < v_used then
    raise exception 'Kapasite slottaki ilan sayısından (%) az olamaz', v_used using errcode = 'check_violation';
  end if;
  update auction.slots set capacity = p_capacity, is_active = p_active where id = p_slot;
  if not found then raise exception 'Slot bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('slot.update', 'slots', p_slot::text, null, jsonb_build_object('capacity', p_capacity, 'active', p_active));
end $$;

create or replace function api.admin_save_slot_rule(
  p_id uuid, p_priority int, p_entry_from time, p_entry_to time, p_day_offset int, p_target_from time, p_target_to time, p_active boolean
) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare v_id uuid;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot kuralı düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    insert into auction.slot_rules (priority, entry_from, entry_to, day_offset, target_from, target_to, is_active)
    values (p_priority, p_entry_from, p_entry_to, p_day_offset, p_target_from, p_target_to, coalesce(p_active, true))
    returning id into v_id;
  else
    update auction.slot_rules set priority = p_priority, entry_from = p_entry_from, entry_to = p_entry_to,
      day_offset = p_day_offset, target_from = p_target_from, target_to = p_target_to, is_active = coalesce(p_active, true)
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Kural bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  perform core.write_audit('slot_rule.save', 'slot_rules', v_id::text);
  return v_id;
end $$;

create or replace function api.admin_delete_slot_rule(p_id uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot kuralı silme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  delete from auction.slot_rules where id = p_id;
  perform core.write_audit('slot_rule.delete', 'slot_rules', p_id::text);
end $$;

-- Slot bulunamayan (yayında bekleyen) ya da teklifsiz bitip pasife düşmüş ilana admin yeni slot atar.
-- Satılmış ya da sahibi tarafından reddedilmiş ilana atama yapılamaz.
create or replace function api.admin_assign_slot(p_listing uuid, p_slot uuid) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; sl auction.slots; v_id uuid;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot atama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_listing for update;
  if not found or l.kind <> 'auction' or l.status not in ('live', 'passive') then
    raise exception 'Slot atanabilecek bir açık artırma ilanı bulunamadı' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from auction.auctions where listing_id = p_listing and status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected')) then
    raise exception 'Bu ilana yeni slot atanamaz (açık artırması sürüyor ya da sonuçlanmış)' using errcode = 'invalid_parameter_value';
  end if;
  if l.status = 'passive' and not exists (select 1 from auction.auctions where listing_id = p_listing and status = 'no_bids') then
    raise exception 'Slot atanabilecek bir açık artırma ilanı bulunamadı' using errcode = 'no_data_found';
  end if;
  perform pg_advisory_xact_lock(hashtext('auction-slot-assign'));
  select * into sl from auction.slots where id = p_slot;
  if not found or not sl.is_active or sl.starts_at <= now() then
    raise exception 'Slot uygun değil' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.auctions where slot_id = p_slot and status <> 'cancelled') >= sl.capacity then
    raise exception 'Slot dolu' using errcode = 'check_violation';
  end if;
  v_id := auction._create_auction(p_listing, p_slot);
  if l.status = 'passive' then
    update auction.listings set status = 'live' where id = p_listing;
  end if;
  perform core.write_audit('auction.assign_slot', 'auctions', v_id::text, to_jsonb(l.status), to_jsonb(p_slot));
  return v_id;
end $$;

-- Yönetici ücretli açık artırma ilanını kaldıramaz. Ücretsiz ilanı gerekçeyle kaldırabilir (0004'teki işlevin yerine geçer).
create or replace function api.admin_remove_listing(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'İlan kaldırma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Gerekçe zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status in ('removed', 'sold') then
    raise exception 'İlan bulunamadı ya da kaldırılamaz' using errcode = 'no_data_found';
  end if;
  if l.kind = 'auction' then
    raise exception 'Ücretli açık artırma ilanı yönetici tarafından kaldırılamaz' using errcode = 'insufficient_privilege';
  end if;
  update auction.listings set status = 'removed', removed_at = now(), decided_by = auth.uid(), decision_note = trim(p_reason) where id = p_id;
  perform core.write_audit('listing.remove', 'listings', p_id::text, to_jsonb(l.status), to_jsonb(trim(p_reason)));
end $$;

-- Açılış fiyatı önerisi: aynı marka ve model, yakın yıl ve km, benzer hasar durumundaki SATILMIŞ araçların fiyatı.
-- Önce sıkı eşleşme (hasar durumu da benzer), yetmezse aralıklar iki katına çıkar ve hasar şartı kalkar.
-- Yalnızca toplu sayılar döner; tek tek satış gösterilmez. Öneri bağlayıcı değildir, fiyatı sahip belirler.
create or replace function api.suggest_opening_price(p_listing uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; v auction.vehicles; v_damage int;
  v_yr numeric := auction._num_setting('auction.suggest_year_range');
  v_km numeric := auction._num_setting('auction.suggest_km_percent');
  v_min int := auction._num_setting('auction.suggest_min_samples')::int;
  v_months int := auction._num_setting('auction.suggest_months')::int;
  v_level int; v_lvl int := 1; v_n int; v_low numeric; v_mid numeric; v_high numeric;
begin
  select * into l from auction.listings where id = p_listing;
  if not found or (l.owner_id is distinct from auth.uid() and not core.has_permission('auction', 'view')) then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into v from auction.vehicles where listing_id = p_listing;
  if v.model_id is null or v.model_year is null or v.km is null then
    return jsonb_build_object('available', false, 'reason', 'missing_vehicle_info', 'sample_count', 0);
  end if;
  select count(*) into v_damage from auction.vehicle_paint_parts where listing_id = p_listing and status <> 'original';

  for v_level in 1..2 loop
    v_lvl := v_level;
    select count(*), percentile_cont(0.25) within group (order by sr.price),
           percentile_cont(0.5)  within group (order by sr.price),
           percentile_cont(0.75) within group (order by sr.price)
      into v_n, v_low, v_mid, v_high
      from auction.sale_records sr
      join auction.listings sl on sl.id = sr.listing_id
      join auction.vehicles sv on sv.listing_id = sr.listing_id
     where sr.listing_id <> p_listing
       and sv.model_id = v.model_id
       and sr.sold_at >= now() - make_interval(months => v_months)
       and abs(sv.model_year - v.model_year) <= v_yr * v_level
       and abs(sv.km - v.km) <= greatest(v.km, 10000) * (v_km * v_level / 100.0)
       and (v_level = 2 or (
             sv.tramer_status is not distinct from v.tramer_status
         and abs((select count(*) from auction.vehicle_paint_parts pp where pp.listing_id = sr.listing_id and pp.status <> 'original') - v_damage) <= 2));
    exit when v_n >= v_min;
  end loop;

  if v_n < v_min then
    return jsonb_build_object('available', false, 'reason', 'not_enough_sales', 'sample_count', v_n);
  end if;
  return jsonb_build_object('available', true, 'level', v_lvl, 'sample_count', v_n,
    'suggested', round(v_mid / 1000) * 1000, 'low', round(v_low / 1000) * 1000, 'high', round(v_high / 1000) * 1000);
end $$;

-- Hazır ilanın slotunu elle değiştirme: ayar kapalıysa reddedilir, teklif gelmişse yapılamaz
create or replace function api.admin_change_slot(p_auction uuid, p_slot uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; sl auction.slots;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Slot değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if (core.get_setting('auction.manual_slot_change') #>> '{}')::boolean is not true then
    raise exception 'Elle slot değiştirme kapalı (ayar: auction.manual_slot_change)' using errcode = 'insufficient_privilege';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found or a.status <> 'scheduled' or a.bid_count > 0 then
    raise exception 'Bu açık artırmanın slotu değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  perform pg_advisory_xact_lock(hashtext('auction-slot-assign'));
  select * into sl from auction.slots where id = p_slot;
  if not found or not sl.is_active or sl.starts_at <= now() then
    raise exception 'Slot uygun değil' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.auctions where slot_id = p_slot and status <> 'cancelled' and id <> p_auction) >= sl.capacity then
    raise exception 'Slot dolu' using errcode = 'check_violation';
  end if;
  update auction.auctions set slot_id = p_slot, starts_at = sl.starts_at, ends_at = sl.ends_at where id = p_auction;
  perform core.write_audit('auction.change_slot', 'auctions', p_auction::text, to_jsonb(a.slot_id), to_jsonb(p_slot));
end $$;

-- ---------- Erişim kuralları ----------
alter table auction.slots        enable row level security;
alter table auction.slot_rules   enable row level security;
alter table auction.auctions     enable row level security;
alter table auction.seats        enable row level security;
alter table auction.bids         enable row level security;
alter table auction.sale_records enable row level security;

create policy slots_admin_select   on auction.slots        for select to authenticated using (core.has_permission('auction', 'view'));
create policy rules_admin_select   on auction.slot_rules   for select to authenticated using (core.has_permission('auction', 'view'));
create policy auctions_admin_select on auction.auctions    for select to authenticated using (core.has_permission('auction', 'view'));
create policy seats_admin_select   on auction.seats        for select to authenticated using (core.has_permission('auction', 'view'));
create policy bids_admin_select    on auction.bids         for select to authenticated using (core.has_permission('auction', 'view'));
create policy sales_admin_select   on auction.sale_records for select to authenticated using (core.has_permission('auction', 'view'));

grant select on auction.slots, auction.slot_rules, auction.auctions, auction.seats, auction.bids, auction.sale_records to authenticated;

-- İşlev erişimi: önce kapat, sonra tek tek aç (önceki dosyalardaki izinler de burada yeniden verilir)
revoke execute on all functions in schema auction, api from public, anon, authenticated;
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
  api.admin_assign_slot(uuid, uuid), api.admin_change_slot(uuid, uuid), api.suggest_opening_price(uuid)
  to authenticated;
grant execute on function api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int),
                          api.get_listing(uuid), api.get_auction(uuid), api.list_auction_bids(uuid, int, int),
                          api.list_upcoming_auctions(int, int)
  to anon, authenticated;
grant execute on function api.wallet_summary(), api.wallet_movements(text, timestamptz, timestamptz, int, int),
  api.start_topup(numeric), api.test_complete_topup(uuid, text),
  api.admin_adjust_wallet(uuid, numeric, text, text), api.finance_reconcile()
  to authenticated;
