-- 0055 Günlük rapora üye para iadesi denemeleri (0001-0055 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','uye@t'), ('00000000-0000-0000-0000-0000000000a3','super@t'),
  ('00000000-0000-0000-0000-0000000000a4','izleyici@t');
update core.profiles set full_name = 'Ahmet Yılmaz' where id = '00000000-0000-0000-0000-0000000000a1';
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper', true), ('10000000-0000-0000-0000-0000000000a2','Yalnız iade listesi', false);
insert into core.admin_role_actions (role_id, action_key) values ('10000000-0000-0000-0000-0000000000a2','finance.withdraw.list');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a3','supea','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a4','izleyicia','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

select finance.credit_wallet('00000000-0000-0000-0000-0000000000a1', 1000, 'r55-top1', 'test', 'a');
update core.settings set value = to_jsonb(true) where key = 'wallet.withdraw_enabled';
update core.settings set value = to_jsonb(true) where key = 'wallet.withdraw_iban_enabled';   -- 0063: IBAN yolu varsayılan kapalı
create temp table w (n int primary key, id uuid); grant all on w to authenticated;

-- İade 1: ücretsiz 300 TL
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare r jsonb; begin
  r := api.request_withdrawal(300, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'r55-anahtar-1');
  insert into w values (1, (r ->> 'id')::uuid);
end $$;
reset role;
-- İade 2: 5 TL ücretli, 100 TL
update core.settings set value = to_jsonb(5) where key = 'wallet.withdraw_fee';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare r jsonb; begin
  r := api.request_withdrawal(100, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'r55-anahtar-2');
  insert into w values (2, (r ->> 'id')::uuid);
end $$;
reset role;
-- İade 3: ücretli, bekleyen kalacak (200 TL)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare r jsonb; begin
  r := api.request_withdrawal(200, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'r55-anahtar-3');
  insert into w values (3, (r ->> 'id')::uuid);
end $$;
reset role;
insert into storage.objects (bucket_id, name) select 'finance-receipts', id::text || '/iade.pdf' from w where n in (1, 2);

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare w1 uuid := (select id from w where n = 1); w2 uuid := (select id from w where n = 2); begin
  perform api.admin_withdraw_pay(w1, null, w1::text || '/iade.pdf', 'iade.pdf', 10);
  perform api.admin_withdraw_pay(w2, null, w2::text || '/iade.pdf', 'iade.pdf', 10);
end $$;

-- Rapor: ödenen net 300 + 95 = 395, 2 adet, ücret geliri 5, bekleyen 200 (1 adet)
do $$ declare r jsonb; d jsonb; t jsonb; b jsonb; begin
  r := api.finance_daily_report(current_date - 1, current_date + 1);
  t := r -> 'totals'; b := r -> 'balances';
  assert (t ->> 'withdraw_paid')::numeric = 395, 'ödenen net yanlış: ' || (t ->> 'withdraw_paid');
  assert (t ->> 'withdraw_paid_n')::int = 2, 'ödenen adet yanlış';
  assert (t ->> 'withdraw_fee')::numeric = 5, 'iade ücreti geliri yanlış';
  assert (t ->> 'ledger_net')::numeric = 5, 'defter net gelir yanlış (yalnız iade ücreti)';
  assert (t ->> 'total_net')::numeric = 5, 'toplam net yanlış';
  assert (t ->> 'refunds')::numeric = 0, 'ücret iadesi sütununa üye iadesi karıştı';
  assert (b ->> 'withdraw_pending')::numeric = 200 and (b ->> 'withdraw_pending_n')::int = 1, 'bekleyen iade yanlış';
  assert (b ->> 'reconcile_problems')::int = 0;
  -- bugünün satırında aynı sayılar
  select x into d from jsonb_array_elements(r -> 'days') x where x ->> 'day' = to_char(current_date at time zone 'Europe/Istanbul', 'YYYY-MM-DD') limit 1;
  assert d is null or (d ->> 'withdraw_paid_n')::int in (0, 2);
  -- gün satırlarının toplamı genel toplama eşit
  assert (select sum((x ->> 'withdraw_paid')::numeric) from jsonb_array_elements(r -> 'days') x) = 395;
end $$;
reset role;

-- Yetki: yalnız iade listesi yetkisi olan rapor göremez; aal1 göremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  begin perform api.finance_daily_report(current_date, current_date); raise exception 'yetkisiz rapor gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  begin perform api.finance_daily_report(current_date, current_date); raise exception 'aal1 rapor gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- İşlev erişimi
do $$ begin
  assert not has_function_privilege('anon', 'api.finance_daily_report(date,date)', 'execute');
  assert has_function_privilege('authenticated', 'api.finance_daily_report(date,date)', 'execute');
  assert not exists (select 1 from finance.reconcile());
end $$;

\echo TÜM DENEMELER GEÇTİ (0055)
rollback;
