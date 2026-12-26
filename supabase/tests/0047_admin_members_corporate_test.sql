-- 0047 üyeler ve kurumsal başvurular okuma işlevleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000e2','kurum1@test'),
  ('00000000-0000-0000-0000-0000000000e3','kurum2@test'),
  ('00000000-0000-0000-0000-0000000000e4','super@test'),
  ('00000000-0000-0000-0000-0000000000e5','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000e6','yetkisiz@test'),
  ('00000000-0000-0000-0000-0000000000e7','finans@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper', true),
  ('10000000-0000-0000-0000-0000000000e2','Üye izleyici', false),
  ('10000000-0000-0000-0000-0000000000e3','Genel izleyici', false),
  ('10000000-0000-0000-0000-0000000000e4','Üye + finans', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000e2','users','view'),
  ('10000000-0000-0000-0000-0000000000e3','general','view'),
  ('10000000-0000-0000-0000-0000000000e4','users','view');
insert into core.admin_role_actions (role_id, action_key) values ('10000000-0000-0000-0000-0000000000e4','finance.report.view');
-- 0058: belge görme artık kutucuklu (eski 'users görür' kapsamı)
insert into core.admin_role_actions (role_id, action_key) values ('10000000-0000-0000-0000-0000000000e2','users.corporate.files');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000e4','supere','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e5','izleyicie','10000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-0000000000e6','yetkisize','10000000-0000-0000-0000-0000000000e3'),
  ('00000000-0000-0000-0000-0000000000e7','finanse','10000000-0000-0000-0000-0000000000e4');

update core.profiles set full_name = 'Ali Veli', phone = '+905551112233', phone_verified_at = now() where id = '00000000-0000-0000-0000-0000000000e1';
update core.profiles set full_name = 'Firma Bir Yetkilisi', phone = '+905552223344' where id = '00000000-0000-0000-0000-0000000000e2';
update core.profiles set full_name = 'Firma İki Yetkilisi' where id = '00000000-0000-0000-0000-0000000000e3';

-- İki kurumsal başvuru: aynı vergi no ve aynı yetkili T.C. hash'i
insert into core.corporate_profiles (user_id, company_name, short_name, tax_office, tax_no, rep_name, rep_tc_enc, rep_tc_hash, tax_cert_path, eids_auth_path, status) values
  ('00000000-0000-0000-0000-0000000000e2','Birinci Otomotiv AŞ','Birinci','Kadıköy','1234567890','Ayşe Yılmaz','\x00','hash-ortak','00000000-0000-0000-0000-0000000000e2/vergi.pdf','00000000-0000-0000-0000-0000000000e2/eids.pdf','pending'),
  ('00000000-0000-0000-0000-0000000000e3','İkinci Otomotiv AŞ','İkinci','Kadıköy','1234567891','Ayşe Yılmaz','\x00','hash-ortak','00000000-0000-0000-0000-0000000000e3/vergi.pdf','00000000-0000-0000-0000-0000000000e3/eids.pdf','approved');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Yetkisiz kişi ve aal1 reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  begin perform api.admin_list_members(); assert false, 'yetkisiz üye listesi görmemeli';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_corporate(); assert false, 'yetkisiz kurumsal listeyi görmemeli';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_corporate_files('00000000-0000-0000-0000-0000000000e2'); assert false, 'yetkisiz belge görmemeli';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'aal1');
do $$ begin
  begin perform api.admin_list_members(); assert false, 'aal1 ile görmemeli';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Üye listesi: personel sayılmaz, sayaçlar, arama, tam e-posta ve telefon
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare r jsonb; begin
  r := api.admin_list_members('all', null, 25, 0);
  assert (r #>> '{counts,all}')::int = 3, 'üç üye olmalı (personel hariç): ' || (r #>> '{counts,all}');
  assert (r #>> '{counts,individual}')::int = 3 and (r #>> '{counts,corporate}')::int = 0, 'hepsi bireysel';
  r := api.admin_list_members('all', 'ali', 25, 0);
  assert (r ->> 'total')::int = 1, 'ada göre bulunmalı';
  assert r #>> '{items,0,email}' = 'uye1@test' and r #>> '{items,0,phone}' = '+905551112233', 'e-posta ve telefon tam görünmeli';
  assert (r #>> '{items,0,phone_verified}')::boolean, 'doğrulama bilgisi';
  r := api.admin_list_members('all', '5552223344', 25, 0);
  assert (r ->> 'total')::int = 1, 'telefona göre bulunmalı';
  r := api.admin_list_members('all', 'Birinci Otomotiv', 25, 0);
  assert (r ->> 'total')::int = 1 and r #>> '{items,0,company_name}' = 'Birinci Otomotiv AŞ', 'firma adına göre bulunmalı';
  r := api.admin_list_members('all', '1234567890', 25, 0);
  assert (r ->> 'total')::int = 1, 'vergi noya göre bulunmalı';
  begin perform api.admin_list_members('hepsi'); assert false, 'geçersiz sekme reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;

-- 3) Üye ayrıntısı: personel hesabı bulunamaz, bakiye finans yetkisi olmayana gizli
do $$ declare r jsonb; begin
  r := api.admin_get_member('00000000-0000-0000-0000-0000000000e1');
  assert r #>> '{profile,full_name}' = 'Ali Veli', 'profil gelmeli';
  assert not (r ->> 'wallet_visible')::boolean and r -> 'wallet' = 'null'::jsonb, 'bakiye gizli olmalı';
  assert (r #>> '{counts,seats}')::int = 0 and (r #>> '{counts,expertise}')::int = 0, 'sayaçlar';
  begin perform api.admin_get_member('00000000-0000-0000-0000-0000000000e4'); assert false, 'personel üye sayılmamalı';
  exception when no_data_found then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e7');
do $$ declare r jsonb; begin
  r := api.admin_get_member('00000000-0000-0000-0000-0000000000e1');
  assert (r ->> 'wallet_visible')::boolean, 'finans raporu yetkilisi bakiyeyi görmeli';
  assert (r #>> '{wallet,total}')::numeric = 0, 'bakiye sıfır';
end $$;
reset role;

-- 4) Kurumsal liste: sayaçlar, sıralama, aynı vergi no / T.C. uyarısı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare r jsonb; begin
  r := api.admin_list_corporate('pending');
  assert (r #>> '{counts,pending}')::int = 1 and (r #>> '{counts,approved}')::int = 1, 'sayaçlar';
  assert (r ->> 'total')::int = 1 and r #>> '{items,0,company_name}' = 'Birinci Otomotiv AŞ', 'bekleyen listesi';
  assert jsonb_array_length(r #> '{items,0,same_rep}') = 1 and r #>> '{items,0,same_rep,0,company_name}' = 'İkinci Otomotiv AŞ', 'aynı yetkili uyarısı';
  assert jsonb_array_length(r #> '{items,0,same_tax}') = 0, 'vergi numaraları farklı';
  assert r #>> '{items,0,email}' = 'kurum1@test', 'hesap e-postası';
  assert (r #>> '{items,0,rep_tc_enc}') is null and not (r -> 'items' -> 0) ? 'rep_tc_hash', 'T.C. ve özeti listede olmamalı';
  r := api.admin_list_corporate('approved', 'ikinci');
  assert (r ->> 'total')::int = 1, 'arama';
  begin perform api.admin_list_corporate('bilinmeyen'); assert false, 'geçersiz durum reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;

-- 5) Belge yolları: her açılış denetim kaydına yazılır
do $$ declare r jsonb; n0 int; begin
  reset role;
  select count(*) into n0 from core.audit_log where action = 'corporate.files_view';
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
  r := api.admin_corporate_files('00000000-0000-0000-0000-0000000000e2');
  assert jsonb_array_length(r) = 2 and r #>> '{0,label}' = 'Vergi levhası', 'iki belge';
  reset role;
  assert (select count(*) from core.audit_log where action = 'corporate.files_view') = n0 + 1, 'denetim kaydı yazılmalı';
end $$;
reset role;

-- 6) Yetkiler
do $$ declare f text; begin
  foreach f in array array['admin_list_members(text,text,integer,integer)', 'admin_get_member(uuid)',
                            'admin_list_corporate(text,text,integer,integer)', 'admin_corporate_files(uuid)'] loop
    assert not has_function_privilege('anon', 'api.' || f, 'execute'), f || ' anon açık olmamalı';
    assert has_function_privilege('authenticated', 'api.' || f, 'execute'), f || ' authenticated açık olmalı';
  end loop;
  assert not has_function_privilege('authenticated', 'core._is_member(uuid)', 'execute'), 'iç işlev kapalı olmalı';
end $$;

select 'TÜM DENEMELER GEÇTİ (0047)' as sonuc;
rollback;
