-- 0045 Cüzdan para iadesi denemeleri (0001-0045 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','uye@t'), ('00000000-0000-0000-0000-0000000000e2','diger@t'),
  ('00000000-0000-0000-0000-0000000000e3','super@t'), ('00000000-0000-0000-0000-0000000000e4','finans@t'),
  ('00000000-0000-0000-0000-0000000000e5','izleyici@t'), ('00000000-0000-0000-0000-0000000000e6','genel@t');
update core.profiles set full_name = 'Ahmet Yılmaz' where id = '00000000-0000-0000-0000-0000000000e1';
update core.profiles set full_name = 'Diğer Üye'   where id = '00000000-0000-0000-0000-0000000000e2';

insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper', true), ('10000000-0000-0000-0000-0000000000e2','Finans', false),
  ('10000000-0000-0000-0000-0000000000e3','İzleyici', false), ('10000000-0000-0000-0000-0000000000e4','Genel', false);
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000e2','finance.withdraw.list'), ('10000000-0000-0000-0000-0000000000e2','finance.withdraw.pay'),
  ('10000000-0000-0000-0000-0000000000e2','finance.withdraw.reject'), ('10000000-0000-0000-0000-0000000000e2','finance.withdraw.reveal_iban'),
  ('10000000-0000-0000-0000-0000000000e3','finance.withdraw.list');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000e3','supe','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e4','finanse','10000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-0000000000e5','izleyicie','10000000-0000-0000-0000-0000000000e3'),
  ('00000000-0000-0000-0000-0000000000e6','genele','10000000-0000-0000-0000-0000000000e4');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Yalnızca denemelerde okuma kolaylığı için; 18. adımdan önce geri alınır
grant select on finance.withdrawals to authenticated;
create policy t45_all on finance.withdrawals for select to authenticated using (true);

-- 1) Katalog ve IBAN sağlaması
do $$ begin
  assert (select count(*) from core.permission_actions where key like 'finance.withdraw.%') = 4;
  assert core._iban_valid('TR330006100519786457841326'), 'geçerli IBAN reddedildi';
  assert not core._iban_valid('TR330006100519786457841327'), 'bozuk sağlama kabul edildi';
  assert not core._iban_valid('TR12'), 'kısa IBAN kabul edildi';
  assert not core._iban_valid('DE89370400440532013000');
  assert finance._norm_name('Ahmet  Yılmaz') = finance._norm_name('AHMET YILMAZ');
  assert finance._norm_name('Şükrü Çağlar-Öz') = 'SUKRUCAGLAROZ';
  assert (select count(*) from finance.accounts where kind = 'payout_pending') = 1;
end $$;

-- 2) Hazırlık: 1000 TL bakiye, 200 TL masada bloke
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e1', 1000, 'wd-t-top1', 'test', 'a');
select finance.place_hold('00000000-0000-0000-0000-0000000000e1', 200, 'test', 'h1', 'wd-t-hold1');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e2', 100, 'wd-t-top2', 'test', 'b');

-- 3) Kapalıyken talep açılamaz (modül kapalı başlar)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.withdraw_info() ->> 'enabled')::boolean = false;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0001');
    raise exception 'kapalıyken talep açıldı'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = to_jsonb(true) where key = 'wallet.withdraw_enabled';
update core.settings set value = to_jsonb(true) where key = 'wallet.withdraw_iban_enabled';   -- 0063: IBAN yolu varsayılan kapalı

-- 4) Doğrulamalar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.withdraw_info() ->> 'withdrawable')::numeric = 800, 'çekilebilir tutar yanlış (bloke düşülmeli)';
  begin perform api.request_withdrawal(50, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0002'); raise exception 'en az tutar altı kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841327', 'Ahmet Yılmaz', 'anahtar-0003'); raise exception 'bozuk IBAN kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841326', 'Ah', 'anahtar-0004'); raise exception 'kısa ad kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'a'); raise exception 'kısa anahtar kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.request_withdrawal(900, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0005'); raise exception 'bloke para çekildi'; exception when check_violation then null; end;
end $$;
reset role;

-- 5) Bekleme süresi: yeni yüklenen para çekilemez
update core.settings set value = to_jsonb(24) where key = 'wallet.withdraw_wait_hours';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.withdraw_info() ->> 'withdrawable')::numeric = 0;
  begin perform api.request_withdrawal(300, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0006'); raise exception 'bekleme süresi atlandı'; exception when check_violation then null; end;
end $$;
reset role;
update core.settings set value = to_jsonb(0) where key = 'wallet.withdraw_wait_hours';

-- 6) Talep 1 (ücret 0): 300 TL; tekrar gelen istek aynı kaydı verir
create temp table w (n int primary key, id uuid); grant all on w to authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r jsonb; r2 jsonb; begin
  r := api.request_withdrawal(300, 'tr33 0006 1005 1978 6457 8413 26', 'AHMET YILMAZ', 'anahtar-0010');
  insert into w values (1, (r ->> 'id')::uuid);
  assert r ->> 'code' like 'IAD-______' and (r ->> 'repeat')::boolean = false;
  r2 := api.request_withdrawal(300, 'TR330006100519786457841326', 'AHMET YILMAZ', 'anahtar-0010');
  assert r2 ->> 'id' = r ->> 'id' and (r2 ->> 'repeat')::boolean, 'çift tıklama ikinci kayıt açtı';
  assert (select count(*) from finance.withdrawals) = 1;
end $$;
reset role;
do $$ begin
  -- cüzdan 1000 - 200 bloke - 300 iade bekliyor
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000e1') = 500;
  assert (select held from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000e1') = 200;
  assert (select sum(amount) from finance.postings where account_id = finance.system_account('payout_pending')) = 300;
  assert (select name_match from finance.withdrawals) = true, 'ad eşleşmesi işaretlenmedi';
  assert (select iban_last4 from finance.withdrawals) = '1326';
  assert not exists (select 1 from finance.withdrawals where iban_enc::text like '%330006100519786457841326%'), 'IBAN düz yazı saklanmış';
  assert not exists (select 1 from finance.reconcile()), 'tutarlılık bozuk';
end $$;

-- 7) Başka üye kendi isteğiyle farklı ad yazarsa uyarı işareti
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ declare r jsonb; begin
  r := api.request_withdrawal(100, 'TR330006100519786457841326', 'Başka Kişi', 'anahtar-0020');
  insert into w values (9, (r ->> 'id')::uuid);
  assert (select name_match from finance.withdrawals where id = (r ->> 'id')::uuid) = false;
  begin perform api.cancel_withdrawal((select id from w where n = 1)); raise exception 'başkasının talebini iptal etti';
  exception when no_data_found then null; end;
  assert jsonb_array_length(api.my_withdrawals()) = 1, 'başkasının kaydı göründü';
end $$;
reset role;

-- 8) Aylık sınır (2) ve ücret (5 TL)
update core.settings set value = to_jsonb(2) where key = 'wallet.withdraw_monthly_limit';
update core.settings set value = to_jsonb(5) where key = 'wallet.withdraw_fee';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r jsonb; begin
  begin perform api.request_withdrawal(5, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0030'); raise exception 'ücrete eşit tutar kabul';
  exception when invalid_parameter_value then null; end;
  r := api.request_withdrawal(100, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0031');
  insert into w values (2, (r ->> 'id')::uuid);
  assert (select fee from finance.withdrawals where id = (r ->> 'id')::uuid) = 5 and (select net from finance.withdrawals where id = (r ->> 'id')::uuid) = 95;
  assert (api.withdraw_info() ->> 'month_used')::int = 2;
  begin perform api.request_withdrawal(100, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0032'); raise exception 'aylık sınır aşıldı';
  exception when check_violation then null; end;
end $$;
reset role;
update core.settings set value = to_jsonb(5) where key = 'wallet.withdraw_monthly_limit';

-- 9) Yetkiler: üye ve genel rol yönetici ekranına giremez; izleyici yalnızca görür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.admin_withdrawals(); raise exception 'üye iade listesini gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  begin perform api.admin_withdrawals(); raise exception 'genel rol listeyi gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare v jsonb; begin
  v := api.admin_withdrawals('requested');
  assert (v -> 'counts' ->> 'requested')::int = 3 and jsonb_array_length(v -> 'items') = 3;
  assert (v -> 'items' -> 0 ->> 'can_pay')::boolean = false and (v -> 'items' -> 0 ->> 'can_iban')::boolean = false;
  assert v -> 'items' -> 0 ->> 'code' = (select code from finance.withdrawals order by requested_at limit 1), 'bekleyenlerde en eski önde olmalı';
  begin perform api.admin_withdraw_reveal_iban((select id from w where n = 1), 'bakmak istiyorum'); raise exception 'izleyici IBAN gördü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_withdraw_reject((select id from w where n = 1), 'gerekçe yazdım'); raise exception 'izleyici reddetti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_withdraw_pay((select id from w where n = 1), null, 'x/y.pdf', 'y.pdf', 1); raise exception 'izleyici ödedi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 10) Finans: IBAN gösterme (gerekçe şart, kayıt var, IBAN kayda yazılmaz)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare v jsonb; begin
  begin perform api.admin_withdraw_reveal_iban((select id from w where n = 1), 'ab'); raise exception 'kısa gerekçe kabul'; exception when invalid_parameter_value then null; end;
  v := api.admin_withdraw_reveal_iban((select id from w where n = 1), 'Havale için gerekli');
  assert v ->> 'iban' = 'TR330006100519786457841326' and (v ->> 'name_match')::boolean;
end $$;
reset role;
do $$ begin
  assert exists (select 1 from core.audit_log where action = 'finance.withdraw.iban_viewed');
  assert not exists (select 1 from core.audit_log where new_value::text like '%330006100519786457841326%'), 'IBAN denetim kaydına yazılmış';
end $$;

-- 11) Ödeme: dekont şart, klasör kuralı, dosya gerçekten var olmalı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare w1 uuid := (select id from w where n = 1); begin
  assert finance._can_upload_withdraw_receipt(w1::text), 'finans dekont yükleyemiyor';
  assert not finance._can_upload_withdraw_receipt('bozuk');
  begin perform api.admin_withdraw_pay(w1, null, null, null, null); raise exception 'dekontsuz ödendi'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_withdraw_pay(w1, null, 'baska/' || w1::text || '.pdf', 'd.pdf', 10); raise exception 'yanlış klasör'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_withdraw_pay(w1, null, w1::text || '/yok.pdf', 'yok.pdf', 10); raise exception 'olmayan dosya'; exception when no_data_found then null; end;
end $$;
reset role;
insert into storage.objects (bucket_id, name) select 'finance-receipts', id::text || '/iade-1.pdf' from w where n = 1;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare w1 uuid := (select id from w where n = 1); begin
  perform api.admin_withdraw_pay(w1, 'Havale yapıldı', w1::text || '/iade-1.pdf', 'iade-1.pdf', 1234);
  perform api.admin_withdraw_pay(w1, 'tekrar', w1::text || '/iade-1.pdf', 'iade-1.pdf', 1234);   -- ikinci çağrı zararsız
  assert (select status from finance.withdrawals where id = w1) = 'paid';
  assert not finance._can_upload_withdraw_receipt(w1::text), 'ödenmişe dekont yüklenebiliyor';
  assert finance._can_read_withdraw_receipt(w1::text);
  assert (api.admin_withdraw_receipt(w1) ->> 'name') = 'iade-1.pdf';
  begin perform api.admin_withdraw_reject(w1, 'ödenmişi reddet'); raise exception 'ödenmiş reddedildi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  begin perform api.cancel_withdrawal((select id from w where n = 1)); raise exception 'ödenmiş iptal edildi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select sum(amount) from finance.postings where account_id = finance.system_account('payout_pending')) = 100 + 100 - 0, 'iade bekleyen (talep 2 ve diğer üyenin talebi) yanlış';
  assert (select sum(amount) from finance.postings where account_id = finance.system_account('provider_clearing')) = 300 - 1000 - 100, 'sağlayıcı geçiş hesabı yanlış';
  assert not exists (select 1 from finance.reconcile());
end $$;

-- 12) Reddet: gerekçe şart, para geri döner; ücretli talepte ücret şirkete geçmez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare w2 uuid := (select id from w where n = 2); begin
  begin perform api.admin_withdraw_reject(w2, 'kısa'); raise exception 'kısa gerekçe kabul'; exception when invalid_parameter_value then null; end;
  perform api.admin_withdraw_reject(w2, 'IBAN sahibi adı uyuşmuyor');
  perform api.admin_withdraw_reject(w2, 'IBAN sahibi adı uyuşmuyor');   -- zararsız tekrar
  assert (select status from finance.withdrawals where id = w2) = 'rejected';
end $$;
reset role;
do $$ begin
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000e1') = 500 + 100 - 100 + 100 - 100 + 0, 'ret sonrası bakiye yanlış';
  assert coalesce((select sum(amount) from finance.postings p join finance.journals j on j.id = p.journal_id
                    where j.type like 'withdraw%' and p.account_id = finance.system_account('company_revenue')), 0) = 0, 'reddedilen iade gelire geçti';
end $$;

-- 13) Ücretli ödeme: ücret şirket gelirine, net sağlayıcı geçişine
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r jsonb; begin
  r := api.request_withdrawal(100, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0040');
  insert into w values (3, (r ->> 'id')::uuid);
end $$;
reset role;
insert into storage.objects (bucket_id, name) select 'finance-receipts', id::text || '/iade-3.pdf' from w where n = 3;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');   -- süper yönetici
do $$ declare w3 uuid := (select id from w where n = 3); begin
  perform api.admin_withdraw_pay(w3, null, w3::text || '/iade-3.pdf', 'iade-3.pdf', 99);
end $$;
reset role;
do $$ begin
  assert (select sum(amount) from finance.postings p join finance.journals j on j.id = p.journal_id
           where j.type = 'withdraw_paid' and p.account_id = finance.system_account('company_revenue')) = 5, 'iade ücreti gelire geçmedi';
  assert (select count(*) from finance.journals where type = 'withdraw_paid') = 2;
  assert not exists (select 1 from finance.reconcile());
end $$;

-- 14) Üye vazgeçer
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ declare r jsonb; v_id uuid; v_before numeric; begin
  r := api.request_withdrawal(120, 'TR330006100519786457841326', 'Ahmet Yılmaz', 'anahtar-0050');
  v_id := (r ->> 'id')::uuid;
  v_before := (api.withdraw_info() ->> 'withdrawable')::numeric;
  perform api.cancel_withdrawal(v_id);
  perform api.cancel_withdrawal(v_id);   -- tekrar zararsız
  assert (api.withdraw_info() ->> 'withdrawable')::numeric = v_before + 120, 'iptalde para geri gelmedi';
  assert (select status from finance.withdrawals where id = v_id) = 'cancelled';
  -- Üyenin listesi: IBAN yok, yalnızca son 4 hane
  assert not (api.my_withdrawals()::text ~ 'TR3300'), 'liste IBAN sızdırdı';
  assert jsonb_array_length(api.my_withdrawals()) = 4;
  -- Cüzdan hareketleri yeni türleri gösterir
  assert exists (select 1 from api.wallet_movements() where type = 'withdraw_request');
  assert exists (select 1 from api.wallet_movements() where type = 'withdraw_return');
end $$;
reset role;

-- 15) Bildirimler ve denetim kayıtları
do $$ begin
  assert (select count(*) from core.notifications where user_id = '00000000-0000-0000-0000-0000000000e1' and kind = 'withdraw') >= 4;
  assert exists (select 1 from core.audit_log where action = 'finance.withdraw.requested');
  assert exists (select 1 from core.audit_log where action = 'finance.withdraw.paid');
  assert exists (select 1 from core.audit_log where action = 'finance.withdraw.rejected');
  assert exists (select 1 from core.audit_log where action = 'finance.withdraw.cancelled');
end $$;

-- 16) Kayıtlar silinmez, sonuçlanmış kayıt ve tutar değişmez
do $$ begin
  begin delete from finance.withdrawals; raise exception 'silindi'; exception when insufficient_privilege then null; end;
  begin update finance.withdrawals set status = 'requested' where status = 'paid'; raise exception 'ödenmiş değişti'; exception when insufficient_privilege then null; end;
  begin update finance.withdrawals set amount = 1 where status = 'requested'; raise exception 'tutar değişti'; exception when insufficient_privilege then null; end;
end $$;

-- 17) Tutarlılık bozulursa yakalanır
do $$ declare n int; begin
  perform finance._post('adjustment', 'bozma', 'wd-t-bozma', 'test', 'x', null,
    jsonb_build_array(
      jsonb_build_object('account', finance.system_account('payout_pending'), 'bucket', 'available', 'amount', 7),
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', -7)));
  select count(*) into n from finance.reconcile() where problem = 'iade_bekleyen_uyusmuyor';
  assert n = 1, 'iade bekleyen uyuşmazlığı yakalanmadı';
end $$;

-- 18) Yetki tabloları
drop policy t45_all on finance.withdrawals;
revoke select on finance.withdrawals from authenticated;
do $$ begin
  assert not has_function_privilege('anon', 'api.request_withdrawal(numeric,text,text,text)', 'execute');
  assert has_function_privilege('authenticated', 'api.request_withdrawal(numeric,text,text,text)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_withdraw_pay(uuid,text,text,text,integer)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_withdrawals(text,text,integer,integer)', 'execute');
  assert not has_function_privilege('authenticated', 'finance._withdrawable(uuid)', 'execute');
  assert not has_function_privilege('authenticated', 'core._iban_valid(text)', 'execute');
  assert not has_table_privilege('authenticated', 'finance.withdrawals', 'select');
  assert not has_table_privilege('anon', 'finance.withdrawals', 'select');
  assert (select relrowsecurity from pg_class where oid = 'finance.withdrawals'::regclass);
end $$;

\echo TÜM DENEMELER GEÇTİ (0045)
rollback;
