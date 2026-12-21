-- =====================================================================
-- 0020 EKSPERTİZ TALEBİ: iletişim bilgileri, talep üzerinden mesajlaşma, PDF rapor kovası, durum bildirimleri
--  * Talep formu: talep eden kişi (ad, telefon, e-posta) + araç sahibi (ad, telefon) + not kaydedilir.
--  * Talep üzerinden mesajlaşma: talep eden, atanan vale, bayi görevlisi ve yetkili yönetici.
--  * Rapor yalnızca PDF; özel Storage kovası 'expertise-reports'; talep eden kendi talebinin raporunu indirir.
--  * Talep eden, durum değiştikçe (vale atandı, araç alındı, rapor yüklendi...) zil bildirimi alır.
--  * Plaka üyeye de yazı olarak gösterilmez (maskeli).
-- =====================================================================

alter table expertise.requests add column requester_email text;
alter table expertise.requests add column note text check (note is null or length(note) <= 500);

-- ---------- Mesajlar ----------
create table expertise.request_messages (
  id          bigint generated always as identity primary key,
  request_id  uuid not null references expertise.requests(id),
  sender_id   uuid not null references core.profiles(id),
  sender_role text not null check (sender_role in ('requester', 'valet', 'dealer', 'admin')),
  body        text not null check (length(trim(body)) between 1 and 1000),
  created_at  timestamptz not null default now()
);
create index request_messages_idx on expertise.request_messages (request_id, id);
create trigger request_messages_append_only before update or delete on expertise.request_messages
  for each row execute function core.prevent_mutation();
alter table expertise.request_messages enable row level security;
revoke all on expertise.request_messages from public, anon, authenticated;

-- Kişinin bu talepteki rolü (yoksa null)
create or replace function expertise._msg_role(p_req uuid, p_user uuid) returns text
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if p_user is null then return null; end if;
  select * into r from expertise.requests where id = p_req;
  if not found then return null; end if;
  if r.requester_id = p_user then return 'requester'; end if;
  if r.valet_id = p_user and expertise._is_valet(p_user) then return 'valet'; end if;
  if expertise._dealer_of(p_user) = r.dealer_id then return 'dealer'; end if;
  if core.has_permission('expertise', 'view') then return 'admin'; end if;
  return null;
end $$;
revoke all on function expertise._msg_role(uuid, uuid) from public, anon, authenticated;

create or replace function api.send_expertise_message(p_request uuid, p_body text) returns bigint
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_role text; v_id bigint; v_body text := trim(coalesce(p_body, ''));
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  v_role := expertise._msg_role(p_request, auth.uid());
  if v_role is null then raise exception 'Bu talepte mesaj yazma yetkin yok' using errcode = 'insufficient_privilege'; end if;
  if v_role = 'admin' and not core.has_permission('expertise', 'approve') then
    raise exception 'Mesaj yazma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if r.status in ('completed', 'cancelled') then
    raise exception 'Kapanmış talepte mesaj yazılamaz' using errcode = 'invalid_parameter_value';
  end if;
  if length(v_body) not between 1 and 1000 then
    raise exception 'Mesaj 1 ile 1000 karakter arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  -- kısa sürede çok mesajı engelle (kullanıcı başına dakikada en çok 20)
  if (select count(*) from expertise.request_messages where sender_id = auth.uid() and created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Çok hızlı mesaj gönderiyorsun, biraz bekle' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.request_messages (request_id, sender_id, sender_role, body)
  values (r.id, auth.uid(), v_role, v_body) returning id into v_id;
  -- talep edene bildirim (kendi yazdıysa gitmez); aynı talepte okunmamış mesaj bildirimi tek kalır
  if v_role <> 'requester' then
    perform core.notify(r.requester_id, 'expertise_message', 'Ekspertiz talebinde yeni mesaj',
      r.code || ' talebine mesaj geldi.', '/hesabim/ekspertiz?id=' || r.id::text,
      'exmsg:' || r.id::text || ':' || v_id::text);
  elsif r.valet_id is not null then
    perform core.notify(r.valet_id, 'expertise_message', 'Ekspertiz talebinde yeni mesaj',
      r.code || ' talebine mesaj geldi.', '/', 'exmsg:' || r.id::text || ':' || v_id::text);
  end if;
  return v_id;
end $$;

create or replace function api.list_expertise_messages(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if auth.uid() is null or expertise._msg_role(p_request, auth.uid()) is null then
    return '[]'::jsonb;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'role', m.sender_role, 'mine', m.sender_id = auth.uid(),
           'name', case m.sender_role when 'requester' then 'Sen' when 'admin' then 'arabamabak.com' else coalesce(p.full_name, 'Görevli') end,
           'body', m.body, 'at', m.created_at) order by m.id)
      from expertise.request_messages m join core.profiles p on p.id = m.sender_id
     where m.request_id = p_request), '[]'::jsonb);
end $$;

-- ---------- Talep oluşturma (ek iletişim alanları) ----------
drop function api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text);

create or replace function api.create_expertise_request(
  p_package uuid, p_dealer uuid, p_car_city smallint, p_car_district int, p_address text,
  p_brand int, p_model int, p_year smallint, p_km int, p_plate text, p_owner_name text, p_owner_phone text,
  p_requester_name text default null, p_requester_phone text default null, p_note text default null
) returns uuid
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare
  p core.profiles; v_pkg uuid := p_package; d expertise.dealers; q jsonb; v_total numeric; v_id uuid := gen_random_uuid();
  v_code text; v_journal uuid; v_plate text := upper(regexp_replace(coalesce(p_plate, ''), '\s', '', 'g'));
  v_phone text := regexp_replace(coalesce(p_owner_phone, ''), '[\s()-]', '', 'g');
  v_rname text; v_rphone text; v_email text := nullif(auth.jwt() ->> 'email', '');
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

  v_rname := coalesce(nullif(trim(p_requester_name), ''), p.full_name);
  v_rphone := regexp_replace(coalesce(nullif(trim(p_requester_phone), ''), p.phone, ''), '[\s()-]', '', 'g');
  if coalesce(length(v_rname), 0) < 3 or v_rphone !~ '^\+?[0-9]{10,13}$' then
    raise exception 'Talep eden kişinin adı ve telefonu geçerli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if length(coalesce(p_note, '')) > 500 then
    raise exception 'Not en çok 500 karakter olabilir' using errcode = 'invalid_parameter_value';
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
      brand_id, model_id, model_year, km, plate, owner_name, owner_phone, requester_name, requester_phone, requester_email, note)
  values (v_id, v_code, auth.uid(), v_pkg, q ->> 'package_name', d.id, d.kind, q ->> 'mode',
      (q ->> 'package_price')::numeric, nullif(q ->> 'km', '')::int, (q ->> 'distance_fee')::numeric, v_total, v_journal,
      p_car_city, p_car_district, trim(p_address), p_brand, p_model, p_year, p_km, v_plate, trim(p_owner_name), v_phone,
      v_rname, v_rphone, v_email, nullif(trim(p_note), ''));
  perform expertise._event(v_id, 'pending_approval', 'Talep oluşturuldu ve ödendi');
  return v_id;
end $$;


-- ---------- Talep ayrıntısı (talep eden): iletişim, araç sahibi, bayi/vale, rapor dosyaları ----------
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
    'refunded_amount', r.refunded_amount, 'created_at', r.created_at, 'cancel_reason', r.cancel_reason, 'note', r.note,
    'dealer', jsonb_build_object('name', d.name, 'kind', d.kind, 'city_id', d.city_id,
                                 'address', case when d.kind = 'franchise' then d.address end,
                                 'phone', case when d.kind = 'franchise' then d.phone end),
    'car', jsonb_build_object('city_id', r.car_city_id, 'district_id', r.car_district_id, 'address', r.car_address,
                              'brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km,
                              'plate_masked', left(r.plate, 2) || ' *** ' || right(r.plate, 2)),
    'owner', jsonb_build_object('name', r.owner_name, 'phone', r.owner_phone),
    'contact', jsonb_build_object('name', r.requester_name, 'phone', r.requester_phone, 'email', r.requester_email),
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

-- ---------- Admin: tek talebin tüm ayrıntısı (iletişim bilgileri dahil) ----------
create or replace function api.admin_get_expertise_request(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; d expertise.dealers; v expertise.valets;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id;
  if not found then return null; end if;
  select * into d from expertise.dealers where id = r.dealer_id;
  select * into v from expertise.valets where user_id = r.valet_id;
  return jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name, 'total_price', r.total_price,
    'created_at', r.created_at, 'note', r.note,
    'dealer', jsonb_build_object('id', d.id, 'name', d.name, 'kind', d.kind, 'city_id', d.city_id),
    'car', jsonb_build_object('city_id', r.car_city_id, 'district_id', r.car_district_id, 'address', r.car_address,
                              'brand_id', r.brand_id, 'model_id', r.model_id, 'year', r.model_year, 'km', r.km, 'plate', r.plate),
    'owner', jsonb_build_object('name', r.owner_name, 'phone', r.owner_phone),
    'contact', jsonb_build_object('name', r.requester_name, 'phone', r.requester_phone, 'email', r.requester_email),
    'valet', case when r.valet_id is not null then jsonb_build_object('user_id', r.valet_id, 'name', v.full_name, 'phone', v.phone) end,
    'events', coalesce((select jsonb_agg(jsonb_build_object('status', e.status, 'at', e.at, 'note', e.note) order by e.id)
                          from expertise.request_events e where e.request_id = r.id), '[]'::jsonb),
    'reports', coalesce((select jsonb_agg(x.file_path order by x.created_at) from expertise.reports x where x.request_id = r.id), '[]'::jsonb));
end $$;

-- ---------- Rapor yükleme: yalnızca PDF ve <talep id>/ klasörü ----------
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
  if coalesce(p_path, '') !~* ('^' || r.id::text || '/[^/]+\.pdf$') or p_path like '%..%' then
    raise exception 'Rapor PDF olmalı ve <talep id>/dosya.pdf yoluna yüklenmeli' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.reports (request_id, file_path, uploaded_by) values (r.id, p_path, auth.uid()) returning id into v_id;
  if r.status <> 'report_uploaded' then
    update expertise.requests set status = 'report_uploaded' where id = r.id;
    perform expertise._event(r.id, 'report_uploaded', 'Rapor yüklendi');
  end if;
  return v_id;
end $$;

-- ---------- Rapor kovası (özel, yalnızca PDF, en çok 15 MB) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('expertise-reports', 'expertise-reports', false, 15728640, array['application/pdf'])
on conflict (id) do nothing;

-- Klasör adı = talep id. Yükleme: işin vale/bayisi. Okuma: talep eden (rapor yüklendikten sonra), vale/bayi, yetkili yönetici.
create or replace function expertise._can_upload_report(p_folder text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select * into r from expertise.requests where id = v_id;
  if not found then return false; end if;
  if r.status not in ('picked_up', 'inspecting', 'report_uploaded') then return false; end if;
  if r.dealer_kind = 'franchise' then return coalesce(expertise._dealer_of(auth.uid()) = r.dealer_id, false); end if;
  return coalesce(r.valet_id = auth.uid(), false) and expertise._is_valet(auth.uid());
end $$;

create or replace function expertise._can_read_report(p_folder text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select * into r from expertise.requests where id = v_id;
  if not found then return false; end if;
  if r.requester_id = auth.uid() then return r.status in ('report_uploaded', 'valet_done', 'completed'); end if;
  if r.valet_id = auth.uid() and expertise._is_valet(auth.uid()) then return true; end if;
  if expertise._dealer_of(auth.uid()) = r.dealer_id then return true; end if;
  return core.has_permission('expertise', 'view');
end $$;
revoke all on function expertise._can_upload_report(text), expertise._can_read_report(text) from public, anon;
grant execute on function expertise._can_upload_report(text), expertise._can_read_report(text) to authenticated;
grant usage on schema expertise to authenticated;

create policy expertise_reports_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'expertise-reports' and expertise._can_upload_report((storage.foldername(name))[1]));
create policy expertise_reports_select on storage.objects for select to authenticated
  using (bucket_id = 'expertise-reports' and expertise._can_read_report((storage.foldername(name))[1]));

-- ---------- Talep edene durum bildirimi (zil) ----------
create or replace function expertise.notify_status_change() returns trigger
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_title text;
begin
  if new.status is not distinct from old.status then return new; end if;
  v_title := case new.status
    when 'approved' then 'Ekspertiz talebin onaylandı'
    when 'assigned' then 'Ekspertiz talebine vale atandı'
    when 'picked_up' then 'Araçın teslim alındı'
    when 'report_uploaded' then 'Ekspertiz raporun hazır'
    when 'valet_done' then 'Araçın sana teslim edildi'
    when 'completed' then 'Ekspertiz talebin tamamlandı'
    when 'cancelled' then 'Ekspertiz talebin iptal edildi'
  end;
  if v_title is not null then
    perform core.notify(new.requester_id, 'expertise_status', v_title, new.code || ' numaralı talep.',
      '/hesabim/ekspertiz?id=' || new.id::text, 'exst:' || new.id::text || ':' || new.status::text);
  end if;
  return new;
end $$;
create trigger requests_notify_status after update of status on expertise.requests
  for each row execute function expertise.notify_status_change();

-- ---------- Erişim ----------
revoke all on function api.send_expertise_message(uuid, text), api.list_expertise_messages(uuid),
  api.admin_get_expertise_request(uuid), api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text, text, text, text)
  from public, anon;
grant execute on function api.send_expertise_message(uuid, text), api.list_expertise_messages(uuid),
  api.admin_get_expertise_request(uuid), api.create_expertise_request(uuid, uuid, smallint, int, text, int, int, smallint, int, text, text, text, text, text, text)
  to authenticated;
