-- 0044 zamanlanmış işlerde hata yalıtımı ve sağlık uyarısı
-- 1) auction.run_lifecycle(): her açık artırma kendi hata yakalamasında; biri bozuksa diğerleri işlenmeye devam eder.
-- 2) core.cron_lifecycle(): hatalı açık artırmalar tek kayıt olarak (saatte en çok bir kez aynı liste) yazılır; düzelince "düzeldi" kaydı düşer.
-- 3) core.cron_expire_listings(): hata sonrası ilk başarılı çalışmada "düzeldi" kaydı düşer.
-- 4) api.admin_health(): yöneticiye "şu an sorunlu iş var mı" bilgisi (admin panelinin üstündeki uyarı bunu kullanır).
-- Tablo ve veriye dokunmaz (yalnızca işlevler).

-- ============================================================ 1) Açık artırma döngüsü: açık artırma başına hata yakalama
create or replace function auction.run_lifecycle() returns jsonb
language plpgsql security definer set search_path = auction, finance, core, pg_temp as $$
declare a record; s record; n_start int := 0; n_end int := 0; n_nobid int := 0; n_auto int := 0;
        v_fail jsonb := '[]'::jsonb;
begin
  begin
    update auction.auctions set status = 'live'
     where status = 'scheduled' and starts_at <= now() and ends_at > now();
    get diagnostics n_start = row_count;
  exception when others then
    n_start := 0;
    v_fail := v_fail || jsonb_build_object('auction', null, 'step', 'start', 'error', sqlerrm);
  end;

  for a in select * from auction.auctions where status in ('scheduled', 'live') and ends_at <= now()
           order by ends_at for update skip locked loop
    begin
      if a.bid_count = 0 then
        for s in select id from auction.seats where auction_id = a.id and status = 'seated' loop
          perform auction._release_seat(s.id, 'released');
        end loop;
        update auction.auctions set status = 'no_bids', decided_at = now(), decided_by_system = true where id = a.id;
        update auction.listings set status = 'passive' where id = a.listing_id and status = 'live';
        n_nobid := n_nobid + 1;
      else
        for s in select id from auction.seats where auction_id = a.id and status = 'seated' and user_id <> a.last_bidder_id loop
          perform auction._release_seat(s.id, 'lost');
        end loop;
        update auction.auctions set status = 'awaiting_owner',
          confirm_deadline = now() + make_interval(mins => auction._num_setting('auction.owner_confirm_minutes')::int)
         where id = a.id;
        n_end := n_end + 1;
      end if;
    exception when others then
      -- bu açık artırmanın değişiklikleri geri alınır, sıradakilere geçilir
      v_fail := v_fail || jsonb_build_object('auction', a.id, 'step', 'end', 'error', sqlerrm);
    end;
  end loop;

  for a in select id from auction.auctions where status = 'awaiting_owner' and confirm_deadline <= now()
           order by confirm_deadline for update skip locked loop
    begin
      perform auction._confirm_sale(a.id, true);
      n_auto := n_auto + 1;
    exception when others then
      v_fail := v_fail || jsonb_build_object('auction', a.id, 'step', 'confirm', 'error', sqlerrm);
    end;
  end loop;

  return jsonb_build_object('started', n_start, 'ended_with_bids', n_end, 'ended_no_bids', n_nobid,
                            'auto_confirmed', n_auto, 'failed', v_fail);
end $$;

-- ============================================================ 2) Kayıt yazan sarmalayıcılar
-- Kayıt kuralı: iş olduysa ya da hata varsa kayıt düşer. Aynı hatalı liste saatte bir kez yazılır (kayıt şişmesin).
-- Önceki kayıt hataysa ve şimdi sorun yoksa "düzeldi" kaydı düşer; böylece panelde iş yeşile döner.
create or replace function core.cron_lifecycle() returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare r jsonb; v_fail jsonb; v_work boolean; v_ids jsonb; v_last_ok boolean;
begin
  r := auction.run_lifecycle();
  v_fail := coalesce(r -> 'failed', '[]'::jsonb);
  v_work := coalesce((r ->> 'started')::int, 0) + coalesce((r ->> 'ended_with_bids')::int, 0)
          + coalesce((r ->> 'ended_no_bids')::int, 0) + coalesce((r ->> 'auto_confirmed')::int, 0) > 0;
  select ok into v_last_ok from core.job_log where job = 'lifecycle' order by id desc limit 1;

  if jsonb_array_length(v_fail) > 0 then
    select coalesce(jsonb_agg(distinct f ->> 'auction'), '[]'::jsonb) into v_ids from jsonb_array_elements(v_fail) f;
    if not exists (select 1 from core.job_log
                    where job = 'lifecycle' and not ok and at > now() - interval '1 hour' and detail -> 'failed_ids' = v_ids) then
      insert into core.job_log (job, ok, detail)
      values ('lifecycle', false, (r - 'failed') || jsonb_build_object('failed', v_fail, 'failed_ids', v_ids,
              'error', 'Bazı açık artırmalar işlenemedi: ' || jsonb_array_length(v_fail) || ' kayıt'));
    end if;
  elsif v_work then
    insert into core.job_log (job, ok, detail)
    values ('lifecycle', true, (r - 'failed') || case when v_last_ok is false then jsonb_build_object('recovered', true) else '{}'::jsonb end);
  elsif v_last_ok is false then
    insert into core.job_log (job, ok, detail) values ('lifecycle', true, jsonb_build_object('recovered', true));
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('lifecycle', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

create or replace function core.cron_expire_listings() returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare n int; v_last_ok boolean;
begin
  n := auction.expire_listings();
  select ok into v_last_ok from core.job_log where job = 'expire_listings' order by id desc limit 1;
  if n > 0 then
    insert into core.job_log (job, ok, detail)
    values ('expire_listings', true, jsonb_build_object('passivated', n) || case when v_last_ok is false then jsonb_build_object('recovered', true) else '{}'::jsonb end);
  elsif v_last_ok is false then
    insert into core.job_log (job, ok, detail) values ('expire_listings', true, jsonb_build_object('recovered', true));
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('expire_listings', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;

revoke all on function core.cron_lifecycle(), core.cron_expire_listings() from public, anon, authenticated;

-- ============================================================ 3) Sağlık özeti (admin panelinin üst uyarısı)
-- Sorun sayılanlar: (a) son kaydı hata olan iş, (b) pg_cron'un son 1 saatteki hatalı çalışmaları,
-- (c) çalışması gereken ama son dakikalarda hiç çalışmamış zamanlayıcı (açık artırma döngüsü 10 dk, ilan süresi 20 dk).
create or replace function api.admin_health() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_jobs jsonb; v_cronfail jsonb := '[]'::jsonb; v_stale jsonb := '[]'::jsonb;
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('job', x.job, 'at', x.at, 'detail', x.detail) order by x.at desc), '[]'::jsonb) into v_jobs
    from (select distinct on (job) job, at, ok, detail from core.job_log order by job, id desc) x
   where not x.ok;

  if to_regclass('cron.job_run_details') is not null then
    execute $q$
      select coalesce(jsonb_agg(jsonb_build_object('job', y.jobname, 'at', y.start_time, 'message', left(y.return_message, 200)) order by y.start_time desc), '[]'::jsonb)
        from (select j.jobname, d.start_time, d.return_message
                from cron.job_run_details d join cron.job j on j.jobid = d.jobid
               where d.status = 'failed' and d.start_time > now() - interval '1 hour'
               order by d.start_time desc limit 10) y $q$ into v_cronfail;
    execute $q$
      select coalesce(jsonb_agg(jsonb_build_object('job', j.jobname)), '[]'::jsonb)
        from cron.job j
       where j.active and ((j.jobname = 'ab_lifecycle' and not exists (select 1 from cron.job_run_details d where d.jobid = j.jobid and d.start_time > now() - interval '10 minutes'))
                        or (j.jobname = 'ab_expire_listings' and not exists (select 1 from cron.job_run_details d where d.jobid = j.jobid and d.start_time > now() - interval '20 minutes'))) $q$ into v_stale;
  end if;

  return jsonb_build_object('failed_jobs', v_jobs, 'cron_failed', v_cronfail, 'cron_stale', v_stale,
    'problem_count', jsonb_array_length(v_jobs) + jsonb_array_length(v_cronfail) + jsonb_array_length(v_stale));
end $$;

revoke execute on function api.admin_health() from public, anon;
grant execute on function api.admin_health() to authenticated;
