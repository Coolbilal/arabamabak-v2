-- =====================================================================
-- 0025 Yönetim paneli: ilan onayı ve yönetimi, slotlar, açık artırma listesi (OKUMA işlevleri)
--
-- Onay, ret, kaldırma ve slot yazma işlevleri 0004 ve 0005'te zaten vardır. Yönetim paneli yalnızca
-- `api` işlevlerini çağırdığı için, yöneticinin ilanları listelemesi ve ayrıntı görmesi için okuma işlevleri eklenir.
-- Hepsi: aal2 + 'auction' alanında en az 'view' yetkisi. Yazma işlevlerinin yetki seviyesi değişmedi.
-- Tablo ve veriye dokunulmaz.
-- =====================================================================

-- ---------- İlan listesi ----------
-- p_status: null ya da 'all' = taslak hariç hepsi; 'needs_slot' = slot bekleyen açık artırma ilanları.
-- p_kind: 'free' | 'auction' | null. p_q: ilan no, ILN kodu, başlık, üye adı, e-posta, telefon ya da plaka.
create or replace function api.admin_list_listings(
  p_status text default null, p_kind text default null, p_q text default null,
  p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(trim(coalesce(p_q, '')), '');
  v_plate text;
  v_total int; v_items jsonb; v_counts jsonb;
begin
  if not core.is_aal2() or not core.has_permission('auction', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status is not null and p_status not in
     ('all', 'draft', 'pending_approval', 'live', 'passive', 'sold', 'removed', 'rejected', 'needs_slot') then
    raise exception 'Geçersiz durum' using errcode = 'invalid_parameter_value';
  end if;
  if p_kind is not null and p_kind not in ('free', 'auction') then
    raise exception 'Geçersiz ilan türü' using errcode = 'invalid_parameter_value';
  end if;
  v_plate := upper(regexp_replace(coalesce(v_q, ''), '[^0-9A-Za-z]', '', 'g'));

  drop table if exists pg_temp._al;
  create temp table _al on commit drop as
  select l.id, l.listing_no, l.city_id, l.public_code, l.kind, l.status, l.title, l.price, l.created_at, l.submitted_at,
         l.published_at, l.expires_at, l.owner_id,
         (l.status in ('live', 'passive') and l.kind = 'auction'
            and not exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected'))
            and (l.status = 'live' or exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status = 'no_bids'))
         ) as needs_slot
    from auction.listings l
   where (case when p_status is null or p_status = 'all' then l.status <> 'draft'
               when p_status = 'needs_slot' then l.status in ('live', 'passive')
               else l.status = p_status::auction.listing_status end)
     and (p_kind is null or l.kind = p_kind::auction.listing_kind)
     and (v_q is null
          or l.listing_no::text = v_q
          or l.public_code ilike '%' || v_q || '%'
          or l.title ilike '%' || v_q || '%'
          or exists (select 1 from core.profiles p where p.id = l.owner_id
                      and (p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%' or p.phone like '%' || v_q || '%'))
          or (length(v_plate) >= 5 and exists (select 1 from auction.vehicle_private vp where vp.listing_id = l.id and vp.plate = v_plate)));
  if p_status = 'needs_slot' then delete from pg_temp._al where not needs_slot; end if;

  select count(*) into v_total from pg_temp._al;

  select coalesce(jsonb_object_agg(status::text, n), '{}'::jsonb) into v_counts
    from (select status, count(*) n from auction.listings group by status) c;

  select coalesce(jsonb_agg(t.item order by t.rn), '[]'::jsonb) into v_items
  from (
    select row_number() over (order by (case when a.status = 'pending_approval' then 0 else 1 end),
                                       (case when a.status = 'pending_approval' then extract(epoch from coalesce(a.submitted_at, a.created_at))
                                             else -extract(epoch from coalesce(a.submitted_at, a.created_at)) end),
                                       (case when a.status = 'pending_approval' then a.listing_no else -a.listing_no end)) as rn,
           jsonb_build_object(
             'id', a.id, 'listing_no', a.listing_no, 'public_code', a.public_code, 'kind', a.kind, 'status', a.status,
             'title', a.title, 'price', a.price, 'created_at', a.created_at, 'submitted_at', a.submitted_at,
             'published_at', a.published_at, 'expires_at', a.expires_at, 'needs_slot', a.needs_slot,
             'owner_name', p.full_name, 'owner_type', p.account_type::text,
             'city', (select c.name from core.cities c where c.id = a.city_id),
             'brand', (select b.name from core.brands b where b.id = v.brand_id),
             'model', (select m.name from core.models m where m.id = v.model_id),
             'sub_model_name', v.sub_model_name, 'model_year', v.model_year, 'km', v.km,
             'thumb', (select ph.file_path from auction.listing_photos ph where ph.listing_id = a.id order by ph.sort_order, ph.created_at limit 1),
             'photo_count', (select count(*) from auction.listing_photos ph where ph.listing_id = a.id),
             'auction_status', (select au.status::text from auction.auctions au where au.listing_id = a.id order by au.created_at desc limit 1),
             'auction_starts_at', (select au.starts_at from auction.auctions au where au.listing_id = a.id order by au.created_at desc limit 1)
           ) as item
      from pg_temp._al a
      join core.profiles p on p.id = a.owner_id
      left join auction.vehicles v on v.listing_id = a.id
     order by 1
     limit v_lim offset v_off
  ) t;

  return jsonb_build_object('total', v_total, 'counts', v_counts, 'items', v_items);
end $$;
revoke execute on function api.admin_list_listings(text, text, text, int, int) from public, anon;
grant execute on function api.admin_list_listings(text, text, text, int, int) to authenticated;

-- ---------- İlan ayrıntısı (yönetici) ----------
-- Herkese açık ayrıntının üstüne: üye bilgisi, plaka (her görüntüleme denetim kaydına yazılır), karar bilgisi,
-- açık artırma geçmişi, onay kontrol listesi. Plaka yalnızca yönetim panelinde görünür; sitede asla.
create or replace function api.admin_get_listing(p_id uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; r jsonb; v_min int; v_plate text; v_owner jsonb;
begin
  if not core.is_aal2() or not core.has_permission('auction', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_id;
  if not found then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  r := coalesce(api.get_listing(p_id), '{}'::jsonb);
  select plate into v_plate from auction.vehicle_private where listing_id = p_id;
  v_min := coalesce((core.get_setting('listing.min_photos') #>> '{}')::int, 5);

  select jsonb_build_object(
      'id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
      'phone_verified', p.phone_verified_at is not null, 'account_type', p.account_type::text, 'status', p.status::text,
      'created_at', p.created_at,
      'corporate_name', (select cp.short_name from core.corporate_profiles cp where cp.user_id = p.id and cp.status = 'approved'),
      'listings_total', (select count(*) from auction.listings x where x.owner_id = p.id and x.status <> 'draft'),
      'listings_sold', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'sold'),
      'listings_rejected', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'rejected'),
      'listings_removed', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'removed'))
    into v_owner from core.profiles p where p.id = l.owner_id;

  if v_plate is not null then
    perform core.write_audit('listing.view_plate', 'listings', p_id::text);
  end if;

  return r || jsonb_build_object(
    'owner', v_owner,
    'plate', v_plate,
    'created_at', l.created_at, 'submitted_at', l.submitted_at, 'removed_at', l.removed_at,
    'decision_note', l.decision_note,
    'decided_by_name', (select full_name from core.profiles where id = l.decided_by),
    'fee_paid', l.fee_journal_id is not null,
    'min_photos', v_min,
    'photo_count', (select count(*) from auction.listing_photos where listing_id = p_id),
    'auctions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'status', a.status::text, 'starts_at', a.starts_at, 'ends_at', a.ends_at, 'slot_id', a.slot_id,
        'opening_price', a.opening_price, 'current_price', a.current_price, 'bid_count', a.bid_count,
        'last_bidder', (select full_name from core.profiles where id = a.last_bidder_id),
        'confirm_deadline', a.confirm_deadline, 'decided_at', a.decided_at, 'decided_by_system', a.decided_by_system)
        order by a.created_at desc) from auction.auctions a where a.listing_id = p_id), '[]'::jsonb),
    'needs_slot', (l.kind = 'auction' and l.status in ('live', 'passive')
        and not exists (select 1 from auction.auctions a where a.listing_id = p_id and a.status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected'))
        and (l.status = 'live' or exists (select 1 from auction.auctions a where a.listing_id = p_id and a.status = 'no_bids'))));
end $$;
revoke execute on function api.admin_get_listing(uuid) from public, anon;
grant execute on function api.admin_get_listing(uuid) to authenticated;

-- ---------- Slotlar ----------
-- Verilen iki gün (İstanbul günü, dahil) arasındaki slotlar, doluluk ve içindeki açık artırmalarla. En çok 62 gün.
create or replace function api.admin_list_slots(p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if not core.is_aal2() or not core.has_permission('auction', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 62 then
    raise exception 'Tarih aralığı geçersiz (en çok 62 gün)' using errcode = 'invalid_parameter_value';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'capacity', s.capacity, 'is_active', s.is_active,
      'used', (select count(*) from auction.auctions a where a.slot_id = s.id and a.status <> 'cancelled'),
      'auctions', coalesce((select jsonb_agg(jsonb_build_object(
            'id', a.id, 'listing_id', a.listing_id, 'status', a.status::text, 'bid_count', a.bid_count,
            'title', l.title, 'public_code', l.public_code) order by a.created_at)
          from auction.auctions a join auction.listings l on l.id = a.listing_id
         where a.slot_id = s.id and a.status <> 'cancelled'), '[]'::jsonb))
      order by s.starts_at)
    from auction.slots s
   where (s.starts_at at time zone 'Europe/Istanbul')::date between p_from and p_to), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_slots(date, date) from public, anon;
grant execute on function api.admin_list_slots(date, date) to authenticated;

create or replace function api.admin_list_slot_rules() returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if not core.is_aal2() or not core.has_permission('auction', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'priority', r.priority, 'entry_from', to_char(r.entry_from, 'HH24:MI'), 'entry_to', to_char(r.entry_to, 'HH24:MI'),
      'day_offset', r.day_offset, 'target_from', to_char(r.target_from, 'HH24:MI'), 'target_to', to_char(r.target_to, 'HH24:MI'),
      'is_active', r.is_active) order by r.priority, r.created_at) from auction.slot_rules r), '[]'::jsonb);
end $$;
revoke execute on function api.admin_list_slot_rules() from public, anon;
grant execute on function api.admin_list_slot_rules() to authenticated;

-- ---------- Açık artırma listesi ----------
create or replace function api.admin_list_auctions(p_status text default null, p_q text default null, p_limit int default 25, p_offset int default 0)
returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(trim(coalesce(p_q, '')), '');
  v_total int; v_items jsonb; v_counts jsonb;
begin
  if not core.is_aal2() or not core.has_permission('auction', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status is not null and p_status not in ('all', 'scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected', 'no_bids', 'cancelled') then
    raise exception 'Geçersiz durum' using errcode = 'invalid_parameter_value';
  end if;
  select count(*) into v_total
    from auction.auctions a join auction.listings l on l.id = a.listing_id
   where (p_status is null or p_status = 'all' or a.status = p_status::auction.auction_status)
     and (v_q is null or l.listing_no::text = v_q or l.public_code ilike '%' || v_q || '%' or l.title ilike '%' || v_q || '%');
  select coalesce(jsonb_object_agg(status::text, n), '{}'::jsonb) into v_counts
    from (select status, count(*) n from auction.auctions group by status) c;
  select coalesce(jsonb_agg(q.x order by q.rn), '[]'::jsonb) into v_items from (
    select row_number() over (order by (case when a.status in ('live', 'awaiting_owner') then 0 when a.status = 'scheduled' then 1 else 2 end),
                                       (case when a.status in ('live', 'awaiting_owner', 'scheduled') then extract(epoch from a.starts_at)
                                             else -extract(epoch from a.starts_at) end)) as rn,
           jsonb_build_object(
             'id', a.id, 'listing_id', l.id, 'listing_no', l.listing_no, 'public_code', l.public_code, 'title', l.title,
             'status', a.status::text, 'starts_at', a.starts_at, 'ends_at', a.ends_at,
             'opening_price', a.opening_price, 'current_price', a.current_price, 'bid_count', a.bid_count,
             'last_bidder', (select full_name from core.profiles where id = a.last_bidder_id),
             'owner_name', (select full_name from core.profiles where id = l.owner_id),
             'seat_count', (select count(*) from auction.seats s where s.auction_id = a.id and s.status = 'seated'),
             'confirm_deadline', a.confirm_deadline, 'decided_by_system', a.decided_by_system) as x
      from auction.auctions a join auction.listings l on l.id = a.listing_id
     where (p_status is null or p_status = 'all' or a.status = p_status::auction.auction_status)
       and (v_q is null or l.listing_no::text = v_q or l.public_code ilike '%' || v_q || '%' or l.title ilike '%' || v_q || '%')
     order by 1
     limit v_lim offset v_off
  ) q;
  return jsonb_build_object('total', v_total, 'counts', v_counts, 'items', v_items);
end $$;
revoke execute on function api.admin_list_auctions(text, text, int, int) from public, anon;
grant execute on function api.admin_list_auctions(text, text, int, int) to authenticated;
