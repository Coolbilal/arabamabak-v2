-- 0061 Ödeme çekirdeği (sağlayıcıdan bağımsız iskelet)
-- KULLANICI KARARLARI (28 Aralık): iyzico, PayTR ve sanal pos eklenebilecek yapı kurulur ama BAĞLANMAZ; mevcut test modu
-- aynen sürer. Kartla ödeme: cüzdana para yükleme + ilan/ekspertiz/paket/premium ücretini kartla ödemek (kart ödemesi önce
-- cüzdana yazılır, ücret cüzdandan düşer; defter mantığı tek kalır). Açık artırma bloke (teminat) YALNIZCA cüzdanla.
-- Güvence bedeli bağlantı üzerinden ödeme sayfasına yönlenir (araç sahibi üye değildir, cüzdana girmez).
-- Komisyon: kalem bazında müşteri ya da arabamabak.com üstlenir (adminden). Taksit ve banka kampanyaları adminden.
-- Hepsi güvenli varsayılanlarla gelir: sağlayıcı 'test', mod 'test'; uygulanınca hiçbir akış değişmez.
-- İçerik:
--   1) ödeme kaydı genişlemesi (finance.payments) ve koruma tetikleyicisi
--   2) sağlayıcı bildirim kaydı (finance.payment_events)
--   3) komisyon kuralları ve taksit kuralları
--   4) ayarlar, sağlayıcı anahtar alanları, canlıya geçiş denetimi
--   5) iç işlevler: teklif hesabı, tamamlama (cüzdan ya da güvence), komisyon gideri
--   6) üye / ziyaretçi işlevleri
--   7) sunucu (service_role) işlevleri
--   8) yönetici işlevleri ve yetki eylemleri
--   9) zamanlanmış iş: yarım kalan ödemeler
--  10) tutarlılık kontrolü ve günlük rapora "sağlayıcı komisyonu"

-- ============================================================ 1) Ödeme kaydı genişlemesi
alter table finance.payments alter column user_id drop not null;

alter table finance.payments drop constraint if exists payments_purpose_check;
alter table finance.payments add constraint payments_purpose_check check (purpose in ('topup', 'guarantee'));
alter table finance.payments add constraint payments_owner_check check (
  (purpose = 'topup' and user_id is not null) or (purpose = 'guarantee' and user_id is null));

alter table finance.payments
  add column if not exists intent          text check (intent in ('listing_fee', 'expertise_fee', 'package_fee', 'premium_fee')),
  add column if not exists ref_kind        text,
  add column if not exists ref_id          text,
  add column if not exists idem_key        text check (idem_key is null or length(idem_key) between 8 and 80),
  add column if not exists installment_count integer not null default 1 check (installment_count between 1 and 12),
  add column if not exists bank            text check (bank is null or length(bank) <= 60),
  add column if not exists commission_payer text not null default 'company' check (commission_payer in ('customer', 'company')),
  add column if not exists commission_amount numeric(14,2) not null default 0 check (commission_amount >= 0),
  add column if not exists installment_fee  numeric(14,2) not null default 0 check (installment_fee >= 0),
  add column if not exists customer_fee     numeric(14,2) not null default 0 check (customer_fee >= 0),
  add column if not exists company_fee      numeric(14,2) not null default 0 check (company_fee >= 0),
  add column if not exists charge_total     numeric(14,2) check (charge_total is null or charge_total > 0),
  add column if not exists provider_token   text,
  add column if not exists redirect_url     text check (redirect_url is null or redirect_url ~ '^https://'),
  add column if not exists expires_at       timestamptz,
  add column if not exists error_code       text check (error_code is null or length(error_code) <= 60),
  add column if not exists error_message    text check (error_message is null or length(error_message) <= 300),
  add column if not exists card_last4       text check (card_last4 is null or card_last4 ~ '^[0-9]{4}$'),
  add column if not exists card_brand       text check (card_brand is null or length(card_brand) <= 30),
  add column if not exists card_bank        text check (card_bank is null or length(card_bank) <= 60);

create unique index if not exists payments_user_idem_unique on finance.payments (user_id, idem_key) where idem_key is not null;
create index if not exists payments_status_idx on finance.payments (status, created_at desc);
create index if not exists payments_ref_idx on finance.payments (ref_kind, ref_id) where ref_id is not null;

-- Güvence ödemesi bağlantısı (iade ve kayıt için)
alter table expertise.guarantees add column if not exists payment_id uuid references finance.payments(id);

-- Koruma: silinmez; sonuçlanmış ödeme değişmez; tek istisna: süresi dolduğu için "başarısız" yazılmış ödemeye sağlayıcıdan
-- DOĞRULANMIŞ başarı bildirimi sonradan gelirse (para alınmıştır) kart bilgisi yazılır ve başarıya çevrilebilir.
create or replace function finance.payments_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Ödeme kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status = 'succeeded' then
    raise exception 'Sonuçlanmış ödeme değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status = 'failed' and not (old.error_code = 'expired' and new.status in ('failed', 'succeeded')) then
    raise exception 'Sonuçlanmış ödeme değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.user_id, new.provider, new.amount, new.purpose, new.ref_kind, new.ref_id, new.charge_total, new.commission_payer)
     is distinct from (old.id, old.user_id, old.provider, old.amount, old.purpose, old.ref_kind, old.ref_id, old.charge_total, old.commission_payer) then
    raise exception 'Ödeme tutarı ve sahibi değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;

-- ============================================================ 2) Sağlayıcı bildirim kaydı (silinmez)
create table finance.payment_events (
  id            bigint generated always as identity primary key,
  provider      text not null,
  event_key     text not null check (length(event_key) between 3 and 200),
  event_type    text not null check (length(event_type) <= 60),
  payment_id    uuid references finance.payments(id),
  signature_ok  boolean not null default false,
  payload       jsonb not null default '{}'::jsonb,
  received_at   timestamptz not null default now(),
  processed_at  timestamptz,
  result        text check (result is null or length(result) <= 40),
  error         text check (error is null or length(error) <= 300),
  unique (provider, event_key)
);
create index payment_events_payment_idx on finance.payment_events (payment_id);
create index payment_events_time_idx on finance.payment_events (received_at desc);
alter table finance.payment_events enable row level security;          -- politika yok: istemciye kapalı
revoke all on finance.payment_events from public, anon, authenticated;

create or replace function finance.payment_events_guard() returns trigger
language plpgsql set search_path = pg_catalog, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Bildirim kaydı silinemez' using errcode = 'insufficient_privilege';
  end if;
  if (new.id, new.provider, new.event_key, new.event_type, new.payload, new.signature_ok, new.received_at)
     is distinct from (old.id, old.provider, old.event_key, old.event_type, old.payload, old.signature_ok, old.received_at) then
    raise exception 'Bildirim içeriği değiştirilemez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger payment_events_guard before update or delete on finance.payment_events
  for each row execute function finance.payment_events_guard();
revoke all on function finance.payment_events_guard() from public, anon, authenticated;

-- ============================================================ 3) Komisyon ve taksit kuralları
-- Komisyon: sağlayıcının aldığı oran. Kim üstleniyor: customer = müşterinin kart tutarına eklenir (net tutar eksilmesin diye
-- brüt hesaplanır), company = arabamabak.com üstlenir (cüzdan yüklemelerinde defterde gider olarak görünür).
create table finance.fee_rules (
  kind       text primary key check (kind in ('topup', 'listing_fee', 'expertise_fee', 'package_fee', 'premium_fee', 'guarantee')),
  label      text not null,
  payer      text not null default 'company' check (payer in ('customer', 'company')),
  rate_pct   numeric(5,2) not null default 0 check (rate_pct >= 0 and rate_pct <= 20),
  fixed_fee  numeric(8,2) not null default 0 check (fixed_fee >= 0 and fixed_fee <= 100),
  updated_at timestamptz not null default now(),
  updated_by uuid
);
insert into finance.fee_rules (kind, label) values
  ('topup', 'Cüzdana para yükleme'), ('listing_fee', 'Açık artırma ilan ücreti'), ('expertise_fee', 'Ekspertiz ücreti'),
  ('package_fee', 'Kurumsal paket ücreti'), ('premium_fee', 'Premium ilan ücreti'), ('guarantee', 'Ekspertiz güvence bedeli');
alter table finance.fee_rules enable row level security;
revoke all on finance.fee_rules from public, anon, authenticated;

-- Taksit seçenekleri ve banka kampanyaları. bank boşsa tüm kartlar. extra_pct = vade farkı (anaparaya yüzde).
create table finance.installment_rules (
  id           bigint generated always as identity primary key,
  label        text not null check (length(trim(label)) between 2 and 80),
  bank         text check (bank is null or length(trim(bank)) between 2 and 60),
  installments integer not null check (installments between 2 and 12),
  extra_pct    numeric(5,2) not null default 0 check (extra_pct >= 0 and extra_pct <= 50),
  payer        text not null default 'customer' check (payer in ('customer', 'company')),
  min_amount   numeric(12,2) not null default 0 check (min_amount >= 0),
  starts_on    date,
  ends_on      date,
  kinds        text[],
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  updated_by   uuid,
  check (ends_on is null or starts_on is null or ends_on >= starts_on)
);
create trigger installment_rules_touch before update on finance.installment_rules
  for each row execute function core.touch_updated_at();
alter table finance.installment_rules enable row level security;
revoke all on finance.installment_rules from public, anon, authenticated;

-- ============================================================ 4) Ayarlar, sağlayıcı anahtar alanları, canlıya geçiş denetimi
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('payment.card_enabled',        'true', 'boolean', 'finance', true,  'Kartla ödeme açık mı (kapalıysa yalnızca cüzdan kullanılır)'),
  ('payment.installments_enabled','false','boolean', 'finance', true,  'Taksit seçenekleri gösterilsin mi (kurallar Taksit ve kampanyalar sekmesinde)'),
  ('payment.min_card_amount',     '1',    'number',  'finance', true,  'Tek kart ödemesinde en az tutar (TL)'),
  ('payment.pending_minutes',     '30',   'number',  'finance', false, 'Tamamlanmayan kart ödemesi kaç dakika sonra süresi doldu sayılır')
on conflict (key) do nothing;

-- Sağlayıcı anahtarları (şifreli; 0049'daki tabloya yeni adlar eklenir)
alter table core.provider_secrets drop constraint if exists provider_secrets_key_check;
alter table core.provider_secrets add constraint provider_secrets_key_check check (key in (
  'resend.api_key', 'iletimerkezi.key', 'iletimerkezi.hash',
  'iyzico.api_key', 'iyzico.secret_key',
  'paytr.merchant_id', 'paytr.merchant_key', 'paytr.merchant_salt',
  'sanalpos.client_id', 'sanalpos.store_key', 'sanalpos.username', 'sanalpos.password', 'sanalpos.terminal_id'));

-- Hangi sağlayıcının hangi anahtarları var (ekran ve sunucu aynı listeyi kullanır). Sanal pos anahtarları bankaya göre
-- değişir; banka belli olunca gerekirse eklenir.
create or replace function finance._payment_key_defs()
returns table (provider text, key text, label text, required boolean, ord integer)
language sql immutable set search_path = pg_temp as $$
  select * from (values
    ('iyzico',    'iyzico.api_key',       'iyzico API anahtarı (apiKey)',                  true,  1),
    ('iyzico',    'iyzico.secret_key',    'iyzico gizli anahtarı (secretKey)',             true,  2),
    ('paytr',     'paytr.merchant_id',    'PayTR mağaza numarası (merchant_id)',           true,  3),
    ('paytr',     'paytr.merchant_key',   'PayTR mağaza parolası (merchant_key)',          true,  4),
    ('paytr',     'paytr.merchant_salt',  'PayTR gizli anahtarı (merchant_salt)',          true,  5),
    ('sanal_pos', 'sanalpos.client_id',   'Sanal pos üye işyeri / mağaza numarası',        true,  6),
    ('sanal_pos', 'sanalpos.store_key',   'Sanal pos 3D mağaza anahtarı (store key)',      true,  7),
    ('sanal_pos', 'sanalpos.username',    'Sanal pos API kullanıcı adı (varsa)',           false, 8),
    ('sanal_pos', 'sanalpos.password',    'Sanal pos API parolası (varsa)',                false, 9),
    ('sanal_pos', 'sanalpos.terminal_id', 'Sanal pos terminal numarası (varsa)',           false, 10)
  ) t (provider, key, label, required, ord)
$$;

-- Sağlayıcı canlıya hazır mı: test değil ve zorunlu anahtarların hepsi tanımlı
create or replace function finance._provider_ready(p_provider text) returns boolean
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select p_provider in ('iyzico', 'paytr', 'sanal_pos')
     and not exists (select 1 from finance._payment_key_defs() d
                      where d.provider = p_provider and d.required
                        and not exists (select 1 from core.provider_secrets s where s.key = d.key))
$$;

-- Ayar doğrulama: sağlayıcı adı, mod, sayı sınırları; canlı mod yalnızca hazır bir sağlayıcıyla
create or replace function core.check_payment_setting() returns trigger
language plpgsql security definer set search_path = core, finance, pg_temp as $$
declare v text := new.value #>> '{}'; v_mode text; v_prov text;
begin
  if new.key = 'payment.provider' then
    if jsonb_typeof(new.value) <> 'string' or v not in ('test', 'iyzico', 'paytr', 'sanal_pos') then
      raise exception 'Sağlayıcı test, iyzico, paytr ya da sanal_pos olmalı' using errcode = 'invalid_parameter_value';
    end if;
    select value #>> '{}' into v_mode from core.settings where key = 'payment.mode';
    if coalesce(v_mode, 'test') = 'live' and not finance._provider_ready(v) then
      raise exception 'Canlı moddayken sağlayıcı değişemez: önce modu test yap ya da yeni sağlayıcının anahtarlarını gir' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key = 'payment.mode' then
    if jsonb_typeof(new.value) <> 'string' or v not in ('test', 'live') then
      raise exception 'Mod test ya da live olmalı' using errcode = 'invalid_parameter_value';
    end if;
    if v = 'live' then
      select value #>> '{}' into v_prov from core.settings where key = 'payment.provider';
      if not finance._provider_ready(coalesce(v_prov, 'test')) then
        raise exception 'Canlıya geçmek için gerçek bir sağlayıcı seçili ve zorunlu anahtarları girilmiş olmalı' using errcode = 'invalid_parameter_value';
      end if;
    end if;
  elsif new.key = 'payment.min_card_amount' then
    if jsonb_typeof(new.value) <> 'number' or v::numeric < 0.01 or v::numeric > 100000 then
      raise exception 'En az kart tutarı 0,01 ile 100000 arasında olmalı' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key = 'payment.pending_minutes' then
    if jsonb_typeof(new.value) <> 'number' or v::numeric < 5 or v::numeric > 1440 or v::numeric <> trunc(v::numeric) then
      raise exception 'Süre 5 ile 1440 dakika arasında tam sayı olmalı' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key in ('payment.card_enabled', 'payment.installments_enabled') then
    if jsonb_typeof(new.value) <> 'boolean' then
      raise exception 'Değer açık/kapalı olmalı' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;
create trigger settings_check_payment before insert or update on core.settings
  for each row when (new.key like 'payment.%') execute function core.check_payment_setting();
revoke all on function core.check_payment_setting(), finance._payment_key_defs(), finance._provider_ready(text)
  from public, anon, authenticated;

-- Ödeme ayarını sunucu içinden yazar (yetki denetimi çağıran işlevde); geçmiş + denetim kaydı
create or replace function finance._set_payment_setting(p_key text, p_value jsonb) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_old jsonb;
begin
  select value into v_old from core.settings where key = p_key for update;
  if not found then raise exception 'Ayar bulunamadı: %', p_key using errcode = 'no_data_found'; end if;
  if v_old is not distinct from p_value then return; end if;
  update core.settings set value = p_value, updated_at = now(), updated_by = auth.uid() where key = p_key;
  insert into core.settings_history (key, old_value, new_value, changed_by) values (p_key, v_old, p_value, auth.uid());
  perform core.write_audit('setting.update', 'settings', p_key, v_old, p_value);
end $$;
revoke all on function finance._set_payment_setting(text, jsonb) from public, anon, authenticated;

-- ============================================================ 5) İç işlevler
-- Teklif hesabı: kartın çekeceği tutar, komisyon, taksit farkı; kim ne kadar üstleniyor
create or replace function finance._quote(p_kind text, p_amount numeric, p_installments integer, p_bank text)
returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare r finance.fee_rules; ir finance.installment_rules; v_n integer := coalesce(p_installments, 1);
        v_inst numeric := 0; v_inst_payer text := 'customer'; v_base numeric; v_total numeric; v_comm numeric;
        v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  select * into r from finance.fee_rules where kind = p_kind;
  if not found then raise exception 'Ücret türü geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if v_n < 1 or v_n > 12 then raise exception 'Taksit sayısı geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if v_n > 1 then
    if not coalesce((core.get_setting('payment.installments_enabled') #>> '{}')::boolean, false) then
      raise exception 'Taksit şu an kapalı' using errcode = 'invalid_parameter_value';
    end if;
    select * into ir from finance.installment_rules x
     where x.is_active and x.installments = v_n
       and (x.bank is null or lower(x.bank) = lower(coalesce(p_bank, '')))
       and (x.starts_on is null or v_today >= x.starts_on) and (x.ends_on is null or v_today <= x.ends_on)
       and p_amount >= x.min_amount and (x.kinds is null or p_kind = any (x.kinds))
     order by (x.bank is not null) desc, x.extra_pct asc limit 1;
    if not found then
      raise exception 'Bu taksit seçeneği bu tutar ya da kart için geçerli değil' using errcode = 'invalid_parameter_value';
    end if;
    v_inst := round(p_amount * ir.extra_pct / 100, 2);
    v_inst_payer := ir.payer;
  end if;
  v_base := p_amount + case when v_inst_payer = 'customer' then v_inst else 0 end;
  if r.payer = 'customer' then
    v_total := ceil((v_base + r.fixed_fee) / (1 - r.rate_pct / 100) * 100) / 100;
    v_comm := v_total - v_base;
  else
    v_total := v_base;
    v_comm := round(v_base * r.rate_pct / 100 + r.fixed_fee, 2);
  end if;
  return jsonb_build_object(
    'kind', p_kind, 'amount', p_amount, 'installments', v_n, 'bank', p_bank,
    'rule_id', ir.id, 'rule_label', ir.label,
    'commission_payer', r.payer, 'commission_amount', v_comm,
    'installment_fee', v_inst, 'installment_payer', v_inst_payer,
    'customer_fee', v_total - p_amount,
    'company_fee', (case when v_inst_payer = 'company' then v_inst else 0 end) + (case when r.payer = 'company' then v_comm else 0 end),
    'charge_total', v_total, 'per_installment', round(v_total / v_n, 2));
end $$;
revoke all on function finance._quote(text, numeric, integer, text) from public, anon, authenticated;

-- Şirketin üstlendiği sağlayıcı komisyonu: sağlayıcı bize (tutar - komisyon) öder; gider olarak yazılır
create or replace function finance.record_provider_fee(p_payment uuid, p_fee numeric) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_res record;
begin
  if p_fee is null or p_fee <= 0 then return null; end if;
  select * into v_res from finance._post('provider_fee', 'Sağlayıcı komisyonu (şirket üstlendi)',
    'payment_fee:' || p_payment::text, 'payment', p_payment::text, null,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('provider_clearing'), 'bucket', 'available', 'amount', p_fee),
      jsonb_build_object('account', finance.system_account('company_revenue'),   'bucket', 'available', 'amount', -p_fee)));
  return v_res.journal_id;
end $$;
revoke all on function finance.record_provider_fee(uuid, numeric) from public, anon, authenticated;

alter table finance.journals drop constraint if exists journals_type_check;
alter table finance.journals add constraint journals_type_check check (type in
  ('topup', 'hold', 'release', 'capture', 'listing_fee', 'premium_fee',
   'package_fee', 'expertise_fee', 'refund', 'adjustment',
   'withdraw_request', 'withdraw_paid', 'withdraw_return', 'provider_fee'));

-- Güvence bedeli alındı (kartla): talep onay kapısı bu durumu arar
create or replace function expertise._receive_guarantee(p_guarantee uuid, p_payment uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare g expertise.guarantees; r expertise.requests;
begin
  select * into g from expertise.guarantees where id = p_guarantee for update;
  if not found then raise exception 'Güvence kaydı bulunamadı' using errcode = 'no_data_found'; end if;
  if g.status = 'received' and g.payment_id = p_payment then return; end if;
  if g.status <> 'awaiting' then
    raise exception 'Güvence zaten işaretli ya da kapanmış' using errcode = 'invalid_parameter_value';
  end if;
  select * into r from expertise.requests where id = g.request_id for update;
  update expertise.guarantees set status = 'received', received_at = now(), received_by = null,
         received_note = 'Kartla ödendi', payment_id = p_payment where id = g.id;
  perform expertise._event(r.id, r.status, 'Güvence bedeli kartla ödendi');
  perform core.write_audit('expertise.guarantee_received', 'requests', r.id::text, null,
    jsonb_build_object('received', true, 'amount', g.amount, 'by', 'card', 'payment', p_payment));
  if r.status::text = 'cancelled' then
    perform core.notify_admins('admin_alert', 'İptal edilmiş talepte güvence kartla ödendi: ' || r.code,
      'Ödeme alındı ama talep iptal. Güvence iadesi için Finans > Güvence bedelleri ekranına bak.', '/finans/guvence',
      'gcancel:' || g.id::text);
  end if;
end $$;
revoke all on function expertise._receive_guarantee(uuid, uuid) from public, anon, authenticated;

-- Ödemeyi tamamlar (sağlayıcıdan doğrulanmış başarı). Birden çok kez gelse de bir kez işler.
-- Cüzdan yüklemesi: cüzdana yazar (+ şirket komisyon gideri). Güvence: talebi "güvence alındı" yapar.
create or replace function finance.complete_payment(p_payment uuid, p_provider_ref text default null) returns uuid
language plpgsql security definer set search_path = finance, core, expertise, pg_temp as $$
declare v_p finance.payments; v_journal uuid;
begin
  select * into v_p from finance.payments where id = p_payment for update;
  if not found then raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found'; end if;
  if v_p.status = 'succeeded' then return v_p.journal_id; end if;
  if v_p.status = 'failed' and coalesce(v_p.error_code, '') <> 'expired' then
    raise exception 'Başarısız ödeme tamamlanamaz' using errcode = 'invalid_parameter_value';
  end if;
  if v_p.purpose = 'topup' then
    v_journal := finance.credit_wallet(v_p.user_id, v_p.amount, 'payment:' || p_payment::text, 'payment', p_payment::text);
    perform finance.record_provider_fee(p_payment, v_p.company_fee);
  else
    perform expertise._receive_guarantee(v_p.ref_id::uuid, p_payment);
  end if;
  update finance.payments set status = 'succeeded', provider_ref = coalesce(p_provider_ref, provider_ref),
         journal_id = v_journal, completed_at = now(), error_code = null, error_message = null where id = p_payment;
  return v_journal;
end $$;
revoke all on function finance.complete_payment(uuid, text) from public, anon, authenticated;

-- ============================================================ 6) Üye / ziyaretçi işlevleri
-- Ödeme seçenekleri ve fiyat teklifi (herkese açık; tutarı gösterir, hiçbir şey kaydetmez)
create or replace function api.get_payment_options(p_kind text default 'topup', p_amount numeric default null)
returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_kind text := coalesce(p_kind, 'topup'); v_prov text; v_inst boolean; v_opts jsonb := '[]'::jsonb;
        v_first jsonb; r record; v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if not exists (select 1 from finance.fee_rules where kind = v_kind) then
    raise exception 'Ücret türü geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  v_prov := coalesce(core.get_setting('payment.provider') #>> '{}', 'test');
  v_inst := coalesce((core.get_setting('payment.installments_enabled') #>> '{}')::boolean, false);
  if p_amount is not null and p_amount > 0 then
    v_first := finance._quote(v_kind, round(p_amount, 2), 1, null) || jsonb_build_object('label', 'Tek çekim');
    v_opts := jsonb_build_array(v_first);
    if v_inst then
      for r in
        select distinct x.bank, x.installments from finance.installment_rules x
         where x.is_active and (x.starts_on is null or v_today >= x.starts_on) and (x.ends_on is null or v_today <= x.ends_on)
           and p_amount >= x.min_amount and (x.kinds is null or v_kind = any (x.kinds))
         order by x.bank nulls first, x.installments loop
        v_opts := v_opts || (finance._quote(v_kind, round(p_amount, 2), r.installments, r.bank)
                  || jsonb_build_object('label', r.installments || ' taksit'));
      end loop;
    end if;
  end if;
  return jsonb_build_object(
    'card_enabled', coalesce((core.get_setting('payment.card_enabled') #>> '{}')::boolean, true),
    'provider', v_prov, 'test_mode', v_prov = 'test',
    'installments_enabled', v_inst,
    'min_amount', coalesce((core.get_setting('payment.min_card_amount') #>> '{}')::numeric, 1),
    'options', v_opts);
end $$;

-- Kart ödemesi başlat (giriş şart). Kart ödemesi önce cüzdana yazılır; p_intent doluysa ücret (ilan, ekspertiz, paket, premium)
-- için yüklendiği not edilir ve komisyon o kalemin kuralına göre hesaplanır. Aynı p_key ile tekrar çağrı yeni ödeme açmaz.
create or replace function api.start_card_payment(
  p_amount numeric, p_intent text default null, p_installments integer default 1, p_bank text default null, p_key text default null
) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_uid uuid := auth.uid(); v_kind text := coalesce(p_intent, 'topup'); v_amt numeric := round(p_amount, 2);
        v_min numeric; v_max numeric := coalesce((core.get_setting('wallet.max_topup') #>> '{}')::numeric, 100000);
        v_prov text; q jsonb; v_id uuid; v_ex finance.payments; v_exp timestamptz; v_n integer := coalesce(p_installments, 1);
begin
  if v_uid is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if not coalesce((core.get_setting('payment.card_enabled') #>> '{}')::boolean, true) then
    raise exception 'Kartla ödeme şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if p_intent is not null and p_intent not in ('listing_fee', 'expertise_fee', 'package_fee', 'premium_fee') then
    raise exception 'Ödeme amacı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  v_min := case when p_intent is null then coalesce((core.get_setting('wallet.min_topup') #>> '{}')::numeric, 100)
                else coalesce((core.get_setting('payment.min_card_amount') #>> '{}')::numeric, 1) end;
  if v_amt is null or v_amt < v_min or v_amt > v_max then
    raise exception 'Tutar % ile % TL arasında olmalı', v_min, v_max using errcode = 'invalid_parameter_value';
  end if;
  if p_key is not null then
    if length(p_key) not between 8 and 80 then raise exception 'İstek anahtarı geçersiz' using errcode = 'invalid_parameter_value'; end if;
    select * into v_ex from finance.payments where user_id = v_uid and idem_key = p_key;
    if found then
      if v_ex.amount <> v_amt then
        raise exception 'Bu istek anahtarı başka bir tutarla kullanılmış' using errcode = 'unique_violation';
      end if;
      return jsonb_build_object('id', v_ex.id, 'provider', v_ex.provider, 'test_mode', v_ex.provider = 'test',
        'amount', v_ex.amount, 'charge_total', coalesce(v_ex.charge_total, v_ex.amount), 'customer_fee', v_ex.customer_fee,
        'installments', v_ex.installment_count, 'status', v_ex.status, 'expires_at', v_ex.expires_at);
    end if;
  end if;
  if (select count(*) from finance.payments where user_id = v_uid and status = 'pending' and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Çok fazla tamamlanmamış ödemen var. Biraz bekleyip tekrar dene' using errcode = 'insufficient_privilege';
  end if;
  q := finance._quote(v_kind, v_amt, v_n, nullif(trim(p_bank), ''));
  v_prov := coalesce(core.get_setting('payment.provider') #>> '{}', 'test');
  v_exp := now() + make_interval(mins => coalesce((core.get_setting('payment.pending_minutes') #>> '{}')::int, 30));
  insert into finance.payments (user_id, provider, amount, purpose, intent, idem_key, installment_count, bank,
                                commission_payer, commission_amount, installment_fee, customer_fee, company_fee, charge_total, expires_at)
  values (v_uid, v_prov, v_amt, 'topup', p_intent, p_key, v_n, nullif(trim(p_bank), ''),
          q ->> 'commission_payer', (q ->> 'commission_amount')::numeric, (q ->> 'installment_fee')::numeric,
          (q ->> 'customer_fee')::numeric, (q ->> 'company_fee')::numeric, (q ->> 'charge_total')::numeric, v_exp)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'provider', v_prov, 'test_mode', v_prov = 'test', 'amount', v_amt,
    'charge_total', (q ->> 'charge_total')::numeric, 'customer_fee', (q ->> 'customer_fee')::numeric,
    'installments', v_n, 'status', 'pending', 'expires_at', v_exp);
end $$;

-- Kendi ödemesinin durumu (sonuç sayfası bunu sorgular)
create or replace function api.get_my_payment(p_payment uuid) returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare p finance.payments;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into p from finance.payments where id = p_payment and user_id = auth.uid();
  if not found then raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found'; end if;
  return jsonb_build_object(
    'id', p.id, 'status', p.status, 'purpose', p.purpose, 'intent', p.intent, 'provider', p.provider,
    'test_mode', p.provider = 'test', 'amount', p.amount, 'charge_total', coalesce(p.charge_total, p.amount),
    'customer_fee', p.customer_fee, 'installments', p.installment_count, 'created_at', p.created_at,
    'completed_at', p.completed_at, 'expires_at', p.expires_at,
    'redirect_url', case when p.status = 'pending' then p.redirect_url end,
    'card_last4', p.card_last4, 'card_brand', p.card_brand, 'error_message', p.error_message);
end $$;

create or replace function api.my_payments(p_limit integer default 20, p_offset integer default 0) returns jsonb
language sql stable security definer set search_path = finance, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', x.id, 'status', x.status, 'intent', x.intent, 'amount', x.amount, 'charge_total', coalesce(x.charge_total, x.amount),
    'installments', x.installment_count, 'card_last4', x.card_last4, 'card_brand', x.card_brand,
    'created_at', x.created_at, 'completed_at', x.completed_at, 'error_message', x.error_message) order by x.created_at desc), '[]'::jsonb)
    from (select * from finance.payments where user_id = auth.uid() and auth.uid() is not null
           order by created_at desc limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x
$$;

-- Güvence ödemesi (araç sahibi üye değil; bağlantıdaki gizli anahtar ile)
create or replace function api.start_guarantee_payment(
  p_token text, p_installments integer default 1, p_bank text default null, p_key text default null
) returns jsonb
language plpgsql security definer set search_path = finance, expertise, core, pg_temp as $$
declare g expertise.guarantees; r expertise.requests; q jsonb; v_id uuid; v_prov text; v_ex finance.payments;
        v_exp timestamptz; v_n integer := coalesce(p_installments, 1);
begin
  select * into g from expertise.guarantees where token = p_token for update;
  if not found then raise exception 'Bağlantı geçersiz' using errcode = 'no_data_found'; end if;
  select * into r from expertise.requests where id = g.request_id;
  if g.status <> 'awaiting' then
    raise exception 'Bu güvence için ödeme alınamaz (zaten alınmış ya da kapanmış)' using errcode = 'invalid_parameter_value';
  end if;
  if r.status::text = 'cancelled' then raise exception 'Talep iptal edilmiş' using errcode = 'invalid_parameter_value'; end if;
  if not (expertise._setting_bool('expertise.guarantee_card_enabled')
          and coalesce((core.get_setting('payment.card_enabled') #>> '{}')::boolean, true)) then
    raise exception 'Kartla ödeme şu an kapalı. Havale ile ödeyebilirsiniz' using errcode = 'insufficient_privilege';
  end if;
  select * into v_ex from finance.payments
   where purpose = 'guarantee' and ref_id = g.id::text and status = 'pending' and (expires_at is null or expires_at > now())
     and installment_count = v_n and bank is not distinct from nullif(trim(p_bank), '')
   order by created_at desc limit 1;
  if found then
    return jsonb_build_object('id', v_ex.id, 'provider', v_ex.provider, 'test_mode', v_ex.provider = 'test', 'amount', v_ex.amount,
      'charge_total', coalesce(v_ex.charge_total, v_ex.amount), 'customer_fee', v_ex.customer_fee, 'installments', v_ex.installment_count,
      'status', 'pending', 'expires_at', v_ex.expires_at);
  end if;
  if (select count(*) from finance.payments where purpose = 'guarantee' and ref_id = g.id::text and created_at > now() - interval '1 hour') >= 8 then
    raise exception 'Çok fazla deneme yapıldı. Biraz bekleyip tekrar deneyin' using errcode = 'insufficient_privilege';
  end if;
  q := finance._quote('guarantee', g.amount, v_n, nullif(trim(p_bank), ''));
  v_prov := coalesce(core.get_setting('payment.provider') #>> '{}', 'test');
  v_exp := now() + make_interval(mins => coalesce((core.get_setting('payment.pending_minutes') #>> '{}')::int, 30));
  insert into finance.payments (user_id, provider, amount, purpose, ref_kind, ref_id, installment_count, bank,
                                commission_payer, commission_amount, installment_fee, customer_fee, company_fee, charge_total, expires_at)
  values (null, v_prov, g.amount, 'guarantee', 'guarantee', g.id::text, v_n, nullif(trim(p_bank), ''),
          q ->> 'commission_payer', (q ->> 'commission_amount')::numeric, (q ->> 'installment_fee')::numeric,
          (q ->> 'customer_fee')::numeric, (q ->> 'company_fee')::numeric, (q ->> 'charge_total')::numeric, v_exp)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'provider', v_prov, 'test_mode', v_prov = 'test', 'amount', g.amount,
    'charge_total', (q ->> 'charge_total')::numeric, 'customer_fee', (q ->> 'customer_fee')::numeric,
    'installments', v_n, 'status', 'pending', 'expires_at', v_exp);
end $$;

-- Güvence sayfasının ödeme sonucu sorgusu (token gizli anahtardır)
create or replace function api.get_guarantee_payment(p_token text) returns jsonb
language plpgsql stable security definer set search_path = finance, expertise, core, pg_temp as $$
declare g expertise.guarantees; p finance.payments;
begin
  select * into g from expertise.guarantees where token = p_token;
  if not found then raise exception 'Bağlantı geçersiz' using errcode = 'no_data_found'; end if;
  select * into p from finance.payments where purpose = 'guarantee' and ref_id = g.id::text order by created_at desc limit 1;
  return jsonb_build_object('guarantee_status', g.status,
    'payment', case when p.id is null then null else jsonb_build_object(
      'id', p.id, 'status', p.status, 'provider', p.provider, 'test_mode', p.provider = 'test', 'amount', p.amount,
      'charge_total', coalesce(p.charge_total, p.amount), 'installments', p.installment_count,
      'redirect_url', case when p.status = 'pending' then p.redirect_url end,
      'error_message', p.error_message, 'completed_at', p.completed_at) end);
end $$;

-- Test sağlayıcısı: sahte 3D doğrulama (yalnızca mod test ve sağlayıcı test iken)
create or replace function api.test_complete_guarantee_payment(p_payment uuid, p_code text) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_p finance.payments;
begin
  if (core.get_setting('payment.mode') #>> '{}') <> 'test' then
    raise exception 'Test ödemesi kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into v_p from finance.payments where id = p_payment;
  if not found or v_p.purpose <> 'guarantee' or v_p.provider <> 'test' or v_p.status <> 'pending' then
    raise exception 'Ödeme bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_code is distinct from '123456' then
    raise exception 'Doğrulama kodu hatalı' using errcode = 'invalid_parameter_value';
  end if;
  perform finance.complete_payment(p_payment, 'test-' || p_payment::text);
end $$;

-- ============================================================ 7) Sunucu (service_role) işlevleri
-- Ödeme sağlayıcısına istek atan sunucu kodu için. Tarayıcıya hiç gitmez.
create or replace function api.payment_config() returns jsonb
language plpgsql stable security definer set search_path = core, finance, extensions, pg_temp as $$
declare v_prov text := coalesce(core.get_setting('payment.provider') #>> '{}', 'test'); v_sec jsonb := '{}'::jsonb; d record; v text;
begin
  if v_prov <> 'test' then
    for d in select key from finance._payment_key_defs() where provider = v_prov loop
      select pgp_sym_decrypt(value_enc, core._pii_key()) into v from core.provider_secrets where key = d.key;
      if v is not null then v_sec := v_sec || jsonb_build_object(d.key, v); end if;
    end loop;
  end if;
  return jsonb_build_object('provider', v_prov, 'mode', core.get_setting('payment.mode') #>> '{}',
    'card_enabled', coalesce((core.get_setting('payment.card_enabled') #>> '{}')::boolean, true),
    'ready', finance._provider_ready(v_prov), 'secrets', v_sec,
    'site_url', coalesce(nullif(core.get_setting('outbox.site_url') #>> '{}', ''), nullif(core.get_setting('seo.site_url') #>> '{}', '')));
end $$;

-- Ödeme + alıcı bilgisi (sağlayıcı ödeme oturumu açarken ister)
create or replace function api.payment_get(p_payment uuid) returns jsonb
language plpgsql stable security definer set search_path = finance, core, expertise, auth, pg_temp as $$
declare p finance.payments; pr core.profiles; v_email text; v_code text;
begin
  select * into p from finance.payments where id = p_payment;
  if not found then return null; end if;
  if p.user_id is not null then
    select * into pr from core.profiles where id = p.user_id;
    select email into v_email from auth.users where id = p.user_id;
  else
    select r.code into v_code from expertise.guarantees g join expertise.requests r on r.id = g.request_id where g.id = p.ref_id::uuid;
  end if;
  return jsonb_build_object(
    'payment', jsonb_build_object('id', p.id, 'status', p.status, 'purpose', p.purpose, 'intent', p.intent, 'provider', p.provider,
      'amount', p.amount, 'charge_total', coalesce(p.charge_total, p.amount), 'installments', p.installment_count, 'bank', p.bank,
      'provider_ref', p.provider_ref, 'expires_at', p.expires_at, 'created_at', p.created_at, 'request_code', v_code),
    'buyer', case when p.user_id is null then null else jsonb_build_object(
      'id', pr.id, 'name', pr.full_name, 'email', v_email, 'phone', pr.phone) end);
end $$;

-- Sağlayıcı ödeme oturumu açıldı: yönlendirme adresi ve sağlayıcı işlem bilgisi kaydedilir
create or replace function api.payment_mark_started(
  p_payment uuid, p_provider_ref text, p_token text, p_redirect_url text, p_expires_at timestamptz default null
) returns void
language plpgsql security definer set search_path = finance, pg_temp as $$
begin
  update finance.payments
     set provider_ref = coalesce(nullif(p_provider_ref, ''), provider_ref), provider_token = coalesce(nullif(p_token, ''), provider_token),
         redirect_url = coalesce(nullif(p_redirect_url, ''), redirect_url), expires_at = coalesce(p_expires_at, expires_at)
   where id = p_payment and status = 'pending';
  if not found then raise exception 'Bekleyen ödeme bulunamadı' using errcode = 'no_data_found'; end if;
end $$;

-- Sağlayıcıdan gelen bildirimi kaydeder (aynı bildirim ikinci kez gelirse yeni kayıt açılmaz)
create or replace function api.payment_record_event(
  p_provider text, p_event_key text, p_event_type text, p_signature_ok boolean, p_payload jsonb, p_payment uuid default null
) returns jsonb
language plpgsql security definer set search_path = finance, pg_temp as $$
declare v_id bigint; e finance.payment_events;
begin
  insert into finance.payment_events (provider, event_key, event_type, payment_id, signature_ok, payload)
  values (p_provider, p_event_key, coalesce(p_event_type, 'unknown'),
          (select id from finance.payments where id = p_payment), coalesce(p_signature_ok, false),
          case when length(coalesce(p_payload, '{}'::jsonb)::text) > 20000 then jsonb_build_object('truncated', true) else coalesce(p_payload, '{}'::jsonb) end)
  on conflict (provider, event_key) do nothing returning id into v_id;
  if v_id is not null then return jsonb_build_object('id', v_id, 'is_new', true, 'processed', false); end if;
  select * into e from finance.payment_events where provider = p_provider and event_key = p_event_key;
  return jsonb_build_object('id', e.id, 'is_new', false, 'processed', e.processed_at is not null);
end $$;

-- Ödemeyi sonuçlandırır. Başarı yalnızca imzası doğrulanmış bildirimle ve tutar uyuşuyorsa işlenir.
-- p_paid: sağlayıcının bildirdiği çekilen tutar (kart toplamı). Uyuşmazsa ödeme beklemede kalır ve inceleme uyarısı düşer.
create or replace function api.payment_settle(
  p_payment uuid, p_ok boolean, p_event bigint default null, p_provider_ref text default null, p_paid numeric default null,
  p_card jsonb default null, p_error_code text default null, p_error_message text default null
) returns jsonb
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare p finance.payments; e finance.payment_events; v_res text; v_was text;
begin
  if p_event is not null then
    select * into e from finance.payment_events where id = p_event;
    if not found then raise exception 'Bildirim kaydı bulunamadı' using errcode = 'no_data_found'; end if;
    if not e.signature_ok then
      update finance.payment_events set processed_at = now(), result = 'bad_signature', error = 'İmza doğrulanamadı' where id = p_event;
      return jsonb_build_object('result', 'bad_signature');
    end if;
  end if;
  select * into p from finance.payments where id = p_payment for update;
  if not found then
    if p_event is not null then update finance.payment_events set processed_at = now(), result = 'not_found' where id = p_event; end if;
    return jsonb_build_object('result', 'not_found');
  end if;
  v_was := p.status::text;
  if p_ok then
    if p_paid is not null and abs(p_paid - coalesce(p.charge_total, p.amount)) > 0.009 then
      if p_event is not null then
        update finance.payment_events set processed_at = now(), result = 'amount_mismatch',
               error = left('Beklenen ' || coalesce(p.charge_total, p.amount)::text || ', gelen ' || p_paid::text, 300) where id = p_event;
      end if;
      insert into core.job_log (job, ok, detail) values ('payment_review', false,
        jsonb_build_object('error', 'Ödeme tutarı uyuşmuyor, inceleme gerekli', 'payment', p.id, 'expected', coalesce(p.charge_total, p.amount), 'paid', p_paid));
      perform core.notify_admins('admin_alert', 'Ödeme tutarı uyuşmuyor', 'Sağlayıcının bildirdiği tutar beklenenle aynı değil. Finans > Ödemeler > Bildirimler ekranına bak.',
        '/odeme-ayarlari', 'paymm:' || p.id::text);
      return jsonb_build_object('result', 'amount_mismatch');
    end if;
    if p.status = 'succeeded' then
      if p_event is not null then update finance.payment_events set processed_at = now(), result = 'duplicate' where id = p_event; end if;
      return jsonb_build_object('result', 'already_succeeded');
    end if;
    if p.status = 'failed' and coalesce(p.error_code, '') <> 'expired' then
      if p_event is not null then
        update finance.payment_events set processed_at = now(), result = 'needs_review',
               error = 'Başarısız ödeme için başarı bildirimi geldi' where id = p_event;
      end if;
      insert into core.job_log (job, ok, detail) values ('payment_review', false,
        jsonb_build_object('error', 'Başarısız ödeme için başarı bildirimi geldi, inceleme gerekli', 'payment', p.id));
      return jsonb_build_object('result', 'needs_review');
    end if;
    update finance.payments set card_last4 = coalesce(nullif(p_card ->> 'last4', ''), card_last4),
           card_brand = coalesce(left(nullif(p_card ->> 'brand', ''), 30), card_brand),
           card_bank = coalesce(left(nullif(p_card ->> 'bank', ''), 60), card_bank)
     where id = p.id and status in ('pending', 'failed');
    perform finance.complete_payment(p.id, p_provider_ref);
    v_res := case when v_was = 'failed' then 'late_success' else 'succeeded' end;
  else
    if p.status = 'pending' then
      update finance.payments set status = 'failed', completed_at = now(), error_code = left(coalesce(nullif(p_error_code, ''), 'declined'), 60),
             error_message = left(nullif(p_error_message, ''), 300),
             card_last4 = coalesce(nullif(p_card ->> 'last4', ''), card_last4), card_brand = coalesce(left(nullif(p_card ->> 'brand', ''), 30), card_brand),
             card_bank = coalesce(left(nullif(p_card ->> 'bank', ''), 60), card_bank)
       where id = p.id;
      v_res := 'failed';
    else
      v_res := 'ignored';
    end if;
  end if;
  if p_event is not null then
    update finance.payment_events set processed_at = now(), result = v_res, payment_id = coalesce(payment_id, p.id) where id = p_event;
  end if;
  return jsonb_build_object('result', v_res);
end $$;

-- Yarım kalan ödemeleri "süresi doldu" yapar (zamanlanmış iş çağırır)
create or replace function finance.expire_stale_payments() returns integer
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare n integer;
begin
  update finance.payments set status = 'failed', completed_at = now(), error_code = 'expired', error_message = 'Ödeme süresi doldu'
   where status = 'pending' and coalesce(expires_at, created_at + make_interval(mins => coalesce((core.get_setting('payment.pending_minutes') #>> '{}')::int, 30))) < now();
  get diagnostics n = row_count;
  return n;
end $$;

-- ============================================================ 8) Yönetici işlevleri ve yetki eylemleri
-- Düğme düğme yetki (alan finance, il bazlı değil; kimseye otomatik verilmez, rolde kutucukla verilir)
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.payment.list',     'finance', 'Ödeme sağlayıcı', 'Ödemeleri, sağlayıcı bildirimlerini ve ödeme ayarlarını görür',            'view',    false, 10),
  ('finance.payment.settings', 'finance', 'Ödeme sağlayıcı', 'Sağlayıcı seçimi, komisyon, taksit ve kart ödemesi ayarlarını değiştirir', 'edit',    false, 20),
  ('finance.payment.secret',   'finance', 'Ödeme sağlayıcı', 'Sağlayıcı anahtarlarını girer ve siler',                                   'edit',    false, 30),
  ('finance.payment.go_live',  'finance', 'Ödeme sağlayıcı', 'Ödemeyi CANLI moda geçirir (gerçek para)',                                 'approve', false, 40),
  ('finance.payment.review',   'finance', 'Ödeme sağlayıcı', 'Sorunlu sağlayıcı bildirimlerini "incelendi" yapar',                       'edit',    false, 50)
on conflict (key) do nothing;

create or replace function finance._need_pay(p_action text) returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_action_any(p_action) then
    raise exception 'Bu işlem için yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;
revoke all on function finance._need_pay(text) from public, anon, authenticated;

-- Ekranın tek çağrısı: ayarlar, sağlayıcılar ve anahtar durumu, kurallar, canlıya geçiş kontrol listesi, sayaçlar
create or replace function api.admin_payment_overview() returns jsonb
language plpgsql stable security definer set search_path = finance, core, legal, pg_temp as $$
declare v_prov text; v_mode text; v_ready boolean; v_site text; v_terms boolean; v_gcard boolean;
begin
  if not (core.has_action_any('finance.payment.list') or core.has_action_any('finance.payment.settings')) then
    raise exception 'Ödeme ekranını görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  v_prov := coalesce(core.get_setting('payment.provider') #>> '{}', 'test');
  v_mode := coalesce(core.get_setting('payment.mode') #>> '{}', 'test');
  v_ready := finance._provider_ready(v_prov);
  v_site := coalesce(nullif(core.get_setting('outbox.site_url') #>> '{}', ''), nullif(core.get_setting('seo.site_url') #>> '{}', ''));
  v_terms := exists (select 1 from legal.document_versions where doc_code = 'topup_terms');
  v_gcard := coalesce((core.get_setting('expertise.guarantee_card_enabled') #>> '{}')::boolean, false);
  return jsonb_build_object(
    'can_edit', core.has_action_any('finance.payment.settings'),
    'can_secret', core.has_action_any('finance.payment.secret'),
    'can_go_live', core.has_action_any('finance.payment.go_live'),
    'can_review', core.has_action_any('finance.payment.review'),
    'settings', jsonb_build_object(
      'provider', v_prov, 'mode', v_mode,
      'card_enabled', coalesce((core.get_setting('payment.card_enabled') #>> '{}')::boolean, true),
      'installments_enabled', coalesce((core.get_setting('payment.installments_enabled') #>> '{}')::boolean, false),
      'min_card_amount', coalesce((core.get_setting('payment.min_card_amount') #>> '{}')::numeric, 1),
      'pending_minutes', coalesce((core.get_setting('payment.pending_minutes') #>> '{}')::int, 30),
      'wallet_min_topup', coalesce((core.get_setting('wallet.min_topup') #>> '{}')::numeric, 100),
      'wallet_max_topup', coalesce((core.get_setting('wallet.max_topup') #>> '{}')::numeric, 100000),
      'guarantee_card_enabled', v_gcard),
    'providers', (select jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label, 'ready', finance._provider_ready(c.code),
        'keys', coalesce((select jsonb_agg(jsonb_build_object('key', d.key, 'label', d.label, 'required', d.required,
                  'defined', s.key is not null, 'updated_at', s.updated_at) order by d.ord)
                from finance._payment_key_defs() d left join core.provider_secrets s on s.key = d.key
               where d.provider = c.code), '[]'::jsonb)) order by c.ord)
      from (values ('test', 'Test (sahte ödeme, gerçek para yok)', 1), ('iyzico', 'iyzico', 2), ('paytr', 'PayTR', 3),
                   ('sanal_pos', 'Banka sanal pos', 4)) c (code, label, ord)),
    'fee_rules', coalesce((select jsonb_agg(to_jsonb(f) order by f.kind) from finance.fee_rules f), '[]'::jsonb),
    'checks', jsonb_build_array(
      jsonb_build_object('key', 'provider', 'label', 'Gerçek bir sağlayıcı seçili', 'ok', v_prov <> 'test'),
      jsonb_build_object('key', 'keys', 'label', 'Seçili sağlayıcının zorunlu anahtarları girilmiş', 'ok', v_ready),
      jsonb_build_object('key', 'site_url', 'label', 'Site adresi tanımlı (Bildirim kuyruğu ya da SEO ayarında)', 'ok', v_site is not null),
      jsonb_build_object('key', 'terms', 'label', 'Para yükleme koşulları sözleşmesi yayınlanmış', 'ok', v_terms),
      jsonb_build_object('key', 'live', 'label', 'Mod canlı', 'ok', v_mode = 'live')),
    'counts', jsonb_build_object(
      'pending', (select count(*) from finance.payments where status = 'pending'),
      'succeeded_24h', (select count(*) from finance.payments where status = 'succeeded' and completed_at > now() - interval '1 day'),
      'failed_24h', (select count(*) from finance.payments where status = 'failed' and completed_at > now() - interval '1 day'),
      'problem_events', (select count(*) from finance.payment_events where result in ('amount_mismatch', 'needs_review', 'not_found'))),
    'installment_rule_count', (select count(*) from finance.installment_rules));
end $$;

-- Ayarlar: yalnızca verilen anahtarlar değişir. Canlı moda geçiş ayrı yetki ister; sunucu kuralları (anahtarlar tam mı vb.) tetikleyicide.
create or replace function api.admin_set_payment_settings(p jsonb) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare k text; v_cur text;
begin
  perform finance._need_pay('finance.payment.settings');
  if jsonb_typeof(p) <> 'object' then raise exception 'Ayarlar geçersiz' using errcode = 'invalid_parameter_value'; end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('provider', 'mode', 'card_enabled', 'installments_enabled', 'min_card_amount', 'pending_minutes') then
      raise exception 'Bilinmeyen ayar: %', k using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if p ? 'mode' and p ->> 'mode' = 'live' then
    select value #>> '{}' into v_cur from core.settings where key = 'payment.mode';
    if v_cur is distinct from 'live' then perform finance._need_pay('finance.payment.go_live'); end if;
  end if;
  -- Sıra: teste dönüşte önce mod, canlıya geçişte önce sağlayıcı (canlı kontrolü yeni sağlayıcıya göre yapılır)
  if p ? 'mode' and p ->> 'mode' <> 'live' then perform finance._set_payment_setting('payment.mode', p -> 'mode'); end if;
  if p ? 'provider' then perform finance._set_payment_setting('payment.provider', p -> 'provider'); end if;
  if p ? 'mode' and p ->> 'mode' = 'live' then perform finance._set_payment_setting('payment.mode', p -> 'mode'); end if;
  if p ? 'card_enabled' then perform finance._set_payment_setting('payment.card_enabled', p -> 'card_enabled'); end if;
  if p ? 'installments_enabled' then perform finance._set_payment_setting('payment.installments_enabled', p -> 'installments_enabled'); end if;
  if p ? 'min_card_amount' then perform finance._set_payment_setting('payment.min_card_amount', p -> 'min_card_amount'); end if;
  if p ? 'pending_minutes' then perform finance._set_payment_setting('payment.pending_minutes', p -> 'pending_minutes'); end if;
end $$;

create or replace function api.admin_save_fee_rule(p_kind text, p_payer text, p_rate_pct numeric, p_fixed_fee numeric) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_old finance.fee_rules;
begin
  perform finance._need_pay('finance.payment.settings');
  select * into v_old from finance.fee_rules where kind = p_kind for update;
  if not found then raise exception 'Ücret türü geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_payer not in ('customer', 'company') then raise exception 'Komisyonu kimin üstleneceği geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_rate_pct is null or p_rate_pct < 0 or p_rate_pct > 20 then raise exception 'Komisyon oranı 0 ile 20 arasında olmalı' using errcode = 'invalid_parameter_value'; end if;
  if p_fixed_fee is null or p_fixed_fee < 0 or p_fixed_fee > 100 then raise exception 'Sabit ücret 0 ile 100 TL arasında olmalı' using errcode = 'invalid_parameter_value'; end if;
  update finance.fee_rules set payer = p_payer, rate_pct = round(p_rate_pct, 2), fixed_fee = round(p_fixed_fee, 2),
         updated_at = now(), updated_by = auth.uid() where kind = p_kind;
  perform core.write_audit('payment.fee_rule', 'fee_rules', p_kind, to_jsonb(v_old),
    jsonb_build_object('payer', p_payer, 'rate_pct', p_rate_pct, 'fixed_fee', p_fixed_fee));
end $$;

create or replace function api.admin_installment_rules() returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
begin
  if not (core.has_action_any('finance.payment.list') or core.has_action_any('finance.payment.settings')) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.is_active desc, x.bank nulls first, x.installments, x.id)
                     from finance.installment_rules x), '[]'::jsonb);
end $$;

create or replace function api.admin_save_installment_rule(
  p_id bigint, p_label text, p_bank text, p_installments integer, p_extra_pct numeric, p_payer text,
  p_min_amount numeric, p_starts_on date, p_ends_on date, p_kinds text[], p_active boolean
) returns bigint
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_id bigint := p_id; v_old jsonb;
begin
  perform finance._need_pay('finance.payment.settings');
  if p_payer not in ('customer', 'company') then raise exception 'Vade farkını kimin üstleneceği geçersiz' using errcode = 'invalid_parameter_value'; end if;
  if p_kinds is not null and exists (select 1 from unnest(p_kinds) k where k not in ('topup', 'listing_fee', 'expertise_fee', 'package_fee', 'premium_fee', 'guarantee')) then
    raise exception 'Ücret türü geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_kinds is not null and cardinality(p_kinds) = 0 then p_kinds := null; end if;
  if v_id is null then
    insert into finance.installment_rules (label, bank, installments, extra_pct, payer, min_amount, starts_on, ends_on, kinds, is_active, updated_by)
    values (trim(p_label), nullif(trim(p_bank), ''), p_installments, coalesce(p_extra_pct, 0), p_payer, coalesce(p_min_amount, 0),
            p_starts_on, p_ends_on, p_kinds, coalesce(p_active, true), auth.uid())
    returning id into v_id;
    perform core.write_audit('payment.installment_add', 'installment_rules', v_id::text, null, (select to_jsonb(x) from finance.installment_rules x where id = v_id));
  else
    select to_jsonb(x) into v_old from finance.installment_rules x where id = v_id for update;
    if v_old is null then raise exception 'Kural bulunamadı' using errcode = 'no_data_found'; end if;
    update finance.installment_rules set label = trim(p_label), bank = nullif(trim(p_bank), ''), installments = p_installments,
           extra_pct = coalesce(p_extra_pct, 0), payer = p_payer, min_amount = coalesce(p_min_amount, 0), starts_on = p_starts_on,
           ends_on = p_ends_on, kinds = p_kinds, is_active = coalesce(p_active, true), updated_by = auth.uid() where id = v_id;
    perform core.write_audit('payment.installment_edit', 'installment_rules', v_id::text, v_old, (select to_jsonb(x) from finance.installment_rules x where id = v_id));
  end if;
  return v_id;
end $$;

create or replace function api.admin_delete_installment_rule(p_id bigint) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_old jsonb;
begin
  perform finance._need_pay('finance.payment.settings');
  select to_jsonb(x) into v_old from finance.installment_rules x where id = p_id;
  if v_old is null then raise exception 'Kural bulunamadı' using errcode = 'no_data_found'; end if;
  delete from finance.installment_rules where id = p_id;
  perform core.write_audit('payment.installment_delete', 'installment_rules', p_id::text, v_old, null);
end $$;

-- Sağlayıcı anahtarları (şifreli saklanır; değer bir daha gösterilmez ve kayda yazılmaz)
create or replace function api.admin_set_payment_secret(p_key text, p_value text) returns void
language plpgsql security definer set search_path = finance, core, extensions, pg_temp as $$
begin
  perform finance._need_pay('finance.payment.secret');
  if not exists (select 1 from finance._payment_key_defs() where key = p_key)
     or coalesce(length(trim(p_value)), 0) < 4 or length(trim(p_value)) > 400 or p_value ~ '[\r\n]' then
    raise exception 'Anahtar adı ya da değer geçersiz (en az 4 karakter, tek satır)' using errcode = 'invalid_parameter_value';
  end if;
  insert into core.provider_secrets (key, value_enc, updated_by)
  values (p_key, pgp_sym_encrypt(trim(p_value), core._pii_key()), auth.uid())
  on conflict (key) do update set value_enc = excluded.value_enc, updated_at = now(), updated_by = auth.uid();
  perform core.write_audit('payment.secret_set', 'provider_secrets', p_key);
end $$;

create or replace function api.admin_clear_payment_secret(p_key text) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_prov text := coalesce(core.get_setting('payment.provider') #>> '{}', 'test');
begin
  perform finance._need_pay('finance.payment.secret');
  if not exists (select 1 from finance._payment_key_defs() where key = p_key) then
    raise exception 'Anahtar adı geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if (core.get_setting('payment.mode') #>> '{}') = 'live'
     and exists (select 1 from finance._payment_key_defs() where key = p_key and provider = v_prov and required) then
    raise exception 'Canlı moddayken aktif sağlayıcının zorunlu anahtarı silinemez. Önce modu test yap' using errcode = 'invalid_parameter_value';
  end if;
  delete from core.provider_secrets where key = p_key;
  perform core.write_audit('payment.secret_clear', 'provider_secrets', p_key);
end $$;

-- Ödeme listesi
create or replace function api.admin_payments(
  p_status text default null, p_purpose text default null, p_search text default null,
  p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
) returns jsonb
language plpgsql stable security definer set search_path = finance, expertise, core, auth, pg_temp as $$
declare v_rows jsonb; v_total bigint; v_counts jsonb; v_s text := lower(nullif(trim(p_search), ''));
        v_t0 timestamptz := p_from::timestamp at time zone 'Europe/Istanbul';
        v_t1 timestamptz := (p_to + 1)::timestamp at time zone 'Europe/Istanbul';
begin
  perform finance._need_pay('finance.payment.list');
  with base as (
    select p.*, pr.full_name, u.email, r.code as request_code
      from finance.payments p
      left join core.profiles pr on pr.id = p.user_id
      left join auth.users u on u.id = p.user_id
      left join expertise.guarantees g on p.purpose = 'guarantee' and g.id::text = p.ref_id
      left join expertise.requests r on r.id = g.request_id
     where (p_status is null or p.status::text = p_status)
       and (p_purpose is null or p.purpose = p_purpose)
       and (p_from is null or p.created_at >= v_t0) and (p_to is null or p.created_at < v_t1)
       and (v_s is null or position(v_s in lower(coalesce(pr.full_name, ''))) > 0 or position(v_s in lower(coalesce(u.email, ''))) > 0
            or position(v_s in lower(coalesce(p.provider_ref, ''))) > 0 or position(v_s in lower(coalesce(r.code, ''))) > 0
            or p.id::text like v_s || '%'))
  select (select count(*) from base),
         coalesce((select jsonb_agg(jsonb_build_object(
           'id', b.id, 'created_at', b.created_at, 'completed_at', b.completed_at, 'purpose', b.purpose, 'intent', b.intent,
           'provider', b.provider, 'status', b.status, 'amount', b.amount, 'charge_total', coalesce(b.charge_total, b.amount),
           'customer_fee', b.customer_fee, 'company_fee', b.company_fee, 'commission_amount', b.commission_amount,
           'commission_payer', b.commission_payer, 'installments', b.installment_count, 'bank', b.bank,
           'card_last4', b.card_last4, 'card_brand', b.card_brand, 'card_bank', b.card_bank,
           'error_code', b.error_code, 'error_message', b.error_message, 'provider_ref', b.provider_ref,
           'user_id', b.user_id, 'user_name', b.full_name, 'user_email', b.email, 'request_code', b.request_code)
           order by b.created_at desc)
           from (select * from base order by created_at desc
                  limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) b), '[]'::jsonb)
    into v_total, v_rows;
  select jsonb_build_object('all', count(*), 'pending', count(*) filter (where status = 'pending'),
                            'succeeded', count(*) filter (where status = 'succeeded'), 'failed', count(*) filter (where status = 'failed'))
    into v_counts from finance.payments;
  return jsonb_build_object('total', v_total, 'counts', v_counts, 'rows', v_rows);
end $$;

-- Sağlayıcı bildirimleri
create or replace function api.admin_payment_events(p_only_problems boolean default false, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_rows jsonb; v_total bigint;
begin
  perform finance._need_pay('finance.payment.list');
  select count(*) into v_total from finance.payment_events e
   where not p_only_problems or e.result in ('amount_mismatch', 'needs_review', 'not_found', 'bad_signature') or not e.signature_ok;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'provider', x.provider, 'event_key', x.event_key, 'event_type', x.event_type,
           'payment_id', x.payment_id, 'signature_ok', x.signature_ok, 'received_at', x.received_at, 'processed_at', x.processed_at,
           'result', x.result, 'error', x.error) order by x.id desc), '[]'::jsonb)
    into v_rows
    from (select * from finance.payment_events e
           where not p_only_problems or e.result in ('amount_mismatch', 'needs_review', 'not_found', 'bad_signature') or not e.signature_ok
           order by e.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end $$;

-- Sorunlu bildirimi incelendi işaretler; açık sorun kalmadıysa panel uyarısı kapanır
create or replace function api.admin_payment_resolve_event(p_id bigint, p_note text default null) returns void
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare e finance.payment_events;
begin
  perform finance._need_pay('finance.payment.review');
  select * into e from finance.payment_events where id = p_id for update;
  if not found then raise exception 'Bildirim bulunamadı' using errcode = 'no_data_found'; end if;
  if coalesce(e.result, '') not in ('amount_mismatch', 'needs_review', 'not_found', 'bad_signature') then
    raise exception 'Bu bildirim inceleme gerektirmiyor' using errcode = 'invalid_parameter_value';
  end if;
  update finance.payment_events set result = 'reviewed', error = left(coalesce(nullif(trim(p_note), ''), 'İncelendi') || ' (önceki sonuç: ' || e.result || ')', 300) where id = p_id;
  perform core.write_audit('payment.event_reviewed', 'payment_events', p_id::text, jsonb_build_object('result', e.result), jsonb_build_object('note', p_note));
  if not exists (select 1 from finance.payment_events where result in ('amount_mismatch', 'needs_review', 'not_found'))
     and (select ok from core.job_log where job = 'payment_review' order by id desc limit 1) is false then
    insert into core.job_log (job, ok, detail) values ('payment_review', true, jsonb_build_object('recovered', true));
  end if;
end $$;

-- ============================================================ 9) Zamanlanmış iş: yarım kalan ödemeler
create or replace function core.cron_payment_expire() returns void
language plpgsql security definer set search_path = core, finance, pg_temp as $$
begin
  perform finance.expire_stale_payments();
exception when others then
  insert into core.job_log (job, ok, detail) values ('payment_expire', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;
revoke all on function core.cron_payment_expire(), finance.expire_stale_payments() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.unschedule(jobid) from cron.job where jobname = 'ab_payment_expire';
    perform cron.schedule('ab_payment_expire', '*/10 * * * *', 'select core.cron_payment_expire()');
  end if;
end $$;

-- ============================================================ 10) Tutarlılık kontrolü ve günlük rapor
-- Tutarlılık: yalnızca cüzdan yüklemelerinin defter kaydı aranır (güvence ödemesi defterde değildir); güvence ödemesi bağlantısı denetlenir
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
           || ' / ' || coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)::text
     where coalesce((select sum(p.amount) from finance.postings p where p.account_id = finance.system_account('payout_pending')), 0)
        <> coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0)
    union all
    select 'guvence_odemesi_eksik', g.id::text from expertise.guarantees g
     where g.payment_id is not null and not exists (select 1 from finance.payments p where p.id = g.payment_id and p.status = 'succeeded')
  ) r;
  if jsonb_array_length(v) > 0 then
    insert into core.audit_log (actor_id, action, entity, entity_id, new_value)
    values (null, 'finance.reconcile_failed', 'finance', null, v);
  end if;
  return query select x ->> 'problem', x ->> 'detail' from jsonb_array_elements(v) x;
end $$;

-- Günlük gelir raporu: sağlayıcı komisyonu (şirketin üstlendiği) ayrı sütun; TOPLAM NET'e zaten dahildir (defter gideri)
-- (0055 ile aynı işlev, yeni alan: provider_fee)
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
           coalesce(sum(amount) filter (where type = 'withdraw_paid'), 0) as withdraw_fee,
           coalesce(sum(amount) filter (where type = 'provider_fee'), 0) as provider_fee,
           coalesce(sum(amount), 0) as ledger_net
      from led group by day),
  tu as (
    select (j.created_at at time zone 'Europe/Istanbul')::date as day, sum(p.amount) as amt, count(distinct j.id) as n
      from finance.journals j join finance.postings p on p.journal_id = j.id
      join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
     where j.type = 'topup' and j.created_at >= v_t0 and j.created_at < v_t1 group by 1),
  wd as (
    select (j.created_at at time zone 'Europe/Istanbul')::date as day, sum(p.amount) as amt, count(distinct j.id) as n
      from finance.journals j join finance.postings p on p.journal_id = j.id and p.account_id = v_clr
     where j.type = 'withdraw_paid' and j.created_at >= v_t0 and j.created_at < v_t1 group by 1),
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
           coalesce(piv.withdraw_fee, 0) as withdraw_fee, coalesce(piv.provider_fee, 0) as provider_fee, coalesce(wd.amt, 0) as withdraw_paid, coalesce(wd.n, 0) as withdraw_paid_n,
           coalesce(tu.amt, 0) as topup_amount, coalesce(tu.n, 0) as topup_count,
           coalesce(gr.amt, 0) as g_received, coalesce(gr.n, 0) as g_received_n,
           coalesce(gf.amt, 0) as g_refunded, coalesce(gf.n, 0) as g_refunded_n,
           coalesce(gt.amt, 0) as g_retained, coalesce(gt.n, 0) as g_retained_n,
           coalesce(piv.ledger_net, 0) + coalesce(gt.amt, 0) as total_net
      from d left join piv on piv.day = d.day left join tu on tu.day = d.day left join wd on wd.day = d.day
      left join gr on gr.day = d.day left join gf on gf.day = d.day left join gt on gt.day = d.day)
  select (select jsonb_agg(to_jsonb(x) order by x.day desc) from rows x),
         (select jsonb_build_object(
            'listing_fee', sum(listing_fee), 'premium_fee', sum(premium_fee), 'package_fee', sum(package_fee),
            'expertise_fee', sum(expertise_fee), 'module_fee', sum(module_fee), 'refunds', sum(refunds), 'adjustments', sum(adjustments), 'withdraw_fee', sum(withdraw_fee), 'provider_fee', sum(provider_fee), 'withdraw_paid', sum(withdraw_paid), 'withdraw_paid_n', sum(withdraw_paid_n),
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
    'withdraw_pending', coalesce((select sum(amount) from finance.withdrawals where status = 'requested'), 0),
    'withdraw_pending_n', (select count(*) from finance.withdrawals where status = 'requested'),
    'reconcile_problems', (select count(*) from finance.reconcile()));

  perform core.write_audit('finance.report.view', 'finance', null, null, jsonb_build_object('from', p_from, 'to', p_to));
  return jsonb_build_object('from', p_from, 'to', p_to, 'days', coalesce(v_days, '[]'::jsonb), 'totals', v_totals,
                            'balances', v_bal, 'by_city', v_city);
end $$;

revoke all on function api.finance_daily_report(date, date) from public, anon;
grant execute on function api.finance_daily_report(date, date) to authenticated;

-- ============================================================ 11) Yetkiler
revoke all on function finance._set_payment_setting(text, jsonb) from public, anon, authenticated;

-- Herkese açık (ziyaretçi dahil)
revoke execute on function api.get_payment_options(text, numeric), api.start_guarantee_payment(text, integer, text, text),
  api.get_guarantee_payment(text), api.test_complete_guarantee_payment(uuid, text) from public;
grant execute on function api.get_payment_options(text, numeric), api.start_guarantee_payment(text, integer, text, text),
  api.get_guarantee_payment(text), api.test_complete_guarantee_payment(uuid, text) to anon, authenticated;

-- Yalnızca giriş yapmış üye
revoke execute on function api.start_card_payment(numeric, text, integer, text, text), api.get_my_payment(uuid),
  api.my_payments(integer, integer) from public, anon;
grant execute on function api.start_card_payment(numeric, text, integer, text, text), api.get_my_payment(uuid),
  api.my_payments(integer, integer) to authenticated;

-- Yalnızca sunucu (service_role): sağlayıcı anahtarlarını ve ödeme sonucunu işler
revoke execute on function api.payment_config(), api.payment_get(uuid), api.payment_mark_started(uuid, text, text, text, timestamptz),
  api.payment_record_event(text, text, text, boolean, jsonb, uuid),
  api.payment_settle(uuid, boolean, bigint, text, numeric, jsonb, text, text) from public, anon, authenticated;
grant execute on function api.payment_config(), api.payment_get(uuid), api.payment_mark_started(uuid, text, text, text, timestamptz),
  api.payment_record_event(text, text, text, boolean, jsonb, uuid),
  api.payment_settle(uuid, boolean, bigint, text, numeric, jsonb, text, text) to service_role;

-- Yönetici (yetki işlev içinde, eylem kutucuğuyla; iki adımlı doğrulama şart)
revoke execute on function api.admin_payment_overview(), api.admin_set_payment_settings(jsonb),
  api.admin_save_fee_rule(text, text, numeric, numeric), api.admin_installment_rules(),
  api.admin_save_installment_rule(bigint, text, text, integer, numeric, text, numeric, date, date, text[], boolean),
  api.admin_delete_installment_rule(bigint), api.admin_set_payment_secret(text, text), api.admin_clear_payment_secret(text),
  api.admin_payments(text, text, text, date, date, integer, integer), api.admin_payment_events(boolean, integer, integer),
  api.admin_payment_resolve_event(bigint, text) from public, anon;
grant execute on function api.admin_payment_overview(), api.admin_set_payment_settings(jsonb),
  api.admin_save_fee_rule(text, text, numeric, numeric), api.admin_installment_rules(),
  api.admin_save_installment_rule(bigint, text, text, integer, numeric, text, numeric, date, date, text[], boolean),
  api.admin_delete_installment_rule(bigint), api.admin_set_payment_secret(text, text), api.admin_clear_payment_secret(text),
  api.admin_payments(text, text, text, date, date, integer, integer), api.admin_payment_events(boolean, integer, integer),
  api.admin_payment_resolve_event(bigint, text) to authenticated;
