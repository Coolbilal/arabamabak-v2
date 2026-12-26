-- 0050 SEO ayarları (arama motoru): başlık/açıklama şablonları, indeksleme anahtarı, doğrulama kodları, paylaşım görseli
-- Yalnızca yeni ayar satırları, bir doğrulama tetikleyicisi ve görsel yükleme politikası değişir. Tablo yapısına dokunmaz.
-- Ayarlar herkese açık okunur (api.get_public_settings); admin panelinden değişir (geçmiş + denetim kaydı core.set_setting içinde).

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('seo.index_enabled',        'false', 'boolean', 'general', true, 'Arama motorları siteyi indekslesin mi (kapalıyken tüm sayfalar noindex)'),
  ('seo.site_url',            '""', 'text', 'general', true, 'Sitenin kalıcı adresi (https://arabamabak.com), sitemap ve paylaşım bağlantıları için; boşsa Vercel adresi kullanılır'),
  ('seo.site_name',            '"arabamabak.com"', 'text', 'general', true, 'Site adı'),
  ('seo.title_template',       '"%s | arabamabak.com"', 'text', 'general', true, 'Sayfa başlığı şablonu (%s yerine sayfa başlığı gelir)'),
  ('seo.default_description',  '"Araç açık artırma ve ilan sitesi"', 'text', 'general', true, 'Varsayılan açıklama'),
  ('seo.og_image',             '""', 'text', 'general', true, 'Paylaşım görseli adresi (1200x630), boşsa görselsiz'),
  ('seo.google_verification',  '""', 'text', 'general', true, 'Google Search Console doğrulama kodu (yalnızca kod)'),
  ('seo.bing_verification',    '""', 'text', 'general', true, 'Bing Webmaster doğrulama kodu (yalnızca kod)'),
  ('seo.home_title',           '"Araç açık artırma ve ilan"', 'text', 'general', true, 'Anasayfa başlığı'),
  ('seo.home_description',     '""', 'text', 'general', true, 'Anasayfa açıklaması (boşsa varsayılan)'),
  ('seo.listings_title',       '"Araç ilanları"', 'text', 'general', true, 'İlanlar sayfası başlığı'),
  ('seo.listings_description', '""', 'text', 'general', true, 'İlanlar sayfası açıklaması'),
  ('seo.categories_title',     '"Kategoriler"', 'text', 'general', true, 'Kategoriler sayfası başlığı'),
  ('seo.categories_description','""', 'text', 'general', true, 'Kategoriler sayfası açıklaması'),
  ('seo.expertise_title',      '"Ekspertiz yaptır"', 'text', 'general', true, 'Ekspertiz sayfası başlığı'),
  ('seo.expertise_description','""', 'text', 'general', true, 'Ekspertiz sayfası açıklaması'),
  ('seo.listing_title_template','"{marka} {model} {yıl} - {il} | arabamabak.com"', 'text', 'general', true, 'İlan başlığı şablonu: {marka} {model} {yıl} {il} {başlık} {fiyat}'),
  ('seo.listing_desc_template','"{fiyat} · {il} · {yıl} model {marka} {model}"', 'text', 'general', true, 'İlan açıklaması şablonu: {marka} {model} {yıl} {il} {başlık} {fiyat}'),
  ('seo.info_pages',           '{}', 'json', 'general', true, 'Bilgi sayfalarının arama başlık/açıklaması: {"sayfa-adresi": {"title": "...", "description": "..."}}')
on conflict (key) do nothing;

create or replace function core.check_seo_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare
  v text;
  k text;
  e jsonb;
  t text;
  n int;
begin
  if new.key not like 'seo.%' then
    return new;
  end if;

  if new.key = 'seo.index_enabled' then
    if jsonb_typeof(new.value) <> 'boolean' then
      raise exception 'İndeksleme ayarı açık/kapalı olmalı' using errcode = 'invalid_parameter_value';
    end if;
    return new;
  end if;

  if new.key = 'seo.info_pages' then
    if jsonb_typeof(new.value) <> 'object' then
      raise exception 'Bilgi sayfası SEO ayarı nesne olmalı' using errcode = 'invalid_parameter_value';
    end if;
    if (select count(*) from jsonb_object_keys(new.value)) > 200 then
      raise exception 'En çok 200 bilgi sayfası için SEO girilebilir' using errcode = 'invalid_parameter_value';
    end if;
    for k, e in select * from jsonb_each(new.value) loop
      if k !~ '^[a-z0-9][a-z0-9-]{0,59}$' then
        raise exception 'Sayfa adresi geçersiz: %', k using errcode = 'invalid_parameter_value';
      end if;
      if jsonb_typeof(e) <> 'object' or exists (select 1 from jsonb_object_keys(e) x where x not in ('title', 'description')) then
        raise exception 'Sayfa SEO kaydı yalnızca başlık ve açıklama içerebilir (%)', k using errcode = 'invalid_parameter_value';
      end if;
      for t in select x from jsonb_object_keys(e) x loop
        if jsonb_typeof(e -> t) <> 'string' then
          raise exception 'Başlık ve açıklama metin olmalı (%)', k using errcode = 'invalid_parameter_value';
        end if;
        v := e ->> t;
        n := case when t = 'title' then 70 else 300 end;
        if v ~ '[<>]' or length(v) > n then
          raise exception 'Sayfa % için % geçersiz (< > olamaz, başlık en çok 70, açıklama en çok 300 karakter)', k, t using errcode = 'invalid_parameter_value';
        end if;
      end loop;
    end loop;
    return new;
  end if;

  if jsonb_typeof(new.value) <> 'string' then
    raise exception 'SEO ayarı metin olmalı (%)', new.key using errcode = 'invalid_parameter_value';
  end if;
  v := new.value #>> '{}';
  if v ~ '[<>]' then
    raise exception 'SEO metninde < ve > kullanılamaz (%)', new.key using errcode = 'invalid_parameter_value';
  end if;

  if new.key = 'seo.og_image' then
    if v <> '' and (length(v) > 500 or v !~ '^(https://[^[:space:]"'']+|/([^/[:space:]"''][^[:space:]"'']*)?)$') then
      raise exception 'Paylaşım görseli adresi https:// ile ya da tek / ile başlamalı' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key = 'seo.site_url' then
    if v <> '' and (length(v) > 200 or v !~ '^https://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{2,5})?$') then
      raise exception 'Site adresi https://alanadi biçiminde olmalı (sonunda / ve yol olmadan)' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key in ('seo.google_verification', 'seo.bing_verification') then
    if v !~ '^[A-Za-z0-9_-]{0,120}$' then
      raise exception 'Doğrulama kodu yalnızca harf, rakam, - ve _ içermeli (en çok 120)' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key in ('seo.listing_title_template', 'seo.listing_desc_template') then
    if length(v) > 200 then
      raise exception 'Şablon en çok 200 karakter olmalı' using errcode = 'invalid_parameter_value';
    end if;
    if regexp_replace(v, '\{(marka|model|yıl|il|başlık|fiyat)\}', '', 'g') ~ '[{}]' then
      raise exception 'Şablonda bilinmeyen değişken var; kullanılabilir: {marka} {model} {yıl} {il} {başlık} {fiyat}' using errcode = 'invalid_parameter_value';
    end if;
    if new.key = 'seo.listing_title_template' and btrim(v) = '' then
      raise exception 'İlan başlığı şablonu boş olamaz' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key = 'seo.title_template' then
    if length(v) > 100 or position('%s' in v) = 0 then
      raise exception 'Başlık şablonu %%s içermeli (en çok 100 karakter)' using errcode = 'invalid_parameter_value';
    end if;
  elsif new.key like '%\_description' escape '\' or new.key = 'seo.default_description' then
    if length(v) > 300 then
      raise exception 'Açıklama en çok 300 karakter olmalı' using errcode = 'invalid_parameter_value';
    end if;
  else
    if length(v) > 70 or (new.key in ('seo.site_name', 'seo.home_title', 'seo.listings_title', 'seo.categories_title', 'seo.expertise_title') and btrim(v) = '') then
      raise exception 'Başlık boş olamaz ve en çok 70 karakter olmalı (%)', new.key using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists settings_check_seo on core.settings;
create trigger settings_check_seo before insert or update on core.settings
  for each row execute function core.check_seo_setting();

-- Paylaşım görseli yükleme: ad kalıbına 'seo' eklenir
drop policy if exists site_assets_insert on storage.objects;
create policy site_assets_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'site-assets'
              and core.has_permission('settings', 'edit')
              and name ~ '^(logo|favicon|footer|seo)-[0-9]{10,}-[a-z0-9]{6,}\.(png|jpg|webp|ico)$');
