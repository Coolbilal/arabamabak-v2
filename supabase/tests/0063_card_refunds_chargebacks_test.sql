-- 0063 Karta iade, güvence karta iade, itiraz, vade farkı yasağı denemeleri (0001-0063 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1','uye@t'), ('00000000-0000-0000-0000-0000000000c2','uye2@t'),
  ('00000000-0000-0000-0000-0000000000c3','super@t'), ('00000000-0000-0000-0000-0000000000c4','finans@t'),
  ('00000000-0000-0000-0000-0000000000c5','izleyici@t');
update core.profiles set full_name = 'Ayşe Üye' where id = '00000000-0000-0000-0000-0000000000c1';
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000c1','Süper', true), ('10000000-0000-0000-0000-0000000000c2','Finans', false),
  ('10000000-0000-0000-0000-0000000000c3','İzleyici', false);
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000c2','finance.withdraw.list'), ('10000000-0000-0000-0000-0000000000c2','finance.withdraw.pay'),
  ('10000000-0000-0000-0000-0000000000c2','finance.withdraw.reject'), ('10000000-0000-0000-0000-0000000000c2','finance.chargeback.list'),
  ('10000000-0000-0000-0000-0000000000c2','finance.chargeback.open'), ('10000000-0000-0000-0000-0000000000c2','finance.chargeback.decide'),
  ('10000000-0000-0000-0000-0000000000c3','finance.withdraw.list'), ('10000000-0000-0000-0000-0000000000c3','finance.chargeback.list');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000c3','superc','10000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000c4','finansc','10000000-0000-0000-0000-0000000000c2'),
  ('00000000-0000-0000-0000-0000000000c5','izleyicic','10000000-0000-0000-0000-0000000000c3');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $f$
begin perform set_config('request.jwt.claims', '', true); set local role anon; end $f$;

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

-- Hazırlık: kart ödemeleri (gerçek sağlayıcı): eski 500 TL (VISA 4242), yeni 300 TL (MASTER 1111); ayrıca 200 TL test ödemesi
insert into finance.payments (id, user_id, provider, amount, purpose, card_brand, card_last4, card_bank, created_at) values
  ('bbbbbbbb-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000c1','iyzico',500,'topup','VISA','4242','Banka A', now() - interval '2 days'),
  ('bbbbbbbb-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000c1','iyzico',300,'topup','MASTER','1111','Banka B', now()),
  ('bbbbbbbb-0000-0000-0000-000000000003','00000000-0000-0000-0000-0000000000c1','test',200,'topup',null,null,null, now());
select finance.complete_payment('bbbbbbbb-0000-0000-0000-000000000001', 'ref-p1');
select finance.complete_payment('bbbbbbbb-0000-0000-0000-000000000002', 'ref-p2');
select finance.complete_payment('bbbbbbbb-0000-0000-0000-000000000003', 'ref-p3');

-- 1) Katalog, ayarlar, vade farkı yasağı
do $$ declare ok boolean; begin
  assert (select count(*) from core.permission_actions where key like 'finance.chargeback.%') = 3;
  assert (select value #>> '{}' from core.settings where key = 'wallet.withdraw_iban_enabled') = 'false';
  assert (api.get_public_settings() ->> 'wallet.withdraw_iban_enabled') = 'false';
  begin insert into finance.installment_rules (label, bank, installments, extra_pct) values ('Kampanya', null, 3, 0);
    raise exception 'bankasız taksit kabul edildi'; exception when invalid_parameter_value then null; end;
  begin insert into finance.installment_rules (label, bank, installments, extra_pct) values ('Vade farklı', 'Banka A', 3, 2.5);
    raise exception 'vade farkı kabul edildi'; exception when invalid_parameter_value then null; end;
  insert into finance.installment_rules (label, bank, installments, extra_pct) values ('Banka A 3 taksit', 'Banka A', 3, 0);
  begin update finance.installment_rules set extra_pct = 1 where label = 'Banka A 3 taksit';
    raise exception 'vade farkına güncellendi'; exception when invalid_parameter_value then null; end;
  assert has_function_privilege('authenticated', 'api.request_card_withdrawal(numeric,text)', 'execute');
  assert not has_function_privilege('anon', 'api.request_card_withdrawal(numeric,text)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_open_chargeback(uuid,numeric,text,text,date)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_card_refund_done(uuid,jsonb,text)', 'execute');
  assert not has_function_privilege('authenticated', 'finance._card_refundable(uuid)', 'execute');
  assert finance._payment_refundable('bbbbbbbb-0000-0000-0000-000000000001') = 500;
  assert finance._payment_refundable('bbbbbbbb-0000-0000-0000-000000000003') = 0, 'test ödemesi iade edilemez';
  assert finance._card_refundable('00000000-0000-0000-0000-0000000000c1') = 800;
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 1000;
end $$;

-- 2) Üye: kapalıyken talep açılamaz; açılınca bilgi ve IBAN kapalı
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  begin perform api.request_card_withdrawal(300, 'kart-anahtar-0001'); raise exception 'kapalıyken kart talebi açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true'::jsonb where key = 'wallet.withdraw_enabled';
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare i jsonb; begin
  i := api.withdraw_info();
  assert (i ->> 'enabled')::boolean and not (i ->> 'iban_enabled')::boolean;
  assert (i ->> 'withdrawable')::numeric = 1000 and (i ->> 'card_refundable')::numeric = 800 and (i ->> 'card_withdrawable')::numeric = 800;
  assert jsonb_array_length(i -> 'cards') = 2 and (i -> 'cards' -> 0 ->> 'amount')::numeric = 500;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841326', 'Ayşe Üye', 'iban-anahtar-0001');
    raise exception 'IBAN kapalıyken talep açıldı'; exception when insufficient_privilege then null; end;
  begin perform api.request_card_withdrawal(900, 'kart-anahtar-0002'); raise exception 'kartla yüklenenden fazla çekildi';
  exception when check_violation then null; end;
end $$;

-- 3) Kart talebi: 500 TL, en yeni ödemeden başlayarak dağıtılır (300 + 200)
do $$ declare r jsonb; r2 jsonb; begin
  r := api.request_card_withdrawal(500, 'kart-anahtar-0003');
  r2 := api.request_card_withdrawal(500, 'kart-anahtar-0003');
  assert (r ->> 'id') = (r2 ->> 'id') and (r2 ->> 'repeat')::boolean, 'aynı anahtar çift kayıt açmamalı';
  insert into ids values ('w1', (r ->> 'id')::uuid);
end $$;
reset role;
do $$ declare w uuid := (select id from ids where name = 'w1'); begin
  assert (select method from finance.withdrawals where id = w) = 'card';
  assert (select iban_enc is null and iban_last4 is null from finance.withdrawals where id = w);
  assert (select count(*) from finance.card_refund_lines where withdrawal_id = w) = 2;
  assert (select amount from finance.card_refund_lines where withdrawal_id = w and payment_id = 'bbbbbbbb-0000-0000-0000-000000000002') = 300;
  assert (select amount from finance.card_refund_lines where withdrawal_id = w and payment_id = 'bbbbbbbb-0000-0000-0000-000000000001') = 200;
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 500;
  assert finance._card_refundable('00000000-0000-0000-0000-0000000000c1') = 300;
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
end $$;

-- 4) Üye vazgeçer: satırlar iptal, para döner, iade edilebilir tutar geri gelir
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare r jsonb; begin
  r := api.request_card_withdrawal(300, 'kart-anahtar-0004');
  insert into ids values ('w2', (r ->> 'id')::uuid);
  assert (select count(*) from jsonb_array_elements(api.my_withdrawals()) x where x ->> 'method' = 'card') = 2;
  perform api.cancel_withdrawal((r ->> 'id')::uuid);
end $$;
reset role;
do $$ declare w uuid := (select id from ids where name = 'w2'); begin
  assert (select status from finance.withdrawals where id = w) = 'cancelled';
  assert (select count(*) from finance.card_refund_lines where withdrawal_id = w and status = 'cancelled') = 1;
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 500;
  assert finance._card_refundable('00000000-0000-0000-0000-0000000000c1') = 300;
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- 5) Finans: yetki ayrımı, IBAN yolu kapalı, eksik iade numarası reddedilir, tamamlanır
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');
do $$ declare l jsonb; begin
  l := api.admin_withdrawals('requested');
  assert (l -> 'items' -> 0 ->> 'method') = 'card' and jsonb_array_length(l -> 'items' -> 0 -> 'lines') = 2;
  assert not (l -> 'items' -> 0 ->> 'can_pay')::boolean and not (l -> 'items' -> 0 ->> 'can_iban')::boolean;
  begin perform api.admin_card_refund_done((select id from ids where name = 'w1'), '[]'::jsonb); raise exception 'izleyici iade yaptı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into ids select 'l1', id from finance.card_refund_lines where withdrawal_id = (select id from ids where name = 'w1') and amount = 300;
insert into ids select 'l2', id from finance.card_refund_lines where withdrawal_id = (select id from ids where name = 'w1') and amount = 200;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare w uuid := (select id from ids where name = 'w1'); l1 uuid := (select id from ids where name = 'l1'); l2 uuid := (select id from ids where name = 'l2'); begin
  begin perform api.admin_withdraw_pay(w, 'x', w::text || '/d.pdf', 'd.pdf', 10); raise exception 'kart iadesi dekontla ödendi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_withdraw_reveal_iban(w, 'neden olsun'); raise exception 'kart iadesinde IBAN gösterildi';
  exception when insufficient_privilege or invalid_parameter_value then null; end;
  begin perform api.admin_card_refund_done(w, jsonb_build_array(jsonb_build_object('line_id', l1, 'ref', 'IADE-1')));
    raise exception 'eksik numarayla tamamlandı'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_card_refund_done(w, jsonb_build_array(jsonb_build_object('line_id', l1, 'ref', 'IADE-1'), jsonb_build_object('line_id', l2, 'ref', 'x')));
    raise exception 'kısa numara kabul edildi'; exception when invalid_parameter_value then null; end;
  perform api.admin_card_refund_done(w, jsonb_build_array(jsonb_build_object('line_id', l1, 'ref', 'IADE-1'), jsonb_build_object('line_id', l2, 'ref', 'IADE-2')), 'elle yapıldı');
  perform api.admin_card_refund_done(w, '[]'::jsonb);           -- ikinci çağrı sessizce döner
end $$;
reset role;
do $$ declare w uuid := (select id from ids where name = 'w1'); begin
  assert (select status from finance.withdrawals where id = w) = 'paid';
  assert (select count(*) from finance.card_refund_lines where withdrawal_id = w and status = 'done' and provider_ref is not null) = 2;
  assert (select coalesce(sum(p.amount), 0) from finance.postings p where p.account_id = finance.system_account('payout_pending')) = 0;
end $$;
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000c1' and title = 'Para iaden karta gönderildi') = 1;
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
  assert finance._card_refundable('00000000-0000-0000-0000-0000000000c1') = 300, 'iade edilen kısım düştü';
  begin update finance.card_refund_lines set amount = 1 where withdrawal_id = (select id from ids where name = 'w1');
    raise exception 'sonuçlanmış satır değişti'; exception when insufficient_privilege then null; end;
end $$;

-- 6) İşlem ücretli iade ve ret (para cüzdana döner, satırlar iptal)
update core.settings set value = '10'::jsonb where key = 'wallet.withdraw_fee';
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare r jsonb; begin
  r := api.request_card_withdrawal(100, 'kart-anahtar-0005');
  insert into ids values ('w3', (r ->> 'id')::uuid);
end $$;
reset role;
insert into ids select 'l3', id from finance.card_refund_lines where withdrawal_id = (select id from ids where name = 'w3');
do $$ begin assert (select amount from finance.card_refund_lines where id = (select id from ids where name = 'l3')) = 90, 'kart yalnızca net tutarı alır'; end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare w uuid := (select id from ids where name = 'w3'); l uuid := (select id from ids where name = 'l3'); begin
  perform api.admin_card_refund_done(w, jsonb_build_array(jsonb_build_object('line_id', l, 'ref', 'IADE-3')));
end $$;
reset role;
do $$ begin
  assert (select status from finance.withdrawals where id = (select id from ids where name = 'w3')) = 'paid';
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
end $$;
update core.settings set value = '0'::jsonb where key = 'wallet.withdraw_fee';
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare r jsonb; begin
  r := api.request_card_withdrawal(100, 'kart-anahtar-0006');
  insert into ids values ('w4', (r ->> 'id')::uuid);
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ begin
  begin perform api.admin_withdraw_reject((select id from ids where name = 'w4'), 'abc'); raise exception 'kısa gerekçe';
  exception when invalid_parameter_value then null; end;
  perform api.admin_withdraw_reject((select id from ids where name = 'w4'), 'Hesap bilgisi tutarsız');
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.card_refund_lines where withdrawal_id = (select id from ids where name = 'w4') and status = 'cancelled') = 1;
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- 7) İtiraz: cüzdanda duran kısım dondurulur, harcanan kısım gelirde kalır, para çekilemez
-- Şu an cüzdan: 1000 - 500 (iade) - 90 - 10 (iade) = 400 TL. İlk ödeme (500 TL) için itiraz: 200 TL zaten karta iade edildi, 300 TL tartışmalı, 300 TL dondurulur
do $$ begin assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 400; end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');
do $$ begin
  begin perform api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000001', 500, 'Bankaya itiraz etti'); raise exception 'izleyici itiraz açtı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare r jsonb; begin
  begin perform api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000002', 300, 'Zaten iade edilmiş ödeme'); raise exception 'tamamı iade edilmiş ödemeye itiraz';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000001', 500, 'abc'); raise exception 'kısa neden';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000001', 501, 'Tutar fazla olmamalı'); raise exception 'ödemeden fazla itiraz';
  exception when invalid_parameter_value then null; end;
  r := api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000001', 500, 'Kart sahibi bankaya itiraz etti', 'DSP-1', current_date + 10);
  assert (r ->> 'held')::numeric = 210 and (r ->> 'spent')::numeric = 0, r::text;
  insert into ids values ('cb1', (r ->> 'id')::uuid);
  begin perform api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000001', 100, 'İkinci açık itiraz olmaz'); raise exception 'çift itiraz';
  exception when unique_violation then null; end;
  assert (api.admin_chargebacks('open') -> 'counts' ->> 'open')::int = 1, api.admin_chargebacks('open')::text;
end $$;
reset role;
do $$ begin
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 190;
  assert finance._payment_refundable('bbbbbbbb-0000-0000-0000-000000000001') = 0, 'itirazlı ödeme karta iade edilemez';
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ begin
  assert (api.withdraw_info() ->> 'open_chargeback')::boolean;
  begin perform api.request_card_withdrawal(100, 'kart-anahtar-0007'); raise exception 'itirazlıyken iade istendi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare c uuid := (select id from ids where name = 'cb1'); begin
  begin perform api.admin_decide_chargeback(c, 'refund_card'); raise exception 'numarasız karta iade';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_decide_chargeback(c, 'belki'); raise exception 'geçersiz sonuç';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_chargeback(c, 'refund_card', 'IADE-CB-1', 'Sağlayıcıdan iade yapıldı');
  begin perform api.admin_decide_chargeback(c, 'lost'); raise exception 'sonuçlanmış itiraz yeniden sonuçlandı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select status from finance.chargebacks where payment_id = 'bbbbbbbb-0000-0000-0000-000000000001') = 'refunded_card';
  assert (select count(*) from finance.card_refund_lines where chargeback_id is not null and status = 'done' and amount = 210) = 1;
  assert (select coalesce(sum(p.amount), 0) from finance.postings p where p.account_id = finance.system_account('payout_pending')) = 0;
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
  begin update finance.chargebacks set held = 1; raise exception 'itiraz değişti';
  exception when insufficient_privilege then null; end;
end $$;

-- 8) İtiraz kazanılırsa tutar cüzdana döner; kaybedilirse kapanır (gelir etkilenmez)
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare r jsonb; begin
  r := api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000003', 80, 'Kısmi itiraz');
  assert (r ->> 'held')::numeric = 80 and (r ->> 'spent')::numeric = 0;
  insert into ids values ('cb2', (r ->> 'id')::uuid);
  perform api.admin_decide_chargeback((r ->> 'id')::uuid, 'won', null, 'Kanıt kabul edildi');
end $$;
reset role;
do $$ begin
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 190;
  assert (select status from finance.chargebacks where id = (select id from ids where name = 'cb2')) = 'won';
  assert (select count(*) from finance.reconcile()) = 0;
end $$;
-- kaybedilen itiraz: cüzdan yetmiyorsa kalan "harcanmış" sayılır; 190 TL varken 200 TL itiraz → 190 dondurulur, 10 harcanan
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare r jsonb; begin
  r := api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-000000000003', 200, 'Harcanmış tutara itiraz');
  assert (r ->> 'held')::numeric = 190 and (r ->> 'spent')::numeric = 10, r::text;
  perform api.admin_decide_chargeback((r ->> 'id')::uuid, 'lost', null, 'Banka kart sahibini haklı buldu');
end $$;
reset role;
do $$ begin
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000c1') = 0;
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
  assert finance._payment_refundable('bbbbbbbb-0000-0000-0000-000000000003') = 0, 'kaybedilen itirazlı ödeme iade edilemez';
end $$;

-- 9) Güvence bedeli: kartla ödenen yalnızca karta iade edilir
set session_replication_role = replica;
insert into expertise.requests (id, requester_id, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
                                fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone)
values ('aaaaaaaa-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000c1', gen_random_uuid(), 'Standart', gen_random_uuid(), 'franchise',
        'flat', 1000, 1000, gen_random_uuid(), 34, 'Adres', '34TEST01', 'Sahip', '05320000000'),
       ('aaaaaaaa-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000c1', gen_random_uuid(), 'Standart', gen_random_uuid(), 'franchise',
        'flat', 1000, 1000, gen_random_uuid(), 34, 'Adres', '34TEST02', 'Sahip', '05320000000');
insert into finance.payments (id, user_id, provider, amount, purpose, status, ref_kind, ref_id, card_brand, card_last4, completed_at) values
  ('bbbbbbbb-0000-0000-0000-0000000000c9', null, 'iyzico', 1000, 'guarantee', 'succeeded', 'guarantee', 'x', 'VISA', '0006', now());
insert into expertise.guarantees (request_id, token, amount, status, payment_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'tok-g-c3-0001', 1000, 'refund_due', 'bbbbbbbb-0000-0000-0000-0000000000c9'),
  ('aaaaaaaa-0000-0000-0000-0000000000c2', 'tok-g-c3-0002', 1000, 'refund_due', null);
set session_replication_role = origin;

reset role;
select pg_temp.as_anon();
do $$ begin
  assert (api.get_guarantee_page('tok-g-c3-0001') ->> 'paid_by_card')::boolean = true;
  assert (api.get_guarantee_page('tok-g-c3-0002') ->> 'paid_by_card')::boolean = false;
  begin perform api.guarantee_set_refund_iban('tok-g-c3-0001', 'TR330006100519786457841326', 'Sahip Kişi'); raise exception 'kartla ödeyenden IBAN alındı';
  exception when invalid_parameter_value then null; end;
  perform api.guarantee_set_refund_iban('tok-g-c3-0002', 'TR330006100519786457841326', 'Sahip Kişi');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');
do $$ begin
  begin perform api.admin_guarantee_card_refund_done('aaaaaaaa-0000-0000-0000-0000000000c1', 'IADE-G1'); raise exception 'izleyici güvence iadesi yaptı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  begin perform api.admin_guarantee_refund_done('aaaaaaaa-0000-0000-0000-0000000000c1'); raise exception 'kartla ödenen güvence IBAN yoluyla kapandı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_guarantee_card_refund_done('aaaaaaaa-0000-0000-0000-0000000000c2', 'IADE-G2'); raise exception 'IBAN güvencesi karta iade edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_guarantee_card_refund_done('aaaaaaaa-0000-0000-0000-0000000000c1', 'x'); raise exception 'kısa numara';
  exception when invalid_parameter_value then null; end;
  perform api.admin_guarantee_card_refund_done('aaaaaaaa-0000-0000-0000-0000000000c1', 'IADE-G1', 'karta döndü');
  assert (api.admin_guarantees(array['aaaaaaaa-0000-0000-0000-0000000000c1'::uuid]) -> 'aaaaaaaa-0000-0000-0000-0000000000c1' ->> 'by_card')::boolean;
  perform api.admin_guarantee_refund_done('aaaaaaaa-0000-0000-0000-0000000000c2');   -- IBAN güvencesi eski yoldan kapanır
end $$;
reset role;
do $$ begin
  assert (select status from expertise.guarantees where token = 'tok-g-c3-0001') = 'refunded';
  assert (select status from expertise.guarantees where token = 'tok-g-c3-0002') = 'refunded';
  assert (select amount from finance.card_refund_lines where guarantee_id = (select id from expertise.guarantees where token = 'tok-g-c3-0001')) = 1000;
  assert finance._payment_refundable('bbbbbbbb-0000-0000-0000-0000000000c9') = 0;
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
end $$;

-- 10) Güvence ödemesine itiraz: üye yok, dondurulacak tutar yok, yalnızca kayıt; "kaybedildi" ile kapanır
reset role;
insert into finance.payments (id, user_id, provider, amount, purpose, status, ref_kind, ref_id, card_brand, card_last4, completed_at) values
  ('bbbbbbbb-0000-0000-0000-0000000000ca', null, 'iyzico', 1000, 'guarantee', 'succeeded', 'guarantee', 'y', 'VISA', '0007', now());
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');
do $$ declare r jsonb; begin
  r := api.admin_open_chargeback('bbbbbbbb-0000-0000-0000-0000000000ca', null, 'Araç sahibi bankaya itiraz etti');
  assert (r ->> 'held')::numeric = 0 and (r ->> 'spent')::numeric = 1000, r::text;
  begin perform api.admin_decide_chargeback((r ->> 'id')::uuid, 'refund_card', 'IADE-X1'); raise exception 'tutarsız karta iade';
  exception when invalid_parameter_value then null; end;
  perform api.admin_decide_chargeback((r ->> 'id')::uuid, 'lost');
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.reconcile()) = 0, (select string_agg(problem || detail, ',') from finance.reconcile());
  assert (select count(*) from finance.chargebacks where status = 'open') = 0;
end $$;

-- 11) Ödeme listesi itiraz bilgisini taşır
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin
  assert exists (select 1 from jsonb_array_elements(api.admin_payments() -> 'rows') x where x ->> 'chargeback' = 'refunded_card');
end $$;

rollback;
select '0063 testi tamam' as sonuc;
