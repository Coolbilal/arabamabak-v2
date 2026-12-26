-- 0051 çerez ayarları denemeleri (0001-0051 zincirinden sonra)
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','u1@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Başlangıç değerleri ve herkese açık okuma
do $$ declare p jsonb; begin
  assert (select count(*) from core.settings where key like 'cookie.%' and is_public) = 14, '14 herkese açık çerez ayarı olmalı';
  assert (select count(*) from core.settings where key like 'cookie.%' and not is_public) = 1, 'dakikalık sınır gizli olmalı';
  assert (select value from core.settings where key = 'cookie.ga_id') = '""'::jsonb, 'Analytics kimliği boş başlamalı';
  assert (select value from core.settings where key = 'cookie.version') = '1'::jsonb, 'sürüm 1 ile başlamalı';
  assert jsonb_array_length((select value from core.settings where key = 'cookie.list')) = 5, 'başlangıç çerez listesi 5 satır';
  p := api.get_public_settings();
  assert p ? 'cookie.banner_text' and p ? 'cookie.list' and not (p ? 'cookie.record_rate_per_minute'), 'herkese açık okuma doğru olmalı';
end $$;

-- 2) Doğrulama tetikleyicisi
do $$ begin
  update core.settings set value = '"G-ABC123XYZ4"' where key = 'cookie.ga_id';
  update core.settings set value = '""' where key = 'cookie.ga_id';
  begin update core.settings set value = '"UA-12345"' where key = 'cookie.ga_id'; raise exception 'UA kimliği kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"g-abc123xyz4"' where key = 'cookie.ga_id'; raise exception 'küçük harf kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"G-ABC\"><script>"' where key = 'cookie.ga_id'; raise exception 'işaret kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"yes"' where key = 'cookie.banner_enabled'; raise exception 'metin kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = 'false' where key = 'cookie.banner_enabled';
  update core.settings set value = 'true' where key = 'cookie.banner_enabled';

  begin update core.settings set value = '"<b>Kabul</b>"' where key = 'cookie.btn_accept'; raise exception '< kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"   "' where key = 'cookie.btn_accept'; raise exception 'boş düğme kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = to_jsonb(repeat('a', 25)) where key = 'cookie.btn_accept'; raise exception 'uzun düğme kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = to_jsonb(repeat('a', 401)) where key = 'cookie.banner_text'; raise exception 'uzun şerit metni kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = to_jsonb(repeat('a', 400)) where key = 'cookie.banner_text';
  update core.settings set value = '"Sitemizi geliştirmek için istatistik çerezleri kullanıyoruz. Zorunlu çerezler her zaman açıktır."' where key = 'cookie.banner_text';

  -- sürüm yalnızca artar
  update core.settings set value = '2' where key = 'cookie.version';
  begin update core.settings set value = '1' where key = 'cookie.version'; raise exception 'sürüm geri alındı';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"3"' where key = 'cookie.version'; raise exception 'metin sürüm kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '2.5' where key = 'cookie.version'; raise exception 'ondalık sürüm kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '1' where key = 'cookie.version' and false;

  begin update core.settings set value = '5' where key = 'cookie.record_rate_per_minute'; raise exception 'çok düşük sınır kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '20000' where key = 'cookie.record_rate_per_minute'; raise exception 'çok yüksek sınır kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '10' where key = 'cookie.record_rate_per_minute';
  update core.settings set value = '300' where key = 'cookie.record_rate_per_minute';

  -- çerez listesi
  update core.settings set value = '[{"name":"_ga","purpose":"Ölçüm","duration":"2 yıl","category":"statistics","provider":"Google"}]' where key = 'cookie.list';
  update core.settings set value = '[]' where key = 'cookie.list';
  begin update core.settings set value = '{}' where key = 'cookie.list'; raise exception 'nesne kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a b","purpose":"x","duration":"x","category":"necessary","provider":"x"}]' where key = 'cookie.list'; raise exception 'boşluklu ad kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a","purpose":"x","duration":"x","category":"marketing","provider":"x"}]' where key = 'cookie.list'; raise exception 'bilinmeyen tür kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a","purpose":"<x>","duration":"x","category":"necessary","provider":"x"}]' where key = 'cookie.list'; raise exception '< kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a","purpose":"x","duration":"x","category":"necessary"}]' where key = 'cookie.list'; raise exception 'eksik alan kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a","purpose":"x","duration":"x","category":"necessary","provider":"x","extra":"y"}]' where key = 'cookie.list'; raise exception 'fazla alan kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[{"name":"a","purpose":"","duration":"x","category":"necessary","provider":"x"}]' where key = 'cookie.list'; raise exception 'boş amaç kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin
    update core.settings set value = (select jsonb_agg('{"name":"a","purpose":"x","duration":"x","category":"necessary","provider":"x"}'::jsonb) from generate_series(1, 51)) where key = 'cookie.list';
    raise exception '51 satır kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
-- listeyi başlangıç haline döndür (deneme içinde)
update core.settings set value = '[{"name":"ab_consent","purpose":"x","duration":"12 ay","category":"necessary","provider":"arabamabak.com"},{"name":"_ga","purpose":"x","duration":"2 yıl","category":"statistics","provider":"Google Analytics"}]' where key = 'cookie.list';
update core.settings set value = '1' where key = 'cookie.version' and false;

-- 3) Tablo istemciye kapalı, kayıt silinmez ve değişmez
do $$ begin
  assert not has_table_privilege('anon', 'core.cookie_consents', 'select'), 'anon tabloyu okuyamamalı';
  assert not has_table_privilege('anon', 'core.cookie_consents', 'insert'), 'anon doğrudan yazamamalı';
  assert not has_table_privilege('authenticated', 'core.cookie_consents', 'select'), 'üye tabloyu okuyamamalı';
  assert (select relrowsecurity from pg_class where oid = 'core.cookie_consents'::regclass), 'RLS açık olmalı';
  assert has_function_privilege('anon', 'api.record_cookie_consent(uuid, integer, boolean)', 'execute'), 'anon kaydedebilmeli';
  assert not has_function_privilege('anon', 'api.admin_cookie_stats(integer)', 'execute'), 'anon istatistiğe ulaşamamalı';
  assert not has_function_privilege('anon', 'api.admin_cookie_ask_again()', 'execute'), 'anon yeniden sor çağıramamalı';
end $$;

-- 4) Anonim kayıt (sürüm şu an 2: yukarıda artırıldı)
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare cur int; ok boolean; begin
  select (value #>> '{}')::int into cur from core.settings where key = 'cookie.version';
  assert cur = 2, 'sürüm 2 olmalı';
  ok := api.record_cookie_consent('11111111-1111-1111-1111-111111111111', 2, true);
  assert ok, 'kayıt alınmalı';
  assert not api.record_cookie_consent('11111111-1111-1111-1111-111111111111', 1, true), 'eski sürüm reddedilmeli';
  assert not api.record_cookie_consent('11111111-1111-1111-1111-111111111111', 3, true), 'gelecek sürüm reddedilmeli';
  assert not api.record_cookie_consent(null, 2, true), 'kimliksiz reddedilmeli';
  assert not api.record_cookie_consent('11111111-1111-1111-1111-111111111112', null, true), 'sürümsüz reddedilmeli';
  assert not api.record_cookie_consent('11111111-1111-1111-1111-111111111112', 2, null), 'seçimsiz reddedilmeli';
  begin perform 1 from core.cookie_consents; raise exception 'anon tabloyu okudu';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- aynı ziyaretçi en çok 10 kez
set local role anon;
do $$ declare i int; ok boolean; n int := 1; begin
  -- yukarıda 1 kayıt var; 9 tane daha alınır, 11. reddedilir
  for i in 1..9 loop
    ok := api.record_cookie_consent('11111111-1111-1111-1111-111111111111', 2, (i % 2 = 0));
    assert ok, 'aynı ziyaretçi ' || i || '. değişiklik alınmalı';
  end loop;
  assert not api.record_cookie_consent('11111111-1111-1111-1111-111111111111', 2, true), 'on birinci kayıt reddedilmeli';
end $$;
reset role;

-- kayıt kapalıyken alınmaz
update core.settings set value = 'false' where key = 'cookie.store_consent';
set local role anon;
do $$ begin
  assert not api.record_cookie_consent('22222222-2222-2222-2222-222222222222', 2, true), 'kayıt kapalıyken alınmamalı';
end $$;
reset role;
update core.settings set value = 'true' where key = 'cookie.store_consent';

-- değişmezlik
do $$ begin
  begin update core.cookie_consents set statistics = not statistics; raise exception 'kayıt değiştirildi';
  exception when insufficient_privilege then null; end;
  begin delete from core.cookie_consents; raise exception 'kayıt silindi';
  exception when insufficient_privilege then null; end;
end $$;

-- 5) İstatistik: ziyaretçi başına en son seçim sayılır
set local session_replication_role = replica;
delete from core.cookie_consents;
set local session_replication_role = origin;
insert into core.cookie_consents (visitor_id, version, statistics, created_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 2, true,  now() - interval '2 hours'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 2, false, now() - interval '2 hours'),
  ('aaaaaaaa-0000-0000-0000-000000000003', 2, true,  now() - interval '3 hours'),
  ('aaaaaaaa-0000-0000-0000-000000000003', 2, false, now() - interval '1 hour'),   -- fikrini değiştirdi: reddetti
  ('aaaaaaaa-0000-0000-0000-000000000004', 1, true,  now() - interval '40 days'),  -- eski sürüm, pencere dışı
  ('aaaaaaaa-0000-0000-0000-000000000005', 1, false, now() - interval '5 days');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_cookie_stats(); raise exception 'yetkisiz istatistiği gördü';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_cookie_ask_again(); raise exception 'yetkisiz sürümü artırdı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare s jsonb; v int; begin
  s := api.admin_cookie_stats(30);
  assert (s ->> 'current_version')::int = 2 and (s ->> 'store_enabled')::boolean, 'sürüm ve saklama bilgisi';
  assert (s #>> '{current,accepted}')::int = 1 and (s #>> '{current,rejected}')::int = 2, 'güncel sürüm: 1 kabul, 2 red (son seçim sayılır)';
  -- 30 günlük pencere: sürüm 2'de 3 ziyaretçi + sürüm 1'de bir ziyaretçi (5 gün önce) = 4 kayıt
  assert (select coalesce(sum((x ->> 'accepted')::int + (x ->> 'rejected')::int), 0) from jsonb_array_elements(s -> 'by_day') x) = 4, '30 gün içinde 4 ziyaretçi seçimi';
  assert jsonb_array_length(s -> 'by_version') = 2, 'iki sürüm listelenmeli';
  assert (s #>> '{by_version,0,version}')::int = 2, 'en yeni sürüm başta';
  assert (api.admin_cookie_stats(1000) ->> 'days')::int = 365, 'gün sınırı 365';

  v := api.admin_cookie_ask_again();
  assert v = 3, 'yeni sürüm 3 olmalı';
  assert (select (value #>> '{}')::int from core.settings where key = 'cookie.version') = 3, 'ayar güncellenmeli';
  assert exists (select 1 from core.settings_history where key = 'cookie.version' and new_value = '3'::jsonb), 'geçmişe yazılmalı';
  assert exists (select 1 from core.audit_log where action = 'setting.update' and entity_id = 'cookie.version'), 'denetim kaydı yazılmalı';
  -- artık sürüm 3: yeni sürümün sayacı sıfır
  assert (api.admin_cookie_stats() #>> '{current,accepted}')::int = 0, 'yeni sürümde kabul sayısı 0';
end $$;
reset role;

-- 6) Dakikalık sınır
update core.settings set value = '10' where key = 'cookie.record_rate_per_minute';
set local role anon;
do $$ declare ok boolean; n int := 0; i int; begin
  for i in 1..30 loop
    ok := api.record_cookie_consent(gen_random_uuid(), 3, true);
    exit when not ok;
    n := n + 1;
  end loop;
  assert n <= 10 and n >= 1, 'dakikalık sınır uygulanmalı (alınan: ' || n || ')';
  assert not ok, 'sınırdan sonra reddedilmeli';
end $$;
reset role;

do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0051)'; end $$;
rollback;
