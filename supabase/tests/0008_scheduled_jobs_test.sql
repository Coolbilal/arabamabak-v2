begin;
do $$
declare n int; r record;
begin
  -- yetkisiz roller işlevleri çağıramaz
  if has_function_privilege('authenticated', 'core.cron_lifecycle()', 'execute') or has_function_privilege('anon', 'core.cron_reconcile()', 'execute') then
    raise exception 'ZAMANLAYICI İŞLEVİ İSTEMCİYE AÇIK';
  end if;
  -- çalışır, hata kaydı düşmez
  perform core.cron_lifecycle(); perform core.cron_expire_listings(); perform core.cron_cleanup();
  select count(*) into n from core.job_log where not ok;
  if n <> 0 then raise exception 'Beklenmeyen hata kaydı: %', n; end if;
  -- günlük kontrol bir satır yazar ve temiz çıkar
  perform core.cron_reconcile();
  select * into r from core.job_log where job = 'reconcile' order by id desc limit 1;
  if r.id is null or not r.ok then raise exception 'reconcile kaydı beklenmedik: %', r.detail; end if;
  -- eski kayıtlar silinir
  insert into core.job_log (job, at, ok) values ('x', now() - interval '91 days', true), ('y', now() - interval '89 days', true);
  perform core.cron_cleanup();
  if exists (select 1 from core.job_log where job = 'x') or not exists (select 1 from core.job_log where job = 'y') then
    raise exception 'Temizlik yanlış';
  end if;
  -- RLS açık
  if not (select relrowsecurity from pg_class where oid = 'core.job_log'::regclass) then raise exception 'job_log RLS kapalı'; end if;
  raise notice 'TÜM DENEMELER GEÇTİ (0008)';
end $$;
rollback;
