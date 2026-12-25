-- 0037 Finans yönetimi: finans eylemleri, günlük gelir ve para trafiği raporu, güvence bedeli sekmesi,
-- dekont talebi ve yükleme (CEO ister, finans yükler), CEO'nun kendi illerindeki ücret ve güvence raporu, denetim süzgeci.
-- KULLANICI KARARLARI (25 Aralık):
--  * Dekont = finans elemanının yüklediği banka dekontu dosyası (PDF/JPEG/PNG). CEO talep formundan "dekont iste" der,
--    finans "Güvence bedelleri" sekmesinde talep koduna göre yükler, CEO indirir.
--  * Güvence bedeli şirket gelirine karışmaz: "emanet" bakiyesi olarak ayrı izlenir; ücrete sayılan kısım gelire geçer.
--  * Rapor, dekont ve IBAN erişimleri denetim kaydına yazılır; denetim ekranında süzülür.
--  * "Güvence yatırıldı / iade gönderildi / IBAN göster" eylemleri ekspertiz grubundan FİNANS grubuna taşınır
--    (anahtar adı değişir, rollerdeki işaretler kendiliğinden yeni ada geçer, kimse yetki kaybetmez).
--  * CEO'ya yeni eylemler: kendi illerinde ücret ve güvence raporunu görür, dekont ister, dekont indirir.
-- Yaklaşım: eski işlevlerin yetki satırı tanımları okunup DEĞİŞTİRİLİR (beklenen sayıda bulunmazsa migration durur).

-- ============================================================ 1) Eylemler
update core.permission_actions set key = 'finance.guarantee.received', area = 'finance', grp = 'Güvence bedelleri',
       label = '"Güvence yatırıldı" işaretler', min_level = 'edit', sort = 20
 where key = 'expertise.guarantee.received';
update core.permission_actions set key = 'finance.guarantee.refund_done', area = 'finance', grp = 'Güvence bedelleri',
       label = '"Güvence iadesi gönderildi" işaretler', min_level = 'edit', sort = 30
 where key = 'expertise.guarantee.refund_done';
update core.permission_actions set key = 'finance.guarantee.reveal_iban', area = 'finance', grp = 'Güvence bedelleri',
       label = 'Araç sahibinin iade IBAN''ını görür (kayda geçer)', min_level = 'edit', sort = 35
 where key = 'expertise.guarantee.reveal_iban';

insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.report.view',      'finance',   'Raporlar',            'Günlük gelir ve para trafiği raporunu görür',                                  'view',    false, 10),
  ('finance.report.export',    'finance',   'Raporlar',            'Raporu CSV olarak indirir',                                                   'view',    false, 20),
  ('finance.guarantee.list',   'finance',   'Güvence bedelleri',   'Güvence bedelleri sekmesini görür (bekleyenler, iade bekleyenler, dekont talepleri)', 'view', true, 10),
  ('finance.receipt.upload',   'finance',   'Güvence bedelleri',   'Dekont yükler, dekont talebini reddeder',                                      'edit',    true,  40),
  ('finance.audit.view',       'finance',   'Denetim',             'Finans denetim kaydını görür ve süzer',                                        'view',    false, 10),
  ('finance.wallet.adjust',    'finance',   'Cüzdan',              'Üye cüzdan bakiyesini elle düzeltir (açıklama zorunlu)',                        'approve', false, 10),
  ('expertise.finance.view',   'expertise', 'Finans',              'Kendi illerindeki ekspertiz ücret ve güvence bedeli raporunu görür',            'view',    true,  10),
  ('expertise.receipt.request','expertise', 'Finans',              'Güvence bedeli dekontu ister',                                                 'edit',    true,  20),
  ('expertise.receipt.download','expertise','Finans',              'Yüklenen dekontları indirir',                                                  'view',    true,  30);

-- Finans alanında eski seviyesi olan roller, o seviyenin kapsadığı eylemleri alır (kimse yetki kaybetmez)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key
  from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where rp.area = 'finance'
on conflict do nothing;

-- ============================================================ 2) Dekont tabloları
create table finance.receipts (
  id           uuid primary key default gen_random_uuid(),
  request_id   uuid not null references expertise.requests(id),
  kind         text not null check (kind in ('guarantee_in', 'guarantee_refund')),
  status       text not null default 'requested' check (status in ('requested', 'uploaded', 'declined')),
  requested_by uuid references core.profiles(id),
  requested_at timestamptz,
  request_note text,
  decline_note text,
  declined_by  uuid references core.profiles(id),
  declined_at  timestamptz,
  uploaded_by  uuid references core.profiles(id),
  uploaded_at  timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (request_id, kind)
);
create trigger finance_receipts_touch before update on finance.receipts
  for each row execute function core.touch_updated_at();
alter table finance.receipts enable row level security;
revoke all on finance.receipts from public, anon, authenticated;

-- Her yükleme ayrı kayıt: yenisi yüklenince eskisi silinmez (silinmez ve değiştirilemez)
create table finance.receipt_files (
  id          uuid primary key default gen_random_uuid(),
  receipt_id  uuid not null references finance.receipts(id),
  file_path   text not null unique,
  file_name   text not null,
  file_size   integer,
  note        text,
  uploaded_by uuid references core.profiles(id),
  uploaded_at timestamptz not null default now()
);
create index receipt_files_receipt_idx on finance.receipt_files (receipt_id, uploaded_at desc);
create trigger receipt_files_append_only before update or delete on finance.receipt_files
  for each row execute function core.prevent_mutation();
alter table finance.receipt_files enable row level security;
revoke all on finance.receipt_files from public, anon, authenticated;

-- ============================================================ 3) Storage: özel dekont kovası
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('finance-receipts', 'finance-receipts', false, 10485760, array['image/jpeg', 'image/png', 'application/pdf'])
on conflict (id) do nothing;

create or replace function finance._can_upload_receipt(p_folder text) returns boolean
language plpgsql stable security definer set search_path = finance, expertise, core, pg_temp as $$
declare v_id uuid; v_city smallint;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select car_city_id into v_city from expertise.requests where id = v_id;
  if not found then return false; end if;
  return core.has_action('finance.receipt.upload', v_city);
end $$;

create or replace function finance._can_read_receipt(p_folder text) returns boolean
language plpgsql stable security definer set search_path = finance, expertise, core, pg_temp as $$
declare v_id uuid; v_city smallint;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select car_city_id into v_city from expertise.requests where id = v_id;
  if not found then return false; end if;
  if core.has_action('finance.receipt.upload', v_city) or core.has_action('finance.guarantee.list', v_city) then return true; end if;
  return core.has_action('expertise.receipt.download', v_city)
     and exists (select 1 from finance.receipts x where x.request_id = v_id and x.status = 'uploaded');
end $$;
revoke all on function finance._can_upload_receipt(text), finance._can_read_receipt(text) from public, anon;
grant execute on function finance._can_upload_receipt(text), finance._can_read_receipt(text) to authenticated;

create policy finance_receipts_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'finance-receipts' and finance._can_upload_receipt((storage.foldername(name))[1]));
create policy finance_receipts_select on storage.objects for select to authenticated
  using (bucket_id = 'finance-receipts' and finance._can_read_receipt((storage.foldername(name))[1]));

-- Liste satırı için dekont özeti (iç işlev)
create or replace function finance._receipt_json(p finance.receipts) returns jsonb
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select case when p.id is null then null else jsonb_build_object(
    'id', p.id, 'kind', p.kind, 'status', p.status,
    'requested_by', (select coalesce(x.full_name, 'Yönetici') from core.profiles x where x.id = p.requested_by),
    'requested_at', p.requested_at, 'request_note', p.request_note,
    'decline_note', p.decline_note, 'declined_at', p.declined_at,
    'uploaded_at', p.uploaded_at,
    'uploaded_by', (select coalesce(x.full_name, 'Yönetici') from core.profiles x where x.id = p.uploaded_by),
    'file_name', (select f.file_name from finance.receipt_files f where f.receipt_id = p.id order by f.uploaded_at desc limit 1)) end
$$;
revoke all on function finance._receipt_json(finance.receipts) from public, anon, authenticated;

-- ============================================================ 4) Eski işlevlerin yetki satırları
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
  perform pg_temp.patch_fn('api.admin_set_guarantee_received(uuid,boolean,text)',
    $s$(core.has_permission('finance', 'edit') or core.has_action('expertise.guarantee.received', expertise._req_city(p_request)))$s$,
    $s$core.has_action('finance.guarantee.received', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.admin_guarantee_refund_done(uuid,text)',
    $s$(core.has_permission('finance', 'edit') or core.has_action('expertise.guarantee.refund_done', expertise._req_city(p_request)))$s$,
    $s$core.has_action('finance.guarantee.refund_done', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.admin_reveal_guarantee_iban(uuid,text)',
    $s$(core.has_permission('finance', 'edit') or core.has_action('expertise.guarantee.reveal_iban', expertise._req_city(p_request)))$s$,
    $s$core.has_action('finance.guarantee.reveal_iban', expertise._req_city(p_request))$s$);
  -- IBAN görüntüleme denetim kaydına da yazılır (kim, hangi talep, gerekçe); IBAN'ın kendisi kayda girmez
  perform pg_temp.patch_fn('api.admin_reveal_guarantee_iban(uuid,text)',
    $s$values (auth.uid(), null, 'expertise.guarantee.iban', trim(p_reason));$s$,
    $s$values (auth.uid(), null, 'expertise.guarantee.iban', trim(p_reason));
  perform core.write_audit('finance.guarantee.iban_viewed', 'requests', p_request::text, null, jsonb_build_object('reason', trim(p_reason)));$s$);
  perform pg_temp.patch_fn('api.admin_adjust_wallet(uuid,numeric,text,text)',
    $s$core.has_permission('finance', 'approve')$s$, $s$core.has_action_any('finance.wallet.adjust')$s$);
  perform pg_temp.patch_fn('api.finance_reconcile()',
    $s$core.has_permission('finance', 'view')$s$, $s$core.has_action_any('finance.report.view')$s$);
end
$patch$;

-- ============================================================ 5) Rol kaydı: finans de eylem tabanlı
create or replace function api.admin_save_role_v2(p_id uuid, p_name text, p_description text, p_perms jsonb, p_actions text[]) returns uuid
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id uuid; v_area text; v_lvl core.permission_level; v_has_view boolean; v_bad text;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select string_agg(x, ', ') into v_bad from unnest(coalesce(p_actions, '{}'::text[])) x
   where x not in (select key from core.permission_actions where is_active);
  if v_bad is not null then
    raise exception 'Geçersiz eylem: %', v_bad using errcode = 'invalid_parameter_value';
  end if;
  v_id := api.admin_save_role(p_id, p_name, p_description, coalesce(p_perms, '{}'::jsonb) - 'expertise' - 'dealer' - 'finance');
  delete from core.admin_role_actions where role_id = v_id;
  insert into core.admin_role_actions (role_id, action_key)
    select v_id, x from unnest(coalesce(p_actions, '{}'::text[])) x group by x;
  for v_area in select unnest(array['expertise', 'dealer', 'finance']) loop
    v_has_view := coalesce(p_perms ->> v_area, '') in ('view', 'edit', 'approve');
    select max(a.min_level) into v_lvl from core.permission_actions a
      join core.admin_role_actions ra on ra.action_key = a.key and ra.role_id = v_id where a.area::text = v_area;
    if v_lvl is null and v_has_view then v_lvl := 'view'; end if;
    if v_lvl is not null then
      insert into core.admin_role_permissions (role_id, area, level) values (v_id, v_area::core.permission_area, v_lvl)
        on conflict (role_id, area) do update set level = excluded.level;
    end if;
  end loop;
  perform core.write_audit('role.actions', 'admin_roles', v_id::text, null, jsonb_build_object('actions', to_jsonb(p_actions), 'permissions', p_perms));
  return v_id;
end $$;

-- ============================================================ 6) CEO: dekont iste
create or replace function api.request_guarantee_receipt(p_request uuid, p_kind text default 'guarantee_in', p_note text default null) returns uuid
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare r expertise.requests; g expertise.guarantees; x finance.receipts; v_id uuid;
begin
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if not core.has_action('expertise.receipt.request', r.car_city_id) then
    raise exception 'Dekont isteme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('guarantee_in', 'guarantee_refund') then
    raise exception 'Geçersiz dekont türü' using errcode = 'invalid_parameter_value';
  end if;
  select * into g from expertise.guarantees where request_id = p_request;
  if not found then raise exception 'Bu talepte güvence bedeli yok' using errcode = 'no_data_found'; end if;
  if p_kind = 'guarantee_refund' and g.status not in ('refund_due', 'refunded') then
    raise exception 'İade dekontu yalnızca iade bekleyen ya da iade edilmiş güvencede istenebilir' using errcode = 'invalid_parameter_value';
  end if;
  select * into x from finance.receipts where request_id = p_request and kind = p_kind for update;
  if found and x.status = 'uploaded' then
    return x.id;                                   -- dekont zaten yüklü
  elsif found and x.status = 'requested' then
    update finance.receipts set request_note = coalesce(nullif(trim(p_note), ''), request_note) where id = x.id;
    return x.id;                                   -- aynı talep tekrar gelirse yeni kayıt açılmaz
  elsif found then
    update finance.receipts set status = 'requested', requested_by = auth.uid(), requested_at = now(),
           request_note = nullif(trim(p_note), ''), decline_note = null, declined_by = null, declined_at = null
     where id = x.id;
    v_id := x.id;
  else
    insert into finance.receipts (request_id, kind, status, requested_by, requested_at, request_note)
    values (p_request, p_kind, 'requested', auth.uid(), now(), nullif(trim(p_note), '')) returning id into v_id;
  end if;
  perform core.write_audit('finance.receipt.requested', 'requests', p_request::text, null,
    jsonb_build_object('code', r.code, 'kind', p_kind, 'city', r.car_city_id, 'receipt', v_id));
  return v_id;
end $$;

-- Bir talebin dekont durumu (talep ayrıntısında gösterilir)
create or replace function api.get_guarantee_receipt_state(p_request uuid) returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare r expertise.requests; g expertise.guarantees;
begin
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if not (core.can_view_city(r.car_city_id)
          and (core.has_action('expertise.receipt.request', r.car_city_id) or core.has_action('expertise.receipt.download', r.car_city_id)
               or core.has_action('finance.receipt.upload', r.car_city_id) or core.has_action('finance.guarantee.list', r.car_city_id))) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into g from expertise.guarantees where request_id = p_request;
  return jsonb_build_object(
    'guarantee', case when g.id is null then null else jsonb_build_object('status', g.status, 'amount', g.amount) end,
    'in',     (select finance._receipt_json(x) from finance.receipts x where x.request_id = p_request and x.kind = 'guarantee_in'),
    'refund', (select finance._receipt_json(x) from finance.receipts x where x.request_id = p_request and x.kind = 'guarantee_refund'),
    'can_request', g.id is not null and core.has_action('expertise.receipt.request', r.car_city_id),
    'can_download', core.has_action('expertise.receipt.download', r.car_city_id) or core.has_action('finance.receipt.upload', r.car_city_id));
end $$;

-- Yüklü dekontun dosya yolu; her istek denetim kaydına yazılır
create or replace function api.get_receipt_file(p_request uuid, p_kind text default 'guarantee_in') returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare r expertise.requests; x finance.receipts; f finance.receipt_files;
begin
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if not (core.has_action('expertise.receipt.download', r.car_city_id) or core.has_action('finance.receipt.upload', r.car_city_id)
          or core.has_action('finance.guarantee.list', r.car_city_id)) then
    raise exception 'Dekont indirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into x from finance.receipts where request_id = p_request and kind = p_kind and status = 'uploaded';
  if not found then raise exception 'Bu talep için yüklenmiş dekont yok' using errcode = 'no_data_found'; end if;
  select * into f from finance.receipt_files where receipt_id = x.id order by uploaded_at desc limit 1;
  perform core.write_audit('finance.receipt.downloaded', 'requests', p_request::text, null,
    jsonb_build_object('code', r.code, 'kind', p_kind, 'file', f.file_name, 'city', r.car_city_id));
  return jsonb_build_object('path', f.file_path, 'name', f.file_name);
end $$;

-- ============================================================ 7) Finans: dekont yükle / reddet
create or replace function api.finance_attach_receipt(p_request uuid, p_kind text, p_path text, p_name text,
                                                     p_size integer default null, p_note text default null) returns uuid
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare r expertise.requests; g expertise.guarantees; v_id uuid; v_name text := left(trim(coalesce(p_name, '')), 150);
begin
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if not core.has_action('finance.receipt.upload', r.car_city_id) then
    raise exception 'Dekont yükleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('guarantee_in', 'guarantee_refund') then
    raise exception 'Geçersiz dekont türü' using errcode = 'invalid_parameter_value';
  end if;
  select * into g from expertise.guarantees where request_id = p_request;
  if not found then raise exception 'Bu talepte güvence bedeli yok' using errcode = 'no_data_found'; end if;
  if p_kind = 'guarantee_refund' and g.status not in ('refund_due', 'refunded') then
    raise exception 'İade dekontu yalnızca iade bekleyen ya da iade edilmiş güvencede yüklenebilir' using errcode = 'invalid_parameter_value';
  end if;
  if v_name = '' then raise exception 'Dosya adı zorunlu' using errcode = 'invalid_parameter_value'; end if;
  if p_path is null or p_path not like p_request::text || '/%' or p_path like '%..%' or length(p_path) > 300 then
    raise exception 'Dosya yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'finance-receipts' and o.name = p_path) then
    raise exception 'Dosya bulunamadı; yeniden yükle' using errcode = 'no_data_found';
  end if;
  insert into finance.receipts (request_id, kind, status, uploaded_by, uploaded_at)
  values (p_request, p_kind, 'uploaded', auth.uid(), now())
  on conflict (request_id, kind) do update set status = 'uploaded', uploaded_by = auth.uid(), uploaded_at = now(),
         decline_note = null, declined_by = null, declined_at = null
  returning id into v_id;
  insert into finance.receipt_files (receipt_id, file_path, file_name, file_size, note, uploaded_by)
  values (v_id, p_path, v_name, p_size, nullif(trim(p_note), ''), auth.uid());
  perform core.write_audit('finance.receipt.uploaded', 'requests', p_request::text, null,
    jsonb_build_object('code', r.code, 'kind', p_kind, 'file', v_name, 'city', r.car_city_id, 'receipt', v_id));
  return v_id;
end $$;

create or replace function api.finance_decline_receipt(p_receipt uuid, p_reason text) returns void
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare x finance.receipts; r expertise.requests;
begin
  select * into x from finance.receipts where id = p_receipt for update;
  if not found then raise exception 'Dekont talebi bulunamadı' using errcode = 'no_data_found'; end if;
  select * into r from expertise.requests where id = x.request_id;
  if not core.has_action('finance.receipt.upload', r.car_city_id) then
    raise exception 'Dekont talebini yanıtlama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if x.status <> 'requested' then
    raise exception 'Yalnızca bekleyen dekont talebi reddedilebilir' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update finance.receipts set status = 'declined', decline_note = trim(p_reason), declined_by = auth.uid(), declined_at = now() where id = x.id;
  perform core.write_audit('finance.receipt.declined', 'requests', r.id::text, null,
    jsonb_build_object('code', r.code, 'kind', x.kind, 'reason', trim(p_reason), 'city', r.car_city_id));
end $$;

-- ============================================================ 8) Finans: güvence bedelleri sekmesi
create or replace function api.finance_guarantees(p_tab text default 'receipt_requested', p_q text default null,
                                                 p_city smallint default null, p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total integer; v_items jsonb;
begin
  if not core.has_action_any('finance.guarantee.list') then
    raise exception 'Güvence bedelleri sekmesini görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_tab not in ('receipt_requested', 'awaiting', 'received', 'refund_due', 'refunded', 'retained', 'all') then
    raise exception 'Geçersiz sekme' using errcode = 'invalid_parameter_value';
  end if;

  with base as (
    select r.id as request_id, r.code, r.status::text as req_status, r.car_city_id, c.name as car_city,
           r.owner_name, r.owner_phone, r.requester_name, r.requester_phone, r.created_at as req_created, r.total_price,
           g.amount, g.status as g_status, g.received_at, g.received_note, g.refund_done_at, g.refund_note, g.settled_at, g.settled_outcome,
           g.disputed, (g.refund_iban_enc is not null) as has_iban, g.updated_at as g_updated,
           ri as rin, rf as rrf
      from expertise.guarantees g
      join expertise.requests r on r.id = g.request_id
      join core.cities c on c.id = r.car_city_id
      left join finance.receipts ri on ri.request_id = r.id and ri.kind = 'guarantee_in'
      left join finance.receipts rf on rf.request_id = r.id and rf.kind = 'guarantee_refund'
     where core.can_view_city(r.car_city_id)
       and (p_city is null or r.car_city_id = p_city)
       and (v_q is null or r.code ilike '%' || v_q || '%' or r.owner_name ilike '%' || v_q || '%' or r.requester_name ilike '%' || v_q || '%')
  ), tabbed as (
    select b.*, (b.rin).status as in_status, (b.rrf).status as rf_status from base b
  )
  select jsonb_build_object(
      'receipt_requested', count(*) filter (where in_status = 'requested' or rf_status = 'requested'),
      'awaiting', count(*) filter (where g_status = 'awaiting' and req_status <> 'cancelled'),
      'received', count(*) filter (where g_status = 'received'),
      'refund_due', count(*) filter (where g_status = 'refund_due'),
      'refunded', count(*) filter (where g_status = 'refunded'),
      'retained', count(*) filter (where g_status = 'retained'),
      'all', count(*)),
    count(*) filter (where case p_tab
        when 'receipt_requested' then in_status = 'requested' or rf_status = 'requested'
        when 'awaiting' then g_status = 'awaiting' and req_status <> 'cancelled'
        when 'received' then g_status = 'received' when 'refund_due' then g_status = 'refund_due'
        when 'refunded' then g_status = 'refunded' when 'retained' then g_status = 'retained' else true end)
    into v_counts, v_total from tabbed;

  with base as (
    select r.id as request_id, r.code, r.status::text as req_status, r.car_city_id, c.name as car_city,
           r.owner_name, r.owner_phone, r.requester_name, r.requester_phone, r.created_at as req_created, r.total_price,
           g.amount, g.status as g_status, g.received_at, g.received_note, g.refund_done_at, g.refund_note, g.settled_at, g.settled_outcome,
           g.disputed, (g.refund_iban_enc is not null) as has_iban, g.updated_at as g_updated,
           ri as rin, rf as rrf
      from expertise.guarantees g
      join expertise.requests r on r.id = g.request_id
      join core.cities c on c.id = r.car_city_id
      left join finance.receipts ri on ri.request_id = r.id and ri.kind = 'guarantee_in'
      left join finance.receipts rf on rf.request_id = r.id and rf.kind = 'guarantee_refund'
     where core.can_view_city(r.car_city_id)
       and (p_city is null or r.car_city_id = p_city)
       and (v_q is null or r.code ilike '%' || v_q || '%' or r.owner_name ilike '%' || v_q || '%' or r.requester_name ilike '%' || v_q || '%')
  ), pick as (
    select b.*, (b.rin).status as in_status, (b.rrf).status as rf_status,
           coalesce((b.rin).requested_at, (b.rrf).requested_at) as asked_at
      from base b
     where case p_tab
        when 'receipt_requested' then (b.rin).status = 'requested' or (b.rrf).status = 'requested'
        when 'awaiting' then b.g_status = 'awaiting' and b.req_status <> 'cancelled'
        when 'received' then b.g_status = 'received' when 'refund_due' then b.g_status = 'refund_due'
        when 'refunded' then b.g_status = 'refunded' when 'retained' then b.g_status = 'retained' else true end
     order by case when p_tab in ('receipt_requested', 'awaiting', 'refund_due') then 0 else 1 end,
              case when p_tab = 'receipt_requested' then coalesce((b.rin).requested_at, (b.rrf).requested_at) end asc nulls last,
              case when p_tab in ('awaiting', 'refund_due') then b.req_created end asc,
              b.g_updated desc
     limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'request_id', p.request_id, 'code', p.code, 'request_status', p.req_status, 'city_id', p.car_city_id, 'city', p.car_city,
      'owner_name', p.owner_name, 'owner_phone', p.owner_phone, 'requester_name', p.requester_name, 'requester_phone', p.requester_phone,
      'created_at', p.req_created, 'fee', p.total_price,
      'amount', p.amount, 'status', p.g_status, 'received_at', p.received_at, 'received_note', p.received_note,
      'refund_done_at', p.refund_done_at, 'refund_note', p.refund_note, 'settled_at', p.settled_at, 'outcome', p.settled_outcome,
      'disputed', p.disputed, 'has_iban', p.has_iban,
      'receipt_in', finance._receipt_json(p.rin), 'receipt_refund', finance._receipt_json(p.rrf),
      'can_mark_received', core.has_action('finance.guarantee.received', p.car_city_id),
      'can_mark_refund', core.has_action('finance.guarantee.refund_done', p.car_city_id),
      'can_iban', core.has_action('finance.guarantee.reveal_iban', p.car_city_id),
      'can_upload', core.has_action('finance.receipt.upload', p.car_city_id))
      order by p.asked_at asc nulls last, p.g_updated desc), '[]'::jsonb)
    into v_items from pick p;

  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- ============================================================ 9) Finans: günlük gelir ve para trafiği
create or replace function api.finance_daily_report(p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare v_rev uuid; v_clr uuid; v_t0 timestamptz; v_t1 timestamptz; v_days jsonb; v_totals jsonb; v_bal jsonb; v_city jsonb;
begin
  if not core.has_action_any('finance.report.view') then
    raise exception 'Finans raporunu görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'Tarih aralığı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_to - p_from > 92 then
    raise exception 'En çok 93 günlük aralık seçilebilir' using errcode = 'invalid_parameter_value';
  end if;
  v_rev := finance.system_account('company_revenue');
  v_clr := finance.system_account('provider_clearing');
  v_t0 := p_from::timestamp at time zone 'Europe/Istanbul';
  v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul';

  with d as (select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g),
  led as (
    select (j.created_at at time zone 'Europe/Istanbul')::date as day, j.type, p.amount
      from finance.journals j join finance.postings p on p.journal_id = j.id and p.account_id = v_rev
     where j.created_at >= v_t0 and j.created_at < v_t1),
  piv as (
    select day,
           coalesce(sum(amount) filter (where type = 'listing_fee'), 0) as listing_fee,
           coalesce(sum(amount) filter (where type = 'premium_fee'), 0) as premium_fee,
           coalesce(sum(amount) filter (where type = 'package_fee'), 0) as package_fee,
           coalesce(sum(amount) filter (where type = 'expertise_fee'), 0) as expertise_fee,
           coalesce(sum(amount) filter (where type = 'capture'), 0) as module_fee,
           coalesce(sum(amount) filter (where type = 'refund'), 0) as refunds,
           coalesce(sum(amount) filter (where type = 'adjustment'), 0) as adjustments,
           coalesce(sum(amount), 0) as ledger_net
      from led group by day),
  tu as (
    select (j.created_at at time zone 'Europe/Istanbul')::date as day, sum(p.amount) as amt, count(distinct j.id) as n
      from finance.journals j join finance.postings p on p.journal_id = j.id
      join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
     where j.type = 'topup' and j.created_at >= v_t0 and j.created_at < v_t1 group by 1),
  gr as (select (g.received_at at time zone 'Europe/Istanbul')::date as day, sum(g.amount) as amt, count(*) as n
           from expertise.guarantees g where g.received_at >= v_t0 and g.received_at < v_t1 group by 1),
  gf as (select (g.refund_done_at at time zone 'Europe/Istanbul')::date as day, sum(g.amount) as amt, count(*) as n
           from expertise.guarantees g where g.refund_done_at >= v_t0 and g.refund_done_at < v_t1 group by 1),
  gt as (select (g.settled_at at time zone 'Europe/Istanbul')::date as day, sum(g.amount) as amt, count(*) as n
           from expertise.guarantees g where g.status = 'retained' and g.settled_at >= v_t0 and g.settled_at < v_t1 group by 1),
  rows as (
    select d.day,
           coalesce(piv.listing_fee, 0) as listing_fee, coalesce(piv.premium_fee, 0) as premium_fee,
           coalesce(piv.package_fee, 0) as package_fee, coalesce(piv.expertise_fee, 0) as expertise_fee,
           coalesce(piv.module_fee, 0) as module_fee, coalesce(piv.refunds, 0) as refunds,
           coalesce(piv.adjustments, 0) as adjustments, coalesce(piv.ledger_net, 0) as ledger_net,
           coalesce(tu.amt, 0) as topup_amount, coalesce(tu.n, 0) as topup_count,
           coalesce(gr.amt, 0) as g_received, coalesce(gr.n, 0) as g_received_n,
           coalesce(gf.amt, 0) as g_refunded, coalesce(gf.n, 0) as g_refunded_n,
           coalesce(gt.amt, 0) as g_retained, coalesce(gt.n, 0) as g_retained_n,
           coalesce(piv.ledger_net, 0) + coalesce(gt.amt, 0) as total_net
      from d left join piv on piv.day = d.day left join tu on tu.day = d.day
      left join gr on gr.day = d.day left join gf on gf.day = d.day left join gt on gt.day = d.day)
  select (select jsonb_agg(to_jsonb(x) order by x.day desc) from rows x),
         (select jsonb_build_object(
            'listing_fee', sum(listing_fee), 'premium_fee', sum(premium_fee), 'package_fee', sum(package_fee),
            'expertise_fee', sum(expertise_fee), 'module_fee', sum(module_fee), 'refunds', sum(refunds), 'adjustments', sum(adjustments),
            'ledger_net', sum(ledger_net), 'topup_amount', sum(topup_amount), 'topup_count', sum(topup_count),
            'g_received', sum(g_received), 'g_received_n', sum(g_received_n), 'g_refunded', sum(g_refunded), 'g_refunded_n', sum(g_refunded_n),
            'g_retained', sum(g_retained), 'g_retained_n', sum(g_retained_n), 'total_net', sum(total_net)) from rows)
    into v_days, v_totals;

  select coalesce(jsonb_agg(jsonb_build_object('city_id', c.id, 'city', c.name, 'fee', u.fee, 'g_received', u.g_rec,
                                               'g_refunded', u.g_ref, 'g_retained', u.g_ret) order by u.fee desc, c.name), '[]'::jsonb)
    into v_city
    from (
      select x.city, sum(x.fee) as fee, sum(x.g_rec) as g_rec, sum(x.g_ref) as g_ref, sum(x.g_ret) as g_ret
        from (
          select r.car_city_id as city, p.amount as fee, 0::numeric as g_rec, 0::numeric as g_ref, 0::numeric as g_ret
            from finance.journals j join finance.postings p on p.journal_id = j.id and p.account_id = v_rev
            join expertise.requests r on r.id::text = j.ref_id
           where j.ref_kind = 'expertise_request' and j.type in ('expertise_fee', 'refund') and j.created_at >= v_t0 and j.created_at < v_t1
          union all
          select r.car_city_id, 0, g.amount, 0, 0 from expertise.guarantees g join expertise.requests r on r.id = g.request_id
           where g.received_at >= v_t0 and g.received_at < v_t1
          union all
          select r.car_city_id, 0, 0, g.amount, 0 from expertise.guarantees g join expertise.requests r on r.id = g.request_id
           where g.refund_done_at >= v_t0 and g.refund_done_at < v_t1
          union all
          select r.car_city_id, 0, 0, 0, g.amount from expertise.guarantees g join expertise.requests r on r.id = g.request_id
           where g.status = 'retained' and g.settled_at >= v_t0 and g.settled_at < v_t1
        ) x group by x.city) u
    join core.cities c on c.id = u.city;

  v_bal := jsonb_build_object(
    'wallets_available', coalesce((select sum(p.amount) from finance.postings p join finance.accounts a on a.id = p.account_id
                                    where a.kind = 'wallet' and p.bucket = 'available'), 0),
    'wallets_held', coalesce((select sum(p.amount) from finance.postings p join finance.accounts a on a.id = p.account_id
                               where a.kind = 'wallet' and p.bucket = 'held'), 0),
    'company_revenue', coalesce((select sum(amount) from finance.postings where account_id = v_rev), 0),
    'provider_clearing', coalesce((select sum(amount) from finance.postings where account_id = v_clr), 0),
    'guarantee_escrow', coalesce((select sum(amount) from expertise.guarantees where status in ('received', 'refund_due')), 0),
    'guarantee_awaiting', coalesce((select sum(amount) from expertise.guarantees where status = 'awaiting'), 0),
    'guarantee_awaiting_n', (select count(*) from expertise.guarantees where status = 'awaiting'),
    'reconcile_problems', (select count(*) from finance.reconcile()));

  perform core.write_audit('finance.report.view', 'finance', null, null, jsonb_build_object('from', p_from, 'to', p_to));
  return jsonb_build_object('from', p_from, 'to', p_to, 'days', coalesce(v_days, '[]'::jsonb), 'totals', v_totals,
                            'balances', v_bal, 'by_city', v_city);
end $$;

-- Gün gün ayrıntı: tek tek defter işlemleri
create or replace function api.finance_journals(p_from date, p_to date, p_type text default null, p_q text default null,
                                               p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, expertise, auction, core, pg_temp as $$
declare v_rev uuid; v_t0 timestamptz; v_t1 timestamptz; v_q text := nullif(trim(p_q), ''); v_total integer; v_items jsonb;
begin
  if not core.has_action_any('finance.report.view') then
    raise exception 'Finans raporunu görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'Tarih aralığı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  v_rev := finance.system_account('company_revenue');
  v_t0 := p_from::timestamp at time zone 'Europe/Istanbul';
  v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul';

  with b as (
    select j.id, j.seq, j.created_at, j.type, j.description, j.ref_kind, j.ref_id,
           coalesce((select sum(p.amount) from finance.postings p where p.journal_id = j.id and p.amount > 0), 0) as moved,
           coalesce((select sum(p.amount) from finance.postings p where p.journal_id = j.id and p.account_id = v_rev), 0) as company_effect,
           (select pr.full_name from finance.postings p join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
              join core.profiles pr on pr.id = a.owner_id where p.journal_id = j.id limit 1) as wallet_name,
           case j.ref_kind
             when 'expertise_request' then (select r.code from expertise.requests r where r.id::text = j.ref_id)
             when 'listing' then (select l.public_code from auction.listings l where l.id::text = j.ref_id)
           end as code
      from finance.journals j
     where j.created_at >= v_t0 and j.created_at < v_t1 and (p_type is null or j.type = p_type)
  ), f as (
    select * from b where v_q is null or code ilike '%' || v_q || '%' or wallet_name ilike '%' || v_q || '%' or description ilike '%' || v_q || '%'
  )
  select (select count(*) from f),
         coalesce((select jsonb_agg(to_jsonb(x) order by x.seq desc)
                     from (select * from f order by seq desc limit least(greatest(coalesce(p_limit, 50), 1), 200)
                                  offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)
    into v_total, v_items;
  return jsonb_build_object('total', v_total, 'items', v_items);
end $$;

-- CSV indirme kaydı (dosya tarayıcıda hazırlanır; her indirme denetim kaydına yazılır)
create or replace function api.finance_log_export(p_what text, p_from date, p_to date, p_rows integer default null) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
begin
  if p_what not in ('daily', 'journals', 'guarantees', 'expertise_report') then
    raise exception 'Geçersiz rapor türü' using errcode = 'invalid_parameter_value';
  end if;
  if not (core.has_action_any('finance.report.export') or (p_what = 'expertise_report' and core.has_action_any('expertise.finance.view'))) then
    raise exception 'Rapor indirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  perform core.write_audit('finance.report.exported', 'finance', null, null,
    jsonb_build_object('what', p_what, 'from', p_from, 'to', p_to, 'rows', p_rows));
end $$;

-- ============================================================ 10) CEO: kendi illerinde ekspertiz ücret ve güvence raporu
create or replace function api.expertise_finance_report(p_from date, p_to date, p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare v_rev uuid; v_t0 timestamptz; v_t1 timestamptz; v_days jsonb; v_totals jsonb; v_total integer; v_items jsonb;
begin
  if not core.has_action_any('expertise.finance.view') then
    raise exception 'Ücret ve güvence raporunu görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'Tarih aralığı geçersiz (en çok 93 gün)' using errcode = 'invalid_parameter_value';
  end if;
  v_rev := finance.system_account('company_revenue');
  v_t0 := p_from::timestamp at time zone 'Europe/Istanbul';
  v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul';

  with ev as materialized (
    select (j.created_at at time zone 'Europe/Istanbul')::date as day, r.id as request_id,
           case when j.type = 'expertise_fee' then p.amount else 0::numeric end as fee,
           case when j.type = 'expertise_fee' then 1 else 0 end as fee_n,
           case when j.type = 'refund' then -p.amount else 0::numeric end as refund,
           0::numeric as g_rec, 0 as g_rec_n, 0::numeric as g_ref, 0 as g_ref_n, 0::numeric as g_ret, 0 as g_ret_n
      from finance.journals j join finance.postings p on p.journal_id = j.id and p.account_id = v_rev
      join expertise.requests r on r.id::text = j.ref_id
     where j.ref_kind = 'expertise_request' and j.type in ('expertise_fee', 'refund')
       and j.created_at >= v_t0 and j.created_at < v_t1 and core.has_action('expertise.finance.view', r.car_city_id)
    union all
    select (g.received_at at time zone 'Europe/Istanbul')::date, r.id, 0, 0, 0, g.amount, 1, 0::numeric, 0, 0::numeric, 0
      from expertise.guarantees g join expertise.requests r on r.id = g.request_id
     where g.received_at >= v_t0 and g.received_at < v_t1 and core.has_action('expertise.finance.view', r.car_city_id)
    union all
    select (g.refund_done_at at time zone 'Europe/Istanbul')::date, r.id, 0, 0, 0, 0::numeric, 0, g.amount, 1, 0::numeric, 0
      from expertise.guarantees g join expertise.requests r on r.id = g.request_id
     where g.refund_done_at >= v_t0 and g.refund_done_at < v_t1 and core.has_action('expertise.finance.view', r.car_city_id)
    union all
    select (g.settled_at at time zone 'Europe/Istanbul')::date, r.id, 0, 0, 0, 0::numeric, 0, 0::numeric, 0, g.amount, 1
      from expertise.guarantees g join expertise.requests r on r.id = g.request_id
     where g.status = 'retained' and g.settled_at >= v_t0 and g.settled_at < v_t1 and core.has_action('expertise.finance.view', r.car_city_id)
  ), d as (select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g),
  agg as (
    select day, sum(fee) as fee, sum(fee_n) as fee_n, sum(refund) as refund, sum(g_rec) as g_rec, sum(g_rec_n) as g_rec_n,
           sum(g_ref) as g_ref, sum(g_ref_n) as g_ref_n, sum(g_ret) as g_ret, sum(g_ret_n) as g_ret_n from ev group by day),
  rows as (
    select d.day, coalesce(a.fee, 0) as fee, coalesce(a.fee_n, 0) as fee_n, coalesce(a.refund, 0) as refund,
           coalesce(a.fee, 0) - coalesce(a.refund, 0) as fee_net,
           coalesce(a.g_rec, 0) as g_received, coalesce(a.g_rec_n, 0) as g_received_n,
           coalesce(a.g_ref, 0) as g_refunded, coalesce(a.g_ref_n, 0) as g_refunded_n,
           coalesce(a.g_ret, 0) as g_retained, coalesce(a.g_ret_n, 0) as g_retained_n
      from d left join agg a on a.day = d.day),
  reqs as (select request_id from ev group by request_id),
  items as (
    select r.id as request_id, r.code, r.created_at, r.status::text as request_status, r.car_city_id as city_id, c.name as city,
           r.total_price as fee, coalesce(r.refunded_amount, 0) as refunded,
           g.amount as g_amount, g.status as g_status, g.received_at, g.refund_done_at, g.settled_at, g.settled_outcome as outcome,
           finance._receipt_json(ri) as receipt_in, finance._receipt_json(rf) as receipt_refund,
           core.has_action('expertise.receipt.request', r.car_city_id) and g.id is not null as can_request,
           core.has_action('expertise.receipt.download', r.car_city_id) as can_download
      from reqs q join expertise.requests r on r.id = q.request_id
      join core.cities c on c.id = r.car_city_id
      left join expertise.guarantees g on g.request_id = r.id
      left join finance.receipts ri on ri.request_id = r.id and ri.kind = 'guarantee_in'
      left join finance.receipts rf on rf.request_id = r.id and rf.kind = 'guarantee_refund')
  select (select jsonb_agg(to_jsonb(x) order by x.day desc) from rows x),
         (select jsonb_build_object('fee', sum(fee), 'fee_n', sum(fee_n), 'refund', sum(refund), 'fee_net', sum(fee_net),
                 'g_received', sum(g_received), 'g_received_n', sum(g_received_n), 'g_refunded', sum(g_refunded),
                 'g_refunded_n', sum(g_refunded_n), 'g_retained', sum(g_retained), 'g_retained_n', sum(g_retained_n)) from rows),
         (select count(*) from items),
         coalesce((select jsonb_agg(to_jsonb(i) order by i.created_at desc)
                     from (select * from items order by created_at desc
                            limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) i), '[]'::jsonb)
    into v_days, v_totals, v_total, v_items;

  perform core.write_audit('finance.expertise_report.view', 'finance', null, null, jsonb_build_object('from', p_from, 'to', p_to));
  return jsonb_build_object('from', p_from, 'to', p_to, 'days', coalesce(v_days, '[]'::jsonb), 'totals', v_totals,
                            'total', v_total, 'items', v_items);
end $$;

-- ============================================================ 11) Denetim kaydı: süzgeçli arama
-- Tam yetkili (genel alan) her kaydı görür; yalnızca "finans denetimi" eylemi olan kişi finans, güvence ve cüzdan kayıtlarını görür.
create or replace function api.admin_audit_search(p_limit integer default 50, p_before bigint default null, p_action text default null,
    p_actor uuid default null, p_from timestamptz default null, p_to timestamptz default null, p_q text default null) returns jsonb
language plpgsql stable security definer set search_path = core, expertise, pg_temp as $$
declare v_full boolean := core.has_permission('general', 'view'); v_q text := nullif(trim(p_q), '');
begin
  if not v_full and not core.has_action_any('finance.audit.view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'action', a.action, 'entity', a.entity,
           'entity_id', a.entity_id, 'old', a.old_value, 'new', a.new_value, 'actor_id', a.actor_id,
           'actor', coalesce((select p.full_name from core.profiles p where p.id = a.actor_id), 'Sistem'),
           'code', case when a.entity = 'requests' then (select r.code from expertise.requests r where r.id::text = a.entity_id) end)
           order by a.id desc)
    from (select * from core.audit_log l
           where (p_before is null or l.id < p_before)
             and (p_action is null or l.action like p_action || '%')
             and (p_actor is null or l.actor_id = p_actor)
             and (p_from is null or l.at >= p_from) and (p_to is null or l.at < p_to)
             and (v_full or l.action like 'finance.%' or l.action like 'expertise.guarantee%' or l.action like 'wallet.%')
             and (v_q is null or l.entity_id ilike '%' || v_q || '%'
                  or l.entity_id in (select r.id::text from expertise.requests r where r.code ilike '%' || v_q || '%')
                  or l.new_value::text ilike '%' || v_q || '%')
           order by l.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) a), '[]'::jsonb);
end $$;

create or replace function api.admin_audit_actors() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not (core.has_permission('general', 'view') or core.has_action_any('finance.audit.view')) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.profile_id, 'name', coalesce(p.full_name, s.username)) order by coalesce(p.full_name, s.username))
                     from core.admin_staff s join core.profiles p on p.id = s.profile_id), '[]'::jsonb);
end $$;

-- ============================================================ 12) Yetkiler
revoke execute on function
  api.admin_save_role_v2(uuid, text, text, jsonb, text[]),
  api.request_guarantee_receipt(uuid, text, text), api.get_guarantee_receipt_state(uuid), api.get_receipt_file(uuid, text),
  api.finance_attach_receipt(uuid, text, text, text, integer, text), api.finance_decline_receipt(uuid, text),
  api.finance_guarantees(text, text, smallint, integer, integer), api.finance_daily_report(date, date),
  api.finance_journals(date, date, text, text, integer, integer), api.finance_log_export(text, date, date, integer),
  api.expertise_finance_report(date, date, integer, integer),
  api.admin_audit_search(integer, bigint, text, uuid, timestamptz, timestamptz, text), api.admin_audit_actors()
  from public, anon;
grant execute on function
  api.admin_save_role_v2(uuid, text, text, jsonb, text[]),
  api.request_guarantee_receipt(uuid, text, text), api.get_guarantee_receipt_state(uuid), api.get_receipt_file(uuid, text),
  api.finance_attach_receipt(uuid, text, text, text, integer, text), api.finance_decline_receipt(uuid, text),
  api.finance_guarantees(text, text, smallint, integer, integer), api.finance_daily_report(date, date),
  api.finance_journals(date, date, text, text, integer, integer), api.finance_log_export(text, date, date, integer),
  api.expertise_finance_report(date, date, integer, integer),
  api.admin_audit_search(integer, bigint, text, uuid, timestamptz, timestamptz, text), api.admin_audit_actors()
  to authenticated;
