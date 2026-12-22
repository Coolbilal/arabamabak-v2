-- 0030 Ekspertiz yönetimi: talep panosu, vale/bayi başvuru, hesap açma, iş takibi
-- Kullanıcı kararları (23 Aralık):
--  * Başvuru onaylanınca admin KULLANICI ADI + GEÇİCİ ŞİFRE tanımlar (personel hesabı gibi); ilk girişte şifre değişir.
--  * Vale ve bayi panel girişinde 2FA zorunlu DEĞİL (yönetici paneli yine aal2 ister).
--  * Admin, talebin bayisini değiştirebilir (yalnızca vale ile teslim taleplerinde, araç teslim alınmadan önce).
--  * Vale ve bayi önerileri aracın İLİNE göre çıkar.
-- Yeni tablo: expertise.partner_logins (kullanıcı adı, ilk giriş şifre değişimi). Mevcut veriye dokunmaz.

create table expertise.partner_logins (
  user_id              uuid primary key references core.profiles(id),
  kind                 text not null check (kind in ('valet', 'dealer')),
  username             text not null unique check (username ~ '^[a-z0-9._-]{3,32}$'),
  must_change_password boolean not null default true,
  created_by           uuid references core.profiles(id),
  created_at           timestamptz not null default now(),
  last_reset_at        timestamptz
);
alter table expertise.partner_logins enable row level security;   -- istemci erişimi yok; yalnızca işlevler

-- Vale/bayi giriş e-postası (sentetik, gerçek posta kutusu değil)
create or replace function core._partner_email(p_username text) returns text
language sql immutable set search_path = pg_temp as $$
  select lower(p_username) || '@panel.arabamabak.invalid'
$$;
revoke all on function core._partner_email(text) from public, anon, authenticated;

-- Ortak: hesap aç ve kullanıcı adını kaydet (başvuru işlevleri kullanır)
create or replace function expertise._create_partner_login(p_kind text, p_username text, p_temp_password text, p_full_name text) returns uuid
language plpgsql security definer set search_path = expertise, core, auth, pg_temp as $$
declare v_user text := lower(trim(coalesce(p_username, ''))); v_id uuid;
begin
  if v_user !~ '^[a-z0-9._-]{3,32}$' then
    raise exception 'Kullanıcı adı 3-32 karakter; küçük harf, rakam, nokta, tire, alt çizgi' using errcode = 'invalid_parameter_value';
  end if;
  if length(coalesce(p_temp_password, '')) < 12 then
    raise exception 'Geçici şifre en az 12 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from expertise.partner_logins where username = v_user)
     or exists (select 1 from core.admin_staff where username = v_user) then
    raise exception 'Bu kullanıcı adı kullanılıyor' using errcode = 'invalid_parameter_value';
  end if;
  v_id := core._create_login_user(core._partner_email(v_user), p_temp_password, trim(p_full_name));
  update auth.users set raw_user_meta_data = jsonb_build_object('full_name', trim(p_full_name), 'partner_kind', p_kind) where id = v_id;
  insert into core.profiles (id, full_name) values (v_id, trim(p_full_name)) on conflict (id) do nothing;
  update core.profiles set email = null where id = v_id;
  insert into expertise.partner_logins (user_id, kind, username, created_by) values (v_id, p_kind, v_user, auth.uid());
  return v_id;
end $$;
revoke all on function expertise._create_partner_login(text, text, text, text) from public, anon, authenticated;

-- =====================================================================
-- VALE: başvurular, hesap açma, liste, iş takibi
-- =====================================================================
create or replace function api.admin_list_valet_applications(
  p_status text default null, p_city smallint default null, p_q text default null, p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare q text := nullif(trim(coalesce(p_q, '')), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_object_agg(s, c), '{}'::jsonb) into v_counts from (
    select status s, count(*) c from expertise.valet_applications group by status) t;
  select count(*) into v_total from expertise.valet_applications a
   where (p_status is null or a.status = p_status) and (p_city is null or a.city_id = p_city)
     and (q is null or a.full_name ilike '%' || q || '%' or a.phone ilike '%' || q || '%');
  select coalesce(jsonb_agg(z.x order by z.ord), '[]'::jsonb) into v_items from (
    select jsonb_build_object('id', a.id, 'status', a.status, 'full_name', a.full_name, 'phone', a.phone, 'email', a.email,
             'city_id', a.city_id, 'city', c.name, 'district', d.name, 'license_class', a.license_class, 'experience', a.experience,
             'recent_jobs', a.recent_jobs, 'created_at', a.created_at, 'decided_at', a.decided_at, 'decision_note', a.decision_note,
             'has_files', (a.photo_path is not null and a.record_path is not null and a.residence_path is not null and a.cv_path is not null),
             'user_id', a.user_id,
             'username', (select l.username from expertise.partner_logins l where l.user_id = a.user_id)) as x,
           (case a.status when 'pending' then 0 when 'approved' then 1 else 2 end, a.created_at) as ord
      from expertise.valet_applications a
      join core.cities c on c.id = a.city_id
      left join core.districts d on d.id = a.district_id
     where (p_status is null or a.status = p_status) and (p_city is null or a.city_id = p_city)
       and (q is null or a.full_name ilike '%' || q || '%' or a.phone ilike '%' || q || '%')
     order by 2 limit least(greatest(coalesce(p_limit, 25), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- Onayla (gerekirse) ve hesabı aç: kullanıcı adı + geçici şifre
create or replace function api.admin_activate_valet(p_application uuid, p_username text, p_temp_password text, p_note text default null) returns uuid
language plpgsql security definer set search_path = expertise, core, auth, pg_temp as $$
declare a expertise.valet_applications; v_id uuid;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Başvuru onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into a from expertise.valet_applications where id = p_application for update;
  if not found or a.status not in ('pending', 'approved') then
    raise exception 'Hesap açılabilecek başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  if a.status = 'pending' then
    update expertise.valet_applications set status = 'approved', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(trim(p_note), '') where id = a.id;
  end if;
  v_id := expertise._create_partner_login('valet', p_username, p_temp_password, a.full_name);
  perform expertise.activate_valet(a.id, v_id);
  perform core.write_audit('expertise.valet_activate', 'valet_applications', a.id::text, null,
                           jsonb_build_object('user_id', v_id, 'username', lower(trim(p_username))));
  return v_id;
end $$;

create or replace function api.admin_list_valets(
  p_q text default null, p_status text default null, p_city smallint default null, p_district int default null,
  p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare q text := nullif(trim(coalesce(p_q, '')), ''); v_from timestamptz := date_trunc('month', now()); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_object_agg(s, c), '{}'::jsonb) into v_counts from (select status s, count(*) c from expertise.valets group by status) t;
  select count(*) into v_total from expertise.valets v left join expertise.partner_logins l on l.user_id = v.user_id
   where (p_status is null or v.status = p_status) and (p_city is null or v.city_id = p_city) and (p_district is null or v.district_id = p_district)
     and (q is null or v.full_name ilike '%' || q || '%' or v.phone ilike '%' || q || '%' or l.username ilike '%' || q || '%');
  select coalesce(jsonb_agg(z.x order by z.n), '[]'::jsonb) into v_items from (
    select jsonb_build_object('user_id', v.user_id, 'full_name', v.full_name, 'phone', v.phone, 'status', v.status,
             'city_id', v.city_id, 'city', c.name, 'district_id', v.district_id, 'district', d.name,
             'license_class', v.license_class, 'created_at', v.created_at,
             'username', l.username, 'must_change_password', l.must_change_password,
             'open_jobs', (select count(*) from expertise.requests r where r.valet_id = v.user_id
                            and r.status in ('assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded')),
             'jobs_month', (select count(*) from expertise.requests r where r.valet_id = v.user_id
                             and r.status in ('valet_done', 'completed') and r.updated_at >= v_from),
             'jobs_total', (select count(*) from expertise.requests r where r.valet_id = v.user_id and r.status in ('valet_done', 'completed')),
             'rejects_month', (select count(*) from expertise.job_rejects j where j.valet_id = v.user_id and j.created_at >= v_from),
             'avg_rating', (select round(avg(t.rating), 2) from expertise.ratings t where t.valet_id = v.user_id),
             'open_complaints', (select count(*) from expertise.complaints cm join expertise.requests rr on rr.id = cm.request_id
                                  where rr.valet_id = v.user_id and cm.target = 'valet' and cm.status = 'open')) as x,
           lower(v.full_name) as n
      from expertise.valets v
      join core.cities c on c.id = v.city_id
      left join core.districts d on d.id = v.district_id
      left join expertise.partner_logins l on l.user_id = v.user_id
     where (p_status is null or v.status = p_status) and (p_city is null or v.city_id = p_city) and (p_district is null or v.district_id = p_district)
       and (q is null or v.full_name ilike '%' || q || '%' or v.phone ilike '%' || q || '%' or l.username ilike '%' || q || '%')
     order by lower(v.full_name) limit least(greatest(coalesce(p_limit, 25), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_valet_jobs(p_user uuid, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'created_at') desc) from (
    select jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
             'car_city', c.name, 'dealer', d.name, 'created_at', r.created_at, 'updated_at', r.updated_at,
             'rating', (select t.rating from expertise.ratings t where t.request_id = r.id),
             'rejected', exists (select 1 from expertise.job_rejects j where j.request_id = r.id and j.valet_id = p_user)) as x
      from expertise.requests r
      join core.cities c on c.id = r.car_city_id
      join expertise.dealers d on d.id = r.dealer_id
     where r.valet_id = p_user
        or exists (select 1 from expertise.job_rejects j where j.request_id = r.id and j.valet_id = p_user)
     order by r.created_at desc
     limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) t), '[]'::jsonb);
end $$;

-- =====================================================================
-- BAYİ: başvurular, hesap açma, liste, iş takibi, aç/kapat
-- =====================================================================
create or replace function api.admin_list_dealer_applications(
  p_status text default null, p_city smallint default null, p_q text default null, p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare q text := nullif(trim(coalesce(p_q, '')), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('dealer', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_object_agg(s, c), '{}'::jsonb) into v_counts from (
    select status s, count(*) c from expertise.dealer_applications group by status) t;
  select count(*) into v_total from expertise.dealer_applications a
   where (p_status is null or a.status = p_status) and (p_city is null or a.city_id = p_city)
     and (q is null or a.company_name ilike '%' || q || '%' or a.contact_name ilike '%' || q || '%' or a.phone ilike '%' || q || '%' or a.tax_no like q || '%');
  select coalesce(jsonb_agg(z.x order by z.ord), '[]'::jsonb) into v_items from (
    select jsonb_build_object('id', a.id, 'status', a.status, 'company_name', a.company_name, 'tax_office', a.tax_office, 'tax_no', a.tax_no,
             'contact_name', a.contact_name, 'phone', a.phone, 'email', a.email, 'city_id', a.city_id, 'city', c.name, 'district', d.name,
             'address', a.address, 'experience', a.experience, 'doc_count', coalesce(array_length(a.doc_paths, 1), 0),
             'created_at', a.created_at, 'decided_at', a.decided_at, 'decision_note', a.decision_note, 'user_id', a.user_id,
             'username', (select l.username from expertise.partner_logins l where l.user_id = a.user_id)) as x,
           (case a.status when 'pending' then 0 when 'approved' then 1 else 2 end, a.created_at) as ord
      from expertise.dealer_applications a
      join core.cities c on c.id = a.city_id
      left join core.districts d on d.id = a.district_id
     where (p_status is null or a.status = p_status) and (p_city is null or a.city_id = p_city)
       and (q is null or a.company_name ilike '%' || q || '%' or a.contact_name ilike '%' || q || '%' or a.phone ilike '%' || q || '%' or a.tax_no like q || '%')
     order by 2 limit least(greatest(coalesce(p_limit, 25), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_activate_dealer(p_application uuid, p_username text, p_temp_password text, p_note text default null) returns uuid
language plpgsql security definer set search_path = expertise, core, auth, pg_temp as $$
declare a expertise.dealer_applications; v_id uuid;
begin
  if not core.has_permission('dealer', 'approve') then
    raise exception 'Başvuru onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into a from expertise.dealer_applications where id = p_application for update;
  if not found or a.status not in ('pending', 'approved') then
    raise exception 'Hesap açılabilecek başvuru bulunamadı' using errcode = 'no_data_found';
  end if;
  if a.status = 'pending' then
    update expertise.dealer_applications set status = 'approved', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(trim(p_note), '') where id = a.id;
  end if;
  v_id := expertise._create_partner_login('dealer', p_username, p_temp_password, a.contact_name);
  perform expertise.activate_dealer(a.id, v_id);
  perform core.write_audit('expertise.dealer_activate', 'dealer_applications', a.id::text, null,
                           jsonb_build_object('user_id', v_id, 'username', lower(trim(p_username))));
  return v_id;
end $$;

create or replace function api.admin_list_dealers(
  p_q text default null, p_kind text default null, p_active boolean default null, p_city smallint default null,
  p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare q text := nullif(trim(coalesce(p_q, '')), ''); v_from timestamptz := date_trunc('month', now()); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('dealer', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_object_agg(s, c), '{}'::jsonb) into v_counts from (
    select (case when is_active then 'active' else 'inactive' end) s, count(*) c from expertise.dealers group by 1) t;
  select count(*) into v_total from expertise.dealers d left join expertise.partner_logins l on l.user_id = d.user_id
   where (p_kind is null or d.kind = p_kind) and (p_active is null or d.is_active = p_active) and (p_city is null or d.city_id = p_city)
     and (q is null or d.name ilike '%' || q || '%' or d.contact_name ilike '%' || q || '%' or d.phone ilike '%' || q || '%' or l.username ilike '%' || q || '%');
  select coalesce(jsonb_agg(z.x order by z.n), '[]'::jsonb) into v_items from (
    select jsonb_build_object('id', d.id, 'kind', d.kind, 'name', d.name, 'city_id', d.city_id, 'city', c.name, 'district', dt.name,
             'address', d.address, 'phone', d.phone, 'contact_name', d.contact_name, 'is_active', d.is_active, 'created_at', d.created_at,
             'username', l.username, 'must_change_password', l.must_change_password, 'user_id', d.user_id,
             'open_jobs', (select count(*) from expertise.requests r where r.dealer_id = d.id
                            and r.status in ('pending_approval', 'approved', 'assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded')),
             'jobs_month', (select count(*) from expertise.requests r where r.dealer_id = d.id
                             and r.status in ('valet_done', 'completed') and r.updated_at >= v_from),
             'jobs_total', (select count(*) from expertise.requests r where r.dealer_id = d.id and r.status in ('valet_done', 'completed'))) as x,
           lower(d.name) as n
      from expertise.dealers d
      join core.cities c on c.id = d.city_id
      left join core.districts dt on dt.id = d.district_id
      left join expertise.partner_logins l on l.user_id = d.user_id
     where (p_kind is null or d.kind = p_kind) and (p_active is null or d.is_active = p_active) and (p_city is null or d.city_id = p_city)
       and (q is null or d.name ilike '%' || q || '%' or d.contact_name ilike '%' || q || '%' or d.phone ilike '%' || q || '%' or l.username ilike '%' || q || '%')
     order by lower(d.name) limit least(greatest(coalesce(p_limit, 25), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_dealer_jobs(p_dealer uuid, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('dealer', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'created_at') desc) from (
    select jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
             'car_city', c.name, 'delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at,
             'valet', v.full_name, 'created_at', r.created_at, 'updated_at', r.updated_at) as x
      from expertise.requests r
      join core.cities c on c.id = r.car_city_id
      left join expertise.valets v on v.user_id = r.valet_id
     where r.dealer_id = p_dealer
     order by r.created_at desc
     limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) t), '[]'::jsonb);
end $$;

create or replace function api.admin_set_dealer_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('dealer', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update expertise.dealers set is_active = coalesce(p_active, is_active) where id = p_id;
  if not found then raise exception 'Bayi bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('expertise.dealer_active', 'dealers', p_id::text, null, to_jsonb(p_active));
end $$;

-- =====================================================================
-- ORTAK: vale/bayi giriş şifresini sıfırla (yeni geçici şifre, ilk girişte değişir)
-- =====================================================================
create or replace function api.admin_reset_partner_password(p_user uuid, p_temp_password text) returns void
language plpgsql security definer set search_path = expertise, core, auth, extensions, pg_temp as $$
declare l expertise.partner_logins;
begin
  select * into l from expertise.partner_logins where user_id = p_user;
  if not found then raise exception 'Giriş hesabı bulunamadı' using errcode = 'no_data_found'; end if;
  if not core.has_permission(case when l.kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if length(coalesce(p_temp_password, '')) < 12 then
    raise exception 'Şifre en az 12 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_temp_password, extensions.gen_salt('bf')), updated_at = now() where id = p_user;
  update expertise.partner_logins set must_change_password = true, last_reset_at = now() where user_id = p_user;
  delete from auth.refresh_tokens where user_id = p_user::text;
  perform core.write_audit('expertise.partner_reset_password', 'partner_logins', p_user::text);
end $$;

-- Vale/bayi giriş yaptığında: şifre değişince bayrağı kaldırır (panel çağırır)
create or replace function api.partner_password_changed() returns void
language plpgsql security definer set search_path = expertise, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  update expertise.partner_logins set must_change_password = false where user_id = auth.uid();
end $$;

-- =====================================================================
-- TALEP PANOSU: liste, öneriler, bayi değiştirme, hareket geçmişi
-- =====================================================================
create or replace function api.admin_expertise_board(
  p_status text default null, p_city smallint default null, p_q text default null, p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare q text := nullif(trim(coalesce(p_q, '')), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_object_agg(s, c), '{}'::jsonb) into v_counts from (
    select status::text s, count(*) c from expertise.requests group by status) t;
  select count(*) into v_total from expertise.requests r
   where (p_status is null or r.status::text = p_status) and (p_city is null or r.car_city_id = p_city)
     and (q is null or r.code ilike '%' || q || '%' or r.requester_name ilike '%' || q || '%' or r.owner_name ilike '%' || q || '%'
          or r.plate ilike '%' || q || '%');
  select coalesce(jsonb_agg(z.x order by z.ord), '[]'::jsonb) into v_items from (
    select jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'package_name', r.package_name,
             'total_price', r.total_price, 'created_at', r.created_at, 'updated_at', r.updated_at,
             'car_city_id', r.car_city_id, 'car_city', c.name, 'car_district', cd.name,
             'dealer_id', d.id, 'dealer', d.name, 'dealer_kind', d.kind, 'dealer_city', dc.name,
             'delivery_mode', r.delivery_mode, 'appointment_at', r.appointment_at,
             'valet_id', r.valet_id, 'valet_name', v.full_name,
             'requester_name', r.requester_name, 'requester_phone', r.requester_phone,
             'brand', b.name, 'model', m.name, 'model_year', r.model_year) as x,
           (case r.status when 'pending_approval' then 0 when 'approved' then 1 when 'valet_done' then 2 when 'assigned' then 3 else 4 end,
            r.created_at) as ord
      from expertise.requests r
      join core.cities c on c.id = r.car_city_id
      left join core.districts cd on cd.id = r.car_district_id
      join expertise.dealers d on d.id = r.dealer_id
      join core.cities dc on dc.id = d.city_id
      left join expertise.valets v on v.user_id = r.valet_id
      left join core.brands b on b.id = r.brand_id
      left join core.models m on m.id = r.model_id
     where (p_status is null or r.status::text = p_status) and (p_city is null or r.car_city_id = p_city)
       and (q is null or r.code ilike '%' || q || '%' or r.requester_name ilike '%' || q || '%' or r.owner_name ilike '%' || q || '%'
            or r.plate ilike '%' || q || '%')
     order by 2 limit least(greatest(coalesce(p_limit, 25), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) z;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- Bayi önerisi: önce aracın ilindeki bayiler, sonra diğerleri; az işi olan önde
create or replace function api.admin_suggest_dealers(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_id;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'same_city')::boolean desc, (x ->> 'open_jobs')::int, x ->> 'name') from (
    select jsonb_build_object('id', d.id, 'name', d.name, 'kind', d.kind, 'city', c.name, 'phone', d.phone,
             'same_city', d.city_id = r.car_city_id, 'current', d.id = r.dealer_id,
             'open_jobs', (select count(*) from expertise.requests j where j.dealer_id = d.id
                            and j.status in ('approved', 'assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded'))) as x
      from expertise.dealers d join core.cities c on c.id = d.city_id
     where d.is_active) t), '[]'::jsonb);
end $$;

-- Talebin bayisini değiştir (araç teslim alınmadan önce, yalnızca vale ile teslimde). Ücret değişmez.
create or replace function api.admin_assign_dealer(p_id uuid, p_dealer uuid, p_reason text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; d expertise.dealers; v_old text;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Bayi atama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Değişiklik gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = p_id for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.status not in ('pending_approval', 'approved', 'assigned', 'accepted') then
    raise exception 'Araç teslim alındıktan sonra bayi değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  if r.delivery_mode = 'self' then
    raise exception 'Araç sahibi aracı kendi getiriyor (randevu bu bayiye alındı); bayi değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  select * into d from expertise.dealers where id = p_dealer and is_active;
  if not found then raise exception 'Bayi bulunamadı ya da pasif' using errcode = 'no_data_found'; end if;
  if d.id = r.dealer_id then raise exception 'Talep zaten bu bayide' using errcode = 'invalid_parameter_value'; end if;
  select name into v_old from expertise.dealers where id = r.dealer_id;
  update expertise.requests set dealer_id = d.id, dealer_kind = d.kind where id = r.id;
  perform expertise._event(r.id, r.status, 'Bayi değişti: ' || coalesce(v_old, '-') || ' → ' || d.name || ' (' || trim(p_reason) || ')');
  perform core.write_audit('expertise.assign_dealer', 'requests', r.id::text, to_jsonb(r.dealer_id),
                           jsonb_build_object('dealer_id', d.id, 'reason', trim(p_reason)));
end $$;

-- Hareket geçmişi: kim, ne zaman, ne yaptı + sayılar
create or replace function api.admin_expertise_timeline(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from expertise.requests where id = p_id) then
    raise exception 'Talep bulunamadı' using errcode = 'no_data_found';
  end if;
  return jsonb_build_object(
    'events', coalesce((select jsonb_agg(jsonb_build_object('at', e.at, 'status', e.status, 'note', e.note,
        'lat', e.lat, 'lng', e.lng, 'actor', coalesce(p.full_name, 'Sistem'),
        'actor_role', case when e.actor_id is null then 'system'
                           when exists (select 1 from core.admin_staff s where s.profile_id = e.actor_id) then 'admin'
                           when exists (select 1 from expertise.valets v where v.user_id = e.actor_id) then 'valet'
                           when exists (select 1 from expertise.dealers d where d.user_id = e.actor_id) then 'dealer'
                           else 'member' end) order by e.id)
        from expertise.request_events e left join core.profiles p on p.id = e.actor_id where e.request_id = p_id), '[]'::jsonb),
    'photo_count', (select count(*) from expertise.request_photos where request_id = p_id),
    'report_count', (select count(*) from expertise.reports where request_id = p_id),
    'message_count', (select count(*) from expertise.request_messages where request_id = p_id),
    'complaints', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'target', c.target, 'body', c.body, 'status', c.status,
        'created_at', c.created_at) order by c.created_at) from expertise.complaints c where c.request_id = p_id), '[]'::jsonb));
end $$;

-- ---------- Erişim ----------
revoke execute on function
  api.admin_list_valet_applications(text, smallint, text, int, int), api.admin_activate_valet(uuid, text, text, text),
  api.admin_list_valets(text, text, smallint, int, int, int), api.admin_valet_jobs(uuid, int, int),
  api.admin_list_dealer_applications(text, smallint, text, int, int), api.admin_activate_dealer(uuid, text, text, text),
  api.admin_list_dealers(text, text, boolean, smallint, int, int), api.admin_dealer_jobs(uuid, int, int),
  api.admin_set_dealer_active(uuid, boolean), api.admin_reset_partner_password(uuid, text), api.partner_password_changed(),
  api.admin_expertise_board(text, smallint, text, int, int), api.admin_suggest_dealers(uuid),
  api.admin_assign_dealer(uuid, uuid, text), api.admin_expertise_timeline(uuid)
  from public, anon;
grant execute on function
  api.admin_list_valet_applications(text, smallint, text, int, int), api.admin_activate_valet(uuid, text, text, text),
  api.admin_list_valets(text, text, smallint, int, int, int), api.admin_valet_jobs(uuid, int, int),
  api.admin_list_dealer_applications(text, smallint, text, int, int), api.admin_activate_dealer(uuid, text, text, text),
  api.admin_list_dealers(text, text, boolean, smallint, int, int), api.admin_dealer_jobs(uuid, int, int),
  api.admin_set_dealer_active(uuid, boolean), api.admin_reset_partner_password(uuid, text), api.partner_password_changed(),
  api.admin_expertise_board(text, smallint, text, int, int), api.admin_suggest_dealers(uuid),
  api.admin_assign_dealer(uuid, uuid, text), api.admin_expertise_timeline(uuid)
  to authenticated;
