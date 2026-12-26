-- 0054: Cüzdan ve hareketler (yönetici, YALNIZCA OKUMA)
-- Tablo ve veriye dokunmaz. Yeni eylem finance.wallet.list (kimseye otomatik verilmez; rolde kutucukla).
-- Cüzdan açılışı, sistem hesabı açılışı ve CSV indirme denetim kaydına yazılır. IBAN ve kart bilgisi hiçbir yerde yok.

insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('finance.wallet.list', 'finance', 'Cüzdan', 'Cüzdan ve hareketler ekranını görür (salt okuma; her açılış kayda geçer)', 'view', false, 5)
on conflict (key) do nothing;

-- Cüzdan listesi: özet kartlar + tek satırlık üye listesi
create or replace function api.admin_wallets(p_q text default null, p_sort text default 'balance', p_only_balance boolean default false,
                                            p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = finance, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_sum jsonb; v_total integer; v_items jsonb; v_pending numeric;
begin
  if not core.has_action_any('finance.wallet.list') then
    raise exception 'Cüzdanları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_sort not in ('balance', 'recent', 'name') then
    raise exception 'Sıralama geçersiz' using errcode = 'invalid_parameter_value';
  end if;

  select jsonb_build_object(
           'wallets', count(*) filter (where core._is_member(user_id)),
           'with_balance', count(*) filter (where total > 0 and core._is_member(user_id)),
           'total', coalesce(sum(total), 0), 'held', coalesce(sum(held), 0), 'available', coalesce(sum(available), 0))
    into v_sum from finance.wallet_balances;
  select coalesce(sum(p.amount), 0) into v_pending
    from finance.postings p join finance.accounts a on a.id = p.account_id and a.kind = 'payout_pending';
  v_sum := v_sum || jsonb_build_object('payout_pending', v_pending);

  with f as (
    select b.account_id, b.user_id, b.total, b.held, b.available, pr.full_name, pr.email, pr.phone, pr.status, pr.account_type,
           (select max(p.created_at) from finance.postings p where p.account_id = b.account_id) as last_at
      from finance.wallet_balances b join core.profiles pr on pr.id = b.user_id
     where core._is_member(b.user_id) and (not p_only_balance or b.total > 0)
       and (v_q is null or pr.full_name ilike '%' || v_q || '%' or pr.email ilike '%' || v_q || '%'
            or pr.phone ilike '%' || regexp_replace(v_q, '\s', '', 'g') || '%')
  )
  select (select count(*) from f),
         coalesce(jsonb_agg(jsonb_build_object(
           'user_id', x.user_id, 'full_name', x.full_name, 'email', x.email, 'phone', x.phone, 'status', x.status,
           'account_type', x.account_type, 'total', x.total, 'held', x.held, 'available', x.available, 'last_at', x.last_at
         ) order by x.ord1 desc nulls last, x.ord2), '[]'::jsonb)
    into v_total, v_items
    from (select f.*,
                 case p_sort when 'balance' then f.total when 'recent' then extract(epoch from f.last_at) end as ord1,
                 f.full_name as ord2
            from f
           order by case p_sort when 'balance' then f.total when 'recent' then extract(epoch from f.last_at) end desc nulls last,
                    f.full_name
           limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) x;

  return jsonb_build_object('summary', v_sum, 'total', v_total, 'items', v_items);
end $$;

-- Tek üyenin cüzdanı: bakiye, açık blokeler, bekleyen iade/yükleme, hareketler (önce/sonra bakiyeyle)
create or replace function api.admin_wallet_detail(p_user uuid, p_type text default null, p_from date default null, p_to date default null,
                                                  p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, auction, core, pg_temp as $$
declare v_acc uuid; v_prof core.profiles; v_bal record; v_holds jsonb; v_pend jsonb; v_items jsonb; v_total integer;
        v_t0 timestamptz; v_t1 timestamptz;
begin
  if not core.has_action_any('finance.wallet.list') then
    raise exception 'Cüzdanları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into v_prof from core.profiles where id = p_user;
  select id into v_acc from finance.accounts where kind = 'wallet' and owner_id = p_user;
  if v_prof.id is null or v_acc is null then
    raise exception 'Cüzdan bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_from is not null then v_t0 := p_from::timestamp at time zone 'Europe/Istanbul'; end if;
  if p_to is not null then v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul'; end if;
  if coalesce(p_offset, 0) = 0 then
    perform core.write_audit('finance.wallet.viewed', 'wallet', p_user::text, null, null);
  end if;

  select * into v_bal from finance.wallet_balances where account_id = v_acc;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', h.id, 'amount', h.amount, 'created_at', h.created_at, 'ref_kind', h.ref_kind, 'ref_id', h.ref_id,
           'code', (select l.public_code from auction.auctions au join auction.listings l on l.id = au.listing_id
                     where h.ref_kind = 'auction' and au.id::text = h.ref_id)
         ) order by h.created_at desc), '[]'::jsonb)
    into v_holds from finance.holds h where h.account_id = v_acc and h.status = 'active';

  select jsonb_build_object(
           'withdraw_count', (select count(*) from finance.withdrawals w where w.user_id = p_user and w.status = 'requested'),
           'withdraw_amount', coalesce((select sum(w.amount) from finance.withdrawals w where w.user_id = p_user and w.status = 'requested'), 0),
           'topup_count', (select count(*) from finance.payments py where py.user_id = p_user and py.status = 'pending'),
           'topup_amount', coalesce((select sum(py.amount) from finance.payments py where py.user_id = p_user and py.status = 'pending'), 0))
    into v_pend;

  with per as (
    select j.id, j.seq, j.created_at, j.type, j.description, j.ref_kind, j.ref_id,
           coalesce(sum(p.amount) filter (where p.bucket = 'available'), 0) da,
           coalesce(sum(p.amount) filter (where p.bucket = 'held'), 0) dh
      from finance.postings p join finance.journals j on j.id = p.journal_id
     where p.account_id = v_acc group by j.id
  ), run as (
    select per.*, sum(da) over (order by seq) aa, sum(dh) over (order by seq) ah from per
  ), f as (
    select run.*,
           case run.ref_kind
             when 'expertise_request' then (select r.code from expertise.requests r where r.id::text = run.ref_id)
             when 'listing' then (select l.public_code from auction.listings l where l.id::text = run.ref_id)
             when 'auction' then (select l.public_code from auction.auctions au join auction.listings l on l.id = au.listing_id where au.id::text = run.ref_id)
             when 'withdrawal' then (select w.code from finance.withdrawals w where w.id::text = run.ref_id)
           end as code
      from run
     where (p_type is null or run.type = p_type)
       and (v_t0 is null or run.created_at >= v_t0) and (v_t1 is null or run.created_at < v_t1)
  )
  select (select count(*) from f),
         coalesce((select jsonb_agg(jsonb_build_object(
            'journal_id', x.id, 'created_at', x.created_at, 'type', x.type, 'description', x.description,
            'ref_kind', x.ref_kind, 'ref_id', x.ref_id, 'code', x.code,
            'delta_available', x.da, 'delta_held', x.dh,
            'available_before', x.aa - x.da, 'available_after', x.aa, 'held_before', x.ah - x.dh, 'held_after', x.ah
          ) order by x.seq desc)
          from (select * from f order by seq desc limit least(greatest(coalesce(p_limit, 50), 1), 200)
                       offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)
    into v_total, v_items;

  return jsonb_build_object(
    'member', jsonb_build_object('id', v_prof.id, 'full_name', v_prof.full_name, 'email', v_prof.email, 'phone', v_prof.phone,
                                 'status', v_prof.status, 'account_type', v_prof.account_type),
    'balance', jsonb_build_object('total', coalesce(v_bal.total, 0), 'held', coalesce(v_bal.held, 0), 'available', coalesce(v_bal.available, 0)),
    'holds', v_holds, 'pending', v_pend, 'total', v_total, 'items', v_items);
end $$;

-- Sistem hesapları (şirket geliri, ödeme sağlayıcı, iade bekleyen): bakiyeler + seçilen hesabın hareketleri
create or replace function api.admin_system_accounts(p_kind text default null, p_from date default null, p_to date default null,
                                                    p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = finance, auction, core, pg_temp as $$
declare v_acc uuid; v_accounts jsonb; v_items jsonb; v_total integer; v_t0 timestamptz; v_t1 timestamptz;
begin
  if not core.has_action_any('finance.wallet.list') then
    raise exception 'Cüzdanları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_kind is not null and p_kind not in ('company_revenue', 'provider_clearing', 'payout_pending') then
    raise exception 'Hesap türü geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_from is not null then v_t0 := p_from::timestamp at time zone 'Europe/Istanbul'; end if;
  if p_to is not null then v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul'; end if;

  select coalesce(jsonb_agg(jsonb_build_object('kind', a.kind::text,
           'total', coalesce((select sum(p.amount) from finance.postings p where p.account_id = a.id), 0))
           order by a.kind::text), '[]'::jsonb)
    into v_accounts from finance.accounts a where a.kind <> 'wallet';

  if p_kind is not null then
    select id into v_acc from finance.accounts where kind = p_kind::finance.account_kind;
    perform core.write_audit('finance.system_account.viewed', 'finance_account', p_kind, null, null);
    with per as (
      select j.id, j.seq, j.created_at, j.type, j.description, j.ref_kind, j.ref_id, sum(p.amount) d
        from finance.postings p join finance.journals j on j.id = p.journal_id
       where p.account_id = v_acc group by j.id
    ), run as (select per.*, sum(d) over (order by seq) bal from per),
    f as (select run.*,
                 case run.ref_kind
                   when 'expertise_request' then (select r.code from expertise.requests r where r.id::text = run.ref_id)
                   when 'listing' then (select l.public_code from auction.listings l where l.id::text = run.ref_id)
                   when 'withdrawal' then (select w.code from finance.withdrawals w where w.id::text = run.ref_id)
                 end as code
            from run
           where (v_t0 is null or run.created_at >= v_t0) and (v_t1 is null or run.created_at < v_t1))
    select (select count(*) from f),
           coalesce((select jsonb_agg(jsonb_build_object(
              'journal_id', x.id, 'created_at', x.created_at, 'type', x.type, 'description', x.description,
              'ref_kind', x.ref_kind, 'ref_id', x.ref_id, 'code', x.code,
              'delta', x.d, 'before', x.bal - x.d, 'after', x.bal) order by x.seq desc)
              from (select * from f order by seq desc limit least(greatest(coalesce(p_limit, 50), 1), 200)
                           offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)
      into v_total, v_items;
  end if;

  return jsonb_build_object('accounts', v_accounts, 'total', coalesce(v_total, 0), 'items', coalesce(v_items, '[]'::jsonb));
end $$;

-- Tüm cüzdan hareketleri (gün aralığı en çok 93 gün; yalnızca üye cüzdanlarına dokunan defter kayıtları)
create or replace function api.admin_wallet_journals(p_from date, p_to date, p_type text default null, p_q text default null,
                                                    p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = finance, auction, expertise, core, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_t0 timestamptz; v_t1 timestamptz; v_total integer; v_items jsonb;
begin
  if not core.has_action_any('finance.wallet.list') then
    raise exception 'Cüzdanları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'Tarih aralığı geçersiz (en çok 93 gün)' using errcode = 'invalid_parameter_value';
  end if;
  v_t0 := p_from::timestamp at time zone 'Europe/Istanbul';
  v_t1 := (p_to + 1)::timestamp at time zone 'Europe/Istanbul';

  with b as (
    select j.id, j.seq, j.created_at, j.type, j.description, j.ref_kind, j.ref_id, a.owner_id as user_id,
           pr.full_name, pr.email,
           sum(p.amount) filter (where p.bucket = 'available') as da,
           sum(p.amount) filter (where p.bucket = 'held') as dh,
           case j.ref_kind
             when 'expertise_request' then (select r.code from expertise.requests r where r.id::text = j.ref_id)
             when 'listing' then (select l.public_code from auction.listings l where l.id::text = j.ref_id)
             when 'auction' then (select l.public_code from auction.auctions au join auction.listings l on l.id = au.listing_id where au.id::text = j.ref_id)
             when 'withdrawal' then (select w.code from finance.withdrawals w where w.id::text = j.ref_id)
           end as code
      from finance.journals j
      join finance.postings p on p.journal_id = j.id
      join finance.accounts a on a.id = p.account_id and a.kind = 'wallet'
      join core.profiles pr on pr.id = a.owner_id
     where j.created_at >= v_t0 and j.created_at < v_t1 and (p_type is null or j.type = p_type)
     group by j.id, a.owner_id, pr.full_name, pr.email
  ), f as (
    select * from b where v_q is null or full_name ilike '%' || v_q || '%' or email ilike '%' || v_q || '%'
                          or code ilike '%' || v_q || '%' or description ilike '%' || v_q || '%'
  )
  select (select count(*) from f),
         coalesce((select jsonb_agg(jsonb_build_object(
            'journal_id', x.id, 'created_at', x.created_at, 'type', x.type, 'description', x.description,
            'user_id', x.user_id, 'full_name', x.full_name, 'code', x.code,
            'delta_available', coalesce(x.da, 0), 'delta_held', coalesce(x.dh, 0)) order by x.seq desc)
           from (select * from f order by seq desc limit least(greatest(coalesce(p_limit, 50), 1), 200)
                        offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)
    into v_total, v_items;
  return jsonb_build_object('total', v_total, 'items', v_items);
end $$;

-- CSV indirme kaydı (dosya tarayıcıda hazırlanır)
create or replace function api.admin_wallet_log_export(p_what text, p_rows integer default null) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if not core.has_action_any('finance.wallet.list') then
    raise exception 'Cüzdanları görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_what not in ('wallets', 'wallet_movements', 'wallet_journals', 'system_account') then
    raise exception 'Geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('finance.wallet.exported', 'wallet', p_what, null, jsonb_build_object('rows', p_rows));
end $$;

revoke all on function api.admin_wallets(text, text, boolean, integer, integer),
  api.admin_wallet_detail(uuid, text, date, date, integer, integer),
  api.admin_system_accounts(text, date, date, integer, integer),
  api.admin_wallet_journals(date, date, text, text, integer, integer),
  api.admin_wallet_log_export(text, integer) from public, anon;
grant execute on function api.admin_wallets(text, text, boolean, integer, integer),
  api.admin_wallet_detail(uuid, text, date, date, integer, integer),
  api.admin_system_accounts(text, date, date, integer, integer),
  api.admin_wallet_journals(date, date, text, text, integer, integer),
  api.admin_wallet_log_export(text, integer) to authenticated;
