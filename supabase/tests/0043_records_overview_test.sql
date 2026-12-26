-- 0043 kayıt ekranları denemeleri (0001-0043 zincirinden sonra)
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1','u1@test'),
  ('00000000-0000-0000-0000-0000000000a3','super@test');
update core.profiles set full_name = 'Deneme Yönetici' where id = '00000000-0000-0000-0000-0000000000a3';
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000a1','Süper admin', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000a3','supera','10000000-0000-0000-0000-0000000000a1');

delete from core.job_log;
insert into core.job_log (job, ok, at, detail) values
  ('lifecycle', true,  now() - interval '10 minutes', '{"started":2,"ended_with_bids":1}'),
  ('lifecycle', false, now() - interval '5 minutes',  '{"error":"Bloke bulunamadı","state":"P0001"}'),
  ('reconcile', true,  now() - interval '2 days',     '{"problems":[]}'),
  ('reconcile', false, now() - interval '1 hour',     '{"problems":[{"problem":"cuzdan_farki","detail":"x"}]}');
insert into core.audit_log (actor_id, action, entity, entity_id, old_value, new_value) values
  ('00000000-0000-0000-0000-0000000000a3', 'setting.update', 'settings', 'auction.min_increment', '500', '600'),
  ('00000000-0000-0000-0000-0000000000a3', 'module.toggle', 'module_flags', 'expertise', 'false', 'true');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

-- 1) Anonim ve yetkisiz kişi kapalı
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_job_overview()', 'execute'), 'anon iş özetini çağıramamalı';
  assert not has_function_privilege('anon', 'api.admin_job_search(text, boolean, timestamptz, timestamptz, bigint, integer)', 'execute'), 'anon iş aramasını çağıramamalı';
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_job_overview(); raise exception 'yetkisiz görüntüledi';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_job_search(); raise exception 'yetkisiz aradı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2) Yönetici: özet doğru sayar
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
do $$ declare o jsonb; l jsonb; r jsonb; begin
  o := api.admin_job_overview();
  assert jsonb_array_length(o) = 2, 'iki iş görünmeli';
  select x into l from jsonb_array_elements(o) x where x ->> 'job' = 'lifecycle';
  assert (l ->> 'runs_24h')::int = 2 and (l ->> 'fail_24h')::int = 1 and (l ->> 'last_ok')::boolean = false, 'lifecycle sayaçları';
  select x into r from jsonb_array_elements(o) x where x ->> 'job' = 'reconcile';
  assert (r ->> 'runs_24h')::int = 1 and (r ->> 'fail_7d')::int = 1 and r ->> 'last_ok_at' is not null, 'reconcile sayaçları';
end $$;

-- 3) İş araması: iş adı, yalnızca hatalılar, tarih aralığı, sayfalama
do $$ declare a jsonb; first_id bigint; begin
  assert jsonb_array_length(api.admin_job_search()) = 4, 'hepsi gelmeli';
  assert jsonb_array_length(api.admin_job_search('lifecycle')) = 2, 'iş adı süzgeci';
  assert jsonb_array_length(api.admin_job_search(null, true)) = 2, 'yalnızca hatalılar';
  assert jsonb_array_length(api.admin_job_search('reconcile', true)) = 1, 'iş + hatalı';
  assert jsonb_array_length(api.admin_job_search(null, false, now() - interval '1 day', null)) = 3, 'bir gün içindekiler';
  assert jsonb_array_length(api.admin_job_search(null, false, null, now() - interval '1 day')) = 1, 'bir günden eskiler';
  a := api.admin_job_search(null, false, null, null, null, 2);
  assert jsonb_array_length(a) = 2, 'sayfa boyutu';
  first_id := (a -> 1 ->> 'id')::bigint;
  assert jsonb_array_length(api.admin_job_search(null, false, null, null, first_id, 10)) = 2, 'sayfalama (öncesi)';
end $$;

-- 4) Denetim araması: ayar adı, işlem adı, eski değer ve kişi adıyla bulunur
do $$ begin
  assert jsonb_array_length(api.admin_audit_search(50, null, null, null, null, null, 'min_increment')) >= 1, 'nesne numarası ile';
  assert jsonb_array_length(api.admin_audit_search(50, null, null, null, null, null, 'module.toggle')) >= 1, 'işlem adı ile';
  assert jsonb_array_length(api.admin_audit_search(50, null, null, null, null, null, '500')) >= 1, 'eski değer ile';
  assert jsonb_array_length(api.admin_audit_search(50, null, null, null, null, null, 'Deneme Yönetici')) >= 2, 'kişi adı ile';
  assert jsonb_array_length(api.admin_audit_search(50, null, null, null, null, null, 'hiç_böyle_bir_şey_yok')) = 0, 'bulunmayan arama boş döner';
end $$;
reset role;

-- 5) Yetkili ama süper olmayan, finans denetimi eylemi olmayan kişi denetimi göremez
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  begin perform api.admin_audit_search(); raise exception 'yetkisiz denetimi gördü';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

rollback;
\echo 'TÜM DENEMELER GEÇTİ (0043)'
