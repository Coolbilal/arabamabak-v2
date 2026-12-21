-- ÖRNEK VERİYİ TAMAMEN SİLER (ornek_veri.sql ile eklenenler). Başka hiçbir kayda dokunmaz.
do $$
declare v_owner uuid := '00000000-0000-4000-8000-0000000000e1';
begin
  delete from auction.auctions where listing_id in (select id from auction.listings where owner_id = v_owner);
  delete from auction.listings where owner_id = v_owner;   -- araç, fotoğraf, plaka kayıtları birlikte silinir
  -- Örnek slotlar: saniyesi :07 olan ve üstünde artık açık artırma kalmayanlar
  delete from auction.slots s where extract(second from s.starts_at) = 7
     and not exists (select 1 from auction.auctions a where a.slot_id = s.id);
  -- Satıcının cüzdan hesabı (hiç hareketi yoksa) silinir; hareketi varsa silme hata verir ve hiçbir şey silinmez
  delete from finance.accounts where owner_id = v_owner;
  delete from auth.users where id = v_owner;   -- profil birlikte silinir
end $$;
