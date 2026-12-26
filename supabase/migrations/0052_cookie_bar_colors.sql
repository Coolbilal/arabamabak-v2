-- 0052 Çerez şeridi renkleri
-- Şeridin zemini, yazısı ve düğme renkleri admin panelinden (Çerez ayarları > Renkler) değiştirilir.
-- Tercih penceresi sitenin genel renginde kalır (bu ayarlar yalnızca alt şeridi etkiler).
-- Başlangıç değerleri bugünkü görünümle aynıdır: uygulanınca site değişmez.
-- Okunabilirlik sunucuda denetlenir: yazı/zemin en az 4.5; düğmenin zemini ya da çerçevesi şerit zemininden en az 3 ayrışmalı.
-- Tablo yapısına dokunmaz; yalnızca 4 ayar, 1 doğrulama tetikleyicisi, 1 yönetici işlevi.

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('cookie.bar_bg',   '"#FFFFFF"', 'text', 'general', true, 'Çerez şeridi zemin rengi (#RRGGBB)'),
  ('cookie.bar_text', '"#1F2328"', 'text', 'general', true, 'Çerez şeridi yazı rengi (#RRGGBB)'),
  ('cookie.btn_bg',   '"#FFFFFF"', 'text', 'general', true, 'Çerez şeridi düğme zemin rengi (#RRGGBB); üç düğme de aynı renktedir'),
  ('cookie.btn_text', '"#14295A"', 'text', 'general', true, 'Çerez şeridi düğme yazısı ve çerçeve rengi (#RRGGBB)')
on conflict (key) do nothing;

-- Tek ayar doğrudan değiştirilirse (genel ayar ekranı) de biçim ve okunabilirlik denetlenir.
-- Toplu kaydeden işlev (api.admin_set_cookie_colors) kendi denetimini yapar ve bu denetimi geçici atlatır.
create or replace function core.check_cookie_color_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare
  v text;
  bar_bg text;
  bar_tx text;
  btn_bg text;
  btn_tx text;
begin
  if new.key not in ('cookie.bar_bg', 'cookie.bar_text', 'cookie.btn_bg', 'cookie.btn_text') then
    return new;
  end if;
  if jsonb_typeof(new.value) <> 'string' or (new.value #>> '{}') !~ '^#[0-9A-Fa-f]{6}$' then
    raise exception 'Renk #RRGGBB biçiminde olmalı (%)', new.key using errcode = 'invalid_parameter_value';
  end if;
  v := upper(new.value #>> '{}');
  new.value := to_jsonb(v);
  if tg_op = 'INSERT' or coalesce(current_setting('ab.cookie_colors_bulk', true), '') = 'on' then
    return new;
  end if;

  select upper(value #>> '{}') into bar_bg from core.settings where key = 'cookie.bar_bg';
  select upper(value #>> '{}') into bar_tx from core.settings where key = 'cookie.bar_text';
  select upper(value #>> '{}') into btn_bg from core.settings where key = 'cookie.btn_bg';
  select upper(value #>> '{}') into btn_tx from core.settings where key = 'cookie.btn_text';
  if new.key = 'cookie.bar_bg' then bar_bg := v;
  elsif new.key = 'cookie.bar_text' then bar_tx := v;
  elsif new.key = 'cookie.btn_bg' then btn_bg := v;
  else btn_tx := v;
  end if;

  if core._contrast(bar_tx, bar_bg) < 4.5 then
    raise exception 'Şerit yazısı zeminde okunmuyor: karşıtlık en az 4.5 olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if core._contrast(btn_tx, btn_bg) < 4.5 then
    raise exception 'Düğme yazısı düğme zemininde okunmuyor: karşıtlık en az 4.5 olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if greatest(core._contrast(btn_bg, bar_bg), core._contrast(btn_tx, bar_bg)) < 3 then
    raise exception 'Düğmeler şerit zemininde seçilmiyor: düğme zemini ya da çerçevesi şeritten en az 3 karşıtlıkla ayrılmalı' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;

drop trigger if exists settings_check_cookie_color on core.settings;
create trigger settings_check_cookie_color before insert or update on core.settings
  for each row execute function core.check_cookie_color_setting();
revoke execute on function core.check_cookie_color_setting() from public, anon, authenticated;

-- Dört rengi birlikte kaydeder (yalnızca verilenler değişir). Yeni renk takımı bütün olarak denetlenir,
-- reddedilirse hiçbiri değişmez. Anahtarlar: bar_bg, bar_text, btn_bg, btn_text. Güncel renkleri döndürür.
create or replace function api.admin_set_cookie_colors(p jsonb) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  ks text[] := array['bar_bg', 'bar_text', 'btn_bg', 'btn_text'];
  k text;
  v text;
  cur jsonb := '{}'::jsonb;
  nxt jsonb;
begin
  if not core.has_permission('general', 'edit') then
    raise exception 'Bu ayarı değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or p = '{}'::jsonb then
    raise exception 'Değiştirilecek renk verilmedi' using errcode = 'invalid_parameter_value';
  end if;
  for k in select jsonb_object_keys(p) loop
    if k <> all (ks) then
      raise exception 'Bilinmeyen renk alanı: %', k using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_typeof(p -> k) <> 'string' or (p ->> k) !~ '^#[0-9A-Fa-f]{6}$' then
      raise exception 'Renk #RRGGBB biçiminde olmalı (%)', k using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  foreach k in array ks loop
    select upper(value #>> '{}') into v from core.settings where key = 'cookie.' || k for update;
    if v is null then
      raise exception 'Çerez renk ayarı bulunamadı: %', k using errcode = 'no_data_found';
    end if;
    cur := cur || jsonb_build_object(k, v);
  end loop;

  nxt := cur;
  for k in select jsonb_object_keys(p) loop
    nxt := nxt || jsonb_build_object(k, upper(p ->> k));
  end loop;

  if core._contrast(nxt ->> 'bar_text', nxt ->> 'bar_bg') < 4.5 then
    raise exception 'Şerit yazısı zeminde okunmuyor: karşıtlık en az 4.5 olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if core._contrast(nxt ->> 'btn_text', nxt ->> 'btn_bg') < 4.5 then
    raise exception 'Düğme yazısı düğme zemininde okunmuyor: karşıtlık en az 4.5 olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if greatest(core._contrast(nxt ->> 'btn_bg', nxt ->> 'bar_bg'), core._contrast(nxt ->> 'btn_text', nxt ->> 'bar_bg')) < 3 then
    raise exception 'Düğmeler şerit zemininde seçilmiyor: düğme zemini ya da çerçevesi şeritten en az 3 karşıtlıkla ayrılmalı' using errcode = 'invalid_parameter_value';
  end if;

  perform set_config('ab.cookie_colors_bulk', 'on', true);
  foreach k in array ks loop
    if (nxt ->> k) is distinct from (cur ->> k) then
      perform core.set_setting('cookie.' || k, to_jsonb(nxt ->> k));
    end if;
  end loop;
  perform set_config('ab.cookie_colors_bulk', '', true);
  return nxt;
exception when others then
  perform set_config('ab.cookie_colors_bulk', '', true);
  raise;
end $$;
revoke execute on function api.admin_set_cookie_colors(jsonb) from public, anon;
grant execute on function api.admin_set_cookie_colors(jsonb) to authenticated;
