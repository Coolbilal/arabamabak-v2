-- 0011 Liste işlevlerine açılış fiyatı ve ilan numarası (public_code) eklenir.
-- Dönüş tipi değiştiği için işlevler silinip yeniden yazılır; erişim yetkileri aynen geri verilir.
-- Bu dosya yalnızca okuma işlevlerini değiştirir, tablo ve veriye dokunmaz.

drop function api.list_upcoming_auctions(int, int);
drop function api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int);
drop function api.list_premium_listings(int);

-- Yaklaşan ve canlı açık artırmalar (opening_price ve public_code eklendi)
create or replace function api.list_upcoming_auctions(p_limit int default 24, p_offset int default 0)
returns table (listing_id uuid, auction_id uuid, listing_no bigint, title text, status text, current_price numeric,
               bid_count int, starts_at timestamptz, ends_at timestamptz, city text, brand text, model text,
               model_year smallint, km int, cover_photo text, opening_price numeric, public_code text)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, a.id, l.listing_no, l.title, a.status::text, a.current_price, a.bid_count, a.starts_at, a.ends_at,
         c.name, b.name, m.name, v.model_year, v.km,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         a.opening_price, l.public_code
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

-- Herkese açık ilan listesi (public_code eklendi)
create or replace function api.list_public_listings(
  p_kind text default null, p_vehicle_type text default null, p_city_id smallint default null,
  p_brand_id int default null, p_model_id int default null,
  p_year_min smallint default null, p_year_max smallint default null,
  p_km_max int default null, p_price_min numeric default null, p_price_max numeric default null,
  p_sort text default 'newest', p_limit int default 24, p_offset int default 0
) returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz, is_premium boolean,
  public_code text
)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.title, l.price, c.name, d.name, b.name, m.name,
         v.model_year, v.km, v.fuel, v.gear, v.vehicle_type,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select count(*) from auction.listing_photos p where p.listing_id = l.id),
         exists (select 1 from auction.listing_documents x where x.listing_id = l.id),
         l.published_at, coalesce(l.premium_until > now(), false), l.public_code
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

-- Premium vitrin (public_code eklendi)
create or replace function api.list_premium_listings(p_limit int default 12) returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz, is_premium boolean,
  public_code text
)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.title, l.price, c.name, d.name, b.name, m.name,
         v.model_year, v.km, v.fuel, v.gear, v.vehicle_type,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select count(*) from auction.listing_photos p where p.listing_id = l.id),
         exists (select 1 from auction.listing_documents x where x.listing_id = l.id),
         l.published_at, coalesce(l.premium_until > now(), false), l.public_code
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

grant execute on function api.list_upcoming_auctions(int, int),
  api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int),
  api.list_premium_listings(int)
  to anon, authenticated;
