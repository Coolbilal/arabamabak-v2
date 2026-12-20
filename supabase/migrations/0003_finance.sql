-- =====================================================================
-- 0003 FİNANS: cüzdan, defter, bloke, ödeme
-- Tasarım belgesi: bölüm 4 ve 12 (cüzdan ekranı).
-- Kurallar:
--  * Defter yalnızca eklenir; güncelleme ve silme veritabanı düzeyinde engellenir.
--  * Her işlem (journal) kendi içinde sıfıra toplanır.
--  * Her işlemin tekil anahtarı vardır; aynı anahtar ikinci kez gelirse yeni kayıt açılmaz.
--  * Üye cüzdanının kullanılabilir ya da bloke bakiyesi eksiye düşemez.
--  * İstemci hiçbir finans tablosuna yazamaz; yalnızca api şemasındaki işlevleri çağırır.
-- =====================================================================

-- ---------- Tipler ----------
create type finance.account_kind   as enum ('wallet', 'company_revenue', 'provider_clearing');
create type finance.bucket         as enum ('available', 'held');
create type finance.hold_status    as enum ('active', 'released', 'captured');
create type finance.payment_status as enum ('pending', 'succeeded', 'failed');

-- ---------- Hesaplar ----------
create table finance.accounts (
  id         uuid primary key default gen_random_uuid(),
  kind       finance.account_kind not null,
  owner_id   uuid references core.profiles(id),
  created_at timestamptz not null default now(),
  check ((kind = 'wallet') = (owner_id is not null))
);
create unique index accounts_one_wallet_per_user on finance.accounts (owner_id) where kind = 'wallet';
create unique index accounts_one_per_system_kind on finance.accounts (kind) where kind <> 'wallet';

insert into finance.accounts (kind) values ('company_revenue'), ('provider_clearing');

-- ---------- Defter ----------
create table finance.journals (
  id                 uuid primary key default gen_random_uuid(),
  seq                bigint generated always as identity unique,
  type               text not null check (type in
                       ('topup', 'hold', 'release', 'capture', 'listing_fee', 'premium_fee',
                        'package_fee', 'expertise_fee', 'refund', 'adjustment')),
  description        text,
  idempotency_key    text not null unique,
  ref_kind           text,
  ref_id             text,
  related_journal_id uuid references finance.journals(id),
  created_by         uuid,
  created_at         timestamptz not null default clock_timestamp()
);
create index journals_ref_idx     on finance.journals (ref_kind, ref_id);
create index journals_related_idx on finance.journals (related_journal_id) where related_journal_id is not null;

create table finance.postings (
  id         bigint generated always as identity primary key,
  journal_id uuid not null references finance.journals(id),
  account_id uuid not null references finance.accounts(id),
  bucket     finance.bucket not null default 'available',
  amount     numeric(14,2) not null check (amount <> 0),
  created_at timestamptz not null default clock_timestamp()
);
create index postings_account_idx on finance.postings (account_id, bucket);
create index postings_journal_idx on finance.postings (journal_id);

-- Silinmez, değiştirilemez
create trigger journals_append_only  before update or delete on finance.journals
  for each row execute function core.prevent_mutation();
create trigger postings_append_only  before update or delete on finance.postings
  for each row execute function core.prevent_mutation();
create trigger journals_no_truncate  before truncate on finance.journals
  for each statement execute function core.prevent_mutation();
create trigger postings_no_truncate  before truncate on finance.postings
  for each statement execute function core.prevent_mutation();

-- Her işlem sıfıra toplanır (işlem bitiminde denetlenir)
create or replace function finance.check_journal_balanced() returns trigger
language plpgsql security definer set search_path = finance, pg_temp as $$
begin
  if (select coalesce(sum(amount), 0) from finance.postings where journal_id = new.journal_id) <> 0 then
    raise exception 'Defter işlemi sıfıra toplanmıyor' using errcode = 'check_violation';
  end if;
  return null;
end $$;
create constraint trigger postings_balanced after insert on finance.postings
  deferrable initially deferred for each row execute function finance.check_journal_balanced();

-- Her işlemin en az bir satırı olur
create or replace function finance.check_journal_has_postings() returns trigger
language plpgsql security definer set search_path = finance, pg_temp as $$
begin
  if not exists (select 1 from finance.postings where journal_id = new.id) then
    raise exception 'Defter işleminin satırı yok' using errcode = 'check_violation';
  end if;
  return null;
end $$;
create constraint trigger journals_have_postings after insert on finance.journals
  deferrable initially deferred for each row execute function finance.check_journal_has_postings();

-- Üye cüzdanı eksiye düşemez. Hesap satırı kilitlenir, aynı anda gelen işlemler sıraya girer.
create or replace function finance.check_wallet_not_negative() returns trigger
language plpgsql security definer set search_path = finance, pg_temp as $$
declare v_kind finance.account_kind;
begin
  select kind into v_kind from finance.accounts where id = new.account_id;
  if v_kind = 'wallet' then
    perform 1 from finance.accounts where id = new.account_id for update;
    if exists (select 1 from finance.postings where account_id = new.account_id
               group by bucket having sum(amount) < 0) then
      raise exception 'Bakiye eksiye düşemez' using errcode = 'check_violation';
    end if;
  end if;
  return null;
end $$;
create trigger postings_wallet_not_negative after insert on finance.postings
  for each row execute function finance.check_wallet_not_negative();

-- ---------- Bloke kayıtları (masa blokeleri) ----------
create table finance.holds (
  id                 uuid primary key default gen_random_uuid(),
  account_id         uuid not null references finance.accounts(id),
  amount             numeric(14,2) not null check (amount > 0),
  ref_kind           text not null,
  ref_id             text not null,
  status             finance.hold_status not null default 'active',
  hold_journal_id    uuid not null references finance.journals(id),
  resolve_journal_id uuid references finance.journals(id),
  created_at         timestamptz not null default now(),
  resolved_at        timestamptz
);
create index holds_account_idx on finance.holds (account_id, status);
create index holds_ref_idx     on finance.holds (ref_kind, ref_id);

-- Bloke yalnızca aktif -> serbest ya da tahsil edildi yönünde ilerler
create or replace function finance.holds_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Bloke kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'active' then
    raise exception 'Sonuçlanmış bloke değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if new.status = 'active'
     or (new.id, new.account_id, new.amount, new.ref_kind, new.ref_id, new.hold_journal_id)
        is distinct from (old.id, old.account_id, old.amount, old.ref_kind, old.ref_id, old.hold_journal_id) then
    raise exception 'Bloke kaydında yalnızca sonuçlandırma yapılabilir' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger holds_guard before update or delete on finance.holds
  for each row execute function finance.holds_guard();

-- ---------- Ödemeler ----------
create table finance.payments (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references core.profiles(id),
  provider     text not null,
  provider_ref text,
  amount       numeric(14,2) not null check (amount > 0),
  purpose      text not null default 'topup' check (purpose in ('topup')),
  status       finance.payment_status not null default 'pending',
  journal_id   uuid references finance.journals(id),
  created_at   timestamptz not null default now(),
  completed_at timestamptz
);
create unique index payments_provider_ref_unique on finance.payments (provider, provider_ref) where provider_ref is not null;
create index payments_user_idx on finance.payments (user_id, created_at desc);

create or replace function finance.payments_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Ödeme kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'pending' then
    raise exception 'Sonuçlanmış ödeme değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.user_id, new.provider, new.amount, new.purpose)
     is distinct from (old.id, old.user_id, old.provider, old.amount, old.purpose) then
    raise exception 'Ödeme tutarı ve sahibi değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger payments_guard before update or delete on finance.payments
  for each row execute function finance.payments_guard();

-- ---------- Bakiye görünümü (defterden hesaplanır) ----------
create view finance.wallet_balances with (security_invoker = true) as
select a.id as account_id,
       a.owner_id as user_id,
       coalesce(sum(p.amount) filter (where p.bucket = 'available'), 0)::numeric(14,2) as available,
       coalesce(sum(p.amount) filter (where p.bucket = 'held'), 0)::numeric(14,2)      as held,
       coalesce(sum(p.amount), 0)::numeric(14,2)                                       as total
from finance.accounts a
left join finance.postings p on p.account_id = a.id
where a.kind = 'wallet'
group by a.id, a.owner_id;

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('wallet.min_topup',  '100',     'number', 'finance', true,  'Cüzdana en az yüklenebilecek tutar (TL)'),
  ('wallet.max_topup',  '100000',  'number', 'finance', true,  'Tek seferde en çok yüklenebilecek tutar (TL)'),
  ('payment.mode',      '"test"',  'text',   'finance', true,  'Ödeme modu: test ya da live'),
  ('payment.provider',  '"test"',  'text',   'finance', false, 'Aktif ödeme sağlayıcısı (test, paytr, ...)');

-- ---------- İç işlevler (istemci çağıramaz) ----------

-- Üyenin cüzdanını bulur, yoksa açar
create or replace function finance.wallet_of(p_user uuid) returns uuid
language plpgsql security definer set search_path = finance, pg_temp as $$
declare v_id uuid;
begin
  select id into v_id from finance.accounts where kind = 'wallet' and owner_id = p_user;
  if v_id is null then
    insert into finance.accounts (kind, owner_id) values ('wallet', p_user)
      on conflict (owner_id) where kind = 'wallet' do nothing;
    select id into v_id from finance.accounts where kind = 'wallet' and owner_id = p_user;
  end if;
  return v_id;
end $$;

create or replace function finance.system_account(p_kind finance.account_kind) returns uuid
language sql stable security definer set search_path = finance, pg_temp as $$
  select id from finance.accounts where kind = p_kind
$$;

-- Yeni üyeye cüzdan açılır
create or replace function finance.on_profile_created() returns trigger
language plpgsql security definer set search_path = finance, pg_temp as $$
begin
  perform finance.wallet_of(new.id);
  return new;
end $$;
create trigger profiles_create_wallet after insert on core.profiles
  for each row execute function finance.on_profile_created();

select finance.wallet_of(id) from core.profiles;

-- Tek yazma kapısı: işlemi ve satırlarını yazar.
-- p_lines: [{"account": uuid, "bucket": "available"|"held", "amount": sayı}, ...]
-- Aynı tekil anahtar daha önce kullanıldıysa yeni kayıt açılmaz, eski işlem döner (is_new = false).
create or replace function finance._post(
  p_type text, p_description text, p_key text, p_ref_kind text, p_ref_id text,
  p_related uuid, p_lines jsonb, p_actor uuid default null,
  out journal_id uuid, out is_new boolean
) language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare
  v_line jsonb;
begin
  if p_key is null or length(p_key) < 3 then
    raise exception 'Tekil işlem anahtarı zorunlu' using errcode = 'invalid_parameter_value';
  end if;

  -- Cüzdanları sabit sırada kilitle (kilitlenme olmasın)
  perform 1 from finance.accounts
   where id in (select (l ->> 'account')::uuid from jsonb_array_elements(p_lines) l)
   order by id for update;

  insert into finance.journals (type, description, idempotency_key, ref_kind, ref_id, related_journal_id, created_by)
  values (p_type, p_description, p_key, p_ref_kind, p_ref_id, p_related, p_actor)
  on conflict (idempotency_key) do nothing
  returning id into journal_id;

  if journal_id is null then
    select id into journal_id from finance.journals where idempotency_key = p_key;
    if (select type from finance.journals where id = journal_id) <> p_type then
      raise exception 'Bu tekil anahtar başka bir işlem türü için kullanılmış' using errcode = 'unique_violation';
    end if;
    is_new := false;
    return;
  end if;

  for v_line in select * from jsonb_array_elements(p_lines) loop
    insert into finance.postings (journal_id, account_id, bucket, amount)
    values (journal_id, (v_line ->> 'account')::uuid, (v_line ->> 'bucket')::finance.bucket, (v_line ->> 'amount')::numeric);
  end loop;
  is_new := true;
end $$;

-- Cüzdana para yükleme (ödeme sağlayıcı geçiş hesabından)
create or replace function finance.credit_wallet(
  p_user uuid, p_amount numeric, p_key text, p_ref_kind text default null, p_ref_id text default null
) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_wallet uuid := finance.wallet_of(p_user); v_res record;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post('topup', 'Cüzdan yükleme', p_key, p_ref_kind, p_ref_id, null,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('provider_clearing'), 'bucket', 'available', 'amount', -p_amount),
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', p_amount)));
  return v_res.journal_id;
end $$;

-- Masaya oturma: kullanılabilirden bloke bölümüne
create or replace function finance.place_hold(
  p_user uuid, p_amount numeric, p_ref_kind text, p_ref_id text, p_key text
) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_wallet uuid := finance.wallet_of(p_user); v_res record; v_hold uuid;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'Bloke tutarı sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post('hold', 'Masa blokesi', p_key, p_ref_kind, p_ref_id, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -p_amount),
      jsonb_build_object('account', v_wallet, 'bucket', 'held', 'amount', p_amount)));
  if v_res.is_new then
    insert into finance.holds (account_id, amount, ref_kind, ref_id, hold_journal_id)
    values (v_wallet, p_amount, p_ref_kind, p_ref_id, v_res.journal_id)
    returning id into v_hold;
  else
    select id into v_hold from finance.holds where hold_journal_id = v_res.journal_id;
  end if;
  return v_hold;
end $$;

-- Masadan ayrılma ya da satış reddi: bloke tamamen kullanılabilire döner
create or replace function finance.release_hold(p_hold uuid, p_key text) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_h finance.holds; v_res record;
begin
  select * into v_h from finance.holds where id = p_hold for update;
  if not found then raise exception 'Bloke bulunamadı' using errcode = 'no_data_found'; end if;
  if v_h.status <> 'active' then
    -- Aynı anahtarla tekrar gelen istek zararsızdır
    if exists (select 1 from finance.journals where idempotency_key = p_key and id = v_h.resolve_journal_id) then
      return v_h.resolve_journal_id;
    end if;
    raise exception 'Bloke zaten sonuçlanmış' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post('release', 'Bloke serbest bırakıldı', p_key, v_h.ref_kind, v_h.ref_id, v_h.hold_journal_id,
    jsonb_build_array(
      jsonb_build_object('account', v_h.account_id, 'bucket', 'held', 'amount', -v_h.amount),
      jsonb_build_object('account', v_h.account_id, 'bucket', 'available', 'amount', v_h.amount)));
  update finance.holds set status = 'released', resolve_journal_id = v_res.journal_id, resolved_at = now() where id = p_hold;
  return v_res.journal_id;
end $$;

-- Satış onayı: blokeden modül ücreti şirket gelirine, kalan kullanılabilire
create or replace function finance.capture_hold(p_hold uuid, p_fee numeric, p_key text) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_h finance.holds; v_res record; v_lines jsonb;
begin
  select * into v_h from finance.holds where id = p_hold for update;
  if not found then raise exception 'Bloke bulunamadı' using errcode = 'no_data_found'; end if;
  if v_h.status <> 'active' then
    if exists (select 1 from finance.journals where idempotency_key = p_key and id = v_h.resolve_journal_id) then
      return v_h.resolve_journal_id;
    end if;
    raise exception 'Bloke zaten sonuçlanmış' using errcode = 'invalid_parameter_value';
  end if;
  if p_fee is null or p_fee <= 0 or p_fee > v_h.amount then
    raise exception 'Ücret sıfırdan büyük ve bloke tutarını aşmayan bir değer olmalı' using errcode = 'invalid_parameter_value';
  end if;
  v_lines := jsonb_build_array(
    jsonb_build_object('account', v_h.account_id, 'bucket', 'held', 'amount', -v_h.amount),
    jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', p_fee));
  if v_h.amount > p_fee then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account', v_h.account_id, 'bucket', 'available', 'amount', v_h.amount - p_fee));
  end if;
  select * into v_res from finance._post('capture', 'Modül ücreti tahsil edildi', p_key, v_h.ref_kind, v_h.ref_id, v_h.hold_journal_id, v_lines);
  update finance.holds set status = 'captured', resolve_journal_id = v_res.journal_id, resolved_at = now() where id = p_hold;
  return v_res.journal_id;
end $$;

-- İlan, premium, paket, ekspertiz ücreti: kullanılabilirden şirket gelirine
create or replace function finance.charge(
  p_user uuid, p_amount numeric, p_type text, p_key text, p_ref_kind text default null, p_ref_id text default null,
  p_description text default null
) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_wallet uuid := finance.wallet_of(p_user); v_res record;
begin
  if p_type not in ('listing_fee', 'premium_fee', 'package_fee', 'expertise_fee') then
    raise exception 'Geçersiz ücret türü: %', p_type using errcode = 'invalid_parameter_value';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post(p_type, coalesce(p_description, 'Ücret'), p_key, p_ref_kind, p_ref_id, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -p_amount),
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', p_amount)));
  return v_res.journal_id;
end $$;

-- İade: özgün ücret işlemine bağlıdır; toplam iade özgün tutarı aşamaz (çift iade olmaz)
create or replace function finance.refund(
  p_original uuid, p_amount numeric, p_key text, p_description text default 'İade'
) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare
  v_orig finance.journals; v_wallet uuid; v_charged numeric; v_refunded numeric; v_res record; v_existing uuid;
begin
  select * into v_orig from finance.journals where id = p_original;
  if not found or v_orig.type not in ('listing_fee', 'premium_fee', 'package_fee', 'expertise_fee') then
    raise exception 'İade edilebilir bir ücret işlemi bulunamadı' using errcode = 'invalid_parameter_value';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select account_id into v_wallet from finance.postings p
    join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
   where p.journal_id = p_original limit 1;
  -- Aynı özgün işlem üzerindeki iadeler cüzdan kilidiyle sıraya girer
  perform 1 from finance.accounts where id = v_wallet for update;

  -- Aynı anahtarla tekrar gelen istek zararsızdır
  select id into v_existing from finance.journals where idempotency_key = p_key and type = 'refund' and related_journal_id = p_original;
  if v_existing is not null then return v_existing; end if;

  select coalesce(sum(p.amount), 0) into v_charged from finance.postings p
    where p.journal_id = p_original and p.account_id = finance.system_account('company_revenue');
  select coalesce(-sum(p.amount), 0) into v_refunded from finance.postings p
    join finance.journals j on j.id = p.journal_id
   where j.related_journal_id = p_original and j.type = 'refund'
     and p.account_id = finance.system_account('company_revenue');
  if v_refunded + p_amount > v_charged then
    raise exception 'İade toplamı özgün tutarı aşamaz (özgün %, iade edilen %)', v_charged, v_refunded
      using errcode = 'check_violation';
  end if;
  select * into v_res from finance._post('refund', p_description, p_key, v_orig.ref_kind, v_orig.ref_id, p_original,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', -p_amount),
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', p_amount)));
  return v_res.journal_id;
end $$;

-- ---------- Ödeme akışı (iç) ----------
create or replace function finance.create_payment(p_user uuid, p_provider text, p_amount numeric) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_id uuid;
begin
  insert into finance.payments (user_id, provider, amount) values (p_user, p_provider, p_amount) returning id into v_id;
  return v_id;
end $$;

-- Sağlayıcıdan başarı bildirimi gelince çağrılır. Birden çok kez gelse de para bir kez yüklenir.
create or replace function finance.complete_payment(p_payment uuid, p_provider_ref text default null) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_p finance.payments; v_journal uuid;
begin
  select * into v_p from finance.payments where id = p_payment for update;
  if not found then raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found'; end if;
  if v_p.status = 'succeeded' then return v_p.journal_id; end if;
  if v_p.status = 'failed' then
    raise exception 'Başarısız ödeme tamamlanamaz' using errcode = 'invalid_parameter_value';
  end if;
  v_journal := finance.credit_wallet(v_p.user_id, v_p.amount, 'payment:' || p_payment::text, 'payment', p_payment::text);
  update finance.payments set status = 'succeeded', provider_ref = coalesce(p_provider_ref, provider_ref),
         journal_id = v_journal, completed_at = now() where id = p_payment;
  return v_journal;
end $$;

create or replace function finance.fail_payment(p_payment uuid) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
begin
  update finance.payments set status = 'failed', completed_at = now() where id = p_payment and status = 'pending';
end $$;

-- ---------- Günlük tutarlılık kontrolü ----------
create or replace function finance.reconcile() returns table (problem text, detail text)
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) into v from (
    select 'defter_dengesiz'::text as problem, j.id::text as detail
      from finance.postings p join finance.journals j on j.id = p.journal_id
     group by j.id having sum(p.amount) <> 0
    union all
    select 'toplam_sifir_degil', sum(amount)::text from finance.postings having coalesce(sum(amount), 0) <> 0
    union all
    select 'cuzdan_eksi', a.owner_id::text || ' ' || p.bucket::text
      from finance.postings p join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
     group by a.owner_id, p.bucket having sum(p.amount) < 0
    union all
    select 'bloke_uyusmuyor', b.user_id::text
      from finance.wallet_balances b
      left join (select account_id, sum(amount) s from finance.holds where status = 'active' group by account_id) h
        on h.account_id = b.account_id
     where b.held <> coalesce(h.s, 0)
    union all
    select 'odeme_defterde_yok', id::text from finance.payments where status = 'succeeded' and journal_id is null
  ) r;
  if jsonb_array_length(v) > 0 then
    insert into core.audit_log (actor_id, action, entity, entity_id, new_value)
    values (null, 'finance.reconcile_failed', 'finance', null, v);
  end if;
  return query select x ->> 'problem', x ->> 'detail' from jsonb_array_elements(v) x;
end $$;

-- ---------- Erişim kuralları ----------
alter table finance.accounts  enable row level security;
alter table finance.journals  enable row level security;
alter table finance.postings  enable row level security;
alter table finance.holds     enable row level security;
alter table finance.payments  enable row level security;

create policy accounts_select on finance.accounts for select to authenticated
  using (owner_id = auth.uid() or core.has_permission('finance', 'view'));
create policy postings_select on finance.postings for select to authenticated
  using (core.has_permission('finance', 'view')
         or exists (select 1 from finance.accounts a where a.id = account_id and a.owner_id = auth.uid()));
create policy journals_select on finance.journals for select to authenticated
  using (core.has_permission('finance', 'view')
         or exists (select 1 from finance.postings p join finance.accounts a on a.id = p.account_id
                     where p.journal_id = journals.id and a.owner_id = auth.uid()));
create policy holds_select on finance.holds for select to authenticated
  using (core.has_permission('finance', 'view')
         or exists (select 1 from finance.accounts a where a.id = account_id and a.owner_id = auth.uid()));
create policy payments_select on finance.payments for select to authenticated
  using (user_id = auth.uid() or core.has_permission('finance', 'view'));

grant usage on schema finance to authenticated, service_role;
grant select on finance.accounts, finance.journals, finance.postings, finance.holds, finance.payments,
                finance.wallet_balances to authenticated;

-- İç işlevler yalnızca sunucu tarafı (service_role) ve diğer işlevler içindir
grant execute on function
  finance.wallet_of(uuid), finance.system_account(finance.account_kind),
  finance.credit_wallet(uuid, numeric, text, text, text),
  finance.place_hold(uuid, numeric, text, text, text),
  finance.release_hold(uuid, text), finance.capture_hold(uuid, numeric, text),
  finance.charge(uuid, numeric, text, text, text, text, text),
  finance.refund(uuid, numeric, text, text),
  finance.create_payment(uuid, text, numeric), finance.complete_payment(uuid, text),
  finance.fail_payment(uuid), finance.reconcile()
  to service_role;

-- ---------- İstemcinin çağırdığı işlevler (api) ----------

-- Üstteki üç bakiye: toplam, bloke, kullanılabilir
create or replace function api.wallet_summary()
returns table (total numeric, held numeric, available numeric)
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select coalesce(b.total, 0), coalesce(b.held, 0), coalesce(b.available, 0)
    from (select 1) x left join finance.wallet_balances b on b.user_id = auth.uid()
$$;

-- Açılır kapanır cüzdan hareketleri: işlem öncesi ve sonrası bakiye ile
create or replace function api.wallet_movements(
  p_type text default null, p_from timestamptz default null, p_to timestamptz default null,
  p_limit int default 50, p_offset int default 0
) returns table (
  journal_id uuid, created_at timestamptz, type text, description text, ref_kind text, ref_id text,
  delta_available numeric, delta_held numeric,
  available_before numeric, available_after numeric, held_before numeric, held_after numeric
)
language sql stable security definer set search_path = finance, core, pg_temp as $$
  with mine as (
    select id from finance.accounts where kind = 'wallet' and owner_id = auth.uid()
  ), per as (
    select j.id, j.seq, j.created_at, j.type, j.description, j.ref_kind, j.ref_id,
           coalesce(sum(p.amount) filter (where p.bucket = 'available'), 0) da,
           coalesce(sum(p.amount) filter (where p.bucket = 'held'), 0) dh
      from finance.postings p join finance.journals j on j.id = p.journal_id
     where p.account_id = (select id from mine)
     group by j.id
  ), run as (
    select per.*, sum(da) over (order by seq) aa, sum(dh) over (order by seq) ah from per
  )
  select id, run.created_at, run.type, run.description, run.ref_kind, run.ref_id,
         da, dh, aa - da, aa, ah - dh, ah
    from run
   where (p_type is null or run.type = p_type)
     and (p_from is null or run.created_at >= p_from)
     and (p_to is null or run.created_at < p_to)
   order by seq desc
   limit least(greatest(coalesce(p_limit, 50), 1), 200)
   offset greatest(coalesce(p_offset, 0), 0)
$$;

-- Para yükleme isteği: ödeme kaydı açılır, tutar sınırları ayarlardan okunur
create or replace function api.start_topup(p_amount numeric) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_min numeric := (core.get_setting('wallet.min_topup') #>> '{}')::numeric;
        v_max numeric := (core.get_setting('wallet.max_topup') #>> '{}')::numeric;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_amount is null or p_amount < v_min or p_amount > v_max then
    raise exception 'Yükleme tutarı % ile % TL arasında olmalı', v_min, v_max using errcode = 'invalid_parameter_value';
  end if;
  return finance.create_payment(auth.uid(), core.get_setting('payment.provider') #>> '{}', round(p_amount, 2));
end $$;

-- Yalnızca TEST modunda: sahte 3D doğrulama ekranının sunucu tarafı. Gerçek ödemede çalışmaz.
create or replace function api.test_complete_topup(p_payment uuid, p_code text) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_p finance.payments;
begin
  if (core.get_setting('payment.mode') #>> '{}') <> 'test' then
    raise exception 'Test ödemesi kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into v_p from finance.payments where id = p_payment;
  if not found or v_p.user_id <> auth.uid() or v_p.provider <> 'test' then
    raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_code is distinct from '123456' then
    raise exception 'Doğrulama kodu hatalı' using errcode = 'invalid_parameter_value';
  end if;
  perform finance.complete_payment(p_payment, 'test-' || p_payment::text);
end $$;

-- Elle düzeltme: yalnızca finans alanında onay yetkisi olan (iki adımlı doğrulamalı) yönetici; açıklama zorunlu
create or replace function api.admin_adjust_wallet(p_user uuid, p_amount numeric, p_reason text, p_key text)
returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_wallet uuid; v_res record;
begin
  if not core.has_permission('finance', 'approve') then
    raise exception 'Cüzdan düzeltme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 10 then
    raise exception 'Açıklama en az 10 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_amount is null or p_amount = 0 then
    raise exception 'Tutar sıfır olamaz' using errcode = 'invalid_parameter_value';
  end if;
  v_wallet := finance.wallet_of(p_user);
  select * into v_res from finance._post('adjustment', trim(p_reason), p_key, 'user', p_user::text, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', p_amount),
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', -p_amount)),
    auth.uid());
  if v_res.is_new then
    perform core.write_audit('wallet.adjust', 'wallets', p_user::text, null,
      jsonb_build_object('amount', p_amount, 'reason', trim(p_reason), 'journal', v_res.journal_id));
  end if;
  return v_res.journal_id;
end $$;

-- Tutarlılık raporu (finans görüntüleme yetkisi)
create or replace function api.finance_reconcile() returns table (problem text, detail text)
language plpgsql security definer set search_path = finance, core, pg_temp as $$
begin
  if not core.has_permission('finance', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return query select * from finance.reconcile();
end $$;

grant execute on function api.wallet_summary(), api.wallet_movements(text, timestamptz, timestamptz, int, int),
  api.start_topup(numeric), api.test_complete_topup(uuid, text),
  api.admin_adjust_wallet(uuid, numeric, text, text), api.finance_reconcile()
  to authenticated;

-- ---------- Güvenlik sıkılaştırma: işlev erişimi ----------
-- Postgres'te işlevler varsayılan olarak herkese açık gelir ve şema bazlı "revoke" bunu kapatmaz.
-- Bu yüzden önce tüm işlevlerden herkesin erişimi alınır, sonra gerekenler tek tek geri verilir.
alter default privileges revoke execute on functions from public;

revoke execute on all functions in schema core, finance, api from public, anon, authenticated;

-- 0001 ve 0002'de verilenlerin aynısı geri verilir
grant execute on function core.is_aal2(), core.current_staff_role(), core.is_super_admin(),
                          core.has_permission(core.permission_area, core.permission_level),
                          core.module_enabled(text),
                          core.vehicle_type_allowed(text, text), core.city_service_enabled(smallint, text)
  to anon, authenticated;
grant execute on function core.set_setting(text, jsonb), core.set_module_flag(text, boolean),
                          core.set_vehicle_type_flags(text, boolean, boolean),
                          core.set_city_service(smallint, text, boolean)
  to authenticated;

-- api işlevleri (bu dosyada tanımlananlar)
grant execute on function api.wallet_summary(), api.wallet_movements(text, timestamptz, timestamptz, int, int),
  api.start_topup(numeric), api.test_complete_topup(uuid, text),
  api.admin_adjust_wallet(uuid, numeric, text, text), api.finance_reconcile()
  to authenticated;
