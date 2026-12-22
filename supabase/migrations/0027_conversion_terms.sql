-- =====================================================================
-- 0027 Açık artırmaya dönüşümde bireysel / kurumsal fark (adminden ayarlanır)
--
-- KULLANICI KARARI (22 Aralık): ücretsiz ilanını oyla açık artırmaya çıkaran
--  * BİREYSEL üye: ücretsiz ilan hakkını kullanmış sayılır (ilan ilk gönderildiği andaki hakkı geri verilmez)
--    ve `vote.convert_fee_individual` kadar açık artırma ilan ücreti öder (0 olabilir).
--  * KURUMSAL üye: paketinde kalan açık artırma ilan hakkı varsa ve `vote.convert_use_package_corporate` açıksa
--    o hak kullanılır (ücret alınmaz). Yoksa `vote.convert_fee_corporate` kadar ücret öder (indirimli/ek ücret adminden).
--  Ücretsiz hak her iki durumda da yerinde kalır (dönüşen ilan yıllık/aylık ücretsiz sayaçta sayılmaya devam eder).
-- =====================================================================

alter table auction.listings
  add column if not exists free_submitted_at   timestamptz,   -- ücretsiz hakkın kullanıldığı asıl gönderim zamanı (dönüşümde submitted_at yenilenir)
  add column if not exists conv_source         text check (conv_source in ('package', 'fee')),
  add column if not exists conv_package_sub_id uuid references auction.package_subscriptions(id);

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('vote.convert_use_package_corporate', 'true', 'boolean', 'free_listing', false,
   'Kurumsal üye ücretsiz ilanını açık artırmaya çıkarırken paketindeki açık artırma ilan hakkı kullanılsın mı'),
  ('vote.convert_fee_individual', to_jsonb(coalesce((select (value #>> '{}')::numeric from core.settings where key = 'auction.listing_fee'), 0)),
   'number', 'free_listing', true, 'Bireysel üyenin ücretsiz ilanını açık artırmaya çıkarma ücreti (TL)'),
  ('vote.convert_fee_corporate', to_jsonb(coalesce((select (value #>> '{}')::numeric from core.settings where key = 'auction.listing_fee'), 0)),
   'number', 'free_listing', true, 'Kurumsal üyenin (paket hakkı yoksa ya da kapalıysa) ücretsiz ilanını açık artırmaya çıkarma ücreti (TL)')
on conflict (key) do nothing;

-- İç: dönüşüm koşulları (kaynak: paket hakkı ya da ücret, ücret tutarı)
create or replace function auction._conversion_terms(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare v_corp boolean; v_sub auction.package_subscriptions; v_fee numeric; v_use boolean;
begin
  select account_type = 'corporate' into v_corp from core.profiles where id = p_user;
  if coalesce(v_corp, false) then
    v_use := coalesce((core.get_setting('vote.convert_use_package_corporate') #>> '{}')::boolean, true);
    select * into v_sub from auction._active_sub(p_user);
    if v_use and v_sub.id is not null and v_sub.monthly_auction_listings > auction._pkg_used(p_user, 'auction') then
      return jsonb_build_object('source', 'package', 'fee', 0, 'sub_id', v_sub.id, 'account_type', 'corporate');
    end if;
    return jsonb_build_object('source', 'fee', 'fee', auction._num_setting('vote.convert_fee_corporate'), 'account_type', 'corporate');
  end if;
  return jsonb_build_object('source', 'fee', 'fee', auction._num_setting('vote.convert_fee_individual'), 'account_type', 'individual');
end $$;
revoke all on function auction._conversion_terms(uuid) from public, anon, authenticated;

-- Aylık paket sayacı: dönüşümde kullanılan açık artırma hakkı da sayılır; ücretsiz hak asıl gönderim ayına yazılır
create or replace function auction._pkg_used(p_user uuid, p_kind text) returns int
language plpgsql stable security definer set search_path = auction, pg_temp as $$
declare v_from timestamptz := date_trunc('month', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'; v_n int;
begin
  if p_kind = 'premium' then
    select count(*) into v_n from auction.premium_purchases where user_id = p_user and source = 'package' and created_at >= v_from;
  elsif p_kind = 'free' then
    select count(*) into v_n from auction.listings
     where owner_id = p_user and quota_source = 'package' and status <> 'rejected'
       and (kind = 'free' or converted_from_free_at is not null) and coalesce(free_submitted_at, submitted_at) >= v_from;
  else
    select count(*) into v_n from auction.listings
     where owner_id = p_user and status <> 'rejected' and submitted_at >= v_from
       and ((kind = 'auction' and converted_from_free_at is null and quota_source = 'package')
            or (converted_from_free_at is not null and conv_source = 'package'));
  end if;
  return v_n;
end $$;

create or replace function api.submit_listing(p_id uuid) returns auction.listing_status
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; v auction.vehicles; p core.profiles;
  v_corp boolean; v_live int; v_year int; v_max_live numeric; v_max_year numeric;
  v_fee numeric; v_mode text; v_status auction.listing_status;
  v_sub auction.package_subscriptions; v_src text := 'yearly';
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Bu ilan zaten gönderilmiş' using errcode = 'invalid_parameter_value';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'İlan verme şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into v from auction.vehicles where listing_id = p_id;
  select * into p from core.profiles where id = l.owner_id;
  if p.status <> 'active' then
    raise exception 'Hesabın ilan vermeye uygun değil' using errcode = 'insufficient_privilege';
  end if;
  if not core.vehicle_type_allowed(v.vehicle_type, l.kind::text) then
    raise exception 'Bu araç sınıfı için bu tür ilan verilemiyor' using errcode = 'insufficient_privilege';
  end if;

  -- Zorunlu alanlar
  if coalesce(length(l.title), 0) < 5 or coalesce(length(l.description), 0) < 20 then
    raise exception 'Başlık (en az 5) ve açıklama (en az 20 karakter) zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if l.price is null or l.city_id is null or l.district_id is null then
    raise exception 'Fiyat, il ve ilçe zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if v.brand_id is null or v.model_id is null or v.model_year is null or v.km is null
     or v.fuel is null or v.gear is null or v.body is null or v.color is null or v.tramer_status is null then
    raise exception 'Araç bilgileri eksik' using errcode = 'invalid_parameter_value';
  end if;
  if v.tramer_status = 'yes' and v.tramer_amount is null then
    raise exception 'Tramer tutarı zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  if not v.plate_verified then
    raise exception 'Plaka doğrulanmadı' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.vehicle_paint_parts where listing_id = p_id) < 13 then
    raise exception 'Boya ve değişen durumu tüm parçalar için girilmeli' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from auction.listing_photos where listing_id = p_id) < auction._num_setting('listing.min_photos') then
    raise exception 'En az % fotoğraf gerekli', auction._num_setting('listing.min_photos') using errcode = 'invalid_parameter_value';
  end if;

  -- Aynı plakalı başka aktif ilan olamaz
  if exists (select 1 from auction.vehicle_private vp join auction.listings o on o.id = vp.listing_id
              where vp.plate = (select plate from auction.vehicle_private where listing_id = p_id)
                and o.id <> p_id and o.status in ('pending_approval', 'live')) then
    raise exception 'Bu plakayla yayında ya da onay bekleyen başka bir ilan var' using errcode = 'unique_violation';
  end if;

  -- Aynı üyenin eş zamanlı gönderimleri sıraya girer
  perform pg_advisory_xact_lock(hashtext('listing-limit:' || l.owner_id::text));
  v_corp := p.account_type = 'corporate';

  if v_corp then
    select * into v_sub from auction._active_sub(l.owner_id);
  end if;

  if l.kind = 'free' then
    v_max_live := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end);
    v_max_year := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end);
    select count(*) into v_live from auction.listings
      where owner_id = l.owner_id and kind = 'free' and status in ('pending_approval', 'live') and id <> p_id;
    if v_live >= v_max_live then
      raise exception 'Yayında zaten % ücretsiz ilanın var. Yenisini vermek için mevcut ilanı kaldır ya da açık artırma ilanı ver.', v_live
        using errcode = 'check_violation';
    end if;
    -- Paketin aylık ücretsiz ilan hakkı varsa önce o kullanılır; yıllık hak korunur
    if v_sub.id is not null and v_sub.monthly_free_listings > auction._pkg_used(l.owner_id, 'free') then
      v_src := 'package';
    else
      select count(*) into v_year from auction.listings
        where owner_id = l.owner_id and (kind = 'free' or converted_from_free_at is not null) and coalesce(free_submitted_at, submitted_at) >= now() - interval '1 year'
          and status <> 'rejected' and id <> p_id and coalesce(quota_source, 'yearly') = 'yearly';
      if v_year >= v_max_year then
        raise exception 'Son 12 ayda en fazla % ücretsiz ilan verebilirsin. Açık artırma ilanı vermeyi dene.', v_max_year::int
          using errcode = 'check_violation';
      end if;
    end if;
  else
    if v_sub.id is not null and v_sub.monthly_auction_listings > auction._pkg_used(l.owner_id, 'auction') then
      v_src := 'package';   -- paket hakkıyla ilan ücreti alınmaz
    else
      v_fee := auction._num_setting('auction.listing_fee');
      if v_fee > 0 then
        begin
          l.fee_journal_id := finance.charge(l.owner_id, v_fee, 'listing_fee', 'listing_fee:' || p_id::text,
                                             'listing', p_id::text, 'Açık artırma ilan ücreti');
        exception when check_violation then
          raise exception 'Cüzdan bakiyen ilan ücreti için yetersiz (% TL)', v_fee using errcode = 'check_violation';
        end;
      end if;
    end if;
  end if;

  v_mode := core.get_setting('listing.approval_mode') #>> '{}';
  v_status := case when v_mode = 'auto' then 'live' else 'pending_approval' end;

  update auction.listings set
    status = v_status, submitted_at = now(), fee_journal_id = l.fee_journal_id,
    quota_source = v_src, package_sub_id = case when v_src = 'package' then v_sub.id end,
    published_at = case when v_status = 'live' then now() end,
    expires_at   = case when v_status = 'live' and l.kind = 'free'
                        then now() + make_interval(days => auction._num_setting('listing.free_duration_days')::int) end
  where id = p_id;
  return v_status;
end $$;

create or replace function api.my_listing_quota()
returns table (year_limit int, year_used int, year_remaining int, max_live int, live_now int, can_submit_free boolean)
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare v_corp boolean; v_lim int; v_used int; v_max int; v_live int; v_sub auction.package_subscriptions; v_pkg boolean := false;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select account_type = 'corporate' into v_corp from core.profiles where id = auth.uid();
  v_lim := auction._num_setting(case when v_corp then 'listing.free_year_limit_corporate' else 'listing.free_year_limit_individual' end)::int;
  v_max := auction._num_setting(case when v_corp then 'listing.free_max_live_corporate' else 'listing.free_max_live_individual' end)::int;
  select count(*) into v_used from auction.listings
   where owner_id = auth.uid() and (kind = 'free' or converted_from_free_at is not null) and coalesce(free_submitted_at, submitted_at) >= now() - interval '1 year' and status <> 'rejected' and coalesce(quota_source, 'yearly') = 'yearly';
  select count(*) into v_live from auction.listings
   where owner_id = auth.uid() and kind = 'free' and status in ('pending_approval', 'live');
  if v_corp then
    select * into v_sub from auction._active_sub(auth.uid());
    v_pkg := v_sub.id is not null and v_sub.monthly_free_listings > auction._pkg_used(auth.uid(), 'free');
  end if;
  return query select v_lim, v_used, greatest(v_lim - v_used, 0), v_max, v_live, ((v_used < v_lim or v_pkg) and v_live < v_max);
end $$;

create or replace function api.admin_reject_listing(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare l auction.listings; v_back text;
begin
  if core.current_staff_role() is null then
    raise exception 'İlan reddetme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Ret nedeni zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status <> 'pending_approval' then
    raise exception 'Onay bekleyen ilan bulunamadı' using errcode = 'no_data_found';
  end if;
  if not core.has_permission(core.listing_area(l.kind), 'approve') then
    raise exception 'İlan reddetme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if l.fee_journal_id is not null then
    perform finance.refund(l.fee_journal_id, (select amount from finance.postings
        where journal_id = l.fee_journal_id and account_id = finance.system_account('company_revenue')),
        'refund:listing:' || p_id::text, 'İlan reddedildi, ücret iadesi');
  end if;
  if l.converted_from_free_at is not null then
    -- Açık artırma dönüşümü onaylanmadı: ilan ücretsiz ilan olarak geri döner (süresi dolduysa pasife düşer)
    v_back := case when l.free_expires_at_before is not null and l.free_expires_at_before > now() then 'live' else 'passive' end;
    update auction.listings set kind = 'free', status = v_back::auction.listing_status, expires_at = l.free_expires_at_before,
           converted_from_free_at = null, free_expires_at_before = null, fee_journal_id = null,
           submitted_at = coalesce(free_submitted_at, submitted_at), free_submitted_at = null, conv_source = null, conv_package_sub_id = null,
           decided_by = auth.uid(), decision_note = trim(p_reason)
     where id = p_id;
    update auction.vote_offers set status = 'cancelled', cancelled_by = auth.uid(),
           cancel_reason = 'Açık artırma dönüşümü onaylanmadı: ' || trim(p_reason)
     where listing_id = p_id;
    perform core.notify(l.owner_id, 'conversion_rejected', 'Açık artırma dönüşümün onaylanmadı',
      coalesce(l.title, 'İlan') || ': ' || trim(p_reason) || ' İlanın ücretsiz ilan olarak yayında kalıyor.',
      '/ilan/' || p_id::text, 'convert_rejected:' || p_id::text);
  else
    update auction.listings set status = 'rejected', decided_by = auth.uid(), decision_note = trim(p_reason) where id = p_id;
  end if;
  perform core.write_audit('listing.reject', 'listings', p_id::text, null, to_jsonb(trim(p_reason)));
end $$;

create or replace function api.accept_auction_offer(p_listing uuid) returns auction.listing_status
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; o auction.vote_offers; v auction.vehicles;
  v_fee numeric; v_journal uuid; v_status auction.listing_status; v_terms jsonb;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_listing and owner_id = auth.uid() for update;
  if not found then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into o from auction.vote_offers where listing_id = p_listing for update;
  if not found or o.status <> 'notified' then
    raise exception 'Bu ilan için açık bir teklif yok' using errcode = 'invalid_parameter_value';
  end if;
  if o.expires_at <= now() then
    raise exception 'Teklifin süresi doldu' using errcode = 'invalid_parameter_value';
  end if;
  if l.kind <> 'free' or l.status <> 'live' then
    raise exception 'İlan artık yayında değil' using errcode = 'invalid_parameter_value';
  end if;
  if not core.module_enabled('auction') then
    raise exception 'Açık artırma şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  select * into v from auction.vehicles where listing_id = p_listing;
  if not core.vehicle_type_allowed(v.vehicle_type, 'auction') then
    raise exception 'Bu araç sınıfı için açık artırma ilanı verilemiyor' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from core.profiles where id = auth.uid() and status = 'active') then
    raise exception 'Hesabın ilan vermeye uygun değil' using errcode = 'insufficient_privilege';
  end if;
  perform pg_advisory_xact_lock(hashtext('listing-limit:' || l.owner_id::text));

  v_terms := auction._conversion_terms(l.owner_id);
  v_fee := (v_terms ->> 'fee')::numeric;
  if v_fee > 0 then
    begin
      v_journal := finance.charge(l.owner_id, v_fee, 'listing_fee', 'listing_fee:' || p_listing::text,
                                  'listing', p_listing::text, 'Açık artırma ilan ücreti (ücretsiz ilandan dönüşüm)');
    exception when check_violation then
      raise exception 'Cüzdan bakiyen ilan ücreti için yetersiz (% TL)', v_fee using errcode = 'check_violation';
    end;
  end if;

  v_status := case when (core.get_setting('listing.approval_mode') #>> '{}') = 'auto' then 'live' else 'pending_approval' end;
  update auction.listings set
    kind = 'auction', status = v_status, submitted_at = now(),
    converted_from_free_at = now(), free_expires_at_before = l.expires_at, free_submitted_at = l.submitted_at,
    conv_source = v_terms ->> 'source', conv_package_sub_id = nullif(v_terms ->> 'sub_id', '')::uuid,
    fee_journal_id = v_journal, expires_at = null,
    published_at = case when v_status = 'live' then now() else l.published_at end,
    decided_by = null, decision_note = null
  where id = p_listing;
  update auction.vote_offers set status = 'accepted', responded_at = now() where listing_id = p_listing;
  perform core.write_audit('listing.convert_to_auction', 'listings', p_listing::text, to_jsonb('free'::text), to_jsonb(v_status::text));
  return v_status;
end $$;

create or replace function api.my_auction_offer(p_listing uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; o auction.vote_offers; v auction.vehicles; v_reason text; v_terms jsonb;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_listing and owner_id = auth.uid();
  if not found then return null; end if;
  select * into o from auction.vote_offers where listing_id = p_listing;
  if not found then return null; end if;
  select * into v from auction.vehicles where listing_id = p_listing;
  v_terms := auction._conversion_terms(auth.uid());
  v_reason := case
    when o.status <> 'notified' then o.status
    when o.expires_at <= now() then 'expired'
    when l.kind <> 'free' or l.status <> 'live' then 'listing_closed'
    when not core.module_enabled('auction') then 'module_closed'
    when not core.vehicle_type_allowed(v.vehicle_type, 'auction') then 'class_closed'
    else null end;
  return jsonb_build_object(
    'listing', jsonb_build_object('id', l.id, 'title', l.title, 'price', l.price, 'public_code', l.public_code,
                                  'kind', l.kind, 'status', l.status),
    'offer', jsonb_build_object('status', o.status, 'votes', o.votes, 'threshold', o.threshold,
                                'reached_at', o.reached_at, 'expires_at', o.expires_at),
    'fees', jsonb_build_object('listing_fee', (v_terms ->> 'fee')::numeric, 'use_package_right', (v_terms ->> 'source') = 'package', 'account_type', v_terms ->> 'account_type',
                               'block_amount', auction._num_setting('auction.block_amount'),
                               'module_fee', auction._num_setting('auction.module_fee')),
    'can_accept', v_reason is null, 'reason', v_reason);
end $$;

revoke execute on function api.my_auction_offer(uuid) from public, anon;
grant execute on function api.my_auction_offer(uuid) to authenticated;
revoke execute on function api.accept_auction_offer(uuid) from public, anon;
grant execute on function api.accept_auction_offer(uuid) to authenticated;
