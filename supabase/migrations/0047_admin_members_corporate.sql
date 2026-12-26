-- 0047 yönetim paneli: üyeler ve kurumsal başvurular (yalnızca OKUMA işlevleri)
-- Tablo ve veriye dokunmaz. Onay/ret/askı yazma işlevleri 0006'da zaten var (api.admin_decide_corporate,
-- api.admin_suspend_corporate, api.admin_reveal_rep_tc).
-- Hepsi aal2 + 'users' alanında en az "görür" ister, anon'a kapalıdır.
--   api.admin_list_members(sekme, ara, limit, offset)   üye listesi (sayaçlı, e-posta ve telefon tam)
--   api.admin_get_member(üye)                           tek üyenin ayrıntısı (cüzdan yalnızca finans raporu yetkilisine)
--   api.admin_list_corporate(durum, ara, limit, offset) kurumsal başvurular (aynı vergi no / T.C. uyarısıyla)
--   api.admin_corporate_files(üye)                      belge yolları (her açılış denetim kaydına yazılır)

-- Yönetici (personel) ve vale/bayi panel hesapları "üye" sayılmaz
create or replace function core._is_member(p_id uuid) returns boolean
language sql stable security definer set search_path = core, expertise, pg_temp as $$
  select not exists (select 1 from core.admin_staff s where s.profile_id = p_id)
     and not exists (select 1 from expertise.partner_logins l where l.user_id = p_id)
$$;
revoke all on function core._is_member(uuid) from public, anon, authenticated;

create or replace function api.admin_list_members(p_tab text default 'all', p_q text default null,
                                                  p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = core, auction, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Üyeleri görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_tab not in ('all', 'individual', 'corporate', 'suspended') then
    raise exception 'Sekme geçersiz' using errcode = 'invalid_parameter_value';
  end if;

  select jsonb_build_object(
    'all', count(*),
    'individual', count(*) filter (where account_type = 'individual'),
    'corporate', count(*) filter (where account_type = 'corporate'),
    'suspended', count(*) filter (where status = 'suspended'))
    into v_counts from core.profiles p where core._is_member(p.id);

  with f as (
    select p.*, cp.company_name, cp.short_name, cp.status as corp_status
      from core.profiles p left join core.corporate_profiles cp on cp.user_id = p.id
     where core._is_member(p.id)
       and (p_tab = 'all'
            or (p_tab = 'individual' and p.account_type = 'individual')
            or (p_tab = 'corporate' and p.account_type = 'corporate')
            or (p_tab = 'suspended' and p.status = 'suspended'))
       and (v_q is null or p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%'
            or p.phone ilike '%' || regexp_replace(v_q, '\s', '', 'g') || '%'
            or cp.company_name ilike '%' || v_q || '%' or cp.short_name ilike '%' || v_q || '%' or cp.tax_no = v_q))
  select (select count(*) from f),
         coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'full_name', x.full_name, 'email', x.email, 'phone', x.phone,
           'phone_verified', x.phone_verified_at is not null, 'account_type', x.account_type, 'status', x.status,
           'created_at', x.created_at, 'company_name', x.company_name, 'short_name', x.short_name, 'corp_status', x.corp_status,
           'city', (select c.name from core.cities c where c.id = x.city_id),
           'listing_count', (select count(*) from auction.listings l where l.owner_id = x.id and l.status <> 'draft')
         ) order by x.created_at desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f order by created_at desc
           limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;

  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_get_member(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = core, auction, expertise, finance, legal, pg_temp as $$
declare p core.profiles; v_wallet jsonb := null; v_corp jsonb := null;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Üyeleri görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = p_id;
  if not found or not core._is_member(p_id) then
    raise exception 'Üye bulunamadı' using errcode = 'no_data_found';
  end if;

  -- Bakiye yalnızca finans raporu yetkisi olanlara görünür
  if core.has_action_any('finance.report.view') then
    select jsonb_build_object('total', coalesce(b.total, 0), 'held', coalesce(b.held, 0), 'available', coalesce(b.available, 0))
      into v_wallet from (select 1) x left join finance.wallet_balances b on b.user_id = p_id;
  end if;

  select jsonb_build_object('status', cp.status, 'company_name', cp.company_name, 'short_name', cp.short_name,
           'tax_office', cp.tax_office, 'tax_no', cp.tax_no, 'rep_name', cp.rep_name,
           'decision_note', cp.decision_note, 'decided_at', cp.decided_at, 'created_at', cp.created_at)
    into v_corp from core.corporate_profiles cp where cp.user_id = p_id;

  return jsonb_build_object(
    'profile', jsonb_build_object('id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
      'phone_verified_at', p.phone_verified_at, 'account_type', p.account_type, 'status', p.status, 'created_at', p.created_at,
      'city', (select c.name from core.cities c where c.id = p.city_id),
      'district', (select d.name from core.districts d where d.id = p.district_id)),
    'corporate', v_corp,
    'wallet', v_wallet,
    'wallet_visible', v_wallet is not null,
    'counts', jsonb_build_object(
      'free_listings', (select count(*) from auction.listings l where l.owner_id = p_id and l.kind = 'free' and l.status <> 'draft'),
      'auction_listings', (select count(*) from auction.listings l where l.owner_id = p_id and l.kind = 'auction' and l.status <> 'draft'),
      'expertise', (select count(*) from expertise.requests r where r.requester_id = p_id),
      'seats', (select count(*) from auction.seats s where s.user_id = p_id)),
    'recent_listings', coalesce((select jsonb_agg(jsonb_build_object('code', t.public_code, 'title', t.title, 'kind', t.kind,
        'status', t.status, 'created_at', t.created_at) order by t.created_at desc)
      from (select l.public_code, l.title, l.kind, l.status, l.created_at from auction.listings l
             where l.owner_id = p_id and l.status <> 'draft' order by l.created_at desc limit 5) t), '[]'::jsonb),
    'legal', coalesce((select jsonb_agg(jsonb_build_object('doc', t.doc_code, 'name', t.name, 'version', t.version,
        'place', t.place, 'accepted_at', t.accepted_at) order by t.accepted_at desc)
      from (select distinct on (a.doc_code) a.doc_code, d.title as name, a.version, a.place, a.accepted_at
              from legal.acceptances a join legal.documents d on d.code = a.doc_code
             where a.user_id = p_id order by a.doc_code, a.accepted_at desc) t), '[]'::jsonb),
    'consents', coalesce((select jsonb_agg(jsonb_build_object('type', t.type, 'version', t.version, 'accepted', t.accepted,
        'accepted_at', t.accepted_at) order by t.accepted_at desc)
      from (select distinct on (c.type) c.type, c.version, c.accepted, c.accepted_at
              from core.consents c where c.user_id = p_id order by c.type, c.accepted_at desc) t), '[]'::jsonb));
end $$;

create or replace function api.admin_list_corporate(p_status text default 'pending', p_q text default null,
                                                    p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Kurumsal başvuruları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status not in ('pending', 'approved', 'rejected', 'suspended') then
    raise exception 'Durum geçersiz' using errcode = 'invalid_parameter_value';
  end if;

  select jsonb_build_object(
    'pending', count(*) filter (where status = 'pending'), 'approved', count(*) filter (where status = 'approved'),
    'rejected', count(*) filter (where status = 'rejected'), 'suspended', count(*) filter (where status = 'suspended'))
    into v_counts from core.corporate_profiles;

  with f as (
    select cp.*, p.email, p.phone, p.phone_verified_at, p.full_name as account_name, p.status as account_status
      from core.corporate_profiles cp join core.profiles p on p.id = cp.user_id
     where cp.status = p_status
       and (v_q is null or cp.company_name ilike '%' || v_q || '%' or cp.short_name ilike '%' || v_q || '%'
            or cp.rep_name ilike '%' || v_q || '%' or cp.tax_no = v_q or p.email ilike '%' || v_q || '%'
            or p.phone ilike '%' || regexp_replace(v_q, '\s', '', 'g') || '%'))
  select (select count(*) from f),
         coalesce(jsonb_agg(jsonb_build_object(
           'user_id', x.user_id, 'company_name', x.company_name, 'short_name', x.short_name, 'tax_office', x.tax_office,
           'tax_no', x.tax_no, 'rep_name', x.rep_name, 'status', x.status, 'decision_note', x.decision_note,
           'decided_at', x.decided_at, 'created_at', x.created_at, 'email', x.email, 'phone', x.phone,
           'phone_verified', x.phone_verified_at is not null, 'account_name', x.account_name, 'account_status', x.account_status,
           'same_tax', coalesce((select jsonb_agg(jsonb_build_object('user_id', o.user_id, 'company_name', o.company_name, 'status', o.status))
                                   from core.corporate_profiles o where o.tax_no = x.tax_no and o.user_id <> x.user_id), '[]'::jsonb),
           'same_rep', coalesce((select jsonb_agg(jsonb_build_object('user_id', o.user_id, 'company_name', o.company_name, 'status', o.status))
                                   from core.corporate_profiles o where o.rep_tc_hash = x.rep_tc_hash and o.user_id <> x.user_id), '[]'::jsonb)
         ) order by (case when p_status = 'pending' then x.created_at end) asc nulls last, x.created_at desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f
           order by (case when p_status = 'pending' then created_at end) asc nulls last, created_at desc
           limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;

  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_corporate_files(p_user uuid) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare c core.corporate_profiles;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Belgeleri görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into c from core.corporate_profiles where user_id = p_user;
  if not found then raise exception 'Başvuru bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('corporate.files_view', 'corporate_profiles', p_user::text, null,
                           jsonb_build_object('company', c.company_name));
  return jsonb_build_array(
    jsonb_build_object('label', 'Vergi levhası', 'path', c.tax_cert_path),
    jsonb_build_object('label', 'EİDS yetki belgesi', 'path', c.eids_auth_path));
end $$;

revoke all on function api.admin_list_members(text, text, integer, integer), api.admin_get_member(uuid),
  api.admin_list_corporate(text, text, integer, integer), api.admin_corporate_files(uuid) from public, anon;
grant execute on function api.admin_list_members(text, text, integer, integer), api.admin_get_member(uuid),
  api.admin_list_corporate(text, text, integer, integer), api.admin_corporate_files(uuid) to authenticated;
