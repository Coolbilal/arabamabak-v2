-- 0003 finans için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000a2','uye2@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test'),
  ('00000000-0000-0000-0000-0000000000a4','icerik@test');

insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000a2','Finans izleyici', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000a2','finance','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a3','superf','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a4','finizle','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Her üyeye cüzdan açılır, sistem hesapları vardır
do $$ begin
  assert (select count(*) from finance.accounts where kind='wallet') = 4, 'her üyeye cüzdan açılmalı';
  assert (select count(*) from finance.accounts where kind<>'wallet') = 2, 'iki sistem hesabı olmalı';
end $$;

-- 2) Ödeme: yükleme tek kez işlenir
do $$
declare p uuid; j1 uuid; j2 uuid;
begin
  p := finance.create_payment('00000000-0000-0000-0000-0000000000a1','test',1000);
  j1 := finance.complete_payment(p,'ref1');
  j2 := finance.complete_payment(p,'ref1');          -- sağlayıcı ikinci kez bildirdi
  assert j1 = j2, 'aynı ödeme ikinci kez para yüklememeli';
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 1000;
  assert (select count(*) from finance.journals where type='topup') = 1;
  assert (select amount from finance.postings where account_id = finance.system_account('provider_clearing')) = -1000;
end $$;
set constraints all immediate; set constraints all deferred;

-- 3) Bloke: eksiye düşmez, aynı anahtar tek kayıt açar
do $$
declare h uuid; h2 uuid;
begin
  h  := finance.place_hold('00000000-0000-0000-0000-0000000000a1', 300, 'auction','A1','hold:A1:u1');
  h2 := finance.place_hold('00000000-0000-0000-0000-0000000000a1', 300, 'auction','A1','hold:A1:u1');
  assert h = h2, 'aynı anahtar aynı bloke kaydını döndürmeli';
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 700;
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 300;
  begin
    perform finance.place_hold('00000000-0000-0000-0000-0000000000a1', 800, 'auction','A2','hold:A2:u1');
    raise exception 'bakiyeden fazla bloke kabul edildi';
  exception when check_violation then null; end;
  assert (select count(*) from finance.holds where status='active') = 1, 'başarısız bloke kayıt bırakmamalı';
end $$;
set constraints all immediate; set constraints all deferred;

-- 4) Satış onayı: ücret gelire, kalan kullanılabilire
do $$
declare h uuid; j1 uuid; j2 uuid;
begin
  select id into h from finance.holds where status='active';
  begin perform finance.capture_hold(h, 400, 'cap:A1'); raise exception 'ücret blokeyi aştı';
  exception when invalid_parameter_value then null; end;
  j1 := finance.capture_hold(h, 100, 'cap:A1');
  j2 := finance.capture_hold(h, 100, 'cap:A1');
  assert j1 = j2, 'tekrar eden onay aynı işlemi döndürmeli';
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 0;
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 900;
  assert (select sum(amount) from finance.postings where account_id=finance.system_account('company_revenue')) = 100;
  begin perform finance.release_hold(h, 'rel:other'); raise exception 'sonuçlanmış bloke serbest bırakıldı';
  exception when invalid_parameter_value then null; end;
end $$;
set constraints all immediate; set constraints all deferred;

-- 5) Serbest bırakma
do $$
declare h uuid; j1 uuid; j2 uuid;
begin
  h := finance.place_hold('00000000-0000-0000-0000-0000000000a1', 200, 'auction','A3','hold:A3:u1');
  j1 := finance.release_hold(h,'rel:A3:u1');
  j2 := finance.release_hold(h,'rel:A3:u1');
  assert j1 = j2;
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 900;
  assert (select held from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 0;
end $$;
set constraints all immediate; set constraints all deferred;

-- 6) İlan ücreti ve iade: çift iade olmaz
do $$
declare c uuid; r1 uuid; r2 uuid;
begin
  c := finance.charge('00000000-0000-0000-0000-0000000000a1', 50, 'listing_fee', 'fee:L1', 'listing','L1');
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 850;
  r1 := finance.refund(c, 20, 'refund:L1:1');
  r2 := finance.refund(c, 20, 'refund:L1:1');       -- aynı anahtar: tekrar iade yok
  assert r1 = r2;
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 870;
  begin perform finance.refund(c, 40, 'refund:L1:2'); raise exception 'fazla iade geçti';
  exception when check_violation then null; end;
  perform finance.refund(c, 30, 'refund:L1:3');
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a1') = 900;
  begin perform finance.refund(c, 1, 'refund:L1:4'); raise exception 'tamamı iade edilen ücret yine iade edildi';
  exception when check_violation then null; end;
  begin perform finance.charge('00000000-0000-0000-0000-0000000000a2', 10, 'listing_fee', 'fee:L2');
    raise exception 'bakiyesiz üyeden ücret alındı';
  exception when check_violation then null; end;
  begin perform finance.charge('00000000-0000-0000-0000-0000000000a1', 10, 'hold', 'fee:bad');
    raise exception 'geçersiz tür kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
set constraints all immediate; set constraints all deferred;

-- 7) Defter değiştirilemez ve silinemez; dengesiz işlem yazılamaz
do $$ begin
  begin update finance.postings set amount = 1; raise exception 'satır güncellendi';
  exception when insufficient_privilege then null; end;
  begin delete from finance.journals; raise exception 'işlem silindi';
  exception when insufficient_privilege then null; end;
  begin truncate finance.postings; raise exception 'defter boşaltıldı';
  exception when insufficient_privilege then null; end;
  begin delete from finance.holds; raise exception 'bloke silindi';
  exception when insufficient_privilege then null; end;
end $$;
do $$
declare j uuid;
begin
  begin
    insert into finance.journals (type, idempotency_key) values ('adjustment','bad:unbalanced') returning id into j;
    insert into finance.postings (journal_id, account_id, amount)
      values (j, finance.system_account('company_revenue'), 5);
    set constraints all immediate;
    raise exception 'dengesiz işlem yazıldı';
  exception when check_violation then null; end;
end $$;
set constraints all deferred;

-- 8) Tutarlılık kontrolü temiz çıkar
do $$ begin
  assert (select count(*) from finance.reconcile()) = 0, 'tutarlılık kontrolü temiz olmalı';
end $$;

-- 9) İstemci: kendi bakiyesini ve hareketlerini görür, hiçbir şeye yazamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$
declare n int;
begin
  assert (select available from api.wallet_summary()) = 900;
  assert (select held from api.wallet_summary()) = 0;
  assert (select total from api.wallet_summary()) = 900;
  assert (select count(*) from finance.accounts) = 1, 'üye yalnızca kendi cüzdanını görmeli';
  assert (select count(*) from finance.postings) > 0 and
         not exists (select 1 from finance.postings p where p.account_id <> (select id from finance.accounts)),
         'üye yalnızca kendi satırlarını görmeli';
  -- hareketler: en yeni üstte, önce/sonra bakiye tutarlı
  select count(*) into n from api.wallet_movements();
  assert n >= 8, 'hareketler listelenmeli';
  assert (select available_after from api.wallet_movements() limit 1) = 900, 'en yeni hareket sonrası bakiye 900';
  assert not exists (select 1 from api.wallet_movements() where available_before + delta_available <> available_after),
         'önce + değişim = sonra olmalı';
  assert not exists (select 1 from api.wallet_movements() where held_before + delta_held <> held_after);
  assert (select count(*) from api.wallet_movements('topup')) = 1, 'tür süzgeci çalışmalı';
  assert (select count(*) from api.wallet_movements(null, now() + interval '1 day')) = 0, 'tarih süzgeci çalışmalı';
  assert (select count(*) from api.wallet_movements(null, null, null, 2, 0)) = 2, 'sayfalama çalışmalı';
  -- doğrudan yazma ve iç işlevler kapalı
  begin insert into finance.postings (journal_id, account_id, amount)
        values (gen_random_uuid(), (select id from finance.accounts), 100000);
    raise exception 'üye deftere yazdı';
  exception when insufficient_privilege then null; end;
  begin perform finance.credit_wallet('00000000-0000-0000-0000-0000000000a1', 5000, 'hack:1');
    raise exception 'üye iç işlevi çağırdı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a1', 5000, 'kendime para ekliyorum', 'hack:2');
    raise exception 'üye cüzdan düzeltti';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 10) Test ödemesi: yanlış kod olmaz, doğru kodla yüklenir, canlı modda kapanır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$
declare p uuid;
begin
  begin perform api.start_topup(10); raise exception 'alt sınırın altı kabul edildi';
  exception when invalid_parameter_value then null; end;
  p := api.start_topup(500);
  begin perform api.test_complete_topup(p, '000000'); raise exception 'yanlış kod geçti';
  exception when invalid_parameter_value then null; end;
  assert (select available from api.wallet_summary()) = 0;
  perform api.test_complete_topup(p, '123456');
  perform api.test_complete_topup(p, '123456');     -- tekrar: para bir kez yüklenir
  assert (select available from api.wallet_summary()) = 500;
end $$;
reset role;

-- başka üyenin ödemesi tamamlanamaz; canlı modda test ekranı çalışmaz
do $$
declare p uuid;
begin
  p := finance.create_payment('00000000-0000-0000-0000-0000000000a2','test',200);
  perform set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000a1','aal','aal2')::text, true);
  set local role authenticated;
  begin perform api.test_complete_topup(p, '123456'); raise exception 'başkasının ödemesi tamamlandı';
  exception when no_data_found then null; end;
  reset role;
  update core.settings set value = '"live"' where key = 'payment.mode';
  perform set_config('request.jwt.claims', json_build_object('sub','00000000-0000-0000-0000-0000000000a2','aal','aal2')::text, true);
  set local role authenticated;
  begin perform api.test_complete_topup(p, '123456'); raise exception 'canlı modda test ödemesi geçti';
  exception when insufficient_privilege then null; end;
  reset role;
  update core.settings set value = '"test"' where key = 'payment.mode';
end $$;
select set_config('request.jwt.claims','',true);

-- 11) Yönetici: finans izleyici görür ama düzeltemez; süper admin düzeltir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  assert (select count(*) from finance.accounts) = 6, 'finans izleyici tüm hesapları görmeli';
  begin perform api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', 10, 'yetkisiz düzeltme denemesi', 'adj:x');
    raise exception 'izleyici düzeltti';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from api.finance_reconcile()) = 0;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3','aal1');
do $$ begin
  begin perform api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', 10, 'iki adımsız düzeltme denemesi', 'adj:y');
    raise exception 'aal1 ile düzeltildi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3','aal2');
do $$
declare j1 uuid; j2 uuid;
begin
  begin perform api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', 50, 'kısa', 'adj:1');
    raise exception 'kısa açıklama kabul edildi';
  exception when invalid_parameter_value then null; end;
  j1 := api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', 50, 'Hatalı iade düzeltmesi, talep no 123', 'adj:2');
  j2 := api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', 50, 'Hatalı iade düzeltmesi, talep no 123', 'adj:2');
  assert j1 = j2, 'aynı anahtar ikinci düzeltme yapmamalı';
  assert (select available from finance.wallet_balances where user_id='00000000-0000-0000-0000-0000000000a2') = 550;
  assert (select count(*) from core.audit_log where action='wallet.adjust') = 1, 'düzeltme denetim kaydı yazmalı';
  begin perform api.admin_adjust_wallet('00000000-0000-0000-0000-0000000000a2', -9999, 'Bakiyeyi aşan düşüm denemesi', 'adj:3');
    raise exception 'bakiye eksiye düştü';
  exception when check_violation then null; end;
end $$;
reset role;

do $$ begin
  assert (select count(*) from finance.reconcile()) = 0, 'sonunda tutarlılık kontrolü temiz olmalı';
  assert (select coalesce(sum(amount),0) from finance.postings) = 0, 'defterin toplamı sıfır olmalı';
end $$;

rollback;
\echo TÜM DENEMELER GEÇTİ (0003)
