-- =====================================================================
-- 0026 Ücretsiz ilan yetki alanı ve "Açık artırmaya çıkar" oyları
--
-- KULLANICI KARARLARI (22 Aralık):
--  * Ücretsiz ilanlar ve açık artırma ilanları AYRI yetki alanı: 'auction' (açık artırma ilanları, slot, açık artırmalar),
--    'free_listing' (ücretsiz ilanlar, açık artırma oyları). Roller bunları ayrı ayrı verir.
--  * Ücretsiz ilana oy: üye başına 1 oy, tek eşik (vote.threshold, adminden). Giriş şart, kendi ilanına oy verilmez.
--  * Eşiğe ulaşınca ilan sahibine OTOMATİK bildirim gider ("açık artırmaya çıkarmak ister misiniz?" + bağlantı);
--    çalışan hepsini izler: kim, ne zaman, kaç oy, sahibin yanıtı; hatırlatma gönderebilir, teklifi iptal edebilir.
--  * Sahip bağlantıdaki sayfada onaylayınca ilan AÇIK ARTIRMA ilanına dönüşür ve yeniden onay kuyruğuna düşer.
--    Yönetici reddederse ilan ücretsiz ilan olarak aynen yayında kalır (ücret iade edilir).
--  * Dönüştürülen ilan ücretsiz ilan hakkını geri vermez (yıllık sayaç dönüşenleri de sayar).
--  * Kurumsal paketin açık artırma ilan hakkı dönüşümde KULLANILMAZ (ilan ücreti varsa cüzdandan alınır). Sonraya not.
--
-- İki parça: PARÇA 1 yalnızca enum değeridir (ayrı uygulanır), PARÇA 2 geri kalan her şey.
-- =====================================================================

-- ===== PARÇA 1 =====
alter type core.permission_area add value if not exists 'free_listing';

-- ===== PARÇA 2 =====

-- ---------- İlan türüne göre yetki alanı ----------
create or replace function core.listing_area(p_kind auction.listing_kind) returns core.permission_area
language sql stable set search_path = pg_temp as $$
  select (case when p_kind = 'auction' then 'auction' else 'free_listing' end)::core.permission_area
$$;
grant execute on function core.listing_area(auction.listing_kind) to authenticated;

-- Mevcut roller bugüne kadarki davranışı korusun: 'auction' yetkisi olan rol ücretsiz ilan yetkisini de alır.
-- (Süper yönetici zaten her alana sahip. Admin sonra rolleri ayırır.)
insert into core.admin_role_permissions (role_id, area, level)
select role_id, 'free_listing'::core.permission_area, level from core.admin_role_permissions where area = 'auction'
on conflict do nothing;

-- Ücretsiz ilan kuralı ayarları artık 'free_listing' alanında
update core.settings set area = 'free_listing'
 where key in ('listing.free_duration_days', 'listing.free_year_limit_individual', 'listing.free_year_limit_corporate',
               'listing.free_max_live_individual', 'listing.free_max_live_corporate');

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('vote.enabled',            'true',  'boolean', 'free_listing', true,  'Ücretsiz ilanlarda "Açık artırmaya çıkar" oyu verilebilsin mi'),
  ('vote.threshold',          '10',    'number',  'free_listing', true,  'Bir ücretsiz ilanın sahibine açık artırma teklifi gitmesi için gereken oy sayısı'),
  ('vote.offer_days',         '14',    'number',  'free_listing', false, 'Sahibe giden açık artırma teklifinin geçerlilik süresi (gün)'),
  ('vote.reminder_gap_days',  '3',     'number',  'free_listing', false, 'Aynı ilana iki hatırlatma arasında en az kaç gün olmalı'),
  ('vote.max_per_day',        '20',    'number',  'free_listing', false, 'Bir üyenin 24 saatte verebileceği en çok oy')
on conflict (key) do nothing;

-- ---------- Tablolar ----------
alter table auction.listings
  add column if not exists converted_from_free_at  timestamptz,   -- ücretsiz ilandan açık artırmaya dönüştürüldüyse zamanı
  add column if not exists free_expires_at_before  timestamptz;   -- dönüşüm reddedilirse ücretsiz ilan bu bitişle döner

create table auction.listing_votes (
  listing_id  uuid not null references auction.listings(id),
  user_id     uuid not null references core.profiles(id),
  created_at  timestamptz not null default now(),
  primary key (listing_id, user_id)
);
create index listing_votes_user_idx on auction.listing_votes (user_id, created_at desc);
create trigger listing_votes_no_change before update or delete on auction.listing_votes
  for each row execute function core.prevent_mutation();
alter table auction.listing_votes enable row level security;   -- istemci erişimi yok; yalnızca api işlevleri

create table auction.vote_offers (
  listing_id       uuid primary key references auction.listings(id),
  votes            int  not null,
  threshold        int  not null,
  status           text not null default 'notified' check (status in ('notified', 'accepted', 'declined', 'cancelled')),
  reached_at       timestamptz not null default now(),
  notified_at      timestamptz not null default now(),
  expires_at       timestamptz not null,
  reminder_count   int  not null default 0,
  last_reminder_at timestamptz,
  responded_at     timestamptz,
  created_by       uuid references core.profiles(id),     -- boş: eşik dolunca sistem; dolu: çalışanın elle gönderdiği
  cancelled_by     uuid references core.profiles(id),
  cancel_reason    text
);
alter table auction.vote_offers enable row level security;

-- ---------- Yönetici okuma politikaları: ilan türüne göre ----------
drop policy if exists listings_admin_select on auction.listings;
create policy listings_admin_select on auction.listings for select to authenticated
  using (core.has_permission(core.listing_area(kind), 'view'));
drop policy if exists vehicles_admin_select on auction.vehicles;
create policy vehicles_admin_select on auction.vehicles for select to authenticated
  using (exists (select 1 from auction.listings l where l.id = listing_id and core.has_permission(core.listing_area(l.kind), 'view')));
drop policy if exists paint_admin_select on auction.vehicle_paint_parts;
create policy paint_admin_select on auction.vehicle_paint_parts for select to authenticated
  using (exists (select 1 from auction.listings l where l.id = listing_id and core.has_permission(core.listing_area(l.kind), 'view')));
drop policy if exists photos_admin_select on auction.listing_photos;
create policy photos_admin_select on auction.listing_photos for select to authenticated
  using (exists (select 1 from auction.listings l where l.id = listing_id and core.has_permission(core.listing_area(l.kind), 'view')));
drop policy if exists docs_admin_select on auction.listing_documents;
create policy docs_admin_select on auction.listing_documents for select to authenticated
  using (exists (select 1 from auction.listings l where l.id = listing_id and core.has_permission(core.listing_area(l.kind), 'view')));
drop policy if exists private_admin_select on auction.vehicle_private;
create policy private_admin_select on auction.vehicle_private for select to authenticated
  using (exists (select 1 from auction.listings l where l.id = listing_id and core.has_permission(core.listing_area(l.kind), 'approve')));

-- ---------- İlan hakkı sayaçları: dönüştürülen ilan ücretsiz hakkı geri vermez ----------
create or replace function auction._pkg_used(p_user uuid, p_kind text) returns int
language plpgsql stable security definer set search_path = auction, pg_temp as $$
declare v_from timestamptz := date_trunc('month', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'; v_n int;
begin
  if p_kind = 'premium' then
    select count(*) into v_n from auction.premium_purchases where user_id = p_user and source = 'package' and created_at >= v_from;
  else
    select count(*) into v_n from auction.listings
     where owner_id = p_user and quota_source = 'package' and status <> 'rejected' and submitted_at >= v_from
       and case when p_kind = 'free' then (kind = 'free' or converted_from_free_at is not null)
                else (kind = 'auction' and converted_from_free_at is null) end;
  end if;
  return v_n;
end $$;


-- ---------- İlan verme (0006 sürümü): yıllık sayaç dönüştürülen ilanları da sayar ----------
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
        where owner_id = l.owner_id and (kind = 'free' or converted_from_free_at is not null) and submitted_at >= now() - interval '1 year'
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

-- ---------- Kalan ilan hakkı (0006 sürümü): aynı düzeltme ----------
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
   where owner_id = auth.uid() and (kind = 'free' or converted_from_free_at is not null) and submitted_at >= now() - interval '1 year' and status <> 'rejected' and coalesce(quota_source, 'yearly') = 'yearly';
  select count(*) into v_live from auction.listings
   where owner_id = auth.uid() and kind = 'free' and status in ('pending_approval', 'live');
  if v_corp then
    select * into v_sub from auction._active_sub(auth.uid());
    v_pkg := v_sub.id is not null and v_sub.monthly_free_listings > auction._pkg_used(auth.uid(), 'free');
  end if;
  return query select v_lim, v_used, greatest(v_lim - v_used, 0), v_max, v_live, ((v_used < v_lim or v_pkg) and v_live < v_max);
end $$;

-- ---------- İlan ayrıntısı (0016 sürümü): görme yetkisi ilanın türüne göre ----------
create or replace function api.get_listing(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; v auction.vehicles; r jsonb;
begin
  select * into l from auction.listings where id = p_id;
  if not found then return null; end if;
  if l.status <> 'live' and l.owner_id is distinct from auth.uid() and not core.has_permission(core.listing_area(l.kind), 'view') then
    return null;
  end if;
  select * into v from auction.vehicles where listing_id = p_id;
  r := jsonb_build_object(
    'id', l.id, 'listing_no', l.listing_no, 'public_code', l.public_code, 'kind', l.kind, 'status', l.status,
    'title', l.title, 'description', l.description, 'price', l.price,
    'city', (select name from core.cities where id = l.city_id),
    'district', (select name from core.districts where id = l.district_id),
    'published_at', l.published_at, 'expires_at', l.expires_at,
    'is_premium', coalesce(l.premium_until > now(), false), 'premium_until', l.premium_until,
    'vehicle', to_jsonb(v) - 'listing_id' || jsonb_build_object(
        'brand', (select name from core.brands where id = v.brand_id),
        'model', (select name from core.models where id = v.model_id)),
    'paint_parts', coalesce((select jsonb_object_agg(part, status) from auction.vehicle_paint_parts where listing_id = p_id), '{}'::jsonb),
    'photos', coalesce((select jsonb_agg(file_path order by sort_order, created_at) from auction.listing_photos where listing_id = p_id), '[]'::jsonb),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'source', source, 'file_path', file_path))
                             from auction.listing_documents where listing_id = p_id), '[]'::jsonb),
    'features', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'group_id', g.id, 'group', g.name)
                                           order by g.sort_order, g.id, f.sort_order, f.name)
                            from auction.listing_features lf
                            join core.features f on f.id = lf.feature_id
                            join core.feature_groups g on g.id = f.group_id
                           where lf.listing_id = p_id), '[]'::jsonb)
  );
  if l.owner_id = auth.uid() then
    r := r || jsonb_build_object('is_owner', true);
  end if;
  return r;
end $$;

-- ---------- Yönetici işlevleri: yetki ilanın türüne göre ----------
-- Onay ve ret: açık artırma ilanı için 'auction', ücretsiz ilan için 'free_listing' alanında 'approve' gerekir.
create or replace function api.admin_approve_listing(p_id uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; f record;
begin
  if core.current_staff_role() is null then
    raise exception 'İlan onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status <> 'pending_approval' then
    raise exception 'Onay bekleyen ilan bulunamadı' using errcode = 'no_data_found';
  end if;
  if not core.has_permission(core.listing_area(l.kind), 'approve') then
    raise exception 'İlan onaylama yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update auction.listings set status = 'live', published_at = now(), decided_by = auth.uid(),
    expires_at = case when kind = 'free'
                      then now() + make_interval(days => auction._num_setting('listing.free_duration_days')::int) end
  where id = p_id;
  -- Ücretsiz ilandan dönüşen ilan onaylandı: favorileyenlere haber ver
  if l.converted_from_free_at is not null then
    for f in select user_id from core.favorites where listing_id = p_id and user_id <> l.owner_id loop
      perform core.notify(f.user_id, 'went_auction', 'Favori ilanın açık artırmaya çıktı', coalesce(l.title, 'İlan'),
        '/acik-artirma/' || p_id::text, 'auction:' || p_id::text);
    end loop;
  end if;
  perform core.write_audit('listing.approve', 'listings', p_id::text, to_jsonb(l.status), to_jsonb('live'::text));
end $$;

-- Ret: ödenen ilan ücreti iade edilir. Ücretsiz ilandan dönüşen ilan reddedilirse ücretsiz ilan olarak yayında kalır.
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

-- Kaldırma: yalnızca ücretsiz ilan ('free_listing' alanında 'edit'). Ücretli açık artırma ilanı kaldırılamaz.
create or replace function api.admin_remove_listing(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings;
begin
  if core.current_staff_role() is null then
    raise exception 'İlan kaldırma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Gerekçe zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_id for update;
  if not found or l.status in ('removed', 'sold') then
    raise exception 'İlan bulunamadı ya da kaldırılamaz' using errcode = 'no_data_found';
  end if;
  if l.kind = 'auction' then
    raise exception 'Ücretli açık artırma ilanı yönetici tarafından kaldırılamaz' using errcode = 'insufficient_privilege';
  end if;
  if not core.has_permission('free_listing', 'edit') then
    raise exception 'İlan kaldırma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  update auction.listings set status = 'removed', removed_at = now(), decided_by = auth.uid(), decision_note = trim(p_reason) where id = p_id;
  update auction.vote_offers set status = 'cancelled', cancelled_by = auth.uid(), cancel_reason = 'İlan kaldırıldı'
   where listing_id = p_id and status = 'notified';
  perform core.write_audit('listing.remove', 'listings', p_id::text, to_jsonb(l.status), to_jsonb(trim(p_reason)));
end $$;

-- ---------- Yönetim paneli ilan listesi (0025'in yerine): görülebilen türler yetkiye göre ----------
create or replace function api.admin_list_listings(
  p_status text default null, p_kind text default null, p_q text default null,
  p_limit int default 25, p_offset int default 0
) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(trim(coalesce(p_q, '')), '');
  v_plate text;
  v_auc boolean; v_free boolean;
  v_total int; v_items jsonb; v_counts jsonb;
begin
  if not core.is_aal2() then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  v_auc := core.has_permission('auction', 'view');
  v_free := core.has_permission('free_listing', 'view');
  if not (v_auc or v_free) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_status is not null and p_status not in
     ('all', 'draft', 'pending_approval', 'live', 'passive', 'sold', 'removed', 'rejected', 'needs_slot') then
    raise exception 'Geçersiz durum' using errcode = 'invalid_parameter_value';
  end if;
  if p_kind is not null and p_kind not in ('free', 'auction') then
    raise exception 'Geçersiz ilan türü' using errcode = 'invalid_parameter_value';
  end if;
  if (p_kind = 'auction' and not v_auc) or (p_kind = 'free' and not v_free) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  v_plate := upper(regexp_replace(coalesce(v_q, ''), '[^0-9A-Za-z]', '', 'g'));

  drop table if exists pg_temp._al;
  create temp table _al on commit drop as
  select l.id, l.listing_no, l.city_id, l.public_code, l.kind, l.status, l.title, l.price, l.created_at, l.submitted_at,
         l.published_at, l.expires_at, l.owner_id, (l.converted_from_free_at is not null) as converted,
         (l.status in ('live', 'passive') and l.kind = 'auction'
            and not exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected'))
            and (l.status = 'live' or exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status = 'no_bids'))
         ) as needs_slot
    from auction.listings l
   where ((l.kind = 'auction' and v_auc) or (l.kind = 'free' and v_free))
     and (case when p_status is null or p_status = 'all' then l.status <> 'draft'
               when p_status = 'needs_slot' then l.status in ('live', 'passive')
               else l.status = p_status::auction.listing_status end)
     and (p_kind is null or l.kind = p_kind::auction.listing_kind)
     and (v_q is null
          or l.listing_no::text = v_q
          or l.public_code ilike '%' || v_q || '%'
          or l.title ilike '%' || v_q || '%'
          or exists (select 1 from core.profiles p where p.id = l.owner_id
                      and (p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%' or p.phone like '%' || v_q || '%'))
          or (length(v_plate) >= 5 and exists (select 1 from auction.vehicle_private vp where vp.listing_id = l.id and vp.plate = v_plate)));
  if p_status = 'needs_slot' then delete from pg_temp._al where not needs_slot; end if;

  select count(*) into v_total from pg_temp._al;

  select coalesce(jsonb_object_agg(status::text, n), '{}'::jsonb) into v_counts
    from (select status, count(*) n from auction.listings l
           where ((l.kind = 'auction' and v_auc) or (l.kind = 'free' and v_free))
             and (p_kind is null or l.kind = p_kind::auction.listing_kind)
           group by status) c;

  select coalesce(jsonb_agg(t.item order by t.rn), '[]'::jsonb) into v_items
  from (
    select row_number() over (order by (case when a.status = 'pending_approval' then 0 else 1 end),
                                       (case when a.status = 'pending_approval' then extract(epoch from coalesce(a.submitted_at, a.created_at))
                                             else -extract(epoch from coalesce(a.submitted_at, a.created_at)) end),
                                       (case when a.status = 'pending_approval' then a.listing_no else -a.listing_no end)) as rn,
           jsonb_build_object(
             'id', a.id, 'listing_no', a.listing_no, 'public_code', a.public_code, 'kind', a.kind, 'status', a.status,
             'title', a.title, 'price', a.price, 'created_at', a.created_at, 'submitted_at', a.submitted_at,
             'published_at', a.published_at, 'expires_at', a.expires_at, 'needs_slot', a.needs_slot, 'converted', a.converted,
             'owner_name', p.full_name, 'owner_type', p.account_type::text,
             'city', (select c.name from core.cities c where c.id = a.city_id),
             'brand', (select b.name from core.brands b where b.id = v.brand_id),
             'model', (select m.name from core.models m where m.id = v.model_id),
             'sub_model_name', v.sub_model_name, 'model_year', v.model_year, 'km', v.km,
             'thumb', (select ph.file_path from auction.listing_photos ph where ph.listing_id = a.id order by ph.sort_order, ph.created_at limit 1),
             'photo_count', (select count(*) from auction.listing_photos ph where ph.listing_id = a.id),
             'votes', (select count(*) from auction.listing_votes lv where lv.listing_id = a.id),
             'auction_status', (select au.status::text from auction.auctions au where au.listing_id = a.id order by au.created_at desc limit 1),
             'auction_starts_at', (select au.starts_at from auction.auctions au where au.listing_id = a.id order by au.created_at desc limit 1)
           ) as item
      from pg_temp._al a
      join core.profiles p on p.id = a.owner_id
      left join auction.vehicles v on v.listing_id = a.id
     order by 1
     limit v_lim offset v_off
  ) t;

  return jsonb_build_object('total', v_total, 'counts', v_counts, 'items', v_items);
end $$;

-- ---------- İlan ayrıntısı (yönetici): yetki ilanın türüne göre ----------
create or replace function api.admin_get_listing(p_id uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; r jsonb; v_min int; v_plate text; v_owner jsonb;
begin
  if not core.is_aal2() or core.current_staff_role() is null then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_id;
  if not found or not core.has_permission(core.listing_area(l.kind), 'view') then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  r := coalesce(api.get_listing(p_id), '{}'::jsonb);
  select plate into v_plate from auction.vehicle_private where listing_id = p_id;
  v_min := coalesce((core.get_setting('listing.min_photos') #>> '{}')::int, 5);

  select jsonb_build_object(
      'id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
      'phone_verified', p.phone_verified_at is not null, 'account_type', p.account_type::text, 'status', p.status::text,
      'created_at', p.created_at,
      'corporate_name', (select cp.short_name from core.corporate_profiles cp where cp.user_id = p.id and cp.status = 'approved'),
      'listings_total', (select count(*) from auction.listings x where x.owner_id = p.id and x.status <> 'draft'),
      'listings_sold', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'sold'),
      'listings_rejected', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'rejected'),
      'listings_removed', (select count(*) from auction.listings x where x.owner_id = p.id and x.status = 'removed'))
    into v_owner from core.profiles p where p.id = l.owner_id;

  if v_plate is not null then
    perform core.write_audit('listing.view_plate', 'listings', p_id::text);
  end if;

  return r || jsonb_build_object(
    'owner', v_owner,
    'plate', v_plate,
    'created_at', l.created_at, 'submitted_at', l.submitted_at, 'removed_at', l.removed_at,
    'decision_note', l.decision_note,
    'decided_by_name', (select full_name from core.profiles where id = l.decided_by),
    'fee_paid', l.fee_journal_id is not null,
    'converted', l.converted_from_free_at is not null,
    'votes', (select count(*) from auction.listing_votes where listing_id = p_id),
    'min_photos', v_min,
    'photo_count', (select count(*) from auction.listing_photos where listing_id = p_id),
    'auctions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'status', a.status::text, 'starts_at', a.starts_at, 'ends_at', a.ends_at, 'slot_id', a.slot_id,
        'opening_price', a.opening_price, 'current_price', a.current_price, 'bid_count', a.bid_count,
        'last_bidder', (select full_name from core.profiles where id = a.last_bidder_id),
        'confirm_deadline', a.confirm_deadline, 'decided_at', a.decided_at, 'decided_by_system', a.decided_by_system)
        order by a.created_at desc) from auction.auctions a where a.listing_id = p_id), '[]'::jsonb),
    'needs_slot', (l.kind = 'auction' and l.status in ('live', 'passive')
        and not exists (select 1 from auction.auctions a where a.listing_id = p_id and a.status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected'))
        and (l.status = 'live' or exists (select 1 from auction.auctions a where a.listing_id = p_id and a.status = 'no_bids'))));
end $$;


-- =====================================================================
-- Açık artırmaya çıkar oyları (üye tarafı)
-- =====================================================================

-- İç: bir ilan için oy durumu (oy sayısı, eşik, çağıranın oyu, oy verebilir mi ve değilse nedeni)
create or replace function auction._vote_info(p_listing uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; v_uid uuid := auth.uid(); v_enabled boolean; v_thr int; v_votes int;
  v_mine boolean := false; v_reason text; v_max int;
begin
  select * into l from auction.listings where id = p_listing;
  if not found then return null; end if;
  v_enabled := coalesce((core.get_setting('vote.enabled') #>> '{}')::boolean, true);
  v_thr := auction._num_setting('vote.threshold')::int;
  v_max := auction._num_setting('vote.max_per_day')::int;
  select count(*) into v_votes from auction.listing_votes where listing_id = p_listing;
  if v_uid is not null then
    v_mine := exists (select 1 from auction.listing_votes where listing_id = p_listing and user_id = v_uid);
  end if;
  v_reason := case
    when not v_enabled then 'disabled'
    when l.kind <> 'free' or l.status <> 'live' then 'closed'
    when exists (select 1 from auction.vote_offers where listing_id = p_listing) then 'reached'
    when v_uid is null then 'login'
    when l.owner_id = v_uid then 'own'
    when v_mine then 'voted'
    when not exists (select 1 from core.profiles where id = v_uid and status = 'active') then 'suspended'
    when (select count(*) from auction.listing_votes where user_id = v_uid and created_at > now() - interval '24 hours') >= v_max then 'limit'
    else null end;
  return jsonb_build_object('enabled', v_enabled, 'votes', v_votes, 'threshold', v_thr, 'my_vote', v_mine,
                            'can_vote', v_reason is null, 'reason', v_reason);
end $$;
revoke all on function auction._vote_info(uuid) from public, anon, authenticated;

-- İç: eşik dolunca (ya da çalışan elle) sahibe teklif oluştur ve bildirim gönder. Tekil: bir ilana bir teklif.
create or replace function auction._create_offer(p_listing uuid, p_votes int, p_by uuid) returns boolean
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings;
begin
  select * into l from auction.listings where id = p_listing;
  insert into auction.vote_offers (listing_id, votes, threshold, expires_at, created_by)
  values (p_listing, p_votes, auction._num_setting('vote.threshold')::int,
          now() + make_interval(days => auction._num_setting('vote.offer_days')::int), p_by)
  on conflict (listing_id) do nothing;
  if not found then return false; end if;
  perform core.notify(l.owner_id, 'vote_offer', 'İlanın açık artırmaya çıkmak için oy topladı',
    coalesce(l.title, 'İlanın') || ' ' || p_votes || ' oy aldı. Açık artırmaya çıkarmak ister misin?',
    '/ilan/' || p_listing::text || '/acik-artirmaya-cik', 'vote_offer:' || p_listing::text);
  return true;
end $$;
revoke all on function auction._create_offer(uuid, int, uuid) from public, anon, authenticated;

create or replace function api.get_vote_info(p_listing uuid) returns jsonb
language sql stable security definer set search_path = auction, pg_temp as $$
  select auction._vote_info(p_listing)
$$;
revoke execute on function api.get_vote_info(uuid) from public;
grant execute on function api.get_vote_info(uuid) to anon, authenticated;

create or replace function api.vote_for_auction(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare v_info jsonb; v_reason text; n int; v_reached boolean := false;
begin
  if auth.uid() is null then
    raise exception 'Oy vermek için giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  perform pg_advisory_xact_lock(hashtext('vote:' || p_listing::text));
  v_info := auction._vote_info(p_listing);
  if v_info is null then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  v_reason := v_info ->> 'reason';
  if v_reason is not null then
    raise exception '%', case v_reason
      when 'disabled'  then 'Oylama şu an kapalı'
      when 'closed'    then 'Bu ilan oylamaya açık değil'
      when 'reached'   then 'Bu ilan yeterli oya ulaştı'
      when 'own'       then 'Kendi ilanına oy veremezsin'
      when 'voted'     then 'Bu ilana zaten oy verdin'
      when 'suspended' then 'Hesabın oy vermeye uygun değil'
      when 'limit'     then 'Günlük oy sınırına ulaştın, yarın tekrar dene'
      else 'Oy verilemiyor' end using errcode = 'check_violation';
  end if;
  insert into auction.listing_votes (listing_id, user_id) values (p_listing, auth.uid());
  select count(*) into n from auction.listing_votes where listing_id = p_listing;
  if n >= auction._num_setting('vote.threshold')::int then
    v_reached := auction._create_offer(p_listing, n, null);
  end if;
  return auction._vote_info(p_listing) || jsonb_build_object('reached', v_reached);
end $$;
revoke execute on function api.vote_for_auction(uuid) from public, anon;
grant execute on function api.vote_for_auction(uuid) to authenticated;

-- =====================================================================
-- İlan sahibinin teklifi: görme, kabul (açık artırmaya dönüştür), ret
-- =====================================================================
create or replace function api.my_auction_offer(p_listing uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; o auction.vote_offers; v auction.vehicles; v_reason text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into l from auction.listings where id = p_listing and owner_id = auth.uid();
  if not found then return null; end if;
  select * into o from auction.vote_offers where listing_id = p_listing;
  if not found then return null; end if;
  select * into v from auction.vehicles where listing_id = p_listing;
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
    'fees', jsonb_build_object('listing_fee', auction._num_setting('auction.listing_fee'),
                               'block_amount', auction._num_setting('auction.block_amount'),
                               'module_fee', auction._num_setting('auction.module_fee')),
    'can_accept', v_reason is null, 'reason', v_reason);
end $$;
revoke execute on function api.my_auction_offer(uuid) from public, anon;
grant execute on function api.my_auction_offer(uuid) to authenticated;

create or replace function api.my_auction_offers() returns jsonb
language sql stable security definer set search_path = auction, core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('listing_id', l.id, 'title', l.title, 'votes', o.votes, 'expires_at', o.expires_at)
                            order by o.expires_at), '[]'::jsonb)
    from auction.vote_offers o join auction.listings l on l.id = o.listing_id
   where l.owner_id = auth.uid() and o.status = 'notified' and o.expires_at > now()
     and l.kind = 'free' and l.status = 'live'
$$;
revoke execute on function api.my_auction_offers() from public, anon;
grant execute on function api.my_auction_offers() to authenticated;

-- Kabul: ücretsiz ilan AÇIK ARTIRMA ilanına dönüşür ve yeniden onay kuyruğuna düşer (onay modu auto ise doğrudan yayına girer).
create or replace function api.accept_auction_offer(p_listing uuid) returns auction.listing_status
language plpgsql security definer set search_path = auction, core, finance, pg_temp as $$
declare
  l auction.listings; o auction.vote_offers; v auction.vehicles;
  v_fee numeric; v_journal uuid; v_status auction.listing_status;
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

  v_fee := auction._num_setting('auction.listing_fee');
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
    converted_from_free_at = now(), free_expires_at_before = l.expires_at,
    fee_journal_id = v_journal, expires_at = null,
    published_at = case when v_status = 'live' then now() else l.published_at end,
    decided_by = null, decision_note = null
  where id = p_listing;
  update auction.vote_offers set status = 'accepted', responded_at = now() where listing_id = p_listing;
  perform core.write_audit('listing.convert_to_auction', 'listings', p_listing::text, to_jsonb('free'::text), to_jsonb(v_status::text));
  return v_status;
end $$;
revoke execute on function api.accept_auction_offer(uuid) from public, anon;
grant execute on function api.accept_auction_offer(uuid) to authenticated;

create or replace function api.decline_auction_offer(p_listing uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  update auction.vote_offers o set status = 'declined', responded_at = now()
   where o.listing_id = p_listing and o.status = 'notified'
     and exists (select 1 from auction.listings l where l.id = p_listing and l.owner_id = auth.uid());
  if not found then
    raise exception 'Bu ilan için açık bir teklif yok' using errcode = 'invalid_parameter_value';
  end if;
end $$;
revoke execute on function api.decline_auction_offer(uuid) from public, anon;
grant execute on function api.decline_auction_offer(uuid) to authenticated;


-- =====================================================================
-- Çalışan tarafı: oylar ve teklifler ('free_listing' alanı)
-- =====================================================================
create or replace function core._vote_guard(p_level core.permission_level) returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_aal2() or not core.has_permission('free_listing', p_level) then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;
revoke all on function core._vote_guard(core.permission_level) from public, anon, authenticated;

-- Sekmeler: collecting (oy toplayan), ready (eşiği geçmiş ama teklif gitmemiş), notified (teklif gitti, yanıt bekliyor),
-- expired (süresi doldu), accepted, declined, cancelled
create or replace function api.admin_list_votes(p_tab text default 'notified', p_q text default null, p_limit int default 25, p_offset int default 0)
returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(trim(coalesce(p_q, '')), '');
  v_thr int := auction._num_setting('vote.threshold')::int;
  v_total int; v_counts jsonb; v_items jsonb;
begin
  perform core._vote_guard('view');
  if p_tab is null or p_tab not in ('collecting', 'ready', 'notified', 'expired', 'accepted', 'declined', 'cancelled') then
    raise exception 'Geçersiz sekme' using errcode = 'invalid_parameter_value';
  end if;
  drop table if exists pg_temp._vt;
  create temp table _vt on commit drop as
  select l.id, l.listing_no, l.public_code, l.title, l.price, l.kind, l.status as listing_status, l.owner_id,
         (select count(*) from auction.listing_votes lv where lv.listing_id = l.id) as votes,
         o.status as offer_status, o.reached_at, o.notified_at, o.expires_at, o.reminder_count, o.last_reminder_at,
         o.responded_at, o.created_by, o.cancel_reason, o.threshold as offer_threshold,
         case when o.listing_id is null then null
              when o.status = 'notified' and o.expires_at <= now() then 'expired' else o.status end as offer_tab
    from auction.listings l
    left join auction.vote_offers o on o.listing_id = l.id
   where (l.kind = 'free' or o.listing_id is not null)
     and (o.listing_id is not null or exists (select 1 from auction.listing_votes lv where lv.listing_id = l.id))
     and (v_q is null or l.listing_no::text = v_q or l.public_code ilike '%' || v_q || '%' or l.title ilike '%' || v_q || '%'
          or exists (select 1 from core.profiles p where p.id = l.owner_id and (p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%')));
  alter table pg_temp._vt add column tab text;
  update pg_temp._vt set tab = case when offer_tab is not null then offer_tab
                                    when votes >= v_thr then 'ready' else 'collecting' end;
  -- oy toplayanlar ve eşiği geçenler yalnızca yayındaki ücretsiz ilanlardır
  delete from pg_temp._vt where tab in ('collecting', 'ready') and (kind <> 'free' or listing_status <> 'live');

  select coalesce(jsonb_object_agg(tab, n), '{}'::jsonb) into v_counts from (select tab, count(*) n from pg_temp._vt group by tab) c;
  select count(*) into v_total from pg_temp._vt where tab = p_tab;
  select coalesce(jsonb_agg(x.item order by x.rn), '[]'::jsonb) into v_items from (
    select row_number() over (order by case when t.tab in ('collecting', 'ready', 'notified') then -t.votes else 0 end,
                                       coalesce(t.reached_at, now()) desc, t.listing_no desc) as rn,
           jsonb_build_object(
             'id', t.id, 'listing_no', t.listing_no, 'public_code', t.public_code, 'title', t.title, 'price', t.price,
             'kind', t.kind, 'listing_status', t.listing_status, 'votes', t.votes, 'threshold', coalesce(t.offer_threshold, v_thr),
             'tab', t.tab, 'offer_status', t.offer_status, 'reached_at', t.reached_at, 'notified_at', t.notified_at,
             'expires_at', t.expires_at, 'reminder_count', t.reminder_count, 'last_reminder_at', t.last_reminder_at,
             'responded_at', t.responded_at, 'sent_by', case when t.offer_status is null then null
                                                              else coalesce((select full_name from core.profiles where id = t.created_by), 'Sistem') end,
             'cancel_reason', t.cancel_reason,
             'owner_name', (select full_name from core.profiles where id = t.owner_id),
             'brand', (select b.name from auction.vehicles v join core.brands b on b.id = v.brand_id where v.listing_id = t.id),
             'model', (select m.name from auction.vehicles v join core.models m on m.id = v.model_id where v.listing_id = t.id),
             'model_year', (select v.model_year from auction.vehicles v where v.listing_id = t.id),
             'city', (select c.name from auction.listings l2 join core.cities c on c.id = l2.city_id where l2.id = t.id),
             'thumb', (select ph.file_path from auction.listing_photos ph where ph.listing_id = t.id order by ph.sort_order, ph.created_at limit 1)
           ) as item
      from pg_temp._vt t where t.tab = p_tab
     order by 1 limit v_lim offset v_off
  ) x;
  return jsonb_build_object('total', v_total, 'counts', v_counts, 'threshold', v_thr, 'items', v_items);
end $$;
revoke execute on function api.admin_list_votes(text, text, int, int) from public, anon;
grant execute on function api.admin_list_votes(text, text, int, int) to authenticated;

-- Oy verenler (üyelerin kişisel bilgisi: 'edit' yetkisi, her görüntüleme denetim kaydına yazılır)
create or replace function api.admin_vote_voters(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  perform core._vote_guard('edit');
  if not exists (select 1 from auction.listings where id = p_listing) then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.write_audit('vote.view_voters', 'listings', p_listing::text);
  return coalesce((select jsonb_agg(jsonb_build_object(
      'name', p.full_name, 'email', p.email, 'voted_at', v.created_at, 'member_since', p.created_at,
      'member_days', extract(day from (v.created_at - p.created_at))::int,
      'votes_last_day', (select count(*) from auction.listing_votes x where x.user_id = v.user_id and x.created_at > v.created_at - interval '24 hours' and x.created_at <= v.created_at))
      order by v.created_at) from auction.listing_votes v join core.profiles p on p.id = v.user_id where v.listing_id = p_listing), '[]'::jsonb);
end $$;
revoke execute on function api.admin_vote_voters(uuid) from public, anon;
grant execute on function api.admin_vote_voters(uuid) to authenticated;

-- Eşiği geçmiş ama teklifi gitmemiş ilana çalışan elle teklif gönderir (örn. eşik düşürüldüyse)
create or replace function api.admin_vote_send_offer(p_listing uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare l auction.listings; n int;
begin
  perform core._vote_guard('edit');
  select * into l from auction.listings where id = p_listing for update;
  if not found or l.kind <> 'free' or l.status <> 'live' then
    raise exception 'İlan yayındaki bir ücretsiz ilan değil' using errcode = 'invalid_parameter_value';
  end if;
  select count(*) into n from auction.listing_votes where listing_id = p_listing;
  if n < auction._num_setting('vote.threshold')::int then
    raise exception 'İlan henüz eşiğe ulaşmadı' using errcode = 'invalid_parameter_value';
  end if;
  if not auction._create_offer(p_listing, n, auth.uid()) then
    raise exception 'Bu ilana zaten teklif gönderilmiş' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('vote.send_offer', 'listings', p_listing::text, null, to_jsonb(n));
end $$;
revoke execute on function api.admin_vote_send_offer(uuid) from public, anon;
grant execute on function api.admin_vote_send_offer(uuid) to authenticated;

-- Hatırlatma: yanıt bekleyen tekliflere, en az vote.reminder_gap_days gün arayla
create or replace function api.admin_vote_remind(p_listing uuid) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare o auction.vote_offers; l auction.listings; v_gap int := auction._num_setting('vote.reminder_gap_days')::int;
begin
  perform core._vote_guard('edit');
  select * into o from auction.vote_offers where listing_id = p_listing for update;
  if not found or o.status <> 'notified' or o.expires_at <= now() then
    raise exception 'Yanıt bekleyen açık bir teklif yok' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(o.last_reminder_at, o.notified_at) > now() - make_interval(days => v_gap) then
    raise exception 'Son bildirimin üzerinden % gün geçmeden yeniden hatırlatılamaz', v_gap using errcode = 'invalid_parameter_value';
  end if;
  select * into l from auction.listings where id = p_listing;
  update auction.vote_offers set reminder_count = reminder_count + 1, last_reminder_at = now() where listing_id = p_listing;
  perform core.notify(l.owner_id, 'vote_offer', 'Hatırlatma: ilanını açık artırmaya çıkarmak ister misin?',
    coalesce(l.title, 'İlanın') || ' ' || o.votes || ' oy aldı. Teklifin ' || to_char(o.expires_at at time zone 'Europe/Istanbul', 'DD.MM.YYYY') || ' tarihine kadar geçerli.',
    '/ilan/' || p_listing::text || '/acik-artirmaya-cik', 'vote_offer:' || p_listing::text || ':r' || (o.reminder_count + 1)::text);
  perform core.write_audit('vote.remind', 'listings', p_listing::text);
end $$;
revoke execute on function api.admin_vote_remind(uuid) from public, anon;
grant execute on function api.admin_vote_remind(uuid) to authenticated;

-- İptal: sahibin yanıtı beklenirken teklifi geri çek (örn. şüpheli oy). Sahip artık dönüştüremez.
create or replace function api.admin_vote_cancel(p_listing uuid, p_reason text) returns void
language plpgsql security definer set search_path = auction, core, pg_temp as $$
begin
  perform core._vote_guard('edit');
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'Gerekçe zorunlu (en az 5 karakter)' using errcode = 'invalid_parameter_value';
  end if;
  update auction.vote_offers set status = 'cancelled', cancelled_by = auth.uid(), cancel_reason = trim(p_reason)
   where listing_id = p_listing and status = 'notified';
  if not found then
    raise exception 'İptal edilebilir açık bir teklif yok' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('vote.cancel', 'listings', p_listing::text, null, to_jsonb(trim(p_reason)));
end $$;
revoke execute on function api.admin_vote_cancel(uuid, text) from public, anon;
grant execute on function api.admin_vote_cancel(uuid, text) to authenticated;


-- ---------- Panel özeti (0024 sürümü): açık artırma ve ücretsiz ilan sayıları ayrı yetkiye bağlı ----------
create or replace function api.admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path = core, auction, expertise, finance, pg_temp as $$
declare j jsonb := '{}'::jsonb;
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
      'corporate_pending', (select count(*) from core.corporate_profiles where status = 'pending'));
  end if;
  if core.has_permission('general', 'view') then
    j := j || jsonb_build_object(
      'job_failures_24h', (select count(*) from core.job_log where not ok and at > now() - interval '24 hours'));
  end if;
  return j;
end $$;
