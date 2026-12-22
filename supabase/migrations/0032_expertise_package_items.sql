-- 0032 Ekspertiz paket içerikleri
-- Admin "Paket içerikleri" listesini yönetir (gruplar + maddeler); her pakete bu listeden kutucukla madde seçer.
-- Kullanıcı tarafında paket kartında seçili maddeler ✓ ile görünür. Kayıtlar silinmez, pasife alınır.
-- Not: paketin içeriği sonradan değişirse eski talepler de yeni içeriği gösterir (talep yalnızca paketin kimliğini tutar).

create table expertise.item_groups (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(trim(name)) between 2 and 80),
  sort_order int not null default 100,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index expertise_item_groups_name on expertise.item_groups (lower(name));
create trigger expertise_item_groups_touch before update on expertise.item_groups
  for each row execute function core.touch_updated_at();

create table expertise.items (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid not null references expertise.item_groups(id),
  name       text not null check (length(trim(name)) between 2 and 120),
  sort_order int not null default 100,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index expertise_items_name on expertise.items (group_id, lower(name));
create trigger expertise_items_touch before update on expertise.items
  for each row execute function core.touch_updated_at();

create table expertise.package_items (
  package_id uuid not null references expertise.packages(id),
  item_id    uuid not null references expertise.items(id),
  primary key (package_id, item_id)
);

-- İstemci tablolara doğrudan erişmez; yalnızca aşağıdaki işlevler
alter table expertise.item_groups   enable row level security;
alter table expertise.items         enable row level security;
alter table expertise.package_items enable row level security;

-- ---------- Admin: içerik listesi ----------
create or replace function api.admin_expertise_items() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'sort_order', g.sort_order, 'is_active', g.is_active,
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'sort_order', i.sort_order, 'is_active', i.is_active,
          'packages', (select count(*) from expertise.package_items pi where pi.item_id = i.id)) order by i.sort_order, i.name)
        from expertise.items i where i.group_id = g.id), '[]'::jsonb)) order by g.sort_order, g.name)
    from expertise.item_groups g), '[]'::jsonb);
end $$;

create or replace function api.admin_save_expertise_item_group(p_id uuid, p_name text, p_sort int, p_active boolean) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'İçerik düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or length(trim(p_name)) > 80 then
    raise exception 'Grup adı 2-80 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from expertise.item_groups where lower(name) = lower(trim(p_name)) and id is distinct from v_id) then
    raise exception 'Bu adla bir grup zaten var' using errcode = 'unique_violation';
  end if;
  if v_id is null then
    insert into expertise.item_groups (name, sort_order, is_active)
    values (trim(p_name), coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
  else
    update expertise.item_groups set name = trim(p_name), sort_order = coalesce(p_sort, sort_order), is_active = coalesce(p_active, is_active)
     where id = v_id;
    if not found then raise exception 'Grup bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  perform core.write_audit('expertise.item_group_save', 'item_groups', v_id::text, null, jsonb_build_object('name', p_name, 'active', p_active));
  return v_id;
end $$;

create or replace function api.admin_save_expertise_item(p_id uuid, p_group uuid, p_name text, p_sort int, p_active boolean) returns uuid
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_id uuid := p_id;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'İçerik düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or length(trim(p_name)) > 120 then
    raise exception 'Madde adı 2-120 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from expertise.item_groups where id = p_group) then
    raise exception 'Grup bulunamadı' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from expertise.items where group_id = p_group and lower(name) = lower(trim(p_name)) and id is distinct from v_id) then
    raise exception 'Bu grupta aynı adla madde zaten var' using errcode = 'unique_violation';
  end if;
  if v_id is null then
    insert into expertise.items (group_id, name, sort_order, is_active)
    values (p_group, trim(p_name), coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
  else
    update expertise.items set group_id = p_group, name = trim(p_name), sort_order = coalesce(p_sort, sort_order),
           is_active = coalesce(p_active, is_active) where id = v_id;
    if not found then raise exception 'Madde bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  perform core.write_audit('expertise.item_save', 'items', v_id::text, null, jsonb_build_object('name', p_name, 'active', p_active));
  return v_id;
end $$;

-- Paketin içeriğini toplu belirler (kutucuk seçimi): verilen liste neyse paket odur
create or replace function api.admin_set_package_items(p_package uuid, p_item_ids uuid[]) returns void
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v_ids uuid[] := coalesce(p_item_ids, '{}'::uuid[]);
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Paket düzenleme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from expertise.packages where id = p_package) then
    raise exception 'Paket bulunamadı' using errcode = 'no_data_found';
  end if;
  if (select count(*) from expertise.items where id = any(v_ids)) <> (select count(distinct x) from unnest(v_ids) x) then
    raise exception 'Listede olmayan içerik maddesi var' using errcode = 'invalid_parameter_value';
  end if;
  delete from expertise.package_items where package_id = p_package;
  insert into expertise.package_items (package_id, item_id) select p_package, x from (select distinct unnest(v_ids) x) s;
  perform core.write_audit('expertise.package_items', 'packages', p_package::text, null,
    jsonb_build_object('count', (select count(*) from expertise.package_items where package_id = p_package)));
end $$;

-- ---------- Admin: paket listesine seçili madde kimlikleri eklenir (0031'in yerine) ----------
create or replace function api.admin_expertise_packages() returns jsonb
language plpgsql stable security definer set search_path = expertise, core, pg_temp as $$
begin
  if not core.has_permission('expertise', 'view') then
    raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'description', p.description,
            'price', p.price, 'is_default', p.is_default, 'is_active', p.is_active, 'sort_order', p.sort_order,
            'used', (select count(*) from expertise.requests r where r.package_id = p.id),
            'item_ids', coalesce((select jsonb_agg(pi.item_id) from expertise.package_items pi where pi.package_id = p.id), '[]'::jsonb))
            order by p.sort_order, p.name)
          from expertise.packages p), '[]'::jsonb);
end $$;

-- ---------- Herkese açık: paket listesine içerik eklenir (0007'nin yerine) ----------
-- items: yalnızca aktif grup ve aktif maddeler, grup sırasına göre
create or replace function api.list_expertise_packages() returns jsonb
language sql stable security definer set search_path = expertise, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'description', p.description, 'price', p.price,
      'is_default', p.is_default,
      'items', coalesce((select jsonb_agg(jsonb_build_object('group', g.name, 'name', i.name) order by g.sort_order, g.name, i.sort_order, i.name)
                           from expertise.package_items pi
                           join expertise.items i on i.id = pi.item_id and i.is_active
                           join expertise.item_groups g on g.id = i.group_id and g.is_active
                          where pi.package_id = p.id), '[]'::jsonb)) order by p.sort_order, p.name), '[]'::jsonb)
    from expertise.packages p where p.is_active
$$;

revoke execute on function
  api.admin_expertise_items(), api.admin_save_expertise_item_group(uuid, text, int, boolean),
  api.admin_save_expertise_item(uuid, uuid, text, int, boolean), api.admin_set_package_items(uuid, uuid[]),
  api.admin_expertise_packages() from public, anon;
grant execute on function
  api.admin_expertise_items(), api.admin_save_expertise_item_group(uuid, text, int, boolean),
  api.admin_save_expertise_item(uuid, uuid, text, int, boolean), api.admin_set_package_items(uuid, uuid[]),
  api.admin_expertise_packages() to authenticated;
grant execute on function api.list_expertise_packages() to anon, authenticated;
