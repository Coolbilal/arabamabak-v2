-- =====================================================================
-- 0019 SOSYAL MEDYA HESAP BAĞLANTILARI (ayar)
--  Sitenin altındaki sosyal medya simgeleri bu ayarlardan gelir. Boş olan simge gösterilmez.
--  Herkese açık okunur (api.get_public_settings). Admin panelinden değişir (geçmişi tutulur).
--  Yalnızca https:// ile başlayan adres kabul edilir (güvenlik: javascript: vb. reddedilir).
-- =====================================================================

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('social.facebook',  '""', 'text', 'general', true, 'Facebook sayfa adresi (https://...), boşsa simge gizlenir'),
  ('social.instagram', '""', 'text', 'general', true, 'Instagram hesap adresi (https://...)'),
  ('social.x',         '""', 'text', 'general', true, 'X (Twitter) hesap adresi (https://...)'),
  ('social.youtube',   '""', 'text', 'general', true, 'YouTube kanal adresi (https://...)'),
  ('social.tiktok',    '""', 'text', 'general', true, 'TikTok hesap adresi (https://...)'),
  ('social.linkedin',  '""', 'text', 'general', true, 'LinkedIn sayfa adresi (https://...)'),
  ('social.telegram',  '""', 'text', 'general', true, 'Telegram kanal adresi (https://t.me/...)'),
  ('social.whatsapp',  '""', 'text', 'general', true, 'WhatsApp bağlantısı (https://wa.me/... ya da kanal adresi)')
on conflict (key) do nothing;

create or replace function core.check_social_setting() returns trigger
language plpgsql as $$
declare v text;
begin
  if new.key like 'social.%' then
    if jsonb_typeof(new.value) <> 'string' then
      raise exception 'Sosyal medya adresi metin olmalı' using errcode = 'invalid_parameter_value';
    end if;
    v := new.value #>> '{}';
    if v <> '' and (v !~ '^https://[^\s<>"'']+$' or length(v) > 200) then
      raise exception 'Sosyal medya adresi https:// ile başlamalı, boşluk içermemeli, en çok 200 karakter olmalı' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;

create trigger settings_check_social before insert or update on core.settings
  for each row execute function core.check_social_setting();
