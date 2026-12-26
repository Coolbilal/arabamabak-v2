-- 0045 Cüzdan para iadesi (üye bakiyesini IBAN'a çekme)
-- Kullanıcı kararları (26 Aralık): iade ilk sürümde yalnızca IBAN'a; IBAN sahibi üyenin adıyla aynı olmalı
-- (finans karşılaştırır, sistem uyarı işareti koyar); yeni yüklenen para için bekleme süresi ayarı (başlangıç 0);
-- birden çok açık talep olabilir (aylık talep sayısı sınırı ayardan); iade ücreti ayarı (başlangıç 0);
-- en az tutar ve aylık talep sayısı adminden; cüzdan sanal değer (defter), para şirket hesabında.
--
-- UYGULARKEN İKİ PARÇA (0026 gibi): önce aşağıdaki "PARÇA 1" tek satırı, sonra "PARÇA 2" (geri kalan).

-- ============================================================ PARÇA 1
alter type finance.account_kind add value if not exists 'payout_pending';

-- ============================================================ PARÇA 2

-- 1) Sistem hesabı: "iade bekliyor" (talep açılınca para cüzdandan buraya geçer, böylece ikinci kez harcanamaz)
insert into finance.accounts (kind) values ('payout_pending') on conflict do nothing;

-- 2) Yeni defter işlem türleri
alter table finance.journals drop constraint if exists journals_type_check;
alter table finance.journals add constraint journals_type_check check (type in
  ('topup', 'hold', 'release', 'capture', 'listing_fee', 'premium_fee',
   'package_fee', 'expertise_fee', 'refund', 'adjustment',
   'withdraw_request', 'withdraw_paid', 'withdraw_return'));

-- 3) Ayarlar (adminden değişir, geçmişi tutulur). Kapalı başlar: ödeme sağlayıcısı gelince açılır.
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('wallet.withdraw_enabled',       'false',  'boolean', 'finance', true, 'Üyeler cüzdan bakiyesini iade isteyebilsin mi'),
  ('wallet.withdraw_min',           '100',    'number',  'finance', true, 'En az iade tutarı (TL)'),
  ('wallet.withdraw_max',           '100000', 'number',  'finance', true, 'Tek talepte en çok iade tutarı (TL)'),
  ('wallet.withdraw_monthly_limit', '3',      'number',  'finance', true, 'Bir üyenin takvim ayında en çok kaç iade talebi açabileceği'),
  ('wallet.withdraw_fee',           '0',      'number',  'finance', true, 'İade işlem ücreti (TL, sabit; tutardan düşülür)'),
  ('wallet.withdraw_wait_hours',    '0',      'number',  'finance', true, 'Cüzdana yüklenen para kaç saat sonra iade edilebilir (0 = hemen)')
on conflict (key) do nothing;

-- 4) Yetki eylemleri (düğme düğme; rollere admin kutucukla verir, kimseye otomatik verilmez)
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.withdraw.list',        'finance', 'Üye para iadeleri', 'İade talepleri sekmesini görür',                                  'view',    false, 10),
  ('finance.withdraw.pay',         'finance', 'Üye para iadeleri', 'İadeyi öder: dekont yükler, "ödendi" işaretler',                  'approve', false, 20),
  ('finance.withdraw.reject',      'finance', 'Üye para iadeleri', 'İade talebini reddeder (gerekçe zorunlu, para cüzdana döner)',    'edit',    false, 30),
  ('finance.withdraw.reveal_iban', 'finance', 'Üye para iadeleri', 'İade IBAN''ını görür (her görüntüleme kayda geçer)',             'edit',    false, 40)
on conflict (key) do nothing;

-- 5) İç yardımcılar
-- IBAN doğrulama: TR + 24 rakam ve mod-97 sağlaması
create or replace function core._iban_valid(p text) returns boolean
language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare s text; r bigint := 0; ch text; i int;
begin
  if p is null or p !~ '^TR[0-9]{24}$' then return false; end if;
  s := substr(p, 5) || substr(p, 1, 4);
  for i in 1..length(s) loop
    ch := substr(s, i, 1);
    if ch ~ '[0-9]' then r := (r * 10 + ch::int) % 97;
    else r := (r * 100 + (ascii(ch) - 55)) % 97;
    end if;
  end loop;
  return r = 1;
end $$;

-- Ad karşılaştırma için sadeleştirme (Türkçe harfler, büyük/küçük, boşluk ve noktalama yok sayılır)
create or replace function finance._norm_name(p text) returns text
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select regexp_replace(upper(translate(coalesce(p, ''), 'çğıöşüâîûÇĞİÖŞÜÂÎÛ', 'cgiosuaiuCGIOSUAIU')), '[^A-Z]', '', 'g')
$$;

create or replace function finance._setting_num(p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((core.get_setting(p_key) #>> '{}')::numeric, p_default)
$$;

-- 6) İade talepleri tablosu
create table finance.withdrawals (
  id                 uuid primary key default gen_random_uuid(),
  code               text not null unique,
  user_id            uuid not null references core.profiles(id),
  client_key         text not null,
  amount             numeric(14,2) not null check (amount > 0),
  fee                numeric(14,2) not null default 0 check (fee >= 0),
  net                numeric(14,2) not null check (net > 0),
  iban_enc           bytea not null,
  iban_last4         text not null,
  holder_name        text not null,
  name_match         boolean not null,
  status             text not null default 'requested' check (status in ('requested', 'paid', 'rejected', 'cancelled')),
  requested_at       timestamptz not null default now(),
  request_journal_id uuid references finance.journals(id),
  final_journal_id   uuid references finance.journals(id),
  decided_by         uuid references core.profiles(id),
  decided_at         timestamptz,
  decision_note      text,
  receipt_path       text,
  receipt_name       text,
  receipt_size       integer,
  unique (user_id, client_key),
  check (net = amount - fee)
);
create index withdrawals_user_idx   on finance.withdrawals (user_id, requested_at desc);
create index withdrawals_status_idx on finance.withdrawals (status, requested_at);

alter table finance.withdrawals enable row level security;
revoke all on finance.withdrawals from public, anon, authenticated;

-- Silinmez; sonuçlanmış kayıt değişmez; tutar, IBAN ve sahibi hiç değişmez
create or replace function finance.withdrawals_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'İade kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'requested' then
    raise exception 'Sonuçlanmış iade kaydı değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.code, new.user_id, new.amount, new.fee, new.net, new.iban_enc, new.iban_last4, new.holder_name, new.requested_at)
     is distinct from (old.id, old.code, old.user_id, old.amount, old.fee, old.net, old.iban_enc, old.iban_last4, old.holder_name, old.requested_at) then
    raise exception 'İade tutarı, IBAN ve sahibi değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger withdrawals_guard before update or delete on finance.withdrawals
  for each row execute function finance.withdrawals_guard();

-- 7) Çekilebilir tutar: kullanılabilir bakiye eksi bekleme süresi dolmamış yüklemeler
create or replace function finance._withdrawable(p_user uuid) returns numeric
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select greatest(0, coalesce(b.available, 0) - coalesce((
    select sum(p.amount) from finance.postings p join finance.journals j on j.id = p.journal_id
     where p.account_id = b.account_id and p.bucket = 'available' and j.type = 'topup'
       and finance._setting_num('wallet.withdraw_wait_hours', 0) > 0
       and j.created_at > now() - finance._setting_num('wallet.withdraw_wait_hours', 0) * interval '1 hour'), 0))
    from (select 1) x left join finance.wallet_balances b on b.user_id = p_user
$$;

create or replace function finance._month_used(p_user uuid) returns integer
language sql stable security definer set search_path = finance, pg_temp as $$
  select count(*)::int from finance.withdrawals
   where user_id = p_user and status in ('requested', 'paid')
     and (requested_at at time zone 'Europe/Istanbul') >= date_trunc('month', now() at time zone 'Europe/Istanbul')
$$;

-- 8) ÜYE İŞLEVLERİ -------------------------------------------------------

create or replace function api.withdraw_info() returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_name text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select full_name into v_name from core.profiles where id = auth.uid();
  return jsonb_build_object(
    'enabled', coalesce((core.get_setting('wallet.withdraw_enabled') #>> '{}')::boolean, false),
    'min', finance._setting_num('wallet.withdraw_min', 100),
    'max', finance._setting_num('wallet.withdraw_max', 100000),
    'fee', finance._setting_num('wallet.withdraw_fee', 0),
    'wait_hours', finance._setting_num('wallet.withdraw_wait_hours', 0),
    'monthly_limit', finance._setting_num('wallet.withdraw_monthly_limit', 3),
    'month_used', finance._month_used(auth.uid()),
    'withdrawable', finance._withdrawable(auth.uid()),
    'member_name', v_name);
end $$;

-- Talep aç: tutar cüzdandan "iade bekliyor" hesabına geçer. Aynı client_key ile tekrar gelen istek aynı kaydı döndürür.
create or replace function api.request_withdrawal(p_amount numeric, p_iban text, p_holder text, p_client_key text)
returns jsonb
language plpgsql security definer set search_path = finance, core, extensions, pg_temp as $$
declare
  v_uid uuid := auth.uid();
  v_iban text := upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g'));
  v_amount numeric(14,2); v_fee numeric(14,2); v_min numeric; v_max numeric; v_limit numeric;
  v_wallet uuid; v_id uuid := gen_random_uuid(); v_code text; v_try int := 0;
  v_name text; v_exists finance.withdrawals; v_res record;
begin
  if v_uid is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if p_client_key is null or length(p_client_key) < 8 or length(p_client_key) > 80 then
    raise exception 'İstek anahtarı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_exists from finance.withdrawals where user_id = v_uid and client_key = p_client_key;
  if found then
    return jsonb_build_object('id', v_exists.id, 'code', v_exists.code, 'repeat', true);
  end if;

  if not coalesce((core.get_setting('wallet.withdraw_enabled') #>> '{}')::boolean, false) then
    raise exception 'Para iadesi şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if not (select status = 'active' from core.profiles where id = v_uid) then
    raise exception 'Hesabın aktif değil' using errcode = 'insufficient_privilege';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  v_amount := round(p_amount, 2);
  v_min := finance._setting_num('wallet.withdraw_min', 100);
  v_max := finance._setting_num('wallet.withdraw_max', 100000);
  v_fee := round(finance._setting_num('wallet.withdraw_fee', 0), 2);
  v_limit := finance._setting_num('wallet.withdraw_monthly_limit', 3);
  if v_amount < v_min or v_amount > v_max then
    raise exception 'İade tutarı % ile % TL arasında olmalı', v_min, v_max using errcode = 'invalid_parameter_value';
  end if;
  if v_amount <= v_fee then
    raise exception 'İade tutarı işlem ücretinden (% TL) büyük olmalı', v_fee using errcode = 'invalid_parameter_value';
  end if;
  if not core._iban_valid(v_iban) then
    raise exception 'IBAN geçersiz (TR ile başlayan 26 karakter, doğru sağlama basamağıyla)' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(trim(p_holder)), 0) < 5 or length(trim(p_holder)) > 80 then
    raise exception 'IBAN sahibinin adı soyadı gerekli' using errcode = 'invalid_parameter_value';
  end if;

  v_wallet := finance.wallet_of(v_uid);
  perform 1 from finance.accounts where id = v_wallet for update;   -- aynı üyenin eşzamanlı talepleri sıraya girer

  if finance._month_used(v_uid) >= v_limit then
    raise exception 'Bu ay en çok % iade talebi açabilirsin', v_limit::int using errcode = 'check_violation';
  end if;
  if v_amount > finance._withdrawable(v_uid) then
    raise exception 'İade edilebilir bakiyen yetersiz (masada bloke olan ve bekleme süresi dolmamış para çekilemez)'
      using errcode = 'check_violation';
  end if;

  select full_name into v_name from core.profiles where id = v_uid;
  loop
    v_code := 'IAD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (select 1 from finance.withdrawals where code = v_code);
    v_try := v_try + 1;
    if v_try > 20 then raise exception 'Kod üretilemedi, tekrar dene'; end if;
  end loop;

  insert into finance.withdrawals (id, code, user_id, client_key, amount, fee, net, iban_enc, iban_last4, holder_name, name_match)
  values (v_id, v_code, v_uid, p_client_key, v_amount, v_fee, v_amount - v_fee,
          pgp_sym_encrypt(v_iban, core._pii_key()), right(v_iban, 4), trim(p_holder),
          finance._norm_name(v_name) <> '' and finance._norm_name(v_name) = finance._norm_name(p_holder));

  select * into v_res from finance._post('withdraw_request', 'Para iadesi talebi ' || v_code, 'wd-req-' || v_id::text,
    'withdrawal', v_id::text, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -v_amount),
      jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', v_amount)),
    v_uid);
  update finance.withdrawals set request_journal_id = v_res.journal_id where id = v_id;

  perform core.write_audit('finance.withdraw.requested', 'withdrawals', v_id::text, null,
    jsonb_build_object('code', v_code, 'amount', v_amount, 'fee', v_fee, 'iban_last4', right(v_iban, 4)));
  perform core.notify(v_uid, 'withdraw', 'İade talebin alındı',
    v_code || ': ' || to_char(v_amount, 'FM999G999G990D00') || ' TL iade talebin finans ekibine iletildi.', '/cuzdan', 'wd-' || v_id::text || '-req');
  return jsonb_build_object('id', v_id, 'code', v_code, 'repeat', false);
end $$;

-- Üye vazgeçer (yalnızca bekleyen talep): para cüzdana döner
create or replace function api.cancel_withdrawal(p_id uuid) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare w finance.withdrawals; v_res record; v_wallet uuid;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into w from finance.withdrawals where id = p_id and user_id = auth.uid() for update;
  if not found then raise exception 'İade talebi bulunamadı' using errcode = 'no_data_found'; end if;
  if w.status = 'cancelled' then return; end if;
  if w.status <> 'requested' then
    raise exception 'Bu talep artık iptal edilemez' using errcode = 'invalid_parameter_value';
  end if;
  v_wallet := finance.wallet_of(w.user_id);
  select * into v_res from finance._post('withdraw_return', 'Para iadesi talebi iptal edildi ' || w.code, 'wd-ret-' || w.id::text,
    'withdrawal', w.id::text, w.request_journal_id,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -w.amount),
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', w.amount)),
    auth.uid());
  update finance.withdrawals set status = 'cancelled', final_journal_id = v_res.journal_id,
         decided_by = auth.uid(), decided_at = now(), decision_note = 'Üye vazgeçti' where id = w.id;
  perform core.write_audit('finance.withdraw.cancelled', 'withdrawals', w.id::text, null, jsonb_build_object('code', w.code));
end $$;

-- Üyenin kendi talepleri (IBAN'ın yalnızca son 4 hanesi)
create or replace function api.my_withdrawals(p_limit integer default 20, p_offset integer default 0) returns jsonb
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', w.id, 'code', w.code, 'amount', w.amount, 'fee', w.fee, 'net', w.net, 'status', w.status,
    'iban_last4', w.iban_last4, 'holder_name', w.holder_name, 'requested_at', w.requested_at,
    'decided_at', w.decided_at, 'decision_note', case when w.status in ('rejected') then w.decision_note end,
    'can_cancel', w.status = 'requested') order by w.requested_at desc), '[]'::jsonb)
    from (select * from finance.withdrawals where user_id = auth.uid()
           order by requested_at desc
           limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) w
$$;

-- 9) FİNANS (YÖNETİCİ) İŞLEVLERİ ----------------------------------------------

create or replace function api.admin_withdrawals(p_tab text default 'requested', p_q text default null,
                                                 p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total integer; v_items jsonb;
begin
  if not core.has_action_any('finance.withdraw.list') then
    raise exception 'İade taleplerini görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select jsonb_build_object(
    'requested', count(*) filter (where status = 'requested'), 'paid', count(*) filter (where status = 'paid'),
    'rejected', count(*) filter (where status = 'rejected'), 'cancelled', count(*) filter (where status = 'cancelled'),
    'all', count(*)) into v_counts from finance.withdrawals;

  with f as (
    select w.*, pr.full_name as user_name, pr.phone as user_phone
      from finance.withdrawals w join core.profiles pr on pr.id = w.user_id
     where (p_tab = 'all' or w.status = p_tab)
       and (v_q is null or w.code ilike '%' || v_q || '%' or pr.full_name ilike '%' || v_q || '%'
            or w.holder_name ilike '%' || v_q || '%' or w.iban_last4 = v_q))
  select (select count(*) from f), coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'code', x.code, 'user_id', x.user_id, 'user_name', x.user_name, 'user_phone', x.user_phone,
      'amount', x.amount, 'fee', x.fee, 'net', x.net, 'status', x.status, 'iban_last4', x.iban_last4,
      'holder_name', x.holder_name, 'name_match', x.name_match, 'requested_at', x.requested_at,
      'decided_at', x.decided_at, 'decision_note', x.decision_note,
      'decided_by', (select coalesce(d.full_name, 'Yönetici') from core.profiles d where d.id = x.decided_by),
      'receipt_name', x.receipt_name,
      'can_pay', x.status = 'requested' and core.has_action_any('finance.withdraw.pay'),
      'can_reject', x.status = 'requested' and core.has_action_any('finance.withdraw.reject'),
      'can_iban', core.has_action_any('finance.withdraw.reveal_iban'))
      order by (case when p_tab = 'requested' then x.requested_at end) asc nulls last, x.requested_at desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f order by (case when p_tab = 'requested' then requested_at end) asc nulls last, requested_at desc
          limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- IBAN'ı göster (şifre çözülür, gerekçe zorunlu, denetim kaydı; IBAN'ın kendisi kayda yazılmaz)
create or replace function api.admin_withdraw_reveal_iban(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = finance, core, extensions, pg_temp as $$
declare w finance.withdrawals; v_iban text;
begin
  if not core.has_action_any('finance.withdraw.reveal_iban') then
    raise exception 'IBAN görüntüleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into w from finance.withdrawals where id = p_id;
  if not found then raise exception 'İade talebi bulunamadı' using errcode = 'no_data_found'; end if;
  v_iban := pgp_sym_decrypt(w.iban_enc, core._pii_key());
  perform core.write_audit('finance.withdraw.iban_viewed', 'withdrawals', w.id::text, null,
    jsonb_build_object('code', w.code, 'reason', trim(p_reason)));
  return jsonb_build_object('iban', v_iban, 'holder', w.holder_name, 'net', w.net, 'code', w.code,
                            'user_name', (select full_name from core.profiles where id = w.user_id), 'name_match', w.name_match);
end $$;

-- Ödendi: dekont ŞART (gerçek banka dekontu), para "iade bekliyor"dan şirket banka hesabından çıkmış sayılır
create or replace function api.admin_withdraw_pay(p_id uuid, p_note text, p_path text, p_name text, p_size integer) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare w finance.withdrawals; v_res record; v_lines jsonb;
begin
  if not core.has_action_any('finance.withdraw.pay') then
    raise exception 'İade ödeme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into w from finance.withdrawals where id = p_id for update;
  if not found then raise exception 'İade talebi bulunamadı' using errcode = 'no_data_found'; end if;
  if w.status = 'paid' then return; end if;
  if w.status <> 'requested' then
    raise exception 'Bu talep artık ödenemez (durum: %)', w.status using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(trim(p_name), '') = '' then
    raise exception 'Dekont dosyası zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if p_path is null or p_path not like p_id::text || '/%' or p_path like '%..%' or length(p_path) > 300 then
    raise exception 'Dosya yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'finance-receipts' and o.name = p_path) then
    raise exception 'Dekont dosyası bulunamadı; yeniden yükle' using errcode = 'no_data_found';
  end if;

  v_lines := jsonb_build_array(
    jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -w.amount),
    jsonb_build_object('account', finance.system_account('provider_clearing'), 'bucket', 'available', 'amount', w.net));
  if w.fee > 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', w.fee));
  end if;
  select * into v_res from finance._post('withdraw_paid', 'Para iadesi ödendi ' || w.code, 'wd-paid-' || w.id::text,
    'withdrawal', w.id::text, w.request_journal_id, v_lines, auth.uid());
  update finance.withdrawals set status = 'paid', final_journal_id = v_res.journal_id, decided_by = auth.uid(),
         decided_at = now(), decision_note = nullif(trim(p_note), ''),
         receipt_path = p_path, receipt_name = left(trim(p_name), 150), receipt_size = p_size
   where id = w.id;
  perform core.write_audit('finance.withdraw.paid', 'withdrawals', w.id::text, null,
    jsonb_build_object('code', w.code, 'net', w.net, 'fee', w.fee, 'file', left(trim(p_name), 150)));
  perform core.notify(w.user_id, 'withdraw', 'Para iaden gönderildi',
    w.code || ': ' || to_char(w.net, 'FM999G999G990D00') || ' TL, IBAN''ının son hanesi ' || w.iban_last4 || ' olan hesabına gönderildi.',
    '/cuzdan', 'wd-' || w.id::text || '-paid');
end $$;

-- Reddet: gerekçe zorunlu, para cüzdana döner
create or replace function api.admin_withdraw_reject(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare w finance.withdrawals; v_res record;
begin
  if not core.has_action_any('finance.withdraw.reject') then
    raise exception 'İade reddetme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı (üyeye gösterilir)' using errcode = 'invalid_parameter_value';
  end if;
  select * into w from finance.withdrawals where id = p_id for update;
  if not found then raise exception 'İade talebi bulunamadı' using errcode = 'no_data_found'; end if;
  if w.status = 'rejected' then return; end if;
  if w.status <> 'requested' then
    raise exception 'Bu talep artık reddedilemez (durum: %)', w.status using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post('withdraw_return', 'Para iadesi reddedildi ' || w.code, 'wd-ret-' || w.id::text,
    'withdrawal', w.id::text, w.request_journal_id,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -w.amount),
      jsonb_build_object('account', finance.wallet_of(w.user_id), 'bucket', 'available', 'amount', w.amount)),
    auth.uid());
  update finance.withdrawals set status = 'rejected', final_journal_id = v_res.journal_id, decided_by = auth.uid(),
         decided_at = now(), decision_note = trim(p_reason) where id = w.id;
  perform core.write_audit('finance.withdraw.rejected', 'withdrawals', w.id::text, null,
    jsonb_build_object('code', w.code, 'reason', trim(p_reason)));
  perform core.notify(w.user_id, 'withdraw', 'Para iadesi talebin reddedildi',
    w.code || ': ' || trim(p_reason) || ' Tutar cüzdanına geri döndü.', '/cuzdan', 'wd-' || w.id::text || '-rej');
end $$;

-- Dekont dosyasının yolu (her açış denetim kaydına yazılır)
create or replace function api.admin_withdraw_receipt(p_id uuid) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare w finance.withdrawals;
begin
  if not core.has_action_any('finance.withdraw.list') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into w from finance.withdrawals where id = p_id;
  if not found or w.receipt_path is null then raise exception 'Dekont bulunamadı' using errcode = 'no_data_found'; end if;
  perform core.write_audit('finance.withdraw.receipt_viewed', 'withdrawals', w.id::text, null, jsonb_build_object('code', w.code));
  return jsonb_build_object('path', w.receipt_path, 'name', coalesce(w.receipt_name, 'dekont'));
end $$;

-- 10) Dekont yükleme: mevcut özel kova, klasör = iade talebi kimliği
create or replace function finance._can_upload_withdraw_receipt(p_folder text) returns boolean
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  if not exists (select 1 from finance.withdrawals where id = v_id and status = 'requested') then return false; end if;
  return core.has_action_any('finance.withdraw.pay');
end $$;
create or replace function finance._can_read_withdraw_receipt(p_folder text) returns boolean
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_id uuid;
begin
  begin v_id := p_folder::uuid; exception when others then return false; end;
  if not exists (select 1 from finance.withdrawals where id = v_id) then return false; end if;
  return core.has_action_any('finance.withdraw.list');
end $$;
revoke all on function finance._can_upload_withdraw_receipt(text), finance._can_read_withdraw_receipt(text) from public, anon;
grant execute on function finance._can_upload_withdraw_receipt(text), finance._can_read_withdraw_receipt(text) to authenticated;

create policy finance_withdraw_receipts_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'finance-receipts' and finance._can_upload_withdraw_receipt((storage.foldername(name))[1]));
create policy finance_withdraw_receipts_select on storage.objects for select to authenticated
  using (bucket_id = 'finance-receipts' and finance._can_read_withdraw_receipt((storage.foldername(name))[1]));

-- 11) Günlük tutarlılık kontrolü: "iade bekliyor" hesabı = açık taleplerin toplamı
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
    union all
    select 'iade_bekleyen_uyusmuyor',
           coalesce((select sum(p.amount) from finance.postings p where p.account_id = finance.system_account('payout_pending')), 0)::text
           || ' / ' || coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)::text
     where coalesce((select sum(p.amount) from finance.postings p where p.account_id = finance.system_account('payout_pending')), 0)
        <> coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)
  ) r;
  if jsonb_array_length(v) > 0 then
    insert into core.audit_log (actor_id, action, entity, entity_id, new_value)
    values (null, 'finance.reconcile_failed', 'finance', null, v);
  end if;
  return query select x ->> 'problem', x ->> 'detail' from jsonb_array_elements(v) x;
end $$;

-- 12) Yetkiler
revoke all on function core._iban_valid(text), finance._norm_name(text), finance._setting_num(text, numeric),
  finance._withdrawable(uuid), finance._month_used(uuid), finance.withdrawals_guard() from public, anon, authenticated;

revoke execute on function
  api.withdraw_info(), api.request_withdrawal(numeric, text, text, text), api.cancel_withdrawal(uuid),
  api.my_withdrawals(integer, integer),
  api.admin_withdrawals(text, text, integer, integer), api.admin_withdraw_reveal_iban(uuid, text),
  api.admin_withdraw_pay(uuid, text, text, text, integer), api.admin_withdraw_reject(uuid, text),
  api.admin_withdraw_receipt(uuid)
  from public, anon;
grant execute on function
  api.withdraw_info(), api.request_withdrawal(numeric, text, text, text), api.cancel_withdrawal(uuid),
  api.my_withdrawals(integer, integer),
  api.admin_withdrawals(text, text, integer, integer), api.admin_withdraw_reveal_iban(uuid, text),
  api.admin_withdraw_pay(uuid, text, text, text, integer), api.admin_withdraw_reject(uuid, text),
  api.admin_withdraw_receipt(uuid)
  to authenticated;
