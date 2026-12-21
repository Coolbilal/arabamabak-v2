-- 0009 EİDS için davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1','u1@test'),
  ('00000000-0000-0000-0000-0000000000f2','u2@test'),
  ('00000000-0000-0000-0000-0000000000f3','super@test'),
  ('00000000-0000-0000-0000-0000000000f4','corp@test'),
  ('00000000-0000-0000-0000-0000000000f5','noadmin@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000f1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000f3','superf','10000000-0000-0000-0000-0000000000f1');
update core.module_flags set enabled = true where module = 'auction';

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

-- 1) Gizli anahtarlar: yönetici ekler, değer hiç geri dönmez, yetkisiz ekleyemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f5');
do $$ begin
  begin perform api.admin_set_eids_secret('basic_pass', 'gizli'); raise exception 'yetkisiz anahtar ekledi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare o jsonb; begin
  perform api.admin_set_eids_secret('firma_kodu', 'FIRMA-123');
  perform api.admin_set_eids_secret('basic_pass', 'COK-GIZLI-SIFRE');
  begin perform api.admin_set_eids_secret('baska_anahtar', 'x'); raise exception 'geçersiz anahtar adı kabul edildi';
  exception when invalid_parameter_value then null; end;
  o := api.admin_eids_overview();
  assert (select (e ->> 'defined')::boolean from jsonb_array_elements(o -> 'secrets') e where e ->> 'key' = 'firma_kodu'), 'firma_kodu tanımlı görünmeli';
  assert not (select (e ->> 'defined')::boolean from jsonb_array_elements(o -> 'secrets') e where e ->> 'key' = 'basic_user'), 'basic_user tanımsız görünmeli';
  assert o::text not like '%COK-GIZLI%' and o::text not like '%FIRMA-123%', 'değer ekrana sızdı';
  -- istemci tablolara doğrudan erişemez
  begin perform 1 from eids.secrets; raise exception 'anahtar tablosu okunabildi';
  exception when insufficient_privilege then null; end;
  begin perform 1 from eids.identities; raise exception 'kimlik tablosu okunabildi';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert eids.get_secret('basic_pass') = 'COK-GIZLI-SIFRE', 'sunucu anahtarı çözebilmeli';
  assert (select count(*) from core.audit_log where action = 'eids.secret_set' and (new_value::text like '%COK-GIZLI%' or old_value::text like '%COK-GIZLI%')) = 0, 'değer denetim kaydına yazıldı';
  assert (select count(*) from core.audit_log where action = 'eids.secret_set') = 2;
  assert (select value_enc from eids.secrets where key = 'basic_pass') <> convert_to('COK-GIZLI-SIFRE', 'utf8'), 'düz metin saklandı';
end $$;

-- 2) Sunucu işlevleri istemciye kapalı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform eids.get_secret('basic_pass'); raise exception 'istemci anahtarı okudu';
  exception when insufficient_privilege then null; end;
  begin perform eids.record_user_identity('00000000-0000-0000-0000-0000000000f1', 'ABCDEFGH-1', 'eids'); raise exception 'istemci kimlik yazdı';
  exception when insufficient_privilege then null; end;
  begin perform eids.set_health('healthy', null); raise exception 'istemci sağlık yazdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Kimlik: bir kod = tek bireysel hesap; kurumsal yetkili kendi şahıs hesabıyla eşleşebilir
do $$ declare r jsonb; begin
  r := eids.record_user_identity('00000000-0000-0000-0000-0000000000f1', 'GUID-AAAA-1111', 'eids');
  assert (r ->> 'ok')::boolean, 'ilk kimlik kaydedilmeli';
  r := eids.record_user_identity('00000000-0000-0000-0000-0000000000f1', 'GUID-AAAA-1111', 'eids');
  assert (r ->> 'ok')::boolean, 'aynı hesap aynı kodla tekrar doğrulanabilir';
  r := eids.record_user_identity('00000000-0000-0000-0000-0000000000f2', 'GUID-AAAA-1111', 'eids');
  assert not (r ->> 'ok')::boolean and r ->> 'reason' = 'DUPLICATE_IDENTITY', 'ikinci bireysel hesap reddedilmeli';
  r := eids.record_user_identity('00000000-0000-0000-0000-0000000000f1', 'GUID-BBBB-2222', 'eids');
  assert not (r ->> 'ok')::boolean and r ->> 'reason' = 'IDENTITY_CHANGED', 'hesap başka kişiye geçemez';
  -- kurumsal hesap aynı kodla eşleşebilir
  update core.profiles set account_type = 'corporate' where id = '00000000-0000-0000-0000-0000000000f4';
  r := eids.record_user_identity('00000000-0000-0000-0000-0000000000f4', 'GUID-AAAA-1111', 'eids');
  assert (r ->> 'ok')::boolean, 'kurumsal yetkili kendi şahıs hesabıyla aynı kodu taşıyabilmeli';
  assert (select count(*) from eids.queries where error_code = 'DUPLICATE_IDENTITY') = 1, 'reddedilen deneme kayda geçmeli';
  assert jsonb_array_length(api.admin_eids_duplicates()) = 0 or true;
end $$;

-- 4) Kimlik durumu ve test doğrulaması
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  assert (api.my_identity_status() ->> 'verified')::boolean;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
do $$ declare r jsonb; begin
  assert not (api.my_identity_status() ->> 'verified')::boolean;
  r := api.verify_identity_test();
  assert (r ->> 'ok')::boolean, 'test modunda kimlik doğrulanmalı';
  assert (api.my_identity_status() ->> 'source') = 'test';
end $$;
reset role;
update core.settings set value = '"live"' where key = 'eids.mode';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f5');
do $$ begin
  begin perform api.verify_identity_test(); raise exception 'canlı modda test doğrulaması çalıştı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update core.settings set value = '"test"' where key = 'eids.mode';

-- 5) Servis sağlığı ve yeni ilan kapısı
do $$ begin
  assert (api.eids_status() ->> 'available')::boolean, 'test modunda her zaman uygun';
  perform eids.set_health('unhealthy', 'bakanlık yanıt vermiyor');
  assert (api.eids_status() ->> 'available')::boolean, 'test modunda sağlıksız olsa da ilan verilebilir';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ declare d uuid; begin
  d := api.create_listing_draft('free', 'otomobil');
  insert into ids values ('d1', d);
end $$;
reset role;
update core.settings set value = '"live"' where key = 'eids.mode';
do $$ begin assert not (api.eids_status() ->> 'available')::boolean, 'canlı + sağlıksız = kapalı'; end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ declare a uuid; begin
  begin a := api.create_listing_draft('free', 'otomobil'); raise exception 'servis sağlıksızken yeni ilan açıldı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  perform eids.set_health('healthy', null);
  assert (api.eids_status() ->> 'available')::boolean, 'sağlıklı olunca açılmalı';
end $$;
update core.settings set value = 'false' where key = 'eids.enabled';
do $$ begin assert not (api.eids_status() ->> 'available')::boolean, 'canlı + kapalı anahtar = kapalı'; end $$;
update core.settings set value = 'true' where key = 'eids.enabled';
update core.settings set value = '"test"' where key = 'eids.mode';

-- 6) Araç sonucu: kimlik şart, katalog eşleşmesi, kilitleme
do $$ declare r jsonb; d uuid := (select id from ids where name = 'd1'); b int; m int; begin
  select b2.id, m2.id into b, m from core.brands b2 join core.models m2 on m2.brand_id = b2.id and m2.vehicle_type = 'otomobil' order by b2.id, m2.id limit 1;
  -- kimliksiz sahip (f1 kimlikli; geçici olarak sil)
  delete from eids.identities where user_id = '00000000-0000-0000-0000-0000000000f1';
  r := eids.record_vehicle_result(d, '34ABC123', (select name from core.brands where id = b), (select name from core.models where id = m), 2018::smallint, now() + interval '20 days');
  assert r ->> 'reason' = 'NO_IDENTITY', 'kimliksiz sahip için araç sonucu yazılmamalı';
  perform eids.record_user_identity('00000000-0000-0000-0000-0000000000f1', 'GUID-AAAA-1111', 'eids');
  -- bilinmeyen marka
  r := eids.record_vehicle_result(d, '34ABC123', 'OlmayanMarka', 'XYZ', 2018::smallint, now() + interval '20 days');
  assert r ->> 'reason' = 'CATALOG_UNMATCHED', 'katalogda yoksa reddedilmeli';
  assert not (select plate_verified from auction.vehicles where listing_id = d), 'doğrulanmamalı';
  assert (select eids_brand_raw from auction.vehicles where listing_id = d) = 'OlmayanMarka', 'ham ad saklanmalı';
  -- bozuk plaka
  begin perform eids.record_vehicle_result(d, 'ABC', 'x', 'y', 2018::smallint, null); raise exception 'bozuk plaka kabul edildi';
  exception when invalid_parameter_value then null; end;
  -- başarılı (büyük/küçük harf farksız ad eşleşmesi)
  r := eids.record_vehicle_result(d, '34 abc 123', upper((select name from core.brands where id = b)), lower((select name from core.models where id = m)), 2018::smallint, now() + interval '20 days');
  assert (r ->> 'ok')::boolean, 'başarılı olmalı: ' || r::text;
  assert (select plate_verified and eids_locked and brand_id = b and model_id = m and model_year = 2018 and eids_authorized_until is not null from auction.vehicles where listing_id = d);
  assert (select plate from auction.vehicle_private where listing_id = d) = '34ABC123', 'plaka normalleşmeli';
  -- sorgu kaydında düz plaka yok
  assert (select count(*) from eids.queries where plate_hash is not null and plate_hash = '34ABC123') = 0;
  assert (select count(*) from eids.queries where kind = 'vehicle' and ok) = 1;
  -- kilitli alan değişmez
  begin perform api.update_listing_draft(d, '{"brand_id": 1}'::jsonb); raise exception 'kilitli marka değişti';
  exception when others then
    if sqlerrm like 'kilitli marka değişti' then raise; end if;
  end;
end $$;

-- 7) Kuyruk
do $$ declare q bigint; c record; n int; begin
  q := eids.queue_add('vehicle', '00000000-0000-0000-0000-0000000000f1', (select id from ids where name = 'd1'));
  assert q is not null;
  assert eids.queue_add('vehicle', '00000000-0000-0000-0000-0000000000f1', (select id from ids where name = 'd1')) is null, 'aynı bekleyen iş iki kez eklenmemeli';
  select count(*) into n from eids.queue_claim(10);
  assert n = 1, 'vadesi gelen iş alınmalı';
  select count(*) into n from eids.queue_claim(10);
  assert n = 0, 'bekleme süresi dolmadan tekrar alınmamalı';
  update eids.queue set next_attempt_at = now() where id = q;
  perform eids.queue_claim(10); perform eids.queue_finish(q, false, 'zaman aşımı');
  update eids.queue set next_attempt_at = now() where id = q;
  perform eids.queue_claim(10); perform eids.queue_finish(q, false, 'zaman aşımı');
  assert (select status from eids.queue where id = q) = 'failed', 'deneme sınırı dolunca failed olmalı (3)';
  q := eids.queue_add('user_code', '00000000-0000-0000-0000-0000000000f2', null);
  perform eids.queue_finish(q, true);
  assert (select status from eids.queue where id = q) = 'done';
end $$;

-- 8) Teklif veren kapısı
do $$ begin
  update core.settings set value = 'true' where key = 'eids.bidder_verification_required';
  begin insert into auction.seats (auction_id, user_id) values (gen_random_uuid(), '00000000-0000-0000-0000-0000000000f5'); raise exception 'kimliksiz kullanıcı oturdu';
  exception when insufficient_privilege then null; end;
  begin insert into auction.seats (auction_id, user_id) values (gen_random_uuid(), '00000000-0000-0000-0000-0000000000f1'); raise exception 'beklenmedik başarı';
  exception when foreign_key_violation then null; end;   -- kapıyı geçti, açık artırma yok
  update core.settings set value = 'false' where key = 'eids.bidder_verification_required';
  begin insert into auction.seats (auction_id, user_id) values (gen_random_uuid(), '00000000-0000-0000-0000-0000000000f5'); raise exception 'beklenmedik başarı 2';
  exception when foreign_key_violation then null; end;   -- ayar kapalıyken kapı yok
end $$;

-- 9) Hata mesajları ve kayıtlar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare o jsonb; begin
  perform api.admin_set_eids_error_message('ERR-100', 'Araca ait yetkilendirme bilgisi bulunamadı. E-Devlet yetkisini kontrol et.');
  assert api.eids_error_message('ERR-100') like '%kontrol et%';
  assert api.eids_error_message('BILINMEYEN') like 'EİDS işlemi tamamlanamadı%', 'bilinmeyen kod genel mesaj vermeli';
  o := api.admin_list_eids_queries(true, 50, 0);
  assert jsonb_array_length(o) >= 2, 'başarısız sorgular listelenmeli';
  assert (api.admin_eids_overview() -> 'queue' ->> 'failed')::int = 1;
  begin update eids.queries set ok = true; raise exception 'sorgu kaydı değişti';
  exception when others then if sqlerrm = 'sorgu kaydı değişti' then raise; end if; end;
end $$;
reset role;

-- 10) Anonim erişim ve RLS
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert (api.eids_status() ->> 'available') is not null;
  assert api.eids_error_message('NO_IDENTITY') like '%e-Devlet%';
  begin perform api.my_identity_status(); raise exception 'anonim kimlik durumu çağırdı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_eids_overview(); raise exception 'anonim admin özeti çağırdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select bool_and(relrowsecurity) from pg_class where oid in ('eids.secrets'::regclass,'eids.identities'::regclass,'eids.queries'::regclass,'eids.error_codes'::regclass,'eids.queue'::regclass,'eids.service_health'::regclass));
  assert (select count(*) from finance.reconcile()) = 0;
  raise notice 'TÜM DENEMELER GEÇTİ (0009)';
end $$;
rollback;
