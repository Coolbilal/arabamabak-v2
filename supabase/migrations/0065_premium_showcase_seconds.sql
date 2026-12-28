-- 0065 Premium vitrin kayma süresi (adminden ayarlanır)
-- Anasayfadaki Premium Vitrin birden çok ilanda kendiliğinden kayar; kaç saniyede bir kayacağı artık ayardır.
-- Yalnızca bir ayar satırı ve doğrulama tetikleyicisi ekler; tablo yapısına ve mevcut veriye dokunmaz.
-- Alan 'auction' (premium.fee ile aynı yer): admin Ayarlar ekranında 'Açık artırma' alanındaki ayarlarda görünür.
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('premium.showcase_seconds', '4', 'number', 'auction', true,
   'Anasayfa Premium Vitrin kaç saniyede bir kayar (2 ile 30 arası tam sayı). İlan sayısı görünenden azsa kayma olmaz.')
on conflict (key) do nothing;

create or replace function core.check_premium_showcase_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare v numeric;
begin
  if new.key = 'premium.showcase_seconds' then
    if jsonb_typeof(new.value) <> 'number' then
      raise exception 'Kayma süresi sayı olmalı' using errcode = 'invalid_parameter_value';
    end if;
    v := (new.value #>> '{}')::numeric;
    if v <> trunc(v) or v < 2 or v > 30 then
      raise exception 'Kayma süresi 2 ile 30 arasında tam sayı (saniye) olmalı' using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists settings_check_premium_showcase on core.settings;
create trigger settings_check_premium_showcase before insert or update on core.settings
  for each row execute function core.check_premium_showcase_setting();
