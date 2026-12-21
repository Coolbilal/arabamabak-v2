-- ÖRNEK VERİ (yalnızca deneme için). Migration DEĞİLDİR; elle çalıştırılır, onayla.
-- Hepsi "ÖRNEK" etiketlidir ve seed/ornek_veri_sil.sql ile tamamen silinir.
-- Plaka, fotoğraf, teklif kaydı eklenmez. Fotoğraf yerine araç silueti görünür.
-- İşaretler: satıcı e-postası ornek-satici@ornek.invalid, slot saniyesi :07, başlıkta "ÖRNEK".
-- İkinci kez çalıştırmadan önce silme dosyasını çalıştırın.

do $$
declare
  v_owner uuid := '00000000-0000-4000-8000-0000000000e1';
  v_now timestamptz := date_trunc('minute', now());
  v_slot_live uuid; v_slot_soon uuid; v_slot_tom uuid; v_slot_imm uuid;
  v_tomorrow10 timestamptz := ((now() at time zone 'Europe/Istanbul')::date + 1 + time '10:00') at time zone 'Europe/Istanbul';
  r record; v_id uuid; v_start timestamptz;
begin
  if exists (select 1 from auth.users where id = v_owner) then
    raise exception 'Örnek veri zaten var. Önce ornek_veri_sil.sql çalıştırın.';
  end if;

  -- Örnek satıcı (giriş yapılamaz: parola yok, adres geçersiz alan adı)
  insert into auth.users (id, email) values (v_owner, 'ornek-satici@ornek.invalid');
  update core.profiles set full_name = 'ÖRNEK Satıcı' where id = v_owner;

  -- Slotlar (saniyesi :07 olanlar örnek slotlardır)
  insert into auction.slots (starts_at, ends_at, capacity) values (v_now - interval '20 minutes' + interval '7 seconds', v_now + interval '10 hours' + interval '7 seconds', 1000) returning id into v_slot_live;
  insert into auction.slots (starts_at, ends_at, capacity) values (v_now + interval '1 hour' + interval '7 seconds', v_now + interval '3 hours' + interval '7 seconds', 1000) returning id into v_slot_soon;
  insert into auction.slots (starts_at, ends_at, capacity) values (v_tomorrow10 + interval '7 seconds', v_tomorrow10 + interval '2 hours' + interval '7 seconds', 1000) returning id into v_slot_tom;

  -- Hemen başlayacak slot (halka geri sayımı denemek için: ~3-4 dakika sonra başlar, 1 saat sürer)
  insert into auction.slots (starts_at, ends_at, capacity) values (v_now + interval '4 minutes' + interval '7 seconds', v_now + interval '64 minutes' + interval '7 seconds', 1000) returning id into v_slot_imm;

  -- Açık artırma ilanları: durum (live/soon/tom), marka, model, yıl, km, il, açılış fiyatı, bitişe kalan dakika, yakıt, vites
  for r in select * from (values
    ('live', 'Renault',    'Clio',    2019,  84000, 'İstanbul', 700000, 133, 'Dizel',  'Manuel'),
    ('live', 'Volkswagen', 'Golf',    2022,  21300, 'İzmir',    590000, 300, 'Benzin', 'Otomatik'),
    ('live', 'Toyota',     'Corolla', 2017, 148000, 'Bursa',    840000,  47, 'Dizel',  'Otomatik'),
    ('live', 'Honda',      'Civic',   2020,  57800, 'Antalya',  920000, 480, 'Benzin', 'Otomatik'),
    ('imm',  'Ford',       'Focus',   2018,  95000, 'Ankara',    410000,   0, 'Benzin', 'Manuel'),
    ('soon', 'Fiat',       'Egea',    2020,  66000, 'İstanbul', 480000,  60, 'Dizel',  'Manuel'),
    ('soon', 'Hyundai',    'i20',     2016, 171000, 'Konya',    355000, 180, 'Benzin', 'Manuel'),
    ('tom',  'BMW',        '3 Serisi',2023,  12500, 'İzmir',   1350000,   0, 'Benzin', 'Otomatik')
  ) as t(phase, brand, model, yr, km, city, price, mins, fuel, gear) loop
    insert into auction.listings (owner_id, kind, status, title, description, price, city_id, published_at)
      values (v_owner, 'auction', 'live', 'ÖRNEK ' || r.brand || ' ' || r.model, 'Örnek ilan (silinecek).', r.price,
              (select id from core.cities where name = r.city limit 1), now())
      returning id into v_id;
    insert into auction.vehicles (listing_id, vehicle_type, brand_id, model_id, model_year, km, fuel, gear)
      values (v_id, 'otomobil', (select id from core.brands where name = r.brand limit 1),
              (select m.id from core.models m join core.brands b on b.id = m.brand_id where b.name = r.brand and m.name = r.model limit 1),
              r.yr, r.km, r.fuel, r.gear);
    v_start := case r.phase when 'live' then v_now - interval '20 minutes' + interval '7 seconds'
                            when 'soon' then v_now + interval '1 hour' + interval '7 seconds'
                            when 'imm'  then v_now + interval '4 minutes' + interval '7 seconds'
                            else v_tomorrow10 + interval '7 seconds' end;
    insert into auction.auctions (listing_id, slot_id, status, opening_price, min_increment, block_amount, module_fee,
                                  starts_at, ends_at, current_price, bid_count)
      values (v_id, case r.phase when 'live' then v_slot_live when 'soon' then v_slot_soon when 'imm' then v_slot_imm else v_slot_tom end,
              case r.phase when 'live' then 'live'::auction.auction_status else 'scheduled'::auction.auction_status end,
              r.price, 500, 5000, 5000, v_start,
              case r.phase when 'live' then v_now + make_interval(mins => r.mins) else v_start + interval '1 hour' end,
              r.price, 0);
  end loop;

  -- Ücretsiz ve premium ilanlar: marka, model, yıl, km, il, fiyat, premium mu
  for r in select * from (values
    ('Ford',    'Focus',   2014, 132000, 'Mersin',   310000, false),
    ('Renault', 'Megane',  2019,  74200, 'Ankara',   545000, false),
    ('Hyundai', 'Tucson',  2021,  49900, 'İstanbul', 1480000, false),
    ('Toyota',  'Yaris',   2012, 218000, 'Samsun',   205000, false),
    ('BMW',     '5 Serisi',2021,  38000, 'İstanbul', 2450000, true),
    ('Toyota',  'RAV4',    2022,  22000, 'Ankara',   1750000, true)
  ) as t(brand, model, yr, km, city, price, prem) loop
    insert into auction.listings (owner_id, kind, status, title, description, price, city_id, published_at, expires_at, premium_until)
      values (v_owner, 'free', 'live', 'ÖRNEK ' || r.brand || ' ' || r.model, 'Örnek ilan (silinecek).', r.price,
              (select id from core.cities where name = r.city limit 1), now(), now() + interval '30 days',
              case when r.prem then now() + interval '7 days' end)
      returning id into v_id;
    insert into auction.vehicles (listing_id, vehicle_type, brand_id, model_id, model_year, km, fuel, gear)
      values (v_id, 'otomobil', (select id from core.brands where name = r.brand limit 1),
              (select m.id from core.models m join core.brands b on b.id = m.brand_id where b.name = r.brand and m.name = r.model limit 1),
              r.yr, r.km, 'Benzin', 'Otomatik');
  end loop;
end $$;
