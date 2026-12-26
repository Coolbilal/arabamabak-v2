-- 0058 Düğme düğme yetki: üyeler, reklamlar, genel alan (0001-0058 zinciri kurulu olmalı). Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1','super@t'),
  ('00000000-0000-0000-0000-0000000000c2','uyeci@t'),
  ('00000000-0000-0000-0000-0000000000c3','kurumsalci@t'),
  ('00000000-0000-0000-0000-0000000000c4','retci@t'),
  ('00000000-0000-0000-0000-0000000000c5','reklamci@t'),
  ('00000000-0000-0000-0000-0000000000c6','seocu@t'),
  ('00000000-0000-0000-0000-0000000000c7','sozlesmeci@t'),
  ('00000000-0000-0000-0000-0000000000c8','kuyrukcu@t'),
  ('00000000-0000-0000-0000-0000000000c9','bos@t'),
  ('00000000-0000-0000-0000-0000000000ca','eski@t'),
  ('00000000-0000-0000-0000-0000000000cb','eskigor@t'),
  ('00000000-0000-0000-0000-0000000000cc','genelayarci@t'),
  ('00000000-0000-0000-0000-0000000000cd','hicbiri@t'),
  ('00000000-0000-0000-0000-0000000000ce','sahip@t');

insert into core.admin_roles (id, name, is_super) values
  ('20000000-0000-0000-0000-0000000000c1','Süper', true),
  ('20000000-0000-0000-0000-0000000000c2','Üyeci', false),
  ('20000000-0000-0000-0000-0000000000c3','Kurumsalcı', false),
  ('20000000-0000-0000-0000-0000000000c4','Retçi', false),
  ('20000000-0000-0000-0000-0000000000c5','Reklamcı', false),
  ('20000000-0000-0000-0000-0000000000c6','SEOcu', false),
  ('20000000-0000-0000-0000-0000000000c7','Sözleşmeci', false),
  ('20000000-0000-0000-0000-0000000000c8','Kuyrukçu', false),
  ('20000000-0000-0000-0000-0000000000c9','Boş', false),
  ('20000000-0000-0000-0000-0000000000ca','Eski sistem', false),
  ('20000000-0000-0000-0000-0000000000cb','Eski görür', false),
  ('20000000-0000-0000-0000-0000000000cc','Genel ayarcı', false),
  ('20000000-0000-0000-0000-0000000000cd','Hiçbiri', false);
-- Seviye: görmek için; yazma yetkisi yalnızca kutucuklardan gelir
insert into core.admin_role_permissions values
  ('20000000-0000-0000-0000-0000000000c2','users','view'),
  ('20000000-0000-0000-0000-0000000000c3','users','view'),
  ('20000000-0000-0000-0000-0000000000c4','users','view'),
  ('20000000-0000-0000-0000-0000000000c5','ads','view'),
  ('20000000-0000-0000-0000-0000000000c6','general','view'),
  ('20000000-0000-0000-0000-0000000000c7','general','view'),
  ('20000000-0000-0000-0000-0000000000c8','general','view'),
  ('20000000-0000-0000-0000-0000000000c9','general','view'),
  ('20000000-0000-0000-0000-0000000000c9','users','view'),
  ('20000000-0000-0000-0000-0000000000c9','ads','view'),
  ('20000000-0000-0000-0000-0000000000ca','users','approve'),
  ('20000000-0000-0000-0000-0000000000ca','ads','edit'),
  ('20000000-0000-0000-0000-0000000000ca','general','edit'),
  ('20000000-0000-0000-0000-0000000000cb','users','view'),
  ('20000000-0000-0000-0000-0000000000cb','ads','view'),
  ('20000000-0000-0000-0000-0000000000cb','general','view'),
  ('20000000-0000-0000-0000-0000000000cc','general','view');
insert into core.admin_role_actions (role_id, action_key) values
  ('20000000-0000-0000-0000-0000000000c2','users.suspend'),
  ('20000000-0000-0000-0000-0000000000c3','users.corporate.approve'),
  ('20000000-0000-0000-0000-0000000000c3','users.corporate.files'),
  ('20000000-0000-0000-0000-0000000000c4','users.corporate.reject'),
  ('20000000-0000-0000-0000-0000000000c5','ads.ad.save'),
  ('20000000-0000-0000-0000-0000000000c5','ads.slot.toggle'),
  ('20000000-0000-0000-0000-0000000000c6','general.seo.edit'),
  ('20000000-0000-0000-0000-0000000000c6','general.social.edit'),
  ('20000000-0000-0000-0000-0000000000c7','general.legal.publish'),
  ('20000000-0000-0000-0000-0000000000c7','general.info.page'),
  ('20000000-0000-0000-0000-0000000000c8','general.outbox.queue'),
  ('20000000-0000-0000-0000-0000000000c8','general.cookie.edit'),
  ('20000000-0000-0000-0000-0000000000cc','general.settings.edit'),
  ('20000000-0000-0000-0000-0000000000cc','general.outbox.settings'),
  ('20000000-0000-0000-0000-0000000000cc','general.legal.texts'),
  ('20000000-0000-0000-0000-0000000000cc','general.cookie.ask_again');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000c1','superc','20000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000c2','uyeci','20000000-0000-0000-0000-0000000000c2'),
  ('00000000-0000-0000-0000-0000000000c3','kurumsalci','20000000-0000-0000-0000-0000000000c3'),
  ('00000000-0000-0000-0000-0000000000c4','retcic','20000000-0000-0000-0000-0000000000c4'),
  ('00000000-0000-0000-0000-0000000000c5','reklamci','20000000-0000-0000-0000-0000000000c5'),
  ('00000000-0000-0000-0000-0000000000c6','seocu','20000000-0000-0000-0000-0000000000c6'),
  ('00000000-0000-0000-0000-0000000000c7','sozlesmeci','20000000-0000-0000-0000-0000000000c7'),
  ('00000000-0000-0000-0000-0000000000c8','kuyrukcu','20000000-0000-0000-0000-0000000000c8'),
  ('00000000-0000-0000-0000-0000000000c9','bosc','20000000-0000-0000-0000-0000000000c9'),
  ('00000000-0000-0000-0000-0000000000ca','eskic','20000000-0000-0000-0000-0000000000ca'),
  ('00000000-0000-0000-0000-0000000000cb','eskigor','20000000-0000-0000-0000-0000000000cb'),
  ('00000000-0000-0000-0000-0000000000cc','genelayarci','20000000-0000-0000-0000-0000000000cc'),
  ('00000000-0000-0000-0000-0000000000cd','hicbiri','20000000-0000-0000-0000-0000000000cd');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- Yetki denemesi: yetkisizse false; yetkili ise (başka bir hata çıksa bile) true
create or replace function public.t_ok58(p_sql text) returns boolean language plpgsql as $f$
begin
  execute p_sql;
  return true;
exception when insufficient_privilege then return false;
          when others then return true;
end $f$;
grant execute on function public.t_ok58(text) to authenticated;

-- 1) Eylemler katalogta
do $$ begin
  assert (select count(*) from core.permission_actions where key like 'users.%' or key like 'ads.%' or key like 'general.%') = 25, '25 yeni eylem';
  assert (select count(*) from core.permission_actions where area = 'users') = 8, '8 üye eylemi';
  assert (select count(*) from core.permission_actions where area = 'ads') = 3, '3 reklam eylemi';
  assert (select count(*) from core.permission_actions where area = 'general') = 14, '14 genel eylem';
  assert not exists (select 1 from core.permission_actions where (key like 'users.%' or key like 'ads.%' or key like 'general.%') and city_aware), 'il bazlı olmamalı';
  assert (select min_level from core.permission_actions where key = 'users.corporate.files') = 'view', 'belge görme seviyesi: görür';
  assert (select min_level from core.permission_actions where key = 'users.corporate.reveal_tc') = 'approve', 'T.C. görme: onay seviyesi';
end $$;

-- 2) Eski seviye -> kutucuk aktarımı (migration'daki aynı sorgu)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where rp.area in ('users', 'ads', 'general') and rp.role_id in ('20000000-0000-0000-0000-0000000000ca', '20000000-0000-0000-0000-0000000000cb')
on conflict do nothing;
do $$ begin
  assert (select count(*) from core.admin_role_actions where role_id = '20000000-0000-0000-0000-0000000000ca' and action_key like 'users.%') = 8, 'eski approve: 8 üye kutucuğu';
  assert (select count(*) from core.admin_role_actions where role_id = '20000000-0000-0000-0000-0000000000ca' and action_key like 'ads.%') = 3, 'eski edit: 3 reklam kutucuğu';
  assert (select count(*) from core.admin_role_actions where role_id = '20000000-0000-0000-0000-0000000000ca' and action_key like 'general.%') = 14, 'eski edit: 14 genel kutucuk';
  assert (select array_agg(action_key order by action_key) from core.admin_role_actions where role_id = '20000000-0000-0000-0000-0000000000cb') = array['users.corporate.files'], 'eski görür yalnızca belge görme kutucuğunu alır';
end $$;

-- 3) Üyeler: her kutucuk kendi işlevini açar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');   -- yalnızca "askıya alır"
do $$ begin
  assert public.t_ok58($q$select api.admin_suspend_member(gen_random_uuid(), 'deneme nedeni', 'not')$q$), 'askıya alma kutucuğu var';
  assert not public.t_ok58($q$select api.admin_release_member(gen_random_uuid(), 'not')$q$), 'askı kaldırma kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_suspension_note(gen_random_uuid(), 'inceleme notu')$q$), 'not kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), true, 'x')$q$), 'onay kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), false, 'ret nedeni')$q$), 'ret kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_suspend_corporate(gen_random_uuid(), 'gerekçe nedeni')$q$), 'kurumsal askı kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_reveal_rep_tc(gen_random_uuid(), 'gerekçe nedeni')$q$), 'T.C. kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_corporate_files(gen_random_uuid())$q$), 'belge kutucuğu yok';
  assert jsonb_typeof(api.admin_list_members('all', null, 10, 0)) = 'object', 'üye listesi görülür (users görür)';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');   -- onay + belge
do $$ begin
  assert public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), true, 'x')$q$), 'onay kutucuğu var';
  assert not public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), false, 'ret nedeni')$q$), 'onaycı reddedemez';
  assert public.t_ok58($q$select api.admin_corporate_files(gen_random_uuid())$q$), 'belge kutucuğu var';
  assert not public.t_ok58($q$select api.admin_suspend_member(gen_random_uuid(), 'deneme nedeni', 'not')$q$), 'onaycı üye askıya alamaz';
  assert not public.t_ok58($q$select api.admin_reveal_rep_tc(gen_random_uuid(), 'gerekçe nedeni')$q$), 'onaycı T.C. göremez';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c4');   -- yalnızca ret
do $$ begin
  assert public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), false, 'ret nedeni')$q$), 'ret kutucuğu var';
  assert not public.t_ok58($q$select api.admin_decide_corporate(gen_random_uuid(), true, 'x')$q$), 'retçi onaylayamaz';
  assert not public.t_ok58($q$select api.admin_corporate_files(gen_random_uuid())$q$), 'retçi belge göremez';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ca');   -- eski sistem: hepsi (otomatik verildi)
do $$ begin
  assert public.t_ok58($q$select api.admin_suspend_member(gen_random_uuid(), 'deneme nedeni', 'not')$q$), 'eski rol askıya alır';
  assert public.t_ok58($q$select api.admin_release_member(gen_random_uuid(), 'not')$q$), 'eski rol askıyı kaldırır';
  assert public.t_ok58($q$select api.admin_reveal_rep_tc(gen_random_uuid(), 'gerekçe nedeni')$q$), 'eski rol T.C. görür';
  assert public.t_ok58($q$select api.admin_suspend_corporate(gen_random_uuid(), 'gerekçe nedeni')$q$), 'eski rol kurumsal askı';
end $$;
reset role;
-- Hiçbir şeyi olmayan rol üye listesini bile göremez; aal1 reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000cd');
do $$ begin
  assert not public.t_ok58($q$select api.admin_list_members('all', null, 10, 0)$q$), 'rolsüz liste görmez';
  assert not public.t_ok58($q$select api.admin_suspend_member(gen_random_uuid(), 'deneme nedeni', 'not')$q$), 'rolsüz askıya alamaz';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2', 'aal1');
do $$ begin
  assert not public.t_ok58($q$select api.admin_suspend_member(gen_random_uuid(), 'deneme nedeni', 'not')$q$), 'aal1 askıya alamaz';
end $$;
reset role;

-- 3b) Kurumsal belge kovası: yalnızca "belgeleri görür" kutucuğu olan (ya da klasör sahibi) okur
insert into storage.objects (bucket_id, name, owner) values
  ('corporate-docs', '00000000-0000-0000-0000-0000000000ce/vergi.pdf', '00000000-0000-0000-0000-0000000000ce');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 1, 'belge kutucuğu olan okur'; end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 0, 'kutucuksuz (users görür bile) okuyamaz'; end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ce');
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 1, 'klasör sahibi kendi belgesini okur'; end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3', 'aal1');
do $$ begin assert (select count(*) from storage.objects where bucket_id = 'corporate-docs') = 0, 'aal1 belge okuyamaz'; end $$;
reset role;

-- 4) Reklamlar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');   -- kaydet + alan aç/kapat
do $$ begin
  assert public.t_ok58($q$select api.admin_save_ad(null, 'Deneme', 'x', 'y', 'https://ornek.com', null, null, true, 1, array['top'])$q$), 'reklam kaydetme kutucuğu var';
  assert not public.t_ok58($q$select api.admin_set_ad_active(gen_random_uuid(), true)$q$), 'reklam aç/kapat kutucuğu yok';
  perform api.admin_set_ad_slot('top', true);
  assert jsonb_typeof(api.admin_ads()) = 'array', 'reklam listesi görülür';
  insert into storage.objects (bucket_id, name, owner) values ('ad-images', 'ad-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c5');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');   -- reklam yetkisi yok
do $$ begin
  assert not public.t_ok58($q$select api.admin_ads()$q$), 'reklam görme yetkisi yok';
  begin insert into storage.objects (bucket_id, name, owner) values ('ad-images', 'ad-1766700001-abc123.png', '00000000-0000-0000-0000-0000000000c2');
        raise exception 'yetkisiz reklam görseli yükledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ca');   -- eski sistem: aç/kapat dahil
do $$ begin
  assert public.t_ok58($q$select api.admin_set_ad_active(gen_random_uuid(), true)$q$), 'eski rol reklam açıp kapatır';
end $$;
reset role;

-- 5) Genel: ayar yazma ön eke göre kutucuğa bağlı
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c6');   -- SEO + sosyal
do $$ begin
  perform api.admin_set_setting('seo.site_name', to_jsonb('arabamabak.com'::text));
  perform api.admin_set_setting('social.facebook', to_jsonb('https://facebook.com/arabamabak'::text));
  assert not public.t_ok58($q$select api.admin_set_setting('cookie.banner_text', '"deneme"'::jsonb)$q$), 'SEOcu çerez ayarı değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('favorites.max_listings', '120'::jsonb)$q$), 'SEOcu genel ayar değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('outbox.max_attempts', '6'::jsonb)$q$), 'SEOcu kuyruk ayarı değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('text.expertise_result_match', '"x"'::jsonb)$q$), 'SEOcu kısa metin değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('legal.terms_version', '"9"'::jsonb)$q$), 'SEOcu sözleşme sürümü değiştiremez';
  assert exists (select 1 from jsonb_array_elements(api.admin_list_settings()) e where e ->> 'key' = 'seo.site_name' and (e ->> 'editable')::boolean), 'listede SEO ayarı düzenlenebilir';
  assert exists (select 1 from jsonb_array_elements(api.admin_list_settings()) e where e ->> 'key' = 'cookie.banner_text' and not (e ->> 'editable')::boolean), 'listede çerez ayarı düzenlenemez';
  insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'seo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c6');
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'logo-1766700000-abc123.png', '00000000-0000-0000-0000-0000000000c6');
        raise exception 'SEOcu logo yükledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select value #>> '{}' from core.settings where key = 'seo.site_name') = 'arabamabak.com', 'SEO ayarı yazıldı';
  assert (select value #>> '{}' from core.settings where key = 'social.facebook') = 'https://facebook.com/arabamabak', 'sosyal ayar yazıldı';
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c8');   -- kuyruk (yeniden dene/iptal) + çerez
do $$ begin
  perform api.admin_set_setting('cookie.banner_text', to_jsonb('Çerezler hakkında kısa bilgi.'::text));
  assert public.t_ok58($q$select api.admin_set_cookie_colors('{"bar_bg":"#FFFFFF"}'::jsonb)$q$), 'çerez renkleri kutucuğu var';
  assert public.t_ok58($q$select api.admin_outbox_retry(1)$q$), 'yeniden dene kutucuğu var';
  assert public.t_ok58($q$select api.admin_outbox_cancel(1)$q$), 'iptal kutucuğu var';
  assert not public.t_ok58($q$select api.admin_outbox_test('email', 'a@b.com')$q$), 'deneme mesajı kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_cookie_ask_again()$q$), 'herkese yeniden sor kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_set_setting('seo.site_name', '"x"'::jsonb)$q$), 'kuyrukçu SEO değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('outbox.max_attempts', '6'::jsonb)$q$), 'kuyruk ayarı kutucuğu yok';
  assert (api.admin_outbox('pending', null, 10, 0)::jsonb -> 'rows') is not null or true, 'kuyruk görülür';
  begin insert into storage.objects (bucket_id, name, owner) values ('site-assets', 'seo-1766700002-abc123.png', '00000000-0000-0000-0000-0000000000c8');
        raise exception 'kuyrukçu SEO görseli yükledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000cc');   -- genel ayarlar + kuyruk ayarları + kısa metin + yeniden sor
do $$ begin
  perform api.admin_set_setting('favorites.max_listings', '120'::jsonb);
  perform api.admin_set_setting('outbox.max_attempts', '6'::jsonb);
  perform api.admin_set_setting('text.expertise_result_match', to_jsonb('Sonuç uyumlu.'::text));
  assert public.t_ok58($q$select api.admin_cookie_ask_again()$q$), 'yeniden sor kutucuğu var';
  assert not public.t_ok58($q$select api.admin_set_setting('seo.site_name', '"x"'::jsonb)$q$), 'genel ayarcı SEO değiştiremez';
  assert not public.t_ok58($q$select api.admin_set_setting('legal.terms_version', '"9"'::jsonb)$q$), 'sürüm ayarı yayın kutucuğuna bağlı';
  assert not public.t_ok58($q$select api.admin_outbox_retry(1)$q$), 'yeniden dene kutucuğu yok';
end $$;
reset role;
do $$ begin
  assert (select value from core.settings where key = 'favorites.max_listings') = '120'::jsonb, 'genel ayar yazıldı';
  assert (select value from core.settings where key = 'outbox.max_attempts') = '6'::jsonb, 'kuyruk ayarı yazıldı';
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c7');   -- sözleşme yayını + bilgi sayfası
do $$ begin
  assert public.t_ok58($q$select api.admin_publish_legal_version('terms', 'Metin', null, 'deneme')$q$), 'yayın kutucuğu var';
  assert public.t_ok58($q$select api.admin_save_info_page('deneme58', 'Deneme', true, 1, true)$q$), 'bilgi sayfası kutucuğu var';
  assert not public.t_ok58($q$select api.admin_save_legal_document('terms', 'x', array['signup'], true, true, 1)$q$), 'sözleşme ayarı kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_set_legal_text('text.expertise_result_match', 'x')$q$), 'kısa metin kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_save_info_section(null, 'deneme58', 'Başlık', 'Metin', 1, true)$q$), 'alt başlık kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_save_footer_group('yasal', 'Yasal', 1, true)$q$), 'alt bilgi kutucuğu yok';
  assert not public.t_ok58($q$select api.admin_delete_footer_link(1)$q$), 'alt bilgi bağlantısı silme kutucuğu yok';
  insert into storage.objects (bucket_id, name, owner) values ('legal-docs', 'terms-1.pdf', '00000000-0000-0000-0000-0000000000c7');
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c8');
do $$ begin
  begin insert into storage.objects (bucket_id, name, owner) values ('legal-docs', 'terms-2.pdf', '00000000-0000-0000-0000-0000000000c8');
        raise exception 'yetkisiz sözleşme PDF yükledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Eski sistem rolü hepsini yapar (kimse yetki kaybetmedi)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000ca');
do $$ begin
  perform api.admin_set_setting('seo.site_name', to_jsonb('arabamabak.com'::text));
  perform api.admin_set_setting('favorites.max_listings', '130'::jsonb);
  assert public.t_ok58($q$select api.admin_outbox_test('email', 'a@b.com')$q$), 'eski rol deneme mesajı';
  assert public.t_ok58($q$select api.admin_save_footer_group('yasal', 'Yasal', 1, true)$q$), 'eski rol alt bilgi';
  assert public.t_ok58($q$select api.admin_cookie_ask_again()$q$), 'eski rol yeniden sor';
end $$;
reset role;

-- Boş (yalnızca görür) rol hiçbir şeyi değiştiremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c9');
do $$ begin
  assert not public.t_ok58($q$select api.admin_set_setting('seo.site_name', '"x"'::jsonb)$q$), 'boş rol SEO';
  assert not public.t_ok58($q$select api.admin_set_setting('favorites.max_listings', '99'::jsonb)$q$), 'boş rol genel ayar';
  assert not public.t_ok58($q$select api.admin_set_setting('ads.max_clicks_per_minute', '99'::jsonb)$q$), 'boş rol reklam ayarı';
  assert not public.t_ok58($q$select api.admin_save_ad(null, 'D', 'x', 'y', 'https://ornek.com', null, null, true, 1, array['top'])$q$), 'boş rol reklam';
  assert not public.t_ok58($q$select api.admin_outbox_retry(1)$q$), 'boş rol kuyruk';
  assert not exists (select 1 from jsonb_array_elements(api.admin_list_settings()) e where e ->> 'area' in ('general', 'ads') and (e ->> 'editable')::boolean), 'boş rolde hiçbir genel/reklam ayarı düzenlenebilir değil';
end $$;
reset role;
-- Reklam ayarı: reklam kutucuğuyla değişir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c5');
do $$ begin
  perform api.admin_set_setting('ads.max_clicks_per_minute', '150'::jsonb);
  assert not public.t_ok58($q$select api.admin_set_setting('favorites.max_listings', '99'::jsonb)$q$), 'reklamcı genel ayar değiştiremez';
end $$;
reset role;
do $$ begin assert (select value from core.settings where key = 'ads.max_clicks_per_minute') = '150'::jsonb, 'reklam ayarı yazıldı'; end $$;

-- 6) Rol kaydı: bu alanlar da eylem tabanlı; seviye hep "Görür"
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
do $$ declare v_id uuid; begin
  v_id := api.admin_save_role_v2(null, 'Deneme58', 'açıklama', '{"general":"edit","users":"approve","ads":"edit"}'::jsonb, array['general.seo.edit', 'users.suspend']);
  perform set_config('t.role58', v_id::text, true);
  assert api.admin_permission_catalog()::text like '%general.seo.edit%', 'katalog yeni eylemi içerir';
  begin perform api.admin_save_role_v2(null, 'Kötü58', null, '{}'::jsonb, array['general.yok']); raise exception 'geçersiz eylem kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ declare v uuid := current_setting('t.role58')::uuid; begin
  assert (select level from core.admin_role_permissions where role_id = v and area = 'general') = 'view', 'genel seviye görüre düştü';
  assert (select level from core.admin_role_permissions where role_id = v and area = 'users') = 'view', 'üyeler seviye görüre düştü';
  assert (select level from core.admin_role_permissions where role_id = v and area = 'ads') = 'view', 'reklam seviye görüre düştü (görme istendi)';
  assert (select count(*) from core.admin_role_actions where role_id = v) = 2, 'iki kutucuk kaydedildi';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c6');
do $$ begin
  assert not public.t_ok58($q$select api.admin_save_role_v2(null, 'Yetkisiz', null, '{}'::jsonb, array['general.seo.edit'])$q$), 'süper olmayan rol kaydedemez';
end $$;
reset role;

rollback;
select 'TAMAM: 0058 testi geçti' as sonuc;
