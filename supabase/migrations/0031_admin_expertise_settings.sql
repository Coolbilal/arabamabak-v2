-- 0031 Ekspertiz ayarları ekranı için okuma ve toplu işlevler
-- Tablo ve veriye dokunmaz. Paket, fiyat yöntemi, tek mesafe ve bayi yazma işlevleri 0007'de zaten var.
-- Eklenenler: kapalı paketler dahil liste, mesafe listesi + toplu yükleme, il anahtarları listesi ve api sarmalayıcısı.

-- Tüm paketler (kapalılar dahil) + kaç talepte kullanıldı
create or replace function api.admin_expertise_packages() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'description', p.description,
            'price', p.price, 'is_default', p.is_default, 'is_active', p.is_active, 'sort_order', p.sort_order,
            'used', (select count(*) from expertise.requests r where r.package_id = p.id)) order by p.sort_order, p.name)
          from expertise.packages p), '[]'::jsonb);
end $$;

-- Mesafe tablosu: il adıyla, süzülebilir, sayfalı (3240 çift)
create or replace function api.admin_expertise_distances(
  p_city smallint default null, p_limit int default 100, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_total int; v_items jsonb;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select count(*) into v_total from expertise.city_distances d where p_city is null or d.city_a = p_city or d.city_b = p_city;
  select coalesce(jsonb_agg(jsonb_build_object('a', z.city_a, 'a_name', z.an, 'b', z.city_b, 'b_name', z.bn, 'km', z.km,
           'updated_at', z.updated_at) order by z.an, z.bn), '[]'::jsonb) into v_items from (
    select d.city_a, ca.name an, d.city_b, cb.name bn, d.km, d.updated_at
      from expertise.city_distances d
      join core.cities ca on ca.id = d.city_a join core.cities cb on cb.id = d.city_b
     where p_city is null or d.city_a = p_city or d.city_b = p_city
     order by ca.name, cb.name
     limit least(greatest(coalesce(p_limit, 100), 1), 5000) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('total', v_total, 'items', v_items);
end $$;

-- Toplu mesafe yükleme: [{"a":"İstanbul","b":"Ankara","km":450}, ...] il adı (harf duyarsız) ya da plaka kodu
create or replace function api.admin_import_distances(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r jsonb; i int := 0; ok int := 0; v_a smallint; v_b smallint; v_km int; errs jsonb := '[]'::jsonb;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Mesafe düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 4000 then
    raise exception 'En çok 4000 satır yüklenebilir' using errcode = 'invalid_parameter_value';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      select id into v_a from core.cities where lower(name) = lower(trim(r ->> 'a')) or id::text = trim(r ->> 'a') limit 1;
      select id into v_b from core.cities where lower(name) = lower(trim(r ->> 'b')) or id::text = trim(r ->> 'b') limit 1;
      v_km := (r ->> 'km')::int;
      if v_a is null or v_b is null then raise exception 'İl bulunamadı'; end if;
      if v_a = v_b or v_km is null or v_km < 0 or v_km > 5000 then raise exception 'İller farklı, mesafe 0-5000 km olmalı'; end if;
      insert into expertise.city_distances (city_a, city_b, km) values (least(v_a, v_b), greatest(v_a, v_b), v_km)
      on conflict (city_a, city_b) do update set km = excluded.km, updated_at = now();
      ok := ok + 1;
    exception when others then
      if jsonb_array_length(errs) < 50 then
        errs := errs || jsonb_build_array(jsonb_build_object('row', i, 'error', sqlerrm));
      end if;
    end;
  end loop;
  perform core.write_audit('expertise.distance_import', 'city_distances', null, null, jsonb_build_object('ok', ok, 'rows', i));
  return jsonb_build_object('ok', ok, 'rows', i, 'errors', errs);
end $$;

-- İl anahtarları: her il için ekspertiz açık mı, aktif vale ve bayi sayısı
create or replace function api.admin_city_services() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('city_id', c.id, 'city', c.name, 'enabled', coalesce(f.enabled, false),
            'valets', (select count(*) from expertise.valets v where v.city_id = c.id and v.status = 'active'),
            'dealers', (select count(*) from expertise.dealers d where d.city_id = c.id and d.is_active),
            'updated_at', f.updated_at) order by c.name)
          from core.cities c left join core.city_service_flags f on f.city_id = c.id and f.service = 'expertise'), '[]'::jsonb);
end $$;

-- İl anahtarını aç/kapat (kural core.set_city_service içinde: açmak için ilde aktif vale ve bayi şart)
create or replace function api.admin_set_city_service(p_city smallint, p_enabled boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  perform core.set_city_service(p_city, 'expertise', coalesce(p_enabled, false));
end $$;

revoke execute on function
  api.admin_expertise_packages(), api.admin_expertise_distances(smallint, int, int), api.admin_import_distances(jsonb),
  api.admin_city_services(), api.admin_set_city_service(smallint, boolean) from public, anon;
grant execute on function
  api.admin_expertise_packages(), api.admin_expertise_distances(smallint, int, int), api.admin_import_distances(jsonb),
  api.admin_city_services(), api.admin_set_city_service(smallint, boolean) to authenticated;
