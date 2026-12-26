-- 0055: Günlük gelir raporuna üye para iadesi (ödenen net, işlem ücreti geliri, adet) ve bekleyen iade bakiyesi eklenir.
-- Yalnızca okuma işlevi yeniden yazılır; tablo ve veriye dokunmaz. Yetki ve imza aynı (finance.report.view).
-- Not: 'refunds' sütunu eskisi gibi şirket gelirinden yapılan ücret iadelerini (ekspertiz vb.) gösterir; üye cüzdan iadesi ayrı sütundur.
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
           coalesce(piv.withdraw_fee, 0) as withdraw_fee, coalesce(wd.amt, 0) as withdraw_paid, coalesce(wd.n, 0) as withdraw_paid_n,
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
            'expertise_fee', sum(expertise_fee), 'module_fee', sum(module_fee), 'refunds', sum(refunds), 'adjustments', sum(adjustments), 'withdraw_fee', sum(withdraw_fee), 'withdraw_paid', sum(withdraw_paid), 'withdraw_paid_n', sum(withdraw_paid_n),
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
