-- 0056 Düğme düğme yetki: açık artırma, ücretsiz ilan, katalog ve ayarlar alanı
-- KULLANICI KARARLARI (27 Aralık):
--  * Açık artırma, ücretsiz ilanlar ve katalog alanlarında yetki düğme düğme (kutucuk) verilsin.
--  * Plakayı görme, toplu CSV yükleme ve satış kararı AYRI kutucuk.
--  * Kapsam genişler: modül anahtarı, paket, EİDS, bildirim sağlayıcı anahtarları, görünüm ve genel ayarlar da kutucuklu.
--  * İl bazlı sınırlama bu alanlarda YOK (city_aware = false). Ücretli açık artırma ilanını yönetici kaldıramaz (kural aynen sürer).
-- Yaklaşım (0036/0037 ile aynı): mevcut işlevlerin yetki satırı, tanımı okunup tek tek DEĞİŞTİRİLİR
-- (beklenen sayıda bulunmazsa migration durur). Mevcut rollere eski seviyelerinin kapsadığı kutucuklar OTOMATİK verilir
-- (kimse yetki kaybetmez). Rol kaydedilirken bu alanların seviyesi "Görür"e düşer: yazma yetkisi yalnızca kutucuktan gelir.

-- ============================================================ 1) Eylemler
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('auction.listing.approve',     'auction', 'İlan başvuruları',       'Açık artırma ilan başvurusunu onaylar',                          'approve', false, 10),
  ('auction.listing.reject',      'auction', 'İlan başvuruları',       'Açık artırma ilan başvurusunu reddeder',                          'approve', false, 20),
  ('auction.listing.view_plate',  'auction', 'İlan başvuruları',       'Plakayı görür (her görüntüleme denetim kaydına yazılır)',          'view',    false, 30),
  ('auction.slot.create',         'auction', 'Slotlar',                'Toplu slot oluşturur',                                           'edit',    false, 10),
  ('auction.slot.edit',           'auction', 'Slotlar',                'Slot kapasitesini değiştirir, slotu açar/kapatır',                'edit',    false, 20),
  ('auction.slot.rule',           'auction', 'Slotlar',                'Slot kuralı ekler, düzenler, siler',                              'edit',    false, 30),
  ('auction.slot.assign',         'auction', 'Slotlar',                'İlana slot atar',                                                'edit',    false, 40),
  ('auction.slot.change',         'auction', 'Slotlar',                'Açık artırmanın slotunu değiştirir',                              'edit',    false, 50),
  ('auction.sale.decide',         'auction', 'Askı ve satış',          'Askıdaki üyenin bekleyen satışını onaylar / reddeder',            'approve', false, 10),
  ('auction.live.cancel',         'auction', 'Askı ve satış',          'Askıdaki satıcının açık artırmasını iptal eder',                  'approve', false, 20),
  ('auction.vehicle_type.flags',  'auction', 'Sınıf ve ayarlar',       'Araç sınıfı için açık artırma / ücretsiz ilan iznini açar-kapatır','edit',   false, 10),
  ('auction.settings.edit',       'auction', 'Sınıf ve ayarlar',       'Açık artırma ayarlarını (artış tutarı, ücret, süre vb.) değiştirir','edit',  false, 20),
  ('free_listing.listing.approve','free_listing','İlanlar',            'Ücretsiz ilanı onaylar',                                         'approve', false, 10),
  ('free_listing.listing.reject', 'free_listing','İlanlar',            'Ücretsiz ilanı reddeder',                                        'approve', false, 20),
  ('free_listing.listing.remove', 'free_listing','İlanlar',            'Ücretsiz ilanı kaldırır',                                        'edit',    false, 30),
  ('free_listing.listing.view_plate','free_listing','İlanlar',         'Plakayı görür (her görüntüleme denetim kaydına yazılır)',          'view',    false, 40),
  ('free_listing.vote.send_offer','free_listing','Açık artırmaya çıkar oyları','Oy eşiğini geçen ilanın sahibine teklifi elle gönderir',      'edit',    false, 10),
  ('free_listing.vote.remind',    'free_listing','Açık artırmaya çıkar oyları','İlan sahibine hatırlatma gönderir',                          'edit',    false, 20),
  ('free_listing.vote.cancel',    'free_listing','Açık artırmaya çıkar oyları','Gönderilen teklifi iptal eder (gerekçeli)',                  'edit',    false, 30),
  ('free_listing.vote.voters',    'free_listing','Açık artırmaya çıkar oyları','Oy verenleri görür (denetim kaydına yazılır)',               'edit',    false, 40),
  ('free_listing.settings.edit',  'free_listing','Ayarlar',            'Ücretsiz ilan ve oy ayarlarını değiştirir',                       'edit',    false, 10),
  ('catalog.brand.save',          'settings', 'Katalog',               'Marka ekler, düzenler, pasife alır',                              'edit',    false, 10),
  ('catalog.model.save',          'settings', 'Katalog',               'Model ekler, düzenler, pasife alır',                              'edit',    false, 20),
  ('catalog.sub_model.save',      'settings', 'Katalog',               'Alt model ekler, düzenler, pasife alır, siler',                   'edit',    false, 30),
  ('catalog.sub_model.import',    'settings', 'Katalog',               'Alt modelleri CSV ile toplu yükler',                              'edit',    false, 40),
  ('catalog.feature.save',        'settings', 'Katalog',               'Donanım grubu ve donanım maddesi ekler, düzenler, pasife alır',   'edit',    false, 50),
  ('catalog.template.save',       'settings', 'Katalog',               'Donanım şablonu ekler, düzenler, siler',                          'edit',    false, 60),
  ('catalog.template.import',     'settings', 'Katalog',               'Donanım şablonlarını CSV ile toplu yükler',                       'edit',    false, 70),
  ('settings.module.set',         'settings', 'Modüller ve paketler',  'Modül anahtarını açar / kapatır',                                 'edit',    false, 10),
  ('settings.package.save',       'settings', 'Modüller ve paketler',  'Kurumsal paketi tanımlar / değiştirir',                           'edit',    false, 20),
  ('settings.eids.secret',        'settings', 'EİDS',                  'EİDS gizli anahtarlarını girer / siler',                          'edit',    false, 10),
  ('settings.eids.message',       'settings', 'EİDS',                  'EİDS hata kodu mesajlarını düzenler',                             'edit',    false, 20),
  ('settings.provider.secret',    'settings', 'Bildirim sağlayıcıları','E-posta ve SMS sağlayıcı anahtarlarını girer / siler',         'edit',    false, 10),
  ('settings.theme.edit',         'settings', 'Görünüm',               'Renk, logo, favicon ve menü simgesini değiştirir',                'edit',    false, 10),
  ('settings.general.edit',       'settings', 'Genel ayarlar',         'Ayarlar ekranındaki genel (ücret, süre, eşik) ayarları değiştirir','edit',   false, 10);

-- Mevcut roller: eski seviyesinin kapsadığı kutucukların hepsi verilir (kimse yetki kaybetmez)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key
  from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where rp.area in ('auction', 'free_listing', 'settings')
on conflict do nothing;

-- ============================================================ 2) Yardımcı koruma işlevi
create or replace function core._need_action(p_key text, p_msg text default 'Yetkin yok') returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_action(p_key) then
    raise exception '%', p_msg using errcode = 'insufficient_privilege';
  end if;
end $$;
revoke all on function core._need_action(text, text) from public, anon, authenticated;

-- ============================================================ 3) Eski işlevlerin yetki satırları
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
declare
  v_a_ed text := $s$core.has_permission('auction', 'edit')$s$;
  v_a_ap text := $s$core.has_permission('auction', 'approve')$s$;
  v_s_ed text := $s$core.has_permission('settings', 'edit')$s$;
begin
  -- ---- Açık artırma ilanları: onay / ret (ilan türüne göre)
  perform pg_temp.patch_fn('api.admin_approve_listing(uuid)', $s$core.has_permission(core.listing_area(l.kind), 'approve')$s$,
    $s$core.has_action(case when l.kind = 'auction' then 'auction.listing.approve' else 'free_listing.listing.approve' end)$s$);
  perform pg_temp.patch_fn('api.admin_reject_listing(uuid,text)', $s$core.has_permission(core.listing_area(l.kind), 'approve')$s$,
    $s$core.has_action(case when l.kind = 'auction' then 'auction.listing.reject' else 'free_listing.listing.reject' end)$s$);
  -- Ücretsiz ilanı kaldırma (ücretli açık artırma ilanı zaten kaldırılamaz)
  perform pg_temp.patch_fn('api.admin_remove_listing(uuid,text)', $s$core.has_permission('free_listing', 'edit')$s$,
    $s$core.has_action('free_listing.listing.remove')$s$);
  -- Plaka: yalnızca kutucuğu olan görür; görmeyene boş döner, denetim kaydı da yazılmaz
  perform pg_temp.patch_fn('api.admin_get_listing(uuid)',
    $s$select plate into v_plate from auction.vehicle_private where listing_id = p_id;$s$,
    $s$select plate into v_plate from auction.vehicle_private where listing_id = p_id;
  if not core.has_action(case when l.kind = 'auction' then 'auction.listing.view_plate' else 'free_listing.listing.view_plate' end) then
    v_plate := null;
  end if;$s$);

  -- ---- Slotlar
  perform pg_temp.patch_fn('api.admin_create_slots(date,time without time zone,time without time zone,integer,integer)', v_a_ed, $s$core.has_action('auction.slot.create')$s$);
  perform pg_temp.patch_fn('api.admin_set_slot(uuid,integer,boolean)', v_a_ed, $s$core.has_action('auction.slot.edit')$s$);
  perform pg_temp.patch_fn('api.admin_save_slot_rule(uuid,integer,time without time zone,time without time zone,integer,time without time zone,time without time zone,boolean)', v_a_ed, $s$core.has_action('auction.slot.rule')$s$);
  perform pg_temp.patch_fn('api.admin_delete_slot_rule(uuid)', v_a_ed, $s$core.has_action('auction.slot.rule')$s$);
  perform pg_temp.patch_fn('api.admin_assign_slot(uuid,uuid)', v_a_ed, $s$core.has_action('auction.slot.assign')$s$);
  perform pg_temp.patch_fn('api.admin_change_slot(uuid,uuid)', v_a_ed, $s$core.has_action('auction.slot.change')$s$);

  -- ---- Askı ve satış
  perform pg_temp.patch_fn('api.admin_decide_held_sale(uuid,boolean,text)', v_a_ap, $s$core.has_action('auction.sale.decide')$s$);
  perform pg_temp.patch_fn('api.admin_suspension_cancel_auction(uuid,text)', v_a_ap, $s$core.has_action('auction.live.cancel')$s$);

  -- ---- Araç sınıfı izinleri
  perform pg_temp.patch_fn('core.set_vehicle_type_flags(text,boolean,boolean)', v_a_ed, $s$core.has_action('auction.vehicle_type.flags')$s$);

  -- ---- Açık artırmaya çıkar oyları
  perform pg_temp.patch_fn('api.admin_vote_send_offer(uuid)', $s$core._vote_guard('edit')$s$, $s$core._need_action('free_listing.vote.send_offer')$s$);
  perform pg_temp.patch_fn('api.admin_vote_remind(uuid)', $s$core._vote_guard('edit')$s$, $s$core._need_action('free_listing.vote.remind')$s$);
  perform pg_temp.patch_fn('api.admin_vote_cancel(uuid,text)', $s$core._vote_guard('edit')$s$, $s$core._need_action('free_listing.vote.cancel')$s$);
  perform pg_temp.patch_fn('api.admin_vote_voters(uuid)', $s$core._vote_guard('edit')$s$, $s$core._need_action('free_listing.vote.voters')$s$);

  -- ---- Katalog
  perform pg_temp.patch_fn('api.admin_save_brand(integer,text,text[],boolean)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.brand.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_save_model(integer,integer,text,text,boolean)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.model.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_save_sub_model(integer,integer,text,boolean)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.sub_model.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_delete_sub_model(integer)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.sub_model.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_import_sub_models(jsonb)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.sub_model.import', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_save_feature_group(integer,text,integer,boolean)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.feature.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_save_feature(integer,integer,text,integer,boolean,text[])', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.feature.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_save_feature_template(integer,integer,integer,integer,integer[])', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.template.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_delete_feature_template(integer)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.template.save', 'Katalog yönetimi yetkin yok')$s$);
  perform pg_temp.patch_fn('api.admin_import_feature_templates(jsonb)', $s$core._catalog_guard('edit')$s$, $s$core._need_action('catalog.template.import', 'Katalog yönetimi yetkin yok')$s$);

  -- ---- Modül, paket, EİDS, sağlayıcı anahtarı, görünüm
  perform pg_temp.patch_fn('core.set_module_flag(text,boolean)', v_s_ed, $s$core.has_action('settings.module.set')$s$);
  perform pg_temp.patch_fn('api.admin_save_package(smallint,text,numeric,integer,integer,integer,integer,boolean)', v_s_ed, $s$core.has_action('settings.package.save')$s$);
  perform pg_temp.patch_fn('api.admin_set_eids_secret(text,text)', v_s_ed, $s$core.has_action('settings.eids.secret')$s$);
  perform pg_temp.patch_fn('api.admin_clear_eids_secret(text)', v_s_ed, $s$core.has_action('settings.eids.secret')$s$);
  perform pg_temp.patch_fn('api.admin_set_eids_error_message(text,text)', v_s_ed, $s$core.has_action('settings.eids.message')$s$);
  perform pg_temp.patch_fn('api.admin_set_provider_secret(text,text)', v_s_ed, $s$core.has_action('settings.provider.secret')$s$);
  perform pg_temp.patch_fn('api.admin_clear_provider_secret(text)', v_s_ed, $s$core.has_action('settings.provider.secret')$s$);
  perform pg_temp.patch_fn('api.admin_provider_overview()', v_s_ed, $s$core.has_action_any('settings.provider.secret')$s$);
  perform pg_temp.patch_fn('api.admin_set_theme(jsonb)', v_s_ed, $s$core.has_action('settings.theme.edit')$s$);
  perform pg_temp.patch_fn('api.admin_reset_theme()', v_s_ed, $s$core.has_action('settings.theme.edit')$s$);

  -- ---- Genel ayar yazma ve listede "düzenlenebilir" işareti: açık artırma, ücretsiz ilan ve ayarlar alanı kutucuğa bağlanır
  perform pg_temp.patch_fn('core.set_setting(text,jsonb)', $s$else core.has_permission(v_row.area, 'edit') end)$s$,
    $s$when v_row.area::text = 'auction' then core.has_action('auction.settings.edit')
       when v_row.area::text = 'free_listing' then core.has_action('free_listing.settings.edit')
       when v_row.area::text = 'settings' then core.has_action('settings.general.edit')
       else core.has_permission(v_row.area, 'edit') end)$s$);
  perform pg_temp.patch_fn('api.admin_list_settings()', $s$else core.has_permission(s.area, 'edit') end)$s$,
    $s$when s.area::text = 'auction' then core.has_action('auction.settings.edit')
       when s.area::text = 'free_listing' then core.has_action('free_listing.settings.edit')
       when s.area::text = 'settings' then core.has_action('settings.general.edit')
       else core.has_permission(s.area, 'edit') end)$s$);
end
$patch$;

-- Logo, favicon, menü simgesi yüklemesi: kutucuk; SEO görseli: genel alan düzenleme (SEO ekranı o alanda).
-- Politika içinden çağrılan işlev oturum sahibine açık olmalı (core.has_action kapalı olduğundan sarmalayıcı kullanılır).
create or replace function core._can_upload_site_asset(p_name text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select case when p_name like 'seo-%' then core.has_permission('general', 'edit') else core.has_action_any('settings.theme.edit') end
$$;
revoke all on function core._can_upload_site_asset(text) from public, anon;
grant execute on function core._can_upload_site_asset(text) to authenticated;

drop policy if exists site_assets_insert on storage.objects;
create policy site_assets_insert on storage.objects for insert to authenticated
  with check (
    bucket_id = 'site-assets'
    and name ~ '^(logo|favicon|footer|seo)-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp|ico)$'
    and core._can_upload_site_asset(name));

-- ============================================================ 4) Rol kaydı: bu alanlar da eylem tabanlı
-- p_perms içinde bu alanlar için yalnızca 'view' ("Sayfaları görür") anlamlıdır; yazma yetkisi yalnızca kutucuktan gelir.
create or replace function api.admin_save_role_v2(p_id uuid, p_name text, p_description text, p_perms jsonb, p_actions text[]) returns uuid
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id uuid; v_area text; v_lvl core.permission_level; v_has_view boolean; v_bad text; v_any boolean;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select string_agg(x, ', ') into v_bad from unnest(coalesce(p_actions, '{}'::text[])) x
   where x not in (select key from core.permission_actions where is_active);
  if v_bad is not null then
    raise exception 'Geçersiz eylem: %', v_bad using errcode = 'invalid_parameter_value';
  end if;
  v_id := api.admin_save_role(p_id, p_name, p_description,
    coalesce(p_perms, '{}'::jsonb) - 'expertise' - 'dealer' - 'finance' - 'auction' - 'free_listing' - 'settings');
  delete from core.admin_role_actions where role_id = v_id;
  insert into core.admin_role_actions (role_id, action_key)
    select v_id, x from unnest(coalesce(p_actions, '{}'::text[])) x group by x;
  for v_area in select unnest(array['expertise', 'dealer', 'finance', 'auction', 'free_listing', 'settings']) loop
    v_has_view := coalesce(p_perms ->> v_area, '') in ('view', 'edit', 'approve');
    if v_area in ('auction', 'free_listing', 'settings') then
      -- Yeni eylem tabanlı alanlar: seviye hep "Görür"; yazma işlevleri kutucuğa bakar (eksik kalan bir işlev kapalı kalır, açık kalmaz)
      select exists (select 1 from core.permission_actions a join core.admin_role_actions ra on ra.action_key = a.key and ra.role_id = v_id
                      where a.area::text = v_area) into v_any;
      v_lvl := case when v_any or v_has_view then 'view'::core.permission_level else null end;
    else
      select max(a.min_level) into v_lvl from core.permission_actions a
        join core.admin_role_actions ra on ra.action_key = a.key and ra.role_id = v_id where a.area::text = v_area;
      if v_lvl is null and v_has_view then v_lvl := 'view'; end if;
    end if;
    if v_lvl is not null then
      insert into core.admin_role_permissions (role_id, area, level) values (v_id, v_area::core.permission_area, v_lvl)
        on conflict (role_id, area) do update set level = excluded.level;
    end if;
  end loop;
  perform core.write_audit('role.actions', 'admin_roles', v_id::text, null, jsonb_build_object('actions', to_jsonb(p_actions), 'permissions', p_perms));
  return v_id;
end $$;
revoke all on function api.admin_save_role_v2(uuid, text, text, jsonb, text[]) from public, anon;
grant execute on function api.admin_save_role_v2(uuid, text, text, jsonb, text[]) to authenticated;
