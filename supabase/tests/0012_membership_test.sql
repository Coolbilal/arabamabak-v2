-- 0012 Üyelik için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

-- Kayıt: tarayıcıdan gelen kullanıcı verisi (raw_user_meta_data) tetikleyiciyle profile ve onay defterine geçer
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'u1@test',
   '{"full_name":"  Ayşe Yılmaz ","phone":"0532 123 45 67","accepted_terms":"true","accepted_kvkk":"true","accepted_marketing":"true","account_type":"corporate","is_admin":"true"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'u2@test', '{"full_name":"Mehmet Kaya","phone":"12345"}'),
  ('00000000-0000-0000-0000-0000000000a3', 'super@test', '{}');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Telefon biçimi
do $$ begin
  assert core.normalize_phone('0532 123 45 67') = '+905321234567';
  assert core.normalize_phone('532-123-45-67') = '+905321234567';
  assert core.normalize_phone('+90 (532) 123 45 67') = '+905321234567';
  assert core.normalize_phone('00905321234567') = '+905321234567';
  assert core.normalize_phone('12345') is null and core.normalize_phone('0212 123 45 67') is null and core.normalize_phone(null) is null;
end $$;

-- 2) Kayıt tetikleyicisi
do $$ declare p core.profiles; begin
  select * into p from core.profiles where id = '00000000-0000-0000-0000-0000000000a1';
  assert p.full_name = 'Ayşe Yılmaz', 'ad temizlenmeli';
  assert p.phone = '+905321234567' and p.phone_verified_at is null, 'telefon kaydedilir ama doğrulanmaz';
  assert p.account_type = 'individual' and p.status = 'active', 'hesap türü istemciden alınmaz';
  assert (select count(*) from core.consents where user_id = p.id) = 3, 'sözleşme, KVKK ve ticari ileti kaydı olmalı';
  assert (select version from core.consents where user_id = p.id and type = 'terms') = '1';
  assert not exists (select 1 from core.admin_staff where profile_id = p.id), 'yönetici olunamaz';
  select * into p from core.profiles where id = '00000000-0000-0000-0000-0000000000a2';
  assert p.phone is null, 'geçersiz telefon kaydedilmez';
  assert (select count(*) from core.consents where user_id = p.id) = 0, 'onaysız kayıtta onay kaydı yok';
end $$;

-- 3) Anonim üyelik işlevlerini çağıramaz
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  begin perform api.my_profile(); raise exception 'anonim profil okudu';
  exception when insufficient_privilege then null; end;
  begin perform api.accept_consents(false); raise exception 'anonim onay verdi';
  exception when insufficient_privilege then null; end;
  begin perform api.update_my_profile('Ad Soyad', '05321234567'); raise exception 'anonim profil değiştirdi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) Profilim ve onaylarım
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare t jsonb; begin
  t := api.my_profile();
  assert t ->> 'full_name' = 'Ayşe Yılmaz' and t ->> 'phone' = '+905321234567' and (t ->> 'phone_verified')::boolean = false;
  assert (t ->> 'consents_ok')::boolean and (t ->> 'marketing')::boolean, 'onaylar tam görünmeli';
  assert t ->> 'account_type' = 'individual';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ declare t jsonb; begin
  t := api.my_profile();
  assert not (t ->> 'consents_ok')::boolean, 'onaysız kullanıcıda consents_ok yanlış';
  perform api.accept_consents(false);
  assert (api.my_profile() ->> 'consents_ok')::boolean, 'onaydan sonra doğru olmalı';
  assert (select count(*) from core.consents where user_id = auth.uid()) = 2;
  perform api.accept_consents(false);
  assert (select count(*) from core.consents where user_id = auth.uid()) = 2, 'tekrar onay çift kayıt açmamalı';
  perform api.accept_consents(true);
  assert (api.my_profile() ->> 'marketing')::boolean and (select count(*) from core.consents where user_id = auth.uid()) = 3;
  perform api.accept_consents(false);
  assert not (api.my_profile() ->> 'marketing')::boolean, 'ticari ileti geri alınabilir';
  assert (select count(*) from core.consents where user_id = auth.uid()) = 4, 'geri alma da kayıt olur, eski kayıt silinmez';
end $$;
reset role;

-- 5) Sözleşme sürümü değişince yeniden onay gerekir
update core.settings set value = to_jsonb('2'::text) where key = 'legal.terms_version';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  assert not (api.my_profile() ->> 'consents_ok')::boolean, 'yeni sürümde yeniden onay istenmeli';
  perform api.accept_consents(false);
  assert (api.my_profile() ->> 'consents_ok')::boolean;
end $$;
reset role;

-- 6) Profil güncelleme
update core.profiles set phone_verified_at = now() where id = '00000000-0000-0000-0000-0000000000a1';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare v_city smallint; v_dist int; v_other smallint; begin
  select c.id, d.id into v_city, v_dist from core.districts d join core.cities c on c.id = d.city_id order by c.id, d.id limit 1;
  select id into v_other from core.cities where id <> v_city order by id limit 1;
  begin perform api.update_my_profile('Ab', '05321234567'); raise exception 'kısa ad kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.update_my_profile('Ayşe Yılmaz', '123'); raise exception 'geçersiz telefon kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.update_my_profile('Ayşe Yılmaz', '05321234567', v_other, v_dist); raise exception 'başka ilin ilçesi kabul edildi';
  exception when invalid_parameter_value then null; end;
  -- aynı numara: doğrulama korunur
  perform api.update_my_profile('Ayşe Y. Yılmaz', '0532 123 45 67', v_city, v_dist);
  assert (api.my_profile() ->> 'phone_verified')::boolean, 'aynı numarada doğrulama kalmalı';
  assert (api.my_profile() ->> 'full_name') = 'Ayşe Y. Yılmaz' and (api.my_profile() ->> 'city_id')::smallint = v_city;
  -- numara değişince doğrulama sıfırlanır
  perform api.update_my_profile('Ayşe Y. Yılmaz', '0533 999 88 77', v_city, v_dist);
  assert not (api.my_profile() ->> 'phone_verified')::boolean and api.my_profile() ->> 'phone' = '+905339998877';
end $$;
reset role;

-- 7) Kurumsal başvuru: belge yolu yalnızca kendi klasörüm
update core.module_flags set enabled = true where module = 'corporate';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146',
          '00000000-0000-0000-0000-0000000000a2/v.pdf', '00000000-0000-0000-0000-0000000000a1/e.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'başkasının klasörü kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146',
          'docs/v.pdf', 'docs/e.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'klasörsüz yol kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146',
          '00000000-0000-0000-0000-0000000000a1/../a2/v.pdf', '00000000-0000-0000-0000-0000000000a1/e.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
    raise exception 'üst klasöre çıkış kabul edildi';
  exception when invalid_parameter_value then null; end;
  perform api.apply_corporate('Galeri A Otomotiv Ltd', 'Galeri A', 'Kadıköy', '1234567890', 'Ali Veli', '10000000146',
          '00000000-0000-0000-0000-0000000000a1/v.pdf', '00000000-0000-0000-0000-0000000000a1/e.pdf', 34::smallint, (select id from core.districts where city_id = 34 order by id limit 1), 'Test Mah. Test Sok. No:1');
  assert api.my_corporate() ->> 'status' = 'pending';
end $$;
reset role;

-- 8) Kurumsal belge kovası: kendi klasörüne yükler, yalnızca onu görür; yetkili yönetici hepsini görür
do $$ begin
  assert (select not public and file_size_limit = 10485760 from storage.buckets where id = 'corporate-docs'), 'kova özel ve 10 MB sınırlı olmalı';
  assert (select allowed_mime_types from storage.buckets where id = 'corporate-docs') @> array['application/pdf'];
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
insert into storage.objects (bucket_id, name) values ('corporate-docs', '00000000-0000-0000-0000-0000000000a1/v.pdf');
do $$ begin
  begin insert into storage.objects (bucket_id, name) values ('corporate-docs', '00000000-0000-0000-0000-0000000000a2/x.pdf');
    raise exception 'başkasının klasörüne yükledi';
  exception when insufficient_privilege then null; end;
  begin insert into storage.objects (bucket_id, name) values ('corporate-docs', 'kok.pdf');
    raise exception 'klasörsüz yükledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into storage.objects (bucket_id, name) values ('corporate-docs', '00000000-0000-0000-0000-0000000000a2/y.pdf');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 1, 'üye yalnızca kendi belgesini görür';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 2, 'yetkili yönetici hepsini görür';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'aal1');
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 0, 'iki adımlı doğrulama olmadan yönetici görmez';
end $$;
reset role;

-- 9) Genel kontroller
do $$ begin
  assert (select count(*) from finance.reconcile()) = 0;
  raise notice 'TÜM DENEMELER GEÇTİ (0012)';
end $$;
rollback;
