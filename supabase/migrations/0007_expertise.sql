-- =====================================================================
-- 0007 EKSPERTİZ (B modülü), VALE, BAYİ
-- Kararlar (belge: "Ekspertiz, vale, bayi ve modül anahtarları" + 21 Aralık görüşmesi):
--  * Ekspertiz paketleri: ad, açıklama (neler kontrol edilir), fiyat; admin düzenler. Standart paket her zaman vardır;
--    kullanıcı paket seçmezse standart paket uygulanır. Paket fiyatı kapsamın toplam hizmet bedelidir; kullanıcı vale ve
--    bayi kalemlerini görmez, tek "hizmet bedeli" öder.
--  * Fiyat yöntemi adminden: "flat" (yalnızca paket fiyatı) ya da "distance" (paket fiyatı + mesafe bandı sayısı x bant ücreti).
--    Mesafe: formda yazılan aracın bulunduğu il ile ekspertizin yapılacağı bayinin ili arasındadır (üyenin kayıt adresi değil).
--    81 il mesafe tablosu adminden düzenlenir (ilk değerler yaklaşık yol mesafesidir).
--  * Franchise bayi işi reddedemez. Vale reddedebilir; ret kayda geçer.
--  * Araç teslim alındıktan sonra iptalde ödenen ücretin yüzdesi (adminden, başlangıçta 0) kesilir, kalanı iade edilir.
--  * Talep kodu ve ilan numarası rastgele harf ve rakamdır (EKS-XXXXXX, ILN-XXXXXX).
--  * Vale ve bayi başvuruları anonim yapılır; admin onaylar; hesap açma sunucuda (service_role) yapılır ve activate_* işleviyle bağlanır.
--  * Ekspertiz ili ancak o ilde aktif vale ve aktif bayi varsa açılabilir.
-- =====================================================================

grant usage on schema expertise to authenticated, service_role;

-- ---------- Rastgele kod (karışan harf ve rakamlar yok: 0 O 1 I L) ----------
create or replace function core.random_code(p_prefix text, p_len int default 6) returns text
language plpgsql volatile set search_path = pg_catalog, pg_temp as $$
declare a constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; r text := ''; b bytea := extensions.gen_random_bytes(p_len); i int;
begin
  for i in 0 .. p_len - 1 loop r := r || substr(a, (get_byte(b, i) % 31) + 1, 1); end loop;
  return p_prefix || '-' || r;
end $$;

-- İlan numarası (herkese görünen kod): mevcut sıralı listing_no iç kullanımda kalır
alter table auction.listings add column public_code text unique default core.random_code('ILN', 6);
update auction.listings set public_code = core.random_code('ILN', 6) where public_code is null;
alter table auction.listings alter column public_code set not null;

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('expertise.pricing_mode',        '"flat"', 'text',   'expertise', true,  'Ekspertiz fiyat yöntemi: flat (yalnızca paket fiyatı) ya da distance (paket fiyatı + mesafe ücreti)'),
  ('expertise.distance_band_km',    '100',    'number', 'expertise', false, 'Mesafe bandı uzunluğu (km). Mesafe bu uzunluğa bölünüp yukarı yuvarlanır.'),
  ('expertise.distance_band_fee',   '0',      'number', 'expertise', false, 'Mesafe bandı başına ek ücret (TL). HENÜZ BELİRLENMEDİ.'),
  ('expertise.cancel_deduct_percent','0',     'number', 'expertise', true,  'Araç teslim alındıktan sonra iptalde kesilecek yüzde. HENÜZ BELİRLENMEDİ.'),
  ('expertise.min_photos',          '4',      'number', 'expertise', false, 'Valenin araç alırken ve geri verirken çekmesi gereken en az fotoğraf sayısı'),
  ('expertise.application_daily_cap','100',   'number', 'expertise', false, 'Günlük en fazla vale ve bayi başvurusu (kötüye kullanıma karşı)');

-- ---------- Paketler ----------
create table expertise.packages (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(trim(name)) >= 2),
  description text not null default '',
  price       numeric(14,2) not null default 0 check (price >= 0),
  is_default  boolean not null default false,
  is_active   boolean not null default true,
  sort_order  int not null default 100,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (not is_default or is_active)
);
create unique index expertise_packages_one_default on expertise.packages ((true)) where is_default;
create trigger expertise_packages_touch before update on expertise.packages
  for each row execute function core.touch_updated_at();
insert into expertise.packages (name, description, price, is_default, sort_order)
values ('Standart', 'Standart ekspertiz paketi. Kapsamı yönetici tarafından düzenlenir.', 0, true, 10);

-- ---------- İl mesafe tablosu ----------
create table expertise.city_distances (
  city_a smallint not null references core.cities(id),
  city_b smallint not null references core.cities(id),
  km     int not null check (km >= 0),
  updated_at timestamptz not null default now(),
  primary key (city_a, city_b),
  check (city_a < city_b)
);

-- İlk değerler: il merkezleri arası kuş uçuşu x 1,25 (yol katsayısı), 5 km'ye yuvarlı. Yönetici düzeltebilir.
insert into expertise.city_distances (city_a, city_b, km)
with c(id, lat, lon) as (values
 (1,37.00,35.32),(2,37.76,38.28),(3,38.76,30.54),(4,39.72,43.05),(5,40.65,35.83),(6,39.93,32.86),(7,36.90,30.70),(8,41.18,41.82),
 (9,37.85,27.84),(10,39.65,27.89),(11,40.15,29.98),(12,38.88,40.50),(13,38.40,42.11),(14,40.73,31.61),(15,37.72,30.29),(16,40.19,29.06),
 (17,40.15,26.41),(18,40.60,33.62),(19,40.55,34.95),(20,37.78,29.09),(21,37.91,40.24),(22,41.68,26.56),(23,38.67,39.22),(24,39.75,39.49),
 (25,39.90,41.27),(26,39.78,30.52),(27,37.07,37.38),(28,40.91,38.39),(29,40.46,39.48),(30,37.58,43.74),(31,36.40,36.35),(32,37.76,30.55),
 (33,36.80,34.64),(34,41.01,28.98),(35,38.42,27.14),(36,40.60,43.10),(37,41.38,33.78),(38,38.73,35.49),(39,41.74,27.22),(40,39.15,34.17),
 (41,40.77,29.92),(42,37.87,32.48),(43,39.42,29.98),(44,38.35,38.31),(45,38.61,27.43),(46,37.58,36.94),(47,37.31,40.74),(48,37.22,28.36),
 (49,38.74,41.49),(50,38.62,34.71),(51,37.97,34.68),(52,40.98,37.88),(53,41.02,40.52),(54,40.69,30.44),(55,41.29,36.33),(56,37.93,41.94),
 (57,42.03,35.15),(58,39.75,37.02),(59,40.98,27.51),(60,40.31,36.55),(61,41.00,39.72),(62,39.11,39.55),(63,37.16,38.80),(64,38.68,29.41),
 (65,38.50,43.38),(66,39.82,34.81),(67,41.46,31.80),(68,38.37,34.03),(69,40.26,40.23),(70,37.18,33.22),(71,39.85,33.51),(72,37.89,41.13),
 (73,37.52,42.46),(74,41.64,32.34),(75,41.11,42.70),(76,39.92,44.04),(77,40.65,29.27),(78,41.20,32.62),(79,36.72,37.12),(80,37.07,36.25),(81,40.84,31.16))
select a.id::smallint, b.id::smallint,
       (round((2 * 6371 * asin(sqrt(power(sin(radians(b.lat - a.lat) / 2), 2)
              + cos(radians(a.lat)) * cos(radians(b.lat)) * power(sin(radians(b.lon - a.lon) / 2), 2))) * 1.25) / 5) * 5)::int
  from c a join c b on a.id < b.id;

create or replace function expertise._distance_km(p_a smallint, p_b smallint) returns int
language sql stable security definer set search_path = expertise, pg_temp as $$
  select case when p_a = p_b then 0
              else (select km from expertise.city_distances where city_a = least(p_a, p_b) and city_b = greatest(p_a, p_b)) end
$$;

-- ---------- Bayiler (franchise ve anlaşmalı firmalar) ----------
create table expertise.dealers (
  id           uuid primary key default gen_random_uuid(),
  kind         text not null check (kind in ('franchise', 'contracted')),
  name         text not null check (length(trim(name)) >= 2),
  city_id      smallint not null references core.cities(id),
  district_id  int references core.districts(id),
  address      text,
  phone        text,
  contact_name text,
  user_id      uuid unique references core.profiles(id),       -- yalnızca franchise: panel girişi
  iban_enc     bytea,                                           -- şifreli; yalnızca admin ekler ve görüntüler
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  check (kind = 'franchise' or user_id is null)
);
create index dealers_city_idx on expertise.dealers (city_id, is_active);
create trigger dealers_touch before update on expertise.dealers
  for each row execute function core.touch_updated_at();

-- ---------- Valeler ----------
create table expertise.valets (
  user_id       uuid primary key references core.profiles(id),
  full_name     text not null,
  phone         text not null,
  city_id       smallint not null references core.cities(id),
  district_id   int references core.districts(id),
  license_class text,
  experience    text,
  iban_enc      bytea,
  status        text not null default 'active' check (status in ('active', 'suspended')),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index valets_city_idx on expertise.valets (city_id, district_id, status);
create trigger valets_touch before update on expertise.valets
  for each row execute function core.touch_updated_at();

-- ---------- Başvurular (anonim gönderilir) ----------
create table expertise.valet_applications (
  id            uuid primary key default gen_random_uuid(),
  status        text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'activated')),
  full_name     text not null,
  phone         text not null,
  email         text,
  city_id       smallint not null references core.cities(id),
  district_id   int references core.districts(id),
  license_class text not null,
  experience    text not null,
  recent_jobs   text,
  photo_path    text,
  record_path   text,          -- sicil kaydı
  residence_path text,         -- ikametgah
  cv_path       text,
  user_id       uuid references core.profiles(id),
  decided_by    uuid references core.profiles(id),
  decided_at    timestamptz,
  decision_note text,
  created_at    timestamptz not null default now()
);
create unique index valet_app_pending_phone on expertise.valet_applications (phone) where status in ('pending', 'approved');

create table expertise.dealer_applications (
  id            uuid primary key default gen_random_uuid(),
  status        text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'activated')),
  company_name  text not null,
  tax_office    text not null,
  tax_no        text not null check (tax_no ~ '^[0-9]{10}$'),
  contact_name  text not null,
  phone         text not null,
  email         text,
  city_id       smallint not null references core.cities(id),
  district_id   int references core.districts(id),
  address       text not null,
  experience    text not null,
  doc_paths     text[] not null default '{}',
  user_id       uuid references core.profiles(id),
  decided_by    uuid references core.profiles(id),
  decided_at    timestamptz,
  decision_note text,
  created_at    timestamptz not null default now()
);
create unique index dealer_app_pending_tax on expertise.dealer_applications (tax_no) where status in ('pending', 'approved');

-- Reddedilen başvuruların belgeleri silinecek: sunucu bu kuyruğu işler (storage silme veritabanından yapılamaz)
create table expertise.file_deletions (
  id           bigint generated always as identity primary key,
  path         text not null,
  requested_at timestamptz not null default now(),
  done_at      timestamptz
);

-- ---------- Talepler ----------
create type expertise.request_status as enum
  ('pending_approval', 'approved', 'assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded', 'valet_done', 'completed', 'cancelled');

create table expertise.requests (
  id             uuid primary key default gen_random_uuid(),
  code           text not null unique default core.random_code('EKS', 6),
  requester_id   uuid not null references core.profiles(id),
  status         expertise.request_status not null default 'pending_approval',
  package_id     uuid not null references expertise.packages(id),
  package_name   text not null,
  dealer_id      uuid not null references expertise.dealers(id),
  dealer_kind    text not null,
  pricing_mode   text not null,
  package_price  numeric(14,2) not null,
  distance_km    int,
  distance_fee   numeric(14,2) not null default 0,
  total_price    numeric(14,2) not null check (total_price > 0),
  fee_journal_id uuid not null references finance.journals(id),
  refunded_amount numeric(14,2) not null default 0,
  car_city_id    smallint not null references core.cities(id),
  car_district_id int references core.districts(id),
  car_address    text not null,
  brand_id       int references core.brands(id),
  model_id       int references core.models(id),
  model_year     smallint,
  km             int,
  plate          text not null,
  owner_name     text not null,
  owner_phone    text not null,
  requester_name text,
  requester_phone text,
  valet_id       uuid references expertise.valets(user_id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  approved_at    timestamptz,
  completed_at   timestamptz,
  cancelled_at   timestamptz,
  cancel_reason  text
);
create index requests_requester_idx on expertise.requests (requester_id, created_at desc);
create index requests_valet_idx on expertise.requests (valet_id, status);
create index requests_dealer_idx on expertise.requests (dealer_id, status);
create index requests_status_idx on expertise.requests (status, car_city_id);
create trigger requests_touch before update on expertise.requests
  for each row execute function core.touch_updated_at();

create table expertise.request_events (
  id         bigint generated always as identity primary key,
  request_id uuid not null references expertise.requests(id),
  at         timestamptz not null default now(),
  status     expertise.request_status not null,
  actor_id   uuid,
  note       text,
  lat        numeric(9,6) check (lat between -90 and 90),
  lng        numeric(9,6) check (lng between -180 and 180)
);
create index request_events_idx on expertise.request_events (request_id, id);
create trigger request_events_append_only before update or delete on expertise.request_events
  for each row execute function core.prevent_mutation();

create table expertise.request_photos (
  id         uuid primary key default gen_random_uuid(),
  request_id uuid not null references expertise.requests(id),
  phase      text not null check (phase in ('pickup', 'return')),
  path       text not null,
  taken_by   uuid not null references core.profiles(id),
  created_at timestamptz not null default now()
);
create index request_photos_idx on expertise.request_photos (request_id, phase);

create table expertise.valet_forms (
  request_id uuid primary key references expertise.requests(id),
  valet_id   uuid not null references expertise.valets(user_id),
  test_drive text not null,
  opinion    text not null,
  created_at timestamptz not null default now()
);

create table expertise.reports (
  id          uuid primary key default gen_random_uuid(),
  request_id  uuid not null references expertise.requests(id),
  file_path   text not null,
  uploaded_by uuid not null references core.profiles(id),
  created_at  timestamptz not null default now()
);
create index reports_idx on expertise.reports (request_id);

create table expertise.job_rejects (
  id         uuid primary key default gen_random_uuid(),
  request_id uuid not null references expertise.requests(id),
  valet_id   uuid not null references expertise.valets(user_id),
  reason     text,
  created_at timestamptz not null default now()
);
create index job_rejects_idx on expertise.job_rejects (valet_id, created_at);

create table expertise.ratings (
  request_id uuid primary key references expertise.requests(id),
  valet_id   uuid not null references expertise.valets(user_id),
  rating     smallint not null check (rating between 1 and 5),
  comment    text,
  created_by uuid not null references core.profiles(id),
  created_at timestamptz not null default now()
);

create table expertise.complaints (
  id         uuid primary key default gen_random_uuid(),
  request_id uuid not null references expertise.requests(id),
  target     text not null check (target in ('valet', 'dealer', 'other')),
  body       text not null check (length(trim(body)) >= 5),
  created_by uuid not null references core.profiles(id),
  status     text not null default 'open' check (status in ('open', 'closed')),
  admin_note text,
  created_at timestamptz not null default now(),
  closed_at  timestamptz
);
create index complaints_idx on expertise.complaints (status, created_at desc);

-- ---------- İç yardımcılar ----------
create or replace function expertise._is_valet(p_user uuid) returns boolean
language sql stable security definer set search_path = expertise, pg_temp as $$
  select exists (select 1 from expertise.valets where user_id = p_user and status = 'active')
$$;

create or replace function expertise._dealer_of(p_user uuid) returns uuid
language sql stable security definer set search_path = expertise, pg_temp as $$
  select id from expertise.dealers where user_id = p_user and is_active
$$;

create or replace function expertise._event(
  p_req uuid, p_status expertise.request_status, p_note text default null, p_lat numeric default null, p_lng numeric default null
) returns void
language sql security definer set search_path = expertise, pg_temp as $$
  insert into expertise.request_events (request_id, status, actor_id, note, lat, lng)
  values (p_req, p_status, auth.uid(), p_note, p_lat, p_lng)
$$;

create or replace function expertise._num(p_key text) returns numeric
language sql stable security definer set search_path = core, pg_temp as $$
  select (value #>> '{}')::numeric from core.settings where key = p_key
$$;

-- Fiyat hesabı: paket fiyatı (+ mesafe modunda: ceil(km / bant) x bant ücreti)
create or replace function expertise._price(p_package uuid, p_car_city smallint, p_dealer_city smallint) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare
  pk expertise.packages; v_mode text := coalesce(core.get_setting('expertise.pricing_mode') #>> '{}', 'flat');
  v_km int; v_band numeric; v_fee numeric := 0; v_bands int := 0;
begin
  select * into pk from expertise.packages where id = p_package and is_active;
  if not found then raise exception 'Paket bulunamadı' using errcode = 'no_data_found'; end if;
  if v_mode = 'distance' then
    v_km := expertise._distance_km(p_car_city, p_dealer_city);
    if v_km is null then raise exception 'İller arası mesafe tanımlı değil' using errcode = 'no_data_found'; end if;
    v_band := expertise._num('expertise.distance_band_km');
    if v_band is null or v_band <= 0 then raise exception 'Mesafe bandı ayarı geçersiz' using errcode = 'invalid_parameter_value'; end if;
    v_bands := ceil(v_km / v_band)::int;
    v_fee := v_bands * expertise._num('expertise.distance_band_fee');
  end if;
  return jsonb_build_object('package_name', pk.name, 'package_price', pk.price, 'mode', v_mode, 'km', v_km,
                            'bands', v_bands, 'distance_fee', v_fee, 'total', pk.price + v_fee);
end $$;

-- =====================================================================
-- ÜYE VE HERKESE AÇIK İŞLEVLER
-- =====================================================================

-- Paket listesi (herkes)
create or replace function api.list_expertise_packages() returns jsonb
language sql stable security definer set search_path = expertise, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'description', description, 'price', price,
                                               'is_default', is_default) order by sort_order, name), '[]'::jsonb)
    from expertise.packages where is_active
$$;

-- Ekspertiz yapılabilen bayiler: yalnızca ekspertizi açık illerdeki aktif bayiler (herkes)
create or replace function api.list_expertise_dealers(p_city smallint default null, p_kind text default null) returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'name', d.name, 'city_id', d.city_id,
           'city', c.name, 'district', di.name,
           'address', case when d.kind = 'franchise' then d.address end,
           'phone', case when d.kind = 'franchise' then d.phone end) order by c.name, d.name), '[]'::jsonb)
    from expertise.dealers d
    join core.cities c on c.id = d.city_id
    left join core.districts di on di.id = d.district_id
   where d.is_active and core.city_service_enabled(d.city_id, 'expertise')
     and (p_city is null or d.city_id = p_city)
     and (p_kind is null or d.kind = p_kind)
$$;

-- Fiyat sorgusu: üye yalnızca toplam hizmet bedelini görür
create or replace function api.quote_expertise(p_package uuid, p_dealer uuid, p_car_city smallint) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_pkg uuid := p_package; v_city smallint; q jsonb;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if v_pkg is null then select id into v_pkg from expertise.packages where is_default; end if;
  select city_id into v_city from expertise.dealers where id = p_dealer and is_active;
  if v_city is null then raise exception 'Bayi bulunamadı' using errcode = 'no_data_found'; end if;
  q := expertise._price(v_pkg, p_car_city, v_city);
  return jsonb_build_object('package_id', v_pkg, 'package_name', q ->> 'package_name', 'total', (q ->> 'total')::numeric);
end $$;

-- Talep oluştur ve öde (ücret cüzdandan alınır; kart ödemesi önce cüzdana yükleme olarak yapılır)
create or replace function api.create_expertise_request(
  p_package uuid, p_dealer uuid, p_car_city smallint, p_car_district int, p_address text,
  p_brand int, p_model int, p_year smallint, p_km int, p_plate text, p_owner_name text, p_owner_phone text
) returns uuid
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare
  p core.profiles; v_pkg uuid := p_package; d expertise.dealers; q jsonb; v_total numeric; v_id uuid := gen_random_uuid();
  v_code text; v_journal uuid; v_plate text := upper(regexp_replace(coalesce(p_plate, ''), '\s', '', 'g'));
  v_phone text := regexp_replace(coalesce(p_owner_phone, ''), '[\s()-]', '', 'g');
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not core.module_enabled('expertise') then
    raise exception 'Ekspertiz hizmeti şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = auth.uid();
  if p.status <> 'active' then
    raise exception 'Hesabın talep vermeye uygun değil' using errcode = 'insufficient_privilege';
  end if;
  if not core.city_service_enabled(p_car_city, 'expertise') then
    raise exception 'Bu ilde ekspertiz hizmeti henüz yok' using errcode = 'insufficient_privilege';
  end if;
  select * into d from expertise.dealers where id = p_dealer and is_active;
  if not found or not core.city_service_enabled(d.city_id, 'expertise') then
    raise exception 'Seçilen bayi uygun değil' using errcode = 'no_data_found';
  end if;
  if p_car_district is not null and not exists (select 1 from core.districts where id = p_car_district and city_id = p_car_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_address)), 0) < 10 then
    raise exception 'Aracın bulunduğu adres eksik' using errcode = 'invalid_parameter_value';
  end if;
  if v_plate !~ '^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$' then
    raise exception 'Plaka biçimi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_owner_name)), 0) < 3 or v_phone !~ '^\+?[0-9]{10,13}$' then
    raise exception 'Araç sahibinin adı ve telefonu geçerli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_brand is null or p_model is null or not exists (select 1 from core.models where id = p_model and brand_id = p_brand) then
    raise exception 'Marka ve model geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_year is null or p_year < 1950 or p_year > extract(year from now())::int + 1 or p_km is null or p_km < 0 then
    raise exception 'Model yılı ve km geçersiz' using errcode = 'invalid_parameter_value';
  end if;

  if v_pkg is null then select id into v_pkg from expertise.packages where is_default; end if;
  q := expertise._price(v_pkg, p_car_city, d.city_id);
  v_total := (q ->> 'total')::numeric;
  if v_total <= 0 then
    raise exception 'Ekspertiz ücreti henüz belirlenmemiş' using errcode = 'invalid_parameter_value';
  end if;

  loop
    v_code := core.random_code('EKS', 6);
    exit when not exists (select 1 from expertise.requests where code = v_code);
  end loop;

  begin
    v_journal := finance.charge(auth.uid(), v_total, 'expertise_fee', 'expertise:' || v_id::text, 'expertise_request', v_id::text,
                                'Ekspertiz hizmet bedeli ' || v_code);
  exception when check_violation then
    raise exception 'Cüzdan bakiyen ekspertiz ücreti için yetersiz (% TL)', v_total using errcode = 'check_violation';
  end;

  insert into expertise.requests (id, code, requester_id, package_id, package_name, dealer_id, dealer_kind, pricing_mode,
      package_price, distance_km, distance_fee, total_price, fee_journal_id, car_city_id, car_district_id, car_address,
      brand_id, model_id, model_year, km, plate, owner_name, owner_phone, requester_name, requester_phone)
  values (v_id, v_code, auth.uid(), v_pkg, q ->> 'package_name', d.id, d.kind, q ->> 'mode',
      (q ->> 'package_price')::numeric, nullif(q ->> 'km', '')::int, (q ->> 'distance_fee')::numeric, v_total, v_journal,
      p_car_city, p_car_district, trim(p_address), p_brand, p_model, p_year, p_km, v_plate, trim(p_owner_name), v_phone,
      p.full_name, p.phone);
  perform expertise._event(v_id, 'pending_approval', 'Talep oluşturuldu ve ödendi');
  return v_id;
end $$;

-- Taleplerim
create or replace function api.my_expertise_requests() returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
           'total_price', r.total_price, 'dealer', d.name, 'created_at', r.created_at) order by r.created_at desc), '[]'::jsonb)
    from expertise.requests r join expertise.dealers d on d.id = r.dealer_id
   where r.requester_id = auth.uid()
$$;

-- Talep ayrıntısı (yalnızca talep eden): durum, vale (atandıktan sonra), son konum, fotoğraflar, rapor (yüklendikten sonra)
create or replace function api.get_my_expertise_request(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v expertise.valets; d expertise.dealers;
begin
  select * into r from expertise.requests where id = p_id and requester_id = auth.uid();
  if not found then return null; end if;
  select * into v from expertise.valets where user_id = r.valet_id;
  select * into d from expertise.dealers where id = r.dealer_id;
  return jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name, 'total_price', r.total_price,
    'refunded_amount', r.refunded_amount, 'created_at', r.created_at, 'cancel_reason', r.cancel_reason,
    'dealer', jsonb_build_object('name', d.name, 'kind', d.kind, 'city_id', d.city_id),
    'car', jsonb_build_object('city_id', r.car_city_id, 'district_id', r.car_district_id, 'address', r.car_address,
                              'brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km),
    'valet', case when r.valet_id is not null and r.status not in ('cancelled')
                  then jsonb_build_object('name', v.full_name, 'phone', v.phone) end,
    'events', coalesce((select jsonb_agg(jsonb_build_object('status', e.status, 'at', e.at) order by e.id)
                          from expertise.request_events e where e.request_id = r.id), '[]'::jsonb),
    'last_location', (select jsonb_build_object('lat', e.lat, 'lng', e.lng, 'at', e.at)
                        from expertise.request_events e where e.request_id = r.id and e.lat is not null order by e.id desc limit 1),
    'photos', coalesce((select jsonb_agg(jsonb_build_object('phase', f.phase, 'path', f.path) order by f.created_at)
                          from expertise.request_photos f where f.request_id = r.id), '[]'::jsonb),
    'reports', case when r.status in ('report_uploaded', 'valet_done', 'completed')
                    then coalesce((select jsonb_agg(x.file_path order by x.created_at) from expertise.reports x where x.request_id = r.id), '[]'::jsonb)
                    else '[]'::jsonb end,
    'rating', (select jsonb_build_object('rating', t.rating, 'comment', t.comment) from expertise.ratings t where t.request_id = r.id));
end $$;

-- İptal: iş başlamadan tam iade; araç teslim alındıktan sonra ayardaki yüzde kesilir
create or replace function api.cancel_expertise_request(p_id uuid, p_reason text) returns numeric
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare r expertise.requests; v_pct numeric; v_refund numeric;
begin
  select * into r from expertise.requests where id = p_id and requester_id = auth.uid() for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.status in ('valet_done', 'completed', 'cancelled') then
    raise exception 'Bu talep artık iptal edilemez' using errcode = 'invalid_parameter_value';
  end if;
  v_pct := case when r.status in ('picked_up', 'inspecting', 'report_uploaded') then expertise._num('expertise.cancel_deduct_percent') else 0 end;
  v_refund := round(r.total_price * (100 - least(greatest(v_pct, 0), 100)) / 100, 2);
  if v_refund > 0 then
    perform finance.refund(r.fee_journal_id, v_refund, 'expertise_refund:' || r.id::text, 'Ekspertiz iptali iadesi ' || r.code);
  end if;
  update expertise.requests set status = 'cancelled', cancelled_at = now(), cancel_reason = nullif(trim(p_reason), ''),
         refunded_amount = v_refund where id = r.id;
  perform expertise._event(r.id, 'cancelled', 'Talep eden iptal etti');
  return v_refund;
end $$;

-- Vale puanı (tamamlanmış talep için bir kez)
create or replace function api.rate_expertise(p_id uuid, p_rating smallint, p_comment text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  select * into r from expertise.requests where id = p_id and requester_id = auth.uid();
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.status <> 'completed' or r.valet_id is null then
    raise exception 'Yalnızca tamamlanan talep puanlanır' using errcode = 'invalid_parameter_value';
  end if;
  if p_rating is null or p_rating not between 1 and 5 then
    raise exception 'Puan 1 ile 5 arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.ratings (request_id, valet_id, rating, comment, created_by)
  values (r.id, r.valet_id, p_rating, nullif(trim(p_comment), ''), auth.uid());
exception when unique_violation then
  raise exception 'Bu talep zaten puanlandı' using errcode = 'invalid_parameter_value';
end $$;

-- Şikayet (yalnızca admine düşer; vale göremez)
create or replace function api.open_expertise_complaint(p_id uuid, p_target text, p_body text) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  select * into r from expertise.requests where id = p_id and requester_id = auth.uid();
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if p_target not in ('valet', 'dealer', 'other') or coalesce(length(trim(p_body)), 0) < 5 then
    raise exception 'Şikayet konusu ve metni gerekli' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.complaints (request_id, target, body, created_by) values (r.id, p_target, trim(p_body), auth.uid())
  returning id into v_id;
  return v_id;
end $$;

-- =====================================================================
-- BAŞVURULAR (anonim)
-- =====================================================================
create or replace function expertise._application_cap_ok() returns boolean
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select (select count(*) from expertise.valet_applications where created_at > now() - interval '1 day')
       + (select count(*) from expertise.dealer_applications where created_at > now() - interval '1 day')
       < coalesce(expertise._num('expertise.application_daily_cap'), 100)
$$;

create or replace function api.submit_valet_application(
  p_full_name text, p_phone text, p_email text, p_city smallint, p_district int, p_license text, p_experience text,
  p_recent_jobs text, p_photo text, p_record text, p_residence text, p_cv text
) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid; v_phone text := regexp_replace(coalesce(p_phone, ''), '[\s()-]', '', 'g');
begin
  if not core.module_enabled('valet_application') then
    raise exception 'Vale başvurusu şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if not expertise._application_cap_ok() then
    raise exception 'Şu an çok fazla başvuru var, daha sonra tekrar dene' using errcode = 'check_violation';
  end if;
  if coalesce(length(trim(p_full_name)), 0) < 5 or v_phone !~ '^\+?[0-9]{10,13}$' or p_city is null
     or coalesce(length(trim(p_license)), 0) < 1 or coalesce(length(trim(p_experience)), 0) < 5 then
    raise exception 'Başvuru bilgileri eksik ya da geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_photo is null or p_record is null or p_residence is null or p_cv is null then
    raise exception 'Fotoğraf, sicil kaydı, ikametgah ve CV zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if p_district is not null and not exists (select 1 from core.districts where id = p_district and city_id = p_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.valet_applications (full_name, phone, email, city_id, district_id, license_class, experience, recent_jobs,
      photo_path, record_path, residence_path, cv_path)
  values (trim(p_full_name), v_phone, nullif(trim(p_email), ''), p_city, p_district, trim(p_license), trim(p_experience),
      nullif(trim(p_recent_jobs), ''), p_photo, p_record, p_residence, p_cv) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Bu telefonla bekleyen bir başvuru zaten var' using errcode = 'invalid_parameter_value';
end $$;

create or replace function api.submit_dealer_application(
  p_company text, p_tax_office text, p_tax_no text, p_contact text, p_phone text, p_email text, p_city smallint, p_district int,
  p_address text, p_experience text, p_docs text[]
) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid; v_phone text := regexp_replace(coalesce(p_phone, ''), '[\s()-]', '', 'g');
begin
  if not core.module_enabled('dealer_application') then
    raise exception 'Bayi başvurusu şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if not expertise._application_cap_ok() then
    raise exception 'Şu an çok fazla başvuru var, daha sonra tekrar dene' using errcode = 'check_violation';
  end if;
  if coalesce(length(trim(p_company)), 0) < 3 or coalesce(length(trim(p_tax_office)), 0) < 2 or coalesce(p_tax_no, '') !~ '^[0-9]{10}$'
     or coalesce(length(trim(p_contact)), 0) < 3 or v_phone !~ '^\+?[0-9]{10,13}$' or p_city is null
     or coalesce(length(trim(p_address)), 0) < 10 or coalesce(length(trim(p_experience)), 0) < 5 then
    raise exception 'Başvuru bilgileri eksik ya da geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(array_length(p_docs, 1), 0) < 1 then
    raise exception 'En az bir belge yüklenmeli' using errcode = 'invalid_parameter_value';
  end if;
  if p_district is not null and not exists (select 1 from core.districts where id = p_district and city_id = p_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.dealer_applications (company_name, tax_office, tax_no, contact_name, phone, email, city_id, district_id,
      address, experience, doc_paths)
  values (trim(p_company), trim(p_tax_office), p_tax_no, trim(p_contact), v_phone, nullif(trim(p_email), ''), p_city, p_district,
      trim(p_address), trim(p_experience), p_docs) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Bu vergi numarasıyla bekleyen bir başvuru zaten var' using errcode = 'invalid_parameter_value';
end $$;

-- =====================================================================
-- VALE VE BAYİ PANELİ İŞLEVLERİ
-- =====================================================================

-- Valenin işleri. Adres ve telefon yalnızca iş kabul edildikten sonra, iş sürerken açıktır.
create or replace function api.valet_my_jobs() returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
    'city_id', r.car_city_id, 'district_id', r.car_district_id,
    'car', jsonb_build_object('brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km),
    'dealer', jsonb_build_object('name', d.name, 'kind', d.kind, 'address', d.address, 'phone', d.phone),
    'address', case when r.status in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then r.car_address end,
    'plate', case when r.status in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then r.plate end,
    'owner_name', case when r.status in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then r.owner_name end,
    'owner_phone', case when r.status in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then r.owner_phone end,
    'created_at', r.created_at) order by r.created_at desc), '[]'::jsonb)
    from expertise.requests r join expertise.dealers d on d.id = r.dealer_id
   where r.valet_id = auth.uid() and expertise._is_valet(auth.uid())
     and r.status in ('assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded', 'valet_done')
$$;

-- İşi kabul et ya da reddet. Ret kayda geçer, iş yeniden atanmak üzere admine döner.
create or replace function api.valet_decide_job(p_id uuid, p_accept boolean, p_reason text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if not expertise._is_valet(auth.uid()) then
    raise exception 'Vale hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id and valet_id = auth.uid() for update;
  if not found or r.status <> 'assigned' then
    raise exception 'Karar verilecek bir iş bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_accept then
    update expertise.requests set status = 'accepted' where id = r.id;
    perform expertise._event(r.id, 'accepted', 'Vale işi kabul etti');
  else
    insert into expertise.job_rejects (request_id, valet_id, reason) values (r.id, auth.uid(), nullif(trim(p_reason), ''));
    update expertise.requests set status = 'approved', valet_id = null where id = r.id;
    perform expertise._event(r.id, 'approved', 'Vale işi reddetti, yeniden atanacak');
  end if;
end $$;

create or replace function api.valet_add_photo(p_id uuid, p_phase text, p_path text) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  if not expertise._is_valet(auth.uid()) then
    raise exception 'Vale hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id and valet_id = auth.uid();
  if not found or r.status not in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then
    raise exception 'Bu iş için fotoğraf eklenemez' using errcode = 'no_data_found';
  end if;
  if p_phase not in ('pickup', 'return') or coalesce(length(p_path), 0) < 3 then
    raise exception 'Fotoğraf aşaması ve dosya yolu gerekli' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.request_photos (request_id, phase, path, taken_by) values (r.id, p_phase, p_path, auth.uid())
  returning id into v_id;
  return v_id;
end $$;

-- Durum işareti: accepted -> picked_up (araç teslim alındı), picked_up -> inspecting (ekspertiz yapılıyor). Konum eklenir.
create or replace function api.valet_mark_status(p_id uuid, p_status text, p_lat numeric, p_lng numeric, p_note text default null)
returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_new expertise.request_status;
begin
  if not expertise._is_valet(auth.uid()) then
    raise exception 'Vale hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id and valet_id = auth.uid() for update;
  if not found then raise exception 'İş bulunamadı' using errcode = 'no_data_found'; end if;
  if p_status = 'picked_up' and r.status = 'accepted' then
    if (select count(*) from expertise.request_photos where request_id = r.id and phase = 'pickup') < expertise._num('expertise.min_photos') then
      raise exception 'Araç teslim alırken en az % fotoğraf çekilmeli', expertise._num('expertise.min_photos')::int
        using errcode = 'invalid_parameter_value';
    end if;
    v_new := 'picked_up';
  elsif p_status = 'inspecting' and r.status = 'picked_up' then
    v_new := 'inspecting';
  else
    raise exception 'Bu durum geçişi yapılamaz' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = v_new where id = r.id;
  perform expertise._event(r.id, v_new, nullif(trim(p_note), ''), p_lat, p_lng);
end $$;

create or replace function api.valet_submit_form(p_id uuid, p_test_drive text, p_opinion text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if not expertise._is_valet(auth.uid()) then
    raise exception 'Vale hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id and valet_id = auth.uid();
  if not found or r.status not in ('picked_up', 'inspecting', 'report_uploaded') then
    raise exception 'Bu iş için form doldurulamaz' using errcode = 'no_data_found';
  end if;
  if coalesce(length(trim(p_test_drive)), 0) < 5 or coalesce(length(trim(p_opinion)), 0) < 5 then
    raise exception 'Test sürüşü ve vale görüşü doldurulmalı' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.valet_forms (request_id, valet_id, test_drive, opinion)
  values (r.id, auth.uid(), trim(p_test_drive), trim(p_opinion))
  on conflict (request_id) do update set test_drive = excluded.test_drive, opinion = excluded.opinion;
end $$;

-- Raporu yükleme: franchise bayide bayi, anlaşmalı firmada vale
create or replace function api.upload_expertise_report(p_id uuid, p_path text) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_ok boolean := false; v_id uuid;
begin
  select * into r from expertise.requests where id = p_id for update;
  if not found then raise exception 'İş bulunamadı' using errcode = 'no_data_found'; end if;
  if r.dealer_kind = 'franchise' then
    v_ok := coalesce(expertise._dealer_of(auth.uid()) = r.dealer_id, false);
  else
    v_ok := coalesce(r.valet_id = auth.uid(), false) and expertise._is_valet(auth.uid());
  end if;
  if not v_ok then
    raise exception 'Bu raporu yükleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if r.status not in ('picked_up', 'inspecting', 'report_uploaded') then
    raise exception 'Rapor bu aşamada yüklenemez' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(p_path), 0) < 3 then
    raise exception 'Rapor dosyası gerekli' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.reports (request_id, file_path, uploaded_by) values (r.id, p_path, auth.uid()) returning id into v_id;
  if r.status <> 'report_uploaded' then
    update expertise.requests set status = 'report_uploaded' where id = r.id;
    perform expertise._event(r.id, 'report_uploaded', 'Rapor yüklendi');
  end if;
  return v_id;
end $$;

-- Vale işi tamamlar; rapor, dönüş fotoğrafları ve form şart. İş admin onayına düşer.
create or replace function api.valet_complete_job(p_id uuid, p_lat numeric, p_lng numeric) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if not expertise._is_valet(auth.uid()) then
    raise exception 'Vale hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id and valet_id = auth.uid() for update;
  if not found then raise exception 'İş bulunamadı' using errcode = 'no_data_found'; end if;
  if r.status <> 'report_uploaded' then
    raise exception 'Rapor yüklenmeden iş tamamlanamaz' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from expertise.request_photos where request_id = r.id and phase = 'return') < expertise._num('expertise.min_photos') then
    raise exception 'Aracı geri verirken en az % fotoğraf çekilmeli', expertise._num('expertise.min_photos')::int
      using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from expertise.valet_forms where request_id = r.id) then
    raise exception 'Test sürüşü ve vale görüşü formu doldurulmalı' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = 'valet_done' where id = r.id;
  perform expertise._event(r.id, 'valet_done', 'Vale işi tamamladı', p_lat, p_lng);
end $$;

-- Bayi paneli: kendi bayisine gelen işler (müşteri iletişimi yok)
create or replace function api.dealer_my_jobs() returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name, 'plate', r.plate,
    'car', jsonb_build_object('brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km),
    'created_at', r.created_at,
    'report_count', (select count(*) from expertise.reports x where x.request_id = r.id)) order by r.created_at desc), '[]'::jsonb)
    from expertise.requests r
   where r.dealer_id = expertise._dealer_of(auth.uid()) and r.dealer_kind = 'franchise'
     and r.status in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done', 'completed')
$$;

-- =====================================================================
-- ADMİN İŞLEMLERİ: TALEP AKIŞI
-- =====================================================================
create or replace function api.admin_list_expertise_requests(
  p_status text default null, p_city smallint default null, p_limit int default 50, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
      'total_price', r.total_price, 'car_city_id', r.car_city_id, 'car_district_id', r.car_district_id, 'dealer', d.name,
      'dealer_kind', d.kind, 'valet_id', r.valet_id, 'valet_name', v.full_name, 'created_at', r.created_at) as x
      from expertise.requests r
      join expertise.dealers d on d.id = r.dealer_id
      left join expertise.valets v on v.user_id = r.valet_id
     where (p_status is null or r.status::text = p_status) and (p_city is null or r.car_city_id = p_city)
     order by r.created_at desc
     limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) t), '[]'::jsonb);
end $$;

create or replace function api.admin_approve_expertise_request(p_id uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Talep onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update expertise.requests set status = 'approved', approved_at = now() where id = p_id and status = 'pending_approval';
  if not found then raise exception 'Onay bekleyen talep bulunamadı' using errcode = 'no_data_found'; end if;
  perform expertise._event(p_id, 'approved', 'Talep onaylandı');
  perform core.write_audit('expertise.approve', 'requests', p_id::text);
end $$;

-- Atanabilecek valeler: önce aynı ilçe, sonra aynı il; boştaki iş sayısı az olan önde
create or replace function api.admin_suggest_valets(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'same_district')::boolean desc, (x ->> 'open_jobs')::int, x ->> 'full_name') from (
    select jsonb_build_object('user_id', v.user_id, 'full_name', v.full_name, 'phone', v.phone,
      'same_district', (r.car_district_id is not null and v.district_id = r.car_district_id),
      'open_jobs', (select count(*) from expertise.requests j where j.valet_id = v.user_id
                      and j.status in ('assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded')),
      'rejects_this_month', (select count(*) from expertise.job_rejects jr where jr.valet_id = v.user_id
                               and jr.created_at >= date_trunc('month', now()))) as x
      from expertise.valets v where v.status = 'active' and v.city_id = r.car_city_id) t), '[]'::jsonb);
end $$;

create or replace function api.admin_assign_valet(p_id uuid, p_valet uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v expertise.valets;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Vale atama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id for update;
  if not found or r.status not in ('approved', 'assigned') then
    raise exception 'Vale atanabilecek talep bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into v from expertise.valets where user_id = p_valet and status = 'active';
  if not found or v.city_id <> r.car_city_id then
    raise exception 'Vale uygun değil (aktif ve aracın ilinde olmalı)' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = 'assigned', valet_id = p_valet where id = r.id;
  perform expertise._event(r.id, 'assigned', 'Vale atandı');
  perform core.write_audit('expertise.assign_valet', 'requests', r.id::text, to_jsonb(r.valet_id), to_jsonb(p_valet));
end $$;

create or replace function api.admin_complete_expertise_request(p_id uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Tamamlama onayı yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update expertise.requests set status = 'completed', completed_at = now() where id = p_id and status = 'valet_done';
  if not found then raise exception 'Tamamlanmayı bekleyen talep bulunamadı' using errcode = 'no_data_found'; end if;
  perform expertise._event(p_id, 'completed', 'Talep tamamlandı');
  perform core.write_audit('expertise.complete', 'requests', p_id::text);
end $$;

-- Admin iptali: ücretin tamamı iade edilir (kesinti yapılacaksa p_deduct true; kesinti yüzdesi ayardan)
create or replace function api.admin_cancel_expertise_request(p_id uuid, p_reason text, p_deduct boolean default false) returns numeric
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare r expertise.requests; v_pct numeric := 0; v_refund numeric;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'İptal yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'İptal gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = p_id for update;
  if not found or r.status in ('completed', 'cancelled') then
    raise exception 'İptal edilebilir talep bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_deduct then v_pct := expertise._num('expertise.cancel_deduct_percent'); end if;
  v_refund := round(r.total_price * (100 - least(greatest(v_pct, 0), 100)) / 100, 2);
  if v_refund > 0 then
    perform finance.refund(r.fee_journal_id, v_refund, 'expertise_refund:' || r.id::text, 'Ekspertiz iptali iadesi ' || r.code);
  end if;
  update expertise.requests set status = 'cancelled', cancelled_at = now(), cancel_reason = trim(p_reason), refunded_amount = v_refund
   where id = r.id;
  perform expertise._event(r.id, 'cancelled', 'Admin iptal etti: ' || trim(p_reason));
  perform core.write_audit('expertise.admin_cancel', 'requests', r.id::text, null, jsonb_build_object('refund', v_refund, 'reason', p_reason));
  return v_refund;
end $$;

-- Vale istatistikleri: aylık iş, ret, ortalama puan, açık şikayet (il ve ilçe filtreli)
create or replace function api.admin_valet_stats(p_month date default null, p_city smallint default null, p_district int default null)
returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_from timestamptz := date_trunc('month', coalesce(p_month, current_date))::timestamptz;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', v.user_id, 'full_name', v.full_name, 'phone', v.phone,
      'city_id', v.city_id, 'district_id', v.district_id, 'status', v.status,
      'jobs', (select count(*) from expertise.requests r where r.valet_id = v.user_id and r.status in ('valet_done', 'completed')
                 and r.updated_at >= v_from and r.updated_at < v_from + interval '1 month'),
      'rejects', (select count(*) from expertise.job_rejects j where j.valet_id = v.user_id
                    and j.created_at >= v_from and j.created_at < v_from + interval '1 month'),
      'avg_rating', (select round(avg(t.rating), 2) from expertise.ratings t where t.valet_id = v.user_id),
      'open_complaints', (select count(*) from expertise.complaints c join expertise.requests rr on rr.id = c.request_id
                            where rr.valet_id = v.user_id and c.target = 'valet' and c.status = 'open'))
      order by v.full_name)
    from expertise.valets v
   where (p_city is null or v.city_id = p_city) and (p_district is null or v.district_id = p_district)), '[]'::jsonb);
end $$;

create or replace function api.admin_close_complaint(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update expertise.complaints set status = 'closed', admin_note = nullif(trim(p_note), ''), closed_at = now()
   where id = p_id and status = 'open';
  if not found then raise exception 'Açık şikayet bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('expertise.complaint_close', 'complaints', p_id::text);
end $$;

-- =====================================================================
-- ADMİN: PAKET, FİYAT YÖNTEMİ, MESAFE, BAYİ, VALE, IBAN
-- =====================================================================
create or replace function api.admin_save_expertise_package(
  p_id uuid, p_name text, p_description text, p_price numeric, p_active boolean, p_sort int, p_make_default boolean default false
) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id; v_def boolean;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Paket düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or p_price is null or p_price < 0 then
    raise exception 'Paket adı ve fiyatı geçerli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    insert into expertise.packages (name, description, price, is_active, sort_order)
    values (trim(p_name), coalesce(trim(p_description), ''), p_price, coalesce(p_active, true), coalesce(p_sort, 100)) returning id into v_id;
  else
    select is_default into v_def from expertise.packages where id = v_id for update;
    if not found then raise exception 'Paket bulunamadı' using errcode = 'no_data_found'; end if;
    if v_def and p_active is false then
      raise exception 'Standart paket kapatılamaz; önce başka bir paketi standart yap' using errcode = 'invalid_parameter_value';
    end if;
    update expertise.packages set name = trim(p_name), description = coalesce(trim(p_description), ''), price = p_price,
           is_active = coalesce(p_active, is_active), sort_order = coalesce(p_sort, sort_order) where id = v_id;
  end if;
  if p_make_default then
    if not (select is_active from expertise.packages where id = v_id) then
      raise exception 'Kapalı paket standart yapılamaz' using errcode = 'invalid_parameter_value';
    end if;
    update expertise.packages set is_default = false where is_default and id <> v_id;
    update expertise.packages set is_default = true where id = v_id;
  end if;
  perform core.write_audit('expertise.package_save', 'packages', v_id::text, null,
    jsonb_build_object('name', p_name, 'price', p_price, 'active', p_active, 'default', p_make_default));
  return v_id;
end $$;

create or replace function api.admin_set_pricing_mode(p_mode text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if p_mode not in ('flat', 'distance') then
    raise exception 'Fiyat yöntemi flat ya da distance olmalı' using errcode = 'invalid_parameter_value';
  end if;
  perform core.set_setting('expertise.pricing_mode', to_jsonb(p_mode));
end $$;

create or replace function api.admin_set_distance(p_a smallint, p_b smallint, p_km int) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Mesafe düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_a is null or p_b is null or p_a = p_b or p_km is null or p_km < 0 or p_km > 5000 then
    raise exception 'İller farklı ve mesafe 0-5000 km arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.city_distances (city_a, city_b, km) values (least(p_a, p_b), greatest(p_a, p_b), p_km)
  on conflict (city_a, city_b) do update set km = excluded.km, updated_at = now();
  perform core.write_audit('expertise.distance_set', 'city_distances', least(p_a, p_b)::text || '-' || greatest(p_a, p_b)::text,
                           null, to_jsonb(p_km));
end $$;

-- Anlaşmalı firma ekleme ve her bayi için bilgi güncelleme. Franchise bayi yalnızca başvuru onayıyla oluşur.
create or replace function api.admin_save_dealer(
  p_id uuid, p_kind text, p_name text, p_city smallint, p_district int, p_address text, p_phone text, p_contact text, p_active boolean
) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id; d expertise.dealers;
begin
  if not core.has_permission('dealer', 'edit') then
    raise exception 'Bayi düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or p_city is null then
    raise exception 'Ad ve il zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if p_district is not null and not exists (select 1 from core.districts where id = p_district and city_id = p_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    if p_kind is distinct from 'contracted' then
      raise exception 'Yalnızca anlaşmalı firma elle eklenir; franchise bayi başvuru onayıyla oluşur' using errcode = 'invalid_parameter_value';
    end if;
    insert into expertise.dealers (kind, name, city_id, district_id, address, phone, contact_name, is_active)
    values ('contracted', trim(p_name), p_city, p_district, nullif(trim(p_address), ''), nullif(trim(p_phone), ''),
            nullif(trim(p_contact), ''), coalesce(p_active, true)) returning id into v_id;
  else
    select * into d from expertise.dealers where id = v_id for update;
    if not found then raise exception 'Bayi bulunamadı' using errcode = 'no_data_found'; end if;
    update expertise.dealers set name = trim(p_name), city_id = p_city, district_id = p_district, address = nullif(trim(p_address), ''),
           phone = nullif(trim(p_phone), ''), contact_name = nullif(trim(p_contact), ''), is_active = coalesce(p_active, is_active)
     where id = v_id;
  end if;
  perform core.write_audit('expertise.dealer_save', 'dealers', v_id::text);
  return v_id;
end $$;

-- Vale hesabını askıya alma / açma
create or replace function api.admin_set_valet_status(p_user uuid, p_status text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status not in ('active', 'suspended') then
    raise exception 'Durum active ya da suspended olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.valets set status = p_status where user_id = p_user;
  if not found then raise exception 'Vale bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('expertise.valet_status', 'valets', p_user::text, null, to_jsonb(p_status));
end $$;

-- IBAN: şifreli saklanır, yalnızca admin ekler/günceller/görüntüler; her görüntüleme kayda geçer
create or replace function api.admin_set_partner_iban(p_kind text, p_id uuid, p_iban text) returns void
language plpgsql security definer set search_path = expertise, core, extensions, pg_temp as $$
declare v_iban text := upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g'));
begin
  if not core.has_permission(case when p_kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'edit') then
    raise exception 'IBAN düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if v_iban !~ '^TR[0-9]{24}$' then
    raise exception 'IBAN biçimi geçersiz (TR ile başlayan 26 karakter)' using errcode = 'invalid_parameter_value';
  end if;
  if p_kind = 'valet' then
    update expertise.valets set iban_enc = pgp_sym_encrypt(v_iban, core._pii_key()) where user_id = p_id;
  elsif p_kind = 'dealer' then
    update expertise.dealers set iban_enc = pgp_sym_encrypt(v_iban, core._pii_key()) where id = p_id;
  else
    raise exception 'Tür valet ya da dealer olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not found then raise exception 'Kayıt bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('expertise.iban_set', p_kind, p_id::text);
end $$;

create or replace function api.admin_reveal_partner_iban(p_kind text, p_id uuid, p_reason text) returns text
language plpgsql security definer set search_path = expertise, core, extensions, pg_temp as $$
declare v_iban text;
begin
  if not core.has_permission(case when p_kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'approve') then
    raise exception 'IBAN görüntüleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Görüntüleme gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if p_kind = 'valet' then
    select pgp_sym_decrypt(iban_enc, core._pii_key()) into v_iban from expertise.valets where user_id = p_id;
  elsif p_kind = 'dealer' then
    select pgp_sym_decrypt(iban_enc, core._pii_key()) into v_iban from expertise.dealers where id = p_id;
  else
    raise exception 'Tür valet ya da dealer olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if v_iban is null then raise exception 'IBAN kayıtlı değil' using errcode = 'no_data_found'; end if;
  insert into core.sensitive_access_log (actor_id, subject_id, field, reason)
  values (auth.uid(), case when p_kind = 'valet' then p_id end, 'expertise.' || p_kind || '.iban', trim(p_reason));
  return v_iban;
end $$;

-- =====================================================================
-- ADMİN: BAŞVURULAR
-- =====================================================================
create or replace function api.admin_decide_valet_application(p_id uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare a expertise.valet_applications; x text;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Başvuru onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into a from expertise.valet_applications where id = p_id for update;
  if not found or a.status <> 'pending' then
    raise exception 'Bekleyen başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_approve then
    update expertise.valet_applications set status = 'approved', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(trim(p_note), '') where id = p_id;
  else
    if coalesce(length(trim(p_note)), 0) < 5 then
      raise exception 'Ret nedeni zorunlu' using errcode = 'invalid_parameter_value';
    end if;
    foreach x in array array[a.photo_path, a.record_path, a.residence_path, a.cv_path] loop
      if x is not null then insert into expertise.file_deletions (path) values (x); end if;
    end loop;
    update expertise.valet_applications set status = 'rejected', decided_by = auth.uid(), decided_at = now(),
           decision_note = trim(p_note), photo_path = null, record_path = null, residence_path = null, cv_path = null,
           recent_jobs = null where id = p_id;
  end if;
  perform core.write_audit('expertise.valet_application', 'valet_applications', p_id::text, null,
                           jsonb_build_object('approved', p_approve, 'note', p_note));
end $$;

create or replace function api.admin_decide_dealer_application(p_id uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare a expertise.dealer_applications; x text;
begin
  if not core.has_permission('dealer', 'approve') then
    raise exception 'Başvuru onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into a from expertise.dealer_applications where id = p_id for update;
  if not found or a.status <> 'pending' then
    raise exception 'Bekleyen başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_approve then
    update expertise.dealer_applications set status = 'approved', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(trim(p_note), '') where id = p_id;
  else
    if coalesce(length(trim(p_note)), 0) < 5 then
      raise exception 'Ret nedeni zorunlu' using errcode = 'invalid_parameter_value';
    end if;
    foreach x in array a.doc_paths loop insert into expertise.file_deletions (path) values (x); end loop;
    update expertise.dealer_applications set status = 'rejected', decided_by = auth.uid(), decided_at = now(),
           decision_note = trim(p_note), doc_paths = '{}' where id = p_id;
  end if;
  perform core.write_audit('expertise.dealer_application', 'dealer_applications', p_id::text, null,
                           jsonb_build_object('approved', p_approve, 'note', p_note));
end $$;

-- Hesap sunucuda açıldıktan sonra (service_role) başvuru bilgileri hesaba dönüşür; admin yeniden yazmaz
create or replace function expertise.activate_valet(p_application uuid, p_user uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare a expertise.valet_applications;
begin
  select * into a from expertise.valet_applications where id = p_application for update;
  if not found or a.status <> 'approved' then
    raise exception 'Onaylı başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  insert into expertise.valets (user_id, full_name, phone, city_id, district_id, license_class, experience)
  values (p_user, a.full_name, a.phone, a.city_id, a.district_id, a.license_class, a.experience);
  update core.profiles set full_name = a.full_name, phone = a.phone, city_id = a.city_id, district_id = a.district_id where id = p_user;
  update expertise.valet_applications set status = 'activated', user_id = p_user where id = p_application;
end $$;

create or replace function expertise.activate_dealer(p_application uuid, p_user uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare a expertise.dealer_applications;
begin
  select * into a from expertise.dealer_applications where id = p_application for update;
  if not found or a.status <> 'approved' then
    raise exception 'Onaylı başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  insert into expertise.dealers (kind, name, city_id, district_id, address, phone, contact_name, user_id)
  values ('franchise', a.company_name, a.city_id, a.district_id, a.address, a.phone, a.contact_name, p_user);
  update core.profiles set full_name = a.contact_name, phone = a.phone where id = p_user;
  update expertise.dealer_applications set status = 'activated', user_id = p_user where id = p_application;
end $$;

-- =====================================================================
-- İL ANAHTARI: ekspertiz ili ancak o ilde aktif vale ve aktif bayi varsa açılır (0002'deki işlevin yerine geçer)
-- =====================================================================
create or replace function core.set_city_service(p_city smallint, p_service text, p_enabled boolean) returns void
language plpgsql security definer set search_path = core, expertise, pg_temp as $$
declare v_old boolean;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Bu hizmeti açıp kapatma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select enabled into v_old from core.city_service_flags where city_id = p_city and service = p_service for update;
  if not found then
    raise exception 'İl ya da hizmet bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_enabled and p_service = 'expertise' and not (
       exists (select 1 from expertise.valets where city_id = p_city and status = 'active')
   and exists (select 1 from expertise.dealers where city_id = p_city and is_active)) then
    raise exception 'Bu ilde aktif vale ve aktif bayi (ya da anlaşmalı firma) olmadan ekspertiz açılamaz' using errcode = 'invalid_parameter_value';
  end if;
  update core.city_service_flags set enabled = p_enabled, updated_at = now(), updated_by = auth.uid()
    where city_id = p_city and service = p_service;
  perform core.write_audit('city_service.toggle', 'city_service_flags', p_city::text || ':' || p_service,
                           to_jsonb(v_old), to_jsonb(p_enabled));
end $$;

-- İlan ayrıntısına herkese görünen ilan numarası eklenir (0006'daki işlevin yerine geçer)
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
                             from auction.listing_documents where listing_id = p_id), '[]'::jsonb)
  );
  if l.owner_id = auth.uid() then
    r := r || jsonb_build_object('is_owner', true);
  end if;
  return r;
end $$;

-- =====================================================================
-- ERİŞİM KURALLARI
-- =====================================================================
alter table expertise.packages            enable row level security;
alter table expertise.city_distances      enable row level security;
alter table expertise.dealers             enable row level security;
alter table expertise.valets              enable row level security;
alter table expertise.valet_applications  enable row level security;
alter table expertise.dealer_applications enable row level security;
alter table expertise.file_deletions      enable row level security;
alter table expertise.requests            enable row level security;
alter table expertise.request_events      enable row level security;
alter table expertise.request_photos      enable row level security;
alter table expertise.valet_forms         enable row level security;
alter table expertise.reports             enable row level security;
alter table expertise.job_rejects         enable row level security;
alter table expertise.ratings             enable row level security;
alter table expertise.complaints          enable row level security;

create policy exp_packages_admin  on expertise.packages           for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_distances_admin on expertise.city_distances     for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_dealers_admin   on expertise.dealers            for select to authenticated using (core.has_permission('dealer', 'view') or core.has_permission('expertise', 'view'));
create policy exp_valets_admin    on expertise.valets             for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_vapps_admin     on expertise.valet_applications for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_dapps_admin     on expertise.dealer_applications for select to authenticated using (core.has_permission('dealer', 'view'));
create policy exp_requests_admin  on expertise.requests           for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_events_admin    on expertise.request_events     for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_photos_admin    on expertise.request_photos     for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_forms_admin     on expertise.valet_forms        for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_reports_admin   on expertise.reports           for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_rejects_admin   on expertise.job_rejects        for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_ratings_admin   on expertise.ratings            for select to authenticated using (core.has_permission('expertise', 'view'));
create policy exp_complaints_admin on expertise.complaints        for select to authenticated using (core.has_permission('expertise', 'view'));

-- Şifreli IBAN sütunları hiçbir istemciye açılmaz: sütun bazlı izin
grant select on expertise.packages, expertise.city_distances, expertise.valet_applications, expertise.dealer_applications,
  expertise.requests, expertise.request_events, expertise.request_photos, expertise.valet_forms, expertise.reports,
  expertise.job_rejects, expertise.ratings, expertise.complaints to authenticated;
grant select (id, kind, name, city_id, district_id, address, phone, contact_name, user_id, is_active, created_at, updated_at)
  on expertise.dealers to authenticated;
grant select (user_id, full_name, phone, city_id, district_id, license_class, experience, status, created_at, updated_at)
  on expertise.valets to authenticated;

-- ---------- İşlev erişimi (yeni işlevler varsayılan olarak kapalı gelir; gerekenler tek tek açılır) ----------
grant execute on function
  api.list_expertise_packages(), api.list_expertise_dealers(smallint, text),
  api.submit_valet_application(text, text, text, smallint, int, text, text, text, text, text, text, text),
  api.submit_dealer_application(text, text, text, text, text, text, smallint, int, text, text, text[])
  to anon, authenticated;
grant execute on function
  api.quote_expertise(uuid, uuid, smallint),
  api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text),
  api.my_expertise_requests(), api.get_my_expertise_request(uuid), api.cancel_expertise_request(uuid, text),
  api.rate_expertise(uuid, smallint, text), api.open_expertise_complaint(uuid, text, text),
  api.valet_my_jobs(), api.valet_decide_job(uuid, boolean, text), api.valet_add_photo(uuid, text, text),
  api.valet_mark_status(uuid, text, numeric, numeric, text), api.valet_submit_form(uuid, text, text),
  api.upload_expertise_report(uuid, text), api.valet_complete_job(uuid, numeric, numeric), api.dealer_my_jobs(),
  api.admin_list_expertise_requests(text, smallint, int, int), api.admin_approve_expertise_request(uuid),
  api.admin_suggest_valets(uuid), api.admin_assign_valet(uuid, uuid), api.admin_complete_expertise_request(uuid),
  api.admin_cancel_expertise_request(uuid, text, boolean), api.admin_valet_stats(date, smallint, int),
  api.admin_close_complaint(uuid, text),
  api.admin_save_expertise_package(uuid, text, text, numeric, boolean, int, boolean), api.admin_set_pricing_mode(text),
  api.admin_set_distance(smallint, smallint, int),
  api.admin_save_dealer(uuid, text, text, smallint, int, text, text, text, boolean), api.admin_set_valet_status(uuid, text),
  api.admin_set_partner_iban(text, uuid, text), api.admin_reveal_partner_iban(text, uuid, text),
  api.admin_decide_valet_application(uuid, boolean, text), api.admin_decide_dealer_application(uuid, boolean, text)
  to authenticated;
grant execute on function expertise.activate_valet(uuid, uuid), expertise.activate_dealer(uuid, uuid) to service_role;
