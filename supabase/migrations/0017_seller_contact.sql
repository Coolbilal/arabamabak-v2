-- 0017 Satıcı iletişim bilgisi görünürlüğü ve satış sonucu
-- Satış onaylanınca satıcının adı ve telefonu kimlere açılır: adminden ayarlanır.
--   buyer   (varsayılan) yalnızca kazanan alıcı
--   members giriş yapmış tüm üyeler (satış onaylandıktan sonra)
-- Alıcı dışındaki görüntülemeler denetim kaydına yazılır.

insert into core.settings (key, value, value_type, area, is_public, description) values
  ('auction.seller_contact_visibility', '"buyer"', 'text', 'auction', false,
   'Satış onaylanınca satıcı iletişim bilgisini kim görür: buyer = yalnızca kazanan alıcı, members = giriş yapmış tüm üyeler')
on conflict (key) do nothing;

-- Yalnızca geçerli değerler kaydedilir
create or replace function core.check_contact_visibility() returns trigger
language plpgsql set search_path = core, pg_temp as $$
begin
  if new.key = 'auction.seller_contact_visibility' and (new.value #>> '{}') not in ('buyer', 'members') then
    raise exception 'Geçersiz değer: buyer ya da members olmalı' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
drop trigger if exists settings_check_contact_visibility on core.settings;
create trigger settings_check_contact_visibility before insert or update on core.settings
  for each row execute function core.check_contact_visibility();

-- Satıcı iletişimi: alıcı her zaman, diğer üyeler yalnızca ayar 'members' ise
create or replace function api.get_seller_contact(p_auction uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare sr auction.sale_records; pr core.profiles; v_mode text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into sr from auction.sale_records where auction_id = p_auction;
  if not found then
    raise exception 'Satış bulunamadı' using errcode = 'no_data_found';
  end if;
  v_mode := coalesce((select value #>> '{}' from core.settings where key = 'auction.seller_contact_visibility'), 'buyer');
  if sr.buyer_id is distinct from auth.uid() then
    if v_mode <> 'members' then
      raise exception 'Satış bulunamadı' using errcode = 'no_data_found';
    end if;
    perform core.write_audit('seller_contact.view', 'auction', p_auction::text);
  end if;
  select * into pr from core.profiles where id = sr.seller_id;
  return jsonb_build_object('full_name', pr.full_name, 'phone', pr.phone, 'price', sr.price);
end $$;

-- Açık artırma sonucu ekranı için: ben kimim (satıcı / alıcı / hiçbiri), durum, iletişim açık mı
create or replace function api.my_auction_result(p_auction uuid) returns jsonb
language plpgsql stable security definer set search_path = auction, core, pg_temp as $$
declare a auction.auctions; l auction.listings; sr auction.sale_records; v_role text := 'none'; v_mode text; v_contact boolean := false;
begin
  select * into a from auction.auctions where id = p_auction;
  if not found then
    raise exception 'Açık artırma bulunamadı' using errcode = 'no_data_found';
  end if;
  select * into l from auction.listings where id = a.listing_id;
  select * into sr from auction.sale_records where auction_id = p_auction;
  v_mode := coalesce((select value #>> '{}' from core.settings where key = 'auction.seller_contact_visibility'), 'buyer');
  if auth.uid() is not null then
    if l.owner_id = auth.uid() then v_role := 'seller';
    elsif (sr.auction_id is not null and sr.buyer_id = auth.uid())
       or (a.status = 'awaiting_owner' and a.last_bidder_id = auth.uid()) then v_role := 'buyer';
    end if;
    v_contact := sr.auction_id is not null and v_role <> 'seller' and (v_role = 'buyer' or v_mode = 'members');
  end if;
  return jsonb_build_object('role', v_role, 'status', a.status, 'price', a.current_price,
    'confirm_deadline', a.confirm_deadline, 'server_now', now(), 'contact_visible', v_contact);
end $$;

revoke execute on function api.my_auction_result(uuid) from public, anon;
grant execute on function api.my_auction_result(uuid) to authenticated;
