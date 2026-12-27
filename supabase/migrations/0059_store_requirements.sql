-- 0059 Mağaza zorunlu özellikleri: hesap silme, ilan şikayeti, kullanıcı engelleme, gizlilik politikası
-- KULLANICI KARARLARI (27 Aralık, Apple App Store ve Google Play zorunlulukları için):
--  1) HESAP SİLME: açık iş varsa (cüzdan bakiyesi, masada olma, yayındaki ilan, açık ekspertiz talebi, bekleyen para iadesi) silinmez;
--     ekranda neyin bitmesi gerektiği yazılır. İş bitince silme isteği açılır; 7 gün (ayar) içinde vazgeçilebilir.
--     Süre dolunca kişisel bilgi silinir (ad, e-posta, telefon, adres, firma ve yetkili bilgisi, oturumlar, favoriler, bildirimler);
--     defter, teklif, satış ve onay kayıtları "Silinmiş üye" adıyla KALIR (silinemez). Hesap giriş yapamaz hale gelir.
--  2) İLAN ŞİKAYETİ: yalnızca giriş yapmış üye, nedenler listesinden seçer; ilan kendiliğinden GİZLENMEZ; karar çalışanda.
--  3) ENGELLEME: üyeler arası mesajlaşma sistemde YOK; engelleme bu yüzden (a) engellenen satıcının ilanları engelleyenin
--     listelerinde görünmez, (b) engelleyen satıcı ise ÜCRETSİZ ilan iletişim bilgisi engellenene gösterilmez. Açık artırma teklifleri
--     ve açık artırma satış iletişimi ETKİLENMEZ (adillik, satış tamamlanabilsin).
--  4) Gizlilik politikası: yeni sözleşme kaydı `privacy` (içeriksiz; içerik girilene kadar alt bilgide görünmez).
-- Yeni yönetici eylemleri düğme düğme kutucukla (alan users, core.has_action). Enum eklenmez (profile_status 'closed' zaten var).

-- ============================================================ 1) Ayarlar
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('account.deletion_grace_days', '7',  'number', 'general', true,  'Hesap silme isteğinden sonra kaç gün içinde vazgeçilebilir (süre dolunca kişisel bilgi silinir)'),
  ('report.max_per_day',          '10', 'number', 'general', false, 'Bir üyenin 24 saatte en çok kaç ilan şikayeti açabileceği'),
  ('block.max_per_user',          '200','number', 'general', false, 'Bir üyenin en çok kaç kişiyi engelleyebileceği'),
  ('outbox.kind.report',          '"none"', 'text', 'general', false, 'İlan şikayeti sonucu bildirimi: none, email, sms, both')
on conflict (key) do nothing;

-- ============================================================ 2) Tablolar
-- 2a) Hesap silme istekleri (silinmez; kapanan kayıt değişmez)
create table core.account_deletions (
  id            uuid primary key default gen_random_uuid(),
  code          text not null unique default core.random_code('SIL', 6),
  user_id       uuid not null references core.profiles(id),
  status        text not null default 'pending' check (status in ('pending', 'cancelled', 'completed')),
  requested_at  timestamptz not null default now(),
  scheduled_at  timestamptz not null,
  cancelled_at  timestamptz,
  cancel_source text check (cancel_source in ('user', 'admin', 'system')),
  cancel_note   text,
  cancelled_by  uuid references core.profiles(id),
  completed_at  timestamptz
);
create unique index account_deletions_one_pending on core.account_deletions (user_id) where status = 'pending';
create index account_deletions_due_idx on core.account_deletions (scheduled_at) where status = 'pending';
alter table core.account_deletions enable row level security;
revoke all on core.account_deletions from anon, authenticated;

create or replace function core.account_deletions_guard() returns trigger
language plpgsql set search_path = pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Hesap silme kayıtları silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'pending' then
    raise exception 'Kapanmış hesap silme kaydı değişmez' using errcode = 'insufficient_privilege';
  end if;
  if new.user_id <> old.user_id or new.requested_at <> old.requested_at or new.code <> old.code then
    raise exception 'Hesap silme kaydının sahibi ve tarihi değişmez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger account_deletions_guard before update or delete on core.account_deletions
  for each row execute function core.account_deletions_guard();
revoke all on function core.account_deletions_guard() from public, anon, authenticated;

-- 2b) İlan şikayetleri (silinmez; bir üye bir ilanı bir kez şikayet eder)
create table auction.listing_reports (
  id            uuid primary key default gen_random_uuid(),
  listing_id    uuid not null references auction.listings(id),
  reporter_id   uuid not null references core.profiles(id),
  reason        text not null check (reason in ('wrong_info', 'fake_listing', 'inappropriate', 'fraud', 'other')),
  note          text check (note is null or length(note) <= 500),
  status        text not null default 'open' check (status in ('open', 'resolved', 'dismissed')),
  decision_note text,
  decided_by    uuid references core.profiles(id),
  decided_at    timestamptz,
  created_at    timestamptz not null default now(),
  constraint listing_reports_once unique (listing_id, reporter_id),
  constraint listing_reports_other_note check (reason <> 'other' or length(btrim(coalesce(note, ''))) >= 5)
);
create index listing_reports_status_idx on auction.listing_reports (status, created_at);
create index listing_reports_reporter_idx on auction.listing_reports (reporter_id, created_at desc);
alter table auction.listing_reports enable row level security;
revoke all on auction.listing_reports from anon, authenticated;

create or replace function auction.listing_reports_guard() returns trigger
language plpgsql set search_path = pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Şikayet kayıtları silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.status <> 'open' then
    raise exception 'Karara bağlanmış şikayet değişmez' using errcode = 'insufficient_privilege';
  end if;
  if new.listing_id <> old.listing_id or new.reporter_id <> old.reporter_id or new.reason <> old.reason
     or new.note is distinct from old.note or new.created_at <> old.created_at then
    raise exception 'Şikayetin içeriği değişmez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger listing_reports_guard before update or delete on auction.listing_reports
  for each row execute function auction.listing_reports_guard();
revoke all on function auction.listing_reports_guard() from public, anon, authenticated;

-- 2c) Engellemeler (engelleyen kaldırabilir; silme serbest)
create table core.user_blocks (
  blocker_id uuid not null references core.profiles(id),
  blocked_id uuid not null references core.profiles(id),
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index user_blocks_blocked_idx on core.user_blocks (blocked_id);
alter table core.user_blocks enable row level security;
revoke all on core.user_blocks from anon, authenticated;

-- ============================================================ 3) Gizlilik politikası sözleşme kaydı ve alt bilgi bağlantısı
insert into legal.documents (code, title, places, required, sort)
values ('privacy', 'Gizlilik politikası', '{}', false, 85)
on conflict (code) do nothing;

insert into info.footer_links (group_code, label, kind, ref, sort)
select 'legal', 'Gizlilik politikası', 'legal', 'privacy', 25
 where not exists (select 1 from info.footer_links where kind = 'legal' and ref = 'privacy');

-- ============================================================ 4) Yönetici eylemleri (kutucuk)
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('users.report.decide',   'users', 'İlan şikayetleri', 'İlan şikayetine karar verir (çözüldü / reddedildi, gerekçeli)',        'approve', false, 10),
  ('users.deletion.cancel', 'users', 'Hesap silme',      'Üyenin hesap silme isteğini iptal eder (gerekçeli)',                    'approve', false, 10)
on conflict (key) do nothing;

-- Mevcut roller: eski seviyesinin kapsadığı kutucuklar verilir (0056/0058 ile aynı kural)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key
  from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where a.key in ('users.report.decide', 'users.deletion.cancel')
on conflict do nothing;

-- ============================================================ 5) Yardımcılar (kimseye açık değil)
-- Kısa görünen ad: kurumsalda firma kısa adı, bireyselde "Ad S."
create or replace function core._short_label(p_user uuid) returns text
language sql stable security definer set search_path = core, pg_temp as $$
  select case
    when p.status = 'closed' then 'Silinmiş üye'
    else coalesce(
      (select cp.short_name from core.corporate_profiles cp where cp.user_id = p.id and cp.status = 'approved'),
      nullif(trim(
        split_part(trim(coalesce(p.full_name, '')), ' ', 1) ||
        case when position(' ' in trim(coalesce(p.full_name, ''))) > 0
             then ' ' || left(regexp_replace(trim(p.full_name), '^.*\s', ''), 1) || '.' else '' end), ''),
      'Üye') end
  from core.profiles p where p.id = p_user
$$;
revoke all on function core._short_label(uuid) from public, anon, authenticated;

-- Bu ilan sahibini ben engelledim mi? (giriş yoksa hayır)
create or replace function core._blocked_by_me(p_owner uuid) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select auth.uid() is not null and exists (
    select 1 from core.user_blocks b where b.blocker_id = auth.uid() and b.blocked_id = p_owner)
$$;
revoke all on function core._blocked_by_me(uuid) from public, anon, authenticated;

-- Hesap silmeyi engelleyen açık işler (boş dizi = silinebilir)
create or replace function core._deletion_blockers(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = core, auction, finance, expertise, pg_temp as $$
declare v jsonb := '[]'::jsonb; n int; w record;
begin
  if not core._is_member(p_user) then
    return jsonb_build_array(jsonb_build_object('code', 'not_member', 'label', 'Bu hesap üye hesabı değil, buradan silinemez.'));
  end if;
  if core.is_suspended(p_user) then
    v := v || jsonb_build_object('code', 'suspended', 'label', 'Hesabın askıda. Silme için destek ekibiyle iletişime geç.');
  end if;
  select coalesce(b.total, 0) as total, coalesce(b.held, 0) as held into w
    from (select 1) x left join finance.wallet_balances b on b.user_id = p_user;
  if w.total <> 0 or w.held <> 0 then
    v := v || jsonb_build_object('code', 'wallet', 'label', 'Cüzdanında bakiye var. Önce para iadesi iste ya da bakiyeni kullan.',
                                 'amount', w.total, 'held', w.held);
  end if;
  select count(*) into n from finance.withdrawals where user_id = p_user and status = 'requested';
  if n > 0 then
    v := v || jsonb_build_object('code', 'withdrawal', 'label', 'Bekleyen para iade talebin var. Sonuçlanmasını bekle.', 'count', n);
  end if;
  select count(*) into n from auction.seats s join auction.auctions a on a.id = s.auction_id
   where s.user_id = p_user
     and ((s.status = 'seated' and a.status in ('scheduled', 'live', 'awaiting_owner'))
          or (a.status = 'awaiting_owner' and a.last_bidder_id = p_user));
  if n > 0 then
    v := v || jsonb_build_object('code', 'seat', 'label', 'Açık artırma masasındasın ya da kazandığın satış onay bekliyor. Bitmesini bekle ya da masadan ayrıl.', 'count', n);
  end if;
  select count(*) into n from auction.listings where owner_id = p_user and status in ('pending_approval', 'live');
  n := n + (select count(*) from auction.auctions a join auction.listings l on l.id = a.listing_id
             where l.owner_id = p_user and l.status not in ('pending_approval', 'live')
               and a.status in ('scheduled', 'live', 'awaiting_owner'));
  if n > 0 then
    v := v || jsonb_build_object('code', 'listing', 'label', 'Yayında ya da onay bekleyen ilanın var. Önce ilanlarını kaldır ya da satışı tamamla.', 'count', n);
  end if;
  select count(*) into n from expertise.requests where requester_id = p_user and status not in ('completed', 'cancelled');
  if n > 0 then
    v := v || jsonb_build_object('code', 'expertise', 'label', 'Devam eden ekspertiz talebin var. Tamamlanmasını bekle ya da iptal et.', 'count', n);
  end if;
  select count(*) into n from auction.package_subscriptions where user_id = p_user and ends_at > now();
  if n > 0 then
    v := v || jsonb_build_object('code', 'package', 'label', 'Süresi dolmamış ilan paketin var. Paket süresinin dolmasını bekle.', 'count', n);
  end if;
  return v;
end $$;
revoke all on function core._deletion_blockers(uuid) from public, anon, authenticated;

-- Kişisel bilgiyi siler, kayıtları "Silinmiş üye" adıyla bırakır (silme süresi dolunca zamanlanmış iş çağırır)
create or replace function core._anonymize_member(p_user uuid) returns void
language plpgsql security definer set search_path = core, auction, expertise, eids, pg_temp as $$
declare c record;
begin
  update core.profiles set full_name = 'Silinmiş üye', email = null, phone = null, phone_verified_at = null,
         city_id = null, district_id = null, status = 'closed'
   where id = p_user;

  -- Kurumsal bilgiler: firma ve yetkili bilgisi silinir, belge dosyaları silme kuyruğuna girer
  for c in select tax_cert_path, eids_auth_path from core.corporate_profiles where user_id = p_user loop
    insert into expertise.file_deletions (path)
    select 'corporate-docs/' || x from unnest(array[c.tax_cert_path, c.eids_auth_path]) x where coalesce(x, '') <> '';
  end loop;
  update core.corporate_profiles set company_name = 'Silinmiş firma', short_name = 'Silinmiş firma', tax_office = 'Silinmiş',
         tax_no = '0000000000', rep_name = 'Silinmiş', rep_tc_enc = '\x'::bytea, rep_tc_hash = 'deleted:' || p_user::text,
         tax_cert_path = '', eids_auth_path = '', status = 'suspended', decision_note = 'Hesap silindi'
   where user_id = p_user;

  -- Ekspertiz talepleri (hepsi kapanmış): talep eden ve araç sahibi bilgileri silinir
  update expertise.requests set requester_name = null, requester_phone = null, requester_email = null,
         owner_name = 'Silinmiş', owner_phone = '-', car_address = 'Silinmiş'
   where requester_id = p_user;

  delete from core.favorites where user_id = p_user;
  delete from core.saved_searches where user_id = p_user;
  delete from core.notifications where user_id = p_user;
  delete from core.notify_prefs where user_id = p_user;
  delete from core.phone_verifications where user_id = p_user;
  delete from core.outbox where user_id = p_user;
  delete from core.user_blocks where blocker_id = p_user or blocked_id = p_user;
  delete from eids.identities where user_id = p_user;

  -- Giriş kaydı: e-posta ve parola silinir, hesap kilitlenir, oturumlar kapanır
  update auth.users set email = 'silinmis-' || p_user::text || '@silinmis.invalid', encrypted_password = null,
         raw_user_meta_data = '{}'::jsonb
   where id = p_user;
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'phone') then
    execute format('update auth.users set phone = null where id = %L', p_user);
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'banned_until') then
    execute format('update auth.users set banned_until = %L where id = %L', 'infinity', p_user);
  end if;
  delete from auth.identities where user_id = p_user;
  delete from auth.mfa_factors where user_id = p_user;
  delete from auth.refresh_tokens where user_id = p_user::text;
  if to_regclass('auth.sessions') is not null then
    execute format('delete from auth.sessions where user_id = %L', p_user);
  end if;
end $$;
revoke all on function core._anonymize_member(uuid) from public, anon, authenticated;

-- Süresi dolan silme isteklerini sonuçlandırır. Her istek kendi hata yakalamasında (biri bozulursa diğerleri sürer).
create or replace function core.finalize_account_deletions() returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare r record; b jsonb; v_done int := 0; v_cancelled int := 0; v_failed jsonb := '[]'::jsonb;
begin
  for r in select id, user_id, code from core.account_deletions
            where status = 'pending' and scheduled_at <= now() order by scheduled_at loop
    begin
      b := core._deletion_blockers(r.user_id);
      if jsonb_array_length(b) > 0 then
        update core.account_deletions set status = 'cancelled', cancelled_at = now(), cancel_source = 'system',
               cancel_note = 'Silme anında açık iş bulundu: ' || (select string_agg(x ->> 'code', ', ') from jsonb_array_elements(b) x)
         where id = r.id;
        perform core.notify(r.user_id, 'account', 'Hesap silme isteğin iptal edildi',
          'Silme zamanı geldiğinde hesabında açık iş bulunduğu için isteğin iptal edildi. İşler bitince yeniden isteyebilirsin.',
          '/hesabim/hesabi-sil', 'del-sys:' || r.id::text);
        v_cancelled := v_cancelled + 1;
      else
        perform core._anonymize_member(r.user_id);
        update core.account_deletions set status = 'completed', completed_at = now() where id = r.id;
        perform core.write_audit('member.account_deleted', 'profiles', r.user_id::text, null, jsonb_build_object('code', r.code));
        v_done := v_done + 1;
      end if;
    exception when others then
      v_failed := v_failed || jsonb_build_object('code', r.code, 'error', sqlerrm, 'state', sqlstate);
    end;
  end loop;
  return jsonb_build_object('done', v_done, 'cancelled', v_cancelled, 'failed', v_failed);
end $$;
revoke all on function core.finalize_account_deletions() from public, anon, authenticated;

create or replace function core.cron_account_deletions() returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare r jsonb; v_last_ok boolean;
begin
  r := core.finalize_account_deletions();
  select ok into v_last_ok from core.job_log where job = 'account_deletion' order by id desc limit 1;
  if jsonb_array_length(r -> 'failed') > 0 then
    insert into core.job_log (job, ok, detail) values ('account_deletion', false, r);
  elsif (r ->> 'done')::int > 0 or (r ->> 'cancelled')::int > 0 then
    insert into core.job_log (job, ok, detail)
    values ('account_deletion', true, (r - 'failed') || case when v_last_ok is false then jsonb_build_object('recovered', true) else '{}'::jsonb end);
  elsif v_last_ok is false then
    insert into core.job_log (job, ok, detail) values ('account_deletion', true, jsonb_build_object('recovered', true));
  end if;
exception when others then
  insert into core.job_log (job, ok, detail) values ('account_deletion', false, jsonb_build_object('error', sqlerrm, 'state', sqlstate));
end $$;
revoke all on function core.cron_account_deletions() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.unschedule(jobid) from cron.job where jobname = 'ab_account_deletion';
    perform cron.schedule('ab_account_deletion', '20 * * * *', 'select core.cron_account_deletions()');
  end if;
end $$;

-- ============================================================ 6) Üye işlevleri: hesap silme
create or replace function api.my_deletion_status() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_uid uuid := auth.uid(); v_grace int; d core.account_deletions; b jsonb;
begin
  if v_uid is null then raise exception 'Giriş gerekli' using errcode = 'insufficient_privilege'; end if;
  v_grace := greatest(coalesce((select (value #>> '{}')::int from core.settings where key = 'account.deletion_grace_days'), 7), 0);
  select * into d from core.account_deletions where user_id = v_uid and status = 'pending';
  b := core._deletion_blockers(v_uid);
  return jsonb_build_object(
    'grace_days', v_grace,
    'blockers', b,
    'can_request', jsonb_array_length(b) = 0 and d.id is null,
    'pending', case when d.id is null then null else jsonb_build_object(
        'id', d.id, 'code', d.code, 'requested_at', d.requested_at, 'scheduled_at', d.scheduled_at) end);
end $$;

create or replace function api.request_account_deletion() returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_uid uuid := auth.uid(); v_grace int; b jsonb; d core.account_deletions;
begin
  if v_uid is null then raise exception 'Giriş gerekli' using errcode = 'insufficient_privilege'; end if;
  select * into d from core.account_deletions where user_id = v_uid and status = 'pending';
  if found then
    return jsonb_build_object('ok', true, 'already', true, 'code', d.code, 'scheduled_at', d.scheduled_at);
  end if;
  b := core._deletion_blockers(v_uid);
  if jsonb_array_length(b) > 0 then
    return jsonb_build_object('ok', false, 'blockers', b);
  end if;
  v_grace := greatest(coalesce((select (value #>> '{}')::int from core.settings where key = 'account.deletion_grace_days'), 7), 0);
  insert into core.account_deletions (user_id, scheduled_at)
  values (v_uid, now() + make_interval(days => v_grace)) returning * into d;
  perform core.notify(v_uid, 'account', 'Hesap silme isteğin alındı',
    'Hesabın ' || to_char(d.scheduled_at at time zone 'Europe/Istanbul', 'DD.MM.YYYY HH24:MI') ||
    ' tarihinde silinecek. O zamana kadar vazgeçebilirsin.', '/hesabim/hesabi-sil', 'del-req:' || d.id::text);
  perform core.write_audit('member.deletion_requested', 'profiles', v_uid::text, null, jsonb_build_object('code', d.code));
  return jsonb_build_object('ok', true, 'already', false, 'code', d.code, 'scheduled_at', d.scheduled_at);
end $$;

create or replace function api.cancel_account_deletion() returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_uid uuid := auth.uid(); d core.account_deletions;
begin
  if v_uid is null then raise exception 'Giriş gerekli' using errcode = 'insufficient_privilege'; end if;
  update core.account_deletions set status = 'cancelled', cancelled_at = now(), cancel_source = 'user', cancelled_by = v_uid
   where user_id = v_uid and status = 'pending' returning * into d;
  if not found then
    return jsonb_build_object('ok', false, 'message', 'Bekleyen silme isteğin yok');
  end if;
  perform core.notify(v_uid, 'account', 'Hesap silme isteğinden vazgeçtin', 'Hesabın silinmeyecek.', '/hesabim', 'del-can:' || d.id::text);
  perform core.write_audit('member.deletion_cancelled', 'profiles', v_uid::text, null, jsonb_build_object('code', d.code, 'by', 'user'));
  return jsonb_build_object('ok', true);
end $$;

-- ============================================================ 7) Üye işlevleri: ilan şikayeti
create or replace function api.report_listing(p_listing uuid, p_reason text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_uid uuid := auth.uid(); l auction.listings; v_note text := nullif(btrim(coalesce(p_note, '')), ''); v_id uuid;
  v_max int := greatest(coalesce((select (value #>> '{}')::int from core.settings where key = 'report.max_per_day'), 10), 1);
begin
  if v_uid is null then raise exception 'Şikayet için giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  if core.is_suspended(v_uid) then
    raise exception 'Hesabınız askıya alındı. Bu süre içinde işlem yapamazsınız.' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or p_reason not in ('wrong_info', 'fake_listing', 'inappropriate', 'fraud', 'other') then
    raise exception 'Şikayet nedeni geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_reason = 'other' and (v_note is null or length(v_note) < 5) then
    raise exception 'Lütfen şikayetini en az 5 karakterle açıkla' using errcode = 'invalid_parameter_value';
  end if;
  if v_note is not null and length(v_note) > 500 then
    raise exception 'Açıklama en çok 500 karakter olabilir' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_listing and status = 'live';
  if not found then raise exception 'İlan bulunamadı' using errcode = 'no_data_found'; end if;
  if l.owner_id = v_uid then raise exception 'Kendi ilanını şikayet edemezsin' using errcode = 'invalid_parameter_value'; end if;
  if exists (select 1 from auction.listing_reports where listing_id = p_listing and reporter_id = v_uid) then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  if (select count(*) from auction.listing_reports where reporter_id = v_uid and created_at > now() - interval '24 hours') >= v_max then
    raise exception 'Bugün çok fazla şikayet gönderdin. Lütfen daha sonra tekrar dene.' using errcode = 'invalid_parameter_value';
  end if;
  insert into auction.listing_reports (listing_id, reporter_id, reason, note)
  values (p_listing, v_uid, p_reason, v_note) returning id into v_id;
  perform core.notify_admins('admin_alert', 'Yeni ilan şikayeti', coalesce(l.public_code, '') || ' ilanı şikayet edildi.', '/sikayetler', 'report:' || v_id::text);
  return jsonb_build_object('ok', true, 'already', false);
end $$;

-- Ilan sayfası için: şikayet ettim mi, satıcıyı engelledim mi?
create or replace function api.my_listing_flags(p_listing uuid) returns jsonb
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select jsonb_build_object(
    'logged_in', auth.uid() is not null,
    'own', coalesce(l.owner_id = auth.uid(), false),
    'reported', exists (select 1 from auction.listing_reports r where r.listing_id = l.id and r.reporter_id = auth.uid()),
    'owner_blocked', core._blocked_by_me(l.owner_id))
  from auction.listings l where l.id = p_listing
$$;

-- ============================================================ 8) Üye işlevleri: engelleme
create or replace function api.block_listing_owner(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_uid uuid := auth.uid(); v_owner uuid;
  v_max int := greatest(coalesce((select (value #>> '{}')::int from core.settings where key = 'block.max_per_user'), 200), 1);
begin
  if v_uid is null then raise exception 'Engellemek için giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select owner_id into v_owner from auction.listings where id = p_listing;
  if v_owner is null then raise exception 'İlan bulunamadı' using errcode = 'no_data_found'; end if;
  if v_owner = v_uid then raise exception 'Kendini engelleyemezsin' using errcode = 'invalid_parameter_value'; end if;
  if not core._is_member(v_owner) then raise exception 'Bu kullanıcı engellenemez' using errcode = 'invalid_parameter_value'; end if;
  if (select count(*) from core.user_blocks where blocker_id = v_uid) >= v_max then
    raise exception 'En fazla % kişiyi engelleyebilirsin', v_max using errcode = 'invalid_parameter_value';
  end if;
  insert into core.user_blocks (blocker_id, blocked_id) values (v_uid, v_owner) on conflict do nothing;
  return jsonb_build_object('ok', true);
end $$;

create or replace function api.unblock_user(p_user uuid) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş gerekli' using errcode = 'insufficient_privilege'; end if;
  delete from core.user_blocks where blocker_id = auth.uid() and blocked_id = p_user;
  return jsonb_build_object('ok', true);
end $$;

create or replace function api.my_blocks() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Giriş gerekli' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', b.blocked_id, 'name', core._short_label(b.blocked_id), 'blocked_at', b.created_at)
                                    order by b.created_at desc)
                     from core.user_blocks b where b.blocker_id = auth.uid()), '[]'::jsonb);
end $$;

-- ============================================================ 9) Yönetici: ilan şikayetleri
create or replace function api.admin_list_listing_reports(
  p_status text default 'open', p_q text default null, p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql stable security definer set search_path = core, auction, pg_temp as $$
declare v_q text := nullif(trim(p_q), ''); v_counts jsonb; v_total int; v_items jsonb;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Şikayetleri görme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status is not null and p_status not in ('open', 'resolved', 'dismissed') then
    raise exception 'Durum geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select jsonb_build_object(
           'open', count(*) filter (where status = 'open'),
           'resolved', count(*) filter (where status = 'resolved'),
           'dismissed', count(*) filter (where status = 'dismissed')) into v_counts
    from auction.listing_reports;

  select count(*) into v_total
    from auction.listing_reports r
    join auction.listings l on l.id = r.listing_id
    join core.profiles rp on rp.id = r.reporter_id
    join core.profiles op on op.id = l.owner_id
   where (p_status is null or r.status = p_status)
     and (v_q is null or l.public_code ilike '%' || v_q || '%' or l.title ilike '%' || v_q || '%'
          or rp.full_name ilike '%' || v_q || '%' or op.full_name ilike '%' || v_q || '%');

  select coalesce(jsonb_agg(x order by (x ->> 'sort_open')::int, x ->> 'created_at' desc), '[]'::jsonb) into v_items
    from (
      select jsonb_build_object(
               'id', r.id, 'status', r.status, 'reason', r.reason, 'note', r.note, 'created_at', r.created_at,
               'sort_open', case when r.status = 'open' then 0 else 1 end,
               'listing_id', l.id, 'code', l.public_code, 'title', l.title, 'kind', l.kind, 'listing_status', l.status,
               'owner_id', op.id, 'owner_name', op.full_name,
               'reporter_id', rp.id, 'reporter_name', rp.full_name,
               'report_count', (select count(*) from auction.listing_reports r2 where r2.listing_id = l.id),
               'decision_note', r.decision_note, 'decided_at', r.decided_at,
               'decided_by_name', (select full_name from core.profiles where id = r.decided_by)) as x
        from auction.listing_reports r
        join auction.listings l on l.id = r.listing_id
        join core.profiles rp on rp.id = r.reporter_id
        join core.profiles op on op.id = l.owner_id
       where (p_status is null or r.status = p_status)
         and (v_q is null or l.public_code ilike '%' || v_q || '%' or l.title ilike '%' || v_q || '%'
              or rp.full_name ilike '%' || v_q || '%' or op.full_name ilike '%' || v_q || '%')
       order by case when r.status = 'open' then 0 else 1 end, r.created_at desc
       limit least(greatest(coalesce(p_limit, 25), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) t;

  return jsonb_build_object('counts', v_counts, 'total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_decide_listing_report(p_id uuid, p_decision text, p_note text) returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare r auction.listing_reports; v_note text := nullif(btrim(coalesce(p_note, '')), ''); v_code text;
begin
  if not core.has_action('users.report.decide') then
    raise exception 'Şikayete karar verme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_decision not in ('resolved', 'dismissed') then
    raise exception 'Karar geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if v_note is null or length(v_note) < 5 then
    raise exception 'Karar gerekçesi en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update auction.listing_reports set status = p_decision, decision_note = v_note, decided_by = auth.uid(), decided_at = now()
   where id = p_id and status = 'open' returning * into r;
  if not found then
    raise exception 'Şikayet bulunamadı ya da karara bağlanmış' using errcode = 'no_data_found';
  end if;
  select public_code into v_code from auction.listings where id = r.listing_id;
  perform core.write_audit('listing_report.decide', 'listing_reports', p_id::text, null,
                           jsonb_build_object('decision', p_decision, 'listing', r.listing_id));
  perform core.notify(r.reporter_id, 'report', 'Şikayetin incelendi',
    coalesce(v_code, '') || ' numaralı ilan için gönderdiğin şikayet incelendi. Teşekkür ederiz.', null, 'report-decided:' || p_id::text);
end $$;

-- ============================================================ 10) Yönetici: hesap silme istekleri
create or replace function api.admin_account_deletions(p_status text default null, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_counts jsonb; v_items jsonb;
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status is not null and p_status not in ('pending', 'cancelled', 'completed') then
    raise exception 'Durum geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select jsonb_build_object(
           'pending', count(*) filter (where status = 'pending'),
           'cancelled', count(*) filter (where status = 'cancelled'),
           'completed', count(*) filter (where status = 'completed')) into v_counts
    from core.account_deletions;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'code', d.code, 'user_id', d.user_id, 'name', p.full_name, 'email', p.email,
           'status', d.status, 'requested_at', d.requested_at, 'scheduled_at', d.scheduled_at,
           'cancelled_at', d.cancelled_at, 'cancel_source', d.cancel_source, 'cancel_note', d.cancel_note,
           'completed_at', d.completed_at,
           'blockers_now', case when d.status = 'pending' then core._deletion_blockers(d.user_id) else null end)
         order by d.requested_at desc), '[]'::jsonb) into v_items
    from (select * from core.account_deletions
           where p_status is null or status = p_status
           order by requested_at desc
           limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) d
    join core.profiles p on p.id = d.user_id;
  return jsonb_build_object('counts', v_counts, 'items', v_items);
end $$;

create or replace function api.admin_cancel_account_deletion(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare d core.account_deletions; v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not core.has_action('users.deletion.cancel') then
    raise exception 'Silme isteğini iptal etme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if v_note is null or length(v_note) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  update core.account_deletions set status = 'cancelled', cancelled_at = now(), cancel_source = 'admin',
         cancel_note = v_note, cancelled_by = auth.uid()
   where id = p_id and status = 'pending' returning * into d;
  if not found then
    raise exception 'Bekleyen silme isteği bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.notify(d.user_id, 'account', 'Hesap silme isteğin iptal edildi',
    'Silme isteğin yönetici tarafından iptal edildi. Ayrıntı için destek ekibiyle iletişime geçebilirsin.', '/hesabim', 'del-adm:' || d.id::text);
  perform core.write_audit('member.deletion_cancelled', 'profiles', d.user_id::text, null,
                           jsonb_build_object('code', d.code, 'by', 'admin', 'note', v_note));
end $$;

-- ============================================================ 11) Mevcut işlevlere engelleme ve silinmiş üye görünümü
-- Teklif veren görünümü: silinmiş üye "Silinmiş üye" olarak görünür (0006'daki işlevin yerine geçer)
create or replace function auction._bidder_view(p_user uuid) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select jsonb_build_object(
    'first_name', case when p.status = 'closed' then 'Silinmiş üye' else coalesce(
        (select cp.short_name from core.corporate_profiles cp where cp.user_id = p.id and cp.status = 'approved'),
        nullif(split_part(trim(coalesce(p.full_name, '')), ' ', 1), ''), 'Üye') end,
    'from_city', c.name_from)
  from core.profiles p left join core.cities c on c.id = p.city_id where p.id = p_user
$$;

create or replace function pg_temp.patch_fn(p_sig text, p_old text, p_new text, p_count int default 1) returns void
language plpgsql as $f$
declare v_def text; v_cnt int;
begin
  v_def := pg_get_functiondef(p_sig::regprocedure);
  v_cnt := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_cnt <> p_count then
    raise exception 'Yama başarısız: % içinde "%" % kez bulundu, % bekleniyordu', p_sig, p_old, v_cnt, p_count;
  end if;
  execute replace(v_def, p_old, p_new);
end $f$;

do $patch$
begin
  -- Engellenen satıcının ilanları engelleyenin listelerinde görünmez (açık artırma listesi dahil)
  perform pg_temp.patch_fn('api.list_public_listings(text,text,smallint,integer,integer,smallint,smallint,integer,numeric,numeric,text,integer,integer)',
    $s$where l.status = 'live'$s$,
    $s$where l.status = 'live' and not core._blocked_by_me(l.owner_id)$s$);
  perform pg_temp.patch_fn('api.list_premium_listings(integer)',
    $s$where l.status = 'live' and l.premium_until > now()$s$,
    $s$where l.status = 'live' and l.premium_until > now() and not core._blocked_by_me(l.owner_id)$s$);
  perform pg_temp.patch_fn('api.list_upcoming_auctions(integer,integer)',
    $s$join auction.listings l on l.id = a.listing_id and l.status = 'live'$s$,
    $s$join auction.listings l on l.id = a.listing_id and l.status = 'live' and not core._blocked_by_me(l.owner_id)$s$);
  -- Ücretsiz ilan iletişim bilgisi: satıcının engellediği kişiye gösterilmez (açık artırma satış iletişimi etkilenmez)
  perform pg_temp.patch_fn('api.get_listing_contact(uuid)',
    $s$if l.status <> 'live' then return jsonb_build_object('state', 'hidden', 'kind', l.kind); end if;$s$,
    $s$if l.status <> 'live' then return jsonb_build_object('state', 'hidden', 'kind', l.kind); end if;
    if v_uid is not null and exists (select 1 from core.user_blocks b where b.blocker_id = l.owner_id and b.blocked_id = v_uid) then
      return jsonb_build_object('state', 'hidden', 'kind', l.kind);
    end if;$s$);
end $patch$;

-- ============================================================ 12) Yetkiler
revoke all on function
  api.my_deletion_status(), api.request_account_deletion(), api.cancel_account_deletion(),
  api.report_listing(uuid, text, text), api.my_listing_flags(uuid),
  api.block_listing_owner(uuid), api.unblock_user(uuid), api.my_blocks(),
  api.admin_list_listing_reports(text, text, int, int), api.admin_decide_listing_report(uuid, text, text),
  api.admin_account_deletions(text, int, int), api.admin_cancel_account_deletion(uuid, text)
  from public, anon;
grant execute on function
  api.my_deletion_status(), api.request_account_deletion(), api.cancel_account_deletion(),
  api.report_listing(uuid, text, text), api.my_listing_flags(uuid),
  api.block_listing_owner(uuid), api.unblock_user(uuid), api.my_blocks(),
  api.admin_list_listing_reports(text, text, int, int), api.admin_decide_listing_report(uuid, text, text),
  api.admin_account_deletions(text, int, int), api.admin_cancel_account_deletion(uuid, text)
  to authenticated;
-- Yama ile yeniden tanımlanan işlevlerin yetkisi korunur (create or replace izinleri değiştirmez)
