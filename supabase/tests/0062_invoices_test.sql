-- 0062 Fatura denemeleri (0001-0062 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','uye@t'), ('00000000-0000-0000-0000-0000000000e2','kurumsal@t'),
  ('00000000-0000-0000-0000-0000000000e3','super@t'), ('00000000-0000-0000-0000-0000000000e4','finans@t'),
  ('00000000-0000-0000-0000-0000000000e5','izleyici@t');
update core.profiles set full_name = 'Ahmet Yılmaz' where id = '00000000-0000-0000-0000-0000000000e1';
update core.profiles set full_name = 'Firma Yetkilisi' where id = '00000000-0000-0000-0000-0000000000e2';
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper', true), ('10000000-0000-0000-0000-0000000000e2','Finans', false),
  ('10000000-0000-0000-0000-0000000000e3','İzleyici', false);
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000e2','finance.invoice.list'), ('10000000-0000-0000-0000-0000000000e2','finance.invoice.retry'),
  ('10000000-0000-0000-0000-0000000000e2','finance.invoice.cancel'), ('10000000-0000-0000-0000-0000000000e2','finance.invoice.settings'),
  ('10000000-0000-0000-0000-0000000000e3','finance.invoice.list');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000e3','supe','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e4','finanse','10000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-0000000000e5','izleyicie','10000000-0000-0000-0000-0000000000e3');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Fatura tetikleyicisi işlem sonunda çalışır (ertelenmiş); denemede aynı işlemde elle tetiklenir
\set flush 'set constraints finance.journals_invoice_trg immediate; set constraints finance.journals_invoice_trg deferred;'

-- 1) Katalog, ayarlar
do $$ begin
  assert (select count(*) from core.permission_actions where key like 'finance.invoice.%') = 4;
  assert (select value from core.settings where key = 'invoice.enabled') = 'false'::jsonb, 'fatura kapalı başlamalı';
  assert (select value from core.settings where key = 'invoice.provider') = '"none"'::jsonb;
  assert (select is_public from core.settings where key = 'invoice.enabled') = false;
end $$;

-- 2) Kapalıyken kalem açılmaz
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e1', 1000, 'inv-t-top1', 'test', 'a');
select finance.charge('00000000-0000-0000-0000-0000000000e1', 120, 'listing_fee', 'inv-t-fee0', 'listing', 'l0', 'Kapalıyken ilan ücreti');
:flush
do $$ begin assert (select count(*) from finance.invoices) = 0, 'kapalıyken fatura kalemi açıldı'; end $$;

-- 3) Açılınca: bilgi yok -> "bilgi bekliyor" + bildirim, hizmet durmaz
update core.settings set value = 'true'::jsonb where key = 'invoice.enabled';
select finance.charge('00000000-0000-0000-0000-0000000000e1', 120, 'listing_fee', 'inv-t-fee1', 'listing', 'l1', 'Açık artırma ilan ücreti');
:flush
do $$ declare i finance.invoices; begin
  select * into i from finance.invoices;
  assert i.status = 'info_needed', 'bilgi yokken durum yanlış: ' || i.status;
  assert i.total_amount = 120 and i.net_amount = 100.00 and i.vat_amount = 20.00, 'KDV hesabı yanlış (120 dahil %20 -> 100+20)';
  assert i.item_kind = 'listing' and not i.is_credit_note;
  assert (select count(*) from core.notifications where user_id = i.user_id and kind = 'invoice') = 1, 'bilgi bildirimi yok';
end $$;

-- 4) Üye bilgi girer: doğrulamalar
do $$ begin assert core.valid_tc('10000000146'), 'test T.C. geçerli olmalı'; end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert (api.my_invoice_profile() ->> 'exists')::boolean = false;
  assert (api.my_invoices() ->> 'needs_info')::boolean = true;
  begin perform api.save_invoice_profile('individual', 'Ahmet Yılmaz', '12345678901', null, null, 'Atatürk Mah. 1. Sok. No 5 Kadıköy'); raise exception 'bozuk T.C. kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.save_invoice_profile('individual', 'Ah', '10000000146', null, null, 'Atatürk Mah. 1. Sok. No 5 Kadıköy'); raise exception 'kısa ad kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.save_invoice_profile('individual', 'Ahmet Yılmaz', '10000000146', null, null, 'kısa'); raise exception 'kısa adres kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.save_invoice_profile('corporate', 'Firma AŞ', null, 'Kadıköy', '123', 'Atatürk Mah. 1. Sok. No 5 Kadıköy'); raise exception 'kısa vergi no kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.invoice_claim(5); raise exception 'üye sunucu işlevini çağırdı'; exception when insufficient_privilege then null; end;
end $$;
do $$ declare r jsonb; begin
  r := api.save_invoice_profile('individual', 'Ahmet Yılmaz', '10000000146', null, null, 'Atatürk Mah. 1. Sok. No 5 Kadıköy');
  assert (r ->> 'queued')::int = 1, 'bekleyen kalem kuyruğa girmedi';
  r := api.my_invoice_profile();
  assert r ->> 'tc_last4' = '0146' and not (r::text like '%10000000146%'), 'T.C. açık dönmemeli';
  assert (api.my_invoices() ->> 'needs_info')::boolean = false;
end $$;
reset role;
do $$ declare i finance.invoices; begin
  select * into i from finance.invoices;
  assert i.status = 'pending' and i.buyer_name = 'Ahmet Yılmaz' and i.buyer_kind = 'individual';
  assert i.buyer_tc_enc is not null and encode(i.buyer_tc_enc, 'escape') not like '%10000000146%', 'T.C. şifreli olmalı';
end $$;

-- 5) Bilgi varken yeni kalem doğrudan "bekliyor": premium + paket + ekspertiz
select finance.charge('00000000-0000-0000-0000-0000000000e1', 60, 'premium_fee', 'inv-t-fee2', 'listing', 'l1', 'Premium ilan ücreti');
:flush
select finance.charge('00000000-0000-0000-0000-0000000000e1', 240, 'expertise_fee', 'inv-t-fee3', 'expertise_request', 'r1', 'Ekspertiz hizmet bedeli');
:flush
do $$ begin
  assert (select count(*) from finance.invoices where status = 'pending') = 3;
  assert (select count(*) from finance.invoices where item_kind = 'premium' and total_amount = 60 and net_amount = 50) = 1;
end $$;

-- 6) Modül ücreti: bloke tahsil edilince yalnızca ücret kısmı faturalanır
do $$ declare h uuid; begin
  perform finance.place_hold('00000000-0000-0000-0000-0000000000e1', 300, 'auction', 'a1', 'inv-t-hold1');
  select id into h from finance.holds where ref_id = 'a1';
  perform finance.capture_hold(h, 60, 'inv-t-cap1');
end $$;
:flush
do $$ begin
  assert (select count(*) from finance.invoices where item_kind = 'module' and total_amount = 60) = 1, 'modül ücreti kalemi yok';
end $$;

-- 7) Sunucu işlevleri: sağlayıcı none iken kalem verilmez
reset role;
do $$ declare r jsonb; begin
  r := api.invoice_claim(10);
  assert r ->> 'provider' = 'none' and jsonb_array_length(r -> 'items') = 0, 'sağlayıcı yokken kalem verildi';
end $$;
reset role;
update core.settings set value = '"deneme"'::jsonb where key = 'invoice.provider';
do $$ declare r jsonb; it jsonb; begin
  r := api.invoice_claim(10);
  assert jsonb_array_length(r -> 'items') = 4, 'dört kalem beklenirdi';
  assert (r -> 'items' -> 0 -> 'buyer' ->> 'tc') = '10000000146', 'sunucuya T.C. çözülmüş gitmeli';
  for it in select * from jsonb_array_elements(r -> 'items') loop
    if it ->> 'kind' = 'listing' then
      perform api.invoice_mark((it ->> 'id')::uuid, true, 'ABC2026000001', 'https://fatura.example/1.pdf', 'ref-1', null);
    else
      perform api.invoice_mark((it ->> 'id')::uuid, false, null, null, null, 'Entegratör yanıt vermedi');
    end if;
  end loop;
  assert (select count(*) from finance.invoices where status = 'issued') = 1;
  assert (select count(*) from finance.invoices where status = 'failed') = 3;
  assert (select min(next_attempt_at) from finance.invoices where status = 'failed') > now();
  assert (api.invoice_claim(10) -> 'items') = '[]'::jsonb, 'bekleme süresi dolmadan tekrar verildi';
end $$;
reset role;

-- 8) Kesilmiş fatura değişmez, silinmez
do $$ begin
  begin update finance.invoices set total_amount = 1, net_amount = 1, vat_amount = 0 where status = 'issued'; raise exception 'kesilmiş fatura değişti';
  exception when insufficient_privilege then null; end;
  begin delete from finance.invoices; raise exception 'fatura silindi'; exception when insufficient_privilege then null; end;
end $$;

-- 9) İade: kesilmiş faturaya iade faturası, kesilmemişe iptal
do $$ declare j uuid; v_id uuid; begin
  select i.source_journal_id into j from finance.invoices i where status = 'issued';
  perform finance.refund(j, 20, 'inv-t-ref1', 'Kısmi iade');
end $$;
:flush
do $$ declare j uuid; begin
  assert (select count(*) from finance.invoices where is_credit_note and total_amount = 20 and original_invoice_id is not null) = 1, 'iade faturası açılmadı';
  select source_journal_id into j from finance.invoices where item_kind = 'premium';
  perform finance.refund(j, 60, 'inv-t-ref2', 'Tam iade');
end $$;
:flush
do $$ begin
  assert (select status from finance.invoices where item_kind = 'premium' and not is_credit_note) = 'cancelled', 'kesilmemiş fatura iptal olmalı';
  assert (select count(*) from finance.invoices where is_credit_note) = 1, 'tam iadede ayrıca iade faturası açılmamalı';
end $$;

-- 10) Yönetici yetkileri
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare r jsonb; begin
  r := api.admin_invoices('all', null, 25, 0);
  assert (r ->> 'total')::int = jsonb_array_length(r -> 'items') and (r -> 'counts' ->> 'issued')::int = 1;
  assert not (r::text like '%10000000146%'), 'yönetici listesinde T.C. görünmemeli';
  begin perform api.admin_invoice_retry(gen_random_uuid()); raise exception 'izleyici yeniden gönderdi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_invoice_cancel(gen_random_uuid(), 'gerekçe var'); raise exception 'izleyici iptal etti'; exception when insufficient_privilege then null; end;
  begin perform api.admin_invoice_set_settings('{"invoice.enabled": false}'::jsonb); raise exception 'izleyici ayar değiştirdi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
create temp table t_ids as select
  (select id from finance.invoices where status = 'failed' limit 1) as failed_id,
  (select id from finance.invoices where status = 'pending' limit 1) as pending_id,
  (select id from finance.invoices where status = 'issued' limit 1) as issued_id;
grant select on t_ids to authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare v_failed uuid; v_pending uuid; begin
  select failed_id into v_failed from t_ids;
  perform api.admin_invoice_retry(v_failed);
  select pending_id into v_pending from t_ids;
  begin perform api.admin_invoice_cancel(v_pending, 'kısa'); raise exception 'kısa gerekçe kabul'; exception when invalid_parameter_value then null; end;
  perform api.admin_invoice_cancel(v_pending, 'Hatalı kalem, elle iptal');
  begin perform api.admin_invoice_cancel((select issued_id from t_ids), 'kesilmiş olanı iptal'); raise exception 'kesilmiş iptal edildi'; exception when check_violation then null; end;
  perform api.admin_invoice_set_settings('{"invoice.vat_rate": 10}'::jsonb);
  assert (api.admin_invoice_settings() -> 'invoice.vat_rate') = '10'::jsonb;
  begin perform api.admin_invoice_set_settings('{"invoice.x": 1}'::jsonb); raise exception 'bilinmeyen ayar kabul'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_invoice_set_settings('{"invoice.vat_rate": 500}'::jsonb); raise exception 'KDV 500 kabul'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select status from finance.invoices where id = (select failed_id from t_ids)) = 'pending', 'yeniden gönderim olmadı';
  assert (select status from finance.invoices where id = (select pending_id from t_ids)) = 'cancelled', 'iptal olmadı';
end $$;

-- 11) Yetkiler: anon hiçbir şeyi çağıramaz, üye yalnızca üye işlevlerini
do $$ begin
  assert not has_function_privilege('anon', 'api.my_invoices(integer,integer)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_invoices(text,text,integer,integer)', 'execute');
  assert not has_function_privilege('authenticated', 'api.invoice_claim(integer)', 'execute');
  assert not has_function_privilege('authenticated', 'api.invoice_mark(uuid,boolean,text,text,text,text)', 'execute');
  assert has_function_privilege('service_role', 'api.invoice_claim(integer)', 'execute');
  assert not has_function_privilege('authenticated', 'finance._inv_from_journal(finance.journals)', 'execute');
  assert not has_table_privilege('authenticated', 'finance.invoices', 'select');
  assert not has_table_privilege('authenticated', 'finance.invoice_profiles', 'select');
end $$;

-- 12) Kurumsal alıcı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
do $$ begin perform api.save_invoice_profile('corporate', 'Örnek Otomotiv AŞ', null, 'Kadıköy', '1234567890', 'Atatürk Mah. 1. Sok. No 5 Kadıköy'); end $$;
reset role;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000e2', 500, 'inv-t-top2', 'test', 'b');
select finance.charge('00000000-0000-0000-0000-0000000000e2', 120, 'package_fee', 'inv-t-fee5', 'package', 'p1', 'Kurumsal paket');
:flush
do $$ begin
  assert (select buyer_kind || buyer_tax_no from finance.invoices where item_kind = 'package') = 'corporate1234567890';
  assert (select buyer_tc_enc is null from finance.invoices where item_kind = 'package');
end $$;

-- 13) KDV hariç mod
update core.settings set value = 'false'::jsonb where key = 'invoice.prices_include_vat';
update core.settings set value = '20'::jsonb where key = 'invoice.vat_rate';
select finance.charge('00000000-0000-0000-0000-0000000000e2', 100, 'listing_fee', 'inv-t-fee6', 'listing', 'l9', 'KDV hariç deneme');
:flush
do $$ begin
  assert (select total_amount from finance.invoices where ref_id = 'l9') = 120 and (select net_amount from finance.invoices where ref_id = 'l9') = 100;
end $$;

-- 14) Defter hatası fatura yüzünden engellenmez (kalem açılamasa bile ücret alınır)
update core.settings set value = '"x"'::jsonb where key = 'invoice.vat_rate';
select finance.charge('00000000-0000-0000-0000-0000000000e2', 50, 'listing_fee', 'inv-t-fee7', 'listing', 'l10', 'Hata denemesi');
:flush
do $$ begin
  assert exists (select 1 from finance.journals where idempotency_key = 'inv-t-fee7'), 'ücret alınamadı';
  assert not exists (select 1 from finance.invoices where ref_id = 'l10');
  assert exists (select 1 from core.job_log where job = 'invoice_item' and ok = false), 'hata kaydı yok';
end $$;

rollback;
select 'TEST_OK' as sonuc;
