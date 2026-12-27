-- 0062 Fatura (entegratör yapısı, KAPALI başlar)
-- Onaylı tasarım (28 Aralık):
--   * Fatura kalemi, ücret cüzdandan gerçekten alındığında doğar: ilan/premium, ekspertiz hizmet bedeli,
--     modül ücreti (aracılık bedeli), kurumsal paket satışı. Cüzdana para yükleme faturalanmaz.
--   * Alıcı: bireysel = ad soyad + T.C. + adres; kurumsal = unvan + vergi dairesi + vergi no + adres. T.C. şifreli.
--   * Bilgi yoksa kalem "bilgi bekliyor" olur, üyeye bildirim gider, hizmet DURMAZ.
--   * İade olursa iade faturası (ya da henüz kesilmemişse iptal); defter kaydı hiç silinmez.
--   * Entegratör seçilmedi: sunucu işlevleri hazır, gönderen kod sağlayıcı seçilince yazılır.
--   * invoice.enabled=false: uygulanınca hiçbir akış değişmez, kalem açılmaz.
-- NOT (sonraya): kurumsal indirim oranları ve ödeme hizmeti bedelinin faturada ayrı satırı bu sürümde YOK.

-- ============================================================ 1) Ayarlar
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('invoice.enabled',            'false',  'boolean', 'finance', false, 'Fatura kalemleri oluşturulsun mu (kapalıyken hiçbir kalem açılmaz)'),
  ('invoice.provider',           '"none"', 'text',    'finance', false, 'Fatura entegratörü (none = bağlı değil; kalemler kuyrukta bekler)'),
  ('invoice.vat_rate',           '20',     'number',  'finance', false, 'KDV oranı (%); muhasebeciyle doğrulanacak'),
  ('invoice.prices_include_vat', 'true',   'boolean', 'finance', false, 'Sitedeki ücretler KDV dahil mi'),
  ('invoice.max_attempts',       '5',      'number',  'finance', false, 'Entegratöre gönderme en çok kaç kez denensin')
on conflict (key) do nothing;

-- ============================================================ 2) Eylemler (düğme düğme yetki)
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.invoice.list',     'finance', 'Faturalar', 'Fatura kalemlerini ve durumlarını görür',                    'view',    false, 10),
  ('finance.invoice.retry',    'finance', 'Faturalar', 'Hatalı ya da bekleyen faturayı yeniden gönderime alır',      'edit',    false, 20),
  ('finance.invoice.cancel',   'finance', 'Faturalar', 'Kesilmemiş fatura kalemini iptal eder (gerekçe zorunlu)',   'approve', false, 30),
  ('finance.invoice.settings', 'finance', 'Faturalar', 'Fatura ayarlarını değiştirir (açma, KDV, entegratör)',      'approve', false, 40)
on conflict (key) do nothing;

-- ============================================================ 3) Tablolar
create table finance.invoice_profiles (
  user_id    uuid primary key references core.profiles(id) on delete cascade,
  kind       text not null check (kind in ('individual', 'corporate')),
  name       text not null check (length(trim(name)) between 3 and 200),
  tc_enc     bytea,
  tc_last4   text,
  tax_office text,
  tax_no     text check (tax_no is null or tax_no ~ '^[0-9]{10}$'),
  address    text not null check (length(trim(address)) between 10 and 500),
  updated_at timestamptz not null default now(),
  check ((kind = 'individual' and tc_enc is not null) or (kind = 'corporate' and tax_no is not null and nullif(trim(tax_office), '') is not null))
);
alter table finance.invoice_profiles enable row level security;
revoke all on finance.invoice_profiles from public, anon, authenticated;

create table finance.invoices (
  id                  uuid primary key default gen_random_uuid(),
  code                text not null unique default ('FTR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6))),
  user_id             uuid not null references core.profiles(id),
  item_kind           text not null check (item_kind in ('listing', 'premium', 'package', 'expertise', 'module')),
  is_credit_note      boolean not null default false,
  original_invoice_id uuid references finance.invoices(id),
  source_journal_id   uuid not null unique references finance.journals(id),
  ref_kind            text,
  ref_id              text,
  description         text not null,
  vat_rate            numeric(5,2) not null,
  net_amount          numeric(14,2) not null,
  vat_amount          numeric(14,2) not null,
  total_amount        numeric(14,2) not null check (total_amount > 0),
  status              text not null default 'pending'
                        check (status in ('pending', 'info_needed', 'sent', 'issued', 'failed', 'cancelled')),
  buyer_kind          text,
  buyer_name          text,
  buyer_tc_enc        bytea,
  buyer_tc_last4      text,
  buyer_tax_office    text,
  buyer_tax_no        text,
  buyer_address       text,
  provider            text,
  provider_ref        text,
  invoice_no          text,
  pdf_url             text,
  attempts            integer not null default 0,
  next_attempt_at     timestamptz,
  last_error          text,
  cancel_note         text,
  cancelled_by        uuid references core.profiles(id),
  created_at          timestamptz not null default now(),
  issued_at           timestamptz,
  updated_at          timestamptz not null default now(),
  check (total_amount = net_amount + vat_amount),
  check ((is_credit_note) = (original_invoice_id is not null))
);
create index invoices_user_idx   on finance.invoices (user_id, created_at desc);
create index invoices_status_idx on finance.invoices (status, next_attempt_at);
alter table finance.invoices enable row level security;
revoke all on finance.invoices from public, anon, authenticated;

create trigger invoices_touch before update on finance.invoices
  for each row execute function core.touch_updated_at();

-- Kesilmiş (issued) fatura değişmez; yalnızca iade faturasıyla düzeltilir. Silinemez.
create or replace function finance.invoices_guard() returns trigger
language plpgsql set search_path = pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Fatura kayıtları silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status = 'issued' and (new.status <> 'issued' or new.total_amount <> old.total_amount
     or new.invoice_no is distinct from old.invoice_no or new.user_id <> old.user_id) then
    raise exception 'Kesilmiş fatura değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status = 'cancelled' and new.status <> 'cancelled' then
    raise exception 'İptal edilmiş kalem geri açılamaz' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger invoices_guard_trg before update or delete on finance.invoices
  for each row execute function finance.invoices_guard();
revoke all on function finance.invoices_guard() from public, anon, authenticated;

-- ============================================================ 4) İç işlevler
create or replace function finance._inv_setting(p_key text) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select value from core.settings where key = p_key
$$;
revoke all on function finance._inv_setting(text) from public, anon, authenticated;

-- Kalemin alıcı bilgisini profilden kopyalar ve "bekliyor" yapar
create or replace function finance._inv_apply_profile(p_invoice uuid) returns boolean
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare i finance.invoices; p finance.invoice_profiles;
begin
  select * into i from finance.invoices where id = p_invoice for update;
  if not found or i.status not in ('info_needed', 'pending') then return false; end if;
  select * into p from finance.invoice_profiles where user_id = i.user_id;
  if not found then return false; end if;
  update finance.invoices set
    buyer_kind = p.kind, buyer_name = p.name, buyer_tc_enc = p.tc_enc, buyer_tc_last4 = p.tc_last4,
    buyer_tax_office = p.tax_office, buyer_tax_no = p.tax_no, buyer_address = p.address,
    status = 'pending', next_attempt_at = now()
  where id = p_invoice;
  return true;
end $$;
revoke all on function finance._inv_apply_profile(uuid) from public, anon, authenticated;

-- Defter kaydından fatura kalemi açar (yalnızca invoice.enabled açıkken)
create or replace function finance._inv_from_journal(j finance.journals) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare
  v_kind text; v_user uuid; v_amount numeric(14,2); v_rate numeric(5,2); v_incl boolean;
  v_net numeric(14,2); v_vat numeric(14,2); v_total numeric(14,2);
  v_rev uuid; v_id uuid; v_orig finance.invoices; v_status text; v_desc text;
begin
  if coalesce((finance._inv_setting('invoice.enabled'))::text = 'true', false) is not true then return; end if;
  v_kind := case j.type when 'listing_fee' then 'listing' when 'premium_fee' then 'premium'
                        when 'package_fee' then 'package' when 'expertise_fee' then 'expertise'
                        when 'capture' then 'module' else null end;
  if j.type <> 'refund' and v_kind is null then return; end if;

  select id into v_rev from finance.accounts where kind = 'company_revenue';
  select a.owner_id into v_user from finance.postings p join finance.accounts a on a.id = p.account_id
   where p.journal_id = j.id and a.kind = 'wallet' limit 1;
  if v_user is null then return; end if;

  v_rate := coalesce((finance._inv_setting('invoice.vat_rate') #>> '{}')::numeric, 20);
  v_incl := coalesce((finance._inv_setting('invoice.prices_include_vat') #>> '{}')::boolean, true);

  if j.type = 'refund' then
    -- şirket gelirinden çıkan tutar; asıl işlem için açılmış fatura var mı
    select -coalesce(sum(amount), 0) into v_amount from finance.postings where journal_id = j.id and account_id = v_rev;
    if v_amount <= 0 or j.related_journal_id is null then return; end if;
    select * into v_orig from finance.invoices where source_journal_id = j.related_journal_id and not is_credit_note;
    if not found then return; end if;
    if v_orig.status in ('pending', 'info_needed', 'failed') and v_amount >= v_orig.total_amount then
      update finance.invoices set status = 'cancelled', cancel_note = 'Tam iade: kesilmeden iptal edildi' where id = v_orig.id;
      return;
    end if;
    if v_orig.status = 'cancelled' then return; end if;
    v_kind := v_orig.item_kind; v_desc := 'İade faturası: ' || v_orig.description;
    v_total := least(v_amount, v_orig.total_amount);
  else
    select coalesce(sum(amount), 0) into v_amount from finance.postings where journal_id = j.id and account_id = v_rev;
    if v_amount <= 0 then return; end if;
    v_desc := coalesce(j.description, v_kind);
    v_total := v_amount;
  end if;

  if v_incl then
    v_net := round(v_total / (1 + v_rate / 100), 2); v_vat := v_total - v_net;
  else
    v_net := v_total; v_vat := round(v_total * v_rate / 100, 2); v_total := v_net + v_vat;
  end if;

  v_status := case when exists (select 1 from finance.invoice_profiles where user_id = v_user) then 'pending' else 'info_needed' end;

  insert into finance.invoices (user_id, item_kind, is_credit_note, original_invoice_id, source_journal_id,
                                ref_kind, ref_id, description, vat_rate, net_amount, vat_amount, total_amount, status, next_attempt_at)
  values (v_user, v_kind, j.type = 'refund', v_orig.id, j.id, j.ref_kind, j.ref_id, v_desc, v_rate, v_net, v_vat, v_total,
          'info_needed', null)
  on conflict (source_journal_id) do nothing
  returning id into v_id;
  if v_id is null then return; end if;

  if v_status = 'pending' then
    perform finance._inv_apply_profile(v_id);
  else
    perform core.notify(v_user, 'invoice', 'Fatura bilgilerini gir',
      'Faturanın kesilebilmesi için fatura bilgilerini (ad, T.C. ya da vergi no, adres) gir. Hizmetin devam eder.',
      '/hesabim/faturalarim', 'invoice_info:' || v_user::text);
  end if;
end $$;
revoke all on function finance._inv_from_journal(finance.journals) from public, anon, authenticated;

-- Defter hatası fatura yüzünden ASLA engellenmez
create or replace function finance.journals_to_invoice() returns trigger
language plpgsql security definer set search_path = finance, core, pg_temp as $$
begin
  begin
    perform finance._inv_from_journal(new);
  exception when others then
    insert into core.job_log (job, ok, detail)
    values ('invoice_item', false, jsonb_build_object('journal', new.id, 'error', sqlerrm, 'state', sqlstate));
  end;
  return null;
end $$;
revoke all on function finance.journals_to_invoice() from public, anon, authenticated;

-- Postings, journal'dan SONRA yazıldığı için tetikleyici ertelenir (kısıt tetikleyicisi, işlem sonunda)
create constraint trigger journals_invoice_trg after insert on finance.journals
  deferrable initially deferred for each row execute function finance.journals_to_invoice();

-- ============================================================ 5) Üye işlevleri
create or replace function api.my_invoice_profile() returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare p finance.invoice_profiles;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into p from finance.invoice_profiles where user_id = auth.uid();
  if not found then return jsonb_build_object('exists', false); end if;
  return jsonb_build_object('exists', true, 'kind', p.kind, 'name', p.name, 'tc_last4', p.tc_last4,
    'tax_office', p.tax_office, 'tax_no', p.tax_no, 'address', p.address);
end $$;

create or replace function api.save_invoice_profile(p_kind text, p_name text, p_tc text, p_tax_office text,
                                                    p_tax_no text, p_address text) returns jsonb
language plpgsql security definer set search_path = finance, core, extensions, pg_temp as $$
declare v_uid uuid := auth.uid(); v_tc text := regexp_replace(coalesce(p_tc, ''), '\s', '', 'g'); v_old finance.invoice_profiles;
        v_enc bytea; v_last4 text; r record; v_n int := 0;
begin
  if v_uid is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if p_kind not in ('individual', 'corporate') then raise exception 'Fatura türü geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if length(trim(coalesce(p_name, ''))) < 3 then raise exception 'Ad soyad ya da unvan en az 3 karakter olmalı' using errcode = 'invalid_parameter_value'; end if;
  if length(trim(coalesce(p_address, ''))) < 10 then raise exception 'Adres en az 10 karakter olmalı' using errcode = 'invalid_parameter_value'; end if;
  select * into v_old from finance.invoice_profiles where user_id = v_uid;
  if p_kind = 'individual' then
    if v_tc = '' and v_old.tc_enc is not null and v_old.kind = 'individual' then
      v_enc := v_old.tc_enc; v_last4 := v_old.tc_last4;       -- boş bırakılırsa eski T.C. korunur
    else
      if not core.valid_tc(v_tc) then raise exception 'T.C. kimlik numarası geçersiz' using errcode = 'invalid_parameter_value'; end if;
      v_enc := pgp_sym_encrypt(v_tc, core._pii_key()); v_last4 := right(v_tc, 4);
    end if;
    insert into finance.invoice_profiles (user_id, kind, name, tc_enc, tc_last4, tax_office, tax_no, address)
    values (v_uid, 'individual', trim(p_name), v_enc, v_last4, null, null, trim(p_address))
    on conflict (user_id) do update set kind = 'individual', name = excluded.name, tc_enc = excluded.tc_enc,
      tc_last4 = excluded.tc_last4, tax_office = null, tax_no = null, address = excluded.address, updated_at = now();
  else
    if coalesce(p_tax_no, '') !~ '^[0-9]{10}$' then raise exception 'Vergi numarası 10 rakam olmalı' using errcode = 'invalid_parameter_value'; end if;
    if length(trim(coalesce(p_tax_office, ''))) < 2 then raise exception 'Vergi dairesi gerekli' using errcode = 'invalid_parameter_value'; end if;
    insert into finance.invoice_profiles (user_id, kind, name, tc_enc, tc_last4, tax_office, tax_no, address)
    values (v_uid, 'corporate', trim(p_name), null, null, trim(p_tax_office), p_tax_no, trim(p_address))
    on conflict (user_id) do update set kind = 'corporate', name = excluded.name, tc_enc = null, tc_last4 = null,
      tax_office = excluded.tax_office, tax_no = excluded.tax_no, address = excluded.address, updated_at = now();
  end if;
  -- bilgi bekleyen kalemler kuyruğa girer
  for r in select id from finance.invoices where user_id = v_uid and status = 'info_needed' order by created_at loop
    if finance._inv_apply_profile(r.id) then v_n := v_n + 1; end if;
  end loop;
  return jsonb_build_object('ok', true, 'queued', v_n);
end $$;

create or replace function api.my_invoices(p_limit integer default 20, p_offset integer default 0) returns jsonb
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select jsonb_build_object(
    'needs_info', exists (select 1 from finance.invoices where user_id = auth.uid() and status = 'info_needed'),
    'items', coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'code', x.code, 'kind', x.item_kind, 'credit_note', x.is_credit_note, 'description', x.description,
      'total', x.total_amount, 'net', x.net_amount, 'vat', x.vat_amount, 'vat_rate', x.vat_rate,
      'status', x.status, 'invoice_no', x.invoice_no,
      'pdf_url', case when x.status = 'issued' then x.pdf_url end,
      'created_at', x.created_at, 'issued_at', x.issued_at) order by x.created_at desc), '[]'::jsonb))
  from (select * from finance.invoices where user_id = auth.uid() and status <> 'cancelled'
         order by created_at desc
         limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x
$$;

-- ============================================================ 6) Sunucu işlevleri (yalnızca service_role)
create or replace function api.invoice_claim(p_limit integer default 10) returns jsonb
language plpgsql security definer set search_path = finance, core, extensions, pg_temp as $$
declare v_on boolean; v_prov text; v_max int; v_out jsonb := '[]'::jsonb; r finance.invoices;
begin
  v_on := coalesce((finance._inv_setting('invoice.enabled') #>> '{}')::boolean, false);
  v_prov := coalesce(finance._inv_setting('invoice.provider') #>> '{}', 'none');
  v_max := coalesce((finance._inv_setting('invoice.max_attempts') #>> '{}')::int, 5);
  if not v_on or v_prov = 'none' then return jsonb_build_object('provider', v_prov, 'items', '[]'::jsonb); end if;
  -- takılı 'sent' (10 dk) geri sıraya
  update finance.invoices set status = 'pending', next_attempt_at = now()
   where status = 'sent' and updated_at < now() - interval '10 minutes';
  for r in
    select * from finance.invoices
     where status in ('pending', 'failed') and attempts < v_max and coalesce(next_attempt_at, now()) <= now()
       and buyer_name is not null
     order by created_at limit least(greatest(coalesce(p_limit, 10), 1), 50) for update skip locked
  loop
    update finance.invoices set status = 'sent', attempts = attempts + 1, provider = v_prov where id = r.id;
    v_out := v_out || jsonb_build_object(
      'id', r.id, 'code', r.code, 'kind', r.item_kind, 'credit_note', r.is_credit_note,
      'original_invoice_no', (select o.invoice_no from finance.invoices o where o.id = r.original_invoice_id),
      'description', r.description, 'net', r.net_amount, 'vat', r.vat_amount, 'total', r.total_amount, 'vat_rate', r.vat_rate,
      'buyer', jsonb_build_object('kind', r.buyer_kind, 'name', r.buyer_name,
        'tc', case when r.buyer_tc_enc is not null then pgp_sym_decrypt(r.buyer_tc_enc, core._pii_key()) end,
        'tax_office', r.buyer_tax_office, 'tax_no', r.buyer_tax_no, 'address', r.buyer_address),
      'attempt', r.attempts + 1);
  end loop;
  return jsonb_build_object('provider', v_prov, 'items', v_out);
end $$;

create or replace function api.invoice_mark(p_id uuid, p_ok boolean, p_invoice_no text default null,
                                            p_pdf_url text default null, p_ref text default null,
                                            p_error text default null) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare i finance.invoices; v_max int;
begin
  select * into i from finance.invoices where id = p_id for update;
  if not found or i.status <> 'sent' then return; end if;
  v_max := coalesce((finance._inv_setting('invoice.max_attempts') #>> '{}')::int, 5);
  if p_ok then
    if coalesce(trim(p_invoice_no), '') = '' then raise exception 'Fatura numarası gerekli' using errcode = 'invalid_parameter_value'; end if;
    if p_pdf_url is not null and p_pdf_url !~ '^https://' then raise exception 'PDF adresi https olmalı' using errcode = 'invalid_parameter_value'; end if;
    update finance.invoices set status = 'issued', invoice_no = trim(p_invoice_no), pdf_url = p_pdf_url,
           provider_ref = p_ref, issued_at = now(), last_error = null, next_attempt_at = null where id = p_id;
    perform core.notify(i.user_id, 'invoice', case when i.is_credit_note then 'İade faturan kesildi' else 'Faturan kesildi' end,
      i.description, '/hesabim/faturalarim', 'invoice_issued:' || p_id::text);
  else
    update finance.invoices set status = 'failed', last_error = left(coalesce(p_error, 'Bilinmeyen hata'), 500),
           next_attempt_at = case when i.attempts >= v_max then null else now() + make_interval(mins => i.attempts * 10) end
     where id = p_id;
  end if;
end $$;

revoke all on function api.invoice_claim(integer), api.invoice_mark(uuid, boolean, text, text, text, text)
  from public, anon, authenticated;
grant execute on function api.invoice_claim(integer), api.invoice_mark(uuid, boolean, text, text, text, text) to service_role;

-- ============================================================ 7) Yönetici işlevleri
create or replace function api.admin_invoices(p_tab text default 'all', p_q text default null,
                                              p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_action_any('finance.invoice.list') then
    raise exception 'Faturaları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select jsonb_build_object('all', count(*), 'pending', count(*) filter (where status = 'pending'),
    'info_needed', count(*) filter (where status = 'info_needed'), 'sent', count(*) filter (where status = 'sent'),
    'issued', count(*) filter (where status = 'issued'), 'failed', count(*) filter (where status = 'failed'),
    'cancelled', count(*) filter (where status = 'cancelled')) into v_counts from finance.invoices;
  select count(*) into v_total from finance.invoices i join core.profiles p on p.id = i.user_id
   where (p_tab = 'all' or i.status = p_tab)
     and (v_q is null or i.code ilike '%' || v_q || '%' or coalesce(i.invoice_no, '') ilike '%' || v_q || '%'
          or p.full_name ilike '%' || v_q || '%' or coalesce(i.buyer_name, '') ilike '%' || v_q || '%');
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', x.id, 'code', x.code, 'kind', x.item_kind, 'credit_note', x.is_credit_note, 'description', x.description,
    'total', x.total_amount, 'net', x.net_amount, 'vat', x.vat_amount, 'status', x.status,
    'member', x.full_name, 'buyer_name', x.buyer_name, 'buyer_kind', x.buyer_kind, 'tc_last4', x.buyer_tc_last4,
    'tax_no', x.buyer_tax_no, 'invoice_no', x.invoice_no, 'attempts', x.attempts, 'last_error', x.last_error,
    'provider', x.provider, 'created_at', x.created_at, 'issued_at', x.issued_at, 'cancel_note', x.cancel_note
  ) order by x.created_at desc), '[]'::jsonb) into v_items
  from (select i.*, p.full_name from finance.invoices i join core.profiles p on p.id = i.user_id
         where (p_tab = 'all' or i.status = p_tab)
           and (v_q is null or i.code ilike '%' || v_q || '%' or coalesce(i.invoice_no, '') ilike '%' || v_q || '%'
                or p.full_name ilike '%' || v_q || '%' or coalesce(i.buyer_name, '') ilike '%' || v_q || '%')
         order by i.created_at desc
         limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items,
    'enabled', coalesce((finance._inv_setting('invoice.enabled') #>> '{}')::boolean, false),
    'provider', coalesce(finance._inv_setting('invoice.provider') #>> '{}', 'none'));
end $$;

create or replace function api.admin_invoice_retry(p_id uuid) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare i finance.invoices;
begin
  if not core.has_action('finance.invoice.retry') then
    raise exception 'Faturayı yeniden gönderime alma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into i from finance.invoices where id = p_id for update;
  if not found then raise exception 'Fatura kalemi bulunamadı' using errcode = 'no_data_found'; end if;
  if i.status not in ('failed', 'pending') then
    raise exception 'Yalnızca hatalı ya da bekleyen kalem yeniden gönderilebilir' using errcode = 'check_violation';
  end if;
  if i.buyer_name is null then raise exception 'Alıcı bilgisi yok' using errcode = 'check_violation'; end if;
  update finance.invoices set status = 'pending', attempts = 0, next_attempt_at = now(), last_error = null where id = p_id;
  perform core.write_audit('finance.invoice.retry', 'invoice', p_id::text);
end $$;

create or replace function api.admin_invoice_cancel(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare i finance.invoices;
begin
  if not core.has_action('finance.invoice.cancel') then
    raise exception 'Faturayı iptal etme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if length(trim(coalesce(p_note, ''))) < 5 then raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value'; end if;
  select * into i from finance.invoices where id = p_id for update;
  if not found then raise exception 'Fatura kalemi bulunamadı' using errcode = 'no_data_found'; end if;
  if i.status not in ('pending', 'info_needed', 'failed') then
    raise exception 'Gönderilmiş ya da kesilmiş fatura iptal edilemez (iade faturası gerekir)' using errcode = 'check_violation';
  end if;
  update finance.invoices set status = 'cancelled', cancel_note = trim(p_note), cancelled_by = auth.uid() where id = p_id;
  perform core.write_audit('finance.invoice.cancel', 'invoice', p_id::text, null, jsonb_build_object('note', trim(p_note)));
end $$;

create or replace function api.admin_invoice_settings() returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
begin
  if not core.has_action_any('finance.invoice.list') then
    raise exception 'Fatura ayarlarını görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_object_agg(key, value) from core.settings where key like 'invoice.%'), '{}'::jsonb);
end $$;

create or replace function api.admin_invoice_set_settings(p jsonb) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare k text; v jsonb; v_old jsonb;
begin
  if not core.has_action('finance.invoice.settings') then
    raise exception 'Fatura ayarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  for k, v in select * from jsonb_each(p) loop
    if k not in ('invoice.enabled', 'invoice.provider', 'invoice.vat_rate', 'invoice.prices_include_vat', 'invoice.max_attempts') then
      raise exception 'Bilinmeyen ayar: %', k using errcode = 'invalid_parameter_value';
    end if;
    if k in ('invoice.enabled', 'invoice.prices_include_vat') and jsonb_typeof(v) <> 'boolean' then
      raise exception '% açık/kapalı olmalı', k using errcode = 'invalid_parameter_value'; end if;
    if k = 'invoice.vat_rate' and (jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 0 and 100) then
      raise exception 'KDV oranı 0-100 arası olmalı' using errcode = 'invalid_parameter_value'; end if;
    if k = 'invoice.max_attempts' and (jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 1 and 20) then
      raise exception 'Deneme sayısı 1-20 arası olmalı' using errcode = 'invalid_parameter_value'; end if;
    if k = 'invoice.provider' and (jsonb_typeof(v) <> 'string' or (v #>> '{}') !~ '^[a-z0-9_]{2,30}$') then
      raise exception 'Sağlayıcı adı geçersiz' using errcode = 'invalid_parameter_value'; end if;
    select value into v_old from core.settings where key = k;
    update core.settings set value = v, updated_at = now(), updated_by = auth.uid() where key = k;
    insert into core.settings_history (key, old_value, new_value, changed_by) values (k, v_old, v, auth.uid());
    perform core.write_audit('finance.invoice.setting', 'settings', k, to_jsonb(v_old), v);
  end loop;
end $$;

revoke all on function api.my_invoice_profile(), api.save_invoice_profile(text, text, text, text, text, text),
  api.my_invoices(integer, integer), api.admin_invoices(text, text, integer, integer),
  api.admin_invoice_retry(uuid), api.admin_invoice_cancel(uuid, text),
  api.admin_invoice_settings(), api.admin_invoice_set_settings(jsonb) from public, anon;
grant execute on function api.my_invoice_profile(), api.save_invoice_profile(text, text, text, text, text, text),
  api.my_invoices(integer, integer), api.admin_invoices(text, text, integer, integer),
  api.admin_invoice_retry(uuid), api.admin_invoice_cancel(uuid, text),
  api.admin_invoice_settings(), api.admin_invoice_set_settings(jsonb) to authenticated;
