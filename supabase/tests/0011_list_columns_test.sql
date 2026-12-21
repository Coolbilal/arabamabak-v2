-- 0011 denemesi: liste işlevleri açılış fiyatı ve ilan no döndürür; erişim yetkileri korunur.
begin;
do $$
declare
  v_owner uuid := gen_random_uuid(); v_l uuid; v_slot uuid; r record; n int;
begin
  insert into auth.users (id, email) values (v_owner, 'x@y.test');
  insert into auction.slots (starts_at, ends_at, capacity) values (now() - interval '5 minutes', now() + interval '1 hour', 10) returning id into v_slot;
  insert into auction.listings (owner_id, kind, status, title, price, published_at, premium_until)
    values (v_owner, 'auction', 'live', 'T1', 100000, now(), now() + interval '1 day') returning id into v_l;
  insert into auction.vehicles (listing_id, vehicle_type, model_year, km) values (v_l, 'otomobil', 2020, 1000);
  insert into auction.auctions (listing_id, slot_id, status, opening_price, min_increment, block_amount, module_fee, starts_at, ends_at, current_price)
    values (v_l, v_slot, 'live', 100000, 500, 5000, 5000, now() - interval '5 minutes', now() + interval '30 minutes', 100500);

  select * into r from api.list_upcoming_auctions(10, 0) where listing_id = v_l;
  if r.opening_price <> 100000 or r.current_price <> 100500 or r.public_code !~ '^ILN-' then raise exception 'upcoming sütunları yanlış: %', r; end if;

  insert into auction.listings (owner_id, kind, status, title, price, published_at) values (v_owner, 'free', 'live', 'T2', 5000, now()) returning id into v_l;
  insert into auction.vehicles (listing_id, vehicle_type, model_year, km) values (v_l, 'otomobil', 2015, 5);
  select * into r from api.list_public_listings(p_kind => 'free') where id = v_l;
  if r.public_code !~ '^ILN-' then raise exception 'public_listings public_code yok'; end if;

  select count(*) into n from api.list_premium_listings(10);
  if n <> 1 then raise exception 'premium sayısı beklenen 1, gelen %', n; end if;
  if (select public_code from api.list_premium_listings(10) limit 1) !~ '^ILN-' then raise exception 'premium public_code yok'; end if;
end $$;

-- Yetkiler: anon üç işlevi çalıştırabilir
do $$
begin
  if not (has_function_privilege('anon', 'api.list_upcoming_auctions(int,int)', 'execute')
      and has_function_privilege('anon', 'api.list_premium_listings(int)', 'execute')
      and has_function_privilege('anon', 'api.list_public_listings(text,text,smallint,int,int,smallint,smallint,int,numeric,numeric,text,int,int)', 'execute')) then
    raise exception 'anon yetkisi eksik';
  end if;
end $$;
rollback;
select 'TÜM DENEMELER GEÇTİ (0011)' as sonuc;
