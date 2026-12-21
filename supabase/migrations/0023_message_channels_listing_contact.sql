-- =====================================================================
-- 0023 Ekspertiz mesajlarında alıcı seçimi, okunmamış sayacı, ilan iletişim alanı
--
-- 1) Talep eden mesajı kime yazdığını seçer: vale, bayi ya da arabamabak.com ekibi.
--    Vale yalnızca kendine yazılanı, bayi yalnızca bayiye yazılanı görür.
--    arabamabak.com (yönetici) HEPSİNİ görür. Talep eden kendi talebindeki tüm yazışmayı görür.
-- 2) Okunmamış mesaj sayacı ve "Mesajlarım" konuşma listesi (Hesabım > Mesajlar).
-- 3) İlan iletişim alanı (tüm ilanlarda aynı yerde):
--    ücretsiz ilanda satıcı bilgisi açık (ayarla kime açık olacağı değişir),
--    açık artırma ilanında "kapalı zarf": yalnızca satışı kazanan alıcıya açılır.
-- =====================================================================

-- ---------- 1) Mesaj kanalı ----------
alter table expertise.request_messages
  add column channel text not null default 'team' check (channel in ('valet', 'dealer', 'team'));

-- Kişi bu mesajı görebilir mi? (kanal + rol)
create or replace function expertise._msg_visible(p_role text, p_channel text) returns boolean
language sql immutable set search_path = pg_temp as $$
  select case p_role
    when 'requester' then true
    when 'admin'     then true
    when 'valet'     then p_channel = 'valet'
    when 'dealer'    then p_channel = 'dealer'
    else false end
$$;
revoke all on function expertise._msg_visible(text, text) from public, anon, authenticated;

-- Okundu işareti (kişi başına talep başına son okunan mesaj)
create table expertise.message_reads (
  request_id   uuid not null references expertise.requests(id),
  user_id      uuid not null references core.profiles(id),
  last_read_id bigint not null default 0,
  updated_at   timestamptz not null default now(),
  primary key (request_id, user_id)
);
alter table expertise.message_reads enable row level security;
revoke all on expertise.message_reads from public, anon, authenticated;

-- ---------- Mesaj gönder (alıcı seçimli) ----------
drop function api.send_expertise_message(uuid, text);

create or replace function api.send_expertise_message(p_request uuid, p_body text, p_channel text default null)
returns bigint
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare
  r expertise.requests; v_role text; v_id bigint; v_body text := trim(coalesce(p_body, '')); v_ch text; v_dealer_user uuid;
begin
  if auth.uid() is null then raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege'; end if;
  select * into r from expertise.requests where id = p_request;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'no_data_found'; end if;
  v_role := expertise._msg_role(p_request, auth.uid());
  if v_role is null then raise exception 'Bu talepte mesaj yazma yetkin yok' using errcode = 'insufficient_privilege'; end if;
  if v_role = 'admin' and not core.has_permission('expertise', 'approve') then
    raise exception 'Mesaj yazma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if r.status in ('completed', 'cancelled') then
    raise exception 'Kapanmış talepte mesaj yazılamaz' using errcode = 'invalid_parameter_value';
  end if;
  if length(v_body) not between 1 and 1000 then
    raise exception 'Mesaj 1 ile 1000 karakter arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if (select count(*) from expertise.request_messages where sender_id = auth.uid() and created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Çok hızlı mesaj gönderiyorsun, biraz bekle' using errcode = 'invalid_parameter_value';
  end if;

  -- kanal: talep eden seçer; vale/bayi/yönetici kendi kanalından yazar
  if v_role = 'requester' then
    v_ch := coalesce(nullif(p_channel, ''), 'team');
    if v_ch not in ('valet', 'dealer', 'team') then
      raise exception 'Alıcı geçersiz' using errcode = 'invalid_parameter_value';
    end if;
    if v_ch = 'valet' and (r.valet_id is null or r.delivery_mode = 'self') then
      raise exception 'Bu talepte vale yok' using errcode = 'invalid_parameter_value';
    end if;
  else
    v_ch := case v_role when 'valet' then 'valet' when 'dealer' then 'dealer' else 'team' end;
  end if;

  insert into expertise.request_messages (request_id, sender_id, sender_role, channel, body)
  values (r.id, auth.uid(), v_role, v_ch, v_body) returning id into v_id;

  if v_role <> 'requester' then
    perform core.notify(r.requester_id, 'expertise_message', 'Ekspertiz talebinde yeni mesaj',
      r.code || ' talebine mesaj geldi.', '/hesabim/mesajlar?id=' || r.id::text,
      'exmsg:' || r.id::text || ':' || v_id::text);
  elsif v_ch = 'valet' then
    perform core.notify(r.valet_id, 'expertise_message', 'Ekspertiz talebinde yeni mesaj',
      r.code || ' talebine mesaj geldi.', '/', 'exmsg:' || r.id::text || ':' || v_id::text);
  elsif v_ch = 'dealer' then
    select user_id into v_dealer_user from expertise.dealers where id = r.dealer_id;
    if v_dealer_user is not null then
      perform core.notify(v_dealer_user, 'expertise_message', 'Ekspertiz talebinde yeni mesaj',
        r.code || ' talebine mesaj geldi.', '/', 'exmsg:' || r.id::text || ':' || v_id::text);
    end if;
  end if;
  -- yazan kişi için kendi mesajına kadar okundu say
  insert into expertise.message_reads (request_id, user_id, last_read_id) values (r.id, auth.uid(), v_id)
  on conflict (request_id, user_id) do update set last_read_id = greatest(expertise.message_reads.last_read_id, excluded.last_read_id), updated_at = now();
  return v_id;
end $$;
revoke execute on function api.send_expertise_message(uuid, text, text) from public, anon;
grant execute on function api.send_expertise_message(uuid, text, text) to authenticated;

-- ---------- Mesajları oku (kanala göre süzülür) ----------
create or replace function api.list_expertise_messages(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
declare v_role text;
begin
  v_role := case when auth.uid() is null then null else expertise._msg_role(p_request, auth.uid()) end;
  if v_role is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'role', m.sender_role, 'channel', m.channel,
           'mine', m.sender_id = auth.uid(),
           'name', case when m.sender_id = auth.uid() then 'Sen'
                        when m.sender_role = 'admin' then 'arabamabak.com'
                        when m.sender_role = 'requester' and v_role <> 'requester' then coalesce(p.full_name, 'Talep eden')
                        when m.sender_role = 'requester' then 'Sen'
                        when m.sender_role = 'dealer' then 'Bayi'
                        else coalesce(p.full_name, 'Vale') end,
           'body', m.body, 'at', m.created_at) order by m.id)
      from expertise.request_messages m join core.profiles p on p.id = m.sender_id
     where m.request_id = p_request and expertise._msg_visible(v_role, m.channel)), '[]'::jsonb);
end $$;

-- Okundu işaretle
create or replace function api.mark_expertise_messages_read(p_request uuid) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_role text; v_max bigint;
begin
  if auth.uid() is null then return; end if;
  v_role := expertise._msg_role(p_request, auth.uid());
  if v_role is null then return; end if;
  select coalesce(max(id), 0) into v_max from expertise.request_messages m
   where m.request_id = p_request and expertise._msg_visible(v_role, m.channel);
  insert into expertise.message_reads (request_id, user_id, last_read_id) values (p_request, auth.uid(), v_max)
  on conflict (request_id, user_id) do update set last_read_id = greatest(expertise.message_reads.last_read_id, excluded.last_read_id), updated_at = now();
end $$;
revoke execute on function api.mark_expertise_messages_read(uuid) from public, anon;
grant execute on function api.mark_expertise_messages_read(uuid) to authenticated;

-- ---------- Konuşma listesi (Hesabım > Mesajlar): talep eden olarak ----------
create or replace function api.my_message_threads() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if auth.uid() is null then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(t order by (t->>'last_at') desc nulls last) from (
      select jsonb_build_object(
        'request_id', r.id, 'code', r.code, 'status', r.status,
        'plate_masked', left(r.plate, 2) || ' *** ' || right(r.plate, 2),
        'last_body', lm.body, 'last_at', lm.created_at, 'last_mine', lm.sender_id = auth.uid(),
        'last_name', case when lm.sender_id = auth.uid() then 'Sen' when lm.sender_role = 'admin' then 'arabamabak.com'
                          when lm.sender_role = 'dealer' then 'Bayi' else 'Vale' end,
        'unread', (select count(*) from expertise.request_messages m
                    where m.request_id = r.id and m.sender_id <> auth.uid()
                      and m.id > coalesce((select last_read_id from expertise.message_reads x where x.request_id = r.id and x.user_id = auth.uid()), 0))
      ) as t
      from expertise.requests r
      left join lateral (select * from expertise.request_messages m where m.request_id = r.id order by m.id desc limit 1) lm on true
      where r.requester_id = auth.uid()
    ) s), '[]'::jsonb);
end $$;
revoke execute on function api.my_message_threads() from public, anon;
grant execute on function api.my_message_threads() to authenticated;

create or replace function api.unread_message_count() returns int
language sql stable security definer set search_path = expertise, core, pg_temp as $$
  select coalesce(count(*), 0)::int
    from expertise.request_messages m join expertise.requests r on r.id = m.request_id
   where auth.uid() is not null and r.requester_id = auth.uid() and m.sender_id <> auth.uid()
     and m.id > coalesce((select last_read_id from expertise.message_reads x where x.request_id = r.id and x.user_id = auth.uid()), 0)
$$;
revoke execute on function api.unread_message_count() from public, anon;
grant execute on function api.unread_message_count() to authenticated;

-- ---------- 3) İlan iletişim alanı ----------
-- Ücretsiz ilanda satıcı bilgisi kime açık: 'all' (herkes, varsayılan) ya da 'members' (giriş yapmış üyeler)
insert into core.settings (key, value, value_type, area, is_public, description)
values ('listing.free_contact_visibility', '"all"', 'text', 'settings', false,
        'Ücretsiz ilanda satıcı iletişim bilgisi kime açık: all = herkes, members = yalnızca giriş yapmış üyeler (varsayılan: all, ilan verirken satıcı bilgilerinin yayınlanmasını kabul eder)')
on conflict (key) do nothing;

create or replace function core.check_free_contact_setting() returns trigger
language plpgsql set search_path = pg_temp as $$
begin
  if new.key = 'listing.free_contact_visibility' and (new.value #>> '{}') not in ('all', 'members') then
    raise exception 'Geçersiz değer: all ya da members olmalı' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end $$;
create trigger settings_check_free_contact before insert or update on core.settings
  for each row execute function core.check_free_contact_setting();

-- Tüm ilanlarda aynı alan. Dönen 'state':
--   open    : bilgiler açık (name, phone, city)
--   sealed  : kapalı zarf (açık artırma; kazanana açılır)
--   login   : bilgiyi görmek için üye girişi gerekir
--   own     : kendi ilanın (bilgiler açık)
--   hidden  : ilan yayında değil
create or replace function api.get_listing_contact(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = auction, core, pg_temp as $$
declare
  l auction.listings; pr core.profiles; v_mode text; sr auction.sale_records; v_city text; v_uid uuid := auth.uid();
  v_owner jsonb;
begin
  select * into l from auction.listings where id = p_listing;
  if not found then return jsonb_build_object('state', 'hidden', 'kind', null); end if;
  select * into pr from core.profiles where id = l.owner_id;
  select name into v_city from core.cities where id = coalesce(l.city_id, pr.city_id);
  v_owner := jsonb_build_object('full_name', pr.full_name, 'phone', pr.phone, 'city', v_city);

  if v_uid is not null and l.owner_id = v_uid then
    return jsonb_build_object('state', 'own', 'kind', l.kind) || v_owner;
  end if;

  if l.kind = 'free' then
    if l.status <> 'live' then return jsonb_build_object('state', 'hidden', 'kind', l.kind); end if;
    v_mode := coalesce((select value #>> '{}' from core.settings where key = 'listing.free_contact_visibility'), 'members');
    if v_mode = 'all' or v_uid is not null then
      return jsonb_build_object('state', 'open', 'kind', l.kind) || v_owner;
    end if;
    return jsonb_build_object('state', 'login', 'kind', l.kind);
  end if;

  -- açık artırma ilanı: kapalı zarf
  select sr2.* into sr from auction.sale_records sr2 where sr2.listing_id = l.id order by sr2.sold_at desc limit 1;
  if v_uid is not null and sr.auction_id is not null then
    v_mode := coalesce((select value #>> '{}' from core.settings where key = 'auction.seller_contact_visibility'), 'buyer');
    if sr.buyer_id = v_uid or v_mode = 'members' then
      if sr.buyer_id <> v_uid then perform core.write_audit('seller_contact.view', 'auction', sr.auction_id::text); end if;
      return jsonb_build_object('state', 'open', 'kind', l.kind) || v_owner;
    end if;
  end if;
  return jsonb_build_object('state', 'sealed', 'kind', l.kind);
end $$;
revoke execute on function api.get_listing_contact(uuid) from public;
grant execute on function api.get_listing_contact(uuid) to anon, authenticated;
