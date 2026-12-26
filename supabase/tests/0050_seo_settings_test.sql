-- 0050 SEO ayarları denemeleri
\set ON_ERROR_STOP on
begin;
do $$ begin
  assert (select count(*) from core.settings where key like 'seo.%' and is_public) = 19, '19 herkese açık SEO ayarı olmalı';
  assert (select value from core.settings where key = 'seo.index_enabled') = 'false'::jsonb, 'indeksleme kapalı başlamalı';
  assert api.get_public_settings() ->> 'seo.listing_title_template' like '{marka}%', 'herkese açık okunmalı';

  update core.settings set value = 'true' where key = 'seo.index_enabled';
  update core.settings set value = 'false' where key = 'seo.index_enabled';
  begin update core.settings set value = '"evet"' where key = 'seo.index_enabled'; raise exception 'metin kabul edildi';
  exception when invalid_parameter_value then null; end;

  update core.settings set value = '"{marka} {model} - {il}"' where key = 'seo.listing_title_template';
  begin update core.settings set value = '"{bilinmeyen} x"' where key = 'seo.listing_title_template'; raise exception 'bilinmeyen değişken kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"   "' where key = 'seo.listing_title_template'; raise exception 'boş şablon kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"başlık"' where key = 'seo.title_template'; raise exception 'yuzde-s olmadan kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"%s - arabamabak"' where key = 'seo.title_template';

  begin update core.settings set value = '"<script>"' where key = 'seo.home_title'; raise exception '< kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = to_jsonb(repeat('a', 71)) where key = 'seo.home_title'; raise exception 'uzun başlık kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = to_jsonb(repeat('a', 301)) where key = 'seo.home_description'; raise exception 'uzun açıklama kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = to_jsonb(repeat('a', 300)) where key = 'seo.home_description';

  update core.settings set value = '"https://x.com/a.png"' where key = 'seo.og_image';
  update core.settings set value = '"/img/a.png"' where key = 'seo.og_image';
  begin update core.settings set value = '"//evil.com/a.png"' where key = 'seo.og_image'; raise exception '// kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"javascript:x"' where key = 'seo.og_image'; raise exception 'javascript kabul edildi';
  exception when invalid_parameter_value then null; end;

  update core.settings set value = '"https://arabamabak.com"' where key = 'seo.site_url';
  update core.settings set value = '""' where key = 'seo.site_url';
  begin update core.settings set value = '"https://arabamabak.com/"' where key = 'seo.site_url'; raise exception 'sonda / kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '"http://arabamabak.com"' where key = 'seo.site_url'; raise exception 'http kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"abcDEF_12-3"' where key = 'seo.google_verification';
  begin update core.settings set value = '"a\"><script>"' where key = 'seo.google_verification'; raise exception 'kod içinde işaret kabul edildi';
  exception when invalid_parameter_value then null; end;

  update core.settings set value = '{"sss": {"title": "Sık sorulanlar", "description": "Cevaplar"}}' where key = 'seo.info_pages';
  begin update core.settings set value = '{"SSS!": {"title": "x"}}' where key = 'seo.info_pages'; raise exception 'geçersiz adres kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '{"sss": {"baslik": "x"}}' where key = 'seo.info_pages'; raise exception 'bilinmeyen alan kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '{"sss": {"title": "<b>"}}' where key = 'seo.info_pages'; raise exception '< kabul edildi';
  exception when invalid_parameter_value then null; end;
  begin update core.settings set value = '[]' where key = 'seo.info_pages'; raise exception 'dizi kabul edildi';
  exception when invalid_parameter_value then null; end;
end $$;
do $$ begin raise notice 'TÜM DENEMELER GEÇTİ (0050)'; end $$;
rollback;
