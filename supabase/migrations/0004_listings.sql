-- =====================================================================
-- 0004 İLANLAR (ücretsiz ve açık artırma ilanı oluşturma, yayın, limitler)
-- Tasarım belgesi: bölüm 5 (ilan tabloları), 13-16. Açık artırma motoru (slot, masa, teklif) 0005'te.
-- Kurallar:
--  * Yazma yalnızca security definer işlevlerle (api şeması). İstemci tablolara yazamaz.
--  * Kapalı modülde ilan açılamaz (modül anahtarı: auction).
--  * Araç sınıfı kapalıysa (örn. ticari) ilan verilemez; açık artırma ve ücretsiz ayrı denetlenir.
--  * Bireysel üye: yılda en çok 3 ücretsiz ilan, aynı anda yayında en çok 1 ücretsiz ilan.
--    İkinci ilan için mevcut ilan kaldırılır ya da açık artırma (ücretli, sınırsız) ilanı verilir.
--  * Plaka yalnızca gizli tabloda durur, sitede metin olarak gösterilmez.
--  * Marka, model ve model yılı doğrulamadan (EİDS) gelir; doğrulanınca kullanıcı değiştiremez.
-- =====================================================================

create type auction.listing_kind   as enum ('free', 'auction');
create type auction.listing_status as enum ('draft', 'pending_approval', 'live', 'passive', 'sold', 'removed', 'rejected');

create sequence auction.listing_no_seq start 10000001;

create table auction.listings (
  id             uuid primary key default gen_random_uuid(),
  listing_no     bigint not null unique default nextval('auction.listing_no_seq'),
  owner_id       uuid not null references core.profiles(id),
  kind           auction.listing_kind not null,
  status         auction.listing_status not null default 'draft',
  title          text,
  description    text,
  price          numeric(14,2) check (price is null or price > 0),   -- ücretsiz: istenen fiyat, açık artırma: açılış fiyatı
  city_id        smallint references core.cities(id),
  district_id    int references core.districts(id),
  fee_journal_id uuid references finance.journals(id),                -- açık artırma ilan ücreti
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  submitted_at   timestamptz,
  published_at   timestamptz,
  expires_at     timestamptz,
  decided_by     uuid references core.profiles(id),
  decision_note  text,
  removed_at     timestamptz
);
create index listings_owner_idx  on auction.listings (owner_id, status);
create index listings_status_idx on auction.listings (status, kind, published_at desc);
create trigger listings_touch before update on auction.listings
  for each row execute function core.touch_updated_at();

create table auction.vehicles (
  listing_id     uuid primary key references auction.listings(id) on delete cascade,
  vehicle_type   text not null references core.vehicle_types(code),
  brand_id       int references core.brands(id),
  model_id       int references core.models(id),
  sub_model_name text,
  model_year     smallint check (model_year between 1950 and 2100),
  km             int check (km >= 0),
  fuel           text,
  gear           text,
  body           text,
  drive          text,
  color          text,
  engine         text,
  tramer_status  text check (tramer_status in ('none', 'yes', 'unknown')),
  tramer_amount  numeric(14,2) check (tramer_amount is null or tramer_amount >= 0),
  warranty       boolean,
  swap_ok        boolean,
  first_owner    boolean,
  plate_verified boolean not null default false,
  eids_locked    boolean not null default false     -- true olunca marka, model, yıl değişmez
);

-- Plaka: ayrı ve kapalı tablo. İstemciye hiçbir yetki verilmez.
create table auction.vehicle_private (
  listing_id uuid primary key references auction.listings(id) on delete cascade,
  plate      text not null check (plate ~ '^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$')
);
create index vehicle_private_plate_idx on auction.vehicle_private (plate);

create table auction.vehicle_paint_parts (
  listing_id uuid not null references auction.listings(id) on delete cascade,
  part       text not null check (part in
               ('front_bumper', 'hood', 'roof', 'trunk', 'rear_bumper',
                'front_left_fender', 'front_right_fender', 'rear_left_fender', 'rear_right_fender',
                'front_left_door', 'front_right_door', 'rear_left_door', 'rear_right_door')),
  status     text not null check (status in ('original', 'local_paint', 'painted', 'replaced')),
  primary key (listing_id, part)
);

create table auction.listing_photos (
  id         uuid primary key default gen_random_uuid(),
  listing_id uuid not null references auction.listings(id) on delete cascade,
  file_path  text not null,
  sort_order smallint not null default 0,
  created_at timestamptz not null default now()
);
create index listing_photos_idx on auction.listing_photos (listing_id, sort_order);

create table auction.listing_documents (
  id          uuid primary key default gen_random_uuid(),
  listing_id  uuid not null references auction.listings(id) on delete cascade,
  kind        text not null check (kind in ('expertise_report')),
  source      text not null default 'seller' check (source in ('seller', 'platform')),   -- platform: bizim ekspertizden
  file_path   text not null,
  uploaded_by uuid references core.profiles(id),
  created_at  timestamptz not null default now()
);
create index listing_documents_idx on auction.listing_documents (listing_id);

-- ---------- Ayarlar (hepsi adminden değişir) ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('auction.block_amount',            '5000',    'number', 'auction', true,  'Masaya oturmak için bloke edilen tutar (TL). Tüm üyeler için aynı. Modül ücretinden küçük olamaz.'),
  ('auction.module_fee',              '5000',    'number', 'auction', true,  'Satış onaylanınca alınan modül ücreti (TL). Bloke tutarından büyük olamaz.'),
  ('auction.listing_fee',             '0',       'number', 'auction', true,  'Açık artırma ilan ücreti (TL). 0 ise ücret alınmaz. HENÜZ BELİRLENMEDİ.'),
  ('listing.approval_mode',           '"admin"', 'text',   'auction', false, 'İlan onay modu: admin (admin onaylı) ya da auto (otomatik)'),
  ('listing.min_photos',              '5',       'number', 'auction', true,  'İlan için en az fotoğraf sayısı'),
  ('listing.max_photos',              '40',      'number', 'auction', true,  'İlan için en çok fotoğraf sayısı (en az sayısından fazlası serbest)'),
  ('listing.free_duration_days',      '30',      'number', 'auction', true,  'Ücretsiz ilanın yayında kalma süresi (gün)'),
  ('listing.free_year_limit_individual', '3',    'number', 'auction', true,  'Bireysel üye için son 12 ayda en çok ücretsiz ilan sayısı'),
  ('listing.free_year_limit_corporate',  '5',    'number', 'auction', true,  'Kurumsal üye için son 12 ayda en çok ücretsiz ilan sayısı'),
  ('listing.free_max_live_individual',   '1',    'number', 'auction', true,  'Bireysel üyenin aynı anda yayında en çok ücretsiz ilanı'),
  ('listing.free_max_live_corporate',    '50',   'number', 'auction', true,  'Kurumsal üyenin aynı anda yayında en çok ücretsiz ilanı. HENÜZ BELİRLENMEDİ.'),
  ('eids.mode',                       '"test"',  'text',   'settings', false, 'EİDS modu: test ya da live. Test modunda plaka doğrulaması simüle edilir.');

-- Bloke tutarı modül ücretinden küçük olamaz (iki ayar da adminden değişir)
create or replace function core.check_block_vs_fee() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
declare b numeric; f numeric;
begin
  b := case when new.key = 'auction.block_amount' then (new.value #>> '{}')::numeric
            else (select (value #>> '{}')::numeric from core.settings where key = 'auction.block_amount') end;
  f := case when new.key = 'auction.module_fee' then (new.value #>> '{}')::numeric
            else (select (value #>> '{}')::numeric from core.settings where key = 'auction.module_fee') end;
  if b is not null and f is not null and b < f then
    raise exception 'Bloke tutarı (%) modül ücretinden (%) küçük olamaz', b, f using errcode = 'check_violation';
  end if;
  return new;
end $$;
create trigger settings_block_vs_fee before insert or update on core.settings
  for each row when (new.key in ('auction.block_amount', 'auction.module_fee'))
  execute function core.check_block_vs_fee();

-- ---------- İç yardımcılar ----------
create or replace function auction._num_setting(p_key text) returns numeric
language sql stable security definer set search_path = core, pg_temp as $$
  select (value #>> '{}')::numeric from core.settings where key = p_key
$$;

create or replace function auction._valid_option(p_group text, p_code text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select p_code is null or exists (select 1 from core.catalog_options where group_key = p_group and code = p_code and is_active)
$$;

-- ---------- İstemci işlevleri (api) ----------

-- 1) Taslak aç: tür ve araç sınıfı baştan seçilir, kapalı sınıf ve kapalı modül reddedilir
create or replace function api.create_listing_draft(p_kind text, p_vehicle_type text) returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('free', 'auction') then
    raise exception 'Geçersiz ilan türü' using errcode = 'invalid_parameter_value';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'İlan verme şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if not core.vehicle_type_allowed(p_vehicle_type, p_kind) then
    raise exception 'Bu araç sınıfı için bu tür ilan verilemiyor' using errcode = 'insufficient_privilege';
  end if;
  insert into auction.listings (owner_id, kind) values (auth.uid(), p_kind::auction.listing_kind) returning id into v_id;
  insert into auction.vehicles (listing_id, vehicle_type) values (v_id, p_vehicle_type);
  return v_id;
end $$;

-- 2) Taslağı adım adım güncelle (yalnızca gönderilen alanlar değişir)
create or replace function api.update_listing_draft(p_id uuid, p_data jsonb) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; v auction.vehicles;
  v_city smallint; v_district int; v_brand int; v_model int; v_year smallint;
  k text;
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Yalnızca taslak ilan düzenlenebilir' using errcode = 'insufficient_privilege';
  end if;
  select * into v from auction.vehicles where listing_id = p_id for update;

  for k in select jsonb_object_keys(p_data) loop
    if k not in ('title','description','price','city_id','district_id','km','fuel','gear','body','drive','color',
                 'engine','sub_model_name','tramer_status','tramer_amount','warranty','swap_ok','first_owner',
                 'brand_id','model_id','model_year') then
      raise exception 'Bilinmeyen alan: %', k using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  if v.eids_locked and (p_data ? 'brand_id' or p_data ? 'model_id' or p_data ? 'model_year') then
    raise exception 'Marka, model ve model yılı doğrulamadan geldi, değiştirilemez' using errcode = 'insufficient_privilege';
  end if;

  v_city := case when p_data ? 'city_id' then (p_data ->> 'city_id')::smallint else l.city_id end;
  v_district := case when p_data ? 'district_id' then (p_data ->> 'district_id')::int else l.district_id end;
  if v_district is not null and not exists (select 1 from core.districts where id = v_district and city_id = v_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;

  v_brand := case when p_data ? 'brand_id' then (p_data ->> 'brand_id')::int else v.brand_id end;
  v_model := case when p_data ? 'model_id' then (p_data ->> 'model_id')::int else v.model_id end;
  if v_brand is not null and not exists (select 1 from core.brand_vehicle_types where brand_id = v_brand and vehicle_type = v.vehicle_type) then
    raise exception 'Bu marka seçilen araç sınıfında yok' using errcode = 'invalid_parameter_value';
  end if;
  if v_model is not null and not exists (select 1 from core.models where id = v_model and brand_id = v_brand and vehicle_type = v.vehicle_type) then
    raise exception 'Bu model seçilen marka ve araç sınıfında yok' using errcode = 'invalid_parameter_value';
  end if;
  v_year := case when p_data ? 'model_year' then (p_data ->> 'model_year')::smallint else v.model_year end;

  if not (auction._valid_option('fuel',  case when p_data ? 'fuel'  then p_data ->> 'fuel'  end)
      and auction._valid_option('gear',  case when p_data ? 'gear'  then p_data ->> 'gear'  end)
      and auction._valid_option('body',  case when p_data ? 'body'  then p_data ->> 'body'  end)
      and auction._valid_option('drive', case when p_data ? 'drive' then p_data ->> 'drive' end)
      and auction._valid_option('color', case when p_data ? 'color' then p_data ->> 'color' end)
      and auction._valid_option(case when v.vehicle_type = 'motorsiklet_utv_atv' then 'engine_moto' else 'engine_car' end,
                                case when p_data ? 'engine' then p_data ->> 'engine' end)) then
    raise exception 'Geçersiz seçenek değeri' using errcode = 'invalid_parameter_value';
  end if;

  update auction.listings set
    title       = case when p_data ? 'title' then nullif(trim(p_data ->> 'title'), '') else title end,
    description = case when p_data ? 'description' then nullif(trim(p_data ->> 'description'), '') else description end,
    price       = case when p_data ? 'price' then (p_data ->> 'price')::numeric else price end,
    city_id     = v_city,
    district_id = v_district
  where id = p_id;

  update auction.vehicles set
    brand_id = v_brand, model_id = v_model, model_year = v_year,
    sub_model_name = case when p_data ? 'sub_model_name' then nullif(trim(p_data ->> 'sub_model_name'), '') else sub_model_name end,
    km        = case when p_data ? 'km' then (p_data ->> 'km')::int else km end,
    fuel      = case when p_data ? 'fuel' then p_data ->> 'fuel' else fuel end,
    gear      = case when p_data ? 'gear' then p_data ->> 'gear' else gear end,
    body      = case when p_data ? 'body' then p_data ->> 'body' else body end,
    drive     = case when p_data ? 'drive' then p_data ->> 'drive' else drive end,
    color     = case when p_data ? 'color' then p_data ->> 'color' else color end,
    engine    = case when p_data ? 'engine' then p_data ->> 'engine' else engine end,
    tramer_status = case when p_data ? 'tramer_status' then p_data ->> 'tramer_status' else tramer_status end,
    tramer_amount = case when p_data ? 'tramer_amount' then (p_data ->> 'tramer_amount')::numeric else tramer_amount end,
    warranty  = case when p_data ? 'warranty' then (p_data ->> 'warranty')::boolean else warranty end,
    swap_ok   = case when p_data ? 'swap_ok' then (p_data ->> 'swap_ok')::boolean else swap_ok end,
    first_owner = case when p_data ? 'first_owner' then (p_data ->> 'first_owner')::boolean else first_owner end
  where listing_id = p_id;
end $$;

-- 3) Boya ve değişen parçalar: {"hood":"painted","roof":"original",...}
create or replace function api.set_listing_paint_parts(p_id uuid, p_parts jsonb) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; k text;
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Yalnızca taslak ilan düzenlenebilir' using errcode = 'insufficient_privilege';
  end if;
  for k in select jsonb_object_keys(p_parts) loop
    insert into auction.vehicle_paint_parts (listing_id, part, status) values (p_id, k, p_parts ->> k)
    on conflict (listing_id, part) do update set status = excluded.status;
  end loop;
end $$;

-- 4) Fotoğraf ve ekspertiz raporu (dosya yolu depolamaya yüklendikten sonra kaydedilir)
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
  insert into auction.listing_photos (listing_id, file_path, sort_order) values (p_id, p_path, coalesce(p_order, 0)) returning id into v_id;
  return v_id;
end $$;

create or replace function api.remove_listing_photo(p_photo uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  delete from auction.listing_photos ph using auction.listings l
   where ph.id = p_photo and l.id = ph.listing_id and l.owner_id = auth.uid() and l.status = 'draft';
end $$;

create or replace function api.add_listing_document(p_id uuid, p_path text, p_source text default 'seller') returns uuid
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v_id uuid;
begin
  select * into l from auction.listings where id = p_id;
  if not found or l.owner_id <> auth.uid() or l.status <> 'draft' then
    raise exception 'İlan bulunamadı ya da düzenlenemez' using errcode = 'no_data_found';
  end if;
  if p_source not in ('seller', 'platform') or p_path is null or length(p_path) < 3 then
    raise exception 'Geçersiz belge' using errcode = 'invalid_parameter_value';
  end if;
  -- "platform" kaynaklı rapor yalnızca kendi ekspertiz hizmetimizden gelir; istemci bunu işaretleyemez.
  if p_source = 'platform' then
    raise exception 'Platform raporu yalnızca ekspertiz hizmetinden eklenir' using errcode = 'insufficient_privilege';
  end if;
  insert into auction.listing_documents (listing_id, kind, source, file_path, uploaded_by)
  values (p_id, 'expertise_report', 'seller', p_path, auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- 5) Plaka doğrulama. TEST MODU: EİDS bağlanana kadar plaka ve araç bilgisi simüle edilir.
--    Canlı modda bu işlev çalışmaz; gerçek doğrulama EİDS geçidinden gelir (0007).
create or replace function api.verify_plate_test(p_id uuid, p_plate text, p_brand_id int, p_model_id int, p_year smallint)
returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v auction.vehicles; v_plate text := upper(regexp_replace(coalesce(p_plate, ''), '\s', '', 'g'));
begin
  if (core.get_setting('eids.mode') #>> '{}') <> 'test' then
    raise exception 'Test doğrulaması kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() or l.status <> 'draft' then
    raise exception 'İlan bulunamadı ya da düzenlenemez' using errcode = 'no_data_found';
  end if;
  select * into v from auction.vehicles where listing_id = p_id for update;
  if v_plate !~ '^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$' then
    raise exception 'Plaka biçimi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from core.models where id = p_model_id and brand_id = p_brand_id and vehicle_type = v.vehicle_type) then
    raise exception 'Marka ve model seçilen araç sınıfına uymuyor' using errcode = 'invalid_parameter_value';
  end if;
  insert into auction.vehicle_private (listing_id, plate) values (p_id, v_plate)
    on conflict (listing_id) do update set plate = excluded.plate;
  update auction.vehicles set brand_id = p_brand_id, model_id = p_model_id, model_year = p_year,
         plate_verified = true, eids_locked = true where listing_id = p_id;
end $$;

-- 6) Yayına gönder. Tüm kurallar burada, sunucuda denetlenir.
create or replace function api.submit_listing(p_id uuid) returns auction.listing_status
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; v auction.vehicles; p core.profiles;
  v_corp boolean; v_live int; v_year int; v_max_live numeric; v_max_year numeric;
  v_fee numeric; v_mode text; v_status auction.listing_status;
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

  if l.kind = 'free' then
    v_max_live := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end);
    v_max_year := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end);
    select count(*) into v_live from auction.listings
      where owner_id = l.owner_id and kind = 'free' and status in ('pending_approval', 'live') and id <> p_id;
    if v_live >= v_max_live then
      raise exception 'Yayında zaten % ücretsiz ilanın var. Yenisini vermek için mevcut ilanı kaldır ya da açık artırma ilanı ver.', v_live
        using errcode = 'check_violation';
    end if;
    select count(*) into v_year from auction.listings
      where owner_id = l.owner_id and kind = 'free' and submitted_at >= now() - interval '1 year'
        and status <> 'rejected' and id <> p_id;
    if v_year >= v_max_year then
      raise exception 'Son 12 ayda en fazla % ücretsiz ilan verebilirsin. Açık artırma ilanı vermeyi dene.', v_max_year::int
        using errcode = 'check_violation';
    end if;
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

  v_mode := core.get_setting('listing.approval_mode') #>> '{}';
  v_status := case when v_mode = 'auto' then 'live' else 'pending_approval' end;

  update auction.listings set
    status = v_status, submitted_at = now(), fee_journal_id = l.fee_journal_id,
    published_at = case when v_status = 'live' then now() end,
    expires_at   = case when v_status = 'live' and l.kind = 'free'
                        then now() + make_interval(days => auction._num_setting('listing.free_duration_days')::int) end
  where id = p_id;
  return v_status;
end $$;

-- 7) Üye kendi ilanını kaldırır (ücretsiz ilan). Açık artırma ilanı yayındayken yalnızca admin kaldırır.
create or replace function api.remove_my_listing(p_id uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings;
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status not in ('draft', 'pending_approval', 'live') then
    raise exception 'Bu ilan kaldırılamaz' using errcode = 'invalid_parameter_value';
  end if;
  if l.kind = 'auction' and l.status in ('pending_approval', 'live') then
    raise exception 'Ücret ödenmiş açık artırma ilanını yalnızca yönetici kaldırabilir' using errcode = 'insufficient_privilege';
  end if;
  update auction.listings set status = 'removed', removed_at = now() where id = p_id;
end $$;

-- ---------- Yönetici işlevleri ----------
create or replace function api.admin_approve_listing(p_id uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings;
begin
  if not core.has_permission('auction', 'approve') then
    raise exception 'İlan onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status <> 'pending_approval' then
    raise exception 'Onay bekleyen ilan bulunamadı' using errcode = 'no_data_found';
  end if;
  update auction.listings set status = 'live', published_at = now(), decided_by = auth.uid(),
    expires_at = case when kind = 'free'
                      then now() + make_interval(days => auction._num_setting('listing.free_duration_days')::int) end
  where id = p_id;
  perform core.write_audit('listing.approve', 'listings', p_id::text, to_jsonb(l.status), to_jsonb('live'::text));
end $$;

create or replace function api.admin_reject_listing(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare l auction.listings;
begin
  if not core.has_permission('auction', 'approve') then
    raise exception 'İlan reddetme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Ret nedeni zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status <> 'pending_approval' then
    raise exception 'Onay bekleyen ilan bulunamadı' using errcode = 'no_data_found';
  end if;
  update auction.listings set status = 'rejected', decided_by = auth.uid(), decision_note = trim(p_reason) where id = p_id;
  -- İlan hiç yayınlanmadıysa ödenen ilan ücreti tam iade edilir
  if l.fee_journal_id is not null then
    perform finance.refund(l.fee_journal_id, (select amount from finance.postings
        where journal_id = l.fee_journal_id and account_id = finance.system_account('company_revenue')),
        'refund:listing:' || p_id::text, 'İlan reddedildi, ücret iadesi');
  end if;
  perform core.write_audit('listing.reject', 'listings', p_id::text, null, to_jsonb(trim(p_reason)));
end $$;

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
  update auction.listings set status = 'removed', removed_at = now(), decided_by = auth.uid(), decision_note = trim(p_reason) where id = p_id;
  perform core.write_audit('listing.remove', 'listings', p_id::text, to_jsonb(l.status), to_jsonb(trim(p_reason)));
end $$;

-- Süresi dolan ücretsiz ilanları pasife alır (zamanlanmış iş çağıracak)
create or replace function auction.expire_listings() returns int
language plpgsql security definer set search_path = auction, pg_temp as $$
declare n int;
begin
  update auction.listings set status = 'passive'
   where kind = 'free' and status = 'live' and expires_at is not null and expires_at <= now();
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------- Okuma işlevleri ----------

-- Ücretsiz ilan hakkı durumu: kaç hakkı kullandı, kaç hakkı kaldı
create or replace function api.my_listing_quota()
returns table (year_limit int, year_used int, year_remaining int, max_live int, live_now int, can_submit_free boolean)
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare v_corp boolean; v_lim int; v_used int; v_max int; v_live int;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select account_type = 'corporate' into v_corp from core.profiles where id = auth.uid();
  v_lim := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end)::int;
  v_max := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end)::int;
  select count(*) into v_used from auction.listings
   where owner_id = auth.uid() and kind = 'free' and submitted_at >= now() - interval '1 year' and status <> 'rejected';
  select count(*) into v_live from auction.listings
   where owner_id = auth.uid() and kind = 'free' and status in ('pending_approval', 'live');
  return query select v_lim, v_used, greatest(v_lim - v_used, 0), v_max, v_live, (v_used < v_lim and v_live < v_max);
end $$;

-- Üyenin kendi ilanları
create or replace function api.my_listings()
returns table (id uuid, listing_no bigint, kind text, status text, title text, price numeric,
               created_at timestamptz, submitted_at timestamptz, published_at timestamptz, expires_at timestamptz, decision_note text)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.status::text, l.title, l.price, l.created_at, l.submitted_at,
         l.published_at, l.expires_at, l.decision_note
    from auction.listings l where l.owner_id = auth.uid() order by l.created_at desc
$$;

-- Herkese açık ilan listesi (süzgeçli). Plaka ve sahip bilgisi çıkmaz.
create or replace function api.list_public_listings(
  p_kind text default null, p_vehicle_type text default null, p_city_id smallint default null,
  p_brand_id int default null, p_model_id int default null,
  p_year_min smallint default null, p_year_max smallint default null,
  p_km_max int default null, p_price_min numeric default null, p_price_max numeric default null,
  p_sort text default 'newest', p_limit int default 24, p_offset int default 0
) returns table (
  id uuid, listing_no bigint, kind text, title text, price numeric, city text, district text,
  brand text, model text, model_year smallint, km int, fuel text, gear text, vehicle_type text,
  cover_photo text, photo_count bigint, has_expertise_report boolean, published_at timestamptz
)
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select l.id, l.listing_no, l.kind::text, l.title, l.price, c.name, d.name, b.name, m.name,
         v.model_year, v.km, v.fuel, v.gear, v.vehicle_type,
         (select file_path from auction.listing_photos p where p.listing_id = l.id order by p.sort_order, p.created_at limit 1),
         (select count(*) from auction.listing_photos p where p.listing_id = l.id),
         exists (select 1 from auction.listing_documents x where x.listing_id = l.id),
         l.published_at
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
   order by case when p_sort = 'price_asc' then l.price end asc,
            case when p_sort = 'price_desc' then l.price end desc,
            l.published_at desc
   limit least(greatest(coalesce(p_limit, 24), 1), 100)
   offset greatest(coalesce(p_offset, 0), 0)
$$;

-- İlan ayrıntısı: yayındaki ilan herkese, diğerleri yalnızca sahibine ve yetkili yöneticiye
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
alter table auction.listings          enable row level security;
alter table auction.vehicles          enable row level security;
alter table auction.vehicle_private   enable row level security;
alter table auction.vehicle_paint_parts enable row level security;
alter table auction.listing_photos    enable row level security;
alter table auction.listing_documents enable row level security;

-- İstemci tabloları doğrudan okuyamaz; yalnızca yetkili yönetici okuyabilir (plaka dahil, ayrı yetkiyle)
create policy listings_admin_select  on auction.listings          for select to authenticated using (core.has_permission('auction', 'view'));
create policy vehicles_admin_select  on auction.vehicles          for select to authenticated using (core.has_permission('auction', 'view'));
create policy paint_admin_select     on auction.vehicle_paint_parts for select to authenticated using (core.has_permission('auction', 'view'));
create policy photos_admin_select    on auction.listing_photos    for select to authenticated using (core.has_permission('auction', 'view'));
create policy docs_admin_select      on auction.listing_documents for select to authenticated using (core.has_permission('auction', 'view'));
create policy private_admin_select   on auction.vehicle_private   for select to authenticated using (core.has_permission('auction', 'approve'));

grant usage on schema auction to authenticated;
grant select on auction.listings, auction.vehicles, auction.vehicle_paint_parts, auction.listing_photos,
                auction.listing_documents, auction.vehicle_private to authenticated;

-- İşlev erişimi: önce kapat, sonra tek tek aç
revoke execute on all functions in schema auction, api from public, anon, authenticated;
grant usage on schema auction to service_role;
grant execute on function auction.expire_listings() to service_role;

grant execute on function
  api.create_listing_draft(text, text), api.update_listing_draft(uuid, jsonb),
  api.set_listing_paint_parts(uuid, jsonb), api.add_listing_photo(uuid, text, smallint),
  api.remove_listing_photo(uuid), api.add_listing_document(uuid, text, text),
  api.verify_plate_test(uuid, text, int, int, smallint), api.submit_listing(uuid),
  api.remove_my_listing(uuid), api.my_listings(), api.my_listing_quota(),
  api.admin_approve_listing(uuid), api.admin_reject_listing(uuid, text), api.admin_remove_listing(uuid, text)
  to authenticated;
grant execute on function api.list_public_listings(text, text, smallint, int, int, smallint, smallint, int, numeric, numeric, text, int, int),
                          api.get_listing(uuid)
  to anon, authenticated;

-- Önceki dosyalarda verilen api yetkileri yukarıdaki toplu "revoke" ile kalktı, geri verilir
grant execute on function api.wallet_summary(), api.wallet_movements(text, timestamptz, timestamptz, int, int),
  api.start_topup(numeric), api.test_complete_topup(uuid, text),
  api.admin_adjust_wallet(uuid, numeric, text, text), api.finance_reconcile()
  to authenticated;
