-- 0041 Görünüm ve logo ekranı için: favicon ayarı, logo/favicon dosya kovası, varsayılanları okuma
-- Tablo ve mevcut veriye dokunmaz; yalnızca yeni ayar satırı, yeni kova ve işlev değişiklikleri.

-- ---------- Varsayılanlara favicon eklenir (boşsa tarayıcı varsayılanı kullanılır) ----------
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
    'favicon_url',     ''           -- sekme simgesi adresi
  )
$$;

insert into core.settings (key, value, value_type, area, is_public, description)
values ('theme.favicon_url', to_jsonb(''::text), 'text', 'settings', true, 'Görünüm ayarı: favicon_url')
on conflict (key) do nothing;

-- ---------- Toplu kaydetme: logo ve favicon adresi aynı kuralla denetlenir ----------
create or replace function api.admin_set_theme(p_values jsonb) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  v_cur jsonb;
  v_new jsonb := '{}'::jsonb;
  v_merged jsonb;
  k text;
  v jsonb;
  s text;
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Görünüm ayarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p_values is null or jsonb_typeof(p_values) <> 'object' or p_values = '{}'::jsonb then
    raise exception 'Değiştirilecek ayar gönderilmedi' using errcode = 'invalid_parameter_value';
  end if;
  v_cur := core._theme();

  for k, v in select * from jsonb_each(p_values) loop
    if not core._theme_defaults() ? k then
      raise exception 'Bilinmeyen görünüm ayarı: %', k using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_typeof(v) <> 'string' then
      raise exception 'Görünüm ayarı metin olmalı: %', k using errcode = 'invalid_parameter_value';
    end if;
    s := trim(v #>> '{}');
    if k in ('logo_url', 'favicon_url') then
      if s <> '' and (length(s) > 500 or position(chr(92) in s) > 0
                      or s !~ '^(https://[^[:space:]"''<>]+|/([^/[:space:]"''<>][^[:space:]"''<>]*)?)$') then
        raise exception '% geçersiz (https:// ile ya da tek / ile başlamalı)',
          case k when 'logo_url' then 'Logo adresi' else 'Favicon adresi' end using errcode = 'invalid_parameter_value';
      end if;
    else
      if s !~ '^#[0-9A-Fa-f]{6}$' then
        raise exception 'Renk geçersiz (% için #RRGGBB biçimi gerekir)', k using errcode = 'invalid_parameter_value';
      end if;
      s := upper(s);
    end if;
    v_new := v_new || jsonb_build_object(k, s);
  end loop;

  v_merged := v_cur || v_new;
  perform core._theme_check(v_merged);

  for k, v in select * from jsonb_each(v_new) loop
    if v_cur -> k is distinct from v then
      perform core.set_setting('theme.' || k, v);
    end if;
  end loop;
  return core._theme();
end $$;

-- ---------- Varsayılan değerleri okuma (ekranda "bunu varsayılana döndür" ve önizleme için) ----------
create or replace function api.admin_theme_defaults() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('settings', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return core._theme_defaults();
end $$;

-- ---------- Logo ve favicon dosyaları (herkese açık okunur; yalnızca yetkili yönetici yükler) ----------
-- SVG kabul edilmez (içine kod gömülebilir). Dosya adı: logo-<zaman>-<rastgele>.<uzantı> ya da favicon-...
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('site-assets', 'site-assets', true, 2097152,
        array['image/png', 'image/jpeg', 'image/webp', 'image/x-icon', 'image/vnd.microsoft.icon'])
on conflict (id) do nothing;

create policy site_assets_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'site-assets'
              and core.has_permission('settings', 'edit')
              and name ~ '^(logo|favicon)-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp|ico)$');

-- ---------- Erişim ----------
revoke all on function api.admin_theme_defaults() from public, anon, authenticated;
grant execute on function api.admin_theme_defaults() to authenticated;
revoke all on function api.admin_set_theme(jsonb) from public, anon;
grant execute on function api.admin_set_theme(jsonb) to authenticated;
