-- 0016 Araç donanım ve özellik listesi
-- Güvenlik, iç donanım, dış donanım, multimedya, konfor gibi gruplar ve maddeleri admin yönetir
-- (ekler, adını değiştirir, sırasını verir, pasife alır). İlan sahibi formda istediği maddeleri işaretler.
-- İşaretlemek isteğe bağlıdır. Maddeler araç sınıfına göre sınırlandırılabilir (boş = tüm sınıflar).

create table core.feature_groups (
  id         int generated always as identity primary key,
  name       text not null,
  sort_order int  not null default 0,
  is_active  boolean not null default true
);
create unique index feature_groups_name_uq on core.feature_groups (lower(name));

create table core.features (
  id            int generated always as identity primary key,
  group_id      int  not null references core.feature_groups(id) on delete cascade,
  name          text not null,
  sort_order    int  not null default 0,
  is_active     boolean not null default true,
  vehicle_types text[] not null default '{}'      -- boş: tüm araç sınıfları
);
create unique index features_name_uq on core.features (group_id, lower(name));

create table auction.listing_features (
  listing_id uuid not null references auction.listings(id) on delete cascade,
  feature_id int  not null references core.features(id),
  primary key (listing_id, feature_id)
);
create index listing_features_feature_idx on auction.listing_features (feature_id);

alter table core.feature_groups       enable row level security;
alter table core.features             enable row level security;
alter table auction.listing_features  enable row level security;
create policy feature_groups_read on core.feature_groups for select to anon, authenticated using (true);
create policy features_read       on core.features       for select to anon, authenticated using (true);
create policy listing_features_admin_select on auction.listing_features for select to authenticated using (core.has_permission('auction', 'view'));

-- ---------- Başlangıç listesi (admin sonradan değiştirir) ----------
do $$
declare g int; ord int := 0; grp record; item text; n int;
begin
  for grp in select * from (values
    ('Güvenlik', array['ABS','ESP / çekiş kontrolü','Sürücü hava yastığı','Yolcu hava yastığı','Yan hava yastığı','Perde hava yastığı','Diz hava yastığı',
      'Yokuş kalkış desteği','Şerit takip sistemi','Kör nokta uyarı sistemi','Ön çarpışma uyarı ve acil fren sistemi','Yaya algılama','Yorgunluk algılama',
      'Lastik basınç sensörü','Immobilizer','Merkezi kilit','Alarm','ISOFIX çocuk koltuğu bağlantısı','Çocuk kilidi']),
    ('İç donanım', array['Deri koltuk','Isıtmalı ön koltuklar','Soğutmalı koltuk','Elektrikli ön koltuklar','Hafızalı sürücü koltuğu','Masajlı koltuk',
      'Deri direksiyon','Isıtmalı direksiyon','Direksiyon üzerinde kumandalar','Katlanabilir arka koltuk','Ön kol dayama','Arka kol dayama',
      'Ambiyans aydınlatma','Dijital gösterge paneli','Elektrikli camlar']),
    ('Dış donanım', array['Alüminyum jant','LED far','Xenon far','LED gündüz farı','Sis farı','Otomatik far','Far yıkama','Cam tavan','Panoramik cam tavan',
      'Elektrikli katlanır aynalar','Isıtmalı aynalar','Ön park sensörü','Arka park sensörü','Geri görüş kamerası','360 derece kamera','Çeki demiri','Tavan rayı',
      'Elektrikli bagaj kapağı','Yağmur sensörü','Fümeli cam']),
    ('Multimedya', array['Radyo / MP3','Bluetooth','USB / AUX girişi','Navigasyon','Dokunmatik ekran','Apple CarPlay','Android Auto','Kablosuz şarj',
      'Yüksek kaliteli ses sistemi','Arka koltuk eğlence sistemi','Sesli komut','Head-up display']),
    ('Konfor ve sürüş', array['Klima','Otomatik klima','Çift bölgeli klima','Arka klima çıkışı','Hız sabitleyici','Adaptif hız sabitleyici','Dur-kalk sistemi',
      'Anahtarsız giriş ve çalıştırma','Otomatik park sistemi','Hız sınırlayıcı','Sürüş modları','Havalı süspansiyon','Elektrikli el freni','Ayarlanabilir direksiyon'])
  ) as t(name, items)
  loop
    ord := ord + 10;
    insert into core.feature_groups (name, sort_order) values (grp.name, ord) returning id into g;
    n := 0;
    foreach item in array grp.items loop
      n := n + 10;
      insert into core.features (group_id, name, sort_order) values (g, item, n);
    end loop;
  end loop;
end $$;

-- ---------- Herkese açık okuma ----------
create or replace function api.list_features(p_vehicle_type text default null) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'items', i.items) order by g.sort_order, g.id), '[]'::jsonb)
    from core.feature_groups g
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name) order by f.sort_order, f.name), '[]'::jsonb) as items,
             count(*) as n
        from core.features f
       where f.group_id = g.id and f.is_active
         and (cardinality(f.vehicle_types) = 0 or p_vehicle_type is null or p_vehicle_type = any (f.vehicle_types))
    ) i
   where g.is_active and i.n > 0
$$;

-- ---------- İlan sahibi: işaretlenenleri kaydet (öncekilerin yerine geçer) ----------
create or replace function api.set_listing_features(p_id uuid, p_ids integer[]) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v auction.vehicles; ids int[] := coalesce(p_ids, '{}'); n int;
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Yalnızca taslak ilan düzenlenebilir' using errcode = 'insufficient_privilege';
  end if;
  select * into v from auction.vehicles where listing_id = p_id;
  ids := (select coalesce(array_agg(distinct x), '{}') from unnest(ids) x);
  select count(*) into n from core.features f join core.feature_groups g on g.id = f.group_id
   where f.id = any (ids) and f.is_active and g.is_active
     and (cardinality(f.vehicle_types) = 0 or v.vehicle_type = any (f.vehicle_types));
  if n <> cardinality(ids) then
    raise exception 'Geçersiz donanım seçimi' using errcode = 'invalid_parameter_value';
  end if;
  delete from auction.listing_features where listing_id = p_id;
  insert into auction.listing_features (listing_id, feature_id) select p_id, x from unnest(ids) x;
end $$;

-- ---------- İlan ayrıntısı: donanım listesi eklendi (0007 sürümü + features) ----------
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
    'id', l.id, 'listing_no', l.listing_no, 'public_code', l.public_code, 'kind', l.kind, 'status', l.status,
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
                             from auction.listing_documents where listing_id = p_id), '[]'::jsonb),
    'features', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'group_id', g.id, 'group', g.name)
                                           order by g.sort_order, g.id, f.sort_order, f.name)
                            from auction.listing_features lf
                            join core.features f on f.id = lf.feature_id
                            join core.feature_groups g on g.id = f.group_id
                           where lf.listing_id = p_id), '[]'::jsonb)
  );
  if l.owner_id = auth.uid() then
    r := r || jsonb_build_object('is_owner', true);
  end if;
  return r;
end $$;

-- ---------- Yönetici (ayarlar alanı, düzenleme, aal2) ----------
create or replace function api.admin_features() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  perform core._catalog_guard('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', g.id, 'name', g.name, 'sort_order', g.sort_order, 'is_active', g.is_active,
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'sort_order', f.sort_order,
                                                             'is_active', f.is_active, 'vehicle_types', to_jsonb(f.vehicle_types))
                                          order by f.sort_order, f.name) from core.features f where f.group_id = g.id), '[]'::jsonb))
      order by g.sort_order, g.id) from core.feature_groups g), '[]'::jsonb);
end $$;

create or replace function api.admin_save_feature_group(p_id integer, p_name text, p_sort integer default 0, p_active boolean default true) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; n text := core._catalog_name(p_name, 'Grup'); old jsonb;
begin
  perform core._catalog_guard('edit');
  if exists (select 1 from core.feature_groups where lower(name) = lower(n) and id is distinct from v_id) then
    raise exception 'Bu grup zaten var: %', n using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    insert into core.feature_groups (name, sort_order, is_active) values (n, coalesce(p_sort, 0), coalesce(p_active, true)) returning id into v_id;
  else
    select to_jsonb(g) into old from core.feature_groups g where id = v_id;
    if old is null then raise exception 'Grup bulunamadı' using errcode = 'no_data_found'; end if;
    update core.feature_groups set name = n, sort_order = coalesce(p_sort, 0), is_active = coalesce(p_active, true) where id = v_id;
  end if;
  perform core.write_audit('catalog.feature_group.save', 'feature_groups', v_id::text, old,
                           jsonb_build_object('name', n, 'sort_order', coalesce(p_sort, 0), 'is_active', coalesce(p_active, true)));
  return v_id;
end $$;

create or replace function api.admin_save_feature(p_id integer, p_group integer, p_name text, p_sort integer default 0,
                                                  p_active boolean default true, p_vehicle_types text[] default '{}') returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; n text := core._catalog_name(p_name, 'Donanım'); old jsonb; vt text[] := coalesce(p_vehicle_types, '{}'); t text; g int := p_group;
begin
  perform core._catalog_guard('edit');
  foreach t in array vt loop
    if not exists (select 1 from core.vehicle_types where code = t) then
      raise exception 'Geçersiz araç sınıfı: %', t using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if v_id is not null then
    select to_jsonb(f), f.group_id into old, g from core.features f where id = v_id;
    if old is null then raise exception 'Donanım bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  if not exists (select 1 from core.feature_groups where id = g) then
    raise exception 'Grup bulunamadı' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from core.features where group_id = g and lower(name) = lower(n) and id is distinct from v_id) then
    raise exception 'Bu donanım grupta zaten var: %', n using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    insert into core.features (group_id, name, sort_order, is_active, vehicle_types)
      values (g, n, coalesce(p_sort, 0), coalesce(p_active, true), vt) returning id into v_id;
  else
    update core.features set name = n, sort_order = coalesce(p_sort, 0), is_active = coalesce(p_active, true), vehicle_types = vt where id = v_id;
  end if;
  perform core.write_audit('catalog.feature.save', 'features', v_id::text, old,
                           jsonb_build_object('name', n, 'group_id', g, 'is_active', coalesce(p_active, true), 'vehicle_types', to_jsonb(vt)));
  return v_id;
end $$;

grant execute on function api.list_features(text) to anon, authenticated;
grant execute on function api.set_listing_features(uuid, integer[]), api.admin_features(),
  api.admin_save_feature_group(integer, text, integer, boolean),
  api.admin_save_feature(integer, integer, text, integer, boolean, text[]) to authenticated;
