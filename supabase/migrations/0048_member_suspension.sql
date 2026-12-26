-- 0048 üye hesabı askıya alma
-- KULLANICI KARARLARI (26 Aralık): askı = sorun ya da yasa dışı iş şüphesi; süresiz, admin elle kaldırır; hesap askıdayken hiçbir iş ve işlem yapılamaz.
--   * Giriş açık kalır, üye yalnızca "hesabınız askıya alındı" uyarısını görür (api.my_suspension).
--   * Yayındaki ilanlar hemen yayından kalkar; başlamamış açık artırmalar iptal olur (slot boşalır, masadakilerin bloke çözülür).
--   * Satıcısı askıya alınan CANLI açık artırmayı admin elle iptal eder ya da bitmesine izin verir.
--   * Masadaki askıya alınan üye: son teklif onundaysa masada kalır, değilse masadan çıkarılır (bloke çözülür).
--   * Askıdaki üye satıcı ya da kazanan ise satış kendiliğinden onaylanmaz: "admin kararı bekliyor"; admin onaylar ya da reddeder.
--   * Askıdaki üye ilan veremez, masaya oturamaz, teklif veremez, para yükleyemez/çekemez, ekspertiz talebi açamaz, oy veremez, mesaj yazamaz, ücret ödeyemez.
--   * Askı geçmişi silinmez; 7 gün (ayar) geçen askı panel özetinde uyarı verir; yöneticilere özel "inceleme notu" tutulur.
-- Yalnızca yeni tablo + işlevler + tetikleyiciler; mevcut veriye dokunmaz (hiçbir hesap askıya alınmaz).

-- ============================================================ 1) Askı kayıtları (silinmez)
create table core.member_suspensions (
  id            bigint generated always as identity primary key,
  user_id       uuid not null references core.profiles(id),
  reason        text not null check (length(btrim(reason)) >= 5),
  internal_note text,
  suspended_by  uuid references core.profiles(id),
  suspended_at  timestamptz not null default now(),
  released_by   uuid references core.profiles(id),
  released_at   timestamptz,
  release_note  text,
  summary       jsonb not null default '{}'::jsonb
);
create unique index member_suspensions_one_open on core.member_suspensions (user_id) where released_at is null;
create index member_suspensions_user_idx on core.member_suspensions (user_id, suspended_at desc);
alter table core.member_suspensions enable row level security;
revoke all on core.member_suspensions from anon, authenticated;

create or replace function core.suspensions_guard() returns trigger
language plpgsql set search_path = pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Askı kayıtları silinemez' using errcode = 'insufficient_privilege';
  end if;
  if old.released_at is not null then
    raise exception 'Kapanmış askı kaydı değişmez' using errcode = 'insufficient_privilege';
  end if;
  if new.user_id <> old.user_id or new.reason <> old.reason
     or new.suspended_by is distinct from old.suspended_by or new.suspended_at <> old.suspended_at then
    raise exception 'Askı kaydının nedeni ve tarihi değişmez' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger member_suspensions_guard before update or delete on core.member_suspensions
  for each row execute function core.suspensions_guard();
revoke all on function core.suspensions_guard() from public, anon, authenticated;

-- ============================================================ 2) Ayarlar
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('suspension.reminder_days', '7', 'number', 'general', false, 'Askıda kalan hesap kaç gün sonra panel özetinde "hâlâ askıda" uyarısı versin'),
  ('outbox.kind.account',     '"none"', 'text', 'general', false, 'Hesap askıya alma ve kaldırma bildirimi: none, email, sms, both')
on conflict (key) do nothing;

-- ============================================================ 3) Yardımcılar (kimseye açık değil)
create or replace function core.is_suspended(p_user uuid) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select status = 'suspended' from core.profiles where id = p_user), false)
$$;
revoke all on function core.is_suspended(uuid) from public, anon, authenticated;

-- Üyenin KENDİ işleminde (giriş yapmış ve satırın sahibi) askıdaysa reddeder; zamanlanmış iş ve yönetici etkilenmez
create or replace function core.trg_suspended_gate() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is not null and (to_jsonb(new) ->> tg_argv[0]) = v_uid::text and core.is_suspended(v_uid) then
    raise exception 'Hesabınız askıya alındı. Bu süre içinde işlem yapamazsınız.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
revoke all on function core.trg_suspended_gate() from public, anon, authenticated;

create trigger suspend_gate_seat_ins before insert on auction.seats
  for each row when (new.status = 'seated') execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_seat_upd before update of status on auction.seats
  for each row when (new.status = 'seated' and old.status is distinct from 'seated') execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_bid before insert on auction.bids
  for each row execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_listing_ins before insert on auction.listings
  for each row execute function core.trg_suspended_gate('owner_id');
create trigger suspend_gate_listing_submit before update of status on auction.listings
  for each row when (old.status = 'draft' and new.status in ('pending_approval', 'live')) execute function core.trg_suspended_gate('owner_id');
create trigger suspend_gate_payment before insert on finance.payments
  for each row execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_withdrawal before insert on finance.withdrawals
  for each row execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_expertise before insert on expertise.requests
  for each row execute function core.trg_suspended_gate('requester_id');
create trigger suspend_gate_vote before insert on auction.listing_votes
  for each row execute function core.trg_suspended_gate('user_id');
create trigger suspend_gate_message before insert on expertise.request_messages
  for each row execute function core.trg_suspended_gate('sender_id');

-- Ücret (ilan, premium, paket, ekspertiz): askıdaki üye kendi işleminde ödeme yapamaz (gövde 0003 ile aynı + askı denetimi)
create or replace function finance.charge(
  p_user uuid, p_amount numeric, p_type text, p_key text, p_ref_kind text default null, p_ref_id text default null,
  p_description text default null
) returns uuid
language plpgsql security definer set search_path = finance, core, pg_temp as $$
declare v_wallet uuid := finance.wallet_of(p_user); v_res record;
begin
  if auth.uid() is not null and auth.uid() = p_user and core.is_suspended(p_user) then
    raise exception 'Hesabınız askıya alındı. Bu süre içinde işlem yapamazsınız.' using errcode = 'insufficient_privilege';
  end if;
  if p_type not in ('listing_fee', 'premium_fee', 'package_fee', 'expertise_fee') then
    raise exception 'Geçersiz ücret türü: %', p_type using errcode = 'invalid_parameter_value';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_res from finance._post(p_type, coalesce(p_description, 'Ücret'), p_key, p_ref_kind, p_ref_id, null,
    jsonb_build_array(
      jsonb_build_object('account', v_wallet, 'bucket', 'available', 'amount', -p_amount),
      jsonb_build_object('account', finance.system_account('company_revenue'), 'bucket', 'available', 'amount', p_amount)));
  return v_res.journal_id;
end $$;

-- ============================================================ 4) Bekleyen satış (satıcı ya da kazanan askıdaysa)
create or replace function auction._sale_held(p_auction uuid) returns boolean
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select exists (select 1 from auction.auctions a join auction.listings l on l.id = a.listing_id
                  where a.id = p_auction and (core.is_suspended(l.owner_id) or core.is_suspended(a.last_bidder_id)))
$$;
revoke all on function auction._sale_held(uuid) from public, anon, authenticated;

-- Askıdaki satıcı kendi satışını onaylayıp reddedemez; alıcı askıdaysa satıcı onaylayamaz (karar yöneticide)
create or replace function auction.trg_held_sale_gate() returns trigger
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare v_uid uuid := auth.uid(); v_seller uuid;
begin
  if v_uid is null or old.status <> 'awaiting_owner' or new.status not in ('sold', 'owner_rejected') then
    return new;
  end if;
  select owner_id into v_seller from auction.listings where id = new.listing_id;
  if v_uid = v_seller and (core.is_suspended(v_seller) or (new.status = 'sold' and core.is_suspended(new.last_bidder_id))) then
    raise exception 'Bu satış yönetici kararı bekliyor' using errcode = 'insufficient_privilege';
  end if;
  return new;
end $$;
create trigger auctions_held_sale_gate before update of status on auction.auctions
  for each row execute function auction.trg_held_sale_gate();
revoke all on function auction.trg_held_sale_gate() from public, anon, authenticated;

-- Zamanlanmış döngü (0044 ile aynı + askıdaki tarafın satışı kendiliğinden onaylanmaz)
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
      v_fail := v_fail || jsonb_build_object('auction', a.id, 'step', 'end', 'error', sqlerrm);
    end;
  end loop;

  for a in select id from auction.auctions where status = 'awaiting_owner' and confirm_deadline <= now()
           and not auction._sale_held(id)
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

-- ============================================================ 5) Üye: kendi durumu
create or replace function api.my_suspension() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_since timestamptz;
begin
  if auth.uid() is null then
    return jsonb_build_object('suspended', false);
  end if;
  if not core.is_suspended(auth.uid()) then
    return jsonb_build_object('suspended', false);
  end if;
  select suspended_at into v_since from core.member_suspensions where user_id = auth.uid() and released_at is null;
  return jsonb_build_object('suspended', true, 'since', v_since);
end $$;

-- ============================================================ 6) Yönetici: askıya al / kaldır / not
create or replace function api.admin_suspend_member(p_user uuid, p_reason text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = core, auction, finance, auth, pg_temp as $$
declare p core.profiles; l record; s record; v_id bigint; v_removed int := 0; v_kept int := 0; v_sched int := 0; v_seats int := 0; n int;
        v_summary jsonb;
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Üyeyi askıya alma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(btrim(p_reason)) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_user = auth.uid() then
    raise exception 'Kendi hesabını askıya alamazsın' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = p_user for update;
  if not found or not core._is_member(p_user) then
    raise exception 'Üye bulunamadı' using errcode = 'no_data_found';
  end if;
  if p.status = 'suspended' then
    raise exception 'Hesap zaten askıda' using errcode = 'invalid_parameter_value';
  end if;
  if p.status = 'closed' then
    raise exception 'Kapatılmış hesap askıya alınamaz' using errcode = 'invalid_parameter_value';
  end if;

  update core.profiles set status = 'suspended' where id = p_user;
  insert into core.member_suspensions (user_id, reason, internal_note, suspended_by)
  values (p_user, btrim(p_reason), nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  returning id into v_id;

  -- Yayındaki / onay bekleyen ilanlar kalkar. Canlı ya da onay bekleyen (satış kararı) açık artırması olan ilan, admin kararı için kalır.
  for l in select id from auction.listings where owner_id = p_user and status in ('live', 'pending_approval') for update loop
    if exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status in ('live', 'awaiting_owner')) then
      v_kept := v_kept + 1;
    else
      select count(*) into n from auction.auctions where listing_id = l.id and status = 'scheduled';
      v_sched := v_sched + n;
      update auction.listings set status = 'removed', removed_at = now(), decided_by = auth.uid(), decision_note = 'Hesap askıya alındı'
       where id = l.id;
      update auction.vote_offers set status = 'cancelled', cancelled_by = auth.uid(), cancel_reason = 'Hesap askıya alındı'
       where listing_id = l.id and status = 'notified';
      v_removed := v_removed + 1;
    end if;
  end loop;

  -- Masalar: son teklif onda değilse masadan çıkarılır, bloke çözülür
  for s in select st.id from auction.seats st join auction.auctions a on a.id = st.auction_id
            where st.user_id = p_user and st.status = 'seated' and a.status in ('scheduled', 'live')
              and a.last_bidder_id is distinct from p_user loop
    perform auction._release_seat(s.id, 'released');
    v_seats := v_seats + 1;
  end loop;

  -- Açık oturumlar kapanır (giriş yapınca yalnızca uyarıyı görür)
  delete from auth.refresh_tokens where user_id = p_user::text;

  v_summary := jsonb_build_object('listings_removed', v_removed, 'listings_kept_live', v_kept,
                                  'scheduled_auctions_cancelled', v_sched, 'seats_released', v_seats);
  update core.member_suspensions set summary = v_summary where id = v_id;

  perform core.notify(p_user, 'account', 'Hesabınız askıya alındı',
    'Hesabınız inceleme için askıya alındı. Bu süre içinde işlem yapamazsınız. Ayrıntı için bizimle iletişime geçin.',
    '/hesabim', 'suspend:' || v_id::text);
  perform core.write_audit('member.suspend', 'profiles', p_user::text, to_jsonb(p.status::text),
                           jsonb_build_object('reason', btrim(p_reason)) || v_summary);
  return v_summary || jsonb_build_object('id', v_id);
end $$;

create or replace function api.admin_release_member(p_user uuid, p_note text default null) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_row core.member_suspensions;
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Askıyı kaldırma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into v_row from core.member_suspensions where user_id = p_user and released_at is null for update;
  if not found or not core.is_suspended(p_user) then
    raise exception 'Hesap askıda değil' using errcode = 'invalid_parameter_value';
  end if;
  update core.profiles set status = 'active' where id = p_user;
  update core.member_suspensions set released_by = auth.uid(), released_at = now(), release_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = v_row.id;
  perform core.notify(p_user, 'account', 'Hesabınızın askısı kaldırıldı',
    'Hesabınızın askısı kaldırıldı. İşlemlerinize devam edebilirsiniz. Önceki ilanlarınız kendiliğinden yeniden yayına girmez.',
    '/hesabim', 'release:' || v_row.id::text);
  perform core.write_audit('member.release', 'profiles', p_user::text, to_jsonb('suspended'::text),
                           jsonb_build_object('note', nullif(btrim(coalesce(p_note, '')), '')));
end $$;

-- İnceleme notu (yalnızca yöneticiler görür), açık askı kaydında güncellenir
create or replace function api.admin_suspension_note(p_user uuid, p_note text) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('users', 'approve') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update core.member_suspensions set internal_note = nullif(btrim(coalesce(p_note, '')), '')
   where user_id = p_user and released_at is null;
  if not found then
    raise exception 'Hesap askıda değil' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('member.suspension_note', 'profiles', p_user::text);
end $$;

-- ============================================================ 7) Yönetici: açık işler, bekleyen satış kararı, canlı açık artırma iptali
create or replace function api.admin_member_open_items(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = core, auction, pg_temp as $$
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'listings', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'code', l.public_code, 'title', l.title,
                  'kind', l.kind, 'status', l.status) order by l.created_at desc)
                from auction.listings l where l.owner_id = p_user and l.status in ('live', 'pending_approval')), '[]'::jsonb),
    'auctions', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', a.id, 'code', l.public_code, 'title', l.title, 'status', a.status,
                  'starts_at', a.starts_at, 'ends_at', a.ends_at, 'current_price', a.current_price, 'bid_count', a.bid_count,
                  'confirm_deadline', a.confirm_deadline,
                  'role', case when l.owner_id = p_user then 'seller' when a.last_bidder_id = p_user then 'last_bidder' else 'seated' end,
                  'seller_suspended', core.is_suspended(l.owner_id),
                  'buyer_suspended', core.is_suspended(a.last_bidder_id),
                  'held', a.status = 'awaiting_owner' and auction._sale_held(a.id)
                ) order by a.ends_at)
                from auction.auctions a join auction.listings l on l.id = a.listing_id
                where a.status in ('scheduled', 'live', 'awaiting_owner')
                  and (l.owner_id = p_user or a.last_bidder_id = p_user
                       or exists (select 1 from auction.seats st where st.auction_id = a.id and st.user_id = p_user and st.status = 'seated'))
               ), '[]'::jsonb));
end $$;

create or replace function api.admin_decide_held_sale(p_auction uuid, p_approve boolean, p_reason text) returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare a auction.auctions;
begin
  if not core.has_permission('auction', 'approve') then
    raise exception 'Satış kararı verme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_approve is null then
    raise exception 'Karar belirtilmeli' using errcode = 'invalid_parameter_value';
  end if;
  if p_reason is null or length(btrim(p_reason)) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found or a.status <> 'awaiting_owner' or not auction._sale_held(p_auction) then
    raise exception 'Karar bekleyen satış bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_approve then perform auction._confirm_sale(p_auction, false);
  else perform auction._reject_sale(p_auction);
  end if;
  perform core.write_audit('auction.held_sale_decide', 'auctions', p_auction::text, to_jsonb(a.status::text),
                           jsonb_build_object('approve', p_approve, 'reason', btrim(p_reason)));
end $$;

-- Satıcısı askıya alınan başlamamış/canlı açık artırmayı iptal eder (ilan kaldırılır, masadakilerin bloke çözülür)
create or replace function api.admin_suspension_cancel_auction(p_auction uuid, p_reason text) returns void
language plpgsql security definer set search_path = core, auction, pg_temp as $$
declare a auction.auctions; l auction.listings;
begin
  if not core.has_permission('auction', 'approve') then
    raise exception 'Açık artırma iptal yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(btrim(p_reason)) < 5 then
    raise exception 'Gerekçe en az 5 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  select * into a from auction.auctions where id = p_auction for update;
  if not found or a.status not in ('scheduled', 'live') then
    raise exception 'İptal edilebilir açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into l from auction.listings where id = a.listing_id for update;
  if not core.is_suspended(l.owner_id) then
    raise exception 'Bu açık artırmanın satıcısı askıda değil' using errcode = 'invalid_parameter_value';
  end if;
  update auction.listings set status = 'removed', removed_at = now(), decided_by = auth.uid(), decision_note = 'Hesap askıya alındı: ' || btrim(p_reason)
   where id = l.id;
  update auction.vote_offers set status = 'cancelled', cancelled_by = auth.uid(), cancel_reason = 'Hesap askıya alındı'
   where listing_id = l.id and status = 'notified';
  perform core.write_audit('auction.suspension_cancel', 'auctions', p_auction::text, to_jsonb(a.status::text),
                           jsonb_build_object('reason', btrim(p_reason)));
end $$;

-- ============================================================ 8) Yönetici: geçmiş, özet, panel özeti
create or replace function api.admin_member_suspensions(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', m.id, 'reason', m.reason, 'internal_note', m.internal_note, 'summary', m.summary,
      'suspended_at', m.suspended_at, 'suspended_by', (select full_name from core.profiles where id = m.suspended_by),
      'released_at', m.released_at, 'released_by', (select full_name from core.profiles where id = m.released_by),
      'release_note', m.release_note) order by m.suspended_at desc)
    from core.member_suspensions m where m.user_id = p_user), '[]'::jsonb);
end $$;

create or replace function api.admin_suspension_overview() returns jsonb
language plpgsql stable security definer set search_path = core, auction, pg_temp as $$
declare v_days int := coalesce((select (value #>> '{}')::int from core.settings where key = 'suspension.reminder_days'), 7);
begin
  if not core.has_permission('users', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'reminder_days', v_days,
    'total', (select count(*) from core.member_suspensions where released_at is null),
    'overdue', (select count(*) from core.member_suspensions where released_at is null and suspended_at < now() - make_interval(days => v_days)),
    'held_sales', (select count(*) from auction.auctions a where a.status = 'awaiting_owner' and auction._sale_held(a.id)),
    'items', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'full_name', x.full_name, 'since', x.suspended_at,
                'days', extract(day from now() - x.suspended_at)::int, 'reason', x.reason, 'internal_note', x.internal_note,
                'overdue', x.suspended_at < now() - make_interval(days => v_days)) order by x.suspended_at)
               from (select m.*, p.full_name from core.member_suspensions m join core.profiles p on p.id = m.user_id
                      where m.released_at is null order by m.suspended_at limit 50) x), '[]'::jsonb));
end $$;

-- Panel özeti (0026 ile aynı + askı sayaçları)
create or replace function api.admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path = core, auction, expertise, finance, pg_temp as $$
declare j jsonb := '{}'::jsonb; v_days int := coalesce((select (value #>> '{}')::int from core.settings where key = 'suspension.reminder_days'), 7);
begin
  if not core.is_aal2() or core.current_staff_role() is null then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if core.has_permission('auction', 'view') then
    j := j || jsonb_build_object(
      'listings_pending', (select count(*) from auction.listings where kind = 'auction' and status = 'pending_approval'),
      'listings_live', (select count(*) from auction.listings where kind = 'auction' and status = 'live'),
      'auctions_live', (select count(*) from auction.auctions where status = 'live'),
      'auctions_scheduled', (select count(*) from auction.auctions where status = 'scheduled'),
      'auctions_awaiting_owner', (select count(*) from auction.auctions where status = 'awaiting_owner'));
  end if;
  if core.has_permission('free_listing', 'view') then
    j := j || jsonb_build_object(
      'free_pending', (select count(*) from auction.listings where kind = 'free' and status = 'pending_approval'),
      'free_live', (select count(*) from auction.listings where kind = 'free' and status = 'live'),
      'vote_offers_waiting', (select count(*) from auction.vote_offers where status = 'notified' and expires_at > now()),
      'vote_offers_accepted_week', (select count(*) from auction.vote_offers where status = 'accepted' and responded_at > now() - interval '7 days'));
  end if;
  if core.has_permission('expertise', 'view') then
    j := j || jsonb_build_object(
      'expertise_pending', (select count(*) from expertise.requests where status = 'pending_approval'),
      'expertise_active', (select count(*) from expertise.requests where status not in ('pending_approval', 'completed', 'cancelled')),
      'complaints_open', (select count(*) from expertise.complaints where status = 'open'));
  end if;
  if core.has_permission('dealer', 'view') then
    j := j || jsonb_build_object(
      'valet_applications', (select count(*) from expertise.valet_applications where status = 'pending'),
      'dealer_applications', (select count(*) from expertise.dealer_applications where status = 'pending'));
  end if;
  if core.has_permission('users', 'view') then
    j := j || jsonb_build_object(
      'users_total', (select count(*) from core.profiles p where not exists (select 1 from core.admin_staff s where s.profile_id = p.id)),
      'corporate_pending', (select count(*) from core.corporate_profiles where status = 'pending'),
      'suspended_total', (select count(*) from core.member_suspensions where released_at is null),
      'suspended_overdue', (select count(*) from core.member_suspensions where released_at is null and suspended_at < now() - make_interval(days => v_days)),
      'held_sales', (select count(*) from auction.auctions a where a.status = 'awaiting_owner' and auction._sale_held(a.id)));
  end if;
  if core.has_permission('general', 'view') then
    j := j || jsonb_build_object(
      'job_failures_24h', (select count(*) from core.job_log where not ok and at > now() - interval '24 hours'));
  end if;
  return j;
end $$;

-- ============================================================ 9) Yetkiler
revoke all on function api.my_suspension(), api.admin_suspend_member(uuid, text, text), api.admin_release_member(uuid, text),
  api.admin_suspension_note(uuid, text), api.admin_member_open_items(uuid), api.admin_decide_held_sale(uuid, boolean, text),
  api.admin_suspension_cancel_auction(uuid, text), api.admin_member_suspensions(uuid), api.admin_suspension_overview()
  from public, anon;
grant execute on function api.my_suspension(), api.admin_suspend_member(uuid, text, text), api.admin_release_member(uuid, text),
  api.admin_suspension_note(uuid, text), api.admin_member_open_items(uuid), api.admin_decide_held_sale(uuid, boolean, text),
  api.admin_suspension_cancel_auction(uuid, text), api.admin_member_suspensions(uuid), api.admin_suspension_overview()
  to authenticated;
