-- 0029 Sosyal medya tetikleyici işlevinin arama yolunu sabitle
-- Güvenlik denetimi: core.check_social_setting 'role mutable search_path' uyarısı verdi.
-- Yalnızca işlev ayarı değişir; tablo ve veriye dokunmaz.
alter function core.check_social_setting() set search_path = pg_temp;
