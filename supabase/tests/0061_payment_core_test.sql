-- 0061 Ödeme çekirdeği denemeleri (0001-0061 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b1','u1@t'), ('00000000-0000-0000-0000-0000000000b2','u2@t'),
  ('00000000-0000-0000-0000-0000000000b3','super@t'), ('00000000-0000-0000-0000-0000000000b4','izleyici@t');
update core.profiles set full_name = 'Ayşe Üye' where id = '00000000-0000-0000-0000-0000000000b1';
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000b1','Süper', true), ('10000000-0000-0000-0000-0000000000b2','Yalnız ödeme izleyici', false);
insert into core.admin_role_actions (role_id, action_key) values ('10000000-0000-0000-0000-0000000000b2','finance.payment.list');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000b3','supereb','10000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000b4','izleyicib','10000000-0000-0000-0000-0000000000b2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $f$
begin perform set_config('request.jwt.claims', '', true); set local role anon; end $f$;
create or replace function pg_temp.as_server() returns void language plpgsql as $f$
begin perform set_config('request.jwt.claims', '{"role":"service_role"}', true); set local role service_role; end $f$;

create or replace function public.t_set(k text) returns text language sql security definer as $f$ select value #>> '{}' from core.settings where key = k $f$;
grant execute on function public.t_set(text) to anon, authenticated, service_role;

grant usage on schema api, core, finance to service_role;
create temp table ids (name text primary key, id uuid, n bigint);
grant all on ids to anon, authenticated, service_role;

-- 1) Varsayılanlar ve yetkiler
do $$ begin
  assert public.t_set('payment.provider') = 'test' and public.t_set('payment.mode') = 'test';
  assert public.t_set('payment.card_enabled') = 'true';
  assert public.t_set('payment.installments_enabled') = 'false';
  assert (select count(*) from finance.fee_rules) = 6 and (select bool_and(payer = 'company' and rate_pct = 0 and fixed_fee = 0) from finance.fee_rules);
  assert (select count(*) from core.permission_actions where key like 'finance.payment.%') = 5;
  assert not has_function_privilege('anon', 'api.payment_settle(uuid,boolean,bigint,text,numeric,jsonb,text,text)', 'execute');
  assert not has_function_privilege('authenticated', 'api.payment_settle(uuid,boolean,bigint,text,numeric,jsonb,text,text)', 'execute');
  assert has_function_privilege('service_role', 'api.payment_settle(uuid,boolean,bigint,text,numeric,jsonb,text,text)', 'execute');
  assert not has_function_privilege('anon', 'api.start_card_payment(numeric,text,integer,text,text)', 'execute');
  assert has_function_privilege('anon', 'api.get_payment_options(text,numeric)', 'execute');
  assert has_function_privilege('anon', 'api.start_guarantee_payment(text,integer,text,text)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_payment_overview()', 'execute');
  assert not has_function_privilege('authenticated', 'finance.complete_payment(uuid,text)', 'execute');
  assert (api.get_public_settings() ->> 'payment.card_enabled') = 'true', 'kart ayarı herkese açık';
end $$;

-- 2) Ayar doğrulama (tetikleyici)
do $$ begin
  begin update core.settings set value = '"foo"' where key = 'payment.provider'; raise exception 'bilinmeyen sağlayıcı kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"live"' where key = 'payment.mode'; raise exception 'test sağlayıcıyla canlı moda geçildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"deneme"' where key = 'payment.mode'; raise exception 'bilinmeyen mod';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"evet"' where key = 'payment.card_enabled'; raise exception 'yazı değer kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '0'::jsonb where key = 'payment.min_card_amount'; raise exception 'sıfır tutar';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '2'::jsonb where key = 'payment.pending_minutes'; raise exception 'çok kısa süre';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"iyzico"' where key = 'payment.provider';              -- mod test: serbest
  begin update core.settings set value = '"live"' where key = 'payment.mode'; raise exception 'anahtarsız canlıya geçildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"test"' where key = 'payment.provider';
end $$;

-- 3) Yönetici: anahtarlar, canlıya geçiş, yetki ayrımı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b4');
do $$ declare o jsonb; begin
  o := api.admin_payment_overview();
  assert (o -> 'settings' ->> 'provider') = 'test' and (o ->> 'can_edit')::boolean = false;
  assert jsonb_array_length(o -> 'providers') = 4 and jsonb_array_length(o -> 'fee_rules') = 6;
  begin perform api.admin_set_payment_settings('{"card_enabled": false}'::jsonb); raise exception 'izleyici ayar değiştirdi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_set_payment_secret('iyzico.api_key', 'abcd1234'); raise exception 'izleyici anahtar girdi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_save_fee_rule('topup', 'customer', 1, 0); raise exception 'izleyici komisyon değiştirdi';
  exception when insufficient_privilege then null; end;
  assert (api.admin_payments() ->> 'total')::int = 0;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.admin_payment_overview(); raise exception 'üye ödeme ekranını gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_anon();
do $$ begin
  begin perform api.admin_payment_overview(); raise exception 'ziyaretçi ödeme ekranını gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare o jsonb; begin
  begin perform api.admin_set_payment_secret('resend.api_key', 'abcd1234'); raise exception 'e-posta anahtarı bu ekrandan girildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_payment_secret('iyzico.api_key', 'ab'); raise exception 'kısa değer';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_payment_settings('{"foo": 1}'::jsonb); raise exception 'bilinmeyen ayar';
  exception when invalid_parameter_value then null; end;
  -- sağlayıcı seç, anahtarsız canlıya geçilemez
  perform api.admin_set_payment_settings('{"provider": "iyzico"}'::jsonb);
  begin perform api.admin_set_payment_settings('{"mode": "live"}'::jsonb); raise exception 'anahtarsız canlı';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_payment_secret('iyzico.api_key', 'api-anahtari-1');
  o := api.admin_payment_overview();
  assert not (select (p ->> 'ready')::boolean from jsonb_array_elements(o -> 'providers') p where p ->> 'code' = 'iyzico'), 'tek anahtarla hazır sayıldı';
  perform api.admin_set_payment_secret('iyzico.secret_key', 'gizli-anahtar-1');
  o := api.admin_payment_overview();
  assert (select (p ->> 'ready')::boolean from jsonb_array_elements(o -> 'providers') p where p ->> 'code' = 'iyzico');
  assert not o::text like '%api-anahtari-1%' and not o::text like '%gizli-anahtar-1%', 'anahtar değeri ekrana sızdı';
  -- canlıya geçiş
  perform api.admin_set_payment_settings('{"mode": "live"}'::jsonb);
  assert public.t_set('payment.mode') = 'live';
  begin perform api.admin_set_payment_settings('{"provider": "test"}'::jsonb); raise exception 'canlıdayken sağlayıcı test yapıldı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_clear_payment_secret('iyzico.api_key'); raise exception 'canlıdayken zorunlu anahtar silindi';
  exception when invalid_parameter_value then null; end;
  perform api.admin_set_payment_settings('{"mode": "test", "provider": "test"}'::jsonb);
  assert public.t_set('payment.mode') = 'test' and public.t_set('payment.provider') = 'test';
  assert (select count(*) from core.audit_log where action = 'payment.secret_set') = 2;
  assert (select bool_and(coalesce(new_value::text, '') not like '%api-anahtari%') from core.audit_log where action = 'payment.secret_set'), 'anahtar kayda yazıldı';
  assert (select count(*) from core.settings_history where key in ('payment.mode', 'payment.provider')) >= 4;
end $$;
reset role;
-- anahtarlar şifreli
do $$ begin
  assert (select count(*) from core.provider_secrets where key like 'iyzico.%') = 2;
  assert (select bool_and(position('api-anahtari-1'::bytea in value_enc) = 0) from core.provider_secrets where key = 'iyzico.api_key'), 'anahtar düz metin';
end $$;

-- 4) Teklif hesabı: komisyon ve taksit
select pg_temp.as_anon();
do $$ declare o jsonb; begin
  o := api.get_payment_options('topup', 1000);
  assert (o ->> 'card_enabled')::boolean and (o ->> 'test_mode')::boolean and jsonb_array_length(o -> 'options') = 1;
  assert (o -> 'options' -> 0 ->> 'charge_total')::numeric = 1000 and (o -> 'options' -> 0 ->> 'customer_fee')::numeric = 0;
  assert (api.get_payment_options('topup', null) -> 'options') = '[]'::jsonb;
  begin perform api.get_payment_options('foo', 100); raise exception 'geçersiz ücret türü';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare o jsonb; begin
  begin perform api.admin_save_fee_rule('topup', 'x', 1, 0); raise exception 'geçersiz üstlenen';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_fee_rule('topup', 'customer', 25, 0); raise exception 'yüksek oran';
  exception when invalid_parameter_value then null; end;
  perform api.admin_save_fee_rule('topup', 'customer', 2.5, 0);
end $$;
reset role;
select pg_temp.as_anon();
do $$ declare o jsonb; begin
  o := api.get_payment_options('topup', 1000) -> 'options' -> 0;
  assert (o ->> 'charge_total')::numeric = 1025.65, 'brüt tutar: ' || (o ->> 'charge_total');
  assert (o ->> 'customer_fee')::numeric = 25.65 and (o ->> 'company_fee')::numeric = 0 and o ->> 'commission_payer' = 'customer';
  assert round((o ->> 'charge_total')::numeric * (1 - 0.025), 2) >= 1000, 'komisyondan sonra net tutar eksik kalmamalı';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ begin perform api.admin_save_fee_rule('topup', 'company', 2, 0); end $$;
reset role;
select pg_temp.as_anon();
do $$ declare o jsonb; begin
  o := api.get_payment_options('topup', 1000) -> 'options' -> 0;
  assert (o ->> 'charge_total')::numeric = 1000 and (o ->> 'company_fee')::numeric = 20 and (o ->> 'customer_fee')::numeric = 0;
end $$;
reset role;

-- Taksit: kapalıyken olmaz; kurallar; banka kampanyası; süresi geçmiş kural
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare a bigint; b bigint; c bigint; begin
  a := api.admin_save_installment_rule(null, 'Genel 3 taksit', null, 3, 5, 'customer', 0, null, null, null, true);
  b := api.admin_save_installment_rule(null, 'Garanti kampanyası', 'Garanti', 6, 0, 'company', 500, null, null, array['topup'], true);
  c := api.admin_save_installment_rule(null, 'Eski kampanya', null, 9, 0, 'company', 0, current_date - 30, current_date - 1, null, true);
  insert into ids (name, n) values ('r3', a), ('r6', b), ('r9', c);
  begin perform api.admin_save_installment_rule(null, 'Hatalı', null, 1, 0, 'company', 0, null, null, null, true); raise exception '1 taksit kuralı';
  exception when check_violation then null; end;
  begin perform api.admin_save_installment_rule(null, 'Hatalı', null, 3, 0, 'x', 0, null, null, null, true); raise exception 'geçersiz üstlenen';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_installment_rule(null, 'Hatalı', null, 3, 0, 'company', 0, null, null, array['foo'], true); raise exception 'geçersiz tür';
  exception when invalid_parameter_value then null; end;
  assert jsonb_array_length(api.admin_installment_rules()) = 3;
end $$;
reset role;
select pg_temp.as_anon();
do $$ begin
  begin perform api.get_payment_options('topup', 1000); perform finance._quote('topup', 1000, 3, null); raise exception 'taksit kapalıyken hesaplandı';
  exception when others then if sqlstate <> '42501' and sqlerrm not like '%Taksit şu an kapalı%' then raise; end if; end;
end $$;
reset role;
do $$ begin
  begin perform finance._quote('topup', 1000, 3, null); raise exception 'taksit kapalıyken hesaplandı';
  exception when invalid_parameter_value then null; end;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ begin perform api.admin_set_payment_settings('{"installments_enabled": true}'::jsonb); end $$;
reset role;
select pg_temp.as_anon();
do $$ declare o jsonb; q jsonb; begin
  o := api.get_payment_options('topup', 1000);
  assert jsonb_array_length(o -> 'options') = 3, 'tek çekim + 3 taksit + Garanti 6 taksit olmalı: ' || jsonb_array_length(o -> 'options');
  q := (select e from jsonb_array_elements(o -> 'options') e where (e ->> 'installments')::int = 3);
  assert (q ->> 'installment_fee')::numeric = 50 and (q ->> 'charge_total')::numeric = 1050 and (q ->> 'customer_fee')::numeric = 50, 'vade farkı müşteriden: ' || q::text;
  assert (q ->> 'company_fee')::numeric = 21, 'komisyon (şirket) 1050 üzerinden: ' || q::text;
  assert (q ->> 'per_installment')::numeric = 350;
  q := (select e from jsonb_array_elements(o -> 'options') e where (e ->> 'installments')::int = 6);
  assert q ->> 'bank' = 'Garanti' and (q ->> 'charge_total')::numeric = 1000;
  -- 500 TL altında Garanti kampanyası yok
  assert jsonb_array_length(api.get_payment_options('topup', 300) -> 'options') = 2;
  -- kampanya yalnızca cüzdan yüklemede
  assert jsonb_array_length(api.get_payment_options('listing_fee', 1000) -> 'options') = 2;
end $$;
reset role;
do $$ begin
  perform finance._quote('topup', 1000, 6, 'garanti');                                   -- harf duyarsız
  begin perform finance._quote('topup', 1000, 6, null); raise exception 'bankasız kampanya'; exception when invalid_parameter_value then null; end;
  begin perform finance._quote('topup', 1000, 9, null); raise exception 'süresi geçmiş kural'; exception when invalid_parameter_value then null; end;
  begin perform finance._quote('topup', 1000, 4, null); raise exception 'tanımsız taksit'; exception when invalid_parameter_value then null; end;
  begin perform finance._quote('topup', 1000, 13, null); raise exception '13 taksit'; exception when invalid_parameter_value then null; end;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ begin
  perform api.admin_set_payment_settings('{"installments_enabled": false}'::jsonb);
  perform api.admin_delete_installment_rule((select n from ids where name = 'r9'));
  assert jsonb_array_length(api.admin_installment_rules()) = 2;
end $$;
reset role;

-- 5) Kart ödemesi başlatma (test sağlayıcısı)
select pg_temp.as_anon();
do $$ begin
  begin perform api.start_card_payment(500); raise exception 'ziyaretçi ödeme başlattı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare p jsonb; p2 jsonb; i int; begin
  begin perform api.start_card_payment(50); raise exception 'en az yükleme altı';
  exception when invalid_parameter_value then null; end;
  begin perform api.start_card_payment(500, 'foo'); raise exception 'geçersiz amaç';
  exception when invalid_parameter_value then null; end;
  begin perform api.start_card_payment(500, null, 3); raise exception 'taksit kapalı';
  exception when invalid_parameter_value then null; end;
  begin perform api.start_card_payment(500, null, 1, null, 'kisa'); raise exception 'kısa anahtar';
  exception when invalid_parameter_value then null; end;
  p := api.start_card_payment(500, null, 1, null, 'idem-key-0001');
  assert p ->> 'status' = 'pending' and (p ->> 'test_mode')::boolean and (p ->> 'charge_total')::numeric = 500;
  insert into ids (name, id) values ('pA', (p ->> 'id')::uuid);
  p2 := api.start_card_payment(500, null, 1, null, 'idem-key-0001');
  assert p2 ->> 'id' = p ->> 'id', 'aynı anahtar aynı ödemeyi döndürmeli';
  begin perform api.start_card_payment(600, null, 1, null, 'idem-key-0001'); raise exception 'aynı anahtar başka tutar';
  exception when unique_violation then null; end;
  -- ücret amacı: en az tutar yükleme sınırından bağımsız
  p := api.start_card_payment(30, 'listing_fee');
  assert (p ->> 'amount')::numeric = 30;
  -- açık ödeme sınırı: 5
  for i in 1..3 loop perform api.start_card_payment(100 + i); end loop;
  begin perform api.start_card_payment(200); raise exception 'altıncı açık ödeme';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.payments where user_id = '00000000-0000-0000-0000-0000000000b1') = 5;
  assert (select company_fee from finance.payments where id = (select id from ids where name = 'pA')) = 10, 'komisyon (şirket) %2 x 500';
  assert (select intent from finance.payments where amount = 30) = 'listing_fee';
  -- Sayfa tutarlılığı: kapalıyken kart ödemesi olmaz
  update core.settings set value = 'false'::jsonb where key = 'payment.card_enabled';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.start_card_payment(500, null, 1, null, 'idem-key-0009'); raise exception 'kart kapalıyken ödeme açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true'::jsonb where key = 'payment.card_enabled';
-- açık ödemeleri kapat (sonraki bölümler temiz başlasın)
update finance.payments set status = 'failed', completed_at = now(), error_code = 'declined' where status = 'pending' and id <> (select id from ids where name = 'pA');

-- 6) Test sağlayıcısıyla tamamlama: cüzdana TUTAR (kart toplamı değil) yazılır; şirket komisyon gideri defterde
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin perform api.test_complete_topup((select id from ids where name = 'pA'), '000000'); raise exception 'yanlış kod';
  exception when invalid_parameter_value then null; end;
  perform api.test_complete_topup((select id from ids where name = 'pA'), '123456');
  perform api.test_complete_topup((select id from ids where name = 'pA'), '123456');         -- tekrar zararsız
  assert (select available from api.wallet_summary()) = 500, 'cüzdana 500 yazılmalı';
  assert api.get_my_payment((select id from ids where name = 'pA')) ->> 'status' = 'succeeded';
  assert jsonb_array_length(api.my_payments()) >= 1;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
do $$ begin
  begin perform api.get_my_payment((select id from ids where name = 'pA')); raise exception 'başkasının ödemesi görüldü';
  exception when no_data_found then null; end;
  begin perform api.test_complete_topup((select id from ids where name = 'pA'), '123456'); raise exception 'başkası tamamladı';
  exception when no_data_found then null; end;
  assert jsonb_array_length(api.my_payments()) = 0;
end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.journals where type = 'provider_fee') = 1;
  assert (select coalesce(sum(p.amount), 0) from finance.postings p where p.account_id = finance.system_account('company_revenue')) = -10;
  assert (select coalesce(sum(p.amount), 0) from finance.postings p where p.account_id = finance.system_account('provider_clearing')) = -490;
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
  -- koruma: sonuçlanmış ödeme değişmez, silinmez
  begin update finance.payments set amount = 1 where id = (select id from ids where name = 'pA'); raise exception 'ödeme değişti';
  exception when insufficient_privilege then null; end;
  begin update finance.payments set card_last4 = '1111' where id = (select id from ids where name = 'pA'); raise exception 'başarılı ödeme değişti';
  exception when insufficient_privilege then null; end;
  begin delete from finance.payments; raise exception 'ödeme silindi';
  exception when insufficient_privilege then null; end;
end $$;

-- 7) Sunucu işlevleri: sağlayıcı oturumu, imza, tutar uyuşmazlığı, tekrar, başarısız, süresi dolan
update core.settings set value = '"iyzico"' where key = 'payment.provider';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ begin perform api.admin_save_fee_rule('expertise_fee', 'customer', 3, 0); end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare p jsonb; begin
  p := api.start_card_payment(300, 'expertise_fee', 1, null, 'idem-key-0002');
  assert p ->> 'provider' = 'iyzico' and not (p ->> 'test_mode')::boolean;
  assert (p ->> 'charge_total')::numeric = 309.28 and (p ->> 'customer_fee')::numeric = 9.28, 'müşteri komisyonu: ' || p::text;
  insert into ids (name, id) values ('pB', (p ->> 'id')::uuid);
  begin perform api.test_complete_topup((p ->> 'id')::uuid, '123456'); raise exception 'gerçek sağlayıcıda test ödemesi çalıştı';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_server();
do $$ declare c jsonb; g jsonb; r jsonb; e1 jsonb; e2 jsonb; e3 jsonb; e4 jsonb; v_pb uuid := (select id from ids where name = 'pB'); begin
  c := api.payment_config();
  assert c ->> 'provider' = 'iyzico' and (c ->> 'ready')::boolean and c -> 'secrets' ->> 'iyzico.api_key' = 'api-anahtari-1';
  g := api.payment_get(v_pb);
  assert g -> 'buyer' ->> 'email' = 'u1@t' and g -> 'buyer' ->> 'name' = 'Ayşe Üye' and (g -> 'payment' ->> 'charge_total')::numeric = 309.28;
  begin perform api.payment_mark_started(v_pb, 'ref-iyz-1', 'tok-1', 'http://pay.example/x', null); raise exception 'http adres kabul edildi';
  exception when check_violation then null; end;
  perform api.payment_mark_started(v_pb, 'ref-iyz-1', 'tok-1', 'https://pay.example/x', now() + interval '30 minutes');
  -- imzası geçersiz bildirim işlenmez
  e1 := api.payment_record_event('iyzico', 'evt-1', 'payment.success', false, '{"a":1}'::jsonb, v_pb);
  assert (e1 ->> 'is_new')::boolean;
  r := api.payment_settle(v_pb, true, (e1 ->> 'id')::bigint, 'ref-iyz-1', 309.28);
  assert r ->> 'result' = 'bad_signature';
  assert api.payment_record_event('iyzico', 'evt-1', 'payment.success', false, '{}'::jsonb, v_pb) ->> 'is_new' = 'false';
  assert (api.payment_record_event('iyzico', 'evt-1', 'payment.success', false, '{}'::jsonb, v_pb) ->> 'processed')::boolean;
  -- tutar uyuşmazlığı
  e2 := api.payment_record_event('iyzico', 'evt-2', 'payment.success', true, '{}'::jsonb, v_pb);
  r := api.payment_settle(v_pb, true, (e2 ->> 'id')::bigint, 'ref-iyz-1', 250);
  assert r ->> 'result' = 'amount_mismatch';
  insert into ids (name, n) values ('e2', (e2 ->> 'id')::bigint);
  -- bulunamayan ödeme
  assert api.payment_settle(gen_random_uuid(), true, null, null, 10) ->> 'result' = 'not_found';
end $$;
reset role;
do $$ begin
  assert (select status from finance.payments where id = (select id from ids where name = 'pB')) = 'pending', 'uyuşmayan tutarla ödeme tamamlanmamalı';
  assert (select ok from core.job_log where job = 'payment_review' order by id desc limit 1) = false, 'inceleme uyarısı düşmeli';
  assert (select redirect_url from finance.payments where id = (select id from ids where name = 'pB')) = 'https://pay.example/x';
  assert (select result from finance.payment_events where event_key = 'evt-2') = 'amount_mismatch';
  begin update finance.payment_events set payload = '{}' where event_key = 'evt-1'; raise exception 'bildirim içeriği değişti';
  exception when insufficient_privilege then null; end;
  begin delete from finance.payment_events; raise exception 'bildirim silindi';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare ev jsonb; begin
  ev := api.admin_payment_events(true);
  assert (ev ->> 'total')::int >= 2, 'sorunlu bildirimler listelenmeli (imzasız + uyuşmayan)';
  assert (api.admin_payments('pending') ->> 'total')::int = 1;
  assert (api.admin_payments(null, null, 'Ayşe') ->> 'total')::int >= 2, 'ad ile arama';
  assert (api.admin_payments(null, null, 'u1@t') ->> 'total')::int >= 2, 'e-posta ile arama';
  assert (api.admin_payments(null, null, 'ref-iyz-1') ->> 'total')::int = 1, 'sağlayıcı işlem numarası ile arama';
  begin perform api.admin_payment_resolve_event((select n from ids where name = 'e2') + 1000, 'x'); raise exception 'olmayan bildirim';
  exception when no_data_found then null; end;
  perform api.admin_payment_resolve_event((select n from ids where name = 'e2'), 'Sağlayıcı panelinden doğrulandı');
  begin perform api.admin_payment_resolve_event((select n from ids where name = 'e2'), 'x'); raise exception 'ikinci kez incelendi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select result from finance.payment_events where event_key = 'evt-2') = 'reviewed';
end $$;
-- imzasız bildirim hâlâ sorunlu sayılır, ama uyuşmazlık kalmadığı için panel uyarısı kapanmalı
do $$ begin
  assert (select ok from core.job_log where job = 'payment_review' order by id desc limit 1) = true, 'uyarı kapanmalı';
end $$;

select pg_temp.as_server();
do $$ declare r jsonb; e3 jsonb; e4 jsonb; v_pb uuid := (select id from ids where name = 'pB'); begin
  e3 := api.payment_record_event('iyzico', 'evt-3', 'payment.success', true, '{}'::jsonb, v_pb);
  r := api.payment_settle(v_pb, true, (e3 ->> 'id')::bigint, 'ref-iyz-1', 309.28, '{"last4":"4242","brand":"VISA","bank":"Garanti"}'::jsonb);
  assert r ->> 'result' = 'succeeded';
  e4 := api.payment_record_event('iyzico', 'evt-4', 'payment.success', true, '{}'::jsonb, v_pb);
  assert api.payment_settle(v_pb, true, (e4 ->> 'id')::bigint, 'ref-iyz-1', 309.28) ->> 'result' = 'already_succeeded';
  assert api.payment_settle(v_pb, false, null, null, null, null, 'x', 'y') ->> 'result' = 'ignored';
end $$;
reset role;
do $$ begin
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000b1') = 800, 'cüzdan 500 + 300; kart toplamı değil tutar yazılır';
  assert (select card_last4 || card_brand || card_bank from finance.payments where id = (select id from ids where name = 'pB')) = '4242VISAGaranti';
  assert (select count(*) from finance.journals where idempotency_key = 'payment:' || (select id from ids where name = 'pB')::text) = 1, 'çift yükleme olmamalı';
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- başarısız ödeme; sonradan gelen başarı bildirimi inceleme ister (para yazılmaz)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
do $$ declare p jsonb; begin
  p := api.start_card_payment(150, null, 1, null, 'idem-key-0003'); insert into ids (name, id) values ('pC', (p ->> 'id')::uuid);
  p := api.start_card_payment(120, null, 1, null, 'idem-key-0004'); insert into ids (name, id) values ('pD', (p ->> 'id')::uuid);
end $$;
reset role;
select pg_temp.as_server();
do $$ declare r jsonb; v_pc uuid := (select id from ids where name = 'pC'); begin
  r := api.payment_settle(v_pc, false, null, null, null, null, 'declined', 'Kart reddedildi');
  assert r ->> 'result' = 'failed';
  r := api.payment_settle(v_pc, true, null, 'ref-x', 150);
  assert r ->> 'result' = 'needs_review', 'reddedilmiş ödemeye başarı gelirse inceleme';
end $$;
reset role;
do $$ begin
  assert (select status || error_code from finance.payments where id = (select id from ids where name = 'pC')) = 'faileddeclined';
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000b1') = 800, 'reddedilen ödeme cüzdana yazılmadı';
end $$;
-- süresi dolan ödeme: sağlayıcıdan doğrulanmış başarı gelirse para kaybolmaz
update finance.payments set expires_at = now() - interval '1 minute' where id = (select id from ids where name = 'pD');
do $$ declare n int; begin
  n := finance.expire_stale_payments();
  assert n = 1 and (select error_code from finance.payments where id = (select id from ids where name = 'pD')) = 'expired';
  perform core.cron_payment_expire();
end $$;
select pg_temp.as_server();
do $$ declare r jsonb; begin
  r := api.payment_settle((select id from ids where name = 'pD'), true, null, 'ref-late', 120, '{"last4":"1881","brand":"MASTER"}'::jsonb);
  assert r ->> 'result' = 'late_success', r::text;
end $$;
reset role;
do $$ begin
  assert (select status::text || card_last4 from finance.payments where id = (select id from ids where name = 'pD')) = 'succeeded1881';
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000b1') = 920;
  assert (select count(*) from finance.reconcile()) = 0;
end $$;

-- 8) Güvence bedeli: araç sahibi üye değil, bağlantıyla ödeme sayfasına gider
set session_replication_role = replica;
insert into expertise.requests (id, requester_id, package_id, package_name, dealer_id, dealer_kind, pricing_mode, package_price, total_price,
                                fee_journal_id, car_city_id, car_address, plate, owner_name, owner_phone)
values ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000b1', gen_random_uuid(), 'Standart', gen_random_uuid(), 'franchise',
        'flat', 1000, 1000, gen_random_uuid(), 34, 'Adres', '34TEST01', 'Sahip', '05320000000'),
       ('aaaaaaaa-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000b1', gen_random_uuid(), 'Standart', gen_random_uuid(), 'franchise',
        'flat', 1000, 1000, gen_random_uuid(), 34, 'Adres', '34TEST02', 'Sahip', '05320000000');
insert into expertise.guarantees (request_id, token, amount) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'tok-g-test-0001', 1000), ('aaaaaaaa-0000-0000-0000-000000000002', 'tok-g-test-0002', 1000);
set session_replication_role = origin;

select pg_temp.as_anon();
do $$ declare p jsonb; begin
  begin perform api.start_guarantee_payment('yanlis'); raise exception 'geçersiz bağlantı';
  exception when no_data_found then null; end;
  begin perform api.start_guarantee_payment('tok-g-test-0001'); raise exception 'güvence kartı kapalıyken ödeme açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = 'true'::jsonb where key = 'expertise.guarantee_card_enabled';
select pg_temp.as_anon();
do $$ declare p jsonb; p2 jsonb; begin
  p := api.start_guarantee_payment('tok-g-test-0001');
  assert p ->> 'status' = 'pending' and (p ->> 'amount')::numeric = 1000 and p ->> 'provider' = 'iyzico';
  p2 := api.start_guarantee_payment('tok-g-test-0001');
  assert p2 ->> 'id' = p ->> 'id', 'açık ödeme varsa aynısı döner';
  insert into ids (name, id) values ('pG1', (p ->> 'id')::uuid);
  assert api.get_guarantee_payment('tok-g-test-0001') -> 'payment' ->> 'status' = 'pending';
  assert api.get_guarantee_payment('tok-g-test-0001') ->> 'guarantee_status' = 'awaiting';
  begin perform api.test_complete_guarantee_payment((p ->> 'id')::uuid, '123456'); raise exception 'gerçek sağlayıcıda test ödemesi';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_server();
do $$ declare r jsonb; begin
  r := api.payment_settle((select id from ids where name = 'pG1'), true, null, 'ref-g-1', 1000, '{"last4":"0006"}'::jsonb);
  assert r ->> 'result' = 'succeeded';
end $$;
reset role;
do $$ declare g expertise.guarantees; begin
  select * into g from expertise.guarantees where token = 'tok-g-test-0001';
  assert g.status = 'received' and g.payment_id = (select id from ids where name = 'pG1') and g.received_at is not null and g.received_note = 'Kartla ödendi';
  assert (select count(*) from expertise.request_events where request_id = g.request_id and note = 'Güvence bedeli kartla ödendi') = 1;
  assert (select journal_id from finance.payments where id = g.payment_id) is null, 'güvence cüzdan defterine girmez';
  assert (select count(*) from finance.reconcile()) = 0, 'güvence ödemesi tutarlılık kontrolünü bozmamalı';
  assert (select available from finance.wallet_balances where user_id = '00000000-0000-0000-0000-0000000000b1') = 920, 'güvence üye cüzdanına girmez';
end $$;
select pg_temp.as_anon();
do $$ begin
  begin perform api.start_guarantee_payment('tok-g-test-0001'); raise exception 'alınmış güvence için ikinci ödeme';
  exception when invalid_parameter_value then null; end;
  assert api.get_guarantee_payment('tok-g-test-0001') -> 'payment' ->> 'status' = 'succeeded';
end $$;
reset role;
-- test sağlayıcısı ile güvence
update core.settings set value = '"test"' where key = 'payment.provider';
select pg_temp.as_anon();
do $$ declare p jsonb; begin
  p := api.start_guarantee_payment('tok-g-test-0002');
  assert (p ->> 'test_mode')::boolean;
  begin perform api.test_complete_guarantee_payment((p ->> 'id')::uuid, '999999'); raise exception 'yanlış kod';
  exception when invalid_parameter_value then null; end;
  perform api.test_complete_guarantee_payment((p ->> 'id')::uuid, '123456');
  assert api.get_guarantee_payment('tok-g-test-0002') ->> 'guarantee_status' = 'received';
end $$;
reset role;

-- 9) Günlük rapor: şirketin üstlendiği sağlayıcı komisyonu ayrı sütun (cüzdan yüklemeleri: 10,00 + 2,40)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3');
do $$ declare r jsonb; begin
  r := api.finance_daily_report(current_date, current_date);
  assert (r -> 'totals' ->> 'provider_fee')::numeric = -12.4, 'komisyon gideri: ' || (r -> 'totals' ->> 'provider_fee');
  assert (r -> 'totals' ->> 'ledger_net')::numeric = -12.4, 'defter neti komisyon giderini içerir';
  assert (r -> 'totals' ->> 'topup_amount')::numeric = 920;
end $$;
reset role;

rollback;
\echo 0061 TEST TAMAM
