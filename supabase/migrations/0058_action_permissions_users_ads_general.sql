-- 0058 Düğme düğme yetki: üyeler, reklamlar ve genel alanı
-- KULLANICI KARARLARI (27 Aralık): kalan alanlar da 0056'daki gibi kutucuklu olsun; denetim kaydı ve zamanlanmış işleri
-- görmek için AYRI kutucuk YOK (Genel alan "Görür" yeter). İl bazlı sınırlama yok (city_aware = false).
-- Yaklaşım (0036/0037/0056 ile aynı): mevcut işlevlerin yetki satırı, tanımı okunup tek tek DEĞİŞTİRİLİR
-- (beklenen sayıda bulunmazsa migration durur). Mevcut rollere eski seviyelerinin kapsadığı kutucuklar OTOMATİK verilir
-- (kimse yetki kaybetmez). Rol kaydedilirken bu alanların seviyesi "Görür"e düşer: yazma yetkisi yalnızca kutucuktan gelir.
-- Okuma işlevleri (liste, ayrıntı, RLS seçimleri) eski "view" seviyesiyle kalır; tablo ve veriye dokunulmaz.

-- ============================================================ 1) Eylemler
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('users.suspend',              'users', 'Üye askıya alma',  'Üyeyi askıya alır',                                                    'approve', false, 10),
  ('users.release',              'users', 'Üye askıya alma',  'Üyenin askısını kaldırır',                                             'approve', false, 20),
  ('users.suspension.note',      'users', 'Üye askıya alma',  'Askıdaki üye için iç inceleme notu yazar',                              'approve', false, 30),
  ('users.corporate.approve',    'users', 'Kurumsal başvurular','Kurumsal başvuruyu onaylar',                                         'approve', false, 10),
  ('users.corporate.reject',     'users', 'Kurumsal başvurular','Kurumsal başvuruyu reddeder (gerekçeli)',                            'approve', false, 20),
  ('users.corporate.suspend',    'users', 'Kurumsal başvurular','Onaylı kurumsal hesabı askıya alır (gerekçeli)',                     'approve', false, 30),
  ('users.corporate.reveal_tc',  'users', 'Kurumsal başvurular','Yetkilinin T.C. numarasını görür (gerekçe zorunlu, kayıtlı)',        'approve', false, 40),
  ('users.corporate.files',      'users', 'Kurumsal başvurular','Başvuru belgelerini görür (vergi levhası vb.; her açılış kayıtlı)',   'view',    false, 50),
  ('ads.ad.save',                'ads',   'Reklamlar',        'Reklam ekler, düzenler, görsel yükler, reklam ayarlarını değiştirir',   'edit',    false, 10),
  ('ads.ad.toggle',              'ads',   'Reklamlar',        'Reklamı açar / kapatır',                                               'edit',    false, 20),
  ('ads.slot.toggle',            'ads',   'Reklamlar',        'Reklam alanını açar / kapatır',                                        'edit',    false, 30),
  ('general.seo.edit',           'general','SEO ve çerez',     'SEO ayarlarını ve paylaşım görselini değiştirir',                      'edit',    false, 10),
  ('general.cookie.edit',        'general','SEO ve çerez',     'Çerez şeridi, metinler, renkler, çerez listesi ve Analytics kimliğini değiştirir','edit', false, 20),
  ('general.cookie.ask_again',   'general','SEO ve çerez',     'Çerez onayını tüm ziyaretçilere yeniden sorar',                         'edit',    false, 30),
  ('general.social.edit',        'general','Sosyal medya',     'Sosyal medya hesap adreslerini değiştirir',                            'edit',    false, 10),
  ('general.legal.document',     'general','Metinler ve sözleşmeler','Sözleşme ekler, ayarlarını (yer, zorunluluk, sıra) değiştirir',  'edit',    false, 10),
  ('general.legal.publish',      'general','Metinler ve sözleşmeler','Sözleşmenin yeni sürümünü yayınlar (üye ve kullanım koşulları değişirse üyeler yeniden onay verir)','edit', false, 20),
  ('general.legal.texts',        'general','Metinler ve sözleşmeler','Kısa metinleri (ekspertiz sonucu, iletişim onayı vb.) düzenler','edit',    false, 30),
  ('general.info.page',          'general','Bilgi sayfaları ve alt bilgi','Bilgi sayfası ekler, adını/sırasını değiştirir, siler','edit',   false, 10),
  ('general.info.section',       'general','Bilgi sayfaları ve alt bilgi','Bilgi sayfasının içeriğini (alt başlıklar) yazar, siler','edit',   false, 20),
  ('general.info.footer',        'general','Bilgi sayfaları ve alt bilgi','Alt bilgi menüsünü (grup ve bağlantı) düzenler',        'edit',    false, 30),
  ('general.outbox.queue',       'general','Bildirim kuyruğu', 'Kuyruktaki mesajı yeniden dener / iptal eder',                         'edit',    false, 10),
  ('general.outbox.test',        'general','Bildirim kuyruğu', 'Deneme e-postası / SMS gönderir',                                      'edit',    false, 20),
  ('general.outbox.settings',    'general','Bildirim kuyruğu', 'Kuyruk ayarlarını değiştirir (aç/kapat, olay kanalları, gönderici adı)','edit',   false, 30),
  ('general.settings.edit',      'general','Diğer genel ayarlar','Favori sınırı, bildirim süreleri, askı hatırlatma süresi, iletişim onayı zorunluluğu gibi genel ayarları değiştirir','edit', false, 10);

-- Mevcut roller: eski seviyesinin kapsadığı kutucukların hepsi verilir (kimse yetki kaybetmez)
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key
  from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
 where rp.area in ('users', 'ads', 'general')
on conflict do nothing;

-- ============================================================ 2) Eski işlevlerin yetki satırları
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
  v_u_ap text := $s$core.has_permission('users', 'approve')$s$;
  v_g_ed text := $s$core.has_permission('general', 'edit')$s$;
begin
  -- ---- Üyeler: askı
  perform pg_temp.patch_fn('api.admin_suspend_member(uuid,text,text)', v_u_ap, $s$core.has_action('users.suspend')$s$);
  perform pg_temp.patch_fn('api.admin_release_member(uuid,text)', v_u_ap, $s$core.has_action('users.release')$s$);
  perform pg_temp.patch_fn('api.admin_suspension_note(uuid,text)', v_u_ap, $s$core.has_action('users.suspension.note')$s$);
  -- ---- Üyeler: kurumsal (onay ve ret ayrı kutucuk)
  perform pg_temp.patch_fn('api.admin_decide_corporate(uuid,boolean,text)', v_u_ap,
    $s$core.has_action(case when p_approve then 'users.corporate.approve' else 'users.corporate.reject' end)$s$);
  perform pg_temp.patch_fn('api.admin_suspend_corporate(uuid,text)', v_u_ap, $s$core.has_action('users.corporate.suspend')$s$);
  perform pg_temp.patch_fn('api.admin_reveal_rep_tc(uuid,text)', v_u_ap, $s$core.has_action('users.corporate.reveal_tc')$s$);
  perform pg_temp.patch_fn('api.admin_corporate_files(uuid)', $s$core.has_permission('users', 'view')$s$, $s$core.has_action('users.corporate.files')$s$);

  -- ---- Reklamlar
  perform pg_temp.patch_fn('api.admin_save_ad(uuid,text,text,text,text,timestamp with time zone,timestamp with time zone,boolean,integer,text[])',
    $s$ads._need('edit')$s$, $s$core._need_action('ads.ad.save')$s$);
  perform pg_temp.patch_fn('api.admin_set_ad_active(uuid,boolean)', $s$ads._need('edit')$s$, $s$core._need_action('ads.ad.toggle')$s$);
  perform pg_temp.patch_fn('api.admin_set_ad_slot(text,boolean)', $s$ads._need('edit')$s$, $s$core._need_action('ads.slot.toggle')$s$);

  -- ---- Genel: sözleşmeler ve kısa metinler
  perform pg_temp.patch_fn('api.admin_save_legal_document(text,text,text[],boolean,boolean,integer)', $s$legal._need('edit')$s$, $s$core._need_action('general.legal.document')$s$);
  perform pg_temp.patch_fn('api.admin_publish_legal_version(text,text,text,text)', $s$legal._need('edit')$s$, $s$core._need_action('general.legal.publish')$s$);
  perform pg_temp.patch_fn('api.admin_set_legal_text(text,text)', $s$legal._need('edit')$s$, $s$core._need_action('general.legal.texts')$s$);

  -- ---- Genel: bilgi sayfaları ve alt bilgi
  perform pg_temp.patch_fn('api.admin_save_info_page(text,text,boolean,integer,boolean)', $s$info._need('edit')$s$, $s$core._need_action('general.info.page')$s$);
  perform pg_temp.patch_fn('api.admin_delete_info_page(text)', $s$info._need('edit')$s$, $s$core._need_action('general.info.page')$s$);
  perform pg_temp.patch_fn('api.admin_save_info_section(bigint,text,text,text,integer,boolean)', $s$info._need('edit')$s$, $s$core._need_action('general.info.section')$s$);
  perform pg_temp.patch_fn('api.admin_delete_info_section(bigint)', $s$info._need('edit')$s$, $s$core._need_action('general.info.section')$s$);
  perform pg_temp.patch_fn('api.admin_save_footer_group(text,text,integer,boolean)', $s$info._need('edit')$s$, $s$core._need_action('general.info.footer')$s$);
  perform pg_temp.patch_fn('api.admin_save_footer_link(bigint,text,text,text,text,integer,boolean)', $s$info._need('edit')$s$, $s$core._need_action('general.info.footer')$s$);
  perform pg_temp.patch_fn('api.admin_delete_footer_link(bigint)', $s$info._need('edit')$s$, $s$core._need_action('general.info.footer')$s$);

  -- ---- Genel: bildirim kuyruğu
  perform pg_temp.patch_fn('api.admin_outbox_retry(bigint)', v_g_ed, $s$core.has_action('general.outbox.queue')$s$);
  perform pg_temp.patch_fn('api.admin_outbox_cancel(bigint)', v_g_ed, $s$core.has_action('general.outbox.queue')$s$);
  perform pg_temp.patch_fn('api.admin_outbox_test(text,text)', v_g_ed, $s$core.has_action('general.outbox.test')$s$);
  perform pg_temp.patch_fn('api.admin_outbox(text,text,integer,integer)', v_g_ed, $s$core.has_action_any('general.outbox.queue')$s$);

  -- ---- Genel: çerez
  perform pg_temp.patch_fn('api.admin_set_cookie_colors(jsonb)', v_g_ed, $s$core.has_action('general.cookie.edit')$s$);
  perform pg_temp.patch_fn('api.admin_cookie_ask_again()', v_g_ed, $s$core.has_action('general.cookie.ask_again')$s$);

  -- ---- Genel ayar yazma ve listede "düzenlenebilir" işareti: genel alan ayarları ön ekine göre kutucuğa bağlanır, reklam ayarı reklam kutucuğuna
  perform pg_temp.patch_fn('core.set_setting(text,jsonb)', $s$else core.has_permission(v_row.area, 'edit') end)$s$,
    $s$when v_row.area::text = 'general' then core.has_action(case
            when p_key = 'cookie.version' then 'general.cookie.ask_again'
            when p_key like 'seo.%' then 'general.seo.edit'
            when p_key like 'cookie.%' then 'general.cookie.edit'
            when p_key like 'social.%' then 'general.social.edit'
            when p_key like 'text.%' then 'general.legal.texts'
            when p_key like 'legal.%' then 'general.legal.publish'
            when p_key like 'outbox.%' then 'general.outbox.settings'
            else 'general.settings.edit' end)
       when v_row.area::text = 'ads' then core.has_action('ads.ad.save')
       else core.has_permission(v_row.area, 'edit') end)$s$);
  perform pg_temp.patch_fn('api.admin_list_settings()', $s$else core.has_permission(s.area, 'edit') end)$s$,
    $s$when s.area::text = 'general' then core.has_action(case
            when s.key = 'cookie.version' then 'general.cookie.ask_again'
            when s.key like 'seo.%' then 'general.seo.edit'
            when s.key like 'cookie.%' then 'general.cookie.edit'
            when s.key like 'social.%' then 'general.social.edit'
            when s.key like 'text.%' then 'general.legal.texts'
            when s.key like 'legal.%' then 'general.legal.publish'
            when s.key like 'outbox.%' then 'general.outbox.settings'
            else 'general.settings.edit' end)
       when s.area::text = 'ads' then core.has_action('ads.ad.save')
       else core.has_permission(s.area, 'edit') end)$s$);
end
$patch$;

-- ============================================================ 3) Dosya yükleme / okuma politikaları
-- Politika içinden çağrılan işlev oturum sahibine açık olmalı (core.has_action kapalı olduğundan sarmalayıcı kullanılır).
-- Logo, favicon, menü simgesi, panel logosu: tema kutucuğu (0056/0057); SEO görseli: SEO kutucuğu.
create or replace function core._can_upload_site_asset(p_name text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select case when p_name like 'seo-%' then core.has_action_any('general.seo.edit') else core.has_action_any('settings.theme.edit') end
$$;
revoke all on function core._can_upload_site_asset(text) from public, anon;
grant execute on function core._can_upload_site_asset(text) to authenticated;

create or replace function core._can_upload_ad_image() returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.has_action_any('ads.ad.save')
$$;
revoke all on function core._can_upload_ad_image() from public, anon;
grant execute on function core._can_upload_ad_image() to authenticated;

create or replace function core._can_upload_legal_doc() returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.has_action_any('general.legal.publish')
$$;
revoke all on function core._can_upload_legal_doc() from public, anon;
grant execute on function core._can_upload_legal_doc() to authenticated;

create or replace function core._can_read_corporate_docs() returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.has_action_any('users.corporate.files')
$$;
revoke all on function core._can_read_corporate_docs() from public, anon;
grant execute on function core._can_read_corporate_docs() to authenticated;

drop policy if exists ad_images_insert on storage.objects;
create policy ad_images_insert on storage.objects for insert to authenticated
  with check (
    bucket_id = 'ad-images'
    and core._can_upload_ad_image()
    and name ~ '^ad-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp)$');

drop policy if exists legal_docs_insert on storage.objects;
create policy legal_docs_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'legal-docs' and core._can_upload_legal_doc());

drop policy if exists corporate_docs_select on storage.objects;
create policy corporate_docs_select on storage.objects for select to authenticated
  using (
    bucket_id = 'corporate-docs'
    and ((storage.foldername(name))[1] = auth.uid()::text or core._can_read_corporate_docs()));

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
    coalesce(p_perms, '{}'::jsonb) - 'expertise' - 'dealer' - 'finance' - 'auction' - 'free_listing' - 'settings' - 'users' - 'ads' - 'general');
  delete from core.admin_role_actions where role_id = v_id;
  insert into core.admin_role_actions (role_id, action_key)
    select v_id, x from unnest(coalesce(p_actions, '{}'::text[])) x group by x;
  for v_area in select unnest(array['expertise', 'dealer', 'finance', 'auction', 'free_listing', 'settings', 'users', 'ads', 'general']) loop
    v_has_view := coalesce(p_perms ->> v_area, '') in ('view', 'edit', 'approve');
    if v_area in ('auction', 'free_listing', 'settings', 'users', 'ads', 'general') then
      -- Eylem tabanlı alanlar: seviye hep "Görür"; yazma işlevleri kutucuğa bakar (eksik kalan bir işlev kapalı kalır, açık kalmaz)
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
