-- 0049 e-posta/SMS sağlayıcı bağlantısı denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1','uye@test'),
  ('00000000-0000-0000-0000-0000000000e3','super@test'),
  ('00000000-0000-0000-0000-0000000000e4','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000e5','genelduzenleyici@test'),
  ('00000000-0000-0000-0000-0000000000e6','ayarduzenleyici@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000e1','Süper', true),
  ('10000000-0000-0000-0000-0000000000e2','Genel izleyici', false),
  ('10000000-0000-0000-0000-0000000000e3','Genel düzenleyici', false),
  ('10000000-0000-0000-0000-0000000000e4','Ayar düzenleyici', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000e2','general','view'),
  ('10000000-0000-0000-0000-0000000000e3','general','edit'),
  ('10000000-0000-0000-0000-0000000000e4','general','view'),
  ('10000000-0000-0000-0000-0000000000e4','settings','edit');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000e3','supere','10000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-0000000000e4','izleyicie','10000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-0000000000e5','genelduze','10000000-0000-0000-0000-0000000000e3'),
  ('00000000-0000-0000-0000-0000000000e6','ayarduze','10000000-0000-0000-0000-0000000000e4');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Katalog: tablo kapalı, ayarlar boş/kapalı başlar
do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'core.provider_secrets'::regclass), 'RLS açık olmalı';
  assert not has_table_privilege('authenticated', 'core.provider_secrets', 'select'), 'istemci okuyamamalı';
  assert (select count(*) from core.settings where key in ('outbox.email_from', 'outbox.email_from_name', 'outbox.sms_sender', 'outbox.site_url')) = 4;
  assert (select value #>> '{}' from core.settings where key = 'outbox.email_from') = '';
  assert not core._outbox_on();
end $$;

-- 2) Gönderici ayar denetimleri
do $$ begin
  begin update core.settings set value = '"degil-eposta"' where key = 'outbox.email_from'; assert false, 'geçersiz e-posta reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"ÇokUzunBaşlıkAdı123"' where key = 'outbox.sms_sender'; assert false, 'uzun/Türkçe başlık reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"http://www.arabamabak.com"' where key = 'outbox.site_url'; assert false, 'http reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"https://www.arabamabak.com/"' where key = 'outbox.site_url'; assert false, 'sonda / reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '5' where key = 'outbox.email_from_name'; assert false, 'sayı reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;
update core.settings set value = '"bildirim@arabamabak.com"' where key = 'outbox.email_from';
update core.settings set value = '"ARABAMABAK"' where key = 'outbox.sms_sender';
update core.settings set value = '"https://www.arabamabak.com"' where key = 'outbox.site_url';

-- 3) Anahtar ekleme: yalnızca ayar düzenleyen; değer yalnızca şifreli saklanır
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');   -- genel düzenleyici, ayar yetkisi yok
do $$ begin
  begin perform api.admin_set_provider_secret('resend.api_key', 're_deneme_anahtari_123'); assert false, 'ayar yetkisi olmayan ekleyemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
do $$ begin
  begin perform api.admin_set_provider_secret('baska.anahtar', 'abcdefghijk'); assert false, 'bilinmeyen anahtar adı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_provider_secret('resend.api_key', 'kisa'); assert false, 'çok kısa değer';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_set_provider_secret('resend.api_key', E'satir\nsatir_uzun_deger'); assert false, 'çok satırlı değer';
  exception when invalid_parameter_value then null; end;
end $$;
select api.admin_set_provider_secret('resend.api_key', 're_deneme_anahtari_123');
select api.admin_set_provider_secret('iletimerkezi.key', 'im_key_deneme_456');
do $$ declare o jsonb; begin
  o := api.admin_provider_overview();
  assert (o ->> 'can_edit_secrets')::boolean;
  assert (select (x ->> 'defined')::boolean from jsonb_array_elements(o -> 'secrets') x where x ->> 'key' = 'resend.api_key');
  assert (select (x ->> 'defined')::boolean from jsonb_array_elements(o -> 'secrets') x where x ->> 'key' = 'iletimerkezi.key');
  assert not (select (x ->> 'defined')::boolean from jsonb_array_elements(o -> 'secrets') x where x ->> 'key' = 'iletimerkezi.hash');
  assert o::text not like '%re_deneme_anahtari_123%', 'değer ekrana dönmemeli';
end $$;
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where action = 'outbox.secret_set') = 2, 'denetim kaydı yazılmalı';
  assert (select count(*) from core.audit_log where action = 'outbox.secret_set' and coalesce(old_value::text, '') || coalesce(new_value::text, '') like '%re_deneme%') = 0, 'değer kayda yazılmamalı';
end $$;
-- veritabanında düz yazı olarak durmaz
do $$ begin
  assert (select count(*) from core.provider_secrets where encode(value_enc, 'escape') like '%re_deneme%') = 0, 'şifreli olmalı';
end $$;

-- 4) İzleyici görür ama değiştiremez; yetkisiz hiçbir şey göremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare o jsonb; begin
  o := api.admin_provider_overview();
  assert not (o ->> 'can_edit_secrets')::boolean;
  begin perform api.admin_clear_provider_secret('resend.api_key'); assert false, 'izleyici silemez';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_outbox_test('email', 'a@b.com'); assert false, 'izleyici deneme gönderemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');   -- sıradan üye
do $$ begin
  begin perform api.admin_provider_overview(); assert false, 'üye göremez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 5) Sunucu işlevleri yalnızca service_role'a açık
do $$ begin
  assert not has_function_privilege('authenticated', 'api.outbox_config(text)', 'execute');
  assert not has_function_privilege('anon', 'api.outbox_config(text)', 'execute');
  assert has_function_privilege('service_role', 'api.outbox_config(text)', 'execute');
  assert not has_function_privilege('authenticated', 'api.outbox_report(boolean, jsonb)', 'execute');
  assert has_function_privilege('service_role', 'api.outbox_report(boolean, jsonb)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_provider_overview()', 'execute');
  assert not has_function_privilege('anon', 'api.admin_set_provider_secret(text, text)', 'execute');
end $$;

-- 6) outbox_config: kapalı / sağlayıcı yok / sağlayıcı var
do $$ declare c jsonb; begin
  c := api.outbox_config('email');
  assert c ->> 'provider' = 'none' and not (c ->> 'enabled')::boolean, 'kuyruk kapalıyken sağlayıcı none döner';
  begin perform api.outbox_config('push'); assert false, 'geçersiz kanal';
  exception when invalid_parameter_value then null; end;
end $$;
update core.settings set value = 'true' where key = 'outbox.enabled';
do $$ declare c jsonb; begin
  c := api.outbox_config('email');
  assert c ->> 'provider' = 'none' and (c ->> 'enabled')::boolean, 'sağlayıcı none iken anahtar verilmez';
  assert c -> 'secrets' is null;
end $$;
update core.settings set value = '"resend"' where key = 'outbox.provider_email';
update core.settings set value = '"iletimerkezi"' where key = 'outbox.provider_sms';
do $$ declare c jsonb; begin
  c := api.outbox_config('email');
  assert c ->> 'provider' = 'resend';
  assert c #>> '{secrets,resend.api_key}' = 're_deneme_anahtari_123', 'anahtar çözülüp verilmeli';
  assert c ->> 'email_from' = 'bildirim@arabamabak.com' and c ->> 'site_url' = 'https://www.arabamabak.com';
  c := api.outbox_config('sms');
  assert c ->> 'provider' = 'iletimerkezi';
  assert c #>> '{secrets,iletimerkezi.key}' = 'im_key_deneme_456';
  assert c #>> '{secrets,iletimerkezi.hash}' is null, 'tanımsız anahtar gelmemeli';
  assert c ->> 'sms_sender' = 'ARABAMABAK';
end $$;

-- durum: eksik anahtar uyarısı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare s jsonb; begin
  s := api.admin_outbox_status();
  assert (s ->> 'keys_email')::boolean, 'resend anahtarı tanımlı';
  assert not (s ->> 'keys_sms')::boolean, 'hash eksik: sms anahtarları tamam değil';
  assert s -> 'last_run' = 'null'::jsonb or s -> 'last_run' is null, 'henüz çalışma yok';
end $$;
reset role;

-- 7) Deneme mesajı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare r jsonb; begin
  begin perform api.admin_outbox_test('push', 'x'); assert false, 'geçersiz kanal';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_outbox_test('email', 'hatali'); assert false, 'geçersiz e-posta';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_outbox_test('sms', '123'); assert false, 'geçersiz telefon';
  exception when invalid_parameter_value then null; end;
  r := api.admin_outbox_test('email', 'Deneme@Firma.com');
  assert (r ->> 'will_send')::boolean, 'kuyruk açık ve sağlayıcı seçili: gönderilecek';
  r := api.admin_outbox_test('sms', '0532 111 22 33');
end $$;
reset role;
do $$ begin
  assert (select to_address from core.outbox where kind = 'test' and channel = 'sms') = '+905321112233';
  assert (select to_address from core.outbox where kind = 'test' and channel = 'email') = 'deneme@firma.com';
  assert (select count(*) from core.audit_log where action = 'outbox.test') = 2;
end $$;

-- sunucu bu satırı alır ve sonucu işler
do $$ declare r core.outbox; n int; begin
  select count(*) into n from api.outbox_claim('email', 10);
  assert n = 1, 'e-posta deneme mesajı alınmalı';
  select * into r from core.outbox where kind = 'test' and channel = 'email';
  assert r.status = 'sending' and r.attempts = 1;
  perform api.outbox_mark(r.id, true, null, 're_mesaj_1');
  assert (select status from core.outbox where id = r.id) = 'sent';
end $$;

-- saatte en çok 10 deneme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
do $$ declare i int; begin
  for i in 1..8 loop perform api.admin_outbox_test('email', 'a' || i || '@firma.com'); end loop;
  begin perform api.admin_outbox_test('email', 'fazla@firma.com'); assert false, '11. deneme reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 8) outbox_report: hata aynı saatte tekrar yazılmaz, düzelme bir kez yazılır
select api.outbox_report(true);
do $$ begin assert (select count(*) from core.job_log where job = 'outbox_send') = 0, 'ilk başarıda kayıt yazılmaz'; end $$;
select api.outbox_report(false, '{"error":"Resend 401"}');
select api.outbox_report(false, '{"error":"Resend 401"}');
do $$ begin
  assert (select count(*) from core.job_log where job = 'outbox_send' and not ok) = 1, 'aynı hata saatte bir kez yazılır';
end $$;
select api.outbox_report(false, '{"error":"Başka hata"}');
do $$ begin assert (select count(*) from core.job_log where job = 'outbox_send' and not ok) = 2, 'farklı hata yazılır'; end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
do $$ declare s jsonb; begin
  s := api.admin_outbox_status();
  assert not (s #>> '{last_run,ok}')::boolean, 'son çalışma hatalı görünmeli';
end $$;
reset role;
select api.outbox_report(true);
select api.outbox_report(true);
do $$ begin
  assert (select count(*) from core.job_log where job = 'outbox_send' and ok) = 1, 'düzelme bir kez yazılır';
  assert (select ok from core.job_log where job = 'outbox_send' order by at desc, id desc limit 1), 'son kayıt başarılı';
end $$;
-- iş sağlığı: düzeldikten sonra uyarı çıkmaz
do $$ declare h jsonb; begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000000e4');
  h := api.admin_health();
  assert not (h::text like '%outbox_send%'), 'düzelen işte uyarı kalmamalı';
end $$;
reset role;

-- 9) Anahtar silme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e6');
select api.admin_clear_provider_secret('iletimerkezi.key');
do $$ begin
  assert not (select (x ->> 'defined')::boolean from jsonb_array_elements(api.admin_provider_overview() -> 'secrets') x where x ->> 'key' = 'iletimerkezi.key');
end $$;
reset role;
do $$ begin assert (select count(*) from core.audit_log where action = 'outbox.secret_clear') = 1; end $$;
do $$ begin assert (api.outbox_config('sms') #>> '{secrets,iletimerkezi.key}') is null, 'silinen anahtar verilmez'; end $$;

-- 10) Tutarlılık
do $$ begin assert (select count(*) from finance.reconcile()) = 0, 'para tutarlılığı bozulmamalı'; end $$;

rollback;
\echo 0049 testi geçti
