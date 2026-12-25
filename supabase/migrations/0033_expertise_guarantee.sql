-- 0033 Ekspertiz araç sahibi güvence bedeli, Araç Durum Formu, sonuç ve para akışı
-- KULLANICI KARARLARI (25 Aralık):
--  * Talep eden ekspertiz ücretini öder (var olan akış). Araç sahibi aynı tutarda GÜVENCE BEDELİ yatırır (şirket IBAN'ı ya da kart).
--  * Araç sahibi üye olmak zorunda değil; talep eden ona gizli bir bağlantı (token) paylaşır. Sayfada plaka maskeli (34 *** 89) + talep kodu.
--  * Güvence ödendi kutucuğunu finans elemanı işaretler; işaretlenmeden talep onaylanamaz, vale atanamaz (sunucuda tetikleyici).
--  * Ödeme süresi yok; otomatik iptal yok, admin elle iptal eder.
--  * Araç Durum Formu: araç alınmadan önce ISLAK İMZA ile imzalatılır (vale ya da kendi getirmede bayi); imzalı fotoğraf özel kovaya yüklenir,
--    imzalı form yüklenmeden araç teslim alınamaz (ayar expertise.require_signed_form).
--  * Bayi/vale sonucu talep üzerinde işaretler: beyanla uyumlu / farklı (farklı maddeler + uzman görüşü). Rapordan önce sonuç işaretlenmeli.
--  * Talep eden karar verir: "anlaştım" ya da "almak istemiyorum". Para:
--      uyumlu            -> ücret talep edende kalır, araç sahibinin güvencesi iade edilir
--      farklı + anlaştım -> ücret talep edende kalır, güvence iade edilir
--      farklı + istemiyorum -> talep edenin ücreti cüzdanına iade edilir, güvence ekspertiz bedeline sayılır (iade yok)
--  * Süre dolarsa (expertise.decision_days) ya da araç sahibi itiraz ederse admin karar verir.
--  * Araç sahibi güvence iadesi için IBAN bırakabilir (şifreli, görüntüleme kayıtlı); iadeyi finans elemanı elle yapıp işaretler.
-- Güvence bedeli üyenin cüzdan defterine GİRMEZ (araç sahibi üye değil); kendi kayıt tablosunda, denetim kaydıyla tutulur.

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('expertise.guarantee_enabled',      'true',  'boolean', 'expertise', false, 'Araç sahibi güvence bedeli aranıyor mu'),
  ('expertise.guarantee_percent',      '100',   'number',  'expertise', false, 'Güvence bedeli, ekspertiz ücretinin yüzde kaçı (100 = aynı tutar)'),
  ('expertise.guarantee_iban',         '""',    'text',    'expertise', false, 'Şirket IBAN numarası (araç sahibi güvence bedelini buraya yatırır)'),
  ('expertise.guarantee_account_name', '""',    'text',    'expertise', false, 'Şirket hesap sahibi adı (güvence ödeme sayfasında gösterilir)'),
  ('expertise.guarantee_card_enabled', 'false', 'boolean', 'expertise', false, 'Güvence sayfasında kartla ödeme bölümü açık mı (ödeme sağlayıcı seçilince)'),
  ('expertise.decision_days',          '3',     'number',  'expertise', false, 'Sonuç çıktıktan sonra talep edenin karar süresi (gün); dolunca admin karar verir'),
  ('expertise.require_signed_form',    'true',  'boolean', 'expertise', false, 'Araç teslim alınmadan önce ıslak imzalı Araç Durum Formu yüklenmesi şart mı')
on conflict (key) do nothing;

-- ---------- Talep tablosuna sonuç alanları ----------
alter table expertise.requests
  add column has_differences     boolean,        -- null = sonuç henüz işaretlenmedi
  add column expert_opinion      text,
  add column result_reported_at  timestamptz,
  add column requester_decision  text check (requester_decision in ('agreed', 'not_buying')),
  add column decision_at         timestamptz,
  add column decision_by_admin   boolean not null default false;

-- ---------- Güvence kaydı ----------
create table expertise.guarantees (
  id            uuid primary key default gen_random_uuid(),
  request_id    uuid not null unique references expertise.requests(id),
  token         text not null unique,
  amount        numeric(12,2) not null check (amount > 0),
  status        text not null default 'awaiting'
                check (status in ('awaiting', 'received', 'refund_due', 'refunded', 'retained', 'closed')),
  received_at   timestamptz,
  received_by   uuid,
  received_note text,
  disputed      boolean not null default false,
  dispute_note  text,
  disputed_at   timestamptz,
  refund_iban_enc bytea,                      -- araç sahibinin iade IBAN'ı, şifreli
  refund_holder   text,
  refund_iban_at  timestamptz,
  refund_done_at  timestamptz,
  refund_done_by  uuid,
  refund_note     text,
  settled_outcome text check (settled_outcome in ('match', 'agreed', 'not_buying', 'cancelled')),
  settled_at      timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create trigger expertise_guarantees_touch before update on expertise.guarantees
  for each row execute function core.touch_updated_at();
alter table expertise.guarantees enable row level security;

-- ---------- Araç Durum Formu: madde listesi (admin yönetir) ----------
create table expertise.form_groups (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(trim(name)) between 2 and 80),
  sort_order int not null default 100,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index expertise_form_groups_name on expertise.form_groups (lower(name));
create trigger expertise_form_groups_touch before update on expertise.form_groups
  for each row execute function core.touch_updated_at();

create table expertise.form_items (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid not null references expertise.form_groups(id),
  name       text not null check (length(trim(name)) between 2 and 160),
  sort_order int not null default 100,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index expertise_form_items_name on expertise.form_items (group_id, lower(name));
create trigger expertise_form_items_touch before update on expertise.form_items
  for each row execute function core.touch_updated_at();

-- Talep başına: imzalı form ve beyan cevapları
create table expertise.request_forms (
  request_id  uuid primary key references expertise.requests(id),
  signed_path text,
  signed_at   timestamptz,
  filled_by   uuid,
  updated_at  timestamptz not null default now()
);
create trigger expertise_request_forms_touch before update on expertise.request_forms
  for each row execute function core.touch_updated_at();

create table expertise.declarations (
  request_id uuid not null references expertise.requests(id),
  item_id    uuid not null references expertise.form_items(id),
  state      text not null check (state in ('none', 'has')),   -- none = yok, has = var (araç sahibi beyanı)
  note       text check (note is null or length(note) <= 300),
  primary key (request_id, item_id)
);

-- Sonuçta beyandan farklı çıkan maddeler
create table expertise.differences (
  id         uuid primary key default gen_random_uuid(),
  request_id uuid not null references expertise.requests(id),
  item_id    uuid references expertise.form_items(id),
  text       text not null check (length(trim(text)) between 2 and 300),
  added_by   uuid,
  created_at timestamptz not null default now()
);
create index expertise_differences_req on expertise.differences (request_id);

alter table expertise.form_groups   enable row level security;
alter table expertise.form_items    enable row level security;
alter table expertise.request_forms enable row level security;
alter table expertise.declarations  enable row level security;
alter table expertise.differences   enable row level security;

-- ---------- Yardımcılar (iç) ----------
create or replace function expertise._mask_plate(p_plate text) returns text
language sql immutable set search_path = pg_temp as $$
  select left(p_plate, 2) || ' *** ' || right(p_plate, 2)
$$;

create or replace function expertise._setting_bool(p_key text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select (value #>> '{}')::boolean from core.settings where key = p_key), false)
$$;

-- Aracın formunu dolduracak kişi: kendi getirmede bayi, vale teslimde atanmış vale
create or replace function expertise._is_form_actor(r expertise.requests) returns boolean
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select case when r.delivery_mode = 'self' then coalesce(expertise._dealer_of(auth.uid()) = r.dealer_id, false)
              else coalesce(r.valet_id = auth.uid(), false) and expertise._is_valet(auth.uid()) end
$$;

-- Sonucu işaretleyecek kişi: franchise bayide bayi, anlaşmalı firmada vale (rapor yüklemesiyle aynı)
create or replace function expertise._is_result_actor(r expertise.requests) returns boolean
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select case when r.dealer_kind = 'franchise' then coalesce(expertise._dealer_of(auth.uid()) = r.dealer_id, false)
              else coalesce(r.valet_id = auth.uid(), false) and expertise._is_valet(auth.uid()) end
$$;

-- ---------- Para kararı (iç): tek kapı ----------
create or replace function expertise._settle(p_request uuid, p_outcome text, p_by_admin boolean) returns void
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare r expertise.requests; g expertise.guarantees; v_refund numeric;
begin
  if p_outcome not in ('match', 'agreed', 'not_buying') then
    raise exception 'Geçersiz karar' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = p_request for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  select * into g from expertise.guarantees where request_id = p_request for update;
  if not found then
    -- Güvence aranmamış talep: yalnızca karar kaydı tutulur, para hareketi olmaz
    if p_outcome <> 'match' then
      update expertise.requests set requester_decision = p_outcome, decision_at = now(), decision_by_admin = p_by_admin where id = r.id;
    end if;
    return;
  end if;
  if g.settled_at is not null then return; end if;   -- ikinci kez çalışmaz
  if p_outcome <> 'match' and r.has_differences is not true then
    raise exception 'Sonuçta beyandan farklı madde işaretlenmemiş' using errcode = 'invalid_parameter_value';
  end if;
  if p_outcome = 'not_buying' then
    if g.status <> 'received' then
      raise exception 'Güvence bedeli alınmadan bu karar verilemez' using errcode = 'invalid_parameter_value';
    end if;
    v_refund := round(r.total_price - coalesce(r.refunded_amount, 0), 2);
    if v_refund > 0 then
      perform finance.refund(r.fee_journal_id, v_refund, 'expertise_diff_refund:' || r.id::text,
                             'Ekspertiz sonucu beyandan farklı, ücret iadesi ' || r.code);
    end if;
    update expertise.requests set refunded_amount = coalesce(refunded_amount, 0) + greatest(v_refund, 0) where id = r.id;
    update expertise.guarantees set status = 'retained', settled_outcome = 'not_buying', settled_at = now() where id = g.id;
  else
    update expertise.guarantees
       set status = case when status = 'received' then 'refund_due' else 'closed' end,
           settled_outcome = p_outcome, settled_at = now()
     where id = g.id;
  end if;
  if p_outcome <> 'match' then
    update expertise.requests set requester_decision = p_outcome, decision_at = now(), decision_by_admin = p_by_admin where id = r.id;
  end if;
  perform expertise._event(r.id, r.status,
    case p_outcome when 'match' then 'Sonuç beyanla uyumlu; güvence iadesi bekliyor'
                   when 'agreed' then 'Talep eden farklı bilgilere rağmen anlaştı; güvence iadesi bekliyor'
                   else 'Talep eden aracı almak istemedi; ücret iade edildi, güvence ekspertiz bedeline sayıldı' end
    || case when p_by_admin then ' (admin kararı)' else '' end);
end $$;
revoke all on function expertise._settle(uuid, text, boolean) from public, anon, authenticated;

-- ---------- Tetikleyiciler ----------
-- Talep oluşunca güvence kaydı açılır
create or replace function expertise.create_guarantee() returns trigger
language plpgsql security definer set search_path = expertise, core, extensions, pg_temp as $$
declare v_pct numeric; v_amount numeric;
begin
  if not expertise._setting_bool('expertise.guarantee_enabled') then return new; end if;
  v_pct := coalesce(expertise._num('expertise.guarantee_percent'), 100);
  v_amount := round(new.total_price * v_pct / 100, 2);
  if v_amount <= 0 then return new; end if;
  insert into expertise.guarantees (request_id, token, amount)
  values (new.id, encode(gen_random_bytes(16), 'hex'), v_amount);
  return new;
end $$;
create trigger expertise_requests_guarantee after insert on expertise.requests
  for each row execute function expertise.create_guarantee();

-- Engeller: güvence gelmeden onay/vale, imzalı form olmadan teslim alma, sonuçsuz rapor, kararsız tamamlama
create or replace function expertise.guard_request_flow() returns trigger
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees;
begin
  select * into g from expertise.guarantees where request_id = new.id;
  if found and g.status = 'awaiting' then
    if old.status::text = 'pending_approval' and new.status::text not in ('pending_approval', 'cancelled') then
      raise exception 'Araç sahibinin güvence bedeli alınmadan talep onaylanamaz' using errcode = 'invalid_parameter_value';
    end if;
    if new.valet_id is not null and new.valet_id is distinct from old.valet_id then
      raise exception 'Araç sahibinin güvence bedeli alınmadan vale atanamaz' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  if new.status::text = 'picked_up' and old.status::text <> 'picked_up'
     and expertise._setting_bool('expertise.require_signed_form')
     and not exists (select 1 from expertise.request_forms f where f.request_id = new.id and f.signed_path is not null) then
    raise exception 'Islak imzalı Araç Durum Formu yüklenmeden araç teslim alınamaz' using errcode = 'invalid_parameter_value';
  end if;
  if found and new.status::text = 'report_uploaded' and old.status::text <> 'report_uploaded' and new.has_differences is null then
    raise exception 'Önce ekspertiz sonucu (beyanla uyumlu ya da farklı) işaretlenmeli' using errcode = 'invalid_parameter_value';
  end if;
  if found and new.status::text = 'completed' and old.status::text <> 'completed'
     and new.has_differences is true and new.requester_decision is null then
    raise exception 'Talep edenin kararı (anlaştım / almak istemiyorum) beklenmeden talep tamamlanamaz' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
create trigger expertise_requests_guard before update on expertise.requests
  for each row execute function expertise.guard_request_flow();

-- İptal olunca güvence kapanır ya da iadeye düşer; sonuç uyumluysa araç teslimde para kararı otomatik verilir
create or replace function expertise.after_request_change() returns trigger
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
begin
  if new.status::text = 'cancelled' and old.status::text <> 'cancelled' then
    update expertise.guarantees
       set status = case when status = 'received' then 'refund_due' else 'closed' end,
           settled_outcome = 'cancelled', settled_at = now()
     where request_id = new.id and settled_at is null;
  elsif new.status::text = 'valet_done' and old.status::text <> 'valet_done' and new.has_differences is false then
    perform expertise._settle(new.id, 'match', false);
  end if;
  return new;
end $$;
create trigger expertise_requests_after after update on expertise.requests
  for each row execute function expertise.after_request_change();

-- ---------- Storage: imzalı form kovası ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('expertise-forms', 'expertise-forms', false, 10485760, array['image/jpeg', 'image/png', 'application/pdf'])
on conflict (id) do nothing;

create or replace function expertise._can_upload_form(p_folder text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select * into r from expertise.requests where id = v_id;
  if not found then return false; end if;
  if r.status::text not in ('approved', 'assigned', 'accepted', 'picked_up', 'inspecting') then return false; end if;
  return expertise._is_form_actor(r) or core.has_permission('expertise', 'edit');
end $$;

create or replace function expertise._can_read_form(p_folder text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select * into r from expertise.requests where id = v_id;
  if not found then return false; end if;
  if expertise._is_form_actor(r) or expertise._is_result_actor(r) then return true; end if;
  return core.has_permission('expertise', 'view');
end $$;
revoke all on function expertise._can_upload_form(text), expertise._can_read_form(text) from public, anon;
grant execute on function expertise._can_upload_form(text), expertise._can_read_form(text) to authenticated;

create policy expertise_forms_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'expertise-forms' and expertise._can_upload_form((storage.foldername(name))[1]));
create policy expertise_forms_select on storage.objects for select to authenticated
  using (bucket_id = 'expertise-forms' and expertise._can_read_form((storage.foldername(name))[1]));

-- =====================================================================
-- HERKESE AÇIK
-- =====================================================================
-- Boş form yazdırmak ve doldurmak için aktif madde listesi
create or replace function api.list_form_items() returns jsonb
language sql stable security definer set search_path = expertise, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name,
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name) order by i.sort_order, i.name)
                           from expertise.form_items i where i.group_id = g.id and i.is_active), '[]'::jsonb))
      order by g.sort_order, g.name), '[]'::jsonb)
    from expertise.form_groups g where g.is_active
$$;

-- Araç sahibi bağlantı sayfası (üyelik yok; gizli bağlantıyla). Plaka maskeli, talep sahibinin bilgisi yok.
create or replace function api.get_guarantee_page(p_token text) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees; r expertise.requests;
begin
  select * into g from expertise.guarantees where token = p_token;
  if not found then raise exception 'Bağlantı geçersiz' using errcode = 'no_data_found'; end if;
  select * into r from expertise.requests where id = g.request_id;
  return jsonb_build_object(
    'code', r.code, 'masked_plate', expertise._mask_plate(r.plate), 'amount', g.amount, 'status', g.status,
    'request_status', r.status,
    'iban', coalesce(core.get_setting('expertise.guarantee_iban') #>> '{}', ''),
    'account_name', coalesce(core.get_setting('expertise.guarantee_account_name') #>> '{}', ''),
    'card_enabled', expertise._setting_bool('expertise.guarantee_card_enabled'),
    'description', r.code || ', ' || expertise._mask_plate(r.plate) || ' plakalı araç ekspertiz güvence bedeli',
    'refund_iban_set', g.refund_iban_enc is not null, 'disputed', g.disputed);
end $$;

-- Araç sahibi iade IBAN'ını bırakır (şifreli saklanır)
create or replace function api.guarantee_set_refund_iban(p_token text, p_iban text, p_holder text) returns void
language plpgsql security definer set search_path = expertise, core, extensions, pg_temp as $$
declare g expertise.guarantees; v_iban text := upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g'));
begin
  select * into g from expertise.guarantees where token = p_token for update;
  if not found then raise exception 'Bağlantı geçersiz' using errcode = 'no_data_found'; end if;
  if g.status not in ('awaiting', 'received', 'refund_due') then
    raise exception 'Bu güvence için IBAN girilemez' using errcode = 'invalid_parameter_value';
  end if;
  if v_iban !~ '^TR[0-9]{24}$' then
    raise exception 'IBAN TR ile başlayan 26 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_holder)), 0) < 3 or length(trim(p_holder)) > 80 then
    raise exception 'Hesap sahibinin adı gerekli' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.guarantees
     set refund_iban_enc = pgp_sym_encrypt(v_iban, core._pii_key()), refund_holder = trim(p_holder), refund_iban_at = now()
   where id = g.id;
end $$;

-- Araç sahibi itirazı: para karara kadar bekler (karar admin'de)
create or replace function api.guarantee_dispute(p_token text, p_note text) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees;
begin
  select * into g from expertise.guarantees where token = p_token for update;
  if not found then raise exception 'Bağlantı geçersiz' using errcode = 'no_data_found'; end if;
  if g.settled_at is not null and g.settled_outcome <> 'not_buying' then
    raise exception 'Bu güvence için itiraz edilemez' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_note)), 0) < 10 or length(p_note) > 500 then
    raise exception 'İtiraz açıklaması 10-500 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.guarantees set disputed = true, dispute_note = trim(p_note), disputed_at = now() where id = g.id;
  perform expertise._event(g.request_id, (select status from expertise.requests where id = g.request_id), 'Araç sahibi sonuca itiraz etti');
end $$;

-- =====================================================================
-- TALEP EDEN
-- =====================================================================
-- Güvence bağlantısı (talep eden araç sahibine gönderir)
create or replace function api.get_my_guarantee_link(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees;
begin
  select g2.* into g from expertise.guarantees g2 join expertise.requests r on r.id = g2.request_id
   where r.id = p_request and r.requester_id = auth.uid();
  if not found then return null; end if;
  return jsonb_build_object('token', g.token, 'amount', g.amount, 'status', g.status, 'disputed', g.disputed);
end $$;

-- Sonuç: beyandan farklı bilgiler, uzman görüşü, karar durumu
create or replace function api.my_expertise_result(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_days numeric := coalesce(expertise._num('expertise.decision_days'), 3);
begin
  select * into r from expertise.requests where id = p_request and requester_id = auth.uid();
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  return jsonb_build_object(
    'has_differences', r.has_differences, 'opinion', r.expert_opinion, 'reported_at', r.result_reported_at,
    'decision', r.requester_decision, 'decision_at', r.decision_at, 'decided_by_admin', r.decision_by_admin,
    'deadline', case when r.has_differences is true and r.requester_decision is null and r.result_reported_at is not null
                     then r.result_reported_at + make_interval(days => v_days::int) end,
    'can_decide', r.has_differences is true and r.requester_decision is null
                  and r.status::text in ('report_uploaded', 'valet_done', 'completed'),
    'differences', coalesce((select jsonb_agg(jsonb_build_object('item', i.name, 'text', d.text) order by d.created_at)
                               from expertise.differences d left join expertise.form_items i on i.id = d.item_id
                              where d.request_id = r.id), '[]'::jsonb),
    'declaration', coalesce((select jsonb_agg(jsonb_build_object('group', g.name, 'item', i.name, 'state', x.state, 'note', x.note)
                               order by g.sort_order, i.sort_order)
                               from expertise.declarations x join expertise.form_items i on i.id = x.item_id
                               join expertise.form_groups g on g.id = i.group_id where x.request_id = r.id), '[]'::jsonb));
end $$;

create or replace function api.decide_expertise_result(p_request uuid, p_decision text) returns void
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare r expertise.requests; g expertise.guarantees;
begin
  if p_decision not in ('agreed', 'not_buying') then
    raise exception 'Karar anlaştım ya da almak istemiyorum olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = p_request and requester_id = auth.uid() for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.has_differences is not true or r.requester_decision is not null
     or r.status::text not in ('report_uploaded', 'valet_done', 'completed') then
    raise exception 'Bu talepte karar verilecek bir sonuç yok' using errcode = 'invalid_parameter_value';
  end if;
  select * into g from expertise.guarantees where request_id = r.id;
  if found and g.disputed then
    raise exception 'Araç sahibi itiraz etti; karar yönetici incelemesinden sonra verilecek' using errcode = 'invalid_parameter_value';
  end if;
  perform expertise._settle(r.id, p_decision, false);
  perform core.write_audit('expertise.requester_decision', 'requests', r.id::text, null, jsonb_build_object('decision', p_decision));
end $$;

-- =====================================================================
-- VALE / BAYİ: FORM VE SONUÇ
-- =====================================================================
-- Formu okuma: vale/bayi, talep eden (beyan cevapları), yönetici
create or replace function api.get_request_form(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_actor boolean;
begin
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  v_actor := expertise._is_form_actor(r) or expertise._is_result_actor(r);
  if not (v_actor or r.requester_id = auth.uid() or core.has_permission('expertise', 'view')) then
    raise exception 'Bu forma erişimin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'code', r.code,
    'signed_path', (select f.signed_path from expertise.request_forms f where f.request_id = r.id and (v_actor or core.has_permission('expertise', 'view'))),
    'signed_at', (select f.signed_at from expertise.request_forms f where f.request_id = r.id),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name,
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name,
                    'state', x.state, 'note', x.note) order by i.sort_order, i.name)
                  from expertise.form_items i
                  left join expertise.declarations x on x.item_id = i.id and x.request_id = r.id
                 where i.group_id = g.id and (i.is_active or x.item_id is not null)), '[]'::jsonb))
        order by g.sort_order, g.name)
      from expertise.form_groups g where g.is_active or exists (
        select 1 from expertise.form_items i2 join expertise.declarations x2 on x2.item_id = i2.id
         where i2.group_id = g.id and x2.request_id = r.id)), '[]'::jsonb));
end $$;

-- Beyan cevaplarını ve imzalı form yolunu kaydeder (vale ya da kendi getirmede bayi, admin)
-- p_answers: [{"item_id": uuid, "state": "none"|"has", "note": "..."}]; p_signed_path: '<talep id>/dosya.jpg'
create or replace function api.save_request_form(p_request uuid, p_answers jsonb, p_signed_path text default null) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; a jsonb; v_admin boolean;
begin
  select * into r from expertise.requests where id = p_request for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  v_admin := core.has_permission('expertise', 'edit');
  if not (expertise._is_form_actor(r) or v_admin) then
    raise exception 'Bu formu doldurma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if r.status::text not in ('approved', 'assigned', 'accepted', 'picked_up', 'inspecting') then
    raise exception 'Form bu aşamada değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  if p_signed_path is not null and (left(p_signed_path, 37) <> r.id::text || '/' or position('..' in p_signed_path) > 0) then
    raise exception 'İmzalı form dosya yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(coalesce(p_answers, '[]'::jsonb)) <> 'array' then
    raise exception 'Cevaplar liste olmalı' using errcode = 'invalid_parameter_value';
  end if;
  for a in select * from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb)) loop
    if not exists (select 1 from expertise.form_items where id = (a ->> 'item_id')::uuid) then
      raise exception 'Formda olmayan madde' using errcode = 'invalid_parameter_value';
    end if;
    if (a ->> 'state') not in ('none', 'has') then
      raise exception 'Cevap yok ya da var olmalı' using errcode = 'invalid_parameter_value';
    end if;
    insert into expertise.declarations (request_id, item_id, state, note)
    values (r.id, (a ->> 'item_id')::uuid, a ->> 'state', nullif(trim(a ->> 'note'), ''))
    on conflict (request_id, item_id) do update set state = excluded.state, note = excluded.note;
  end loop;
  insert into expertise.request_forms (request_id, signed_path, signed_at, filled_by)
  values (r.id, p_signed_path, case when p_signed_path is not null then now() end, auth.uid())
  on conflict (request_id) do update
     set signed_path = coalesce(excluded.signed_path, expertise.request_forms.signed_path),
         signed_at = case when excluded.signed_path is not null then now() else expertise.request_forms.signed_at end,
         filled_by = auth.uid();
  if p_signed_path is not null then
    perform expertise._event(r.id, r.status, 'Islak imzalı Araç Durum Formu yüklendi');
  end if;
end $$;

-- Ekspertiz sonucu: beyanla uyumlu mu, farklı maddeler, uzman görüşü
-- p_items: [{"item_id": uuid | null, "text": "..."}]
create or replace function api.submit_expertise_result(p_request uuid, p_has_differences boolean, p_items jsonb, p_opinion text)
returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; a jsonb; v_admin boolean; v_n int := 0;
begin
  select * into r from expertise.requests where id = p_request for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  v_admin := core.has_permission('expertise', 'edit');
  if not (expertise._is_result_actor(r) or v_admin) then
    raise exception 'Sonuç işaretleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if r.status::text not in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done') then
    raise exception 'Sonuç bu aşamada işaretlenemez' using errcode = 'invalid_parameter_value';
  end if;
  if r.requester_decision is not null or exists (select 1 from expertise.guarantees where request_id = r.id and settled_at is not null) then
    raise exception 'Karar verilmiş talepte sonuç değiştirilemez' using errcode = 'invalid_parameter_value';
  end if;
  if p_has_differences is null then
    raise exception 'Sonuç (uyumlu / farklı) seçilmeli' using errcode = 'invalid_parameter_value';
  end if;
  if length(coalesce(p_opinion, '')) > 2000 then
    raise exception 'Uzman görüşü en çok 2000 karakter olabilir' using errcode = 'invalid_parameter_value';
  end if;
  delete from expertise.differences where request_id = r.id;
  if p_has_differences then
    if coalesce(length(trim(p_opinion)), 0) < 10 then
      raise exception 'Uzman görüşü en az 10 karakter olmalı' using errcode = 'invalid_parameter_value';
    end if;
    for a in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
      if coalesce(length(trim(a ->> 'text')), 0) < 2 then
        raise exception 'Her farklı maddenin açıklaması gerekli' using errcode = 'invalid_parameter_value';
      end if;
      if (a ->> 'item_id') is not null and not exists (select 1 from expertise.form_items where id = (a ->> 'item_id')::uuid) then
        raise exception 'Formda olmayan madde' using errcode = 'invalid_parameter_value';
      end if;
      insert into expertise.differences (request_id, item_id, text, added_by)
      values (r.id, nullif(a ->> 'item_id', '')::uuid, trim(a ->> 'text'), auth.uid());
      v_n := v_n + 1;
    end loop;
    if v_n = 0 then
      raise exception 'Farklı çıkan en az bir madde eklenmeli' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  update expertise.requests
     set has_differences = p_has_differences, expert_opinion = nullif(trim(p_opinion), ''), result_reported_at = now()
   where id = r.id;
  perform expertise._event(r.id, r.status,
    case when p_has_differences then 'Ekspertiz sonucu beyandan FARKLI işaretlendi (' || v_n || ' madde)' else 'Ekspertiz sonucu beyanla uyumlu işaretlendi' end);
  if p_has_differences then
    perform core.notify(r.requester_id, 'expertise_result', 'Ekspertiz sonucu beyandan farklı çıktı',
      r.code || ' numaralı talepte araç sahibinin beyanından farklı bilgiler var. Kararını Hesabım > Ekspertiz taleplerim bölümünden bildir.',
      '/hesabim/ekspertiz?id=' || r.id::text, 'exres:' || r.id::text);
  end if;
end $$;

-- =====================================================================
-- ADMİN
-- =====================================================================
-- Panoda satır başına güvence ve sonuç özeti (talep kimlikleriyle)
create or replace function api.admin_guarantees(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_object_agg(r.id::text, jsonb_build_object(
      'status', g.status, 'amount', g.amount, 'disputed', g.disputed, 'has_iban', g.refund_iban_enc is not null,
      'outcome', g.settled_outcome, 'has_differences', r.has_differences, 'decision', r.requester_decision,
      'form_signed', exists (select 1 from expertise.request_forms f where f.request_id = r.id and f.signed_path is not null),
      'decision_overdue', r.has_differences is true and r.requester_decision is null and r.result_reported_at is not null
          and r.result_reported_at + make_interval(days => coalesce(expertise._num('expertise.decision_days'), 3)::int) < now()
    )) from expertise.requests r left join expertise.guarantees g on g.request_id = r.id where r.id = any(p_ids)), '{}'::jsonb);
end $$;

-- Talep ayrıntısı: güvence, form, fark maddeleri, karar (admin; plaka dahil değil, o ayrı işlevde)
create or replace function api.admin_expertise_result(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; g expertise.guarantees;
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  select * into g from expertise.guarantees where request_id = r.id;
  return jsonb_build_object(
    'requester', jsonb_build_object('name', r.requester_name, 'phone', r.requester_phone),
    'owner', jsonb_build_object('name', r.owner_name, 'phone', r.owner_phone),
    'guarantee', case when g.id is null then null else jsonb_build_object(
        'token', g.token, 'amount', g.amount, 'status', g.status, 'received_at', g.received_at, 'received_note', g.received_note,
        'disputed', g.disputed, 'dispute_note', g.dispute_note, 'has_iban', g.refund_iban_enc is not null, 'iban_holder', g.refund_holder,
        'refund_done_at', g.refund_done_at, 'refund_note', g.refund_note, 'outcome', g.settled_outcome, 'settled_at', g.settled_at) end,
    'has_differences', r.has_differences, 'opinion', r.expert_opinion, 'reported_at', r.result_reported_at,
    'decision', r.requester_decision, 'decision_at', r.decision_at, 'decision_by_admin', r.decision_by_admin,
    'decision_deadline', case when r.result_reported_at is not null
        then r.result_reported_at + make_interval(days => coalesce(expertise._num('expertise.decision_days'), 3)::int) end,
    'signed_path', (select f.signed_path from expertise.request_forms f where f.request_id = r.id),
    'differences', coalesce((select jsonb_agg(jsonb_build_object('item', i.name, 'text', d.text) order by d.created_at)
                               from expertise.differences d left join expertise.form_items i on i.id = d.item_id
                              where d.request_id = r.id), '[]'::jsonb),
    'declaration', coalesce((select jsonb_agg(jsonb_build_object('group', gr.name, 'item', i.name, 'state', x.state, 'note', x.note)
                               order by gr.sort_order, i.sort_order)
                               from expertise.declarations x join expertise.form_items i on i.id = x.item_id
                               join expertise.form_groups gr on gr.id = i.group_id where x.request_id = r.id), '[]'::jsonb));
end $$;

-- "Araç sahibi güvence bedelini yatırdı" kutucuğu (finans elemanı)
create or replace function api.admin_set_guarantee_received(p_request uuid, p_received boolean, p_note text default null) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees; r expertise.requests;
begin
  if not (core.has_permission('finance', 'edit') or core.has_permission('expertise', 'approve')) then
    raise exception 'Güvence işaretleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into r from expertise.requests where id = p_request for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  select * into g from expertise.guarantees where request_id = p_request for update;
  if not found then raise exception 'Bu talepte güvence bedeli yok' using errcode = 'no_data_found'; end if;
  if p_received then
    if g.status <> 'awaiting' then
      raise exception 'Güvence zaten işaretli ya da kapanmış' using errcode = 'invalid_parameter_value';
    end if;
    if r.status::text = 'cancelled' then
      raise exception 'İptal edilmiş talepte güvence işaretlenemez' using errcode = 'invalid_parameter_value';
    end if;
    update expertise.guarantees set status = 'received', received_at = now(), received_by = auth.uid(),
           received_note = nullif(trim(p_note), '') where id = g.id;
    perform expertise._event(r.id, r.status, 'Araç sahibi güvence bedeli yatırıldı olarak işaretlendi');
  else
    if g.status <> 'received' or r.status::text <> 'pending_approval' then
      raise exception 'İşaret yalnızca talep onaylanmadan önce geri alınabilir' using errcode = 'invalid_parameter_value';
    end if;
    update expertise.guarantees set status = 'awaiting', received_at = null, received_by = null,
           received_note = nullif(trim(p_note), '') where id = g.id;
    perform expertise._event(r.id, r.status, 'Güvence bedeli işareti geri alındı');
  end if;
  perform core.write_audit('expertise.guarantee_received', 'requests', r.id::text, null,
    jsonb_build_object('received', p_received, 'amount', g.amount));
end $$;

-- Güvence iadesi yapıldı (finans elemanı IBAN'a elle gönderdikten sonra)
create or replace function api.admin_guarantee_refund_done(p_request uuid, p_note text default null) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees;
begin
  if not (core.has_permission('finance', 'edit') or core.has_permission('expertise', 'approve')) then
    raise exception 'İade işaretleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into g from expertise.guarantees where request_id = p_request for update;
  if not found or g.status <> 'refund_due' then
    raise exception 'İade bekleyen güvence bulunamadı' using errcode = 'no_data_found';
  end if;
  update expertise.guarantees set status = 'refunded', refund_done_at = now(), refund_done_by = auth.uid(),
         refund_note = nullif(trim(p_note), '') where id = g.id;
  perform expertise._event(p_request, (select status from expertise.requests where id = p_request), 'Araç sahibine güvence iadesi yapıldı');
  perform core.write_audit('expertise.guarantee_refunded', 'requests', p_request::text, null, jsonb_build_object('amount', g.amount));
end $$;

-- Araç sahibinin iade IBAN'ını görüntüleme (gerekçe zorunlu, kayıtlı)
create or replace function api.admin_reveal_guarantee_iban(p_request uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = expertise, core, extensions, pg_temp as $$
declare g expertise.guarantees; v_iban text;
begin
  if not (core.has_permission('finance', 'edit') or core.has_permission('expertise', 'approve')) then
    raise exception 'IBAN görüntüleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Görüntüleme gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into g from expertise.guarantees where request_id = p_request;
  if not found or g.refund_iban_enc is null then
    raise exception 'Araç sahibi henüz IBAN bırakmadı' using errcode = 'no_data_found';
  end if;
  v_iban := pgp_sym_decrypt(g.refund_iban_enc, core._pii_key());
  insert into core.sensitive_access_log (actor_id, subject_id, field, reason)
  values (auth.uid(), null, 'expertise.guarantee.iban', trim(p_reason));
  return jsonb_build_object('iban', v_iban, 'holder', g.refund_holder, 'amount', g.amount);
end $$;

-- Admin kararı: süre dolduğunda ya da itirazda. outcome: match | agreed | not_buying
create or replace function api.admin_settle_expertise(p_request uuid, p_outcome text, p_reason text) returns void
language plpgsql security definer set search_path = expertise, core, finance, pg_temp as $$
declare r expertise.requests; g expertise.guarantees;
begin
  if not core.has_permission('expertise', 'approve') then
    raise exception 'Karar verme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 5 then
    raise exception 'Karar gerekçesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = p_request for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  if r.status::text not in ('report_uploaded', 'valet_done', 'completed') then
    raise exception 'Karar için ekspertiz sonucu çıkmış olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_outcome = 'match' and r.has_differences is true then
    raise exception 'Sonuç farklı işaretli; uyumlu kararı verilemez' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.guarantees set disputed = false where request_id = p_request;
  perform expertise._settle(r.id, p_outcome, true);
  perform core.write_audit('expertise.admin_settle', 'requests', r.id::text, null,
    jsonb_build_object('outcome', p_outcome, 'reason', trim(p_reason)));
end $$;

-- Araç Durum Formu madde listesi yönetimi
create or replace function api.admin_form_items() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'sort_order', g.sort_order, 'is_active', g.is_active,
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'sort_order', i.sort_order, 'is_active', i.is_active)
                          order by i.sort_order, i.name) from expertise.form_items i where i.group_id = g.id), '[]'::jsonb))
      order by g.sort_order, g.name) from expertise.form_groups g), '[]'::jsonb);
end $$;

create or replace function api.admin_save_form_group(p_id uuid, p_name text, p_sort int, p_active boolean) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Form düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or length(trim(p_name)) > 80 then
    raise exception 'Grup adı 2-80 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from expertise.form_groups where lower(name) = lower(trim(p_name)) and id is distinct from v_id) then
    raise exception 'Bu adla bir grup zaten var' using errcode = 'unique_violation';
  end if;
  if v_id is null then
    insert into expertise.form_groups (name, sort_order, is_active)
    values (trim(p_name), coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
  else
    update expertise.form_groups set name = trim(p_name), sort_order = coalesce(p_sort, sort_order), is_active = coalesce(p_active, is_active)
     where id = v_id;
    if not found then raise exception 'Grup bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  perform core.write_audit('expertise.form_group_save', 'form_groups', v_id::text, null, jsonb_build_object('name', p_name, 'active', p_active));
  return v_id;
end $$;

create or replace function api.admin_save_form_item(p_id uuid, p_group uuid, p_name text, p_sort int, p_active boolean) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Form düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or length(trim(p_name)) > 160 then
    raise exception 'Madde adı 2-160 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from expertise.form_groups where id = p_group) then
    raise exception 'Grup bulunamadı' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from expertise.form_items where group_id = p_group and lower(name) = lower(trim(p_name)) and id is distinct from v_id) then
    raise exception 'Bu grupta aynı adla madde zaten var' using errcode = 'unique_violation';
  end if;
  if v_id is null then
    insert into expertise.form_items (group_id, name, sort_order, is_active)
    values (p_group, trim(p_name), coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
  else
    update expertise.form_items set group_id = p_group, name = trim(p_name), sort_order = coalesce(p_sort, sort_order),
           is_active = coalesce(p_active, is_active) where id = v_id;
    if not found then raise exception 'Madde bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  perform core.write_audit('expertise.form_item_save', 'form_items', v_id::text, null, jsonb_build_object('name', p_name, 'active', p_active));
  return v_id;
end $$;

-- =====================================================================
-- VALE / BAYİ PANELİ DESTEĞİ
-- =====================================================================
-- Fotoğraf kovası (araç alırken / geri verirken çekilen fotoğraflar). Yol: <talep id>/dosya
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('expertise-photos', 'expertise-photos', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create or replace function expertise._can_upload_photo(p_folder text) returns boolean
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare r expertise.requests; v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  select * into r from expertise.requests where id = v_id;
  if not found then return false; end if;
  if r.status::text not in ('accepted', 'picked_up', 'inspecting', 'report_uploaded') then return false; end if;
  return expertise._is_form_actor(r) or expertise._is_result_actor(r);
end $$;
revoke all on function expertise._can_upload_photo(text) from public, anon;
grant execute on function expertise._can_upload_photo(text) to authenticated;
create policy expertise_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'expertise-photos' and expertise._can_upload_photo((storage.foldername(name))[1]));
create policy expertise_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'expertise-photos' and expertise._can_read_form((storage.foldername(name))[1]));

-- Panelin kimin hesabı olduğunu öğrenmesi için
create or replace function api.partner_me() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v expertise.valets; d expertise.dealers; l expertise.partner_logins;
begin
  if auth.uid() is null then return jsonb_build_object('role', 'none'); end if;
  select * into l from expertise.partner_logins where user_id = auth.uid();
  select * into v from expertise.valets where user_id = auth.uid() and status = 'active';
  if found then
    return jsonb_build_object('role', 'valet', 'name', v.full_name, 'username', l.username, 'must_change_password', coalesce(l.must_change_password, false));
  end if;
  select * into d from expertise.dealers where user_id = auth.uid() and is_active;
  if found then
    return jsonb_build_object('role', 'dealer', 'name', d.name, 'username', l.username, 'dealer_kind', d.kind,
      'must_change_password', coalesce(l.must_change_password, false));
  end if;
  return jsonb_build_object('role', 'none');
end $$;

-- İş kartı (panel): rolüne göre görmesi gerekenler
create or replace function expertise._partner_job(r expertise.requests, p_role text) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_open boolean := r.status::text in ('accepted', 'picked_up', 'inspecting', 'report_uploaded', 'valet_done');
begin
  return jsonb_build_object(
    'id', r.id, 'code', r.code, 'status', r.status, 'role', p_role, 'delivery_mode', r.delivery_mode, 'dealer_kind', r.dealer_kind,
    'dealer', (select d.name from expertise.dealers d where d.id = r.dealer_id),
    'dealer_address', (select d.address from expertise.dealers d where d.id = r.dealer_id),
    'dealer_phone', (select d.phone from expertise.dealers d where d.id = r.dealer_id),
    'appointment_at', r.appointment_at, 'package_name', r.package_name, 'created_at', r.created_at,
    'car_name', (select b.name || ' ' || m.name from core.models m join core.brands b on b.id = m.brand_id where m.id = r.model_id),
    'year', r.model_year, 'km', r.km, 'city', (select c.name from core.cities c where c.id = r.car_city_id),
    'plate', case when p_role = 'dealer' or v_open then r.plate end,
    'address', case when p_role = 'valet' and v_open then r.car_address end,
    'owner_name', case when (p_role = 'valet' and v_open) or (p_role = 'dealer' and r.delivery_mode = 'self') then r.owner_name end,
    'owner_phone', case when (p_role = 'valet' and v_open) or (p_role = 'dealer' and r.delivery_mode = 'self') then r.owner_phone end,
    'form_signed', exists (select 1 from expertise.request_forms f where f.request_id = r.id and f.signed_path is not null),
    'form_answered', (select count(*) from expertise.declarations x where x.request_id = r.id),
    'has_differences', r.has_differences, 'decision', r.requester_decision,
    'report_count', (select count(*) from expertise.reports x where x.request_id = r.id),
    'pickup_photos', (select count(*) from expertise.request_photos x where x.request_id = r.id and x.phase = 'pickup'),
    'return_photos', (select count(*) from expertise.request_photos x where x.request_id = r.id and x.phase = 'return'),
    'valet_form_done', exists (select 1 from expertise.valet_forms x where x.request_id = r.id),
    'min_photos', expertise._num('expertise.min_photos'),
    'can_form', expertise._is_form_actor(r) and r.status::text in ('approved', 'assigned', 'accepted', 'picked_up', 'inspecting'),
    'can_result', expertise._is_result_actor(r) and r.status::text in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done')
                  and r.requester_decision is null);
end $$;
revoke all on function expertise._partner_job(expertise.requests, text) from public, anon, authenticated;

-- Panel: kendi işlerim (vale: atandığı işler; franchise bayi: bayisine gelen işler)
create or replace function api.partner_jobs() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_dealer uuid := expertise._dealer_of(auth.uid());
begin
  if expertise._is_valet(auth.uid()) then
    return coalesce((select jsonb_agg(expertise._partner_job(r, 'valet') order by r.created_at desc)
        from expertise.requests r where r.valet_id = auth.uid()
         and r.status::text in ('assigned', 'accepted', 'picked_up', 'inspecting', 'report_uploaded', 'valet_done')), '[]'::jsonb);
  elsif v_dealer is not null then
    return coalesce((select jsonb_agg(expertise._partner_job(r, 'dealer') order by coalesce(r.appointment_at, r.created_at) desc)
        from expertise.requests r where r.dealer_id = v_dealer and r.dealer_kind = 'franchise'
         and (r.status::text in ('picked_up', 'inspecting', 'report_uploaded', 'valet_done', 'completed')
              or (r.delivery_mode = 'self' and r.status::text = 'approved'))), '[]'::jsonb);
  end if;
  raise exception 'Vale ya da bayi hesabı gerekli' using errcode = 'insufficient_privilege';
end $$;

-- ---------- Yetkiler ----------
revoke execute on function
  api.list_form_items(), api.get_guarantee_page(text), api.guarantee_set_refund_iban(text, text, text), api.guarantee_dispute(text, text),
  api.get_my_guarantee_link(uuid), api.my_expertise_result(uuid), api.decide_expertise_result(uuid, text),
  api.get_request_form(uuid), api.save_request_form(uuid, jsonb, text), api.submit_expertise_result(uuid, boolean, jsonb, text),
  api.admin_guarantees(uuid[]), api.admin_expertise_result(uuid), api.admin_set_guarantee_received(uuid, boolean, text),
  api.admin_guarantee_refund_done(uuid, text), api.admin_reveal_guarantee_iban(uuid, text), api.admin_settle_expertise(uuid, text, text),
  api.admin_form_items(), api.admin_save_form_group(uuid, text, int, boolean), api.admin_save_form_item(uuid, uuid, text, int, boolean),
  api.partner_me(), api.partner_jobs()
  from public, anon;
grant execute on function
  api.get_my_guarantee_link(uuid), api.my_expertise_result(uuid), api.decide_expertise_result(uuid, text),
  api.get_request_form(uuid), api.save_request_form(uuid, jsonb, text), api.submit_expertise_result(uuid, boolean, jsonb, text),
  api.admin_guarantees(uuid[]), api.admin_expertise_result(uuid), api.admin_set_guarantee_received(uuid, boolean, text),
  api.admin_guarantee_refund_done(uuid, text), api.admin_reveal_guarantee_iban(uuid, text), api.admin_settle_expertise(uuid, text, text),
  api.admin_form_items(), api.admin_save_form_group(uuid, text, int, boolean), api.admin_save_form_item(uuid, uuid, text, int, boolean),
  api.partner_me(), api.partner_jobs()
  to authenticated;
-- Araç sahibi üye değil: bağlantı sayfası işlevleri anon'a da açık (gizli bağlantı)
grant execute on function
  api.list_form_items(), api.get_guarantee_page(text), api.guarantee_set_refund_iban(text, text, text), api.guarantee_dispute(text, text)
  to anon, authenticated;
revoke all on function expertise._mask_plate(text), expertise._setting_bool(text), expertise._is_form_actor(expertise.requests),
  expertise._is_result_actor(expertise.requests), expertise.create_guarantee(), expertise.guard_request_flow(),
  expertise.after_request_change() from public, anon, authenticated;
