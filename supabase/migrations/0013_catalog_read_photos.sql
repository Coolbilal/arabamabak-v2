-- 0013 Katalog okuma işlevleri ve ilan fotoğraf kovası
-- İlan formu il, ilçe, marka, model ve seçenek listelerine ihtiyaç duyar. Tablolar istemciye kapalı
-- olduğu için listeler yalnızca bu api işlevleriyle okunur (herkese açık veri, giriş gerekmez).
-- İlan fotoğrafları için herkese açık okunan, yalnızca ilan sahibinin kendi klasörüne yazabildiği kova açılır.

-- ---------- Katalog okuma (anon + authenticated) ----------
create or replace function api.list_cities() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]'::jsonb) from core.cities
$$;

create or replace function api.list_districts(p_city smallint) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
    from core.districts where city_id = p_city
$$;

-- Araç sınıfları; açık artırma ve ücretsiz ilan izni de gelir (kapalı sınıf formda seçilemez)
create or replace function api.list_vehicle_types() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', code, 'label', label, 'allow_auction', allow_auction, 'allow_free', allow_free)
                            order by sort_order), '[]'::jsonb) from core.vehicle_types
$$;

create or replace function api.list_brands(p_vehicle_type text default null) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name), '[]'::jsonb)
    from core.brands b
   where p_vehicle_type is null
      or exists (select 1 from core.brand_vehicle_types t where t.brand_id = b.id and t.vehicle_type = p_vehicle_type)
$$;

create or replace function api.list_models(p_brand integer, p_vehicle_type text default null) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
    from core.models where brand_id = p_brand and (p_vehicle_type is null or vehicle_type = p_vehicle_type)
$$;

create or replace function api.list_sub_models(p_model integer) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
    from core.sub_models where model_id = p_model
$$;

-- Seçenek grupları: fuel, gear, body, drive, color, engine_car, engine_moto
create or replace function api.list_options(p_group text) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', code, 'label', label) order by sort_order, label), '[]'::jsonb)
    from core.catalog_options
   where group_key = p_group and is_active and p_group in ('fuel', 'gear', 'body', 'drive', 'color', 'engine_car', 'engine_moto')
$$;

-- ---------- İlan fotoğraf kovası ----------
-- Herkese açık okunur (plaka fotoğrafta görünür kalır, bu kural gereğidir). En çok 8 MB; JPEG, PNG, WebP.
-- Yükleme yolu: <kullanıcı id>/<ilan id>/<dosya>. Güncelleme ve silme politikası yok.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('listing-photos', 'listing-photos', true, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy listing_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'listing-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- Fotoğraf kaydı: dosya yolu yalnızca bu ilanın kendi klasörü olabilir
create or replace function api.add_listing_photo(p_id uuid, p_path text, p_order smallint default 0) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v_id uuid;
begin
  select * into l from auction.listings where id = p_id;
  if not found or l.owner_id <> auth.uid() or l.status <> 'draft' then
    raise exception 'İlan bulunamadı ya da düzenlenemez' using errcode = 'no_data_found';
  end if;
  if p_path is null or length(p_path) < 3 or (select count(*) from auction.listing_photos where listing_id = p_id) >= auction._num_setting('listing.max_photos') then
    raise exception 'Geçersiz dosya ya da fotoğraf sınırı aşıldı' using errcode = 'invalid_parameter_value';
  end if;
  if left(p_path, 74) <> auth.uid()::text || '/' || p_id::text || '/' or position('..' in p_path) > 0 then
    raise exception 'Fotoğraf yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  insert into auction.listing_photos (listing_id, file_path, sort_order) values (p_id, p_path, coalesce(p_order, 0)) returning id into v_id;
  return v_id;
end $$;

-- Taslaktaki fotoğrafların listesi (yalnızca ilan sahibi): silme ve sıralama için kimlikleri gerekir
create or replace function api.list_listing_photos(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
begin
  if not exists (select 1 from auction.listings where id = p_id and owner_id = auth.uid()) then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'file_path', file_path, 'sort_order', sort_order)
                                    order by sort_order, created_at)
                     from auction.listing_photos where listing_id = p_id), '[]'::jsonb);
end $$;

-- ---------- Erişim ----------
grant execute on function api.list_cities(), api.list_districts(smallint), api.list_vehicle_types(), api.list_brands(text),
                          api.list_models(integer, text), api.list_sub_models(integer), api.list_options(text) to anon, authenticated;
grant execute on function api.list_listing_photos(uuid) to authenticated;
