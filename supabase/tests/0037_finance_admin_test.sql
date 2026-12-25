-- 0037 Finans yönetimi denemeleri (0001-0037 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b1','req@t'), ('00000000-0000-0000-0000-0000000000b2','super@t'),
  ('00000000-0000-0000-0000-0000000000b3','ceoist@t'), ('00000000-0000-0000-0000-0000000000b4','ceoank@t'),
  ('00000000-0000-0000-0000-0000000000b5','fin@t'), ('00000000-0000-0000-0000-0000000000b6','finist@t'),
  ('00000000-0000-0000-0000-0000000000b7','genel@t');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000b1','Süper', true), ('10000000-0000-0000-0000-0000000000b2','CEO', false),
  ('10000000-0000-0000-0000-0000000000b3','Finans', false), ('10000000-0000-0000-0000-0000000000b4','Genel', false);
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000b2','sup','10000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000b3','ceoist','10000000-0000-0000-0000-0000000000b2'),
  ('00000000-0000-0000-0000-0000000000b4','ceoank','10000000-0000-0000-0000-0000000000b2'),
  ('00000000-0000-0000-0000-0000000000b5','fin','10000000-0000-0000-0000-0000000000b3'),
  ('00000000-0000-0000-0000-0000000000b6','finist','10000000-0000-0000-0000-0000000000b3'),
  ('00000000-0000-0000-0000-0000000000b7','genel','10000000-0000-0000-0000-0000000000b4');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Katalog: kodda geçen her eylem anahtarı listede, eski anahtarlar yok
do $$ declare k text; begin
  for k in select distinct m[1] from pg_proc p, regexp_matches(p.prosrc, 'has_action(?:_any)?\(''([a-z_.]+)''', 'g') m where p.prosrc ~ 'has_action' loop
    assert exists (select 1 from core.permission_actions where key = k), 'listede olmayan eylem: ' || k;
  end loop;
  assert (select count(*) from core.permission_actions) = 33;
  assert not exists (select 1 from core.permission_actions where key like 'expertise.guarantee.%');
  assert (select count(*) from core.permission_actions where area = 'finance') = 9;
  -- finans alanında kalan eski has_permission yok
  assert not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'api' and p.prosrc like '%has_permission(''finance''%'), 'eski finans yetki satırı kalmış';
end $$;

-- 2) Roller (süper kurar)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ declare r uuid; begin
  r := api.admin_save_role_v2('10000000-0000-0000-0000-0000000000b2', 'CEO', null, '{"expertise":"view"}'::jsonb,
        array['expertise.request.approve','expertise.finance.view','expertise.receipt.request','expertise.receipt.download']);
  r := api.admin_save_role_v2('10000000-0000-0000-0000-0000000000b3', 'Finans', null, '{}'::jsonb,
        array['finance.report.view','finance.report.export','finance.guarantee.list','finance.guarantee.received','finance.guarantee.refund_done',
              'finance.guarantee.reveal_iban','finance.receipt.upload','finance.audit.view']);
  assert (select level::text from core.admin_role_permissions where role_id = '10000000-0000-0000-0000-0000000000b3' and area = 'finance') = 'edit';
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000b3', 'selected', array[34]::smallint[], true);
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000b4', 'selected', array[6]::smallint[], true);
  perform api.admin_set_staff_scope('00000000-0000-0000-0000-0000000000b6', 'selected', array[34]::smallint[], false);
end $$;
reset role;

-- 3) Talepler ve gerçek defter kayıtları
insert into expertise.dealers (kind, name, city_id, address, phone, contact_name) values ('franchise', 'Bayi IST', 34, 'adres', '+902161234567', 'K');
create temp table ids (name text primary key, id uuid); grant all on ids to authenticated;
create or replace function pg_temp.mk(p_city smallint, p_code text) returns uuid language plpgsql as $f$
declare v_id uuid; v_j uuid;
begin
  perform finance.credit_wallet('00000000-0000-0000-0000-0000000000b1', 500, 'top-' || p_code, 'test', p_code);
  v_id := gen_random_uuid();
  v_j := finance.charge('00000000-0000-0000-0000-0000000000b1', 100, 'expertise_fee', 'fee-' || p_code, 'expertise_request', v_id::text, 'Ekspertiz');
  perform set_config('session_replication_role', 'replica', true);
  insert into expertise.requests (id, code, requester_id, status, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
      fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone, delivery_mode, model_year, km)
  values (v_id, p_code, '00000000-0000-0000-0000-0000000000b1', 'pending_approval', (select id from expertise.packages where is_default), 'Standart',
      (select id from expertise.dealers where name = 'Bayi IST'), 'franchise', 'flat', 100, 100, v_j, p_city, 'Adres', '34ABC123', 'Sahip', '05320000000', 'valet', 2018, 85000);
  insert into expertise.guarantees (request_id, token, amount) values (v_id, 'tok-' || p_code, 100);
  perform set_config('session_replication_role', 'origin', true);
  return v_id;
end $f$;
grant select on expertise.guarantees, finance.receipts, finance.receipt_files, core.audit_log, expertise.requests to authenticated;  -- yalnızca denetim soruları için, 12. adımda geri alınır
create policy t37_expertise_guarantees on expertise.guarantees for select to authenticated using (true);
create policy t37_finance_receipts on finance.receipts for select to authenticated using (true);
create policy t37_finance_receipt_files on finance.receipt_files for select to authenticated using (true);
create policy t37_core_audit_log on core.audit_log for select to authenticated using (true);
create policy t37_expertise_requests on expertise.requests for select to authenticated using (true);
insert into ids values ('ist', pg_temp.mk(34::smallint, 'EKS-T00001')), ('ank', pg_temp.mk(6::smallint, 'EKS-T00002'));

-- 4) Güvence yatırıldı: yalnızca finans eylemi, il kuralı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');   -- İstanbul CEO
do $$ begin
  begin perform api.admin_set_guarantee_received((select id from ids where name='ist'), true, null);
    raise exception 'CEO güvence işaretledi'; exception when insufficient_privilege then null; end;
  begin perform api.finance_guarantees(); raise exception 'CEO finans sekmesini gördü'; exception when insufficient_privilege then null; end;
  begin perform api.finance_daily_report(current_date, current_date); raise exception 'CEO günlük raporu gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6');   -- Finans, yalnızca İstanbul
do $$ begin
  begin perform api.admin_set_guarantee_received((select id from ids where name='ank'), true, null);
    raise exception 'başka ilde işaretledi'; exception when insufficient_privilege then null; end;
  perform api.admin_set_guarantee_received((select id from ids where name='ist'), true, 'Dekont 1');
  assert (select status from expertise.guarantees where request_id = (select id from ids where name='ist')) = 'received';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');   -- Finans, tüm iller
do $$ begin perform api.admin_set_guarantee_received((select id from ids where name='ank'), true, null); end $$;
reset role;

-- 5) CEO dekont ister (yalnızca kendi ilinde, tekrar isteği yeni kayıt açmaz)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');   -- Ankara CEO
do $$ begin
  begin perform api.request_guarantee_receipt((select id from ids where name='ist'), 'guarantee_in', 'lütfen');
    raise exception 'başka ilin dekontunu istedi'; exception when insufficient_privilege then null; end;
  begin perform api.request_guarantee_receipt((select id from ids where name='ank'), 'guarantee_refund', null);
    raise exception 'iade bekleyen olmayan talepte iade dekontu istedi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');   -- İstanbul CEO
do $$ declare a uuid; b uuid; begin
  a := api.request_guarantee_receipt((select id from ids where name='ist'), 'guarantee_in', 'Lütfen yükleyin');
  b := api.request_guarantee_receipt((select id from ids where name='ist'), 'guarantee_in', null);
  assert a = b, 'aynı talep iki kayıt açtı';
  assert (select count(*) from finance.receipts) = 1;
  assert api.get_guarantee_receipt_state((select id from ids where name='ist')) -> 'in' ->> 'status' = 'requested';
  begin perform api.get_receipt_file((select id from ids where name='ist'), 'guarantee_in'); raise exception 'yüklenmemiş dekont verildi';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 6) Finans: bekleyen taleplerde görür, yükler (il kuralı), CEO indirir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6');
do $$ declare v jsonb; rid uuid := (select id from ids where name='ist'); begin
  v := api.finance_guarantees('receipt_requested', null, null, 25, 0);
  assert (v -> 'counts' ->> 'receipt_requested')::int = 1 and jsonb_array_length(v -> 'items') = 1;
  assert (v -> 'items' -> 0 ->> 'code') = 'EKS-T00001';
  assert (api.finance_guarantees('all', null, null, 25, 0) ->> 'total')::int = 1, 'yalnızca kendi ilini görür';
  begin perform api.finance_attach_receipt(rid, 'guarantee_in', rid::text || '/yok.pdf', 'yok.pdf'); raise exception 'olmayan dosya kabul edildi';
  exception when no_data_found then null; end;
  begin perform api.finance_attach_receipt(rid, 'guarantee_in', 'baska/' || rid::text || '.pdf', 'x.pdf'); raise exception 'yanlış klasör kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.finance_attach_receipt(rid, 'guarantee_refund', rid::text || '/a.pdf', 'a.pdf'); raise exception 'iade yokken iade dekontu';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
insert into storage.objects (bucket_id, name) select 'finance-receipts', id::text || '/guarantee_in-1.pdf' from ids where name='ist';
insert into storage.objects (bucket_id, name) select 'finance-receipts', id::text || '/guarantee_in-2.pdf' from ids where name='ank';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6');
do $$ declare rid uuid := (select id from ids where name='ist'); aid uuid := (select id from ids where name='ank'); begin
  perform api.finance_attach_receipt(rid, 'guarantee_in', rid::text || '/guarantee_in-1.pdf', 'dekont.pdf', 1234, 'ok');
  begin perform api.finance_attach_receipt(aid, 'guarantee_in', aid::text || '/guarantee_in-2.pdf', 'a.pdf'); raise exception 'başka ilde yükledi';
  exception when insufficient_privilege then null; end;
  assert (select status from finance.receipts where request_id = rid and kind='guarantee_in') = 'uploaded';
  assert (select count(*) from finance.receipt_files) = 1;
  assert (api.finance_guarantees('receipt_requested') -> 'counts' ->> 'receipt_requested')::int = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');   -- CEO indirir ve kayda geçer
do $$ declare f jsonb; begin
  f := api.get_receipt_file((select id from ids where name='ist'), 'guarantee_in');
  assert f ->> 'name' = 'dekont.pdf';
  assert exists (select 1 from core.audit_log where action = 'finance.receipt.downloaded' and entity_id = (select id::text from ids where name='ist'));
end $$;
reset role;
-- Ankara CEO başka ilin dekontunu indiremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');
do $$ begin
  begin perform api.get_receipt_file((select id from ids where name='ist'), 'guarantee_in'); raise exception 'başka il dekontu indirildi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
-- dosya kayıtları değiştirilemez
do $$ begin
  begin update finance.receipt_files set file_name = 'x'; raise exception 'dekont dosyası değişti'; exception when others then
    if sqlerrm = 'dekont dosyası değişti' then raise; end if; end;
  begin delete from finance.receipt_files; raise exception 'dekont dosyası silindi'; exception when others then
    if sqlerrm = 'dekont dosyası silindi' then raise; end if; end;
end $$;

-- 7) Reddetme: gerekçe zorunlu, yalnızca bekleyen
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');
do $$ begin perform api.request_guarantee_receipt((select id from ids where name='ank'), 'guarantee_in', null); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ declare rc uuid := (select r.id from finance.receipts r join ids i on i.id = r.request_id where i.name = 'ank'); begin
  begin perform api.finance_decline_receipt(rc, 'kısa'); raise exception 'kısa gerekçe'; exception when invalid_parameter_value then null; end;
  perform api.finance_decline_receipt(rc, 'Henüz hesaba geçmedi');
  assert (select status from finance.receipts where id = rc) = 'declined';
  begin perform api.finance_decline_receipt(rc, 'tekrar reddet'); raise exception 'reddedilen yeniden reddedildi'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
-- CEO reddedilen talebi yeniden isteyebilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');
do $$ begin
  perform api.request_guarantee_receipt((select id from ids where name='ank'), 'guarantee_in', 'tekrar');
  assert (select status from finance.receipts r join ids i on i.id = r.request_id where i.name = 'ank') = 'requested';
end $$;
reset role;

-- 8) Günlük rapor: defter geliri + güvence ayrı, emanet bakiyesi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ declare v jsonb; t jsonb; begin
  v := api.finance_daily_report(current_date - 1, current_date + 1);
  t := v -> 'totals';
  assert (t ->> 'expertise_fee')::numeric = 200, 'ekspertiz ücreti 200 olmalı: ' || (t ->> 'expertise_fee');
  assert (t ->> 'ledger_net')::numeric = 200;
  assert (t ->> 'g_received')::numeric = 200 and (t ->> 'g_received_n')::int = 2;
  assert (t ->> 'total_net')::numeric = 200, 'güvence gelire karışmamalı';
  assert (t ->> 'topup_amount')::numeric = 1000;
  assert (v -> 'balances' ->> 'guarantee_escrow')::numeric = 200;
  assert (v -> 'balances' ->> 'reconcile_problems')::int = 0;
  assert jsonb_array_length(v -> 'days') = 3;
  assert jsonb_array_length(v -> 'by_city') = 2;
  begin perform api.finance_daily_report(current_date - 200, current_date); raise exception '93 günden uzun'; exception when invalid_parameter_value then null; end;
  v := api.finance_journals(current_date, current_date, 'expertise_fee', 'EKS-T00001');
  assert (v ->> 'total')::int = 1 and (v -> 'items' -> 0 ->> 'code') = 'EKS-T00001';
  perform api.finance_log_export('daily', current_date, current_date, 3);
  assert exists (select 1 from core.audit_log where action = 'finance.report.exported');
end $$;
reset role;

-- 9) Güvence iadesi → iade dekontu, tutarlılık
update expertise.guarantees set status = 'refund_due' where request_id = (select id from ids where name='ist');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ begin perform api.request_guarantee_receipt((select id from ids where name='ist'), 'guarantee_refund', 'iade dekontu'); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b6');
do $$ declare v jsonb; begin
  v := api.finance_guarantees('refund_due');
  assert (v -> 'counts' ->> 'refund_due')::int = 1;
  perform api.admin_guarantee_refund_done((select id from ids where name='ist'), 'gönderildi');
  assert (select status from expertise.guarantees where request_id = (select id from ids where name='ist')) = 'refunded';
end $$;
reset role;

-- 10) CEO raporu: yalnızca kendi ili
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare v jsonb; begin
  v := api.expertise_finance_report(current_date - 1, current_date + 1);
  assert (v -> 'totals' ->> 'fee')::numeric = 100, 'İstanbul CEO yalnız 100 görmeli: ' || (v -> 'totals' ->> 'fee');
  assert (v ->> 'total')::int = 1 and (v -> 'items' -> 0 ->> 'code') = 'EKS-T00001';
  assert (v -> 'items' -> 0 -> 'receipt_in' ->> 'status') = 'uploaded';
  assert (v -> 'items' -> 0 ->> 'can_download')::boolean;
  assert (v -> 'totals' ->> 'g_refunded')::numeric = 100;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b7');   -- yetkisiz
do $$ begin
  begin perform api.expertise_finance_report(current_date, current_date); raise exception 'yetkisiz CEO raporu'; exception when insufficient_privilege then null; end;
  begin perform api.finance_log_export('daily', current_date, current_date); raise exception 'yetkisiz indirme'; exception when insufficient_privilege then null; end;
  begin perform api.admin_audit_search(); raise exception 'yetkisiz denetim'; exception when insufficient_privilege then null; end;
  begin perform api.finance_reconcile(); raise exception 'yetkisiz tutarlılık'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 11) Denetim: finans elemanı yalnız finans kayıtlarını görür; süzgeçler çalışır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b5');
do $$ declare v jsonb; begin
  v := api.admin_audit_search(200);
  assert jsonb_array_length(v) > 0;
  assert not exists (select 1 from jsonb_array_elements(v) x where (x ->> 'action') not like 'finance.%' and (x ->> 'action') not like 'expertise.guarantee%' and (x ->> 'action') not like 'wallet.%'),
         'finans elemanı finans dışı kayıt gördü';
  v := api.admin_audit_search(50, null, 'finance.receipt');
  assert not exists (select 1 from jsonb_array_elements(v) x where (x ->> 'action') not like 'finance.receipt%');
  v := api.admin_audit_search(50, null, null, null, null, null, 'EKS-T00001');
  assert jsonb_array_length(v) > 0, 'talep koduyla arama sonuç vermedi';
  assert exists (select 1 from jsonb_array_elements(v) x where x ->> 'code' = 'EKS-T00001');
  v := api.admin_audit_search(50, null, null, '00000000-0000-0000-0000-0000000000b4');
  assert not exists (select 1 from jsonb_array_elements(v) x where (x ->> 'actor_id') <> '00000000-0000-0000-0000-0000000000b4');
  assert jsonb_array_length(api.admin_audit_actors()) = 6;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');   -- süper her şeyi görür
do $$ begin assert jsonb_array_length(api.admin_audit_search(200)) > 0; end $$;
reset role;

-- 12) Anon hiçbirine erişemez
drop policy t37_expertise_guarantees on expertise.guarantees;
drop policy t37_finance_receipts on finance.receipts;
drop policy t37_finance_receipt_files on finance.receipt_files;
drop policy t37_core_audit_log on core.audit_log;
drop policy t37_expertise_requests on expertise.requests;
revoke select on expertise.guarantees, finance.receipts, finance.receipt_files, core.audit_log, expertise.requests from authenticated;
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'api' and p.proname in ('request_guarantee_receipt','get_guarantee_receipt_state','get_receipt_file','finance_attach_receipt',
              'finance_decline_receipt','finance_guarantees','finance_daily_report','finance_journals','finance_log_export','expertise_finance_report',
              'admin_audit_search','admin_audit_actors') loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon erişebiliyor: ' || f;
    assert has_function_privilege('authenticated', f, 'execute'), 'authenticated erişemiyor: ' || f;
  end loop;
  assert not has_table_privilege('authenticated', 'finance.receipts', 'select');
  assert not has_table_privilege('authenticated', 'finance.receipt_files', 'select');
  assert (select relrowsecurity from pg_class where oid = 'finance.receipts'::regclass);
  assert (select relrowsecurity from pg_class where oid = 'finance.receipt_files'::regclass);
  assert (select public from storage.buckets where id = 'finance-receipts') = false;
end $$;

rollback;
\echo 0037 testleri tamam
