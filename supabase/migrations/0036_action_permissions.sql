-- 0036 Düğme düğme yetki (eylem kutucukları) + il bazlı yetki (ekspertiz, vale, bayi)
-- KULLANICI KARARLARI (25 Aralık):
--  * Rol = ne yapabilir (alan + eylem kutucukları). Kişi = hangi illerde (Tüm iller / seçili iller).
--  * Varsayılan: başka illerin ekspertiz taleplerini GÖRÜR, işlemi yalnızca kendi illerinde yapar.
--    Kişi başına "yalnızca kendi illerimi göreyim" seçeneği (view_all_cities = false).
--  * Vale/bayi başvuruları başvurunun iline göre sınırlanır. Şehir yöneticisi adaylarında o ile yetkililer önde.
--  * Şimdilik yalnızca ekspertiz / vale / bayi. Kişiye özel istisna sonra.
-- Yaklaşım: mevcut işlevlerin yetki satırı, işlevin kendi tanımı okunup tek tek DEĞİŞTİRİLİR (her değişiklik
-- beklenen sayıda bulunmazsa migration durur). Eski `has_permission` aynen kalır; rol kaydedilirken alan seviyesi
-- seçilen eylemlerden türetilir (uyumluluk), yazma işlevleri ise artık `core.has_action` ile korunur.

-- ============================================================ 1) Tablolar
create table core.permission_actions (
  key         text primary key,
  area        core.permission_area not null,
  grp         text not null,
  label       text not null,
  min_level   core.permission_level not null,
  city_aware  boolean not null default true,
  sort        int not null default 0,
  is_active   boolean not null default true
);
alter table core.permission_actions enable row level security;
revoke all on core.permission_actions from public, anon, authenticated;

create table core.admin_role_actions (
  role_id    uuid not null references core.admin_roles(id) on delete cascade,
  action_key text not null references core.permission_actions(key) on update cascade,
  primary key (role_id, action_key)
);
alter table core.admin_role_actions enable row level security;
revoke all on core.admin_role_actions from public, anon, authenticated;

alter table core.admin_staff
  add column city_scope text not null default 'all' check (city_scope in ('all', 'selected')),
  add column view_all_cities boolean not null default true;

create table core.admin_staff_cities (
  profile_id uuid not null references core.admin_staff(profile_id) on delete cascade,
  city_id    smallint not null references core.cities(id),
  primary key (profile_id, city_id)
);
alter table core.admin_staff_cities enable row level security;
revoke all on core.admin_staff_cities from public, anon, authenticated;

-- ============================================================ 2) Eylem listesi
insert into core.permission_actions (key, area, grp, label, min_level, city_aware, sort) values
  ('expertise.request.approve',      'expertise', 'Talepler',            'Talebi onaylar',                                      'approve', true, 10),
  ('expertise.request.assign_valet', 'expertise', 'Talepler',            'Vale atar / değiştirir',                              'approve', true, 20),
  ('expertise.request.assign_dealer','expertise', 'Talepler',            'Bayi atar / değiştirir',                              'approve', true, 30),
  ('expertise.request.complete',     'expertise', 'Talepler',            'Talebi tamamlar',                                     'approve', true, 40),
  ('expertise.request.cancel',       'expertise', 'Talepler',            'Talebi iptal eder',                                   'approve', true, 50),
  ('expertise.request.complaint',    'expertise', 'Talepler',            'Şikayeti kapatır',                                    'approve', true, 60),
  ('expertise.request.form_fill',    'expertise', 'Talepler',            'Araç Durum Formu ve sonucu vale/bayi adına işler',    'edit',    true, 70),
  ('expertise.guarantee.received',   'expertise', 'Güvence ve sonuç',    '"Güvence yatırıldı" işaretler',                       'approve', true, 10),
  ('expertise.guarantee.refund_done','expertise', 'Güvence ve sonuç',    '"Güvence iadesi gönderildi" işaretler',               'approve', true, 20),
  ('expertise.guarantee.reveal_iban','expertise', 'Güvence ve sonuç',    'Araç sahibinin iade IBAN''ını görür',                 'approve', true, 30),
  ('expertise.request.settle',       'expertise', 'Güvence ve sonuç',    'Anlaşmazlık / süre dolumu kararı verir',              'approve', true, 40),
  ('expertise.valet.application',    'expertise', 'Vale',                'Vale başvurusunu onaylar/reddeder, hesap açar',       'approve', true, 10),
  ('expertise.valet.manage',         'expertise', 'Vale',                'Vale askıya alır, şifre sıfırlar, IBAN işler',        'approve', true, 20),
  ('dealer.application',             'dealer',    'Bayi ve firma',       'Bayi başvurusunu onaylar/reddeder, hesap açar',       'approve', true, 10),
  ('dealer.manage',                  'dealer',    'Bayi ve firma',       'Bayiyi pasife alır, şifre sıfırlar, IBAN işler',      'approve', true, 20),
  ('dealer.firm_save',               'dealer',    'Bayi ve firma',       'Anlaşmalı firma ekler / düzenler',                    'edit',    true, 30),
  ('expertise.request.message',      'expertise', 'Mesajlaşma',          'Talep mesajlarını yazar (talep eden, vale, bayi)',    'approve', true, 10),
  ('expertise.partner_chat.write',   'expertise', 'Mesajlaşma',          'Vale ve bayilerle genel sohbette yazışır',            'edit',    true, 20),
  ('expertise.city_manager.assign',  'expertise', 'Mesajlaşma',          'Şehir yöneticisi atar',                               'edit',    true, 30),
  ('expertise.settings.package',     'expertise', 'Ekspertiz ayarları',  'Paket ekler/düzenler, paket içeriklerini seçer',      'edit',    false, 10),
  ('expertise.settings.items',       'expertise', 'Ekspertiz ayarları',  'İçerik listesi ve Araç Durum Formu listesini düzenler','edit',   false, 20),
  ('expertise.settings.distance',    'expertise', 'Ekspertiz ayarları',  'Mesafe tablosunu düzenler / yükler',                  'edit',    false, 30),
  ('expertise.settings.general',     'expertise', 'Ekspertiz ayarları',  'Fiyat yöntemi ve diğer ekspertiz ayarlarını değiştirir','edit',  false, 40),
  ('expertise.settings.city_service','expertise', 'Ekspertiz ayarları',  'İlde ekspertizi açar / kapatır',                      'edit',    true, 50);

-- Mevcut rollerin kutucukları: eski alan seviyesi neyi kapsıyorsa hepsi verilir (hiç kimse yetki kaybetmez).
insert into core.admin_role_actions (role_id, action_key)
select rp.role_id, a.key
  from core.admin_role_permissions rp
  join core.permission_actions a on a.area = rp.area and rp.level >= a.min_level
on conflict do nothing;

-- ============================================================ 3) Denetim işlevleri (yalnızca iç kullanım)
create or replace function core._staff_city_ok(p_city smallint) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((
    select s.city_scope = 'all'
        or (p_city is not null and exists (select 1 from core.admin_staff_cities c where c.profile_id = s.profile_id and c.city_id = p_city))
      from core.admin_staff s
     where s.profile_id = auth.uid() and s.status = 'active' and core.is_aal2()), false)
$$;

-- Bu kişinin rolünde bu eylem var mı ve (il gerektiriyorsa) o ilde yetkili mi?
create or replace function core.has_action(p_key text, p_city smallint default null) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.is_super_admin() or (
    exists (select 1 from core.admin_role_actions ra
              join core.permission_actions a on a.key = ra.action_key and a.is_active
             where ra.role_id = core.current_staff_role() and ra.action_key = p_key)
    and (not coalesce((select a.city_aware from core.permission_actions a where a.key = p_key), true)
         or core._staff_city_ok(p_city)))
$$;

-- İl bakmadan: rolde bu eylem var mı (menü, aday listesi için)
create or replace function core.has_action_any(p_key text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select core.is_super_admin() or exists (
    select 1 from core.admin_role_actions ra
      join core.permission_actions a on a.key = ra.action_key and a.is_active
     where ra.role_id = core.current_staff_role() and ra.action_key = p_key)
$$;

-- Bu ilin kayıtlarını görebilir mi? (varsayılan herkes görür; kişi "yalnızca kendi illerim" ise sınırlanır)
create or replace function core.can_view_city(p_city smallint) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select case
    when p_city is null then true
    when core.is_super_admin() then true
    else coalesce((
      select s.city_scope = 'all' or s.view_all_cities
          or exists (select 1 from core.admin_staff_cities c where c.profile_id = s.profile_id and c.city_id = p_city)
        from core.admin_staff s
       where s.profile_id = auth.uid() and s.status = 'active' and core.is_aal2()), false)
  end
$$;

-- Kayıttan ile ulaşan yardımcılar
create or replace function expertise._req_city(p_id uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select car_city_id from expertise.requests where id = p_id $$;
create or replace function expertise._complaint_city(p_id uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select r.car_city_id from expertise.complaints c join expertise.requests r on r.id = c.request_id where c.id = p_id $$;
create or replace function expertise._valet_city(p_user uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select city_id from expertise.valets where user_id = p_user $$;
create or replace function expertise._dealer_city(p_id uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select city_id from expertise.dealers where id = p_id $$;
create or replace function expertise._partner_city_any(p_user uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select coalesce((select city_id from expertise.valets where user_id = p_user),
                  (select city_id from expertise.dealers where user_id = p_user)) $$;
create or replace function expertise._valet_app_city(p_id uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select city_id from expertise.valet_applications where id = p_id $$;
create or replace function expertise._dealer_app_city(p_id uuid) returns smallint
language sql stable security definer set search_path = expertise, pg_temp as $$
  select city_id from expertise.dealer_applications where id = p_id $$;
create or replace function core.can_view_request(p_id uuid) returns boolean
language sql stable security definer set search_path = core, expertise, pg_temp as $$
  select core.can_view_city(expertise._req_city(p_id)) $$;

revoke execute on function core._staff_city_ok(smallint), core.has_action(text, smallint), core.has_action_any(text),
  core.can_view_city(smallint), core.can_view_request(uuid),
  expertise._req_city(uuid), expertise._complaint_city(uuid), expertise._valet_city(uuid), expertise._dealer_city(uuid),
  expertise._partner_city_any(uuid), expertise._valet_app_city(uuid), expertise._dealer_app_city(uuid)
  from public, anon, authenticated;

-- ============================================================ 4) Mevcut işlevlerin yetki satırlarını değiştir
-- Geçici yardımcı: işlevin tanımını okur, metni değiştirir, beklenen sayıda bulunmazsa durur.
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

create or replace function pg_temp.patch_re(p_sig text, p_pattern text, p_repl text, p_count int) returns void
language plpgsql as $f$
declare v_def text; v_cnt int;
begin
  v_def := pg_get_functiondef(p_sig::regprocedure);
  select count(*) into v_cnt from regexp_matches(v_def, p_pattern, 'g');
  if v_cnt <> p_count then
    raise exception 'Yama başarısız: % içinde desen % kez bulundu, % bekleniyordu', p_sig, v_cnt, p_count;
  end if;
  execute regexp_replace(v_def, p_pattern, p_repl, 'g');
end $f$;

do $patch$
declare
  v_ap text := $s$core.has_permission('expertise', 'approve')$s$;
  v_ed text := $s$core.has_permission('expertise', 'edit')$s$;
  v_vw text := $s$core.has_permission('expertise', 'view')$s$;
  v_dap text := $s$core.has_permission('dealer', 'approve')$s$;
  v_dvw text := $s$core.has_permission('dealer', 'view')$s$;
  v_listpat text := '\(p_city is null or ([a-z]+\.[a-z_]+) = p_city\)';
  v_listrep text := '(p_city is null or \1 = p_city) and core.can_view_city(\1)';
begin
  -- ---- Talep işlemleri (il = aracın ili)
  perform pg_temp.patch_fn('api.admin_approve_expertise_request(uuid)', v_ap, $s$core.has_action('expertise.request.approve', expertise._req_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_assign_valet(uuid,uuid)', v_ap, $s$core.has_action('expertise.request.assign_valet', expertise._req_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_assign_dealer(uuid,uuid,text)', v_ap, $s$core.has_action('expertise.request.assign_dealer', expertise._req_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_complete_expertise_request(uuid)', v_ap, $s$core.has_action('expertise.request.complete', expertise._req_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_cancel_expertise_request(uuid,text,boolean)', v_ap, $s$core.has_action('expertise.request.cancel', expertise._req_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_close_complaint(uuid,text)', v_ap, $s$core.has_action('expertise.request.complaint', expertise._complaint_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_settle_expertise(uuid,text,text)', v_ap, $s$core.has_action('expertise.request.settle', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.admin_set_guarantee_received(uuid,boolean,text)', v_ap, $s$core.has_action('expertise.guarantee.received', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.admin_guarantee_refund_done(uuid,text)', v_ap, $s$core.has_action('expertise.guarantee.refund_done', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.admin_reveal_guarantee_iban(uuid,text)', v_ap, $s$core.has_action('expertise.guarantee.reveal_iban', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.send_expertise_message(uuid,text,text)', v_ap, $s$core.has_action('expertise.request.message', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.save_request_form(uuid,jsonb,text)', 'v_admin := ' || v_ed, $s$v_admin := core.has_action('expertise.request.form_fill', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('api.submit_expertise_result(uuid,boolean,jsonb,text)', 'v_admin := ' || v_ed, $s$v_admin := core.has_action('expertise.request.form_fill', expertise._req_city(p_request))$s$);
  perform pg_temp.patch_fn('expertise._can_upload_form(text)', v_ed, $s$core.has_action('expertise.request.form_fill', r.car_city_id)$s$);

  -- ---- Vale / bayi başvuru ve hesap işlemleri
  perform pg_temp.patch_fn('api.admin_activate_valet(uuid,text,text,text)', v_ap, $s$core.has_action('expertise.valet.application', expertise._valet_app_city(p_application))$s$);
  perform pg_temp.patch_fn('api.admin_decide_valet_application(uuid,boolean,text)', v_ap, $s$core.has_action('expertise.valet.application', expertise._valet_app_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_activate_dealer(uuid,text,text,text)', v_dap, $s$core.has_action('dealer.application', expertise._dealer_app_city(p_application))$s$);
  perform pg_temp.patch_fn('api.admin_decide_dealer_application(uuid,boolean,text)', v_dap, $s$core.has_action('dealer.application', expertise._dealer_app_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_set_valet_status(uuid,text)', v_ap, $s$core.has_action('expertise.valet.manage', expertise._valet_city(p_user))$s$);
  perform pg_temp.patch_fn('api.admin_set_dealer_active(uuid,boolean)', v_dap, $s$core.has_action('dealer.manage', expertise._dealer_city(p_id))$s$);
  perform pg_temp.patch_fn('api.admin_reset_partner_password(uuid,text)',
    $s$core.has_permission(case when l.kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'approve')$s$,
    $s$core.has_action(case when l.kind = 'dealer' then 'dealer.manage' else 'expertise.valet.manage' end, expertise._partner_city_any(p_user))$s$);
  perform pg_temp.patch_fn('api.admin_reveal_partner_iban(text,uuid,text)',
    $s$core.has_permission(case when p_kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'approve')$s$,
    $s$core.has_action(case when p_kind = 'dealer' then 'dealer.manage' else 'expertise.valet.manage' end, case when p_kind = 'dealer' then expertise._dealer_city(p_id) else expertise._valet_city(p_id) end)$s$);
  perform pg_temp.patch_fn('api.admin_set_partner_iban(text,uuid,text)',
    $s$core.has_permission(case when p_kind = 'dealer' then 'dealer' else 'expertise' end::core.permission_area, 'edit')$s$,
    $s$core.has_action(case when p_kind = 'dealer' then 'dealer.manage' else 'expertise.valet.manage' end, case when p_kind = 'dealer' then expertise._dealer_city(p_id) else expertise._valet_city(p_id) end)$s$);
  perform pg_temp.patch_fn('api.admin_save_dealer(uuid,text,text,smallint,integer,text,text,text,boolean)', $s$core.has_permission('dealer', 'edit')$s$,
    $s$(core.has_action('dealer.firm_save', p_city) and (p_id is null or core.has_action('dealer.firm_save', expertise._dealer_city(p_id))))$s$);

  -- ---- Mesajlaşma
  perform pg_temp.patch_fn('api.admin_partner_send(uuid,text)', 'expertise._can_chat_staff(true)',
    $s$(expertise._can_chat_staff(true) and core.has_action('expertise.partner_chat.write', expertise._partner_city_any(p_partner)))$s$);
  perform pg_temp.patch_fn('api.admin_set_city_manager(smallint,uuid,text,boolean)', 'expertise._can_chat_staff(true)',
    $s$core.has_action('expertise.city_manager.assign', p_city)$s$);
  perform pg_temp.patch_fn('api.admin_manager_candidates()', 'expertise._can_chat_staff(true)',
    $s$core.has_action_any('expertise.city_manager.assign')$s$);
  perform pg_temp.patch_fn('api.admin_partner_messages(uuid,bigint)', 'expertise._can_chat_staff(false)',
    $s$(expertise._can_chat_staff(false) and core.can_view_city(expertise._partner_city_any(p_partner)))$s$);
  perform pg_temp.patch_fn('api.admin_partner_threads(text,text,text,integer,integer)', 'where (p_kind is null or a.kind = p_kind)',
    'where core.can_view_city(a.city_id) and (p_kind is null or a.kind = p_kind)');

  -- ---- Ekspertiz ayarları (il gerektirmeyenler: yalnızca rolde kutucuk)
  perform pg_temp.patch_fn('api.admin_save_expertise_package(uuid,text,text,numeric,boolean,integer,boolean)', v_ed, $s$core.has_action('expertise.settings.package')$s$);
  perform pg_temp.patch_fn('api.admin_set_package_items(uuid,uuid[])', v_ed, $s$core.has_action('expertise.settings.package')$s$);
  perform pg_temp.patch_fn('api.admin_save_expertise_item(uuid,uuid,text,integer,boolean)', v_ed, $s$core.has_action('expertise.settings.items')$s$);
  perform pg_temp.patch_fn('api.admin_save_expertise_item_group(uuid,text,integer,boolean)', v_ed, $s$core.has_action('expertise.settings.items')$s$);
  perform pg_temp.patch_fn('api.admin_save_form_group(uuid,text,integer,boolean)', v_ed, $s$core.has_action('expertise.settings.items')$s$);
  perform pg_temp.patch_fn('api.admin_save_form_item(uuid,uuid,text,integer,boolean)', v_ed, $s$core.has_action('expertise.settings.items')$s$);
  perform pg_temp.patch_fn('api.admin_set_distance(smallint,smallint,integer)', v_ed, $s$core.has_action('expertise.settings.distance')$s$);
  perform pg_temp.patch_fn('api.admin_import_distances(jsonb)', v_ed, $s$core.has_action('expertise.settings.distance')$s$);
  perform pg_temp.patch_fn('core.set_city_service(smallint,text,boolean)', v_ed, $s$core.has_action('expertise.settings.city_service', p_city)$s$);
  -- genel ayar yazma ve listede "düzenlenebilir" işareti: ekspertiz/bayi alanındaki ayarlar eylem kutucuğuna bağlanır
  perform pg_temp.patch_fn('core.set_setting(text,jsonb)', $s$core.has_permission(v_row.area, 'edit')$s$,
    $s$(case when v_row.area::text in ('expertise', 'dealer') then core.has_action('expertise.settings.general') else core.has_permission(v_row.area, 'edit') end)$s$);
  perform pg_temp.patch_fn('api.admin_list_settings()', $s$core.has_permission(s.area, 'edit') and s.key not like$s$,
    $s$(case when s.area::text in ('expertise', 'dealer') then core.has_action('expertise.settings.general') else core.has_permission(s.area, 'edit') end) and s.key not like$s$);

  -- ---- Görme kısıtı (kişi "yalnızca kendi illerim" ise): listeler
  perform pg_temp.patch_re('api.admin_expertise_board(text,smallint,text,integer,integer)', v_listpat, v_listrep, 2);
  perform pg_temp.patch_re('api.admin_list_expertise_requests(text,smallint,integer,integer)', v_listpat, v_listrep, 1);
  perform pg_temp.patch_re('api.admin_list_valets(text,text,smallint,integer,integer,integer)', v_listpat, v_listrep, 2);
  perform pg_temp.patch_re('api.admin_list_dealers(text,text,boolean,smallint,integer,integer)', v_listpat, v_listrep, 2);
  perform pg_temp.patch_re('api.admin_list_valet_applications(text,smallint,text,integer,integer)', v_listpat, v_listrep, 2);
  perform pg_temp.patch_re('api.admin_list_dealer_applications(text,smallint,text,integer,integer)', v_listpat, v_listrep, 2);
  perform pg_temp.patch_re('api.admin_valet_stats(date,smallint,integer)', v_listpat, v_listrep, 1);

  -- ---- Görme kısıtı: tek kayıt okumaları
  perform pg_temp.patch_fn('expertise._admin_get_request_base(uuid)', v_vw, '(' || v_vw || ' and core.can_view_request(p_id))');
  perform pg_temp.patch_fn('api.admin_expertise_timeline(uuid)', v_vw, '(' || v_vw || ' and core.can_view_request(p_id))');
  perform pg_temp.patch_fn('api.admin_expertise_result(uuid)', v_vw, '(' || v_vw || ' and core.can_view_request(p_request))');
  perform pg_temp.patch_fn('api.admin_suggest_valets(uuid)', v_vw, '(' || v_vw || ' and core.can_view_request(p_id))');
  perform pg_temp.patch_fn('api.admin_suggest_dealers(uuid)', v_vw, '(' || v_vw || ' and core.can_view_request(p_id))');
  perform pg_temp.patch_fn('api.admin_guarantees(uuid[])', v_vw,
    '(' || v_vw || ' and not exists (select 1 from unnest(p_ids) z where not core.can_view_request(z)))');
  perform pg_temp.patch_fn('api.admin_valet_jobs(uuid,integer,integer)', v_vw, '(' || v_vw || ' and core.can_view_city(expertise._valet_city(p_user)))');
  perform pg_temp.patch_fn('api.admin_dealer_jobs(uuid,integer,integer)', v_dvw, '(' || v_dvw || ' and core.can_view_city(expertise._dealer_city(p_dealer)))');
  perform pg_temp.patch_fn('api.admin_application_files(text,uuid)', v_dvw, '(' || v_dvw || ' and core.can_view_city(expertise._dealer_app_city(p_id)))');
  perform pg_temp.patch_fn('api.admin_application_files(text,uuid)', v_vw, '(' || v_vw || ' and core.can_view_city(expertise._valet_app_city(p_id)))');
  perform pg_temp.patch_fn('expertise._msg_role(uuid,uuid)', v_vw, '(' || v_vw || ' and core.can_view_city(r.car_city_id))');
  perform pg_temp.patch_fn('api.get_request_form(uuid)', v_vw, '(' || v_vw || ' and core.can_view_city(r.car_city_id))', 2);
  perform pg_temp.patch_fn('expertise._can_read_form(text)', 'return ' || v_vw || ';', 'return ' || v_vw || ' and core.can_view_city(r.car_city_id);');
  perform pg_temp.patch_fn('expertise._can_read_report(text)', 'return ' || v_vw || ';', 'return ' || v_vw || ' and core.can_view_city(r.car_city_id);');
end
$patch$;

-- ============================================================ 5) Kimlik ve rol/personel arayüz işlevleri
create or replace function api.admin_me() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare s core.admin_staff; r core.admin_roles; v_aal text := coalesce(auth.jwt() ->> 'aal', 'aal1'); v_perms jsonb := '{}'::jsonb;
        v_actions jsonb := '[]'::jsonb; v_cities jsonb := '[]'::jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('is_staff', false); end if;
  select * into s from core.admin_staff where profile_id = auth.uid() and status = 'active';
  if not found then return jsonb_build_object('is_staff', false); end if;
  select * into r from core.admin_roles where id = s.role_id;
  if v_aal = 'aal2' and not r.is_super then
    select coalesce(jsonb_object_agg(rp.area::text, rp.level::text), '{}'::jsonb) into v_perms
      from core.admin_role_permissions rp where rp.role_id = s.role_id;
    select coalesce(jsonb_agg(ra.action_key order by ra.action_key), '[]'::jsonb) into v_actions
      from core.admin_role_actions ra join core.permission_actions a on a.key = ra.action_key and a.is_active where ra.role_id = s.role_id;
    select coalesce(jsonb_agg(c.city_id order by c.city_id), '[]'::jsonb) into v_cities from core.admin_staff_cities c where c.profile_id = s.profile_id;
  end if;
  return jsonb_build_object(
    'is_staff', true, 'aal', v_aal, 'username', s.username, 'title', s.title,
    'full_name', (select full_name from core.profiles where id = s.profile_id),
    'role_name', r.name, 'is_super', r.is_super and v_aal = 'aal2',
    'must_change_password', s.must_change_password, 'permissions', v_perms,
    'actions', v_actions, 'city_scope', s.city_scope, 'cities', v_cities, 'view_all_cities', s.view_all_cities);
end $$;

create or replace function api.admin_list_roles() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'name', r.name, 'description', r.description, 'is_super', r.is_super,
      'staff_count', (select count(*) from core.admin_staff s where s.role_id = r.id),
      'permissions', coalesce((select jsonb_object_agg(rp.area::text, rp.level::text) from core.admin_role_permissions rp where rp.role_id = r.id), '{}'::jsonb),
      'actions', coalesce((select jsonb_agg(ra.action_key order by ra.action_key) from core.admin_role_actions ra where ra.role_id = r.id), '[]'::jsonb))
      order by r.is_super desc, r.name) from core.admin_roles r), '[]'::jsonb);
end $$;

create or replace function api.admin_list_staff() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'profile_id', s.profile_id, 'username', s.username, 'title', s.title, 'full_name', p.full_name,
      'role_id', s.role_id, 'role_name', r.name, 'is_super', r.is_super, 'status', s.status,
      'must_change_password', s.must_change_password, 'last_login_at', s.last_login_at, 'created_at', s.created_at,
      'city_scope', s.city_scope, 'view_all_cities', s.view_all_cities,
      'cities', coalesce((select jsonb_agg(jsonb_build_object('id', c.city_id, 'name', ci.name) order by ci.name)
                            from core.admin_staff_cities c join core.cities ci on ci.id = c.city_id where c.profile_id = s.profile_id), '[]'::jsonb))
      order by r.is_super desc, s.username)
    from core.admin_staff s join core.profiles p on p.id = s.profile_id join core.admin_roles r on r.id = s.role_id), '[]'::jsonb);
end $$;

create or replace function api.admin_permission_catalog() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('key', a.key, 'area', a.area, 'group', a.grp, 'label', a.label,
            'min_level', a.min_level, 'city_aware', a.city_aware) order by a.area, a.grp, a.sort, a.key)
          from core.permission_actions a where a.is_active), '[]'::jsonb);
end $$;

-- Rolü kaydet: ad, açıklama, diğer alanların seviyeleri + ekspertiz/bayi alanlarının eylem kutucukları.
-- p_perms içinde expertise/dealer için yalnızca 'view' ("Görür") anlamlıdır; seviye seçilen eylemlerden türetilir.
create or replace function api.admin_save_role_v2(p_id uuid, p_name text, p_description text, p_perms jsonb, p_actions text[]) returns uuid
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id uuid; v_area text; v_lvl core.permission_level; v_has_view boolean; v_bad text;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select string_agg(x, ', ') into v_bad from unnest(coalesce(p_actions, '{}'::text[])) x
   where x not in (select key from core.permission_actions where is_active);
  if v_bad is not null then
    raise exception 'Geçersiz eylem: %', v_bad using errcode = 'invalid_parameter_value';
  end if;
  -- diğer alanlar: mevcut kaydetme işlevi (expertise/dealer alanlarını dışarıda bırakır)
  v_id := api.admin_save_role(p_id, p_name, p_description, coalesce(p_perms, '{}'::jsonb) - 'expertise' - 'dealer');
  delete from core.admin_role_actions where role_id = v_id;
  insert into core.admin_role_actions (role_id, action_key)
    select v_id, x from unnest(coalesce(p_actions, '{}'::text[])) x group by x;
  for v_area in select unnest(array['expertise', 'dealer']) loop
    v_has_view := coalesce(p_perms ->> v_area, '') in ('view', 'edit', 'approve');
    select max(a.min_level) into v_lvl from core.permission_actions a
      join core.admin_role_actions ra on ra.action_key = a.key and ra.role_id = v_id where a.area::text = v_area;
    if v_lvl is null and v_has_view then v_lvl := 'view'; end if;
    if v_lvl is not null then
      insert into core.admin_role_permissions (role_id, area, level) values (v_id, v_area::core.permission_area, v_lvl)
        on conflict (role_id, area) do update set level = excluded.level;
    end if;
  end loop;
  perform core.write_audit('role.actions', 'admin_roles', v_id::text, null, jsonb_build_object('actions', to_jsonb(p_actions), 'permissions', p_perms));
  return v_id;
end $$;

-- Kişinin il yetkisi
create or replace function api.admin_set_staff_scope(p_staff uuid, p_scope text, p_cities smallint[], p_view_all boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_old jsonb;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from core.admin_staff where profile_id = p_staff) then
    raise exception 'Personel bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_scope not in ('all', 'selected') then
    raise exception 'İl kapsamı all ya da selected olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_scope = 'selected' and coalesce(cardinality(p_cities), 0) = 0 then
    raise exception 'En az bir il seçmelisin' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from unnest(coalesce(p_cities, '{}'::smallint[])) c where not exists (select 1 from core.cities x where x.id = c)) then
    raise exception 'Geçersiz il' using errcode = 'invalid_parameter_value';
  end if;
  select jsonb_build_object('scope', s.city_scope, 'view_all', s.view_all_cities,
           'cities', coalesce((select jsonb_agg(c.city_id) from core.admin_staff_cities c where c.profile_id = s.profile_id), '[]'::jsonb))
    into v_old from core.admin_staff s where s.profile_id = p_staff;
  update core.admin_staff set city_scope = p_scope, view_all_cities = coalesce(p_view_all, true) where profile_id = p_staff;
  delete from core.admin_staff_cities where profile_id = p_staff;
  if p_scope = 'selected' then
    insert into core.admin_staff_cities (profile_id, city_id) select p_staff, c from unnest(p_cities) c group by c;
  end if;
  perform core.write_audit('staff.scope', 'admin_staff', p_staff::text, v_old,
    jsonb_build_object('scope', p_scope, 'view_all', coalesce(p_view_all, true), 'cities', to_jsonb(p_cities)));
end $$;

-- Süper yönetici için "bu kişi ne yapabilir" özeti
create or replace function api.admin_effective_permissions(p_staff uuid) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare s core.admin_staff; r core.admin_roles;
begin
  if not core.is_super_admin() then
    raise exception 'Bu işlem için süper yönetici olmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into s from core.admin_staff where profile_id = p_staff;
  if not found then raise exception 'Personel bulunamadı' using errcode = 'no_data_found'; end if;
  select * into r from core.admin_roles where id = s.role_id;
  return jsonb_build_object(
    'username', s.username, 'status', s.status, 'role_name', r.name, 'is_super', r.is_super,
    'city_scope', s.city_scope, 'view_all_cities', s.view_all_cities,
    'cities', coalesce((select jsonb_agg(ci.name order by ci.name) from core.admin_staff_cities c join core.cities ci on ci.id = c.city_id
                         where c.profile_id = s.profile_id), '[]'::jsonb),
    'areas', coalesce((select jsonb_object_agg(rp.area::text, rp.level::text) from core.admin_role_permissions rp where rp.role_id = s.role_id), '{}'::jsonb),
    'actions', case when r.is_super
      then coalesce((select jsonb_agg(jsonb_build_object('key', a.key, 'group', a.grp, 'label', a.label, 'city_aware', a.city_aware) order by a.area, a.grp, a.sort)
                       from core.permission_actions a where a.is_active), '[]'::jsonb)
      else coalesce((select jsonb_agg(jsonb_build_object('key', a.key, 'group', a.grp, 'label', a.label, 'city_aware', a.city_aware) order by a.area, a.grp, a.sort)
                       from core.admin_role_actions ra join core.permission_actions a on a.key = ra.action_key and a.is_active
                      where ra.role_id = s.role_id), '[]'::jsonb) end);
end $$;

-- Şehir yöneticisi adayları: o ilde yetkili ve vale/bayi mesajı yazabilenler önde
create or replace function api.admin_manager_candidates_for(p_city smallint) returns jsonb
language plpgsql stable security definer set search_path = core, expertise, pg_temp as $$
begin
  if not core.has_action_any('expertise.city_manager.assign') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', t.profile_id, 'name', t.name, 'username', t.username, 'title', t.title, 'phone', t.phone,
                     'recommended', t.rec) order by t.rec desc, t.name)
      from (
        select s.profile_id, coalesce(p.full_name, s.username) as name, s.username, s.title, p.phone,
               (not r.is_super
                and exists (select 1 from core.admin_role_actions ra where ra.role_id = s.role_id and ra.action_key = 'expertise.partner_chat.write')
                and (s.city_scope = 'all' or exists (select 1 from core.admin_staff_cities c where c.profile_id = s.profile_id and c.city_id = p_city))) as rec
          from core.admin_staff s
          join core.profiles p on p.id = s.profile_id
          join core.admin_roles r on r.id = s.role_id
         where s.status = 'active') t), '[]'::jsonb);
end $$;

revoke execute on function api.admin_me(), api.admin_list_roles(), api.admin_list_staff(), api.admin_permission_catalog(),
  api.admin_save_role_v2(uuid, text, text, jsonb, text[]), api.admin_set_staff_scope(uuid, text, smallint[], boolean),
  api.admin_effective_permissions(uuid), api.admin_manager_candidates_for(smallint) from public, anon;
grant execute on function api.admin_me(), api.admin_list_roles(), api.admin_list_staff(), api.admin_permission_catalog(),
  api.admin_save_role_v2(uuid, text, text, jsonb, text[]), api.admin_set_staff_scope(uuid, text, smallint[], boolean),
  api.admin_effective_permissions(uuid), api.admin_manager_candidates_for(smallint) to authenticated;
