-- =====================================================================
-- 0021 EKSPERTİZ TESLİM YÖNTEMİ: vale ile alım ya da araç sahibi kendisi getirir (randevulu)
--  * Anlaşmalı bayide vale ZORUNLU. Kendi bayimizde (franchise) araç sahibi aracı randevu saatinde kendisi getirebilir.
--  * Kendi getirme: mesafe ücreti yok, vale atanamaz, randevu saati zorunlu, araç sahibi onay kutusu zorunlu.
--  * Her iki yönde de talep eden onay verir (onay zamanı kaydedilir).
--  * Bayi paneli işlevleri: aracı teslim aldı, ekspertiz başladı, araç sahibine teslim edildi.
--  * Randevu saatleri: çalışma saatleri, en erken/en geç süre, saat başına kapasite (ayarlardan).
-- =====================================================================

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('expertise.valet_option_enabled', 'true',  'boolean', 'expertise', true,  'Vale ile alım seçeneği açık mı (kapatılırsa yeni talepte vale seçilemez)'),
  ('expertise.self_delivery_enabled','true',  'boolean', 'expertise', true,  'Araç sahibi aracı kendi bayimize kendisi getirebilsin mi'),
  ('expertise.appointment_open_hour','9',     'number',  'expertise', true,  'Randevu için bayinin açılış saati (İstanbul saati, saat)'),
  ('expertise.appointment_close_hour','18',   'number',  'expertise', true,  'Randevu için bayinin kapanış saati; son randevu bu saatten bir saat önce başlar'),
  ('expertise.appointment_min_hours','2',     'number',  'expertise', true,  'Randevu şimdiden en az kaç saat sonrasına verilebilir'),
  ('expertise.appointment_max_days', '14',    'number',  'expertise', true,  'Randevu şimdiden en çok kaç gün sonrasına verilebilir'),
  ('expertise.slot_capacity',        '3',     'number',  'expertise', false, 'Bir bayide aynı saat için en çok kaç randevu alınabilir');

-- ---------- Talep tablosu ----------
alter table expertise.requests add column delivery_mode text not null default 'valet' check (delivery_mode in ('valet', 'self'));
alter table expertise.requests add column appointment_at timestamptz;
alter table expertise.requests add column ack_at timestamptz;
alter table expertise.requests add constraint requests_delivery_check check (
  (delivery_mode = 'valet' and appointment_at is null)
  or (delivery_mode = 'self' and appointment_at is not null and dealer_kind = 'franchise'));

-- Kendi getirme talebine vale atanamaz
create or replace function expertise.block_valet_on_self() returns trigger
language plpgsql as $$
begin
  if new.delivery_mode = 'self' and new.valet_id is not null then
    raise exception 'Araç sahibinin kendisi getirdiği talebe vale atanamaz' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
create trigger requests_block_valet_on_self before insert or update of valet_id, delivery_mode on expertise.requests
  for each row execute function expertise.block_valet_on_self();

-- ---------- Randevu denetimi ----------
create or replace function expertise._check_slot(p_dealer uuid, p_at timestamptz, p_exclude uuid default null) returns void
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare
  v_open int := coalesce(expertise._num('expertise.appointment_open_hour'), 9)::int;
  v_close int := coalesce(expertise._num('expertise.appointment_close_hour'), 18)::int;
  v_min numeric := coalesce(expertise._num('expertise.appointment_min_hours'), 2);
  v_max numeric := coalesce(expertise._num('expertise.appointment_max_days'), 14);
  v_cap int := coalesce(expertise._num('expertise.slot_capacity'), 3)::int;
  v_local timestamp;
begin
  if p_at is null then
    raise exception 'Randevu saati seçilmeli' using errcode = 'invalid_parameter_value';
  end if;
  v_local := p_at at time zone 'Europe/Istanbul';
  if extract(minute from v_local) not in (0, 30) or extract(second from v_local) <> 0 then
    raise exception 'Randevu saat başı ya da buçuk olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if v_local::time < make_time(v_open, 0, 0) or v_local::time > make_time(v_close - 1, 30, 0) then
    raise exception 'Randevu % ile % arasında olmalı', lpad(v_open::text, 2, '0') || ':00', lpad(v_close::text, 2, '0') || ':00'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_at < now() + make_interval(mins => (v_min * 60)::int) then
    raise exception 'Randevu en az % saat sonrasına verilebilir', v_min using errcode = 'invalid_parameter_value';
  end if;
  if p_at > now() + make_interval(days => v_max::int) then
    raise exception 'Randevu en çok % gün sonrasına verilebilir', v_max::int using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from expertise.requests r
       where r.dealer_id = p_dealer and r.delivery_mode = 'self' and r.status <> 'cancelled'
         and r.appointment_at = p_at and (p_exclude is null or r.id <> p_exclude)) >= v_cap then
    raise exception 'Bu saat dolu, başka bir saat seç' using errcode = 'invalid_parameter_value';
  end if;
end $$;
revoke all on function expertise._check_slot(uuid, timestamptz, uuid) from public, anon, authenticated;

-- Seçilen gün için bayinin randevu saatleri (herkes görebilir; dolu saatler 'free' = false)
create or replace function api.list_dealer_slots(p_dealer uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare
  v_open int := coalesce(expertise._num('expertise.appointment_open_hour'), 9)::int;
  v_close int := coalesce(expertise._num('expertise.appointment_close_hour'), 18)::int;
  v_cap int := coalesce(expertise._num('expertise.slot_capacity'), 3)::int;
  v_min numeric := coalesce(expertise._num('expertise.appointment_min_hours'), 2);
  v_max numeric := coalesce(expertise._num('expertise.appointment_max_days'), 14);
  out jsonb := '[]'::jsonb; t timestamptz; h int; m int; v_free boolean;
begin
  if p_day is null or not exists (select 1 from expertise.dealers where id = p_dealer and is_active and kind = 'franchise') then
    return '[]'::jsonb;
  end if;
  for h in v_open .. v_close - 1 loop
    foreach m in array array[0, 30] loop
      t := (p_day + make_time(h, m, 0)) at time zone 'Europe/Istanbul';
      v_free := t >= now() + make_interval(mins => (v_min * 60)::int)
            and t <= now() + make_interval(days => v_max::int)
            and (select count(*) from expertise.requests r
                  where r.dealer_id = p_dealer and r.delivery_mode = 'self' and r.status <> 'cancelled' and r.appointment_at = t) < v_cap;
      out := out || jsonb_build_object('at', t, 'free', v_free);
    end loop;
  end loop;
  return out;
end $$;

-- ---------- Fiyat sorgusu (teslim yöntemi eklendi) ----------
drop function api.quote_expertise(uuid, uuid, smallint);
create or replace function api.quote_expertise(p_package uuid, p_dealer uuid, p_car_city smallint, p_delivery text default 'valet') returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_pkg uuid := p_package; v_city smallint; q jsonb;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if v_pkg is null then select id into v_pkg from expertise.packages where is_default; end if;
  select city_id into v_city from expertise.dealers where id = p_dealer and is_active;
  if v_city is null then raise exception 'Bayi bulunamadı' using errcode = 'no_data_found'; end if;
  -- kendi getirmede araç bayinin ilinde sayılır: mesafe ücreti yok
  q := expertise._price(v_pkg, case when p_delivery = 'self' then v_city else p_car_city end, v_city);
  return jsonb_build_object('package_id', v_pkg, 'package_name', q ->> 'package_name', 'total', (q ->> 'total')::numeric);
end $$;

-- ---------- Talep oluşturma ----------
drop function api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text, text, text, text);

create or replace function api.create_expertise_request(
  p_package uuid, p_dealer uuid, p_car_city smallint, p_car_district int, p_address text,
  p_brand int, p_model int, p_year smallint, p_km int, p_plate text, p_owner_name text, p_owner_phone text,
  p_requester_name text default null, p_requester_phone text default null, p_note text default null,
  p_delivery text default 'valet', p_appointment timestamptz default null, p_ack boolean default false
) returns uuid
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare
  p core.profiles; v_pkg uuid := p_package; d expertise.dealers; q jsonb; v_total numeric; v_id uuid := gen_random_uuid();
  v_code text; v_journal uuid; v_plate text := upper(regexp_replace(coalesce(p_plate, ''), '\s', '', 'g'));
  v_phone text := regexp_replace(coalesce(p_owner_phone, ''), '[\s()-]', '', 'g');
  v_rname text; v_rphone text; v_email text := nullif(auth.jwt() ->> 'email', '');
  v_city smallint := p_car_city; v_district int := p_car_district; v_addr text := trim(p_address); v_appt timestamptz := null;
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
  if p_delivery not in ('valet', 'self') then
    raise exception 'Teslim yöntemi geçersiz' using errcode = 'invalid_parameter_value';
  end if;

  select * into d from expertise.dealers where id = p_dealer and is_active;
  if not found then
    raise exception 'Seçilen bayi uygun değil' using errcode = 'no_data_found';
  end if;

  if p_delivery = 'self' then
    if coalesce((core.get_setting('expertise.self_delivery_enabled') #>> '{}')::boolean, false) is not true then
      raise exception 'Aracı kendin getirme seçeneği şu an kapalı' using errcode = 'insufficient_privilege';
    end if;
    if d.kind <> 'franchise' then
      raise exception 'Anlaşmalı bayilerde vale ile alım zorunludur' using errcode = 'invalid_parameter_value';
    end if;
    -- araç bayinin ilinde ve adresinde sayılır
    v_city := d.city_id; v_district := d.district_id;
    v_addr := 'Araç sahibi bayiye kendisi getirecek: ' || coalesce(nullif(trim(d.address), ''), d.name);
    perform expertise._check_slot(d.id, p_appointment);
    v_appt := p_appointment;
    if p_ack is not true then
      raise exception 'Aracı randevu saatinde araç sahibinin kendisinin getireceğini onaylamalısın' using errcode = 'invalid_parameter_value';
    end if;
  else
    if coalesce((core.get_setting('expertise.valet_option_enabled') #>> '{}')::boolean, false) is not true then
      raise exception 'Vale ile alım seçeneği şu an kapalı' using errcode = 'insufficient_privilege';
    end if;
    if p_appointment is not null then
      raise exception 'Vale ile alımda randevu seçilmez' using errcode = 'invalid_parameter_value';
    end if;
    if p_ack is not true then
      raise exception 'Vale ile taşıma koşullarını kabul etmelisin' using errcode = 'invalid_parameter_value';
    end if;
    if p_car_district is not null and not exists (select 1 from core.districts where id = p_car_district and city_id = p_car_city) then
      raise exception 'İlçe seçilen ile ait değil' using errcode = 'invalid_parameter_value';
    end if;
    if coalesce(length(v_addr), 0) < 10 then
      raise exception 'Aracın bulunduğu adres eksik' using errcode = 'invalid_parameter_value';
    end if;
  end if;

  if not core.city_service_enabled(v_city, 'expertise') then
    raise exception 'Bu ilde ekspertiz hizmeti henüz yok' using errcode = 'insufficient_privilege';
  end if;
  if not core.city_service_enabled(d.city_id, 'expertise') then
    raise exception 'Seçilen bayi uygun değil' using errcode = 'no_data_found';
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

  v_rname := coalesce(nullif(trim(p_requester_name), ''), p.full_name);
  v_rphone := regexp_replace(coalesce(nullif(trim(p_requester_phone), ''), p.phone, ''), '[\s()-]', '', 'g');
  if coalesce(length(v_rname), 0) < 3 or v_rphone !~ '^\+?[0-9]{10,13}$' then
    raise exception 'Talep eden kişinin adı ve telefonu geçerli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if length(coalesce(p_note, '')) > 500 then
    raise exception 'Not en çok 500 karakter olabilir' using errcode = 'invalid_parameter_value';
  end if;

  if v_pkg is null then select id into v_pkg from expertise.packages where is_default; end if;
  q := expertise._price(v_pkg, v_city, d.city_id);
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
      brand_id, model_id, model_year, km, plate, owner_name, owner_phone, requester_name, requester_phone, requester_email, note,
      delivery_mode, appointment_at, ack_at)
  values (v_id, v_code, auth.uid(), v_pkg, q ->> 'package_name', d.id, d.kind, q ->> 'mode',
      (q ->> 'package_price')::numeric, nullif(q ->> 'km', '')::int, (q ->> 'distance_fee')::numeric, v_total, v_journal,
      v_city, v_district, v_addr, p_brand, p_model, p_year, p_km, v_plate, trim(p_owner_name), v_phone,
      v_rname, v_rphone, v_email, nullif(trim(p_note), ''), p_delivery, v_appt, now());
  perform expertise._event(v_id, 'pending_approval',
    case when p_delivery = 'self' then 'Talep oluşturuldu ve ödendi (araç sahibi randevu ile getirecek)' else 'Talep oluşturuldu ve ödendi' end);
  return v_id;
end $$;

-- ---------- Randevu değiştirme (talep eden; iş başlamadan önce) ----------
create or replace function api.reschedule_expertise_appointment(p_id uuid, p_at timestamptz) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; d expertise.dealers;
begin
  select * into r from expertise.requests where id = p_id and requester_id = auth.uid() for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.delivery_mode <> 'self' then
    raise exception 'Bu talepte randevu yok' using errcode = 'invalid_parameter_value';
  end if;
  if r.status not in ('pending_approval', 'approved') then
    raise exception 'Araç teslim alındıktan sonra randevu değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  perform expertise._check_slot(r.dealer_id, p_at, r.id);
  update expertise.requests set appointment_at = p_at where id = r.id;
  perform expertise._event(r.id, r.status, 'Randevu değiştirildi: ' || to_char(p_at at time zone 'Europe/Istanbul', 'DD.MM.YYYY HH24:MI'));
  select * into d from expertise.dealers where id = r.dealer_id;
  if d.user_id is not null then
    perform core.notify(d.user_id, 'expertise_appointment', 'Ekspertiz randevusu değişti', r.code || ' talebinin randevusu değişti.',
      '/', 'exappt:' || r.id::text || ':' || extract(epoch from p_at)::bigint::text);
  end if;
end $$;

-- ---------- Bayi paneli: kendi getirme işleri ----------
create or replace function api.dealer_my_jobs() returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name, 'plate', r.plate,
    'car', jsonb_build_object('brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km),
    'created_at', r.created_at, 'delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at,
    'report_count', (select count(*) from expertise.reports x where x.request_id = r.id))
    || case when r.delivery_mode = 'self' then jsonb_build_object('owner_name', r.owner_name, 'owner_phone', r.owner_phone) else '{}'::jsonb end
    order by coalesce(r.appointment_at, r.created_at) desc), '[]'::jsonb)
    from expertise.requests r
   where r.dealer_id = expertise._dealer_of(auth.uid()) and r.dealer_kind = 'franchise'
     and (r.status in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done', 'completed')
          or (r.delivery_mode = 'self' and r.status = 'approved'))
$$;

create or replace function expertise._dealer_self_job(p_id uuid) returns expertise.requests
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  select * into r from expertise.requests where id = p_id for update;
  if not found or r.delivery_mode <> 'self' or r.dealer_id is distinct from expertise._dealer_of(auth.uid()) then
    raise exception 'İş bulunamadı' using errcode = 'no_data_found';
  end if;
  return r;
end $$;
revoke all on function expertise._dealer_self_job(uuid) from public, anon, authenticated;

create or replace function api.dealer_receive_car(p_id uuid, p_note text default null) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  r := expertise._dealer_self_job(p_id);
  if r.status <> 'approved' then
    raise exception 'Araç yalnızca onaylanmış talepte teslim alınabilir' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = 'picked_up' where id = r.id;
  perform expertise._event(r.id, 'picked_up', coalesce(nullif(trim(p_note), ''), 'Araç bayide teslim alındı'));
end $$;

create or replace function api.dealer_start_inspection(p_id uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  r := expertise._dealer_self_job(p_id);
  if r.status <> 'picked_up' then
    raise exception 'Önce araç teslim alınmalı' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = 'inspecting' where id = r.id;
  perform expertise._event(r.id, 'inspecting', 'Ekspertiz başladı');
end $$;

create or replace function api.dealer_hand_over_car(p_id uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  r := expertise._dealer_self_job(p_id);
  if r.status <> 'report_uploaded' then
    raise exception 'Rapor yüklenmeden araç teslim edilemez' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.requests set status = 'valet_done' where id = r.id;
  perform expertise._event(r.id, 'valet_done', 'Araç sahibine teslim edildi');
end $$;

-- ---------- Okuma işlevleri: teslim yöntemi ve randevu eklenir ----------
create or replace function api.my_expertise_requests() returns jsonb
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
           'total_price', r.total_price, 'dealer', d.name, 'created_at', r.created_at,
           'delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at) order by r.created_at desc), '[]'::jsonb)
    from expertise.requests r join expertise.dealers d on d.id = r.dealer_id
   where r.requester_id = auth.uid()
$$;

-- eski ayrıntı işlevleri iç işleve dönüşür, yenileri üstüne teslim bilgisini ekler
alter function api.get_my_expertise_request(uuid) set schema expertise;
alter function expertise.get_my_expertise_request(uuid) rename to _get_my_request_base;
revoke all on function expertise._get_my_request_base(uuid) from public, anon, authenticated;
create or replace function api.get_my_expertise_request(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare j jsonb; r expertise.requests;
begin
  j := expertise._get_my_request_base(p_id);
  if j is null then return null; end if;
  select * into r from expertise.requests where id = p_id;
  return j || jsonb_build_object('delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at, 'ack_at', r.ack_at,
                                 'dealer_id', r.dealer_id);
end $$;

alter function api.admin_get_expertise_request(uuid) set schema expertise;
alter function expertise.admin_get_expertise_request(uuid) rename to _admin_get_request_base;
revoke all on function expertise._admin_get_request_base(uuid) from public, anon, authenticated;
create or replace function api.admin_get_expertise_request(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare j jsonb; r expertise.requests;
begin
  j := expertise._admin_get_request_base(p_id);
  if j is null then return null; end if;
  select * into r from expertise.requests where id = p_id;
  return j || jsonb_build_object('delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at, 'ack_at', r.ack_at);
end $$;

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
      'dealer_kind', d.kind, 'valet_id', r.valet_id, 'valet_name', v.full_name, 'created_at', r.created_at,
      'delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at) as x
      from expertise.requests r
      join expertise.dealers d on d.id = r.dealer_id
      left join expertise.valets v on v.user_id = r.valet_id
     where (p_status is null or r.status::text = p_status) and (p_city is null or r.car_city_id = p_city)
     order by r.created_at desc
     limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) t), '[]'::jsonb);
end $$;

-- ---------- Bildirim metinleri (talep eden alıcı, araç sahibi ayrı kişi olabilir) ----------
create or replace function expertise.notify_status_change() returns trigger
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_title text;
begin
  if new.status is not distinct from old.status then return new; end if;
  v_title := case new.status
    when 'approved' then 'Ekspertiz talebin onaylandı'
    when 'assigned' then 'Ekspertiz talebine vale atandı'
    when 'picked_up' then 'Araç teslim alındı'
    when 'report_uploaded' then 'Ekspertiz raporun hazır'
    when 'valet_done' then 'Araç sahibine teslim edildi'
    when 'completed' then 'Ekspertiz talebin tamamlandı'
    when 'cancelled' then 'Ekspertiz talebin iptal edildi'
  end;
  if v_title is not null then
    perform core.notify(new.requester_id, 'expertise_status', v_title, new.code || ' numaralı talep.',
      '/hesabim/ekspertiz?id=' || new.id::text, 'exst:' || new.id::text || ':' || new.status::text);
  end if;
  return new;
end $$;

-- ---------- Erişim ----------
revoke all on function api.list_dealer_slots(uuid, date), api.quote_expertise(uuid, uuid, smallint, text),
  api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text, text, text, text, text, timestamptz, boolean),
  api.reschedule_expertise_appointment(uuid, timestamptz), api.dealer_my_jobs(), api.dealer_receive_car(uuid, text),
  api.dealer_start_inspection(uuid), api.dealer_hand_over_car(uuid), api.my_expertise_requests(), api.get_my_expertise_request(uuid),
  api.admin_get_expertise_request(uuid), api.admin_list_expertise_requests(text, smallint, int, int)
  from public, anon;
grant execute on function api.list_dealer_slots(uuid, date) to anon, authenticated;
grant execute on function api.quote_expertise(uuid, uuid, smallint, text),
  api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text, text, text, text, text, timestamptz, boolean),
  api.reschedule_expertise_appointment(uuid, timestamptz), api.dealer_my_jobs(), api.dealer_receive_car(uuid, text),
  api.dealer_start_inspection(uuid), api.dealer_hand_over_car(uuid), api.my_expertise_requests(), api.get_my_expertise_request(uuid),
  api.admin_get_expertise_request(uuid), api.admin_list_expertise_requests(text, smallint, int, int)
  to authenticated;
