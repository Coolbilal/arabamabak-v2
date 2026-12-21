-- =====================================================================
-- 0008 ZAMANLANMIŞ İŞLER (pg_cron)
--  * Her dakika: açık artırmaları başlat/bitir/onayla (auction.run_lifecycle)
--  * Her 5 dakikada: süresi dolan ücretsiz ilanları pasife al
--  * Her gün 03:00 (İstanbul): para tutarlılık kontrolü; sorun çıkarsa kayıt düşer
--  * Her gün 03:30 (İstanbul): 90 günden eski iş kayıtlarını temizle
-- Hata olursa iş kaydına yazılır, diğer işler etkilenmez.
-- =====================================================================

create table core.job_log (
  id      bigint generated always as identity primary key,
  job     text not null,
  at      timestamptz not null default now(),
  ok      boolean not null,
  detail  jsonb
);
create index job_log_idx on core.job_log (job, at desc);
alter table core.job_log enable row level security;
create policy job_log_admin on core.job_log for select to authenticated using (core.has_permission('general', 'view'));
grant select on core.job_log to authenticated;

-- Açık artırma döngüsü: yalnızca iş olduysa ya da hata varsa kayıt düşer (her dakika kayıt şişmesin)
create or replace function core.cron_lifecycle() returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare r jsonb;
begin
  r := auction.run_lifecycle();
  if exists (select 1 from jsonb_each_text(r) where value ~ '^[0-9]+$' and value::int > 0) then
    insert into core.job_log (job, ok, detail) values ('lifecycle', true, r);
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('lifecycle', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

create or replace function core.cron_expire_listings() returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare n int;
begin
  n := auction.expire_listings();
  if n > 0 then
    insert into core.job_log (job, ok, detail) values ('expire_listings', true, jsonb_build_object('passivated', n));
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('expire_listings', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

-- Günlük para kontrolü: her gün bir satır (sorunsuz da olsa), sorun varsa ok=false
create or replace function core.cron_reconcile() returns void
language plpgsql security definer set search_path = core, finance, pg_temp as $$
declare v jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('problem', problem, 'detail', detail)), '[]'::jsonb) into v from finance.reconcile();
  insert into core.job_log (job, ok, detail) values ('reconcile', jsonb_array_length(v) = 0, jsonb_build_object('problems', v));
exception when others then
  insert into core.job_log (job, ok, detail) values ('reconcile', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

create or replace function core.cron_cleanup() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  delete from core.job_log where at < now() - interval '90 days';
end $$;

-- İşlevler yalnızca zamanlayıcıya (postgres) açık; istemciye kapalı
revoke all on function core.cron_lifecycle(), core.cron_expire_listings(), core.cron_reconcile(), core.cron_cleanup() from public, anon, authenticated;

-- Zamanlama: pg_cron mevcutsa kurulur (yerel deneme ortamında yok, orada atlanır)
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.unschedule(jobid) from cron.job where jobname in ('ab_lifecycle', 'ab_expire_listings', 'ab_reconcile', 'ab_cleanup');
    perform cron.schedule('ab_lifecycle',       '* * * * *',  'select core.cron_lifecycle()');
    perform cron.schedule('ab_expire_listings', '*/5 * * * *', 'select core.cron_expire_listings()');
    perform cron.schedule('ab_reconcile',       '0 0 * * *',  'select core.cron_reconcile()');   -- 03:00 İstanbul (UTC+3)
    perform cron.schedule('ab_cleanup',         '30 0 * * *', 'select core.cron_cleanup()');
  end if;
end $$;
