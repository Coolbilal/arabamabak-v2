-- 0040 bilgi sayfaları, açılır alt başlıklar ve yönetilebilir alt bilgi menüsü
-- Yeni şema info: sayfalar, alt başlıklar (sections), alt bilgi grupları ve bağlantıları.
-- Alt bilgideki bağlantılar artık veritabanından gelir; içeriği olmayan sayfa/sözleşme bağlantısı gizlenir.
-- Çerez politikası için yeni sözleşme kaydı (cookie) eklenir, içeriği adminden girilir.

create schema if not exists info;

create table info.pages (
  slug       text primary key check (slug ~ '^[a-z0-9][a-z0-9-]{1,59}$'),
  title      text not null check (length(btrim(title)) between 2 and 120),
  active     boolean not null default true,
  sort       int not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table info.sections (
  id         bigint generated always as identity primary key,
  page_slug  text not null references info.pages(slug) on delete cascade,
  title      text not null check (length(btrim(title)) between 2 and 160),
  body       text not null check (length(btrim(body)) between 1 and 100000),
  sort       int not null default 100,
  active     boolean not null default true,
  updated_at timestamptz not null default now()
);
create index sections_page_idx on info.sections (page_slug, sort, id);

create table info.footer_groups (
  code   text primary key check (code ~ '^[a-z][a-z0-9_]{1,39}$'),
  title  text not null check (length(btrim(title)) between 2 and 60),
  sort   int not null default 100,
  active boolean not null default true
);

create table info.footer_links (
  id         bigint generated always as identity primary key,
  group_code text not null references info.footer_groups(code) on delete cascade,
  label      text not null check (length(btrim(label)) between 2 and 80),
  kind       text not null check (kind in ('page', 'legal', 'path')),
  ref        text not null check (length(ref) between 1 and 200),
  sort       int not null default 100,
  active     boolean not null default true,
  -- sayfa ve sözleşme için kod, yol için site içi (/...) ya da https:// adres
  check (
    (kind in ('page', 'legal') and ref ~ '^[a-z0-9][a-z0-9_-]{1,59}$')
    or (kind = 'path' and (ref ~ '^/[A-Za-z0-9/_\-?=&#.%]*$' and ref !~ '^//' or ref ~ '^https://[^\s]+$'))
  )
);
create index footer_links_group_idx on info.footer_links (group_code, sort, id);

alter table info.pages         enable row level security;
alter table info.sections      enable row level security;
alter table info.footer_groups enable row level security;
alter table info.footer_links  enable row level security;
revoke all on info.pages, info.sections, info.footer_groups, info.footer_links from anon, authenticated;

-- Çerez politikası: sözleşme kaydı (içeriksiz; içerik girilene kadar alt bilgide görünmez)
insert into legal.documents (code, title, places, required, sort)
values ('cookie', 'Çerez politikası', '{}', false, 80)
on conflict (code) do nothing;

-- Başlangıç: içeriksiz sayfalar ve bugünkü alt bilgi düzeni
insert into info.pages (slug, title, sort) values
  ('acik-artirma', 'Açık artırma nasıl işler', 10),
  ('ucretler',     'Ücretler',                 20),
  ('sss',          'Sık sorulan sorular',      30),
  ('premium',      'Premium ilan',             40),
  ('hakkimizda',   'Hakkımızda',               50),
  ('iletisim',     'İletişim',                 60);

insert into info.footer_groups (code, title, sort) values
  ('info', 'Bilgilendirme', 10), ('services', 'Hizmetler', 20), ('corporate', 'Kurumsal', 30), ('legal', 'Yasal', 40);

insert into info.footer_links (group_code, label, kind, ref, sort) values
  ('info', 'Açık artırma nasıl işler', 'page', 'acik-artirma', 10),
  ('info', 'Ücretler', 'page', 'ucretler', 20),
  ('info', 'Sık sorulan sorular', 'page', 'sss', 30),
  ('services', 'Ekspertiz yaptır', 'path', '/ekspertiz', 10),
  ('services', 'İlan ver', 'path', '/ilan-ver', 20),
  ('services', 'Premium ilan', 'page', 'premium', 30),
  ('corporate', 'Hakkımızda', 'page', 'hakkimizda', 10),
  ('corporate', 'Bayi / vale başvurusu', 'path', '/is-ortagi', 20),
  ('corporate', 'İletişim', 'page', 'iletisim', 30),
  ('legal', 'Kullanım koşulları', 'legal', 'terms', 10),
  ('legal', 'Gizlilik ve KVKK', 'legal', 'kvkk', 20),
  ('legal', 'Çerez politikası', 'legal', 'cookie', 30);

-- İç yardımcı: genel alan yetkisi + iki adımlı doğrulama
create or replace function info._need(p_level core.permission_level) returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.has_permission('general', p_level) then
    raise exception 'Bu işlem için yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;

-- Herkese açık: alt bilgi. İçeriği olmayan sayfa ve sözleşme bağlantıları gelmez; bağlantısız grup gelmez.
create or replace function api.get_footer() returns jsonb
language sql stable security definer set search_path = info, legal, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', g.code, 'title', g.title, 'links', l.links) order by g.sort, g.code), '[]'::jsonb)
    from info.footer_groups g
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'label', k.label, 'kind', k.kind, 'ref', k.ref,
               'href', case k.kind when 'page' then '/bilgi/' || k.ref when 'legal' then '/yasal/' || k.ref else k.ref end
             ) order by k.sort, k.id), '[]'::jsonb) as links
        from info.footer_links k
       where k.group_code = g.code and k.active
         and (k.kind = 'path'
              or (k.kind = 'page' and exists (select 1 from info.pages p join info.sections s on s.page_slug = p.slug
                                               where p.slug = k.ref and p.active and s.active))
              or (k.kind = 'legal' and exists (select 1 from legal.documents d
                                                where d.code = k.ref and d.active and legal._current_version(d.code) is not null)))
    ) l
   where g.active and jsonb_array_length(l.links) > 0
$$;

-- Herkese açık: bilgi sayfası ve açık alt başlıkları
create or replace function api.get_info_page(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = info, pg_temp as $$
declare p info.pages;
begin
  select * into p from info.pages where slug = p_slug and active;
  if not found then
    return null;
  end if;
  if not exists (select 1 from info.sections where page_slug = p.slug and active) then
    return null;
  end if;
  return jsonb_build_object('slug', p.slug, 'title', p.title, 'sections',
    (select jsonb_agg(jsonb_build_object('id', s.id, 'title', s.title, 'body', s.body) order by s.sort, s.id)
       from info.sections s where s.page_slug = p.slug and s.active));
end $$;

-- Yönetici: sayfalar
create or replace function api.admin_info_pages() returns jsonb
language plpgsql stable security definer set search_path = info, pg_temp as $$
begin
  perform info._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'slug', p.slug, 'title', p.title, 'active', p.active, 'sort', p.sort,
      'sections', (select count(*) from info.sections s where s.page_slug = p.slug),
      'active_sections', (select count(*) from info.sections s where s.page_slug = p.slug and s.active),
      'in_footer', (select count(*) from info.footer_links k where k.kind = 'page' and k.ref = p.slug),
      'updated_at', coalesce((select max(s.updated_at) from info.sections s where s.page_slug = p.slug), p.updated_at)
    ) order by p.sort, p.slug) from info.pages p), '[]'::jsonb);
end $$;

create or replace function api.admin_save_info_page(p_slug text, p_title text, p_active boolean, p_sort int, p_new boolean default false)
returns void
language plpgsql security definer set search_path = info, core, pg_temp as $$
declare v_old info.pages;
begin
  perform info._need('edit');
  select * into v_old from info.pages where slug = p_slug;
  if p_new then
    if found then
      raise exception 'Bu sayfa adresi zaten var' using errcode = 'unique_violation';
    end if;
    insert into info.pages (slug, title, active, sort)
    values (p_slug, btrim(p_title), coalesce(p_active, true), coalesce(p_sort, 100));
    perform core.write_audit('info.page_create', 'info_page', p_slug, null, jsonb_build_object('title', p_title));
  else
    if not found then
      raise exception 'Sayfa bulunamadı' using errcode = 'no_data_found';
    end if;
    update info.pages set title = btrim(p_title), active = coalesce(p_active, true), sort = coalesce(p_sort, 100), updated_at = now()
     where slug = p_slug;
    perform core.write_audit('info.page_update', 'info_page', p_slug,
      jsonb_build_object('title', v_old.title, 'active', v_old.active),
      jsonb_build_object('title', p_title, 'active', p_active));
  end if;
end $$;

create or replace function api.admin_delete_info_page(p_slug text) returns void
language plpgsql security definer set search_path = info, core, pg_temp as $$
begin
  perform info._need('edit');
  if exists (select 1 from info.footer_links where kind = 'page' and ref = p_slug) then
    raise exception 'Bu sayfa alt bilgi menüsünde kullanılıyor; önce menüden kaldır' using errcode = 'foreign_key_violation';
  end if;
  delete from info.pages where slug = p_slug;
  if not found then
    raise exception 'Sayfa bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.write_audit('info.page_delete', 'info_page', p_slug, null, null);
end $$;

-- Yönetici: alt başlıklar
create or replace function api.admin_info_sections(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = info, pg_temp as $$
begin
  perform info._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'title', s.title, 'body', s.body, 'sort', s.sort, 'active', s.active, 'updated_at', s.updated_at
    ) order by s.sort, s.id) from info.sections s where s.page_slug = p_slug), '[]'::jsonb);
end $$;

create or replace function api.admin_save_info_section(p_id bigint, p_slug text, p_title text, p_body text, p_sort int, p_active boolean)
returns bigint
language plpgsql security definer set search_path = info, core, pg_temp as $$
declare v_id bigint;
begin
  perform info._need('edit');
  if not exists (select 1 from info.pages where slug = p_slug) then
    raise exception 'Sayfa bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_id is null then
    insert into info.sections (page_slug, title, body, sort, active)
    values (p_slug, btrim(p_title), p_body, coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
    perform core.write_audit('info.section_create', 'info_section', v_id::text, null, jsonb_build_object('page', p_slug, 'title', p_title));
  else
    update info.sections set title = btrim(p_title), body = p_body, sort = coalesce(p_sort, 100),
           active = coalesce(p_active, true), updated_at = now()
     where id = p_id and page_slug = p_slug returning id into v_id;
    if v_id is null then
      raise exception 'Alt başlık bulunamadı' using errcode = 'no_data_found';
    end if;
    perform core.write_audit('info.section_update', 'info_section', v_id::text, null, jsonb_build_object('page', p_slug, 'title', p_title, 'active', p_active));
  end if;
  return v_id;
end $$;

create or replace function api.admin_delete_info_section(p_id bigint) returns void
language plpgsql security definer set search_path = info, core, pg_temp as $$
declare v_slug text;
begin
  perform info._need('edit');
  delete from info.sections where id = p_id returning page_slug into v_slug;
  if v_slug is null then
    raise exception 'Alt başlık bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.write_audit('info.section_delete', 'info_section', p_id::text, null, jsonb_build_object('page', v_slug));
end $$;

-- Yönetici: alt bilgi menüsü
create or replace function api.admin_footer() returns jsonb
language plpgsql stable security definer set search_path = info, legal, pg_temp as $$
begin
  perform info._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'code', g.code, 'title', g.title, 'sort', g.sort, 'active', g.active,
      'links', coalesce((select jsonb_agg(jsonb_build_object(
          'id', k.id, 'label', k.label, 'kind', k.kind, 'ref', k.ref, 'sort', k.sort, 'active', k.active,
          'visible', k.active and (k.kind = 'path'
              or (k.kind = 'page' and exists (select 1 from info.pages p join info.sections s on s.page_slug = p.slug
                                               where p.slug = k.ref and p.active and s.active))
              or (k.kind = 'legal' and exists (select 1 from legal.documents d
                                                where d.code = k.ref and d.active and legal._current_version(d.code) is not null)))
        ) order by k.sort, k.id) from info.footer_links k where k.group_code = g.code), '[]'::jsonb)
    ) order by g.sort, g.code) from info.footer_groups g), '[]'::jsonb);
end $$;

create or replace function api.admin_save_footer_group(p_code text, p_title text, p_sort int, p_active boolean) returns void
language plpgsql security definer set search_path = info, core, pg_temp as $$
begin
  perform info._need('edit');
  insert into info.footer_groups (code, title, sort, active)
  values (p_code, btrim(p_title), coalesce(p_sort, 100), coalesce(p_active, true))
  on conflict (code) do update set title = excluded.title, sort = excluded.sort, active = excluded.active;
  perform core.write_audit('info.footer_group_save', 'footer_group', p_code, null, jsonb_build_object('title', p_title, 'active', p_active));
end $$;

create or replace function api.admin_save_footer_link(p_id bigint, p_group text, p_label text, p_kind text, p_ref text, p_sort int, p_active boolean)
returns bigint
language plpgsql security definer set search_path = info, legal, core, pg_temp as $$
declare v_id bigint;
begin
  perform info._need('edit');
  if not exists (select 1 from info.footer_groups where code = p_group) then
    raise exception 'Grup bulunamadı' using errcode = 'no_data_found';
  end if;
  if p_kind = 'page' and not exists (select 1 from info.pages where slug = p_ref) then
    raise exception 'Böyle bir bilgi sayfası yok' using errcode = 'invalid_parameter_value';
  end if;
  if p_kind = 'legal' and not exists (select 1 from legal.documents where code = p_ref) then
    raise exception 'Böyle bir sözleşme yok' using errcode = 'invalid_parameter_value';
  end if;
  if p_id is null then
    insert into info.footer_links (group_code, label, kind, ref, sort, active)
    values (p_group, btrim(p_label), p_kind, p_ref, coalesce(p_sort, 100), coalesce(p_active, true)) returning id into v_id;
  else
    update info.footer_links set group_code = p_group, label = btrim(p_label), kind = p_kind, ref = p_ref,
           sort = coalesce(p_sort, 100), active = coalesce(p_active, true)
     where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'Bağlantı bulunamadı' using errcode = 'no_data_found';
    end if;
  end if;
  perform core.write_audit('info.footer_link_save', 'footer_link', v_id::text, null,
    jsonb_build_object('group', p_group, 'label', p_label, 'kind', p_kind, 'ref', p_ref, 'active', p_active));
  return v_id;
end $$;

create or replace function api.admin_delete_footer_link(p_id bigint) returns void
language plpgsql security definer set search_path = info, core, pg_temp as $$
begin
  perform info._need('edit');
  delete from info.footer_links where id = p_id;
  if not found then
    raise exception 'Bağlantı bulunamadı' using errcode = 'no_data_found';
  end if;
  perform core.write_audit('info.footer_link_delete', 'footer_link', p_id::text, null, null);
end $$;

-- Yetkiler
revoke all on function info._need(core.permission_level) from public, anon, authenticated;
revoke all on function
  api.get_footer(), api.get_info_page(text), api.admin_info_pages(),
  api.admin_save_info_page(text, text, boolean, int, boolean), api.admin_delete_info_page(text),
  api.admin_info_sections(text), api.admin_save_info_section(bigint, text, text, text, int, boolean),
  api.admin_delete_info_section(bigint), api.admin_footer(), api.admin_save_footer_group(text, text, int, boolean),
  api.admin_save_footer_link(bigint, text, text, text, text, int, boolean), api.admin_delete_footer_link(bigint)
  from public, anon, authenticated;
grant execute on function api.get_footer(), api.get_info_page(text) to anon, authenticated;
grant execute on function
  api.admin_info_pages(), api.admin_save_info_page(text, text, boolean, int, boolean), api.admin_delete_info_page(text),
  api.admin_info_sections(text), api.admin_save_info_section(bigint, text, text, text, int, boolean),
  api.admin_delete_info_section(bigint), api.admin_footer(), api.admin_save_footer_group(text, text, int, boolean),
  api.admin_save_footer_link(bigint, text, text, text, text, int, boolean), api.admin_delete_footer_link(bigint)
  to authenticated;
