-- 0043 kayıt ekranları: zamanlanmış iş özeti ve süzgeçli iş araması, denetim aramasını genişletme
-- Tablo ve veriye dokunmaz; yalnızca okuma işlevleri (api.admin_job_overview, api.admin_job_search) eklenir
-- ve api.admin_audit_search aynı imzayla yeniden yazılır (arama kutusu artık işlem adı, nesne türü, eski değer ve kişi adını da arar).

-- ============================================================ 1) İş özeti: her iş için son kayıt, 24 saat ve 7 gün sayaçları
create or replace function api.admin_job_overview() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.job)
      from (select j.job,
                   max(j.at) as last_at,
                   (array_agg(j.ok order by j.id desc))[1] as last_ok,
                   max(j.at) filter (where j.ok) as last_ok_at,
                   max(j.at) filter (where not j.ok) as last_fail_at,
                   count(*) filter (where j.at > now() - interval '24 hours') as runs_24h,
                   count(*) filter (where not j.ok and j.at > now() - interval '24 hours') as fail_24h,
                   count(*) filter (where not j.ok and j.at > now() - interval '7 days') as fail_7d
              from core.job_log j group by j.job) x), '[]'::jsonb);
end $$;

-- ============================================================ 2) İş araması: iş adı, yalnızca hatalılar, tarih aralığı, sayfalama
create or replace function api.admin_job_search(p_job text default null, p_only_failed boolean default false,
    p_from timestamptz default null, p_to timestamptz default null, p_before bigint default null, p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'job', j.job, 'at', j.at, 'ok', j.ok, 'detail', j.detail) order by j.id desc)
    from (select * from core.job_log l
           where (p_job is null or l.job = p_job)
             and (not coalesce(p_only_failed, false) or not l.ok)
             and (p_from is null or l.at >= p_from) and (p_to is null or l.at < p_to)
             and (p_before is null or l.id < p_before)
           order by l.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) j), '[]'::jsonb);
end $$;

-- ============================================================ 3) Denetim araması: arama kutusu daha çok alanı arar
-- (0037 sürümüyle aynı yetki ve aynı imza; yalnızca p_q koşulu genişledi)
create or replace function api.admin_audit_search(p_limit integer default 50, p_before bigint default null, p_action text default null,
    p_actor uuid default null, p_from timestamptz default null, p_to timestamptz default null, p_q text default null) returns jsonb
language plpgsql stable security definer set search_path = core, expertise, pg_temp as $$
declare v_full boolean := core.has_permission('general', 'view'); v_q text := nullif(trim(p_q), '');
begin
  if not v_full and not core.has_action_any('finance.audit.view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'action', a.action, 'entity', a.entity,
           'entity_id', a.entity_id, 'old', a.old_value, 'new', a.new_value, 'actor_id', a.actor_id,
           'actor', coalesce((select p.full_name from core.profiles p where p.id = a.actor_id), 'Sistem'),
           'code', case when a.entity = 'requests' then (select r.code from expertise.requests r where r.id::text = a.entity_id) end)
           order by a.id desc)
    from (select * from core.audit_log l
           where (p_before is null or l.id < p_before)
             and (p_action is null or l.action like p_action || '%')
             and (p_actor is null or l.actor_id = p_actor)
             and (p_from is null or l.at >= p_from) and (p_to is null or l.at < p_to)
             and (v_full or l.action like 'finance.%' or l.action like 'expertise.guarantee%' or l.action like 'wallet.%')
             and (v_q is null
                  or l.entity_id ilike '%' || v_q || '%'
                  or l.action ilike '%' || v_q || '%'
                  or l.entity ilike '%' || v_q || '%'
                  or l.entity_id in (select r.id::text from expertise.requests r where r.code ilike '%' || v_q || '%')
                  or l.new_value::text ilike '%' || v_q || '%'
                  or l.old_value::text ilike '%' || v_q || '%'
                  or l.actor_id in (select p.id from core.profiles p where p.full_name ilike '%' || v_q || '%'))
           order by l.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) a), '[]'::jsonb);
end $$;

-- ============================================================ 4) Yetkiler
revoke execute on function api.admin_job_overview(), api.admin_job_search(text, boolean, timestamptz, timestamptz, bigint, integer) from public, anon;
grant execute on function api.admin_job_overview(), api.admin_job_search(text, boolean, timestamptz, timestamptz, bigint, integer) to authenticated;
revoke execute on function api.admin_audit_search(integer, bigint, text, uuid, timestamptz, timestamptz, text) from public, anon;
grant execute on function api.admin_audit_search(integer, bigint, text, uuid, timestamptz, timestamptz, text) to authenticated;
