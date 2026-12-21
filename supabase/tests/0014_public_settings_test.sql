\set ON_ERROR_STOP on
begin;
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare s jsonb; begin
  s := api.get_public_settings();
  assert (s ->> 'listing.min_photos')::int = 5, 'en az fotoğraf sayısı okunmalı';
  assert s ? 'auction.listing_fee' and s ? 'premium.fee' and s ? 'auction.min_increment', 'ücret ve artış ayarları okunmalı';
  assert s ? 'theme.navy', 'tema ayarları okunmalı';
  assert not (s ? 'eids.mode'), 'EİDS modu gizli kalmalı';
  assert not (s ? 'listing.approval_mode'), 'onay modu gizli kalmalı';
  assert not exists (select 1 from jsonb_object_keys(s) k where k like 'eids.%'), 'eids ayarları gizli kalmalı';
end $$;
reset role;
do $$ begin
  assert (select count(*) from jsonb_object_keys(api.get_public_settings())) = (select count(*) from core.settings where is_public);
  raise notice 'TÜM DENEMELER GEÇTİ (0014)';
end $$;
rollback;
