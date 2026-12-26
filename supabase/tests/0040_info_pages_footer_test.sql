-- 0040 bilgi sayfaları ve alt bilgi menüsü denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','super@test'),
  ('00000000-0000-0000-0000-0000000000a2','yetkisiz@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000a1','Süper', true),
  ('10000000-0000-0000-0000-0000000000a2','Yetkisiz', false);
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000a1','supera','10000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a2','yetkisiza','10000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
end $f$;

-- 1) Başlangıç: 6 sayfa içeriksiz, 4 grup, 12 bağlantı; çerez sözleşmesi var
select case when (select count(*) from info.pages)=6 and (select count(*) from info.footer_groups)=4
            and (select count(*) from info.footer_links)=12
            and exists (select 1 from legal.documents where code='cookie') then 'ok' else (1/(select 0))::text end as seed;

-- 2) İçeriksiz iken ziyaretçi alt bilgide yalnızca sabit (path) bağlantıları görür
select pg_temp.as_anon();
do $$ declare f jsonb; n int; begin
  f := api.get_footer();
  select count(*) into n from jsonb_array_elements(f) g, jsonb_array_elements(g->'links') l where l->>'kind' <> 'path';
  if n <> 0 then raise exception 'içeriksiz sayfa/sözleşme bağlantısı görünmemeli (%)', n; end if;
  select count(*) into n from jsonb_array_elements(f) g, jsonb_array_elements(g->'links') l;
  if n <> 3 then raise exception 'yalnızca 3 sabit bağlantı beklenir (%)', n; end if;
  if api.get_info_page('sss') is not null then raise exception 'içeriksiz sayfa dönmemeli'; end if;
end $$;
reset role;

-- 3) Yetkisiz kişi ve aal1 reddedilir; anon yönetici işlevlerine erişemez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
do $$ begin
  begin perform api.admin_info_pages(); raise exception 'yetkisiz görmemeli'; exception when insufficient_privilege then null; end;
  begin perform api.admin_save_info_page('x1','Deneme',true,1,true); raise exception 'yetkisiz yazmamalı'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','aal1');
do $$ begin
  begin perform api.admin_info_pages(); raise exception 'aal1 görmemeli'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_anon();
do $$ begin
  begin perform api.admin_info_pages(); raise exception 'anon görmemeli'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 4) Yönetici: sayfa ekle, alt başlık ekle, yayınla
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare id1 bigint; id2 bigint; j jsonb; begin
  perform api.admin_save_info_page('nasil-calisir','Nasıl çalışır',true,5,true);
  begin perform api.admin_save_info_page('nasil-calisir','Tekrar',true,5,true); raise exception 'aynı adres ikinci kez olmamalı'; exception when unique_violation then null; end;
  begin perform api.admin_save_info_page('Kötü Adres','Başlık',true,5,true); raise exception 'geçersiz adres'; exception when check_violation then null; end;
  id1 := api.admin_save_info_section(null,'sss','Nasıl üye olurum?','<p>Üye ol sayfasından.</p>',20,true);
  id2 := api.admin_save_info_section(null,'sss','Ücret var mı?','<p>İlan ücretsizdir.</p>',10,true);
  begin perform api.admin_save_info_section(null,'yok-sayfa','Başlık','Metin',1,true); raise exception 'olmayan sayfa'; exception when no_data_found then null; end;
  begin perform api.admin_save_info_section(null,'sss','x','Metin',1,true); raise exception 'kısa başlık'; exception when check_violation then null; end;
  begin perform api.admin_save_info_section(null,'sss','Başlık','   ',1,true); raise exception 'boş metin'; exception when check_violation then null; end;
  perform api.admin_save_info_section(id1,'sss','Nasıl üye olurum?','<p>Üye ol sayfasından kaydol.</p>',20,true);
  j := api.admin_info_sections('sss');
  if jsonb_array_length(j) <> 2 or (j->0->>'id')::bigint <> id2 then raise exception 'sıra numarasına göre dizilmeli'; end if;
  j := api.admin_info_pages();
  if not exists (select 1 from jsonb_array_elements(j) e where e->>'slug'='sss' and (e->>'sections')::int=2 and (e->>'in_footer')::int=1) then raise exception 'sayfa özeti yanlış'; end if;
end $$;
reset role;

-- 5) Ziyaretçi: sayfa ve alt bilgi
select pg_temp.as_anon();
do $$ declare p jsonb; f jsonb; n int; begin
  p := api.get_info_page('sss');
  if p->>'title' <> 'Sık sorulan sorular' or jsonb_array_length(p->'sections') <> 2 then raise exception 'sayfa dönmeli'; end if;
  if (p->'sections'->0->>'title') <> 'Ücret var mı?' then raise exception 'sıra'; end if;
  f := api.get_footer();
  select count(*) into n from jsonb_array_elements(f) g, jsonb_array_elements(g->'links') l where l->>'ref'='sss' and l->>'href'='/bilgi/sss';
  if n <> 1 then raise exception 'sss bağlantısı alt bilgide olmalı'; end if;
end $$;
reset role;

-- 6) Alt başlık pasife alınırsa son aktif başlıkla sayfa gizlenir; menü bağlantısı kaybolur
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare s jsonb; r record; begin
  for r in select (e->>'id')::bigint id, e->>'title' t, e->>'body' b from jsonb_array_elements(api.admin_info_sections('sss')) e loop
    perform api.admin_save_info_section(r.id,'sss',r.t,r.b,10,false);
  end loop;
end $$;
reset role;
select pg_temp.as_anon();
do $$ declare n int; begin
  if api.get_info_page('sss') is not null then raise exception 'aktif alt başlık yoksa sayfa gizli'; end if;
  select count(*) into n from jsonb_array_elements(api.get_footer()) g, jsonb_array_elements(g->'links') l where l->>'ref'='sss';
  if n <> 0 then raise exception 'bağlantı gizlenmeli'; end if;
end $$;
reset role;

-- 7) Sözleşme bağlantısı: sürüm yayınlanınca görünür
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin perform api.admin_publish_legal_version('cookie','<p>Çerezler hakkında.</p>',null,'ilk'); end $$;
reset role;
select pg_temp.as_anon();
do $$ declare n int; begin
  select count(*) into n from jsonb_array_elements(api.get_footer()) g, jsonb_array_elements(g->'links') l where l->>'ref'='cookie' and l->>'href'='/yasal/cookie';
  if n <> 1 then raise exception 'çerez bağlantısı görünmeli'; end if;
end $$;
reset role;

-- 8) Menü yönetimi: bağlantı ekle/değiştir/sil, geçersiz adresler reddedilir
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ declare id bigint; j jsonb; begin
  id := api.admin_save_footer_link(null,'info','Nasıl çalışır','page','nasil-calisir',5,true);
  begin perform api.admin_save_footer_link(null,'info','Kötü','path','javascript:alert(1)',5,true); raise exception 'javascript adresi olmamalı'; exception when check_violation then null; end;
  begin perform api.admin_save_footer_link(null,'info','Kötü','path','//evil.com',5,true); raise exception 'çift eğik çizgi olmamalı'; exception when check_violation then null; end;
  begin perform api.admin_save_footer_link(null,'info','Kötü','path','http://x.com',5,true); raise exception 'http olmamalı'; exception when check_violation then null; end;
  begin perform api.admin_save_footer_link(null,'info','Kötü','page','yok-sayfa',5,true); raise exception 'olmayan sayfa'; exception when invalid_parameter_value then null; end;
  begin perform api.admin_save_footer_link(null,'yok-grup','Kötü','path','/a',5,true); raise exception 'olmayan grup'; exception when no_data_found then null; end;
  perform api.admin_save_footer_link(null,'info','Dış bağlantı','path','https://example.com/a',50,true);
  perform api.admin_save_footer_link(id,'corporate','Nasıl çalışır','page','nasil-calisir',5,true);
  j := api.admin_footer();
  if not exists (select 1 from jsonb_array_elements(j) g, jsonb_array_elements(g->'links') l where g->>'code'='corporate' and l->>'ref'='nasil-calisir' and (l->>'visible')::boolean = false) then
    raise exception 'içeriksiz sayfa bağlantısı yönetimde görünmez (visible=false) olmalı'; end if;
  perform api.admin_save_footer_group('extra','Ek grup',50,true);
  begin perform api.admin_delete_info_page('nasil-calisir'); raise exception 'menüde kullanılan sayfa silinmemeli'; exception when foreign_key_violation then null; end;
  perform api.admin_delete_footer_link(id);
  perform api.admin_delete_info_page('nasil-calisir');
  begin perform api.admin_delete_footer_link(id); raise exception 'ikinci silme'; exception when no_data_found then null; end;
end $$;
reset role;

-- 9) Boş grup alt bilgide görünmez
select pg_temp.as_anon();
do $$ begin
  if exists (select 1 from jsonb_array_elements(api.get_footer()) g where g->>'code'='extra') then raise exception 'bağlantısız grup görünmemeli'; end if;
end $$;
reset role;

-- 10) Tablolar istemciye kapalı, RLS açık; işlev yetkileri
select case when (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='info' and c.relkind='r' and c.relrowsecurity)=4 then 'ok' else (1/(select 0))::text end as rls;
select case when not has_table_privilege('anon','info.pages','select') and not has_table_privilege('authenticated','info.sections','select') then 'ok' else (1/(select 0))::text end as tablo_yetki;
select case when has_function_privilege('anon','api.get_footer()','execute') and has_function_privilege('anon','api.get_info_page(text)','execute')
            and not has_function_privilege('anon','api.admin_footer()','execute')
            and not has_function_privilege('anon','api.admin_save_info_page(text,text,boolean,int,boolean)','execute')
            and not has_function_privilege('authenticated','info._need(core.permission_level)','execute') then 'ok' else (1/(select 0))::text end as fn_yetki;

rollback;
\echo 0040 testleri tamam
