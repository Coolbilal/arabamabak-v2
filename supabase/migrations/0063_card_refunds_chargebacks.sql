-- 0063 Karta iade, güvence karta iade, itiraz (chargeback), taksitte vade farkı yasağı
-- KULLANICI KARARLARI (28 Aralık): (1) cüzdan bakiyesi YALNIZCA yüklendiği karta iade edilir (IBAN yolu ayarla kapanır,
-- başlangıçta kapalı); kartla yüklenen para süresi geçse bile yalnızca karta döner, IBAN istisnası YOK (kredi kartından
-- nakit çekme yasağı); karttan gelmeyen bakiye (test yüklemesi vb.) çekilemez. (2) Kartla ödenen güvence bedeli aynı
-- karta iade edilir (finans onaylar, sağlayıcı iade numarasını girer). (3) İtiraz (chargeback): ödemenin HARCANMAMIŞ kısmı
-- dondurulur ve finans karar verince karta iade edilir ya da kaybedilirse kapatılır, kazanılırsa cüzdana döner; HARCANAN kısım
-- zaten ücret olarak site gelirine geçmiştir (alacak kaydı AÇILMAZ). (4) Sitede vade farkı ve banka kampanyası dışında taksit
-- YOKTUR: taksit kuralı yalnızca bir bankaya bağlı olabilir ve vade farkı her zaman 0'dır.
-- Gerçek sağlayıcı bağdaştırıcısı henüz yok: karta iadeyi finans sağlayıcı panelinden elle yapar, iade numarasını girer.
-- Bağdaştırıcı gelince aynı düğme iadeyi kendisi gönderir, ekran değişmez.
-- Tek parça (yeni enum değeri yok).

-- ============================================================ 1) Taksit kuralı: yalnızca banka kampanyası, vade farkı 0
create or replace function finance.installment_rules_policy() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if new.bank is null or length(trim(new.bank)) < 2 then
    raise exception 'Taksit yalnızca bir bankanın kendi kart kampanyası için tanımlanabilir (banka adı zorunlu)'
      using errcode = 'invalid_parameter_value';
  end if;
  if new.extra_pct is distinct from 0 then
    raise exception 'Sitede vade farkı alınamaz; taksit, bankanın kendi kampanyasıdır (vade farkı 0 olmalı)'
      using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
create trigger installment_rules_policy before insert or update on finance.installment_rules
  for each row execute function finance.installment_rules_policy();
revoke all on function finance.installment_rules_policy() from public, anon, authenticated;

-- ============================================================ 2) Defter işlem türleri
alter table finance.journals drop constraint if exists journals_type_check;
alter table finance.journals add constraint journals_type_check check (type in
  ('topup', 'hold', 'release', 'capture', 'listing_fee', 'premium_fee',
   'package_fee', 'expertise_fee', 'refund', 'adjustment',
   'withdraw_request', 'withdraw_paid', 'withdraw_return', 'provider_fee',
   'chargeback_hold', 'chargeback_return', 'chargeback_close'));

-- ============================================================ 3) Ayar ve yetki eylemleri
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('wallet.withdraw_iban_enabled', 'false', 'boolean', 'finance', true,
   'IBAN''a iade talebi açılabilsin mi (kapalıyken bakiye yalnızca yüklendiği karta iade edilir; kartla yüklenen para için hiçbir zaman IBAN kullanılmaz)')
on conflict (key) do nothing;

insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.chargeback.list',   'finance', 'İtirazlar (chargeback)', 'İtiraz kayıtlarını görür',                                              'view',    false, 10),
  ('finance.chargeback.open',   'finance', 'İtirazlar (chargeback)', 'Ödemeye itiraz kaydı açar (harcanmamış tutar dondurulur)',              'approve', false, 20),
  ('finance.chargeback.decide', 'finance', 'İtirazlar (chargeback)', 'İtirazı sonuçlandırır: karta iade, kaybedildi ya da kazanıldı',        'approve', false, 30)
on conflict (key) do nothing;

-- ============================================================ 4) Tablolar
-- 4a) İade yöntemi: IBAN ya da kart. Kart iadesinde IBAN alanları boştur.
alter table finance.withdrawals add column if not exists method text not null default 'iban' check (method in ('iban', 'card'));
alter table finance.withdrawals alter column iban_enc drop not null;
alter table finance.withdrawals alter column iban_last4 drop not null;
alter table finance.withdrawals alter column holder_name drop not null;
alter table finance.withdrawals alter column name_match drop not null;
alter table finance.withdrawals add constraint withdrawals_method_fields_check check (
  (method = 'iban' and iban_enc is not null and iban_last4 is not null and holder_name is not null and name_match is not null)
  or (method = 'card' and iban_enc is null));

-- 4b) İtirazlar
create table finance.chargebacks (
  id              uuid primary key default gen_random_uuid(),
  code            text not null unique,
  payment_id      uuid not null references finance.payments(id),
  user_id         uuid references core.profiles(id),
  disputed        numeric(14,2) not null check (disputed > 0),
  held            numeric(14,2) not null default 0 check (held >= 0),
  spent           numeric(14,2) not null default 0 check (spent >= 0),
  reason          text not null check (length(trim(reason)) between 5 and 300),
  provider_ref    text check (provider_ref is null or length(provider_ref) <= 80),
  due_at          date,
  status          text not null default 'open' check (status in ('open', 'refunded_card', 'lost', 'won')),
  opened_by       uuid references core.profiles(id),
  opened_at       timestamptz not null default now(),
  hold_journal_id uuid references finance.journals(id),
  final_journal_id uuid references finance.journals(id),
  decided_by      uuid references core.profiles(id),
  decided_at      timestamptz,
  decision_note   text check (decision_note is null or length(decision_note) <= 500),
  check (held + spent = disputed)
);
create unique index chargebacks_one_open on finance.chargebacks (payment_id) where status = 'open';
create index chargebacks_status_idx on finance.chargebacks (status, opened_at desc);
create index chargebacks_user_idx on finance.chargebacks (user_id) where user_id is not null;
alter table finance.chargebacks enable row level security;
revoke all on finance.chargebacks from public, anon, authenticated;

create or replace function finance.chargebacks_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'İtiraz kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'open' then
    raise exception 'Sonuçlanmış itiraz kaydı değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.code, new.payment_id, new.user_id, new.disputed, new.held, new.spent, new.reason, new.opened_at)
     is distinct from (old.id, old.code, old.payment_id, old.user_id, old.disputed, old.held, old.spent, old.reason, old.opened_at) then
    raise exception 'İtiraz tutarı ve nedeni değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger chargebacks_guard before update or delete on finance.chargebacks
  for each row execute function finance.chargebacks_guard();
revoke all on function finance.chargebacks_guard() from public, anon, authenticated;

-- 4c) Karta iade satırları: her satır tek bir kart ödemesine, tek bir iade nedenine bağlıdır
create table finance.card_refund_lines (
  id            uuid primary key default gen_random_uuid(),
  withdrawal_id uuid references finance.withdrawals(id),
  guarantee_id  uuid references expertise.guarantees(id),
  chargeback_id uuid references finance.chargebacks(id),
  payment_id    uuid not null references finance.payments(id),
  amount        numeric(14,2) not null check (amount > 0),
  status        text not null default 'pending' check (status in ('pending', 'done', 'cancelled')),
  provider_ref  text check (provider_ref is null or length(provider_ref) between 3 and 80),
  created_at    timestamptz not null default now(),
  done_at       timestamptz,
  done_by       uuid references core.profiles(id),
  check ((withdrawal_id is not null)::int + (guarantee_id is not null)::int + (chargeback_id is not null)::int = 1),
  check (status <> 'done' or provider_ref is not null)
);
create index card_refund_lines_payment_idx on finance.card_refund_lines (payment_id, status);
create index card_refund_lines_wd_idx on finance.card_refund_lines (withdrawal_id) where withdrawal_id is not null;
alter table finance.card_refund_lines enable row level security;
revoke all on finance.card_refund_lines from public, anon, authenticated;

create or replace function finance.card_refund_lines_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'İade satırı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'pending' then
    raise exception 'Sonuçlanmış iade satırı değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.withdrawal_id, new.guarantee_id, new.chargeback_id, new.payment_id, new.amount)
     is distinct from (old.id, old.withdrawal_id, old.guarantee_id, old.chargeback_id, old.payment_id, old.amount) then
    raise exception 'İade satırının tutarı ve ödemesi değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger card_refund_lines_guard before update or delete on finance.card_refund_lines
  for each row execute function finance.card_refund_lines_guard();
revoke all on function finance.card_refund_lines_guard() from public, anon, authenticated;

-- Talep reddedilir ya da vazgeçilirse bekleyen satırlar iptal olur
create or replace function finance.withdrawals_cancel_lines() returns trigger
language plpgsql set search_path = finance, pg_temp as $$
begin
  if new.status in ('rejected', 'cancelled') and old.status = 'requested' then
    update finance.card_refund_lines set status = 'cancelled' where withdrawal_id = new.id and status = 'pending';
  end if;
  return new;
end $$;
create trigger withdrawals_cancel_lines after update of status on finance.withdrawals
  for each row execute function finance.withdrawals_cancel_lines();
revoke all on function finance.withdrawals_cancel_lines() from public, anon, authenticated;

-- ============================================================ 5) İç yardımcılar
-- Bir kart ödemesinden karta iade edilebilecek kalan tutar (test ödemesi, sonuçlanmamış ödeme ve itirazlı ödeme: 0)
create or replace function finance._payment_refundable(p_payment uuid) returns numeric
language sql stable security definer set search_path = finance, pg_temp as $$
  select coalesce((
    select case
      when p.status <> 'succeeded' or p.provider = 'test' then 0
      when exists (select 1 from finance.chargebacks c where c.payment_id = p.id and c.status <> 'won') then 0
      else greatest(0, p.amount - coalesce((select sum(l.amount) from finance.card_refund_lines l
                                             where l.payment_id = p.id and l.status in ('pending', 'done')), 0))
    end
    from finance.payments p where p.id = p_payment), 0)
$$;

-- Üyenin kartlarına iade edilebilecek toplam tutar
create or replace function finance._card_refundable(p_user uuid) returns numeric
language sql stable security definer set search_path = finance, pg_temp as $$
  select coalesce(sum(finance._payment_refundable(p.id)), 0)
    from finance.payments p where p.user_id = p_user and p.purpose = 'topup' and p.status = 'succeeded'
$$;

-- Kart bazında kalan (arayüz için; kart numarası değil yalnızca marka ve son 4 hane)
create or replace function finance._card_breakdown(p_user uuid) returns jsonb
language sql stable security definer set search_path = finance, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('brand', x.brand, 'last4', x.last4, 'bank', x.bank, 'amount', x.amt) order by x.amt desc), '[]'::jsonb)
    from (select p.card_brand as brand, p.card_last4 as last4, max(p.card_bank) as bank, sum(finance._payment_refundable(p.id)) as amt
            from finance.payments p
           where p.user_id = p_user and p.purpose = 'topup' and p.status = 'succeeded'
           group by p.card_brand, p.card_last4
          having sum(finance._payment_refundable(p.id)) > 0) x
$$;
revoke all on function finance._payment_refundable(uuid), finance._card_refundable(uuid), finance._card_breakdown(uuid)
  from public, anon, authenticated;

-- Açık itirazı olan üye para çekemez
create or replace function finance._has_open_chargeback(p_user uuid) returns boolean
language sql stable security definer set search_path = finance, pg_temp as $$
  select exists (select 1 from finance.chargebacks where user_id = p_user and status = 'open')
$$;
revoke all on function finance._has_open_chargeback(uuid) from public, anon, authenticated;

-- ============================================================ 6) Eski işlevlere yama (kart iadesine uyum)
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
  -- IBAN ile iade talebi: yalnızca ayar açıksa; açık itirazı olan üye yapamaz
  perform pg_temp.patch_fn('api.request_withdrawal(numeric,text,text,text)',
    $s$raise exception 'Para iadesi şu an kapalı' using errcode = 'insufficient_privilege';
  end if;$s$,
    $s$raise exception 'Para iadesi şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if not coalesce((core.get_setting('wallet.withdraw_iban_enabled') #>> '{}')::boolean, false) then
    raise exception 'IBAN ile iade kapalı; bakiyeni yüklediğin karta iade isteyebilirsin' using errcode = 'insufficient_privilege';
  end if;
  if finance._has_open_chargeback(v_uid) then
    raise exception 'Ödemene yapılan bir itiraz sonuçlanana kadar para iadesi isteyemezsin' using errcode = 'insufficient_privilege';
  end if;$s$);
  -- Ödendi (dekontlu) yalnızca IBAN iadesi içindir
  perform pg_temp.patch_fn('api.admin_withdraw_pay(uuid,text,text,text,integer)',
    $s$if w.status = 'paid' then return; end if;$s$,
    $s$if w.method = 'card' then
    raise exception 'Kart iadesi dekontla değil, "Karta iade yapıldı" ile tamamlanır' using errcode = 'invalid_parameter_value';
  end if;
  if w.status = 'paid' then return; end if;$s$);
  -- IBAN gösterme yalnızca IBAN iadesi için
  perform pg_temp.patch_fn('api.admin_withdraw_reveal_iban(uuid,text)',
    $s$v_iban := pgp_sym_decrypt(w.iban_enc, core._pii_key());$s$,
    $s$if w.method = 'card' then
    raise exception 'Bu talep karta iadedir, IBAN yoktur' using errcode = 'invalid_parameter_value';
  end if;
  v_iban := pgp_sym_decrypt(w.iban_enc, core._pii_key());$s$);
  -- Kartla ödenen güvence yalnızca karta iade edilir
  perform pg_temp.patch_fn('api.admin_guarantee_refund_done(uuid,text)',
    $s$update expertise.guarantees set status = 'refunded', refund_done_at = now()$s$,
    $s$if g.payment_id is not null then
    raise exception 'Bu güvence kartla ödendi; iade "Karta iade et" ile ödeme yapılan karta yapılır' using errcode = 'invalid_parameter_value';
  end if;
  update expertise.guarantees set status = 'refunded', refund_done_at = now()$s$);
  perform pg_temp.patch_fn('api.guarantee_set_refund_iban(text,text,text)',
    $s$if v_iban !~ '^TR[0-9]{24}$' then$s$,
    $s$if g.payment_id is not null then
    raise exception 'Güvence bedelini kartla ödedin; iade ödeme yaptığın karta yapılır, IBAN gerekmez' using errcode = 'invalid_parameter_value';
  end if;
  if v_iban !~ '^TR[0-9]{24}$' then$s$);
  -- Arayüz için "kartla ödendi" bilgisi
  perform pg_temp.patch_fn('api.get_guarantee_page(text)',
    $s$'refund_iban_set', g.refund_iban_enc is not null,$s$,
    $s$'refund_iban_set', g.refund_iban_enc is not null, 'paid_by_card', g.payment_id is not null,$s$);
  perform pg_temp.patch_fn('api.admin_guarantees(uuid[])',
    $s$'has_iban', g.refund_iban_enc is not null,$s$,
    $s$'has_iban', g.refund_iban_enc is not null, 'by_card', g.payment_id is not null,$s$);
  perform pg_temp.patch_fn('api.admin_expertise_result(uuid)',
    $s$'has_iban', g.refund_iban_enc is not null,$s$,
    $s$'has_iban', g.refund_iban_enc is not null, 'by_card', g.payment_id is not null,$s$);
  perform pg_temp.patch_fn('api.finance_guarantees(text,text,smallint,integer,integer)',
    $s$(g.refund_iban_enc is not null) as has_iban,$s$,
    $s$(g.refund_iban_enc is not null) as has_iban, (g.payment_id is not null) as by_card,$s$, 2);
  perform pg_temp.patch_fn('api.finance_guarantees(text,text,smallint,integer,integer)',
    $s$'disputed', p.disputed, 'has_iban', p.has_iban,$s$,
    $s$'disputed', p.disputed, 'has_iban', p.has_iban, 'by_card', p.by_card,$s$);
  -- Ödeme listesinde itiraz durumu
  perform pg_temp.patch_fn('api.admin_payments(text,text,text,date,date,integer,integer)',
    $s$'user_id', b.user_id, 'user_name', b.full_name,$s$,
    $s$'chargeback', (select c.status from finance.chargebacks c where c.payment_id = b.id order by c.opened_at desc limit 1),
           'can_open_chargeback', core.has_action_any('finance.chargeback.open'),
           'user_id', b.user_id, 'user_name', b.full_name,$s$);
end
$patch$;

-- ============================================================ 7) Üye işlevleri
-- Bilgi: kart iadesi için çekilebilir tutar ve kartlar
create or replace function api.withdraw_info() returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_name text; v_wd numeric; v_card numeric;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select full_name into v_name from core.profiles where id = auth.uid();
  v_wd := finance._withdrawable(auth.uid());
  v_card := finance._card_refundable(auth.uid());
  return jsonb_build_object(
    'enabled', coalesce((core.get_setting('wallet.withdraw_enabled') #>> '{}')::boolean, false),
    'iban_enabled', coalesce((core.get_setting('wallet.withdraw_iban_enabled') #>> '{}')::boolean, false),
    'min', finance._setting_num('wallet.withdraw_min', 100),
    'max', finance._setting_num('wallet.withdraw_max', 100000),
    'fee', finance._setting_num('wallet.withdraw_fee', 0),
    'wait_hours', finance._setting_num('wallet.withdraw_wait_hours', 0),
    'monthly_limit', finance._setting_num('wallet.withdraw_monthly_limit', 3),
    'month_used', finance._month_used(auth.uid()),
    'withdrawable', v_wd,
    'card_refundable', v_card,
    'card_withdrawable', least(v_wd, v_card),
    'cards', finance._card_breakdown(auth.uid()),
    'open_chargeback', finance._has_open_chargeback(auth.uid()),
    'member_name', v_name);
end $$;

-- Karta iade talebi: tutar cüzdandan "iade bekliyor" hesabına geçer; kartlara en yeni yüklemeden başlayarak dağıtılır
create or replace function api.request_card_withdrawal(p_amount numeric, p_client_key text) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare
  v_uid uuid := auth.uid();
  v_amount numeric(14,2); v_fee numeric(14,2); v_net numeric(14,2); v_left numeric(14,2); v_take numeric(14,2);
  v_min numeric; v_max numeric; v_limit numeric;
  v_wallet uuid; v_id uuid := gen_random_uuid(); v_code text; v_try int := 0;
  v_exists finance.withdrawals; v_res record; pm record;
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
  v_net := v_amount - v_fee;

  v_wallet := finance.wallet_of(v_uid);
  perform 1 from finance.accounts where id = v_wallet for update;   -- aynı üyenin eşzamanlı talepleri sıraya girer

  if finance._has_open_chargeback(v_uid) then
    raise exception 'Ödemene yapılan bir itiraz sonuçlanana kadar para iadesi isteyemezsin' using errcode = 'insufficient_privilege';
  end if;
  if finance._month_used(v_uid) >= v_limit then
    raise exception 'Bu ay en çok % iade talebi açabilirsin', v_limit::int using errcode = 'check_violation';
  end if;
  if v_amount > finance._withdrawable(v_uid) then
    raise exception 'İade edilebilir bakiyen yetersiz (masada bloke olan ve bekleme süresi dolmamış para çekilemez)'
      using errcode = 'check_violation';
  end if;
  if v_net > finance._card_refundable(v_uid) then
    raise exception 'Karta iade edilebilir tutarın yetersiz: yalnızca kartla yüklediğin para yüklendiği karta iade edilir'
      using errcode = 'check_violation';
  end if;

  loop
    v_code := 'IAD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (select 1 from finance.withdrawals where code = v_code);
    v_try := v_try + 1;
    if v_try > 20 then raise exception 'Kod üretilemedi, tekrar dene'; end if;
  end loop;

  insert into finance.withdrawals (id, code, user_id, client_key, amount, fee, net, method)
  values (v_id, v_code, v_uid, p_client_key, v_amount, v_fee, v_net, 'card');

  v_left := v_net;
  for pm in
    select p.id, finance._payment_refundable(p.id) as rem
      from finance.payments p
     where p.user_id = v_uid and p.purpose = 'topup' and p.status = 'succeeded'
     order by p.completed_at desc nulls last, p.created_at desc
  loop
    exit when v_left <= 0;
    continue when pm.rem <= 0;
    v_take := least(pm.rem, v_left);
    insert into finance.card_refund_lines (withdrawal_id, payment_id, amount) values (v_id, pm.id, v_take);
    v_left := v_left - v_take;
  end loop;
  if v_left > 0 then
    raise exception 'Kart dağıtımı tamamlanamadı' using errcode = 'check_violation';
  end if;

  select * into v_res from finance._post('withdraw_request', 'Karta para iadesi talebi ' || v_code, 'wd-req-' || v_id::text,
    'withdrawal', v_id::text, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -v_amount),
      jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', v_amount)),
    v_uid);
  update finance.withdrawals set request_journal_id = v_res.journal_id where id = v_id;

  perform core.write_audit('finance.withdraw.requested', 'withdrawals', v_id::text, null,
    jsonb_build_object('code', v_code, 'amount', v_amount, 'fee', v_fee, 'method', 'card'));
  perform core.notify(v_uid, 'withdraw', 'İade talebin alındı',
    v_code || ': ' || to_char(v_net, 'FM999G999G990D00') || ' TL, ödeme yaptığın karta iade edilmek üzere finans ekibine iletildi.', '/cuzdan', 'wd-' || v_id::text || '-req');
  return jsonb_build_object('id', v_id, 'code', v_code, 'repeat', false);
end $$;

-- Üyenin kendi talepleri (IBAN yalnızca son 4 hane; kartlar marka ve son 4 hane)
create or replace function api.my_withdrawals(p_limit integer default 20, p_offset integer default 0) returns jsonb
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', w.id, 'code', w.code, 'method', w.method, 'amount', w.amount, 'fee', w.fee, 'net', w.net, 'status', w.status,
    'iban_last4', w.iban_last4, 'holder_name', w.holder_name, 'requested_at', w.requested_at,
    'decided_at', w.decided_at, 'decision_note', case when w.status in ('rejected') then w.decision_note end,
    'cards', (select coalesce(jsonb_agg(jsonb_build_object('brand', p.card_brand, 'last4', p.card_last4, 'amount', l.amount, 'status', l.status)
                                         order by l.created_at), '[]'::jsonb)
                from finance.card_refund_lines l join finance.payments p on p.id = l.payment_id where l.withdrawal_id = w.id),
    'can_cancel', w.status = 'requested') order by w.requested_at desc), '[]'::jsonb)
    from (select * from finance.withdrawals where user_id = auth.uid()
           order by requested_at desc
           limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) w
$$;

-- ============================================================ 8) Finans (yönetici) işlevleri
-- İade listesi: yöntem ve kart satırları eklendi (aynı imza ve aynı yetki)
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
            or w.holder_name ilike '%' || v_q || '%' or w.iban_last4 = v_q
            or exists (select 1 from finance.card_refund_lines l join finance.payments p on p.id = l.payment_id
                        where l.withdrawal_id = w.id and p.card_last4 = v_q)))
  select (select count(*) from f), coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'code', x.code, 'method', x.method, 'user_id', x.user_id, 'user_name', x.user_name, 'user_phone', x.user_phone,
      'amount', x.amount, 'fee', x.fee, 'net', x.net, 'status', x.status, 'iban_last4', x.iban_last4,
      'holder_name', x.holder_name, 'name_match', x.name_match, 'requested_at', x.requested_at,
      'decided_at', x.decided_at, 'decision_note', x.decision_note,
      'decided_by', (select coalesce(d.full_name, 'Yönetici') from core.profiles d where d.id = x.decided_by),
      'receipt_name', x.receipt_name,
      'lines', (select coalesce(jsonb_agg(jsonb_build_object(
                   'id', l.id, 'payment_id', l.payment_id, 'amount', l.amount, 'status', l.status, 'provider_ref', l.provider_ref,
                   'card_brand', p.card_brand, 'card_last4', p.card_last4, 'card_bank', p.card_bank,
                   'payment_ref', p.provider_ref, 'paid_at', p.completed_at, 'provider', p.provider)
                   order by l.created_at), '[]'::jsonb)
                  from finance.card_refund_lines l join finance.payments p on p.id = l.payment_id where l.withdrawal_id = x.id),
      'can_pay', x.status = 'requested' and core.has_action_any('finance.withdraw.pay'),
      'can_reject', x.status = 'requested' and core.has_action_any('finance.withdraw.reject'),
      'can_iban', x.method = 'iban' and core.has_action_any('finance.withdraw.reveal_iban'))
      order by (case when p_tab = 'requested' then x.requested_at end) asc nulls last, x.requested_at desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f order by (case when p_tab = 'requested' then requested_at end) asc nulls last, requested_at desc
          limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- Karta iade yapıldı: finans her kart satırı için sağlayıcı paneli iade numarasını girer
-- p_refs: [{"line_id": "...", "ref": "..."}, ...] (bekleyen BÜTÜN satırlar için)
create or replace function api.admin_card_refund_done(p_id uuid, p_refs jsonb, p_note text default null) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare w finance.withdrawals; ln record; v_ref text; v_res record; v_lines jsonb; v_cards text;
begin
  if not core.has_action_any('finance.withdraw.pay') then
    raise exception 'İade ödeme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_refs is null or jsonb_typeof(p_refs) <> 'array' then
    raise exception 'İade numaraları liste olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into w from finance.withdrawals where id = p_id for update;
  if not found then raise exception 'İade talebi bulunamadı' using errcode = 'no_data_found'; end if;
  if w.method <> 'card' then
    raise exception 'Bu talep karta iade değil, IBAN iadesidir' using errcode = 'invalid_parameter_value';
  end if;
  if w.status = 'paid' then return; end if;
  if w.status <> 'requested' then
    raise exception 'Bu talep artık tamamlanamaz (durum: %)', w.status using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from finance.card_refund_lines where withdrawal_id = w.id and status = 'pending') then
    raise exception 'Bekleyen kart satırı yok' using errcode = 'no_data_found';
  end if;
  for ln in select * from finance.card_refund_lines where withdrawal_id = w.id and status = 'pending' order by created_at loop
    select nullif(trim(e ->> 'ref'), '') into v_ref from jsonb_array_elements(p_refs) e where e ->> 'line_id' = ln.id::text limit 1;
    if v_ref is null or length(v_ref) < 3 or length(v_ref) > 80 then
      raise exception 'Her kart satırı için sağlayıcı iade numarası (3-80 karakter) zorunlu' using errcode = 'invalid_parameter_value';
    end if;
    update finance.card_refund_lines set status = 'done', provider_ref = v_ref, done_at = now(), done_by = auth.uid() where id = ln.id;
  end loop;

  v_lines := jsonb_build_array(
    jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -w.amount),
    jsonb_build_object('account', finance.system_account('provider_clearing'), 'bucket', 'available', 'amount', w.net));
  if w.fee > 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', w.fee));
  end if;
  select * into v_res from finance._post('withdraw_paid', 'Karta para iadesi yapıldı ' || w.code, 'wd-paid-' || w.id::text,
    'withdrawal', w.id::text, w.request_journal_id, v_lines, auth.uid());
  update finance.withdrawals set status = 'paid', final_journal_id = v_res.journal_id, decided_by = auth.uid(),
         decided_at = now(), decision_note = nullif(trim(p_note), '') where id = w.id;

  select string_agg(distinct coalesce(p.card_brand || ' ', '') || '****' || coalesce(p.card_last4, '????'), ', ')
    into v_cards from finance.card_refund_lines l join finance.payments p on p.id = l.payment_id where l.withdrawal_id = w.id;
  perform core.write_audit('finance.withdraw.card_refunded', 'withdrawals', w.id::text, null,
    jsonb_build_object('code', w.code, 'net', w.net, 'fee', w.fee));
  perform core.notify(w.user_id, 'withdraw', 'Para iaden karta gönderildi',
    w.code || ': ' || to_char(w.net, 'FM999G999G990D00') || ' TL, ' || coalesce(v_cards, 'ödeme yaptığın kart')
    || ' kartına iade edildi. Hesabına yansıma süresi bankanın kendi kurallarına bağlıdır.', '/cuzdan', 'wd-' || w.id::text || '-paid');
end $$;

-- Güvence bedeli (kartla ödenmiş) karta iade yapıldı
create or replace function api.admin_guarantee_card_refund_done(p_request uuid, p_ref text, p_note text default null) returns void
language plpgsql security definer set search_path = expertise, finance, core, pg_temp as $$
declare g expertise.guarantees; v_amt numeric; v_ref text := nullif(trim(p_ref), '');
begin
  if not core.has_action('finance.guarantee.refund_done', expertise._req_city(p_request)) then
    raise exception 'İade işaretleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if v_ref is null or length(v_ref) < 3 or length(v_ref) > 80 then
    raise exception 'Sağlayıcı iade numarası (3-80 karakter) zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into g from expertise.guarantees where request_id = p_request for update;
  if not found or g.status <> 'refund_due' then
    raise exception 'İade bekleyen güvence bulunamadı' using errcode = 'no_data_found';
  end if;
  if g.payment_id is null then
    raise exception 'Bu güvence kartla ödenmedi; IBAN iadesi kullanılmalı' using errcode = 'invalid_parameter_value';
  end if;
  perform 1 from finance.payments where id = g.payment_id for update;
  v_amt := least(g.amount, finance._payment_refundable(g.payment_id));
  if v_amt <= 0 then
    raise exception 'Bu ödeme için karta iade edilebilir tutar kalmadı' using errcode = 'check_violation';
  end if;
  insert into finance.card_refund_lines (guarantee_id, payment_id, amount, status, provider_ref, done_at, done_by)
  values (g.id, g.payment_id, v_amt, 'done', v_ref, now(), auth.uid());
  update expertise.guarantees set status = 'refunded', refund_done_at = now(), refund_done_by = auth.uid(),
         refund_note = nullif(trim(p_note), '') where id = g.id;
  perform expertise._event(p_request, (select status from expertise.requests where id = p_request),
    'Araç sahibine güvence iadesi ödeme yapılan karta yapıldı');
  perform core.write_audit('expertise.guarantee_refunded', 'requests', p_request::text, null,
    jsonb_build_object('amount', v_amt, 'method', 'card'));
end $$;

-- ---------------- İtirazlar
-- Kayıt aç: ödemenin harcanmamış kısmı (üyenin cüzdanında duran) dondurulur, harcanan kısım gelirde kalır
create or replace function api.admin_open_chargeback(p_payment uuid, p_amount numeric, p_reason text,
                                                     p_provider_ref text default null, p_due date default null) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare
  pay finance.payments; v_d numeric(14,2); v_already numeric; v_held numeric(14,2) := 0; v_avail numeric; v_wallet uuid;
  v_id uuid := gen_random_uuid(); v_code text; v_try int := 0; v_res record;
begin
  if not core.has_action_any('finance.chargeback.open') then
    raise exception 'İtiraz kaydı açma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 or length(trim(p_reason)) > 300 then
    raise exception 'İtiraz nedeni 5-300 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into pay from finance.payments where id = p_payment for update;
  if not found then raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found'; end if;
  if pay.status <> 'succeeded' then
    raise exception 'Yalnızca başarılı ödemeye itiraz kaydı açılır' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from finance.chargebacks where payment_id = p_payment and status = 'open') then
    raise exception 'Bu ödemenin açık bir itirazı zaten var' using errcode = 'unique_violation';
  end if;
  v_d := round(coalesce(p_amount, pay.amount), 2);
  if v_d <= 0 or v_d > pay.amount then
    raise exception 'İtiraz tutarı 0 ile ödeme tutarı (% TL) arasında olmalı', pay.amount using errcode = 'invalid_parameter_value';
  end if;
  -- Bu ödemeden zaten karta iade edilen (ya da iade bekleyen) kısım artık tartışmalı değildir
  v_already := coalesce((select sum(l.amount) from finance.card_refund_lines l where l.payment_id = pay.id and l.status in ('pending', 'done')), 0);
  v_d := least(v_d, pay.amount - v_already);
  if v_d <= 0 then
    raise exception 'Bu ödemenin tamamı zaten karta iade edilmiş; itiraz kaydı açılamaz' using errcode = 'invalid_parameter_value';
  end if;

  if pay.user_id is not null then
    v_wallet := finance.wallet_of(pay.user_id);
    perform 1 from finance.accounts where id = v_wallet for update;
    select coalesce(b.available, 0) into v_avail from finance.wallet_balances b where b.user_id = pay.user_id;
    v_held := least(v_d, greatest(coalesce(v_avail, 0), 0));
  end if;

  loop
    v_code := 'CHB-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (select 1 from finance.chargebacks where code = v_code);
    v_try := v_try + 1;
    if v_try > 20 then raise exception 'Kod üretilemedi, tekrar dene'; end if;
  end loop;

  insert into finance.chargebacks (id, code, payment_id, user_id, disputed, held, spent, reason, provider_ref, due_at, opened_by)
  values (v_id, v_code, pay.id, pay.user_id, v_d, v_held, v_d - v_held, trim(p_reason), nullif(trim(p_provider_ref), ''), p_due, auth.uid());

  if v_held > 0 then
    select * into v_res from finance._post('chargeback_hold', 'İtiraz: harcanmamış tutar donduruldu ' || v_code, 'cb-hold-' || v_id::text,
      'chargeback', v_id::text, null,
      jsonb_build_array(
        jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -v_held),
        jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', v_held)),
      auth.uid());
    update finance.chargebacks set hold_journal_id = v_res.journal_id where id = v_id;
  end if;

  perform core.write_audit('finance.chargeback.opened', 'chargebacks', v_id::text, null,
    jsonb_build_object('code', v_code, 'payment', pay.id, 'disputed', v_d, 'held', v_held, 'spent', v_d - v_held));
  if pay.user_id is not null then
    perform core.notify(pay.user_id, 'withdraw', 'Ödemene itiraz yapıldı',
      v_code || ': kartınla yaptığın yüklemeye itiraz edildi. Cüzdanında duran ' || to_char(v_held, 'FM999G999G990D00')
      || ' TL itiraz sonuçlanana kadar donduruldu; bu sürede para iadesi isteyemezsin.', '/cuzdan', 'cb-' || v_id::text || '-open');
  end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'held', v_held, 'spent', v_d - v_held);
end $$;

-- Sonuçlandır: refund_card (harcanmamış kısım karta iade, sağlayıcı iade numarası şart), lost (kaybedildi), won (kazanıldı)
create or replace function api.admin_decide_chargeback(p_id uuid, p_outcome text, p_ref text default null, p_note text default null)
returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare c finance.chargebacks; v_res record; v_journal uuid; v_ref text := nullif(trim(p_ref), ''); v_status text; v_title text; v_body text;
begin
  if not core.has_action_any('finance.chargeback.decide') then
    raise exception 'İtiraz sonuçlandırma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_outcome not in ('refund_card', 'lost', 'won') then
    raise exception 'Sonuç geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select * into c from finance.chargebacks where id = p_id for update;
  if not found then raise exception 'İtiraz bulunamadı' using errcode = 'no_data_found'; end if;
  if c.status <> 'open' then
    raise exception 'Bu itiraz zaten sonuçlanmış (durum: %)', c.status using errcode = 'invalid_parameter_value';
  end if;
  if p_note is not null and length(p_note) > 500 then
    raise exception 'Not en çok 500 karakter olabilir' using errcode = 'invalid_parameter_value';
  end if;

  if p_outcome = 'won' then
    if c.held > 0 then
      select * into v_res from finance._post('chargeback_return', 'İtiraz kazanıldı, tutar cüzdana döndü ' || c.code, 'cb-ret-' || c.id::text,
        'chargeback', c.id::text, c.hold_journal_id,
        jsonb_build_array(
          jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -c.held),
          jsonb_build_object('account', finance.wallet_of(c.user_id), 'bucket', 'available', 'amount', c.held)),
        auth.uid());
      v_journal := v_res.journal_id;
    end if;
    v_status := 'won'; v_title := 'İtiraz sonuçlandı';
    v_body := c.code || ': itiraz lehine sonuçlandı, dondurulan tutar cüzdanına geri döndü.';
  else
    if p_outcome = 'refund_card' then
      if c.held <= 0 then
        raise exception 'Karta iade edilecek harcanmamış tutar yok; "kaybedildi" olarak kapat' using errcode = 'invalid_parameter_value';
      end if;
      if v_ref is null or length(v_ref) < 3 or length(v_ref) > 80 then
        raise exception 'Sağlayıcı iade numarası (3-80 karakter) zorunlu' using errcode = 'invalid_parameter_value';
      end if;
      insert into finance.card_refund_lines (chargeback_id, payment_id, amount, status, provider_ref, done_at, done_by)
      values (c.id, c.payment_id, c.held, 'done', v_ref, now(), auth.uid());
    end if;
    if c.held > 0 then
      select * into v_res from finance._post('chargeback_close', 'İtiraz kapandı ' || c.code, 'cb-close-' || c.id::text,
        'chargeback', c.id::text, c.hold_journal_id,
        jsonb_build_array(
          jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', -c.held),
          jsonb_build_object('account', finance.system_account('provider_clearing'), 'bucket', 'available', 'amount', c.held)),
        auth.uid());
      v_journal := v_res.journal_id;
    end if;
    v_status := case p_outcome when 'refund_card' then 'refunded_card' else 'lost' end;
    v_title := 'İtiraz sonuçlandı';
    v_body := c.code || ': ' || case p_outcome
      when 'refund_card' then 'dondurulan ' || to_char(c.held, 'FM999G999G990D00') || ' TL kartına iade edildi.'
      else 'itiraz sonuçlandı; dondurulan tutar kapatıldı. Harcanan kısım ücret olarak tahsil edilmiş sayılır.' end;
  end if;

  update finance.chargebacks set status = v_status, final_journal_id = v_journal, decided_by = auth.uid(),
         decided_at = now(), decision_note = nullif(trim(p_note), ''), provider_ref = coalesce(v_ref, provider_ref) where id = c.id;
  perform core.write_audit('finance.chargeback.decided', 'chargebacks', c.id::text, null,
    jsonb_build_object('code', c.code, 'outcome', p_outcome, 'held', c.held, 'spent', c.spent));
  if c.user_id is not null then
    perform core.notify(c.user_id, 'withdraw', v_title, v_body, '/cuzdan', 'cb-' || c.id::text || '-end');
  end if;
end $$;

create or replace function api.admin_chargebacks(p_tab text default 'open', p_q text default null,
                                                 p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total integer; v_items jsonb;
begin
  if not core.has_action_any('finance.chargeback.list') then
    raise exception 'İtirazları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select jsonb_build_object('open', count(*) filter (where status = 'open'),
    'refunded_card', count(*) filter (where status = 'refunded_card'), 'lost', count(*) filter (where status = 'lost'),
    'won', count(*) filter (where status = 'won'), 'all', count(*)) into v_counts from finance.chargebacks;

  with f as (
    select c.*, pr.full_name as user_name, p.card_brand, p.card_last4, p.provider_ref as payment_ref, p.completed_at as paid_at,
           p.purpose, p.amount as payment_amount, p.provider
      from finance.chargebacks c
      join finance.payments p on p.id = c.payment_id
      left join core.profiles pr on pr.id = c.user_id
     where (p_tab = 'all' or c.status = p_tab)
       and (v_q is null or c.code ilike '%' || v_q || '%' or pr.full_name ilike '%' || v_q || '%'
            or p.card_last4 = v_q or coalesce(c.provider_ref, '') ilike '%' || v_q || '%' or coalesce(p.provider_ref, '') ilike '%' || v_q || '%'))
  select (select count(*) from f), coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'code', x.code, 'status', x.status, 'payment_id', x.payment_id, 'purpose', x.purpose, 'provider', x.provider,
      'user_id', x.user_id, 'user_name', x.user_name, 'disputed', x.disputed, 'held', x.held, 'spent', x.spent,
      'reason', x.reason, 'provider_ref', x.provider_ref, 'due_at', x.due_at, 'opened_at', x.opened_at,
      'decided_at', x.decided_at, 'decision_note', x.decision_note,
      'card_brand', x.card_brand, 'card_last4', x.card_last4, 'payment_ref', x.payment_ref, 'paid_at', x.paid_at,
      'payment_amount', x.payment_amount,
      'can_decide', x.status = 'open' and core.has_action_any('finance.chargeback.decide'))
      order by (case when x.status = 'open' then x.due_at end) asc nulls last, x.opened_at desc), '[]'::jsonb)
    into v_total, v_items
    from (select * from f order by (case when status = 'open' then due_at end) asc nulls last, opened_at desc
          limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

-- ============================================================ 9) Tutarlılık kontrolü
-- "İade bekliyor" hesabı = açık iade talepleri + açık itirazlarda dondurulan tutar; ayrıca bir ödemeden fazla karta iade olmamalı
create or replace function finance.reconcile() returns table (problem text, detail text)
language plpgsql security definer set search_path = finance, core, expertise, pg_temp as $$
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
    select 'odeme_defterde_yok', id::text from finance.payments where status = 'succeeded' and purpose = 'topup' and journal_id is null
    union all
    select 'iade_bekleyen_uyusmuyor',
           coalesce((select sum(p.amount) from finance.postings p where p.account_id = finance.system_account('payout_pending')), 0)::text
           || ' / ' || (coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)
                       + coalesce((select sum(held) from finance.chargebacks where status = 'open'), 0))::text
     where coalesce((select sum(p.amount) from finance.postings p where p.account_id = finance.system_account('payout_pending')), 0)
        <> coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)
         + coalesce((select sum(held) from finance.chargebacks where status = 'open'), 0)
    union all
    select 'guvence_odemesi_eksik', g.id::text from expertise.guarantees g
     where g.payment_id is not null and not exists (select 1 from finance.payments p where p.id = g.payment_id and p.status = 'succeeded')
    union all
    select 'karta_iade_fazla', l.payment_id::text
      from finance.card_refund_lines l join finance.payments p on p.id = l.payment_id
     where l.status in ('pending', 'done')
     group by l.payment_id, p.amount having sum(l.amount) > p.amount
    union all
    select 'kart_iade_satiri_eksik', w.id::text from finance.withdrawals w
     where w.method = 'card' and w.status in ('requested', 'paid')
       and coalesce((select sum(l.amount) from finance.card_refund_lines l where l.withdrawal_id = w.id and l.status in ('pending', 'done')), 0) <> w.net
  ) r;
  if jsonb_array_length(v) > 0 then
    insert into core.audit_log (actor_id, action, entity, entity_id, new_value)
    values (null, 'finance.reconcile_failed', 'finance', null, v);
  end if;
  return query select x ->> 'problem', x ->> 'detail' from jsonb_array_elements(v) x;
end $$;

-- ============================================================ 10) Yetkiler
revoke execute on function
  api.withdraw_info(), api.request_card_withdrawal(numeric, text), api.my_withdrawals(integer, integer),
  api.admin_withdrawals(text, text, integer, integer), api.admin_card_refund_done(uuid, jsonb, text),
  api.admin_guarantee_card_refund_done(uuid, text, text),
  api.admin_open_chargeback(uuid, numeric, text, text, date), api.admin_decide_chargeback(uuid, text, text, text),
  api.admin_chargebacks(text, text, integer, integer)
  from public, anon;
grant execute on function
  api.withdraw_info(), api.request_card_withdrawal(numeric, text), api.my_withdrawals(integer, integer),
  api.admin_withdrawals(text, text, integer, integer), api.admin_card_refund_done(uuid, jsonb, text),
  api.admin_guarantee_card_refund_done(uuid, text, text),
  api.admin_open_chargeback(uuid, numeric, text, text, date), api.admin_decide_chargeback(uuid, text, text, text),
  api.admin_chargebacks(text, text, integer, integer)
  to authenticated;
