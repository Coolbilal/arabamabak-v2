-- 0014 Herkese açık ayarları okuma
-- Formlar ve sayfalar ücret, en az fotoğraf sayısı, artış tutarı gibi herkese açık ayarları gösterir.
-- core şeması istemciye kapalı olduğu için yalnızca is_public işaretli ayarlar bu işlevle okunur.
-- Gizli ayarlar (EİDS modu, onay modu vb.) bu işlevde ASLA görünmez.
create or replace function api.get_public_settings() returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from core.settings where is_public
$$;

grant execute on function api.get_public_settings() to anon, authenticated;
