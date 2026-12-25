-- 0035 Vale/bayi paneli: profil ve fotoğraf, iş geçmişi, mesajlaşma (şehir yöneticisi), bayi randevu saatleri
-- 1) Profil: vale ve bayi kendi iletişim bilgisini ve profil resmini günceller (ad / ticari ad / şehir yalnızca yönetimde)
-- 2) Geçmiş: açık/kapalı listeleme, tarih ve durum süzgeci, aylık özet
-- 3) Mesajlaşma: iş bazlı sohbet zaten var (request_messages); yeni: işten bağımsız genel sohbet (vale/bayi <-> yönetim) ve
--    il bazlı "şehir yöneticisi" ataması (yönetici, valeler/bayiler ekranında seçilir)
-- 4) Bayi randevu saatleri: haftalık çalışma saatleri + saat başı araç kapasitesi (bayi panelinden); genel ayarlar dış sınırdır
-- Hepsi security definer işlevlerle; istemci tabloya doğrudan yazmaz.

-- ---------- Sütunlar ----------
alter table expertise.valets  add column photo_path text, add column email text, add column address text;
alter table expertise.dealers add column photo_path text, add column email text,
  add column slot_capacity int check (slot_capacity between 1 and 20);

-- ---------- Yardımcılar ----------
create or replace function expertise._is_partner(p_user uuid) returns boolean
language sql stable security definer set search_path = expertise, pg_temp as $$
  select expertise._is_valet(p_user) or expertise._dealer_of(p_user) is not null
$$;
create or replace function expertise._partner_city(p_user uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select coalesce((select city_id from expertise.valets where user_id = p_user and status = 'active'),
                  (select city_id from expertise.dealers where user_id = p_user and is_active))
$$;
create or replace function expertise._can_chat_staff(p_edit boolean) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select case when p_edit then core.has_permission('expertise', 'edit') or core.has_permission('dealer', 'edit')
              else core.has_permission('expertise', 'view') or core.has_permission('dealer', 'view') end
$$;
-- Cep (05XX) ya da sabit hat (0212, 0216, 03XX, 04XX) telefonu; +90 biçimine çevirir, geçersizse null
create or replace function expertise._norm_phone(p text) returns text
language sql immutable set search_path = core, pg_temp as $$
  select coalesce(core.normalize_phone(p),
    (select case when s ~ '^0?[2-4][0-9]{9}$' then '+90' || right(s, 10) end
       from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as s) d))
$$;
revoke all on function expertise._is_partner(uuid), expertise._partner_city(uuid), expertise._can_chat_staff(boolean), expertise._norm_phone(text)
  from public, anon, authenticated;

-- ---------- Profil resmi kovası (özel; 2 MB, yalnızca JPEG; tek dosya <uid>/avatar.jpg, üzerine yazılır) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('partner-photos', 'partner-photos', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

create or replace function expertise._can_write_partner_photo(p_name text) returns boolean
language sql stable security definer set search_path = expertise, pg_temp as $$
  select auth.uid() is not null and p_name = auth.uid()::text || '/avatar.jpg' and expertise._is_partner(auth.uid())
$$;
-- Okuma: kendisi, yetkili yönetici, ya da işi kendisine atanmış talebin talep edeni
create or replace function expertise._can_read_partner_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_folder uuid;
begin
  if auth.uid() is null or p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/avatar\.jpg$' then return false; end if;
  v_folder := split_part(p_name, '/', 1)::uuid;
  return auth.uid() = v_folder
      or core.has_permission('expertise', 'view') or core.has_permission('dealer', 'view')
      or exists (select 1 from expertise.requests r
                  where r.requester_id = auth.uid() and r.status::text <> 'cancelled'
                    and (r.valet_id = v_folder or r.dealer_id = (select d.id from expertise.dealers d where d.user_id = v_folder)));
end $$;
revoke all on function expertise._can_write_partner_photo(text), expertise._can_read_partner_photo(text) from public, anon;
grant execute on function expertise._can_write_partner_photo(text), expertise._can_read_partner_photo(text) to authenticated;

create policy partner_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'partner-photos' and expertise._can_write_partner_photo(name));
create policy partner_photos_update on storage.objects for update to authenticated
  using (bucket_id = 'partner-photos' and expertise._can_write_partner_photo(name))
  with check (bucket_id = 'partner-photos' and expertise._can_write_partner_photo(name));
create policy partner_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'partner-photos' and expertise._can_read_partner_photo(name));

-- ---------- 1) Profil ----------
create or replace function api.partner_get_profile() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v expertise.valets; d expertise.dealers; l expertise.partner_logins;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into l from expertise.partner_logins where user_id = auth.uid();
  select * into v from expertise.valets where user_id = auth.uid() and status = 'active';
  if found then
    return jsonb_build_object('role', 'valet', 'username', l.username, 'name', v.full_name, 'phone', v.phone, 'email', v.email,
      'address', v.address, 'city_id', v.city_id, 'city', (select c.name from core.cities c where c.id = v.city_id),
      'district_id', v.district_id, 'district', (select x.name from core.districts x where x.id = v.district_id),
      'license_class', v.license_class, 'photo_path', v.photo_path);
  end if;
  select * into d from expertise.dealers where user_id = auth.uid() and is_active;
  if found then
    return jsonb_build_object('role', 'dealer', 'username', l.username, 'name', d.name, 'contact_name', d.contact_name, 'phone', d.phone,
      'email', d.email, 'address', d.address, 'city_id', d.city_id, 'city', (select c.name from core.cities c where c.id = d.city_id),
      'district_id', d.district_id, 'district', (select x.name from core.districts x where x.id = d.district_id),
      'dealer_kind', d.kind, 'photo_path', d.photo_path);
  end if;
  raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
end $$;

create or replace function api.partner_update_profile(p_phone text, p_email text, p_district int, p_address text, p_contact_name text default null)
returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_phone text := expertise._norm_phone(p_phone); v_email text := nullif(trim(coalesce(p_email, '')), '');
        v_addr text := nullif(trim(coalesce(p_address, '')), ''); v_city smallint; v_name text := nullif(trim(coalesce(p_contact_name, '')), '');
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if v_phone is null then raise exception 'Telefon numarası geçersiz (05XX XXX XX XX ya da alan koduyla sabit hat)' using errcode = 'invalid_parameter_value'; end if;
  if v_email is not null and (length(v_email) > 120 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
    raise exception 'E-posta adresi geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_addr is not null and length(v_addr) > 250 then raise exception 'Adres en çok 250 karakter olabilir' using errcode = 'invalid_parameter_value'; end if;
  v_city := expertise._partner_city(auth.uid());
  if v_city is null then raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege'; end if;
  if p_district is not null and not exists (select 1 from core.districts where id = p_district and city_id = v_city) then
    raise exception 'İlçe, kayıtlı ilinle uyuşmuyor' using errcode = 'invalid_parameter_value';
  end if;
  if expertise._is_valet(auth.uid()) then
    update expertise.valets set phone = v_phone, email = v_email, address = v_addr, district_id = p_district where user_id = auth.uid();
  else
    if v_name is null or length(v_name) < 2 or length(v_name) > 80 then
      raise exception 'Yetkili kişi adı 2-80 karakter olmalı' using errcode = 'invalid_parameter_value';
    end if;
    update expertise.dealers set phone = v_phone, email = v_email, address = v_addr, district_id = p_district, contact_name = v_name
     where user_id = auth.uid();
  end if;
  perform core.write_audit('partner.profile_update', 'partner', auth.uid()::text);
end $$;

create or replace function api.partner_set_photo(p_path text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then
    raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  if p_path is distinct from auth.uid()::text || '/avatar.jpg' then
    raise exception 'Fotoğraf yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.valets set photo_path = p_path where user_id = auth.uid();
  update expertise.dealers set photo_path = p_path where user_id = auth.uid();
end $$;

-- Talep eden: işine atanan vale ve bayinin profil resmi yolları (imzalı bağlantıyı site üretir)
create or replace function api.my_request_partner_photos(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  select * into r from expertise.requests where id = p_request and requester_id = auth.uid();
  if not found then return '{}'::jsonb; end if;
  return jsonb_build_object(
    'valet_photo', (select v.photo_path from expertise.valets v where v.user_id = r.valet_id),
    'dealer_photo', (select d.photo_path from expertise.dealers d where d.id = r.dealer_id and d.kind = 'franchise'));
end $$;

-- ---------- 2) İş geçmişi ----------
create or replace function api.partner_job_history(
  p_scope text default 'all', p_from date default null, p_to date default null, p_status text default null,
  p_search text default null, p_limit int default 30, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_valet boolean := expertise._is_valet(auth.uid()); v_dealer uuid := expertise._dealer_of(auth.uid());
        v_search text := nullif(trim(coalesce(p_search, '')), ''); v_limit int := least(greatest(coalesce(p_limit, 30), 1), 100);
        v_off int := greatest(coalesce(p_offset, 0), 0); v_res jsonb;
begin
  if auth.uid() is null or (not v_valet and v_dealer is null) then
    raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  if p_scope not in ('all', 'open', 'closed') then raise exception 'Kapsam geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_status is not null and p_status not in ('approved', 'assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded',
                                              'valet_done', 'completed', 'cancelled') then
    raise exception 'Durum geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_search is not null then v_search := '%' || replace(replace(v_search, '%', ''), '_', '') || '%'; end if;
  with b as (
    select r.id, r.code, r.status::text st, r.delivery_mode, r.created_at, r.updated_at, r.appointment_at, r.model_year, r.km, r.package_name,
           (select br.name || ' ' || m.name from core.models m join core.brands br on br.id = m.brand_id where m.id = r.model_id) car,
           (select c.name from core.cities c where c.id = r.car_city_id) car_city
      from expertise.requests r
     where r.status::text <> 'pending_approval'
       and ((v_valet and r.valet_id = auth.uid())
         or (v_dealer is not null and r.dealer_id = v_dealer and r.dealer_kind = 'franchise'
             and (r.delivery_mode = 'self' or r.status::text in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done', 'completed'))))
  ), f as (
    select * from b
     where (p_from is null or (created_at at time zone 'Europe/Istanbul')::date >= p_from)
       and (p_to is null or (created_at at time zone 'Europe/Istanbul')::date <= p_to)
       and (v_search is null or code ilike v_search or car ilike v_search)
  ), s as (
    select * from f
     where (p_scope = 'all' or (p_scope = 'open' and st not in ('completed', 'cancelled')) or (p_scope = 'closed' and st in ('completed', 'cancelled')))
       and (p_status is null or st = p_status)
  ), mo as (
    select to_char(created_at at time zone 'Europe/Istanbul', 'YYYY-MM') mon, count(*) t, count(*) filter (where st = 'completed') c
      from f group by 1 order by 1 desc limit 24
  )
  select jsonb_build_object(
    'total', (select count(*) from s),
    'summary', jsonb_build_object('all', (select count(*) from f), 'open', (select count(*) from f where st not in ('completed', 'cancelled')),
                                  'completed', (select count(*) from f where st = 'completed'), 'cancelled', (select count(*) from f where st = 'cancelled')),
    'months', coalesce((select jsonb_agg(jsonb_build_object('month', mon, 'total', t, 'completed', c) order by mon desc) from mo), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'status', i.st, 'car_name', i.car, 'year', i.model_year,
                'km', i.km, 'city', i.car_city, 'package_name', i.package_name, 'delivery_mode', i.delivery_mode,
                'appointment_at', i.appointment_at, 'created_at', i.created_at, 'updated_at', i.updated_at) order by i.created_at desc)
              from (select * from s order by created_at desc limit v_limit offset v_off) i), '[]'::jsonb))
    into v_res;
  return v_res;
end $$;

-- ---------- 3) Şehir yöneticisi + genel sohbet ----------
create table expertise.city_managers (
  city_id       smallint not null references core.cities(id),
  staff_id      uuid not null references core.admin_staff(profile_id),
  contact_phone text,
  created_by    uuid,
  created_at    timestamptz not null default now(),
  primary key (city_id, staff_id)
);
create index city_managers_staff_idx on expertise.city_managers (staff_id);
alter table expertise.city_managers enable row level security;

create table expertise.partner_messages (
  id          bigint generated always as identity primary key,
  partner_id  uuid not null references core.profiles(id),
  sender_id   uuid not null references core.profiles(id),
  sender_role text not null check (sender_role in ('partner', 'staff')),
  body        text not null check (length(body) between 1 and 1000),
  created_at  timestamptz not null default now()
);
create index partner_messages_idx on expertise.partner_messages (partner_id, id);
create trigger partner_messages_append_only before update or delete on expertise.partner_messages
  for each row execute function core.prevent_mutation();
alter table expertise.partner_messages enable row level security;

create table expertise.partner_message_reads (
  partner_id   uuid not null references core.profiles(id),
  reader_id    uuid not null references core.profiles(id),
  last_read_id bigint not null default 0,
  primary key (partner_id, reader_id)
);
alter table expertise.partner_message_reads enable row level security;

-- Vale/bayi: kendi ilinin şehir yöneticileri (ad, unvan, telefon)
create or replace function api.partner_managers() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_city smallint := expertise._partner_city(auth.uid());
begin
  if auth.uid() is null or v_city is null then raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(p.full_name, s.username), 'title', s.title,
                      'phone', coalesce(m.contact_phone, p.phone)) order by p.full_name)
                     from expertise.city_managers m
                     join core.admin_staff s on s.profile_id = m.staff_id and s.status = 'active'
                     join core.profiles p on p.id = m.staff_id
                    where m.city_id = v_city), '[]'::jsonb);
end $$;

create or replace function api.partner_send_message(p_body text) returns bigint
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_body text := trim(coalesce(p_body, '')); v_id bigint;
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then
    raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  if length(v_body) not between 1 and 1000 then raise exception 'Mesaj 1 ile 1000 karakter arasında olmalı' using errcode = 'invalid_parameter_value'; end if;
  if (select count(*) from expertise.partner_messages where sender_id = auth.uid() and created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Çok hızlı mesaj gönderiyorsun, biraz bekle' using errcode = 'invalid_parameter_value';
  end if;
  insert into expertise.partner_messages (partner_id, sender_id, sender_role, body) values (auth.uid(), auth.uid(), 'partner', v_body)
    returning id into v_id;
  return v_id;
end $$;

create or replace function api.partner_list_messages(p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then
    raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'mine', x.sender_role = 'partner', 'role', x.sender_role,
              'name', case when x.sender_role = 'partner' then 'Sen' else coalesce(p.full_name, 'Yönetim') end, 'body', x.body, 'at', x.created_at) order by x.id)
            from (select * from expertise.partner_messages where partner_id = auth.uid() and id > coalesce(p_after, 0) order by id limit 200) x
            join core.profiles p on p.id = x.sender_id), '[]'::jsonb);
end $$;

create or replace function api.partner_mark_messages_read() returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_max bigint;
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then return; end if;
  select max(id) into v_max from expertise.partner_messages where partner_id = auth.uid();
  if v_max is null then return; end if;
  insert into expertise.partner_message_reads (partner_id, reader_id, last_read_id) values (auth.uid(), auth.uid(), v_max)
  on conflict (partner_id, reader_id) do update set last_read_id = greatest(expertise.partner_message_reads.last_read_id, excluded.last_read_id);
end $$;

-- Vale/bayi: işlere ait sohbetlerin listesi (son mesaj + okunmamış)
create or replace function api.partner_job_threads() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_role text; lm expertise.request_messages; v_unread int; v_out jsonb := '[]'::jsonb; v_dealer uuid := expertise._dealer_of(auth.uid());
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then
    raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
  end if;
  for r in select * from expertise.requests q
            where q.valet_id = auth.uid() or (v_dealer is not null and q.dealer_id = v_dealer and q.dealer_kind = 'franchise')
            order by q.updated_at desc limit 60 loop
    v_role := expertise._msg_role(r.id, auth.uid());
    continue when v_role is null;
    select * into lm from expertise.request_messages m where m.request_id = r.id and expertise._msg_visible(v_role, m.channel) order by m.id desc limit 1;
    continue when not found;
    select count(*) into v_unread from expertise.request_messages m
     where m.request_id = r.id and m.sender_id <> auth.uid() and expertise._msg_visible(v_role, m.channel)
       and m.id > coalesce((select x.last_read_id from expertise.message_reads x where x.request_id = r.id and x.user_id = auth.uid()), 0);
    v_out := v_out || jsonb_build_object('request_id', r.id, 'code', r.code, 'status', r.status,
      'car_name', (select b.name || ' ' || m.name from core.models m join core.brands b on b.id = m.brand_id where m.id = r.model_id),
      'last_body', lm.body, 'last_at', lm.created_at, 'last_mine', lm.sender_id = auth.uid(), 'unread', v_unread);
  end loop;
  return v_out;
end $$;

create or replace function api.partner_unread_count() returns int
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_gen int; v_jobs int;
begin
  if auth.uid() is null or not expertise._is_partner(auth.uid()) then return 0; end if;
  select count(*) into v_gen from expertise.partner_messages m
   where m.partner_id = auth.uid() and m.sender_role = 'staff'
     and m.id > coalesce((select last_read_id from expertise.partner_message_reads x where x.partner_id = auth.uid() and x.reader_id = auth.uid()), 0);
  select coalesce(sum((t ->> 'unread')::int), 0) into v_jobs from jsonb_array_elements(api.partner_job_threads()) t;
  return v_gen + v_jobs;
end $$;

-- ---------- Yönetici tarafı ----------
create or replace function api.admin_manager_candidates() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not expertise._can_chat_staff(true) then raise exception 'Yetkin yok' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.profile_id, 'name', coalesce(p.full_name, s.username), 'username', s.username,
                     'title', s.title, 'phone', p.phone) order by coalesce(p.full_name, s.username))
                     from core.admin_staff s join core.profiles p on p.id = s.profile_id where s.status = 'active'), '[]'::jsonb);
end $$;

create or replace function api.admin_city_managers() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not expertise._can_chat_staff(false) then raise exception 'Yetkin yok' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('city_id', m.city_id, 'city', c.name, 'staff_id', m.staff_id,
                     'name', coalesce(p.full_name, s.username), 'title', s.title, 'phone', coalesce(m.contact_phone, p.phone), 'contact_phone', m.contact_phone)
                     order by c.name, p.full_name)
                     from expertise.city_managers m join core.cities c on c.id = m.city_id
                     join core.admin_staff s on s.profile_id = m.staff_id join core.profiles p on p.id = m.staff_id), '[]'::jsonb);
end $$;

create or replace function api.admin_set_city_manager(p_city smallint, p_staff uuid, p_phone text default null, p_on boolean default true) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_phone text := nullif(trim(coalesce(p_phone, '')), '');
begin
  if not expertise._can_chat_staff(true) then raise exception 'Yetkin yok' using errcode = 'insufficient_privilege'; end if;
  if not exists (select 1 from core.cities where id = p_city) then raise exception 'İl bulunamadı' using errcode = 'no_data_found'; end if;
  if p_on then
    if not exists (select 1 from core.admin_staff where profile_id = p_staff and status = 'active') then
      raise exception 'Aktif yönetici bulunamadı' using errcode = 'no_data_found';
    end if;
    if v_phone is not null then
      v_phone := expertise._norm_phone(v_phone);
      if v_phone is null then raise exception 'Telefon numarası geçersiz' using errcode = 'invalid_parameter_value'; end if;
    end if;
    insert into expertise.city_managers (city_id, staff_id, contact_phone, created_by) values (p_city, p_staff, v_phone, auth.uid())
    on conflict (city_id, staff_id) do update set contact_phone = excluded.contact_phone;
  else
    delete from expertise.city_managers where city_id = p_city and staff_id = p_staff;
  end if;
  perform core.write_audit('expertise.city_manager', 'city_managers', p_city::text, null,
    jsonb_build_object('staff_id', p_staff, 'on', p_on));
end $$;

-- Yönetici: tüm vale/bayi sohbetleri (kapsam: all | mine = sorumlu olduğum iller | unread)
create or replace function api.admin_partner_threads(p_scope text default 'all', p_kind text default null, p_search text default null,
                                                     p_limit int default 100, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not expertise._can_chat_staff(false) then raise exception 'Yetkin yok' using errcode = 'insufficient_privilege'; end if;
  if p_scope not in ('all', 'mine', 'unread') then raise exception 'Kapsam geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_kind is not null and p_kind not in ('valet', 'dealer') then raise exception 'Tür geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if v_search is not null then v_search := '%' || replace(replace(v_search, '%', ''), '_', '') || '%'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('partner_id', t.pid, 'kind', t.kind, 'name', t.name, 'city_id', t.city_id, 'city', t.city, 'phone', t.phone,
             'mine', t.mine, 'last_body', t.last_body, 'last_at', t.last_at, 'last_from', t.last_from, 'unread', t.unread)
           order by t.last_at desc nulls last, t.name)
    from (
      select * from (
        select a.pid, a.kind, a.name, a.city_id, c.name city, a.phone,
               exists (select 1 from expertise.city_managers m where m.city_id = a.city_id and m.staff_id = auth.uid()) mine,
               lm.body last_body, lm.created_at last_at, lm.sender_role last_from,
               (select count(*) from expertise.partner_messages x where x.partner_id = a.pid and x.sender_role = 'partner'
                   and x.id > coalesce((select r.last_read_id from expertise.partner_message_reads r where r.partner_id = a.pid and r.reader_id = auth.uid()), 0)) unread
          from (
            select v.user_id pid, 'valet' kind, v.full_name name, v.city_id, v.phone from expertise.valets v where v.status = 'active'
            union all
            select d.user_id, 'dealer', d.name, d.city_id, d.phone from expertise.dealers d where d.user_id is not null and d.is_active
          ) a
          join core.cities c on c.id = a.city_id
          left join lateral (select * from expertise.partner_messages m where m.partner_id = a.pid order by m.id desc limit 1) lm on true
         where (p_kind is null or a.kind = p_kind) and (v_search is null or a.name ilike v_search)
      ) z
      where (p_scope = 'all' or (p_scope = 'mine' and z.mine) or (p_scope = 'unread' and z.unread > 0))
      order by z.last_at desc nulls last, z.name
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)
    ) t), '[]'::jsonb);
end $$;

create or replace function api.admin_partner_messages(p_partner uuid, p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_name text; v_kind text; v_city text; v_phone text;
begin
  if not expertise._can_chat_staff(false) then raise exception 'Yetkin yok' using errcode = 'insufficient_privilege'; end if;
  select v.full_name, 'valet', (select c.name from core.cities c where c.id = v.city_id), v.phone into v_name, v_kind, v_city, v_phone
    from expertise.valets v where v.user_id = p_partner;
  if not found then
    select d.name, 'dealer', (select c.name from core.cities c where c.id = d.city_id), d.phone into v_name, v_kind, v_city, v_phone
      from expertise.dealers d where d.user_id = p_partner;
    if not found then raise exception 'Vale ya da bayi bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  return jsonb_build_object('partner', jsonb_build_object('id', p_partner, 'name', v_name, 'kind', v_kind, 'city', v_city, 'phone', v_phone),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'role', x.sender_role, 'mine', x.sender_id = auth.uid(),
                'name', case when x.sender_role = 'partner' then v_name else coalesce(p.full_name, 'Yönetim') end, 'body', x.body, 'at', x.created_at) order by x.id)
              from (select * from expertise.partner_messages where partner_id = p_partner and id > coalesce(p_after, 0) order by id limit 300) x
              join core.profiles p on p.id = x.sender_id), '[]'::jsonb));
end $$;

create or replace function api.admin_partner_send(p_partner uuid, p_body text) returns bigint
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_body text := trim(coalesce(p_body, '')); v_id bigint;
begin
  if not expertise._can_chat_staff(true) then raise exception 'Mesaj yazma yetkin yok' using errcode = 'insufficient_privilege'; end if;
  if not expertise._is_partner(p_partner) then raise exception 'Vale ya da bayi bulunamadı' using errcode = 'no_data_found'; end if;
  if length(v_body) not between 1 and 1000 then raise exception 'Mesaj 1 ile 1000 karakter arasında olmalı' using errcode = 'invalid_parameter_value'; end if;
  insert into expertise.partner_messages (partner_id, sender_id, sender_role, body) values (p_partner, auth.uid(), 'staff', v_body)
    returning id into v_id;
  return v_id;
end $$;

create or replace function api.admin_partner_mark_read(p_partner uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_max bigint;
begin
  if not expertise._can_chat_staff(false) then return; end if;
  select max(id) into v_max from expertise.partner_messages where partner_id = p_partner;
  if v_max is null then return; end if;
  insert into expertise.partner_message_reads (partner_id, reader_id, last_read_id) values (p_partner, auth.uid(), v_max)
  on conflict (partner_id, reader_id) do update set last_read_id = greatest(expertise.partner_message_reads.last_read_id, excluded.last_read_id);
end $$;

create or replace function api.admin_partner_unread() returns int
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select case when expertise._can_chat_staff(false) then
    (select count(*)::int from expertise.partner_messages x
      where x.sender_role = 'partner'
        and x.id > coalesce((select r.last_read_id from expertise.partner_message_reads r where r.partner_id = x.partner_id and r.reader_id = auth.uid()), 0))
    else 0 end
$$;

-- ---------- 4) Bayi randevu saatleri ----------
create table expertise.dealer_hours (
  dealer_id  uuid not null references expertise.dealers(id) on delete cascade,
  weekday    smallint not null check (weekday between 1 and 7),   -- 1 = Pazartesi ... 7 = Pazar
  is_open    boolean not null default true,
  open_time  time,
  close_time time,
  primary key (dealer_id, weekday),
  check (not is_open or (open_time is not null and close_time is not null and open_time < close_time))
);
alter table expertise.dealer_hours enable row level security;

-- Bir günün çalışma saati: bayinin kendi saatleri varsa onlar (kaydı olmayan gün kapalı), yoksa genel ayar (her gün açık)
create or replace function expertise._dealer_day(p_dealer uuid, p_day date)
returns table (o_open boolean, o_from time, o_to time, o_cap int)
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_wd smallint := extract(isodow from p_day)::smallint; h expertise.dealer_hours;
begin
  o_cap := coalesce((select d.slot_capacity from expertise.dealers d where d.id = p_dealer), expertise._num('expertise.slot_capacity')::int, 3);
  if exists (select 1 from expertise.dealer_hours where dealer_id = p_dealer) then
    select * into h from expertise.dealer_hours where dealer_id = p_dealer and weekday = v_wd;
    if not found or not h.is_open then o_open := false; o_from := null; o_to := null;
    else o_open := true; o_from := h.open_time; o_to := h.close_time; end if;
  else
    o_open := true;
    o_from := make_time(coalesce(expertise._num('expertise.appointment_open_hour'), 9)::int, 0, 0);
    o_to := make_time(coalesce(expertise._num('expertise.appointment_close_hour'), 18)::int, 0, 0);
  end if;
  return next;
end $$;
revoke all on function expertise._dealer_day(uuid, date) from public, anon, authenticated;

-- Randevu denetimi: bayinin günlük saatlerine ve kapasitesine göre (0021'deki işlevin yerine geçer)
create or replace function expertise._check_slot(p_dealer uuid, p_at timestamptz, p_exclude uuid default null) returns void
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare
  v_min numeric := coalesce(expertise._num('expertise.appointment_min_hours'), 2);
  v_max numeric := coalesce(expertise._num('expertise.appointment_max_days'), 14);
  v_local timestamp; v_day record;
begin
  if p_at is null then raise exception 'Randevu saati seçilmeli' using errcode = 'invalid_parameter_value'; end if;
  v_local := p_at at time zone 'Europe/Istanbul';
  if extract(minute from v_local) not in (0, 30) or extract(second from v_local) <> 0 then
    raise exception 'Randevu saat başı ya da buçuk olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_day from expertise._dealer_day(p_dealer, v_local::date);
  if not v_day.o_open then raise exception 'Bayi bu gün randevu almıyor' using errcode = 'invalid_parameter_value'; end if;
  if v_local::time < v_day.o_from or v_local::time > v_day.o_to - interval '30 minutes' then
    raise exception 'Randevu % ile % arasında olmalı', to_char(v_day.o_from, 'HH24:MI'), to_char(v_day.o_to, 'HH24:MI')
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
         and r.appointment_at = p_at and (p_exclude is null or r.id <> p_exclude)) >= v_day.o_cap then
    raise exception 'Bu saat dolu, başka bir saat seç' using errcode = 'invalid_parameter_value';
  end if;
end $$;

create or replace function api.list_dealer_slots(p_dealer uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare
  v_min numeric := coalesce(expertise._num('expertise.appointment_min_hours'), 2);
  v_max numeric := coalesce(expertise._num('expertise.appointment_max_days'), 14);
  out jsonb := '[]'::jsonb; t timestamptz; i int; v_n int; v_day record; v_free boolean;
begin
  if p_day is null or not exists (select 1 from expertise.dealers where id = p_dealer and is_active and kind = 'franchise') then
    return '[]'::jsonb;
  end if;
  select * into v_day from expertise._dealer_day(p_dealer, p_day);
  if not v_day.o_open then return '[]'::jsonb; end if;
  v_n := floor(extract(epoch from (v_day.o_to - v_day.o_from)) / 1800)::int;
  for i in 0 .. v_n - 1 loop
    t := ((p_day + v_day.o_from) + make_interval(mins => i * 30)) at time zone 'Europe/Istanbul';
    v_free := t >= now() + make_interval(mins => (v_min * 60)::int)
          and t <= now() + make_interval(days => v_max::int)
          and (select count(*) from expertise.requests r
                where r.dealer_id = p_dealer and r.delivery_mode = 'self' and r.status <> 'cancelled' and r.appointment_at = t) < v_day.o_cap;
    out := out || jsonb_build_object('at', t, 'free', v_free);
  end loop;
  return out;
end $$;

-- Bayi paneli: kendi randevu ayarı
create or replace function api.dealer_get_schedule() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_dealer uuid := expertise._dealer_of(auth.uid()); v_custom boolean; v_hours jsonb := '[]'::jsonb; w int; v_day record;
        v_g_open time := make_time(coalesce(expertise._num('expertise.appointment_open_hour'), 9)::int, 0, 0);
        v_g_close time := make_time(coalesce(expertise._num('expertise.appointment_close_hour'), 18)::int, 0, 0);
begin
  if v_dealer is null then raise exception 'Bayi hesabı gerekli' using errcode = 'insufficient_privilege'; end if;
  v_custom := exists (select 1 from expertise.dealer_hours where dealer_id = v_dealer);
  for w in 1 .. 7 loop
    if v_custom then
      select coalesce(h.is_open, false) o, h.open_time f, h.close_time c into v_day from (select 1) z
        left join expertise.dealer_hours h on h.dealer_id = v_dealer and h.weekday = w;
      v_hours := v_hours || jsonb_build_object('weekday', w, 'is_open', v_day.o,
        'open', case when v_day.o then to_char(v_day.f, 'HH24:MI') end, 'close', case when v_day.o then to_char(v_day.c, 'HH24:MI') end);
    else
      v_hours := v_hours || jsonb_build_object('weekday', w, 'is_open', true, 'open', to_char(v_g_open, 'HH24:MI'), 'close', to_char(v_g_close, 'HH24:MI'));
    end if;
  end loop;
  return jsonb_build_object('custom', v_custom, 'hours', v_hours,
    'capacity', (select slot_capacity from expertise.dealers where id = v_dealer),
    'default_capacity', coalesce(expertise._num('expertise.slot_capacity')::int, 3),
    'limit_open', to_char(v_g_open, 'HH24:MI'), 'limit_close', to_char(v_g_close, 'HH24:MI'),
    'min_hours', coalesce(expertise._num('expertise.appointment_min_hours'), 2), 'max_days', coalesce(expertise._num('expertise.appointment_max_days'), 14));
end $$;

-- p_hours: [{weekday 1-7, is_open, open 'HH:MM', close 'HH:MM'}] (7 gün); saat başı ya da buçuk, genel ayardaki aralığın içinde
create or replace function api.dealer_save_schedule(p_hours jsonb, p_capacity int default null) returns jsonb
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare
  v_dealer uuid := expertise._dealer_of(auth.uid()); x jsonb; v_w int; v_open boolean; v_from time; v_to time; v_seen int[] := '{}'; v_any boolean := false; v_conf int;
  v_g_open time := make_time(coalesce(expertise._num('expertise.appointment_open_hour'), 9)::int, 0, 0);
  v_g_close time := make_time(coalesce(expertise._num('expertise.appointment_close_hour'), 18)::int, 0, 0);
begin
  if v_dealer is null then raise exception 'Bayi hesabı gerekli' using errcode = 'insufficient_privilege'; end if;
  if p_hours is null or jsonb_typeof(p_hours) <> 'array' or jsonb_array_length(p_hours) <> 7 then
    raise exception 'Haftanın 7 günü için saat gerekli' using errcode = 'invalid_parameter_value';
  end if;
  if p_capacity is not null and p_capacity not between 1 and 20 then
    raise exception 'Saat başı araç sayısı 1 ile 20 arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  delete from expertise.dealer_hours where dealer_id = v_dealer;
  for x in select * from jsonb_array_elements(p_hours) loop
    v_w := (x ->> 'weekday')::int;
    if v_w is null or v_w not between 1 and 7 or v_w = any(v_seen) then raise exception 'Gün numarası geçersiz' using errcode = 'invalid_parameter_value'; end if;
    v_seen := v_seen || v_w;
    v_open := coalesce((x ->> 'is_open')::boolean, false);
    if v_open then
      begin v_from := (x ->> 'open')::time; v_to := (x ->> 'close')::time;
      exception when others then raise exception 'Saat biçimi geçersiz (SS:DD)' using errcode = 'invalid_parameter_value'; end;
      if v_from is null or v_to is null or extract(minute from v_from) not in (0, 30) or extract(minute from v_to) not in (0, 30) then
        raise exception 'Saatler saat başı ya da buçuk olmalı' using errcode = 'invalid_parameter_value';
      end if;
      if v_from >= v_to then raise exception 'Açılış saati kapanıştan önce olmalı' using errcode = 'invalid_parameter_value'; end if;
      if v_from < v_g_open or v_to > v_g_close then
        raise exception 'Saatler % ile % arasında olmalı (genel sınır)', to_char(v_g_open, 'HH24:MI'), to_char(v_g_close, 'HH24:MI')
          using errcode = 'invalid_parameter_value';
      end if;
      v_any := true;
      insert into expertise.dealer_hours (dealer_id, weekday, is_open, open_time, close_time) values (v_dealer, v_w, true, v_from, v_to);
    else
      insert into expertise.dealer_hours (dealer_id, weekday, is_open) values (v_dealer, v_w, false);
    end if;
  end loop;
  if not v_any then raise exception 'En az bir gün açık olmalı' using errcode = 'invalid_parameter_value'; end if;
  update expertise.dealers set slot_capacity = p_capacity where id = v_dealer;
  -- Yeni saatlerin dışında kalan, önceden alınmış gelecek randevular silinmez; yalnızca sayılır
  select count(*) into v_conf from expertise.requests r
   where r.dealer_id = v_dealer and r.delivery_mode = 'self' and r.status::text <> 'cancelled' and r.appointment_at > now()
     and not exists (select 1 from expertise.dealer_hours h
                      where h.dealer_id = v_dealer and h.is_open
                        and h.weekday = extract(isodow from (r.appointment_at at time zone 'Europe/Istanbul'))::int
                        and (r.appointment_at at time zone 'Europe/Istanbul')::time >= h.open_time
                        and (r.appointment_at at time zone 'Europe/Istanbul')::time <= h.close_time - interval '30 minutes');
  perform core.write_audit('expertise.dealer_schedule', 'dealers', v_dealer::text);
  return jsonb_build_object('conflicts', v_conf);
end $$;

-- ---------- Yetkiler ----------
revoke all on function
  api.partner_get_profile(), api.partner_update_profile(text, text, int, text, text), api.partner_set_photo(text), api.my_request_partner_photos(uuid),
  api.partner_job_history(text, date, date, text, text, int, int), api.partner_managers(), api.partner_send_message(text),
  api.partner_list_messages(bigint), api.partner_mark_messages_read(), api.partner_job_threads(), api.partner_unread_count(),
  api.admin_manager_candidates(), api.admin_city_managers(), api.admin_set_city_manager(smallint, uuid, text, boolean),
  api.admin_partner_threads(text, text, text, int, int), api.admin_partner_messages(uuid, bigint), api.admin_partner_send(uuid, text),
  api.admin_partner_mark_read(uuid), api.admin_partner_unread(), api.dealer_get_schedule(), api.dealer_save_schedule(jsonb, int)
  from public, anon;
grant execute on function
  api.partner_get_profile(), api.partner_update_profile(text, text, int, text, text), api.partner_set_photo(text), api.my_request_partner_photos(uuid),
  api.partner_job_history(text, date, date, text, text, int, int), api.partner_managers(), api.partner_send_message(text),
  api.partner_list_messages(bigint), api.partner_mark_messages_read(), api.partner_job_threads(), api.partner_unread_count(),
  api.admin_manager_candidates(), api.admin_city_managers(), api.admin_set_city_manager(smallint, uuid, text, boolean),
  api.admin_partner_threads(text, text, text, int, int), api.admin_partner_messages(uuid, bigint), api.admin_partner_send(uuid, text),
  api.admin_partner_mark_read(uuid), api.admin_partner_unread(), api.dealer_get_schedule(), api.dealer_save_schedule(jsonb, int)
  to authenticated;
-- list_dealer_slots yeniden yazıldı: eski yetkiler korunur (anon + authenticated)
revoke all on function api.list_dealer_slots(uuid, date) from public;
grant execute on function api.list_dealer_slots(uuid, date) to anon, authenticated;
revoke all on function expertise._check_slot(uuid, timestamptz, uuid) from public, anon, authenticated;
