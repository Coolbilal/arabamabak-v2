-- 0054 Cüzdan ve hareketler (yönetici, salt okuma) denemeleri (0001-0054 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1','uye1@t'), ('00000000-0000-0000-0000-0000000000f2','uye2@t'),
  ('00000000-0000-0000-0000-0000000000f3','super@t'), ('00000000-0000-0000-0000-0000000000f4','finans@t'),
  ('00000000-0000-0000-0000-0000000000f5','izleyici@t');
update core.profiles set full_name = 'Ali Veli' where id = '00000000-0000-0000-0000-0000000000f1';
update core.profiles set full_name = 'Zeynep Kaya' where id = '00000000-0000-0000-0000-0000000000f2';

insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000f1','Süper', true), ('10000000-0000-0000-0000-0000000000f2','Cüzdan görür', false),
  ('10000000-0000-0000-0000-0000000000f3','Yalnız rapor', false);
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000f2','finance.wallet.list'),
  ('10000000-0000-0000-0000-0000000000f3','finance.report.view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000f3','supf','10000000-0000-0000-0000-0000000000f1'),
  ('00000000-0000-0000-0000-0000000000f4','finansf','10000000-0000-0000-0000-0000000000f2'),
  ('00000000-0000-0000-0000-0000000000f5','izleyicif','10000000-0000-0000-0000-0000000000f3');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Eylem katalogta, kimseye otomatik verilmemiş
do $$ begin
  assert (select count(*) from core.permission_actions where key = 'finance.wallet.list' and area = 'finance') = 1;
  assert (select min_level from core.permission_actions where key = 'finance.wallet.list') = 'view';
end $$;

-- 2) Hazırlık: Ali 1000 TL, 200 TL bloke; Zeynep 300 TL
select finance.credit_wallet('00000000-0000-0000-0000-0000000000f1', 1000, 'w54-top1', 'test', 'a');
select finance.place_hold('00000000-0000-0000-0000-0000000000f1', 200, 'test', 'h1', 'w54-hold1');
select finance.credit_wallet('00000000-0000-0000-0000-0000000000f2', 300, 'w54-top2', 'test', 'b');

-- 3) Yetkisiz kişiler, anonim ve aal1 reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f5');
do $$ begin
  begin perform api.admin_wallets(); raise exception 'rapor yetkisiyle cüzdan görüldü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_wallet_detail('00000000-0000-0000-0000-0000000000f1'); raise exception 'görüldü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_system_accounts(); raise exception 'görüldü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_wallet_journals(current_date - 1, current_date); raise exception 'görüldü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_wallet_log_export('wallets', 1); raise exception 'kayıt yazıldı'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4', 'aal1');
do $$ begin
  begin perform api.admin_wallets(); raise exception 'aal1 ile görüldü'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_wallets(text,text,boolean,integer,integer)', 'execute'), 'anon cüzdan listesi';
  assert not has_function_privilege('anon', 'api.admin_wallet_detail(uuid,text,date,date,integer,integer)', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_wallets(text,text,boolean,integer,integer)', 'execute');
end $$;

-- 4) Yetkili: liste ve özet
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare r jsonb; begin
  r := api.admin_wallets();
  assert (r #>> '{summary,total}')::numeric = 1300, 'toplam bakiye';
  assert (r #>> '{summary,held}')::numeric = 200, 'toplam bloke';
  assert (r #>> '{summary,available}')::numeric = 1100, 'kullanılabilir';
  assert (r #>> '{summary,payout_pending}')::numeric = 0, 'iade bekleyen';
  assert (r ->> 'total')::int = 2, 'iki cüzdan';
  assert r #>> '{items,0,full_name}' = 'Ali Veli', 'bakiyeye göre ilk sıra';
  assert (r #>> '{items,0,held}')::numeric = 200;
  assert r #>> '{items,0,email}' = 'uye1@t', 'e-posta görünür';
  r := api.admin_wallets(p_sort => 'name');
  assert r #>> '{items,0,full_name}' = 'Ali Veli' and r #>> '{items,1,full_name}' = 'Zeynep Kaya', 'ada göre';
  r := api.admin_wallets(p_q => 'zeynep');
  assert (r ->> 'total')::int = 1 and r #>> '{items,0,full_name}' = 'Zeynep Kaya', 'arama';
  r := api.admin_wallets(p_q => 'uye1@');
  assert (r ->> 'total')::int = 1, 'e-posta ile arama';
  begin perform api.admin_wallets(p_sort => 'xx'); raise exception 'geçersiz sıralama'; exception when invalid_parameter_value then null; end;
end $$;

-- 5) Ayrıntı: bakiye, bloke, hareketler önce/sonra
do $$ declare r jsonb; begin
  r := api.admin_wallet_detail('00000000-0000-0000-0000-0000000000f1');
  assert (r #>> '{balance,total}')::numeric = 1000 and (r #>> '{balance,held}')::numeric = 200 and (r #>> '{balance,available}')::numeric = 800;
  assert jsonb_array_length(r -> 'holds') = 1 and (r #>> '{holds,0,amount}')::numeric = 200, 'açık bloke';
  assert (r ->> 'total')::int = 2, 'iki hareket';
  assert (r #>> '{items,0,type}') = 'hold' and (r #>> '{items,0,available_before}')::numeric = 1000 and (r #>> '{items,0,available_after}')::numeric = 800, 'önce/sonra';
  assert (r #>> '{items,1,type}') = 'topup' and (r #>> '{items,1,available_before}')::numeric = 0, 'yükleme';
  assert r #>> '{member,full_name}' = 'Ali Veli';
  r := api.admin_wallet_detail('00000000-0000-0000-0000-0000000000f1', p_type => 'topup');
  assert (r ->> 'total')::int = 1, 'tür süzgeci';
  begin perform api.admin_wallet_detail('00000000-0000-0000-0000-0000000000a9'); raise exception 'olmayan üye'; exception when no_data_found then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action = 'finance.wallet.viewed' and entity_id = '00000000-0000-0000-0000-0000000000f1') = 2, 'görüntüleme kaydı (ilk sayfa)';
end $$;

-- 6) Sistem hesapları ve tüm hareketler
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ declare r jsonb; begin
  r := api.admin_system_accounts();
  assert jsonb_array_length(r -> 'accounts') = 3, 'üç sistem hesabı';
  assert jsonb_array_length(r -> 'items') = 0;
  r := api.admin_system_accounts('payout_pending');
  assert (r ->> 'total')::int = 0;
  begin perform api.admin_system_accounts('wallet'); raise exception 'geçersiz tür'; exception when invalid_parameter_value then null; end;
  r := api.admin_wallet_journals(current_date - 1, current_date + 1);
  assert (r ->> 'total')::int = 3, 'üç cüzdan hareketi';
  assert r #>> '{items,0,full_name}' is not null;
  r := api.admin_wallet_journals(current_date - 1, current_date + 1, p_q => 'zeynep');
  assert (r ->> 'total')::int = 1, 'ada göre';
  begin perform api.admin_wallet_journals(current_date - 200, current_date); raise exception 'uzun aralık'; exception when invalid_parameter_value then null; end;
  perform api.admin_wallet_log_export('wallets', 2);
  begin perform api.admin_wallet_log_export('baska', 2); raise exception 'geçersiz'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action = 'finance.wallet.exported') = 1, 'indirme kaydı';
  assert (select count(*) from core.audit_log where action = 'finance.system_account.viewed') = 1, 'sistem hesabı kaydı';
end $$;

-- 7) Süper yönetici her şeyi görür; tablo değişmedi (salt okuma)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ begin assert (api.admin_wallets() ->> 'total')::int = 2; end $$;
reset role;
do $$ begin
  assert (select count(*) from finance.journals) = 3, 'defter değişmedi';
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık';
end $$;

select 'TÜM DENEMELER GEÇTİ (0054)' as sonuc;
rollback;
