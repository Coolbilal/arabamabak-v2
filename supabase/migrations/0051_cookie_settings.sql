-- 0051 Çerez ayarları: alt şerit metinleri, Google Analytics ölçüm kimliği, çerez listesi, onay kaydı (ispat), istatistik
-- Hepsi KAPALI/boş başlar: Analytics kimliği boşken sitede şerit görünmez ve hiçbir takip kodu yüklenmez.
-- Yeni tablo: core.cookie_consents (silinmez, yalnızca rastgele kimlik + seçim + sürüm + zaman; kişi bilgisi, IP, tarayıcı bilgisi YOK).
-- Ayarlar herkese açık okunur (api.get_public_settings); admin panelinden değişir (geçmiş + denetim kaydı core.set_setting içinde).

-- ---------- Ayarlar ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('cookie.banner_enabled',  'true',  'boolean', 'general', true, 'Çerez şeridi açık mı (şerit yalnızca Analytics ölçüm kimliği de girilmişse görünür)'),
  ('cookie.ga_id',           '""',    'text',    'general', true, 'Google Analytics ölçüm kimliği (G-XXXXXXXXXX); boşsa takip kodu hiç yüklenmez ve şerit görünmez'),
  ('cookie.version',         '1',     'number',  'general', true, 'Onay sürümü: artınca tüm ziyaretçilerden yeniden onay istenir (yalnızca artırılabilir)'),
  ('cookie.store_consent',   'true',  'boolean', 'general', true, 'Ziyaretçi seçimleri ispat için kaydedilsin mi (rastgele kimlik, seçim, sürüm, zaman)'),
  ('cookie.record_rate_per_minute', '300', 'number', 'general', false, 'Dakikada en çok kaç onay kaydı alınır (kötüye kullanıma karşı)'),
  ('cookie.banner_text',     '"Sitemizi geliştirmek için istatistik çerezleri kullanıyoruz. Zorunlu çerezler her zaman açıktır."', 'text', 'general', true, 'Şerit metni'),
  ('cookie.btn_reject',      '"Reddet"',   'text', 'general', true, 'Reddet düğmesi'),
  ('cookie.btn_prefs',       '"Tercihler"', 'text', 'general', true, 'Tercihler düğmesi'),
  ('cookie.btn_accept',      '"Kabul et"', 'text', 'general', true, 'Kabul et düğmesi'),
  ('cookie.btn_save',        '"Kaydet"',   'text', 'general', true, 'Tercih penceresindeki kaydet düğmesi'),
  ('cookie.modal_title',     '"Çerez tercihleri"', 'text', 'general', true, 'Tercih penceresi başlığı'),
  ('cookie.policy_label',    '"Çerez politikası"', 'text', 'general', true, 'Çerez politikası bağlantısının yazısı'),
  ('cookie.necessary_desc',  '"Giriş yapabilmeniz, oturumunuzun sürmesi ve çerez tercihinizin hatırlanması için gerekir. Kapatılamaz."', 'text', 'general', true, 'Zorunlu çerezler açıklaması'),
  ('cookie.stats_desc',      '"Sitenin hangi bölümlerinin kullanıldığını anlamamıza yardım eder. Sizi kişi olarak tanımlamayan toplu istatistik üretir. İstediğiniz zaman kapatabilirsiniz."', 'text', 'general', true, 'İstatistik çerezleri açıklaması'),
  ('cookie.list',
   '[{"name":"ab_consent","purpose":"Çerez tercihinizi ve onay kaydı için rastgele bir kimliği saklar","duration":"12 ay","category":"necessary","provider":"arabamabak.com"},
     {"name":"sb-*-auth-token","purpose":"Üye girişinizi ve oturumunuzu sürdürür","duration":"Çıkış yapana kadar","category":"necessary","provider":"arabamabak.com"},
     {"name":"ab.sound","purpose":"Teklif sesi tercihinizi hatırlar (tarayıcı depolaması)","duration":"Siz silene kadar","category":"necessary","provider":"arabamabak.com"},
     {"name":"_ga","purpose":"Ziyaretçileri birbirinden ayırarak toplu istatistik üretir","duration":"2 yıl","category":"statistics","provider":"Google Analytics"},
     {"name":"_ga_*","purpose":"Oturum durumunu tutar (ölçüm kimliğine göre adlanır)","duration":"2 yıl","category":"statistics","provider":"Google Analytics"}]'::jsonb,
   'json', 'general', true, 'Çerez listesi: name, purpose, duration, category (necessary/statistics), provider')
on conflict (key) do nothing;

-- ---------- Doğrulama ----------
create or replace function core.check_cookie_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
declare
  v text;
  e jsonb;
  k text;
  n int;
  c int := 0;
begin
  if new.key not like 'cookie.%' then
    return new;
  end if;

  if new.key in ('cookie.banner_enabled', 'cookie.store_consent') then
    if jsonb_typeof(new.value) <> 'boolean' then
      raise exception 'Bu ayar açık/kapalı olmalı (%)', new.key using errcode = 'invalid_parameter_value';
    end if;
    return new;
  end if;

  if new.key = 'cookie.version' then
    if jsonb_typeof(new.value) <> 'number' or (new.value #>> '{}') !~ '^[0-9]{1,9}$' or (new.value #>> '{}')::int < 1 then
      raise exception 'Onay sürümü 1 ya da daha büyük bir tam sayı olmalı' using errcode = 'invalid_parameter_value';
    end if;
    if tg_op = 'UPDATE' and (new.value #>> '{}')::int < (old.value #>> '{}')::int then
      raise exception 'Onay sürümü geri alınamaz, yalnızca artırılabilir' using errcode = 'invalid_parameter_value';
    end if;
    return new;
  end if;

  if new.key = 'cookie.record_rate_per_minute' then
    if jsonb_typeof(new.value) <> 'number' or (new.value #>> '{}') !~ '^[0-9]{2,5}$'
       or (new.value #>> '{}')::int not between 10 and 10000 then
      raise exception 'Dakikalık kayıt sınırı 10 ile 10000 arasında bir tam sayı olmalı' using errcode = 'invalid_parameter_value';
    end if;
    return new;
  end if;

  if new.key = 'cookie.list' then
    if jsonb_typeof(new.value) <> 'array' then
      raise exception 'Çerez listesi dizi olmalı' using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_array_length(new.value) > 50 then
      raise exception 'Çerez listesi en çok 50 satır olabilir' using errcode = 'invalid_parameter_value';
    end if;
    for e in select x from jsonb_array_elements(new.value) x loop
      c := c + 1;
      if jsonb_typeof(e) <> 'object'
         or exists (select 1 from jsonb_object_keys(e) x where x not in ('name', 'purpose', 'duration', 'category', 'provider')) then
        raise exception 'Çerez listesi satır % geçersiz: yalnızca name, purpose, duration, category, provider olabilir', c using errcode = 'invalid_parameter_value';
      end if;
      for k in select unnest(array['name', 'purpose', 'duration', 'category', 'provider']) loop
        if jsonb_typeof(e -> k) is distinct from 'string' then
          raise exception 'Çerez listesi satır %: % metin olmalı', c, k using errcode = 'invalid_parameter_value';
        end if;
      end loop;
      if (e ->> 'name') !~ '^[A-Za-z0-9_.*-]{1,60}$' then
        raise exception 'Çerez listesi satır %: ad yalnızca harf, rakam, _ . * - içerebilir (en çok 60)', c using errcode = 'invalid_parameter_value';
      end if;
      if (e ->> 'category') not in ('necessary', 'statistics') then
        raise exception 'Çerez listesi satır %: tür necessary ya da statistics olmalı', c using errcode = 'invalid_parameter_value';
      end if;
      if length(e ->> 'purpose') not between 1 and 200 or length(e ->> 'duration') not between 1 and 60 or length(e ->> 'provider') not between 1 and 60 then
        raise exception 'Çerez listesi satır %: amaç 1-200, süre ve sağlayıcı 1-60 karakter olmalı', c using errcode = 'invalid_parameter_value';
      end if;
      if (e ->> 'purpose') ~ '[<>]' or (e ->> 'duration') ~ '[<>]' or (e ->> 'provider') ~ '[<>]' then
        raise exception 'Çerez listesi satır %: < ve > kullanılamaz', c using errcode = 'invalid_parameter_value';
      end if;
    end loop;
    return new;
  end if;

  if jsonb_typeof(new.value) <> 'string' then
    raise exception 'Bu ayar metin olmalı (%)', new.key using errcode = 'invalid_parameter_value';
  end if;
  v := new.value #>> '{}';
  if v ~ '[<>]' then
    raise exception 'Metinde < ve > kullanılamaz (%)', new.key using errcode = 'invalid_parameter_value';
  end if;

  if new.key = 'cookie.ga_id' then
    if v !~ '^(G-[A-Z0-9]{4,20})?$' then
      raise exception 'Ölçüm kimliği G- ile başlamalı (örnek G-ABC123XYZ4), yalnızca büyük harf ve rakam içermeli' using errcode = 'invalid_parameter_value';
    end if;
  else
    n := case
      when new.key in ('cookie.banner_text', 'cookie.necessary_desc', 'cookie.stats_desc') then 400
      when new.key in ('cookie.btn_reject', 'cookie.btn_prefs', 'cookie.btn_accept', 'cookie.btn_save') then 24
      else 60
    end;
    if btrim(v) = '' or length(v) > n then
      raise exception 'Metin boş olamaz ve en çok % karakter olmalı (%)', n, new.key using errcode = 'invalid_parameter_value';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists settings_check_cookie on core.settings;
create trigger settings_check_cookie before insert or update on core.settings
  for each row execute function core.check_cookie_setting();
revoke execute on function core.check_cookie_setting() from public, anon, authenticated;

-- ---------- Onay kaydı (ispat) ----------
create table if not exists core.cookie_consents (
  id          bigint generated always as identity primary key,
  visitor_id  uuid not null,
  version     int not null check (version >= 1),
  statistics  boolean not null,
  created_at  timestamptz not null default now()
);
create index if not exists cookie_consents_created_idx on core.cookie_consents (created_at);
create index if not exists cookie_consents_visitor_idx on core.cookie_consents (visitor_id, version);
alter table core.cookie_consents enable row level security;
revoke all on core.cookie_consents from anon, authenticated;
drop trigger if exists cookie_consents_no_change on core.cookie_consents;
create trigger cookie_consents_no_change before update or delete on core.cookie_consents
  for each row execute function core.prevent_mutation();

-- Ziyaretçi seçimini kaydeder (anonim çağrılabilir). Kişi bilgisi alınmaz. Sessizce reddedebilir: false döner.
create or replace function api.record_cookie_consent(p_visitor uuid, p_version int, p_statistics boolean)
returns boolean
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  v_store boolean;
  v_ver int;
  v_rate int;
begin
  if p_visitor is null or p_version is null or p_statistics is null then
    return false;
  end if;
  v_store := coalesce((select value = 'true'::jsonb from core.settings where key = 'cookie.store_consent'), false);
  if not v_store then
    return false;
  end if;
  select (value #>> '{}')::int into v_ver from core.settings where key = 'cookie.version';
  if v_ver is null or p_version <> v_ver then
    return false;
  end if;
  -- aynı ziyaretçi aynı sürümde en çok 10 kez seçim değiştirebilir
  if (select count(*) from core.cookie_consents where visitor_id = p_visitor and version = p_version) >= 10 then
    return false;
  end if;
  -- tüm site için dakikalık sınır
  select coalesce((value #>> '{}')::int, 300) into v_rate from core.settings where key = 'cookie.record_rate_per_minute';
  if (select count(*) from core.cookie_consents where created_at > now() - interval '1 minute') >= coalesce(v_rate, 300) then
    return false;
  end if;
  insert into core.cookie_consents (visitor_id, version, statistics) values (p_visitor, p_version, p_statistics);
  return true;
end $$;
revoke execute on function api.record_cookie_consent(uuid, int, boolean) from public;
grant execute on function api.record_cookie_consent(uuid, int, boolean) to anon, authenticated;

-- ---------- Yönetici işlevleri ----------
-- Onay istatistiği: ziyaretçi başına (sürüm içinde) en son seçim sayılır.
create or replace function api.admin_cookie_stats(p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare
  v_days int := least(greatest(coalesce(p_days, 30), 1), 365);
  v_ver int;
  v_store boolean;
begin
  if not core.has_permission('general', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select (value #>> '{}')::int into v_ver from core.settings where key = 'cookie.version';
  v_ver := coalesce(v_ver, 1);
  v_store := coalesce((select value = 'true'::jsonb from core.settings where key = 'cookie.store_consent'), false);
  return jsonb_build_object(
    'current_version', v_ver,
    'store_enabled', v_store,
    'days', v_days,
    'current', (select jsonb_build_object('accepted', count(*) filter (where x.statistics), 'rejected', count(*) filter (where not x.statistics))
                from (select distinct on (visitor_id) statistics
                        from core.cookie_consents where version = v_ver
                       order by visitor_id, created_at desc, id desc) x),
    'by_day', coalesce((select jsonb_agg(jsonb_build_object('day', z.d, 'accepted', z.a, 'rejected', z.r) order by z.d desc)
                from (select (y.created_at at time zone 'Europe/Istanbul')::date as d,
                             count(*) filter (where y.statistics) as a, count(*) filter (where not y.statistics) as r
                        from (select distinct on (visitor_id, version) created_at, statistics
                                from core.cookie_consents
                               where created_at >= now() - make_interval(days => v_days)
                               order by visitor_id, version, created_at desc, id desc) y
                       group by 1) z), '[]'::jsonb),
    'by_version', coalesce((select jsonb_agg(jsonb_build_object('version', w.version, 'accepted', w.a, 'rejected', w.r) order by w.version desc)
                from (select q.version, count(*) filter (where q.statistics) as a, count(*) filter (where not q.statistics) as r
                        from (select distinct on (visitor_id, version) version, statistics
                                from core.cookie_consents
                               order by visitor_id, version, created_at desc, id desc) q
                       group by q.version order by q.version desc limit 10) w), '[]'::jsonb)
  );
end $$;
revoke execute on function api.admin_cookie_stats(int) from public, anon;
grant execute on function api.admin_cookie_stats(int) to authenticated;

-- "Herkese yeniden sor": onay sürümünü 1 artırır (geçmişe ve denetim kaydına yazılır). Yeni sürümü döndürür.
create or replace function api.admin_cookie_ask_again() returns int
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  v int;
begin
  if not core.has_permission('general', 'edit') then
    raise exception 'Bu ayarı değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select (value #>> '{}')::int into v from core.settings where key = 'cookie.version' for update;
  if v is null then
    raise exception 'Çerez ayarları bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.set_setting('cookie.version', to_jsonb(v + 1));
  return v + 1;
end $$;
revoke execute on function api.admin_cookie_ask_again() from public, anon;
grant execute on function api.admin_cookie_ask_again() to authenticated;
