-- 0057 Giriş ekranı logosu (yönetim paneli ve iş ortakları paneli)
-- KULLANICI İSTEĞİ (27 Aralık): yönetim paneli ve iş ortakları paneli giriş ekranlarının üstünde arabamabak logosu görünsün;
-- logo, sitenin logosundan AYRI olarak Görünüm ve logo ekranından yüklensin. Yazılar kalır.
-- Giriş ekranı oturum açılmadan görüldüğü için ayar herkese açık okunur (api.get_theme zaten anon'a açık).
-- Tablo ve mevcut veriye dokunmaz: yeni ayar satırı, 2 işlevde küçük değişiklik, yükleme politikasına ad kalıbı.

create or replace function core._theme_defaults() returns jsonb
language sql immutable set search_path = pg_temp as $$
  select jsonb_build_object(
    'header_bg',       '#FFFFFF',
    'header_text',     '#111111',
    'navy',            '#14295A',
    'live_btn',        '#2F4B8F',
    'accent',          '#FFE600',
    'hero_bg',         '#FFF7CF',
    'table_head',      '#DCE3F1',
    'table_head_text', '#14295A',
    'page_bg',         '#F7F7F5',
    'footer_bg',       '#111111',
    'timer_glow',      '#FFE600',
    'live_color',      '#16A34A',
    'start_color',     '#2F5D9B',
    'logo_url',        '',
    'favicon_url',     '',          -- sekme simgesi adresi
    'footer_icon_url', '',          -- üst menüde "Ekspertiz yaptır" önündeki küçük simge
    'panel_logo_url',  ''           -- yönetim paneli ve iş ortakları paneli giriş ekranı logosu
  )
$$;

insert into core.settings (key, value, value_type, area, is_public, description)
values ('theme.panel_logo_url', to_jsonb(''::text), 'text', 'settings', true, 'Görünüm ayarı: panel_logo_url')
on conflict (key) do nothing;

-- admin_set_theme: yeni adres de logo ile aynı kuralla denetlenir (https:// ya da tek /). Mevcut tanım okunup yamalanır.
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

select pg_temp.patch_fn('api.admin_set_theme(jsonb)',
  $s$if k in ('logo_url', 'favicon_url', 'footer_icon_url') then$s$,
  $s$if k in ('logo_url', 'favicon_url', 'footer_icon_url', 'panel_logo_url') then$s$);
select pg_temp.patch_fn('api.admin_set_theme(jsonb)',
  $s$when 'footer_icon_url' then 'Alt bilgi simgesi adresi' else$s$,
  $s$when 'footer_icon_url' then 'Alt bilgi simgesi adresi' when 'panel_logo_url' then 'Panel logosu adresi' else$s$);

-- DÜZELTME (0056'dan kalan): tema ayarları core.set_setting üzerinden yazılır; 0056 ayarlar alanındaki her ayarı
-- "genel ayarlar" kutucuğuna bağlamıştı, bu yüzden yalnızca "Görünümü değiştirir" kutucuğu olan kişi tema kaydedemiyordu
-- (süper yönetici etkilenmiyordu). theme.* ayarları artık "Görünümü değiştirir" kutucuğuna bağlı.
select pg_temp.patch_fn('core.set_setting(text,jsonb)',
  $s$when v_row.area::text = 'settings' then core.has_action('settings.general.edit')$s$,
  $s$when p_key like 'theme.%' then core.has_action('settings.theme.edit')
       when v_row.area::text = 'settings' then core.has_action('settings.general.edit')$s$);

-- Yükleme politikası: ad kalıbına 'panel' eklenir (yetki aynı: tema kutucuğu, SEO görseli hariç)
drop policy if exists site_assets_insert on storage.objects;
create policy site_assets_insert on storage.objects for insert to authenticated
  with check (
    bucket_id = 'site-assets'
    and name ~ '^(logo|favicon|footer|panel|seo)-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp|ico)$'
    and core._can_upload_site_asset(name));
