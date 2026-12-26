-- 0053 reklam alanları denemeleri (0001-0053 zincirinden sonra)
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','u1@test'),
  ('00000000-0000-0000-0000-0000000000a2','ads@test'),
  ('00000000-0000-0000-0000-0000000000a4','noads@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000a2','Reklamcı', false),
  ('10000000-0000-0000-0000-0000000000a4','Yalnız görür', false);
insert into core.admin_role_permissions (role_id, area, level) values
  ('10000000-0000-0000-0000-0000000000a2','ads','edit'),
  ('10000000-0000-0000-0000-0000000000a4','ads','view');
-- 0058: reklam yazma yetkisi artık kutucuklu (eski 'ads düzenler' kapsamı)
insert into core.admin_role_actions (role_id, action_key) values
  ('10000000-0000-0000-0000-0000000000a2','ads.ad.save'),
  ('10000000-0000-0000-0000-0000000000a2','ads.ad.toggle'),
  ('10000000-0000-0000-0000-0000000000a2','ads.slot.toggle');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a2','reklamci','10000000-0000-0000-0000-0000000000a2'),
  ('00000000-0000-0000-0000-0000000000a4','gorur','10000000-0000-0000-0000-0000000000a4');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Yalnızca kimlik bilgisini ayarlar (rol değiştirmez): tablo içini doğrudan okuyarak denemek için
create or replace function pg_temp.claims(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
end $f$;

-- 1) Başlangıç: 5 alan, ayar, boş liste
do $$ begin
  assert (select count(*) from ads.slots) = 5, '5 sabit alan';
  assert (select count(*) from ads.slots where code in ('top','home_mid','list_inline','detail_side','detail_bottom')) = 5, 'alan kodları';
  assert (select desktop_w || 'x' || desktop_h from ads.slots where code = 'top') = '970x90', 'top ölçüsü';
  assert (select mobile_w || 'x' || mobile_h from ads.slots where code = 'top') = '358x60', 'top telefon ölçüsü';
  assert (select value from core.settings where key = 'ads.max_clicks_per_minute') = '120'::jsonb, 'tıklama sınırı ayarı';
  assert not (select is_public from core.settings where key = 'ads.max_clicks_per_minute'), 'sınır ayarı gizli';
  assert api.get_ads('top') = '[]'::jsonb, 'reklam yokken boş';
  assert api.get_ads('olmayan') = '[]'::jsonb, 'bilinmeyen alan boş';
end $$;

-- 2) Yetki: reklam yetkisi olmayan ve yalnız görüntüleyen kişi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_ads(); assert false, 'yetkisiz listeleyemez';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 1, array['top']);
    assert false, 'yetkisiz kaydedemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
do $$ begin
  assert jsonb_array_length(api.admin_ad_slots()) = 5, 'yalnız görür: alanları görür';
  begin perform api.admin_set_ad_slot('top', false); assert false, 'yalnız görür kapatamaz';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 1, array['top']);
    assert false, 'yalnız görür kaydedemez';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- aal1 (iki adımlı doğrulama yok) ile reklamcı da yapamaz
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2', 'aal1');
do $$ begin
  begin perform api.admin_ads(); assert false, 'aal1 ile yapılamaz';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Reklamcı: ekleme ve doğrulamalar
select pg_temp.claims('00000000-0000-0000-0000-0000000000a2');
do $$ declare v uuid; v2 uuid; l jsonb; begin
  -- geçersiz girdiler
  begin perform api.admin_save_ad(null, 'X', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 1, array['top']); assert false, 'kısa ad';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'baska.png', null, 'https://ornek.com', null, null, true, 1, array['top']); assert false, 'geçersiz görsel adı';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.svg', null, 'https://ornek.com', null, null, true, 1, array['top']); assert false, 'svg olmaz';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'http://ornek.com', null, null, true, 1, array['top']); assert false, 'http olmaz';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'javascript:alert(1)', null, null, true, 1, array['top']); assert false, 'javascript olmaz';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 0, array['top']); assert false, 'ağırlık 0 olmaz';
  exception when check_violation then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 1, array[]::text[]); assert false, 'alan seçilmeli';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', null, null, true, 1, array['yok']); assert false, 'bilinmeyen alan';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_ad(null, 'Deneme', 'ad-1700000000-abcdef.png', null, 'https://ornek.com', now(), now() - interval '1 day', true, 1, array['top']); assert false, 'bitiş başlangıçtan önce';
  exception when invalid_parameter_value then null; end;
  assert (select count(*) from ads.ads) = 0, 'reddedilenlerden hiçbiri kaydedilmedi';

  -- iki alanda görünen çalışan reklam
  v := api.admin_save_ad(null, 'Bahar kampanyası', 'ad-1700000000-abcdef.png', 'ad-1700000001-ghijkl.webp', 'https://ornek.com/kampanya', null, null, true, 3, array['top','list_inline']);
  assert v is not null, 'reklam oluştu';
  assert (select count(*) from ads.ad_slots where ad_id = v) = 2, 'iki alan';
  l := api.get_ads('top');
  assert jsonb_array_length(l) = 1, 'top alanında 1 reklam';
  assert (l -> 0 ->> 'id')::uuid = v, 'reklam kimliği';
  assert (l -> 0 ->> 'mobile') = 'ad-1700000001-ghijkl.webp', 'telefon görseli';
  assert not (l -> 0) ? 'target_url', 'adres tarayıcıya gitmez';
  assert (l -> 0 ->> 'dw')::int = 970 and (l -> 0 ->> 'mh')::int = 60, 'ölçüler';
  assert jsonb_array_length(api.get_ads('list_inline')) = 1, 'list_inline alanında da';
  assert jsonb_array_length(api.get_ads('home_mid')) = 0, 'seçilmeyen alanda yok';

  -- alan düzenleme: top bırakılır, home_mid eklenir
  perform api.admin_save_ad(v, 'Bahar kampanyası', 'ad-1700000000-abcdef.png', null, 'https://ornek.com/kampanya', null, null, true, 3, array['home_mid','list_inline']);
  assert jsonb_array_length(api.get_ads('top')) = 0, 'top alanından çıktı';
  assert jsonb_array_length(api.get_ads('home_mid')) = 1, 'home_mid alanına eklendi';
  assert (select mobile_path from ads.ads where id = v) is null, 'telefon görseli kaldırıldı';

  -- gelecekte başlayan ve süresi dolan reklam görünmez
  v2 := api.admin_save_ad(null, 'Gelecek', 'ad-1700000002-mnopqr.jpg', null, 'https://ornek.com/g', now() + interval '1 day', null, true, 1, array['home_mid']);
  assert jsonb_array_length(api.get_ads('home_mid')) = 1, 'başlamamış reklam görünmez';
  update ads.ads set starts_at = now() - interval '2 day', ends_at = now() - interval '1 day' where id = v2;
  assert jsonb_array_length(api.get_ads('home_mid')) = 1, 'süresi dolan reklam görünmez';
  update ads.ads set starts_at = null, ends_at = null where id = v2;
  assert jsonb_array_length(api.get_ads('home_mid')) = 2, 'tarihsiz iki reklam';

  -- kapatma
  perform api.admin_set_ad_active(v2, false);
  assert jsonb_array_length(api.get_ads('home_mid')) = 1, 'kapatılan görünmez';
  perform api.admin_set_ad_active(v2, true);

  -- alan kapatma: o alanda hiç reklam görünmez
  perform api.admin_set_ad_slot('home_mid', false);
  assert jsonb_array_length(api.get_ads('home_mid')) = 0, 'kapalı alanda reklam yok';
  perform api.admin_set_ad_slot('home_mid', true);

  -- liste
  l := api.admin_ads();
  assert jsonb_array_length(l) = 2, 'yönetici listesi';
  assert (select count(*) from jsonb_array_elements(l) e where e ->> 'status' = 'running') = 2, 'ikisi çalışıyor';
  assert (api.admin_ad_slots() -> 1 ->> 'running_ads')::int = 2, 'alan özeti: home_mid 2 çalışan';
end $$;
select set_config('request.jwt.claims', '', true);

-- 4) Denetim kaydı
do $$ begin
  assert (select count(*) from core.audit_log where action = 'ads.create') = 2, 'oluşturma kaydı';
  assert (select count(*) from core.audit_log where action = 'ads.update') = 1, 'güncelleme kaydı';
  assert (select count(*) from core.audit_log where action = 'ads.slot') = 2, 'alan kaydı';
  assert (select count(*) from core.audit_log where action = 'ads.active') = 2, 'aç/kapat kaydı';
end $$;

-- 5) Tıklama: anon çağırır, adres döner, sayılır
select set_config('t.ad', (select id::text from ads.ads where name = 'Bahar kampanyası'), true);
set local role anon;
do $$ declare v uuid := current_setting('t.ad')::uuid; u text; begin
  -- anon tabloları doğrudan okuyamaz
  begin perform 1 from ads.ads; assert false, 'anon tabloyu okuyamaz'; exception when insufficient_privilege then null; end;
  u := api.ad_click(v);
  assert u = 'https://ornek.com/kampanya', 'adres döndü';
  perform api.ad_click(v);
  assert api.ad_click(gen_random_uuid()) is null, 'bilinmeyen reklam boş döner';
end $$;
reset role;
do $$ declare v uuid; begin
  select id into v from ads.ads where name = 'Bahar kampanyası';
  assert (select clicks_total from ads.ads where id = v) = 2, 'toplam 2 tıklama';
  assert (select clicks from ads.daily_clicks where ad_id = v and day = (now() at time zone 'Europe/Istanbul')::date) = 2, 'günlük 2';
end $$;

-- 6) Tıklama sınırı: sınırı aşan tıklama yönlendirir ama sayılmaz
update core.settings set value = '3' where key = 'ads.max_clicks_per_minute';
do $$ declare v uuid; u text; i int; begin
  select id into v from ads.ads where name = 'Bahar kampanyası';
  for i in 1..10 loop u := api.ad_click(v); assert u is not null, 'sınır aşılsa da yönlendirir'; end loop;
  assert (select clicks_total from ads.ads where id = v) = 3, 'dakikada en çok 3 sayılır (önceki dakika sayacı aynı dakikada)';
end $$;
update core.settings set value = '120' where key = 'ads.max_clicks_per_minute';

-- kapalı reklam tıklanamaz
do $$ declare v uuid; begin
  select id into v from ads.ads where name = 'Bahar kampanyası';
  update ads.ads set is_active = false where id = v;
  assert api.ad_click(v) is null, 'kapalı reklam tıklanamaz';
  update ads.ads set is_active = true where id = v;
end $$;

-- 7) Günlük tıklama serisi
select pg_temp.claims('00000000-0000-0000-0000-0000000000a2');
do $$ declare v uuid; s jsonb; begin
  select id into v from ads.ads where name = 'Bahar kampanyası';
  s := api.admin_ad_clicks(v, 7);
  assert jsonb_array_length(s) = 7, '7 günlük seri';
  assert (s -> 6 ->> 'clicks')::int = 3, 'bugün 3';
  assert (s -> 0 ->> 'clicks')::int = 0, 'eski gün 0';
  assert (api.admin_ads() -> 0 ->> 'clicks_today')::int >= 0, 'bugünkü tıklama alanı';
end $$;
select set_config('request.jwt.claims', '', true);

-- 8) Erişim yetkileri
do $$ begin
  assert has_function_privilege('anon', 'api.get_ads(text)', 'execute'), 'anon alanı okur';
  assert has_function_privilege('anon', 'api.ad_click(uuid)', 'execute'), 'anon tıklar';
  assert not has_function_privilege('anon', 'api.admin_ads()', 'execute'), 'anon yönetici listesini göremez';
  assert not has_function_privilege('anon', 'api.admin_save_ad(uuid, text, text, text, text, timestamptz, timestamptz, boolean, int, text[])', 'execute'), 'anon kaydedemez';
  assert has_function_privilege('authenticated', 'api.admin_ads()', 'execute'), 'giriş yapmış çağırır (işlev içinde yetki)';
  assert not has_function_privilege('anon', 'ads._need(core.permission_level)', 'execute'), 'iç işlev kapalı';
  assert not has_function_privilege('authenticated', 'ads._need(core.permission_level)', 'execute'), 'iç işlev kapalı';
  assert (select relrowsecurity from pg_class where oid = 'ads.ads'::regclass), 'ads RLS';
  assert (select relrowsecurity from pg_class where oid = 'ads.daily_clicks'::regclass), 'günlük RLS';
  assert not has_table_privilege('anon', 'ads.ads', 'select'), 'anon tabloya erişemez';
  assert not has_table_privilege('authenticated', 'ads.ads', 'select'), 'giriş yapmış tabloya erişemez';
end $$;

-- 9) Görsel kovası
do $$ begin
  assert (select public from storage.buckets where id = 'ad-images'), 'kova herkese açık';
  assert (select file_size_limit from storage.buckets where id = 'ad-images') = 512000, '500 KB sınırı';
  assert not ('image/svg+xml' = any (select unnest(allowed_mime_types) from storage.buckets where id = 'ad-images')), 'svg yok';
  assert exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'ad_images_insert'), 'yükleme politikası';
end $$;

-- 10) Yetki alanı rol ekranında görünür
do $$ begin
  assert 'ads' = any (select unnest(enum_range(null::core.permission_area))::text), 'ads yetki alanı';
end $$;

select 'TÜM DENEMELER GEÇTİ (0053)' as sonuc;
rollback;
