-- 0060 ilan arama (YALNIZCA OKUMA: tablo ve veriye dokunmaz)
-- Anasayfadaki arama kutusu: ilan başlığı, marka, model, alt model, il, ilçe, ilan kodu (ILN-XXXXXX) ve ilan numarasında arar.
-- Yazım: büyük/küçük harf ve Türkçe harf farkı yok ("sisli" = "Şişli", "IBIZA" = "Ibiza").
-- Her kelime ayrı aranır ve HEPSİ bir yerde geçmelidir ("corolla ankara" = Ankara'daki Corolla).
-- Kural: yayındaki ilanlar, kullanıcının engellediği satıcılar gizli (list_public_listings ile aynı), en az 2 karakter.

-- Harf farkını kaldıran yardımcı (iç işlev, kimseye açık değil)
create or replace function core._fold(p_text text) returns text
language sql immutable parallel safe set search_path = pg_temp as $$
  select lower(translate(coalesce(p_text, ''), 'İIıŞşĞğÜüÖöÇç', 'iiissgguuoocc'))
$$;
revoke all on function core._fold(text) from public, anon, authenticated;

create or replace function api.search_listings(p_q text, p_kind text default null, p_limit int default 24, p_offset int default 0)
returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz, is_premium boolean,
  public_code text
)
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare
  v_tokens text[];
begin
  -- Kelimelere ayır (en çok 6), her biri en az 1 karakter; LIKE özel karakterleri etkisiz hale getirilir
  select coalesce(array_agg(replace(replace(replace(t, '\', ''), '%', ''), '_', '')), '{}')
    into v_tokens
    from (select t from unnest(regexp_split_to_array(core._fold(trim(coalesce(p_q, ''))), '\s+')) as t
           where length(t) >= 1 limit 6) x;
  v_tokens := array(select t from unnest(v_tokens) t where t <> '');
  if length(trim(coalesce(p_q, ''))) < 2 or coalesce(array_length(v_tokens, 1), 0) = 0 then
    return;
  end if;

  return query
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
   where l.status = 'live' and not core._blocked_by_me(l.owner_id)
     and (p_kind is null or l.kind::text = p_kind)
     and not exists (
       select 1 from unnest(v_tokens) tok
        where position(tok in core._fold(
                coalesce(l.title, '') || ' ' || coalesce(b.name, '') || ' ' || coalesce(m.name, '') || ' ' ||
                coalesce(v.sub_model_name, '') || ' ' || coalesce(c.name, '') || ' ' || coalesce(d.name, '') || ' ' ||
                coalesce(l.public_code, '') || ' ' || l.listing_no::text || ' ' || coalesce(v.model_year::text, ''))) = 0)
   order by case when coalesce(l.premium_until > now(), false) then 0 else 1 end, l.published_at desc
   limit least(greatest(coalesce(p_limit, 24), 1), 100)
   offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

revoke all on function api.search_listings(text, text, int, int) from public;
grant execute on function api.search_listings(text, text, int, int) to anon, authenticated;
