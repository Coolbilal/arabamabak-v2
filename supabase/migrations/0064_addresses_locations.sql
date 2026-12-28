-- 0064 Adres ve konum: üye profili, kurumsal başvuru, vale başvurusu, ilan (adres + harita pini), ekspertiz talebi (aracın bulunduğu yer)
-- KULLANICI KARARLARI (28 Aralık):
--  * Açık adres: bireysel üye (isteğe bağlı), kurumsal başvuru (il, ilçe, adres ZORUNLU), vale başvurusu (ZORUNLU). Bayi başvurusunda zaten var.
--  * İlan (ücretsiz ve açık artırma): açık adres + harita pini (enlem, boylam) ZORUNLU (yeni gönderimlerde). İlan sayfasında il/ilçe yazısı ve
--    HARİTA herkese (ziyaretçi dahil) görünür; açık adres YAZISI yalnızca ilan sahibine ve yetkili yöneticiye görünür (yer kaplamasın).
--  * Açık artırma teklif listesinde teklif verenin yalnızca adı ve İLİ görünür (değişmez; adres oraya hiç yansımaz).
--  * Ekspertiz talebinde aracın bulunduğu yerin pini (adres zaten vardı). Vale/eksper için konum bilgisi gerekmez.
-- Enum yok, tek parça. Eski kayıtlara dokunulmaz (adres alanları boş kalır). Mevcut yayındaki ilanlarda harita görünmez.

-- ============================================================ 1) Ayar
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('listing.location_required', 'true', 'boolean', 'general', false,
   'İlan göndermek için açık adres ve harita pini zorunlu mu (kapatılırsa eski davranış)')
on conflict (key) do nothing;

-- ============================================================ 2) Sütunlar ve tablo
alter table core.profiles add column if not exists address text;
alter table core.profiles drop constraint if exists profiles_address_len;
alter table core.profiles add constraint profiles_address_len check (address is null or length(address) <= 300);

alter table core.corporate_profiles add column if not exists city_id smallint references core.cities(id);
alter table core.corporate_profiles add column if not exists district_id integer references core.districts(id);
alter table core.corporate_profiles add column if not exists address text;

alter table expertise.valet_applications add column if not exists address text;

alter table expertise.requests add column if not exists car_lat numeric(9,6);
alter table expertise.requests add column if not exists car_lng numeric(9,6);

-- İlan konumu: ilan başına bir satır. Doğrudan istemci erişimi yok; okuma/yazma yalnızca işlevlerle.
create table if not exists auction.listing_places (
  listing_id uuid primary key references auction.listings(id) on delete cascade,
  address    text not null check (length(address) between 10 and 300),
  lat        numeric(9,6) not null,
  lng        numeric(9,6) not null,
  updated_at timestamptz not null default now()
);
alter table auction.listing_places enable row level security;
revoke all on auction.listing_places from anon, authenticated;

-- ============================================================ 3) İç yardımcı
-- Türkiye çevresi kaba sınır kutusu (sunucu tarafı akıl denetimi)
create or replace function core._valid_point(p_lat numeric, p_lng numeric) returns boolean
language sql immutable set search_path = pg_temp as $$
  select p_lat is not null and p_lng is not null and p_lat between 35.5 and 42.5 and p_lng between 25.5 and 45.0
$$;
revoke all on function core._valid_point(numeric, numeric) from public, anon, authenticated;

-- ============================================================ 4) Üye profili: adres
-- p_address: null = değişmez (eski istemciler adresi silmesin), '' = siler, dolu = 10-300 karakter
drop function if exists api.update_my_profile(text, text, smallint, integer);
create or replace function api.update_my_profile(p_full_name text, p_phone text, p_city_id smallint default null,
                                                 p_district_id integer default null, p_address text default null)
returns void language plpgsql security definer set search_path = core, pg_temp as $$
declare v_phone text; p core.profiles; v_addr text := trim(p_address);
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_full_name)), 0) < 3 or length(trim(p_full_name)) > 100 then
    raise exception 'Ad soyad 3-100 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  v_phone := core.normalize_phone(p_phone);
  if v_phone is null then
    raise exception 'Telefon numarası geçersiz (örnek: 05XX XXX XX XX)' using errcode = 'invalid_parameter_value';
  end if;
  if p_district_id is not null and not exists (select 1 from core.districts where id = p_district_id and city_id = p_city_id) then
    raise exception 'Seçilen ilçe bu ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  if v_addr is not null and v_addr <> '' and (length(v_addr) < 10 or length(v_addr) > 300) then
    raise exception 'Açık adres 10-300 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into p from core.profiles where id = auth.uid() for update;
  update core.profiles set full_name = trim(p_full_name), phone = v_phone,
         phone_verified_at = case when p.phone is not distinct from v_phone then p.phone_verified_at else null end,
         city_id = p_city_id, district_id = p_district_id,
         address = case when v_addr is null then address else nullif(v_addr, '') end
   where id = auth.uid();
end $$;
revoke all on function api.update_my_profile(text, text, smallint, integer, text) from public, anon;
grant execute on function api.update_my_profile(text, text, smallint, integer, text) to authenticated;

-- ============================================================ 5) Kurumsal başvuru: il, ilçe, adres
drop function if exists api.apply_corporate(text, text, text, text, text, text, text, text);
create or replace function api.apply_corporate(p_company text, p_short text, p_tax_office text, p_tax_no text, p_rep_name text,
                                               p_rep_tc text, p_tax_cert_path text, p_eids_path text,
                                               p_city smallint, p_district integer, p_address text)
returns void language plpgsql security definer set search_path = core, extensions, pg_temp as $$
declare c core.corporate_profiles; v_key text; v_addr text := trim(p_address);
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
  if p_city is null or p_district is null or not exists (select 1 from core.districts where id = p_district and city_id = p_city) then
    raise exception 'Firmanın ilini ve ilçesini seç' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(v_addr), 0) < 10 or length(v_addr) > 300 then
    raise exception 'Firma açık adresi 10-300 karakter olmalı' using errcode = 'invalid_parameter_value';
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
  -- belgeler kendi klasörümde olmalı (başkasının dosyasını gösteremem)
  if left(p_tax_cert_path, 37) <> auth.uid()::text || '/' or left(p_eids_path, 37) <> auth.uid()::text || '/'
     or position('..' in p_tax_cert_path) > 0 or position('..' in p_eids_path) > 0 then
    raise exception 'Belge yolu geçersiz' using errcode = 'invalid_parameter_value';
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
      city_id = p_city, district_id = p_district, address = v_addr,
      status = 'pending', decision_note = null, decided_by = null, decided_at = null
     where user_id = auth.uid();
  else
    insert into core.corporate_profiles (user_id, company_name, short_name, tax_office, tax_no, rep_name, rep_tc_enc, rep_tc_hash,
                                         tax_cert_path, eids_auth_path, city_id, district_id, address)
    values (auth.uid(), trim(p_company), trim(p_short), trim(p_tax_office), p_tax_no, trim(p_rep_name),
            pgp_sym_encrypt(p_rep_tc, v_key), encode(hmac(p_rep_tc, v_key, 'sha256'), 'hex'), p_tax_cert_path, p_eids_path,
            p_city, p_district, v_addr);
  end if;
end $$;
revoke all on function api.apply_corporate(text, text, text, text, text, text, text, text, smallint, integer, text) from public, anon;
grant execute on function api.apply_corporate(text, text, text, text, text, text, text, text, smallint, integer, text) to authenticated;

-- Kendi kurumsal durumum: il, ilçe, adres de gelir
create or replace function api.my_corporate() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select jsonb_build_object('status', status, 'company_name', company_name, 'short_name', short_name,
           'tax_office', tax_office, 'tax_no', tax_no, 'rep_name', rep_name, 'rep_tc_masked', '*********' ||
           right(extensions.pgp_sym_decrypt(rep_tc_enc, core._pii_key()), 2), 'decision_note', decision_note,
           'city_id', city_id, 'district_id', district_id, 'address', address)
         from core.corporate_profiles where user_id = auth.uid()), jsonb_build_object('status', 'none'))
$$;

-- ============================================================ 6) Vale başvurusu: açık adres zorunlu
drop function if exists api.submit_valet_application(text, text, text, smallint, integer, text, text, text, text, text, text, text);
create or replace function api.submit_valet_application(p_full_name text, p_phone text, p_email text, p_city smallint, p_district integer,
                                                        p_license text, p_experience text, p_recent_jobs text, p_photo text,
                                                        p_record text, p_residence text, p_cv text, p_address text)
returns uuid language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid; v_phone text := regexp_replace(coalesce(p_phone, ''), '[\s()-]', '', 'g'); v_addr text := trim(p_address);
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
  if coalesce(length(v_addr), 0) < 10 or length(v_addr) > 300 then
    raise exception 'Açık adres 10-300 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_photo is null or p_record is null or p_residence is null or p_cv is null then
    raise exception 'Fotoğraf, sicil kaydı, ikametgah ve CV zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if p_district is not null and not exists (select 1 from core.districts where id = p_district and city_id = p_city) then
    raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.valet_applications (full_name, phone, email, city_id, district_id, license_class, experience, recent_jobs,
      photo_path, record_path, residence_path, cv_path, address)
  values (trim(p_full_name), v_phone, nullif(trim(p_email), ''), p_city, p_district, trim(p_license), trim(p_experience),
      nullif(trim(p_recent_jobs), ''), p_photo, p_record, p_residence, p_cv, v_addr) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Bu telefonla bekleyen bir başvuru zaten var' using errcode = 'invalid_parameter_value';
end $$;
revoke all on function api.submit_valet_application(text, text, text, smallint, integer, text, text, text, text, text, text, text, text) from public;
grant execute on function api.submit_valet_application(text, text, text, smallint, integer, text, text, text, text, text, text, text, text) to anon, authenticated;

-- Hesap açılırken başvurudaki adres vale kaydına ve profile geçer
create or replace function expertise.activate_valet(p_application uuid, p_user uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare a expertise.valet_applications;
begin
  select * into a from expertise.valet_applications where id = p_application for update;
  if not found or a.status <> 'approved' then
    raise exception 'Onaylı başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  insert into expertise.valets (user_id, full_name, phone, city_id, district_id, license_class, experience, address)
  values (p_user, a.full_name, a.phone, a.city_id, a.district_id, a.license_class, a.experience, a.address);
  update core.profiles set full_name = a.full_name, phone = a.phone, city_id = a.city_id, district_id = a.district_id,
         address = coalesce(a.address, address) where id = p_user;
  update expertise.valet_applications set status = 'activated', user_id = p_user where id = p_application;
end $$;

-- ============================================================ 7) İlan konumu (adres + harita pini)
create or replace function api.set_listing_place(p_id uuid, p_address text, p_lat numeric, p_lng numeric) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v_addr text := trim(p_address);
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id is distinct from auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Yalnızca taslak ilanın konumu değiştirilebilir' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(v_addr), 0) < 10 or length(v_addr) > 300 then
    raise exception 'Açık adres 10-300 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not core._valid_point(p_lat, p_lng) then
    raise exception 'Harita konumu geçersiz (Türkiye içinde bir nokta seç)' using errcode = 'invalid_parameter_value';
  end if;
  insert into auction.listing_places (listing_id, address, lat, lng) values (p_id, v_addr, round(p_lat, 6), round(p_lng, 6))
  on conflict (listing_id) do update set address = excluded.address, lat = excluded.lat, lng = excluded.lng, updated_at = now();
end $$;
revoke all on function api.set_listing_place(uuid, text, numeric, numeric) from public, anon;
grant execute on function api.set_listing_place(uuid, text, numeric, numeric) to authenticated;

-- İlan gönderilirken (taslak -> onay bekliyor/yayında) konum zorunlu (yalnızca ilan sahibinin kendi işleminde)
create or replace function auction.trg_require_place() returns trigger
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if auth.uid() is not null and auth.uid() = new.owner_id
     and old.status = 'draft' and new.status in ('pending_approval', 'live')
     and coalesce((core.get_setting('listing.location_required') #>> '{}')::boolean, true)
     and not exists (select 1 from auction.listing_places where listing_id = new.id) then
    raise exception 'Açık adres ve harita konumu zorunlu' using errcode = 'check_violation';
  end if;
  return new;
end $$;
revoke all on function auction.trg_require_place() from public, anon, authenticated;
drop trigger if exists listings_require_place on auction.listings;
create trigger listings_require_place before update of status on auction.listings
  for each row execute function auction.trg_require_place();

-- ============================================================ 8) Ekspertiz talebi: aracın bulunduğu yer (pin)
create or replace function api.set_expertise_place(p_request uuid, p_lat numeric, p_lng numeric) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  select * into r from expertise.requests where id = p_request and requester_id = auth.uid() for update;
  if not found then
    raise exception 'Talep bulunamadı' using errcode = 'no_data_found';
  end if;
  if r.status::text not in ('pending_approval', 'approved', 'assigned', 'accepted') then
    raise exception 'Araç teslim alındıktan sonra konum değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if not core._valid_point(p_lat, p_lng) then
    raise exception 'Harita konumu geçersiz (Türkiye içinde bir nokta seç)' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set car_lat = round(p_lat, 6), car_lng = round(p_lng, 6) where id = p_request;
end $$;
revoke all on function api.set_expertise_place(uuid, numeric, numeric) from public, anon;
grant execute on function api.set_expertise_place(uuid, numeric, numeric) to authenticated;

-- ============================================================ 9) Mevcut işlevlerin yamaları (beklenen sayıda bulunmazsa migration durur)
create or replace function pg_temp.patch_fn(p_sig text, p_old text, p_new text, p_count int default 1) returns void
language plpgsql as $f$
declare v_def text; v_cnt int;
begin
  v_def := pg_get_functiondef(p_sig::regprocedure);
  v_cnt := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_cnt <> p_count then
    raise exception 'Yama başarısız: % içinde "%" % kez bulundu, % bekleniyordu', p_sig, p_old, v_cnt, p_count;
  end if;
  execute replace(v_def, p_old, p_new);
end $f$;

do $patch$
begin
  -- Herkese açık ilan okuma: harita konumu HERKESE, açık adres yazısı yalnızca sahip ve yetkili yöneticiye
  perform pg_temp.patch_fn('api.get_listing(uuid)', $s$if l.owner_id = auth.uid() then$s$,
    $s$r := r || coalesce((select jsonb_build_object('location', jsonb_build_object('lat', x.lat, 'lng', x.lng))
                           || case when l.owner_id = auth.uid() or core.has_permission(core.listing_area(l.kind), 'view')
                                   then jsonb_build_object('address', x.address) else '{}'::jsonb end
                      from auction.listing_places x where x.listing_id = p_id), '{}'::jsonb);
  if l.owner_id = auth.uid() then$s$);

  -- Kendi profilim
  perform pg_temp.patch_fn('api.my_profile()', $s$'city_id', p.city_id, 'district_id', p.district_id,$s$,
    $s$'city_id', p.city_id, 'district_id', p.district_id, 'address', p.address,$s$);

  -- Hesap silme: adres ve konum bilgileri de silinir
  perform pg_temp.patch_fn('core._anonymize_member(uuid)', $s$city_id = null, district_id = null, status = 'closed'$s$,
    $s$city_id = null, district_id = null, address = null, status = 'closed'$s$);
  perform pg_temp.patch_fn('core._anonymize_member(uuid)', $s$tax_cert_path = '', eids_auth_path = '', status = 'suspended'$s$,
    $s$tax_cert_path = '', eids_auth_path = '', city_id = null, district_id = null, address = null, status = 'suspended'$s$);
  perform pg_temp.patch_fn('core._anonymize_member(uuid)', $s$car_address = 'Silinmiş'$s$,
    $s$car_address = 'Silinmiş', car_lat = null, car_lng = null$s$);
  perform pg_temp.patch_fn('core._anonymize_member(uuid)', $s$delete from core.favorites where user_id = p_user;$s$,
    $s$delete from auction.listing_places where listing_id in (select id from auction.listings where owner_id = p_user);
  delete from core.favorites where user_id = p_user;$s$);

  -- Ekspertiz talebi: aracın konumu (talep eden ve yönetici ayrıntısı)
  perform pg_temp.patch_fn('expertise._get_my_request_base(uuid)', $s$'address', r.car_address,$s$,
    $s$'address', r.car_address, 'lat', r.car_lat, 'lng', r.car_lng,$s$);
  perform pg_temp.patch_fn('expertise._admin_get_request_base(uuid)', $s$'address', r.car_address,$s$,
    $s$'address', r.car_address, 'lat', r.car_lat, 'lng', r.car_lng,$s$);

  -- Yönetici ekranları: üye adresi, kurumsal il/ilçe/adres, vale başvurusu adresi
  perform pg_temp.patch_fn('api.admin_get_member(uuid)',
    $s$'district', (select d.name from core.districts d where d.id = p.district_id)),$s$,
    $s$'district', (select d.name from core.districts d where d.id = p.district_id),
      'address', p.address),$s$);
  perform pg_temp.patch_fn('api.admin_get_member(uuid)',
    $s$'decision_note', cp.decision_note, 'decided_at', cp.decided_at, 'created_at', cp.created_at)$s$,
    $s$'decision_note', cp.decision_note, 'decided_at', cp.decided_at, 'created_at', cp.created_at,
           'city', (select c.name from core.cities c where c.id = cp.city_id),
           'district', (select d.name from core.districts d where d.id = cp.district_id), 'address', cp.address)$s$);
  perform pg_temp.patch_fn('api.admin_list_corporate(text,text,integer,integer)',
    $s$'rep_name', x.rep_name, 'status', x.status,$s$,
    $s$'rep_name', x.rep_name, 'status', x.status,
           'city', (select c.name from core.cities c where c.id = x.city_id),
           'district', (select d.name from core.districts d where d.id = x.district_id), 'address', x.address,$s$);
  perform pg_temp.patch_fn('api.admin_list_valet_applications(text,smallint,text,integer,integer)',
    $s$'recent_jobs', a.recent_jobs,$s$, $s$'recent_jobs', a.recent_jobs, 'address', a.address,$s$);
end $patch$;
