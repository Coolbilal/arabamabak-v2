-- 0010 Görünüm (tema) ayarları
-- Sitenin renkleri ve logosu admin panelinden bölüm bölüm değiştirilir.
-- Değerler core.settings içinde (geçmişi tutulur, denetim kaydına yazılır).
-- Okunabilirlik koruması: yazı ile zemin rengi okunmaz hale getirilemez (sunucuda denetlenir).

-- ---------- Varsayılan değerler (tek yerde) ----------
create or replace function core._theme_defaults() returns jsonb
language sql immutable set search_path = pg_temp as $$
  select jsonb_build_object(
    'header_bg',       '#FFFFFF',   -- üst menü zemini
    'header_text',     '#111111',   -- üst menü yazısı
    'navy',            '#14295A',   -- menü altı çizgi, menü düğmeleri, seçili görünüm düğmesi
    'live_btn',        '#2F4B8F',   -- "Masaya otur" düğmesi
    'accent',          '#FFE600',   -- vurgu (logo sarısı): ana düğmeler, çizgiler
    'hero_bg',         '#FFF7CF',   -- Premium Vitrin zemini
    'table_head',      '#DCE3F1',   -- tablo başlık zemini
    'table_head_text', '#14295A',   -- tablo başlık yazısı
    'page_bg',         '#F7F7F5',   -- sayfa zemini
    'footer_bg',       '#111111',   -- alt bilgi zemini
    'timer_glow',      '#FFE600',   -- kronometre ışığı
    'live_color',      '#16A34A',   -- canlı teklif (yeşil)
    'start_color',     '#2F5D9B',   -- açık artırma başlangıç saati (mavi)
    'logo_url',        ''           -- logo adresi (boşsa yazı logosu)
  )
$$;

insert into core.settings (key, value, value_type, area, is_public, description)
select 'theme.' || d.key, to_jsonb(d.value), 'text', 'settings', true,
       'Görünüm ayarı: ' || d.key
  from jsonb_each_text(core._theme_defaults()) d;

-- ---------- Yardımcılar (istemciye kapalı) ----------
-- Renk parlaklığı (WCAG)
create or replace function core._hex_luminance(p_hex text) returns numeric
language sql immutable set search_path = pg_temp as $$
  select sum(
    (case when v <= 0.03928 then v / 12.92 else power((v + 0.055) / 1.055, 2.4) end)
    * (array[0.2126, 0.7152, 0.0722])[i + 1])
  from (select i, get_byte(decode(substr(p_hex, 2), 'hex'), i) / 255.0 as v from generate_series(0, 2) i) c
$$;

-- İki renk arasındaki karşıtlık oranı (1 ile 21 arası; yazı için en az 4.5 aranır)
create or replace function core._contrast(p_a text, p_b text) returns numeric
language sql immutable set search_path = core, pg_temp as $$
  select (greatest(core._hex_luminance(p_a), core._hex_luminance(p_b)) + 0.05)
       / (least(core._hex_luminance(p_a), core._hex_luminance(p_b)) + 0.05)
$$;

-- Şu anki görünüm ayarları (anahtar adı 'theme.' öneksiz)
create or replace function core._theme() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_object_agg(substr(key, 7), value), '{}'::jsonb) from core.settings where key like 'theme.%'
$$;

-- Verilen değerleri denetler; hata varsa açıklamalı hata verir
create or replace function core._theme_check(p jsonb) returns void
language plpgsql immutable set search_path = core, pg_temp as $$
declare
  pairs text[][] := array[
    ['header_text',     'header_bg',  'Üst menü yazısı ile zemini'],
    ['table_head_text', 'table_head', 'Tablo başlık yazısı ile zemini']];
  on_white text[][] := array[
    ['navy',      'Lacivert (menü çizgisi ve düğmeler)'],
    ['live_btn',  'Masaya otur düğmesi'],
    ['footer_bg', 'Alt bilgi zemini']];
  on_dark text[][] := array[['accent', 'Vurgu rengi (sarı düğmeler)']];
  i int;
begin
  for i in 1 .. array_length(pairs, 1) loop
    if core._contrast(p ->> pairs[i][1], p ->> pairs[i][2]) < 4.5 then
      raise exception '% okunamaz: iki renk birbirine çok yakın', pairs[i][3] using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  -- beyaz yazı bu renklerin üstüne gelir
  for i in 1 .. array_length(on_white, 1) loop
    if core._contrast(p ->> on_white[i][1], '#FFFFFF') < 4.5 then
      raise exception '% beyaz yazıyla okunamaz: daha koyu bir renk seç', on_white[i][2] using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  -- koyu yazı bu rengin üstüne gelir
  for i in 1 .. array_length(on_dark, 1) loop
    if core._contrast(p ->> on_dark[i][1], '#1B1D20') < 4.5 then
      raise exception '% koyu yazıyla okunamaz: daha açık bir renk seç', on_dark[i][2] using errcode = 'invalid_parameter_value';
    end if;
  end loop;
end $$;

-- ---------- Herkese açık okuma ----------
create or replace function api.get_theme() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select core._theme()
$$;

-- ---------- Yönetici işlevleri ----------
-- Değişen ayarları toplu kaydeder. Örnek: {"accent":"#FFD400","logo_url":"https://..."}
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
    if k = 'logo_url' then
      if s <> '' and (length(s) > 500 or position(chr(92) in s) > 0
                      or s !~ '^(https://[^[:space:]"''<>]+|/([^/[:space:]"''<>][^[:space:]"''<>]*)?)$') then
        raise exception 'Logo adresi geçersiz (https:// ile ya da tek / ile başlamalı)' using errcode = 'invalid_parameter_value';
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

-- Tüm görünümü varsayılan değerlere döndürür
create or replace function api.admin_reset_theme() returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  v_cur jsonb;
  k text;
  v jsonb;
begin
  if not core.has_permission('settings', 'edit') then
    raise exception 'Görünüm ayarlarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  v_cur := core._theme();
  for k, v in select * from jsonb_each(core._theme_defaults()) loop
    if v_cur -> k is distinct from v then
      perform core.set_setting('theme.' || k, v);
    end if;
  end loop;
  return core._theme();
end $$;

-- Değişiklik geçmişi (en yeni önce)
create or replace function api.admin_theme_history(p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('settings', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
            'setting', substr(h.key, 7), 'old_value', h.old_value, 'new_value', h.new_value,
            'changed_by', h.changed_by, 'changed_at', h.changed_at) order by h.changed_at desc, h.id desc)
          from (select * from core.settings_history where key like 'theme.%'
                 order by changed_at desc, id desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) h), '[]'::jsonb);
end $$;

-- ---------- Erişim ----------
grant execute on function api.get_theme() to anon, authenticated;
grant execute on function api.admin_set_theme(jsonb), api.admin_reset_theme(), api.admin_theme_history(int) to authenticated;
