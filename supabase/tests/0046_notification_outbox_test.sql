-- 0046 bildirim kuyruğu denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1','uye1@test'),
  ('00000000-0000-0000-0000-0000000000d2','uye2@test'),
  ('00000000-0000-0000-0000-0000000000d3','super@test'),
  ('00000000-0000-0000-0000-0000000000d4','izleyici@test'),
  ('00000000-0000-0000-0000-0000000000d5','duzenleyici@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000d1','Süper', true),
  ('10000000-0000-0000-0000-0000000000d2','Genel izleyici', false),
  ('10000000-0000-0000-0000-0000000000d3','Genel düzenleyici', false);
insert into core.admin_role_permissions values
  ('10000000-0000-0000-0000-0000000000d2','general','view'),
  ('10000000-0000-0000-0000-0000000000d3','general','edit');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000d3','superd','10000000-0000-0000-0000-0000000000d1'),
  ('00000000-0000-0000-0000-0000000000d4','izleyicid','10000000-0000-0000-0000-0000000000d2'),
  ('00000000-0000-0000-0000-0000000000d5','duzenleyicid','10000000-0000-0000-0000-0000000000d3');
update core.profiles set phone = '+905551112233', phone_verified_at = now() where id = '00000000-0000-0000-0000-0000000000d1';
update core.profiles set phone = '+905554445566' where id = '00000000-0000-0000-0000-0000000000d2';   -- doğrulanmamış

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Katalog: tablolar, ayarlar, kapalı başlangıç
do $$ begin
  assert (select count(*) from core.settings where key like 'outbox.kind.%') = 11, '11 olay ayarı olmalı';
  assert not core._outbox_on(), 'kuyruk kapalı başlamalı';
  assert (select value #>> '{}' from core.settings where key = 'outbox.provider_email') = 'none';
  assert (select relrowsecurity from pg_class where oid = 'core.outbox'::regclass);
  assert (select relrowsecurity from pg_class where oid = 'core.notify_prefs'::regclass);
end $$;

-- 2) Kapalıyken bildirim kuyruğa düşmez
select core.notify('00000000-0000-0000-0000-0000000000d1', 'withdraw', 'Test 1', 'gövde', '/cuzdan', 'k1');
do $$ begin
  assert (select count(*) from core.notifications where dedupe_key = 'k1') = 1, 'zil bildirimi düşmeli';
  assert (select count(*) from core.outbox) = 0, 'kapalıyken kuyruk boş kalmalı';
end $$;

-- 3) Ayar denetimleri
do $$ begin
  begin update core.settings set value = '"herkes"' where key = 'outbox.kind.withdraw'; assert false, 'geçersiz kanal reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"Büyük Harf"' where key = 'outbox.provider_email'; assert false, 'geçersiz sağlayıcı adı reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '0' where key = 'outbox.max_attempts'; assert false, 'sıfır deneme reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;

-- 4) Açık ama olay kanalı none: kuyruğa düşmez; sonra 'both'
update core.settings set value = 'true' where key = 'outbox.enabled';
select core.notify('00000000-0000-0000-0000-0000000000d1', 'withdraw', 'Test 2', 'gövde', '/cuzdan', 'k2');
do $$ begin assert (select count(*) from core.outbox) = 0, 'none iken kuyruk boş kalmalı'; end $$;

update core.settings set value = '"both"' where key = 'outbox.kind.withdraw';
update core.settings set value = '"both"' where key = 'outbox.kind.price_drop';
select core.notify('00000000-0000-0000-0000-0000000000d1', 'withdraw', 'İade alındı', 'gövde', '/cuzdan', 'k3');
do $$ begin
  assert (select count(*) from core.outbox where dedupe_key like '%k3') = 2, 'doğrulanmış telefon + e-posta: 2 kayıt';
  assert (select to_address from core.outbox where channel = 'email' and dedupe_key like '%k3') = 'uye1@test';
  assert (select to_address from core.outbox where channel = 'sms' and dedupe_key like '%k3') = '+905551112233';
end $$;
-- aynı bildirim ikinci kez kuyruğa girmez
select core.notify('00000000-0000-0000-0000-0000000000d1', 'withdraw', 'İade alındı', 'gövde', '/cuzdan', 'k3');
do $$ begin assert (select count(*) from core.outbox where dedupe_key like '%k3') = 2, 'çift kayıt olmamalı'; end $$;

-- doğrulanmamış telefona SMS gitmez, e-posta gider
select core.notify('00000000-0000-0000-0000-0000000000d2', 'withdraw', 'İade alındı', 'gövde', '/cuzdan', 'k4');
do $$ begin
  assert (select count(*) from core.outbox where user_id = '00000000-0000-0000-0000-0000000000d2' and channel = 'sms') = 0, 'doğrulanmamış telefona SMS yok';
  assert (select count(*) from core.outbox where user_id = '00000000-0000-0000-0000-0000000000d2' and channel = 'email') = 1;
end $$;

-- 5) Üye tercihi: kapalıysa zorunlu olmayan gitmez, zorunlu (withdraw) yine gider
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select api.set_notify_prefs(false, false);
do $$ declare p jsonb; begin
  p := api.my_notify_prefs();
  assert (p ->> 'email_enabled')::boolean = false and (p ->> 'sms_enabled')::boolean = false;
  assert (p ->> 'phone_verified')::boolean = true and p ->> 'email' = 'uye1@test';
end $$;
reset role;
select core.notify('00000000-0000-0000-0000-0000000000d1', 'price_drop', 'Fiyat düştü', 'x', '/ilan/1', 'k5');
select core.notify('00000000-0000-0000-0000-0000000000d1', 'withdraw', 'İade ödendi', 'x', '/cuzdan', 'k6');
do $$ begin
  assert (select count(*) from core.outbox where dedupe_key like '%k5') = 0, 'tercih kapalı: fiyat bildirimi gitmemeli';
  assert (select count(*) from core.outbox where dedupe_key like '%k6') = 2, 'zorunlu bildirim tercihe bakmaz';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  begin perform api.set_notify_prefs(null, true); assert false, 'boş tercih reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 6) Doğrudan insert (core.notifications) de kuyruğa düşer: trigger
update core.notify_prefs set email_enabled = true, sms_enabled = true where user_id = '00000000-0000-0000-0000-0000000000d1';
insert into core.notifications (user_id, kind, title, body, link, dedupe_key)
values ('00000000-0000-0000-0000-0000000000d1', 'price_drop', 'Doğrudan', 'x', '/ilan/2', 'k7');
do $$ begin assert (select count(*) from core.outbox where dedupe_key like '%k7') = 2, 'doğrudan eklenen bildirim de kuyruğa düşmeli'; end $$;

-- 7) Personel bildirim adresi (yalnızca süper) ve yönetici uyarıları
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ begin
  begin perform api.admin_staff_notify_set('00000000-0000-0000-0000-0000000000d3', 'a@b.com', null, true); assert false, 'süper değilse reddedilmeli';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_staff_notify_list(); assert false, 'süper değilse liste de reddedilmeli';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  begin perform api.admin_staff_notify_set('00000000-0000-0000-0000-0000000000d3', 'hatali', null, true); assert false, 'geçersiz e-posta';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_staff_notify_set('00000000-0000-0000-0000-0000000000d3', null, '123', true); assert false, 'geçersiz telefon';
  exception when invalid_parameter_value then null; end;
end $$;
select api.admin_staff_notify_set('00000000-0000-0000-0000-0000000000d3', 'Yonetici@Firma.com', '0532 111 22 33', true);
select api.admin_staff_notify_set('00000000-0000-0000-0000-0000000000d5', 'duz@firma.com', null, false);
do $$ declare l jsonb; begin
  l := api.admin_staff_notify_list();
  assert jsonb_array_length(l) = 3;
  assert (select x ->> 'notify_email' from jsonb_array_elements(l) x where x ->> 'username' = 'superd') = 'yonetici@firma.com', 'e-posta küçük harf';
  assert (select x ->> 'notify_phone' from jsonb_array_elements(l) x where x ->> 'username' = 'superd') = '+905321112233';
end $$;
reset role;

update core.settings set value = '"email"' where key = 'outbox.kind.admin_alert';
do $$ declare n int; begin
  n := core.notify_admins('admin_alert', 'Deneme uyarı', 'x', '/isler', 'u1');
  assert n = 1, 'yalnızca uyarısı açık ve adresi olan 1 personele gitmeli (süper)';
  assert (select to_address from core.outbox where dedupe_key like 'a:%u1') = 'yonetici@firma.com';
  assert core.notify_admins('admin_alert', 'Deneme uyarı', 'x', '/isler', 'u1') = 0, 'aynı uyarı ikinci kez gitmemeli';
end $$;

-- 8) Uyarı taraması: hatalı iş ve yeni iade talebi
insert into core.job_log (job, ok, detail) values ('lifecycle', false, '{"error":"deneme hatası"}');
select core.cron_alert_scan();
select core.cron_alert_scan();
do $$ begin
  assert (select count(*) from core.outbox where kind = 'admin_alert' and subject like 'Zamanlanmış iş hata verdi: lifecycle') = 1, 'hatalı iş için tek uyarı (saatte bir)';
end $$;

-- 9) Admin kuyruk ekranı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4');
do $$ declare s jsonb; l jsonb; begin
  s := api.admin_outbox_status();
  assert (s ->> 'enabled')::boolean and s ->> 'provider_email' = 'none';
  assert (s ->> 'pending_email')::int >= 1;
  l := api.admin_outbox('pending', null, 50, 0);
  assert (l ->> 'total')::int > 0;
  assert not (l -> 'items' -> 0 ->> 'can_edit')::boolean, 'izleyici düzenleyemez';
  assert l -> 'items' -> 0 ->> 'to' not like '%uye1@test%', 'adres maskeli olmalı';
  assert (api.admin_outbox('pending', 'Fiyat', 50, 0) ->> 'total')::int >= 0;
  begin perform api.admin_outbox_cancel(1); assert false, 'izleyici iptal edemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 10) Sunucu işi: sağlayıcı yokken claim boş döner; sonra gönderim akışı
do $$ begin assert (select count(*) from api.outbox_claim('email', 10)) = 0, 'sağlayıcı none iken claim boş'; end $$;
update core.settings set value = '"deneme"' where key = 'outbox.provider_email';
do $$ declare c int; r core.outbox; begin
  select count(*) into c from core.outbox where channel = 'email' and status = 'pending';
  assert c > 0;
  select * into r from api.outbox_claim('email', 1);
  assert r.status = 'sending' and r.attempts = 1, 'claim kilitler ve deneme sayar';
  perform api.outbox_mark(r.id, true, null, 'prov-1');
  assert (select status from core.outbox where id = r.id) = 'sent' and (select sent_at is not null from core.outbox where id = r.id);
  -- başarısız: yeniden sıraya girer, en çok deneme sonunda failed
  select * into r from api.outbox_claim('email', 1);
  perform api.outbox_mark(r.id, false, 'geçici hata');
  assert (select status from core.outbox where id = r.id) = 'pending' and (select next_try_at > now() from core.outbox where id = r.id), 'başarısız: ileri saatte tekrar denenecek';
  update core.outbox set attempts = 5, status = 'sending' where id = r.id;
  perform api.outbox_mark(r.id, false, 'kalıcı hata');
  assert (select status from core.outbox where id = r.id) = 'failed', '5. denemeden sonra failed';
  -- kanal doğrulaması
  begin perform api.outbox_claim('fax', 1); assert false, 'geçersiz kanal'; exception when invalid_parameter_value then null; end;
  -- yeniden dene (yönetici)
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000d5', 'aal', 'aal2')::text, true);
  set local role authenticated;
  perform api.admin_outbox_retry(r.id);
  reset role;
  assert (select status from core.outbox where id = r.id) = 'pending' and (select attempts from core.outbox where id = r.id) = 0;
  set local role authenticated;
  perform api.admin_outbox_cancel(r.id);
  reset role;
  assert (select status from core.outbox where id = r.id) = 'cancelled';
  set local role authenticated;
  begin perform api.admin_outbox_cancel(r.id); assert false, 'bekleyen değilse iptal edilemez'; exception when invalid_parameter_value then null; end;
  reset role;
end $$;

-- 11) Süre dolumu ve temizlik
update core.outbox set created_at = now() - interval '3 days' where status = 'pending' and channel = 'sms';
select core.cron_outbox_cleanup();
do $$ begin assert (select count(*) from core.outbox where channel = 'sms' and status = 'pending') = 0, 'eski bekleyen SMS süresi dolmalı'; end $$;
update core.outbox set created_at = now() - interval '400 days' where status = 'sent';
select core.cron_outbox_cleanup();
do $$ begin assert (select count(*) from core.outbox where status = 'sent') = 0, 'eski gönderilmişler temizlenmeli'; end $$;

-- 12) Yetkiler
do $$ begin
  assert has_function_privilege('service_role', 'api.outbox_claim(text,integer)', 'execute');
  assert not has_function_privilege('authenticated', 'api.outbox_claim(text,integer)', 'execute');
  assert not has_function_privilege('anon', 'api.outbox_mark(bigint,boolean,text,text)', 'execute');
  assert not has_function_privilege('authenticated', 'api.outbox_mark(bigint,boolean,text,text)', 'execute');
  assert not has_function_privilege('anon', 'api.my_notify_prefs()', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_outbox(text,text,integer,integer)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_staff_notify_set(uuid,text,text,boolean)', 'execute');
  assert not has_function_privilege('authenticated', 'core.notify_admins(text,text,text,text,text)', 'execute');
  assert not has_function_privilege('authenticated', 'core.cron_alert_scan()', 'execute');
  assert not has_table_privilege('authenticated', 'core.outbox', 'select');
  assert not has_table_privilege('authenticated', 'core.notify_prefs', 'select');
end $$;

select 'TÜM DENEMELER GEÇTİ (0046)' as sonuc;
rollback;
