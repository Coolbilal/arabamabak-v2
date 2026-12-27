-- ÖRNEK AÇIK ARTIRMALARI YENİDEN YAYINA ALIR (migration DEĞİL, elle ve onayla çalıştırılır).
-- Süresi bitip teklifsiz pasife düşen ÖRNEK ilanlara yeni slot açar ve bağlar; admin panelinde "Slot ata" ile aynı iç yolu kullanır.
-- Hiçbir kayıt silinmez (oylar ve favoriler korunur). Yeni slotların saniyesi :07'dir (örnek işareti).
-- Yalnızca satıcısı ornek-satici@ornek.invalid olan, durumu pasif ve açık artırması 'no_bids' olan ilanlara dokunur.
-- Slot başlangıçları benzersiz olmak zorundadır, bu yüzden canlı olanlar birer dakika arayla açılır.
-- Tekrar çalıştırmak güvenlidir: yayında olan örnek ilanı atlar.

do $$
declare
  v_owner uuid := '00000000-0000-4000-8000-0000000000e1';
  v_now timestamptz := date_trunc('minute', now());
  v_tom timestamptz := ((now() at time zone 'Europe/Istanbul')::date + 1 + time '10:00') at time zone 'Europe/Istanbul';
  r record; v_slot uuid; v_start timestamptz; v_done int := 0;
begin
  -- başlık, başlangıç (şimdiden dakika; yarın için 9999), süre (dakika)
  for r in select * from (values
    ('ÖRNEK Renault Clio',    -20, 153),
    ('ÖRNEK Volkswagen Golf', -21, 320),
    ('ÖRNEK Toyota Corolla',  -22,  67),
    ('ÖRNEK Honda Civic',     -23, 500),
    ('ÖRNEK Ford Focus',        4,  60),
    ('ÖRNEK Fiat Egea',        60, 120),
    ('ÖRNEK Hyundai i20',      90, 120),
    ('ÖRNEK BMW 3 Serisi',   9999, 120)
  ) as t(title, start_min, dur_min) loop
    continue when not exists (
      select 1 from auction.listings l
       where l.owner_id = v_owner and l.kind = 'auction' and l.title = r.title and l.status = 'passive'
         and exists (select 1 from auction.auctions a where a.listing_id = l.id and a.status = 'no_bids')
         and not exists (select 1 from auction.auctions a where a.listing_id = l.id
                          and a.status in ('scheduled', 'live', 'awaiting_owner', 'sold', 'owner_rejected')));
    v_start := case when r.start_min = 9999 then v_tom else v_now + make_interval(mins => r.start_min) end + interval '7 seconds';
    insert into auction.slots (starts_at, ends_at, capacity)
      values (v_start, v_start + make_interval(mins => r.dur_min), 1000) returning id into v_slot;
    perform auction._create_auction(l.id, v_slot) from auction.listings l
      where l.owner_id = v_owner and l.kind = 'auction' and l.title = r.title and l.status = 'passive';
    update auction.listings set status = 'live'
      where owner_id = v_owner and kind = 'auction' and title = r.title and status = 'passive';
    v_done := v_done + 1;
  end loop;
  raise notice 'Yeniden yayına alınan örnek ilan: %', v_done;
end $$;
